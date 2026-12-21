// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

part of 'row_component.dart';

// **************************************************************************
// A2uiGenPropsGenerator
// **************************************************************************

const Map<String, Object?> _rowSchema = <String, Object?>{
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
};

final ComponentApi rowComponentApi = ComponentApi(
  name: 'Row',
  schema: Schema.fromMap(_rowSchema),
);

class $RowComponent extends ComponentImplementation {
  static const ComponentSpec spec = ComponentSpec('Row', _rowSchema);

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
            ) {
              return RowComponent.build(
                children: raw.children('children'),
                buildChild: buildChild,
                context: context,
              );
            },
      );
}
