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
    id: 'https://example.com/catalogs/table/v1/catalog.json',
    components: components,
    functions: functions,
    protocolVersion:
        A2uiProtocolVersion.tryParseSemVer('1.0') ?? A2uiProtocolVersion.v1_0,
    title: 'Table catalog',
    description: 'A mobile-app catalog: Table, Button, Column, Row, Card, Text, CheckBox, TextField, and DurationPicker components, with alert, setData, startTimer, stopTimer, and formatTime functions.',
    instructions: '''Build mobile-app screens from Text, Table, Button, CheckBox, TextField, and DurationPicker, laid out with Column, Row, and Card, and made reactive with the setData, startTimer, stopTimer, and formatTime functions.

Protocol:
- A data binding uses the `@path` key (not `path`).
- A function call uses the `@call` form.
- A bound prop re-renders the component when the path changes.

Component: Table
Properties:
- columns (required, list<string>): Column headers
- rows (optional, list<object>): The table body, one row per entry

Component: Button
Properties:
- label (required, string): The text shown on the button
- onPress (optional, action): The action to run when the button is pressed
- command (optional, any, call: alert): An optional whitelisted command call

Component: Column
Properties:
- children (optional, children): The child components, stacked top to bottom

Component: Row
Properties:
- children (optional, children): The child components, laid out side by side

Component: Card
Properties:
- child (optional, child): The single component to frame

Component: Text
Properties:
- text (required, string): The text to show
- variant (optional, enum, values: [h1, h2, h3, h4, h5, caption]): The heading level to style the text with

Component: CheckBox
Properties:
- label (required, string): The text shown beside the box
- value (required, boolean, writable): The data path the box reads and writes

Component: TextField
Properties:
- label (required, string): The text shown above the field
- value (required, string, writable): The data path the field reads and writes

Component: DurationPicker
Properties:
- label (required, string): The text shown above the field
- value (required, integer, writable): The data path holding a duration in whole minutes

Function: alert
Description: Shows the given text in a modal alert dialog. Requires a user activation, so call it from a component action such as a Button's onPress. This function has no return value.
Return type: void
Requires user activation: true
Arguments:
- text (required, string): The text to show in the alert

Function: setData
Description: Writes a value to a path in the surface data model. Every component bound to that path updates. Use it from a component action such as a Button's onPress to change what the surface shows. This function has no return value.
Return type: void
Arguments:
- path (required, string): The data path to write, e.g. "/form/name"
- value (required, any): The value to store at the path

Function: startTimer
Description: Starts a named timer. Each second it writes the remaining seconds to the data path "/timers/<name>" and their mm:ss clock to "/timers/<name>-clock", so bind a Text prop to those paths to show the countdown. Give "seconds" to count down from them and stop at zero; omit it for a stopwatch that counts up until stopTimer. Starting a running timer resets it. This function has no return value.
Return type: void
Arguments:
- name (required, string): The timer name; its ticks write `/timers/<name>`
- seconds (optional, integer): The whole seconds to count down from; the timer stops at zero.

Omit it for a stopwatch that counts up and runs until stopTimer.

Function: stopTimer
Description: Stops the named timer started by startTimer. The last value stays at "/timers/<name>". This function has no return value.
Return type: void
Arguments:
- name (required, string): The timer name to stop

Function: formatTime
Description: Formats a whole number of seconds as an mm:ss clock, e.g. 65 gives "01:05". Pass the seconds a timer ticks into "/timers/<name>" to show a clock. This function returns a string.
Return type: string
Arguments:
- seconds (required, integer): The whole seconds to format, e.g. the data path a timer ticks into''',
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
