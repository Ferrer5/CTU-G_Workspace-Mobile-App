import 'dart:convert';
import 'dart:io';

import 'package:ctug_mobile/core/resource_delivery/file_resource_store.dart';
import 'package:ctug_mobile/core/resource_delivery/package_integrity.dart';
import 'package:ctug_mobile/core/resource_delivery/package_manifest.dart';
import 'package:ctug_mobile/core/resource_delivery/resource_lifecycle.dart';
import 'package:ctug_mobile/core/resource_delivery/resource_store.dart';
import 'package:ctug_mobile/core/resource_delivery/resource_store_records.dart';
import 'package:flutter_test/flutter_test.dart';

import 'resource_store_test_support.dart';

/// A stored-manifest document describing exactly [bytes].
Map<String, Object?> _manifestJsonFor(
  List<int> bytes, {
  String key = 'student.home',
  int version = 3,
  String apiCompat = '1',
  String minAppVersion = '0.3.0',
  DateTime? expiresAt,
}) {
  final digest = sha256Hex(bytes);
  return manifestToJson(
    PackageManifest(
      key: key,
      version: version,
      minAppVersion: minAppVersion,
      apiCompat: apiCompat,
      roleScope: const <int>[7],
      files: <PackageFileEntry>[
        PackageFileEntry(
          path: 'screens/home.json',
          sha256: digest,
          bytes: bytes.length,
        ),
      ],
      archiveSha256: digest,
      expiresAt: expiresAt ?? DateTime.utc(2027, 1, 5),
    ),
  );
}

