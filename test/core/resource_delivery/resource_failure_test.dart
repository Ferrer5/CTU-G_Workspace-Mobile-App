import 'package:ctug_mobile/core/resource_delivery/package_validator.dart';
import 'package:ctug_mobile/core/resource_delivery/resource_failure.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ResourceFailure', () {
    test('toString exposes the user-safe message', () {
      expect(
        const ResourceTimeoutFailure().toString(),
        'The resource request timed out.',
      );
      expect(
        const ResourceTooLargeFailure(
          limitBytes: 10,
          declaredBytes: 20,
        ).message,
        'The resource package is larger than the allowed limit.',
      );
    });

    test('every subtype is reachable through an exhaustive switch', () {
      final failures = <ResourceFailure>[
        const ResourceBackendFailure(
          statusCode: 401,
          code: 'authentication_required',
          message: 'The session has expired.',
        ),
        const ResourceNetworkFailure(),
        const ResourceTimeoutFailure(),
        const ResourceInvalidResponseFailure(),
        const ResourceTooLargeFailure(limitBytes: 10, declaredBytes: 20),
        const ResourceIntegrityFailure(code: 'hash_mismatch', message: 'bad'),
        const ResourceIncompatibleClientFailure(
          reason: 'min_app_version',
          message: 'too old',
        ),
        const ResourceRevokedFailure(key: 'student.home', version: 3),
        const ResourceNotFoundFailure(key: 'student.home', version: 3),
        ResourceRejectedContentFailure(const <PackageError>[
          PackageError(r'$.a', 'invalid_value'),
        ]),
      ];

      final labels = failures.map((failure) {
        return switch (failure) {
          ResourceBackendFailure() => 'backend',
          ResourceNetworkFailure() => 'network',
          ResourceTimeoutFailure() => 'timeout',
          ResourceInvalidResponseFailure() => 'invalid-response',
          ResourceTooLargeFailure() => 'too-large',
          ResourceIntegrityFailure() => 'integrity',
          ResourceIncompatibleClientFailure() => 'incompatible',
          ResourceRevokedFailure() => 'revoked',
          ResourceNotFoundFailure() => 'not-found',
          ResourceRejectedContentFailure() => 'rejected-content',
        };
      });

      expect(labels, <String>[
        'backend',
        'network',
        'timeout',
        'invalid-response',
        'too-large',
        'integrity',
        'incompatible',
        'revoked',
        'not-found',
        'rejected-content',
      ]);
    });

    test('backend failure keeps status, code and retry-after', () {
      const failure = ResourceBackendFailure(
        statusCode: 429,
        code: 'too_many_attempts',
        message: 'slow down',
        retryAfterSeconds: 30,
      );

      expect(failure.statusCode, 429);
      expect(failure.code, 'too_many_attempts');
      expect(failure.retryAfterSeconds, 30);
      expect(failure, isA<ResourceFailure>());
    });

    test('revoked failure keeps key, version and reason', () {
      const failure = ResourceRevokedFailure(
        key: 'treasurer.fees',
        version: 2,
        reason: 'permission_revoked',
      );

      expect(failure.key, 'treasurer.fees');
      expect(failure.version, 2);
      expect(failure.reason, 'permission_revoked');
    });

    test('rejected content refuses an empty error list', () {
      expect(
        () => ResourceRejectedContentFailure(const <PackageError>[]),
        throwsArgumentError,
      );
    });

    test('rejected content keeps an unmodifiable copy of the errors', () {
      final failure = ResourceRejectedContentFailure(const <PackageError>[
        PackageError(r'$.screens[0].text', 'too_long'),
      ]);

      expect(failure.errors, hasLength(1));
      expect(failure.errors.single.code, 'too_long');
      expect(
        () => failure.errors.add(const PackageError(r'$.x', 'invalid_value')),
        throwsUnsupportedError,
      );
    });
  });
}
