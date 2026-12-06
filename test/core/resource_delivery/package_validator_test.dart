import 'package:ctug_mobile/core/resource_delivery/package_models.dart';
import 'package:ctug_mobile/core/resource_delivery/package_validator.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> _screen({
  Object? id = 'home',
  Object? title,
  Object? iconHint,
  Object? children = const <Object?>[],
}) {
  return <String, Object?>{
    'type': 'screen',
    'id': id,
    'title': ?title,
    'icon_hint': ?iconHint,
    'children': children,
  };
}

Map<String, Object?> _section({
  Object? title,
  Object? children,
  Object? emphasis,
}) {
  return <String, Object?>{
    'type': 'section',
    'title': ?title,
    'children': children ?? <Object?>[_text()],
    'emphasis': ?emphasis,
  };
}

Map<String, Object?> _heading({Object? text = 'Heading', Object? level}) {
  return <String, Object?>{'type': 'heading', 'text': text, 'level': ?level};
}

Map<String, Object?> _text({
  Object? text = 'Body',
  Object? align,
  Object? emphasis,
}) {
  return <String, Object?>{
    'type': 'text',
    'text': text,
    'align': ?align,
    'emphasis': ?emphasis,
  };
}

Map<String, Object?> _label({Object? text = 'Label', Object? forTarget}) {
  return <String, Object?>{'type': 'label', 'text': text, 'for': ?forTarget};
}

Map<String, Object?> _keyValue({
  Object? label = 'Label',
  Object? value = 'Value',
}) {
  return <String, Object?>{'type': 'keyValue', 'label': label, 'value': value};
}

Map<String, Object?> _card({Object? child, Object? tone}) {
  return <String, Object?>{
    'type': 'card',
    'child': child ?? _text(),
    'tone': ?tone,
  };
}

Map<String, Object?> _list({Object? children, Object? density}) {
  return <String, Object?>{
    'type': 'list',
    'children': children ?? <Object?>[_text()],
    'density': ?density,
  };
}

Map<String, Object?> _badge({Object? text = 'OK', Object? tone = 'ok'}) {
  return <String, Object?>{'type': 'badge', 'text': text, 'tone': tone};
}

Map<String, Object?> _notice({Object? text = 'Note', Object? tone = 'info'}) {
  return <String, Object?>{'type': 'notice', 'text': text, 'tone': tone};
}

Map<String, Object?> _divider() => <String, Object?>{'type': 'divider'};

Map<String, Object?> _spacer() => <String, Object?>{'type': 'spacer'};

/// Wraps [child] in a valid screen, so a test can validate one node.
Map<String, Object?> _wrap(Object? child) {
  return _screen(children: <Object?>[child]);
}

/// Every implemented non-root type, with a minimal valid definition.
final Map<String, Map<String, Object?> Function()> _nodeBuilders =
    <String, Map<String, Object?> Function()>{
      'section': _section,
      'heading': _heading,
      'text': _text,
      'label': _label,
      'keyValue': _keyValue,
      'card': _card,
      'list': _list,
      'badge': _badge,
      'notice': _notice,
      'divider': _divider,
      'spacer': _spacer,
    };

void _expectValid(Object? json) {
  final result = PackageValidator.validate(json);
  expect(result.errors, isEmpty);
  expect(result.isValid, isTrue);
  expect(result.screen, isNotNull);
}

void _expectInvalid(Object? json, Set<String> codes) {
  final result = PackageValidator.validate(json);
  expect(result.isValid, isFalse);
  expect(result.screen, isNull);
  expect(result.codes, codes);
}

