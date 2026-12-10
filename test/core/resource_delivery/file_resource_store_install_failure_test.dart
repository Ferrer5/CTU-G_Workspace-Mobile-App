import 'dart:convert';
import 'dart:io';

import 'package:ctug_mobile/core/resource_delivery/resource_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'resource_store_test_support.dart';

Future<Map<String, dynamic>> _readJson(String path) async {
  return jsonDecode(await File(path).readAsString()) as Map<String, dynamic>;
}

void main() {
  group('FileResourceStore.install failure handling', () {
    test('a body that changes in staging is refused and cleaned up', () async {
      late StoreHarness harness;
      harness = await StoreHarness.create(
        hook: (stage, scope) async {
          if (stage != ResourceStoreStage.afterStaging) {
            return;
          }
          final staging =
              '${harness.packageDirectory(scope, 'student.home')}'
              '/staging/content.json';
          await File(staging).writeAsString('{"altered":true}');
        },
      );
      final scope = harness.scope();

      final result = await harness.store.install(
        scope: scope,
        package: packageFor(),
      );

      expect(result.refusal, ResourceStoreRefusal.integrity);
      final directory = harness.packageDirectory(scope, 'student.home');
      expect(await harness.exists('$directory/staging'), isFalse);
      expect(await harness.exists('$directory/versions'), isFalse);
      expect(await harness.fileExists('$directory/active.json'), isFalse);
    });

    test('a write failure after staging keeps the previous version', () async {
      final harness = await StoreHarness.create(
        hook: (stage, scope) async {
          if (stage == ResourceStoreStage.afterStaging) {
            throw const FileSystemException('injected staging failure');
          }
        },
      );
      final scope = harness.scope();
      await harness.store.install(
        scope: scope,
        package: packageFor(version: 2),
      );

      final result = await harness.store.install(
        scope: scope,
        package: packageFor(version: 3),
      );

      expect(result.refusal, ResourceStoreRefusal.ioFailure);
      final directory = harness.packageDirectory(scope, 'student.home');
      expect((await _readJson('$directory/active.json'))['version'], 2);
      expect(await harness.exists('$directory/versions/3'), isFalse);
      expect(await harness.exists('$directory/staging'), isFalse);
    });

    test('a failure between rename and pointer swap keeps the previous version '
        'active', () async {
      final harness = await StoreHarness.create(
        hook: (stage, scope) async {
          if (stage == ResourceStoreStage.afterVersionRename) {
            throw const FileSystemException('injected pointer failure');
          }
        },
      );
      final scope = harness.scope();
      await harness.store.install(
        scope: scope,
        package: packageFor(version: 2),
      );

      final result = await harness.store.install(
        scope: scope,
        package: packageFor(version: 3),
      );

      expect(result.refusal, ResourceStoreRefusal.ioFailure);
      final directory = harness.packageDirectory(scope, 'student.home');
      expect((await _readJson('$directory/active.json'))['version'], 2);
      expect(await harness.exists('$directory/versions/3'), isFalse);

      final load = await harness.store.load(
        scope: scope,
        packageKey: 'student.home',
      );
      expect(load.isRenderable, isTrue);
      expect(load.package!.manifest.version, 2);
    });
  });

  group('FileResourceStore concurrency', () {
    test('two concurrent installs both land and leave one pointer', () async {
      final harness = await StoreHarness.create();
      final scope = harness.scope();

      final results = await Future.wait(<Future<ResourceInstallResult>>[
        harness.store.install(scope: scope, package: packageFor(version: 2)),
        harness.store.install(scope: scope, package: packageFor(version: 3)),
      ]);

      expect(results.every((result) => result.isInstalled), isTrue);
      final directory = harness.packageDirectory(scope, 'student.home');
      expect(
        await harness.fileExists('$directory/versions/2/content.json'),
        isTrue,
      );
      expect(
        await harness.fileExists('$directory/versions/3/content.json'),
        isTrue,
      );
      final pointer = (await _readJson('$directory/active.json'))['version'];
      expect(<Object>[2, 3], contains(pointer));

      final load = await harness.store.load(
        scope: scope,
        packageKey: 'student.home',
      );
      expect(load.isRenderable, isTrue);
      expect(load.package!.manifest.version, pointer);
    });

    test('a delete started during an install waits for it', () async {
      final hook = PausingHook();
      final harness = await StoreHarness.create(hook: hook.call);
      final scope = harness.scope();

      final install = harness.store.install(
        scope: scope,
        package: packageFor(version: 3),
      );
      await hook.reached.future;

      var deleteFinished = false;
      final delete = harness.store
          .deleteRole(scope: scope)
          .then((_) => deleteFinished = true);
      await Future<void>.delayed(Duration.zero);

      expect(
        deleteFinished,
        isFalse,
        reason: 'the delete must queue behind the running install',
      );

      hook.release();
      final installResult = await install;
      await delete;

      expect(installResult.isInstalled, isTrue);
      expect(deleteFinished, isTrue);
      expect(
        await harness.exists(harness.packageDirectory(scope, 'student.home')),
        isFalse,
      );
    });

    test('a delete during an install cannot recreate files', () async {
      final hook = PausingHook(ResourceStoreStage.afterStaging);
      final harness = await StoreHarness.create(hook: hook.call);
      final scope = harness.scope();

      final install = harness.store.install(
        scope: scope,
        package: packageFor(version: 3),
      );
      await hook.reached.future;
      final delete = harness.store.deleteRole(scope: scope);
      hook.release();
      await install;
      await delete;

      expect(
        await harness.exists(harness.packageDirectory(scope, 'student.home')),
        isFalse,
      );
    });

    test('an install after a delete starts from a clean scope', () async {
      final harness = await StoreHarness.create();
      final scope = harness.scope();
      await harness.store.install(
        scope: scope,
        package: packageFor(version: 3),
      );
      await harness.store.deleteRole(scope: scope);

      final removed = await harness.store.load(
        scope: scope,
        packageKey: 'student.home',
      );
      expect(removed.isRenderable, isFalse);

      final again = await harness.store.install(
        scope: scope,
        package: packageFor(version: 4),
      );
      expect(again.isInstalled, isTrue);

      final directory = harness.packageDirectory(scope, 'student.home');
      expect(await harness.exists('$directory/versions/3'), isFalse);
      expect((await _readJson('$directory/active.json'))['version'], 4);
    });
  });
}
