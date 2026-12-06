import 'package_models.dart';

/// One rejection: where the problem is, and which rule it broke.
class PackageError {
  const PackageError(this.path, this.code);

  /// JSON-style path to the offending value, for example `$.children[2].text`.
  final String path;

  /// One of the fixed RD-2 error codes documented on [PackageValidator].
  final String code;

  @override
  bool operator ==(Object other) =>
      other is PackageError && other.path == path && other.code == code;

  @override
  int get hashCode => Object.hash(path, code);

  @override
  String toString() => '$path: $code';
}

/// The outcome of one validation run.
class PackageValidationResult {
  const PackageValidationResult._({this.screen, required this.errors});

  /// A screen that passed every rule.
  factory PackageValidationResult.valid(ScreenNode screen) =>
      PackageValidationResult._(screen: screen, errors: const []);

  /// A rejected screen. [errors] is never empty.
  factory PackageValidationResult.invalid(List<PackageError> errors) =>
      PackageValidationResult._(errors: List.unmodifiable(errors));

  /// The validated tree, or null when the screen was rejected.
  final ScreenNode? screen;

  /// Every problem found, in traversal order.
  final List<PackageError> errors;

  /// True only when the screen passed every rule.
  bool get isValid => screen != null;

  /// The distinct error codes found, for compact assertions and logging.
  Set<String> get codes => {for (final error in errors) error.code};

  @override
  String toString() => isValid ? 'valid screen' : errors.join('; ');
}

/// Turns a decoded JSON screen definition into a safe [ScreenNode] tree, or
/// rejects it with a list of [PackageError]s.
///
/// The rules are the RD-2 subset of `MOBILE_COMPONENT_CATALOGUE.md`: the 12
/// implemented types (§2), their properties and limits (§3) and the forbidden
/// content families (§7, §8 item 7). Five catalogue types (`actionButton`,
/// `table`, `image`, `icon`, `progress`) are deliberately not implemented and
/// are rejected with `unsupported_type`; nothing is ever ignored.
///
/// Error codes:
/// `invalid_root`, `expected_object`, `missing_type`, `unknown_type`,
/// `unsupported_type`, `unknown_property`, `missing_property`, `invalid_value`,
/// `invalid_enum`, `invalid_id`, `too_long`, `forbidden_content`,
/// `too_many_children`, `too_many_of_type`, `too_many_nodes`, `too_deep`, and
/// `validation_failed` (a defensive last-resort guard that should never appear).
///
/// The validator never throws on bad input: malformed shapes are errors, and
/// the traversal is bounded by [maxDepth] and [maxNodes], so a hostile tree
/// cannot make it recurse or loop without limit.
abstract final class PackageValidator {
  /// Deepest allowed node, counting the root `screen` as depth 1.
  static const int maxDepth = 8;

  /// Most allowed nodes in one screen, counting the root `screen`.
  static const int maxNodes = 500;

  /// Longest allowed string value, whatever its property.
  static const int maxStringLength = 500;

  /// Most allowed children for a `screen`, a `section` or a `list`.
  static const int maxChildrenPerContainer = 50;

  /// The only allowed shape for a `screen` id and a `screen` icon hint.
  static final RegExp screenIdPattern = RegExp(r'^[a-z0-9_]{1,40}$');

  /// Validates [json], an already decoded JSON value.
  ///
  /// Returns a [PackageValidationResult]; the caller renders [screen] only when
  /// [PackageValidationResult.isValid] is true.
  static PackageValidationResult validate(Object? json) {
    final reader = _PackageReader();
    try {
      final screen = reader.readScreen(json);
      if (screen == null) {
        if (reader.errors.isEmpty) {
          reader.errors.add(const PackageError(r'$', 'invalid_root'));
        }
        return PackageValidationResult.invalid(reader.errors);
      }
      if (reader.errors.isNotEmpty) {
        return PackageValidationResult.invalid(reader.errors);
      }
      return PackageValidationResult.valid(screen);
    } catch (_) {
      // Defence in depth: a validator for untrusted data must never throw.
      if (!reader.errors.any((error) => error.code == 'validation_failed')) {
        reader.errors.add(const PackageError(r'$', 'validation_failed'));
      }
      return PackageValidationResult.invalid(reader.errors);
    }
  }
}

/// Mutable traversal state for one validation run.
class _PackageReader {
  final List<PackageError> errors = <PackageError>[];

  final Map<String, int> _typeCounts = <String, int>{};
  int _nodeCount = 0;
  bool _nodeLimitReported = false;

