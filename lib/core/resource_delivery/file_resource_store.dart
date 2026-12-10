import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package_content.dart';
import 'package_integrity.dart';
import 'package_manifest.dart';
import 'install_salt.dart';
import 'resource_failure.dart';
import 'resource_lifecycle.dart';
import 'resource_store.dart';
import 'resource_store_keys.dart';
import 'resource_store_policy.dart';
import 'resource_store_records.dart';

part 'file_resource_store_io.dart';
part 'file_resource_store_install.dart';
part 'file_resource_store_maintenance.dart';
part 'file_resource_store_read.dart';

/// Filesystem implementation of [ResourceStore].
///
/// Layout (`MOBILE_RESOURCE_STORAGE_SPECIFICATION.md` §3 with the RD-4
/// package-key directory of decision 4):
/// `<root>/<env>/<account>/<role>/<package_key>/` holding `active.json` (the
/// authoritative pointer `{"version": n}`), `state.json` (derived: state,
/// `installedAt`, `lastAuthorizedAt`), `staging/` and `versions/<n>/` with
/// `content.json` plus `manifest.json`.
///
/// Install verifies twice (the bytes in memory and the bytes that actually
/// landed on disk), keeps the previous version until the pointer swap succeeds,
/// refuses to reuse a version directory with different bytes, and re-checks a
/// generation counter after the rename so a delete that starts mid-install wins.
/// Load re-runs the verifier, the digests, the RD-2 validator, expiry, client
/// compatibility, the tombstone check and the clock-rollback check, and never
/// touches the network or `lastAuthorizedAt`.
///
/// One lock covers every mutating call (owner decision: store-wide); loads take
/// no lock because a load mutates nothing but a quarantine record.
final class FileResourceStore implements ResourceStore {
  FileResourceStore({
    required String rootDirectory,
    required this._verifier,
    required this._diskSpace,
    required this._saltSource,
    required this._clock,
    required String appVersion,
    String supportedContractVersion = '1',
    this._hook,
  }) : _root = rootDirectory,
       _appVersion = appVersion,
       _contractVersion = supportedContractVersion {
    if (rootDirectory.trim().isEmpty) {
      throw ArgumentError.value(rootDirectory, 'rootDirectory', 'must be set');
    }
    if (!_appVersionPattern.hasMatch(appVersion)) {
      throw ArgumentError.value(appVersion, 'appVersion', 'must be x.y.z');
    }
    if (supportedContractVersion.isEmpty) {
      throw ArgumentError.value(
        supportedContractVersion,
        'supportedContractVersion',
        'must not be empty',
      );
    }
  }

  static final RegExp _appVersionPattern = RegExp(r'^\d+\.\d+\.\d+$');

  final String _root;
  final ManifestVerifier _verifier;
  final DiskSpaceProvider _diskSpace;
  final InstallSaltSource _saltSource;
  final DateTime Function() _clock;
  final String _appVersion;
  final String _contractVersion;
  final ResourceStoreHook? _hook;

  /// Tail of the single mutation queue. Every mutating call chains onto it, so
  /// two installs, or an install and a delete, cannot interleave.
  Future<void> _lockTail = Future<void>.value();

  /// Per-scope generation, in memory for the lifetime of this instance (owner
  /// decision). Install snapshots it and aborts when it changed, so a delete
  /// that starts during an install cannot be undone by that install.
  final Map<String, int> _generations = <String, int>{};

  String get rootDirectory => _root;

  @override
  Future<ResourceInstallResult> install({
    required ResourceStoreScope scope,
    required ResourcePackage package,
  }) => _withLock(() => _install(scope, package));

  @override
  Future<ResourceLoadResult> load({
    required ResourceStoreScope scope,
    required String packageKey,
  }) => _load(scope, packageKey);

  @override
  Future<ResourceLifecycleState?> statusOf({
    required ResourceStoreScope scope,
    required String packageKey,
  }) => _statusOf(scope, packageKey);

  @override
  Future<void> recordAuthorization({
    required ResourceStoreScope scope,
    required String packageKey,
  }) => _withLock(() => _recordAuthorization(scope, packageKey));

  @override
  Future<void> revoke({
    required ResourceStoreScope scope,
    required String packageKey,
  }) => _withLock(() => _revoke(scope, packageKey));

  @override
  Future<void> deleteRole({required ResourceStoreScope scope}) =>
      _withLock(() => _deleteRole(scope));

  @override
  Future<void> deleteAccount({
    required Uri environment,
    required String schoolId,
  }) => _withLock(() => _deleteAccount(environment, schoolId));

  @override
  Future<void> recover({required Uri environment, required String schoolId}) =>
      _withLock(() => _recover(environment, schoolId));

  /// Serializes [action] behind every mutation already queued.
  ///
  /// The completion signal is a plain completer rather than the action's future,
  /// so a refused or failing call cannot wedge the queue.
  Future<T> _withLock<T>(Future<T> Function() action) async {
    final previous = _lockTail;
    final completer = Completer<void>();
    _lockTail = completer.future;
    await previous;
    try {
      return await action();
    } finally {
      completer.complete();
    }
  }

