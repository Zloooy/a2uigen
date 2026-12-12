// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

part of 'table_catalog.dart';

// **************************************************************************
// A2uiGenPropsGenerator
// **************************************************************************

final List<ComponentImplementation> a2uiTableCatalogComponents =
    <ComponentImplementation>[
      TableComponent(),
      ButtonComponent(),
      ColumnComponent(),
      RowComponent(),
      CardComponent(),
      TextComponent(),
      CheckBoxComponent(),
      TextFieldComponent(),
      DurationPickerComponent(),
    ];

final List<FunctionImplementation> a2uiTableCatalogFunctions =
    <FunctionImplementation>[
      AlertFunction(),
      SetDataFunction(),
      StartTimerFunction(),
      StopTimerFunction(),
      FormatTimeFunction(),
    ];

CatalogImplementation tableCatalogFrom(
  TableCatalogDefinition definition,
  List<ComponentImplementation> components,
  List<FunctionImplementation> functions,
) {
  return CatalogImplementation(
    id: definition.id,
    components: components,
    functions: functions,
    protocolVersion: definition.protocolVersion,
    title: definition.title,
    description: definition.description,
    instructions: definition.instructions,
    definitions: <String, Object?>{
      'Weight': <String, Object?>{
        'type': 'number',
        'description': 'The relative weight of this component within a Row or Column. This is similar to the CSS \'flex-grow\' property. Note: this may ONLY be set when the component is a direct descendant of a Row or Column.',
      },
      'FunctionCall_callOnly_alert': <String, Object?>{
        'oneOf': <Object?>[
          <String, Object?>{
            'type': 'object',
            'properties': <String, Object?>{
              '@call': <String, Object?>{'const': 'alert'},
              'args': <String, Object?>{
                'type': 'object',
                'properties': <String, Object?>{
                  'text': <String, Object?>{
                    'oneOf': <Object?>[
                      <String, Object?>{'type': 'string'},
                      <String, Object?>{
                        'type': 'object',
                        'properties': <String, Object?>{
                          '@path': <String, Object?>{'type': 'string'},
                        },
                        'required': <Object?>['@path'],
                        'commonTypesRef':
                            'common_types.json#/\$defs/DataBinding',
                      },
                      <String, Object?>{
                        'type': 'object',
                        'properties': <String, Object?>{
                          '@call': <String, Object?>{'type': 'string'},
                        },
                        'required': <Object?>['@call'],
                        'commonTypesRef':
                            'common_types.json#/\$defs/FunctionCall',
                      },
                    ],
                    'commonTypesRef': 'common_types.json#/\$defs/DynamicString',
                    'description': 'The text to show in the alert',
                  },
                },
                'required': <Object?>['text'],
                'unevaluatedProperties': false,
              },
            },
            'required': <Object?>['@call', 'args'],
            'additionalProperties': false,
          },
        ],
      },
    },
  );
}
