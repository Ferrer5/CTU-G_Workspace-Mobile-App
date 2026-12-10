part of 'file_resource_store.dart';

/// The directories of one scope.
final class _StorePaths {
  const _StorePaths({
    required this.environment,
    required this.account,
    required this.role,
    required this.packageKeyDirectory,
  });

  final String environment;
  final String account;
  final String role;
  final String packageKeyDirectory;

  /// The same scope, one level deeper, under [packageKey].
  _StorePaths child(String packageKey) => _StorePaths(
    environment: environment,
    account: account,
    role: role,
    packageKeyDirectory: _join(packageKeyDirectory, packageKey),
  );

  String get activePath => _join(packageKeyDirectory, 'active.json');
  String get statePath => _join(packageKeyDirectory, 'state.json');
  String get stagingPath => _join(packageKeyDirectory, 'staging');
  String get versionsPath => _join(packageKeyDirectory, 'versions');

  String versionPath(int version) => _join(versionsPath, '$version');
  String contentPath(int version) =>
      _join(versionPath(version), 'content.json');
  String manifestPath(int version) =>
      _join(versionPath(version), 'manifest.json');
}

String _join(String parent, String child) =>
    parent.endsWith('/') ? '$parent$child' : '$parent/$child';

/// The final path segment, whatever separator the platform reported.
String _lastSegment(String path) {
  final parts = path
      .replaceAll('\\', '/')
      .split('/')
      .where((part) => part.isNotEmpty);
  return parts.isEmpty ? '' : parts.last;
}

/// The directories directly under [path], ordered by name. A missing directory
/// is an empty list, never an error.
Future<List<String>> _subdirectories(String path) async {
  final directory = Directory(path);
  if (!await directory.exists()) {
    return const <String>[];
  }
  final found = <String>[];
  try {
    await for (final entity in directory.list(followLinks: false)) {
      if (entity is Directory) {
        found.add(entity.path);
      }
    }
  } on FileSystemException {
    return const <String>[];
  }
  found.sort();
  return found;
}

/// Reads file bytes, or null when the file is absent or unreadable.
///
/// Null means "unusable" to every caller: a missing body is a quarantine, never
/// an empty package.
Future<List<int>?> _readBytes(String path) async {
  try {
    return await File(path).readAsBytes();
  } on FileSystemException {
    return null;
  }
}

/// Reads and decodes JSON, or null when the file is absent, unreadable or not
/// JSON.
Future<Object?> _readJson(String path) async {
  final bytes = await _readBytes(path);
  if (bytes == null) {
    return null;
  }
  try {
    return jsonDecode(utf8.decode(bytes, allowMalformed: false));
  } on FormatException {
    return null;
  }
}

Future<ScopeRecord?> _readState(String path) async {
  final json = await _readJson(path);
  return json == null ? null : ScopeRecord.tryParse(json);
}

Future<ActivePointer?> _readActive(String path) async {
  final json = await _readJson(path);
  return json == null ? null : ActivePointer.tryParse(json);
}

/// Writes [json] through a sibling temp file and a rename.
///
/// Rename is only logical atomicity: a power loss can still leave the temp file
/// or the previous pointer behind, and no durability is claimed.
Future<void> _writeJsonAtomic(String path, Map<String, Object?> json) async {
  final temp = File('$path.tmp');
  await temp.writeAsString(jsonEncode(json), flush: true);
  try {
    await temp.rename(path);
  } on FileSystemException {
    final target = File(path);
    if (await target.exists()) {
      await target.delete();
    }
    await temp.rename(path);
  }
}

Future<void> _writeBytesAtomic(String path, List<int> bytes) async {
  final temp = File('$path.tmp');
  await temp.writeAsBytes(bytes, flush: true);
  try {
    await temp.rename(path);
  } on FileSystemException {
    final target = File(path);
    if (await target.exists()) {
      await target.delete();
    }
    await temp.rename(path);
  }
}

/// Deletes [path] if it exists.
///
/// Cleanup is best effort on purpose: it must not mask the refusal that
/// triggered it, and a leftover is either retried by `recover` or kept unusable
/// by a tombstone.
Future<void> _bestEffortDelete(String path) async {
  try {
    final directory = Directory(path);
    if (await directory.exists()) {
      await directory.delete(recursive: true);
      return;
    }
    final file = File(path);
    if (await file.exists()) {
      await file.delete();
    }
  } on FileSystemException {
    // Left for `recover`.
  }
}

/// Total bytes of every file under [path], or 0 when it does not exist.
Future<int> _usageBytes(String path) async {
  var total = 0;
  final directory = Directory(path);
  if (!await directory.exists()) {
    return 0;
  }
  try {
    await for (final entity in directory.list(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is File) {
        total += await entity.length();
      }
    }
  } on FileSystemException {
    return total;
  }
  return total;
}

/// How long ago [path] was last modified, or [Duration.zero] when unknown.
Future<Duration> _ageOf(String path, DateTime now) async {
  try {
    final stat = await File(path).stat();
    final modified = stat.modified.toUtc();
    if (now.isBefore(modified)) {
      return Duration.zero;
    }
    return now.difference(modified);
  } on FileSystemException {
    return Duration.zero;
  }
}

bool _sameBytes(List<int> a, List<int> b) {
  if (a.length != b.length) {
    return false;
  }
  for (var index = 0; index < a.length; index++) {
    if (a[index] != b[index]) {
      return false;
    }
  }
  return true;
}
