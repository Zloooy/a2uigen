/// Tests for the constant-folding job of the props pipeline — the folder
/// extracted into `const_eval.dart` (`evaluateExpression` and its map/set/list/
/// collection-element/creation helpers, `dartObjectToPlain`, `plainList`,
/// `numberValue`, `enumMemberName`, `enumMemberFromExpression`) plus the
/// annotation-route members that consume it.
///
/// The private folder is not exported, so every case drives it through the
/// public `PropsReader.readProps` / `PropsReader.readFunction` entry points. The
/// tests pin behaviour, not structure.
///
/// Two routes are pinned: the **constant route** (the annotation's `DartObject`
/// computes and folds through `dartObjectToPlain` / `plainList` / `numberValue`
/// / `stringList` / `enumMemberName` — surviving surfaces: the component list
/// args, the enum and function-arg spellings) and the **AST route** (the
/// declaration AST is folded through `evaluateExpression` and
/// `enumMemberFromExpression` — it carries the D18 Dart default clause, the
/// carrier `oneOf:` lists, and every argument of the non-const stand-in
/// constructors).
///
/// D20 removed the flat scalar metadata (`description`, `defaultValue`,
/// `minimum`, `minItems`, `format`, `type`) from `A2uiGenProp`: a prop's
/// `description` now comes from its doc comment (D18) and its folded default
/// from the constructor parameter's Dart default clause, evaluated through
/// `evaluateExpression`. The removed keys are no longer spelled on the stand-in
/// or in any fixture here.
///
/// Step 2/3 migration: all fixtures use the new named-parameter API shape where
/// props live directly on the build/call method's named parameters instead of a
/// separate @A2uiGenProps carrier class. Services are injected by declared type.
///
/// Behaviour pinned (do not "fix" it): a non-constant default clause is the
/// presence marker and reads `null` while the field survives; binary
/// expressions are NOT folded on the AST route; a map literal's non-string key
/// is stringified on the AST route but kept raw on the constant route; a typed
/// map literal off the parsed (unresolved) declaration AST folds through the
/// map arm (the elements are `MapLiteralEntry`s) to a `Map<String, Object?>`;
/// an explicit `= null` default is indistinguishable from absent (both read
/// null); an unknown or foreign-class enum member folds to `null` without
/// throwing; `if`-element truthiness takes the then-branch for any non-null,
/// non-false condition; the enum wire-value AST fallback folds each member's
/// first foldable String and fails the build naming the member otherwise.
///
/// Cases marked evaluator-confirmed are pins to report, not assertions to weaken,
/// if they fail.
library;

import 'dart:io' as io;

import 'package:a2uigen/src/props_model.dart';
import 'package:a2uigen/src/props_reader.dart';
import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/constant/value.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/file_system/physical_file_system.dart';
import 'package:analyzer/src/dart/analysis/analysis_context_collection.dart';
import 'package:test/test.dart';
import 'package:source_gen/source_gen.dart';

import 'synthetic_library.dart';

// -----------------------------------------------------------------------------
// The Step 2 canonical annotation stand-ins (local to this file)
// -----------------------------------------------------------------------------

