/// Contract tests for code emission (`CodeEmitter` + `PropsGenerator`).
///
/// From an `@A2uiGenProps()` class + the `@A2uiGenComponent`-annotated
/// implementation class + `@A2uiGenCatalog` definition class, the generator emits
/// into the part file (no imports: a `part` file resolves through the host's
/// own imports):
///
/// 1. `final ComponentApi <camel>ComponentApi = ...` — `name` from the
///    annotation, `schema` = `Schema.fromMap(<SchemaEmitter marker map>)`
///    inlined verbatim, plus `allowedParents`/`allowedChildren`;
/// 2. `<propsClass> <camel>PropsFrom(ComponentProps raw)` — the decoder, one
///    read recipe per [PropFieldKind];
/// 3. `class $<Pascal>Component extends ComponentImplementation` — the
///    `$`-base whose `super(builder: ...)` closure forwards to the annotated
///    class's static `build` (leaf: 3 positional args, the 4th dropped as
///    `Object? _`; child-bearing: 4 with `buildChild`), and which declares the
///    `static const ComponentSpec spec` carrier the catalog lists;
/// 4. The per-catalog registry: the
///    `final List<ComponentImplementation> <catalog>Components = ...` list plus
///    the `CatalogImplementation <catalog>CatalogFrom(...)` composition carrying
///    the Weight def so the schema markers resolve.
///
/// ## The API contract these tests assume
///
/// * `CodeEmitter` (no-arg constructor) with `String emitComponent(PropsModel
///   model)` (one component's full chunk, plus the `_a2uiWriterFor` helper
///   when `model.hasWritable`), `String emitCatalog(CatalogModel catalog)`,
///   and an optional `emitted` dedup set (key `'writer'`).
/// * `CatalogModel` with named parameters `catalogId`, `instructions`,
///   `definitionClassName`, `components`.
/// * `PropsGenerator` with `String generateLibrary(LibraryElement library)` —
///   reads every component, emits every chunk, and appends the
///   `@A2uiGenCatalog` registry chunk. Throws for a catalog naming a component
///   the library has no props model for.
///
/// ## Identifier naming
///
/// All identifiers derive from the model: `<camel>ComponentApi`,
/// `<camel>PropsFrom` (returning the hand-written props class), the
/// `$<Pascal>Component` `$`-base, and the registry `a2ui` + PascalCase(base) +
/// `Components` / `<lowerFirst(base)>CatalogFrom` (from the definition class
/// name with the `CatalogDefinition` suffix stripped). No generated enum
/// types: an `enumerated` field's type is the hand-written enum class,
/// referenced bare in the decoder.
///
/// ## The decoder recipes (per PropFieldKind, against the real SDK)
///
/// `ComponentProps` provides `value(k)`, `string(k)`, `number(k)`,
/// `boolean(k)`, `list(k)`, `writable(k)`, `action(k)`, `child(k)`,
/// `children(k)`, plus the statics `asString/asNumber/asBoolean` and
/// `unwrap`. The recipes:
///
/// * `string`/`number`/`boolean` → `raw.string/number/boolean('k')`;
/// * `stringList` → `raw.list('k').whereType<String>().toList()`;
/// * `writable` → `_a2uiWriterFor(context, raw, 'k')` (the decoder gains a
///   `BuildContext` parameter when the model `hasWritable`);
/// * `enumerated` → `<EnumType>.fromJson(raw.string('k'))` — nothing is
///   generated for the enum itself;
/// * `child`/`childList`/`action` → `raw.child/children/action('k')` (no cast:
///   the child fields are typed with the SDK's `ComponentNode`);
/// * `arrayOfNestedProps` → `<camelOfNested>ListFrom(raw.list('k'))` and
///   `nestedProps` → `<camelOfNested>From(map)` — generated sub-decoders
///   reading each field literally through the `ComponentProps` statics;
/// * requiredness/fallbacks: a required non-nullable field needs a value —
///   `?? <defaultValue>` when annotated, else the zero value (`''` / `0` /
///   `false`; `const []` for a required stringList); a required enum maps its
///   required enum maps its default through `fromJson` or falls back to the
///   first declared member — the wire read is decoded through `fromJson`
///   FIRST and the member is only the fallback;
///   required nullable and optional fields are passed straight.
///
/// ## Catalog composition
///
/// The generated composition copies the definition's getters, takes REQUIRED
/// `components`/`functions` parameters (DECIDED: the registries are `final`
/// and cannot be parameter defaults), and inlines the SchemaEmitter's
/// `lastCatalogDefinitions` (`{'Weight': {...}}`) as `definitions:`.
///
/// ## String-matching convention
///
/// Assertions are `contains(...)` over the emitted chunk; multi-line
/// assertions pin the exact line breaks `dart format width=80` preserves.
library;

import 'dart:io' as io;

import 'package:a2uigen/src/code_emitter.dart';
import 'package:a2uigen/src/props_model.dart';
import 'package:a2uigen/src/props_generator.dart';
import 'package:a2uigen/src/props_reader.dart';
import 'package:a2uigen/src/schema_emitter.dart';
import 'package:a2uigen_annotation/a2uigen_annotation.dart'
    show CallContract, FunctionSpec;
import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/diagnostic/diagnostic.dart';
import 'package:analyzer/file_system/physical_file_system.dart';
import 'package:flutter_test/flutter_test.dart';

import 'synthetic_library.dart';

// -----------------------------------------------------------------------------
// Synthetic sources
// -----------------------------------------------------------------------------

/// The `a2ui_core` enums the function fixtures spell on the annotation. They
/// live in the HOST, not in the canonical annotation file, so these
/// declarations are the only ones in scope.
const String _kCoreEnums = '''
/// The `a2ui_core` return-type enum stand-in (`catalog.dart:78`) with the
/// published member order — the reader maps the annotation value by name.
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

/// The `a2ui_core` callers enum stand-in (`catalog.dart:112`) with the
/// published members and `jsonValue` payloads.
enum AllowedCallers {
  rendererOnly('rendererOnly'),
  agentOnly('agentOnly'),
  rendererOrAgent('rendererOrAgent');

  const AllowedCallers(this.jsonValue);

  final String jsonValue;
}
''';

/// Resolves a fixture host beside the canonical-URI annotation stand-ins with
/// the `a2ui_core` enums declared in the host (see [_kCoreEnums]). The ref
/// shells, the untyped `Object` carrier, and the `$`-base shells are registered
/// under the trusted `package:a2ui_core` URI: a host-declared same-named ref
/// is a resolved impostor the classifier rejects, and the host must NOT
/// re-declare them (an import collision makes the name unresolvable). The
/// `Object` carrier is the ALIASED shape so the classifier's typedef route
/// recognizes the args classes' `Object?` fields while the `call` methods'
/// `Object?` return type stays `dart:core`'s. The function fixtures keep their
/// own `Object`-named shells in the host — see [_resolveFunctionHost].
Future<LibraryElement> _resolveHost(String hostSource, String hostUri) {
  return resolveSyntheticLibraryWith(
    <SyntheticFile>[
      const SyntheticFile(
        kA2uiAnnotationCanonicalUri,
        kCanonicalAnnotationStandInsWithoutCoreEnums,
      ),
      const SyntheticFile(
        kA2uiGenNodeCanonicalUri,
        kCanonicalA2uiGenNodeStandIn,
      ),
      const SyntheticFile(
        'package:a2uigen_annotation/a2uigen_annotation.dart',
        kCanonicalAnnotationBarrelWithoutCoreEnums,
      ),
      const SyntheticFile(
        kA2uiCoreUri,
        '$kA2uiCoreRefStandIns\n$kA2uiCoreObjectCarrierAliasedStandIn\n$a2uiBaseStandIns',
      ),
      SyntheticFile(hostUri, hostSource, importsCanonicalAnnotations: true),
    ],
    entryUri: hostUri,
    fullyResolveAllFiles: true,
  );
}

/// The `emitFunction` fixture route: the canonical-URI annotation stand-ins
/// with the `a2ui_core` enums declared in the host, and the trusted core file
/// beside them. The refs and the `Object` carrier come from the trusted URI
/// (the classifier's `_libraryIsTrusted` rejects a resolved same-named
/// impostor); the carrier is hidden from the import so the `call` methods'
/// `Object?` return type keeps resolving to `dart:core`'s `Object`.
Future<LibraryElement> _resolveFunctionHost(String hostSource, String hostUri) {
  return resolveSyntheticLibraryWith(
    <SyntheticFile>[
      const SyntheticFile(
        kA2uiAnnotationCanonicalUri,
        kCanonicalAnnotationStandInsWithoutCoreEnums,
      ),
      const SyntheticFile(
        kA2uiGenNodeCanonicalUri,
        kCanonicalA2uiGenNodeStandIn,
      ),
      const SyntheticFile(
        'package:a2uigen_annotation/a2uigen_annotation.dart',
        kCanonicalAnnotationBarrelWithoutCoreEnums,
      ),
      const SyntheticFile(
        kA2uiCoreUri,
        '$kA2uiCoreRefStandIns\n$kA2uiCoreObjectCarrierStandIn\n$a2uiBaseStandIns\n$kA2uiGenFunctionCanonicalStandIn',
      ),
      SyntheticFile(
        hostUri,
        // The refs come from the trusted URI; the trusted `Object` carrier is
        // hidden from the import (see the doc comment).
        hostSource,
        importsCanonicalAnnotations: true,
      ),
    ],
    entryUri: hostUri,
    fullyResolveAllFiles: true,
  );
}

/// The `validate:`-fixture route: the canonical file carries the
/// `validate`-carrying `A2uiGenComponent` / `A2uiGenProp` and the host declares the
/// `a2ui_core` enums itself.
Future<LibraryElement> _resolveValidateHost(String hostSource, String hostUri) {
  return resolveSyntheticLibraryWith(
    <SyntheticFile>[
      const SyntheticFile(
        kA2uiAnnotationCanonicalUri,
        kValidateCarryingAnnotationStandInsWithoutCoreEnums,
      ),
      const SyntheticFile(
        kA2uiGenNodeCanonicalUri,
        kCanonicalA2uiGenNodeStandIn,
      ),
      const SyntheticFile(
        'package:a2uigen_annotation/a2uigen_annotation.dart',
        kCanonicalAnnotationBarrelWithoutCoreEnums,
      ),
      const SyntheticFile(kA2uiCoreUri, kA2uiCoreRefStandIns),
      SyntheticFile(hostUri, hostSource, importsCanonicalAnnotations: true),
    ],
    entryUri: hostUri,
    fullyResolveAllFiles: true,
  );
}

/// The message expression one enum field's unknown-wire check carries: the raw
/// wire local is concatenated into the message, never the decoded enum.
///
/// Step 5 (П11) changes HOW the check fails, not what it says — the helper
/// spells the message once so the hard-fail pins and the assert pins use the
/// identical string.
String _enumWireMessage(String label, String wireLocal, String enumType) =>
    "'$label: ' + $wireLocal + ' is not a $enumType value'";

/// The release-safe hard fail Step 5 (П11) pins for the enum unknown-wire check:
/// a `throw FormatException(<message>)` (FormatException is this package's bad
/// data exception). Whitespace-tolerant around the parentheses, the trailing
/// comma, and the `+` operands, so dart format may wrap the statement either way.
RegExp _enumHardFail(
  String label,
  String wireLocal,
  String enumType,
) => RegExp(
      'throw\\s+FormatException\\(\\s*'
      "'${RegExp.escape('$label: ')}'\\s*\\+\\s*"
      '$wireLocal\\s*\\+\\s*'
      "' ${RegExp.escape('is not a $enumType value')}'"
      '\\s*,?\\s*\\)\\s*;',
    );

/// The shape Step 5 (П11) REMOVES: an `assert(...)` statement carrying the enum
/// unknown-wire message. `[^;]*` cannot cross a statement boundary, so this
/// never matches a `throw` — an assert is stripped in a release build, which is
/// the defect П11 fixes. The minItems and missing-required asserts carry other
/// messages and are not matched.
RegExp _enumAssertCheck(String enumType) => RegExp(
      "assert\\([^;]*is not a ${RegExp.escape(enumType)} value'",
    );

/// The SDK stand-ins the `build`/`call` signatures mention (the generator only
/// needs the names, so these stay empty shells), plus the `$`-base shells the
/// annotated classes `extend`. The ref shells are NOT declared here:
/// [_resolveHost] registers them under the trusted `package:a2ui_core` URI —
/// a host-declared same-named ref that resolves is an impostor the classifier
/// rejects. The `emitFunction` fixture declares them in the host instead.
const String _kSdkStandIns =
    '''
import 'package:a2ui_core/a2ui_core.dart';

class BuildContext {}

class Widget {}

class ChildWidgetBuilder {}

/// The plain-named child ref the reader recognizes by name.
class A2uiGenNodeRef {}

/// The plain-named action ref the reader recognizes by name.
class A2uiGenActionRef {}

/// The plain-named context type the `@A2uiGenFunction` class's `call` method's
/// second positional parameter must be — recognized by *declared name*
/// (structural, like `A2uiGenNodeRef`).
class DataContext {}

$a2uiBaseStandIns

abstract class \$TableComponent extends ComponentImplementation {}
abstract class \$CardComponent extends ComponentImplementation {}
abstract class \$AllKindsComponent extends ComponentImplementation {}
abstract class \$StrictComponent extends ComponentImplementation {}
abstract class \$PanelComponent extends ComponentImplementation {}
abstract class \$LedgerComponent extends ComponentImplementation {}
abstract class \$BadgeComponent extends ComponentImplementation {}
abstract class \$QueryComponent extends ComponentImplementation {}

abstract class \$AllKindsFunction extends FunctionImplementation {}
abstract class \$StrictFunction extends FunctionImplementation {}
abstract class \$OpenUrlFunction extends FunctionImplementation {}
abstract class \$BareFunction extends FunctionImplementation {}
abstract class \$FormatPriceFunction extends FunctionImplementation {}
abstract class \$RunQueryFunction extends FunctionImplementation {}
''';

/// [_kSdkStandIns] is used verbatim by the function and validate fixtures (they
/// declare their own shells and must not collide with the trusted
/// declarations). The component fixtures ride [_kSdkStandInsComponentRoute]:
/// the trusted core file imported with the host's own shells hidden from the
/// import. The refs are NOT hidden (the props classes must resolve the written
/// `A2uiGenNodeRef` lexeme to the TRUSTED element); the `Object` carrier is NOT
/// hidden either (the args classes' `Object?` fields must resolve to the
/// trusted carrier, and the `call` methods' `Object?` return type still
/// satisfies the return-type check because the typedef's base is `dart:core`'s
/// `Object`).
const String _kSdkStandInsComponentRoute =
    '''
import 'package:a2ui_core/a2ui_core.dart';

class BuildContext {}

class Widget {}

class ChildWidgetBuilder {}

/// The plain-named context type the `@A2uiGenFunction` class's `call` method's
/// second positional parameter must be — recognized by *declared name*
/// (structural, like `A2uiGenNodeRef`).
class DataContext {}

$a2uiBaseStandIns

abstract class \$TableComponent extends ComponentImplementation {}
abstract class \$CardComponent extends ComponentImplementation {}
abstract class \$AllKindsComponent extends ComponentImplementation {}
abstract class \$StrictComponent extends ComponentImplementation {}
abstract class \$PanelComponent extends ComponentImplementation {}
abstract class \$LedgerComponent extends ComponentImplementation {}
abstract class \$BadgeComponent extends ComponentImplementation {}
abstract class \$QueryComponent extends ComponentImplementation {}

abstract class \$AllKindsFunction extends FunctionImplementation {}
abstract class \$StrictFunction extends FunctionImplementation {}
abstract class \$OpenUrlFunction extends FunctionImplementation {}
abstract class \$BareFunction extends FunctionImplementation {}
abstract class \$FormatPriceFunction extends FunctionImplementation {}
abstract class \$RunQueryFunction extends FunctionImplementation {}
''';

/// The `Table` header alignment vocabulary — a hand-written enum class
/// recognized structurally.
const String _kTextAlignEnum = '''
enum TextAlign {
  left('left'),
  right('right');

  const TextAlign(this.wire);

  /// The wire spelling this member encodes to and decodes from.
  final String wire;

  String toJson() => wire;

  static TextAlign? fromJson(String? value) => switch (value) {
    'left' => TextAlign.left,
    'right' => TextAlign.right,
    _ => null,
  };
}
''';

/// The `StrictProps.tone` vocabulary: first member `info`, second `warn`, so
/// the two required-enum fallback spellings are distinguishable.
const String _kBadgeToneEnum = '''
enum BadgeTone {
  info('info'),
  warn('warn');

  const BadgeTone(this.wire);

  final String wire;

  String toJson() => wire;

  static BadgeTone? fromJson(String? value) => switch (value) {
    'info' => BadgeTone.info,
    'warn' => BadgeTone.warn,
    _ => null,
  };
}
''';

/// The happy-path fixture: the leaf Table, a child-bearing Card, and the
/// `@A2uiGenCatalog` definition class.
const String _kHappyPath =
    '''
$_kCoreEnums
$_kSdkStandInsComponentRoute
$_kTextAlignEnum

@A2uiGenProps()
abstract class TableProps({
  @A2uiGenProp(description: 'Column headers') required final List<String> columns,
  @A2uiGenProp(defaultValue: false) final bool? striped,
  // A `@A2uiGenWritable()` parameter is a PLAIN constructor parameter: no `final`
  // — the generated mixin supplies the getter, setter, and `canWriteQuery`.
  @A2uiGenWritable() String? query,
  final TextAlign? align,
  final List<TableTab>? tabs,
}) with _\$TableProps;

mixin _\$TableProps {
  List<String> get columns;
  bool? get striped;
  String? get query;
  set query(String? value);
  bool get canWriteQuery;
  TextAlign? get align;
  List<TableTab>? get tabs;
}

@A2uiGenProps()
abstract class TableTab({
  required final String label,
  @A2uiGenProp(defaultValue: 1) final int? span,
}) with _\$TableTab;

mixin _\$TableTab {
  String get label;
  int? get span;
}

@A2uiGenComponent('Table', allowedChildren: [])
class TableComponent extends \$TableComponent {
  const TableComponent();

  static Widget build(BuildContext context, A2uiGenNode node, TableProps props) =>
      throw UnimplementedError();
}

@A2uiGenProps()
abstract class CardProps({
  @A2uiGenProp(description: 'Heading') required final String? title,
  @A2uiGenChildList() final List<A2uiGenNodeRef>? children,
}) with _\$CardProps;

mixin _\$CardProps {
  String? get title;
  List<A2uiGenNodeRef>? get children;
}

@A2uiGenComponent('Card', allowedParents: ['Row'])
class CardComponent extends \$CardComponent {
  const CardComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    CardProps props,
    ChildWidgetBuilder buildChild,
  ) => throw UnimplementedError();
}

@A2uiGenCatalog(
  id: 'table-catalog',
  instructions: 'Emit Table components.',
  components: [TableComponent.spec],
)
class TableCatalogDefinition {}
''';

/// The per-kind fixture: one props class carrying every [PropFieldKind] that
/// can coexist on a child-bearing component, plus the nested-object case.
const String _kFieldKinds =
    '''
$_kCoreEnums
$_kSdkStandInsComponentRoute
$_kTextAlignEnum
$_kBadgeToneEnum

@A2uiGenProps()
abstract class AllKindsProps({
  @A2uiGenProp(description: 'A string') required final String? text,
  @A2uiGenProp(description: 'A number') required final double? ratio,
  @A2uiGenProp(description: 'A flag') required final bool? enabled,
  @A2uiGenProp(description: 'Tags') required final List<String> tags,
  @A2uiGenWritable() String? query,
  final TextAlign? align,
  @A2uiGenChild() final A2uiGenNodeRef? body,
  @A2uiGenChildList() final List<A2uiGenNodeRef>? items,
  @A2uiGenAction() final A2uiGenActionRef? onPress,
  final HeaderProps? header,
  final List<HeaderProps>? tabs,
}) with _\$AllKindsProps;

mixin _\$AllKindsProps {
  String? get text;
  double? get ratio;
  bool? get enabled;
  List<String> get tags;
  String? get query;
  set query(String? value);
  bool get canWriteQuery;
  TextAlign? get align;
  A2uiGenNodeRef? get body;
  List<A2uiGenNodeRef>? get items;
  A2uiGenActionRef? get onPress;
  HeaderProps? get header;
  List<HeaderProps>? get tabs;
}

@A2uiGenProps()
abstract class HeaderProps({
  required final String title,
  @A2uiGenProp(defaultValue: 1) final int? span,
}) with _\$HeaderProps;

mixin _\$HeaderProps {
  String get title;
  int? get span;
}

@A2uiGenComponent('AllKinds')
class AllKindsComponent extends \$AllKindsComponent {
  const AllKindsComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    AllKindsProps props,
    ChildWidgetBuilder buildChild,
  ) => throw UnimplementedError();
}

/// A leaf carrying the non-nullable required scalars: each needs a fallback in
/// the decoder (default when annotated, zero value otherwise).
@A2uiGenProps()
abstract class StrictProps({
  required final String title,
  required final int count,
  required final bool visible,
  @A2uiGenProp(defaultValue: 'body') required final String variant,
  required final List<String> tags,
  // Required non-nullable enum fields: the `''` zero value is wrong for a
  // typed field — the wire read is decoded through fromJson first; tone maps
  // its default through fromJson, side falls back to the first declared
  // member.
  @A2uiGenProp(defaultValue: 'warn') required final BadgeTone tone,
  required final BadgeTone side,
}) with _\$StrictProps;

mixin _\$StrictProps {
  String get title;
  int get count;
  bool get visible;
  String get variant;
  List<String> get tags;
  BadgeTone get tone;
  BadgeTone get side;
}

@A2uiGenComponent('Strict', allowedChildren: [])
class StrictComponent extends \$StrictComponent {
  const StrictComponent();

  static Widget build(BuildContext context, A2uiGenNode node, StrictProps props) =>
      throw UnimplementedError();
}

// The writable-enum fixture (A2UIGEN_ISSUE #4): a two-way control whose bound
// value is a hand-written enum class — the control decodes the bound wire
// string through fromJson and writes the member's wire value back through
// the writer.
@A2uiGenProps()
abstract class RangePickerProps({
  @A2uiGenWritable() TextAlign? range,
}) with _\$RangePickerProps;

mixin _\$RangePickerProps {
  TextAlign? get range;
}

@A2uiGenComponent('RangePicker', allowedChildren: [])
class RangePickerComponent extends \$RangePickerComponent {
  const RangePickerComponent();

  static Widget build(BuildContext context, A2uiGenNode node, RangePickerProps props) =>
      throw UnimplementedError();
}

// The nested-enum fixture (A2UIGEN_ISSUE #1): a nested @A2uiGenProps class
// declaring a REQUIRED NON-NULLABLE enum field with no defaultValue, hosted
// both through a nestedProps field and an arrayOfNestedProps field, so the
// generated sub-decoders are pinned to decode the wire value FIRST and only
// then fall back to the first declared member.
@A2uiGenProps()
abstract class BalanceProps({
  @A2uiGenProp(description: 'The currency the balance is held in')
  required final BadgeTone currency,
  @A2uiGenProp(description: 'The formatted balance') required final String amount,
}) with _\$BalanceProps;

mixin _\$BalanceProps {
  BadgeTone get currency;
  String get amount;
}

@A2uiGenProps()
abstract class LedgerProps({
  @A2uiGenProp(description: 'The current balance') final BalanceProps? balance,
  @A2uiGenProp(description: 'The balance history')
  required final List<BalanceProps> history,
}) with _\$LedgerProps;

mixin _\$LedgerProps {
  BalanceProps? get balance;
  List<BalanceProps> get history;
}

@A2uiGenComponent('Ledger', allowedChildren: [])
class LedgerComponent extends \$LedgerComponent {
  const LedgerComponent();

  static Widget build(BuildContext context, A2uiGenNode node, LedgerProps props) =>
      throw UnimplementedError();
}
''';

