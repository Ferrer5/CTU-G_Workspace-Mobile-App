import 'package:ctug_mobile/core/resource_delivery/package_manifest.dart';
import 'package:flutter_test/flutter_test.dart';

import 'resource_test_support.dart';

void main() {
  group('PackageAuthorizationCheck.tryParse', () {
    test('accepts a complete check body', () {
      final check = PackageAuthorizationCheck.tryParse(
        authorizationCheckJson(),
      );

      expect(check, isNotNull);
      expect(check!.checkedAt, DateTime.utc(2026, 12, 6, 8, 5));
      expect(check.checkedAt.isUtc, isTrue);
      expect(check.activeRoleId, 7);
      expect(check.results, hasLength(1));
      expect(
        check.results.single.status,
        PackageAuthorizationStatus.authorized,
      );
    });

    test('accepts a body without an active role', () {
      final check = PackageAuthorizationCheck.tryParse(
        withoutKey(authorizationCheckJson(), 'active_role_id'),
      );

      expect(check, isNotNull);
      expect(check!.activeRoleId, isNull);
    });

    test('maps every documented status token', () {
      final check = PackageAuthorizationCheck.tryParse(
        authorizationCheckJson(
          results: <Map<String, Object?>>[
            _result(status: 'authorized'),
            _result(
              version: 4,
              status: 'revoked',
              reason: 'permission_revoked',
            ),
            _result(version: 5, status: 'superseded'),
            _result(version: 6, status: 'incompatible'),
          ],
        ),
      );

      expect(check, isNotNull);
      expect(
        check!.results.map((result) => result.status),
        <PackageAuthorizationStatus>[
          PackageAuthorizationStatus.authorized,
          PackageAuthorizationStatus.revoked,
          PackageAuthorizationStatus.superseded,
          PackageAuthorizationStatus.incompatible,
        ],
      );
      expect(check.results[1].reason, 'permission_revoked');
    });

    test('rejects anything that is not an object', () {
      expect(PackageAuthorizationCheck.tryParse(null), isNull);
      expect(PackageAuthorizationCheck.tryParse(<Object?>[]), isNull);
    });

    final invalidBodies = <String, Map<String, Object?>>{
      'no checked_at': withoutKey(authorizationCheckJson(), 'checked_at'),
      'a local checked_at': withValue(
        authorizationCheckJson(),
        'checked_at',
        '2026-12-06T08:05:00',
      ),
      'role id 0': withValue(authorizationCheckJson(), 'active_role_id', 0),
      'no results': withoutKey(authorizationCheckJson(), 'results'),
      'results as an object': withValue(
        authorizationCheckJson(),
        'results',
        <String, Object?>{},
      ),
      'an unknown status': withValue(
        authorizationCheckJson(),
        'results',
        <Object?>[_result(status: 'expired')],
      ),
      'a result without a key': withValue(
        authorizationCheckJson(),
        'results',
        <Object?>[withoutKey(_result(), 'key')],
      ),
      'a result with version 0': withValue(
        authorizationCheckJson(),
        'results',
        <Object?>[_result(version: 0)],
      ),
      'a non-string reason': withValue(
        authorizationCheckJson(),
        'results',
        <Object?>[withValue(_result(), 'reason', 5)],
      ),
    };

    for (final entry in invalidBodies.entries) {
      test('rejects ${entry.key}', () {
        expect(PackageAuthorizationCheck.tryParse(entry.value), isNull);
      });
    }

    test('exposes an unmodifiable results list', () {
      final check = PackageAuthorizationCheck.tryParse(
        authorizationCheckJson(),
      )!;

      expect(
        () => check.results.add(
          const PackageAuthorizationResult(
            key: 'x.y',
            version: 1,
            status: PackageAuthorizationStatus.authorized,
          ),
        ),
        throwsUnsupportedError,
      );
    });
  });

  group('PackageAuthorizationCheck answers', () {
    final check = PackageAuthorizationCheck.tryParse(
      authorizationCheckJson(
        results: <Map<String, Object?>>[
          _result(),
          _result(version: 4, status: 'revoked', reason: 'permission_revoked'),
          _result(version: 5, status: 'superseded'),
          _result(version: 6, status: 'incompatible'),
        ],
      ),
    )!;

    test('isAuthorized is true only for an explicit authorized answer', () {
      expect(check.isAuthorized(key: 'student.home', version: 3), isTrue);
      expect(check.isAuthorized(key: 'student.home', version: 4), isFalse);
      expect(check.isAuthorized(key: 'student.home', version: 5), isFalse);
      expect(check.isAuthorized(key: 'student.home', version: 6), isFalse);
    });

    test('a package absent from the answer counts as not authorized', () {
      expect(check.isAuthorized(key: 'treasurer.fees', version: 1), isFalse);
      expect(check.statusOf(key: 'treasurer.fees', version: 1), isNull);
    });

    test('statusOf matches on key and version together', () {
      expect(
        check.statusOf(key: 'student.home', version: 4),
        PackageAuthorizationStatus.revoked,
      );
      expect(check.statusOf(key: 'student.home', version: 99), isNull);
    });
  });
}

Map<String, Object?> _result({
  String key = 'student.home',
  int version = 3,
  String status = 'authorized',
  String? reason,
}) {
  return <String, Object?>{
    'key': key,
    'version': version,
    'status': status,
    'reason': ?reason,
  };
}
