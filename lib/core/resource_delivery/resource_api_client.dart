import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';

import 'package_manifest.dart';
import 'resource_failure.dart';

/// One package named in an authorization check request body (contract §9).
final class PackageVersionRef {
  const PackageVersionRef({required this.key, required this.version});

  /// Package identifier; the server re-authorizes from the session, never from
  /// this value.
  final String key;

  /// Package version to ask about.
  final int version;
}

/// The four resource endpoints of the pilot contract (RD-0 consolidation
/// option B: the bootstrap carries the package list, so there is no separate
/// "available packages" call).
///
/// The client is built like `AuthApiClient`: the same Dio conventions (base
/// URL, JSON content type, plain response type, timeouts) and the shared cookie
/// jar, so the session cookie rides along without any new auth code. It never
/// logs a URL with credentials, a cookie, or package content.
///
/// RD-3 has no retry and no resume: one attempt, mapped failures only.
class ResourceApiClient {
  ResourceApiClient({
    required this.dio,
    required this.cookieJar,
    Dio? archiveDio,
  }) : archiveDio = archiveDio ?? dio {
    dio.interceptors.add(CookieManager(cookieJar));
    if (!identical(this.archiveDio, dio)) {
      this.archiveDio.interceptors.add(CookieManager(cookieJar));
    }
  }

  /// `GET resources/bootstrap/` — bootstrap plus package list (contract §5).
  static const String bootstrapPath = 'resources/bootstrap/';

  /// `POST resources/authorization/check/` (contract §9).
  static const String authorizationCheckPath = 'resources/authorization/check/';

  /// Most packages one authorization check may name.
  static const int maxAuthorizationCheckItems =
      resourceMaxAuthorizationCheckItems;

  /// Cookie names the Workspace server uses for CSRF. Kept in step with
  /// `auth_api_client.dart` without importing the auth layer.
  static const Set<String> _csrfCookieNames = {
    'csrftoken',
    'ctug_review_sandbox_csrf',
  };

  /// Upper bound for an error body read from the content stream.
  static const int _maxErrorBodyBytes = 8 * 1024;

  /// `GET resources/packages/{key}/manifest/?version=<int>` (contract §7).
  static String manifestPath({required String key, required int version}) =>
      'resources/packages/$key/manifest/?version=$version';

  /// `GET resources/packages/{key}/archive/?version=<int>` (contract §8).
  ///
  /// In the pilot the body is the single JSON document, but the route and this
  /// method stay byte-oriented so a later ZIP needs no new call.
  static String archivePath({required String key, required int version}) =>
      'resources/packages/$key/archive/?version=$version';

  /// JSON transport: same conventions as the auth client.
  final Dio dio;

  /// Byte transport for the content body. It never decodes JSON and it aborts
  /// as soon as the received size exceeds the caller's cap.
  final Dio archiveDio;

  /// The shared cookie jar; the session cookie and the CSRF cookie live here.
  final CookieJar cookieJar;

  /// Fetches the bootstrap, which also carries the package list.
  ///
  /// `enabled: false` and HTTP 503 `resources_unavailable` both return
  /// [ResourceBootstrap.disabled]: the feature being off is a normal result,
  /// not an error.
  Future<ResourceBootstrap> fetchBootstrap() async {
    final response = await _sendJson('GET', bootstrapPath);
    if (response.statusCode == 503) {
      return const ResourceBootstrap.disabled();
    }
    _ensureSuccess(
      response.statusCode,
      response.body,
      retryAfterHeader: response.retryAfterHeader,
    );
    final bootstrap = ResourceBootstrap.tryParse(response.body);
    if (bootstrap == null) {
      throw const ResourceInvalidResponseFailure();
    }
    return bootstrap;
  }

  /// Fetches and parses the manifest for one pinned package version.
  Future<PackageManifest> fetchManifest({
    required String key,
    required int version,
  }) async {
    final reference = PackageVersionRef(key: key, version: version);
    final response = await _sendJson(
      'GET',
      manifestPath(key: key, version: version),
    );
    _ensureSuccess(
      response.statusCode,
      response.body,
      retryAfterHeader: response.retryAfterHeader,
      package: reference,
    );
    final manifest = PackageManifest.tryParse(response.body);
    if (manifest == null) {
      throw const ResourceInvalidResponseFailure();
    }
    if (manifest.key != key || manifest.version != version) {
      throw const ResourceInvalidResponseFailure(
        'The manifest describes a different package than the one requested.',
      );
    }
    return manifest;
  }