/// The `emitFunction` fixtures: args classes read through
/// `PropsReader.readFunction` whose decoders read a **raw
/// `Map<String, Object?>`**, NOT a `ComponentProps` — so the per-kind recipes
/// differ from the component decoder's (see the pinned recipes in the tests).
const String _kFunctionKinds =
    '''
$_kCoreEnums
$_kSdkStandInsComponentRoute
$_kTextAlignEnum
$_kBadgeToneEnum

// The per-kind fixture: every field kind that can coexist on a function's
// args class. No writable/child/action: those need ComponentProps/BuildContext
// machinery a raw function-args map does not carry (the generator should fail
// such an args class — pinned by the last test in the emitFunction group).
@A2uiGenProps()
abstract class AllKindsArgs({
  @A2uiGenProp(description: 'A string') required final String? text,
  @A2uiGenProp(description: 'A number') required final double? ratio,
  @A2uiGenProp(description: 'A flag') required final bool? enabled,
  @A2uiGenProp(description: 'Tags') required final List<String> tags,
  final TextAlign? align,
  final HeaderProps? header,
  final List<HeaderProps>? tabs,
}) with _\$AllKindsArgs;

mixin _\$AllKindsArgs {
  String? get text;
  double? get ratio;
  bool? get enabled;
  List<String> get tags;
  TextAlign? get align;
  HeaderProps? get header;
  List<HeaderProps>? get tabs;
}

@A2uiGenProps()
abstract class HeaderProps({
  required final String title,
  @A2uiGenProp(defaultValue: 1) final int? span,
}) with _\$HeaderProps;

mixin _\$HeaderProps {
  String get title;
  int? get span;
}

@A2uiGenFunction('allKinds', returnType: A2uiReturnType.any)
class AllKindsFunction extends \$AllKindsFunction {
  const AllKindsFunction();

  static Object? call(AllKindsArgs args, DataContext context) =>
      throw UnimplementedError();
}

// The fallback fixture: required non-nullable fields, mirroring StrictProps so
// the component and function fallback rules are pinned side by side.
@A2uiGenProps()
abstract class StrictArgs({
  required final String title,
  required final int count,
  required final bool visible,
  @A2uiGenProp(defaultValue: 'body') required final String variant,
  required final List<String> tags,
  // Required non-nullable enum fields: the wire read is decoded through
  // fromJson first — tone maps its default through fromJson, side falls back
  // to the first declared member.
  @A2uiGenProp(defaultValue: 'warn') required final BadgeTone tone,
  required final BadgeTone side,
}) with _\$StrictArgs;

mixin _\$StrictArgs {
  String get title;
  int get count;
  bool get visible;
  String get variant;
  List<String> get tags;
  BadgeTone get tone;
  BadgeTone get side;
}

@A2uiGenFunction('strict', returnType: A2uiReturnType.string)
class StrictFunction extends \$StrictFunction {
  const StrictFunction();

  static String call(StrictArgs args, DataContext context) =>
      throw UnimplementedError();
}

// The callers fixture: declares both optional FunctionApi keys.
@A2uiGenProps()
abstract class OpenUrlArgs({
  @A2uiGenProp(description: 'The URL to open') required final String? url,
}) with _\$OpenUrlArgs;

mixin _\$OpenUrlArgs {
  String? get url;
}

@A2uiGenFunction('openUrl', returnType: A2uiReturnType.void_,
    description: 'Opens a URL, only callable by the agent.',
    allowedCallers: AllowedCallers.agentOnly, requiresUserActivation: true)
class OpenUrlFunction extends \$OpenUrlFunction {
  const OpenUrlFunction();

  static void call(OpenUrlArgs args, DataContext context) {}
}

// The omit fixture: omits both optional keys (returnType is inferred from the
// Object? body, so the key still emits — as object).
@A2uiGenProps()
abstract class BareArgs({
  @A2uiGenProp(description: 'A value') final Object? value,
}) with _\$BareArgs;

mixin _\$BareArgs {
  Object? get value;
}

@A2uiGenFunction('bare')
class BareFunction extends \$BareFunction {
  const BareFunction();

  static Object call(BareArgs args, DataContext context) =>
      throw UnimplementedError();
}

// The catalog fixture: one component + one function registered together.
@A2uiGenProps()
abstract class PanelProps({
  @A2uiGenProp(description: 'Heading') required final String? title,
}) with _\$PanelProps;

mixin _\$PanelProps {
  String? get title;
}

@A2uiGenComponent('Panel', allowedChildren: [])
class PanelComponent extends \$PanelComponent {
  const PanelComponent();

  static Widget build(BuildContext context, A2uiGenNode node, PanelProps props) =>
      throw UnimplementedError();
}

@A2uiGenCatalog(
  id: 'panel-catalog',
  instructions: 'Emit Panel components.',
  components: [PanelComponent.spec],
  functions: [FormatPriceFunction.spec],
)
class PanelCatalogDefinition {}

// The headline example: formatPrice with a required num value and an
// optional String? currency.
@A2uiGenProps()
abstract class FormatPriceArgs({
  @A2uiGenProp(description: 'The amount') required final num value,
  final String? currency,
}) with _\$FormatPriceArgs;

mixin _\$FormatPriceArgs {
  num get value;
  String? get currency;
}

@A2uiGenFunction('formatPrice', returnType: A2uiReturnType.string,
    description: 'Formats an amount as currency.')
class FormatPriceFunction extends \$FormatPriceFunction {
  const FormatPriceFunction();

  static String call(FormatPriceArgs args, DataContext context) =>
      throw UnimplementedError();
}
''';

