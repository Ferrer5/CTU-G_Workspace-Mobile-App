/// Models and strict parsers for the three JSON payloads of the pilot package
/// contract (`docs/reference/server-proposals/MOBILE_RESOURCE_PACKAGE_API_CONTRACT.md`
/// §5, §7 and §9).
///
/// Every parser follows the `RoleContext.tryParse` convention: it returns null
/// when any rule is broken instead of throwing, and the API client turns null
/// into `ResourceInvalidResponseFailure`. Unknown extra keys are ignored on
/// purpose: they are forward-compatible additions and, once signatures exist,
/// they are covered by the signature over the body.
library;

/// Hard cap for one package, in bytes (contract §11 "size abuse").
const int resourceMaxPackageBytes = 16 * 1024 * 1024;

/// Longest allowed package key (`^[a-z0-9_.]{1,60}$`).
const int resourceMaxKeyLength = 60;

/// Largest number of entries one authorization check may request (contract §9).
const int resourceMaxAuthorizationCheckItems = 20;

final RegExp _keyPattern = RegExp(r'^[a-z0-9_.]{1,60}$');
final RegExp _sha256Pattern = RegExp(r'^[a-f0-9]{64}$');
final RegExp _appVersionPattern = RegExp(r'^\d+\.\d+\.\d+$');
final RegExp _apiCompatPattern = RegExp(r'^\d+$');

/// One package offered in the bootstrap payload (contract §5).
final class BootstrapPackage {
  const BootstrapPackage({
    required this.key,
    required this.version,
    required this.minAppVersion,
    required this.sizeBytes,
    required this.sha256,
    required this.expiresAt,
    this.kid,
  });

  /// Package identifier, `^[a-z0-9_.]{1,60}$`.
  final String key;

  /// Positive, monotonically increasing package version.
  final int version;

  /// Lowest app version that may use the package, `^\d+\.\d+\.\d+$`.
  final String minAppVersion;

  /// Exact content size in bytes, from 1 to [resourceMaxPackageBytes].
  final int sizeBytes;

  /// Lower-case hex SHA-256 of the content bytes.
  final String sha256;

  /// Expiry, always UTC.
  final DateTime expiresAt;

  /// Optional signing key id. Parsed but not used until signatures exist.
  final String? kid;

  /// Parses one package entry, or returns null when any rule is broken.
  static BootstrapPackage? tryParse(Object? value) {
    if (value is! Map<String, dynamic>) {
      return null;
    }
    final key = _readKey(value['key']);
    final version = _readPositiveInt(value['version']);
    final minAppVersion = _readPattern(
      value['min_app_version'],
      _appVersionPattern,
    );
    final sizeBytes = _readSizeBytes(value['size_bytes']);
    final sha256 = _readPattern(value['sha256'], _sha256Pattern);
    final expiresAt = _readUtcTimestamp(value['expires_at']);
    final kid = _readOptionalString(value['kid']);
    if (key == null ||
        version == null ||
        minAppVersion == null ||
        sizeBytes == null ||
        sha256 == null ||
        expiresAt == null ||
        !kid.valid) {
      return null;
    }
    return BootstrapPackage(
      key: key,
      version: version,
      minAppVersion: minAppVersion,
      sizeBytes: sizeBytes,
      sha256: sha256,
      expiresAt: expiresAt,
      kid: kid.value,
    );
  }
}

/// The bootstrap response (contract §5), which also carries the package list
/// (RD-0 consolidation option B — RD-3 has no separate "available packages"
/// call).
final class ResourceBootstrap {
  const ResourceBootstrap({
    required this.enabled,
    required this.contractVersion,
    required this.serverTime,
    required this.activeRoleId,
    required this.packages,
  });

  /// The "feature off" result: `enabled: false`, or HTTP 503
  /// `resources_unavailable` when fetching the bootstrap.
  ///
  /// This is a normal outcome, not an error: the app simply has no resource
  /// delivery.
  const ResourceBootstrap.disabled()
    : enabled = false,
      contractVersion = null,
      serverTime = null,
      activeRoleId = null,
      packages = const <BootstrapPackage>[];

