import 'dart:convert';

import 'package:ctug_mobile/core/resource_delivery/package_content.dart';
import 'package:ctug_mobile/core/resource_delivery/package_manifest.dart';
import 'package:flutter_test/flutter_test.dart';

import 'resource_test_support.dart';

void main() {
  group('ResourcePackage.bytes', () {
    test('is the exact body that was verified', () {
      final bytes = packageDocumentBytes();

      final package = PackageContent.parse(
        manifest: manifestFor(bytes),
        bytes: bytes,
      );

      expect(package.bytes, bytes);
      expect(package.bytes, hasLength(bytes.length));
    });

    test('is a separate, unmodifiable copy', () {
      final bytes = <int>[...packageDocumentBytes()];
      final package = PackageContent.parse(
        manifest: manifestFor(bytes),
        bytes: bytes,
      );

      expect(package.bytes, isNot(same(bytes)));
      expect(() => package.bytes[0] = 0, throwsUnsupportedError);
    });

    test('is immune to mutation of the caller list after construction', () {
      final bytes = <int>[...packageDocumentBytes()];
      final package = PackageContent.parse(
        manifest: manifestFor(bytes),
        bytes: bytes,
      );
      final before = List<int>.of(package.bytes);

      bytes[0] = bytes[0] ^ 0xff;
      bytes.add(0x7b);

      expect(package.bytes, before);
    });

    test('is never rebuilt from the parsed screens', () {
      // Formatting, key order and unknown keys would all be lost by a
      // re-encode, so the stored bytes must be the received bytes verbatim.
      final text =
          '{ "screens" : [ ${jsonEncode(screenJson())} ],'
          ' "unknown_key" : 1, "key" : "student.home", "version" : 3 }';
      final bytes = utf8.encode(text);

      final package = PackageContent.parse(
        manifest: manifestFor(bytes),
        bytes: bytes,
      );

      expect(utf8.decode(package.bytes), text);
      expect(package.screens, hasLength(1));
    });

    test('keeps the bytes readable after the package is stored in memory', () {
      final bytes = packageDocumentBytes();
      final package = PackageContent.parse(
        manifest: manifestFor(bytes),
        bytes: bytes,
      );

      expect(package.bytes, bytes);
      expect(package.manifest, isA<PackageManifest>());
      expect(() => package.screens.clear(), throwsUnsupportedError);
    });
  });
}
