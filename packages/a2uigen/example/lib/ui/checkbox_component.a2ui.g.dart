// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

part of 'checkbox_component.dart';

// **************************************************************************
// A2uiGenPropsGenerator
// **************************************************************************

/// The generated contract of [CheckBoxProps]: one abstract getter per property,
/// no copy​With (a @A2uiGenWritable() field's writer identity matters), and
/// field-wise `==` / `hashCode` — `List` fields compare by identity,
/// matching freezed's documented behaviour.
mixin _$CheckBoxProps {
  // copy​With is not emitted: a @A2uiGenWritable() field carries a
  // writer closure whose identity matters, so a copy would share or
  // drop it.

  String get label;
  bool? get value;
  set value(bool? value);
  bool get canWriteValue;

  @override
  bool operator ==(Object other) =>
      other is _CheckBoxProps && other.label == label && other.value == value;

  @override
  int get hashCode => Object.hash(label, value);

  @override
  String toString() => 'CheckBoxProps(label: $label, value: $value)';
}

/// The generated concrete implementation of [CheckBoxProps] — the storage the
/// user class leaves to the part file (freezed's Concrete half).
class _CheckBoxProps implements CheckBoxProps {
  _CheckBoxProps({
    required this.label,
    bool? value,
    void Function(bool?)? onWriteValue,
  }) : _value = value,
       _onWriteValue = onWriteValue;

  @override
  final String label;

  bool? _value;
  final void Function(bool?)? _onWriteValue;

  @override
  bool? get value => _value;

  @override
  set value(bool? value) {
    _value = value;
    _onWriteValue?.call(value);
  }

  @override
  bool get canWriteValue => _onWriteValue != null;
}

final ComponentApi checkBoxComponentApi = ComponentApi(
  name: 'CheckBox',
  schema: Schema.fromMap(<String, Object?>{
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
    'required': <Object?>['component', 'label'],
  }),
  allowedChildren: <String>[],
);

CheckBoxProps checkBoxPropsFrom(ComponentProps raw) {
  return _CheckBoxProps(
    label: raw.string('label') ?? '',
    value: raw.boolean('value'),
    onWriteValue: raw.writable('value') == null
        ? null
        : (bool? value) => raw.writable('value')!.set(value),
  );
}

class $CheckBoxComponent extends ComponentImplementation {
  static const ComponentSpec spec = ComponentSpec('CheckBox', <String, Object?>{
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
    'required': <Object?>['component', 'label'],
  }, allowedChildren: <String>[]);

  $CheckBoxComponent()
    : super(
        name: checkBoxComponentApi.name,
        schema: checkBoxComponentApi.schema,
        allowedChildren: <String>[],
        builder:
            (
              BuildContext context,
              ComponentNode<ComponentImplementation> node,
              ComponentProps raw,
              Object? _,
            ) => CheckBoxComponent.build(
              context,
              A2uiGenNode(node),
              checkBoxPropsFrom(raw),
            ),
      );
}
