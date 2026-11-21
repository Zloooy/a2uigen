import 'package:a2uigen_annotation/a2uigen_annotation.dart';
import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:json_schema_builder/json_schema_builder.dart';
import 'package:material_ui/material_ui.dart';

part 'row_component.a2ui.g.dart';

/// The `Row` component's props: the single source of truth for its contract.
///
/// `children` carries `@A2uiGenChildList()` and classifies as a `ChildList`
/// property. The catalog's second container: a `Row` lays its children out
/// side by side, while a `Column` stacks them.
@A2uiGenProps()
abstract class RowProps({
  @A2uiGenChildList()
  @A2uiGenProp(description: 'The child components, laid out side by side')
  @override
  final List<ComponentNode<ComponentImplementation>>? children,
}) with _$RowProps;

/// The `Row` component's implementation: the generated
/// [rowComponentApi]'s contract paired with the widget that draws it.
///
/// The annotation marks the class for `a2uigen`, which reads the static
/// [RowComponent.build] method and emits the `$RowComponent` base this class
/// extends. The `Row` declares a child-list property, so `build` takes the
/// fourth `ChildWidgetBuilder` parameter.
@A2uiGenComponent('Row')
class RowComponent extends $RowComponent {
  RowComponent();

  /// The catalog entry carrier this class inherits from `$RowComponent`
  /// (`static const ComponentSpec spec`), re-declared so the
  /// `@A2uiGenCatalog(components: [RowComponent.spec])` entry names this class.
  static const ComponentSpec spec = $RowComponent.spec;

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    RowProps props,
    ChildWidgetBuilder buildChild,
  ) {
    final children =
        props.children ?? const <ComponentNode<ComponentImplementation>>[];
    if (children.length > 2) {
      // The catalog's rule: a Row holds no more than two children, so an
      // agent that sends more gets a visible complaint instead of a
      // squeezed layout.
      return Text(
        'Row allows at most 2 children, but ${children.length} were given.',
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final child in children)
          Flexible(
            child: KeyedSubtree(
              key: NodeKey(child.instanceId),
              child: buildChild(child),
            ),
          ),
      ],
    );
  }
}
