// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

part of 'button_component.dart';

// **************************************************************************
// A2uiGenPropsGenerator
// **************************************************************************

const Map<String, Object?> _buttonSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'component': <String, Object?>{'const': 'Button'},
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
      'description': 'The text shown on the button',
    },
    'onPress': <String, Object?>{
      'anyOf': <Object?>[
        <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'event': <String, Object?>{'type': 'object'},
          },
          'required': <Object?>['event'],
        },
        <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'functionCall': <String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                '@call': <String, Object?>{'type': 'string'},
              },
              'required': <Object?>['@call'],
              'commonTypesRef': 'common_types.json#/\$defs/FunctionCall',
            },
          },
          'required': <Object?>['functionCall'],
        },
      ],
      'commonTypesRef': 'common_types.json#/\$defs/Action',
      'description': 'The action to run when the button is pressed',
    },
    'command': <String, Object?>{
      'catalogDefRef': '#/\$defs/FunctionCall_callOnly_alert',
      'description': 'An optional whitelisted command call',
    },
    'weight': <String, Object?>{
      'type': 'number',
      'description': 'The relative weight of this component within a Row or Column. This is similar to the CSS \'flex-grow\' property. Note: this may ONLY be set when the component is a direct descendant of a Row or Column.',
      'catalogDefRef': '#/\$defs/Weight',
    },
  },
  'required': <Object?>['component', 'label'],
};

final ComponentApi buttonComponentApi = ComponentApi(
  name: 'Button',
  schema: Schema.fromMap(_buttonSchema),
);

class $ButtonComponent extends ComponentImplementation {
  static const ComponentSpec spec = ComponentSpec('Button', _buttonSchema);

  $ButtonComponent()
    : super(
        name: buttonComponentApi.name,
        schema: buttonComponentApi.schema,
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
              return ButtonComponent.build(
                label: labelDecoded ?? '',
                onPress: raw.action('onPress'),
                command: raw.value('command'),
              );
            },
      );
}