  /// Fetches the raw content bytes, capped at [maxBytes].
  ///
  /// The transport is a stream: a declared `Content-Length` over the cap fails
  /// before anything is read, and the read aborts on the first chunk that
  /// pushes the total over the cap (security review T18). [maxBytes] is
  /// `min(manifest file bytes, resourceMaxPackageBytes)` for the caller.
  Future<List<int>> fetchContent({
    required String key,
    required int version,
    required int maxBytes,
  }) async {
    if (maxBytes <= 0) {
      throw ArgumentError.value(maxBytes, 'maxBytes', 'must be positive');
    }
    final reference = PackageVersionRef(key: key, version: version);
    late final Response<ResponseBody> response;
    try {
      response = await archiveDio.request<ResponseBody>(
        archivePath(key: key, version: version),
        options: Options(
          method: 'GET',
          responseType: ResponseType.stream,
          validateStatus: (_) => true,
        ),
      );
    } on DioException catch (error) {
      throw _mapDioFailure(error);
    }

    final statusCode = response.statusCode;
    final body = response.data;
    if (statusCode == null || body == null) {
      throw const ResourceInvalidResponseFailure();
    }
    if (statusCode != 200) {
      final errorBody = await _readErrorJson(body);
      throw _failureForStatus(
        statusCode,
        errorBody,
        retryAfterHeader: response.headers.value('retry-after'),
        package: reference,
      );
    }

    final declaredBytes = _declaredContentLength(response.headers);
    if (declaredBytes != null && declaredBytes > maxBytes) {
      throw ResourceTooLargeFailure(
        limitBytes: maxBytes,
        declaredBytes: declaredBytes,
      );
    }

    final received = BytesBuilder(copy: false);
    try {
      await for (final chunk in body.stream) {
        received.add(chunk);
        if (received.length > maxBytes) {
          throw ResourceTooLargeFailure(
            limitBytes: maxBytes,
            declaredBytes: declaredBytes,
          );
        }
      }
    } on DioException catch (error) {
      throw _mapDioFailure(error);
    }
    return received.takeBytes();
  }

  /// Asks the server whether the named packages are still authorized.
  ///
  /// Sends exactly `{"packages":[{"key":..,"version":..}]}` with the CSRF token
  /// from the cookie jar and the base URL's `Origin`. A missing CSRF cookie is a
  /// clear failure rather than a guess.
  Future<PackageAuthorizationCheck> checkAuthorization({
    required List<PackageVersionRef> packages,
  }) async {
    if (packages.isEmpty || packages.length > maxAuthorizationCheckItems) {
      throw const ResourceInvalidResponseFailure(
        'An authorization check must name between 1 and 20 packages.',
      );
    }
    final csrfToken = await _readCsrfToken();
    if (csrfToken == null) {
      throw const ResourceInvalidResponseFailure(
        'The resource server did not provide a CSRF cookie.',
      );
    }
    final response = await _sendJson(
      'POST',
      authorizationCheckPath,
      body: <String, Object?>{
        'packages': [
          for (final package in packages)
            <String, Object?>{'key': package.key, 'version': package.version},
        ],
      },
      headers: <String, Object?>{
        'X-CSRFToken': csrfToken,
        'Origin': Uri.parse(dio.options.baseUrl).origin,
      },
    );
    _ensureSuccess(
      response.statusCode,
      response.body,
      retryAfterHeader: response.retryAfterHeader,
    );
    final check = PackageAuthorizationCheck.tryParse(response.body);
    if (check == null) {
      throw const ResourceInvalidResponseFailure();
    }
    return check;
  }

  /// Closes both transports.
  void close() {
    dio.close(force: true);
    if (!identical(archiveDio, dio)) {
      archiveDio.close(force: true);
    }
  }

  /// Sends one JSON request and returns its status, decoded body and the
  /// `Retry-After` header.
  ///
  /// A non-JSON content type is [ResourceInvalidResponseFailure]: every resource
  /// endpoint answers JSON, and the only byte endpoint has its own transport.
  Future<_JsonResponse> _sendJson(
    String method,
    String path, {
    Map<String, Object?>? body,
    Map<String, Object?>? headers,
  }) async {
    late final Response<dynamic> response;
    try {
      response = await dio.request<dynamic>(
        path,
        data: body,
        options: Options(
          method: method,
          headers: headers,
          validateStatus: (_) => true,
        ),
      );
    } on DioException catch (error) {
      throw _mapDioFailure(error);
    }
    final statusCode = response.statusCode;
    if (statusCode == null) {
      throw const ResourceInvalidResponseFailure();
    }
    return _JsonResponse(
      statusCode: statusCode,
      body: _decodeJsonBody(response),
      retryAfterHeader: response.headers.value('retry-after'),
    );
  }

