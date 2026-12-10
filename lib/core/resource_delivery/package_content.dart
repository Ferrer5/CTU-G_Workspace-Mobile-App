import 'dart:convert';

import 'package_manifest.dart';
import 'package_models.dart';
import 'package_validator.dart';
import 'resource_failure.dart';

/// A package that has been fetched, verified and validated.
///
/// RD-3 keeps it in memory only; RD-4 is what writes it to the device. [manifest]
/// is the parsed manifest, [bytes] are the exact verified body bytes and
/// [screens] are the validated trees, so a caller cannot reach a node the
/// validator rejected.
final class ResourcePackage {
  ResourcePackage({
    required this.manifest,
    required List<int> bytes,
    required List<ScreenNode> screens,
  }) : bytes = List<int>.unmodifiable(bytes),
       screens = List.unmodifiable(screens);

  /// The manifest the body was verified against.
  final PackageManifest manifest;

  /// The exact body bytes the verifier accepted, as an unmodifiable defensive
  /// copy taken at construction.
  ///
  /// These are the bytes that were hashed, so they are what storage must write
  /// and what a later load must re-hash. The body is never rebuilt from
  /// [screens]: re-encoding a parsed tree would produce different bytes and
  /// would silently drop whatever the parser ignored.
  final List<int> bytes;

  /// Every screen of the package, in document order. Never empty, never more
  /// than [PackageContent.maxScreens].
  final List<ScreenNode> screens;
}

/// Turns verified body bytes into a [ResourcePackage], or rejects them.
///
/// The document is the pilot package format: one JSON object with the
/// manifest's `key` and `version` and between 1 and 20 `screens`. Every screen
/// goes through the RD-2 [PackageValidator]; one bad screen rejects the whole
/// package, because a half-accepted package would render a partial interface.
abstract final class PackageContent {
  /// Fewest screens a package may contain.
  static const int minScreens = 1;

  /// Most screens a package may contain.
  static const int maxScreens = 20;

  /// Parses and validates [bytes] against [manifest].
  ///
  /// Throws [ResourceInvalidResponseFailure] when the body is not strict UTF-8,
  /// not JSON, not an object, or not the package the manifest describes, and
  /// [ResourceRejectedContentFailure] when the validator rejects any screen.
  static ResourcePackage parse({
    required PackageManifest manifest,
    required List<int> bytes,
  }) {
    final String text;
    try {
      text = utf8.decode(bytes, allowMalformed: false);
    } on FormatException {
      throw const ResourceInvalidResponseFailure(
        'The package body is not valid UTF-8.',
      );
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      throw const ResourceInvalidResponseFailure(
        'The package body is not valid JSON.',
      );
    }

    if (decoded is! Map<String, dynamic>) {
      throw const ResourceInvalidResponseFailure(
        'The package root is not a JSON object.',
      );
    }
    if (decoded['key'] != manifest.key ||
        decoded['version'] != manifest.version) {
      throw const ResourceInvalidResponseFailure(
        'The package body does not match the manifest key and version.',
      );
    }

    final rawScreens = decoded['screens'];
    if (rawScreens is! List ||
        rawScreens.length < minScreens ||
        rawScreens.length > maxScreens) {
      throw const ResourceInvalidResponseFailure(
        'The package must contain between 1 and 20 screens.',
      );
    }

    final screens = <ScreenNode>[];
    final errors = <PackageError>[];
    for (var index = 0; index < rawScreens.length; index++) {
      final result = PackageValidator.validate(rawScreens[index]);
      final screen = result.screen;
      if (screen == null) {
        for (final error in result.errors) {
          errors.add(
            PackageError(
              '\$.screens[$index]${error.path.substring(1)}',
              error.code,
            ),
          );
        }
        continue;
      }
      screens.add(screen);
    }

    if (errors.isNotEmpty) {
      throw ResourceRejectedContentFailure(errors);
    }

    return ResourcePackage(manifest: manifest, bytes: bytes, screens: screens);
  }
}
