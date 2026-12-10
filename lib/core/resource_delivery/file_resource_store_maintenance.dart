part of 'file_resource_store.dart';

/// Deletion, recovery, retention and quota for [FileResourceStore].
///
/// Deletion bumps the in-memory generation, writes a tombstone and then deletes
/// (`revoke`, `deleteRole`, `deleteAccount`), so an install that is already
/// running cannot recreate what was just removed, and a physical delete that
/// fails leaves a scope that refuses to load. Logical deletion is not forensic
/// erasure: on flash storage the old blocks are not overwritten.
extension _Maintenance on FileResourceStore {
  Future<void> _revoke(ResourceStoreScope scope, String packageKey) async {
    final resolved = await _resolve(scope, packageKey: packageKey);
    final paths = resolved.paths;
    if (paths == null) {
      return;
    }
    _bumpGeneration(paths.packageKeyDirectory);
    await _tombstone(paths, ResourceLifecycleState.revoked);
    await _bestEffortDelete(paths.versionsPath);
    await _bestEffortDelete(paths.stagingPath);
    await _bestEffortDelete(paths.activePath);
  }

  Future<void> _deleteRole(ResourceStoreScope scope) async {
    final resolved = await _resolve(scope);
    final paths = resolved.paths;
    if (paths == null) {
      return;
    }
    // `packageKeyDirectory` is the role directory here.
    await _deleteScopeTree(paths);
  }

  Future<void> _deleteAccount(Uri environment, String schoolId) async {
    final resolved = await _resolveAccount(environment, schoolId);
    final paths = resolved.paths;
    if (paths == null) {
      return;
    }
    final accountPath = paths.account;
    _bumpGeneration(accountPath);
    for (final roleDirectory in await _subdirectories(accountPath)) {
      if (!_isRoleDirectory(_lastSegment(roleDirectory))) {
        continue;
      }
      await _deleteScopeTree(
        _StorePaths(
          environment: paths.environment,
          account: accountPath,
          role: roleDirectory,
          packageKeyDirectory: roleDirectory,
        ),
      );
    }
    await _bestEffortDelete(accountPath);
  }

  /// Tombstones and deletes every package key under a role directory, then the
  /// role directory itself. Idempotent: a missing tree is a no-op.
  Future<void> _deleteScopeTree(_StorePaths paths) async {
    _bumpGeneration(paths.packageKeyDirectory);
    for (final child in await _subdirectories(paths.packageKeyDirectory)) {
      final key = _lastSegment(child);
      if (ResourceStoreKeys.tryPackageKeyOf(key) == null) {
        continue;
      }
      final scopePaths = paths.child(key);
      _bumpGeneration(scopePaths.packageKeyDirectory);
      await _tombstone(scopePaths, ResourceLifecycleState.removed);
      await _bestEffortDelete(scopePaths.versionsPath);
      await _bestEffortDelete(scopePaths.stagingPath);
      await _bestEffortDelete(scopePaths.activePath);
    }
    await _bestEffortDelete(paths.packageKeyDirectory);
  }

  /// Writes a tombstone record for [paths].
  ///
  /// The tombstone is what makes a half-deleted scope unusable: if the delete
  /// below fails, the record still refuses every load. When even the tombstone
  /// cannot be written the delete still runs, and a scope with no pointer is
  /// unavailable anyway.
  Future<void> _tombstone(
    _StorePaths paths,
    ResourceLifecycleState state,
  ) async {
    final existing = await _readState(paths.statePath);
    final now = _now;
    try {
      await _writeJsonAtomic(
        paths.statePath,
        ScopeRecord(
          state: state,
          installedAt: existing?.installedAt ?? now,
          lastAuthorizedAt: existing?.lastAuthorizedAt ?? now,
          tombstone: true,
        ).toJson(),
      );
    } on FileSystemException {
      // Reported as `ioFailure` only when a call can report it; deleting is
      // idempotent, so the caller may retry.
    }
  }

  /// True for a directory named `role_<positive int>`.
  bool _isRoleDirectory(String name) {
    const prefix = 'role_';
    if (!name.startsWith(prefix)) {
      return false;
    }
    final id = int.tryParse(name.substring(prefix.length));
    return id != null && id > 0;
  }

