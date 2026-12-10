import 'dart:convert';
import 'dart:io';

import 'package:ctug_mobile/core/resource_delivery/resource_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'resource_store_test_support.dart';

Future<Map<String, dynamic>> _readJson(String path) async {
  return jsonDecode(await File(path).readAsString()) as Map<String, dynamic>;
}

void main() {
  group('FileResourceStore.recover', () {
    test('deletes staging leftovers', () async {
      final harness = await StoreHarness.create();
      final scope = harness.scope();
      await harness.store.install(scope: scope, package: packageFor());
      final directory = harness.packageDirectory(scope, 'student.home');
      await Directory('$directory/staging').create(recursive: true);
      await File('$directory/staging/content.json').writeAsString('partial');

      await harness.store.recover(
        environment: scope.environment,
        schoolId: scope.schoolId,
      );

      expect(await harness.exists('$directory/staging'), isFalse);
    });

    test('deletes a version directory without valid files', () async {
      final harness = await StoreHarness.create();
      final scope = harness.scope();
      await harness.store.install(scope: scope, package: packageFor());
      final directory = harness.packageDirectory(scope, 'student.home');
      await Directory('$directory/versions/9').create(recursive: true);
      await File('$directory/versions/9/content.json').writeAsString('{');

      await harness.store.recover(
        environment: scope.environment,
        schoolId: scope.schoolId,
      );

      expect(await harness.exists('$directory/versions/9'), isFalse);
      expect(
        await harness.fileExists('$directory/versions/3/content.json'),
        isTrue,
      );
    });

    test('never auto-activates an orphan version', () async {
      final harness = await StoreHarness.create();
      final scope = harness.scope();
      await harness.store.install(scope: scope, package: packageFor());
      final directory = harness.packageDirectory(scope, 'student.home');
      await File('$directory/active.json').delete();

      await harness.store.recover(
        environment: scope.environment,
        schoolId: scope.schoolId,
      );

      // The version is intact, and is still not promoted.
      expect(
        await harness.fileExists('$directory/versions/3/content.json'),
        isTrue,
      );
      expect(await harness.fileExists('$directory/active.json'), isFalse);
      final load = await harness.store.load(
        scope: scope,
        packageKey: 'student.home',
      );
      expect(load.refusal, ResourceStoreRefusal.unavailable);
    });

    test('rebuilds a missing state.json from active.json', () async {
      final harness = await StoreHarness.create();
      final scope = harness.scope();
      await harness.store.install(scope: scope, package: packageFor());
      final directory = harness.packageDirectory(scope, 'student.home');
      await File('$directory/state.json').delete();

      await harness.store.recover(
        environment: scope.environment,
        schoolId: scope.schoolId,
      );

      final state = await _readJson('$directory/state.json');
      expect(state['state'], 'active');
      expect(state['installed_at'], testNow.toIso8601String());
      expect(state['last_authorized_at'], testNow.toIso8601String());
      expect(state['tombstone'], isFalse);
    });

    test('deletes a malformed pointer instead of guessing', () async {
      final harness = await StoreHarness.create();
      final scope = harness.scope();
      await harness.store.install(scope: scope, package: packageFor());
      final directory = harness.packageDirectory(scope, 'student.home');
      await File('$directory/active.json').writeAsString('{"version":"3"}');

      await harness.store.recover(
        environment: scope.environment,
        schoolId: scope.schoolId,
      );

      expect(await harness.fileExists('$directory/active.json'), isFalse);
      final load = await harness.store.load(
        scope: scope,
        packageKey: 'student.home',
      );
      expect(load.refusal, ResourceStoreRefusal.unavailable);
    });

    test('is idempotent', () async {
      final harness = await StoreHarness.create();
      final scope = harness.scope();
      await harness.store.install(scope: scope, package: packageFor());

      await harness.store.recover(
        environment: scope.environment,
        schoolId: scope.schoolId,
      );
      final first = await harness.store.load(
        scope: scope,
        packageKey: 'student.home',
      );
      await harness.store.recover(
        environment: scope.environment,
        schoolId: scope.schoolId,
      );
      final second = await harness.store.load(
        scope: scope,
        packageKey: 'student.home',
      );

      expect(first.isRenderable, isTrue);
      expect(second.isRenderable, isTrue);
      expect(second.package!.bytes, first.package!.bytes);
    });

    test('leaves another account untouched', () async {
      final harness = await StoreHarness.create();
      final mine = harness.scope();
      final other = harness.scope(schoolId: 'SCH-OTHER');
      await harness.store.install(scope: mine, package: packageFor());
      await harness.store.install(scope: other, package: packageFor());
      final otherDirectory = harness.packageDirectory(other, 'student.home');
      await Directory('$otherDirectory/staging').create(recursive: true);

      await harness.store.recover(
        environment: mine.environment,
        schoolId: mine.schoolId,
      );

      expect(await harness.exists('$otherDirectory/staging'), isTrue);
    });
  });
}