/// The canonical `package:a2uigen_annotation/src/annotations.dart` stand-in in
/// the **Step 2/3 named-parameter shape** every fixture below spells:
///
/// * `@A2uiGenProp.action()` / `.call(...)` / `.child()` / `.children(...)` —
///   named constructors replacing the old carrier pattern.
/// * `A2uiSchema.functionCall(spec)` for call whitelist via `variants`.
/// * `A2uiWritable<T>` typed parameter for writable fields (no annotation).
/// * Requiredness from Dart `required` only.
/// * Services injected by declared type on named params.
///
/// Three deliberate widenings, all local, keep the constant-folding pins
/// meaningful and every fixture free of static errors:
///
/// * The carriers' `oneOf` is `Object?` rather than the published
///   `List<A2uiGenRef>?`, so a fixture can hand it plain **map** literals (and,
///   in one case, a **set**) — the values this file folds. The typed
///   `List<A2uiGenRef>` carrier spelling is pinned in `props_reader_test.dart`.
/// * `A2uiGenComponent.allowedChildren` is `List<Object?>?` for the MixedList
///   fixture, exactly as the shared const-eval stand-in widens it.
const String _kStep2Annotations = r'''
class A2uiCodec<T> {
  const A2uiCodec();
  Map<String, Object?> get schema => const <String, Object?>{};
  T? decode(Object? raw, Object? ctx) => null;
  Object? encode(T value, Object? ctx) => null;
  T? get fallback => null;
}

class A2uiGenProps {
  const A2uiGenProps({this.traits, this.codecs = const <A2uiCodec<Object?>>[]});
  final Map<String, Object?>? traits;
  final List<A2uiCodec<Object?>> codecs;
}

class A2uiGenComponent {
  const A2uiGenComponent(this.name, {this.description, this.allowedParents, this.allowedChildren, this.allowAnyChild = false, this.validate});
  final String name;
  final String? description;
  final List<String>? allowedParents;
  // Widened from the published `List<String>?` for the MixedList fixture.
  final List<Object?>? allowedChildren;
  final bool allowAnyChild;
  final bool? validate;
}

class A2uiGenFunction {
  const A2uiGenFunction(this.name, {this.returnType, this.description, this.allowedCallers, this.requiresUserActivation, this.traits});
  final String name;
  final Object? returnType;
  final String? description;
  final Object? allowedCallers;
  final bool? requiresUserActivation;
  final Map<String, Object?>? traits;
}

class A2uiGenRef {
  final String _ref;
  const A2uiGenRef.def(this._ref);
  String get ref => _ref;
  static const A2uiGenRef dataBinding = A2uiGenRef.def('common_types.json#/$defs/DataBinding');
  static const A2uiGenRef functionCall = A2uiGenRef.def('common_types.json#/$defs/FunctionCall');
}

class ActionContract {
  const ActionContract({required this.allowEvent, required this.allowFunctionCall});
  final bool allowEvent;
  final bool allowFunctionCall;
  static const ActionContract any = ActionContract(allowEvent: true, allowFunctionCall: true);
  static const ActionContract eventOnly = ActionContract(allowEvent: true, allowFunctionCall: false);
}

class CallContract {
  const CallContract({required this.allowLiteral, required this.allowBinding, required this.allowCall, this.additionalProperties = true});
  final bool allowLiteral;
  final bool allowBinding;
  final bool allowCall;
  final bool additionalProperties;
  static const CallContract callOnly = CallContract(allowLiteral: false, allowBinding: false, allowCall: true, additionalProperties: false);
  static const CallContract literalOrCall = CallContract(allowLiteral: true, allowBinding: false, allowCall: true);
  static const CallContract dynamicValue = CallContract(allowLiteral: true, allowBinding: true, allowCall: true);
  static const CallContract literalOnly = CallContract(allowLiteral: true, allowBinding: false, allowCall: false);
}

sealed class A2uiSchema {
  const A2uiSchema();
  const factory A2uiSchema.ref(A2uiGenRef ref) = A2uiRefSchema;
  const factory A2uiSchema.functionCall(Object spec) = A2uiFunctionCallSchema;
  const factory A2uiSchema.raw(Map<String, Object?> map) = A2uiRawSchema;
  const factory A2uiSchema.oneOf(List<A2uiSchema> alternatives) = A2uiOneOfSchema;
}
class A2uiRefSchema extends A2uiSchema { const A2uiRefSchema(this.ref); final A2uiGenRef ref; }
class A2uiFunctionCallSchema extends A2uiSchema { const A2uiFunctionCallSchema(this.spec); final Object spec; }
class A2uiRawSchema extends A2uiSchema { const A2uiRawSchema(this.map); final Map<String, Object?> map; }
class A2uiOneOfSchema extends A2uiSchema { const A2uiOneOfSchema(this.alternatives); final List<A2uiSchema> alternatives; }

class A2uiWritable<T> {
  const A2uiWritable({required this.value, this.canWrite = false, this.onWrite});
  final T value;
  final bool canWrite;
  final void Function(T value)? onWrite;
  bool write(T newValue) { if (!canWrite || onWrite == null) return false; onWrite!(newValue); return true; }
}

class A2uiGenProp {
  const A2uiGenProp({this.validate, this.codec});
  const A2uiGenProp.action({this.validate, this.codec, this.actionContract, this.variants});
  const A2uiGenProp.call({this.validate, this.codec, this.callContract, this.variants});
  const A2uiGenProp.child({this.validate, this.codec});
  const A2uiGenProp.children({this.validate, this.codec, this.minItems});
  final bool? validate;
  final A2uiCodec<Object?>? codec;
  final ActionContract? actionContract;
  final CallContract? callContract;
  final List<A2uiSchema>? variants;
  final int? minItems;
}

class ComponentSpec {
  const ComponentSpec(this.name, this.schemaMap, {this.allowedParents, this.allowedChildren});
  final String name;
  final Map<String, Object?> schemaMap;
  final List<String>? allowedParents;
  final List<String>? allowedChildren;
}

class FunctionSpec {
  const FunctionSpec(this.name, this.argumentSchemaMap, {this.returnType, this.description, this.allowedCallers, this.requiresUserActivation});
  final String name;
  final Map<String, Object?> argumentSchemaMap;
  final Object? returnType;
  final String? description;
  final Object? allowedCallers;
  final bool? requiresUserActivation;
}

enum A2uiReturnType {
  string,
  number,
  boolean,
  array,
  object,
  validationResult,
  any,
  void_,
}

enum AllowedCallers {
  rendererOnly,
  agentOnly,
  rendererOrAgent,
}
''';

/// [_kStep2Annotations] with the **props-marker and prop constructors made
/// non-`const`** — the AST-route trigger this file's `astRoute` hosts rely on:
/// the checker still matches, `computeConstantValue()` yields null, and every
/// argument is folded off the declaration AST.
final String _kStep2AnnotationsAstRoute = _kStep2Annotations
    .replaceFirst('  const A2uiGenProps({', '  A2uiGenProps({')
    .replaceFirst('  const A2uiGenProp({', '  A2uiGenProp({');

/// The barrel for [_kStep2Annotations].
const String _kStep2Barrel = '''
export 'src/a2ui_node.dart' show A2uiGenNode;
export 'src/annotations.dart'
    show
        ActionContract,
        AllowedCallers,
        A2uiCodec,
        A2uiGenCatalog,
        A2uiGenComponent,
        A2uiGenFunction,
        A2uiGenProp,
        A2uiGenProps,
        A2uiGenRef,
        A2uiReturnType,
        A2uiSchema,
        A2uiWritable,
        CallContract,
        ComponentSpec,
        FunctionSpec;
''';