  /// Catalogue §2: the most nodes of one type a single screen may hold.
  static const Map<String, int> maxPerScreen = <String, int>{
    'screen': 1,
    'section': 24,
    'heading': 24,
    'text': 200,
    'label': 200,
    'keyValue': 100,
    'card': 40,
    'list': 20,
    'badge': 40,
    'notice': 10,
    'divider': 50,
    'spacer': 50,
  };

  /// Catalogue types that exist in §2 but are not implemented in RD-2.
  static const Set<String> unsupportedTypes = <String>{
    'actionButton',
    'table',
    'image',
    'icon',
    'progress',
  };

  // §7 and §8 item 7: no URLs, no script or data URIs, no HTML tags.
  static final RegExp _dataUri = RegExp(
    r'data:\s*(?:text/|image/|application/|;base64|,)',
    caseSensitive: false,
  );
  static final RegExp _javascriptUri = RegExp(
    'javascript:',
    caseSensitive: false,
  );
  static final RegExp _htmlTag = RegExp(r'<[A-Za-z]');

  /// Reads the root value. Anything that is not an object whose `type` is
  /// `screen` is rejected as `invalid_root`.
  ScreenNode? readScreen(Object? value) {
    if (value is! Map<Object?, Object?>) {
      _error(r'$', 'invalid_root');
      return null;
    }
    if (value['type'] != 'screen') {
      _error(r'$', 'invalid_root');
      return null;
    }
    final node = _readNode(value, r'$', 1);
    return node is ScreenNode ? node : null;
  }

  PackageNode? _readNode(Object? value, String path, int depth) {
    if (depth > PackageValidator.maxDepth) {
      _error(path, 'too_deep');
      return null;
    }
    if (_nodeCount >= PackageValidator.maxNodes) {
      if (!_nodeLimitReported) {
        _error(path, 'too_many_nodes');
        _nodeLimitReported = true;
      }
      return null;
    }
    _nodeCount++;
    if (value is! Map<Object?, Object?>) {
      _error(path, 'expected_object');
      return null;
    }
    final type = value['type'];
    if (type is! String) {
      _error(path, 'missing_type');
      return null;
    }
    if (unsupportedTypes.contains(type)) {
      _error(path, 'unsupported_type');
      return null;
    }
    final limit = maxPerScreen[type];
    if (limit == null) {
      _error(path, 'unknown_type');
      return null;
    }
    final count = (_typeCounts[type] ?? 0) + 1;
    _typeCounts[type] = count;
    if (count > limit) {
      _error(path, 'too_many_of_type');
      return null;
    }
    return switch (type) {
      'screen' => _readScreenNode(value, path, depth),
      'section' => _readSectionNode(value, path, depth),
      'heading' => _readHeadingNode(value, path),
      'text' => _readTextNode(value, path),
      'label' => _readLabelNode(value, path),
      'keyValue' => _readKeyValueNode(value, path),
      'card' => _readCardNode(value, path, depth),
      'list' => _readListNode(value, path, depth),
      'badge' => _readBadgeNode(value, path),
      'notice' => _readNoticeNode(value, path),
      'divider' => _readDividerNode(value, path),
      'spacer' => _readSpacerNode(value, path),
      // Unreachable: membership was checked against [maxPerScreen] above.
      _ => null,
    };
  }

  String? _readString(
    Map<Object?, Object?> node,
    String property,
    String path, {
    required int maxLength,
    bool required = false,
  }) {
    final value = node[property];
    final propertyPath = '$path.$property';
    if (value == null) {
      if (required) {
        _error(propertyPath, 'missing_property');
      }
      return null;
    }
    if (value is! String) {
      _error(propertyPath, 'invalid_value');
      return null;
    }
    var accepted = true;
    if (value.length > maxLength ||
        value.length > PackageValidator.maxStringLength) {
      _error(propertyPath, 'too_long');
      accepted = false;
    }
    if (_hasForbiddenContent(value)) {
      _error(propertyPath, 'forbidden_content');
      accepted = false;
    }
    return accepted ? value : null;
  }

  int? _readInt(
    Map<Object?, Object?> node,
    String property,
    String path, {
    required int min,
    required int max,
    required int fallback,
  }) {
    final value = node[property];
    if (value == null) {
      return fallback;
    }
    if (value is! int || value < min || value > max) {
      _error('$path.$property', 'invalid_value');
      return null;
    }
    return value;
  }

  String? _readToken(
    Map<Object?, Object?> node,
    String property,
    String path,
    Set<String> allowed, {
    String? fallback,
    bool required = false,
  }) {
    final value = node[property];
    final propertyPath = '$path.$property';
    if (value == null) {
      if (required) {
        _error(propertyPath, 'missing_property');
      }
      return fallback;
    }
    if (value is! String) {
      _error(propertyPath, 'invalid_value');
      return null;
    }
    if (!allowed.contains(value)) {
      _error(propertyPath, 'invalid_enum');
      return null;
    }
    return value;
  }

