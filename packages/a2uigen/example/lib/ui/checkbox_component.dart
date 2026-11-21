import 'package:a2uigen_annotation/a2uigen_annotation.dart';
import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:json_schema_builder/json_schema_builder.dart';
import 'package:material_ui/material_ui.dart';

part 'checkbox_component.a2ui.g.dart';

/// The `CheckBox` component's props: the single source of truth for its
/// contract.
///
/// `label` is the static text beside the box. `value` carries
/// `@A2uiGenWritable()` and classifies as a two-way property: the generated
/// mixin gives it a getter that reads the bound checked state (unwrapping the
/// resolved binding) and a setter that writes a new value back through the
/// data path the SDK resolved for `value`. [canWriteValue] tells the builder
/// whether a data path is bound at all — a literal `value` renders the box
/// disabled.
@A2uiGenProps()
abstract class CheckBoxProps({
  @A2uiGenProp(description: 'The text shown beside the box')
  @override
  required final String label,
  @A2uiGenWritable()
  @A2uiGenProp(description: 'The data path the box reads and writes')
  bool? value,
}) with _$CheckBoxProps;

/// The `CheckBox` component's implementation: the generated
/// [checkBoxComponentApi]'s contract paired with the widget that draws it.
///
/// A `CheckBox` has no child property and declares an empty
/// `allowedChildren`, so [CheckBoxComponent.build] takes no
/// `ChildWidgetBuilder`.
@A2uiGenComponent('CheckBox', allowedChildren: [])
class CheckBoxComponent extends $CheckBoxComponent {
  CheckBoxComponent();

  /// The catalog entry carrier this class inherits from `$CheckBoxComponent`
  /// (`static const ComponentSpec spec`), re-declared so the
  /// `@A2uiGenCatalog(components: [CheckBoxComponent.spec])` entry names this
  /// class.
  static const ComponentSpec spec = $CheckBoxComponent.spec;

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    CheckBoxProps props,
  ) {
    // The checked state rides the resolved `value` entry: the SDK's NodeView
    // rebuilds this widget whenever the entry changes, so the box follows the
    // data model. The setter writes through the binding the payload bound.
    final bool checked = props.value ?? false;
    final VoidCallback? toggle = props.canWriteValue
        ? () => props.value = !checked
        : null;
    return MergeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Checkbox(
            value: checked,
            onChanged: toggle == null ? null : (_) => toggle(),
          ),
          if (props.label.isNotEmpty)
            Flexible(
              child: GestureDetector(onTap: toggle, child: Text(props.label)),
            ),
        ],
      ),
    );
  }
}
