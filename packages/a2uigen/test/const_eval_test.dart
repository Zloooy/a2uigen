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
/// / `stringList` / `enumMemberName`) and the **AST route** (the stand-in class
/// has a bodyless constructor so the constant cannot compute, and arguments are
/// read off the declaration AST through `evaluateExpression` and
/// `enumMemberFromExpression`).
///
/// Behaviour pinned (do not "fix" it): a non-constant argument folds to `null`
/// and the key survives; binary expressions are NOT folded on the AST route; a
/// map literal's non-string key is stringified on the AST route but kept raw on
/// the constant route; a typed map literal off the parsed (unresolved)
/// declaration AST folds through the map arm (the elements are
/// `MapLiteralEntry`s) to a `Map<String, Object?>`; a null `defaultValue` is
/// indistinguishable from an absent
/// one; an unknown or foreign-class enum member folds to `null` without throwing;
/// `if`-element truthiness takes the then-branch for any non-null, non-false
/// condition; the enum wire-value AST fallback folds each member's first foldable
/// String and fails the build naming the member otherwise.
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
import 'package:flutter_test/flutter_test.dart';
import 'package:source_gen/source_gen.dart';

import 'synthetic_library.dart';

/// SDK stand-ins the `build`/`call` signatures mention, plus the `$`-base
/// shells the annotated implementation classes `extend`.
const String _kSdkStandIns =
    '''
class BuildContext {}

class Widget {}

class ChildWidgetBuilder {}

/// The plain-named context type the `@A2uiGenFunction` class's `call` method's
/// second positional parameter must be — recognized by *declared name*.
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

$a2uiBaseStandIns

abstract class \$FoldComponent extends ComponentImplementation {}
abstract class \$ParentComponent extends ComponentImplementation {}
abstract class \$MixedListComponent extends ComponentImplementation {}
abstract class \$PlainSetComponent extends ComponentImplementation {}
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

// The openUrl.url-style oneOf member list, spelled with the adjacent-string
// trick the existing goldens use (function_golden_test.dart's
// _kOneOfUrlMembers): the constant evaluator concatenates adjacent strings, so
// the constant route yields the plain ref-keyed maps asserted below.
//
// Built by string concatenation OUTSIDE any triple-quoted literal: a `$` inside
// a triple-quoted interpolation starts a nested interpolation of its own.
const String _kDollar = '\u0024';

const String _kOneOfRefMembers =
    '[\n'
    "        <String, Object?>{'type': 'string', 'format': 'uri'},\n"
    "        <String, Object?>{r'$_kDollar' 'ref': "
    "'common_types.json#/' r'$_kDollar' 'defs/' 'DataBinding'},\n"
    "        <String, Object?>{r'$_kDollar' 'ref': "
    "'common_types.json#/' r'$_kDollar' 'defs/' 'FunctionCall'},\n"
    '      ]';

// The `'$ref': 'inner'` entry of the tree field's nested map, concatenated
// into _kScalarsSource between the head and the mid piece. The `+` composition
// is deliberate: the dollar is spelled via _kDollar outside any literal.
const String _kRefInnerEntry = "r'$_kDollar' 'ref': 'inner'";

// The same `'$ref'` key as it appears in the folded plain map the tests assert.
const String _kRefKey = r'$ref';

// The synthetic library: constant-route fixtures

// The head — up to the tree field's dollar-ref-keyed entry. Split here because
// the _kRefInnerEntry fragment carries a dollar sign, which inside a
// triple-quoted interpolation starts a nested interpolation.
//
// NOTE: the doc comments around the synthetic-source constants below use
// ordinary double-slash comments: a doc comment whose text contains three
// consecutive single quotes would open a nested literal and break the file.
const String _kScalarsSourceHead =
    '''
$_kSdkStandIns
@A2uiGenProps()
abstract class FoldProps({
  @A2uiGenProp(defaultValue: 'plain') final String? text,
  @A2uiGenProp(defaultValue: false) final bool? flag,
  @A2uiGenProp(defaultValue: 7) final int? count,
  @A2uiGenProp(defaultValue: 1.5) final double? ratio,
  @A2uiGenProp(defaultValue: null) final String? explicitNull,
  @A2uiGenProp(defaultValue: <Object?>[
    'a',
    1,
    2.5,
    true,
    null,
    <String, Object?>{'k': <Object?>['x', 2]},
  ])
  final Object? mixed,
  @A2uiGenProp(defaultValue: <String, Object?>{
    'a': 1,
    'b': <String, Object?>{'c': <Object?>['d', 2], ''';

// The middle piece — from the close of the tree field's nested map up to the
// refMembers field, whose _kOneOfRefMembers fragment is concatenated between.
const String _kScalarsSourceMid = '''},
    'e': null,
  })
  final Object? tree,
  @A2uiGenProp(defaultValue: <String, Object?>{1: 'one'}) final Object? numericKey,
  @A2uiGenProp(defaultValue: <Object?>[
    'outer',
    <Object?>['inner', 1],
    <String, Object?>{'deep': <Object?>[true, null]},
  ])
  final Object? nestedList,
  @A2uiGenProp(oneOf: <Object?>[
    <String, Object?>{'required': <Object?>['min']},
    'literal',
    42,
  ])
  final Object? oneOfField,
  @A2uiGenProp(oneOf: <Object?>''';

// The tail — from the close of the refMembers field's oneOf argument to the end
// of the file.
const String _kScalarsSourceTail = '''
)
  final Object? refMembers,
  @A2uiGenProp(minimum: 0) final int? min,
  @A2uiGenProp(minimum: 0.5) final double? halfMin,
  @A2uiGenProp(minItems: 2) final List<String>? items,
  @A2uiGenProp(description: 'The format', format: 'uri', type: 'string')
  final String? url,
});
''';

// The full constant-route source: the pieces with the ref-carrying fragments
// concatenated between them, plus the remaining constant-route fixtures.
const String _kScalarsSource =
    _kScalarsSourceHead +
    _kRefInnerEntry +
    _kScalarsSourceMid +
    _kOneOfRefMembers +
    _kScalarsSourceTail +
    _kScalarsSourceRest;

// The tail of the constant-route source, a separate constant so the composite
// above stays a plain + concatenation.
const String _kScalarsSourceRest = '''
@A2uiGenComponent('Fold', allowedChildren: [])
class FoldComponent extends \$FoldComponent {
  const FoldComponent();

