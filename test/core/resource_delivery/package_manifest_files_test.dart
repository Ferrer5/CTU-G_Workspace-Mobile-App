import 'package:ctug_mobile/core/resource_delivery/package_manifest.dart';
import 'package:flutter_test/flutter_test.dart';

import 'resource_test_support.dart';

Map<String, Object?> _fileEntry({
  String path = 'screens/home.json',
  String sha256 = sampleSha256,
  Object? bytes = 512,
}) {
  return <String, Object?>{'path': path, 'sha256': sha256, 'bytes': bytes};
}

void main() {
  group('PackageFileEntry.tryParse', () {
    test('accepts a relative path inside the package', () {
      final entry = PackageFileEntry.tryParse(_fileEntry());

      expect(entry, isNotNull);
      expect(entry!.path, 'screens/home.json');
      expect(entry.sha256, sampleSha256);
      expect(entry.bytes, 512);
    });

    test('accepts a nested relative path', () {
      final entry = PackageFileEntry.tryParse(_fileEntry(path: 'a/b/c.json'));

      expect(entry, isNotNull);
      expect(entry!.path, 'a/b/c.json');
    });

    test('rejects anything that is not an object', () {
      expect(PackageFileEntry.tryParse(null), isNull);
      expect(PackageFileEntry.tryParse('screens/home.json'), isNull);
      expect(PackageFileEntry.tryParse(<Object?>[]), isNull);
    });

    // Security review T17: a path must never be absolute, never use a
    // backslash, and never contain a `..` segment.
    final rejectedPaths = <String>[
      '',
      '/etc/passwd',
      r'screens\home.json',
      '..',
      '../outside.json',
      'screens/../../outside.json',
      'screens/..',
    ];

    for (final path in rejectedPaths) {
      test('rejects the path "$path"', () {
        expect(PackageFileEntry.tryParse(_fileEntry(path: path)), isNull);
      });
    }

    final invalidFields = <String, Map<String, Object?>>{
      'an uppercase sha256': _fileEntry(sha256: sampleSha256.toUpperCase()),
      'a short sha256': _fileEntry(sha256: sampleSha256.substring(1)),
      'zero bytes': _fileEntry(bytes: 0),
      'bytes over the hard cap': _fileEntry(bytes: resourceMaxPackageBytes + 1),
      'a string bytes': _fileEntry(bytes: '512'),
      'no path': withoutKey(_fileEntry(), 'path'),
      'no sha256': withoutKey(_fileEntry(), 'sha256'),
    };

    for (final entry in invalidFields.entries) {
      test('rejects ${entry.key}', () {
        expect(PackageFileEntry.tryParse(entry.value), isNull);
      });
    }
  });

  group('PackageManifest.tryParse', () {
    test('accepts a complete manifest', () {
      final manifest = PackageManifest.tryParse(manifestJson());

      expect(manifest, isNotNull);
      expect(manifest!.key, 'student.home');
      expect(manifest.version, 3);
      expect(manifest.minAppVersion, '0.3.0');
      expect(manifest.apiCompat, '1');
      expect(manifest.roleScope, <int>[7]);
      expect(manifest.archiveSha256, sampleSha256);
      expect(manifest.expiresAt, DateTime.utc(2027, 1, 5));
      expect(manifest.kid, 'key-1');
      expect(manifest.signature, isNull);
      expect(manifest.files, hasLength(1));
      expect(manifest.singleFile, isNotNull);
      expect(manifest.singleFile!.path, 'screens/home.json');
    });

    test('accepts a manifest with a signature', () {
      final manifest = PackageManifest.tryParse(
        manifestJson(signature: 'c2lnbmF0dXJl'),
      );

      expect(manifest, isNotNull);
      expect(manifest!.kid, 'key-1');
      expect(manifest.signature, 'c2lnbmF0dXJl');
    });

    test('accepts a manifest without kid', () {
      final manifest = PackageManifest.tryParse(
        withoutKey(manifestJson(), 'kid'),
      );

      expect(manifest, isNotNull);
      expect(manifest!.kid, isNull);
    });

    test('singleFile is null unless the manifest names exactly one file', () {
      final manifest = PackageManifest.tryParse(
        manifestJson(
          files: <Map<String, Object?>>[
            _fileEntry(),
            _fileEntry(path: 'screens/other.json'),
          ],
        ),
      );

      expect(manifest, isNotNull);
      expect(manifest!.files, hasLength(2));
      expect(manifest.singleFile, isNull);
    });

    test('rejects anything that is not an object', () {
      expect(PackageManifest.tryParse(null), isNull);
      expect(PackageManifest.tryParse(<Object?>[]), isNull);
    });

    final invalidBodies = <String, Map<String, Object?>>{
      'no key': withoutKey(manifestJson(), 'key'),
      'version 0': withValue(manifestJson(), 'version', 0),
      'a two-part min_app_version': withValue(
        manifestJson(),
        'min_app_version',
        '1.0',
      ),
      'a prefixed api_compat': withValue(manifestJson(), 'api_compat', 'v1'),
      'an empty role_scope': withValue(manifestJson(), 'role_scope', <int>[]),
      'a 21-item role_scope': withValue(manifestJson(), 'role_scope', <int>[
        for (var roleId = 1; roleId <= 21; roleId++) roleId,
      ]),
      'a non-integer role_scope': withValue(
        manifestJson(),
        'role_scope',
        <Object?>['7'],
      ),
      'no files': withoutKey(manifestJson(), 'files'),
      'an empty file list': withValue(manifestJson(), 'files', <Object?>[]),
      'files as an object': withValue(
        manifestJson(),
        'files',
        <String, Object?>{},
      ),
      'one malformed file entry': withValue(manifestJson(), 'files', <Object?>[
        _fileEntry(path: '../outside.json'),
      ]),
      'an uppercase archive_sha256': withValue(
        manifestJson(),
        'archive_sha256',
        sampleSha256.toUpperCase(),
      ),
      'a local expires_at': withValue(
        manifestJson(),
        'expires_at',
        '2027-01-05T00:00:00',
      ),
      'a non-string signature': withValue(manifestJson(), 'signature', 5),
    };

    for (final entry in invalidBodies.entries) {
      test('rejects ${entry.key}', () {
        expect(PackageManifest.tryParse(entry.value), isNull);
      });
    }

    test('exposes unmodifiable role_scope and files lists', () {
      final manifest = PackageManifest.tryParse(manifestJson())!;

      expect(() => manifest.roleScope.add(9), throwsUnsupportedError);
      expect(
        () => manifest.files.add(
          const PackageFileEntry(
            path: 'a.json',
            sha256: sampleSha256,
            bytes: 1,
          ),
        ),
        throwsUnsupportedError,
      );
    });
  });
}
