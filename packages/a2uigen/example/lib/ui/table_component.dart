import 'package:a2uigen_annotation/a2uigen_annotation.dart';
import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:json_schema_builder/json_schema_builder.dart';
import 'package:material_ui/material_ui.dart';

part 'table_component.a2ui.g.dart';

/// One row of the `Table`: the nested `@A2uiGenProps` class the `rows` field's
/// element type names. The generator emits its contract pair and the
/// `tableRowFrom`/`tableRowListFrom` sub-decoders into the part file; a row's
/// `cells` are plain strings, one per column.
@A2uiGenProps()
abstract class TableRow({
  @A2uiGenProp(description: 'The row cells, one string per column')
  @override
  required final List<String> cells,
}) with _$TableRow;

/// The `Table` component's props: the single source of truth for its contract.
///
/// The generator reads this class's `const factory` parameters and emits the
/// JSON schema, `tableComponentApi`, `tablePropsFrom`, and the
/// `$TableComponent` base into `table_component.a2ui.g.dart`.
///
/// `columns` is a required `List<String>`, so it classifies as a
/// `DynamicStringList` property. `rows` is a `List<TableRow>` — a nested
/// `@A2uiGenProps` class — and classifies as an array of objects.
@A2uiGenProps()
abstract class TableProps({
  @A2uiGenProp(description: 'Column headers')
  @override
  required final List<String> columns,
  @A2uiGenProp(description: 'The table body, one row per entry')
  @override
  final List<TableRow>? rows,
}) with _$TableProps;

/// The `Table` component's implementation: the generated
/// [tableComponentApi]'s contract paired with the widget that draws it.
///
/// This file is the only place that knows a `Table` is drawn as a Material
/// [DataTable]. The annotation marks the class for `a2uigen`, which
/// reads the static [TableComponent.build] method and emits the
/// [tablePropsFrom] decoder and the `$TableComponent` base this class extends.
///
/// `build` here is the A2UI business-logic method, not a widget `build`. Props
/// arrive only as the typed [props] record. A `Table` has no child property and
/// declares an empty `allowedChildren`, so this method takes no
/// `ChildWidgetBuilder`.
// The generator resolves this annotation by class name and reads the static
// `build` method; empty `allowedChildren` marks the Table a leaf, so the
// generated base drops the fourth `builder` argument.
@A2uiGenComponent('Table', allowedChildren: [])
class TableComponent extends $TableComponent {
  TableComponent() : super();

  /// The catalog entry carrier this class inherits from `$TableComponent`
  /// (`static const ComponentSpec spec`), re-declared so the
  /// `@A2uiGenCatalog(components: [TableComponent.spec])` entry names this class.
  static const ComponentSpec spec = $TableComponent.spec;

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    TableProps props,
  ) {
    if (props.columns.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Text('Table has no columns.'),
      );
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        columns: [for (final c in props.columns) DataColumn(label: Text(c))],
        rows: [
          for (final TableRow row in props.rows ?? const <TableRow>[])
            DataRow(
              cells: [
                for (final String cell in row.cells) DataCell(Text(cell)),
              ],
            ),
        ],
      ),
    );
  }
}
