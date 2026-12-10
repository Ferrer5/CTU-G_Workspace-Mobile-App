part of 'file_resource_store.dart';

/// The install sequence (steps 1-8 of the RD-4 prompt).
///
/// Callers already hold the store-wide lock, so the "take the per-scope lock"
/// step is the lock this extension's caller took.
extension _InstallFlow on FileResourceStore {
  Future<ResourceInstallResult> _install(
    ResourceStoreScope scope,
    ResourcePackage package,
  ) async {
    final resolved = await _resolve(scope);
    final refusal = resolved.refusal;
    if (refusal != null) {
      return ResourceInstallResult.refused(refusal);
    }
    final paths = resolved.paths!;
    final manifest = package.manifest;
    final bytes = package.bytes;
    final version = manifest.version;

    // 1. A valid scope, and a role_scope that really contains this role. An
    // empty or invalid scope is refused even though the RD-3 parser already
    // rejects one: a PackageManifest can be constructed without the parser.
    if (manifest.roleScope.isEmpty ||
        !manifest.roleScope.contains(scope.roleId)) {
      return const ResourceInstallResult.refused(
        ResourceStoreRefusal.scopeMismatch,
      );
    }
    if (ResourceStoreKeys.tryPackageKeyOf(manifest.key) == null ||
        !ResourceStoreKeys.isValidVersion(version)) {
      return const ResourceInstallResult.refused(
        ResourceStoreRefusal.unsafeIdentifier,
      );
    }

    // 2. Expiry and app compatibility, both against the injected clock.
    final now = _now;
    if (!manifest.expiresAt.isAfter(now)) {
      return const ResourceInstallResult.refused(ResourceStoreRefusal.expired);
    }
    if (!_isCompatible(manifest)) {
      return const ResourceInstallResult.refused(
        ResourceStoreRefusal.incompatibleClient,
      );
    }
    final record = await _readState(paths.statePath);
    if (record?.tombstone ?? false) {
      return const ResourceInstallResult.refused(
        ResourceStoreRefusal.tombstoned,
      );
    }

    // 3. The lock is already held; record the generation.
    final generation = _generationOf(paths.packageKeyDirectory);
    final staging = paths.stagingPath;
    final versionDirectory = paths.versionPath(version);
    var versionCreated = false;
    var pointerSwapped = false;
    try {
      // 4. Staging, then re-verify what actually landed on the disk.
      await Directory(staging).create(recursive: true);
      await _writeBytesAtomic(_join(staging, 'content.json'), bytes);
      await _writeJsonAtomic(
        _join(staging, 'manifest.json'),
        manifestToJson(manifest),
      );
      await _runHook(ResourceStoreStage.afterStaging, scope);

      final staged = await _readBytes(_join(staging, 'content.json'));
      if (staged == null || !_sameBytes(staged, bytes)) {
        return const ResourceInstallResult.refused(
          ResourceStoreRefusal.integrity,
        );
      }
      if (!_bodyIsIntact(manifest, staged)) {
        return const ResourceInstallResult.refused(
          ResourceStoreRefusal.integrity,
        );
      }
      if (_parsedBody(manifest, staged) == null) {
        return const ResourceInstallResult.refused(
          ResourceStoreRefusal.contentRejected,
        );
      }

      // 5. Retention, quota and free space. ACTIVE is never evicted.
      await _retireExpired(paths);
      if (!await _ensureQuota(version, bytes.length)) {
        return const ResourceInstallResult.refused(
          ResourceStoreRefusal.quotaExceeded,
        );
      }
      final free = await _diskSpace.freeBytesIn(_root);
      if (free < 0 || free < requiredFreeBytesFor(bytes.length)) {
        return const ResourceInstallResult.refused(
          ResourceStoreRefusal.insufficientDisk,
        );
      }

      // 6. Immutable version directory, same filesystem, by rename.
      if (await Directory(versionDirectory).exists()) {
        final existing = await _readBytes(paths.contentPath(version));
        if (existing == null) {
          return const ResourceInstallResult.refused(
            ResourceStoreRefusal.ioFailure,
          );
        }
        if (!_sameBytes(existing, bytes)) {
          return const ResourceInstallResult.refused(
            ResourceStoreRefusal.versionCollision,
          );
        }
      } else {
        await Directory(paths.versionsPath).create(recursive: true);
        await Directory(staging).rename(versionDirectory);
        versionCreated = true;
      }
      await _bestEffortDelete(staging);

      // 7. A delete or revoke that ran meanwhile wins; our version is dropped.
      if (_generationOf(paths.packageKeyDirectory) != generation) {
        return const ResourceInstallResult.refused(
          ResourceStoreRefusal.aborted,
        );
      }
      await _runHook(ResourceStoreStage.afterVersionRename, scope);

      // 8. Pointer, then state. The previous version stays until the pointer
      // swap succeeds; RD-3 had just checked with the server, so the install
      // time is also the authorization time.
      await _writeJsonAtomic(
        paths.activePath,
        ActivePointer(version: version).toJson(),
      );
      pointerSwapped = true;
      await _runHook(ResourceStoreStage.afterPointerSwap, scope);
      await _writeJsonAtomic(
        paths.statePath,
        ScopeRecord(
          state: ResourceLifecycleState.active,
          installedAt: now,
          lastAuthorizedAt: now,
        ).toJson(),
      );
      return ResourceInstallResult.installed(
        version: version,
        state: ResourceLifecycleState.active,
      );
    } on FileSystemException {
      return const ResourceInstallResult.refused(
        ResourceStoreRefusal.ioFailure,
      );
    } finally {
      if (!pointerSwapped) {
        await _bestEffortDelete(staging);
        if (versionCreated) {
          await _bestEffortDelete(versionDirectory);
        }
      }
    }
  }
}
