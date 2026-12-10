import 'dart:convert';
import 'dart:io';

import 'package:ctug_mobile/core/resource_delivery/resource_lifecycle.dart';
import 'package:ctug_mobile/core/resource_delivery/resource_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'resource_store_test_support.dart';

void main() {
  group('FileResourceStore.revoke', () {
    test('tombstones and deletes one package key', () async {
      final harness = await StoreHarness.create();
      final scope = harness.scope();
      await harness.store.install(scope: scope, package: packageFor());
      await harness.store.install(
        scope: scope,
        package: packageFor(key: 'student.fees'),
      );
      final revoked = harness.packageDirectory(scope, 'student.home');
      final kept = harness.packageDirectory(scope, 'student.fees');

      await harness.store.revoke(scope: scope, packageKey: 'student.home');

      final load = await harness.store.load(
        scope: scope,
        packageKey: 'student.home',
      );
      expect(load.isRenderable, isFalse);
      expect(load.refusal, ResourceStoreRefusal.tombstoned);
      expect(await harness.fileExists('$revoked/active.json'), isFalse);

      final other = await harness.store.load(
        scope: scope,
        packageKey: 'student.fees',
      );
      expect(other.isRenderable, isTrue);
      expect(await harness.fileExists('$kept/active.json'), isTrue);
    });

    test('refuses to reinstall over a tombstone', () async {
      final harness = await StoreHarness.create();
      final scope = harness.scope();
      await harness.store.install(scope: scope, package: packageFor());
      await harness.store.revoke(scope: scope, packageKey: 'student.home');

      final again = await harness.store.install(
        scope: scope,
        package: packageFor(version: 4),
      );

      expect(again.refusal, ResourceStoreRefusal.tombstoned);
    });

    test('is idempotent', () async {
      final harness = await StoreHarness.create();
      final scope = harness.scope();
      await harness.store.install(scope: scope, package: packageFor());

      await harness.store.revoke(scope: scope, packageKey: 'student.home');
      await harness.store.revoke(scope: scope, packageKey: 'student.home');

      final status = await harness.store.statusOf(
        scope: scope,
        packageKey: 'student.home',
      );
      expect(status, ResourceLifecycleState.revoked);
    });

    test('a tombstone keeps files unusable after a failed delete', () async {
      final harness = await StoreHarness.create();
      final scope = harness.scope();
      await harness.store.install(scope: scope, package: packageFor());
      final directory = harness.packageDirectory(scope, 'student.home');

      // Model a delete that could not remove the files: the record is then the
      // only thing that keeps the version from rendering.
      await File('$directory/state.json').writeAsString(
        jsonEncode(<String, Object?>{
          'state': 'revoked',
          'installed_at': testNow.toIso8601String(),
          'last_authorized_at': testNow.toIso8601String(),
          'tombstone': true,
        }),
      );
      expect(
        await harness.fileExists('$directory/versions/3/content.json'),
        isTrue,
      );

      final load = await harness.store.load(
        scope: scope,
        packageKey: 'student.home',
      );

      expect(load.isRenderable, isFalse);
      expect(load.refusal, ResourceStoreRefusal.tombstoned);
      expect(load.state, ResourceLifecycleState.revoked);
    });
  });

  group('FileResourceStore.deleteRole', () {
    test('removes only its own role', () async {
      final harness = await StoreHarness.create();
      final role7 = harness.scope(roleId: 7);
      final role9 = harness.scope(roleId: 9);
      await harness.store.install(
        scope: role7,
        package: packageFor(roleScope: const <int>[7]),
      );
      await harness.store.install(
        scope: role9,
        package: packageFor(roleScope: const <int>[9]),
      );

      await harness.store.deleteRole(scope: role7);

      expect(
        await harness.exists(harness.packageDirectory(role7, 'student.home')),
        isFalse,
      );
      final other = await harness.store.load(
        scope: role9,
        packageKey: 'student.home',
      );
      expect(other.isRenderable, isTrue);
    });

    test('is idempotent', () async {
      final harness = await StoreHarness.create();
      final scope = harness.scope();
      await harness.store.install(scope: scope, package: packageFor());

      await harness.store.deleteRole(scope: scope);
      await harness.store.deleteRole(scope: scope);

      expect(
        await harness.exists(harness.packageDirectory(scope, 'student.home')),
        isFalse,
      );
    });
  });

  group('FileResourceStore.deleteAccount', () {
    test('removes every role of one account only', () async {
      final harness = await StoreHarness.create();
      final mine = harness.scope(roleId: 7);
      final mineOtherRole = harness.scope(roleId: 9);
      final otherAccount = harness.scope(schoolId: 'SCH-OTHER');
      await harness.store.install(
        scope: mine,
        package: packageFor(roleScope: const <int>[7, 9]),
      );
      await harness.store.install(
        scope: mineOtherRole,
        package: packageFor(roleScope: const <int>[7, 9]),
      );
      await harness.store.install(scope: otherAccount, package: packageFor());

      await harness.store.deleteAccount(
        environment: mine.environment,
        schoolId: mine.schoolId,
      );

      expect(await harness.exists(harness.accountDirectory(mine)), isFalse);
      final other = await harness.store.load(
        scope: otherAccount,
        packageKey: 'student.home',
      );
      expect(other.isRenderable, isTrue);
    });

    test('is idempotent', () async {
      final harness = await StoreHarness.create();
      final scope = harness.scope();
      await harness.store.install(scope: scope, package: packageFor());

      await harness.store.deleteAccount(
        environment: scope.environment,
        schoolId: scope.schoolId,
      );
      await harness.store.deleteAccount(
        environment: scope.environment,
        schoolId: scope.schoolId,
      );

      expect(await harness.exists(harness.accountDirectory(scope)), isFalse);
    });

    test('fails closed without a salt', () async {
      final harness = await StoreHarness.create(salt: null);
      harness.salt.salt = null;

      await harness.store.deleteAccount(
        environment: harness.scope().environment,
        schoolId: harness.scope().schoolId,
      );
      final load = await harness.store.load(
        scope: harness.scope(),
        packageKey: 'student.home',
      );

      expect(load.refusal, ResourceStoreRefusal.missingSalt);
    });
  });
}