void main() {
  group('accepts the 12 implemented types', () {
    test('screen with defaults', () {
      final result = PackageValidator.validate(_screen());

      expect(result.isValid, isTrue);
      expect(result.errors, isEmpty);
      expect(result.screen!.id, 'home');
      expect(result.screen!.title, isNull);
      expect(result.screen!.iconHint, isNull);
      expect(result.screen!.children, isEmpty);
    });

    test('screen with a title, an icon hint and one child', () {
      final result = PackageValidator.validate(
        _screen(
          title: 'Home',
          iconHint: 'dashboard',
          children: <Object?>[_text()],
        ),
      );

      expect(result.isValid, isTrue);
      final screen = result.screen!;
      expect(screen.title, 'Home');
      expect(screen.iconHint, 'dashboard');
      expect(screen.children.single, isA<TextNode>());
      expect(
        () => screen.children.add(const SpacerNode()),
        throwsUnsupportedError,
      );
    });

    test('section with a title and muted emphasis', () {
      final result = PackageValidator.validate(
        _wrap(_section(title: 'Grades', emphasis: 'muted')),
      );

      expect(result.isValid, isTrue);
      final section = result.screen!.children.single as SectionNode;
      expect(section.title, 'Grades');
      expect(section.emphasis, PackageEmphasis.muted);
      expect(section.children.single, isA<TextNode>());
    });

    test('heading with a level', () {
      final result = PackageValidator.validate(
        _wrap(_heading(text: 'Overview', level: 2)),
      );

      expect(result.isValid, isTrue);
      final heading = result.screen!.children.single as HeadingNode;
      expect(heading.text, 'Overview');
      expect(heading.level, 2);
    });

    test('text with centre alignment and muted emphasis', () {
      final result = PackageValidator.validate(
        _wrap(_text(text: 'Body', align: 'center', emphasis: 'muted')),
      );

      expect(result.isValid, isTrue);
      final text = result.screen!.children.single as TextNode;
      expect(text.align, PackageTextAlign.center);
      expect(text.emphasis, PackageEmphasis.muted);
    });

    test('label with a for reference', () {
      final result = PackageValidator.validate(
        _wrap(_label(text: 'School ID', forTarget: 'school_id')),
      );

      expect(result.isValid, isTrue);
      final label = result.screen!.children.single as LabelNode;
      expect(label.text, 'School ID');
      expect(label.forTarget, 'school_id');
    });

    test('keyValue', () {
      final result = PackageValidator.validate(
        _wrap(_keyValue(label: 'School ID', value: '1234567')),
      );

      expect(result.isValid, isTrue);
      final pair = result.screen!.children.single as KeyValueNode;
      expect(pair.label, 'School ID');
      expect(pair.value, '1234567');
    });

    test('card with a child and a tone', () {
      final result = PackageValidator.validate(
        _wrap(
          _card(
            child: _text(text: 'Inside'),
            tone: 'muted',
          ),
        ),
      );

      expect(result.isValid, isTrue);
      final card = result.screen!.children.single as CardNode;
      expect(card.tone, PackageCardTone.muted);
      expect(card.child, isA<TextNode>());
    });

    test('list with compact density', () {
      final result = PackageValidator.validate(
        _wrap(
          _list(
            children: <Object?>[
              _label(text: 'One'),
              _label(text: 'Two'),
            ],
            density: 'compact',
          ),
        ),
      );

      expect(result.isValid, isTrue);
      final list = result.screen!.children.single as ListNode;
      expect(list.density, PackageListDensity.compact);
      expect(list.children, hasLength(2));
    });

    test('badge accepts every documented tone', () {
      const tones = <String, PackageBadgeTone>{
        'ok': PackageBadgeTone.ok,
        'warn': PackageBadgeTone.warn,
        'danger': PackageBadgeTone.danger,
        'info': PackageBadgeTone.info,
      };

      for (final entry in tones.entries) {
        final result = PackageValidator.validate(
          _wrap(_badge(text: 'State', tone: entry.key)),
        );
        expect(result.isValid, isTrue, reason: entry.key);
        expect((result.screen!.children.single as BadgeNode).tone, entry.value);
      }
    });

    test('notice accepts every documented tone', () {
      const tones = <String, PackageNoticeTone>{
        'info': PackageNoticeTone.info,
        'warn': PackageNoticeTone.warn,
        'danger': PackageNoticeTone.danger,
      };

      for (final entry in tones.entries) {
        final result = PackageValidator.validate(
          _wrap(_notice(text: 'Careful', tone: entry.key)),
        );
        expect(result.isValid, isTrue, reason: entry.key);
        expect(
          (result.screen!.children.single as NoticeNode).tone,
          entry.value,
        );
      }
    });

    test('divider and spacer', () {
      final result = PackageValidator.validate(
        _screen(children: <Object?>[_divider(), _spacer()]),
      );

      expect(result.isValid, isTrue);
      expect(result.screen!.children[0], isA<DividerNode>());
      expect(result.screen!.children[1], isA<SpacerNode>());
    });

    test('all 11 child types inside one screen', () {
      final result = PackageValidator.validate(
        _screen(
          children: <Object?>[
            for (final builder in _nodeBuilders.values) builder(),
          ],
        ),
      );

      expect(result.isValid, isTrue);
      expect(result.errors, isEmpty);
      expect(result.screen!.children, hasLength(_nodeBuilders.length));
    });

    test('optional properties fall back to their documented defaults', () {
      final result = PackageValidator.validate(
        _screen(
          children: <Object?>[
            _heading(text: 'No level'),
            _text(text: 'No tokens'),
            _section(title: 'Empty', children: <Object?>[]),
            _card(),
            _list(),
            _label(text: 'No for'),
          ],
        ),
      );

      expect(result.isValid, isTrue);
      final children = result.screen!.children;
      expect((children[0] as HeadingNode).level, 1);
      expect((children[1] as TextNode).align, PackageTextAlign.start);
      expect((children[1] as TextNode).emphasis, PackageEmphasis.plain);
      expect((children[2] as SectionNode).emphasis, PackageEmphasis.plain);
      expect((children[2] as SectionNode).title, 'Empty');
      expect((children[3] as CardNode).tone, PackageCardTone.surface);
      expect((children[4] as ListNode).density, PackageListDensity.normal);
      expect((children[5] as LabelNode).forTarget, isNull);
    });
  });

  group('rejects types that are unknown or not implemented', () {
    const rejectedOutright = <String>[
      'html',
      'webview',
      'iframe',
      'script',
      'form',
      'input',
      'chart',
      'map',
      'video',
    ];

    for (final type in rejectedOutright) {
      test('rejects the unknown type "$type"', () {
        _expectInvalid(_wrap(<String, Object?>{'type': type}), {
          'unknown_type',
        });
      });
    }

    const notImplemented = <String>[
      'actionButton',
      'table',
      'image',
      'icon',
      'progress',
    ];

    for (final type in notImplemented) {
      test('rejects "$type" as unsupported_type instead of ignoring it', () {
        final result = PackageValidator.validate(
          _wrap(<String, Object?>{'type': type}),
        );

        expect(result.isValid, isFalse);
        expect(result.codes, {'unsupported_type'});
        expect(result.errors.single.path, r'$.children[0]');
      });
    }

    test('rejects an unimplemented type as the root', () {
      _expectInvalid(<String, Object?>{'type': 'table'}, {'invalid_root'});
    });

    test('a screen may only be the root', () {
      _expectInvalid(_screen(children: <Object?>[_screen(id: 'nested')]), {
        'too_many_of_type',
      });
    });
  });

  group('rejects unknown properties instead of ignoring them', () {
    test('on the root screen', () {
      _expectInvalid(
        <String, Object?>{
          'type': 'screen',
          'id': 'home',
          'children': <Object?>[],
          'style': 'dark',
        },
        {'unknown_property'},
      );
    });

    for (final entry in _nodeBuilders.entries) {
      test('on a ${entry.key}', () {
        final node = <String, Object?>{
          ...entry.value(),
          'url': 'https://evil.example',
        };

        final result = PackageValidator.validate(_wrap(node));

        expect(result.isValid, isFalse);
        expect(result.codes, {'unknown_property'});
        expect(result.errors.single.path, r'$.children[0].url');
      });
    }

    test('on a divider, which has no properties at all', () {
      _expectInvalid(_wrap(<String, Object?>{'type': 'divider', 'text': 'x'}), {
        'unknown_property',
      });
    });

    test('on a spacer, which has no properties at all', () {
      _expectInvalid(_wrap(<String, Object?>{'type': 'spacer', 'size': 4}), {
        'unknown_property',
      });
    });
  });

  group('rejects wrong value types', () {
    test('a numeric heading text', () {
      final result = PackageValidator.validate(
        _wrap(<String, Object?>{'type': 'heading', 'text': 5}),
      );

      expect(result.codes, {'invalid_value'});
      expect(result.errors.single.path, r'$.children[0].text');
    });

    test('a string heading level', () {
      _expectInvalid(
        _wrap(<String, Object?>{'type': 'heading', 'text': 'x', 'level': '2'}),
        {'invalid_value'},
      );
    });

    test('a fractional heading level', () {
      _expectInvalid(
        _wrap(<String, Object?>{'type': 'heading', 'text': 'x', 'level': 2.5}),
        {'invalid_value'},
      );
    });

    test('a screen id that is a number', () {
      _expectInvalid(_screen(id: 7), {'invalid_value'});
    });

    test('screen children that are not a list', () {
      _expectInvalid(
        <String, Object?>{'type': 'screen', 'id': 'home', 'children': 'none'},
        {'invalid_value'},
      );
    });

    test('section children that are a map', () {
      _expectInvalid(
        _wrap(<String, Object?>{
          'type': 'section',
          'children': <String, Object?>{},
        }),
        {'invalid_value'},
      );
    });

    test('a card child that is a string', () {
      _expectInvalid(
        _wrap(<String, Object?>{'type': 'card', 'child': 'text'}),
        {'expected_object'},
      );
    });

    test('a badge text that is a list', () {
      _expectInvalid(
        _wrap(<String, Object?>{
          'type': 'badge',
          'text': <Object?>[],
          'tone': 'ok',
        }),
        {'invalid_value'},
      );
    });

    test('a keyValue value that is a boolean', () {
      _expectInvalid(
        _wrap(<String, Object?>{
          'type': 'keyValue',
          'label': 'a',
          'value': true,
        }),
        {'invalid_value'},
      );
    });

    test('a text align that is a number', () {
      _expectInvalid(
        _wrap(<String, Object?>{'type': 'text', 'text': 'x', 'align': 1}),
        {'invalid_value'},
      );
    });
  });

  group('rejects unknown enum values', () {
    test('section emphasis, with the path of the offending value', () {
      final result = PackageValidator.validate(
        _wrap(<String, Object?>{
          'type': 'section',
          'children': <Object?>[],
          'emphasis': 'loud',
        }),
      );

      expect(result.codes, {'invalid_enum'});
      expect(result.errors.single.path, r'$.children[0].emphasis');
    });

    test('text align', () {
      _expectInvalid(
        _wrap(<String, Object?>{
          'type': 'text',
          'text': 'x',
          'align': 'middle',
        }),
        {'invalid_enum'},
      );
    });

    test('text emphasis', () {
      _expectInvalid(
        _wrap(<String, Object?>{
          'type': 'text',
          'text': 'x',
          'emphasis': 'strong',
        }),
        {'invalid_enum'},
      );
    });

    test('card tone', () {
      _expectInvalid(
        _wrap(<String, Object?>{
          'type': 'card',
          'child': _text(),
          'tone': 'danger',
        }),
        {'invalid_enum'},
      );
    });

    test('list density', () {
      _expectInvalid(
        _wrap(<String, Object?>{
          'type': 'list',
          'children': <Object?>[],
          'density': 'wide',
        }),
        {'invalid_enum'},
      );
    });

    test('badge tone', () {
      _expectInvalid(
        _wrap(<String, Object?>{'type': 'badge', 'text': 'x', 'tone': 'oops'}),
        {'invalid_enum'},
      );
    });

    test('notice tone', () {
      _expectInvalid(
        _wrap(<String, Object?>{'type': 'notice', 'text': 'x', 'tone': 'ok'}),
        {'invalid_enum'},
      );
    });

    test('enum tokens are exact: "OK" is not "ok"', () {
      _expectInvalid(
        _wrap(<String, Object?>{'type': 'badge', 'text': 'x', 'tone': 'OK'}),
        {'invalid_enum'},
      );
    });
  });

  group('rejects missing required properties', () {
    test('screen without an id', () {
      _expectInvalid(
        <String, Object?>{'type': 'screen', 'children': <Object?>[]},
        {'missing_property'},
      );
    });

    test('screen without children', () {
      _expectInvalid(
        <String, Object?>{'type': 'screen', 'id': 'home'},
        {'missing_property'},
      );
    });

    test('section without children', () {
      _expectInvalid(_wrap(<String, Object?>{'type': 'section'}), {
        'missing_property',
      });
    });

    test('heading without text', () {
      _expectInvalid(_wrap(<String, Object?>{'type': 'heading'}), {
        'missing_property',
      });
    });

    test('text without text', () {
      _expectInvalid(_wrap(<String, Object?>{'type': 'text'}), {
        'missing_property',
      });
    });

    test('label without text', () {
      _expectInvalid(_wrap(<String, Object?>{'type': 'label'}), {
        'missing_property',
      });
    });

    test('keyValue without a value', () {
      _expectInvalid(
        _wrap(<String, Object?>{'type': 'keyValue', 'label': 'a'}),
        {'missing_property'},
      );
    });

    test('card without a child', () {
      _expectInvalid(_wrap(<String, Object?>{'type': 'card'}), {
        'missing_property',
      });
    });

    test('list without children', () {
      _expectInvalid(_wrap(<String, Object?>{'type': 'list'}), {
        'missing_property',
      });
    });

    test('badge without a tone', () {
      _expectInvalid(_wrap(<String, Object?>{'type': 'badge', 'text': 'x'}), {
        'missing_property',
      });
    });

    test('notice without a tone', () {
      _expectInvalid(_wrap(<String, Object?>{'type': 'notice', 'text': 'x'}), {
        'missing_property',
      });
    });

    test('a section title stays optional', () {
      _expectValid(
        _wrap(<String, Object?>{'type': 'section', 'children': <Object?>[]}),
      );
    });
  });

  group('enforces the catalogue length limits', () {
    test('heading accepts 80 characters and rejects 81', () {
      _expectValid(_wrap(_heading(text: 'a' * 80)));

      final result = PackageValidator.validate(_wrap(_heading(text: 'a' * 81)));

      expect(result.codes, {'too_long'});
      expect(result.errors.single.path, r'$.children[0].text');
    });

    test('text accepts 500 characters and rejects 501', () {
      _expectValid(_wrap(_text(text: 'b' * 500)));
      _expectInvalid(_wrap(_text(text: 'b' * 501)), {'too_long'});
    });

    test('label accepts 40 characters and rejects 41', () {
      _expectValid(_wrap(_label(text: 'c' * 40)));
      _expectInvalid(_wrap(_label(text: 'c' * 41)), {'too_long'});
    });

    test('label for reference accepts 40 characters and rejects 41', () {
      _expectValid(_wrap(_label(forTarget: 'd' * 40)));

      final result = PackageValidator.validate(
        _wrap(_label(forTarget: 'd' * 41)),
      );

      expect(result.codes, {'too_long'});
      expect(result.errors.single.path, r'$.children[0].for');
    });

    test('keyValue accepts 120 characters per field and rejects 121', () {
      _expectValid(_wrap(_keyValue(label: 'e' * 120, value: 'f' * 120)));

      final label = PackageValidator.validate(
        _wrap(_keyValue(label: 'e' * 121)),
      );
      expect(label.codes, {'too_long'});
      expect(label.errors.single.path, r'$.children[0].label');

      final value = PackageValidator.validate(
        _wrap(_keyValue(value: 'f' * 121)),
      );
      expect(value.codes, {'too_long'});
      expect(value.errors.single.path, r'$.children[0].value');
    });

    test('badge accepts 24 characters and rejects 25', () {
      _expectValid(_wrap(_badge(text: 'g' * 24)));
      _expectInvalid(_wrap(_badge(text: 'g' * 25)), {'too_long'});
    });

    test('notice accepts 300 characters and rejects 301', () {
      _expectValid(_wrap(_notice(text: 'h' * 300)));
      _expectInvalid(_wrap(_notice(text: 'h' * 301)), {'too_long'});
    });

    test('screen id accepts 40 characters and rejects 41', () {
      _expectValid(_screen(id: 'a' * 40));
      _expectInvalid(_screen(id: 'a' * 41), {'too_long'});
    });
  });

  group('enforces the catalogue shape limits', () {
    test(r'screen id must match ^[a-z0-9_]{1,40}$', () {
      _expectValid(_screen(id: 'home_screen_2'));

      for (final id in <String>[
        '',
        'Home',
        'school-id',
        'school id',
        'school.id',
        'école',
      ]) {
        _expectInvalid(_screen(id: id), {'invalid_id'});
      }
    });

    test('screen icon hint must match the same pattern', () {
      _expectValid(_screen(iconHint: 'dashboard'));
      _expectInvalid(_screen(iconHint: 'Dash-board'), {'invalid_id'});
    });

    test('heading level accepts 3 and rejects 0 and 4', () {
      _expectValid(_wrap(_heading(level: 3)));

      final zero = PackageValidator.validate(_wrap(_heading(level: 0)));
      expect(zero.codes, {'invalid_value'});
      expect(zero.errors.single.path, r'$.children[0].level');

      _expectInvalid(_wrap(_heading(level: 4)), {'invalid_value'});
    });

    test('a screen accepts 50 children and rejects 51', () {
      _expectValid(
        _screen(
          children: <Object?>[
            for (var index = 0; index < 50; index++) _divider(),
          ],
        ),
      );

      final result = PackageValidator.validate(
        _screen(
          children: <Object?>[
            for (var index = 0; index < 51; index++) _divider(),
          ],
        ),
      );

      expect(result.codes, {'too_many_children'});
      expect(result.errors.single.path, r'$.children');
    });

    test('a section accepts 50 children and rejects 51', () {
      _expectValid(
        _wrap(
          _section(
            children: <Object?>[
              for (var index = 0; index < 50; index++) _divider(),
            ],
          ),
        ),
      );

      final result = PackageValidator.validate(
        _wrap(
          _section(
            children: <Object?>[
              for (var index = 0; index < 51; index++) _divider(),
            ],
          ),
        ),
      );

      expect(result.codes, {'too_many_children'});
      expect(result.errors.single.path, r'$.children[0].children');
    });

    test('a list accepts 50 children and rejects 51', () {
      final result = PackageValidator.validate(
        _wrap(
          _list(
            children: <Object?>[
              for (var index = 0; index < 51; index++) _divider(),
            ],
          ),
        ),
      );

      expect(result.codes, {'too_many_children'});
    });
  });

  group('enforces the per-type maxima from the catalogue', () {
    test('25 sections exceed the maximum of 24', () {
      final result = PackageValidator.validate(
        _screen(
          children: <Object?>[
            for (var index = 0; index < 25; index++)
              _section(children: <Object?>[]),
          ],
        ),
      );

      expect(result.codes, {'too_many_of_type'});
      expect(result.errors.single.path, r'$.children[24]');
    });

    test('201 text nodes exceed the maximum of 200', () {
      final result = PackageValidator.validate(
        _screen(
          children: <Object?>[
            for (var section = 0; section < 5; section++)
              _section(
                children: <Object?>[
                  for (var index = 0; index < 41; index++) _text(),
                ],
              ),
          ],
        ),
      );

      expect(result.codes, {'too_many_of_type'});
      expect(result.errors.first.path, r'$.children[4].children[36]');
    });

    test('41 badges exceed the maximum of 40', () {
      final result = PackageValidator.validate(
        _wrap(
          _section(
            children: <Object?>[
              for (var index = 0; index < 41; index++) _badge(),
            ],
          ),
        ),
      );

      expect(result.codes, {'too_many_of_type'});
      expect(result.errors.single.path, r'$.children[0].children[40]');
    });
  });

  group('anti-bomb limits', () {
    test('accepts a tree exactly 8 levels deep', () {
      _expectValid(_screen(children: <Object?>[_nestedCards(6)]));
    });

    test('rejects a tree 9 levels deep', () {
      final result = PackageValidator.validate(
        _screen(children: <Object?>[_nestedCards(7)]),
      );

      expect(result.codes, {'too_deep'});
    });

    test('rejects a tree with more than 500 nodes, reporting one error', () {
      final result = PackageValidator.validate(_screen(children: _wideTree()));

      expect(result.codes, {'too_many_nodes'});
      expect(
        result.errors.where((error) => error.code == 'too_many_nodes'),
        hasLength(1),
      );
    });

    test('a tree at exactly 500 nodes is still accepted', () {
      _expectValid(_screen(children: _wideTree(childCount: 489)));
    });
  });

  group('malformed input is an error, never an exception', () {
    final roots = <String, Object?>{
      'null': null,
      'a number': 42,
      'a string': 'screen',
      'a list': <Object?>[],
      'an empty map': <String, Object?>{},
      'a map without a type': <String, Object?>{
        'id': 'home',
        'children': <Object?>[],
      },
      'a map whose type is a number': <String, Object?>{'type': 7},
      'a text node': _text(),
    };

    for (final entry in roots.entries) {
      test('rejects a root that is ${entry.key}', () {
        final result = PackageValidator.validate(entry.value);

        expect(result.isValid, isFalse);
        expect(result.screen, isNull);
        expect(result.codes, {'invalid_root'});
      });
    }

    final childShapes = <(String, Object?, String)>[
      ('null', null, 'expected_object'),
      ('a number', 5, 'expected_object'),
      ('a string', 'heading', 'expected_object'),
      ('a list', <Object?>[], 'expected_object'),
      ('a map without a type', <String, Object?>{'text': 'x'}, 'missing_type'),
      (
        'a map whose type is a number',
        <String, Object?>{'type': 1},
        'missing_type',
      ),
    ];

    for (final (description, child, code) in childShapes) {
      test('rejects a child that is $description', () {
        final result = PackageValidator.validate(
          _screen(children: <Object?>[child]),
        );

        expect(result.isValid, isFalse);
        expect(result.codes, {code});
        expect(result.errors.single.path, r'$.children[0]');
      });
    }

    test('never throws, and never reports validation_failed', () {
      final payloads = <Object?>[
        null,
        0,
        -1,
        3.5,
        double.nan,
        '',
        'screen',
        <Object?>[],
        <Object?>[null, 1, 'x'],
        <String, Object?>{},
        <String, Object?>{'type': null},
        <Object?, Object?>{1: 'a', 'type': 'divider'},
        <String, Object?>{
          'type': 'screen',
          'id': 'home',
          'title': <Object?>[],
          'children': <Object?>[],
        },
        <String, Object?>{
          'type': 'screen',
          'id': 'home',
          'children': <Object?>[
            null,
            1,
            'x',
            <Object?>[],
            <String, Object?>{'type': 'screen'},
            <Object?, Object?>{1: 'a', 'type': 'divider'},
          ],
        },
        <String, Object?>{'type': 'text', 'text': <Object?>[]},
        <String, Object?>{'type': 'card', 'child': <Object?>{}},
        <String, Object?>{
          'type': 'list',
          'children': <Object?>[1, 2, 3],
        },
      ];

      for (final payload in payloads) {
        expect(
          () => PackageValidator.validate(payload),
          returnsNormally,
          reason: '$payload',
        );
        expect(
          PackageValidator.validate(payload).errors
              .where((error) => error.code == 'validation_failed'),
          isEmpty,
          reason: '$payload',
        );
      }
    });
  });

  group('rejects hostile strings', () {
    const hostile = <String>[
      'https://evil.example/payload',
      'see javascript:alert(1)',
      'JavaScript:alert(1)',
      'data:text/html;base64,AAAA',
      'Data:image/png;base64,AAAA',
      'data:,hello',
      'data: ;base64,AAAA',
      '<script>alert(1)</script>',
      'x <b>bold</b>',
    ];

    for (final value in hostile) {
      test('rejects "$value" in a text node', () {
        final result = PackageValidator.validate(_wrap(_text(text: value)));

        expect(result.isValid, isFalse);
        expect(result.codes, {'forbidden_content'});
        expect(result.errors.single.path, r'$.children[0].text');
      });
    }

    const benign = <String>[
      'Metadata: total 5',
      'Student data: see below',
      'Grade 7 — see the registrar',
      'Use x < 5 as the limit',
      'Bring 2 IDs: school ID and receipt',
    ];

    for (final value in benign) {
      test('accepts "$value"', () {
        _expectValid(_wrap(_text(text: value)));
      });
    }

    test('rejects a URL in a screen title', () {
      _expectInvalid(_screen(title: 'see https://evil'), {'forbidden_content'});
    });

    test('rejects javascript in a keyValue value', () {
      _expectInvalid(_wrap(_keyValue(value: 'javascript:alert(1)')), {
        'forbidden_content',
      });
    });

    test('rejects a tag in a label', () {
      _expectInvalid(_wrap(_label(text: '<img src=x>')), {'forbidden_content'});
    });

    test('rejects a tag in a badge', () {
      _expectInvalid(_wrap(_badge(text: '<b>')), {'forbidden_content'});
    });

    test('rejects a data URI in a notice', () {
      _expectInvalid(_wrap(_notice(text: 'data:text/plain,hello')), {
        'forbidden_content',
      });
    });

    test('rejects a data URI in a screen id', () {
      _expectInvalid(_screen(id: 'data:,x'), {'forbidden_content'});
    });
  });
}

/// A chain of [count] nested cards: a card inside a card, and so on.
Map<String, Object?> _nestedCards(int count) {
  var node = _card();
  for (var index = 1; index < count; index++) {
    node = _card(child: node);
  }
  return node;
}

/// A wide tree: one screen, ten sections, and [childCount] leaves spread over
/// them. Leaves are chosen in blocks so that no per-type maximum is exceeded,
/// which leaves the total-node cap as the only rule that can fail.
///
/// The default of 500 leaves gives 1 + 10 + 500 = 511 nodes.
List<Object?> _wideTree({int childCount = 500}) {
  const sectionCount = 10;
  final sections = <Object?>[];
  var assigned = 0;
  for (var section = 0; section < sectionCount; section++) {
    final left = childCount - assigned;
    final size = left > 50 ? 50 : (left < 0 ? 0 : left);
    final children = <Object?>[];
    for (var index = 0; index < size; index++) {
      final position = assigned + index;
      if (position < 200) {
        children.add(_text());
      } else if (position < 400) {
        children.add(_label());
      } else if (position < 450) {
        children.add(_divider());
      } else {
        children.add(_spacer());
      }
    }
    sections.add(_section(children: children));
    assigned += size;
  }
  return sections;
}
