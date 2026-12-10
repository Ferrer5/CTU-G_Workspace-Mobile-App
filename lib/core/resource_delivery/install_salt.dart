import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'resource_store_keys.dart';

/// Supplies the per-install salt that makes `account_key` pseudonymous
/// (`MOBILE_RESOURCE_STORAGE_SPECIFICATION.md` §2).
///
/// The store never generates a salt itself. If [read] answers null — no salt
/// yet, or the platform keystore refused — the store fails closed: it does not
/// install and it does not load. Silently minting a new salt would silently
/// point the account at a fresh, empty directory, and the previous packages
/// would look like they had been deleted.
abstract interface class InstallSaltSource {
  /// The 32-byte salt, or null when it is missing or unreadable.
  Future<List<int>?> read();
}

/// [InstallSaltSource] backed by `flutter_secure_storage`.
///
/// Provisioning is a separate, explicit step ([ensureProvisioned]) so that a
/// read path can fail closed while first-run setup still has a place to happen.
/// Because `account_key` is an HMAC under the salt, a regenerated salt
/// necessarily produces a different directory tree: no old directory can be
/// reused, and nothing is migrated (`MOBILE_RESOURCE_STORAGE_SPECIFICATION.md`
/// §6 "Device restore / different device").
final class SecureInstallSaltSource implements InstallSaltSource {
  /// Creates the source over [storage].
  SecureInstallSaltSource({required this.storage, Random? random})
    : _random = random ?? Random.secure();

  /// Keystore entry holding the base64 salt. Versioned so a future format
  /// change cannot be mistaken for a valid salt.
  static const String storageKey = 'ctug.resources.install_salt.v1';

  /// Upper bound on a keystore read, matching the cookie store's own timeout.
  static const Duration readTimeout = Duration(seconds: 15);

  /// The keystore the salt lives in.
  final FlutterSecureStorage storage;

  final Random _random;

  @override
  Future<List<int>?> read() async {
    final String? encoded;
    try {
      encoded = await storage.read(key: storageKey).timeout(readTimeout);
    } on TimeoutException {
      return null;
    } on PlatformException {
      return null;
    }
    if (encoded == null) {
      return null;
    }
    try {
      final salt = base64Decode(encoded);
      return salt.length == ResourceStoreKeys.installSaltLength ? salt : null;
    } on FormatException {
      return null;
    }
  }

  /// Returns the existing salt, or mints and stores a new 32-byte one.
  ///
  /// Returns null when the keystore cannot be written, so provisioning failure
  /// still fails closed. A previously stored salt is never replaced here: only
  /// an absent one is created, which is what keeps old directories unreachable
  /// after a reinstall.
  Future<List<int>?> ensureProvisioned() async {
    final existing = await read();
    if (existing != null) {
      return existing;
    }
    final salt = List<int>.generate(
      ResourceStoreKeys.installSaltLength,
      (_) => _random.nextInt(256),
      growable: false,
    );
    try {
      await storage
          .write(key: storageKey, value: base64Encode(salt))
          .timeout(readTimeout);
    } on TimeoutException {
      return null;
    } on PlatformException {
      return null;
    }
    return read();
  }
}
