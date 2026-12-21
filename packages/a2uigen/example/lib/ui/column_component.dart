import 'package:a2uigen_annotation/a2uigen_annotation.dart';
import 'package:json_schema_builder/json_schema_builder.dart';
import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:material_ui/material_ui.dart';

part 'column_component.a2ui.g.dart';

/// The `Column` component's implementation: the generated
/// [columnComponentApi]'s contract paired with the widget that draws it.
///
/// The annotation marks the class for `a2uigen`, which reads the static
/// [ColumnComponent.build] method and emits the `$ColumnComponent` base this
/// class extends.
///
/// The `Column` declares a child-list property, so `build` takes the
/// `ChildWidgetBuilder` parameter. Each child is wrapped in a [KeyedSubtree]
/// keyed by its [ComponentNode.instanceId], the SDK's rule for wrapping a child.
@A2uiGenComponent('Column')
class ColumnComponent extends $ColumnComponent {
  ColumnComponent();

  /// The catalog entry carrier this class takes from `$ColumnComponent`
  /// (`static const ComponentSpec spec`), re-declared so the
  /// `@A2uiGenCatalog(components: [ColumnComponent.spec])` entry names this class.
  static const ComponentSpec spec = $ColumnComponent.spec;

  static Widget build({
    /// The child components, stacked top to bottom
    @A2uiGenProp.children()
    List<ComponentNode<ComponentImplementation>>? children,
    required ChildWidgetBuilder buildChild,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final child
            in children ?? const <ComponentNode<ComponentImplementation>>[])
          KeyedSubtree(
            key: NodeKey(child.instanceId),
            child: buildChild(child),
          ),
      ],
    );
  }
}
