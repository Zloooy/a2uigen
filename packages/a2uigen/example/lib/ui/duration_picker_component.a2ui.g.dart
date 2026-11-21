// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

part of 'duration_picker_component.dart';

// **************************************************************************
// A2uiGenPropsGenerator
// **************************************************************************

/// The generated contract of [DurationPickerProps]: one abstract getter per property,
/// no copy​With (a @A2uiGenWritable() field's writer identity matters), and
/// field-wise `==` / `hashCode` — `List` fields compare by identity,
/// matching freezed's documented behaviour.
mixin _$DurationPickerProps {
  // copy​With is not emitted: a @A2uiGenWritable() field carries a
  // writer closure whose identity matters, so a copy would share or
  // drop it.

  String get label;
  int? get value;
  set value(int? value);
  bool get canWriteValue;

  @override
  bool operator ==(Object other) =>
      other is _DurationPickerProps &&
      other.label == label &&
      other.value == value;

  @override
  int get hashCode => Object.hash(label, value);

  @override
  String toString() => 'DurationPickerProps(label: $label, value: $value)';
}

/// The generated concrete implementation of [DurationPickerProps] — the storage the
/// user class leaves to the part file (freezed's Concrete half).
class _DurationPickerProps implements DurationPickerProps {
  _DurationPickerProps({
    required this.label,
    int? value,
    void Function(int?)? onWriteValue,
  }) : _value = value,
       _onWriteValue = onWriteValue;

  @override
  final String label;

  int? _value;
  final void Function(int?)? _onWriteValue;

  @override
  int? get value => _value;

  @override
  set value(int? value) {
    _value = value;
    _onWriteValue?.call(value);
  }

  @override
  bool get canWriteValue => _onWriteValue != null;
}

final ComponentApi durationPickerComponentApi = ComponentApi(
  name: 'DurationPicker',
  schema: Schema.fromMap(<String, Object?>{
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
    'required': <Object?>['component', 'label'],
  }),
  allowedChildren: <String>[],
);

DurationPickerProps durationPickerPropsFrom(ComponentProps raw) {
  return _DurationPickerProps(
    label: raw.string('label') ?? '',
    value: raw.number('value')?.round(),
    onWriteValue: raw.writable('value') == null
        ? null
        : (int? value) => raw.writable('value')!.set(value),
  );
}

class $DurationPickerComponent extends ComponentImplementation {
  static const ComponentSpec spec = ComponentSpec(
    'DurationPicker',
    <String, Object?>{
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
      'required': <Object?>['component', 'label'],
    },
    allowedChildren: <String>[],
  );

  $DurationPickerComponent()
    : super(
        name: durationPickerComponentApi.name,
        schema: durationPickerComponentApi.schema,
        allowedChildren: <String>[],
        builder:
            (
              BuildContext context,
              ComponentNode<ComponentImplementation> node,
              ComponentProps raw,
              Object? _,
            ) => DurationPickerComponent.build(
              context,
              A2uiGenNode(node),
              durationPickerPropsFrom(raw),
            ),
      );
}