  /// Throws unless the response is exactly `200 OK`.
  void _ensureSuccess(
    int statusCode,
    Object? body, {
    String? retryAfterHeader,
    PackageVersionRef? package,
  }) {
    if (statusCode == 200) {
      return;
    }
    throw _failureForStatus(
      statusCode,
      body,
      retryAfterHeader: retryAfterHeader,
      package: package,
    );
  }

  /// Maps a non-`200` response to the failure the caller must act on.
  ///
  /// `304` is deliberately a failure and not a cache hit: RD-3 sends no
  /// conditional headers, so a `304` answers a request this client never made.
  ResourceFailure _failureForStatus(
    int statusCode,
    Object? body, {
    String? retryAfterHeader,
    PackageVersionRef? package,
  }) {
    if (statusCode == 304) {
      return const ResourceInvalidResponseFailure(
        'The resource server answered 304 Not Modified, but this client sends '
        'no conditional headers.',
      );
    }
    if (statusCode == 206) {
      return const ResourceInvalidResponseFailure(
        'The resource server returned a partial body to a request that did not '
        'ask for one.',
      );
    }
    final error = _parseErrorEnvelope(body);
    final code = error?.code;
    final message = error?.message;
    final retryAfterSeconds = _retryAfterSeconds(
      error?.retryAfter,
      retryAfterHeader,
    );
    switch (statusCode) {
      case 401:
        return ResourceBackendFailure(
          statusCode: 401,
          code: code ?? 'authentication_required',
          message: message ?? 'The session has expired.',
        );
      case 403:
        return ResourceBackendFailure(
          statusCode: 403,
          code: code ?? 'permission_denied',
          message: message ?? 'This account may not use the resource feature.',
        );
      case 404:
        return package == null
            ? ResourceBackendFailure(
                statusCode: 404,
                code: code ?? 'not_found',
                message: message ?? 'The resource endpoint is not available.',
              )
            : ResourceNotFoundFailure(
                key: package.key,
                version: package.version,
                message: message ?? 'The package is not available.',
              );
      case 409:
        return ResourceIncompatibleClientFailure(
          reason: code ?? 'incompatible_client',
          message:
              message ?? 'This build cannot use the package the server offers.',
        );
      case 410:
        return package == null
            ? ResourceBackendFailure(
                statusCode: 410,
                code: code ?? 'package_revoked',
                message: message ?? 'The resource is no longer available.',
              )
            : ResourceRevokedFailure(
                key: package.key,
                version: package.version,
                reason: code,
                message:
                    message ?? 'The server no longer authorizes this package.',
              );
      case 429:
        return ResourceBackendFailure(
          statusCode: 429,
          code: code ?? 'too_many_attempts',
          message: message ?? 'Too many resource requests. Try again shortly.',
          retryAfterSeconds: retryAfterSeconds,
        );
      case 503:
        return ResourceBackendFailure(
          statusCode: 503,
          code: code ?? 'resources_unavailable',
          message: message ?? 'The resource feature is unavailable.',
        );
    }
    if (error == null) {
      return const ResourceInvalidResponseFailure();
    }
    return ResourceBackendFailure(
      statusCode: statusCode,
      code: code!,
      message: message!,
      retryAfterSeconds: retryAfterSeconds,
    );
  }

  /// Decodes a JSON response body, or throws [ResourceInvalidResponseFailure].
  Object? _decodeJsonBody(Response<dynamic> response) {
    final contentType = response.headers.value(Headers.contentTypeHeader);
    final mediaType = contentType?.split(';').first.trim().toLowerCase();
    if (mediaType != Headers.jsonContentType &&
        !(mediaType?.endsWith('+json') ?? false)) {
      throw const ResourceInvalidResponseFailure(
        'The resource server did not return JSON.',
      );
    }
    final data = response.data;
    if (data is! String) {
      throw const ResourceInvalidResponseFailure();
    }
    try {
      return jsonDecode(data);
    } on FormatException {
      throw const ResourceInvalidResponseFailure(
        'The resource server returned malformed JSON.',
      );
    }
  }

  /// Reads at most [_maxErrorBodyBytes] of an error body and decodes it, or
  /// returns null when it is not JSON.
  ///
  /// The cap matters: an error response must never be able to make the client
  /// buffer an unbounded body.
  Future<Object?> _readErrorJson(ResponseBody body) async {
    final received = BytesBuilder(copy: false);
    try {
      await for (final chunk in body.stream) {
        received.add(chunk);
        if (received.length >= _maxErrorBodyBytes) {
          break;
        }
      }
    } on DioException {
      return null;
    }
    final bytes = received.takeBytes();
    final capped = bytes.length > _maxErrorBodyBytes
        ? bytes.sublist(0, _maxErrorBodyBytes)
        : bytes;
    try {
      return jsonDecode(utf8.decode(capped, allowMalformed: true));
    } on FormatException {
      return null;
    }
  }

