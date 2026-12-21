// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

part of 'checkbox_component.dart';

// **************************************************************************
// A2uiGenPropsGenerator
// **************************************************************************

const Map<String, Object?> _checkBoxSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'component': <String, Object?>{'const': 'CheckBox'},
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
      'description': 'The text shown beside the box',
    },
    'value': <String, Object?>{
      'oneOf': <Object?>[
        <String, Object?>{'type': 'boolean'},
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
      'commonTypesRef': 'common_types.json#/\$defs/DynamicBoolean',
      'description': 'The data path the box reads and writes',
    },
    'weight': <String, Object?>{
      'type': 'number',
      'description': 'The relative weight of this component within a Row or Column. This is similar to the CSS \'flex-grow\' property. Note: this may ONLY be set when the component is a direct descendant of a Row or Column.',
      'catalogDefRef': '#/\$defs/Weight',
    },
  },
  'required': <Object?>['component', 'label', 'value'],
};

final ComponentApi checkBoxComponentApi = ComponentApi(
  name: 'CheckBox',
  schema: Schema.fromMap(_checkBoxSchema),
);

class $CheckBoxComponent extends ComponentImplementation {
  static const ComponentSpec spec = ComponentSpec('CheckBox', _checkBoxSchema);

  $CheckBoxComponent()
    : super(
        name: checkBoxComponentApi.name,
        schema: checkBoxComponentApi.schema,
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
              final bool? valueDecoded = boolean.decode(
                A2uiCodec.unwrapDeep(raw['value']),
                A2uiComponentCodecContext(key: 'value', props: raw),
              );
              return CheckBoxComponent.build(
                label: labelDecoded ?? '',
                value: A2uiWritable<bool>(
                  value: valueDecoded ?? false,
                  canWrite: raw.writable('value') != null,
                  onWrite: raw.writable('value') == null
                      ? null
                      : (bool value) {
                          try {
                            raw
                                .writable('value')!
                                .set(
                                  boolean.encode(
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
