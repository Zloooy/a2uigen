// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

part of 'text_component.dart';

// **************************************************************************
// A2uiGenPropsGenerator
// **************************************************************************

const A2uiCodec<TextVariant> textVariantCodec = _TextVariantCodec();

final class _TextVariantCodec extends A2uiCodec<TextVariant> {
  const _TextVariantCodec();

  @override
  Map<String, Object?> get schema => <String, Object?>{
    'type': 'string',
    'enum': <Object?>['h1', 'h2', 'h3', 'h4', 'h5', 'caption'],
    'description': 'The heading level to style the text with',
  };

  @override
  TextVariant? decode(Object? raw, A2uiCodecContext ctx) =>
      TextVariant.fromJson(A2uiCodecContext.asString(raw));

  @override
  Object? encode(TextVariant value, A2uiCodecContext ctx) => value.toJson();
}

/// The generated contract of [TextProps]: one abstract getter per property,
/// `copyWith`, and
/// field-wise `==` / `hashCode` — `List` fields compare by identity,
/// matching freezed's documented behaviour.
mixin _$TextProps {
  String get text;
  TextVariant? get variant;

  TextProps copyWith({String? text, TextVariant? variant}) =>
      _TextProps(text: text ?? this.text, variant: variant ?? this.variant);

  @override
  bool operator ==(Object other) =>
      other is _TextProps && other.text == text && other.variant == variant;

  @override
  int get hashCode => Object.hash(text, variant);

  @override
  String toString() => 'TextProps(text: $text, variant: $variant)';
}

/// The generated concrete implementation of [TextProps] — the storage the
/// user class leaves to the part file (freezed's Concrete half).
class _TextProps implements TextProps {
  const _TextProps({required this.text, this.variant});

  @override
  final String text;

  @override
  final TextVariant? variant;

  @override
  TextProps copyWith({String? text, TextVariant? variant}) =>
      _TextProps(text: text ?? this.text, variant: variant ?? this.variant);
}

const Map<String, Object?> _textSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'component': <String, Object?>{'const': 'Text'},
    'text': <String, Object?>{
      'oneOf': <Object?>[
        <String, Object?>{'type': 'string'},
        <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            '@path': <String, Object?>{'type': 'string'},
          },
          'required': <Object?>['@path'],
          'commonTypesRef': 'common_types.json#/\$defs/DataBinding',
        },
        <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            '@call': <String, Object?>{'type': 'string'},
          },
          'required': <Object?>['@call'],
          'commonTypesRef': 'common_types.json#/\$defs/FunctionCall',
        },
      ],
      'commonTypesRef': 'common_types.json#/\$defs/DynamicString',
      'description': 'The text to show',
    },
    'variant': <String, Object?>{
      'type': 'string',
      'enum': <Object?>['h1', 'h2', 'h3', 'h4', 'h5', 'caption'],
      'description': 'The heading level to style the text with',
    },
    'weight': <String, Object?>{
      'type': 'number',
      'description': 'The relative weight of this component within a Row or Column. This is similar to the CSS \'flex-grow\' property. Note: this may ONLY be set when the component is a direct descendant of a Row or Column.',
      'catalogDefRef': '#/\$defs/Weight',
    },
  },
  'required': <Object?>['component', 'text'],
};

final ComponentApi textComponentApi = ComponentApi(
  name: 'Text',
  schema: Schema.fromMap(_textSchema),
);

TextProps textPropsFrom(
  ComponentProps raw,
  ComponentNode<ComponentImplementation> node,
) {
  final String? textDecoded = string.decode(
    A2uiCodec.unwrapDeep(raw['text']),
    A2uiComponentCodecContext(key: 'text', props: raw),
  );
  final TextVariant? variantDecoded = textVariantCodec.decode(
    A2uiCodec.unwrapDeep(raw['variant']),
    A2uiComponentCodecContext(key: 'variant', props: raw),
  );
  final String variantWire =
      A2uiCodecContext.asString(A2uiCodec.unwrapDeep(raw['variant'])) ?? 'null';
  if (variantWire != 'null') {
    if (variantDecoded == null) {
      throw FormatException(
        'Text.variant: ' + variantWire + ' is not a TextVariant value',
      );
    }
  }
  return _TextProps(text: textDecoded ?? '', variant: variantDecoded);
}

class $TextComponent extends ComponentImplementation {
  static const ComponentSpec spec = ComponentSpec('Text', _textSchema);

  $TextComponent()
    : super(
        name: textComponentApi.name,
        schema: textComponentApi.schema,
        builder:
            (
              BuildContext context,
              ComponentNode<ComponentImplementation> node,
              ComponentProps raw,
              Object? _,
            ) => TextComponent.build(
              context,
              A2uiGenNode(node),
              textPropsFrom(raw, node),
            ),
      );
}
