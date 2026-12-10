import 'dart:convert';
import 'dart:io';

import 'package:ctug_mobile/core/resource_delivery/resource_store.dart';
import 'package:ctug_mobile/core/resource_delivery/resource_store_policy.dart';
import 'package:flutter_test/flutter_test.dart';

import 'resource_store_test_support.dart';

Future<Map<String, dynamic>> _readJson(String path) async {
  return jsonDecode(await File(path).readAsString()) as Map<String, dynamic>;
}

/// Creates a file of [bytes] length in [directoryPath].
///
/// The bytes are never read, so the test does not have to write 128 MiB: the
/// file system reports the length and the store counts lengths.
Future<void> _pad(String directoryPath, int bytes) async {
  await Directory(directoryPath).create(recursive: true);
  final handle = await File('$directoryPath/padding.bin')
      .open(mode: FileMode.write);
  await handle.setPosition(bytes);
  await handle.writeByte(0);
  await handle.close();
}

void main() {
  group('resource store policy constants', () {
    test('are the proposed values', () {
      expect(resourceStoreQuotaBytes, 128 * 1024 * 1024);
      expect(resourceStorePreviousRetention, const Duration(days: 7));
      expect(resourceStoreQuarantinedRetention, const Duration(hours: 24));
      expect(resourceStoreActiveAuthorizationWindow, const Duration(days: 30));
      expect(resourceStoreDiskHeadroomBytes, 5 * 1024 * 1024);
      expect(requiredFreeBytesFor(1000), 2000 + 5 * 1024 * 1024);
      expect(resourceStoreEvictionOrder, <ResourceEvictionClass>[
        ResourceEvictionClass.expiredQuarantined,
        ResourceEvictionClass.expiredPrevious,
        ResourceEvictionClass.oldestPrevious,
      ]);
    });
  });

  group('FileResourceStore disk space', () {
    test('refuses an install without 2 x size + 5 MiB free', () async {
      final harness = await StoreHarness.create(freeBytes: 0);
      final scope = harness.scope();

      final result = await harness.store.install(
        scope: scope,
        package: packageFor(),
      );

      expect(result.refusal, ResourceStoreRefusal.insufficientDisk);
      expect(harness.disk.asked, isNotEmpty);
      expect(
        await harness.exists(
          '${harness.packageDirectory(scope, 'student.home')}/versions',
        ),
        isFalse,
      );
    });

    test('treats an unmeasurable disk as full', () async {
      final harness = await StoreHarness.create(freeBytes: -1);

      final result = await harness.store.install(
        scope: harness.scope(),
        package: packageFor(),
      );

      expect(result.refusal, ResourceStoreRefusal.insufficientDisk);
    });

    test('keeps the previous version when there is no room', () async {
      final harness = await StoreHarness.create();
      final scope = harness.scope();
      await harness.store.install(
        scope: scope,
        package: packageFor(version: 2),
      );

      harness.disk.freeBytes = 0;
      final blocked = await harness.store.install(
        scope: scope,
        package: packageFor(version: 3),
      );

      expect(blocked.refusal, ResourceStoreRefusal.insufficientDisk);
      final directory = harness.packageDirectory(scope, 'student.home');
      expect((await _readJson('$directory/active.json'))['version'], 2);
      final load = await harness.store.load(
        scope: scope,
        packageKey: 'student.home',
      );
      expect(load.isRenderable, isTrue);
    });
  });

  group('FileResourceStore quota', () {
    test('evicts a previous version to make room', () async {
      final harness = await StoreHarness.create();
      final scope = harness.scope();
      await harness.store.install(
        scope: scope,
        package: packageFor(version: 1),
      );
      await harness.store.install(
        scope: scope,
        package: packageFor(version: 2),
      );
      final directory = harness.packageDirectory(scope, 'student.home');
      await _pad(
        '$directory/versions/1',
        resourceStoreQuotaBytes + resourceStoreMebibyte,
      );

      final result = await harness.store.install(
        scope: scope,
        package: packageFor(version: 3),
      );

      expect(result.refusal, isNull);
      expect(result.version, 3);
      expect(await harness.exists('$directory/versions/1'), isFalse);
      expect(await harness.exists('$directory/versions/2'), isTrue);
      expect((await _readJson('$directory/active.json'))['version'], 3);
    });

    test('never evicts the active version, and refuses instead', () async {
      final harness = await StoreHarness.create();
      final scope = harness.scope();
      await harness.store.install(
        scope: scope,
        package: packageFor(version: 3),
      );
      final directory = harness.packageDirectory(scope, 'student.home');
      await _pad(
        '$directory/versions/3',
        resourceStoreQuotaBytes + resourceStoreMebibyte,
      );

      final result = await harness.store.install(
        scope: scope,
        package: packageFor(version: 4),
      );

      expect(result.refusal, ResourceStoreRefusal.quotaExceeded);
      expect(await harness.exists('$directory/versions/3'), isTrue);
      expect((await _readJson('$directory/active.json'))['version'], 3);
      final load = await harness.store.load(
        scope: scope,
        packageKey: 'student.home',
      );
      expect(load.isRenderable, isTrue);
    });
  });

  group('FileResourceStore retention', () {
    test('keeps a previous version inside its 7-day window', () async {
      final harness = await StoreHarness.create();
      final scope = harness.scope();
      await harness.store.install(
        scope: scope,
        package: packageFor(version: 1),
      );
      await harness.store.install(
        scope: scope,
        package: packageFor(version: 2),
      );
      final directory = harness.packageDirectory(scope, 'student.home');

      await harness.store.install(
        scope: scope,
        package: packageFor(version: 3),
      );

      expect(await harness.exists('$directory/versions/1'), isTrue);
      expect(await harness.exists('$directory/versions/2'), isTrue);
    });

    test('deletes a previous version after 7 days', () async {
      final harness = await StoreHarness.create();
      final scope = harness.scope();
      await harness.store.install(
        scope: scope,
        package: packageFor(version: 1),
      );
      await harness.store.install(
        scope: scope,
        package: packageFor(version: 2),
      );
      final directory = harness.packageDirectory(scope, 'student.home');
      await File('$directory/versions/1/content.json')
          .setLastModified(testNow.subtract(const Duration(days: 8)));

      await harness.store.install(
        scope: scope,
        package: packageFor(version: 3),
      );

      expect(await harness.exists('$directory/versions/1'), isFalse);
      expect(await harness.exists('$directory/versions/2'), isTrue);
    });

    test('deletes a quarantined previous version after 24 hours', () async {
      final harness = await StoreHarness.create();
      final scope = harness.scope();
      await harness.store.install(
        scope: scope,
        package: packageFor(version: 1),
      );
      await harness.store.install(
        scope: scope,
        package: packageFor(version: 2),
      );
      final directory = harness.packageDirectory(scope, 'student.home');

      // A real quarantine: the stored body no longer matches its manifest.
      await File('$directory/versions/2/content.json')
          .writeAsString('{"key":"student.home","version":2,"screens":[]}');
      final quarantined = await harness.store.load(
        scope: scope,
        packageKey: 'student.home',
      );
      expect(quarantined.refusal, ResourceStoreRefusal.integrity);

      await File('$directory/versions/1/content.json')
          .setLastModified(testNow.subtract(const Duration(days: 2)));
      await harness.store.install(
        scope: scope,
        package: packageFor(version: 3),
      );

      expect(await harness.exists('$directory/versions/1'), isFalse);
      expect(await harness.exists('$directory/versions/2'), isTrue);
    });
  });
}
