import 'package:a2uigen_annotation/a2uigen_annotation.dart';
import 'package:a2ui_core/a2ui_core.dart';
import 'package:json_schema_builder/json_schema_builder.dart';

part 'set_data_function.a2ui.g.dart';

/// The `setData` function's arguments: the single source of truth for its
/// contract, emitted as the `FunctionApi`'s `argumentSchema`.
///
/// `value` is declared `Object?`, the untyped (`any`) shape: the function
/// writes whatever JSON value the agent sends — a string, number, boolean,
/// list, or object — to the data model.
@A2uiGenProps()
abstract class SetDataArgs({
  @A2uiGenProp(description: 'The data path to write, e.g. "/form/name"')
  @override
  required final String path,
  @A2uiGenProp(description: 'The value to store at the path')
  @override
  required final Object? value,
}) with _$SetDataArgs;

/// The `setData` function's implementation: writes [SetDataArgs.value] to
/// [SetDataArgs.path] in the surface's data model.
///
/// This is the reactive primitive: every component whose prop is bound to
/// the written path re-renders with the new value, because the data model
/// notifies its watchers. The body takes no [BuildContext] — the write goes
/// through the [DataContext]'s data model directly.
@A2uiGenFunction(
  'setData',
  returnType: A2uiReturnType.void_,
  description:
      'Writes a value to a path in the surface data model. Every component '
      'bound to that path updates. Use it from a component action such as a '
      'Button\'s onPress to change what the surface shows. This function has '
      'no return value.',
)
class SetDataFunction extends $SetDataFunction {
  SetDataFunction();

  /// The catalog entry carrier this class inherits from `$SetDataFunction`
  /// (`static const FunctionSpec spec`), re-declared so the
  /// `@A2uiGenCatalog(functions: [SetDataFunction.spec])` entry names this class.
  static const FunctionSpec spec = $SetDataFunction.spec;

  static void call(SetDataArgs args, DataContext context) {
    context.dataModel.set(args.path, args.value);
  }
}
