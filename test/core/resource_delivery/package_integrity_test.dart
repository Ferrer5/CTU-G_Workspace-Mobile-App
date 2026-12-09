import 'dart:convert';

import 'package:ctug_mobile/core/resource_delivery/package_integrity.dart';
import 'package:ctug_mobile/core/resource_delivery/package_manifest.dart';
import 'package:ctug_mobile/core/resource_delivery/resource_failure.dart';
import 'package:flutter_test/flutter_test.dart';

import 'resource_test_support.dart';

Matcher _integrityFailure(String code) {
  return isA<ResourceIntegrityFailure>().having(
    (failure) => failure.code,
    'code',
    code,
  );
}

PackageManifest _manifestWith({
  required List<PackageFileEntry> files,
  required String archiveSha256,
}) {
  return PackageManifest(
    key: 'student.home',
    version: 3,
    minAppVersion: '0.3.0',
    apiCompat: '1',
    roleScope: const <int>[7],
    files: files,
    archiveSha256: archiveSha256,
    expiresAt: DateTime.utc(2027, 1, 5),
  );
}

void main() {
  final body = packageDocumentBytes();
  final digest = sha256Hex(body);

  group('sha256Hex', () {
    test('matches the published SHA-256 test vector', () {
      expect(
        sha256Hex(utf8.encode('abc')),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
    });

    test('returns lower-case hex of the right length', () {
      expect(digest, hasLength(64));
      expect(digest, digest.toLowerCase());
    });
  });

  group('RejectAllVerifier', () {
    test('rejects a perfectly intact package with signature_required', () {
      expect(
        () => const RejectAllVerifier().verify(manifestFor(body), body),
        throwsA(_integrityFailure('signature_required')),
      );
    });

    test('rejects even when the body and manifest cannot match', () {
      expect(
        () => const RejectAllVerifier().verify(
          _manifestWith(
            files: const <PackageFileEntry>[],
            archiveSha256: sampleSha256,
          ),
          <int>[1, 2, 3],
        ),
        throwsA(_integrityFailure('signature_required')),
      );
    });
  });

  group('DevUnsignedVerifier', () {
    test('cannot be constructed outside a debug build', () {
      expect(
        () => DevUnsignedVerifier(isDebug: false),
        throwsA(isA<StateError>()),
      );
    });

    test('reports the build mode it was created for', () {
      expect(DevUnsignedVerifier(isDebug: true).isDebug, isTrue);
    });

    test('accepts a body that matches the manifest', () {
      final verifier = DevUnsignedVerifier(isDebug: true);

      expect(() => verifier.verify(manifestFor(body), body), returnsNormally);
    });

    test('rejects a body whose length differs from the manifest', () {
      final verifier = DevUnsignedVerifier(isDebug: true);
      final manifest = _manifestWith(
        files: <PackageFileEntry>[
          PackageFileEntry(
            path: 'screens/home.json',
            sha256: digest,
            bytes: body.length + 1,
          ),
        ],
        archiveSha256: digest,
      );

      expect(
        () => verifier.verify(manifest, body),
        throwsA(_integrityFailure('length_mismatch')),
      );
    });

    test(
      'rejects a body that matches the file hash but not archive_sha256',
      () {
        final verifier = DevUnsignedVerifier(isDebug: true);
        final manifest = _manifestWith(
          files: <PackageFileEntry>[
            PackageFileEntry(
              path: 'screens/home.json',
              sha256: digest,
              bytes: body.length,
            ),
          ],
          archiveSha256: 'b' * 64,
        );

        expect(
          () => verifier.verify(manifest, body),
          throwsA(_integrityFailure('hash_mismatch')),
        );
      },
    );

    test(
      'rejects a body that matches archive_sha256 but not the file hash',
      () {
        final verifier = DevUnsignedVerifier(isDebug: true);
        final manifest = _manifestWith(
          files: <PackageFileEntry>[
            PackageFileEntry(
              path: 'screens/home.json',
              sha256: 'b' * 64,
              bytes: body.length,
            ),
          ],
          archiveSha256: digest,
        );

        expect(
          () => verifier.verify(manifest, body),
          throwsA(_integrityFailure('hash_mismatch')),
        );
      },
    );

    test('rejects a manifest that does not name exactly one file', () {
      final verifier = DevUnsignedVerifier(isDebug: true);
      final twoFiles = _manifestWith(
        files: <PackageFileEntry>[
          PackageFileEntry(path: 'a.json', sha256: digest, bytes: body.length),
          PackageFileEntry(path: 'b.json', sha256: digest, bytes: body.length),
        ],
        archiveSha256: digest,
      );

      expect(
        () => verifier.verify(twoFiles, body),
        throwsA(_integrityFailure('unsupported_manifest')),
      );
    });

    test('rejects a manifest with no files at all', () {
      final verifier = DevUnsignedVerifier(isDebug: true);
      final empty = _manifestWith(
        files: const <PackageFileEntry>[],
        archiveSha256: digest,
      );

      expect(
        () => verifier.verify(empty, body),
        throwsA(_integrityFailure('unsupported_manifest')),
      );
    });
  });
}
