import 'package:a2uigen_annotation/a2uigen_annotation.dart';
import 'package:json_schema_builder/json_schema_builder.dart';
import 'package:a2ui_core/a2ui_core.dart';
import 'package:material_ui/material_ui.dart';

part 'alert_function.a2ui.g.dart';

/// The app's alert dialogs: the `Navigator` the [AlertFunction.call] body shows
/// them on. A function body gets no [BuildContext], so the app installs this
/// callback; unset, [AlertFunction.call] is a no-op.
AlertDialogHandler? alertDialogHandler;

/// Shows an alert dialog carrying [text]; the signature
/// [AlertFunction.call] calls through [alertDialogHandler] with.
typedef AlertDialogHandler = void Function(String text);

/// The `alert` function's implementation: shows `text` in a modal
/// Material [AlertDialog].
///
/// The annotation marks this class for `a2uigen`, which emits the `$AlertFunction`
/// base it extends. `requiresUserActivation` means it runs only from a
/// user-triggered action, so a streamed surface cannot pop a modal on its own.
/// The body returns nothing; failures to reach a `Navigator` are silent — see
/// [alertDialogHandler].
@A2uiGenFunction(
  'alert',
  returnType: A2uiFunctionReturn.void_(),
  description:
      'Shows the given text in a modal alert dialog. Requires a user '
      'activation, so call it from a component action such as a Button\'s '
      'onPress. This function has no return value.',
  requiresUserActivation: true,
)
class AlertFunction extends $AlertFunction {
  AlertFunction();

  /// The catalog entry carrier this class takes from `$AlertFunction`
  /// (`static const FunctionSpec spec`), re-declared so the
  /// `@A2uiGenCatalog(functions: [AlertFunction.spec])` entry names this class.
  static const FunctionSpec spec = $AlertFunction.spec;

  static void call({
    /// The text to show in the alert
    required String text,
  }) {
    alertDialogHandler?.call(text);
  }
}
