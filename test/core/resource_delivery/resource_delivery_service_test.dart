import 'package:ctug_mobile/core/resource_delivery/resource_delivery_service.dart';
import 'package:ctug_mobile/core/resource_delivery/resource_failure.dart';
import 'package:flutter_test/flutter_test.dart';

import 'resource_test_support.dart';
import 'service_test_support.dart';

({ResourceDeliveryService service, ScriptedHttpAdapter adapter}) _service(
  ScriptedPackage package,
) {
  final scripted = scriptedClient(
    bootstrap: package.bootstrap,
    manifest: package.manifest,
    content: package.bytes,
  );
  final service = testService(client: scripted.client);
  addTearDown(service.close);
  return (service: service, adapter: scripted.adapter);
}

void main() {
  group('ResourceDeliveryService.load', () {
    test('fetches, verifies and validates a package end to end', () async {
      final package = ScriptedPackage();
      final harness = _service(package);

      final loaded = await harness.service.load(key: package.key);

      expect(loaded, isNotNull);
      expect(loaded!.manifest.key, package.key);
      expect(loaded.manifest.version, package.version);
      expect(loaded.screens, hasLength(1));
      expect(loaded.screens.single.id, 'home');

      final requests = harness.adapter.requests;
      expect(requests, hasLength(3));
      expect(requests[0].options.uri.path, endsWith('/resources/bootstrap/'));
      expect(
        requests[1].options.uri.path,
        endsWith('/packages/student.home/manifest/'),
      );
      expect(requests[1].options.uri.queryParameters['version'], '3');
      expect(
        requests[2].options.uri.path,
        endsWith('/packages/student.home/archive/'),
      );
      expect(requests[2].options.uri.queryParameters['version'], '3');
    });

    test('returns null when the bootstrap says enabled: false', () async {
      final harness = scriptedClient(bootstrap: bootstrapJson(enabled: false));
      final service = testService(client: harness.client);
      addTearDown(service.close);

      final loaded = await service.load(key: 'student.home');

      expect(loaded, isNull);
      expect(harness.adapter.requests, hasLength(1));
    });

    test(
      'returns null when the endpoint answers 503 resources_unavailable',
      () async {
        final harness = scriptedClient(
          bootstrap: <String, Object?>{
            'error': <String, Object?>{
              'code': 'resources_unavailable',
              'message': 'The feature is off.',
            },
          },
          bootstrapStatus: 503,
        );
        final service = testService(client: harness.client);
        addTearDown(service.close);

        final loaded = await service.load(key: 'student.home');

        expect(loaded, isNull);
        expect(harness.adapter.requests, hasLength(1));
      },
    );

    test('returns null when the server offers no such package', () async {
      final harness = scriptedClient(
        bootstrap: bootstrapJson(packages: const <Map<String, Object?>>[]),
      );
      final service = testService(client: harness.client);
      addTearDown(service.close);

      final loaded = await service.load(key: 'student.home');

      expect(loaded, isNull);
      expect(harness.adapter.requests, hasLength(1));
    });

    test('refuses a contract version this build does not speak', () async {
      final harness = scriptedClient(
        bootstrap: bootstrapJson(contractVersion: '2'),
      );
      final service = testService(client: harness.client);
      addTearDown(service.close);

      await expectLater(
        service.load(key: 'student.home'),
        throwsA(
          isA<ResourceIncompatibleClientFailure>()
              .having((failure) => failure.reason, 'reason', 'api_compat')
              .having(
                (failure) => failure.message,
                'message',
                contains('contract version 2'),
              ),
        ),
      );
      expect(harness.adapter.requests, hasLength(1));
    });

    test(
      'refuses a package the bootstrap entry says is already expired',
      () async {
        final package = ScriptedPackage(
          bootstrapExpiresAt: '2026-12-06T07:59:59Z',
        );
        final harness = _service(package);

        await expectLater(
          harness.service.load(key: package.key),
          throwsA(
            isA<ResourceRevokedFailure>()
                .having((failure) => failure.reason, 'reason', 'expired')
                .having((failure) => failure.key, 'key', 'student.home'),
          ),
        );
        expect(harness.adapter.requests, hasLength(1));
      },
    );

    test('refuses a package that requires a newer app version', () async {
      final package = ScriptedPackage(minAppVersion: '0.4.0');
      final harness = _service(package);

      await expectLater(
        harness.service.load(key: package.key),
        throwsA(
          isA<ResourceIncompatibleClientFailure>()
              .having((failure) => failure.reason, 'reason', 'min_app_version')
              .having(
                (failure) => failure.message,
                'message',
                contains('0.4.0'),
              ),
        ),
      );
      expect(harness.adapter.requests, hasLength(1));
    });

    test('compares versions numerically, not as text', () async {
      final package = ScriptedPackage(minAppVersion: '0.9.0');
      final scripted = scriptedClient(
        bootstrap: package.bootstrap,
        manifest: package.manifest,
        content: package.bytes,
      );
      final service = testService(
        client: scripted.client,
        appVersion: '0.10.0',
      );
      addTearDown(service.close);

      final loaded = await service.load(key: package.key);

      expect(loaded, isNotNull);
    });

    test('refuses a manifest that has expired since the bootstrap', () async {
      final package = ScriptedPackage(
        manifestExpiresAt: '2026-12-06T07:59:59Z',
      );
      final harness = _service(package);

      await expectLater(
        harness.service.load(key: package.key),
        throwsA(
          isA<ResourceRevokedFailure>().having(
            (failure) => failure.reason,
            'reason',
            'expired',
          ),
        ),
      );
      expect(harness.adapter.requests, hasLength(2));
    });

    test('accepts a package whose min_app_version equals the build', () async {
      final package = ScriptedPackage(minAppVersion: '0.3.0');
      final harness = _service(package);

      final loaded = await harness.service.load(key: package.key);

      expect(loaded, isNotNull);
    });
  });
}
