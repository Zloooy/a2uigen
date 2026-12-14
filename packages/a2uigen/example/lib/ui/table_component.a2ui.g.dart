// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

part of 'table_component.dart';

// **************************************************************************
// A2uiGenPropsGenerator
// **************************************************************************

const A2uiCodec<TableRow> tableRowCodec = _TableRowCodec();

final class _TableRowCodec extends A2uiCodec<TableRow> {
  const _TableRowCodec();

  @override
  Map<String, Object?> get schema => <String, Object?>{
    'type': 'object',
    'properties': <String, Object?>{
      'cells': <String, Object?>{
        'oneOf': <Object?>[
          <String, Object?>{
            'type': 'array',
            'items': <String, Object?>{'type': 'string'},
          },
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
        'commonTypesRef': 'common_types.json#/\$defs/DynamicStringList',
        'description': 'The row cells, one string per column',
      },
    },
    'required': <Object?>['cells'],
  };

  @override
  TableRow? decode(Object? raw, A2uiCodecContext ctx) => tableRowFrom(raw);

  @override
  Object? encode(TableRow value, A2uiCodecContext ctx) => <String, Object?>{
    'cells': value.cells,
  };
}

/// The generated contract of [TableRow]: one abstract getter per property,
/// `copyWith`, and
/// field-wise `==` / `hashCode` — `List` fields compare by identity,
/// matching freezed's documented behaviour.
mixin _$TableRow {
  List<String> get cells;

  TableRow copyWith({List<String>? cells}) =>
      _TableRow(cells: cells ?? this.cells);

  @override
  bool operator ==(Object other) => other is _TableRow && other.cells == cells;

  @override
  int get hashCode => Object.hashAll(<Object?>[cells]);

  @override
  String toString() => 'TableRow(cells: $cells)';
}

/// The generated concrete implementation of [TableRow] — the storage the
/// user class leaves to the part file (freezed's Concrete half).
class _TableRow implements TableRow {
  const _TableRow({required this.cells});

  @override
  final List<String> cells;

  @override
  TableRow copyWith({List<String>? cells}) =>
      _TableRow(cells: cells ?? this.cells);
}

TableRow? tableRowFrom(Object? value) {
  if (A2uiCodec.unwrapDeep(value) case final Map<Object?, Object?> map) {
    final ComponentProps raw = ComponentProps(map.cast<String, Object?>());
    final List<String>? cellsDecoded = stringList.decode(
      A2uiCodec.unwrapDeep(raw['cells']),
      A2uiComponentCodecContext(key: 'cells', props: raw),
    );
    return _TableRow(cells: cellsDecoded ?? <String>[]);
  }
  return null;
}

List<TableRow> tableRowListFrom(List<Object?> items) {
  return [
    for (final Object? item in items)
      if (A2uiCodec.unwrapDeep(item) case final Map<Object?, Object?> map)
        () {
          final ComponentProps raw = ComponentProps(
            map.cast<String, Object?>(),
          );
          final List<String>? cellsDecoded = stringList.decode(
            A2uiCodec.unwrapDeep(raw['cells']),
            A2uiComponentCodecContext(key: 'cells', props: raw),
          );
          return _TableRow(cells: cellsDecoded ?? <String>[]);
        }(),
  ];
}

/// The generated contract of [TableProps]: one abstract getter per property,
/// `copyWith`, and
/// field-wise `==` / `hashCode` — `List` fields compare by identity,
/// matching freezed's documented behaviour.
mixin _$TableProps {
  List<String> get columns;
  List<TableRow>? get rows;

  TableProps copyWith({List<String>? columns, List<TableRow>? rows}) =>
      _TableProps(columns: columns ?? this.columns, rows: rows ?? this.rows);

  @override
  bool operator ==(Object other) =>
      other is _TableProps && other.columns == columns && other.rows == rows;

  @override
  int get hashCode => Object.hash(columns, rows);

  @override
  String toString() => 'TableProps(columns: $columns, rows: $rows)';
}

/// The generated concrete implementation of [TableProps] — the storage the
/// user class leaves to the part file (freezed's Concrete half).
class _TableProps implements TableProps {
  const _TableProps({required this.columns, this.rows});

  @override
  final List<String> columns;

  @override
  final List<TableRow>? rows;

  @override
  TableProps copyWith({List<String>? columns, List<TableRow>? rows}) =>
      _TableProps(columns: columns ?? this.columns, rows: rows ?? this.rows);
}

const Map<String, Object?> _tableSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'component': <String, Object?>{'const': 'Table'},
    'columns': <String, Object?>{
      'oneOf': <Object?>[
        <String, Object?>{
          'type': 'array',
          'items': <String, Object?>{'type': 'string'},
        },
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
      'commonTypesRef': 'common_types.json#/\$defs/DynamicStringList',
      'description': 'Column headers',
    },
    'rows': <String, Object?>{
      'type': 'array',
      'items': <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'cells': <String, Object?>{
            'oneOf': <Object?>[
              <String, Object?>{
                'type': 'array',
                'items': <String, Object?>{'type': 'string'},
              },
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
            'commonTypesRef': 'common_types.json#/\$defs/DynamicStringList',
            'description': 'The row cells, one string per column',
          },
        },
        'required': <Object?>['cells'],
      },
      'description': 'The table body, one row per entry',
    },
    'weight': <String, Object?>{
      'type': 'number',
      'description': 'The relative weight of this component within a Row or Column. This is similar to the CSS \'flex-grow\' property. Note: this may ONLY be set when the component is a direct descendant of a Row or Column.',
      'catalogDefRef': '#/\$defs/Weight',
    },
  },
  'required': <Object?>['component', 'columns'],
};

final ComponentApi tableComponentApi = ComponentApi(
  name: 'Table',
  schema: Schema.fromMap(_tableSchema),
);

TableProps tablePropsFrom(
  ComponentProps raw,
  ComponentNode<ComponentImplementation> node,
) {
  final List<String>? columnsDecoded = stringList.decode(
    A2uiCodec.unwrapDeep(raw['columns']),
    A2uiComponentCodecContext(key: 'columns', props: raw),
  );
  final Object? rowsRaw = A2uiCodec.unwrapDeep(raw['rows']);
  final List<TableRow>? rowsDecoded = rowsRaw is List
      ? rowsRaw
            .map(
              (Object? item) => tableRowCodec.decode(
                A2uiCodec.unwrapDeep(item),
                A2uiComponentCodecContext(key: 'rows', props: raw),
              ),
            )
            .whereType<TableRow>()
            .toList()
      : null;
  return _TableProps(columns: columnsDecoded ?? <String>[], rows: rowsDecoded);
}

class $TableComponent extends ComponentImplementation {
  static const ComponentSpec spec = ComponentSpec('Table', _tableSchema);

  $TableComponent()
    : super(
        name: tableComponentApi.name,
        schema: tableComponentApi.schema,
        builder:
            (
              BuildContext context,
              ComponentNode<ComponentImplementation> node,
              ComponentProps raw,
              Object? _,
            ) => TableComponent.build(
              context,
              A2uiGenNode(node),
              tablePropsFrom(raw, node),
            ),
      );
}
