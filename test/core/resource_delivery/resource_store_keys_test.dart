import 'package:ctug_mobile/core/resource_delivery/resource_store_keys.dart';
import 'package:flutter_test/flutter_test.dart';

List<int> _salt(int fill) =>
    List<int>.filled(ResourceStoreKeys.installSaltLength, fill);

void main() {
  group('ResourceStoreKeys env_key', () {
    test('is the host:port the cookie prefix embeds', () {
      final uri = Uri.parse('https://resource.example.test:8443/api/v1/');
      expect(
        ResourceStoreKeys.tryEnvKeyOf(uri),
        Uri.encodeComponent('resource.example.test:8443'),
      );
    });

    test('does not distinguish scheme or base path (known limit)', () {
      final http = ResourceStoreKeys.tryEnvKeyOf(
        Uri.parse('http://a.example.test:8000/x/'),
      );
      final https = ResourceStoreKeys.tryEnvKeyOf(
        Uri.parse('https://a.example.test:8000/y/'),
      );
      expect(http, isNotNull);
      expect(http, https);
    });

    test('differs for a different port', () {
      expect(
        ResourceStoreKeys.tryEnvKeyOf(Uri.parse('https://a.test:8000/')),
        isNot(ResourceStoreKeys.tryEnvKeyOf(Uri.parse('https://a.test:8001/'))),
      );
    });

    test('refuses a URL without a host', () {
      expect(ResourceStoreKeys.tryEnvKeyOf(Uri.parse('file:///tmp/x')), isNull);
    });
  });

  group('ResourceStoreKeys account_key', () {
    test('is a hex digest that never contains the identifier', () {
      final key = ResourceStoreKeys.tryAccountKeyOf(
        salt: _salt(1),
        schoolId: 'SCH-2026-0001',
      );

      expect(key, isNotNull);
      expect(key, matches(RegExp(r'^[a-f0-9]{64}$')));
      expect(key, hasLength(64));
      expect(key!.contains('SCH'), isFalse);
    });

    test('is stable for the same salt and identifier', () {
      final first = ResourceStoreKeys.tryAccountKeyOf(
        salt: _salt(1),
        schoolId: 'SCH-1',
      );
      final second = ResourceStoreKeys.tryAccountKeyOf(
        salt: _salt(1),
        schoolId: 'SCH-1',
      );
      expect(first, second);
    });

    test('a regenerated salt cannot reuse the old directory', () {
      final oldKey = ResourceStoreKeys.tryAccountKeyOf(
        salt: _salt(1),
        schoolId: 'SCH-1',
      );
      final newKey = ResourceStoreKeys.tryAccountKeyOf(
        salt: _salt(2),
        schoolId: 'SCH-1',
      );
      expect(oldKey, isNot(newKey));
    });

    test('two accounts never share a directory', () {
      final a = ResourceStoreKeys.tryAccountKeyOf(
        salt: _salt(1),
        schoolId: 'A',
      );
      final b = ResourceStoreKeys.tryAccountKeyOf(
        salt: _salt(1),
        schoolId: 'B',
      );
      expect(a, isNot(b));
    });

    test('refuses an ill-sized salt', () {
      expect(
        ResourceStoreKeys.tryAccountKeyOf(
          salt: List<int>.filled(31, 1),
          schoolId: 'A',
        ),
        isNull,
      );
      expect(
        ResourceStoreKeys.tryAccountKeyOf(salt: const <int>[], schoolId: 'A'),
        isNull,
      );
    });

    test('refuses an implausible identifier', () {
      for (final schoolId in <String>['', ' SCH', 'SCH ', 'A\u0000B']) {
        expect(
          ResourceStoreKeys.tryAccountKeyOf(salt: _salt(1), schoolId: schoolId),
          isNull,
          reason: 'expected $schoolId to be refused',
        );
      }
      expect(
        ResourceStoreKeys.tryAccountKeyOf(salt: _salt(1), schoolId: 'x' * 129),
        isNull,
      );
    });
  });

  group('ResourceStoreKeys role_key', () {
    test('is role_<positive int>', () {
      expect(ResourceStoreKeys.tryRoleKeyOf(7), 'role_7');
      expect(ResourceStoreKeys.tryRoleKeyOf(1), 'role_1');
    });

    test('refuses zero and negatives', () {
      expect(ResourceStoreKeys.tryRoleKeyOf(0), isNull);
      expect(ResourceStoreKeys.tryRoleKeyOf(-1), isNull);
    });
  });

  group('ResourceStoreKeys package_key', () {
    test('accepts the manifest key shape', () {
      for (final key in <String>['student.home', 'a', 'a_b', 'a.b.c', '0']) {
        expect(ResourceStoreKeys.tryPackageKeyOf(key), key);
      }
    });

    test('refuses anything that could escape or collide', () {
      final rejected = <String>[
        '',
        '.',
        '..',
        '.hidden',
        'trailing.',
        'a..b',
        'A.b',
        'a/b',
        r'a\b',
        'a:b',
        'a b',
        'a*b',
        'x' * (ResourceStoreKeys.maxPackageKeyLength + 1),
      ];
      for (final key in rejected) {
        expect(
          ResourceStoreKeys.tryPackageKeyOf(key),
          isNull,
          reason: 'expected "$key" to be refused',
        );
      }
    });
  });

  group('ResourceStoreKeys versions', () {
    test('only positive integers are versions', () {
      expect(ResourceStoreKeys.isValidVersion(1), isTrue);
      expect(ResourceStoreKeys.isValidVersion(0), isFalse);
      expect(ResourceStoreKeys.isValidVersion(-3), isFalse);
    });
  });
}
