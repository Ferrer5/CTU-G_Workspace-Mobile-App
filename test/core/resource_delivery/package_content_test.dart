import 'package:ctug_mobile/core/resource_delivery/package_content.dart';
import 'package:ctug_mobile/core/resource_delivery/package_manifest.dart';
import 'package:ctug_mobile/core/resource_delivery/resource_failure.dart';
import 'package:flutter_test/flutter_test.dart';

import 'resource_test_support.dart';

PackageManifest _manifest({String key = 'student.home', int version = 3}) {
  return manifestFor(
    packageDocumentBytes(key: key, version: version),
    key: key,
    version: version,
  );
}

void main() {
  group('PackageContent.parse', () {
    test('turns a valid document into validated screens', () {
      final bytes = packageDocumentBytes();
      final manifest = _manifest();

      final package = PackageContent.parse(manifest: manifest, bytes: bytes);

      expect(package.manifest, same(manifest));
      expect(package.screens, hasLength(1));
      expect(package.screens.single.id, 'home');
      expect(package.screens.single.title, 'Home');
      expect(package.screens.single.children, hasLength(2));
    });

    test('exposes an unmodifiable screen list', () {
      final package = PackageContent.parse(
        manifest: _manifest(),
        bytes: packageDocumentBytes(),
      );

      expect(() => package.screens.clear(), throwsUnsupportedError);
    });

    test('accepts the maximum of 20 screens', () {
      final screens = <Object?>[
        for (var index = 0; index < PackageContent.maxScreens; index++)
          screenJson(id: 'screen_$index'),
      ];
      final bytes = packageDocumentBytes(screens: screens);

      final package = PackageContent.parse(manifest: _manifest(), bytes: bytes);

      expect(package.screens, hasLength(PackageContent.maxScreens));
      expect(package.screens.last.id, 'screen_19');
    });

    test('rejects bytes that are not strict UTF-8', () {
      expect(
        () => PackageContent.parse(
          manifest: _manifest(),
          bytes: <int>[0xC3, 0x28],
        ),
        throwsA(
          isA<ResourceInvalidResponseFailure>().having(
            (failure) => failure.message,
            'message',
            contains('not valid UTF-8'),
          ),
        ),
      );
    });

    test('rejects bytes that are not JSON', () {
      expect(
        () => PackageContent.parse(
          manifest: _manifest(),
          bytes: 'not json'.codeUnits,
        ),
        throwsA(
          isA<ResourceInvalidResponseFailure>().having(
            (failure) => failure.message,
            'message',
            contains('not valid JSON'),
          ),
        ),
      );
    });

    test('rejects a JSON root that is not an object', () {
      expect(
        () => PackageContent.parse(
          manifest: _manifest(),
          bytes: '[1,2,3]'.codeUnits,
        ),
        throwsA(
          isA<ResourceInvalidResponseFailure>().having(
            (failure) => failure.message,
            'message',
            contains('not a JSON object'),
          ),
        ),
      );
    });

    test('rejects a document for a different package key', () {
      expect(
        () => PackageContent.parse(
          manifest: _manifest(),
          bytes: packageDocumentBytes(key: 'treasurer.fees'),
        ),
        throwsA(
          isA<ResourceInvalidResponseFailure>().having(
            (failure) => failure.message,
            'message',
            contains('does not match the manifest key and version'),
          ),
        ),
      );
    });

    test('rejects a document for a different package version', () {
      expect(
        () => PackageContent.parse(
          manifest: _manifest(),
          bytes: packageDocumentBytes(version: 4),
        ),
        throwsA(isA<ResourceInvalidResponseFailure>()),
      );
    });

    test('rejects a document without a screens key', () {
      expect(
        () => PackageContent.parse(
          manifest: _manifest(),
          bytes: '{"key":"student.home","version":3}'.codeUnits,
        ),
        throwsA(
          isA<ResourceInvalidResponseFailure>().having(
            (failure) => failure.message,
            'message',
            contains('between 1 and 20 screens'),
          ),
        ),
      );
    });

    test('rejects an empty screen list', () {
      expect(
        () => PackageContent.parse(
          manifest: _manifest(),
          bytes: packageDocumentBytes(screens: const <Object?>[]),
        ),
        throwsA(isA<ResourceInvalidResponseFailure>()),
      );
    });

    test('rejects 21 screens', () {
      final screens = <Object?>[
        for (var index = 0; index < 21; index++)
          screenJson(id: 'screen_$index'),
      ];

      expect(
        () => PackageContent.parse(
          manifest: _manifest(),
          bytes: packageDocumentBytes(screens: screens),
        ),
        throwsA(
          isA<ResourceInvalidResponseFailure>().having(
            (failure) => failure.message,
            'message',
            contains('between 1 and 20 screens'),
          ),
        ),
      );
    });

    test('rejects the whole package when one screen fails validation', () {
      final bytes = packageDocumentBytes(
        screens: <Object?>[
          screenJson(),
          screenJson(
            id: 'bad',
            children: <Object?>[
              <String, Object?>{'type': 'image'},
            ],
          ),
        ],
      );

      try {
        PackageContent.parse(manifest: _manifest(), bytes: bytes);
        fail('expected a rejection');
      } on ResourceRejectedContentFailure catch (failure) {
        expect(failure.errors, isNotEmpty);
        expect(failure.errors.first.path, startsWith(r'$.screens[1]'));
        expect(failure.errors.first.code, 'unsupported_type');
      }
    });

    test('rejects a screen whose root is not a screen node', () {
      final bytes = packageDocumentBytes(
        screens: <Object?>[
          <String, Object?>{'type': 'heading', 'text': 'not a screen'},
        ],
      );

      expect(
        () => PackageContent.parse(manifest: _manifest(), bytes: bytes),
        throwsA(
          isA<ResourceRejectedContentFailure>().having(
            (failure) => failure.errors.first.path,
            'first path',
            r'$.screens[0]',
          ),
        ),
      );
    });
  });
}