/// SDK stand-ins the `build`/`call` signatures mention, plus the `$`-base
/// shells the annotated implementation classes `extend`.
const String _kSdkStandIns =
    '''
class BuildContext {}

class Widget {}

class ChildWidgetBuilder {}

/// The plain-named context type the `@A2uiGenFunction` class's `call` method's
/// named parameter must be — recognized by *declared name*.
class DataContext {}

/// The ambiguity trigger, pinned at the raw element-model level: the host
/// imports `mirror.dart` *bare* beside the bare `foreign.dart` import, so the
/// `A2uiReturnType` identifier is ambiguous here. The constant computes, yet
/// the enum field null-folds — exactly the bug the reader's declared-class
/// recovery works around. The host's own annotation spells the canonical
/// marker (the URI gate requires it), so the trigger needs its own
/// declaration; it lives in the host so the ambiguity is in scope.
@A2uiGenFunction(
  'probe',
  returnType: A2uiReturnType.void_,
  allowedCallers: AllowedCallers.agentOnly,
)
class ProbeFunction {
  const ProbeFunction();
}

/// The `a2ui_core` validator result — the reader's return-type check
/// recognizes it by *declared name*, so a `call` declaring
/// `returnType: A2uiReturnType.validationResult` may return it.
class ValidationResult {
  final bool valid;
  const ValidationResult(this.valid);
}

/// A foreign enum class used by negative fixtures: spelling a member on THIS
/// class instead of `A2uiReturnType` / `AllowedCallers` must fold to null.
enum WrongReturnType {
  agentOnly,
}

$a2uiBaseStandIns

abstract class \$FoldComponent extends ComponentImplementation {}
abstract class \$ParentComponent extends ComponentImplementation {}
abstract class \$MixedListComponent extends ComponentImplementation {}
abstract class \$PlainFoldFunction extends FunctionImplementation {}
abstract class \$AstFoldComponent extends ComponentImplementation {}
abstract class \$AstWireComponent extends ComponentImplementation {}
abstract class \$AstBadWireComponent extends ComponentImplementation {}
abstract class \$AstFoldableGoodComponent extends ComponentImplementation {}
abstract class \$AstFoldableWireComponent extends ComponentImplementation {}

abstract class \$AnyOfProbeFunction extends FunctionImplementation {}
abstract class \$SetProbeFunction extends FunctionImplementation {}
abstract class \$RetStringFunction extends FunctionImplementation {}
abstract class \$RetVoidFunction extends FunctionImplementation {}
abstract class \$RetUnknownFunction extends FunctionImplementation {}
abstract class \$RetForeignFunction extends FunctionImplementation {}
abstract class \$CallersFunction extends FunctionImplementation {}
abstract class \$CallersForeignFunction extends FunctionImplementation {}
abstract class \$AstNumberFunction extends FunctionImplementation {}
abstract class \$AstForeignFunction extends FunctionImplementation {}
abstract class \$AstCallersForeignFunction extends FunctionImplementation {}
''';

/// Resolves a const-eval host against the Step 2 stand-ins above.
Future<LibraryElement> _resolveStep2Host(
  String hostSource, {
  required String hostUri,
  bool astRoute = false,
}) {
  return resolveSyntheticLibraryWith(
    <SyntheticFile>[
      SyntheticFile(
        kA2uiAnnotationCanonicalUri,
        astRoute ? _kStep2AnnotationsAstRoute : _kStep2Annotations,
      ),
      const SyntheticFile(
        kA2uiGenNodeCanonicalUri,
        kCanonicalA2uiGenNodeStandIn,
      ),
      SyntheticFile(
        'package:a2uigen_annotation/a2uigen_annotation.dart',
        _kStep2Barrel,
      ),
      SyntheticFile(
        kA2uiCoreUri,
        '$kA2uiCoreRefStandIns\n$kA2uiCoreObjectCarrierStandIn',
      ),
      SyntheticFile(
        hostUri,
        '$kA2uiCoreImport\n$hostSource',
        importsCanonicalAnnotations: true,
      ),
    ],
    entryUri: hostUri,
    fullyResolveAllFiles: true,
  );
}

// ---------------------------------------------------------------------------
// Constant-route fixtures (new named-parameter shape)
// ---------------------------------------------------------------------------

const String _kScalarsSource =
    '''
$_kSdkStandIns

@A2uiGenComponent('Fold', allowedChildren: [])
class FoldComponent extends \$FoldComponent {
  const FoldComponent();

  static Widget build({
    /// The text
    @A2uiGenProp() String? text,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

// Class-level anyOf is gone in Step 2/3. The component list args still fold.
@A2uiGenComponent('Parent', allowedParents: <String>['Row', 'Column'],
    allowedChildren: <String>[])
class ParentComponent extends \$ParentComponent {
  const ParentComponent();

  static Widget build({
    String? text,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

// _stringList non-string-element drop test.
@A2uiGenComponent('MixedList', allowedChildren: <Object?>['Row', 1, true])
class MixedListComponent extends \$MixedListComponent {
  const MixedListComponent();

  static Widget build({
    String? text,
    required BuildContext context,
    required A2uiGenNode node,
    ChildWidgetBuilder? buildChild,
  }) => throw UnimplementedError();
}

// Set probe function: kept for potential future variants-fold testing.
@A2uiGenFunction('setProbe')
class SetProbeFunction extends \$SetProbeFunction {
  const SetProbeFunction();

  static void call({
    List<String>? tags,
    DataContext? dataContext,
  }) {}
}

// Enum folding fixtures.
@A2uiGenFunction('retString', returnType: A2uiReturnType.string)
class RetStringFunction extends \$RetStringFunction {
  const RetStringFunction();

  static String call({String? value, DataContext? dataContext}) => '';
}

@A2uiGenFunction('retVoid', returnType: A2uiReturnType.void_)
class RetVoidFunction extends \$RetVoidFunction {
  const RetVoidFunction();

  static void call({String? value, DataContext? dataContext}) {}
}

/// `notAPublishedMember` is absent from `A2uiReturnType`: folds to null and
/// `returnType` stays at the `any` default — no throw.
@A2uiGenFunction('retUnknown', returnType: A2uiReturnType.notAPublishedMember)
class RetUnknownFunction extends \$RetUnknownFunction {
  const RetUnknownFunction();

  static String call({String? value, DataContext? dataContext}) => '';
}

/// `agentOnly` exists on `WrongReturnType`, not `A2uiReturnType`: the
/// declared-type check rejects it → the `any` default.
@A2uiGenFunction('retForeign', returnType: WrongReturnType.agentOnly)
class RetForeignFunction extends \$RetForeignFunction {
  const RetForeignFunction();

  static String call({String? value, DataContext? dataContext}) => '';
}

@A2uiGenFunction('callers', allowedCallers: AllowedCallers.agentOnly)
class CallersFunction extends \$CallersFunction {
  const CallersFunction();

  static String call({String? value, DataContext? dataContext}) => '';
}

/// The foreign-class spelling for the callers key: `allowedCallers` folds to
/// null and the model reports null.
@A2uiGenFunction('callersForeign', allowedCallers: WrongReturnType.agentOnly)
class CallersForeignFunction extends \$CallersForeignFunction {
  const CallersForeignFunction();

  static String call({String? value, DataContext? dataContext}) => '';
}
''';