  int _generationOf(String scopePath) => _generations[scopePath] ?? 0;

  void _bumpGeneration(String scopePath) {
    _generations[scopePath] = _generationOf(scopePath) + 1;
  }

  DateTime get _now => _clock().toUtc();

  Future<void> _runHook(
    ResourceStoreStage stage,
    ResourceStoreScope scope,
  ) async {
    final hook = _hook;
    if (hook == null) {
      return;
    }
    await hook(stage, scope);
  }

  /// Derives every directory for [scope], or reports why it cannot.
  ///
  /// A missing or unreadable salt fails closed before any directory is named, so
  /// an install can never invent a new `account_key`.
  Future<({_StorePaths? paths, ResourceStoreRefusal? refusal})> _resolve(
    ResourceStoreScope scope, {
    String? packageKey,
  }) async {
    final envKey = ResourceStoreKeys.tryEnvKeyOf(scope.environment);
    final roleKey = ResourceStoreKeys.tryRoleKeyOf(scope.roleId);
    if (envKey == null || roleKey == null) {
      return (paths: null, refusal: ResourceStoreRefusal.unsafeIdentifier);
    }
    final salt = await _saltSource.read();
    if (salt == null) {
      return (paths: null, refusal: ResourceStoreRefusal.missingSalt);
    }
    final accountKey = ResourceStoreKeys.tryAccountKeyOf(
      salt: salt,
      schoolId: scope.schoolId,
    );
    if (accountKey == null) {
      return (paths: null, refusal: ResourceStoreRefusal.unsafeIdentifier);
    }
    String? key;
    if (packageKey != null) {
      key = ResourceStoreKeys.tryPackageKeyOf(packageKey);
      if (key == null) {
        return (paths: null, refusal: ResourceStoreRefusal.unsafeIdentifier);
      }
    }
    final environment = _join(_root, envKey);
    final account = _join(environment, accountKey);
    final role = _join(account, roleKey);
    return (
      paths: _StorePaths(
        environment: environment,
        account: account,
        role: role,
        packageKeyDirectory: key == null ? role : _join(role, key),
      ),
      refusal: null,
    );
  }

  /// Derives the environment and account directories only, for the calls that
  /// operate on a whole account.
  Future<({_StorePaths? paths, ResourceStoreRefusal? refusal})> _resolveAccount(
    Uri environment,
    String schoolId,
  ) async {
    final envKey = ResourceStoreKeys.tryEnvKeyOf(environment);
    if (envKey == null) {
      return (paths: null, refusal: ResourceStoreRefusal.unsafeIdentifier);
    }
    final salt = await _saltSource.read();
    if (salt == null) {
      return (paths: null, refusal: ResourceStoreRefusal.missingSalt);
    }
    final accountKey = ResourceStoreKeys.tryAccountKeyOf(
      salt: salt,
      schoolId: schoolId,
    );
    if (accountKey == null) {
      return (paths: null, refusal: ResourceStoreRefusal.unsafeIdentifier);
    }
    final envPath = _join(_root, envKey);
    return (
      paths: _StorePaths(
        environment: envPath,
        account: _join(envPath, accountKey),
        role: '',
        packageKeyDirectory: '',
      ),
      refusal: null,
    );
  }

  /// The manifest's `min_app_version` and `api_compat` against this build.
  bool _isCompatible(PackageManifest manifest) {
    if (manifest.apiCompat != _contractVersion) {
      return false;
    }
    return _compareVersions(_appVersion, manifest.minAppVersion) >= 0;
  }

  /// Compares two `x.y.z` versions: negative when [a] is older than [b].
  static int _compareVersions(String a, String b) {
    final left = a.split('.').map(int.parse).toList(growable: false);
    final right = b.split('.').map(int.parse).toList(growable: false);
    for (var index = 0; index < 3; index++) {
      final difference = left[index] - right[index];
      if (difference != 0) {
        return difference;
      }
    }
    return 0;
  }

  /// The injected verifier plus both digests and the declared length.
  ///
  /// A matching digest never bypasses the verifier: it runs first and its
  /// refusal is final, so `RejectAllVerifier` rejects a stored unsigned package
  /// even when every hash agrees.
  bool _bodyIsIntact(PackageManifest manifest, List<int> bytes) {
    try {
      _verifier.verify(manifest, bytes);
    } on ResourceFailure {
      return false;
    }
    final file = manifest.singleFile;
    if (file == null || file.bytes != bytes.length) {
      return false;
    }
    final digest = sha256Hex(bytes);
    return digest == manifest.archiveSha256 && digest == file.sha256;
  }

  /// Re-runs the RD-2 validator over [bytes], returning the packaged screens.
  ResourcePackage? _parsedBody(PackageManifest manifest, List<int> bytes) {
    try {
      return PackageContent.parse(manifest: manifest, bytes: bytes);
    } on ResourceFailure {
      return null;
    }
  }
}