void main() {
  late final LibraryElement happyLibrary;
  late final LibraryElement kindsLibrary;
  late final LibraryElement functionLibrary;
  late final PropsReader reader;
  late final CodeEmitter emitter;

  setUpAll(() async {
    happyLibrary = await _resolveHost(
      _kHappyPath,
      'package:my_app/lib/happy_path.dart',
    );
    kindsLibrary = await _resolveHost(
      _kFieldKinds,
      'package:my_app/lib/field_kinds.dart',
    );
    functionLibrary = await _resolveFunctionHost(
      _kFunctionKinds,
      'package:my_app/lib/function_kinds.dart',
    );
    reader = PropsReader();
    emitter = CodeEmitter();
  });

  /// Reads the component whose annotated implementation class is
  /// [componentClass] from [library].
  PropsModel read(LibraryElement library, String componentClass) =>
      reader.readProps(classNamed(library, componentClass));

  /// Reads the [FunctionModel] of the `@A2uiGenFunction`-annotated implementation
  /// class [functionClass] from [library].
  FunctionModel readFn(LibraryElement library, String functionClass) =>
      reader.readFunction(classNamed(library, functionClass));

  /// The generated chunk for the `@A2uiGenFunction`-annotated implementation
  /// class [functionClass] in [library] — `CodeEmitter.emitFunction`.
  String emitFn(
    LibraryElement library,
    String functionClass, {
    Set<String>? emitted,
  }) => emitter.emitFunction(readFn(library, functionClass), emitted: emitted);

  /// The generated chunk for the component [componentClass] in [library].
  String emit(
    LibraryElement library,
    String componentClass, {
    Set<String>? emitted,
  }) => emitter.emitComponent(read(library, componentClass), emitted: emitted);

  group('ComponentApi emission', () {
    late final String tableSource;

    setUpAll(() {
      tableSource = emit(happyLibrary, 'TableComponent');
    });

    test('declares the generated ComponentApi named <camel>ComponentApi', () {
      expect(
        tableSource,
        contains('final ComponentApi tableComponentApi = ComponentApi('),
      );
      expect(tableSource, contains("name: 'Table',"));
    });

    test('inlines the SchemaEmitter marker map into Schema.fromMap', () {
      // The schema is SchemaEmitter().emit(model) verbatim.
      expect(tableSource, contains('schema: Schema.fromMap('));
      expect(
        tableSource,
        contains("'component': <String, Object?>{'const': 'Table'}"),
      );
      expect(
        tableSource,
        contains(
          "'commonTypesRef': 'common_types.json#/\\\$defs/DynamicStringList'",
        ),
        reason:
            'columns is a DynamicStringList union: its marker must sit in '
            'the inlined schema map',
      );
      expect(
        tableSource,
        contains("'catalogDefRef': '#/\\\$defs/Weight'"),
        reason:
            'the weight property the schema emitter appends must survive '
            'into the inlined map',
      );
    });

    test('copies allowedChildren/allowedParents from the annotation', () {
      // Table: allowedChildren: [], no allowedParents.
      expect(tableSource, contains('allowedChildren: <String>[],'));
      expect(tableSource, isNot(contains('allowedParents:')));
      // Card: allowedParents: ['Row'], allowedChildren omitted.
      final String card = emit(happyLibrary, 'CardComponent');
      expect(card, contains("allowedParents: <String>['Row'],"));
      expect(card, isNot(contains('allowedChildren:')));
    });
  });

  group('decoder recipes per PropFieldKind', () {
    late final String allKinds;

    setUpAll(() {
      allKinds = emit(kindsLibrary, 'AllKindsComponent');
    });

    test('the decoder is <camel>PropsFrom returning the props class', () {
      // A two-way field is read through the scalar accessor, so the decoder
      // takes no BuildContext parameter.
      expect(
        allKinds,
        contains('AllKindsProps allKindsPropsFrom(ComponentProps raw)'),
      );
    });

    test(
      'string / number / boolean read through raw.string/number/boolean',
      () {
        // All three are required *nullable*: the read is passed straight.
        expect(allKinds, contains("text: raw.string('text'),"));
        expect(allKinds, contains("ratio: raw.number('ratio'),"));
        expect(allKinds, contains("enabled: raw.boolean('enabled'),"));
      },
    );

    test('stringList reads through raw.list filtered to Strings', () {
      // Required and non-nullable: the SDK's list(k) never returns null.
      expect(
        allKinds,
        contains("tags: raw.list('tags').whereType<String>().toList(),"),
      );
    });

    test('writable reads the bound value through the scalar accessor', () {
      // The query field is a nullable String writable: the decoder unwraps
      // the resolved binding via raw.string, so the field carries the value.
      expect(allKinds, contains("query: raw.string('query'),"));
      // And it wires the writer through the SDK's `ComponentProps.writable(k)`
      // accessor: null when the payload gave the key no data path, else a
      // closure that writes the new value back.
      expect(
        allKinds,
        contains(
          "onWriteQuery: raw.writable('query') == null ? null : "
          "(String? value) => raw.writable('query')!.set(value),",
        ),
      );
      // No writer helper is emitted: the builder reaches the writer through
      // ComponentProps.writable on the node's resolved props.
      expect(allKinds, isNot(contains('_a2uiWriterFor(')));
    });

    test('enumerated reads through the hand-written enum class fromJson', () {
      // Nothing is generated for the enum itself.
      expect(
        allKinds,
        contains("align: TextAlign.fromJson(raw.string('align')),"),
      );
      expect(allKinds, isNot(contains('enum ')));
      expect(allKinds, isNot(contains('Choice')));
      expect(allKinds, isNot(contains('fromString')));
    });

    test(
      'child / childList / action read through raw.child/children/action',
      () {
        // The child fields are typed with the SDK's `ComponentNode`, so the
        // reads need no cast.
        expect(allKinds, contains("body: raw.child('body'),"));
        expect(allKinds, contains("items: raw.children('items'),"));
        expect(allKinds, contains("onPress: raw.action('onPress'),"));
      },
    );

    test('arrayOfNestedProps reads via a generated list sub-decoder over '
        'raw.list', () {
      // The pinned recipe: a sub-decoder maps each item map to a TableTab
      // instance, reading each field literally through the ComponentProps
      // statics.
      final String table = emit(happyLibrary, 'TableComponent');
      // TableProps's `tabs` is `List<TableTab>?` with no default, so the read
      // is PRESENCE-AWARE (A2UIGEN_ISSUE #3): an absent key (or an explicit
      // null) decodes to null, while a present list — the empty one included —
      // decodes through the sub-decoder. Either spelling of the guard
      // satisfies it: a probe on the read side, or a sub-decoder whose own
      // return type is nullable.
      final String tabsRead = _readOf(table, 'tabs');
      final bool guardedRead = tabsRead.contains("raw.value('tabs')");
      final bool nullableSubDecoder = table.contains(
        'List<TableTab>? tableTabListFrom(',
      );
      expect(
        guardedRead || nullableSubDecoder,
        isTrue,
        reason:
            'an absent tabs key must decode to null, not to the empty list; '
            'the read still decodes the present arm: $tabsRead',
      );
      expect(
        tabsRead,
        contains('tableTabListFrom('),
        reason:
            'a present list still decodes row by row through the '
            'generated sub-decoder',
      );
      expect(
        table,
        contains('List<TableTab> tableTabListFrom(List<Object?> items)'),
        reason:
            'the sub-decoder signature: raw.list items in, nested props '
            'instances out',
      );
      expect(
        table,
        isNot(contains('tableTabListFrom(Object? ')),
        reason:
            'Defect 2 widens only the SINGLE-nested sub-decoder: the list '
            'half reads raw.list(...), which is already List<Object?>',
      );
      expect(
        table,
        contains(
          'if (ComponentProps.unwrap(item) case final Map<Object?, Object?> '
          'map)',
        ),
      );
      expect(table, contains("ComponentProps.asString(map['label'])"));
      expect(table, contains("ComponentProps.asNumber(map['span'])"));
      // The nested instance is built through the props class's public const
      // constructor.
      expect(table, contains('TableTab('));
    });

    test(
      'nestedProps decodes one object map through a generated sub-decoder',
      () {
        // Read `raw.value('header')` — `ComponentProps.value` returns
        // `Object?` — and decode each field literally into the nested props
        // instance; a null / non-map value → null (A2UIGEN_ISSUE Defect 2).
        expect(
          allKinds,
          contains("header: headerPropsFrom(raw.value('header'))"),
        );
        // The sub-decoder takes the runtime value `raw.value(...)` hands it,
        // NOT a `Map<Object?, Object?>?`: passing an `Object?` into a
        // `Map<Object?, Object?>?` parameter is a compile error in real usage.
        expect(
          allKinds,
          contains('HeaderProps? headerPropsFrom(Object? value)'),
        );
        expect(
          allKinds,
          isNot(
            contains(
              'HeaderProps? headerPropsFrom(Map<Object?, Object?>? map)',
            ),
          ),
          reason:
              'the single-nested sub-decoder must not keep the map-typed '
              'parameter: raw.value returns Object?, so the call site cannot '
              'compile against it',
        );
        // Runtime-safe: unwrap (a resolved binding may wrap the object), and
        // return null unless the unwrapped value IS a map.
        expect(
          allKinds,
          contains(
            'if (ComponentProps.unwrap(value) case final '
            'Map<Object?, Object?> map)',
          ),
          reason:
              'the sub-decoder must unwrap the value and null out anything '
              'that is not a Map<Object?, Object?> before reading fields',
        );
        expect(allKinds, contains("ComponentProps.asString(map['title'])"));
        expect(allKinds, contains("ComponentProps.asNumber(map['span'])"));
        expect(allKinds, contains('HeaderProps('));
      },
    );

    test('a nested enum field reads through <EnumType>.fromJson over the '
        'asString static', () {
      final String source = emitter.emitComponent(
        PropsModel(
          componentName: 'Panel',
          componentClassName: 'PanelComponent',
          componentBaseName: r'$PanelComponent',
          propsClassName: 'PanelProps',
          builderName: '',
          fields: <PropFieldEntry>[
            PropFieldEntry(
              name: 'header',
              kind: PropFieldKind.nestedProps,
              required: false,
              nullable: true,
              nested: PropsModel(
                componentName: 'PanelHeader',
                componentClassName: 'PanelHeaderComponent',
                componentBaseName: r'$PanelHeaderComponent',
                propsClassName: 'PanelHeaderProps',
                builderName: '',
                fields: <PropFieldEntry>[
                  PropFieldEntry(
                    name: 'align',
                    kind: PropFieldKind.enumerated,
                    required: false,
                    nullable: true,
                    enumTypeName: 'TextAlign',
                    enumWireValues: const <String>['left', 'right'],
                    enumMemberNames: const <String>['left', 'right'],
                  ),
                ],
              ),
            ),
          ],
        ),
      );
      expect(
        source,
        contains(
          "align: TextAlign.fromJson(ComponentProps.asString(map['align'])),",
        ),
        reason:
            'the nested sub-decoder must call the hand-written enum '
            "class's fromJson over the asString static",
      );
      expect(source, isNot(contains('enum ')));
      expect(source, isNot(contains('Choice')));
      expect(source, isNot(contains('fromString')));
    });

    test(
      'arrayOfNestedProps tolerates a nullable list (null in, const [] out)',
      () {
        // raw.list already gives an empty list when absent, so the decoder
        // passes the sub-decoder's result straight; here the sub-decoder itself
        // must not invent a non-null marker type.
        final String table = emit(happyLibrary, 'TableComponent');
        expect(table, contains('List<TableTab> tableTabListFrom'));
        expect(table, contains('for (final Object? item in items)'));
      },
    );
  });

  group('nested required non-nullable enums decode before falling back', () {
    late final String ledger;

    setUpAll(() {
      ledger = emit(kindsLibrary, 'LedgerComponent');
    });

    test('the arrayOfNestedProps sub-decoder decodes the wire value first '
        '(A2UIGEN_ISSUE #1)', () {
      expect(
        ledger,
        contains(
          'currency: BadgeTone.fromJson('
          "ComponentProps.asString(map['currency'])) ?? BadgeTone.info,",
        ),
        reason:
            'the generated *ListFrom sub-decoder must call the enum '
            "class's fromJson over the raw wire string; hardcoding the "
            'first declared member silently drops the wire value',
      );
    });

    test('the nestedProps sub-decoder decodes the wire value first '
        '(A2UIGEN_ISSUE #1)', () {
      // The Defect 2 shape: the sub-decoder takes the `Object?` value
      // `raw.value('balance')` returns, so the recipe below reads its fields
      // from the validated map binding.
      expect(ledger, contains('balancePropsFrom(Object? value)'));
      expect(
        ledger,
        isNot(contains('balancePropsFrom(Map<Object?, Object?>? ')),
        reason: 'the single-nested sub-decoder takes the raw value, not a map',
      );
      expect(
        ledger,
        contains(
          'currency: BadgeTone.fromJson('
          "ComponentProps.asString(map['currency'])) ?? BadgeTone.info,",
        ),
        reason:
            'the generated *From sub-decoder must decode the wire value '
            'first; the first declared member is only the fallback',
      );
    });

    test('an unknown wire value still falls back to the first member', () {
      // The fallback arm must survive: `?? BadgeTone.info` stays the release
      // path for a missing or unknown wire value.
      expect(ledger, contains('?? BadgeTone.info'));
    });
  });

  group('number list recipes (A2UIGEN_ISSUE #3)', () {
    late final String component;
    late final String args;

    setUpAll(() {
      final PropsModel model = PropsModel(
        componentName: 'Sparkline',
        propsClassName: 'SparklineProps',
        componentClassName: 'SparklineComponent',
        componentBaseName: r'$SparklineComponent',
        builderName: '',
        fields: <PropFieldEntry>[
          PropFieldEntry(
            name: 'values',
            kind: PropFieldKind.numberList,
            required: true,
            nullable: false,
          ),
          PropFieldEntry(
            name: 'levels',
            kind: PropFieldKind.numberList,
            required: false,
            nullable: true,
            isInteger: true,
          ),
          PropFieldEntry(
            name: 'series',
            kind: PropFieldKind.numberList,
            required: false,
            nullable: true,
            isDouble: true,
          ),
        ],
      );
      component = emitter.emitComponent(model);
      args = emitter.emitFunction(
        FunctionModel(
          functionName: 'spark',
          argsClassName: 'SparkArgs',
          functionClassName: 'SparkFunction',
          functionBaseName: r'$SparkFunction',
          bodyName: 'call',
          bodyReturnType: 'Object?',
          fields: <PropFieldEntry>[
            PropFieldEntry(
              name: 'values',
              kind: PropFieldKind.numberList,
              required: true,
              nullable: false,
            ),
            PropFieldEntry(
              name: 'levels',
              kind: PropFieldKind.numberList,
              required: false,
              nullable: true,
              isInteger: true,
            ),
          ],
          returnType: A2uiReturnType.any,
        ),
      );
    });

    test('the field type carries the declared element spelling', () {
      expect(component, contains('List<num> get values;'));
      expect(component, contains('List<int>? get levels;'));
      expect(component, contains('List<double>? get series;'));
    });

    test('List<num> decodes through asNumber over the raw list', () {
      expect(
        component,
        contains(
          "values: raw.list('values')"
          '.map(ComponentProps.asNumber).whereType<num>().toList(),',
        ),
      );
    });

    test('List<int> rounds each decoded element', () {
      // `levels` is `List<int>?` with no default, so the read is presence-aware
      // (A2UIGEN_ISSUE #3); the element recipe is the pinned part here: each
      // element unwrapped through `asNumber`, filtered to `num`, rounded.
      _expectPresenceAwareList(
        _readOf(component, 'levels'),
        probe: "raw.value('levels')",
        decode: <String>[
          "raw.list('levels')",
          '.map(ComponentProps.asNumber)',
          '.whereType<num>()',
          '.map((num n) => n.round())',
          '.toList()',
        ],
        reason:
            'an absent levels key decodes to null, a present list — empty '
            'included — decodes to [] with every element rounded to an int',
      );
    });

    test('List<double> coerces each decoded element', () {
      // `series` is `List<double>?` with no default: presence-aware (issue #3),
      // and the present arm coerces each element to a double.
      _expectPresenceAwareList(
        _readOf(component, 'series'),
        probe: "raw.value('series')",
        decode: <String>[
          "raw.list('series')",
          '.map(ComponentProps.asNumber)',
          '.whereType<num>()',
          '.map((num n) => n.toDouble())',
          '.toList()',
        ],
        reason:
            'an absent series key decodes to null, a present list — empty '
            'included — decodes to [] with every element a double',
      );
    });

    test('the raw-map (args) decoder reads through raw.list', () {
      // The required non-nullable arg keeps the plain list read.
      expect(
        args,
        contains(
          "values: raw.list('values')"
          '.whereType<num>().toList(),',
        ),
      );
      // The optional `List<int>?` arg is presence-aware over the RAW MAP entry
      // (issue #3): absent / explicit null => null, a present list — including
      // the empty one — decodes through `raw.list`, which the generated
      // `_a2uiListFrom` helper backs. The args route has no `asNumber` static.
      _expectPresenceAwareList(
        _readOf(args, 'levels'),
        probe: "raw['levels']",
        decode: <String>[
          "raw.list('levels')",
          '.whereType<num>()',
          '.map((num n) => n.round())',
          '.toList()',
        ],
        reason:
            'an absent levels argument decodes to null; a present one rounds '
            'each element to an int',
      );
    });
  });

  group('requiredness and fallbacks', () {
    late final String strict;

    setUpAll(() {
      strict = emit(kindsLibrary, 'StrictComponent');
    });

    test('required non-nullable scalars fall back to the zero value', () {
      // A required non-nullable field cannot receive null, so the decoder
      // applies `?? <zero>`.
      expect(strict, contains("title: raw.string('title') ?? '',"));
      expect(strict, contains("count: raw.number('count') ?? 0,"));
      expect(strict, contains("visible: raw.boolean('visible') ?? false,"));
    });

    test('required scalars with a default fall back to the default', () {
      expect(strict, contains("variant: raw.string('variant') ?? 'body',"));
    });

    test('a required enum with a default falls back through fromJson', () {
      // The `''` zero value is wrong for a typed field: the fallback maps the
      // wire default through the enum's decode half.
      expect(
        strict,
        contains(
          "tone: BadgeTone.fromJson(raw.string('tone')) ?? "
          "BadgeTone.fromJson('warn'),",
        ),
        reason: 'default-mapped fallback: ?? <EnumType>.fromJson(<wire>)',
      );
      expect(strict, isNot(contains("tone: raw.string('tone') ?? 'warn'")));
      expect(strict, isNot(contains("tone: ''")));
    });

    test('a required enum without a default decodes FIRST, then falls back '
        'to the first member', () {
      expect(
        strict,
        contains(
          "side: BadgeTone.fromJson(raw.string('side')) ?? BadgeTone.info,",
        ),
        reason:
            'the wire value must drive the decode; the first declared '
            'member is only the fallback when the wire value is missing '
            'or unknown (A2UIGEN_ISSUE #1)',
      );
      expect(strict, isNot(contains("side: BadgeTone.info,\n")));
      expect(strict, isNot(contains("side: ''")));
    });

    test('required nullable fields are read without a fallback', () {
      // Null is a legal value, so the read is passed straight.
      final String allKinds = emit(kindsLibrary, 'AllKindsComponent');
      expect(allKinds, isNot(contains("raw.string('text') ??")));
      expect(allKinds, isNot(contains("raw.number('ratio') ??")));
      expect(allKinds, isNot(contains("raw.boolean('enabled') ??")));
    });

    test('optional fields are read without a fallback', () {
      // The defaultValue is the *schema's* (emitted as `default`), not a
      // decoder fallback — the builder reads `props.striped ?? false` itself.
      final String table = emit(happyLibrary, 'TableComponent');
      expect(table, contains("striped: raw.boolean('striped'),"));
      expect(table, isNot(contains("raw.boolean('striped') ?? false")));
    });
  });

  group(r'the $-base emission', () {
    test(r'a leaf $-base drops buildChild and forwards three arguments to the '
        'static build method', () {
      final String table = emit(happyLibrary, 'TableComponent');
      expect(
        table,
        contains(r'class $TableComponent extends ComponentImplementation'),
        reason:
            'the generated base carries the schema in super() '
            'and declares the static const ComponentSpec spec carrier the '
            'catalog lists',
      );
      expect(table, contains(r'$TableComponent() : super('));
      expect(
        table,
        isNot(contains(r'const $TableComponent() : super(')),
        reason:
            'DECIDED: Schema.fromMap is a non-const extension-type '
            r'constructor, so the $-base has a non-const constructor',
      );
      // DECIDED: the `$`-base ALSO declares the const spec carrier the
      // catalog lists, because the non-const constructor means no instance
      // can sit in a const annotation.
      expect(
        table,
        contains('static const ComponentSpec spec = ComponentSpec('),
        reason:
            r'catalog entries are `static const` spec fields: '
            r'the `$`-base declares the const carrier the impl class inherits',
      );
      expect(
        RegExp(
          r'static const ComponentSpec spec = ComponentSpec\(\s*'
          r"'Table',\s*<String, Object\?>\{",
        ).hasMatch(table),
        isTrue,
        reason:
            'the carrier carries the contract name as its first positional '
            'argument (the @A2uiGenComponent name, never derived from the class) '
            'and the raw schema map as a const Map<String, Object?> literal — '
            'NOT a Schema (Schema.fromMap is non-const, so it could never sit '
            'in a const field). The emitter breaks the entries onto lines at '
            '4-space indent; pin the shape semantically.',
      );
      // name/schema come from the GENERATED api, not a hand-written variable.
      expect(table, contains('name: tableComponentApi.name'));
      expect(table, contains('schema: tableComponentApi.schema'));
      expect(table, isNot(contains('ChildWidgetBuilder buildChild')));
      // The renderer still calls the builder with 4 args; the base drops
      // the 4th as `Object? _`.
      expect(table, contains('Object? _) =>'));
      // TableProps has a writable (query), but the decoder reads the value
      // through the scalar accessor, so it takes no BuildContext and the base
      // forwards only the raw props.
      expect(
        table,
        contains(
          'TableComponent.build(\n'
          '          context,\n'
          '          A2uiGenNode(node),\n'
          '          tablePropsFrom(raw),\n'
          '        )',
        ),
      );
    });

    test(r'a child-bearing $-base keeps buildChild and forwards four', () {
      final String card = emit(happyLibrary, 'CardComponent');
      expect(card, contains('ChildWidgetBuilder buildChild) =>'));
      expect(
        card,
        contains(
          'CardComponent.build(\n'
          '          context,\n'
          '          A2uiGenNode(node),\n'
          '          cardPropsFrom(raw),\n'
          '          buildChild,\n'
          '        )',
        ),
      );
      // The child-bearing base carries the same const spec carrier (with its
      // own allowedParents metadata).
      expect(
        card,
        contains('static const ComponentSpec spec = ComponentSpec('),
        reason:
            r'every component `$`-base declares the const carrier, not '
            r'just leaf bases',
      );
      expect(
        card,
        contains('allowedParents: <String>[\'Row\']'),
        reason:
            'the carrier carries the component metadata beside the schema '
            'map (DECIDED marker shape: name + schemaMap + metadata)',
      );
    });

    test('a writable component forwards only the raw props to the decoder', () {
      final String allKinds = emit(kindsLibrary, 'AllKindsComponent');
      expect(allKinds, contains('allKindsPropsFrom(raw),'));
    });
  });

  group('catalog registry emission', () {
    CatalogModel tableCatalog() => CatalogModel(
      catalogId: 'table-catalog',
      instructions: 'Emit Table components.',
      definitionClassName: 'TableCatalogDefinition',
      components: <PropsModel>[read(happyLibrary, 'TableComponent')],
    );

    test('emits the final <catalog>Components registry list of impl-class '
        'instances', () {
      final String source = emitter.emitCatalog(tableCatalog());
      expect(
        source,
        contains(
          'final List<ComponentImplementation> a2uiTableCatalogComponents =',
        ),
        reason:
            'DECIDED: Schema.fromMap is non-const, so the registry is '
            'final and instantiates the impl classes',
      );
      expect(
        source,
        isNot(
          contains(
            'const List<ComponentImplementation> a2uiTableCatalogComponents =',
          ),
        ),
        reason:
            'the registry must NOT be const: the impl classes carry a '
            'non-const ComponentApi (Schema.fromMap is a non-const '
            'extension-type constructor)',
      );
      expect(
        source,
        contains('<ComponentImplementation>[TableComponent()]'),
        reason:
            'the registry instantiates the impl class '
            'directly in the list literal',
      );
      expect(source, contains('TableComponent()'));
    });

    test('emits the CatalogImplementation composition with the definition '
        'class and copied fields', () {
      final String source = emitter.emitCatalog(tableCatalog());
      expect(source, contains('CatalogImplementation tableCatalogFrom('));
      expect(source, contains('TableCatalogDefinition definition'));
      expect(
        source,
        contains('List<ComponentImplementation> components,'),
        reason:
            'DECIDED: the registries are final, so tableCatalogFrom '
            'takes components as a REQUIRED parameter (no default)',
      );
      expect(
        source,
        isNot(contains('List<ComponentImplementation> components = ')),
        reason: 'a final registry cannot be a parameter default',
      );
      expect(
        source,
        contains('List<FunctionImplementation> functions,'),
        reason:
            'DECIDED: the registries are final, so tableCatalogFrom '
            'takes functions as a REQUIRED parameter (no default)',
      );
      expect(
        source,
        isNot(contains('List<FunctionImplementation> functions = ')),
        reason: 'a final registry cannot be a parameter default',
      );
      expect(source, contains('id: definition.id'));
      expect(source, contains('components: components'));
      expect(source, contains('protocolVersion: definition.protocolVersion'));
      expect(source, contains('title: definition.title'));
      expect(source, contains('description: definition.description'));
      expect(source, contains('instructions: definition.instructions'));
    });

    test('the composition carries the Weight catalog definition so the '
        'schema markers resolve', () {
      // The weight property's catalogDefRef resolves against the catalog's
      // definitions: the emitted Catalog must inline lastCatalogDefinitions.
      final String source = emitter.emitCatalog(tableCatalog());
      expect(source, contains('definitions: <String, Object?>{'));
      expect(source, contains("'Weight': <String, Object?>{"));
      expect(
        source,
        contains("'type': 'number'"),
        reason:
            'the Weight definition is {"type": "number", "description": '
            '...} (catalog.g.dart 1364-1368)',
      );
    });

    test('a two-component catalog registers both impls in order', () {
      final String source = emitter.emitCatalog(
        CatalogModel(
          catalogId: 'table-catalog',
          instructions: 'Emit Table and Card components.',
          definitionClassName: 'TableCatalogDefinition',
          components: <PropsModel>[
            read(happyLibrary, 'TableComponent'),
            read(happyLibrary, 'CardComponent'),
          ],
        ),
      );
      final int table = source.indexOf('TableComponent()');
      final int card = source.indexOf('CardComponent()');
      expect(table, greaterThanOrEqualTo(0));
      expect(card, greaterThan(table));
    });

    // -------------------------------------------------------------------------
    // Catalog definitions are the UNION over every registered component (Step 3
    // gate). `emitCatalog` builds the `definitions:` literal from ONE SchemaEmitter
    // run, so a def only a NON-FIRST component records (the `@call` whitelist def
    // the example Button will carry) never reaches the generated composition, and
    // the `catalogDefRef` the component's own spec publishes dangles.
    // `catalog_json_export._buildDocument` already merges defs per component; the
    // Dart codegen must do the same.
    // -------------------------------------------------------------------------

    /// A leaf component model with the single field [field] (plus the weight
    /// property every component carries implicitly).
    PropsModel oneFieldModel(String name, PropFieldEntry field) => PropsModel(
      componentName: name,
      propsClassName: '${name}Props',
      componentClassName: '${name}Component',
      componentBaseName: '\$${name}Component',
      builderName: '',
      allowedChildren: const <String>[],
      fields: <PropFieldEntry>[field],
    );

    /// The args schema the whitelist fixture's `AlertFunction.spec` carries —
    /// deliberately a shape `SchemaEmitter.emitArgs` would never produce for the
    /// model below, so the emitted def can only have come from the spec.
    const Map<String, Object?> kAlertArgsSchema = <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'text': <String, Object?>{
          'type': 'string',
          'description': 'The message to show',
        },
      },
      'required': <Object?>['text'],
      'unevaluatedProperties': false,
    };

    /// The `@call`-whitelisted prop: `calls:` + `contract: CallContract.callOnly`,
    /// the Step 1/2 surface the Step 3 demo prop rides.
    PropFieldEntry whitelistedField() => PropFieldEntry(
      name: 'command',
      kind: PropFieldKind.any,
      required: false,
      nullable: true,
      description: 'An optional whitelisted command call',
      calls: const <FunctionSpec>[FunctionSpec('alert', kAlertArgsSchema)],
      contract: CallContract.callOnly,
    );

    /// The `definitions:` map the [source] composition emits, parsed back out of
    /// the Dart literal into the map VALUE the generated `CatalogImplementation`
    /// receives. Assertions are then about content, not the emitter's spelling:
    /// re-breaking the literal can neither hide a missing def nor fake a present
    /// one.
    ///
    /// `CodeEmitter.emitCatalog` writes exactly one `definitions: <map literal>,`
    /// argument, last in the `CatalogImplementation` call; the reader below walks
    /// the literal and skips string contents, so a description carrying a brace
    /// cannot throw the scan off. Anything other than a closed map literal fails.
    Map<String, Object?> emittedDefinitions(String source) {
      const String needle = 'definitions: ';
      final int found = source.indexOf(needle);
      expect(
        found,
        greaterThanOrEqualTo(0),
        reason: 'the catalog composition emits no "definitions:" argument:\n'
            '$source',
      );
      expect(
        source.indexOf(needle, found + needle.length),
        -1,
        reason: 'the catalog composition emits more than one "definitions:" '
            'argument; the helper pins a single one',
      );
      final int open = source.indexOf('{', found + needle.length);
      expect(
        open,
        greaterThan(found),
        reason: 'the "definitions:" argument is not a map literal:\n'
            '${source.substring(found)}',
      );
      final _LiteralReader reader = _LiteralReader(source.substring(open));
      final Object? value = reader.value();
      expect(
        value,
        isA<Map<String, Object?>>(),
        reason: 'the "definitions:" argument is not a map literal: '
            '${reader.remaining}',
      );
      expect(
        reader.remaining.trim(),
        startsWith(','),
        reason: 'the "definitions:" map literal is not closed where the '
            'composition expects it: "${reader.remaining}"',
      );
      return value! as Map<String, Object?>;
    }

    test('a def recorded by a NON-FIRST component still reaches the '
        'generated catalog definitions', () {
      // The bug: `emitCatalog` folds `catalog.components.first`'s defs only.
      final String source = emitter.emitCatalog(
        CatalogModel(
          catalogId: 'multi-def-catalog',
          instructions: 'Emit Panel and Command components.',
          definitionClassName: 'MultiDefCatalogDefinition',
          components: <PropsModel>[
            // First: no def beyond Weight.
            read(functionLibrary, 'PanelComponent'),
            // Second: the call-whitelist prop, whose def only ITS SchemaEmitter
            // run records.
            oneFieldModel('Command', whitelistedField()),
          ],
        ),
      );

      // The Command component's own published spec carries the pointer; that is
      // the marker the catalog definitions must resolve.
      final SchemaEmitter schema = SchemaEmitter();
      final Map<String, Object?> commandSchema = schema.emit(
        oneFieldModel('Command', whitelistedField()),
      );
      final Map<String, Object?> properties =
          commandSchema['properties']! as Map<String, Object?>;
      final Map<String, Object?> commandProperty =
          properties['command']! as Map<String, Object?>;
      final Object? marker = commandProperty['catalogDefRef'];
      expect(
        marker,
        isA<String>(),
        reason:
            'the calls:+callOnly prop must emit a catalogDefRef marker (Step '
            '1/2 contract), got ${commandProperty.keys}',
      );
      final String ref = marker! as String;
      expect(ref, startsWith(r'#/$defs/'));
      final String defName = ref.substring(r'#/$defs/'.length);

      // Weight — the FIRST component's def — is there today; the second
      // component's def is what this test is about.
      expect(source, contains('definitions: <String, Object?>{'));
      expect(source, contains("'Weight': <String, Object?>{"));

      // The map the generated CatalogImplementation actually receives.
      final Map<String, Object?> definitions = emittedDefinitions(source);

      expect(
        definitions.keys,
        contains('Weight'),
        reason: 'the first component\'s Weight def must survive the merge',
      );
      expect(
        definitions,
        contains(defName),
        reason:
            'the generated catalog definitions must include the def the '
            'NON-FIRST component records, otherwise the '
            '"$ref" pointer its own spec publishes dangles. '
            'Emitted definitions: ${definitions.keys.toList()}',
      );

      // And not just the key: the def body is the whitelist oneOf over the
      // whitelisted call, so the agent-facing contract is intact.
      final Map<String, Object?> definition =
          definitions[defName]! as Map<String, Object?>;
      final List<Object?> oneOf = definition['oneOf']! as List<Object?>;
      expect(oneOf, hasLength(1), reason: 'exactly the alert call is listed');
      final Map<String, Object?> entry =
          oneOf.single! as Map<String, Object?>;
      expect(entry['additionalProperties'], isFalse);
      final Map<String, Object?> entryProperties =
          entry['properties']! as Map<String, Object?>;
      expect(
        (entryProperties['@call']! as Map<String, Object?>)['const'],
        'alert',
      );
      expect(entryProperties['args'], kAlertArgsSchema);
    });

    test('the first component\'s own defs are unchanged by the merge (control)',
        () {
      // Positive control: a single-component catalog keeps exactly the defs it
      // records today (Weight only) — the merge must not invent entries.
      final String source = emitter.emitCatalog(
        CatalogModel(
          catalogId: 'table-catalog',
          instructions: 'Emit Table components.',
          definitionClassName: 'TableCatalogDefinition',
          components: <PropsModel>[read(happyLibrary, 'TableComponent')],
        ),
      );
      expect(source, contains("'Weight': <String, Object?>{"));
      final Map<String, Object?> definitions = emittedDefinitions(source);
      expect(
        definitions.keys.toList(),
        <String>['Weight'],
        reason:
            'a single-component catalog records no def beyond Weight; the '
            'merge must not invent entries',
      );
    });

    test('a def shared by two components is recorded once, and both '
        'components\' defs land', () {
      // The merge is a union, not a concatenation: two components carrying the
      // same (contract + calls) whitelist share one $defs entry (Step 2 dedup),
      // while a component with a DIFFERENT whitelist adds its own.
      final String source = emitter.emitCatalog(
        CatalogModel(
          catalogId: 'dedup-catalog',
          instructions: 'Emit two whitelisted components.',
          definitionClassName: 'DedupCatalogDefinition',
          components: <PropsModel>[
            oneFieldModel('Alpha', whitelistedField()),
            oneFieldModel('Beta', whitelistedField()),
          ],
        ),
      );
      // The def name is whatever the emitter chose (Step 1/2 deliberately leave it
      // unpinned); read it off the marker the SECOND component's run records.
      final SchemaEmitter schema = SchemaEmitter();
      schema.emit(oneFieldModel('Alpha', whitelistedField()));
      final Map<String, Object?> betaSchema = schema.emit(
        oneFieldModel('Beta', whitelistedField()),
      );
      final Map<String, Object?> betaProperties =
          betaSchema['properties']! as Map<String, Object?>;
      final Map<String, Object?> betaCommand =
          betaProperties['command']! as Map<String, Object?>;
      final String defRef = betaCommand['catalogDefRef']! as String;
      expect(
        defRef,
        startsWith(r'#/$defs/'),
        reason: 'the whitelist prop publishes a catalog-local pointer: $defRef',
      );
      final String defName = defRef.substring(r'#/$defs/'.length);
      final Map<String, Object?> definitions = emittedDefinitions(source);
      expect(
        definitions.keys.where((String key) => key == defName).length,
        1,
        reason: 'the shared whitelist def appears exactly once',
      );
      expect(definitions, contains('Weight'));
      expect(definitions, contains(defName));
    });
  });

  group('writable decoder', () {
    test('no writer helper is emitted for a writable component', () {
      final Set<String> emitted = <String>{};
      final String first = emit(
        kindsLibrary,
        'AllKindsComponent',
        emitted: emitted,
      );
      // The decoder reads the bound value directly; no helper, no context.
      expect(first, isNot(contains('_a2uiWriterFor(')));
      expect(
        first,
        contains('AllKindsProps allKindsPropsFrom(ComponentProps raw)'),
      );
      expect(emitted, isNot(contains('writer')));
    });

    test('the writable field is passed a writer closure built from '
        'raw.writable', () {
      // Alongside the value read, the decoder passes `onWrite<Pascal>` so the
      // generated concrete can write a new value back through the SDK's
      // `WritableBinding.set`.
      final String first = emit(kindsLibrary, 'AllKindsComponent');
      expect(first, contains("query: raw.string('query'),"));
      expect(
        first,
        contains(
          "onWriteQuery: raw.writable('query') == null ? null : "
          "(String? value) => raw.writable('query')!.set(value),",
        ),
      );
    });

    test('a component without writables never emits the helper', () {
      final String card = emit(happyLibrary, 'CardComponent');
      expect(card, isNot(contains('_a2uiWriterFor')));
      // No writable → no BuildContext parameter on the decoder.
      expect(card, contains('CardProps cardPropsFrom(ComponentProps raw)'));
      // ...and no writer closure anywhere.
      expect(card, isNot(contains('raw.writable(')));
      expect(card, isNot(contains('onWrite')));
    });

    test('a writable enum decodes through fromJson and writes the wire value '
        'back (A2UIGEN_ISSUE #4)', () {
      final String picker = emit(kindsLibrary, 'RangePickerComponent');
      // The generated mixin contract: getter, setter, capability.
      expect(picker, contains('TextAlign? get range;'));
      expect(picker, contains('set range(TextAlign? value);'));
      expect(picker, contains('bool get canWriteRange;'));
      // The read decodes the bound wire string through the enum's fromJson.
      expect(
        picker,
        contains("range: TextAlign.fromJson(raw.string('range')),"),
      );
      // The writer coerces back: the data model holds the enum's wire
      // STRING, never the enum object, so the closure maps through toJson.
      expect(
        picker,
        contains(
          "onWriteRange: raw.writable('range') == null ? null : "
          "(TextAlign? value) => raw.writable('range')!.set(value?.toJson()),",
        ),
      );
    });
  });

  group('end-to-end: PropsGenerator.generateLibrary', () {
    late final String generated;

    setUpAll(() {
      generated = PropsGenerator().generateLibrary(happyLibrary);
    });

    test('emits the whole Table artifact set', () {
      expect(generated, contains('final ComponentApi tableComponentApi ='));
      expect(
        generated,
        contains(
          "'commonTypesRef': 'common_types.json#/\\\$defs/DynamicStringList'",
        ),
      );
      // Decoder with the per-kind recipes.
      expect(
        generated,
        contains('TableProps tablePropsFrom(ComponentProps raw)'),
      );
      expect(
        generated,
        contains("columns: raw.list('columns').whereType<String>().toList()"),
      );
      expect(generated, contains("striped: raw.boolean('striped'),"));
      expect(generated, contains("query: raw.string('query'),"));
      // The writable field also gets its writer closure.
      expect(
        generated,
        contains(
          "onWriteQuery: raw.writable('query') == null ? null : "
          "(String? value) => raw.writable('query')!.set(value),",
        ),
      );
      expect(
        generated,
        contains("align: TextAlign.fromJson(raw.string('align'))"),
      );
      // The enum is hand-written: nothing is generated for it.
      expect(generated, isNot(contains('TableAlignChoice')));
      expect(generated, isNot(contains('Choice')));
      expect(generated, isNot(contains('fromString')));
      // The nested array-of-object sub-decoder.
      expect(generated, contains('List<TableTab> tableTabListFrom('));
      // The 3-param leaf $-base. buildChild-dropping is scoped to the Table
      // $-base region: Card's $-base *does* take buildChild (next test).
      expect(generated, contains(r'class $TableComponent '));
      expect(
        generated,
        contains(r'class $TableComponent extends ComponentImplementation'),
        reason:
            r'the `$`-base declares the static const ComponentSpec '
            'spec carrier the catalog lists',
      );
      expect(generated, contains('name: tableComponentApi.name'));
      // DECIDED: the whole-library path emits the const spec carrier too.
      expect(
        generated,
        contains('static const ComponentSpec spec = ComponentSpec('),
        reason:
            r'catalog entries are `static const` spec fields: '
            r'the generated `$`-base declares the carrier the catalog lists',
      );
      final int adapterStart = generated.indexOf(r'class $TableComponent ');
      expect(adapterStart, greaterThanOrEqualTo(0));
      final int cardAdapterStart = generated.indexOf(r'class $CardComponent ');
      final int nextTopLevel = cardAdapterStart == -1
          ? generated.length
          : (cardAdapterStart > adapterStart
                ? cardAdapterStart
                : generated.length);
      final String tableAdapterRegion = generated.substring(
        adapterStart,
        nextTopLevel,
      );
      expect(
        tableAdapterRegion,
        isNot(contains('ChildWidgetBuilder buildChild) =>')),
        reason:
            r'the Table $-base is a leaf: no buildChild parameter; the '
            r'Card $-base keeps its own (next test)',
      );
    });

    test('emits the catalog registry and composition', () {
      expect(
        generated,
        contains(
          'final List<ComponentImplementation> a2uiTableCatalogComponents =',
        ),
      );
      expect(generated, contains('CatalogImplementation tableCatalogFrom('));
      expect(generated, contains('TableCatalogDefinition definition'));
      expect(
        generated,
        contains('List<ComponentImplementation> components,'),
        reason:
            'DECIDED: the registries are final, so tableCatalogFrom '
            'takes components as a REQUIRED parameter (no default)',
      );
      expect(
        generated,
        isNot(contains('List<ComponentImplementation> components = ')),
        reason: 'a final registry cannot be a parameter default',
      );
      expect(
        generated,
        contains('List<FunctionImplementation> functions,'),
        reason:
            'DECIDED: the registries are final, so tableCatalogFrom '
            'takes functions as a REQUIRED parameter (no default)',
      );
      expect(
        generated,
        isNot(contains('List<FunctionImplementation> functions = ')),
        reason: 'a final registry cannot be a parameter default',
      );
      expect(generated, contains("'Weight': <String, Object?>{"));
    });

    test('emits the child-bearing Card with buildChild', () {
      expect(generated, contains('final ComponentApi cardComponentApi ='));
      expect(generated, contains(r'class $CardComponent '));
      expect(
        generated,
        contains(r'class $CardComponent extends ComponentImplementation'),
        reason:
            r'the `$`-base declares the static const ComponentSpec '
            'spec carrier the catalog lists',
      );
      expect(generated, contains('ChildWidgetBuilder buildChild) =>'));
      expect(generated, contains("children: raw.children('children'),"));
      expect(
        RegExp(
          r'static const ComponentSpec spec = ComponentSpec\(\s*'
          r"'Card',\s*<String, Object\?>\{",
        ).hasMatch(generated),
        isTrue,
        reason:
            'the child-bearing base carries its own const carrier, with the '
            "@A2uiGenComponent name as the carrier's first positional argument",
      );
    });

    test(
      'the catalog registry only lists the components the annotation names',
      () {
        // The Card impl class is emitted but not registered.
        final int start = generated.indexOf('a2uiTableCatalogComponents');
        final int end = generated.indexOf(']', start);
        final String registry = generated.substring(start, end);
        expect(registry, contains('TableComponent()'));
        expect(registry, isNot(contains('CardComponent()')));
      },
    );

    test('a catalog naming an unknown component fails the build', () {
      expect(
        () async {
          final LibraryElement library = await _resolveHost('''
$_kCoreEnums
$_kSdkStandInsComponentRoute

@A2uiGenCatalog(
  id: 'broken',
  instructions: 'x',
  components: [MissingComponent.spec],
)
class BrokenCatalogDefinition {}
''', 'package:my_app/lib/broken_catalog.dart');
          PropsGenerator().generateLibrary(library);
        },
        throwsA(
          predicate(
            (Object e) => e.toString().contains('MissingComponent'),
            'names the missing component',
          ),
        ),
      );
    });
  });

  group('emitFunction: args decoder recipes per PropFieldKind', () {
    // The function decoder reads the RAW `Map<String, Object?>` — not a
    // `ComponentProps` — so every recipe differs from the component decoder's
    // (assumptions flagged in NOTES):
    //   string    → `raw['k'] as String?`          (required form)
    //   number    → `raw['k'] as num?`             (string analogue)
    //   boolean   → `raw['k'] as bool?`
    //   stringList→ `raw.list('k').whereType<String>().toList()`
    //               a private top-level `List<Object?> _a2uiListFrom(Object?)`
    //               helper backs it, deduped under 'list' like 'writer')
    //   enum      → `<Enum>.fromJson(raw['k'] as String?)`
    //   nested    → `<camel>From(raw['k'])`
    //   array-nested → `<camel>ListFrom(raw.list('k'))` (component analogue)
    late final String allKinds;

    setUpAll(() {
      allKinds = emitFn(functionLibrary, 'AllKindsFunction');
    });

    test('the decoder is <camel>ArgsFrom over a raw map returning the args '
        'class', () {
      expect(
        allKinds,
        contains('AllKindsArgs allKindsArgsFrom(Map<String, Object?> raw)'),
        reason:
            'the decoder signature the contract spells: '
            '<ArgsClass> <camel>ArgsFrom(Map<String, Object?> raw) — camel of '
            'the function name, like the component decoder\'s camel of the '
            'component name',
      );
      expect(allKinds, contains('return _AllKindsArgs('));
      expect(
        allKinds,
        contains('class _AllKindsArgs implements AllKindsArgs {'),
        reason:
            'the decoder constructs the GENERATED concrete: the user '
            'args class is abstract (the `with _\$<Args>` shape), so the '
            'part file supplies the mixin contract and its storage — the '
            'component decoder\'s rule',
      );
    });

    test('string / number / boolean cast the raw entry', () {
      // All three are required *nullable*: the cast is passed straight.
      expect(allKinds, contains("text: raw['text'] as String?,"));
      expect(allKinds, contains("ratio: raw['ratio'] as num?,"));
      expect(allKinds, contains("enabled: raw['enabled'] as bool?,"));
    });

    test('stringList reads through raw.list filtered to Strings', () {
      // Against a raw map `list` cannot be a ComponentProps method, so the
      // generator emits a private helper of the same name (see the helper
      // test); the CALL spelling is what the tests pin.
      expect(
        allKinds,
        contains("tags: raw.list('tags').whereType<String>().toList(),"),
      );
    });

    test(
      'the raw-map list helper is emitted and dedups under the emitted set',
      () {
        expect(
          allKinds,
          contains('List<Object?> _a2uiListFrom(Object? value)'),
          reason:
              'raw.list(k) needs a generated backing helper: a raw map has '
              'no list method (assumption — see NOTES)',
        );
        final Set<String> emitted = <String>{};
        emitFn(functionLibrary, 'AllKindsFunction', emitted: emitted);
        expect(emitted, contains('list'));
        final String second = emitFn(
          functionLibrary,
          'AllKindsFunction',
          emitted: emitted,
        );
        expect(
          second,
          isNot(contains('List<Object?> _a2uiListFrom(Object? value) {')),
          reason: 'the helper is emitted once per emitted set, like the writer',
        );
        expect(second, contains("raw.list('tags')"));
      },
    );

    test('enumerated reads through the hand-written enum class fromJson over '
        'the raw cast', () {
      expect(
        allKinds,
        contains("align: TextAlign.fromJson(raw['align'] as String?),"),
        reason:
            'the enum recipe: <Enum>.fromJson(...) — the raw-map analogue '
            'of the component recipe\'s raw.string(k)',
      );
      expect(allKinds, isNot(contains('enum ')));
      expect(allKinds, isNot(contains('Choice')));
    });

    test('nestedProps decodes one object map through a generated sub-decoder', () {
      // The sub-decoder reuses the component nested recipe verbatim — the same
      // helper the component decoder generates, deduped across the part file.
      // The args route reads the raw map entry (`raw['header']`, an `Object?`),
      // so the same Defect 2 signature applies: the parameter is `Object?`.
      expect(allKinds, contains("header: headerPropsFrom(raw['header']),"));
      expect(allKinds, contains('HeaderProps? headerPropsFrom(Object? value)'));
      expect(
        allKinds,
        isNot(
          contains('HeaderProps? headerPropsFrom(Map<Object?, Object?>? map)'),
        ),
        reason:
            'the args route passes raw["header"] (Object?) straight in, so '
            'a map-typed parameter would not compile',
      );
      expect(
        allKinds,
        contains(
          'if (ComponentProps.unwrap(value) case final '
          'Map<Object?, Object?> map)',
        ),
      );
      expect(allKinds, contains("ComponentProps.asString(map['title'])"));
      expect(allKinds, contains("ComponentProps.asNumber(map['span'])"));
      expect(allKinds, contains('HeaderProps('));
    });

    test('the array-of-nested-props decoder contract is unchanged by the '
        'Object? signature (Defect 2 scope)', () {
      // The list route reads through `raw.list(...)` / the generated list
      // helper, whose `List<Object?> items` parameter is already correct:
      // Defect 2 must not widen it to `Object?`.
      expect(
        allKinds,
        contains('List<HeaderProps> headerPropsListFrom(List<Object?> items)'),
      );
      expect(
        allKinds,
        isNot(contains('headerPropsListFrom(Object? ')),
        reason: 'the list sub-decoder keeps its List<Object?> contract',
      );
    });

    test('arrayOfNestedProps reads via the generated list sub-decoder over '
        'raw.list', () {
      expect(
        allKinds,
        contains("tabs: headerPropsListFrom(raw.list('tabs')),"),
      );
      expect(
        allKinds,
        contains('List<HeaderProps> headerPropsListFrom(List<Object?> items)'),
      );
      expect(allKinds, contains('for (final Object? item in items)'));
    });
  });

  group('emitFunction: requiredness and fallbacks', () {
    late final String strict;

    setUpAll(() {
      strict = emitFn(functionLibrary, 'StrictFunction');
    });

    test('required non-nullable scalars fall back to the zero value', () {
      // Same rule as the component decoder: the cast gets `?? <zero>`. An
      // `int` field rounds the wire `num` first, so the read matches its
      // declared type.
      expect(strict, contains("title: raw['title'] as String? ?? '',"));
      expect(
        strict,
        contains(
          "count: (raw['count'] is num ? (raw['count'] as num).round() : null) ?? 0,",
        ),
      );
      expect(strict, contains("visible: raw['visible'] as bool? ?? false,"));
    });

    test('required scalars with a default fall back to the default', () {
      expect(strict, contains("variant: raw['variant'] as String? ?? 'body',"));
    });

    test('a required enum with a default falls back through fromJson', () {
      expect(
        strict,
        contains(
          "tone: BadgeTone.fromJson(raw['tone'] as String?) ?? "
          "BadgeTone.fromJson('warn'),",
        ),
        reason:
            'default-mapped fallback: ?? <EnumType>.fromJson(<wire>) — '
            'the component decoder\'s rule transplanted onto the raw cast',
      );
      expect(strict, isNot(contains("tone: raw['tone'] as String? ?? 'warn'")));
    });

    test('a required enum without a default decodes FIRST, then falls back '
        'to the first member', () {
      expect(
        strict,
        contains(
          "side: BadgeTone.fromJson(raw['side'] as String?) ?? "
          'BadgeTone.info,',
        ),
        reason:
            'the wire value must drive the decode; the first declared '
            'member is only the fallback (A2UIGEN_ISSUE #1)',
      );
      expect(strict, isNot(contains('side: BadgeTone.info,\n')));
    });

    test(
      'required nullable and optional fields are read without a fallback',
      () {
        final String allKinds = emitFn(functionLibrary, 'AllKindsFunction');
        expect(allKinds, isNot(contains("raw['text'] as String? ??")));
        expect(allKinds, isNot(contains("raw['ratio'] as num? ??")));
        expect(allKinds, isNot(contains("raw['enabled'] as bool? ??")));
      },
    );
  });

  group('emitFunction: FunctionApi literal', () {
    test('declares the generated FunctionApi named <camel>FunctionApi', () {
      final String source = emitFn(functionLibrary, 'FormatPriceFunction');
      expect(
        source,
        contains('final FunctionApi formatPriceFunctionApi = FunctionApi('),
      );
      expect(source, contains("name: 'formatPrice',"));
      expect(source, contains('returnType: A2uiReturnType.string,'));
      expect(
        source,
        contains("description: 'Formats an amount as currency.',"),
      );
    });

    test('inlines the emitArgs marker map into argumentSchema: '
        'Schema.fromMap', () {
      final String source = emitFn(functionLibrary, 'FormatPriceFunction');
      expect(source, contains('argumentSchema: Schema.fromMap('));
      expect(
        source,
        contains(
          "'commonTypesRef': 'common_types.json#/\\\$defs/DynamicNumber'",
        ),
        reason:
            'value is a num: its DynamicNumber marker must sit in the '
            'inlined args schema',
      );
      expect(
        source,
        contains("'unevaluatedProperties': false"),
        reason:
            'the args form closes with unevaluatedProperties — it must '
            'survive into the inlined map',
      );
      expect(
        source,
        isNot(contains("'catalogDefRef'")),
        reason:
            'an args schema carries no weight marker: nothing for the '
            'catalogDefRef to be',
      );
      expect(
        source,
        isNot(contains("'component'")),
        reason: 'no component discriminator in the args schema',
      );
    });

    test('omits allowedCallers and requiresUserActivation when the '
        'annotation declares neither', () {
      final String source = emitFn(functionLibrary, 'BareFunction');
      expect(source, contains('final FunctionApi bareFunctionApi ='));
      expect(source, isNot(contains('allowedCallers:')));
      expect(source, isNot(contains('requiresUserActivation:')));
      expect(
        source,
        contains('returnType: A2uiReturnType.object,'),
        reason:
            'the annotation omits returnType; the Object? body infers '
            'object and the key still emits',
      );
    });

    test(
      'emits allowedCallers and requiresUserActivation verbatim when set',
      () {
        final String source = emitFn(functionLibrary, 'OpenUrlFunction');
        expect(source, contains('returnType: A2uiReturnType.void_,'));
        expect(
          source,
          contains('allowedCallers: AllowedCallers.agentOnly,'),
          reason:
              'the enum constant is spelled as declared (omit-by-default: '
              'set means verbatim)',
        );
        expect(source, contains('requiresUserActivation: true,'));
      },
    );

    test('spells the SDK enum literals and never references the host class '
        'constants', () {
      // The annotation surface types the @A2uiGenFunction arguments with the SDK
      // enums, so the part writes the enum literal directly (the old
      // host-declared static const indirection caused
      // conflicting_static_and_instance against FunctionImplementation's
      // instance returnType).
      final String source = emitFn(functionLibrary, 'OpenUrlFunction');
      expect(source, contains('returnType: A2uiReturnType.void_,'));
      expect(
        source,
        contains('allowedCallers: AllowedCallers.agentOnly,'),
        reason:
            'the FunctionApi/FunctionSpec literals spell the SDK enum '
            'member the fixture declares, typed by the host a2ui_core import',
      );
      expect(
        source,
        isNot(contains('OpenUrlFunction.returnType')),
        reason:
            'the emitted function chunk must not reference a '
            'host-declared returnType constant',
      );
      expect(
        source,
        isNot(contains('OpenUrlFunction.allowedCallers')),
        reason:
            'the emitted function chunk must not reference a '
            'host-declared allowedCallers constant',
      );
    });

    test('a function without caller options still spells the SDK enum '
        'literal bare', () {
      final String source = emitFn(functionLibrary, 'BareFunction');
      expect(source, contains('returnType: A2uiReturnType.object,'));
      expect(
        source,
        isNot(contains('BareFunction.returnType')),
        reason:
            'omit-by-default does not reintroduce the host-constant '
            'indirection',
      );
      expect(
        source,
        isNot(contains('BareFunction.allowedCallers')),
        reason:
            'omit-by-default does not reintroduce the host-constant '
            'indirection',
      );
    });
  });

  group(r'emitFunction: the $-base', () {
    test(r'declares class $<Pascal>Function extends FunctionImplementation '
        'declaring the FunctionSpec carrier, forwarding the generated api', () {
      final String source = emitFn(functionLibrary, 'FormatPriceFunction');
      expect(
        source,
        contains(r'class $FormatPriceFunction extends FunctionImplementation'),
        reason:
            'the generated base carries the schema in super() '
            'and declares the static const FunctionSpec spec carrier the '
            'catalog lists',
      );
      expect(source, contains(r'$FormatPriceFunction() : super('));
      expect(
        source,
        isNot(contains(r'const $FormatPriceFunction() : super(')),
        reason:
            'DECIDED: Schema.fromMap is a non-const extension-type '
            r'constructor, so the $-base has a non-const constructor',
      );
      expect(source, contains('formatPriceFunctionApi.name'));
      expect(source, contains('formatPriceFunctionApi.argumentSchema'));
      expect(
        source,
        contains('formatPriceFunctionApi.returnType'),
        reason: 'returnType is forwarded from the generated api',
      );
      expect(source, contains('formatPriceFunctionApi.description'));
      // DECIDED: the function `$`-base ALSO declares the const spec carrier
      // the catalog lists.
      expect(
        source,
        contains('static const FunctionSpec spec = FunctionSpec('),
        reason:
            r'catalog entries are `static const` spec fields: '
            r'the function `$`-base declares the const carrier the impl class '
            r'inherits',
      );
      expect(
        RegExp(
          r'static const FunctionSpec spec = FunctionSpec\(\s*'
          r"'formatPrice',\s*<String, Object\?>\{",
        ).hasMatch(source),
        isTrue,
        reason:
            'the carrier carries the contract name as its first positional '
            'argument (the @A2uiGenFunction name, never derived from the class) '
            'and the raw args schema map as a const Map<String, Object?> '
            'literal — NOT a Schema (Schema.fromMap is non-const, so it could '
            'never sit in a const field). The emitter breaks the arguments onto '
            'lines at 4-space indent; pin the shape semantically.',
      );
    });

    test('a value function forwards execute to the static call method and '
        'returns its value', () {
      final String source = emitFn(functionLibrary, 'FormatPriceFunction');
      expect(
        source,
        contains('return FormatPriceFunction.call('),
        reason:
            'the value-vs-void split: a value call is forwarded in a '
            '`return` expression',
      );
      expect(
        source,
        isNot(contains('return null;')),
        reason: 'a value function returns the call result, not null',
      );
    });

    test('a void function forwards execute as a statement and returns null', () {
      // A void `call` cannot ride a return from an Object? signature, so the
      // forward is a statement and the execute body ends with `return null;`.
      final String source = emitFn(functionLibrary, 'OpenUrlFunction');
      expect(source, contains('returnType: A2uiReturnType.void_,'));
      expect(
        source,
        contains('OpenUrlFunction.call(openUrlArgsFrom(args), context);'),
        reason: 'the void forward is a statement, not a returned expression',
      );
      // The void split does not exempt the base from the const carrier: a void
      // function is still a catalog entry.
      expect(
        source,
        contains('static const FunctionSpec spec = FunctionSpec('),
        reason: r'the void function `$`-base declares the const carrier too',
      );
      expect(
        RegExp(
          r'static const FunctionSpec spec = FunctionSpec\(\s*'
          r"'openUrl',\s*<String, Object\?>\{",
        ).hasMatch(source),
        isTrue,
        reason:
            "the void carrier carries the @A2uiGenFunction name and the raw "
            "args schema map, exactly like a value function's carrier",
      );
      expect(
        source,
        isNot(contains('return OpenUrlFunction.call(')),
        reason: 'returning a value from a void call is illegal',
      );
      // Pin the `return null;` *within* the execute body only: the chunk also
      // carries helpers and sub-decoders whose bodies legitimately contain
      // `return null;`.
      final int executeStart = source.indexOf('Object? execute(');
      expect(executeStart, greaterThanOrEqualTo(0));
      // The execute body ends at the method's closing brace: the first
      // line-start `  }` after the forward.
      final int forward = source.indexOf(
        'OpenUrlFunction.call(openUrlArgsFrom(args), context);',
      );
      final int executeEnd = source.indexOf('\n  }', forward);
      expect(executeEnd, greaterThan(forward));
      expect(
        source.substring(executeStart, executeEnd),
        contains('return null;'),
        reason: 'the void execute returns null after the statement forward',
      );
    });

    test('execute decodes the raw map into the typed record and forwards to '
        'the static call method', () {
      final String source = emitFn(functionLibrary, 'FormatPriceFunction');
      expect(
        source,
        contains('Object? execute('),
        reason:
            'the SDK execute shape (catalog.dart:218): the override '
            'must declare the optional CancellationSignal parameter — a '
            'two-parameter override is narrower than the base',
      );
      expect(
        source,
        contains('CancellationSignal? cancellationSignal,'),
        reason:
            'the optional third parameter is declared and dropped (the '
            'generated forwarder never cancels)',
      );
      expect(
        source,
        contains('formatPriceArgsFrom(args)'),
        reason:
            'execute decodes first (the generated execute decodes '
            'the raw map into the typed record, reusing the decoder '
            'recipes)...',
      );
      expect(
        source,
        contains(
          'FormatPriceFunction.call(formatPriceArgsFrom(args), '
          'context)',
        ),
        reason:
            '...then forwards to the hand-written static call method '
            'with the typed record and the DataContext',
      );
    });

    test('a writable args field fails the build naming the class', () {
      // The writable kind needs the ComponentProps/BuildContext writer
      // machinery the function route does not carry, so such an args class
      // must fail loudly (assumption — see NOTES).
      expect(
        () async {
          final LibraryElement library = await _resolveFunctionHost('''
$_kCoreEnums
$_kSdkStandInsComponentRoute

@A2uiGenProps()
abstract class QueryArgs({
  @A2uiGenWritable() String? query,
}) with _\$QueryArgs;

mixin _\$QueryArgs {
  String? get query;
  set query(String? value);
  bool get canWriteQuery;
}

@A2uiGenFunction('runQuery')
class RunQueryFunction extends \$RunQueryFunction {  const RunQueryFunction();

  static Object call(QueryArgs args, DataContext context) =>
      throw UnimplementedError();
}
''', 'package:my_app/lib/query_args.dart');
          emitter.emitFunction(readFn(library, 'RunQueryFunction'));
        },
        throwsA(
          predicate(
            (Object e) => e.toString().contains('QueryArgs'),
            'names the offending class',
          ),
        ),
      );
    });
  });

  group('catalog registry emission with functions', () {
    CatalogModel panelCatalog({List<FunctionModel> functions = const []}) =>
        CatalogModel(
          catalogId: 'panel-catalog',
          instructions: 'Emit Panel components.',
          definitionClassName: 'PanelCatalogDefinition',
          components: <PropsModel>[read(functionLibrary, 'PanelComponent')],
          functions: functions,
        );

    test('emits the a2ui<Base>Functions registry list and registers the '
        'impls', () {
      final String source = emitter.emitCatalog(
        panelCatalog(
          functions: <FunctionModel>[
            readFn(functionLibrary, 'FormatPriceFunction'),
          ],
        ),
      );
      expect(
        source,
        contains(
          'final List<FunctionImplementation> a2uiPanelCatalogFunctions =',
        ),
        reason:
            'the registry list name the contract spells: '
            'a2ui<Base>Functions (same base as a2ui<Base>Components), final '
            '(DECIDED: Schema.fromMap is non-const) and instantiating the '
            'impl classes',
      );
      expect(
        source,
        isNot(
          contains(
            'const List<FunctionImplementation> a2uiPanelCatalogFunctions =',
          ),
        ),
        reason:
            'the functions registry must NOT be const: the impl classes '
            'carry a non-const FunctionApi (Schema.fromMap is a non-const '
            'extension-type constructor)',
      );
      expect(
        source,
        contains('<FunctionImplementation>[FormatPriceFunction()]'),
        reason:
            'the registry instantiates the impl class '
            'directly in the list literal',
      );
      expect(source, contains('FormatPriceFunction()'));
    });

    test('the composition takes required components/functions parameters and '
        'passes functions: into CatalogImplementation', () {
      final String source = emitter.emitCatalog(
        panelCatalog(
          functions: <FunctionModel>[
            readFn(functionLibrary, 'FormatPriceFunction'),
          ],
        ),
      );
      expect(source, contains('CatalogImplementation panelCatalogFrom('));
      expect(
        source,
        contains('List<ComponentImplementation> components,'),
        reason:
            'DECIDED: the registries are final, so the composition takes '
            'components as a REQUIRED parameter beside the functions '
            'parameter (no default)',
      );
      expect(
        source,
        isNot(contains('List<ComponentImplementation> components = ')),
        reason: 'a final registry cannot be a parameter default',
      );
      expect(
        source,
        contains('List<FunctionImplementation> functions,'),
        reason:
            'the composition signature gains the required functions '
            'parameter beside components: (DECIDED: no defaults — the '
            'registries are final)',
      );
      expect(
        source,
        isNot(contains('List<FunctionImplementation> functions = ')),
        reason: 'a final registry cannot be a parameter default',
      );
      expect(source, contains('functions: functions'));
      expect(source, contains('components: components'));
      expect(source, contains("'Weight': <String, Object?>{"));
    });

    test(
      'a catalog with no functions still passes an empty functions list',
      () {
        final String source = emitter.emitCatalog(panelCatalog());
        expect(
          source,
          contains('functions: functions,'),
          reason:
              'the empty-list case: CatalogImplementation always receives '
              'functions: (the generated tableCatalogFrom currently omits it — '
              'the function route fixes that), so an empty catalog passes the '
              'empty registry. NOTE: the composition takes a REQUIRED '
              'functions parameter (DECIDED: the registries are final, so no '
              'default), so the CatalogImplementation call may instead pass '
              '`functions: functions` (the required parameter, pinned by the '
              'test above); the EMPTY registry itself is pinned next.',
        );
        expect(
          source,
          contains(
            'final List<FunctionImplementation> a2uiPanelCatalogFunctions =',
          ),
          reason:
              'the empty registry list is still emitted (the app wires the '
              'registry by a uniform name)',
        );
        expect(
          source,
          isNot(contains('FormatPriceFunction()')),
          reason: 'no functions registered: the list stays empty',
        );
      },
    );
  });

  // ===========================================================================
  // Codegen asserts from declared constraints: the decoder emits real Dart
  // `assert`s for the constraints the schema declares (minItems / enum /
  // required+non-nullable), and the `validate:` opt-out drops the assert
  // entirely — the decoder keeps today's `?? default` / zero-value fallback.
  // The flag is Dart-only: the emitted schema map is IDENTICAL whether
  // validation is on or off.
  //
  // Pinned emission shape (the documented example is the style contract): the
  // read moves into a local named after the field, the assert sits between the
  // reads and the `return`, and the message is `'<component>.<field>: ...'`.
  // The enum case's variable naming is not spelled out, so those pins are
  // substring-pinned; the message text is pinned exactly, including the
  // singular `'item'` for n == 1.
  //
  // Model surface assumed: `PropFieldEntry.validate` (`bool`, the RESOLVED
  // tri-state field → component → enabled) and `PropsModel.validate` (`bool?`,
  // the raw component-level flag). The emitter consumes the RESOLVED value:
  // either `false` suppresses that field's checks.
  // ===========================================================================

  /// The validation annotation set: the published shapes with `A2uiGenComponent`
  /// and `A2uiGenProp` replaced by the `validate`-carrying stand-ins (the shared
  /// constants live in `synthetic_library.dart`). These fixtures register the
  /// canonical file as [kValidateCarryingAnnotationStandIns] — see
  /// [resolveValidateHostWithCanonicalAnnotations].
  const String kValidateAnnotations = '';

  /// The validated-Table fixture: one field per emitted check; the component
  /// validates (no `validate:` → enabled).
  const String kValidatedTable =
      '''
$kValidateAnnotations
$_kSdkStandIns
$_kTextAlignEnum

@A2uiGenProps()
abstract class TableProps({
  @A2uiGenProp(description: 'Column headers', minItems: 1)
  required final List<String> columns,
  final TextAlign? align,
  required final String caption,
}) with _\$TableProps;

mixin _\$TableProps {
  List<String> get columns;
  TextAlign? get align;
  String get caption;
}

@A2uiGenComponent('Table', allowedChildren: [])
class TableComponent extends \$TableComponent {
  const TableComponent();

  static Widget build(BuildContext context, A2uiGenNode node, TableProps props) =>
      throw UnimplementedError();
}
''';

  /// The same Table with `validate: false` on the component: no assert at all.
  const String kTableComponentOff =
      '''
$kValidateAnnotations
$_kSdkStandIns
$_kTextAlignEnum

@A2uiGenProps()
abstract class TableProps({
  @A2uiGenProp(description: 'Column headers', minItems: 1)
  required final List<String> columns,
  final TextAlign? align,
  required final String caption,
}) with _\$TableProps;

mixin _\$TableProps {
  List<String> get columns;
  TextAlign? get align;
  String get caption;
}

@A2uiGenComponent('Table', allowedChildren: [], validate: false)
class TableComponent extends \$TableComponent {
  const TableComponent();

  static Widget build(BuildContext context, A2uiGenNode node, TableProps props) =>
      throw UnimplementedError();
}
''';

  /// The Table with `columns` opting out at the field level while the
  /// component validates (the field-wins-over-component example).
  const String kTableFieldOff =
      '''
$kValidateAnnotations
$_kSdkStandIns
$_kTextAlignEnum

@A2uiGenProps()
abstract class TableProps({
  @A2uiGenProp(description: 'Column headers', minItems: 1, validate: false)
  required final List<String> columns,
  final TextAlign? align,
  required final String caption,
}) with _\$TableProps;

mixin _\$TableProps {
  List<String> get columns;
  TextAlign? get align;
  String get caption;
}

@A2uiGenComponent('Table', allowedChildren: [])
class TableComponent extends \$TableComponent {
  const TableComponent();

  static Widget build(BuildContext context, A2uiGenNode node, TableProps props) =>
      throw UnimplementedError();
}
''';

  /// The Table with the component opting out while `columns` explicitly asks
  /// for validation: per "either false suppresses", the field's asserts STAY
  /// suppressed.
  const String kTableFieldTrueComponentFalse =
      '''
$kValidateAnnotations
$_kSdkStandIns
$_kTextAlignEnum

@A2uiGenProps()
abstract class TableProps({
  @A2uiGenProp(description: 'Column headers', minItems: 1, validate: true)
  required final List<String> columns,
  final TextAlign? align,
  required final String caption,
}) with _\$TableProps;

mixin _\$TableProps {
  List<String> get columns;
  TextAlign? get align;
  String get caption;
}

@A2uiGenComponent('Table', allowedChildren: [], validate: false)
class TableComponent extends \$TableComponent {
  const TableComponent();

  static Widget build(BuildContext context, A2uiGenNode node, TableProps props) =>
      throw UnimplementedError();
}
''';

  /// The required-enum fixture: `tone` is required + non-nullable with a wire
  /// default, so the assert fires when the wire value decodes to null.
  const String kRequiredEnum =
      '''
$kValidateAnnotations
$_kSdkStandIns
$_kBadgeToneEnum

@A2uiGenProps()
abstract class BadgeProps({
  @A2uiGenProp(defaultValue: 'warn') required final BadgeTone tone,
}) with _\$BadgeProps;

mixin _\$BadgeProps {
  BadgeTone get tone;
}

@A2uiGenComponent('Badge', allowedChildren: [])
class BadgeComponent extends \$BadgeComponent {
  const BadgeComponent();

  static Widget build(BuildContext context, A2uiGenNode node, BadgeProps props) =>
      throw UnimplementedError();
}
''';

  group('codegen asserts from declared constraints', () {
    late final LibraryElement validatedTable;
    late final LibraryElement tableOff;
    late final LibraryElement tableFieldOff;
    late final LibraryElement tableFieldTrueComponentFalse;
    late final LibraryElement requiredEnum;

    setUpAll(() async {
      validatedTable = await _resolveValidateHost(
        kValidatedTable,
        'package:my_app/lib/validated_table.dart',
      );
      tableOff = await _resolveValidateHost(
        kTableComponentOff,
        'package:my_app/lib/table_off.dart',
      );
      tableFieldOff = await _resolveValidateHost(
        kTableFieldOff,
        'package:my_app/lib/table_field_off.dart',
      );
      tableFieldTrueComponentFalse = await _resolveValidateHost(
        kTableFieldTrueComponentFalse,
        'package:my_app/lib/table_field_true_component_false.dart',
      );
      requiredEnum = await _resolveValidateHost(
        kRequiredEnum,
        'package:my_app/lib/required_enum.dart',
      );
    });

    /// The generated chunk for the Table fixture in [library].
    String emitTable(LibraryElement library) => emit(library, 'TableComponent');

    test('a minItems field gets an assert with the pinned message', () {
      // The documented verbatim style; the singular 'item' for n == 1 is part
      // of the pin. Both the local-variable and inline-recipe spellings are
      // accepted.
      final String table = emitTable(validatedTable);
      expect(
        table,
        contains(
          "assert(columns.length >= 1, 'Table.columns: expected at "
          "least 1 item')",
        ),
        reason: 'the documented example line, verbatim',
      );
      expect(
        table,
        anyOf(
          contains("assert(columns.length >= 1,"),
          contains(
            "assert(raw.list('columns').whereType<String>().toList()"
            ".length >= 1,",
          ),
        ),
        reason: 'the check rides the field read (local or inline)',
      );
    });

    test('an enum field decodes through fromJson and hard-fails an unknown '
        'wire value with the pinned message', () {
      // Substring-pinned: the check line's content, not the local's name or
      // indentation. The message spells the field's raw read (the wire value),
      // not the decoded enum.
      //
      // П11: the unknown-enum check is a release-safe `throw FormatException`,
      // NOT an `assert` — an assert is stripped in release, so an unknown
      // present wire value would silently decode to null. The message text is
      // unchanged.
      final String table = emitTable(validatedTable);
      expect(
        table,
        contains("TextAlign.fromJson(raw.string('align'))"),
        reason: 'the enum still decodes through the hand-written fromJson',
      );
      expect(
        table,
        contains(_enumHardFail('Table.align', 'alignWire', 'TextAlign')),
        reason: 'the unknown-wire check is a release-safe throw, not an assert',
      );
      expect(
        table,
        isNot(contains(_enumAssertCheck('TextAlign'))),
        reason: 'the enum unknown-value check must not ride an assert',
      );
      expect(
        table,
        contains("alignWire != 'null'"),
        reason: 'the check still fires only on a PRESENT-but-unknown wire '
            'value; an absent one stays null',
      );
    });

    test('a required non-nullable Dynamic scalar carries no presence assert', () {
      // `caption` is a required String, which emits the DynamicString union:
      // it may bind a not-yet-set path, so the unwrapped value is legitimately
      // null and the codegen presence assert is dropped (the schema validates
      // presence). The release-mode fallback stays.
      final String table = emitTable(validatedTable);
      expect(
        table,
        contains("raw.string('caption') ?? ''"),
        reason: 'the release-mode fallback is unchanged',
      );
      expect(
        table,
        isNot(contains("assert(raw.string('caption') != null,")),
        reason: 'a binding-capable scalar carries no presence assert',
      );
    });

    test('validate: false at the component level emits no check at all', () {
      // false means emit NO check at all — the decoder keeps today's
      // `?? default` / zero-value fallback.
      final String table = emitTable(tableOff);
      expect(table, isNot(contains('assert(')));
      // П11: suppression must survive the hard-fail switch too — the enum check
      // is gone entirely, not re-emitted as a throw.
      expect(
        table,
        isNot(contains(_enumHardFail('Table.align', 'alignWire', 'TextAlign'))),
        reason: 'an opted-out component emits no enum hard fail either',
      );
      expect(table, isNot(contains('is not a TextAlign value')));
      // The fallbacks are still there (the release path carries them).
      expect(
        table,
        contains("raw.list('columns').whereType<String>().toList()"),
      );
      expect(table, contains("raw.string('caption') ?? ''"));
    });

    test(
      'validate: false at the field level drops only that field\'s check',
      () {
        // Field-level false overrides a component that validates.
        final String table = emitTable(tableFieldOff);
        expect(
          table,
          isNot(contains('Table.columns')),
          reason: 'the opted-out field carries no check',
        );
        expect(
          table,
          contains(_enumHardFail('Table.align', 'alignWire', 'TextAlign')),
          reason: 'the other validated fields keep their checks — the enum '
              'one as a release-safe throw (П11)',
        );
      },
    );

    test('field-level true does NOT re-enable checks under a component that '
        'opted out', () {
      // "Either false suppresses": component false + field true stays
      // SUPPRESSED.
      final String table = emitTable(tableFieldTrueComponentFalse);
      expect(table, isNot(contains('assert(')));
      expect(table, isNot(contains('is not a TextAlign value')));
    });

    test(
      'an unknown tone wire value hard-fails the enum decode through the '
      'fromJson fallback',
      () {
        // The enum check on the fallback spelling
        // (`BadgeTone.fromJson(raw.string('tone')) ?? BadgeTone.fromJson('warn')`):
        // the wire value that decodes to null must HARD-FAIL — П11 switches the
        // pinned shape from the `assert(...)` (stripped in release, where an
        // unknown value silently became null/fallback) to a release-safe
        // `throw FormatException`. Same message, same wire local.
        final String badge = emit(requiredEnum, 'BadgeComponent');
        expect(
          badge,
          contains(
            "BadgeTone.fromJson(raw.string('tone')) ?? "
            "BadgeTone.fromJson('warn')",
          ),
          reason:
              'the raw wire read is decoded first; the wire default is '
              'the release fallback',
        );
        expect(
          badge,
          contains(_enumWireMessage('Badge.tone', 'toneWire', 'BadgeTone')),
          reason: 'the message text is unchanged — only the failing vehicle '
              'switches from assert to throw',
        );
        expect(
          badge,
          contains(_enumHardFail('Badge.tone', 'toneWire', 'BadgeTone')),
          reason: 'the unknown-wire check throws — it must survive release',
        );
        expect(
          badge,
          isNot(contains(_enumAssertCheck('BadgeTone'))),
          reason: 'the enum unknown-value check must not ride an assert',
        );
        expect(
          badge,
          contains("toneWire == 'null'"),
          reason: 'a missing wire value still takes the presence spelling; '
              'only a present-but-unknown value is "not a BadgeTone value"',
        );
      },
    );

    test(
      'the emitted schema map is identical whether validation is on or off',
      () {
        // The flag is Dart-only ergonomics — never emitted into the schema.
        Map<String, Object?> schemaOf(LibraryElement library) {
          final SchemaEmitter schemaEmitter = SchemaEmitter();
          return schemaEmitter.emit(read(library, 'TableComponent'));
        }

        final Map<String, Object?> on = schemaOf(validatedTable);
        final Map<String, Object?> off = schemaOf(tableOff);
        final Map<String, Object?> fieldOff = schemaOf(tableFieldOff);
        expect(
          off,
          equals(on),
          reason: 'validate: false must not touch the agent-facing contract',
        );
        expect(
          fieldOff,
          equals(on),
          reason: 'the field-level flag is Dart-only too',
        );
        // Sanity: the map is the Table schema the goldens pin (no validate
        // keyword anywhere).
        expect(on['required'], <Object?>['component', 'columns', 'caption']);
        expect(
          on.keys,
          isNot(contains('validate')),
          reason: 'the Dart-only flag never reaches the schema map',
        );
      },
    );
  });

  // ===========================================================================
  // The generated `_$Props` mixin: `emitComponent` emits a `mixin _$<Props>`
  // with one abstract getter per field, a `copyWith` that constructs the
  // GENERATED `_​<Props>` (so it cannot recurse), field-wise `==`/`hashCode`,
  // and a `toString`. Nested classes each get their own mixin. `copyWith` is
  // SKIPPED (with a comment) for a class carrying a `@A2uiGenWritable()` field;
  // `==`/`hashCode` compare `List` fields by identity and the generated doc
  // comment records that.
  // ===========================================================================

  group(r'the generated _$Props mixin', () {
    // The mixin fixtures are primary-constructor shaped with an inline
    // `mixin _$<Name>` stand-in for the emitter's part output. The stand-ins
    // are declared WITHOUT `toJson` (the reader's part-file route supplies it)
    // and with ABSTRACT getters (the classes are never instantiated).
    const String kMixinTable =
        '''
$_kCoreEnums
$_kSdkStandInsComponentRoute
$_kTextAlignEnum

@A2uiGenProps()
abstract class TableProps({
  @A2uiGenProp(description: 'Column headers') required final List<String> columns,
  @A2uiGenProp(defaultValue: false) final bool? striped,
  final TextAlign? align,
}) with _\$TableProps;

mixin _\$TableProps {
  List<String> get columns;
  bool? get striped;
  TextAlign? get align;
}

@A2uiGenComponent('Table', allowedChildren: [])
class TableComponent extends \$TableComponent {
  const TableComponent();

  static Widget build(BuildContext context, A2uiGenNode node, TableProps props) =>
      throw UnimplementedError();
}
''';

    const String kMixinNested =
        '''
$_kCoreEnums
$_kSdkStandInsComponentRoute

@A2uiGenProps()
abstract class CardProps({
  @A2uiGenProp(description: 'Heading') required final String? title,
  final List<CardTab>? tabs,
}) with _\$CardProps;

mixin _\$CardProps {
  String? get title;
  List<CardTab>? get tabs;
}

@A2uiGenProps()
abstract class CardTab({
  required final String label,
  @A2uiGenProp(defaultValue: 1) final int? span,
}) with _\$CardTab;

mixin _\$CardTab {
  String get label;
  int? get span;
}

@A2uiGenComponent('Card', allowedChildren: [])
class CardComponent extends \$CardComponent {
  const CardComponent();

  static Widget build(BuildContext context, A2uiGenNode node, CardProps props) =>
      throw UnimplementedError();
}
''';

    const String kMixinWritable =
        '''
$_kCoreEnums
$_kSdkStandInsComponentRoute

@A2uiGenProps()
abstract class QueryProps({
  @A2uiGenWritable() String? query,
  @A2uiGenProp(description: 'Label') final String? label,
}) with _\$QueryProps;

mixin _\$QueryProps {
  String? get query;
  set query(String? value);
  bool get canWriteQuery;
  String? get label;
}

@A2uiGenComponent('Query', allowedChildren: [])
class QueryComponent extends \$QueryComponent {
  const QueryComponent();

  static Widget build(BuildContext context, A2uiGenNode node, QueryProps props) =>
      throw UnimplementedError();
}
''';

    late final LibraryElement mixinTable;
    late final LibraryElement mixinNested;
    late final LibraryElement mixinWritable;

    setUpAll(() async {
      mixinTable = await _resolveHost(
        kMixinTable,
        'package:my_app/lib/mixin_table.dart',
      );
      mixinNested = await _resolveHost(
        kMixinNested,
        'package:my_app/lib/mixin_nested.dart',
      );
      mixinWritable = await _resolveHost(
        kMixinWritable,
        'package:my_app/lib/mixin_writable.dart',
      );
    });

    test('the mixin is emitted with one abstract getter per field', () {
      final String chunk = emit(mixinTable, 'TableComponent');
      expect(chunk, contains(r'mixin _$TableProps {'));
      expect(chunk, contains('List<String> get columns;'));
      expect(chunk, contains('bool? get striped;'));
      expect(chunk, contains('TextAlign? get align;'));
    });

    test('copyWith constructs the generated concrete class, not the user '
        'class', () {
      final String chunk = emit(mixinTable, 'TableComponent');
      expect(
        chunk,
        contains('TableProps copyWith({'),
        reason:
            'the copyWith signature: named nullable parameters, the '
            'user class as return type',
      );
      expect(
        chunk,
        contains('_TableProps('),
        reason: 'the body constructs the GENERATED _TableProps',
      );
      expect(
        chunk,
        isNot(contains('=> TableProps(')),
        reason:
            'constructing the user class would recurse through the '
            'mixin contract',
      );
    });

    test('== and hashCode are field-wise', () {
      final String chunk = emit(mixinTable, 'TableComponent');
      expect(chunk, contains('bool operator ==(Object other)'));
      // Field-wise: the runtime-type guard plus one comparison per field.
      expect(chunk, contains('other is _TableProps'));
      expect(chunk, contains('other.columns == columns'));
      expect(chunk, contains('other.striped == striped'));
      expect(chunk, contains('other.align == align'));
      expect(chunk, contains('int get hashCode'));
      // Object.hash() hashes its arguments itself: the field names are passed
      // bare.
      expect(chunk, contains('Object.hash('));
      expect(chunk, contains('columns,'));
      expect(chunk, contains('striped,'));
      expect(chunk, contains('align,'));
      expect(chunk, isNot(contains('.hashCode,')));
    });

    test(r'toString spells <Props>(<field>: $<field>, ...)', () {
      final String chunk = emit(mixinTable, 'TableComponent');
      expect(
        chunk,
        contains(
          r"String toString() => 'TableProps(columns: $columns, "
          r"striped: $striped, align: $align)';",
        ),
      );
    });

    test('the generated concrete class implements the user class with '
        'field-formal storage', () {
      final String chunk = emit(mixinTable, 'TableComponent');
      expect(chunk, contains('class _TableProps implements TableProps {'));
      expect(chunk, contains('const _TableProps({'));
      expect(chunk, contains('required this.columns'));
      expect(chunk, contains('this.striped'));
      expect(chunk, contains('this.align'));
      expect(chunk, contains('@override'));
      expect(chunk, contains('final List<String> columns;'));
    });

    test('a nested props class gets its own mixin', () {
      final String chunk = emit(mixinNested, 'CardComponent');
      expect(chunk, contains(r'mixin _$CardProps {'));
      expect(chunk, contains(r'mixin _$CardTab {'));
      expect(chunk, contains('String get label;'));
      expect(chunk, contains('int? get span;'));
      expect(chunk, contains('class _CardTab implements CardTab {'));
      expect(
        chunk,
        contains(
          r"String toString() => 'CardTab(label: $label, span: $span)';",
        ),
      );
    });

    test('copyWith is skipped with a comment for a class carrying a '
        '@A2uiGenWritable() field', () {
      // The writable closure's identity matters — copying would share or drop
      // the writer.
      final String chunk = emit(mixinWritable, 'QueryComponent');
      expect(chunk, contains(r'mixin _$QueryProps {'));
      expect(chunk, contains('String? get query;'));
      expect(chunk, isNot(contains('copyWith')));
      // The skip is explained in a comment, not silent. The emitter spells the
      // method's name with a zero-width space (U+200B) between the two words
      // so the literal token `copyWith` never appears in the chunk; the regex
      // matches the zwsp separator with `.`.
      expect(
        RegExp(r'//.*copy.With').hasMatch(chunk),
        isTrue,
        reason: 'the skip must be explained in a comment, not silent',
      );
    });

    test('the mixin declares the getter, the setter, and the canWrite '
        'capability for a writable field', () {
      // A `@A2uiGenWritable()` field is a two-way contract: the mixin supplies
      // the abstract getter, the abstract setter, and the `canWrite<Pascal>`
      // capability getter the widget reads to decide whether the control is
      // enabled.
      final String chunk = emit(mixinWritable, 'QueryComponent');
      expect(chunk, contains('String? get query;'));
      expect(chunk, contains('set query(String? value);'));
      expect(chunk, contains('bool get canWriteQuery;'));
      // A non-writable field on the same class keeps the getter-only shape.
      expect(chunk, contains('String? get label;'));
      expect(chunk, isNot(contains('set label(')));
      expect(chunk, isNot(contains('canWriteLabel')));
    });

    test('the concrete class stores a writable field behind a backing field '
        'and an onWrite closure', () {
      final String chunk = emit(mixinWritable, 'QueryComponent');
      // The constructor is NOT const when the class carries a writable: the
      // writer closure is a runtime value.
      expect(chunk, contains('class _QueryProps implements QueryProps {'));
      expect(chunk, isNot(contains('const _QueryProps({')));
      expect(
        chunk,
        contains('_QueryProps({'),
        reason: 'the non-const constructor is emitted',
      );
      // The writable parameter is a plain typed parameter plus its writer
      // closure; the non-writable field keeps the field-formal spelling.
      expect(chunk, contains('String? query'));
      expect(chunk, contains('void Function(String?)? onWriteQuery'));
      expect(chunk, contains('this.label'));
      // The initializer list wires both writable members.
      expect(chunk, contains(': _query = query'));
      expect(chunk, contains('_onWriteQuery = onWriteQuery'));
      // The storage.
      expect(chunk, contains('String? _query;'));
      expect(chunk, contains('final void Function(String?)? _onWriteQuery;'));
      // The getter/setter/capability trio, each overriding the mixin.
      expect(chunk, contains('@override'));
      expect(chunk, contains('String? get query => _query;'));
      expect(chunk, contains('set query(String? value) {'));
      expect(chunk, contains('_query = value;'));
      expect(chunk, contains('_onWriteQuery?.call(value);'));
      expect(
        chunk,
        contains('bool get canWriteQuery => _onWriteQuery != null;'),
      );
    });

    test('a concrete class without writables keeps the const field-formal '
        'shape', () {
      // Positive control: the non-writable route is unchanged.
      final String chunk = emit(mixinTable, 'TableComponent');
      expect(chunk, contains('const _TableProps({'));
      expect(chunk, isNot(contains('_onWrite')));
      expect(chunk, isNot(contains('canWrite')));
    });

    test('the List-identity equality decision is recorded in the generated '
        'doc comment', () {
      final String chunk = emit(mixinTable, 'TableComponent');
      expect(
        RegExp(r'///.*identity').hasMatch(chunk),
        isTrue,
        reason:
            'the doc comment above the mixin (or its ==) records that '
            'List fields compare by identity (freezed behaviour)',
      );
    });
  });

  // ---------------------------------------------------------------------------
  // A2UIGEN_ISSUE #1 (nested numberList), #2 (any pass-through), #3 (optional
  // list nullability). Models are hand-built — the decoders only read the
  // model, so the recipes are pinned without the analyzer.
  // ---------------------------------------------------------------------------

  group('nested numberList recipes (A2UIGEN_ISSUE #1)', () {
    late final String nested;
    late final String listOfNested;

    /// The nested props class carrying the three number-list spellings plus a
    /// required non-nullable `List<num>` (the no-null-fallback case) and a
    /// required non-nullable `List<String>` (the positive control: its recipe
    /// must stay exactly as it is today).
    PropsModel chartModel() => PropsModel(
      componentName: 'Chart',
      propsClassName: 'ChartProps',
      componentClassName: 'ChartComponent',
      componentBaseName: r'$ChartComponent',
      builderName: '',
      fields: <PropFieldEntry>[
        PropFieldEntry(
          name: 'values',
          kind: PropFieldKind.numberList,
          required: false,
          nullable: true,
        ),
        PropFieldEntry(
          name: 'levels',
          kind: PropFieldKind.numberList,
          required: false,
          nullable: true,
          isInteger: true,
        ),
        PropFieldEntry(
          name: 'series',
          kind: PropFieldKind.numberList,
          required: false,
          nullable: true,
          isDouble: true,
        ),
        PropFieldEntry(
          name: 'requiredValues',
          kind: PropFieldKind.numberList,
          required: true,
          nullable: false,
        ),
        PropFieldEntry(
          name: 'requiredLabels',
          kind: PropFieldKind.stringList,
          required: true,
          nullable: false,
        ),
      ],
    );

    PropFieldEntry hostField(PropFieldKind kind) => PropFieldEntry(
      name: kind == PropFieldKind.nestedProps ? 'chart' : 'charts',
      kind: kind,
      required: false,
      nullable: true,
      nested: chartModel(),
    );

    setUpAll(() {
      PropsModel host(PropFieldEntry field) => PropsModel(
        componentName: 'Dashboard',
        propsClassName: 'DashboardProps',
        componentClassName: 'DashboardComponent',
        componentBaseName: r'$DashboardComponent',
        builderName: '',
        fields: <PropFieldEntry>[field],
      );
      nested = emitter.emitComponent(
        host(hostField(PropFieldKind.nestedProps)),
      );
      listOfNested = emitter.emitComponent(
        host(hostField(PropFieldKind.arrayOfNestedProps)),
      );
    });

    test('the sub-decoders are emitted for both host kinds', () {
      expect(
        nested,
        contains('ChartProps? chartPropsFrom(Object? value)'),
        reason:
            'Defect 2: the single-nested sub-decoder takes the value '
            'raw.value(...) returns, so the read the recipes below pin sits '
            'inside the validated-map arm',
      );
      expect(nested, isNot(contains('chartPropsFrom(Map<Object?, Object?>? ')));
      expect(
        listOfNested,
        contains('List<ChartProps> chartPropsListFrom(List<Object?> items)'),
      );
    });

    test('the nestedProps sub-decoder decodes List<num> through asNumber', () {
      _expectStages(
        _readOf(nested, 'values'),
        _numberListStages("ComponentProps.unwrap(map['values'])"),
        reason:
            'the *From sub-decoder must apply the numberList recipe over the '
            'unwrapped item-map entry; today it falls through to the raw '
            "map['values']",
      );
    });

    test('the nestedProps sub-decoder rounds a List<int> element', () {
      _expectStages(
        _readOf(nested, 'levels'),
        _numberListStages(
          "ComponentProps.unwrap(map['levels'])",
          '.map((num n) => n.round())',
        ),
      );
    });

    test('the nestedProps sub-decoder coerces a List<double> element', () {
      _expectStages(
        _readOf(nested, 'series'),
        _numberListStages(
          "ComponentProps.unwrap(map['series'])",
          '.map((num n) => n.toDouble())',
        ),
      );
    });

    test('the arrayOfNestedProps sub-decoder applies the same recipe', () {
      _expectStages(
        _readOf(listOfNested, 'values'),
        _numberListStages("ComponentProps.unwrap(map['values'])"),
        reason:
            'the *ListFrom sub-decoder reads the same item map, so the '
            'numberList recipe must be symmetric with the *From half',
      );
      _expectStages(
        _readOf(listOfNested, 'levels'),
        _numberListStages(
          "ComponentProps.unwrap(map['levels'])",
          '.map((num n) => n.round())',
        ),
      );
    });

    test('a required non-nullable nested numberList gets no null fallback', () {
      final String read = _readOf(nested, 'requiredValues');
      // Same filter chain as the group's other cases (the finite filter
      // included) — the required non-nullable route differs only in carrying no
      // presence guard and no fallback.
      _expectStages(
        read,
        _numberListStages("ComponentProps.unwrap(map['requiredValues'])"),
      );
      expect(
        read,
        endsWith('.toList()'),
        reason:
            'the read must END as the typed list: a required non-nullable '
            'nested numberList cannot fall back to null (the issue\'s '
            'no-invalid-null-fallback criterion), so no `?? <fallback>` may '
            'trail the recipe: $read',
      );
      _expectNoNullArm(read);
    });

    test('the required non-nullable stringList recipe is unchanged (control)', () {
      // The nested stringList already ends non-null; the numberList fix must
      // not disturb it.
      expect(
        _readOf(nested, 'requiredLabels'),
        '(ComponentProps.unwrap(map[\'requiredLabels\']) as List<Object?>? ?? '
        'const []).whereType<String>().toList()',
      );
    });

    test('the nested numberList recipe is not the raw map passthrough', () {
      // Positive pin on the bug: `map['values']` alone hands the constructor an
      // unwrapped `Object?` list whose rows may be resolved bindings.
      expect(_readOf(nested, 'values'), isNot("map['values']"));
      expect(_readOf(nested, 'values'), contains('ComponentProps.asNumber'));
    });
  });

  group('any component prop pass-through (A2UIGEN_ISSUE #2)', () {
    late final String component;

    setUpAll(() {
      component = emitter.emitComponent(
        PropsModel(
          componentName: 'Payload',
          propsClassName: 'PayloadProps',
          componentClassName: 'PayloadComponent',
          componentBaseName: r'$PayloadComponent',
          builderName: '',
          fields: <PropFieldEntry>[
            // `Object?` is the classifier's `any` carrier: nullable by
            // construction (a non-nullable `Object` is `dynamicValue`).
            PropFieldEntry(
              name: 'payload',
              kind: PropFieldKind.any,
              required: false,
              nullable: true,
            ),
            PropFieldEntry(
              name: 'meta',
              kind: PropFieldKind.any,
              required: true,
              nullable: true,
            ),
          ],
        ),
      );
    });

    test('an optional any prop reads the resolved raw value, not null', () {
      expect(
        _readOf(component, 'payload'),
        "raw.value('payload')",
        reason:
            'a PropFieldKind.any component prop must pass the resolved raw '
            'value through; the emitter currently hardcodes null, so the '
            "builder never sees the agent's payload",
      );
    });

    test('a required nullable any prop reads the resolved raw value', () {
      // A required *nullable* field is passed straight (the scalar rule): null
      // is a legal value, so no fallback may be appended to the read.
      expect(_readOf(component, 'meta'), "raw.value('meta')");
      expect(_readOf(component, 'meta'), isNot(contains('??')));
    });

    test('the any prop is no longer emitted as a literal null', () {
      expect(component, isNot(contains('payload: null')));
      expect(component, isNot(contains('meta: null')));
    });

    test('the props class still types the field with the untyped carrier', () {
      // The pass-through needs somewhere to put the value: the generated
      // getter stays `Object?`.
      expect(component, contains('Object? get payload;'));
    });

    test('the adapter forwards the decoded props to the builder', () {
      // The pass-through only reaches the widget if the decoder result is what
      // the `$`-base hands the annotated build method.
      expect(
        component,
        contains('PayloadProps payloadPropsFrom(ComponentProps raw)'),
      );
      expect(component, contains('payloadPropsFrom(raw),'));
    });
  });

  group('optional list nullability semantics (A2UIGEN_ISSUE #3)', () {
    late final String component;
    late final String nested;
    late final String listOfNested;
    late final String args;

    /// The component decoder's list fields: an optional `stringList` and
    /// `numberList` (the new contract), a required non-nullable pair (the
    /// unchanged contract), and the structural `childList` control.
    PropsModel listsModel() => PropsModel(
      componentName: 'Lists',
      propsClassName: 'ListsProps',
      componentClassName: 'ListsComponent',
      componentBaseName: r'$ListsComponent',
      builderName: '',
      fields: <PropFieldEntry>[
        PropFieldEntry(
          name: 'tags',
          kind: PropFieldKind.stringList,
          required: false,
          nullable: true,
        ),
        PropFieldEntry(
          name: 'values',
          kind: PropFieldKind.numberList,
          required: false,
          nullable: true,
        ),
        PropFieldEntry(
          name: 'levels',
          kind: PropFieldKind.numberList,
          required: false,
          nullable: true,
          isInteger: true,
        ),
        PropFieldEntry(
          name: 'requiredTags',
          kind: PropFieldKind.stringList,
          required: true,
          nullable: false,
        ),
        PropFieldEntry(
          name: 'requiredValues',
          kind: PropFieldKind.numberList,
          required: true,
          nullable: false,
        ),
        PropFieldEntry(
          name: 'items',
          kind: PropFieldKind.childList,
          required: false,
          nullable: true,
        ),
      ],
    );

    PropFieldEntry hostField(PropFieldKind kind) => PropFieldEntry(
      name: kind == PropFieldKind.nestedProps ? 'lists' : 'listsList',
      kind: kind,
      required: false,
      nullable: true,
      nested: listsModel(),
    );

    setUpAll(() {
      PropsModel host(PropFieldEntry field) => PropsModel(
        componentName: 'Host',
        propsClassName: 'HostProps',
        componentClassName: 'HostComponent',
        componentBaseName: r'$HostComponent',
        builderName: '',
        fields: <PropFieldEntry>[field],
      );
      component = emitter.emitComponent(listsModel());
      nested = emitter.emitComponent(
        host(hostField(PropFieldKind.nestedProps)),
      );
      listOfNested = emitter.emitComponent(
        host(hostField(PropFieldKind.arrayOfNestedProps)),
      );
      args = emitter.emitFunction(
        FunctionModel(
          functionName: 'lists',
          argsClassName: 'ListsArgs',
          functionClassName: 'ListsFunction',
          functionBaseName: r'$ListsFunction',
          bodyName: 'call',
          bodyReturnType: 'Object?',
          fields: <PropFieldEntry>[
            PropFieldEntry(
              name: 'tags',
              kind: PropFieldKind.stringList,
              required: false,
              nullable: true,
            ),
            PropFieldEntry(
              name: 'values',
              kind: PropFieldKind.numberList,
              required: false,
              nullable: true,
            ),
            PropFieldEntry(
              name: 'levels',
              kind: PropFieldKind.numberList,
              required: false,
              nullable: true,
              isInteger: true,
            ),
            PropFieldEntry(
              name: 'flags',
              kind: PropFieldKind.booleanList,
              required: false,
              nullable: true,
            ),
            PropFieldEntry(
              name: 'requiredTags',
              kind: PropFieldKind.stringList,
              required: true,
              nullable: false,
            ),
            PropFieldEntry(
              name: 'requiredValues',
              kind: PropFieldKind.numberList,
              required: true,
              nullable: false,
            ),
          ],
          returnType: A2uiReturnType.any,
        ),
      );
    });

    // --- component route -----------------------------------------------------

    test('an optional stringList is presence-aware over the raw value', () {
      _expectPresenceAwareList(
        _readOf(component, 'tags'),
        probe: "raw.value('tags')",
        decode: <String>[
          "raw.list('tags')",
          '.whereType<String>()',
          '.toList()',
        ],
        reason: 'absent / explicit null => null; a present empty list => []',
      );
    });

    test('an optional numberList is presence-aware over the raw value', () {
      // The finite filter is NOT pinned here: that is the nested route's
      // contract (issue #1, `nested numberList recipes`), while this group
      // pins presence.
      _expectPresenceAwareList(
        _readOf(component, 'values'),
        probe: "raw.value('values')",
        decode: <String>[
          "raw.list('values')",
          '.map(ComponentProps.asNumber)',
          '.whereType<num>()',
          '.toList()',
        ],
      );
    });

    test('an optional int-spelled numberList rounds on the present arm', () {
      _expectPresenceAwareList(
        _readOf(component, 'levels'),
        probe: "raw.value('levels')",
        decode: <String>[
          "raw.list('levels')",
          '.map(ComponentProps.asNumber)',
          '.whereType<num>()',
          '.map((num n) => n.round())',
          '.toList()',
        ],
      );
    });

    test('a required non-nullable stringList still decodes to a list', () {
      // The unchanged half of the contract: the type forbids null, so the read
      // is the plain filtered list with no null arm.
      final String read = _readOf(component, 'requiredTags');
      expect(read, contains("raw.list('requiredTags')"));
      expect(read, contains('.whereType<String>().toList()'));
      _expectNoNullArm(read);
    });

    test('a required non-nullable numberList still decodes to a list', () {
      final String read = _readOf(component, 'requiredValues');
      expect(read, contains("raw.list('requiredValues')"));
      expect(read, contains('.whereType<num>().toList()'));
      _expectNoNullArm(read);
    });

    test('the structural childList read is unchanged (control)', () {
      // childList is a ComponentNode list the SDK owns: presence semantics are
      // not this issue's, so the read stays the plain accessor.
      expect(_readOf(component, 'items'), "raw.children('items')");
    });

    // --- nested route --------------------------------------------------------

    test(
      'a nested optional stringList is presence-aware over the item map',
      () {
        _expectPresenceAwareList(
          _readOf(nested, 'tags'),
          probe: "ComponentProps.unwrap(map['tags'])",
          decode: <String>['.whereType<String>()', '.toList()'],
          reason:
              'the nested route reads the item-map entry: an absent key and an '
              'explicit null both unwrap to null and must decode to null',
        );
      },
    );

    test(
      'a nested optional numberList is presence-aware over the item map',
      () {
        _expectPresenceAwareList(
          _readOf(nested, 'values'),
          probe: "ComponentProps.unwrap(map['values'])",
          decode: _numberListFilters(null),
        );
      },
    );

    test('the arrayOfNestedProps sub-decoder is presence-aware too', () {
      _expectPresenceAwareList(
        _readOf(listOfNested, 'tags'),
        probe: "ComponentProps.unwrap(map['tags'])",
        decode: <String>['.whereType<String>()', '.toList()'],
        reason: 'the *From and *ListFrom halves must agree',
      );
      _expectPresenceAwareList(
        _readOf(listOfNested, 'values'),
        probe: "ComponentProps.unwrap(map['values'])",
        decode: _numberListFilters(),
      );
    });

    test('a required non-nullable nested stringList still decodes to a list '
        '(control)', () {
      for (final String read in <String>[
        _readOf(nested, 'requiredTags'),
        _readOf(listOfNested, 'requiredTags'),
      ]) {
        expect(read, contains('.whereType<String>().toList()'));
        _expectNoNullArm(read);
      }
    });

    test(
      'a required non-nullable nested numberList still decodes to a list',
      () {
        for (final String read in <String>[
          _readOf(nested, 'requiredValues'),
          _readOf(listOfNested, 'requiredValues'),
        ]) {
          // Same filter chain as the optional route (finite filter included):
          // what differs is the ABSENCE of a presence guard, pinned below.
          _expectStages(read, _numberListFilters(null));
          _expectNoNullArm(read);
        }
      },
    );

    // --- args route ----------------------------------------------------------

    test('an optional args stringList is presence-aware over the raw map', () {
      _expectPresenceAwareList(
        _readOf(args, 'tags'),
        probe: "raw['tags']",
        decode: <String>[
          "raw.list('tags')",
          '.whereType<String>()',
          '.toList()',
        ],
        reason:
            'the raw map distinguishes an absent key from a present empty '
            'list; the generated _a2uiListFrom helper collapses both to '
            'const []',
      );
    });

    test('an optional args numberList is presence-aware over the raw map', () {
      // Only presence is pinned: the raw map has no `ComponentProps.asNumber`,
      // so the existing args recipe (`whereType<num>()`) stays the filter.
      _expectPresenceAwareList(
        _readOf(args, 'values'),
        probe: "raw['values']",
        decode: <String>[
          "raw.list('values')",
          '.whereType<num>()',
          '.toList()',
        ],
      );
    });

    test('an optional args booleanList is presence-aware over the raw map', () {
      _expectPresenceAwareList(
        _readOf(args, 'flags'),
        probe: "raw['flags']",
        decode: <String>[
          "raw.list('flags')",
          '.whereType<bool>()',
          '.toList()',
        ],
      );
    });

    test('a required non-nullable args list still decodes to a list', () {
      final String tags = _readOf(args, 'requiredTags');
      expect(tags, contains("raw.list('requiredTags')"));
      expect(tags, contains('.whereType<String>().toList()'));
      _expectNoNullArm(tags);
      final String values = _readOf(args, 'requiredValues');
      expect(values, contains("raw.list('requiredValues')"));
      expect(values, contains('.whereType<num>().toList()'));
      _expectNoNullArm(values);
    });

    test('the three routes distinguish presence the same way (symmetry)', () {
      // Each route's presence probe is its own key lookup, and each read
      // carries exactly one null arm.
      expect(_readOf(component, 'tags'), contains("raw.value('tags')"));
      expect(
        _readOf(nested, 'tags'),
        contains("ComponentProps.unwrap(map['tags'])"),
      );
      expect(_readOf(args, 'tags'), contains("raw['tags']"));
      for (final String read in <String>[
        _readOf(component, 'tags'),
        _readOf(nested, 'tags'),
        _readOf(args, 'tags'),
      ]) {
        expect(
          RegExp(r'\?\s*null\s*:|:\s*null(?![\w.])').hasMatch(read),
          isTrue,
          reason: 'the optional list read needs exactly one null arm: $read',
        );
      }
    });
  });

  // ---------------------------------------------------------------------------
  // Single-nested props decoder accepts the runtime value (A2UIGEN_ISSUE
  // Defect 2). `ComponentProps.value(key)` returns `Object?`, so a
  // `nestedProps` sub-decoder declared as `…From(Map<Object?, Object?>? map)`
  // cannot be called from the component decoder at all: the emitted part file
  // does not compile. The contract these tests pin:
  //
  // * the sub-decoder's parameter is `Object?` (the value `raw.value(k)`
  //   hands it) — not a map type;
  // * the body unwraps the value (a resolved binding may wrap the object) and
  //   decodes `null` unless the unwrapped value is a `Map<Object?, Object?>`;
  // * inside that validated-map arm the field recipes are unchanged;
  // * the call site stays `<camel>From(raw.value('k'))`;
  // * the array half (`…ListFrom(List<Object?> items)`) is untouched.
  // ---------------------------------------------------------------------------

  group('single nestedProps decoder accepts the raw value (A2UIGEN_ISSUE '
      'Defect 2)', () {
    late final String component;
    late final String listOfNested;
    late final String args;

    /// The nested props class the host fields point at: one field per recipe the
    /// sub-decoder must keep applying (scalars, an enum, the list kinds).
    PropsModel headerModel() => PropsModel(
      componentName: 'Header',
      propsClassName: 'HeaderProps',
      componentClassName: 'HeaderComponent',
      componentBaseName: r'$HeaderComponent',
      builderName: '',
      fields: <PropFieldEntry>[
        PropFieldEntry(
          name: 'title',
          kind: PropFieldKind.string,
          required: true,
          nullable: false,
        ),
        PropFieldEntry(
          name: 'flag',
          kind: PropFieldKind.boolean,
          required: false,
          nullable: true,
        ),
        PropFieldEntry(
          name: 'align',
          kind: PropFieldKind.enumerated,
          required: false,
          nullable: true,
          enumTypeName: 'TextAlign',
          enumWireValues: const <String>['left', 'right'],
          enumMemberNames: const <String>['left', 'right'],
        ),
        PropFieldEntry(
          name: 'labels',
          kind: PropFieldKind.stringList,
          required: false,
          nullable: true,
        ),
        PropFieldEntry(
          name: 'values',
          kind: PropFieldKind.numberList,
          required: false,
          nullable: true,
        ),
      ],
    );

    PropFieldEntry hostField(PropFieldKind kind) => PropFieldEntry(
      name: kind == PropFieldKind.nestedProps ? 'header' : 'headers',
      kind: kind,
      required: false,
      nullable: true,
      nested: headerModel(),
    );

    PropsModel host(PropFieldEntry field) => PropsModel(
      componentName: 'Panel',
      propsClassName: 'PanelProps',
      componentClassName: 'PanelComponent',
      componentBaseName: r'$PanelComponent',
      builderName: '',
      fields: <PropFieldEntry>[field],
    );

    /// The args route: the same nested sub-decoder, called with the raw map's
    /// `Object?` entry (`raw['header']`) instead of `raw.value(...)`.
    FunctionModel argsModel() => FunctionModel(
      functionName: 'panel',
      argsClassName: 'PanelArgs',
      functionClassName: 'PanelFunction',
      functionBaseName: r'$PanelFunction',
      bodyName: 'call',
      bodyReturnType: 'Object?',
      returnType: A2uiReturnType.any,
      fields: <PropFieldEntry>[hostField(PropFieldKind.nestedProps)],
    );

    setUpAll(() {
      component = emitter.emitComponent(
        host(hostField(PropFieldKind.nestedProps)),
      );
      listOfNested = emitter.emitComponent(
        host(hostField(PropFieldKind.arrayOfNestedProps)),
      );
      args = emitter.emitFunction(argsModel());
    });

    test('the single-nested sub-decoder takes the Object? raw value', () {
      final _Decoder nested = _decoderNamed(component, 'headerPropsFrom');
      expect(
        _parameterType(nested.params),
        'Object?',
        reason:
            'the parameter must be Object?: ComponentProps.value(k) returns '
            'Object?, and that is exactly what the call site passes '
            '("${nested.signature}")',
      );
      expect(
        nested.params,
        isNot(contains('Map<Object?, Object?>?')),
        reason:
            'the map-typed parameter is the defect: it cannot accept what '
            'raw.value(k) hands it ("${nested.signature}")',
      );
      expect(nested.returnType, 'HeaderProps?');
    });

    test('the call site stays a raw.value read', () {
      expect(
        _readOf(component, 'header'),
        "headerPropsFrom(raw.value('header'))",
        reason:
            'the read must keep passing the resolved value in: wrapping it '
            'in a cast would paper over the decoder instead of fixing it',
      );
    });

    test('the sub-decoder unwraps the value and decodes null unless it is a '
        'map', () {
      final _Decoder nested = _decoderNamed(component, 'headerPropsFrom');
      final String parameter = _parameterName(nested.params);
      expect(
        RegExp(r'(?:is|case\s+final)\s+Map<Object\?,\s+Object\?>')
            .hasMatch(nested.body),
        isTrue,
        reason:
            'the decoder must only read fields once the value is known to be '
            'a Map<Object?, Object?>: ${nested.body}',
      );
      expect(
        RegExp(r'ComponentProps\.unwrap\(' + RegExp.escape(parameter) + r'\)')
            .hasMatch(nested.body),
        isTrue,
        reason:
            'the value may be a resolved binding wrapping the object map, so '
            'the decoder unwraps the parameter before matching it: '
            '${nested.body}',
      );
      expect(
        RegExp(r'\?\s*null\s*:|:\s*null(?![\w.])|return null;')
            .hasMatch(nested.body),
        isTrue,
        reason:
            'a null or non-map value must decode to null (the existing '
            'null/absent semantics for a nested object): ${nested.body}',
      );
      expect(
        nested.body,
        contains('HeaderProps('),
        reason: 'the valid-map arm still builds the nested props instance',
      );
    });

    test('the field recipes still read the validated map, per kind', () {
      // Nothing about Defect 2 changes the per-field recipe: the reads move
      // INTO the validated-map arm, keyed off the map binding the decoder
      // introduces (whichever name the implementation gives it).
      final _Decoder nested = _decoderNamed(component, 'headerPropsFrom');
      final String mapVar = _mapBindingName(nested.body);
      expect(
        _readOf(component, 'title'),
        contains("ComponentProps.asString($mapVar['title'])"),
      );
      expect(
        _readOf(component, 'flag'),
        contains("ComponentProps.asBoolean($mapVar['flag'])"),
      );
      expect(
        _readOf(component, 'align'),
        contains(
          "TextAlign.fromJson(ComponentProps.asString($mapVar['align']))",
        ),
      );
      expect(
        _readOf(component, 'labels'),
        contains("ComponentProps.unwrap($mapVar['labels'])"),
      );
      expect(_readOf(component, 'values'), contains("ComponentProps.asNumber"));
      expect(_readOf(component, 'values'), contains("$mapVar['values']"));
    });

    test('the array-of-nested-props contract is unchanged', () {
      final _Decoder list = _decoderNamed(listOfNested, 'headerPropsListFrom');
      expect(
        list.params,
        'List<Object?> items',
        reason:
            'the list half reads raw.list(k), which is already a '
            'List<Object?>; widening it to Object? would change a contract '
            'this defect does not touch',
      );
      expect(_readOf(listOfNested, 'headers'), contains("raw.list('headers')"));
      expect(
        list.body,
        contains(
          'if (ComponentProps.unwrap(item) case final Map<Object?, Object?> '
          'map)',
        ),
      );
    });

    test('the args route shares the Object? sub-decoder', () {
      final _Decoder nested = _decoderNamed(args, 'headerPropsFrom');
      expect(
        _parameterType(nested.params),
        'Object?',
        reason:
            'the args decoder passes raw[\'header\'] — also an Object? — to '
            'the SAME sub-decoder ("${nested.signature}")',
      );
      expect(_readOf(args, 'header'), "headerPropsFrom(raw['header'])");
    });

    test('the emitted declaration resolves its parameter as Object?', () async {
      // Observed through the analyzer rather than read off the text: the
      // resolved parameter type is exactly what a caller can pass, so this is
      // the type mismatch the defect is, stated as the compiler sees it.
      final _Decoder nested = _decoderNamed(component, 'headerPropsFrom');
      final LibraryElement library = await resolveSyntheticLibrary(
        '$_kDecoderHarnessSource\n${nested.declaration}',
      );
      final ExecutableElement function = functionNamed(
        library,
        'headerPropsFrom',
      );
      expect(function.formalParameters, hasLength(1));
      expect(
        function.formalParameters.single.type.getDisplayString(),
        'Object?',
        reason:
            'the emitted sub-decoder declares a '
            '"${function.formalParameters.single.type.getDisplayString()}" '
            'parameter; ComponentProps.value returns Object?',
      );
      expect(
        function.returnType.getDisplayString(),
        'HeaderProps?',
        reason: 'the null/absent semantics for a nested object survive the fix',
      );
    });

    test('the emitted decoder type-checks against ComponentProps.value', () async {
      // The strongest form of the contract, and the user-visible symptom: the
      // call site and the sub-decoder, spliced into a library that mirrors the
      // SDK's ComponentProps, must compile. Against today's emission this
      // fails with `argument_type_not_assignable` — an `Object?` handed to a
      // `Map<Object?, Object?>?` parameter.
      final _Decoder nested = _decoderNamed(component, 'headerPropsFrom');
      await _expectDecoderTypeChecks(
        decoder: nested.declaration,
        call: _readOf(component, 'header'),
        receiver:
            "const ComponentProps raw = ComponentProps(<String, Object?>{});",
      );
    });

    test(
      'the emitted args decoder type-checks against the raw map entry',
      () async {
        final _Decoder nested = _decoderNamed(args, 'headerPropsFrom');
        await _expectDecoderTypeChecks(
          decoder: nested.declaration,
          call: _readOf(args, 'header'),
          receiver: "final Map<String, Object?> raw = <String, Object?>{};",
        );
      },
    );
  });

  // ---------------------------------------------------------------------------
  // A2UIGEN_ISSUE Defect 1: `Object.hash` overflow for >20 fields.
  //
  // `Object.hash` takes at most 20 positional arguments, so a props/args class
  // with 21+ fields cannot compile when the emitter passes the field names
  // straight through. The count-based contract these tests pin, applied to
  // BOTH the props mixin (`_emitPropsMixin`) and the args mixin
  // (`_emitArgsPair`):
  //
  //   0 fields          => `int get hashCode => runtimeType.hashCode;`
  //                        (user override: the empty case keeps the original,
  //                        safer `runtimeType` spelling rather than the
  //                        constant `0` this suite pinned earlier)
  //   1 field           => `Object.hashAll(<Object?>[<field>,]);`
  //   2..=20 fields     => `Object.hash(<f1>, ..., <fn>);`
  //   21+ fields        => `Object.hashAll(<Object?>[<f1>, ..., <fn>,]);`
  //
  // `==` stays structural and field-wise in every case (the empty case keeps
  // the type-test form), so `hashCode` remains consistent with it.
  // ---------------------------------------------------------------------------

  group('hashCode emission by field count (A2UIGEN_ISSUE Defect 1)', () {
    /// A props model with [count] plain optional `String?` fields named
    /// `f0 … f<count-1>`, so the boundary cases are generated, not hand-listed.
    PropsModel wideProps(int count) => PropsModel(
      componentName: 'Wide',
      propsClassName: 'WideProps',
      componentClassName: 'WideComponent',
      componentBaseName: r'$WideComponent',
      builderName: '',
      fields: <PropFieldEntry>[
        for (int i = 0; i < count; i++)
          PropFieldEntry(
            name: 'f$i',
            kind: PropFieldKind.string,
            required: false,
            nullable: true,
          ),
      ],
    );

    /// The args-class twin of [wideProps] for the function route.
    FunctionModel wideArgs(int count) => FunctionModel(
      functionName: 'wide',
      argsClassName: 'WideArgs',
      functionClassName: 'WideFunction',
      functionBaseName: r'$WideFunction',
      bodyName: 'call',
      bodyReturnType: 'Object?',
      returnType: A2uiReturnType.any,
      fields: <PropFieldEntry>[
        for (int i = 0; i < count; i++)
          PropFieldEntry(
            name: 'f$i',
            kind: PropFieldKind.string,
            required: false,
            nullable: true,
          ),
      ],
    );

    late final String props20;
    late final String props21;
    late final String props25;
    late final String args20;
    late final String args21;

    setUpAll(() {
      props20 = emitter.emitComponent(wideProps(20));
      props21 = emitter.emitComponent(wideProps(21));
      props25 = emitter.emitComponent(wideProps(25));
      args20 = emitter.emitFunction(wideArgs(20));
      args21 = emitter.emitFunction(wideArgs(21));
    });

    // --- the 20/21 boundary --------------------------------------------------

    test('20 props fields still hash through Object.hash', () {
      expect(props20, contains('int get hashCode => Object.hash('));
      expect(props20, isNot(contains('Object.hashAll')));
      // Every field is passed bare, in declaration order.
      for (int i = 0; i < 20; i++) {
        expect(props20, contains('f$i,'));
      }
    });

    test('21 props fields hash through Object.hashAll, not Object.hash', () {
      // The defect: 21 positional arguments to Object.hash is a compile error.
      expect(props21, isNot(contains('Object.hash(')));
      expect(props21, contains('int get hashCode => Object.hashAll('));
      // The list spelling: a typed `<Object?>[` literal, not a bare `[`.
      expect(props21, contains('Object.hashAll(<Object?>['));
      // Every field sits inside the hashAll list.
      final _Hash hash = _hashOf(props21, r'$WideProps');
      expect(hash.form, 'hashAll');
      expect(hash.args, List<String>.generate(21, (int i) => 'f$i'));
    });

    test('25 props fields hash through Object.hashAll too', () {
      expect(props25, isNot(contains('Object.hash(')));
      final _Hash hash = _hashOf(props25, r'$WideProps');
      expect(hash.form, 'hashAll');
      expect(hash.args, List<String>.generate(25, (int i) => 'f$i'));
    });

    test('20 args fields still hash through Object.hash', () {
      expect(args20, contains('int get hashCode => Object.hash('));
      expect(args20, isNot(contains('Object.hashAll')));
      final _Hash hash = _hashOf(args20, r'$WideArgs');
      expect(hash.form, 'hash');
      expect(hash.args, List<String>.generate(20, (int i) => 'f$i'));
    });

    test('21 args fields hash through Object.hashAll, not Object.hash', () {
      // The args mixin is the function route's twin of the props mixin: the
      // same count-based rule must apply there.
      expect(args21, isNot(contains('Object.hash(')));
      expect(args21, contains('int get hashCode => Object.hashAll('));
      expect(args21, contains('Object.hashAll(<Object?>['));
      final _Hash hash = _hashOf(args21, r'$WideArgs');
      expect(hash.form, 'hashAll');
      expect(hash.args, List<String>.generate(21, (int i) => 'f$i'));
    });

    // --- single field (unchanged behaviour, pinned against the new rule) -----

    test(
      'a single-field props mixin keeps the Object.hashAll([field]) form',
      () {
        final String chunk = emitter.emitComponent(wideProps(1));
        expect(
          chunk,
          contains('int get hashCode => Object.hashAll(<Object?>['),
        );
        expect(chunk, isNot(contains('Object.hash(')));
        final _Hash hash = _hashOf(chunk, r'$WideProps');
        expect(hash.form, 'hashAll');
        expect(hash.args, <String>['f0']);
      },
    );

    test(
      'a single-field args mixin keeps the Object.hashAll([field]) form',
      () {
        final String chunk = emitter.emitFunction(wideArgs(1));
        expect(
          chunk,
          contains('int get hashCode => Object.hashAll(<Object?>['),
        );
        expect(chunk, isNot(contains('Object.hash(')));
        final _Hash hash = _hashOf(chunk, r'$WideArgs');
        expect(hash.form, 'hashAll');
        expect(hash.args, <String>['f0']);
      },
    );

    // --- zero fields: the runtimeType spelling (user override) ---------------

    test('an empty props mixin hashes to runtimeType.hashCode', () {
      final String chunk = emitter.emitComponent(wideProps(0));
      expect(chunk, contains('int get hashCode => runtimeType.hashCode;'));
      expect(
        chunk,
        isNot(contains('int get hashCode => 0;')),
        reason:
            'the empty case hashes through runtimeType, not the constant 0: '
            'the user keeps the original, safer spelling',
      );
      expect(chunk, isNot(contains('Object.hash')));
      final _Hash hash = _hashOf(chunk, r'$WideProps');
      expect(hash.form, 'runtimeType');
      expect(hash.args, isEmpty);
      // Consistent with the emitted ==: the empty case stays the type-test
      // form, so every instance of the type is equal and must hash alike —
      // which runtimeType.hashCode gives them (one hash per concrete type).
      expect(chunk, contains('bool operator ==(Object other) =>'));
      expect(chunk, contains('other is _WideProps'));
    });

    test('an empty args mixin hashes to runtimeType.hashCode', () {
      final String chunk = emitter.emitFunction(wideArgs(0));
      expect(chunk, contains('int get hashCode => runtimeType.hashCode;'));
      expect(
        chunk,
        isNot(contains('int get hashCode => 0;')),
        reason: 'the args route shares the props route\'s empty-case form',
      );
      expect(chunk, isNot(contains('Object.hash')));
      final _Hash hash = _hashOf(chunk, r'$WideArgs');
      expect(hash.form, 'runtimeType');
      expect(hash.args, isEmpty);
      expect(chunk, contains('bool operator ==(Object other) =>'));
      expect(chunk, contains('other is _WideArgs'));
    });

    // --- == stays structural (the fix is hashCode-only) ----------------------

    test('the 21-field props mixin keeps field-wise == for every field', () {
      // The count-based hash switch must not disturb ==: the runtime-type
      // guard plus one comparison per field.
      expect(props21, contains('bool operator ==(Object other) =>'));
      expect(props21, contains('other is _WideProps'));
      for (int i = 0; i < 21; i++) {
        expect(props21, contains('other.f$i == f$i'));
      }
    });

    test('the 21-field args mixin keeps field-wise == for every field', () {
      expect(args21, contains('bool operator ==(Object other) =>'));
      expect(args21, contains('other is _WideArgs'));
      for (int i = 0; i < 21; i++) {
        expect(args21, contains('other.f$i == f$i'));
      }
    });

    // --- global invariant: no generated mixin overflows Object.hash ----------

    test('no generated props or args mixin calls Object.hash with more than '
        '20 positional arguments', () {
      // The whole-suite invariant: Object.hash caps at 20 positional
      // arguments, so any emitted call above that is a compile error in the
      // generated part file. Scans every chunk the suite emits.
      final List<String> chunks = <String>[
        emit(happyLibrary, 'TableComponent'),
        emit(happyLibrary, 'CardComponent'),
        emit(kindsLibrary, 'AllKindsComponent'),
        emit(kindsLibrary, 'StrictComponent'),
        emit(kindsLibrary, 'LedgerComponent'),
        emit(kindsLibrary, 'RangePickerComponent'),
        emitFn(functionLibrary, 'AllKindsFunction'),
        emitFn(functionLibrary, 'StrictFunction'),
        emitFn(functionLibrary, 'OpenUrlFunction'),
        emitFn(functionLibrary, 'BareFunction'),
        emitFn(functionLibrary, 'FormatPriceFunction'),
        props20,
        props21,
        props25,
        args20,
        args21,
        emitter.emitComponent(wideProps(0)),
        emitter.emitComponent(wideProps(1)),
        emitter.emitFunction(wideArgs(0)),
        emitter.emitFunction(wideArgs(1)),
      ];
      for (final String chunk in chunks) {
        for (final RegExpMatch match in _objectHashCalls(chunk)) {
          final int argCount = _positionalArgs(match.group(1)!).length;
          expect(
            argCount,
            lessThanOrEqualTo(20),
            reason:
                'Object.hash accepts at most 20 positional arguments; a '
                'generated mixin calls it with $argCount, which cannot '
                'compile: ${match.group(0)}',
          );
        }
      }
    });
  });
}

