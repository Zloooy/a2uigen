// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

part of 'text_field_component.dart';

// **************************************************************************
// A2uiGenPropsGenerator
// **************************************************************************

/// The generated contract of [TextFieldProps]: one abstract getter per property,
/// no copy​With (a @A2uiGenWritable() field's writer identity matters), and
/// field-wise `==` / `hashCode` — `List` fields compare by identity,
/// matching freezed's documented behaviour.
mixin _$TextFieldProps {
  // copy​With is not emitted: a @A2uiGenWritable() field carries a
  // writer closure whose identity matters, so a copy would share or
  // drop it.

  String get label;
  String? get value;
  set value(String? value);
  bool get canWriteValue;

  @override
  bool operator ==(Object other) =>
      other is _TextFieldProps && other.label == label && other.value == value;

  @override
  int get hashCode => Object.hash(label, value);

  @override
  String toString() => 'TextFieldProps(label: $label, value: $value)';
}

/// The generated concrete implementation of [TextFieldProps] — the storage the
/// user class leaves to the part file (freezed's Concrete half).
class _TextFieldProps implements TextFieldProps {
  _TextFieldProps({
    required this.label,
    String? value,
    void Function(String?)? onWriteValue,
  }) : _value = value,
       _onWriteValue = onWriteValue;

  @override
  final String label;

  String? _value;
  final void Function(String?)? _onWriteValue;

  @override
  String? get value => _value;

  @override
  set value(String? value) {
    _value = value;
    _onWriteValue?.call(value);
  }

  @override
  bool get canWriteValue => _onWriteValue != null;
}

const Map<String, Object?> _textFieldSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'component': <String, Object?>{'const': 'TextField'},
    'label': <String, Object?>{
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
      'description': 'The text shown above the field',
    },
    'value': <String, Object?>{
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
      'description': 'The data path the field reads and writes',
    },
    'weight': <String, Object?>{
      'type': 'number',
      'description': 'The relative weight of this component within a Row or Column. This is similar to the CSS \'flex-grow\' property. Note: this may ONLY be set when the component is a direct descendant of a Row or Column.',
      'catalogDefRef': '#/\$defs/Weight',
    },
  },
  'required': <Object?>['component', 'label'],
};

final ComponentApi textFieldComponentApi = ComponentApi(
  name: 'TextField',
  schema: Schema.fromMap(_textFieldSchema),
);

TextFieldProps textFieldPropsFrom(
  ComponentProps raw,
  ComponentNode<ComponentImplementation> node,
) {
  final String? labelDecoded = string.decode(
    A2uiCodec.unwrapDeep(raw['label']),
    A2uiComponentCodecContext(key: 'label', props: raw),
  );
  final String? valueDecoded = string.decode(
    A2uiCodec.unwrapDeep(raw['value']),
    A2uiComponentCodecContext(key: 'value', props: raw),
  );
  return _TextFieldProps(
    label: labelDecoded ?? '',
    value: valueDecoded,
    onWriteValue: raw.writable('value') == null
        ? null
        : (String? value) {
            try {
              raw
                  .writable('value')!
                  .set(
                    value == null
                        ? null
                        : string.encode(
                            value,
                            A2uiComponentCodecContext(key: 'value', props: raw),
                          ),
                  );
            } on A2uiDataError catch (error) {
              node.context!.surface.dispatchError(
                A2uiRendererError(
                  code: error.code,
                  surfaceId: node.context!.surface.id,
                  message: error.message,
                  path: error.path,
                ),
              );
            }
          },
  );
}

class $TextFieldComponent extends ComponentImplementation {
  static const ComponentSpec spec = ComponentSpec(
    'TextField',
    _textFieldSchema,
  );

  $TextFieldComponent()
    : super(
        name: textFieldComponentApi.name,
        schema: textFieldComponentApi.schema,
        builder:
            (
              BuildContext context,
              ComponentNode<ComponentImplementation> node,
              ComponentProps raw,
              Object? _,
            ) => TextFieldComponent.build(
              context,
              A2uiGenNode(node),
              textFieldPropsFrom(raw, node),
            ),
      );
}