  /// Whether resource delivery is available for this account.
  final bool enabled;

  /// The server's contract version, `^\d+$`. Null when disabled.
  final String? contractVersion;

  /// The server's clock at response time, always UTC. Null when disabled.
  ///
  /// Expiry decisions use this, never the device clock.
  final DateTime? serverTime;

  /// The server's active role id, when it has selected one.
  final int? activeRoleId;

  /// The packages the server offers for this account and role.
  final List<BootstrapPackage> packages;

  /// Parses the bootstrap body, or returns null when it is malformed.
  ///
  /// A body with `enabled: false` parses to [ResourceBootstrap.disabled] and
  /// its other keys are ignored.
  static ResourceBootstrap? tryParse(Object? value) {
    if (value is! Map<String, dynamic>) {
      return null;
    }
    final enabled = value['enabled'];
    if (enabled is! bool) {
      return null;
    }
    if (!enabled) {
      return const ResourceBootstrap.disabled();
    }
    final contractVersion = _readPattern(
      value['contract_version'],
      _apiCompatPattern,
    );
    final serverTime = _readUtcTimestamp(value['server_time']);
    final rawRoleId = value['active_role_id'];
    final activeRoleId = rawRoleId == null ? null : _readPositiveInt(rawRoleId);
    final rawPackages = value['packages'];
    if (contractVersion == null ||
        serverTime == null ||
        (rawRoleId != null && activeRoleId == null) ||
        rawPackages is! List) {
      return null;
    }
    final packages = <BootstrapPackage>[];
    for (final rawPackage in rawPackages) {
      final package = BootstrapPackage.tryParse(rawPackage);
      if (package == null) {
        return null;
      }
      packages.add(package);
    }
    return ResourceBootstrap(
      enabled: true,
      contractVersion: contractVersion,
      serverTime: serverTime,
      activeRoleId: activeRoleId,
      packages: List.unmodifiable(packages),
    );
  }
}

/// One file entry of a manifest (contract §7). The pilot package has exactly
/// one: the JSON document that is the whole content body.
final class PackageFileEntry {
  const PackageFileEntry({
    required this.path,
    required this.sha256,
    required this.bytes,
  });

  /// Relative path inside the package. Never absolute, never escaping.
  final String path;

  /// Lower-case hex SHA-256 of the file bytes.
  final String sha256;

  /// Exact file size in bytes.
  final int bytes;

  /// Parses one file entry, or returns null when any rule is broken.
  ///
  /// The path rules are the ZIP-slip guard of security review T17 applied to
  /// the pilot: non-empty, no leading `/`, no `\`, and no `..` segment.
  static PackageFileEntry? tryParse(Object? value) {
    if (value is! Map<String, dynamic>) {
      return null;
    }
    final path = _readPath(value['path']);
    final sha256 = _readPattern(value['sha256'], _sha256Pattern);
    final bytes = _readSizeBytes(value['bytes']);
    if (path == null || sha256 == null || bytes == null) {
      return null;
    }
    return PackageFileEntry(path: path, sha256: sha256, bytes: bytes);
  }
}

/// The package manifest (contract §7).
final class PackageManifest {
  const PackageManifest({
    required this.key,
    required this.version,
    required this.minAppVersion,
    required this.apiCompat,
    required this.roleScope,
    required this.files,
    required this.archiveSha256,
    required this.expiresAt,
    this.kid,
    this.signature,
  });

  /// Package identifier, `^[a-z0-9_.]{1,60}$`.
  final String key;

  /// Positive package version.
  final int version;

  /// Lowest app version that may use the package, `^\d+\.\d+\.\d+$`.
  final String minAppVersion;

  /// Contract version the package was built for, `^\d+$`.
  final String apiCompat;

  /// Role ids the package is offered to, 1 to 20 positive ids.
  final List<int> roleScope;

  /// File entries; the pilot has exactly one.
  final List<PackageFileEntry> files;

  /// Lower-case hex SHA-256 of the exact content response body.
  final String archiveSha256;

  /// Expiry, always UTC.
  final DateTime expiresAt;

