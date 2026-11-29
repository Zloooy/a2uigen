// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

part of 'table_component.dart';

// **************************************************************************
// A2uiGenPropsGenerator
// **************************************************************************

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

List<TableRow> tableRowListFrom(List<Object?> items) {
  return [
    for (final Object? item in items)
      if (ComponentProps.unwrap(item) case final Map<Object?, Object?> map)
        _TableRow(
          cells:
              (ComponentProps.unwrap(map['cells']) as List<Object?>? ??
                      const [])
                  .whereType<String>()
                  .toList(),
        ),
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

final ComponentApi tableComponentApi = ComponentApi(
  name: 'Table',
  schema: Schema.fromMap(<String, Object?>{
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
  }),
  allowedChildren: <String>[],
);

TableProps tablePropsFrom(ComponentProps raw) {
  return _TableProps(
    columns: raw.list('columns').whereType<String>().toList(),
    rows: raw.value('rows') == null ? null : tableRowListFrom(raw.list('rows')),
  );
}

class $TableComponent extends ComponentImplementation {
  static const ComponentSpec spec = ComponentSpec('Table', <String, Object?>{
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
  }, allowedChildren: <String>[]);

  $TableComponent()
    : super(
        name: tableComponentApi.name,
        schema: tableComponentApi.schema,
        allowedChildren: <String>[],
        builder:
            (
              BuildContext context,
              ComponentNode<ComponentImplementation> node,
              ComponentProps raw,
              Object? _,
            ) => TableComponent.build(
              context,
              A2uiGenNode(node),
              tablePropsFrom(raw),
            ),
      );
}
