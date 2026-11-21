/// The pinned `a2ui_core` contract: the bare SDK type names the generator
/// recognizes, plus the package URI each must come from. Data only — the
/// readers own the matching rules.
library;

/// The bare SDK type names the generator recognizes, mapped to the package URI
/// each one must be declared under.
const Map<String, String> kSdkTypes = <String, String>{
  'DataContext': 'package:a2ui_core/a2ui_core.dart',
  'A2uiGenNodeRef': 'package:a2ui_core/a2ui_core.dart',
  'A2uiGenActionRef': 'package:a2ui_core/a2ui_core.dart',
  'ComponentApi': 'package:a2ui_core/a2ui_core.dart',
  'FunctionImplementation': 'package:a2ui_core/a2ui_core.dart',
  'ValidationResult': 'package:a2ui_core/a2ui_core.dart',
};

/// The barrel URI every [kSdkTypes] value points at.
const String sdkBarrelUri = 'package:a2ui_core/a2ui_core.dart';

/// The `package:` prefix of the SDK package, trusted by the classifier for
/// types re-exported through the [sdkBarrelUri] barrel.
const String sdkPackageUriPrefix = 'package:a2ui_core/';

/// Names recognized for child ref fields
/// ([PropFieldKind.child]/[PropFieldKind.childList]).
const Set<String> childRefNames = <String>{'ComponentNode', 'A2uiGenNodeRef'};

/// Names recognized for action ref fields ([PropFieldKind.action]).
const Set<String> actionRefNames = <String>{'NodeAction', 'A2uiGenActionRef'};

/// Names recognized for the `@A2uiGenFunction` body's second positional
/// parameter: the `a2ui_core` context type, matched by declared name.
const Set<String> dataContextNames = <String>{'DataContext'};

/// The bare name of the SDK's validation-result type, matched by declared name
/// when inferring and checking a function's return type.
const String validationResultName = 'ValidationResult';

/// The bare name of the SDK's component API base the schema evaluator matches.
const String componentApiName = 'ComponentApi';
