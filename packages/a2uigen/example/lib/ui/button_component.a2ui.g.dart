// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

part of 'button_component.dart';

// **************************************************************************
// A2uiGenPropsGenerator
// **************************************************************************

/// The generated contract of [ButtonProps]: one abstract getter per property,
/// `copyWith`, and
/// field-wise `==` / `hashCode` — `List` fields compare by identity,
/// matching freezed's documented behaviour.
mixin _$ButtonProps {
  String get label;
  NodeAction? get onPress;
  Object? get command;

  ButtonProps copyWith({String? label, NodeAction? onPress, Object? command}) =>
      _ButtonProps(
        label: label ?? this.label,
        onPress: onPress ?? this.onPress,
        command: command ?? this.command,
      );

  @override
  bool operator ==(Object other) =>
      other is _ButtonProps &&
      other.label == label &&
      other.onPress == onPress &&
      other.command == command;

  @override
  int get hashCode => Object.hash(label, onPress, command);

  @override
  String toString() =>
      'ButtonProps(label: $label, onPress: $onPress, command: $command)';
}

/// The generated concrete implementation of [ButtonProps] — the storage the
/// user class leaves to the part file (freezed's Concrete half).
class _ButtonProps implements ButtonProps {
  const _ButtonProps({required this.label, this.onPress, this.command});

  @override
  final String label;

  @override
  final NodeAction? onPress;

  @override
  final Object? command;

  @override
  ButtonProps copyWith({String? label, NodeAction? onPress, Object? command}) =>
      _ButtonProps(
        label: label ?? this.label,
        onPress: onPress ?? this.onPress,
        command: command ?? this.command,
      );
}

final ComponentApi buttonComponentApi = ComponentApi(
  name: 'Button',
  schema: Schema.fromMap(<String, Object?>{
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
  }),
  allowedChildren: <String>[],
);

ButtonProps buttonPropsFrom(ComponentProps raw) {
  return _ButtonProps(
    label: raw.string('label') ?? '',
    onPress: raw.action('onPress'),
    command: raw.value('command'),
  );
}

class $ButtonComponent extends ComponentImplementation {
  static const ComponentSpec spec = ComponentSpec('Button', <String, Object?>{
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
  }, allowedChildren: <String>[]);

  $ButtonComponent()
    : super(
        name: buttonComponentApi.name,
        schema: buttonComponentApi.schema,
        allowedChildren: <String>[],
        builder:
            (
              BuildContext context,
              ComponentNode<ComponentImplementation> node,
              ComponentProps raw,
              Object? _,
            ) => ButtonComponent.build(
              context,
              A2uiGenNode(node),
              buttonPropsFrom(raw),
            ),
      );
}
