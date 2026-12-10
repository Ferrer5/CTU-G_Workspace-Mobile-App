import 'dart:convert';
import 'dart:io';

import 'package:ctug_mobile/core/resource_delivery/resource_lifecycle.dart';
import 'package:ctug_mobile/core/resource_delivery/resource_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'resource_store_test_support.dart';
import 'resource_test_support.dart';

Future<Map<String, dynamic>> _readJson(String path) async {
  return jsonDecode(await File(path).readAsString()) as Map<String, dynamic>;
}

void main() {
  group('FileResourceStore.install success', () {
    test('writes the layout and points at the new version', () async {
      final harness = await StoreHarness.create();
      final scope = harness.scope();

      final result = await harness.store.install(
        scope: scope,
        package: packageFor(),
      );

      expect(result.refusal, isNull, reason: 'install refused: ${result.refusal}');
      expect(result.isInstalled, isTrue);
      expect(result.refusal, isNull);
      expect(result.version, 3);
      expect(result.state, ResourceLifecycleState.active);

      final directory = harness.packageDirectory(scope, 'student.home');
      expect(await harness.fileExists('$directory/active.json'), isTrue);
      expect(await harness.fileExists('$directory/state.json'), isTrue);
      expect(
        await harness.fileExists('$directory/versions/3/content.json'),
        isTrue,
      );
      expect(
        await harness.fileExists('$directory/versions/3/manifest.json'),
        isTrue,
      );
      expect(await harness.exists('$directory/staging'), isFalse);
      expect((await _readJson('$directory/active.json'))['version'], 3);
    });

    test('stores the original bytes, not a re-encode', () async {
      final harness = await StoreHarness.create();
      final scope = harness.scope();
      final package = packageFor();

      await harness.store.install(scope: scope, package: package);

      final directory = harness.packageDirectory(scope, 'student.home');
      final onDisk = await File('$directory/versions/3/content.json')
          .readAsBytes();
      expect(onDisk, package.bytes);
    });

    test('records installedAt as lastAuthorizedAt', () async {
      final harness = await StoreHarness.create();
      final scope = harness.scope();

      await harness.store.install(scope: scope, package: packageFor());

      final directory = harness.packageDirectory(scope, 'student.home');
      final state = await _readJson('$directory/state.json');
      expect(state['state'], 'active');
      expect(state['installed_at'], testNow.toIso8601String());
      expect(state['last_authorized_at'], testNow.toIso8601String());
      expect(state['tombstone'], isFalse);
    });

    test('keeps the previous version after a swap', () async {
      final harness = await StoreHarness.create();
      final scope = harness.scope();

      await harness.store.install(
        scope: scope,
        package: packageFor(version: 2),
      );
      final second = await harness.store.install(
        scope: scope,
        package: packageFor(version: 3),
      );

      expect(second.version, 3);
      final directory = harness.packageDirectory(scope, 'student.home');
      expect(
        await harness.fileExists('$directory/versions/2/content.json'),
        isTrue,
      );
      expect(
        await harness.fileExists('$directory/versions/3/content.json'),
        isTrue,
      );
      expect((await _readJson('$directory/active.json'))['version'], 3);
    });

    test('accepts the same version with identical bytes', () async {
      final harness = await StoreHarness.create();
      final scope = harness.scope();

      final first = await harness.store.install(
        scope: scope,
        package: packageFor(),
      );
      final again = await harness.store.install(
        scope: scope,
        package: packageFor(),
      );

      expect(first.isInstalled, isTrue);
      expect(again.isInstalled, isTrue);
    });
  });

  group('FileResourceStore.install isolation', () {
    test('segregates environment, account, role and package key', () async {
      final harness = await StoreHarness.create();
      final base = harness.scope();
      final otherEnvironment = harness.scope(
        baseUrl: 'https://other.example.test/api/v1/',
      );
      final otherAccount = harness.scope(schoolId: 'SCH-OTHER');
      final otherRole = harness.scope(roleId: 9);

      final baseDirectory = harness.packageDirectory(base, 'student.home');
      expect(
        baseDirectory,
        isNot(harness.packageDirectory(otherEnvironment, 'student.home')),
      );
      expect(
        baseDirectory,
        isNot(harness.packageDirectory(otherAccount, 'student.home')),
      );
      expect(
        baseDirectory,
        isNot(harness.packageDirectory(otherRole, 'student.home')),
      );

      await harness.store.install(
        scope: base,
        package: packageFor(roleScope: const <int>[7, 9]),
      );

      final elsewhere = await harness.store.load(
        scope: otherRole,
        packageKey: 'student.home',
      );
      expect(elsewhere.isRenderable, isFalse);
      expect(elsewhere.refusal, ResourceStoreRefusal.unavailable);
    });

    test('a second package key is a separate scope', () async {
      final harness = await StoreHarness.create();
      final scope = harness.scope();

      await harness.store.install(
        scope: scope,
        package: packageFor(key: 'student.home'),
      );

      final other = await harness.store.load(
        scope: scope,
        packageKey: 'student.fees',
      );
      expect(other.refusal, ResourceStoreRefusal.unavailable);
      expect(
        await harness.fileExists(
          '${harness.packageDirectory(scope, 'student.fees')}/active.json',
        ),
        isFalse,
      );
    });
  });

  group('FileResourceStore.install refusals', () {
    test('refuses a role the manifest does not name', () async {
      final harness = await StoreHarness.create();
      final scope = harness.scope(roleId: 7);

      final result = await harness.store.install(
        scope: scope,
        package: packageFor(roleScope: const <int>[9, 11]),
      );

      expect(result.refusal, ResourceStoreRefusal.scopeMismatch);
      expect(
        await harness.exists(harness.packageDirectory(scope, 'student.home')),
        isFalse,
      );
    });

    test('refuses an empty role_scope', () async {
      final harness = await StoreHarness.create();

      final result = await harness.store.install(
        scope: harness.scope(),
        package: packageFor(roleScope: const <int>[]),
      );

      expect(result.refusal, ResourceStoreRefusal.scopeMismatch);
    });

    test('refuses unsafe identifiers before writing anything', () async {
      final harness = await StoreHarness.create();
      final unsafeScopes = <ResourceStoreScope>[
        harness.scope(roleId: 0),
        harness.scope(schoolId: ' '),
        harness.scope(baseUrl: 'file:///tmp/x'),
      ];

      for (final scope in unsafeScopes) {
        final result = await harness.store.install(
          scope: scope,
          package: packageFor(),
        );
        expect(
          result.refusal,
          ResourceStoreRefusal.unsafeIdentifier,
          reason: 'scope ${scope.describe()} must be refused',
        );
      }

      for (final key in <String>['Student.Home', 'a/b', '..', '']) {
        final loaded = await harness.store.load(
          scope: harness.scope(),
          packageKey: key,
        );
        expect(
          loaded.refusal,
          ResourceStoreRefusal.unsafeIdentifier,
          reason: 'package key "$key" must be refused',
        );
      }
      expect(
        await harness.exists(
          harness.packageDirectory(harness.scope(), 'student.home'),
        ),
        isFalse,
      );
    });

    test('refuses a version collision', () async {
      final harness = await StoreHarness.create();
      final scope = harness.scope();
      final first = packageFor();
      await harness.store.install(scope: scope, package: first);

      final altered = packageFor(
        bytes: utf8.encode(
          jsonEncode(
            packageDocumentJson(
              screens: <Object?>[
                <String, Object?>{...screenJson(), 'title': 'Other'},
              ],
            ),
          ),
        ),
      );
      final result = await harness.store.install(
        scope: scope,
        package: altered,
      );

      expect(result.refusal, ResourceStoreRefusal.versionCollision);
      final directory = harness.packageDirectory(scope, 'student.home');
      expect(
        await File('$directory/versions/3/content.json').readAsBytes(),
        first.bytes,
      );
    });

    test('refuses an expired manifest', () async {
      final harness = await StoreHarness.create();

      final result = await harness.store.install(
        scope: harness.scope(),
        package: packageFor(expiresAt: testNow),
      );

      expect(result.refusal, ResourceStoreRefusal.expired);
    });

    test('refuses an incompatible app version or contract', () async {
      final harness = await StoreHarness.create();

      final needsNewer = await harness.store.install(
        scope: harness.scope(),
        package: packageFor(minAppVersion: '9.0.0'),
      );
      final wrongContract = await harness.store.install(
        scope: harness.scope(),
        package: packageFor(apiCompat: '2'),
      );

      expect(needsNewer.refusal, ResourceStoreRefusal.incompatibleClient);
      expect(wrongContract.refusal, ResourceStoreRefusal.incompatibleClient);
    });

    test('refuses when the install salt is missing', () async {
      final harness = await StoreHarness.create(salt: null);
      harness.salt.salt = null;

      final result = await harness.store.install(
        scope: harness.scope(),
        package: packageFor(),
      );

      expect(result.refusal, ResourceStoreRefusal.missingSalt);
    });
  });
}
