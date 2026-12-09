import 'package_content.dart';
import 'package_integrity.dart';
import 'package_manifest.dart';
import 'resource_api_client.dart';
import 'resource_failure.dart';

/// Fetches one resource package end to end: bootstrap, manifest, content,
/// integrity verification, content validation.
///
/// RD-3 keeps everything in memory. It writes no package, caches nothing and
/// retries nothing: one attempt per stage, and the failure is the caller's to
/// handle.
///
/// Eligibility is the **server's** decision
/// (`MOBILE_RESOURCE_ARCHITECTURE_SPECIFICATION.md` §5). This service never
/// selects by role name, never guesses, and never treats a package as a
/// capability: it asks the server what it offers, then refuses anything
/// expired, incompatible or not intact.
final class ResourceDeliveryService {
  ResourceDeliveryService({
    required this.client,
    required this.verifier,
    required this.appVersion,
    this.supportedContractVersion = '1',
  }) {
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

  /// The transport for the four resource endpoints.
  final ResourceApiClient client;

  /// The gate every package body must pass before it is parsed.
  ///
  /// Release builds inject `RejectAllVerifier`; debug builds may inject
  /// `DevUnsignedVerifier` until a signature scheme is decided.
  final ManifestVerifier verifier;

  /// The app version compared against a package's `min_app_version`, `x.y.z`.
  ///
  /// RD-3 adds no dependency (`package_info_plus` is still PROPOSED), so the
  /// value is injected by the composition root rather than read at runtime.
  final String appVersion;

  /// The `contract_version` this build understands.
  final String supportedContractVersion;

  /// Fetches, verifies and validates the package [key], or returns null when
  /// the server offers no package with that key.
  ///
  /// Null is a normal answer: the feature is off (`enabled: false`, HTTP 503),
  /// or the account and role are not eligible for that package. Everything else
  /// throws a [ResourceFailure].
  Future<ResourcePackage?> load({required String key}) async {
    final bootstrap = await client.fetchBootstrap();
    if (!bootstrap.enabled) {
      return null;
    }
    if (bootstrap.contractVersion != supportedContractVersion) {
      throw ResourceIncompatibleClientFailure(
        reason: 'api_compat',
        message:
            'The server speaks resource contract version '
            '${bootstrap.contractVersion}, but this build speaks '
            '$supportedContractVersion.',
      );
    }
    final offered = _offeredPackage(bootstrap, key);
    if (offered == null) {
      return null;
    }
    // An enabled bootstrap always carries a server time; the parser guarantees
    // it, and this guard keeps the compiler happy about the nullable field.
    final serverTime = bootstrap.serverTime;
    if (serverTime == null) {
      throw const ResourceInvalidResponseFailure();
    }
    _ensureNotExpired(
      expiresAt: offered.expiresAt,
      serverTime: serverTime,
      key: key,
      version: offered.version,
    );
    _ensureAppVersion(
      offered.minAppVersion,
      key: key,
      version: offered.version,
    );

    final manifest = await client.fetchManifest(
      key: key,
      version: offered.version,
    );
    if (manifest.archiveSha256 != offered.sha256) {
      throw const ResourceIntegrityFailure(
        code: 'hash_mismatch',
        message:
            'The manifest does not describe the package the bootstrap '
            'offered.',
      );
    }
    _ensureNotExpired(
      expiresAt: manifest.expiresAt,
      serverTime: serverTime,
      key: manifest.key,
      version: manifest.version,
    );

    final bytes = await client.fetchContent(
      key: manifest.key,
      version: manifest.version,
      maxBytes: _contentLimit(manifest),
    );
    verifier.verify(manifest, bytes);
    return PackageContent.parse(manifest: manifest, bytes: bytes);
  }

  /// Asks the server whether the named packages are still authorized.
  ///
  /// A package absent from the answer counts as revoked, never as authorized
  /// (`PackageAuthorizationCheck.isAuthorized`).
  Future<PackageAuthorizationCheck> checkAuthorization({
    required List<PackageVersionRef> packages,
  }) => client.checkAuthorization(packages: packages);

  /// Closes the underlying transports.
  void close() => client.close();

  /// The byte cap for the content request: `min(manifest bytes, 16 MB)`.
  ///
  /// The manifest's declared file sizes are the smallest bound the server itself
  /// stated, and the hard cap stops a manifest that lies from turning into an
  /// unbounded download.
  static int _contentLimit(PackageManifest manifest) {
    final declared = manifest.files.fold<int>(
      0,
      (total, file) => total + file.bytes,
    );
    return declared < resourceMaxPackageBytes
        ? declared
        : resourceMaxPackageBytes;
  }

  /// The package the bootstrap offers for [key], preferring the highest version
  /// when the server lists more than one.
  static BootstrapPackage? _offeredPackage(
    ResourceBootstrap bootstrap,
    String key,
  ) {
    BootstrapPackage? best;
    for (final package in bootstrap.packages) {
      if (package.key != key) {
        continue;
      }
      if (best == null || package.version > best.version) {
        best = package;
      }
    }
    return best;
  }

  /// Expiry is decided against the server's clock, never the device clock.
  static void _ensureNotExpired({
    required DateTime expiresAt,
    required DateTime serverTime,
    required String key,
    required int version,
  }) {
    if (expiresAt.isAfter(serverTime)) {
      return;
    }
    throw ResourceRevokedFailure(
      key: key,
      version: version,
      reason: 'expired',
      message: 'The package expired before it could be used.',
    );
  }

  void _ensureAppVersion(
    String minAppVersion, {
    required String key,
    required int version,
  }) {
    if (_compareVersions(appVersion, minAppVersion) >= 0) {
      return;
    }
    throw ResourceIncompatibleClientFailure(
      reason: 'min_app_version',
      message:
          'The package needs app version $minAppVersion and this build is '
          '$appVersion.',
    );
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
}