  /// Optional signing key id. Parsed, unused until signatures exist.
  final String? kid;

  /// Optional detached signature. Parsed, unused until signatures exist.
  final String? signature;

  /// The single file entry of a pilot package, or null when the manifest does
  /// not have exactly one entry.
  PackageFileEntry? get singleFile => files.length == 1 ? files.first : null;

  /// Parses the manifest body, or returns null when any rule is broken.
  static PackageManifest? tryParse(Object? value) {
    if (value is! Map<String, dynamic>) {
      return null;
    }
    final key = _readKey(value['key']);
    final version = _readPositiveInt(value['version']);
    final minAppVersion = _readPattern(
      value['min_app_version'],
      _appVersionPattern,
    );
    final apiCompat = _readPattern(value['api_compat'], _apiCompatPattern);
    final roleScope = _readRoleScope(value['role_scope']);
    final rawFiles = value['files'];
    final archiveSha256 = _readPattern(value['archive_sha256'], _sha256Pattern);
    final expiresAt = _readUtcTimestamp(value['expires_at']);
    final kid = _readOptionalString(value['kid']);
    final signature = _readOptionalString(value['signature']);
    if (key == null ||
        version == null ||
        minAppVersion == null ||
        apiCompat == null ||
        roleScope == null ||
        rawFiles is! List ||
        rawFiles.isEmpty ||
        archiveSha256 == null ||
        expiresAt == null ||
        !kid.valid ||
        !signature.valid) {
      return null;
    }
    final files = <PackageFileEntry>[];
    for (final rawFile in rawFiles) {
      final file = PackageFileEntry.tryParse(rawFile);
      if (file == null) {
        return null;
      }
      files.add(file);
    }
    return PackageManifest(
      key: key,
      version: version,
      minAppVersion: minAppVersion,
      apiCompat: apiCompat,
      roleScope: List.unmodifiable(roleScope),
      files: List.unmodifiable(files),
      archiveSha256: archiveSha256,
      expiresAt: expiresAt,
      kid: kid.value,
      signature: signature.value,
    );
  }
}

/// The server's decision for one package in an authorization check (contract
/// §9).
enum PackageAuthorizationStatus {
  /// Still authorized.
  authorized,

  /// No longer authorized; the client must drop the package.
  revoked,

  /// A newer version replaced it.
  superseded,

  /// The package cannot be used by this client version.
  incompatible,
}

/// One result entry of an authorization check (contract §9).
final class PackageAuthorizationResult {
  const PackageAuthorizationResult({
    required this.key,
    required this.version,
    required this.status,
    this.reason,
  });

  /// Package identifier.
  final String key;

  /// Package version the server answered about.
  final int version;

  /// The server's decision.
  final PackageAuthorizationStatus status;

  /// Optional server reason, for example `permission_revoked`.
  final String? reason;

  static PackageAuthorizationStatus? _readStatus(Object? value) {
    return switch (value) {
      'authorized' => PackageAuthorizationStatus.authorized,
      'revoked' => PackageAuthorizationStatus.revoked,
      'superseded' => PackageAuthorizationStatus.superseded,
      'incompatible' => PackageAuthorizationStatus.incompatible,
      _ => null,
    };
  }

  /// Parses one result, or returns null when any rule is broken.
  static PackageAuthorizationResult? tryParse(Object? value) {
    if (value is! Map<String, dynamic>) {
      return null;
    }
    final key = _readKey(value['key']);
    final version = _readPositiveInt(value['version']);
    final status = _readStatus(value['status']);
    final reason = _readOptionalString(value['reason']);
    if (key == null || version == null || status == null || !reason.valid) {
      return null;
    }
    return PackageAuthorizationResult(
      key: key,
      version: version,
      status: status,
      reason: reason.value,
    );
  }
}

/// The authorization check response (contract §9).
///
/// The RD-0 revocation rule is implemented by [isAuthorized]: a package that is
/// absent from [results] counts as revoked, never as authorized.
final class PackageAuthorizationCheck {
  PackageAuthorizationCheck({
    required this.checkedAt,
    required this.activeRoleId,
    required List<PackageAuthorizationResult> results,
  }) : results = List.unmodifiable(results);