// -----------------------------------------------------------------------------
// Catalog definitions helper: a recursive-descent reader for the emitter's
// JSON-shaped Dart literals (`_dartLiteral`'s output)
// -----------------------------------------------------------------------------

/// The literal keywords [_LiteralReader] reads as scalars.
const Map<String, Object?> _kLiteralScalars = <String, Object?>{
  'true': true,
  'false': false,
  'null': null,
};

/// Reads the Dart literals `CodeEmitter._dartLiteral` writes — typed map
/// literals (`<String, Object?>` + braces), typed list literals (`<Object?>`
/// plus brackets), single-quoted strings, `true`/`false`/`null`, and numbers —
/// back into the Dart values they denote.
///
/// The `definitions:` map is JSON-representable by construction (that is what
/// `_dartLiteral` accepts), so a small reader is enough to assert on the map
/// VALUE rather than on the emitter's line-breaking. Escape sequences are the
/// emitter's own `_escape` set: a backslash, a single quote, and a dollar sign.
class _LiteralReader {
  _LiteralReader(this._source);

  final String _source;
  int _at = 0;

  /// What is left to read; expected to be empty once [value] has consumed the
  /// literal.
  String get remaining => _source.substring(_at);

  /// Skips whitespace and returns the next character without consuming it.
  String peek() {
    _skip();
    if (_at >= _source.length) {
      fail('the literal ends mid-value: $_source');
    }
    return _source[_at];
  }

