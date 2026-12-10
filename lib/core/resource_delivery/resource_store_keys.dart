import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Derivation and validation of the directory keys of the resource store.
///
/// The layout is `<root>/<env_key>/<account_key>/<role_key>/<package_key>/`
/// (`MOBILE_RESOURCE_STORAGE_SPECIFICATION.md` §2-§3, RD-4 decision 4). Every
/// key here is either derived from a digest or matched against a strict
/// allowlist, so a raw identifier can never become a path segment.
///
/// `school_id` is only ever an HMAC *input*: the hexadecimal digest names the
/// directory, so the identifier itself never reaches a path, a file name or a
/// log line. Pseudonymity, not encryption: the device can still recompute the
/// digest from the id it already holds, and the salt is not a secret from the
/// app (`MOBILE_RESOURCE_STORAGE_SPECIFICATION.md` §2).
///
/// Known limit: [tryEnvKeyOf] mirrors `SecureCookieStorage.keyPrefixFor`, so it
/// distinguishes `host:port` and nothing else — HTTP versus HTTPS and the base
/// path are deliberately not distinguished, exactly like the cookie prefix
/// (`lib/features/auth/data/secure_cookie_storage.dart:12-13`). Changing only
/// the scheme or the path of a Server address therefore reuses the same
/// directory.
abstract final class ResourceStoreKeys {
  /// Longest allowed package key, mirroring `resourceMaxKeyLength`.
  static const int maxPackageKeyLength = 60;

  /// Length of the per-install salt, in bytes.
  static const int installSaltLength = 32;

  /// Prefix of the HMAC message, per the storage specification §2.
  static const String schoolIdMessagePrefix = 'school_id:';

  static final RegExp _packageKeyPattern = RegExp(r'^[a-z0-9_.]{1,60}$');

  /// `env_key` for [apiBaseUrl]: `host:port`, percent-encoded.
  ///
  /// Returns null when the URL carries no host or an impossible port, so the
  /// caller fails closed instead of writing into a directory named after an
  /// empty string.
  static String? tryEnvKeyOf(Uri apiBaseUrl) {
    final host = apiBaseUrl.host;
    if (host.isEmpty) {
      return null;
    }
    final port = apiBaseUrl.port;
    if (port <= 0 || port > 65535) {
      return null;
    }
    return Uri.encodeComponent('$host:$port');
  }

  /// `account_key`: the lower-case hex HMAC-SHA-256 of [schoolId] under [salt].
  ///
  /// Returns null when the salt is missing/ill-sized or the identifier is not
  /// plausible. A different salt yields a different key, so a regenerated salt
  /// can never reuse an old directory tree.
  static String? tryAccountKeyOf({
    required List<int> salt,
    required String schoolId,
  }) {
    if (salt.length != installSaltLength) {
      return null;
    }
    if (!_isPlausibleIdentifier(schoolId)) {
      return null;
    }
    final message = utf8.encode('$schoolIdMessagePrefix$schoolId');
    return Hmac(sha256, salt).convert(message).toString();
  }

  /// `role_key` = `role_<positive int>`.
  static String? tryRoleKeyOf(int roleId) => roleId > 0 ? 'role_$roleId' : null;

  /// A package key safe to use as one directory name.
  ///
  /// The allowlist is `^[a-z0-9_.]{1,60}$` — the manifest's own key pattern —
  /// plus explicit refusals for `.`, `..`, a leading or trailing dot and any
  /// embedded `..`. `/`, `\`, `:` and upper-case letters are not in the
  /// character class at all, so no value that passes can escape its parent
  /// directory.
  static String? tryPackageKeyOf(String key) {
    if (!_packageKeyPattern.hasMatch(key)) {
      return null;
    }
    if (key == '.' || key == '..') {
      return null;
    }
    if (key.startsWith('.') || key.endsWith('.')) {
      return null;
    }
    if (key.contains('..')) {
      return null;
    }
    return key;
  }

  /// A version is a positive integer; it becomes the `versions/<n>` segment.
  static bool isValidVersion(int version) => version > 0;

  /// A sane, log-safe identifier: non-empty, bounded, no control characters,
  /// no leading or trailing space.
  static bool _isPlausibleIdentifier(String value) {
    if (value.isEmpty || value.length > 128) {
      return false;
    }
    for (final unit in value.codeUnits) {
      if (unit < 0x20 || unit == 0x7f) {
        return false;
      }
    }
    return value.trim() == value;
  }
}
