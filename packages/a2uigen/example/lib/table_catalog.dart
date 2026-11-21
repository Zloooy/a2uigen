import 'package:a2uigen_annotation/a2uigen_annotation.dart';
import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';

import 'alert_function.dart';
import 'set_data_function.dart';
import 'timer_functions.dart';
import 'ui/button_component.dart';
import 'ui/card_component.dart';
import 'ui/checkbox_component.dart';
import 'ui/column_component.dart';
import 'ui/duration_picker_component.dart';
import 'ui/row_component.dart';
import 'ui/table_component.dart';
import 'ui/text_component.dart';
import 'ui/text_field_component.dart';

part 'table_catalog.a2ui.g.dart';

/// The id the agent and the renderer both use to name this catalog.
const String tableCatalogId =
    'https://example.com/catalogs/table/v1/catalog.json';

/// The custom catalog's definition: the agent instructions and the components
/// and functions it registers.
///
/// Free of widgets: the contracts are generated from the annotated component
/// and function classes it lists, and the renderer pairs them with the widget
/// builders and the function bodies — see `SurfaceRenderer`.
final TableCatalogDefinition tableCatalogDefinition = TableCatalogDefinition();

/// The agent-facing definition of the table catalog: its id, instructions,
/// component contracts, and function contracts. See [tableCatalogDefinition].
///
/// The [A2uiGenCatalog] annotation is the source the generator reads to emit the
/// component registry (`a2uiTableCatalogComponents`), the function registry
/// (`a2uiTableCatalogFunctions`), and the `tableCatalogFrom` composition. Its
/// `components` and `functions` hold the `spec` static-const field of each
/// implementation class; being `const`, the entries are const field references
/// — no instance and no bare class literal.
@A2uiGenCatalog(
  id: 'https://example.com/catalogs/table/v1/catalog.json',
  instructions:
      'Build mobile-app screens from Text, Table, Button, CheckBox, TextField, '
      'and DurationPicker, laid out with Column, Row, and Card, and made '
      'reactive with the setData, startTimer, stopTimer, and formatTime '
      'functions.',
  components: [
    TableComponent.spec,
    ButtonComponent.spec,
    ColumnComponent.spec,
    RowComponent.spec,
    CardComponent.spec,
    TextComponent.spec,
    CheckBoxComponent.spec,
    TextFieldComponent.spec,
    DurationPickerComponent.spec,
  ],
  functions: [
    AlertFunction.spec,
    SetDataFunction.spec,
    StartTimerFunction.spec,
    StopTimerFunction.spec,
    FormatTimeFunction.spec,
  ],
)
class TableCatalogDefinition {
  const TableCatalogDefinition();

  /// The catalog id, shared with the renderer.
  String get id => tableCatalogId;

  /// The protocol version this catalog speaks.
  A2uiProtocolVersion get protocolVersion => A2uiProtocolVersion.v1_0;

  /// Human-readable title for the catalog.
  String get title => 'Table catalog';

  /// Human-readable description for the catalog.
  String get description =>
      'A mobile-app catalog: Table, Button, Column, Row, Card, Text, CheckBox, '
      'TextField, and DurationPicker components, with alert, setData, '
      'startTimer, stopTimer, and formatTime functions.';

  /// Instructions written around the SDK's prompt snippet, telling the model
  /// how to emit the catalog's components and functions.
  String get instructions => '''
Build mobile-app screens from these components:

- Text: "component": "Text", "text": the string to show, and optional
  "variant": one of "h1".."h5" or "caption" for heading sizes.
- Table: "component": "Table", "columns": a list of column-name strings, and
  optional "rows": a list of {"cells": ["...", "..."]} objects, one per row,
  each cell a string.
- Button: "component": "Button", "label": the text on it, and optional
  "onPress": the action to run when the user presses it.
- CheckBox: "component": "CheckBox", "label": the text beside the box, and
  "value": a data path it reads and writes, e.g.
  {"value": {"@path": "/form/agreed"}}.
- TextField: "component": "TextField", "label": the text above the field, and
  "value": a data path it reads and writes.
- DurationPicker: "component": "DurationPicker", "label": the text above the
  field, and "value": a data path holding a duration in whole minutes; the
  user picks it from a clock dialog.
- Column: "component": "Column", "children": a list of the ids of other
  components, stacked top to bottom.
- Row: "component": "Row", "children": a list of at most two component ids,
  side by side.
- Card: "component": "Card", "child": the id of one component to draw inside
  a card.

Data binding and reactivity:

- Protocol 1.0: a data binding is the reserved "@path" key, NOT "path".
  Where a prop above says "a data path", send {"@path": "/a/b"} instead of a
  literal; {"path": "/a/b"} fails validation. Components bound to a path
  re-render when the path changes.
- setData writes a value to a path: {"onPress": {"functionCall":
  {"@call": "setData", "args": {"path": "/form/name", "value": "..."}}}}.
  Every component bound to that path updates. Use it from a Button's
  "onPress" to change what the surface shows. (Inside setData's "args",
  "path" is a plain string argument, not a binding.)
- startTimer/stopTimer run named timers. startTimer's "name" makes it write
  remaining whole seconds to "/timers/<name>" and their mm:ss clock to
  "/timers/<name>-clock" every second; startTimer's optional "seconds" counts
  DOWN from that many seconds and stops itself at zero, and omitting it counts
  UP as a stopwatch until stopTimer's "name" stops it. To show a clock, bind a
  Text's "text" to {"@path": "/timers/stopwatch-clock"}.
- formatTime renders a whole number of seconds as an mm:ss clock and returns
  that string. Call it as a value: {"text": {"@call": "formatTime", "args":
  {"seconds": {"@path": "/timers/quiz"}}}} shows the timer at
  "/timers/quiz" as a clock, and it re-renders on every tick.
- alert shows its "text" argument in a modal dialog.
- The functions require a user activation, so they may appear only as a
  Button's "onPress" — never as a value the surface renders by itself. Name
  the function with the reserved "@call" key (protocol 1.0), not "call".
- A surface has exactly one root, the component with "id": "root", and every
  other component must be reachable from it. Never leave a component
  unreferenced — an orphan fails validation.
''';
}
