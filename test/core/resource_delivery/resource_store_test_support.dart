import 'dart:async';
import 'dart:io';

import 'package:ctug_mobile/core/resource_delivery/file_resource_store.dart';
import 'package:ctug_mobile/core/resource_delivery/install_salt.dart';
import 'package:ctug_mobile/core/resource_delivery/package_content.dart';
import 'package:ctug_mobile/core/resource_delivery/package_integrity.dart';
import 'package:ctug_mobile/core/resource_delivery/package_manifest.dart';
import 'package:ctug_mobile/core/resource_delivery/resource_store.dart';
import 'package:ctug_mobile/core/resource_delivery/resource_store_keys.dart';
import 'package:ctug_mobile/core/resource_delivery/resource_store_policy.dart';
import 'package:flutter_test/flutter_test.dart';

import 'resource_test_support.dart';

/// The fixed instant every store test starts from. Never the real clock.
final DateTime testNow = DateTime.utc(2026, 12, 10, 8);

/// A clock the test moves by hand.
final class FakeClock {
  FakeClock([DateTime? start]) : _now = start ?? testNow;

  DateTime _now;

  DateTime call() => _now;

  void advance(Duration by) => _now = _now.add(by);
}

/// Free space the test declares, in bytes.
final class FakeDiskSpace implements DiskSpaceProvider {
  FakeDiskSpace([this.freeBytes = 1 << 30]);

  int freeBytes;

  /// Every directory the store asked about, so a test can prove it measured.
  final asked = <String>[];

  @override
  Future<int> freeBytesIn(String directoryPath) async {
    asked.add(directoryPath);
    return freeBytes;
  }
}

/// A salt the test controls. Null models an unprovisioned install.
final class FakeSaltSource implements InstallSaltSource {
  FakeSaltSource([List<int>? salt])
    : salt = salt ?? List<int>.filled(ResourceStoreKeys.installSaltLength, 7);

  List<int>? salt;

  @override
  Future<List<int>?> read() async => salt;
}

/// Signals that a hook stage was reached.
final class ReachedStage {
  final Completer<void> _completer = Completer<void>();

  bool get isComplete => _completer.isCompleted;

  void complete() {
    if (!_completer.isCompleted) {
      _completer.complete();
    }
  }

  Future<void> get future => _completer.future;
}

/// A hook that pauses the install at one stage until the test releases it.
final class PausingHook {
  PausingHook([this.stage = ResourceStoreStage.afterVersionRename]);

  final ResourceStoreStage stage;

  /// Completed when the install reaches [stage].
  final ReachedStage reached = ReachedStage();

  final Completer<void> _release = Completer<void>();

  Future<void> call(
    ResourceStoreStage current,
    ResourceStoreScope scope,
  ) async {
    if (current != stage) {
      return;
    }
    reached.complete();
    await _release.future;
  }

  void release() {
    if (!_release.isCompleted) {
      _release.complete();
    }
  }
}

/// A package whose manifest and bytes agree, built without the RD-3 parsers.
ResourcePackage packageFor({
  String key = 'student.home',
  int version = 3,
  List<int>? bytes,
  List<int> roleScope = const <int>[7],
  String minAppVersion = '0.3.0',
  String apiCompat = '1',
  DateTime? expiresAt,
}) {
  final body = bytes ?? packageDocumentBytes(key: key, version: version);
  final digest = sha256Hex(body);
  final manifest = PackageManifest(
    key: key,
    version: version,
    minAppVersion: minAppVersion,
    apiCompat: apiCompat,
    roleScope: roleScope,
    files: <PackageFileEntry>[
      PackageFileEntry(
        path: 'screens/home.json',
        sha256: digest,
        bytes: body.length,
      ),
    ],
    archiveSha256: digest,
    expiresAt: expiresAt ?? DateTime.utc(2027, 1, 5),
  );
  return PackageContent.parse(manifest: manifest, bytes: body);
}

/// A store over a throwaway directory, with every seam faked.
final class StoreHarness {
  StoreHarness._({
    required this.root,
    required this.store,
    required this.clock,
    required this.disk,
    required this.salt,
  });

  /// Creates the temp root and the store.
  ///
  /// A temp directory cannot prove anything about a real device: it has no
  /// keystore, no backup, no power loss and no measured free space.
  static Future<StoreHarness> create({
    ManifestVerifier? verifier,
    DateTime? now,
    int freeBytes = 1 << 30,
    List<int>? salt,
    String appVersion = '0.3.0',
    String supportedContractVersion = '1',
    Future<void> Function(ResourceStoreStage, ResourceStoreScope)? hook,
  }) async {
    final root = await Directory.systemTemp.createTemp('ctug_rd4_');
    final clock = FakeClock(now);
    final disk = FakeDiskSpace(freeBytes);
    final saltSource = FakeSaltSource(salt);
    final store = FileResourceStore(
      rootDirectory: root.path,
      verifier: verifier ?? DevUnsignedVerifier(isDebug: true),
      diskSpace: disk,
      saltSource: saltSource,
      clock: clock.call,
      appVersion: appVersion,
      supportedContractVersion: supportedContractVersion,
      hook: hook,
    );
    addTearDown(() async {
      if (await root.exists()) {
        await root.delete(recursive: true);
      }
    });
    return StoreHarness._(
      root: root,
      store: store,
      clock: clock,
      disk: disk,
      salt: saltSource,
    );
  }

  final Directory root;
  final FileResourceStore store;
  final FakeClock clock;
  final FakeDiskSpace disk;
  final FakeSaltSource salt;

  /// A scope in this harness's environment.
  ResourceStoreScope scope({
    String schoolId = 'SCH-2026-0001',
    int roleId = 7,
    String baseUrl = 'https://resource.example.test/api/v1/',
  }) {
    return ResourceStoreScope(
      environment: Uri.parse(baseUrl),
      schoolId: schoolId,
      roleId: roleId,
    );
  }

  /// The account directory name the store derives for [scope].
  String accountKeyOf(ResourceStoreScope scope) {
    final key = ResourceStoreKeys.tryAccountKeyOf(
      salt: salt.salt!,
      schoolId: scope.schoolId,
    );
    expect(key, isNotNull, reason: 'the fake salt must be usable');
    return key!;
  }

  /// `.../role_<n>/<package_key>` for [scope].
  String packageDirectory(ResourceStoreScope scope, String packageKey) {
    final envKey = ResourceStoreKeys.tryEnvKeyOf(scope.environment)!;
    final roleKey = ResourceStoreKeys.tryRoleKeyOf(scope.roleId)!;
    return '${root.path}/$envKey/${accountKeyOf(scope)}/$roleKey/$packageKey';
  }

  /// The environment directory for [environment].
  String environmentDirectory(Uri environment) =>
      '${root.path}/${ResourceStoreKeys.tryEnvKeyOf(environment)!}';

  /// The account directory for [scope].
  String accountDirectory(ResourceStoreScope scope) =>
      '${environmentDirectory(scope.environment)}/${accountKeyOf(scope)}';

  Future<bool> exists(String path) => Directory(path).exists();

  Future<bool> fileExists(String path) => File(path).exists();

  /// A stable byte list for a document body, so a test can mutate its own copy.
  List<int> bodyFor({String key = 'student.home', int version = 3}) =>
      packageDocumentBytes(key: key, version: version);
}
