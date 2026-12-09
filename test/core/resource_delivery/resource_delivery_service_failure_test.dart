import 'dart:convert';

import 'package:ctug_mobile/core/resource_delivery/package_integrity.dart';
import 'package:ctug_mobile/core/resource_delivery/resource_api_client.dart';
import 'package:ctug_mobile/core/resource_delivery/resource_failure.dart';
import 'package:flutter_test/flutter_test.dart';

import 'resource_test_support.dart';
import 'service_test_support.dart';

void main() {
  group('ResourceDeliveryService failures', () {
    test('refuses a manifest whose archive hash is not what the bootstrap '
        'offered', () async {
      final package = ScriptedPackage();
      final scripted = scriptedClient(
        bootstrap: package.bootstrap,
        manifest: withValue(package.manifest, 'archive_sha256', 'b' * 64),
        content: package.bytes,
      );
      final service = testService(client: scripted.client);
      addTearDown(service.close);

      await expectLater(
        service.load(key: package.key),
        throwsA(
          isA<ResourceIntegrityFailure>()
              .having((failure) => failure.code, 'code', 'hash_mismatch')
              .having(
                (failure) => failure.message,
                'message',
                contains('does not describe the package'),
              ),
        ),
      );
      expect(scripted.adapter.requests, hasLength(2));
    });

    test('refuses content longer than the manifest declares', () async {
      final package = ScriptedPackage();
      final scripted = scriptedClient(
        bootstrap: package.bootstrap,
        manifest: package.manifest,
        content: <int>[...package.bytes, 32],
      );
      final service = testService(client: scripted.client);
      addTearDown(service.close);

      await expectLater(
        service.load(key: package.key),
        throwsA(
          isA<ResourceTooLargeFailure>().having(
            (failure) => failure.limitBytes,
            'limitBytes',
            package.bytes.length,
          ),
        ),
      );
    });

    test('propagates a verifier refusal and never parses the body', () async {
      final package = ScriptedPackage();
      final harness = serviceFor(package, verifier: const RejectAllVerifier());

      await expectLater(
        harness.service.load(key: package.key),
        throwsA(
          isA<ResourceIntegrityFailure>().having(
            (failure) => failure.code,
            'code',
            'signature_required',
          ),
        ),
      );
      expect(harness.adapter.requests, hasLength(3));
    });

    test('refuses a verified body that is not a package document', () async {
      final bytes = utf8.encode(
        '{"key":"student.home","version":3,"screens":"no"}',
      );
      final described = packageDescribing(bytes);
      final scripted = scriptedClient(
        bootstrap: described.bootstrap,
        manifest: described.manifest,
        content: bytes,
      );
      final service = testService(client: scripted.client);
      addTearDown(service.close);

      await expectLater(
        service.load(key: 'student.home'),
        throwsA(
          isA<ResourceInvalidResponseFailure>().having(
            (failure) => failure.message,
            'message',
            contains('between 1 and 20 screens'),
          ),
        ),
      );
    });

    test('propagates the validator rejection of a verified body', () async {
      final bytes = packageDocumentBytes(
        screens: <Object?>[
          screenJson(
            children: <Object?>[
              <String, Object?>{'type': 'image'},
            ],
          ),
        ],
      );
      final described = packageDescribing(bytes);
      final scripted = scriptedClient(
        bootstrap: described.bootstrap,
        manifest: described.manifest,
        content: bytes,
      );
      final service = testService(client: scripted.client);
      addTearDown(service.close);

      await expectLater(
        service.load(key: 'student.home'),
        throwsA(
          isA<ResourceRejectedContentFailure>().having(
            (failure) => failure.errors.first.code,
            'first code',
            'unsupported_type',
          ),
        ),
      );
    });

    test('checkAuthorization delegates to the client', () async {
      final adapter = ScriptedHttpAdapter((request) async {
        if (request.options.uri.path.endsWith('/authorization/check/')) {
          return jsonResponse(authorizationCheckJson());
        }
        fail('unexpected request: ${request.options.uri}');
      });
      final transport = createTransport(adapter);
      await seedCsrfCookie(transport.jar);
      final client = ResourceApiClient(
        dio: transport.dio,
        cookieJar: transport.jar,
      );
      final service = testService(client: client);
      addTearDown(service.close);

      final check = await service.checkAuthorization(
        packages: const <PackageVersionRef>[
          PackageVersionRef(key: 'student.home', version: 3),
        ],
      );

      expect(check.isAuthorized(key: 'student.home', version: 3), isTrue);
      expect(
        adapter.requests.single.options.uri.path,
        endsWith('/resources/authorization/check/'),
      );
    });

    test('rejects a malformed app version at construction', () {
      final harness = scriptedClient(bootstrap: bootstrapJson(enabled: false));
      addTearDown(harness.client.close);

      expect(
        () => testService(client: harness.client, appVersion: '0.3'),
        throwsArgumentError,
      );
    });

    test('rejects an empty contract version at construction', () {
      final harness = scriptedClient(bootstrap: bootstrapJson(enabled: false));
      addTearDown(harness.client.close);

      expect(
        () => testService(client: harness.client, supportedContractVersion: ''),
        throwsArgumentError,
      );
    });
  });
}
