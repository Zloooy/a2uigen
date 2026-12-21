// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

part of 'card_component.dart';

// **************************************************************************
// A2uiGenPropsGenerator
// **************************************************************************

const Map<String, Object?> _cardSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'component': <String, Object?>{'const': 'Card'},
    'child': <String, Object?>{
      'commonTypesRef': 'common_types.json#/\$defs/Child',
      'description': 'The single component to frame',
    },
    'weight': <String, Object?>{
      'type': 'number',
      'description': 'The relative weight of this component within a Row or Column. This is similar to the CSS \'flex-grow\' property. Note: this may ONLY be set when the component is a direct descendant of a Row or Column.',
      'catalogDefRef': '#/\$defs/Weight',
    },
  },
  'required': <Object?>['component'],
};

final ComponentApi cardComponentApi = ComponentApi(
  name: 'Card',
  schema: Schema.fromMap(_cardSchema),
);

class $CardComponent extends ComponentImplementation {
  static const ComponentSpec spec = ComponentSpec('Card', _cardSchema);

  $CardComponent()
    : super(
        name: cardComponentApi.name,
        schema: cardComponentApi.schema,
        builder:
            (
              BuildContext context,
              ComponentNode<ComponentImplementation> node,
              ComponentProps raw,
              ChildWidgetBuilder buildChild,
            ) {
              return CardComponent.build(
                child: raw.child('child'),
                buildChild: buildChild,
              );
            },
      );
}
