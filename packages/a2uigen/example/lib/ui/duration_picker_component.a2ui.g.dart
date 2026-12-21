// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

part of 'duration_picker_component.dart';

// **************************************************************************
// A2uiGenPropsGenerator
// **************************************************************************

const Map<String, Object?> _durationPickerSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'component': <String, Object?>{'const': 'DurationPicker'},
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
        <String, Object?>{'type': 'number'},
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
      'commonTypesRef': 'common_types.json#/\$defs/DynamicNumber',
      'description': 'The data path holding a duration in whole minutes',
    },
    'weight': <String, Object?>{
      'type': 'number',
      'description': 'The relative weight of this component within a Row or Column. This is similar to the CSS \'flex-grow\' property. Note: this may ONLY be set when the component is a direct descendant of a Row or Column.',
      'catalogDefRef': '#/\$defs/Weight',
    },
  },
  'required': <Object?>['component', 'label', 'value'],
};

final ComponentApi durationPickerComponentApi = ComponentApi(
  name: 'DurationPicker',
  schema: Schema.fromMap(_durationPickerSchema),
);

class $DurationPickerComponent extends ComponentImplementation {
  static const ComponentSpec spec = ComponentSpec(
    'DurationPicker',
    _durationPickerSchema,
  );

  $DurationPickerComponent()
    : super(
        name: durationPickerComponentApi.name,
        schema: durationPickerComponentApi.schema,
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
              final int? valueDecoded = integer.decode(
                A2uiCodec.unwrapDeep(raw['value']),
                A2uiComponentCodecContext(key: 'value', props: raw),
              );
              return DurationPickerComponent.build(
                label: labelDecoded ?? '',
                value: A2uiWritable<int>(
                  value: valueDecoded ?? 0,
                  canWrite: raw.writable('value') != null,
                  onWrite: raw.writable('value') == null
                      ? null
                      : (int value) {
                          try {
                            raw
                                .writable('value')!
                                .set(
                                  integer.encode(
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
                context: context,
              );
            },
      );
}