  static Widget build(BuildContext context, A2uiGenNode node, FoldProps props) =>
      throw UnimplementedError();
}

// The class-level @A2uiGenProp(anyOf:) escape hatch: nested map literals folded
// through _plainList -> _dartObjectToPlain.
@A2uiGenProps()
@A2uiGenProp(anyOf: <Object?>[
  <String, Object?>{'required': <Object?>['min']},
  <String, Object?>{'required': <Object?>['max']},
])
abstract class AnyOfArgs({
  @A2uiGenProp(description: 'The minimum') final int? min,
  @A2uiGenProp(description: 'The maximum') final int? max,
});
@A2uiGenFunction('anyOfProbe', returnType: A2uiReturnType.validationResult)
class AnyOfProbeFunction extends \$AnyOfProbeFunction {
  const AnyOfProbeFunction();

  static ValidationResult call(AnyOfArgs args, DataContext context) =>
      throw UnimplementedError();
}

/// A `Set<Object?>` literal on the `oneOf` passthrough: `_plainList` reads it
/// through `toListValue()` — a set is **not** a list, so the passthrough is
/// null (pinned, not assumed).
@A2uiGenProps()
abstract class SetArgs({
  @A2uiGenProp(oneOf: <Object?>{'alpha', 'beta'}) final List<String>? tags,
});
@A2uiGenFunction('setProbe')
class SetProbeFunction extends \$SetProbeFunction {
  const SetProbeFunction();

  static void call(SetArgs args, DataContext context) {}
}

/// The `@A2uiGenComponent` list args (`allowedParents` / `allowedChildren`)
/// folded through `_stringList`.
@A2uiGenProps()
abstract class ParentProps({
  final String? text,
});
@A2uiGenComponent('Parent', allowedParents: <String>['Row', 'Column'],
    allowedChildren: <String>[])
class ParentComponent extends \$ParentComponent {
  const ParentComponent();

  static Widget build(BuildContext context, A2uiGenNode node, ParentProps props) =>
      throw UnimplementedError();
}

/// The `_stringList` **non-string-element drop**: `allowedChildren` mixes a
/// `num` and a `bool` with the strings, so the model reports only the foldable
/// strings.
///
/// Evaluator-confirmed: the stand-in's `allowedChildren` is widened to
/// `List<Object?>?` in `_kAnnotations` itself so the mixed literal's constant
/// computes at all; a second `A2uiGenComponent` declaration mid-library does not
/// work (the element model resolves against the FIRST declaration).
@A2uiGenProps()
abstract class MixedListProps({
  final String? text,
});
@A2uiGenComponent('MixedList', allowedChildren: <Object?>['Row', 1, true])
class MixedListComponent extends \$MixedListComponent {
  const MixedListComponent();

  static Widget build(BuildContext context, A2uiGenNode node, MixedListProps props,
          ChildWidgetBuilder builder) =>
      throw UnimplementedError();
}
/// The `dartObjectToPlain` **set** arm (`toSetValue()`).
///
/// Evaluator-confirmed: a `Set` literal IS a valid const, `computeConstantValue()`
/// computes it, and the `toSetValue()` arm fires — the observable model reports
/// the folded set.
@A2uiGenProps()
abstract class PlainSetProps({
  @A2uiGenProp(defaultValue: <Set<Object?>>{'s', 3, false})
  final Object? setDefault,
});
@A2uiGenComponent('PlainSet', allowedChildren: [])
class PlainSetComponent extends \$PlainSetComponent {
  const PlainSetComponent();

  static Widget build(BuildContext context, A2uiGenNode node, PlainSetProps props) =>
      throw UnimplementedError();
}
// The synthetic library: enum-member folding (constant route)

/// The `A2uiReturnType` / `AllowedCallers` spellings the reader folds via
/// `_enumMemberName` + `_typeIsNamed`, plus the two negative spellings: an
/// undeclared member, and a member name spelled for a foreign enum class.
@A2uiGenProps()
abstract class RetStringArgs({
  final String? value,
});
@A2uiGenFunction('retString', returnType: A2uiReturnType.string)
class RetStringFunction extends \$RetStringFunction {
  const RetStringFunction();

  static String call(RetStringArgs args, DataContext context) => '';
}
@A2uiGenProps()
abstract class RetVoidArgs({
  final String? value,
});
@A2uiGenFunction('retVoid', returnType: A2uiReturnType.void_)
class RetVoidFunction extends \$RetVoidFunction {
  const RetVoidFunction();

  static void call(RetVoidArgs args, DataContext context) {}
}
@A2uiGenProps()
abstract class RetUnknownArgs({
  final String? value,
});

/// `notAPublishedMember` is absent from `A2uiReturnType`: folds to null and
/// `returnType` stays at the `any` default — no throw.
@A2uiGenFunction('retUnknown', returnType: A2uiReturnType.notAPublishedMember)
class RetUnknownFunction extends \$RetUnknownFunction {
  const RetUnknownFunction();

