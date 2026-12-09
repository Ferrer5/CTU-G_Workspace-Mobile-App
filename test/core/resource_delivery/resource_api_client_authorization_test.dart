import 'dart:convert';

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

Future<ResourceApiClient> _clientWithCsrf(ScriptedHttpAdapter adapter) async {
  final transport = createTransport(adapter);
  await seedCsrfCookie(transport.jar);
  final client = ResourceApiClient(
    dio: transport.dio,
    cookieJar: transport.jar,
  );
  addTearDown(client.close);
  return client;
}

const List<PackageVersionRef> _onePackage = <PackageVersionRef>[
  PackageVersionRef(key: 'student.home', version: 3),
];

void main() {
  group('ResourceApiClient.checkAuthorization', () {
    test('posts the exact body with the CSRF token and Origin', () async {
      final adapter = ScriptedHttpAdapter((request) async {
        expect(request.options.method, 'POST');
        expect(
          request.options.uri.path,
          endsWith('/resources/authorization/check/'),
        );
        expect(request.options.headers['X-CSRFToken'], 'csrf-token');
        expect(
          request.options.headers['Origin'],
          'https://resource.example.test',
        );
        expect(jsonDecode(request.body!), <String, Object?>{
          'packages': <Object?>[
            <String, Object?>{'key': 'student.home', 'version': 3},
            <String, Object?>{'key': 'treasurer.fees', 'version': 1},
          ],
        });
        return jsonResponse(
          authorizationCheckJson(
            results: <Map<String, Object?>>[
              <String, Object?>{
                'key': 'student.home',
                'version': 3,
                'status': 'authorized',
              },
              <String, Object?>{
                'key': 'treasurer.fees',
                'version': 1,
                'status': 'revoked',
                'reason': 'permission_revoked',
              },
            ],
          ),
        );
      });
      final client = await _clientWithCsrf(adapter);

      final check = await client.checkAuthorization(
        packages: const <PackageVersionRef>[
          PackageVersionRef(key: 'student.home', version: 3),
          PackageVersionRef(key: 'treasurer.fees', version: 1),
        ],
      );

      expect(check.isAuthorized(key: 'student.home', version: 3), isTrue);
      expect(check.isAuthorized(key: 'treasurer.fees', version: 1), isFalse);
    });

    test('fails clearly when the CSRF cookie is missing', () async {
      final adapter = ScriptedHttpAdapter(
        (request) async => jsonResponse(authorizationCheckJson()),
      );
      final client = _clientFor(adapter);

      await expectLater(
        client.checkAuthorization(packages: _onePackage),
        throwsA(
          isA<ResourceInvalidResponseFailure>().having(
            (failure) => failure.message,
            'message',
            contains('CSRF'),
          ),
        ),
      );
      expect(adapter.requests, isEmpty);
    });

    test('refuses an empty package list before sending anything', () async {
      final adapter = ScriptedHttpAdapter(
        (request) async => jsonResponse(authorizationCheckJson()),
      );
      final client = _clientFor(adapter);

      await expectLater(
        client.checkAuthorization(packages: const <PackageVersionRef>[]),
        throwsA(isA<ResourceInvalidResponseFailure>()),
      );
      expect(adapter.requests, isEmpty);
    });

    test('refuses more than 20 packages before sending anything', () async {
      final adapter = ScriptedHttpAdapter(
        (request) async => jsonResponse(authorizationCheckJson()),
      );
      final client = _clientFor(adapter);

      await expectLater(
        client.checkAuthorization(
          packages: <PackageVersionRef>[
            for (
              var index = 0;
              index <= ResourceApiClient.maxAuthorizationCheckItems;
              index++
            )
              PackageVersionRef(key: 'student.home', version: index + 1),
          ],
        ),
        throwsA(isA<ResourceInvalidResponseFailure>()),
      );
      expect(adapter.requests, isEmpty);
    });

    test('maps 400 to a backend failure with the server code', () async {
      final adapter = ScriptedHttpAdapter(
        (request) async => jsonResponse(<String, Object?>{
          'error': <String, Object?>{
            'code': 'invalid_request',
            'message': 'Too many packages.',
          },
        }, statusCode: 400),
      );
      final client = await _clientWithCsrf(adapter);

      await expectLater(
        client.checkAuthorization(packages: _onePackage),
        throwsA(
          isA<ResourceBackendFailure>()
              .having((failure) => failure.statusCode, 'statusCode', 400)
              .having((failure) => failure.code, 'code', 'invalid_request'),
        ),
      );
    });

    test(
      'maps 401 to a backend failure so the app returns to sign-in',
      () async {
        final adapter = ScriptedHttpAdapter(
          (request) async => jsonResponse(<String, Object?>{
            'error': <String, Object?>{
              'code': 'authentication_required',
              'message': 'Session expired.',
            },
          }, statusCode: 401),
        );
        final client = await _clientWithCsrf(adapter);

        await expectLater(
          client.checkAuthorization(packages: _onePackage),
          throwsA(
            isA<ResourceBackendFailure>().having(
              (failure) => failure.statusCode,
              'statusCode',
              401,
            ),
          ),
        );
      },
    );

    test('rejects a malformed check body', () async {
      final adapter = ScriptedHttpAdapter(
        (request) async => jsonResponse(<String, Object?>{'results': 'no'}),
      );
      final client = await _clientWithCsrf(adapter);

      await expectLater(
        client.checkAuthorization(packages: _onePackage),
        throwsA(isA<ResourceInvalidResponseFailure>()),
      );
    });
  });
}
