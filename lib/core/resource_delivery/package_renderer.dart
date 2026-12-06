import 'package:flutter/material.dart';

import 'package_models.dart';

/// Renders a **validated** package screen with ordinary Flutter widgets.
///
/// This widget accepts a [ScreenNode] only: there is no constructor that takes
/// raw JSON or a `Map`, so an unvalidated package cannot reach a widget. Every
/// colour comes from the app theme, never from package data, and every string
/// is drawn with a plain [Text] — no links, no markup and nothing tappable.
class PackageRenderer extends StatelessWidget {
  const PackageRenderer({super.key, required this.screen});

  /// The validated screen to draw.
  final ScreenNode screen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final title = screen.title;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                title,
                style: theme.textTheme.headlineSmall?.copyWith(
                  color: colors.onSurface,
                ),
              ),
            ),
          for (final child in screen.children) _PackageNodeView(node: child),
        ],
      ),
    );
  }
}

/// Draws one node.
///
/// The switch is exhaustive over the sealed [PackageNode] family: a new node
/// type cannot compile until it is drawn here.
class _PackageNodeView extends StatelessWidget {
  const _PackageNodeView({required this.node});

  final PackageNode node;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return switch (node) {
      ScreenNode(:final title, :final children) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                title,
                style: theme.textTheme.headlineSmall?.copyWith(
                  color: colors.onSurface,
                ),
              ),
            ),
          for (final child in children) _PackageNodeView(node: child),
        ],
      ),
      SectionNode(:final title, :final children, :final emphasis) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: emphasis == PackageEmphasis.muted
                      ? colors.onSurfaceVariant
                      : colors.onSurface,
                ),
              ),
            ),
          _stack(children, 8),
        ],
      ),
      HeadingNode(:final text, :final level) => Text(
        text,
        style: switch (level) {
          1 => theme.textTheme.titleLarge,
          2 => theme.textTheme.titleMedium,
          _ => theme.textTheme.titleSmall,
        }?.copyWith(color: colors.onSurface),
      ),
      TextNode(:final text, :final align, :final emphasis) => Text(
        text,
        textAlign: align == PackageTextAlign.center
            ? TextAlign.center
            : TextAlign.start,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: emphasis == PackageEmphasis.muted
              ? colors.onSurfaceVariant
              : colors.onSurface,
        ),
      ),
      LabelNode(:final text) => Text(
        text,
        style: theme.textTheme.bodySmall?.copyWith(
          color: colors.onSurfaceVariant,
        ),
      ),
      KeyValueNode(:final label, :final value) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurface,
              ),
            ),
          ),
        ],
      ),
      CardNode(:final child, :final tone) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: _cardBackground(colors, tone),
          borderRadius: BorderRadius.circular(12),
        ),
        child: _PackageNodeView(node: child),
      ),
      ListNode(:final children, :final density) => _stack(
        children,
        density == PackageListDensity.compact ? 4 : 10,
      ),
      BadgeNode(:final text, :final tone) => Align(
        alignment: Alignment.centerLeft,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: _badgeBackground(colors, tone),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            text,
            style: theme.textTheme.labelSmall?.copyWith(
              color: _badgeForeground(colors, tone),
            ),
          ),
        ),
      ),
      NoticeNode(:final text, :final tone) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: _noticeBackground(colors, tone),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: _noticeForeground(colors, tone)),
        ),
        child: Text(
          text,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: _noticeForeground(colors, tone),
          ),
        ),
      ),
      DividerNode() => const Divider(height: 24),
      SpacerNode() => const SizedBox(height: 16),
    };
  }

  /// Stacks [children] vertically, with [gap] between them.
  Widget _stack(List<PackageNode> children, double gap) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, child) in children.indexed)
          Padding(
            padding: EdgeInsets.only(
              bottom: index == children.length - 1 ? 0 : gap,
            ),
            child: _PackageNodeView(node: child),
          ),
      ],
    );
  }
}

// Tone to theme colour. This table is the whole "style" vocabulary a package
// has: data never carries a colour. Values are Material 3 container roles.

Color _cardBackground(ColorScheme colors, PackageCardTone tone) {
  return switch (tone) {
    PackageCardTone.surface => colors.surfaceContainerLow,
    PackageCardTone.muted => colors.surfaceContainerHighest,
    PackageCardTone.warning => colors.tertiaryContainer,
  };
}

Color _badgeBackground(ColorScheme colors, PackageBadgeTone tone) {
  return switch (tone) {
    PackageBadgeTone.ok => colors.primaryContainer,
    PackageBadgeTone.warn => colors.tertiaryContainer,
    PackageBadgeTone.danger => colors.errorContainer,
    PackageBadgeTone.info => colors.secondaryContainer,
  };
}

Color _badgeForeground(ColorScheme colors, PackageBadgeTone tone) {
  return switch (tone) {
    PackageBadgeTone.ok => colors.onPrimaryContainer,
    PackageBadgeTone.warn => colors.onTertiaryContainer,
    PackageBadgeTone.danger => colors.onErrorContainer,
    PackageBadgeTone.info => colors.onSecondaryContainer,
  };
}

Color _noticeBackground(ColorScheme colors, PackageNoticeTone tone) {
  return switch (tone) {
    PackageNoticeTone.info => colors.secondaryContainer,
    PackageNoticeTone.warn => colors.tertiaryContainer,
    PackageNoticeTone.danger => colors.errorContainer,
  };
}

Color _noticeForeground(ColorScheme colors, PackageNoticeTone tone) {
  return switch (tone) {
    PackageNoticeTone.info => colors.onSecondaryContainer,
    PackageNoticeTone.warn => colors.onTertiaryContainer,
    PackageNoticeTone.danger => colors.onErrorContainer,
  };
}
