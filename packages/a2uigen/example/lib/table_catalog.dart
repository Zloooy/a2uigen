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

const String tableCatalogId =
    'https://example.com/catalogs/table/v1/catalog.json';

/// The custom catalog's definition: the agent instructions and the components
/// and functions it registers.
///
/// Free of widgets: the contracts are generated from the annotated component
/// and function classes it lists, and the renderer pairs them with the widget
/// builders and the function bodies — see `SurfaceRenderer`.
final TableCatalogDefinition tableCatalogDefinition = TableCatalogDefinition();

/// The agent-facing definition of the table catalog: its id, preamble,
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
  title: 'Table catalog',
  description:
      'A mobile-app catalog: Table, Button, Column, Row, Card, Text, CheckBox, '
      'TextField, and DurationPicker components, with alert, setData, '
      'startTimer, stopTimer, and formatTime functions.',
  protocolVersion: '1.0',
  preamble:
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
}
