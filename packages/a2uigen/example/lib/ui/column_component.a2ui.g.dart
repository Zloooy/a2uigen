// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

part of 'column_component.dart';

// **************************************************************************
// A2uiGenPropsGenerator
// **************************************************************************

/// The generated contract of [ColumnProps]: one abstract getter per property,
/// `copyWith`, and
/// field-wise `==` / `hashCode` — `List` fields compare by identity,
/// matching freezed's documented behaviour.
mixin _$ColumnProps {
  List<ComponentNode<ComponentImplementation>>? get children;

  ColumnProps copyWith({
    List<ComponentNode<ComponentImplementation>>? children,
  }) => _ColumnProps(children: children ?? this.children);

  @override
  bool operator ==(Object other) =>
      other is _ColumnProps && other.children == children;

  @override
  int get hashCode => Object.hashAll(<Object?>[children]);

  @override
  String toString() => 'ColumnProps(children: $children)';
}

/// The generated concrete implementation of [ColumnProps] — the storage the
/// user class leaves to the part file (freezed's Concrete half).
class _ColumnProps implements ColumnProps {
  const _ColumnProps({this.children});

  @override
  final List<ComponentNode<ComponentImplementation>>? children;

  @override
  ColumnProps copyWith({
    List<ComponentNode<ComponentImplementation>>? children,
  }) => _ColumnProps(children: children ?? this.children);
}

final ComponentApi columnComponentApi = ComponentApi(
  name: 'Column',
  schema: Schema.fromMap(<String, Object?>{
    'type': 'object',
    'properties': <String, Object?>{
      'component': <String, Object?>{'const': 'Column'},
      'children': <String, Object?>{
        'anyOf': <Object?>[
          <String, Object?>{
            'type': 'array',
            'items': <String, Object?>{
              'commonTypesRef': 'common_types.json#/\$defs/ComponentId',
            },
          },
          <String, Object?>{
            'type': 'object',
            'properties': <String, Object?>{
              'componentId': <String, Object?>{
                'commonTypesRef': 'common_types.json#/\$defs/ComponentId',
              },
              'path': <String, Object?>{'type': 'string'},
            },
            'required': <Object?>['componentId', 'path'],
          },
        ],
        'commonTypesRef': 'common_types.json#/\$defs/ChildList',
        'description': 'The child components, stacked top to bottom',
      },
      'weight': <String, Object?>{
        'type': 'number',
        'description': 'The relative weight of this component within a Row or Column. This is similar to the CSS \'flex-grow\' property. Note: this may ONLY be set when the component is a direct descendant of a Row or Column.',
        'catalogDefRef': '#/\$defs/Weight',
      },
    },
    'required': <Object?>['component'],
  }),
);

ColumnProps columnPropsFrom(ComponentProps raw) {
  return _ColumnProps(children: raw.children('children'));
}

class $ColumnComponent extends ComponentImplementation {
  static const ComponentSpec spec = ComponentSpec('Column', <String, Object?>{
    'type': 'object',
    'properties': <String, Object?>{
      'component': <String, Object?>{'const': 'Column'},
      'children': <String, Object?>{
        'anyOf': <Object?>[
          <String, Object?>{
            'type': 'array',
            'items': <String, Object?>{
              'commonTypesRef': 'common_types.json#/\$defs/ComponentId',
            },
          },
          <String, Object?>{
            'type': 'object',
            'properties': <String, Object?>{
              'componentId': <String, Object?>{
                'commonTypesRef': 'common_types.json#/\$defs/ComponentId',
              },
              'path': <String, Object?>{'type': 'string'},
            },
            'required': <Object?>['componentId', 'path'],
          },
        ],
        'commonTypesRef': 'common_types.json#/\$defs/ChildList',
        'description': 'The child components, stacked top to bottom',
      },
      'weight': <String, Object?>{
        'type': 'number',
        'description': 'The relative weight of this component within a Row or Column. This is similar to the CSS \'flex-grow\' property. Note: this may ONLY be set when the component is a direct descendant of a Row or Column.',
        'catalogDefRef': '#/\$defs/Weight',
      },
    },
    'required': <Object?>['component'],
  });

  $ColumnComponent()
    : super(
        name: columnComponentApi.name,
        schema: columnComponentApi.schema,
        builder:
            (
              BuildContext context,
              ComponentNode<ComponentImplementation> node,
              ComponentProps raw,
              ChildWidgetBuilder buildChild,
            ) => ColumnComponent.build(
              context,
              A2uiGenNode(node),
              columnPropsFrom(raw),
              buildChild,
            ),
      );
}