  /// When the server made the decision, always UTC. Never the device clock.
  final DateTime checkedAt;

  /// The server's active role id, when it has selected one.
  final int? activeRoleId;

  /// One entry per requested package the server answered about.
  final List<PackageAuthorizationResult> results;

  /// The status the server reported for one package, or null when the package
  /// is absent from [results].
  PackageAuthorizationStatus? statusOf({
    required String key,
    required int version,
  }) {
    for (final result in results) {
      if (result.key == key && result.version == version) {
        return result.status;
      }
    }
    return null;
  }

  /// True only when the server explicitly said `authorized`.
  ///
  /// A missing result is false, per the RD-0 rule "any package not present in
  /// `results` is treated as revoked".
  bool isAuthorized({required String key, required int version}) =>
      statusOf(key: key, version: version) ==
      PackageAuthorizationStatus.authorized;

  /// Parses the check response, or returns null when any rule is broken.
  static PackageAuthorizationCheck? tryParse(Object? value) {
    if (value is! Map<String, dynamic>) {
      return null;
    }
    final checkedAt = _readUtcTimestamp(value['checked_at']);
    final rawRoleId = value['active_role_id'];
    final activeRoleId = rawRoleId == null ? null : _readPositiveInt(rawRoleId);
    final rawResults = value['results'];
    if (checkedAt == null ||
        (rawRoleId != null && activeRoleId == null) ||
        rawResults is! List) {
      return null;
    }
    final results = <PackageAuthorizationResult>[];
    for (final rawResult in rawResults) {
      final result = PackageAuthorizationResult.tryParse(rawResult);
      if (result == null) {
        return null;
      }
      results.add(result);
    }
    return PackageAuthorizationCheck(
      checkedAt: checkedAt,
      activeRoleId: activeRoleId,
      results: results,
    );
  }
}

String? _readKey(Object? value) => _readPattern(value, _keyPattern);

String? _readPattern(Object? value, RegExp pattern) {
  if (value is! String || !pattern.hasMatch(value)) {
    return null;
  }
  return value;
}

int? _readPositiveInt(Object? value) {
  if (value is! int || value <= 0) {
    return null;
  }
  return value;
}

int? _readSizeBytes(Object? value) {
  if (value is! int || value <= 0 || value > resourceMaxPackageBytes) {
    return null;
  }
  return value;
}

/// Accepts an ISO-8601 timestamp only when it is explicitly UTC (`Z`), never a
/// bare local time and never an offset form.
DateTime? _readUtcTimestamp(Object? value) {
  if (value is! String || !value.endsWith('Z')) {
    return null;
  }
  final parsed = DateTime.tryParse(value);
  if (parsed == null || !parsed.isUtc) {
    return null;
  }
  return parsed;
}

/// Reads an optional string field.
///
/// `valid` is false only when the key is present but is not a string; an absent
/// key is valid and yields a null value. That distinction is why the result is a
/// record instead of a nullable string: "absent" must not be confused with
/// "present and wrong", and null is a legal absent sentinel everywhere else in
/// this file.
({String? value, bool valid}) _readOptionalString(Object? value) {
  if (value == null) {
    return (value: null, valid: true);
  }
  if (value is! String) {
    return (value: null, valid: false);
  }
  return (value: value, valid: true);
}

String? _readPath(Object? value) {
  if (value is! String || value.isEmpty) {
    return null;
  }
  if (value.startsWith('/') ||
      value.contains(r'\') ||
      value == '..' ||
      value.startsWith('../') ||
      value.contains('/../') ||
      value.endsWith('/..')) {
    return null;
  }
  return value;
}

List<int>? _readRoleScope(Object? value) {
  if (value is! List || value.isEmpty || value.length > 20) {
    return null;
  }
  final roleIds = <int>[];
  for (final entry in value) {
    final roleId = _readPositiveInt(entry);
    if (roleId == null) {
      return null;
    }
    roleIds.add(roleId);
  }
  return roleIds;
}