  /// Reads one value.
  Object? value() {
    return switch (peek()) {
      // `_dartLiteral` always spells the type arguments (`<String, Object?>{`,
      // `<Object?>[`); consume them and read the collection that follows. An
      // untyped `{`/`[` is accepted too, so a spelling change cannot silently
      // turn a value assertion into a "did not parse" error.
      '<' => _afterTypeArgs(),
      '{' => _map(),
      '[' => _list(),
      "'" => _string(),
      _ => _scalar(),
    };
  }

  /// Skips the `<...>` type-argument list at the cursor and reads the collection
  /// literal that follows it.
  Object? _afterTypeArgs() {
    _expect('<');
    int depth = 1;
    while (true) {
      final String ch = _source[_at];
      _at++;
      if (ch == '<') depth++;
      if (ch == '>') {
        depth--;
        if (depth == 0) break;
      }
    }
    return switch (peek()) {
      '{' => _map(),
      '[' => _list(),
      _ => fail('expected a map or list literal after the type arguments: '
          '"$remaining"'),
    };
  }

  void _skip() {
    while (_at < _source.length &&
        (RegExp(r'\s').hasMatch(_source[_at]) ||
            _source.startsWith('//', _at))) {
      if (_source.startsWith('//', _at)) {
        final int end = _source.indexOf('\n', _at);
        _at = end == -1 ? _source.length : end;
        continue;
      }
      _at++;
    }
  }

