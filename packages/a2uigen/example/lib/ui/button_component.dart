import 'package:a2uigen_annotation/a2uigen_annotation.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:json_schema_builder/json_schema_builder.dart';
import 'package:material_ui/material_ui.dart';
import 'package:a2ui_core/a2ui_core.dart';

import '../alert_function.dart';

part 'button_component.a2ui.g.dart';

/// The `Button` component's props: the single source of truth for its contract.
///
/// The generator reads this class's primary-constructor parameters and emits the
/// JSON schema, `buttonComponentApi`, `buttonPropsFrom`, and the
/// `$ButtonComponent` base into `button_component.a2ui.g.dart`.
///
/// `label` classifies as a `DynamicString` property; `onPress` carries
/// `@A2uiGenAction()` over the SDK's [NodeAction] closure and classifies as an
/// `Action` property.
@A2uiGenProps()
abstract class ButtonProps({
  @A2uiGenProp(description: 'The text shown on the button')
  @override
  required final String label,
  @A2uiGenAction()
  @A2uiGenProp(description: 'The action to run when the button is pressed')
  @override
  final NodeAction? onPress,
  @A2uiGenProp(
    description: 'An optional whitelisted command call',
    calls: <FunctionSpec>[AlertFunction.spec],
    contract: CallContract.callOnly,
  )
  @override
  final Object? command,
}) with _$ButtonProps;

/// The `Button` component's implementation: the generated
/// [buttonComponentApi]'s contract paired with the widget that draws it.
///
/// This file is the only place that knows a `Button` is drawn as a Material
/// [OutlinedButton]. The annotation marks the class for `a2uigen`, which
/// reads the static [ButtonComponent.build] method and emits the
/// [buttonPropsFrom] decoder and the `$ButtonComponent` base this class extends.
///
/// `build` here is the A2UI business-logic method, not a widget `build`. Props
/// arrive only as the typed [props] record. A `Button` has no child property and
/// declares an empty `allowedChildren`, so this method takes no
/// `ChildWidgetBuilder`.
// The generator resolves this annotation by class name and reads the static
// `build` method; empty `allowedChildren` marks the Button a leaf, so the
// generated base drops the fourth `builder` argument.
@A2uiGenComponent('Button', allowedChildren: [])
class ButtonComponent extends $ButtonComponent {
  ButtonComponent();

  /// The catalog entry carrier this class inherits from `$ButtonComponent`
  /// (`static const ComponentSpec spec`), re-declared so the
  /// `@A2uiGenCatalog(components: [ButtonComponent.spec])` entry names this class.
  static const ComponentSpec spec = $ButtonComponent.spec;

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    ButtonProps props,
  ) {
    // Invoking the NodeAction runs the action's payload — for a `functionCall`
    // to `alert`, the catalog's alert body with a user activation. A button with
    // no `onPress` is drawn disabled.
    final NodeAction? onPress = props.onPress;
    return OutlinedButton(
      onPressed: onPress == null ? null : () => onPress(),
      child: Text(props.label),
    );
  }
}
