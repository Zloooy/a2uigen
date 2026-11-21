import 'package:a2uigen_annotation/a2uigen_annotation.dart';
import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:json_schema_builder/json_schema_builder.dart';
import 'package:material_ui/material_ui.dart';

part 'text_component.a2ui.g.dart';

/// The heading levels [TextProps.variant] accepts, as the enum class the
/// classifier recognizes: a const constructor, a single `String wire` field,
/// a `String toJson()`, and a `static T? fromJson(String?)`. The generator
/// emits nothing for this class; it reads the wire values to spell the
/// schema's `enum` and calls [TextVariant.fromJson] in the decoder.
enum TextVariant {
  h1('h1'),
  h2('h2'),
  h3('h3'),
  h4('h4'),
  h5('h5'),
  caption('caption');

  const TextVariant(this.wire);

  /// The wire string this member encodes.
  final String wire;

  /// The wire spelling of this member.
  String toJson() => wire;

  /// The member [value] names, or null for an unknown or absent wire string.
  static TextVariant? fromJson(String? value) {
    for (final TextVariant candidate in values) {
      if (candidate.wire == value) return candidate;
    }
    return null;
  }
}

/// The `Text` component's props: the single source of truth for its contract.
///
/// `text` classifies as a `DynamicString` property, so the agent may send a
/// plain string, a `{"@path": ...}` data binding, or a `{"@call": ...}`
/// function call — the last two are how a Text shows a value the data model
/// holds or a function computes. `variant` is the hand-written [TextVariant]
/// enum and classifies as an `enumerated` property.
@A2uiGenProps()
abstract class TextProps({
  @A2uiGenProp(description: 'The text to show')
  @override
  required final String text,
  @A2uiGenProp(description: 'The heading level to style the text with')
  @override
  final TextVariant? variant,
}) with _$TextProps;

/// The `Text` component's implementation: the generated
/// [textComponentApi]'s contract paired with the widget that draws it.
///
/// A `Text` has no child property and declares an empty `allowedChildren`, so
/// [TextComponent.build] takes no `ChildWidgetBuilder`.
@A2uiGenComponent('Text', allowedChildren: [])
class TextComponent extends $TextComponent {
  TextComponent();

  /// The catalog entry carrier this class inherits from `$TextComponent`
  /// (`static const ComponentSpec spec`), re-declared so the
  /// `@A2uiGenCatalog(components: [TextComponent.spec])` entry names this class.
  static const ComponentSpec spec = $TextComponent.spec;

  static Widget build(BuildContext context, A2uiGenNode node, TextProps props) {
    final TextTheme theme = Theme.of(context).textTheme;
    final TextStyle? style = switch (props.variant) {
      TextVariant.h1 => theme.headlineLarge,
      TextVariant.h2 => theme.headlineMedium,
      TextVariant.h3 => theme.headlineSmall,
      TextVariant.h4 => theme.titleLarge,
      TextVariant.h5 => theme.titleMedium,
      TextVariant.caption => theme.bodySmall,
      null => null,
    };
    return Text(
      props.text,
      style: style == null
          ? null
          : TextStyle(fontSize: style.fontSize, fontWeight: style.fontWeight),
    );
  }
}