  Map<String, Object?> _map() {
    _expect('{');
    final Map<String, Object?> out = <String, Object?>{};
    _skip();
    if (peek() == '}') {
      _at++;
      return out;
    }
    while (true) {
      final Object? key = value();
      expect(
        key,
        isA<String>(),
        reason: 'a definitions key must be a String literal: $key',
      );
      _skip();
      _expect(':');
      out[key! as String] = value();
      _skip();
      if (peek() == ',') {
        _at++;
        _skip();
        // A trailing comma before the closing brace is legal Dart and is what
        // `_dartLiteral` writes.
        if (peek() == '}') {
          _at++;
          return out;
        }
        continue;
      }
      _expect('}');
      return out;
    }
  }

  List<Object?> _list() {
    _expect('[');
    final List<Object?> out = <Object?>[];
    _skip();
    if (peek() == ']') {
      _at++;
      return out;
    }
    while (true) {
      out.add(value());
      _skip();
      if (peek() == ',') {
        _at++;
        _skip();
        if (peek() == ']') {
          _at++;
          return out;
        }
        continue;
      }
      _expect(']');
      return out;
    }
  }

  String _string() {
    _expect("'");
    final StringBuffer out = StringBuffer();
    while (true) {
      if (_at >= _source.length) {
        fail('unterminated string literal in $_source');
      }
      final String ch = _source[_at];
      if (ch == r'\') {
        final String esc = _source[_at + 1];
        out.write(switch (esc) {
          r'\' => r'\',
          "'" => "'",
          r'$' => r'$',
          'n' => '\n',
          _ => fail('unexpected escape "\\$esc" in $_source'),
        });
        _at += 2;
        continue;
      }
      if (ch == "'") {
        _at++;
        return out.toString();
      }
      out.write(ch);
      _at++;
    }
  }

