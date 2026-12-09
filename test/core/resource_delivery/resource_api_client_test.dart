import 'package:ctug_mobile/core/resource_delivery/resource_api_client.dart';
import 'package:ctug_mobile/core/resource_delivery/resource_failure.dart';
import 'package:flutter_test/flutter_test.dart';

import 'resource_test_support.dart';

ResourceApiClient _clientFor(ScriptedHttpAdapter adapter) {
  final transport = createTransport(adapter);
  final client = ResourceApiClient(
    dio: transport.dio,
    cookieJar: transport.jar,
  );
  addTearDown(client.close);
  return client;
}

Map<String, Object?> _errorBody(String code, {String? message}) {
  return <String, Object?>{
    'error': <String, Object?>{
      'code': code,
      'message': message ?? 'The server refused the request.',
    },
  };
}

void main() {
  group('ResourceApiClient.fetchBootstrap', () {
    test('requests the bootstrap path and parses the body', () async {
      final adapter = ScriptedHttpAdapter(
        (request) async => jsonResponse(bootstrapJson()),
      );
      final client = _clientFor(adapter);

      final bootstrap = await client.fetchBootstrap();

      expect(bootstrap.enabled, isTrue);
      expect(bootstrap.packages.single.key, 'student.home');
      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.single.options.method, 'GET');
      expect(
        adapter.requests.single.options.uri.path,
        endsWith('/resources/bootstrap/'),
      );
    });

    test('returns the disabled state on 503 resources_unavailable', () async {
      final adapter = ScriptedHttpAdapter(
        (request) async =>
            jsonResponse(_errorBody('resources_unavailable'), statusCode: 503),
      );
      final client = _clientFor(adapter);

      final bootstrap = await client.fetchBootstrap();

      expect(bootstrap.enabled, isFalse);
      expect(bootstrap.packages, isEmpty);
    });

    test(
      'returns the disabled state when the body says enabled: false',
      () async {
        final adapter = ScriptedHttpAdapter(
          (request) async => jsonResponse(bootstrapJson(enabled: false)),
        );
        final client = _clientFor(adapter);

        final bootstrap = await client.fetchBootstrap();

        expect(bootstrap.enabled, isFalse);
      },
    );

    test('maps 401 to a backend failure with the server code', () async {
      final adapter = ScriptedHttpAdapter(
        (request) async => jsonResponse(
          _errorBody('authentication_required', message: 'Session expired.'),
          statusCode: 401,
        ),
      );
      final client = _clientFor(adapter);

      await expectLater(
        client.fetchBootstrap(),
        throwsA(
          isA<ResourceBackendFailure>()
              .having((failure) => failure.statusCode, 'statusCode', 401)
              .having(
                (failure) => failure.code,
                'code',
                'authentication_required',
              )
              .having(
                (failure) => failure.message,
                'message',
                'Session expired.',
              ),
        ),
      );
    });

    test('maps 401 without an envelope to the default backend code', () async {
      final adapter = ScriptedHttpAdapter(
        (request) async => jsonResponse(<String, Object?>{}, statusCode: 401),
      );
      final client = _clientFor(adapter);

      await expectLater(
        client.fetchBootstrap(),
        throwsA(
          isA<ResourceBackendFailure>().having(
            (failure) => failure.code,
            'code',
            'authentication_required',
          ),
        ),
      );
    });

    test('treats 304 as an invalid response, not a cache hit', () async {
      final adapter = ScriptedHttpAdapter(
        (request) async => jsonResponse(<String, Object?>{}, statusCode: 304),
      );
      final client = _clientFor(adapter);

      await expectLater(
        client.fetchBootstrap(),
        throwsA(
          isA<ResourceInvalidResponseFailure>().having(
            (failure) => failure.message,
            'message',
            contains('304'),
          ),
        ),
      );
    });

    test('rejects a non-JSON body', () async {
      final adapter = ScriptedHttpAdapter(
        (request) async => textResponse('<html></html>'),
      );
      final client = _clientFor(adapter);

      await expectLater(
        client.fetchBootstrap(),
        throwsA(isA<ResourceInvalidResponseFailure>()),
      );
    });

    test('rejects malformed JSON', () async {
      final adapter = ScriptedHttpAdapter(
        (request) async =>
            textResponse('{"enabled": tru', contentType: 'application/json'),
      );
      final client = _clientFor(adapter);

      await expectLater(
        client.fetchBootstrap(),
        throwsA(isA<ResourceInvalidResponseFailure>()),
      );
    });

    test(
      'maps an unexpected status with an envelope to a backend failure',
      () async {
        final adapter = ScriptedHttpAdapter(
          (request) async =>
              jsonResponse(_errorBody('teapot'), statusCode: 418),
        );
        final client = _clientFor(adapter);

        await expectLater(
          client.fetchBootstrap(),
          throwsA(
            isA<ResourceBackendFailure>()
                .having((failure) => failure.statusCode, 'statusCode', 418)
                .having((failure) => failure.code, 'code', 'teapot'),
          ),
        );
      },
    );

    test('maps an unexpected status without an envelope to invalid', () async {
      final adapter = ScriptedHttpAdapter(
        (request) async => jsonResponse(<String, Object?>{}, statusCode: 418),
      );
      final client = _clientFor(adapter);

      await expectLater(
        client.fetchBootstrap(),
        throwsA(isA<ResourceInvalidResponseFailure>()),
      );
    });
  });

  group('ResourceApiClient.fetchManifest', () {
    test('requests the pinned version and parses the manifest', () async {
      final adapter = ScriptedHttpAdapter(
        (request) async => jsonResponse(manifestJson()),
      );
      final client = _clientFor(adapter);

      final manifest = await client.fetchManifest(
        key: 'student.home',
        version: 3,
      );

      expect(manifest.key, 'student.home');
      expect(manifest.version, 3);
      final request = adapter.requests.single.options;
      expect(request.method, 'GET');
      expect(request.uri.path, endsWith('/packages/student.home/manifest/'));
      expect(request.uri.queryParameters['version'], '3');
    });

    test('rejects a manifest that describes another package', () async {
      final adapter = ScriptedHttpAdapter(
        (request) async => jsonResponse(manifestJson(version: 4)),
      );
      final client = _clientFor(adapter);

      await expectLater(
        client.fetchManifest(key: 'student.home', version: 3),
        throwsA(
          isA<ResourceInvalidResponseFailure>().having(
            (failure) => failure.message,
            'message',
            contains('describes a different package'),
          ),
        ),
      );
    });

    test(
      'maps 404 to ResourceNotFoundFailure for the pinned package',
      () async {
        final adapter = ScriptedHttpAdapter(
          (request) async =>
              jsonResponse(_errorBody('package_not_found'), statusCode: 404),
        );
        final client = _clientFor(adapter);

        await expectLater(
          client.fetchManifest(key: 'student.home', version: 3),
          throwsA(
            isA<ResourceNotFoundFailure>()
                .having((failure) => failure.key, 'key', 'student.home')
                .having((failure) => failure.version, 'version', 3),
          ),
        );
      },
    );

    test('maps 410 to ResourceRevokedFailure with the server reason', () async {
      final adapter = ScriptedHttpAdapter(
        (request) async =>
            jsonResponse(_errorBody('permission_revoked'), statusCode: 410),
      );
      final client = _clientFor(adapter);

      await expectLater(
        client.fetchManifest(key: 'student.home', version: 3),
        throwsA(
          isA<ResourceRevokedFailure>().having(
            (failure) => failure.reason,
            'reason',
            'permission_revoked',
          ),
        ),
      );
    });

    test('maps 409 to ResourceIncompatibleClientFailure', () async {
      final adapter = ScriptedHttpAdapter(
        (request) async =>
            jsonResponse(_errorBody('incompatible_client'), statusCode: 409),
      );
      final client = _clientFor(adapter);

      await expectLater(
        client.fetchManifest(key: 'student.home', version: 3),
        throwsA(
          isA<ResourceIncompatibleClientFailure>().having(
            (failure) => failure.reason,
            'reason',
            'incompatible_client',
          ),
        ),
      );
    });

    test('reads retry-after seconds from the error body', () async {
      final adapter = ScriptedHttpAdapter(
        (request) async => jsonResponse(<String, Object?>{
          'error': <String, Object?>{
            'code': 'too_many_attempts',
            'message': 'Slow down.',
            'retry_after': 30,
          },
        }, statusCode: 429),
      );
      final client = _clientFor(adapter);

      await expectLater(
        client.fetchManifest(key: 'student.home', version: 3),
        throwsA(
          isA<ResourceBackendFailure>().having(
            (failure) => failure.retryAfterSeconds,
            'retryAfterSeconds',
            30,
          ),
        ),
      );
    });

    test('reads retry-after seconds from the header', () async {
      final adapter = ScriptedHttpAdapter(
        (request) async => jsonResponse(
          _errorBody('too_many_attempts'),
          statusCode: 429,
          headers: <String, List<String>>{
            'retry-after': <String>['12'],
          },
        ),
      );
      final client = _clientFor(adapter);

      await expectLater(
        client.fetchManifest(key: 'student.home', version: 3),
        throwsA(
          isA<ResourceBackendFailure>().having(
            (failure) => failure.retryAfterSeconds,
            'retryAfterSeconds',
            12,
          ),
        ),
      );
    });

    test('treats 304 as an invalid response, not a cache hit', () async {
      final adapter = ScriptedHttpAdapter(
        (request) async => jsonResponse(<String, Object?>{}, statusCode: 304),
      );
      final client = _clientFor(adapter);

      await expectLater(
        client.fetchManifest(key: 'student.home', version: 3),
        throwsA(
          isA<ResourceInvalidResponseFailure>().having(
            (failure) => failure.message,
            'message',
            contains('304'),
          ),
        ),
      );
    });

    test('maps 503 to a backend failure with resources_unavailable', () async {
      final adapter = ScriptedHttpAdapter(
        (request) async =>
            jsonResponse(_errorBody('resources_unavailable'), statusCode: 503),
      );
      final client = _clientFor(adapter);

      await expectLater(
        client.fetchManifest(key: 'student.home', version: 3),
        throwsA(
          isA<ResourceBackendFailure>().having(
            (failure) => failure.code,
            'code',
            'resources_unavailable',
          ),
        ),
      );
    });

    test(
      'maps 403 without an envelope to the default permission code',
      () async {
        final adapter = ScriptedHttpAdapter(
          (request) async => jsonResponse(<String, Object?>{}, statusCode: 403),
        );
        final client = _clientFor(adapter);

        await expectLater(
          client.fetchManifest(key: 'student.home', version: 3),
          throwsA(
            isA<ResourceBackendFailure>().having(
              (failure) => failure.code,
              'code',
              'permission_denied',
            ),
          ),
        );
      },
    );
  });
}