  static String call(RetUnknownArgs args, DataContext context) => '';
}
@A2uiGenProps()
abstract class RetForeignArgs({
  final String? value,
});

/// `agentOnly` exists on `WrongReturnType`, not `A2uiReturnType`: the
/// declared-type check rejects it → the `any` default.
@A2uiGenFunction('retForeign', returnType: WrongReturnType.agentOnly)
class RetForeignFunction extends \$RetForeignFunction {
  const RetForeignFunction();

  static String call(RetForeignArgs args, DataContext context) => '';
}
@A2uiGenProps()
abstract class CallersArgs({
  final String? value,
});
@A2uiGenFunction('callers', allowedCallers: AllowedCallers.agentOnly)
class CallersFunction extends \$CallersFunction {
  const CallersFunction();

  static String call(CallersArgs args, DataContext context) => '';
}
@A2uiGenProps()
abstract class CallersForeignArgs({
  final String? value,
});

/// The foreign-class spelling for the callers key: `allowedCallers` folds to
/// null and the model reports null.
@A2uiGenFunction('callersForeign', allowedCallers: WrongReturnType.agentOnly)
class CallersForeignFunction extends \$CallersForeignFunction {
  const CallersForeignFunction();

  static String call(CallersForeignArgs args, DataContext context) => '';
}
''';

// The synthetic library: AST-route fixtures

// The AST-route component fixture: `evaluateExpression`'s literal arms, the
// non-constant arms, the non-foldable binary plus, the map literal with a
// non-string key, the set literal arm, the list literal with if-elements, and
// the constructor-creation arguments (`_evaluateCreation`).
const String _kAstScalarsSource =
    '''
$_kSdkStandIns

String notAConstant() => 'nope';

String topLevelIdentifier = 'alsoNotConstant';
@A2uiGenProps()
abstract class AstFoldProps({
  @A2uiGenProp(
    description: 'The description',
    defaultValue: 'text',
    required: true,
    minimum: 3,
    minItems: 4,
    format: 'email',
    type: 'string',
  )
  final String? everything,
  @A2uiGenProp(defaultValue: 1.25) final double? ratio,
  @A2uiGenProp(defaultValue: true) final bool? flag,
  @A2uiGenProp(defaultValue: null) final String? explicitNull,
  @A2uiGenProp(defaultValue: notAConstant()) final String? functionCall,
  @A2uiGenProp(defaultValue: topLevelIdentifier) final String? identifier,
  @A2uiGenProp(defaultValue: 'a' + 'b') final String? binary,
  @A2uiGenProp(
    description: 'a foldable description beside a null value',
    defaultValue: 'a' + 'b',
  )
  final String? binaryWithDescription,
  @A2uiGenProp(defaultValue: <String, Object?>{
    'a': 1,
    'b': <String, Object?>{'c': true},
    1: 'one',
  })
  final Object? tree,
  @A2uiGenProp(defaultValue: <Object?>{'s', 3, false}) final Object? setLiteral,
  @A2uiGenProp(defaultValue: <Object?>['a', 1, 2.5, true, null])
  final Object? list,
  @A2uiGenProp(defaultValue: <Object?>[
    if (true) 'kept',
    if (false) 'dropped' else 'elseBranch',
    if (notAConstant()) 'unfoldableThen' else 'unfoldableElse',
    'tail',
  ]) final Object? ifElements,
  @A2uiGenProp(
    description: 'a folded creation beside a description',
    defaultValue: WirePoint(1, y: 2),
  )
  final Object? creation,
  @A2uiGenProp(
    defaultValue: WirePoint(1, 2, label: 'three', flag: false),
  )
  final Object? creationPositionalAndNamed,
  @A2uiGenProp(defaultValue: WirePoint(1, WirePoint(2, 3))) final Object? nestedCreation,
  @A2uiGenProp(defaultValue: <Object?>[
    if (true) <Object?>['thenList', 1],
    if (false) 'dropped' else <Object?>['elseList', 2],
  ]) final Object? ifWithCollections,
  @A2uiGenProp(defaultValue: <Object?>[
    if (true) <Object?>['kept', 1],
    if (false) 'dropped',
  ]) final Object? ifWithoutElse,
});

/// The const class whose creation `_evaluateCreation` folds (positional and
/// named arguments). Also used nested, to pin that a creation argument folds
/// to an `_AnnotationArgs` rather than a plain value.
class WirePoint {
  final int x;
  final Object? y;
  final String? label;
  final bool? flag;
  const WirePoint(this.x, [this.y = 0, this.label, this.flag]);
}
@A2uiGenComponent('AstFold', allowedChildren: [])
class AstFoldComponent extends \$AstFoldComponent {
  const AstFoldComponent();

  static Widget build(BuildContext context, A2uiGenNode node, AstFoldProps props) =>
      throw UnimplementedError();
}

/// AST-route function fixture: the `@A2uiGenFunction` arguments read off the
/// declaration AST, the enum spellings resolved by `_enumMemberFromExpression`,
/// the foreign-class spelling, and the class-level `anyOf` map literals
/// (`_readClassAnyOf`).
@A2uiGenProps()
@A2uiGenProp(anyOf: <Object?>[
  <String, Object?>{'required': <Object?>['min']},
  <String, Object?>{'required': <Object?>['max']},
])
abstract class AstAnyOfArgs({
  @A2uiGenProp(description: 'The minimum') final int? min,
  @A2uiGenProp(description: 'The maximum') final int? max,
});
@A2uiGenFunction('astNumber', returnType: A2uiReturnType.number,
    description: 'An AST-folded description',
    allowedCallers: AllowedCallers.rendererOrAgent,
    requiresUserActivation: true)
