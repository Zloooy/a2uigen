import 'package:a2uigen_annotation/a2uigen_annotation.dart';
import 'package:json_schema_builder/json_schema_builder.dart';
import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:material_ui/material_ui.dart';

part 'checkbox_component.a2ui.g.dart';

/// The `CheckBox` component's implementation: the generated
/// [checkBoxComponentApi]'s contract paired with the widget that draws it.
///
/// A `CheckBox` has no child property and omits `allowedChildren`, which makes
/// it a leaf, so [CheckBoxComponent.build] takes no `ChildWidgetBuilder`.
@A2uiGenComponent('CheckBox')
class CheckBoxComponent extends $CheckBoxComponent {
  CheckBoxComponent();

  /// The catalog entry carrier this class takes from `$CheckBoxComponent`
  /// (`static const ComponentSpec spec`), re-declared so the
  /// `@A2uiGenCatalog(components: [CheckBoxComponent.spec])` entry names this
  /// class.
  static const ComponentSpec spec = $CheckBoxComponent.spec;

  static Widget build({
    /// The text shown beside the box
    required String label,

    /// The data path the box reads and writes
    required A2uiWritable<bool?> value,
  }) {
    // The checked state rides the resolved `value` entry: the SDK's NodeView
    // rebuilds this widget whenever the entry changes, so the box follows the
    // data model. The setter writes through the binding the payload bound.
    final bool checked = value.value ?? false;
    final VoidCallback? toggle = value.canWrite
        ? () => value.write(!checked)
        : null;
    return MergeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Checkbox(
            value: checked,
            onChanged: toggle == null ? null : (_) => toggle(),
          ),
          if (label.isNotEmpty)
            Flexible(
              child: GestureDetector(onTap: toggle, child: Text(label)),
            ),
        ],
      ),
    );
  }
}
