import 'package:a2uigen_annotation/a2uigen_annotation.dart';
import 'package:json_schema_builder/json_schema_builder.dart';
import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:material_ui/material_ui.dart';

part 'row_component.a2ui.g.dart';

/// The `Row` component's implementation: the generated
/// [rowComponentApi]'s contract paired with the widget that draws it.
///
/// The annotation marks the class for `a2uigen`, which reads the static
/// [RowComponent.build] method and emits the `$RowComponent` base this class
/// extends. The `Row` declares a child-list property, so `build` takes the
/// `ChildWidgetBuilder` parameter.
@A2uiGenComponent('Row')
class RowComponent extends $RowComponent {
  RowComponent();

  /// The catalog entry carrier this class takes from `$RowComponent`
  /// (`static const ComponentSpec spec`), re-declared so the
  /// `@A2uiGenCatalog(components: [RowComponent.spec])` entry names this class.
  static const ComponentSpec spec = $RowComponent.spec;

  static Widget build({
    /// The child components, laid out side by side
    @A2uiGenProp.children()
    List<ComponentNode<ComponentImplementation>>? children,
    required ChildWidgetBuilder buildChild,
    required BuildContext context,
  }) {
    final items = children ?? const <ComponentNode<ComponentImplementation>>[];
    if (items.length > 2) {
      // The catalog's rule: a Row holds no more than two children, so an
      // agent that sends more gets a visible complaint instead of a
      // squeezed layout.
      return Text(
        'Row allows at most 2 children, but ${items.length} were given.',
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final child in items)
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