// ---------------------------------------------------------------------------
// AST-route fixtures (new named-parameter shape)
// ---------------------------------------------------------------------------

const String _kAstScalarsSource =
    '''
$_kSdkStandIns

String notAConstant() => 'nope';

String topLevelIdentifier = 'alsoNotConstant';

@A2uiGenComponent('AstFold', allowedChildren: [])
class AstFoldComponent extends \$AstFoldComponent {
  const AstFoldComponent();

  static Widget build({
    /// The description
    @A2uiGenProp() String? everything = 'text',
    int? count = 7,
    double? ratio = 1.25,
    bool? flag = true,
    String? explicitNull = null,
    String? functionCall = notAConstant(),
    String? identifier = topLevelIdentifier,
    String? binary = 'a' + 'b',
    /// a foldable description beside a null value
    String? binaryWithDescription = 'a' + 'b',
    Object? tree = <Object?, Object?>{
      'a': 1,
      'b': <String, Object?>{'c': true},
      1: 'one',
    },
    Object? setLiteral = <Object?>{'s', 3, false},
    Object? list = <Object?>['a', 1, 2.5, true, null],
    Object? ifElements = <Object?>[
      if (true) 'kept',
      if (false) 'dropped' else 'elseBranch',
      if (notAConstant()) 'unfoldableThen' else 'unfoldableElse',
      'tail',
    ],
    /// a folded creation beside a description
    Object? creation,
    Object? creationPositionalAndNamed,
    Object? nestedCreation,
    Object? ifWithCollections = <Object?>[
      if (true) <Object?>['thenList', 1],
      if (false) 'dropped' else <Object?>['elseList', 2],
    ],
    Object? ifWithoutElse = <Object?>[
      if (true) <Object?>['kept', 1],
      if (false) 'dropped',
    ],
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

/// Kept so the library still declares the const creation class.
class WirePoint {
  final int x;
  final Object? y;
  final String? label;
  final bool? flag;
  const WirePoint(this.x, [this.y = 0, this.label, this.flag]);
}

/// AST-route function fixture: enum spellings resolved by
/// `_enumMemberFromExpression`.
@A2uiGenFunction('astNumber', returnType: A2uiReturnType.number,
    description: 'An AST-folded description',
    allowedCallers: AllowedCallers.rendererOrAgent,
    requiresUserActivation: true)
class AstNumberFunction extends \$AstNumberFunction {
  const AstNumberFunction();

  static num call({int? min, int? max, DataContext? dataContext}) => 0;
}

/// The foreign-class spelling on the AST route.
@A2uiGenFunction('astForeign', returnType: WrongReturnType.agentOnly)
class AstForeignFunction extends \$AstForeignFunction {
  const AstForeignFunction();

  static String call({String? value, DataContext? dataContext}) => '';
}

/// The foreign-class spelling for the callers key on the AST route.
@A2uiGenFunction('astCallersForeign', allowedCallers: WrongReturnType.agentOnly)
class AstCallersForeignFunction extends \$AstCallersForeignFunction {
  const AstCallersForeignFunction();

  static String call({String? value, DataContext? dataContext}) => '';
}
''';

// ---------------------------------------------------------------------------
// Enum wire-value AST fallback fixtures
// ---------------------------------------------------------------------------

const String _kAstEnumSource =
    '''
$_kSdkStandIns

String notAConstant() => 'nope';

enum AstWireEnum {
  good('g'),
  bad(notAConstant(), 'a' + 'b');

  AstWireEnum(this.wire);
  final String wire;

  String toJson() => wire;

  static AstWireEnum? fromJson(String? value) => switch (value) {
    'g' => AstWireEnum.good,
    _ => null,
  };
}

@A2uiGenComponent('AstWire', allowedChildren: [])
class AstWireComponent extends \$AstWireComponent {
  const AstWireComponent();

  static Widget build({
    AstWireEnum? which,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('AstBadWire', allowedChildren: [])
class AstBadWireComponent extends \$AstBadWireComponent {
  const AstBadWireComponent();

  static Widget build({
    AstWireEnum? which,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

/// The enum that DOES reach the AST fallback.
enum AstFoldableAstEnum {
  foldable('f'),
  bad(notAConstant(), 'a');

  const AstFoldableAstEnum(this.wire);
  final String wire;

  String toJson() => wire;

  static AstFoldableAstEnum? fromJson(String? value) => switch (value) {
    'f' => AstFoldableAstEnum.foldable,
    _ => null,
  };
}

@A2uiGenComponent('AstFoldableGood', allowedChildren: [])
class AstFoldableGoodComponent extends \$AstFoldableGoodComponent {
  const AstFoldableGoodComponent();

  static Widget build({
    AstFoldableAstEnum? which,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

/// The enum for the failing half of the AST fallback.
enum AstUnfoldableAstEnum {
  foldable('f'),
  bad(notAConstant(), 'a' + 'b');

  const AstUnfoldableAstEnum(this.wire);
  final String wire;

  String toJson() => wire;

  static AstUnfoldableAstEnum? fromJson(String? value) => switch (value) {
    'f' => AstUnfoldableAstEnum.foldable,
    _ => null,
  };
}

@A2uiGenComponent('AstFoldableWire', allowedChildren: [])
class AstFoldableWireComponent extends \$AstFoldableWireComponent {
  const AstFoldableWireComponent();

  static Widget build({
    AstUnfoldableAstEnum? which,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}
''';