  Object? _scalar() {
    _skip();
    for (final MapEntry<String, Object?> entry in _kLiteralScalars.entries) {
      if (_source.startsWith(entry.key, _at)) {
        _at += entry.key.length;
        return entry.value;
      }
    }
    final Match? number = RegExp(r'-?[0-9]+(\.[0-9]+)?').matchAsPrefix(
      _source,
      _at,
    );
    if (number != null) {
      _at = number.end;
      return num.parse(number.group(0)!);
    }
    fail('unrecognized literal token at offset $_at: "$remaining"');
  }

  void _expect(String ch) {
    if (peek() != ch) {
      fail('expected "$ch" at offset $_at of $_source: "${peek()}"');
    }
    _at++;
  }
}

// -----------------------------------------------------------------------------
// Defect 1 helpers: hashCode emission form + positional-argument counting
// -----------------------------------------------------------------------------

/// The `hashCode` getter a generated mixin emits, as parsed out of a chunk.
class _Hash {
  _Hash({required this.form, required this.args});

  /// Which shape the getter uses: `'hash'` for `Object.hash(...)`, `'hashAll'`
  /// for `Object.hashAll([...])`, `'runtimeType'` for the empty-field case
  /// (`int get hashCode => runtimeType.hashCode;`).
  final String form;

