import 'package_validator.dart';

/// A failure raised while fetching, verifying or parsing a resource package.
///
/// This hierarchy is deliberately independent of `features/auth`: resource
/// delivery is core, and nothing here may reach into the auth layer
/// (`auth_failure.dart` stays the auth-only failure set).
///
/// Every subtype is `final` and the base class is `sealed`, so a caller that
/// handles resource failures can switch exhaustively and the compiler points at
/// anything new that is not handled yet.
sealed class ResourceFailure implements Exception {
  const ResourceFailure(this.message);

  /// A short, user-safe description. Never contains a URL with credentials, a
  /// cookie, or package content.
  final String message;

  @override
  String toString() => message;
}

/// The server answered with the contract's error envelope
/// `{"error": {"code": "...", "message": "..."}}`.
///
/// `401` means the session expired and the caller must surface it (the app
/// returns to sign-in); `403` is a permission or role-context refusal; `429`
/// carries [retryAfterSeconds]; `503` is the feature being unavailable.
final class ResourceBackendFailure extends ResourceFailure {
  const ResourceBackendFailure({
    required this.statusCode,
    required this.code,
    required String message,
    this.retryAfterSeconds,
  }) : super(message);

  /// The HTTP status the server returned.
  final int statusCode;

  /// The server's stable error code, for example `package_not_found`.
  final String code;

  /// Value of `Retry-After` (header or body `retry_after`), when the server
  /// sent one and it is a sane number of seconds.
  final int? retryAfterSeconds;
}

/// The server could not be reached at all.
final class ResourceNetworkFailure extends ResourceFailure {
  const ResourceNetworkFailure() : super('The resource server is unreachable.');
}

/// The request did not complete in time.
final class ResourceTimeoutFailure extends ResourceFailure {
  const ResourceTimeoutFailure() : super('The resource request timed out.');
}

/// The server answered, but not with a shape this client can use: a non-JSON
/// body, malformed JSON, a missing or malformed field, an unexpected status, or
/// a missing CSRF cookie.
final class ResourceInvalidResponseFailure extends ResourceFailure {
  const ResourceInvalidResponseFailure([
    super.message = 'The resource server returned an unexpected response.',
  ]);
}

/// A declared or received body is larger than the allowed cap.
///
/// [declaredBytes] is the `Content-Length` the server sent, or null when it
/// sent none; [limitBytes] is the cap that was exceeded.
final class ResourceTooLargeFailure extends ResourceFailure {
  const ResourceTooLargeFailure({required this.limitBytes, this.declaredBytes})
    : super('The resource package is larger than the allowed limit.');

  final int limitBytes;
  final int? declaredBytes;
}

/// Integrity verification failed. [code] is one of the fixed codes documented
/// on the type that raised it (`signature_required`, `unsupported_manifest`,
/// `length_mismatch`, `hash_mismatch`, `file_hash_mismatch`).
///
/// Integrity is not authenticity: a matching SHA-256 only proves the bytes are
/// the bytes the manifest named, never who produced them.
final class ResourceIntegrityFailure extends ResourceFailure {
  const ResourceIntegrityFailure({required this.code, required String message})
    : super(message);

  final String code;
}

/// The package cannot be used by this client. [reason] is a stable code:
/// `min_app_version`, `api_compat` or `incompatible_client` (HTTP 409).
final class ResourceIncompatibleClientFailure extends ResourceFailure {
  const ResourceIncompatibleClientFailure({
    required this.reason,
    required String message,
  }) : super(message);

  final String reason;
}

/// The server no longer authorizes this package (HTTP 410, or the package is
/// absent from an authorization check). The caller must drop it.
final class ResourceRevokedFailure extends ResourceFailure {
  const ResourceRevokedFailure({
    required this.key,
    required this.version,
    this.reason,
    String message = 'The server no longer authorizes this package.',
  }) : super(message);

  final String key;
  final int version;

  /// The server's reason, for example `permission_revoked`.
  final String? reason;
}

/// The package does not exist, or is not eligible for this account. The
/// contract uses one status for both so a client cannot enumerate packages.
final class ResourceNotFoundFailure extends ResourceFailure {
  const ResourceNotFoundFailure({
    required this.key,
    required this.version,
    String message = 'The package is not available.',
  }) : super(message);

  final String key;
  final int version;
}

/// The package content was rejected by the RD-2 validator. [errors] is never
/// empty and covers the whole document: one bad screen rejects the package.
final class ResourceRejectedContentFailure extends ResourceFailure {
  ResourceRejectedContentFailure(List<PackageError> errors)
    : errors = List.unmodifiable(errors),
      super('The resource package was rejected by the content validator.') {
    if (errors.isEmpty) {
      throw ArgumentError.value(errors, 'errors', 'must not be empty');
    }
  }

  final List<PackageError> errors;
}