  /// The `Content-Length` the server declared, or null when it sent none.
  static int? _declaredContentLength(Headers headers) {
    final raw = headers.value(Headers.contentLengthHeader);
    final parsed = raw == null ? null : int.tryParse(raw.trim());
    if (parsed == null || parsed <= 0) {
      return null;
    }
    return parsed;
  }

  /// The CSRF token from the shared cookie jar, or null when it is absent.
  Future<String?> _readCsrfToken() async {
    final cookies = await cookieJar.loadForRequest(
      Uri.parse(dio.options.baseUrl),
    );
    for (final cookie in cookies) {
      if (_csrfCookieNames.contains(cookie.name) && cookie.value.isNotEmpty) {
        return cookie.value;
      }
    }
    return null;
  }

  static _ErrorEnvelope? _parseErrorEnvelope(Object? body) {
    if (body is! Map<String, dynamic>) {
      return null;
    }
    final error = body['error'];
    if (error is! Map<String, dynamic>) {
      return null;
    }
    final code = error['code'];
    final message = error['message'];
    if (code is! String ||
        code.isEmpty ||
        message is! String ||
        message.isEmpty) {
      return null;
    }
    return _ErrorEnvelope(
      code: code,
      message: message,
      retryAfter: error['retry_after'],
    );
  }

  /// A sane `Retry-After` (body `retry_after` first, header second), or null.
  static int? _retryAfterSeconds(Object? bodyValue, String? headerValue) {
    int? seconds;
    if (bodyValue is int) {
      seconds = bodyValue;
    } else if (bodyValue is String) {
      seconds = int.tryParse(bodyValue.trim());
    }
    seconds ??= headerValue == null ? null : int.tryParse(headerValue.trim());
    if (seconds == null || seconds < 0 || seconds > 86400) {
      return null;
    }
    return seconds;
  }

  static ResourceFailure _mapDioFailure(DioException error) {
    if (error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.sendTimeout ||
        error.type == DioExceptionType.receiveTimeout) {
      return const ResourceTimeoutFailure();
    }
    if (error.type == DioExceptionType.connectionError ||
        error.error is SocketException) {
      return const ResourceNetworkFailure();
    }
    return const ResourceInvalidResponseFailure(
      'The resource request could not be completed.',
    );
  }
}

/// One decoded JSON response of the resource endpoints.
final class _JsonResponse {
  const _JsonResponse({
    required this.statusCode,
    required this.body,
    this.retryAfterHeader,
  });

  final int statusCode;
  final Object? body;
  final String? retryAfterHeader;
}

/// The contract's `{"error": {"code": ..., "message": ...}}` envelope.
final class _ErrorEnvelope {
  const _ErrorEnvelope({
    required this.code,
    required this.message,
    this.retryAfter,
  });

  final String code;
  final String message;
  final Object? retryAfter;
}

/// Builds a client with the same Dio conventions as `createAuthApiClient`,
/// plus a separate byte transport for the archive body.
///
/// The separate transport exists because `createAuthApiClient` forces
/// `ResponseType.plain` and rejects non-JSON bodies
/// (`MOBILE_RESOURCE_ARCHITECTURE_SPECIFICATION.md` §9, item 1).
ResourceApiClient createResourceApiClient({
  required Uri baseUrl,
  required CookieJar cookieJar,
  Dio? dio,
  Dio? archiveDio,
}) {
  final jsonDio =
      dio ??
      Dio(
        BaseOptions(
          baseUrl: baseUrl.toString(),
          connectTimeout: const Duration(seconds: 10),
          sendTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 15),
          contentType: Headers.jsonContentType,
          responseType: ResponseType.plain,
          headers: {Headers.acceptHeader: Headers.jsonContentType},
        ),
      );
  final bytesDio =
      archiveDio ??
      (dio == null
          ? Dio(
              BaseOptions(
                baseUrl: baseUrl.toString(),
                connectTimeout: const Duration(seconds: 10),
                receiveTimeout: const Duration(seconds: 60),
                responseType: ResponseType.stream,
                headers: {
                  Headers.acceptHeader: 'application/zip, application/json',
                },
              ),
            )
          : null);
  return ResourceApiClient(
    dio: jsonDio,
    cookieJar: cookieJar,
    archiveDio: bytesDio,
  );
}
