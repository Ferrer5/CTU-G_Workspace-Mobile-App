import 'package:ctug_mobile/core/resource_delivery/resource_api_client.dart';
import 'package:ctug_mobile/core/resource_delivery/resource_failure.dart';
import 'package:dio/dio.dart';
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

void main() {
  group('ResourceApiClient.fetchContent', () {
    test('returns the archive bytes and pins the version', () async {
      final adapter = ScriptedHttpAdapter(
        (request) async => bytesResponse(<int>[1, 2, 3, 4]),
      );
      final client = _clientFor(adapter);

      final bytes = await client.fetchContent(
        key: 'student.home',
        version: 3,
        maxBytes: 1024,
      );

      expect(bytes, <int>[1, 2, 3, 4]);
      final request = adapter.requests.single.options;
      expect(request.method, 'GET');
      expect(request.uri.path, endsWith('/packages/student.home/archive/'));
      expect(request.uri.queryParameters['version'], '3');
      expect(request.responseType, ResponseType.stream);
    });

    test('accepts a body exactly at the cap', () async {
      final adapter = ScriptedHttpAdapter(
        (request) async => bytesResponse(<int>[1, 2, 3, 4]),
      );
      final client = _clientFor(adapter);

      final bytes = await client.fetchContent(
        key: 'student.home',
        version: 3,
        maxBytes: 4,
      );

      expect(bytes, hasLength(4));
    });

    test(
      'rejects a declared Content-Length over the cap before reading',
      () async {
        final adapter = ScriptedHttpAdapter(
          (request) async => bytesResponse(
            <int>[1, 2, 3],
            headers: <String, List<String>>{
              'content-length': <String>['999'],
            },
          ),
        );
        final client = _clientFor(adapter);

        await expectLater(
          client.fetchContent(key: 'student.home', version: 3, maxBytes: 10),
          throwsA(
            isA<ResourceTooLargeFailure>()
                .having((failure) => failure.limitBytes, 'limitBytes', 10)
                .having(
                  (failure) => failure.declaredBytes,
                  'declaredBytes',
                  999,
                ),
          ),
        );
      },
    );

    test(
      'aborts on the first chunk that pushes the total over the cap',
      () async {
        final adapter = ScriptedHttpAdapter(
          (request) async => chunkedResponse(<List<int>>[
            <int>[1, 2, 3, 4, 5, 6],
            <int>[7, 8, 9, 10, 11, 12],
            <int>[13, 14],
          ]),
        );
        final client = _clientFor(adapter);

        await expectLater(
          client.fetchContent(key: 'student.home', version: 3, maxBytes: 10),
          throwsA(
            isA<ResourceTooLargeFailure>()
                .having((failure) => failure.limitBytes, 'limitBytes', 10)
                .having(
                  (failure) => failure.declaredBytes,
                  'declaredBytes',
                  null,
                ),
          ),
        );
      },
    );

    test('refuses a non-positive cap', () async {
      final adapter = ScriptedHttpAdapter(
        (request) async => bytesResponse(<int>[1]),
      );
      final client = _clientFor(adapter);

      await expectLater(
        client.fetchContent(key: 'student.home', version: 3, maxBytes: 0),
        throwsA(isA<ArgumentError>()),
      );
      expect(adapter.requests, isEmpty);
    });

    test('treats 304 on the archive as an invalid response', () async {
      final adapter = ScriptedHttpAdapter(
        (request) async => bytesResponse(
          <int>[],
          statusCode: 304,
          contentType: 'application/octet-stream',
        ),
      );
      final client = _clientFor(adapter);

      await expectLater(
        client.fetchContent(key: 'student.home', version: 3, maxBytes: 1024),
        throwsA(
          isA<ResourceInvalidResponseFailure>().having(
            (failure) => failure.message,
            'message',
            contains('304'),
          ),
        ),
      );
    });

    test('maps 404 with an error body to ResourceNotFoundFailure', () async {
      final adapter = ScriptedHttpAdapter(
        (request) async => jsonResponse(<String, Object?>{
          'error': <String, Object?>{
            'code': 'package_not_found',
            'message': 'The package is not available.',
          },
        }, statusCode: 404),
      );
      final client = _clientFor(adapter);

      await expectLater(
        client.fetchContent(key: 'student.home', version: 3, maxBytes: 1024),
        throwsA(
          isA<ResourceNotFoundFailure>()
              .having((failure) => failure.key, 'key', 'student.home')
              .having((failure) => failure.version, 'version', 3),
        ),
      );
    });

    test('maps 410 to ResourceRevokedFailure', () async {
      final adapter = ScriptedHttpAdapter(
        (request) async => jsonResponse(<String, Object?>{
          'error': <String, Object?>{
            'code': 'permission_revoked',
            'message': 'No longer authorized.',
          },
        }, statusCode: 410),
      );
      final client = _clientFor(adapter);

      await expectLater(
        client.fetchContent(key: 'student.home', version: 3, maxBytes: 1024),
        throwsA(
          isA<ResourceRevokedFailure>().having(
            (failure) => failure.reason,
            'reason',
            'permission_revoked',
          ),
        ),
      );
    });

    test('maps 401 on the archive to a backend failure', () async {
      final adapter = ScriptedHttpAdapter(
        (request) async => jsonResponse(<String, Object?>{
          'error': <String, Object?>{
            'code': 'authentication_required',
            'message': 'Session expired.',
          },
        }, statusCode: 401),
      );
      final client = _clientFor(adapter);

      await expectLater(
        client.fetchContent(key: 'student.home', version: 3, maxBytes: 1024),
        throwsA(
          isA<ResourceBackendFailure>().having(
            (failure) => failure.statusCode,
            'statusCode',
            401,
          ),
        ),
      );
    });

    test(
      'maps an error body that is not JSON to the default failure',
      () async {
        final adapter = ScriptedHttpAdapter(
          (request) async => textResponse(
            '<html>gateway error</html>',
            statusCode: 410,
            contentType: 'text/html',
          ),
        );
        final client = _clientFor(adapter);

        await expectLater(
          client.fetchContent(key: 'student.home', version: 3, maxBytes: 1024),
          throwsA(
            isA<ResourceRevokedFailure>()
                .having((failure) => failure.reason, 'reason', isNull)
                .having((failure) => failure.key, 'key', 'student.home'),
          ),
        );
      },
    );
  });
}
