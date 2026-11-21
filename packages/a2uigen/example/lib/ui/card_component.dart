import 'package:a2uigen_annotation/a2uigen_annotation.dart';
import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:json_schema_builder/json_schema_builder.dart';
import 'package:material_ui/material_ui.dart';

part 'card_component.a2ui.g.dart';

/// The `Card` component's props: the single source of truth for its contract.
///
/// `child` carries `@A2uiGenChild()` and classifies as a `Child` property: a
/// `Card` frames exactly one other component.
@A2uiGenProps()
abstract class CardProps({
  @A2uiGenChild()
  @A2uiGenProp(description: 'The single component to frame')
  @override
  final ComponentNode<ComponentImplementation>? child,
}) with _$CardProps;

/// The `Card` component's implementation: the generated
/// [cardComponentApi]'s contract paired with the widget that draws it.
///
/// The annotation marks the class for `a2uigen`, which reads the static
/// [CardComponent.build] method and emits the `$CardComponent` base this class
/// extends. The `Card` declares a child property, so `build` takes the fourth
/// `ChildWidgetBuilder` parameter.
@A2uiGenComponent('Card')
class CardComponent extends $CardComponent {
  CardComponent();

  /// The catalog entry carrier this class inherits from `$CardComponent`
  /// (`static const ComponentSpec spec`), re-declared so the
  /// `@A2uiGenCatalog(components: [CardComponent.spec])` entry names this class.
  static const ComponentSpec spec = $CardComponent.spec;

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    CardProps props,
    ChildWidgetBuilder buildChild,
  ) {
    final ComponentNode<ComponentImplementation>? child = props.child;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: child == null
            ? null
            : KeyedSubtree(
                key: NodeKey(child.instanceId),
                child: buildChild(child),
              ),
      ),
    );
  }
}
