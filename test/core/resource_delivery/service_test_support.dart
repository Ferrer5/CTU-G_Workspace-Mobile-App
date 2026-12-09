import 'package:ctug_mobile/core/resource_delivery/package_integrity.dart';
import 'package:ctug_mobile/core/resource_delivery/resource_api_client.dart';
import 'package:ctug_mobile/core/resource_delivery/resource_delivery_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'resource_test_support.dart';

/// Scripts the three resource endpoints and returns a client wired to them.
///
/// [manifest] and [content] are required only when a test expects the service
/// to get that far; asking for an unscripted endpoint fails the test.
({ResourceApiClient client, ScriptedHttpAdapter adapter}) scriptedClient({
  required Map<String, Object?> bootstrap,
  int bootstrapStatus = 200,
  Map<String, Object?>? manifest,
  List<int>? content,
}) {
  final adapter = ScriptedHttpAdapter((request) async {
    final uri = request.options.uri;
    if (uri.path.endsWith('/bootstrap/')) {
      return jsonResponse(bootstrap, statusCode: bootstrapStatus);
    }
    if (uri.path.contains('/manifest/')) {
      if (manifest == null) {
        fail('the test did not script a manifest response');
      }
      return jsonResponse(manifest);
    }
    if (uri.path.contains('/archive/')) {
      if (content == null) {
        fail('the test did not script a content response');
      }
      return bytesResponse(content);
    }
    fail('unexpected request: $uri');
  });
  final transport = createTransport(adapter);
  final client = ResourceApiClient(
    dio: transport.dio,
    cookieJar: transport.jar,
  );
  return (client: client, adapter: adapter);
}

/// A service wired to [client] with the debug verifier by default.
ResourceDeliveryService testService({
  required ResourceApiClient client,
  ManifestVerifier? verifier,
  String appVersion = '0.3.0',
  String supportedContractVersion = '1',
}) {
  return ResourceDeliveryService(
    client: client,
    verifier: verifier ?? DevUnsignedVerifier(isDebug: true),
    appVersion: appVersion,
    supportedContractVersion: supportedContractVersion,
  );
}

/// A package whose bootstrap entry and manifest both describe [bytes].
final class ScriptedPackage {
  ScriptedPackage({
    this.key = 'student.home',
    this.version = 3,
    this.minAppVersion = '0.3.0',
    this.bootstrapExpiresAt = sampleExpiresAt,
    this.manifestExpiresAt = sampleExpiresAt,
  }) : bytes = packageDocumentBytes(key: key, version: version) {
    digest = sha256Hex(bytes);
    bootstrap = bootstrapJson(
      packages: <Map<String, Object?>>[
        bootstrapPackageJson(
          key: key,
          version: version,
          minAppVersion: minAppVersion,
          sizeBytes: bytes.length,
          sha256: digest,
          expiresAt: bootstrapExpiresAt,
        ),
      ],
    );
    manifest = manifestJson(
      key: key,
      version: version,
      minAppVersion: minAppVersion,
      archiveSha256: digest,
      expiresAt: manifestExpiresAt,
      files: <Map<String, Object?>>[
        <String, Object?>{
          'path': 'screens/home.json',
          'sha256': digest,
          'bytes': bytes.length,
        },
      ],
    );
  }

  final String key;
  final int version;
  final String minAppVersion;
  final String bootstrapExpiresAt;
  final String manifestExpiresAt;

  /// The exact content bytes.
  final List<int> bytes;

  /// The lower-case hex SHA-256 of [bytes].
  late final String digest;

  /// A bootstrap body listing exactly this package.
  late final Map<String, Object?> bootstrap;

  /// A manifest body describing exactly this package.
  late final Map<String, Object?> manifest;
}

/// A bootstrap and manifest pair that both describe exactly [bytes].
({Map<String, Object?> bootstrap, Map<String, Object?> manifest})
packageDescribing(
  List<int> bytes, {
  String key = 'student.home',
  int version = 3,
  String minAppVersion = '0.3.0',
  String expiresAt = sampleExpiresAt,
}) {
  final digest = sha256Hex(bytes);
  return (
    bootstrap: bootstrapJson(
      packages: <Map<String, Object?>>[
        bootstrapPackageJson(
          key: key,
          version: version,
          minAppVersion: minAppVersion,
          sizeBytes: bytes.length,
          sha256: digest,
          expiresAt: expiresAt,
        ),
      ],
    ),
    manifest: manifestJson(
      key: key,
      version: version,
      minAppVersion: minAppVersion,
      archiveSha256: digest,
      expiresAt: expiresAt,
      files: <Map<String, Object?>>[
        <String, Object?>{
          'path': 'screens/home.json',
          'sha256': digest,
          'bytes': bytes.length,
        },
      ],
    ),
  );
}

/// A service wired to a scripted server that serves exactly [package].
({ResourceDeliveryService service, ScriptedHttpAdapter adapter}) serviceFor(
  ScriptedPackage package, {
  ManifestVerifier? verifier,
}) {
  final scripted = scriptedClient(
    bootstrap: package.bootstrap,
    manifest: package.manifest,
    content: package.bytes,
  );
  final service = testService(client: scripted.client, verifier: verifier);
  addTearDown(service.close);
  return (service: service, adapter: scripted.adapter);
}
