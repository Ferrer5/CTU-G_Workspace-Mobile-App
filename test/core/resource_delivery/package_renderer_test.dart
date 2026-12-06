import 'package:ctug_mobile/app/theme/app_theme.dart';
import 'package:ctug_mobile/core/resource_delivery/package_models.dart';
import 'package:ctug_mobile/core/resource_delivery/package_renderer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(
  WidgetTester tester,
  ScreenNode screen, {
  double? width,
}) async {
  final Widget renderer = PackageRenderer(screen: screen);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(
        body: width == null
            ? renderer
            : Align(
                alignment: Alignment.topLeft,
                child: SizedBox(width: width, child: renderer),
              ),
      ),
    ),
  );
}

ScreenNode _screen(
  List<PackageNode> children, {
  String id = 'home',
  String? title,
}) {
  return ScreenNode(id: id, title: title, children: children);
}

Container _containerAround(WidgetTester tester, String text) {
  final finder = find.ancestor(
    of: find.text(text),
    matching: find.byType(Container),
  );
  expect(finder, findsWidgets);
  return tester.widget<Container>(finder.first);
}

BoxDecoration _decorationOf(Container container) {
  return container.decoration! as BoxDecoration;
}

void main() {
  group('renders the 12 implemented types', () {
    testWidgets('a screen title and its children', (tester) async {
      await _pump(
        tester,
        _screen(const <PackageNode>[
          HeadingNode(text: 'Heading text'),
          TextNode(text: 'Body text'),
        ], title: 'Screen title'),
      );

      expect(find.text('Screen title'), findsOneWidget);
      expect(find.text('Heading text'), findsOneWidget);
      expect(find.text('Body text'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('all 12 types at once', (tester) async {
      await _pump(
        tester,
        _screen(<PackageNode>[
          const SectionNode(
            title: 'Section title',
            children: <PackageNode>[TextNode(text: 'In section')],
          ),
          const HeadingNode(text: 'Level two', level: 2),
          const TextNode(
            text: 'Body copy',
            align: PackageTextAlign.center,
            emphasis: PackageEmphasis.muted,
          ),
          const LabelNode(text: 'Label copy'),
          const KeyValueNode(label: 'School ID', value: '1234567'),
          const CardNode(child: TextNode(text: 'In card')),
          const ListNode(
            children: <PackageNode>[LabelNode(text: 'In list')],
            density: PackageListDensity.compact,
          ),
          const BadgeNode(text: 'Active', tone: PackageBadgeTone.ok),
          const NoticeNode(text: 'Server note', tone: PackageNoticeTone.warn),
          const DividerNode(),
          const SpacerNode(),
        ], title: 'Screen title'),
      );

      for (final text in <String>[
        'Screen title',
        'Section title',
        'In section',
        'Level two',
        'Body copy',
        'Label copy',
        'School ID',
        '1234567',
        'In card',
        'In list',
        'Active',
        'Server note',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('an empty screen renders without an error', (tester) async {
      await _pump(tester, _screen(const <PackageNode>[]));

      expect(tester.takeException(), isNull);
      expect(find.byType(Text), findsNothing);
    });

    testWidgets('heading levels get progressively smaller text', (
      tester,
    ) async {
      await _pump(
        tester,
        _screen(const <PackageNode>[
          HeadingNode(text: 'One', level: 1),
          HeadingNode(text: 'Two', level: 2),
          HeadingNode(text: 'Three', level: 3),
        ]),
      );

      final one = tester.widget<Text>(find.text('One')).style!;
      final two = tester.widget<Text>(find.text('Two')).style!;
      final three = tester.widget<Text>(find.text('Three')).style!;

      expect(one.fontSize, greaterThan(two.fontSize!));
      expect(two.fontSize, greaterThan(three.fontSize!));
    });

    testWidgets('the alignment token reaches the text widget', (tester) async {
      await _pump(
        tester,
        _screen(const <PackageNode>[
          TextNode(text: 'Start'),
          TextNode(text: 'Centre', align: PackageTextAlign.center),
        ]),
      );

      expect(
        tester.widget<Text>(find.text('Start')).textAlign,
        TextAlign.start,
      );
      expect(
        tester.widget<Text>(find.text('Centre')).textAlign,
        TextAlign.center,
      );
    });

    testWidgets('muted emphasis uses the muted theme colour', (tester) async {
      await _pump(
        tester,
        _screen(const <PackageNode>[
          TextNode(text: 'Plain'),
          TextNode(text: 'Muted', emphasis: PackageEmphasis.muted),
        ]),
      );

      final scheme = AppTheme.light.colorScheme;
      expect(
        tester.widget<Text>(find.text('Plain')).style?.color,
        scheme.onSurface,
      );
      expect(
        tester.widget<Text>(find.text('Muted')).style?.color,
        scheme.onSurfaceVariant,
      );
    });
  });

  group('tone mapping comes from the theme, never from data', () {
    testWidgets('badge tones', (tester) async {
      final scheme = AppTheme.light.colorScheme;
      final expected = <PackageBadgeTone, (Color, Color)>{
        PackageBadgeTone.ok: (
          scheme.primaryContainer,
          scheme.onPrimaryContainer,
        ),
        PackageBadgeTone.warn: (
          scheme.tertiaryContainer,
          scheme.onTertiaryContainer,
        ),
        PackageBadgeTone.danger: (
          scheme.errorContainer,
          scheme.onErrorContainer,
        ),
        PackageBadgeTone.info: (
          scheme.secondaryContainer,
          scheme.onSecondaryContainer,
        ),
      };

      for (final entry in expected.entries) {
        await _pump(
          tester,
          _screen(<PackageNode>[BadgeNode(text: 'State', tone: entry.key)]),
        );

        final decoration = _decorationOf(_containerAround(tester, 'State'));

        expect(decoration.color, entry.value.$1, reason: '${entry.key}');
        expect(
          tester.widget<Text>(find.text('State')).style?.color,
          entry.value.$2,
          reason: '${entry.key}',
        );
      }
    });

    testWidgets('notice tones', (tester) async {
      final scheme = AppTheme.light.colorScheme;
      final expected = <PackageNoticeTone, (Color, Color)>{
        PackageNoticeTone.info: (
          scheme.secondaryContainer,
          scheme.onSecondaryContainer,
        ),
        PackageNoticeTone.warn: (
          scheme.tertiaryContainer,
          scheme.onTertiaryContainer,
        ),
        PackageNoticeTone.danger: (
          scheme.errorContainer,
          scheme.onErrorContainer,
        ),
      };

      for (final entry in expected.entries) {
        await _pump(
          tester,
          _screen(<PackageNode>[NoticeNode(text: 'Note', tone: entry.key)]),
        );

        final decoration = _decorationOf(_containerAround(tester, 'Note'));

        expect(decoration.color, entry.value.$1, reason: '${entry.key}');
        expect(
          tester.widget<Text>(find.text('Note')).style?.color,
          entry.value.$2,
          reason: '${entry.key}',
        );
      }
    });

    testWidgets('card tones', (tester) async {
      final scheme = AppTheme.light.colorScheme;
      final expected = <PackageCardTone, Color>{
        PackageCardTone.surface: scheme.surfaceContainerLow,
        PackageCardTone.muted: scheme.surfaceContainerHighest,
        PackageCardTone.warning: scheme.tertiaryContainer,
      };

      for (final entry in expected.entries) {
        await _pump(
          tester,
          _screen(<PackageNode>[
            CardNode(
              tone: entry.key,
              child: const TextNode(text: 'Inside'),
            ),
          ]),
        );

        expect(
          _decorationOf(_containerAround(tester, 'Inside')).color,
          entry.value,
          reason: '${entry.key}',
        );
      }
    });
  });

  group('renders nothing tappable and loads no asset', () {
    testWidgets('no interactive, icon or image widget appears', (tester) async {
      await _pump(
        tester,
        _screen(<PackageNode>[
          const SectionNode(
            title: 'Section title',
            children: <PackageNode>[TextNode(text: 'In section')],
          ),
          const HeadingNode(text: 'Level two', level: 2),
          const TextNode(
            text: 'Body copy',
            align: PackageTextAlign.center,
            emphasis: PackageEmphasis.muted,
          ),
          const LabelNode(text: 'Label copy'),
          const KeyValueNode(label: 'School ID', value: '1234567'),
          const CardNode(child: TextNode(text: 'In card')),
          const ListNode(
            children: <PackageNode>[LabelNode(text: 'In list')],
            density: PackageListDensity.compact,
          ),
          const BadgeNode(text: 'Active', tone: PackageBadgeTone.ok),
          const NoticeNode(text: 'Server note', tone: PackageNoticeTone.warn),
          const DividerNode(),
          const SpacerNode(),
        ], title: 'Screen title'),
      );

      for (final type in <Type>[
        InkWell,
        GestureDetector,
        ElevatedButton,
        TextButton,
        OutlinedButton,
        IconButton,
        Icon,
        Image,
        ListTile,
        SelectableText,
        TextField,
        Checkbox,
        Switch,
      ]) {
        expect(find.byType(type), findsNothing, reason: '$type');
      }
    });
  });

  group('long content at 360 px', () {
    testWidgets('long strings wrap instead of overflowing', (tester) async {
      final bodyText = List<String>.filled(50, 'registrar').join(' ');
      final noticeText = List<String>.filled(28, 'Attention').join(' ');
      final headingText = List<String>.filled(8, 'Overview').join(' ');
      final keyText = List<String>.filled(18, 'value').join(' ');

      await _pump(
        tester,
        _screen(<PackageNode>[
          HeadingNode(text: headingText),
          TextNode(text: bodyText),
          KeyValueNode(label: keyText, value: keyText),
          NoticeNode(text: noticeText, tone: PackageNoticeTone.info),
          CardNode(child: TextNode(text: bodyText)),
        ], title: 'Workspace'),
        width: 360,
      );

      expect(find.text(headingText), findsOneWidget);
      expect(find.text(keyText), findsNWidgets(2));
      expect(find.text(bodyText), findsNWidgets(2));
      expect(find.text(noticeText), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('tall content scrolls instead of overflowing', (tester) async {
      await _pump(
        tester,
        _screen(<PackageNode>[
          for (var index = 0; index < 40; index++)
            TextNode(text: 'Line $index of a long screen'),
        ]),
        width: 360,
      );

      expect(find.byType(SingleChildScrollView), findsOneWidget);
      expect(find.text('Line 0 of a long screen'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