  /// Deterministic, idempotent repair of one account's subtree.
  ///
  /// Removes `staging/` and every version directory without valid files, never
  /// activates an orphan version, and rebuilds `state.json` from `active.json`
  /// when the two disagree. It does not fully re-verify a version: that is what
  /// every load does, and `recover` must work without a usable verifier.
  Future<void> _recover(Uri environment, String schoolId) async {
    final resolved = await _resolveAccount(environment, schoolId);
    final paths = resolved.paths;
    if (paths == null) {
      return;
    }
    final accountPath = paths.account;
    for (final roleDirectory in await _subdirectories(accountPath)) {
      if (!_isRoleDirectory(_lastSegment(roleDirectory))) {
        continue;
      }
      final rolePaths = _StorePaths(
        environment: paths.environment,
        account: accountPath,
        role: roleDirectory,
        packageKeyDirectory: roleDirectory,
      );
      for (final packageDirectory in await _subdirectories(roleDirectory)) {
        final key = _lastSegment(packageDirectory);
        if (ResourceStoreKeys.tryPackageKeyOf(key) == null) {
          continue;
        }
        await _recoverScope(rolePaths.child(key));
      }
    }
  }

  Future<void> _recoverScope(_StorePaths paths) async {
    await _bestEffortDelete(paths.stagingPath);
    for (final versionDirectory in await _subdirectories(paths.versionsPath)) {
      final version = int.tryParse(_lastSegment(versionDirectory));
      if (version == null || !await _versionIsUsable(paths, version)) {
        await _bestEffortDelete(versionDirectory);
      }
    }

    final pointer = await _readActive(paths.activePath);
    if (pointer == null ||
        !await Directory(paths.versionPath(pointer.version)).exists()) {
      // No usable pointer: the scope is unavailable. An orphan version with a
      // valid digest is deliberately never promoted here.
      await _bestEffortDelete(paths.activePath);
      return;
    }

    final record = await _readState(paths.statePath);
    if (record != null && record.state != ResourceLifecycleState.removed) {
      return;
    }
    final now = _now;
    try {
      await _writeJsonAtomic(
        paths.statePath,
        ScopeRecord(
          state: ResourceLifecycleState.active,
          installedAt: record?.installedAt ?? now,
          lastAuthorizedAt: record?.lastAuthorizedAt ?? now,
        ).toJson(),
      );
    } on FileSystemException {
      // Retried by the next `recover`; loads re-derive the record anyway.
    }
  }

  /// True when a version directory holds a parseable manifest and a body whose
  /// length and SHA-256 match it.
  ///
  /// The verifier is not consulted: this is a structural check so a broken file
  /// can be deleted without a working signature scheme.
  Future<bool> _versionIsUsable(_StorePaths paths, int version) async {
    final manifestJson = await _readJson(paths.manifestPath(version));
    final manifest = manifestJson == null
        ? null
        : PackageManifest.tryParse(manifestJson);
    final bytes = await _readBytes(paths.contentPath(version));
    if (manifest == null || bytes == null || manifest.version != version) {
      return false;
    }
    final file = manifest.singleFile;
    if (file == null || file.bytes != bytes.length) {
      return false;
    }
    final digest = sha256Hex(bytes);
    return digest == manifest.archiveSha256 && digest == file.sha256;
  }

  /// Deletes the versions of this scope that are past their retention window.
  ///
  /// The age is the content file's modification time, because `state.json` holds
  /// one record per scope and not one per version.
  Future<void> _retireExpired(_StorePaths paths) async {
    final pointer = await _readActive(paths.activePath);
    final record = await _readState(paths.statePath);
    final now = _now;
    final quarantined = record?.state == ResourceLifecycleState.quarantined;
    for (final versionDirectory in await _subdirectories(paths.versionsPath)) {
      final version = int.tryParse(_lastSegment(versionDirectory));
      if (version == null) {
        continue;
      }
      if (pointer != null && pointer.version == version) {
        continue;
      }
      final age = await _ageOf(paths.contentPath(version), now);
      final window = quarantined
          ? resourceStoreQuarantinedRetention
          : resourceStorePreviousRetention;
      if (age > window) {
        await _bestEffortDelete(versionDirectory);
      }
    }
  }

