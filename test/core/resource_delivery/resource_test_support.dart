import 'dart:convert';
import 'dart:typed_data';

import 'package:ctug_mobile/core/resource_delivery/package_integrity.dart';
import 'package:ctug_mobile/core/resource_delivery/package_manifest.dart';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';

/// The base URL every resource test uses.
const String resourceBaseUrl = 'https://resource.example.test/api/v1/';

/// Cookie storage that never touches the file system.
class MemoryCookieStorage extends Storage {
  final values = <String, String>{};

  @override
  Future<void> init(bool persistSession, bool ignoreExpires) async {}

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }

  @override
  Future<void> deleteAll(List<String> keys) async {
    for (final key in keys) {
      values.remove(key);
    }
  }
}

/// One request a [ScriptedHttpAdapter] saw.
final class RecordedRequest {
  const RecordedRequest({required this.options, required this.body});

  final RequestOptions options;

  /// The request body as text, or null when the request had none.
  final String? body;
}

typedef RequestHandler = Future<ResponseBody> Function(RecordedRequest request);

/// A transport that answers exactly what the test scripts and records every
/// request, so assertions can cover path, method, headers and body.
final class ScriptedHttpAdapter implements HttpClientAdapter {
  ScriptedHttpAdapter(this.handle);

  final RequestHandler handle;
  final requests = <RecordedRequest>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final requestBytes = requestStream == null
        ? null
        : await requestStream.fold<List<int>>(
            <int>[],
            (bytes, chunk) => bytes..addAll(chunk),
          );
    final request = RecordedRequest(
      options: options,
      body: requestBytes == null ? null : utf8.decode(requestBytes),
    );
    requests.add(request);
    return handle(request);
  }

  @override
  void close({bool force = false}) {}
}

/// A JSON response body with the JSON content type.
ResponseBody jsonResponse(
  Object? value, {
  int statusCode = 200,
  Map<String, List<String>> headers = const {},
}) {
  return ResponseBody.fromString(
    jsonEncode(value),
    statusCode,
    headers: {
      Headers.contentTypeHeader: ['application/json; charset=utf-8'],
      ...headers,
    },
  );
}

/// A response body with an arbitrary text payload, for non-JSON cases.
ResponseBody textResponse(
  String value, {
  int statusCode = 200,
  String contentType = 'text/plain',
  Map<String, List<String>> headers = const {},
}) {
  return ResponseBody.fromString(
    value,
    statusCode,
    headers: {
      Headers.contentTypeHeader: [contentType],
      ...headers,
    },
  );
}

/// A byte response body, for the archive endpoint.
ResponseBody bytesResponse(
  List<int> bytes, {
  int statusCode = 200,
  String contentType = 'application/json',
  Map<String, List<String>> headers = const {},
}) {
  return ResponseBody.fromBytes(
    bytes,
    statusCode,
    headers: {
      Headers.contentTypeHeader: [contentType],
      ...headers,
    },
  );
}

/// A byte response body delivered in the given chunks, so a test can prove the
/// client aborts mid-stream.
ResponseBody chunkedResponse(
  List<List<int>> chunks, {
  int statusCode = 200,
  String contentType = 'application/json',
  Map<String, List<String>> headers = const {},
}) {
  return ResponseBody(
    Stream<Uint8List>.fromIterable(
      chunks.map((chunk) => Uint8List.fromList(chunk)),
    ),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [contentType],
      ...headers,
    },
  );
}

/// A Dio instance and cookie jar pair pointed at [resourceBaseUrl].
({Dio dio, PersistCookieJar jar}) createTransport(
  ScriptedHttpAdapter adapter, {
  String baseUrl = resourceBaseUrl,
}) {
  final dio = Dio(
    BaseOptions(
      baseUrl: baseUrl,
      contentType: Headers.jsonContentType,
      responseType: ResponseType.plain,
      headers: {Headers.acceptHeader: Headers.jsonContentType},
      connectTimeout: const Duration(seconds: 10),
      sendTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 15),
    ),
  )..httpClientAdapter = adapter;
  final jar = PersistCookieJar(
    persistSession: true,
    storage: MemoryCookieStorage(),
  );
  return (dio: dio, jar: jar);
}

/// Seeds the CSRF cookie the authorization check requires.
Future<void> seedCsrfCookie(CookieJar jar) {
  return jar.saveFromResponse(Uri.parse(resourceBaseUrl), [
    Cookie('csrftoken', 'csrf-token')..path = '/',
  ]);
}

/// Returns a copy of [json] with [key] replaced by [value].
Map<String, Object?> withValue(
  Map<String, Object?> json,
  String key,
  Object? value,
) {
  return <String, Object?>{...json, key: value};
}

/// Returns a copy of [json] without [key].
Map<String, Object?> withoutKey(Map<String, Object?> json, String key) {
  return <String, Object?>{...json}..remove(key);
}

/// A syntactically valid SHA-256 that matches no body in these tests.
const String sampleSha256 =
    '0000000000000000000000000000000000000000000000000000000000000001';

