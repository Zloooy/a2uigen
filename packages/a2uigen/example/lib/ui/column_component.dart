import 'package:a2uigen_annotation/a2uigen_annotation.dart';
import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:json_schema_builder/json_schema_builder.dart';
import 'package:material_ui/material_ui.dart';

part 'column_component.a2ui.g.dart';

/// The `Column` component's props: the single source of truth for its contract.
///
/// `children` carries `@A2uiGenChildList()` and classifies as a `ChildList`
/// property. This is what makes the `Column` the one component in the catalog
/// that can hold others: without a container, a second top-level component is an
/// orphan the graph validator rejects.
@A2uiGenProps()
abstract class ColumnProps({
  @A2uiGenChildList()
  @A2uiGenProp(description: 'The child components, stacked top to bottom')
  @override
  final List<ComponentNode<ComponentImplementation>>? children,
}) with _$ColumnProps;

/// The `Column` component's implementation: the generated
/// [columnComponentApi]'s contract paired with the widget that draws it.
///
/// The annotation marks the class for `a2uigen`, which reads the static
/// [ColumnComponent.build] method and emits the `$ColumnComponent` base this
/// class extends.
///
/// The `Column` declares a child-list property, so `build` takes the fourth
/// `ChildWidgetBuilder` parameter. Each child is wrapped in a [KeyedSubtree]
/// keyed by its [ComponentNode.instanceId], the SDK's rule for wrapping a child.
@A2uiGenComponent('Column')
class ColumnComponent extends $ColumnComponent {
  ColumnComponent();

  /// The catalog entry carrier this class inherits from `$ColumnComponent`
  /// (`static const ComponentSpec spec`), re-declared so the
  /// `@A2uiGenCatalog(components: [ColumnComponent.spec])` entry names this class.
  static const ComponentSpec spec = $ColumnComponent.spec;

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    ColumnProps props,
    ChildWidgetBuilder buildChild,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final child
            in props.children ??
                const <ComponentNode<ComponentImplementation>>[])
          KeyedSubtree(
            key: NodeKey(child.instanceId),
            child: buildChild(child),
          ),
      ],
    );
  }
}