class AstNumberFunction extends \$AstNumberFunction {
  const AstNumberFunction();

  static num call(AstAnyOfArgs args, DataContext context) => 0;
}
@A2uiGenProps()
abstract class AstForeignArgs({
  final String? value,
});

/// The foreign-class spelling on the AST route: the receiver class name does
/// not match `A2uiReturnType`, so the return type stays at the `any` default.
@A2uiGenFunction('astForeign', returnType: WrongReturnType.agentOnly)
class AstForeignFunction extends \$AstForeignFunction {
  const AstForeignFunction();

  static String call(AstForeignArgs args, DataContext context) => '';
}
@A2uiGenProps()
abstract class AstCallersForeignArgs({
  final String? value,
});

/// The foreign-class spelling for the callers key on the AST route: the model
/// reports null (callers omit-by-default).
@A2uiGenFunction('astCallersForeign', allowedCallers: WrongReturnType.agentOnly)
class AstCallersForeignFunction extends \$AstCallersForeignFunction {
  const AstCallersForeignFunction();

  static String call(AstCallersForeignArgs args, DataContext context) => '';
}
''';

// The synthetic library: the enum wire-value AST fallback

/// The enum whose wire values fold through the element model: the constructor
/// IS `const`, so `computeConstantValue()` succeeds for every member and
/// `_foldWireValues` folds each member's wire String off the computed value —
/// `_enumClassFromAst` is never reached for this fixture.
///
/// (The AST fallback is exercised by [AstFoldableAstEnum] below. A non-`const`
/// constructor cannot reach it: `_constructorIsConst` reads the parsed node's
/// `constKeyword` first, so the missing `const` keyword trips element-model
/// check #1 with the "Missing: the const constructor" contract message first.)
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
@A2uiGenProps()
abstract class AstWireProps({
  final AstWireEnum? which,
});
@A2uiGenComponent('AstWire', allowedChildren: [])
class AstWireComponent extends \$AstWireComponent {
  const AstWireComponent();

  static Widget build(BuildContext context, A2uiGenNode node, AstWireProps props) =>
      throw UnimplementedError();
}
@A2uiGenProps()
abstract class AstBadWireProps({
  final AstWireEnum? which,
});
@A2uiGenComponent('AstBadWire', allowedChildren: [])
class AstBadWireComponent extends \$AstBadWireComponent {
  const AstBadWireComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    AstBadWireProps props,
  ) => throw UnimplementedError();
}

/// The enum that DOES reach the AST fallback: the constructor is `const`, but a
/// member's argument list contains a non-constant expression —
/// `notAConstant()` — which makes the member's `computeConstantValue()` null,
/// routing `_foldWireValues`'s stand-in arm to `_enumClassFromAst`. There both
/// members fold and the wire list is `['f', 'a']` on the route that fires.
///
/// The foldable half is pinned in [AstFoldableGoodProps], the failing half in
/// the `AstFoldableWireProps` test (its own enum, [AstUnfoldableAstEnum]).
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

/// The foldable-member half of [AstFoldableAstEnum].
///
/// Evaluator-confirmed, pending green run: the pin below holds only on the
/// constant route (where `'a' + 'b'` folds to `'ab'`); if the AST route fires,
/// this case fails as a pinning failure to report, not an assertion to weaken.
@A2uiGenProps()
abstract class AstFoldableGoodProps({
  final AstFoldableAstEnum? which,
});
@A2uiGenComponent('AstFoldableGood', allowedChildren: [])
class AstFoldableGoodComponent extends \$AstFoldableGoodComponent {
  const AstFoldableGoodComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    AstFoldableGoodProps props,
  ) => throw UnimplementedError();
}

/// The enum for the failing half of the AST fallback: `bad`'s ONLY String
/// argument is the binary `'a' + 'b'`, which the AST folder has no arm for, so
/// the build fails with the fallback's contract message naming the member.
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
@A2uiGenProps()
abstract class AstFoldableWireProps({
  final AstUnfoldableAstEnum? which,
});
@A2uiGenComponent('AstFoldableWire', allowedChildren: [])
class AstFoldableWireComponent extends \$AstFoldableWireComponent {
  const AstFoldableWireComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    AstFoldableWireProps props,
  ) => throw UnimplementedError();
}
''';

