import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import 'package_manifest.dart';
import 'resource_failure.dart';

/// The lower-case hex SHA-256 of [bytes].
String sha256Hex(List<int> bytes) => sha256.convert(bytes).toString();

/// Proves that a package body is acceptable before any of it is parsed.
///
/// RD-3 ships no signature scheme: `MOBILE_RESOURCE_STORAGE_SPECIFICATION.md`
/// §4 leaves the scheme and the key distribution OPEN. This interface is the
/// seam where real signature verification will land, so every caller already
/// asks a verifier for permission instead of checking a hash on its own.
abstract interface class ManifestVerifier {
  /// Returns normally when the body is acceptable, and throws a
  /// [ResourceFailure] (always a [ResourceIntegrityFailure]) when it is not.
  void verify(PackageManifest manifest, List<int> bytes);
}

/// The release default: accepts nothing.
///
/// Failing closed is the only safe placeholder while the signature scheme is
/// undecided. Release builds use this verifier, so an unsigned package is
/// rejected rather than trusted.
final class RejectAllVerifier implements ManifestVerifier {
  const RejectAllVerifier();

  @override
  void verify(PackageManifest manifest, List<int> bytes) {
    throw const ResourceIntegrityFailure(
      code: 'signature_required',
      message:
          'This build accepts signed packages only, and signature '
          'verification is not implemented yet.',
    );
  }
}

/// A debug-only verifier that accepts an unsigned package when the body is
/// byte-identical to what the manifest describes.
///
/// **This is integrity, not authenticity.** It proves the bytes were not
/// corrupted or swapped along the way; it does not prove who produced them, and
/// anyone who can rewrite the manifest can make it pass. It exists so the
/// pipeline can be exercised before a signature scheme is chosen, and it must
/// never ship in a release build: constructing it outside a debug build throws
/// a [StateError].
final class DevUnsignedVerifier implements ManifestVerifier {
  /// Creates the verifier. [isDebug] is injectable so tests can cover both
  /// builds; it defaults to the real build mode.
  DevUnsignedVerifier({bool isDebug = kDebugMode}) : this._(isDebug);

  DevUnsignedVerifier._(this.isDebug) {
    if (!isDebug) {
      throw StateError(
        'DevUnsignedVerifier must not be constructed outside a debug build.',
      );
    }
  }

  /// Whether this instance was created for a debug build. Always true.
  final bool isDebug;

  @override
  void verify(PackageManifest manifest, List<int> bytes) {
    final file = manifest.singleFile;
    if (file == null) {
      throw const ResourceIntegrityFailure(
        code: 'unsupported_manifest',
        message: 'A pilot package must describe exactly one file.',
      );
    }
    if (bytes.length != file.bytes) {
      throw ResourceIntegrityFailure(
        code: 'length_mismatch',
        message:
            'The package body is ${bytes.length} bytes but the manifest '
            'declares ${file.bytes}.',
      );
    }
    final digest = sha256Hex(bytes);
    if (digest != manifest.archiveSha256 || digest != file.sha256) {
      throw const ResourceIntegrityFailure(
        code: 'hash_mismatch',
        message: 'The package body does not match the hash in the manifest.',
      );
    }
  }
}