void main() {
  group('FileResourceStore.load read-back', () {
    test('renders the stored package and its original bytes', () async {
      final harness = await StoreHarness.create();
      final scope = harness.scope();
      final installed = packageFor();
      await harness.store.install(scope: scope, package: installed);

      final load = await harness.store.load(
        scope: scope,
        packageKey: 'student.home',
      );

      expect(load.isRenderable, isTrue);
      expect(load.refusal, isNull);
      expect(load.state, ResourceLifecycleState.active);
      expect(load.requiresStaleBanner, isFalse);
      expect(load.package!.bytes, installed.bytes);
      expect(load.package!.screens.single.id, 'home');
      expect(load.package!.manifest.version, 3);
      expect(
        await harness.store.statusOf(scope: scope, packageKey: 'student.home'),
        ResourceLifecycleState.active,
      );
    });

    test('works with an environment URL that cannot be reached', () async {
      // No client is injected anywhere, so a load that touched the network
      // would fail against this host instead of rendering.
      final harness = await StoreHarness.create();
      final scope = harness.scope(
        baseUrl: 'https://unreachable.invalid:9/api/v1/',
      );
      await harness.store.install(scope: scope, package: packageFor());

      final load = await harness.store.load(
        scope: scope,
        packageKey: 'student.home',
      );

      expect(load.isRenderable, isTrue);
    });
  });

  group('FileResourceStore.load verification', () {
    test('quarantines a tampered body', () async {
      final harness = await StoreHarness.create();
      final scope = harness.scope();
      await harness.store.install(scope: scope, package: packageFor());
      final directory = harness.packageDirectory(scope, 'student.home');
      await File('$directory/versions/3/content.json')
          .writeAsString('{"key":"student.home","version":3,"screens":[]}');

      final load = await harness.store.load(
        scope: scope,
        packageKey: 'student.home',
      );

      expect(load.isRenderable, isFalse);
      expect(load.refusal, ResourceStoreRefusal.integrity);
      expect(load.state, ResourceLifecycleState.quarantined);
      expect(
        await harness.store.statusOf(scope: scope, packageKey: 'student.home'),
        ResourceLifecycleState.quarantined,
      );
    });

    test('quarantines a manifest whose digest no longer matches', () async {
      final harness = await StoreHarness.create();
      final scope = harness.scope();
      final installed = packageFor();
      await harness.store.install(scope: scope, package: installed);
      final directory = harness.packageDirectory(scope, 'student.home');

      final altered = _manifestJsonFor(installed.bytes);
      altered['archive_sha256'] = 'a' * 64;
      await File('$directory/versions/3/manifest.json')
          .writeAsString(jsonEncode(altered));

      final load = await harness.store.load(
        scope: scope,
        packageKey: 'student.home',
      );

      expect(load.refusal, ResourceStoreRefusal.integrity);
      expect(load.state, ResourceLifecycleState.quarantined);
    });

    test('re-runs the RD-2 validator on read-back', () async {
      final harness = await StoreHarness.create();
      final scope = harness.scope();
      await harness.store.install(scope: scope, package: packageFor());
      final directory = harness.packageDirectory(scope, 'student.home');

      // Valid JSON, hash-consistent with the stored manifest, not a valid
      // package: only the RD-2 validator can reject it.
      final body = utf8.encode(
        '{"key":"student.home","version":3,"screens":[{"type":"image"}]}',
      );
      await File('$directory/versions/3/content.json')
          .writeAsBytes(body, flush: true);
      await File('$directory/versions/3/manifest.json')
          .writeAsString(jsonEncode(_manifestJsonFor(body)));

      final load = await harness.store.load(
        scope: scope,
        packageKey: 'student.home',
      );

      expect(load.refusal, ResourceStoreRefusal.contentRejected);
      expect(load.state, ResourceLifecycleState.quarantined);
    });

    test('rejects a stored unsigned package under RejectAllVerifier', () async {
      final harness = await StoreHarness.create();
      final scope = harness.scope();
      await harness.store.install(scope: scope, package: packageFor());

      // A second store over the same tree, as a release build would run it.
      final releaseVerifier = FileResourceStore(
        rootDirectory: harness.root.path,
        verifier: const RejectAllVerifier(),
        diskSpace: harness.disk,
        saltSource: harness.salt,
        clock: harness.clock.call,
        appVersion: '0.3.0',
      );

      final load = await releaseVerifier.load(
        scope: scope,
        packageKey: 'student.home',
      );

      expect(load.isRenderable, isFalse);
      expect(load.refusal, ResourceStoreRefusal.integrity);
      expect(load.state, ResourceLifecycleState.quarantined);
    });

    test('refuses a missing manifest', () async {
      final harness = await StoreHarness.create();
      final scope = harness.scope();
      await harness.store.install(scope: scope, package: packageFor());
      final directory = harness.packageDirectory(scope, 'student.home');

      await File('$directory/versions/3/manifest.json').delete();
      final withoutManifest = await harness.store.load(
        scope: scope,
        packageKey: 'student.home',
      );

      expect(withoutManifest.refusal, ResourceStoreRefusal.integrity);
      expect(withoutManifest.state, ResourceLifecycleState.quarantined);
    });

    test('refuses a missing or malformed pointer', () async {
      final harness = await StoreHarness.create();
      final scope = harness.scope();
      await harness.store.install(scope: scope, package: packageFor());
      final directory = harness.packageDirectory(scope, 'student.home');

      await File('$directory/active.json').writeAsString('not json');
      final malformed = await harness.store.load(
        scope: scope,
        packageKey: 'student.home',
      );
      expect(malformed.refusal, ResourceStoreRefusal.unavailable);
      expect(malformed.isRenderable, isFalse);

      await File('$directory/active.json').delete();
      final missing = await harness.store.load(
        scope: scope,
        packageKey: 'student.home',
      );
      expect(missing.refusal, ResourceStoreRefusal.unavailable);
    });

    test('refuses a pointer to a version that is not there', () async {
      final harness = await StoreHarness.create();
      final scope = harness.scope();
      await harness.store.install(scope: scope, package: packageFor());
      final directory = harness.packageDirectory(scope, 'student.home');
      await Directory('$directory/versions/3').delete(recursive: true);

      final load = await harness.store.load(
        scope: scope,
        packageKey: 'student.home',
      );

      expect(load.refusal, ResourceStoreRefusal.unavailable);
    });
  });

  group('FileResourceStore.load freshness', () {
    test(
      'quarantines an expired manifest, which beats the 30-day rule',
      () async {
        final harness = await StoreHarness.create();
        final scope = harness.scope();
        await harness.store.install(
          scope: scope,
          package: packageFor(expiresAt: DateTime.utc(2026, 12, 12)),
        );

        harness.clock.advance(const Duration(days: 3));
        final load = await harness.store.load(
          scope: scope,
          packageKey: 'student.home',
        );

        expect(load.refusal, ResourceStoreRefusal.expired);
        expect(load.isRenderable, isFalse);
        expect(load.state, ResourceLifecycleState.quarantined);
      },
    );

    test('refuses a manifest this build is too old for', () async {
      final harness = await StoreHarness.create();
      final scope = harness.scope();
      await harness.store.install(scope: scope, package: packageFor());

      final olderBuild = FileResourceStore(
        rootDirectory: harness.root.path,
        verifier: DevUnsignedVerifier(isDebug: true),
        diskSpace: harness.disk,
        saltSource: harness.salt,
        clock: harness.clock.call,
        appVersion: '0.2.0',
      );

      final load = await olderBuild.load(
        scope: scope,
        packageKey: 'student.home',
      );

      expect(load.refusal, ResourceStoreRefusal.incompatibleClient);
      expect(load.state, ResourceLifecycleState.quarantined);
    });

    test('fails closed when the clock is earlier than installedAt', () async {
      final harness = await StoreHarness.create();
      final scope = harness.scope();
      await harness.store.install(scope: scope, package: packageFor());

      harness.clock.advance(const Duration(days: -2));
      final load = await harness.store.load(
        scope: scope,
        packageKey: 'student.home',
      );

      expect(load.refusal, ResourceStoreRefusal.clockRollback);
      expect(load.isRenderable, isFalse);
    });

    test('goes STALE after 30 days and never refreshes on load', () async {
      final harness = await StoreHarness.create();
      final scope = harness.scope();
      await harness.store.install(
        scope: scope,
        package: packageFor(expiresAt: DateTime.utc(2028, 1, 1)),
      );
      final directory = harness.packageDirectory(scope, 'student.home');

      harness.clock.advance(const Duration(days: 31));
      final stale = await harness.store.load(
        scope: scope,
        packageKey: 'student.home',
      );

      expect(stale.isRenderable, isTrue);
      expect(stale.state, ResourceLifecycleState.stale);
      expect(stale.requiresStaleBanner, isTrue);
      final afterLoad = jsonDecode(
        await File('$directory/state.json').readAsString(),
      ) as Map<String, dynamic>;
      expect(afterLoad['last_authorized_at'], testNow.toIso8601String());

      await harness.store.recordAuthorization(
        scope: scope,
        packageKey: 'student.home',
      );
      final fresh = await harness.store.load(
        scope: scope,
        packageKey: 'student.home',
      );

      expect(fresh.state, ResourceLifecycleState.active);
      expect(fresh.requiresStaleBanner, isFalse);
      final afterRecord = jsonDecode(
        await File('$directory/state.json').readAsString(),
      ) as Map<String, dynamic>;
      expect(
        afterRecord['last_authorized_at'],
        harness.clock.call().toIso8601String(),
      );
      expect(afterRecord['installed_at'], testNow.toIso8601String());
    });

    test(
      'recordAuthorization does nothing without an active version',
      () async {
        final harness = await StoreHarness.create();

        await harness.store.recordAuthorization(
          scope: harness.scope(),
          packageKey: 'student.home',
        );

        expect(
          await harness.exists(
            harness.packageDirectory(harness.scope(), 'student.home'),
          ),
          isFalse,
        );
      },
    );
  });
}
