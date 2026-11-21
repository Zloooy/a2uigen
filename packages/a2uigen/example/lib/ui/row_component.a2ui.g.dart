// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

part of 'row_component.dart';

// **************************************************************************
// A2uiGenPropsGenerator
// **************************************************************************

/// The generated contract of [RowProps]: one abstract getter per property,
/// `copyWith`, and
/// field-wise `==` / `hashCode` — `List` fields compare by identity,
/// matching freezed's documented behaviour.
mixin _$RowProps {
  List<ComponentNode<ComponentImplementation>>? get children;

  RowProps copyWith({List<ComponentNode<ComponentImplementation>>? children}) =>
      _RowProps(children: children ?? this.children);

  @override
  bool operator ==(Object other) =>
      other is _RowProps && other.children == children;

  @override
  int get hashCode => Object.hashAll(<Object?>[children]);

  @override
  String toString() => 'RowProps(children: $children)';
}

/// The generated concrete implementation of [RowProps] — the storage the
/// user class leaves to the part file (freezed's Concrete half).
class _RowProps implements RowProps {
  const _RowProps({this.children});

  @override
  final List<ComponentNode<ComponentImplementation>>? children;

  @override
  RowProps copyWith({List<ComponentNode<ComponentImplementation>>? children}) =>
      _RowProps(children: children ?? this.children);
}

final ComponentApi rowComponentApi = ComponentApi(
  name: 'Row',
  schema: Schema.fromMap(<String, Object?>{
    'type': 'object',
    'properties': <String, Object?>{
      'component': <String, Object?>{'const': 'Row'},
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
        'description': 'The child components, laid out side by side',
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

RowProps rowPropsFrom(ComponentProps raw) {
  return _RowProps(children: raw.children('children'));
}

class $RowComponent extends ComponentImplementation {
  static const ComponentSpec spec = ComponentSpec('Row', <String, Object?>{
    'type': 'object',
    'properties': <String, Object?>{
      'component': <String, Object?>{'const': 'Row'},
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
        'description': 'The child components, laid out side by side',
      },
      'weight': <String, Object?>{
        'type': 'number',
        'description': 'The relative weight of this component within a Row or Column. This is similar to the CSS \'flex-grow\' property. Note: this may ONLY be set when the component is a direct descendant of a Row or Column.',
        'catalogDefRef': '#/\$defs/Weight',
      },
    },
    'required': <Object?>['component'],
  });

  $RowComponent()
    : super(
        name: rowComponentApi.name,
        schema: rowComponentApi.schema,
        builder:
            (
              BuildContext context,
              ComponentNode<ComponentImplementation> node,
              ComponentProps raw,
              ChildWidgetBuilder buildChild,
            ) => RowComponent.build(
              context,
              A2uiGenNode(node),
              rowPropsFrom(raw),
              buildChild,
            ),
      );
}