  List<PackageNode> _readChildren(
    Map<Object?, Object?> node,
    String path,
    int depth, {
    required bool required,
  }) {
    final value = node['children'];
    const property = 'children';
    final propertyPath = '$path.$property';
    if (value == null) {
      if (required) {
        _error(propertyPath, 'missing_property');
      }
      return const <PackageNode>[];
    }
    if (value is! List) {
      _error(propertyPath, 'invalid_value');
      return const <PackageNode>[];
    }
    if (value.length > PackageValidator.maxChildrenPerContainer) {
      _error(propertyPath, 'too_many_children');
      return const <PackageNode>[];
    }
    final children = <PackageNode>[];
    for (var index = 0; index < value.length; index++) {
      final child = _readNode(value[index], '$propertyPath[$index]', depth + 1);
      if (child != null) {
        children.add(child);
      }
    }
    return List.unmodifiable(children);
  }

  PackageNode? _readChild(Map<Object?, Object?> node, String path, int depth) {
    final value = node['child'];
    if (value == null) {
      _error('$path.child', 'missing_property');
      return null;
    }
    return _readNode(value, '$path.child', depth + 1);
  }

  void _rejectUnknownProperties(
    Map<Object?, Object?> node,
    Set<String> allowed,
    String path,
  ) {
    for (final key in node.keys) {
      if (key is! String || !allowed.contains(key)) {
        _error('$path.$key', 'unknown_property');
      }
    }
  }

  void _error(String path, String code) {
    errors.add(PackageError(path, code));
  }

  /// Rejects anything that could resolve as a link, a script or a tag.
  ///
  /// The `data:` rule matches only data URIs (`data:` plus a MIME type,
  /// `;base64` or a comma), so ordinary prose such as `Student data: see below`
  /// still passes. `javascript:` and `<` plus a letter are matched exactly as
  /// planned; both are conservative and may reject unusual legitimate text.
  static bool _hasForbiddenContent(String value) {
    return value.contains('://') ||
        _javascriptUri.hasMatch(value) ||
        _dataUri.hasMatch(value) ||
        _htmlTag.hasMatch(value);
  }

  PackageNode? _readScreenNode(
    Map<Object?, Object?> node,
    String path,
    int depth,
  ) {
    _rejectUnknownProperties(node, const <String>{
      'type',
      'id',
      'title',
      'children',
      'icon_hint',
    }, path);
    final id = _readString(node, 'id', path, maxLength: 40, required: true);
    final title = _readString(
      node,
      'title',
      path,
      maxLength: PackageValidator.maxStringLength,
    );
    final iconHint = _readString(node, 'icon_hint', path, maxLength: 40);
    final children = _readChildren(node, path, depth, required: true);
    if (id == null) {
      return null;
    }
    if (!PackageValidator.screenIdPattern.hasMatch(id)) {
      _error('$path.id', 'invalid_id');
      return null;
    }
    if (iconHint != null &&
        !PackageValidator.screenIdPattern.hasMatch(iconHint)) {
      _error('$path.icon_hint', 'invalid_id');
      return null;
    }
    return ScreenNode(
      id: id,
      title: title,
      iconHint: iconHint,
      children: children,
    );
  }

  PackageNode? _readSectionNode(
    Map<Object?, Object?> node,
    String path,
    int depth,
  ) {
    _rejectUnknownProperties(node, const <String>{
      'type',
      'title',
      'children',
      'emphasis',
    }, path);
    final title = _readString(
      node,
      'title',
      path,
      maxLength: PackageValidator.maxStringLength,
    );
    final children = _readChildren(node, path, depth, required: true);
    final emphasis = _readToken(node, 'emphasis', path, const <String>{
      'plain',
      'muted',
    }, fallback: 'plain');
    return SectionNode(
      title: title,
      children: children,
      emphasis: emphasis == 'muted'
          ? PackageEmphasis.muted
          : PackageEmphasis.plain,
    );
  }

  PackageNode? _readHeadingNode(Map<Object?, Object?> node, String path) {
    _rejectUnknownProperties(node, const <String>{
      'type',
      'text',
      'level',
    }, path);
    final text = _readString(node, 'text', path, maxLength: 80, required: true);
    final level = _readInt(node, 'level', path, min: 1, max: 3, fallback: 1);
    if (text == null || level == null) {
      return null;
    }
    return HeadingNode(text: text, level: level);
  }

