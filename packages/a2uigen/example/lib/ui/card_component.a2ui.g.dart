// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

part of 'card_component.dart';

// **************************************************************************
// A2uiGenPropsGenerator
// **************************************************************************

/// The generated contract of [CardProps]: one abstract getter per property,
/// `copyWith`, and
/// field-wise `==` / `hashCode` — `List` fields compare by identity,
/// matching freezed's documented behaviour.
mixin _$CardProps {
  ComponentNode<ComponentImplementation>? get child;

  CardProps copyWith({ComponentNode<ComponentImplementation>? child}) =>
      _CardProps(child: child ?? this.child);

  @override
  bool operator ==(Object other) => other is _CardProps && other.child == child;

  @override
  int get hashCode => Object.hashAll(<Object?>[child]);

  @override
  String toString() => 'CardProps(child: $child)';
}

/// The generated concrete implementation of [CardProps] — the storage the
/// user class leaves to the part file (freezed's Concrete half).
class _CardProps implements CardProps {
  const _CardProps({this.child});

  @override
  final ComponentNode<ComponentImplementation>? child;

  @override
  CardProps copyWith({ComponentNode<ComponentImplementation>? child}) =>
      _CardProps(child: child ?? this.child);
}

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

CardProps cardPropsFrom(
  ComponentProps raw,
  ComponentNode<ComponentImplementation> node,
) {
  return _CardProps(child: raw.child('child'));
}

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
            ) => CardComponent.build(
              context,
              A2uiGenNode(node),
              cardPropsFrom(raw, node),
              buildChild,
            ),
      );
}