  /// True when [incomingBytes] more fit under [resourceStoreQuotaBytes].
  ///
  /// Eviction never touches the `ACTIVE` version of any scope: an update that
  /// cannot fit is refused, so the interface that is rendering stays intact.
  Future<bool> _ensureQuota(int incomingVersion, int incomingBytes) async {
    var usage = await _usageBytes(_root);
    if (usage + incomingBytes <= resourceStoreQuotaBytes) {
      return true;
    }
    for (final candidate in await _evictionCandidates(incomingVersion)) {
      await _bestEffortDelete(candidate.path);
      usage -= candidate.bytes;
      if (usage + incomingBytes <= resourceStoreQuotaBytes) {
        return true;
      }
    }
    return usage + incomingBytes <= resourceStoreQuotaBytes;
  }

  /// Every evictable version in the store, in eviction order.
  Future<List<_EvictionCandidate>> _evictionCandidates(int skipVersion) async {
    final candidates = <_EvictionCandidate>[];
    for (final environment in await _subdirectories(_root)) {
      for (final account in await _subdirectories(environment)) {
        for (final role in await _subdirectories(account)) {
          if (!_isRoleDirectory(_lastSegment(role))) {
            continue;
          }
          for (final packageDirectory in await _subdirectories(role)) {
            if (ResourceStoreKeys.tryPackageKeyOf(
                  _lastSegment(packageDirectory),
                ) ==
                null) {
              continue;
            }
            candidates.addAll(
              await _candidatesFor(
                _StorePaths(
                  environment: environment,
                  account: account,
                  role: role,
                  packageKeyDirectory: packageDirectory,
                ),
                skipVersion,
              ),
            );
          }
        }
      }
    }
    candidates.sort(_compareCandidates);
    return candidates;
  }

  /// The evictable versions of one scope.
  Future<List<_EvictionCandidate>> _candidatesFor(
    _StorePaths paths,
    int skipVersion,
  ) async {
    final record = await _readState(paths.statePath);
    if (record?.tombstone ?? false) {
      return const <_EvictionCandidate>[];
    }
    final pointer = await _readActive(paths.activePath);
    final quarantined = record?.state == ResourceLifecycleState.quarantined;
    final now = _now;
    final found = <_EvictionCandidate>[];
    for (final versionDirectory in await _subdirectories(paths.versionsPath)) {
      final version = int.tryParse(_lastSegment(versionDirectory));
      if (version == null || version == skipVersion) {
        continue;
      }
      if (pointer != null && pointer.version == version) {
        continue;
      }
      final age = await _ageOf(paths.contentPath(version), now);
      final ResourceEvictionClass kind;
      if (quarantined && age > resourceStoreQuarantinedRetention) {
        kind = ResourceEvictionClass.expiredQuarantined;
      } else if (age > resourceStorePreviousRetention) {
        kind = ResourceEvictionClass.expiredPrevious;
      } else {
        kind = ResourceEvictionClass.oldestPrevious;
      }
      found.add(
        _EvictionCandidate(
          kind: kind,
          age: age,
          bytes: await _usageBytes(versionDirectory),
          path: versionDirectory,
        ),
      );
    }
    return found;
  }

  /// Eviction order first, then the oldest version first.
  int _compareCandidates(_EvictionCandidate a, _EvictionCandidate b) {
    final byClass =
        resourceStoreEvictionOrder.indexOf(a.kind) -
        resourceStoreEvictionOrder.indexOf(b.kind);
    if (byClass != 0) {
      return byClass;
    }
    return b.age.compareTo(a.age);
  }
}

/// One version directory that may be evicted, with why and how big it is.
final class _EvictionCandidate {
  const _EvictionCandidate({
    required this.kind,
    required this.age,
    required this.bytes,
    required this.path,
  });

  final ResourceEvictionClass kind;
  final Duration age;
  final int bytes;
  final String path;
}