  PackageNode? _readTextNode(Map<Object?, Object?> node, String path) {
    _rejectUnknownProperties(node, const <String>{
      'type',
      'text',
      'align',
      'emphasis',
    }, path);
    final text = _readString(
      node,
      'text',
      path,
      maxLength: 500,
      required: true,
    );
    final align = _readToken(node, 'align', path, const <String>{
      'start',
      'center',
    }, fallback: 'start');
    final emphasis = _readToken(node, 'emphasis', path, const <String>{
      'plain',
      'muted',
    }, fallback: 'plain');
    if (text == null) {
      return null;
    }
    return TextNode(
      text: text,
      align: align == 'center'
          ? PackageTextAlign.center
          : PackageTextAlign.start,
      emphasis: emphasis == 'muted'
          ? PackageEmphasis.muted
          : PackageEmphasis.plain,
    );
  }

  PackageNode? _readLabelNode(Map<Object?, Object?> node, String path) {
    _rejectUnknownProperties(node, const <String>{'type', 'text', 'for'}, path);
    final text = _readString(node, 'text', path, maxLength: 40, required: true);
    final forTarget = _readString(node, 'for', path, maxLength: 40);
    if (text == null) {
      return null;
    }
    return LabelNode(text: text, forTarget: forTarget);
  }

  PackageNode? _readKeyValueNode(Map<Object?, Object?> node, String path) {
    _rejectUnknownProperties(node, const <String>{
      'type',
      'label',
      'value',
    }, path);
    final label = _readString(
      node,
      'label',
      path,
      maxLength: 120,
      required: true,
    );
    final value = _readString(
      node,
      'value',
      path,
      maxLength: 120,
      required: true,
    );
    if (label == null || value == null) {
      return null;
    }
    return KeyValueNode(label: label, value: value);
  }

  PackageNode? _readCardNode(
    Map<Object?, Object?> node,
    String path,
    int depth,
  ) {
    _rejectUnknownProperties(node, const <String>{
      'type',
      'child',
      'tone',
    }, path);
    final tone = _readToken(node, 'tone', path, const <String>{
      'surface',
      'muted',
      'warning',
    }, fallback: 'surface');
    final child = _readChild(node, path, depth);
    if (tone == null || child == null) {
      return null;
    }
    return CardNode(
      child: child,
      tone: switch (tone) {
        'muted' => PackageCardTone.muted,
        'warning' => PackageCardTone.warning,
        _ => PackageCardTone.surface,
      },
    );
  }

  PackageNode? _readListNode(
    Map<Object?, Object?> node,
    String path,
    int depth,
  ) {
    _rejectUnknownProperties(node, const <String>{
      'type',
      'children',
      'density',
    }, path);
    final children = _readChildren(node, path, depth, required: true);
    final density = _readToken(node, 'density', path, const <String>{
      'compact',
      'normal',
    }, fallback: 'normal');
    return ListNode(
      children: children,
      density: density == 'compact'
          ? PackageListDensity.compact
          : PackageListDensity.normal,
    );
  }

  PackageNode? _readBadgeNode(Map<Object?, Object?> node, String path) {
    _rejectUnknownProperties(node, const <String>{
      'type',
      'text',
      'tone',
    }, path);
    final text = _readString(node, 'text', path, maxLength: 24, required: true);
    final tone = _readToken(node, 'tone', path, const <String>{
      'ok',
      'warn',
      'danger',
      'info',
    }, required: true);
    if (text == null || tone == null) {
      return null;
    }
    return BadgeNode(
      text: text,
      tone: switch (tone) {
        'ok' => PackageBadgeTone.ok,
        'warn' => PackageBadgeTone.warn,
        'danger' => PackageBadgeTone.danger,
        _ => PackageBadgeTone.info,
      },
    );
  }

  PackageNode? _readNoticeNode(Map<Object?, Object?> node, String path) {
    _rejectUnknownProperties(node, const <String>{
      'type',
      'text',
      'tone',
    }, path);
    final text = _readString(
      node,
      'text',
      path,
      maxLength: 300,
      required: true,
    );
    final tone = _readToken(node, 'tone', path, const <String>{
      'info',
      'warn',
      'danger',
    }, required: true);
    if (text == null || tone == null) {
      return null;
    }
    return NoticeNode(
      text: text,
      tone: switch (tone) {
        'warn' => PackageNoticeTone.warn,
        'danger' => PackageNoticeTone.danger,
        _ => PackageNoticeTone.info,
      },
    );
  }

  PackageNode? _readDividerNode(Map<Object?, Object?> node, String path) {
    _rejectUnknownProperties(node, const <String>{'type'}, path);
    return const DividerNode();
  }

  PackageNode? _readSpacerNode(Map<Object?, Object?> node, String path) {
    _rejectUnknownProperties(node, const <String>{'type'}, path);
    return const SpacerNode();
  }
}