  /// The positional arguments (or list elements) the hash call passes, in
  /// declaration order; empty for the `'runtimeType'` form.
  final List<String> args;
}

/// Extracts the `hashCode` getter of the mixin `mixin _$<mixinName> {` in
/// [chunk] and reports which hash form it uses and the arguments it passes.
///
/// [mixinName] is the generated mixin's name as the emitter spells it, the
/// `$`-prefixed form the props class mixes in (`$WideProps` for
/// `mixin _$WideProps {`); the emitted declaration carries the `_$` prefix, so
/// the lookup accepts the name with or without it.
///
/// The getter is the text from `int get hashCode =>` up to the `;` that closes
/// it at depth 0, whitespace-collapsed so a call the emitter wraps across
/// lines parses like a single-line one. The emitter writes exactly one such
/// getter per mixin, so the mixin name scopes the lookup when a chunk carries
/// several (a nested props class emits its own mixin).
_Hash _hashOf(String chunk, String mixinName) {
  final String declaration = mixinName.startsWith(r'_$')
      ? 'mixin $mixinName {'
      : 'mixin _$mixinName {';
  final int mixinStart = chunk.indexOf(declaration);
  expect(
    mixinStart,
    greaterThanOrEqualTo(0),
    reason: 'the chunk emits no "$declaration":\n$chunk',
  );
  final int getterStart = chunk.indexOf('int get hashCode =>', mixinStart);
  expect(
    getterStart,
    greaterThanOrEqualTo(0),
    reason:
        'the mixin $mixinName emits no "int get hashCode =>" getter:\n'
        '${_mixinRegion(chunk, mixinStart)}',
  );
  final String body = _upToStatementEnd(
    chunk,
    getterStart + 'int get hashCode =>'.length,
  ).replaceAll(RegExp(r'\s+'), ' ').trim();
  if (body.startsWith('Object.hashAll(')) {
    final int open = body.indexOf('[');
    final int close = body.lastIndexOf(']');
    expect(
      open,
      greaterThan(-1),
      reason:
          'Object.hashAll must be called with a list literal: "$body" (the '
          'typed <Object?>[ ... ] spelling, like the single-field case)',
    );
    expect(
      close,
      greaterThan(open),
      reason: 'the Object.hashAll list literal is unclosed: "$body"',
    );
    return _Hash(
      form: 'hashAll',
      args: _positionalArgs(body.substring(open + 1, close)),
    );
  }
  if (body.startsWith('Object.hash(')) {
    final int close = body.lastIndexOf(')');
    expect(
      close,
      greaterThan('Object.hash('.length - 1),
      reason: 'the Object.hash call is unclosed: "$body"',
    );
    return _Hash(
      form: 'hash',
      args: _positionalArgs(body.substring('Object.hash('.length, close)),
    );
  }
  if (body == 'runtimeType.hashCode') {
    return _Hash(form: 'runtimeType', args: const <String>[]);
  }
  if (body == '0') {
    fail(
      'the hashCode getter of $mixinName hashes to the constant 0; the '
      'empty-field case must keep the runtimeType.hashCode spelling',
    );
  }
  fail(
    'the hashCode getter of $mixinName is neither Object.hash(...), '
    'Object.hashAll([...]), nor runtimeType.hashCode: "$body"',
  );
}

/// The mixin body from [mixinStart] through its closing brace, for failure
/// messages. Returns the remainder of [chunk] when no brace follows, so a
/// malformed chunk reports text rather than tripping the bracket scanner.
String _mixinRegion(String chunk, int mixinStart) {
  final int open = chunk.indexOf('{', mixinStart);
  if (open == -1) return chunk.substring(mixinStart.clamp(0, chunk.length));
  return _bracedBlock(chunk, open);
}

/// The text from [start] up to the depth-0 `;` that closes the statement.
String _upToStatementEnd(String chunk, int start) {
  final StringBuffer out = StringBuffer();
  int depth = 0;
  for (int i = start; i < chunk.length; i++) {
    final String ch = chunk[i];
    if (ch == '(' || ch == '[' || ch == '{') {
      depth++;
    } else if (ch == ')' || ch == ']' || ch == '}') {
      depth--;
    } else if (ch == ';' && depth == 0) {
      break;
    }
    out.write(ch);
  }
  return out.toString();
}

/// Splits a call's argument text into its positional arguments: commas at
/// nesting depth 0 separate them, trailing commas and whitespace runs are
/// dropped, and inner whitespace is collapsed so a call the emitter wraps
/// across lines compares like a single-line one.
List<String> _positionalArgs(String arguments) {
  final String flat = arguments.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (flat.isEmpty) return <String>[];
  final List<String> parts = <String>[];
  final StringBuffer current = StringBuffer();
  int depth = 0;
  for (int i = 0; i < flat.length; i++) {
    final String ch = flat[i];
    if (ch == '(' || ch == '[' || ch == '{') {
      depth++;
    } else if (ch == ')' || ch == ']' || ch == '}') {
      depth--;
    }
    if (ch == ',' && depth == 0) {
      parts.add(current.toString().trim());
      current.clear();
      continue;
    }
    current.write(ch);
  }
  parts.add(current.toString().trim());
  return parts.where((String part) => part.isNotEmpty).toList();
}

/// The `Object.hash(...)` calls in [chunk] (the `Object.hashAll` spelling is
/// excluded: it takes a single iterable argument and cannot overflow).
Iterable<RegExpMatch> _objectHashCalls(String chunk) =>
    RegExp(r'Object\.hash\(([^;]*?)\s*\)', dotAll: true).allMatches(chunk);

// -----------------------------------------------------------------------------
// Read-pinning helpers (A2UIGEN_ISSUE nested numberList / any / optional lists)
// -----------------------------------------------------------------------------

/// The read expression the emitter writes for the field [field] in [chunk]:
/// the text after a line-initial `<field>: ` up to the comma (or semicolon)
/// that closes the argument, with whitespace runs collapsed so a read the
/// emitter wraps across lines compares like a single-line one.
///
/// The emitter builds one `<indent><field>: <read>,` line per field in the
/// component decoder, the args decoder, and every nested sub-decoder, so the
/// recipe is pin-able line-wise. The helper fails when that stops holding —
/// a read split across arguments would mean a different emission shape.
String _readOf(String chunk, String field) {
  final String needle = '$field: ';
  final List<String> reads = <String>[];
  int at = 0;
  while (true) {
    final int found = chunk.indexOf(needle, at);
    if (found == -1) break;
    // Only a line-initial occurrence is a field read: an occurrence inside a
    // `toString()` or a `_Props(...)` call is preceded by other text.
    final int lineStart = chunk.lastIndexOf('\n', found) + 1;
    if (chunk.substring(lineStart, found).trim().isEmpty) {
      reads.add(_upToClose(chunk, found + needle.length));
    }
    at = found + needle.length;
  }
  expect(
    reads,
    hasLength(1),
    reason:
        'exactly one decoder read for "$field" must be emitted; found '
        '${reads.length}: $reads',
  );
  return reads.single;
}

/// The argument text from [start] up to the depth-0 `,` / `;` that closes it.
String _upToClose(String chunk, int start) {
  final StringBuffer out = StringBuffer();
  int depth = 0;
  for (int i = start; i < chunk.length; i++) {
    final String ch = chunk[i];
    if (ch == '(' || ch == '[' || ch == '{') {
      depth++;
    } else if (ch == ')' || ch == ']' || ch == '}') {
      depth--;
    } else if ((ch == ',' || ch == ';') && depth == 0) {
      break;
    }
    out.write(ch);
  }
  return out.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Asserts [read] has no null arm / null fallback anywhere: the spelling of a
/// conditional with a `null` branch (`x == null ? null : …`, `x != null ? … :
/// null`) or a trailing `?? null` fallback. A required non-nullable list read
/// must be this: the type forbids null, so the recipe ends as the list itself.
void _expectNoNullArm(String read) {
  expect(
    RegExp(r'\?\s*null\s*:|:\s*null(?![\w.])|\?\?\s*null(?![\w.])')
        .hasMatch(read),
    isFalse,
    reason:
        'a required non-nullable list read must not carry a null arm or a '
        '`?? null` fallback: $read',
  );
}

/// Asserts [stages] all appear in [source], in order: the decode pipeline the
/// recipe must apply. Extra steps between them (the `.where((num n) =>
/// n.isFinite)` filter, a cast, a guard) are allowed; a missing or
/// re-ordered step fails with the step's name.
void _expectStages(String source, List<String> stages, {String? reason}) {
  int at = -1;
  for (final String stage in stages) {
    final int next = source.indexOf(stage, at + 1);
    expect(
      next,
      greaterThan(at),
      reason: next == -1
          ? 'the emitted read has no "$stage" step: $source'
          : 'the emitted read applies "$stage" out of order: $source',
    );
    at = next;
  }
  if (reason != null) {
    // The per-stage expectations above carry the failure text; this records the
    // contract the chain pins for whoever reads the failure.
    expect(source, isNotEmpty, reason: reason);
  }
}

/// The numberList element pipeline the NESTED route must apply (A2UIGEN_ISSUE
/// nested numberList): each element unwrapped through the
/// `ComponentProps.asNumber` static — a resolved binding row is a
/// `ResolvedValue`, not a `num` — then filtered to `num`, then filtered to
/// FINITE values, then rounded/coerced for the `int`/`double` spelling, then
/// built into the typed list.
///
/// **Deliberately not pinned:** whether the same finite filter also lands on
/// the REQUIRED non-nullable route's top-level read. That would change the
/// recipe the existing `number list recipes` group pins byte-for-byte
/// (`values: raw.list('values').map(ComponentProps.asNumber)`
/// `.whereType<num>().toList()`), so those tests stay the gate for that
/// decision; this helper pins the nested route (where the fix has to apply) and
/// the optional route's presence semantics only.
List<String> _numberListFilters([String? elementMap]) => <String>[
  '.map(ComponentProps.asNumber)',
  '.whereType<num>()',
  '.where((num n) => n.isFinite)',
  ?elementMap,
  '.toList()',
];

/// [_numberListFilters] applied to the list source [rawSource].
List<String> _numberListStages(String rawSource, [String? elementMap]) =>
    <String>[rawSource, ..._numberListFilters(elementMap)];

/// Asserts [read] decodes an OPTIONAL list with the presence semantics the
/// issue pins: the key's value ([probe]) is null-tested BEFORE any element
/// decode, one arm of the conditional is `null`, and the element decode
/// [decode] runs only on the present arm — so an absent key and an explicit
/// `null` both decode to `null`, while a present empty list decodes to `[]`.
///
/// It deliberately does not fix the arm order: `probe == null ? null : decode`
/// and `probe != null ? decode : null` are the same contract.
void _expectPresenceAwareList(
  String read, {
  required String probe,
  required List<String> decode,
  String? reason,
}) {
  final int probeAt = read.indexOf(probe);
  expect(
    probeAt,
    greaterThanOrEqualTo(0),
    reason: reason == null
        ? 'the optional list read must test "$probe" for presence: $read'
        : '$reason — the read must test "$probe" for presence: $read',
  );
  final String after = read.substring(probeAt + probe.length).trimLeft();
  expect(
    after.startsWith('== null') || after.startsWith('!= null'),
    isTrue,
    reason:
        'presence is a null comparison of the key\'s value (an absent key and '
        'an explicit null take the same arm); the read continues with '
        '"$after"',
  );
  expect(
    RegExp(r'\?\s*null\s*:|:\s*null(?![\w.])').hasMatch(read),
    isTrue,
    reason:
        'the read needs a null arm so an absent / explicit-null key decodes to '
        'null rather than to the empty list: $read',
  );
  expect(
    read,
    isNot(contains('isEmpty')),
    reason:
        'presence must not be tested with isEmpty: that collapses a PRESENT '
        'empty list to null, which the contract forbids ([] in, [] out)',
  );
  expect(
    read,
    isNot(startsWith(decode.first)),
    reason:
        'the read must not decode the list unconditionally: that is the old '
        'behaviour, which turns an absent key into []: $read',
  );
  _expectStages(read, decode);
}

// -----------------------------------------------------------------------------
// Defect 2 helpers: single-nested sub-decoder shape + type check
// -----------------------------------------------------------------------------

/// The single top-level function [name] emitted in [chunk], split into its
/// declared return type, its parameter list, its body, and a signature string
/// for failure messages.
///
/// Pinning the *parameter list* rather than one exact line keeps the Defect 2
/// assertions about the declared type (`Object?`) formatting-insensitive while
/// still failing the map-typed spelling: the emitter writes exactly one line
/// `<Type> <name>(<params>) {` per function, and the body is everything between
/// the brace that opens it and the brace that closes it.
_Decoder _decoderNamed(String chunk, String name) {
  final RegExp pattern = RegExp(
    r'[ \t]*([^\n(]*?)\b' + RegExp.escape(name) + r'\(([^)\n]*)\)\s*\{',
  );
  final Match? match = pattern.firstMatch(chunk);
  expect(
    match,
    isNotNull,
    reason: 'the chunk emits no "$name" function with a braced body:\n$chunk',
  );
  final Match found = match!;
  // The `{` the pattern matched is the match's last character.
  final int open = found.end - 1;
  return _Decoder(
    name: name,
    returnType: found.group(1)!.trim(),
    params: found.group(2)!.trim(),
    body: _bracedBlock(chunk, open),
  );
}

/// The text from the brace at [open] through the brace that closes it.
String _bracedBlock(String source, int open) {
  expect(source[open], '{', reason: 'the block must start at an opening brace');
  int depth = 0;
  for (int i = open; i < source.length; i++) {
    switch (source[i]) {
      case '{':
      case '[':
      case '(':
        depth++;
      case '}':
      case ']':
      case ')':
        depth--;
        if (depth == 0) return source.substring(open, i + 1);
    }
  }
  throw StateError('unbalanced braces after offset $open');
}

/// The declared type of the sole parameter in a one-parameter sub-decoder
/// parameter list such as `Object? value` or `List<Object?> items` (the whole
/// list, unsplit, when the spelling cannot be read as `<type> <name>`).
String _parameterType(String params) => _parameterParts(params).$1;

/// The declared name of the sole parameter in a one-parameter sub-decoder
/// parameter list: the variable the sub-decoder's body must unwrap.
String _parameterName(String params) => _parameterParts(params).$2;

/// Splits `<type> <name>` into its two halves.
(String, String) _parameterParts(String params) {
  final RegExpMatch? match = RegExp(r'^(.*?)\s+([A-Za-z_$][\w$]*)$')
      .firstMatch(params);
  return match == null ? (params, params) : (match.group(1)!, match.group(2)!);
}

/// The name of the map binding the sub-decoder's validated-map arm introduces —
/// `map` in `case final Map<Object?, Object?> map)`, or the pattern variable of
/// an `is Map<Object?, Object?> map` test. Fails the test when the body binds no
/// such map, which is itself the Defect 2 failure.
String _mapBindingName(String body) {
  final RegExpMatch? match = RegExp(
    r'Map<Object\?, Object\?> ([A-Za-z_$][\w$]*)',
  ).firstMatch(body);
  expect(
    match,
    isNotNull,
    reason:
        'the single-nested sub-decoder never binds a Map<Object?, Object?>, '
        'so it cannot read the fields through a validated map: $body',
  );
  return match!.group(1)!;
}

/// A generated sub-decoder, as emitted into the part file.
class _Decoder {
  _Decoder({
    required this.name,
    required this.returnType,
    required this.params,
    required this.body,
  });

  /// The function's name (`headerPropsFrom`).
  final String name;

  /// The declared return type (`HeaderProps?` for a single nested object).
  final String returnType;

  /// The parameter list as emitted.
  final String params;

  /// Everything between the braces that open and close the function.
  final String body;

  /// The signature, for failure messages.
  String get signature => '$returnType $name($params)';

  /// The signature and body joined: a top-level function declaration, ready to
  /// splice into a library for the analyzer.
  String get declaration => '$signature $body';
}

/// Asserts the generated single-nested sub-decoder and its call site
/// type-check against the SDK's real accessor signatures — the strongest form
/// of the Defect 2 contract, and the shape of the user-visible bug: a part file
/// whose sub-decoder takes `Map<Object?, Object?>?` cannot be called with what
/// `ComponentProps.value(k)` returns (`Object?`), so the generated code does not
/// compile.
///
/// [decoder] is the extracted sub-decoder (signature plus body, straight out of
/// the emitted chunk); [call] is the read expression the host decoder emits
/// (`headerPropsFrom(raw.value('header'))`); [receiver] declares the `raw` the
/// call reads from — a `ComponentProps` on the component route, a raw
/// `Map<String, Object?>` on the args route. The generated text is spliced into
/// [_kDecoderHarnessSource], which mirrors the SDK's `ComponentProps` closely
/// enough to type the reads (`value(k) -> Object?`, the
/// `asString`/`asNumber`/`asBoolean`/`unwrap` statics) and declares the props
/// classes the generated code constructs.
///
/// The call sits in `main` rather than a private helper: an unreferenced private
/// top-level function is itself an `unused_element` WARNING, which would make
/// this test report a harness artifact as a contract violation. `main` is a
/// library entry point, so it is never reported unused, and the call is still
/// type-checked.
///
/// The diagnostic filter is deliberately narrow: only the `part_of` directive
/// family is dropped (a part file's directive is meaningless outside its host
/// library). Every other error- and warning-severity diagnostic — including
/// `unused_element`, `unused_local_variable` and the whole type-error family —
/// still fails the test, so the contract stays "the generated code type-checks".
Future<void> _expectDecoderTypeChecks({
  required String decoder,
  required String call,
  required String receiver,
}) async {
  final String source =
      '''
$_kDecoderHarnessSource

$decoder

void main() {
  $receiver
  if ($call == null) throw StateError('decoded to null');
}
''';
  final io.Directory temp = io.Directory.systemTemp.createTempSync(
    'a2ui_emitter_types_',
  );
  addTearDown(() => temp.deleteSync(recursive: true));
  final io.File file = io.File('${temp.path}/synthetic.dart')
    ..writeAsStringSync(source);
  final AnalysisContextCollection collection = AnalysisContextCollection(
    includedPaths: <String>[file.path],
    resourceProvider: PhysicalResourceProvider.INSTANCE,
    sdkPath: dartSdkPath(),
  );
  final SomeErrorsResult result = await collection
      .contexts
      .single
      .currentSession
      .getErrors(file.path);
  final List<Diagnostic> all = (result as ErrorsResult).diagnostics;
  final List<Diagnostic> blocking = all
      .where(
        (Diagnostic d) =>
            d.severity == Severity.error || d.severity == Severity.warning,
      )
      // A `part of` directive is meaningless outside its host library, so the
      // directive diagnostics it trips are not what this test pins. Nothing
      // else is dropped: every other error/warning — type errors included —
      // must be absent.
      .where(
        (Diagnostic d) => !d.diagnosticCode.lowerCaseName.contains('part_of'),
      )
      .toList();
  final String report = blocking
      .map(
        (Diagnostic d) =>
            '${d.severity.name} ${d.diagnosticCode.lowerCaseName}: '
            '${d.message}',
      )
      .join('\n');
  expect(
    blocking,
    isEmpty,
    reason:
        'the generated nested sub-decoder and its call site must compile '
        'against ComponentProps.value -> Object? (A2UIGEN_ISSUE Defect 2). '
        'Diagnostics:\n$report\nSpliced source:\n$source',
  );
}

/// The harness [_expectDecoderTypeChecks] analyzes: the SDK surface a generated
/// decoder reads, plus the props classes it constructs.
///
/// The props classes take `Object?` parameters on purpose: which static read a
/// scalar uses (and whether a `?? <zero>` fallback trails it) is a different
/// contract, pinned by the per-kind groups above. Declaring the constructor
/// loosely keeps this test about the one thing Defect 2 is about — the
/// sub-decoder's parameter type against the value the caller passes in.
const String _kDecoderHarnessSource = r'''
class ResolvedValue {
  const ResolvedValue(this.value);

  final Object? value;
}

class ComponentProps {
  const ComponentProps(this._values);

  final Map<String, Object?> _values;

  Object? value(String key) => _values[key];

  List<Object?> list(String key) {
    final Object? items = _values[key];
    return items is List<Object?> ? items : const <Object?>[];
  }

  static String? asString(Object? value) => value is String ? value : null;

  static num? asNumber(Object? value) =>
      value is num ? value : asNumber(unwrap(value));

  static bool? asBoolean(Object? value) =>
      value is bool ? value : asBoolean(unwrap(value));

  static Object? unwrap(Object? value) =>
      value is ResolvedValue ? unwrap(value.value) : value;
}

enum TextAlign {
  left('left'),
  right('right');

  const TextAlign(this.wire);

  final String wire;

  String toJson() => wire;

  static TextAlign? fromJson(String? value) => switch (value) {
    'left' => TextAlign.left,
    'right' => TextAlign.right,
    _ => null,
  };
}

abstract class HeaderProps {
  const HeaderProps();
}

class _HeaderProps implements HeaderProps {
  const _HeaderProps({
    Object? title,
    Object? flag,
    Object? align,
    Object? labels,
    Object? values,
  });
}
''';