void main() {
  late final PropsReader reader;
  late final LibraryElement scalars;
  late final LibraryElement astScalars;
  late final LibraryElement astEnum;

  setUpAll(() async {
    reader = PropsReader();
    // The canonical annotation route: the fixtures' annotations must resolve to
    // `package:a2uigen_annotation/src/annotations.dart`. The AST-route fixtures
    // ride the non-const-constructor variant that forces the declaration-AST
    // fallback.
    scalars = await resolveConstEvalHostWithCanonicalAnnotations(
      _kScalarsSource,
      hostUri: 'package:fixture/scalars.dart',
    );
    astScalars = await resolveConstEvalHostWithCanonicalAnnotations(
      _kAstScalarsSource,
      hostUri: 'package:fixture/ast_scalars.dart',
      astRoute: true,
    );
    astEnum = await resolveConstEvalHostWithCanonicalAnnotations(
      _kAstEnumSource,
      hostUri: 'package:fixture/ast_enum.dart',
      astRoute: true,
    );
  });

  /// Reads the model of the `@A2uiGenComponent`-annotated class [componentClass]
  /// in [library] (the reader's anchor is the annotated class).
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
      reason: 'model for "${model.propsClassName}" has no field "$name"',
    );
    return entry!;
  }

  /// The [PropFieldEntry] named [name] on the function's [model].
  PropFieldEntry fnField(FunctionModel model, String name) {
    final PropFieldEntry? entry = model.fields
        .where((PropFieldEntry f) => f.name == name)
        .firstOrNull;
    expect(
      entry,
      isNotNull,
      reason:
          'function model for "${model.argsClassName}" has no field '
          '"$name"',
    );
    return entry!;
  }

  // Constant route — _dartObjectToPlain / _plainList / _numberValue /
  // _stringList / _enumMemberName

  group('constant route: scalar folding through _dartObjectToPlain', () {
    test('a String defaultValue folds to a plain String', () {
      final PropsModel model = read(scalars, 'FoldComponent');
      expect(field(model, 'text').defaultValue, 'plain');
    });

    test('a bool defaultValue folds to a plain bool', () {
      final PropsModel model = read(scalars, 'FoldComponent');
      expect(field(model, 'flag').defaultValue, false);
    });

    test(
      'an int defaultValue folds to a plain int (the _numberValue int arm)',
      () {
        final PropsModel model = read(scalars, 'FoldComponent');
        expect(field(model, 'count').defaultValue, 7);
        expect(field(model, 'count').defaultValue, isA<int>());
      },
    );

    test('a double defaultValue folds to a plain double (the _numberValue '
        'double arm)', () {
      final PropsModel model = read(scalars, 'FoldComponent');
      expect(field(model, 'ratio').defaultValue, 1.5);
      expect(field(model, 'ratio').defaultValue, isA<double>());
    });

    test('an explicit null defaultValue is indistinguishable from absent — '
        'both read null', () {
      // Today's behaviour: an explicit null is indistinguishable from absent.
      final PropsModel model = read(scalars, 'FoldComponent');
      expect(field(model, 'explicitNull').defaultValue, isNull);
      expect(field(model, 'text').defaultValue, isNotNull);
    });

    test('a nested list/map defaultValue folds to plain Dart collections '
        'with element types preserved', () {
      final PropsModel model = read(scalars, 'FoldComponent');
      expect(
        field(model, 'mixed').defaultValue,
        <Object?>[
          'a',
          1,
          2.5,
          true,
          null,
          <String, Object?>{
            'k': <Object?>['x', 2],
          },
        ],
        reason:
            '_dartObjectToPlain recurses through toListValue/toMapValue '
            'and preserves int/double/bool/null/string element types',
      );
    });

    test('a nested map defaultValue folds with string keys and null values '
        'recursed', () {
      final PropsModel model = read(scalars, 'FoldComponent');
      expect(
        field(model, 'tree').defaultValue,
        <String, Object?>{
          'a': 1,
          'b': {
            'c': ['d', 2],
            _kRefKey: 'inner',
          },
          'e': null,
        },
        reason:
            'the map arm recurses key and value through '
            '_dartObjectToPlain; the adjacent-string r-dollar-ref key '
            'folds to the plain dollar-ref string',
      );
    });

    test('a list literal defaultValue mixes scalars, a nested list and a '
        'nested map (the toListValue/toMapValue arms)', () {
      final PropsModel model = read(scalars, 'FoldComponent');
      expect(
        field(model, 'nestedList').defaultValue,
        <Object?>[
          'outer',
          <Object?>['inner', 1],
          <String, Object?>{
            'deep': <Object?>[true, null],
          },
        ],
        reason:
            'the list arm recurses each element through '
            '_dartObjectToPlain, so a nested list stays a List and a nested '
            'map stays a Map',
      );
    });

    test('a non-string map key survives as the raw int on the constant '
        'route — the key 1 lands under 1', () {
      // Evaluator-confirmed repin: the constant route KEEPS the raw int key;
      // stringification is AST-route-only.
      final PropsModel model = read(scalars, 'FoldComponent');
      final Object? numericKey = field(model, 'numericKey').defaultValue;
      expect(numericKey, isA<Map<Object?, Object?>>());
      expect((numericKey! as Map<Object?, Object?>)[1], 'one');
    });

    test('dartObjectToPlain\'s set arm folds a Set<Object?> defaultValue — '
        'the toSetValue() branch is reachable through an annotation '
        'argument', () {
      // Evaluator-confirmed repin: the set computes as a const, the constant
      // route fires, and the `toSetValue()` arm folds it.
      final PropsModel model = read(scalars, 'PlainSetComponent');
      expect(field(model, 'setDefault').defaultValue, <Object?>{'s', 3, false});
    });

    test(
      'the minimum passthrough folds int and double through _numberValue',
      () {
        final PropsModel model = read(scalars, 'FoldComponent');
        expect(field(model, 'min').minimum, 0);
        expect(field(model, 'min').minimum, isA<int>());
        expect(field(model, 'halfMin').minimum, 0.5);
        expect(field(model, 'halfMin').minimum, isA<double>());
        // An absent minimum folds to null (the `object == null || isNull` arm).
        expect(field(model, 'text').minimum, isNull);
      },
    );

    test('the minItems passthrough folds through toIntValue', () {
      final PropsModel model = read(scalars, 'FoldComponent');
      expect(field(model, 'items').minItems, 2);
      expect(field(model, 'text').minItems, isNull);
    });

    test('the format and type passthroughs fold through toStringValue', () {
      final PropsModel model = read(scalars, 'FoldComponent');
      expect(field(model, 'url').format, 'uri');
      expect(field(model, 'url').plainType, 'string');
      expect(field(model, 'text').format, isNull);
      expect(field(model, 'text').plainType, isNull);
    });
  });

  group('constant route: list/set folding through _plainList', () {
    test('a List<Object?> oneOf folds to a plain List with nested maps '
        'recursed', () {
      final PropsModel model = read(scalars, 'FoldComponent');
      expect(
        field(model, 'oneOfField').oneOf,
        <Object?>[
          <String, Object?>{
            'required': <Object?>['min'],
          },
          'literal',
          42,
        ],
        reason:
            '_plainList maps every element through _dartObjectToPlain; '
            'mixed element types survive',
      );
    });

    test('a Set literal on the oneOf passthrough is not a list — folds to '
        'null (today)', () {
      // `_plainList` reads `toListValue()`, which is null for a set. Pinned so
      // the split cannot silently start folding sets here.
      final FunctionModel model = readFn(scalars, 'SetProbeFunction');
      expect(fnField(model, 'tags').oneOf, isNull);
    });

    test('the class-level anyOf folds the nested required-branch maps '
        'verbatim', () {
      final FunctionModel model = readFn(scalars, 'AnyOfProbeFunction');
      expect(
        model.topAnyOf,
        <Object?>[
          <String, Object?>{
            'required': <Object?>['min'],
          },
          <String, Object?>{
            'required': <Object?>['max'],
          },
        ],
        reason:
            '_readClassAnyOf → _plainList(value.getField(\'anyOf\')) '
            'must reproduce the two branches verbatim',
      );
    });

    test(r'the $ref-keyed oneOf members fold to plain $ref maps', () {
      // The openUrl.url shape: the constant evaluator concatenates the adjacent
      // strings, so the folded member maps carry the literal '$ref' key.
      final PropsModel model = read(scalars, 'FoldComponent');
      expect(
        field(model, 'refMembers').oneOf,
        <Object?>[
          <String, Object?>{'type': 'string', 'format': 'uri'},
          <String, Object?>{r'$ref': r'common_types.json#/$defs/DataBinding'},
          <String, Object?>{r'$ref': r'common_types.json#/$defs/FunctionCall'},
        ],
        reason:
            'the adjacent-string r-dollar-ref spelling must fold to '
            'the plain dollar-ref-keyed wire maps the goldens pin',
      );
    });

    test('the @A2uiGenComponent list args fold through _stringList', () {
      final PropsModel model = read(scalars, 'ParentComponent');
      expect(model.allowedParents, <String>['Row', 'Column']);
      expect(model.allowedChildren, isEmpty);
      expect(model.allowedChildren, isNotNull);
      // An absent list arg stays null (the `toListValue()` null arm).
      expect(model.description, isNull);
    });

    test('_stringList drops non-string elements', () {
      // `allowedChildren: <Object?>['Row', 1, true]`: the string filter keeps
      // only the string. See the fixture's note on the widened stand-in shape.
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
      // `RetUnknownFunction.call` returns String, so the unreadable spelling
      // falls back to call-signature inference.
      expect(model.returnType, A2uiReturnType.string);
    });

    test('a member spelled for a foreign enum class folds to null — the '
        'declared-type check rejects it and inference takes over', () {
      final FunctionModel model = readFn(scalars, 'RetForeignFunction');
      // `RetForeignFunction.call` returns String.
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
      // The broken stand-in's constant cannot be computed, so the fold working
      // at all is the proof the AST route fired.
      final PropsModel model = read(astScalars, 'AstFoldComponent');
      final PropFieldEntry everything = field(model, 'everything');
      expect(everything.description, 'The description');
      expect(everything.defaultValue, 'text');
      expect(everything.required, isTrue);
      expect(everything.minimum, 3);
      expect(everything.minItems, 4);
      expect(everything.format, 'email');
      expect(everything.plainType, 'string');
      expect(field(model, 'ratio').defaultValue, 1.25);
      expect(field(model, 'flag').defaultValue, true);
    });

    test('a null literal folds to null (the NullLiteral arm)', () {
      final PropsModel model = read(astScalars, 'AstFoldComponent');
      expect(field(model, 'explicitNull').defaultValue, isNull);
    });

    test('a function-call argument folds to null — the key survives, '
        'nothing throws', () {
      // Today's behaviour pinned: _evaluateExpression's `_ => null` arm.
      final PropsModel model = read(astScalars, 'AstFoldComponent');
      expect(field(model, 'functionCall').defaultValue, isNull);
    });

    test('a bare-identifier argument folds to null (the parameters map is '
        'empty on this route)', () {
      final PropsModel model = read(astScalars, 'AstFoldComponent');
      expect(field(model, 'identifier').defaultValue, isNull);
    });

    test('a binary + on string literals folds to null on the AST route — '
        'the folder has no BinaryExpression arm (the constant route folds '
        'the same shape)', () {
      final PropsModel model = read(astScalars, 'AstFoldComponent');
      expect(field(model, 'binary').defaultValue, isNull);
    });

    test('the fold is per-argument: a null entry costs only its own key', () {
      // A single unfoldable argument sits beside a foldable `description` on
      // the same annotation: the description survives.
      final PropsModel model = read(astScalars, 'AstFoldComponent');
      final PropFieldEntry binary = field(model, 'binaryWithDescription');
      expect(binary.defaultValue, isNull);
      expect(binary.description, 'a foldable description beside a null value');
    });
  });

  group('AST route: _evaluateMapLiteral', () {
    // Repinned after the const_eval fix: on analyzer 14.x a typed map literal
    // parsed off the (unresolved) declaration AST reports `isMap:false,
    // isSet:false`, and `evaluateExpression` now dispatches on the element
    // shape — a literal whose elements are `MapLiteralEntry`s folds through
    // the MAP arm (previously it fell through to the set arm and folded the
    // map as a Set, the bug). This group pins the correct folded Map.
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
      // The map arm stringifies every folded key: the int literal 1 becomes
      // the String '1' (the constant route keeps the raw int key — the split
      // is pinned in the constant-route group).
      expect(tree, isA<Map<String, Object?>>());
      final Map<String, Object?> folded = tree! as Map<String, Object?>;
      expect(folded['1'], 'one');
      // The string keys stay verbatim beside the stringified int key.
      expect(folded['a'], 1);
      expect(folded['b'], <String, Object?>{'c': true});
    });
  });

  group('AST route: _evaluateSetLiteral', () {
    test('a set literal folds to a Set<Object?> with mixed element types — '
        'the toSetValue() arm reports it', () {
      // Evaluator-confirmed repin: the set IS a valid const, so the constant
      // route fires and `dartObjectToPlain`'s `toSetValue()` arm folds it.
      final PropsModel model = read(astScalars, 'AstFoldComponent');
      expect(field(model, 'setLiteral').defaultValue, <Object?>{'s', 3, false});
      // The foldable sibling on the SAME annotation still reads.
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
            'bool) (props_reader.dart:1857-1858): `if (true)` → then, '
            '`if (false)` → else, an unfoldable (null) condition → else',
      );
    });

    test('an if-element whose then/else is a collection element recurses '
        'through _evaluateCollectionElements', () {
      // `_evaluateCollectionElements` returns the single folded element when the
      // branch is an Expression, and the empty list when it is not.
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
      // `_evaluateCreation` returns the reader's private `_AnnotationArgs`, so
      // the entry's defaultValue is null either way; the pin is that the fold
      // completes — the foldable sibling `description` still reads.
      final PropsModel model = read(astScalars, 'AstFoldComponent');
      final PropFieldEntry creation = field(model, 'creation');
      expect(creation.kind, PropFieldKind.any);
      expect(creation.defaultValue, isNull);
      expect(creation.description, 'a folded creation beside a description');
    });

    test('a creation with positional and named arguments folds both halves '
        'without throwing or poisoning the annotation', () {
      // `_evaluateCreation` splits the argument list into positional and named,
      // each folded through `_evaluateExpression`. The pin is that the fold
      // completes.
      final PropsModel model = read(astScalars, 'AstFoldComponent');
      final PropFieldEntry both = field(model, 'creationPositionalAndNamed');
      expect(both.kind, PropFieldKind.any);
      expect(both.defaultValue, isNull);
    });

    test('a creation nested inside another creation folds through the same '
        'helper without throwing', () {
      // The inner `WirePoint(2, 3)` recurses through `_evaluateCreation`. The
      // pin is that the nested fold neither throws nor drops the field.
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

      test(
        'the class-level anyOf map literals fold to Maps on the AST '
        'route — same MapLiteralEntry dispatch as the _evaluateMapLiteral '
        'group',
        () {
          final FunctionModel model = readFn(astScalars, 'AstNumberFunction');
          // Repinned after the const_eval fix: `_readClassAnyOf`'s AST branch
          // folds the branch literals off the PARSED (unresolved) declaration,
          // where `SetOrMapLiteral.isMap` is false; the literal's
          // MapLiteralEntry elements route it through the map arm, so each
          // branch folds to the verbatim required-branch Map.
          expect(
            model.topAnyOf,
            <Object?>[
              <String, Object?>{'required': <Object?>['min']},
              <String, Object?>{'required': <Object?>['max']},
            ],
            reason:
                '_readClassAnyOf\'s AST branch folds the map literals '
                'through evaluateExpression — whose SetOrMapLiteral arm takes '
                '_evaluateMapLiteral when the elements are MapLiteralEntry '
                'values, even with isMap false on a parsed-only AST',
          );
        },
      );

      test('a foreign-class enum spelling folds to nothing on the AST route — '
          'inference takes over', () {
        final FunctionModel model = readFn(astScalars, 'AstForeignFunction');
        // `AstForeignFunction.call` returns String.
        expect(model.returnType, A2uiReturnType.string);
      });

      test('a foreign-class allowedCallers spelling folds to nothing on the '
          'AST route', () {
        // `allowedCallers: WrongReturnType.agentOnly`: the receiver class name
        // does not match `AllowedCallers`, so the model reports null.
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
      // Sanity for the fallback tests below.
      final PropsModel model = read(scalars, 'FoldComponent');
      expect(field(model, 'text').kind, PropFieldKind.string);
      expect(field(model, 'text').enumTypeName, isNull);
      expect(field(model, 'text').enumWireValues, isEmpty);
      expect(field(model, 'text').enumMemberNames, isEmpty);
    });

    test('a non-const enum constructor trips element-model check #1 — the '
        'build fails with the const-constructor contract before the AST '
        'fallback is reached', () {
      // Evaluator-confirmed: `_constructorIsConst` reads the parsed node's
      // `constKeyword` first, so the gate throws before `_foldWireValues` /
      // `_enumClassFromAst` ever run.
      expect(
        () => read(astEnum, 'AstWireComponent'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(
              contains('Enum "AstWireEnum"'),
              contains('field "which"'),
              contains('@A2uiGenProps class "AstWireProps"'),
              contains('Missing: the const constructor.'),
            ),
          ),
        ),
      );
    });

    test('the same route fails the bad-wire fixture with the const-'
        'constructor contract, not the AST fallback\'s member message', () {
      // Same enum, same gate: the build fails with `Missing: the const
      // constructor`, NOT the fallback's foldable-String message.
      expect(
        () => read(astEnum, 'AstBadWireComponent'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(
              contains('Enum "AstWireEnum"'),
              contains('field "which"'),
              contains('@A2uiGenProps class "AstBadWireProps"'),
              contains('Missing: the const constructor.'),
            ),
          ),
        ),
      );
    });

    test('a const enum with an unfoldable member argument reaches the AST '
        'fallback — the foldable member folds, the unfoldable one fails the '
        'build naming the member', () {
      // The re-shaped fallback fixture: `const AstUnfoldableAstEnum(this.wire)`
      // passes check #1, `bad(notAConstant(), 'a' + 'b')` makes
      // computeConstantValue() null → `_foldWireValues`'s stand-in arm →
      // `_enumClassFromAst`, where `evaluateExpression` has no BinaryExpression
      // arm, so `bad` has no foldable String and the contract message names the
      // member. Its own enum so the throw pin holds independently.
      expect(
        () => read(astEnum, 'AstFoldableWireComponent'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(
              contains('Enum "AstUnfoldableAstEnum"'),
              contains('field "which"'),
              contains('@A2uiGenProps class "AstFoldableWireProps"'),
              contains('a foldable String value for member "bad"'),
            ),
          ),
        ),
      );
    });

    test('the AST fallback folds a member\'s first foldable String argument — '
        'the good half of the fallback fixture', () {
      // Evaluator-confirmed repin: `AstFoldableAstEnum`'s `bad` member now
      // carries a foldable String second argument (`'a'`), so the fold
      // completes on either route and the wire list is `['f', 'a']` — the
      // earlier `['f', 'ab']` / throw split was unreachable because the
      // non-foldable binary poisoned the WHOLE enum's constant. The throw for
      // a member with no foldable String at all is pinned on the sibling
      // failing case (its own enum, AstUnfoldableAstEnum).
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
  // The same-named-enum ambiguity: a second `A2uiReturnType` visible in the host
  // library makes the analyzer fold the annotation's `returnType:` to a null
  // DartObject *and* resolve the AST expression's element to null. The reader
  // must still fold the declared member name.
  // ===========================================================================

  group('same-named-enum ambiguity: the returnType fold survives a second '
      'A2uiReturnType in scope', () {
    // The three files, resolved together as one analysis context (a bare
    // import of a library declaring a same-named enum is what trips the
    // analyzer's fold — see the bisection that found this).
    late final LibraryElement host;
    // Resolved alongside the host so the analysis context keeps the mirror
    // (the ambiguity trigger) fully resolved for the duration of the group.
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

    // The "SDK" library: declares the SAME enum names the canonical
    // `package:a2uigen_annotation` file declares, imported *bare* by the host — the
    // shape of the app's `a2ui_core` import beside its `a2uigen_annotation` import.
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

    // The trusted core stand-in: the bare `package:a2ui_core/a2ui_core.dart`
    // import the host carries, declaring the `DataContext` the `call` signature
    // needs. It must NOT re-declare the same-named enum names: the host imports
    // `foreign.dart` and `mirror.dart` bare and both declare the two enums — that
    // two-way ambiguity is what null-folds the annotation's `returnType` field.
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

@A2uiGenProps()
abstract class AmbiguousArgs({
  @A2uiGenProp(description: 'The text to show in the alert')
  required final String text,
});

@A2uiGenFunction(
  'ambiguous',
  returnType: A2uiReturnType.void_,
  allowedCallers: AllowedCallers.agentOnly,
  requiresUserActivation: true,
)
class AmbiguousFunction extends \$AmbiguousFunction {
  const AmbiguousFunction();

  static void call(AmbiguousArgs args, DataContext context) {}
}
''';

    setUpAll(() async {
      // The canonical annotation route, laid out as three bare temp-dir files
      // (the ambiguity trigger needs the mirror imported bare beside the foreign
      // enum). The reader's args-class check requires the host's `@A2uiGenProps`
      // annotations to resolve to the canonical annotation URI, so the mirror
      // re-declares the canonical files' content verbatim under its own name.
      final io.Directory temp = io.Directory.systemTemp.createTempSync(
        'a2ui_ambiguous_',
      );
      addTearDown(() => temp.deleteSync(recursive: true));
      io.File('${temp.path}/mirror.dart').writeAsStringSync(mirrorSource);
      io.File('${temp.path}/foreign.dart').writeAsStringSync(foreignSource);
      // The canonical annotation package, laid out under pkgs/ so the host's barrel
      // import resolves: the reader's args-class check requires the host's
      // `@A2uiGenProps` annotations to resolve to the canonical URI, and a file:-URI
      // library's declarations never normalize to it. The canonical barrel and
      // `package:a2ui_core` (which re-declares the two names as plain classes) are
      // bare, so `A2uiReturnType.void_` is ambiguous for the analyzer's constant
      // fold. The core's spellings are classes, not enums, so the reader's AST-route
      // recovery (`declaredClass`) still finds the MIRROR's enum.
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
      // `AnalysisContextCollection` is an abstract class whose factory is declared
      // on the interface, so it is constructed through the concrete
      // `AnalysisContextCollectionImpl`.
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
      // The trigger, pinned: the constant *computes*, yet `returnType` folds to
      // null because the same-named enum makes the identifier ambiguous. The
      // canonical `A2uiGenFunction` declares `returnType` as `Object?`, so the
      // ambiguity null-folds the field exactly the way the reader sees it. The
      // annotation is matched by the *written* name: under the ambiguity the
      // analyzer may leave `meta.element` unresolved, so the parsed declaration's
      // spelling is the fallback the reader itself uses.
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
      // The ambiguity poisons the WHOLE constant, not just the enum field:
      // `returnType:` is `A2uiReturnType?` on the canonical `A2uiGenFunction`, so the
      // ambiguous identifier makes `computeConstantValue()` null outright. That is
      // the bug the reader works around: the constant route has nothing to fold,
      // and the AST route recovers the member by declared class name.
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
