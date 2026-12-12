// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

part of 'text_component.dart';

// **************************************************************************
// A2uiGenPropsGenerator
// **************************************************************************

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

final ComponentApi textComponentApi = ComponentApi(
  name: 'Text',
  schema: Schema.fromMap(<String, Object?>{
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
  }),
  allowedChildren: <String>[],
);

TextProps textPropsFrom(ComponentProps raw) {
  final String variantWire = raw.string('variant') ?? 'null';
  final TextVariant? variant = TextVariant.fromJson(raw.string('variant'));
  if (variantWire != 'null') {
    if (variant == null) {
      throw FormatException(
        'Text.variant: ' + variantWire + ' is not a TextVariant value',
      );
    }
  }
  return _TextProps(
    text: raw.string('text') ?? '',
    variant: TextVariant.fromJson(raw.string('variant')),
  );
}

class $TextComponent extends ComponentImplementation {
  static const ComponentSpec spec = ComponentSpec('Text', <String, Object?>{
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
  }, allowedChildren: <String>[]);

  $TextComponent()
    : super(
        name: textComponentApi.name,
        schema: textComponentApi.schema,
        allowedChildren: <String>[],
        builder:
            (
              BuildContext context,
              ComponentNode<ComponentImplementation> node,
              ComponentProps raw,
              Object? _,
            ) => TextComponent.build(
              context,
              A2uiGenNode(node),
              textPropsFrom(raw),
            ),
      );
}
