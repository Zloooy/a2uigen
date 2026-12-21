import 'package:a2uigen_annotation/a2uigen_annotation.dart';
import 'package:json_schema_builder/json_schema_builder.dart';
import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../alert_function.dart';

part 'button_component.a2ui.g.dart';

/// The `Button` component's implementation: the generated
/// [buttonComponentApi]'s contract paired with the widget that draws it.
///
/// This file is the only place that knows a `Button` is drawn as a Material
/// [OutlinedButton]. The annotation marks the class for `a2uigen`, which
/// reads the static [ButtonComponent.build] method and emits the
/// `$ButtonComponent` base this class extends.
///
/// `build` here is the A2UI business-logic method, not a widget `build`. Props
/// arrive only as the typed named parameters. A `Button` has no child property
/// and omits `allowedChildren`, which makes it a leaf, so this method takes no
/// `ChildWidgetBuilder`.
// The generator resolves this annotation by class name and reads the static
// `build` method.
@A2uiGenComponent('Button')
class ButtonComponent extends $ButtonComponent {
  ButtonComponent();

  /// The catalog entry carrier this class takes from `$ButtonComponent`
  /// (`static const ComponentSpec spec`), re-declared so the
  /// `@A2uiGenCatalog(components: [ButtonComponent.spec])` entry names this class.
  static const ComponentSpec spec = $ButtonComponent.spec;

  static Widget build({
    /// The text shown on the button
    required String label,

    /// The action to run when the button is pressed
    @A2uiGenProp.action() NodeAction? onPress,

    /// An optional whitelisted command call
    @A2uiGenProp.call(
      contract: CallContract.callOnly,
      variants: [A2uiSchema.functionCall(AlertFunction.spec)],
    )
    Object? command,
  }) {
    // Invoking the NodeAction runs the action's payload — for a `functionCall`
    // to `alert`, the catalog's alert body with a user activation. A button with
    // no `onPress` is drawn disabled.
    return OutlinedButton(
      onPressed: onPress == null ? null : () => onPress(),
      child: Text(label),
    );
  }
}
