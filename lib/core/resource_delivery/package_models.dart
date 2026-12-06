/// Typed model for one screen definition inside a resource package.
///
/// A package is data, never a program. This model can only hold values that
/// the validator accepted, and every style value is a token that the app theme
/// resolves. No node carries a colour, a font size, a pixel value, a URL, an
/// asset path, a permission or an action, so a package cannot reach a widget
/// with anything the catalogue forbids (`MOBILE_COMPONENT_CATALOGUE.md` §2-§7).
///
/// The 12 node types here are the RD-2 subset of the catalogue allowlist.
library;

/// How strongly a container or a paragraph should be emphasised.
///
/// A token, never a colour: the renderer maps it to a theme colour.
enum PackageEmphasis {
  /// Normal, full-strength content.
  plain,

  /// De-emphasised content, drawn with the theme's muted colour.
  muted,
}

/// Horizontal alignment for a `text` node.
enum PackageTextAlign {
  /// Reading-start alignment (left in the app's direction).
  start,

  /// Centred text.
  center,
}

/// Vertical spacing density for a `list` node.
enum PackageListDensity {
  /// Tight spacing between list entries.
  compact,

  /// Normal spacing between list entries.
  normal,
}

/// Surface tone for a `card` node.
enum PackageCardTone {
  /// The default card surface.
  surface,

  /// A muted surface, for secondary information.
  muted,

  /// A warning surface, for content that needs attention.
  warning,
}

/// Status tone for a `badge` node.
enum PackageBadgeTone {
  /// A positive, confirmed state.
  ok,

  /// A state that needs attention but is not an error.
  warn,

  /// An error or a blocking state.
  danger,

  /// Neutral information.
  info,
}

/// Tone for a `notice` node.
enum PackageNoticeTone {
  /// Neutral information.
  info,

  /// A warning.
  warn,

  /// An error.
  danger,
}

/// One validated node of a package screen.
///
/// The family is sealed: the renderer must handle every type, so a new node
/// type cannot compile until the renderer draws it.
sealed class PackageNode {
  const PackageNode();
}

/// Root container of a screen: an id, an optional title and ordered children.
///
/// A package may contain at most one `screen`, and it may only be the root.
final class ScreenNode extends PackageNode {
  const ScreenNode({
    required this.id,
    required this.children,
    this.title,
    this.iconHint,
  });

  /// Stable screen identifier; the validator enforces `^[a-z0-9_]{1,40}$`.
  final String id;

  /// Optional screen title. Null when the package sends none.
  final String? title;

  /// An icon name hint from the server.
  ///
  /// Parsed and validated, but never drawn in RD-2: icons are not implemented.
  final String? iconHint;

  /// Ordered children. Unmodifiable when produced by the validator.
  final List<PackageNode> children;
}

/// A titled grouping container.
final class SectionNode extends PackageNode {
  const SectionNode({
    required this.children,
    this.title,
    this.emphasis = PackageEmphasis.plain,
  });

  /// Optional section title. Null when the package sends none.
  final String? title;

  /// Ordered children. Unmodifiable when produced by the validator.
  final List<PackageNode> children;

  /// Emphasis token for the title.
  final PackageEmphasis emphasis;
}

/// Display text, levels 1 (largest) to 3 (smallest).
final class HeadingNode extends PackageNode {
  const HeadingNode({required this.text, this.level = 1});

  /// The heading text; at most 80 characters.
  final String text;

  /// Display level, 1 to 3.
  final int level;
}

/// Body text: no markup, no links.
final class TextNode extends PackageNode {
  const TextNode({
    required this.text,
    this.align = PackageTextAlign.start,
    this.emphasis = PackageEmphasis.plain,
  });

  /// The body text; at most 500 characters.
  final String text;

  /// Alignment token.
  final PackageTextAlign align;

  /// Emphasis token.
  final PackageEmphasis emphasis;
}

/// A short label.
final class LabelNode extends PackageNode {
  const LabelNode({required this.text, this.forTarget});

  /// The label text; at most 40 characters.
  final String text;

  /// The `for` property verbatim: an element id the label describes.
  ///
  /// Parsed and validated, but not drawn and not resolved in RD-2.
  final String? forTarget;
}

/// A read-only label and value pair.
final class KeyValueNode extends PackageNode {
  const KeyValueNode({required this.label, required this.value});

  /// The label; at most 120 characters.
  final String label;

  /// The value; at most 120 characters.
  final String value;
}

/// A surface containing exactly one child.
final class CardNode extends PackageNode {
  const CardNode({required this.child, this.tone = PackageCardTone.surface});

  /// The single child node.
  final PackageNode child;

  /// Surface tone token.
  final PackageCardTone tone;
}

/// A vertical list of children.
final class ListNode extends PackageNode {
  const ListNode({
    required this.children,
    this.density = PackageListDensity.normal,
  });

  /// Ordered children. Unmodifiable when produced by the validator.
  final List<PackageNode> children;

  /// Spacing density token.
  final PackageListDensity density;
}

/// A status chip.
final class BadgeNode extends PackageNode {
  const BadgeNode({required this.text, required this.tone});

  /// The badge text; at most 24 characters.
  final String text;

  /// Status tone token.
  final PackageBadgeTone tone;
}

/// An informational, warning or error banner.
final class NoticeNode extends PackageNode {
  const NoticeNode({required this.text, required this.tone});

  /// The notice text; at most 300 characters.
  final String text;

  /// Tone token.
  final PackageNoticeTone tone;
}

/// A horizontal separator. It has no properties.
final class DividerNode extends PackageNode {
  const DividerNode();
}

/// A vertical gap. It has no properties; the renderer picks the size.
final class SpacerNode extends PackageNode {
  const SpacerNode();
}
