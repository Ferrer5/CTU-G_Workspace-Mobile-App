import 'package:ctug_mobile/core/resource_delivery/package_manifest.dart';
import 'package:flutter_test/flutter_test.dart';

import 'resource_test_support.dart';

void main() {
  group('BootstrapPackage.tryParse', () {
    test('accepts a complete entry, including the optional kid', () {
      final package = BootstrapPackage.tryParse(bootstrapPackageJson());

      expect(package, isNotNull);
      expect(package!.key, 'student.home');
      expect(package.version, 3);
      expect(package.minAppVersion, '0.3.0');
      expect(package.sizeBytes, 512);
      expect(package.sha256, sampleSha256);
      expect(package.expiresAt, DateTime.utc(2027, 1, 5));
      expect(package.expiresAt.isUtc, isTrue);
      expect(package.kid, 'key-1');
    });

    test('accepts an entry without kid', () {
      final package = BootstrapPackage.tryParse(
        withoutKey(bootstrapPackageJson(), 'kid'),
      );

      expect(package, isNotNull);
      expect(package!.kid, isNull);
    });

    test('rejects anything that is not an object', () {
      expect(BootstrapPackage.tryParse(null), isNull);
      expect(BootstrapPackage.tryParse(<Object?>[]), isNull);
      expect(BootstrapPackage.tryParse('student.home'), isNull);
    });

    final invalidFields = <String, Map<String, Object?>>{
      'an uppercase key': withValue(
        bootstrapPackageJson(),
        'key',
        'Student.Home',
      ),
      'an empty key': withValue(bootstrapPackageJson(), 'key', ''),
      'a 61-character key': withValue(bootstrapPackageJson(), 'key', 'a' * 61),
      'a numeric key': withValue(bootstrapPackageJson(), 'key', 3),
      'version 0': withValue(bootstrapPackageJson(), 'version', 0),
      'a negative version': withValue(bootstrapPackageJson(), 'version', -1),
      'a string version': withValue(bootstrapPackageJson(), 'version', '3'),
      'a two-part min_app_version': withValue(
        bootstrapPackageJson(),
        'min_app_version',
        '0.3',
      ),
      'a prefixed min_app_version': withValue(
        bootstrapPackageJson(),
        'min_app_version',
        'v0.3.0',
      ),
      'zero size_bytes': withValue(bootstrapPackageJson(), 'size_bytes', 0),
      'size_bytes over the hard cap': withValue(
        bootstrapPackageJson(),
        'size_bytes',
        resourceMaxPackageBytes + 1,
      ),
      'a string size_bytes': withValue(
        bootstrapPackageJson(),
        'size_bytes',
        '512',
      ),
      'an uppercase sha256': withValue(
        bootstrapPackageJson(),
        'sha256',
        sampleSha256.toUpperCase(),
      ),
      'a short sha256': withValue(
        bootstrapPackageJson(),
        'sha256',
        sampleSha256.substring(1),
      ),
      'a local expires_at': withValue(
        bootstrapPackageJson(),
        'expires_at',
        '2027-01-05T00:00:00',
      ),
      'an offset expires_at': withValue(
        bootstrapPackageJson(),
        'expires_at',
        '2027-01-05T00:00:00+08:00',
      ),
      'a non-string kid': withValue(bootstrapPackageJson(), 'kid', 5),
      'no expires_at': withoutKey(bootstrapPackageJson(), 'expires_at'),
      'no sha256': withoutKey(bootstrapPackageJson(), 'sha256'),
    };

    for (final entry in invalidFields.entries) {
      test('rejects ${entry.key}', () {
        expect(BootstrapPackage.tryParse(entry.value), isNull);
      });
    }

    test('accepts size_bytes exactly at the hard cap', () {
      final package = BootstrapPackage.tryParse(
        withValue(
          bootstrapPackageJson(),
          'size_bytes',
          resourceMaxPackageBytes,
        ),
      );

      expect(package, isNotNull);
      expect(package!.sizeBytes, resourceMaxPackageBytes);
    });

    test('accepts a 64-character lower-case sha256', () {
      final package = BootstrapPackage.tryParse(
        withValue(bootstrapPackageJson(), 'sha256', 'a' * 64),
      );

      expect(package, isNotNull);
      expect(package!.sha256, 'a' * 64);
    });
  });

  group('ResourceBootstrap.tryParse', () {
    test('accepts a complete body', () {
      final bootstrap = ResourceBootstrap.tryParse(bootstrapJson());

      expect(bootstrap, isNotNull);
      expect(bootstrap!.enabled, isTrue);
      expect(bootstrap.contractVersion, '1');
      expect(bootstrap.serverTime, DateTime.utc(2026, 12, 6, 8));
      expect(bootstrap.serverTime!.isUtc, isTrue);
      expect(bootstrap.activeRoleId, 7);
      expect(bootstrap.packages, hasLength(1));
      expect(bootstrap.packages.single.key, 'student.home');
    });

    test('accepts a body without an active role', () {
      final bootstrap = ResourceBootstrap.tryParse(
        withoutKey(bootstrapJson(), 'active_role_id'),
      );

      expect(bootstrap, isNotNull);
      expect(bootstrap!.activeRoleId, isNull);
    });

    test('accepts an empty package list', () {
      final bootstrap = ResourceBootstrap.tryParse(
        bootstrapJson(packages: const <Map<String, Object?>>[]),
      );

      expect(bootstrap, isNotNull);
      expect(bootstrap!.packages, isEmpty);
    });

    test('parses enabled: false as disabled, ignoring the other keys', () {
      final bootstrap = ResourceBootstrap.tryParse(<String, Object?>{
        'enabled': false,
        'contract_version': 42,
        'server_time': 'not a timestamp',
        'packages': 'not a list',
      });

      expect(bootstrap, isNotNull);
      expect(bootstrap!.enabled, isFalse);
      expect(bootstrap.contractVersion, isNull);
      expect(bootstrap.serverTime, isNull);
      expect(bootstrap.activeRoleId, isNull);
      expect(bootstrap.packages, isEmpty);
    });

    test('the disabled state is const and empty', () {
      const disabled = ResourceBootstrap.disabled();

      expect(disabled.enabled, isFalse);
      expect(disabled.contractVersion, isNull);
      expect(disabled.serverTime, isNull);
      expect(disabled.activeRoleId, isNull);
      expect(disabled.packages, isEmpty);
    });

    test('rejects a body that is not an object', () {
      expect(ResourceBootstrap.tryParse(null), isNull);
      expect(ResourceBootstrap.tryParse(<Object?>[]), isNull);
    });

    final invalidBodies = <String, Map<String, Object?>>{
      'no enabled flag': withoutKey(bootstrapJson(), 'enabled'),
      'a non-boolean enabled': withValue(bootstrapJson(), 'enabled', 'true'),
      'no contract_version': withoutKey(bootstrapJson(), 'contract_version'),
      'a non-numeric contract_version': withValue(
        bootstrapJson(),
        'contract_version',
        'v1',
      ),
      'no server_time': withoutKey(bootstrapJson(), 'server_time'),
      'a local server_time': withValue(
        bootstrapJson(),
        'server_time',
        '2026-12-06T08:00:00',
      ),
      'role id 0': withValue(bootstrapJson(), 'active_role_id', 0),
      'no packages': withoutKey(bootstrapJson(), 'packages'),
      'packages as an object': withValue(
        bootstrapJson(),
        'packages',
        <String, Object?>{},
      ),
      'one malformed package': withValue(bootstrapJson(), 'packages', <Object?>[
        withValue(bootstrapPackageJson(), 'version', 0),
      ]),
    };

    for (final entry in invalidBodies.entries) {
      test('rejects ${entry.key}', () {
        expect(ResourceBootstrap.tryParse(entry.value), isNull);
      });
    }
  });
}