/// The standard expiry every builder uses: later than every fake server time.
const String sampleExpiresAt = '2027-01-05T00:00:00Z';

/// A valid package document: one screen with a heading and a paragraph.
Map<String, Object?> packageDocumentJson({
  String key = 'student.home',
  int version = 3,
  List<Object?>? screens,
}) {
  return <String, Object?>{
    'key': key,
    'version': version,
    'screens': screens ?? <Object?>[screenJson()],
  };
}

/// One valid screen object.
Map<String, Object?> screenJson({String id = 'home', List<Object?>? children}) {
  return <String, Object?>{
    'type': 'screen',
    'id': id,
    'title': 'Home',
    'children': children ?? <Object?>[headingJson(), textJson()],
  };
}

/// One valid heading node.
Map<String, Object?> headingJson({String text = 'Welcome'}) {
  return <String, Object?>{'type': 'heading', 'text': text, 'level': 1};
}

/// One valid text node.
Map<String, Object?> textJson({String text = 'Your workspace is ready.'}) {
  return <String, Object?>{'type': 'text', 'text': text};
}

/// The UTF-8 bytes of [packageDocumentJson].
List<int> packageDocumentBytes({
  String key = 'student.home',
  int version = 3,
  List<Object?>? screens,
}) {
  return utf8.encode(
    jsonEncode(
      packageDocumentJson(key: key, version: version, screens: screens),
    ),
  );
}

/// A manifest whose single file entry and archive hash both match [bytes].
PackageManifest manifestFor(
  List<int> bytes, {
  String key = 'student.home',
  int version = 3,
  String minAppVersion = '0.3.0',
  String path = 'screens/home.json',
  DateTime? expiresAt,
}) {
  final digest = sha256Hex(bytes);
  return PackageManifest(
    key: key,
    version: version,
    minAppVersion: minAppVersion,
    apiCompat: '1',
    roleScope: const <int>[7],
    files: <PackageFileEntry>[
      PackageFileEntry(path: path, sha256: digest, bytes: bytes.length),
    ],
    archiveSha256: digest,
    expiresAt: expiresAt ?? DateTime.utc(2027, 1, 5),
  );
}

/// One package entry of a bootstrap body.
Map<String, Object?> bootstrapPackageJson({
  String key = 'student.home',
  int version = 3,
  String minAppVersion = '0.3.0',
  int sizeBytes = 512,
  String sha256 = sampleSha256,
  String expiresAt = sampleExpiresAt,
  String? kid = 'key-1',
}) {
  return <String, Object?>{
    'key': key,
    'version': version,
    'min_app_version': minAppVersion,
    'size_bytes': sizeBytes,
    'sha256': sha256,
    'kid': ?kid,
    'expires_at': expiresAt,
  };
}

/// A bootstrap body. `enabled: false` is the feature-off answer.
Map<String, Object?> bootstrapJson({
  bool enabled = true,
  String contractVersion = '1',
  String serverTime = '2026-12-06T08:00:00Z',
  int? activeRoleId = 7,
  List<Map<String, Object?>>? packages,
}) {
  if (!enabled) {
    return <String, Object?>{'enabled': false};
  }
  return <String, Object?>{
    'enabled': true,
    'contract_version': contractVersion,
    'server_time': serverTime,
    'active_role_id': ?activeRoleId,
    'packages': packages ?? <Map<String, Object?>>[bootstrapPackageJson()],
  };
}

/// A manifest body. The single file entry defaults to [sampleSha256]/512 bytes.
Map<String, Object?> manifestJson({
  String key = 'student.home',
  int version = 3,
  String minAppVersion = '0.3.0',
  String apiCompat = '1',
  List<int> roleScope = const <int>[7],
  List<Map<String, Object?>>? files,
  String archiveSha256 = sampleSha256,
  String expiresAt = sampleExpiresAt,
  String? kid = 'key-1',
  String? signature,
}) {
  return <String, Object?>{
    'key': key,
    'version': version,
    'min_app_version': minAppVersion,
    'api_compat': apiCompat,
    'role_scope': roleScope,
    'files':
        files ??
        <Map<String, Object?>>[
          <String, Object?>{
            'path': 'screens/home.json',
            'sha256': sampleSha256,
            'bytes': 512,
          },
        ],
    'archive_sha256': archiveSha256,
    'kid': ?kid,
    'signature': ?signature,
    'expires_at': expiresAt,
  };
}

/// An authorization check body.
Map<String, Object?> authorizationCheckJson({
  String checkedAt = '2026-12-06T08:05:00Z',
  int? activeRoleId = 7,
  List<Map<String, Object?>>? results,
}) {
  return <String, Object?>{
    'checked_at': checkedAt,
    'active_role_id': ?activeRoleId,
    'results':
        results ??
        <Map<String, Object?>>[
          <String, Object?>{
            'key': 'student.home',
            'version': 3,
            'status': 'authorized',
          },
        ],
  };
}
