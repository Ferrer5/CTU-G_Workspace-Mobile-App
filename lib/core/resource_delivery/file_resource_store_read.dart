part of 'file_resource_store.dart';

/// The read-back path: no network, no lock, and `lastAuthorizedAt` untouched.
extension _ReadFlow on FileResourceStore {
  Future<ResourceLoadResult> _load(
    ResourceStoreScope scope,
    String packageKey,
  ) async {
    final resolved = await _resolve(scope, packageKey: packageKey);
    final refusal = resolved.refusal;
    if (refusal != null) {
      return ResourceLoadResult.refused(refusal);
    }
    final paths = resolved.paths!;
    final record = await _readState(paths.statePath);
    if (record?.tombstone ?? false) {
      return ResourceLoadResult.refused(
        ResourceStoreRefusal.tombstoned,
        state: record!.state,
      );
    }

    final pointer = await _readActive(paths.activePath);
    if (pointer == null ||
        !await Directory(paths.versionPath(pointer.version)).exists()) {
      // Missing/malformed pointer, or a pointer to a version that is gone: the
      // scope is simply unavailable. Never guess another version.
      return ResourceLoadResult.refused(
        ResourceStoreRefusal.unavailable,
        state: record?.state,
      );
    }
    final version = pointer.version;

    // The stored manifest is untrusted input: it is re-parsed, never trusted.
    final manifestJson = await _readJson(paths.manifestPath(version));
    final manifest = manifestJson == null
        ? null
        : PackageManifest.tryParse(manifestJson);
    if (manifest == null ||
        manifest.key != packageKey ||
        manifest.version != version) {
      return _quarantine(paths, record, ResourceStoreRefusal.integrity);
    }

    final bytes = await _readBytes(paths.contentPath(version));
    if (bytes == null || !_bodyIsIntact(manifest, bytes)) {
      return _quarantine(paths, record, ResourceStoreRefusal.integrity);
    }
    final parsed = _parsedBody(manifest, bytes);
    if (parsed == null) {
      return _quarantine(paths, record, ResourceStoreRefusal.contentRejected);
    }

    final now = _now;
    if (!manifest.expiresAt.isAfter(now)) {
      return _quarantine(paths, record, ResourceStoreRefusal.expired);
    }
    if (!_isCompatible(manifest)) {
      return _quarantine(
        paths,
        record,
        ResourceStoreRefusal.incompatibleClient,
      );
    }
    final installedAt = record?.installedAt ?? now;
    if (now.isBefore(installedAt)) {
      return _quarantine(paths, record, ResourceStoreRefusal.clockRollback);
    }

    // The 30-day authorization window, applied only after manifest expiry: an
    // expired manifest always wins. Inside the window the version is ACTIVE;
    // outside it the version is STALE and renders with a banner.
    final lastAuthorizedAt = record?.lastAuthorizedAt ?? now;
    final outsideAuthorizationWindow =
        now.difference(lastAuthorizedAt) >
        resourceStoreActiveAuthorizationWindow;
    final state = outsideAuthorizationWindow
        ? ResourceLifecycleState.stale
        : ResourceLifecycleState.active;
    if (!ResourceLifecycle.canRender(state: state, loadChecksPassed: true)) {
      return ResourceLoadResult.refused(
        ResourceStoreRefusal.unavailable,
        state: state,
      );
    }

    try {
      await _writeJsonAtomic(
        paths.statePath,
        ScopeRecord(
          state: state,
          installedAt: installedAt,
          lastAuthorizedAt: lastAuthorizedAt,
          tombstone: record?.tombstone ?? false,
        ).toJson(),
      );
    } on FileSystemException {
      // state.json is derived; `recover` rebuilds it from the pointer.
    }
    return ResourceLoadResult.renderable(package: parsed, state: state);
  }

  /// Records a failed load check and refuses: nothing from that version may be
  /// drawn.
  Future<ResourceLoadResult> _quarantine(
    _StorePaths paths,
    ScopeRecord? record,
    ResourceStoreRefusal refusal,
  ) async {
    final now = _now;
    try {
      await _writeJsonAtomic(
        paths.statePath,
        ScopeRecord(
          state: ResourceLifecycleState.quarantined,
          installedAt: record?.installedAt ?? now,
          lastAuthorizedAt: record?.lastAuthorizedAt ?? now,
          tombstone: record?.tombstone ?? false,
        ).toJson(),
      );
    } on FileSystemException {
      // The refusal stands even when the record cannot be written.
    }
    return ResourceLoadResult.refused(
      refusal,
      state: ResourceLifecycleState.quarantined,
    );
  }

  Future<ResourceLifecycleState?> _statusOf(
    ResourceStoreScope scope,
    String packageKey,
  ) async {
    final resolved = await _resolve(scope, packageKey: packageKey);
    final paths = resolved.paths;
    if (paths == null) {
      return null;
    }
    return (await _readState(paths.statePath))?.state;
  }

  /// Moves `lastAuthorizedAt` to now. The only method that does.
  Future<void> _recordAuthorization(
    ResourceStoreScope scope,
    String packageKey,
  ) async {
    final resolved = await _resolve(scope, packageKey: packageKey);
    final paths = resolved.paths;
    if (paths == null) {
      return;
    }
    final record = await _readState(paths.statePath);
    if (record == null || record.tombstone) {
      return;
    }
    if (await _readActive(paths.activePath) == null) {
      return;
    }
    try {
      await _writeJsonAtomic(
        paths.statePath,
        record
            .withState(ResourceLifecycleState.active, lastAuthorizedAt: _now)
            .toJson(),
      );
    } on FileSystemException {
      // Failing to record keeps the older timestamp, which is the safe side.
    }
  }
}
