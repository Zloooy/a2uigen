// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

part of 'text_field_component.dart';

// **************************************************************************
// A2uiGenPropsGenerator
// **************************************************************************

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
  'required': <Object?>['component', 'label', 'value'],
};

final ComponentApi textFieldComponentApi = ComponentApi(
  name: 'TextField',
  schema: Schema.fromMap(_textFieldSchema),
);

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
            ) {
              final String? labelDecoded = string.decode(
                A2uiCodec.unwrapDeep(raw['label']),
                A2uiComponentCodecContext(key: 'label', props: raw),
              );
              final String? valueDecoded = string.decode(
                A2uiCodec.unwrapDeep(raw['value']),
                A2uiComponentCodecContext(key: 'value', props: raw),
              );
              return TextFieldComponent.build(
                label: labelDecoded ?? '',
                value: A2uiWritable<String>(
                  value: valueDecoded ?? '',
                  canWrite: raw.writable('value') != null,
                  onWrite: raw.writable('value') == null
                      ? null
                      : (String value) {
                          try {
                            raw
                                .writable('value')!
                                .set(
                                  string.encode(
                                    value,
                                    A2uiComponentCodecContext(
                                      key: 'value',
                                      props: raw,
                                    ),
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
                ),
              );
            },
      );
}