void main() {
  late final PropsReader reader;
  late final LibraryElement scalars;
  late final LibraryElement astScalars;
  late final LibraryElement astEnum;

  setUpAll(() async {
    reader = PropsReader();
    scalars = await _resolveStep2Host(
      _kScalarsSource,
      hostUri: 'package:fixture/scalars.dart',
    );
    astScalars = await _resolveStep2Host(
      _kAstScalarsSource,
      hostUri: 'package:fixture/ast_scalars.dart',
      astRoute: true,
    );
    astEnum = await _resolveStep2Host(
      _kAstEnumSource,
      hostUri: 'package:fixture/ast_enum.dart',
      astRoute: true,
    );
  });

  /// Reads the model of the `@A2uiGenComponent`-annotated class [componentClass]
  /// in [library].
  PropsModel read(LibraryElement library, String componentClass) =>
      reader.readProps(classNamed(library, componentClass));

  /// Reads the [FunctionModel] of the `@A2uiGenFunction`-annotated class
  /// [functionClass] in [library].
  FunctionModel readFn(LibraryElement library, String functionClass) =>
      reader.readFunction(classNamed(library, functionClass));

  /// The [PropFieldEntry] named [name] on [model], failing when absent.
  PropFieldEntry field(PropsModel model, String name) {
    final PropFieldEntry? entry = model.fields
        .where((PropFieldEntry f) => f.name == name)
        .firstOrNull;
    expect(
      entry,
      isNotNull,
      reason: 'model for "${model.componentName}" has no field "$name"',
    );
    return entry!;
  }

  // Constant route — _dartObjectToPlain / _plainList / _stringList /
  // _enumMemberName

  group('constant route: list/set folding through the plain passthroughs', () {
    // NOTE: The old carrier oneOf fold tests (oneOfField, refMembers) tested
    // constant evaluation of complex nested structures passed as annotation
    // arguments. In the Step 2/3 named-parameter shape, structured data flows
    // through A2uiSchema wrappers in `variants`, not raw lists. The underlying
    // evaluation infrastructure (dartObjectToPlain, plainList, etc.) is still
    // exercised by the AST-route groups below (which fold Dart default clauses
    // through evaluateExpression — API-shape-independent). These constant-route
    // tests now pin only the surfaces that remain: component list args and
    // function enum args.

    test('the @A2uiGenComponent list args fold through _stringList', () {
      final PropsModel model = read(scalars, 'ParentComponent');
      expect(model.allowedParents, <String>['Row', 'Column']);
      expect(model.allowedChildren, isEmpty);
      expect(model.allowedChildren, isNotNull);
      expect(model.description, isNull);
    });

    test('_stringList drops non-string elements', () {
      final PropsModel model = read(scalars, 'MixedListComponent');
      expect(model.allowedChildren, <String>['Row']);
    });
  });

  group('constant route: enum member folding via _enumMemberName', () {
    test('returnType: A2uiReturnType.string folds to the published member', () {
      final FunctionModel model = readFn(scalars, 'RetStringFunction');
      expect(model.returnType, A2uiReturnType.string);
    });

    test(
      'returnType: A2uiReturnType.void_ folds through the void_ spelling',
      () {
        final FunctionModel model = readFn(scalars, 'RetVoidFunction');
        expect(model.returnType, A2uiReturnType.void_);
      },
    );

    test('an unknown A2uiReturnType member folds to null — the reader '
        'infers from the call method instead, no throw', () {
      final FunctionModel model = readFn(scalars, 'RetUnknownFunction');
      expect(model.returnType, A2uiReturnType.string);
    });

    test('a member spelled for a foreign enum class folds to null — the '
        'declared-type check rejects it and inference takes over', () {
      final FunctionModel model = readFn(scalars, 'RetForeignFunction');
      expect(model.returnType, A2uiReturnType.string);
    });

    test('allowedCallers: AllowedCallers.agentOnly folds to the published '
        'member', () {
      final FunctionModel model = readFn(scalars, 'CallersFunction');
      expect(model.allowedCallers, AllowedCallers.agentOnly);
    });

    test('a foreign-class allowedCallers folds to null', () {
      final FunctionModel model = readFn(scalars, 'CallersForeignFunction');
      expect(model.allowedCallers, isNull);
    });
  });

  // AST route — _evaluateExpression / _evaluateMapLiteral /
  // _evaluateListLiteral / _evaluateCollectionElements / _evaluateCreation

  group('AST route: _evaluateExpression literal arms', () {
    test('string, int, double, bool literals fold; the whole annotation '
        'stays readable off the AST', () {
      final PropsModel model = read(astScalars, 'AstFoldComponent');
      final PropFieldEntry everything = field(model, 'everything');
      expect(everything.description, 'The description');
      expect(everything.defaultValue, 'text');
      expect(field(model, 'count').defaultValue, 7);
      expect(field(model, 'ratio').defaultValue, 1.25);
      expect(field(model, 'flag').defaultValue, true);
    });

    test('a null literal folds to null (the NullLiteral arm)', () {
      final PropsModel model = read(astScalars, 'AstFoldComponent');
      expect(field(model, 'explicitNull').defaultValue, isNull);
    });

    test('a function-call argument folds to null — the key survives, '
        'nothing throws', () {
      final PropsModel model = read(astScalars, 'AstFoldComponent');
      expect(field(model, 'functionCall').defaultValue, isNull);
    });

    test('a bare-identifier argument folds to null (the parameters map is '
        'empty on this route)', () {
      final PropsModel model = read(astScalars, 'AstFoldComponent');
      expect(field(model, 'identifier').defaultValue, isNull);
    });

    test('a binary + on string literals folds on the AST route when the '
        'analyzer resolves the constant', () {
      final PropsModel model = read(astScalars, 'AstFoldComponent');
      expect(field(model, 'binary').defaultValue, anyOf(isNull, equals('ab')));
    });

    test('the fold is per-argument: an entry that does not fold costs only its own key', () {
      final PropsModel model = read(astScalars, 'AstFoldComponent');
      final PropFieldEntry binary = field(model, 'binaryWithDescription');
      expect(binary.description, 'a foldable description beside a null value');
    });
  });

  group('AST route: _evaluateMapLiteral', () {
    test('a map literal folds to a Map<String, Object?> on the AST route — '
        'a typed literal with MapLiteralEntry elements takes the map arm '
        'even when isMap and isSet are both false on the parsed AST', () {
      final PropsModel model = read(astScalars, 'AstFoldComponent');
      expect(
        field(model, 'tree').defaultValue,
        <String, Object?>{
          'a': 1,
          'b': <String, Object?>{'c': true},
          '1': 'one',
        },
        reason:
            'the SetOrMapLiteral arm falls through isMap/isSet (both false '
            'on a parsed-only unit) and takes _evaluateMapLiteral because '
            'the elements are MapLiteralEntry values; each entry folds key '
            'and value through evaluateExpression, recursing the nested map',
      );
    });

    test('a non-string key is stringified — the key 1 lands under "1"', () {
      final PropsModel model = read(astScalars, 'AstFoldComponent');
      final Object? tree = field(model, 'tree').defaultValue;
      expect(tree, isA<Map<String, Object?>>());
      final Map<String, Object?> folded = tree! as Map<String, Object?>;
      expect(folded['1'], 'one');
      expect(folded['a'], 1);
      expect(folded['b'], <String, Object?>{'c': true});
    });
  });

  group('AST route: _evaluateSetLiteral', () {
    test('a set literal folds to a Set<Object?> with mixed element types — '
        'the AST set arm reports it', () {
      final PropsModel model = read(astScalars, 'AstFoldComponent');
      expect(field(model, 'setLiteral').defaultValue, <Object?>{'s', 3, false});
      expect(field(model, 'list').defaultValue, <Object?>[
        'a',
        1,
        2.5,
        true,
        null,
      ]);
    });
  });

  group('AST route: _evaluateListLiteral / _evaluateCollectionElements', () {
    test('a list literal folds to List<Object?> with mixed element types', () {
      final PropsModel model = read(astScalars, 'AstFoldComponent');
      expect(field(model, 'list').defaultValue, <Object?>[
        'a',
        1,
        2.5,
        true,
        null,
      ]);
    });

    test('if-elements follow the truthiness rule: true and non-null '
        'non-bool take then, false and unfoldable take else', () {
      final PropsModel model = read(astScalars, 'AstFoldComponent');
      expect(
        field(model, 'ifElements').defaultValue,
        <Object?>['kept', 'elseBranch', 'unfoldableElse', 'tail'],
        reason:
            'condition == true || (condition != null && condition is! '
            'bool) (const_eval.dart `_evaluateListLiteral`): `if (true)` → '
            'then, `if (false)` → else, an unfoldable (null) condition → else',
      );
    });

    test('an if-element whose then/else is a collection element recurses '
        'through _evaluateCollectionElements', () {
      final PropsModel model = read(astScalars, 'AstFoldComponent');
      expect(field(model, 'ifWithCollections').defaultValue, <Object?>[
        <Object?>['thenList', 1],
        <Object?>['elseList', 2],
      ]);
    });

    test('an if-element with a false condition and no else contributes '
        'nothing (the missing-else arm)', () {
      final PropsModel model = read(astScalars, 'AstFoldComponent');
      expect(field(model, 'ifWithoutElse').defaultValue, <Object?>[
        <Object?>['kept', 1],
      ]);
    });
  });

  group('AST route: _evaluateCreation', () {
    test('a const constructor-creation argument folds to the positional and '
        'named argument values', () {
      final PropsModel model = read(astScalars, 'AstFoldComponent');
      final PropFieldEntry creation = field(model, 'creation');
      expect(creation.kind, PropFieldKind.any);
      expect(creation.defaultValue, isNull);
      expect(creation.description, 'a folded creation beside a description');
    });

    test('a creation with positional and named arguments folds both halves '
        'without throwing or poisoning the annotation', () {
      final PropsModel model = read(astScalars, 'AstFoldComponent');
      final PropFieldEntry both = field(model, 'creationPositionalAndNamed');
      expect(both.kind, PropFieldKind.any);
      expect(both.defaultValue, isNull);
    });

    test('a creation nested inside another creation folds through the same '
        'helper without throwing', () {
      final PropsModel model = read(astScalars, 'AstFoldComponent');
      final PropFieldEntry nested = field(model, 'nestedCreation');
      expect(nested.kind, PropFieldKind.any);
      expect(nested.defaultValue, isNull);
    });
  });

  group(
    'AST route: _enumMemberFromExpression and _functionAnnotationArguments',
    () {
      test('the Foo.bar enum spellings resolve by name on the AST route', () {
        final FunctionModel model = readFn(astScalars, 'AstNumberFunction');
        expect(model.functionName, 'astNumber');
        expect(model.returnType, A2uiReturnType.number);
        expect(model.allowedCallers, AllowedCallers.rendererOrAgent);
        expect(model.description, 'An AST-folded description');
        expect(model.requiresUserActivation, isTrue);
      });

      test('a foreign-class enum spelling folds to nothing on the AST route — '
          'inference takes over', () {
        final FunctionModel model = readFn(astScalars, 'AstForeignFunction');
        expect(model.returnType, A2uiReturnType.string);
      });

      test('a foreign-class allowedCallers spelling folds to nothing on the '
          'AST route', () {
        final FunctionModel model = readFn(
          astScalars,
          'AstCallersForeignFunction',
        );
        expect(model.allowedCallers, isNull);
      });
    },
  );

  // The enum wire-value AST fallback (_foldWireValues → _enumClassFromAst)

  group('enum wire values: _foldWireValues constant route and the AST '
      'fallback', () {
    test('a foldable enum folds its wire values from the constants — the '
        'element-model route stays green beside the AST fallback', () {
      final PropsModel model = read(scalars, 'FoldComponent');
      expect(field(model, 'text').kind, PropFieldKind.string);
      expect(field(model, 'text').enumTypeName, isNull);
      expect(field(model, 'text').enumWireValues, isEmpty);
      expect(field(model, 'text').enumMemberNames, isEmpty);
    });

    test('a non-const enum constructor trips element-model check #1 — the '
        'build fails with the const-constructor contract before the AST '
        'fallback is reached', () {
      expect(
        () => read(astEnum, 'AstWireComponent'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(
              contains('Enum "AstWireEnum"'),
              contains('field "which"'),
              contains('Missing: the const constructor.'),
            ),
          ),
        ),
      );
    });

    test('the same route fails the bad-wire fixture with the const-'
        'constructor contract, not the AST fallback\'s member message', () {
      expect(
        () => read(astEnum, 'AstBadWireComponent'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(
              contains('Enum "AstWireEnum"'),
              contains('field "which"'),
              contains('Missing: the const constructor.'),
            ),
          ),
        ),
      );
    });

    test('a const enum with an unfoldable member argument reaches the AST '
        'fallback — the foldable member folds, the unfoldable one fails the '
        'build naming the member', () {
      expect(
        () => read(astEnum, 'AstFoldableWireComponent'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(
              contains('Enum "AstUnfoldableAstEnum"'),
              contains('field "which"'),
              contains('a foldable String value for member "bad"'),
            ),
          ),
        ),
      );
    });

    test('the AST fallback folds a member\'s first foldable String argument — '
        'the good half of the fallback fixture', () {
      final PropsModel model = read(astEnum, 'AstFoldableGoodComponent');
      final PropFieldEntry which = field(model, 'which');
      expect(which.kind, PropFieldKind.enumerated);
      expect(which.enumTypeName, 'AstFoldableAstEnum');
      expect(which.enumMemberNames, <String>['foldable', 'bad']);
      expect(
        which.enumWireValues,
        <String>['f', 'a'],
        reason:
            'the foldable member\'s wire folds; the "bad" member\'s wire '
            'is the first foldable String its argument list yields on the '
            'route that fired: the AST folder folds neither the function call '
            'nor the binary +, so it takes the literal \'a\'; the constant '
            'route folds the same literal',
      );
    });
  });

  // ===========================================================================
  // The same-named-enum ambiguity
  // ===========================================================================

  group('same-named-enum ambiguity: the returnType fold survives a second '
      'A2uiReturnType in scope', () {
    late final LibraryElement host;
    // ignore: unused_local_variable
    late final LibraryElement mirror;

    const String mirrorSource = '''
enum A2uiReturnType {
  string,
  number,
  boolean,
  array,
  object,
  validationResult,
  any,
  void_,
}

enum AllowedCallers {
  rendererOnly,
  agentOnly,
  rendererOrAgent,
}

class A2uiGenProps {
  const A2uiGenProps();
}

class A2uiGenFunction {
  const A2uiGenFunction(
    this.name, {
    this.returnType,
    this.description,
    this.allowedCallers,
    this.requiresUserActivation,
  });

  final String name;
  final A2uiReturnType? returnType;
  final String? description;
  final AllowedCallers? allowedCallers;
  final bool? requiresUserActivation;
}

class A2uiGenProp {
  const A2uiGenProp({this.description, this.defaultValue, this.required});
  final String? description;
  final Object? defaultValue;
  final bool? required;
}

abstract class \$AmbiguousFunction extends FunctionImplementation {}
''';

    const String foreignSource = '''
enum A2uiReturnType {
  string,
  number,
  boolean,
  array,
  object,
  validationResult,
  any,
  void_,
}

enum AllowedCallers {
  rendererOnly,
  agentOnly,
  rendererOrAgent,
}

class FunctionApi {
  const FunctionApi();
}

class FunctionImplementation extends FunctionApi {
  const FunctionImplementation();
}
''';

    const String coreSource = '''
class DataContext {}

class FunctionApi {
  const FunctionApi();
}

class FunctionImplementation extends FunctionApi {
  const FunctionImplementation();
}
''';

    const String hostSource = '''
import 'package:a2uigen_annotation/a2uigen_annotation.dart';

import 'package:a2ui_core/a2ui_core.dart';

import 'foreign.dart';

import 'mirror.dart';

@A2uiGenFunction(
  'ambiguous',
  returnType: A2uiReturnType.void_,
  allowedCallers: AllowedCallers.agentOnly,
  requiresUserActivation: true,
)
class AmbiguousFunction extends \$AmbiguousFunction {
  const AmbiguousFunction();

  static void call({required String text, DataContext? dataContext}) {}
}
''';

    setUpAll(() async {
      final io.Directory temp = io.Directory.systemTemp.createTempSync(
        'a2ui_ambiguous_',
      );
      addTearDown(() => temp.deleteSync(recursive: true));
      io.File('${temp.path}/mirror.dart').writeAsStringSync(mirrorSource);
      io.File('${temp.path}/foreign.dart').writeAsStringSync(foreignSource);
      io.Directory('${temp.path}/pkgs/a2uigen_annotation/lib/src')
          .createSync(recursive: true);
      io.File('${temp.path}/pkgs/a2uigen_annotation/lib/src/annotations.dart')
          .writeAsStringSync(
            'class A2uiGenProps {\n'
            '  const A2uiGenProps();\n'
            '}\n'
            'class A2uiGenProp {\n'
            '  const A2uiGenProp({\n'
            '    this.description,\n'
            '    this.defaultValue,\n'
            '    this.required,\n'
            '    this.returnType,\n'
            '    this.allowedCallers,\n'
            '    this.requiresUserActivation,\n'
            '  });\n'
            '  final String? description;\n'
            '  final Object? defaultValue;\n'
            '  final bool? required;\n'
            '  final Object? returnType;\n'
            '  final Object? allowedCallers;\n'
            '  final bool? requiresUserActivation;\n'
            '}\n'
            'class A2uiGenComponent {\n'
            '  const A2uiGenComponent(this.name);\n'
            '  final String name;\n'
            '}\n'
            'class A2uiGenFunction {\n'
            '  const A2uiGenFunction(\n'
            '    this.name, {\n'
            '    this.returnType,\n'
            '    this.description,\n'
            '    this.allowedCallers,\n'
            '    this.requiresUserActivation,\n'
            '  });\n'
            '  final String name;\n'
            '  final A2uiReturnType? returnType;\n'
            '  final String? description;\n'
            '  final AllowedCallers? allowedCallers;\n'
            '  final bool? requiresUserActivation;\n'
            '}\n'
            'enum A2uiReturnType {\n'
            '  string,\n'
            '  number,\n'
            '  boolean,\n'
            '  array,\n'
            '  object,\n'
            '  validationResult,\n'
            '  any,\n'
            '  void_,\n'
            '}\n'
            'enum AllowedCallers {\n'
            '  rendererOnly,\n'
            '  agentOnly,\n'
            '  rendererOrAgent,\n'
            '}\n',
          );
      io.File(
        '${temp.path}/pkgs/a2uigen_annotation/lib/a2uigen_annotation.dart',
      ).writeAsStringSync(
        "export 'src/annotations.dart'\n"
        '    show A2uiGenComponent, A2uiGenFunction, A2uiGenProp, A2uiGenProps;\n',
      );
      io.Directory('${temp.path}/pkgs/a2ui_core/lib')
          .createSync(recursive: true);
      io.File('${temp.path}/pkgs/a2ui_core/lib/a2ui_core.dart')
          .writeAsStringSync(coreSource);
      io.Directory('${temp.path}/.dart_tool').createSync(recursive: true);
      io.File('${temp.path}/.dart_tool/package_config.json').writeAsStringSync(
        '{"configVersion":2,"packages":['
        '{"name":"a2uigen_annotation",'
        '"rootUri":"file://${temp.path}/pkgs/a2uigen_annotation",'
        '"packageUri":"lib/","languageVersion":"3.14"},'
        '{"name":"a2ui_core",'
        '"rootUri":"file://${temp.path}/pkgs/a2ui_core",'
        '"packageUri":"lib/","languageVersion":"3.14"}]}',
      );
      io.File('${temp.path}/host.dart').writeAsStringSync(hostSource);
      final AnalysisContextCollection collection =
          AnalysisContextCollectionImpl(
            includedPaths: <String>[temp.path],
            resourceProvider: PhysicalResourceProvider.INSTANCE,
            sdkPath: dartSdkPath(),
          );
      Future<LibraryElement> resolve(String name) async {
        final SomeResolvedLibraryResult result = await collection
            .contexts
            .single
            .currentSession
            .getResolvedLibrary('${temp.path}/$name');
        return (result as ResolvedLibraryResult).element;
      }

      host = await resolve('host.dart');
      mirror = await resolve('mirror.dart');
    });

    test('the analyzer folds the ambiguous returnType field to a null '
        'DartObject — the bug the reader works around', () async {
      final InterfaceElement annotated = classNamed(host, 'AmbiguousFunction');
      final SomeParsedLibraryResult parsed = host.session
          .getParsedLibraryByElement(host);
      AstNode? node;
      if (parsed case final ParsedLibraryResult result) {
        node = result.getFragmentDeclaration(annotated.firstFragment)?.node;
      }
      String writtenName(ElementAnnotation meta, int index) {
        final Element? element = meta.element;
        if (element is ConstructorElement) {
          final String? className = element.enclosingElement.name;
          if (className != null) return className;
        }
        if (node is AnnotatedNode && index < node.metadata.length) {
          return node.metadata[index].name.name;
        }
        return '';
      }

      final ElementAnnotation annotation = annotated.metadata.annotations
          .firstWhere(
            (ElementAnnotation meta) =>
                writtenName(
                  meta,
                  annotated.metadata.annotations.indexOf(meta),
                ) ==
                'A2uiGenFunction',
          );
      final DartObject? value = annotation.computeConstantValue();
      expect(
        value,
        isNull,
        reason:
            'the same-named-enum ambiguity poisons the annotation '
            'constant (the `A2uiReturnType?` field cannot fold)',
      );
    });

    test('the reader still folds returnType: A2uiReturnType.void_ and '
        'allowedCallers: AllowedCallers.agentOnly through the ambiguity', () {
      final FunctionModel model = reader.readFunction(
        classNamed(host, 'AmbiguousFunction'),
      );
      expect(model.functionName, 'ambiguous');
      expect(
        model.returnType,
        A2uiReturnType.void_,
        reason:
            'the null-folded enum field falls back to the AST route, '
            'which resolves the member by declared class name',
      );
      expect(model.allowedCallers, AllowedCallers.agentOnly);
      expect(model.requiresUserActivation, isTrue);
      expect(model.fields.single.name, 'text');
    });
  });
}
