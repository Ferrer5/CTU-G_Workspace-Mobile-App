/// Codecs for the three JSON documents the store writes, and the rules that
/// decide when they are unusable.
///
/// Every parser returns null instead of throwing, like the RD-3 manifest
/// parsers: a malformed document is an expected on-disk condition after a torn
/// write or an external edit, and the caller turns null into a quarantine. No
/// parser here reads the clock.
library;

import 'package_manifest.dart';
import 'resource_lifecycle.dart';

/// `active.json`: the authoritative pointer to one version.
final class ActivePointer {
  const ActivePointer({required this.version});

  /// The version directory this scope points at.
  final int version;

  /// Parses `{"version": n}`; null when the shape or the version is unusable.
  static ActivePointer? tryParse(Object? value) {
    if (value is! Map<String, dynamic>) {
      return null;
    }
    final version = value['version'];
    if (version is! int || version <= 0) {
      return null;
    }
    return ActivePointer(version: version);
  }

  /// The document to write.
  Map<String, Object?> toJson() => <String, Object?>{'version': version};
}

/// `state.json`: the derived lifecycle record.
///
/// It is derived, so `active.json` always wins when the two disagree. It carries
/// two kinds of bookkeeping: the lifecycle state with its two timestamps, and —
/// only while a physical delete has not finished — a `tombstone` flag that keeps
/// a revoked or deleted version unusable.
final class ScopeRecord {
  const ScopeRecord({
    required this.state,
    required this.installedAt,
    required this.lastAuthorizedAt,
    this.tombstone = false,
  });

  /// The lifecycle state this scope recorded.
  final ResourceLifecycleState state;

  /// When the active version was installed, always UTC.
  final DateTime installedAt;

  /// When the server last authorized it, always UTC. Written at install time
  /// from [installedAt] (RD-3 had just checked with the server) and moved only by
  /// `recordAuthorization`.
  final DateTime lastAuthorizedAt;

  /// True while the scope is revoked or deleted but its files could not all be
  /// removed. A tombstoned scope never loads.
  final bool tombstone;

  /// A copy with a different state, keeping the timestamps unless given.
  ScopeRecord withState(
    ResourceLifecycleState state, {
    DateTime? installedAt,
    DateTime? lastAuthorizedAt,
    bool? tombstone,
  }) {
    return ScopeRecord(
      state: state,
      installedAt: installedAt ?? this.installedAt,
      lastAuthorizedAt: lastAuthorizedAt ?? this.lastAuthorizedAt,
      tombstone: tombstone ?? this.tombstone,
    );
  }

  /// Parses `state.json`; null when the shape, the state name or either
  /// timestamp is unusable. An unparseable timestamp is never coerced to "now".
  static ScopeRecord? tryParse(Object? value) {
    if (value is! Map<String, dynamic>) {
      return null;
    }
    final state = _stateByName(value['state']);
    final installedAt = _readUtc(value['installed_at']);
    final lastAuthorizedAt = _readUtc(value['last_authorized_at']);
    final tombstone = value['tombstone'];
    if (state == null ||
        installedAt == null ||
        lastAuthorizedAt == null ||
        (tombstone != null && tombstone is! bool)) {
      return null;
    }
    return ScopeRecord(
      state: state,
      installedAt: installedAt,
      lastAuthorizedAt: lastAuthorizedAt,
      tombstone: tombstone == true,
    );
  }

  /// The document to write.
  Map<String, Object?> toJson() => <String, Object?>{
    'state': state.name,
    'installed_at': installedAt.toUtc().toIso8601String(),
    'last_authorized_at': lastAuthorizedAt.toUtc().toIso8601String(),
    'tombstone': tombstone,
  };
}

/// The manifest document, in the exact shape `PackageManifest.tryParse` reads.
///
/// The manifest is stored next to the content so a later load can re-verify
/// without a server call, and it is re-parsed on every load: the stored JSON is
/// untrusted input, never a trusted object graph. Optional keys are omitted
/// rather than written as null, and null-aware map entries keep that explicit.
Map<String, Object?> manifestToJson(PackageManifest manifest) {
  return <String, Object?>{
    'key': manifest.key,
    'version': manifest.version,
    'min_app_version': manifest.minAppVersion,
    'api_compat': manifest.apiCompat,
    'role_scope': manifest.roleScope,
    'files': <Map<String, Object?>>[
      for (final file in manifest.files)
        <String, Object?>{
          'path': file.path,
          'sha256': file.sha256,
          'bytes': file.bytes,
        },
    ],
    'archive_sha256': manifest.archiveSha256,
    'kid': ?manifest.kid,
    'signature': ?manifest.signature,
    'expires_at': manifest.expiresAt.toUtc().toIso8601String(),
  };
}

ResourceLifecycleState? _stateByName(Object? value) {
  if (value is! String) {
    return null;
  }
  for (final state in ResourceLifecycleState.values) {
    if (state.name == value) {
      return state;
    }
  }
  return null;
}

/// Accepts an explicit UTC ISO-8601 timestamp only.
DateTime? _readUtc(Object? value) {
  if (value is! String || !value.endsWith('Z')) {
    return null;
  }
  final parsed = DateTime.tryParse(value);
  if (parsed == null || !parsed.isUtc) {
    return null;
  }
  return parsed;
}
