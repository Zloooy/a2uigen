/// Contract tests for code emission (`CodeEmitter` + `PropsGenerator`).
///
/// From an `@A2uiGenProps()` class + the `@A2uiGenComponent`-annotated
/// implementation class + `@A2uiGenCatalog` definition class, the generator emits
/// into the part file (no imports: a `part` file resolves through the host's
/// own imports):
///
/// 1. `final ComponentApi <camel>ComponentApi = ...` — `name` from the
///    annotation, `schema` = `Schema.fromMap(<SchemaAssembler marker map>)`
///    inlined verbatim, plus `allowedParents`/`allowedChildren`;
/// 2. `<propsClass> <camel>PropsFrom(ComponentProps raw, ComponentNode<`
///    `ComponentImplementation> node)` — the decoder (S2.4: it gains the node so
///    a writable write-back can surface an error, D15), one codec decode per
///    value field [PropFieldKind] (the `action`/`child`/`childList`/`call` role
///    carriers keep their raw reads);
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
///   model)` (one component's full chunk; S2.4 decodes every value field through
///   a codec, so no `_a2uiWriterFor` helper is emitted), `String
///   emitCatalog(CatalogModel catalog)`, and an optional `emitted` dedup set
///   (key `'list'` for the raw-map list helper).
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
/// ## The decoder recipes (per PropFieldKind) — S2.4 codec decoding
///
/// Since S2.4 every VALUE field (everything except the `action`/`child`/
/// `childList`/`call` role carriers) is decoded through a codec constant
/// (D8/D11), not through a hand-written `ComponentProps` accessor recipe. The
/// component decoder's signature is
/// `<propsClass> <camel>PropsFrom(ComponentProps raw, ComponentNode`
/// `<ComponentImplementation> node)` and the function-args decoder's is
/// `<argsClass> <camel>ArgsFrom(Map<String, Object?> raw, DataContext context)`.
///
/// For one value field named `k` the emitter hoists a decode local and applies
/// the D14 fallback chain to its result:
///
/// * the decode local: `final <T>? kDecoded = <codec>.decode(`
///   `A2uiCodec.unwrapDeep(raw['k']), <ctx>);` where `<ctx>` is
///   `A2uiComponentCodecContext(key: 'k', props: raw)` on the component route
///   and `A2uiFunctionCodecContext(key: 'k', args: raw, dataContext: context)`
///   on the args route;
/// * `<codec>` is a shipped leaf constant (`string`/`boolean`/`integer`/
///   `number`/`stringList`/`booleanList`/`numberList`/`any`/`dynamicValue`) for
///   a scalar/list kind, or a generated `<lowerCamelTypeName>Codec` constant
///   for a structural enum / nested props class (D11);
/// * the constructor argument is `k: kDecoded` for a nullable/optional field,
///   or `k: kDecoded ?? <dartDefault> ?? <shipped>` for a required
///   non-nullable one (D14). The shipped per-kind fallback is the zero value
///   (`''` / `0` / `false` / `<String>[]` / …); for an enum it is
///   `<EnumType>.<firstMember>`; an annotated default is spelled
///   `<EnumType>.fromJson('<wire>')`. Only a USER field-level codec
///   (D9 level 4) contributes a `?? <codec>.fallback` rung: a generated
///   enum/nested codec and the shipped constants declare no fallback, so
///   counting theirs would mask the missing-fallback build error — a required
///   non-nullable field with NO rung at all (a single nested object, a
///   `dynamicValue`) fails the build naming the field and its owner.
///
/// The `arrayOfNestedProps` field is assembled per element (D10): the decode
/// local maps each unwrapped element through the element's generated codec.
///
/// The role carriers keep their pre-S2.4 recipes — `raw.child/children/action`
/// on the component route, the raw-map cast on the args route — because they
/// are not `A2uiCodec` instances (D11).
///
/// A two-way (`writable`) field's write-back guards a null — `value == null ?
/// null :` and only then encodes, since the codec's `encode` takes a non-null
/// value; a non-nullable writable encodes directly. The write catches
/// `A2uiDataError` and dispatches an `A2uiRendererError` on the surface (D15);
/// see the `D15 — writable write-back dispatches A2uiRendererError` group.
///
/// ## Catalog composition
///
/// The generated composition copies the definition's getters, takes REQUIRED
/// `components`/`functions` parameters (DECIDED: the registries are `final`
/// and cannot be parameter defaults), and inlines the SchemaAssembler's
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
import 'package:a2uigen/src/schema_assembler.dart';
import 'package:a2uigen_annotation/a2uigen_annotation.dart'
    show CallContract, FunctionSpec;
import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/diagnostic/diagnostic.dart';
import 'package:analyzer/file_system/physical_file_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:source_gen/source_gen.dart' show InvalidGenerationSourceError;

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

/// The canonical `package:a2uigen_annotation/src/annotations.dart` stand-in in
/// the **Step 2 carrier shape** every fixture below spells:
///
/// * one `@A2uiGenProp` per property; its ROLE rides a nested const carrier
///   (`action:` / `call:` / `writable:` / `child:` / `children:`), never a second
///   marker — the four role markers are gone from the recognized set;
/// * `@A2uiGenProps(anyOf: ...)` — the class-level branch list sits on the props
///   marker, not on a field `@A2uiGenProp`;
/// * the flat `oneOf` / `anyOf` / `bindable` / `calls` / `contract` keys stay
///   *declared* on `A2uiGenProp` only so the reader's migration rejections are
///   reachable (a key the host cannot spell is an analyzer error the reader
///   never sees). Nothing in the fixtures below uses them.
///
/// It lives here because the harness-owned stand-ins in `synthetic_library.dart`
/// (`kCanonicalAnnotationStandInsWithoutCoreEnums`, which [_resolveHost] used)
/// still declare the pre-Step 2 flat shape — an arg-less `A2uiGenProps`, no
/// carriers, and the four role markers — so the spellings this step requires
/// would not compile against them. Widening those shared stand-ins is
/// `synthetic_library.dart`'s own migration; until then this file carries the
/// shape it tests, exactly as `const_eval_test.dart` and `schema_emitter_test.dart`
/// fork their own.
///
/// Like the stand-in it replaces, this file omits the two `a2ui_core` enums: the
/// fixtures declare them in the host through [_kCoreEnums].
const String _kStep2Annotations =
    '''
$a2uiActionContractStandIn
$a2uiCallContractStandIn
/// The args-class marker. `anyOf` lives HERE (Step 2): the class-level branch
/// list is read off the `@A2uiGenProps` marker, never off a field's
/// `@A2uiGenProp`.
class A2uiGenProps {
  const A2uiGenProps({this.anyOf});

  final List<Object?>? anyOf;
}

class A2uiGenProp {
  // FLAT keys that stay: they describe the value, not the role.
  final String? description;
  final Object? defaultValue;
  final bool? required;
  final num? minimum;
  final int? minItems;
  final String? format;
  final String? type;
  final bool? validate;
  // The role carriers (at most one per annotation).
  final A2uiAction? action;
  final A2uiCall? call;
  final A2uiWritable? writable;
  final A2uiChild? child;
  final A2uiChildList? children;
  // Spellable ONLY so the reader can reject them: `oneOf` belongs to a carrier,
  // `bindable` is gated off (a2ui_core 0.10.0), `calls`/`contract` moved into
  // `A2uiCall`, and `anyOf` moved to the args-class marker above.
  final List<Object?>? oneOf;
  final List<Object?>? anyOf;
  final bool bindable;
  final List<FunctionSpec>? calls;
  final CallContract? contract;
  const A2uiGenProp({
    this.description,
    this.defaultValue,
    this.required,
    this.minimum,
    this.minItems,
    this.format,
    this.type,
    this.validate,
    this.action,
    this.call,
    this.writable,
    this.child,
    this.children,
    this.oneOf,
    this.anyOf,
    this.bindable = false,
    this.calls,
    this.contract,
  });
}

/// The action-role carrier: `@A2uiGenProp(action: A2uiAction(...))`. A const
/// value, not an annotation.
class A2uiAction {
  const A2uiAction({this.contract, this.oneOf});

  final ActionContract? contract;
  final List<Object?>? oneOf;
}

/// The call-role carrier: `@A2uiGenProp(call: A2uiCall(...))`.
class A2uiCall {
  const A2uiCall({this.calls, this.contract, this.oneOf});

  final List<FunctionSpec>? calls;
  final CallContract? contract;
  final List<Object?>? oneOf;
}

/// The writable-role carrier: `@A2uiGenProp(writable: A2uiWritable())`.
class A2uiWritable {
  const A2uiWritable();
}

/// The single-child carrier: `@A2uiGenProp(child: A2uiChild())`.
class A2uiChild {
  const A2uiChild();
}

/// The child-list carrier: `@A2uiGenProp(children: A2uiChildList())`.
class A2uiChildList {
  const A2uiChildList({this.minItems});

  final int? minItems;
}

class A2uiGenComponent {
  final String name;
  final String? description;
  final List<String>? allowedParents;
  final List<String>? allowedChildren;
  final bool? validate;
  const A2uiGenComponent(
    this.name, {
    this.description,
    this.allowedParents,
    this.allowedChildren,
    this.validate,
  });
}

class A2uiGenFunction {
  final String name;
  final A2uiReturnType? returnType;
  final String? description;
  final AllowedCallers? allowedCallers;
  final bool? requiresUserActivation;
  const A2uiGenFunction(
    this.name, {
    this.returnType,
    this.description,
    this.allowedCallers,
    this.requiresUserActivation,
  });
}

class A2uiGenCatalog {
  final String id;
  final String instructions;
  final List<ComponentSpec> components;
  final List<FunctionSpec> functions;
  final String? title;
  final String? description;
  final String? protocolVersion;
  const A2uiGenCatalog({
    required this.id,
    required this.instructions,
    required this.components,
    this.functions = const [],
    this.title,
    this.description,
    this.protocolVersion,
  });
}

class A2uiGenRef {
  final String _ref;
  const A2uiGenRef.def(this._ref);
  static const A2uiGenRef dataBinding = A2uiGenRef.def(
    'common_types.json#/\$defs/DataBinding',
  );
  static const A2uiGenRef functionCall = A2uiGenRef.def(
    'common_types.json#/\$defs/FunctionCall',
  );
}

class ComponentSpec {
  const ComponentSpec(
    this.name,
    this.schemaMap, {
    this.allowedParents,
    this.allowedChildren,
  });

  final String name;
  final Map<String, Object?> schemaMap;
  final List<String>? allowedParents;
  final List<String>? allowedChildren;
}

class FunctionSpec {
  const FunctionSpec(
    this.name,
    this.argumentSchemaMap, {
    this.returnType,
    this.description,
    this.allowedCallers,
    this.requiresUserActivation,
  });

  final String name;
  final Map<String, Object?> argumentSchemaMap;
  final A2uiReturnType? returnType;
  final String? description;
  final AllowedCallers? allowedCallers;
  final bool? requiresUserActivation;
}
''';

/// The barrel for [_kStep2Annotations]: the surviving annotations, the five
/// carriers, both contracts, the spec carriers and the refs. The shared
/// `kCanonicalAnnotationBarrelWithoutCoreEnums` cannot be reused: its `show` list
/// predates the carriers and names none of `A2uiAction` / `A2uiCall` /
/// `A2uiWritable` / `A2uiChild` / `A2uiChildList`, so a fixture could not spell a
/// carrier. The four removed markers are deliberately ABSENT — this step's
/// fixtures never spell them, and their migration diagnostic is pinned in
/// `props_reader_test.dart`.
const String _kStep2Barrel = '''
export 'src/a2ui_node.dart' show A2uiGenNode;
export 'src/annotations.dart'
    show
        ActionContract,
        A2uiAction,
        A2uiCall,
        A2uiChild,
        A2uiChildList,
        A2uiGenCatalog,
        A2uiGenComponent,
        A2uiGenFunction,
        A2uiGenProp,
        A2uiGenProps,
        A2uiGenRef,
        A2uiWritable,
        CallContract,
        ComponentSpec,
        FunctionSpec;
''';

/// Resolves a fixture host beside the Step 2 canonical-URI stand-ins with the
/// `a2ui_core` enums declared in the host (see [_kCoreEnums]). The ref
/// shells, the untyped `Object` carrier, and the `$`-base shells are registered
/// under the trusted `package:a2ui_core` URI: a host-declared same-named ref
/// is a resolved impostor the classifier rejects, and the host must NOT
/// re-declare them (an import collision makes the name unresolvable). The
/// `Object` carrier is the ALIASED shape so the classifier's typedef route
/// recognizes the args classes' `Object?` fields while the `call` methods'
/// `Object?` return type stays `dart:core`'s. The function fixtures keep their
/// own `Object`-named shells in the host — see [_resolveFunctionHost].
///
/// The layout is the one `resolveHostWithCanonicalAnnotationsWithoutCoreEnumsAndCoreRefs`
/// builds — only the annotations file and its barrel differ.
Future<LibraryElement> _resolveHost(String hostSource, String hostUri) {
  return resolveSyntheticLibraryWith(
    <SyntheticFile>[
      const SyntheticFile(kA2uiAnnotationCanonicalUri, _kStep2Annotations),
      const SyntheticFile(
        kA2uiGenNodeCanonicalUri,
        kCanonicalA2uiGenNodeStandIn,
      ),
      const SyntheticFile(
        'package:a2uigen_annotation/a2uigen_annotation.dart',
        _kStep2Barrel,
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

/// The `emitFunction` fixture route: the Step 2 canonical-URI annotation stand-ins
/// with the `a2ui_core` enums declared in the host, and the trusted core file
/// beside them. The refs and the `Object` carrier come from the trusted URI
/// (the classifier's `_libraryIsTrusted` rejects a resolved same-named
/// impostor); the carrier is hidden from the import so the `call` methods'
/// `Object?` return type keeps resolving to `dart:core`'s `Object`.
Future<LibraryElement> _resolveFunctionHost(String hostSource, String hostUri) {
  return resolveSyntheticLibraryWith(
    <SyntheticFile>[
      const SyntheticFile(kA2uiAnnotationCanonicalUri, _kStep2Annotations),
      const SyntheticFile(
        kA2uiGenNodeCanonicalUri,
        kCanonicalA2uiGenNodeStandIn,
      ),
      const SyntheticFile(
        'package:a2uigen_annotation/a2uigen_annotation.dart',
        _kStep2Barrel,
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
///
/// Step 2: [_kStep2Annotations] already declares `validate` on BOTH classes (the
/// same keys the shared
/// `kValidateCarryingAnnotationStandInsWithoutCoreEnums` exists to add), so this
/// route takes the ordinary Step 2 canonical file — only the trusted-core layout
/// differs (no `Object` carrier, no `$`-bases).
Future<LibraryElement> _resolveValidateHost(String hostSource, String hostUri) {
  return resolveSyntheticLibraryWith(
    <SyntheticFile>[
      const SyntheticFile(kA2uiAnnotationCanonicalUri, _kStep2Annotations),
      const SyntheticFile(
        kA2uiGenNodeCanonicalUri,
        kCanonicalA2uiGenNodeStandIn,
      ),
      const SyntheticFile(
        'package:a2uigen_annotation/a2uigen_annotation.dart',
        _kStep2Barrel,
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
RegExp _enumHardFail(String label, String wireLocal, String enumType) => RegExp(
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
RegExp _enumAssertCheck(String enumType) =>
    RegExp("assert\\([^;]*is not a ${RegExp.escape(enumType)} value'");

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
  /// Column headers
  @A2uiGenProp() required final List<String> columns,
  final bool? striped = false,
  // A `writable: A2uiWritable()` parameter is a PLAIN constructor parameter: no
  // `final` — the generated mixin supplies the getter, setter, and
  // `canWriteQuery`.
  @A2uiGenProp(writable: A2uiWritable()) String? query,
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
  final int? span = 1,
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
  /// Heading
  @A2uiGenProp() required final String? title,
  @A2uiGenProp(children: A2uiChildList()) final List<A2uiGenNodeRef>? children,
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
  /// A string
  @A2uiGenProp() required final String? text,
  /// A number
  @A2uiGenProp() required final double? ratio,
  /// A flag
  @A2uiGenProp() required final bool? enabled,
  /// Tags
  @A2uiGenProp() required final List<String> tags,
  @A2uiGenProp(writable: A2uiWritable()) String? query,
  final TextAlign? align,
  @A2uiGenProp(child: A2uiChild()) final A2uiGenNodeRef? body,
  @A2uiGenProp(children: A2uiChildList()) final List<A2uiGenNodeRef>? items,
  @A2uiGenProp(action: A2uiAction()) final A2uiGenActionRef? onPress,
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
  final int? span = 1,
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
/// the decoder (Dart default when the parameter declares one, zero value
/// otherwise). A Dart named parameter cannot carry both `required` and a
/// default, so the requiredness rides the `required:` override.
@A2uiGenProps()
abstract class StrictProps({
  required final String title,
  required final int count,
  required final bool visible,
  @A2uiGenProp(required: true) final String variant = 'body',
  required final List<String> tags,
  // Required non-nullable enum fields: the `''` zero value is wrong for a
  // typed field — the wire read is decoded through fromJson first; tone maps
  // its Dart default (folded to the member's wire value) through fromJson,
  // side falls back to the first declared member.
  @A2uiGenProp(required: true) final BadgeTone tone = BadgeTone.warn,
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
  @A2uiGenProp(writable: A2uiWritable()) TextAlign? range,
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
// declaring a REQUIRED NON-NULLABLE enum field with no Dart default, hosted
// both through a nestedProps field and an arrayOfNestedProps field, so the
// generated sub-decoders are pinned to decode the wire value FIRST and only
// then fall back to the first declared member.
@A2uiGenProps()
abstract class BalanceProps({
  /// The currency the balance is held in
  @A2uiGenProp()
  required final BadgeTone currency,
  /// The formatted balance
  @A2uiGenProp() required final String amount,
}) with _\$BalanceProps;

mixin _\$BalanceProps {
  BadgeTone get currency;
  String get amount;
}

@A2uiGenProps()
abstract class LedgerProps({
  /// The current balance
  @A2uiGenProp() final BalanceProps? balance,
  /// The balance history
  @A2uiGenProp()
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
  /// A string
  @A2uiGenProp() required final String? text,
  /// A number
  @A2uiGenProp() required final double? ratio,
  /// A flag
  @A2uiGenProp() required final bool? enabled,
  /// Tags
  @A2uiGenProp() required final List<String> tags,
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
  final int? span = 1,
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
// the component and function fallback rules are pinned side by side. The
// defaults are Dart defaults (D18/D20), and requiredness rides the `required:`
// override because a Dart named parameter cannot carry both.
@A2uiGenProps()
abstract class StrictArgs({
  required final String title,
  required final int count,
  required final bool visible,
  @A2uiGenProp(required: true) final String variant = 'body',
  required final List<String> tags,
  // Required non-nullable enum fields: the wire read is decoded through
  // fromJson first — tone maps its Dart default (folded to the member's wire
  // value) through fromJson, side falls back to the first declared member.
  @A2uiGenProp(required: true) final BadgeTone tone = BadgeTone.warn,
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
  /// The URL to open
  @A2uiGenProp() required final String? url,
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
  /// A value
  @A2uiGenProp() final Object? value,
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
  /// Heading
  @A2uiGenProp() required final String? title,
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
  /// The amount
  @A2uiGenProp() required final num value,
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

    test('inlines the SchemaAssembler marker map into Schema.fromMap', () {
      // The schema is SchemaAssembler().emit(model) verbatim.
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

    test('the decoder is <camel>PropsFrom over raw + node returning the props '
        'class', () {
      // S2.4: the decoder gains the ComponentNode parameter (D15 needs the
      // node's surface to dispatch a write error); a value field is read
      // through a codec, so no BuildContext parameter.
      expect(
        allKinds,
        contains(
          'AllKindsProps allKindsPropsFrom(ComponentProps raw, '
          'ComponentNode<ComponentImplementation> node)',
        ),
      );
    });

    test('string / number / boolean decode through their shipped codec', () {
      // All three are required *nullable*: the decoded local is passed
      // straight (no D14 fallback).
      expect(
        allKinds,
        contains(
          'final String? textDecoded = string.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['text']),\n"
          "    A2uiComponentCodecContext(key: 'text', props: raw),\n"
          '  );',
        ),
      );
      expect(allKinds, contains('text: textDecoded,'));
      expect(
        allKinds,
        contains(
          'final double? ratioDecoded = number.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['ratio']),\n"
          "    A2uiComponentCodecContext(key: 'ratio', props: raw),\n"
          '  );',
        ),
      );
      expect(allKinds, contains('ratio: ratioDecoded,'));
      expect(
        allKinds,
        contains(
          'final bool? enabledDecoded = boolean.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['enabled']),\n"
          "    A2uiComponentCodecContext(key: 'enabled', props: raw),\n"
          '  );',
        ),
      );
      expect(allKinds, contains('enabled: enabledDecoded,'));
    });

    test('stringList decodes through the shipped stringList codec', () {
      // Required and non-nullable: the decoded local still flows through the
      // D14 chain (the shipped `<String>[]` fallback is appended).
      expect(
        allKinds,
        contains(
          'final List<String>? tagsDecoded = stringList.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['tags']),\n"
          "    A2uiComponentCodecContext(key: 'tags', props: raw),\n"
          '  );',
        ),
      );
      expect(allKinds, contains('tags: tagsDecoded ?? <String>[],'));
    });

    test('writable decodes its bound value through the shipped scalar codec', () {
      // The query field is a nullable String writable: the decoded local is
      // passed straight (nullable → no D14 fallback).
      expect(
        allKinds,
        contains(
          'final String? queryDecoded = string.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['query']),\n"
          "    A2uiComponentCodecContext(key: 'query', props: raw),\n"
          '  );',
        ),
      );
      expect(allKinds, contains('query: queryDecoded,'));
      // And it wires the writer through the SDK's `ComponentProps.writable(k)`
      // accessor: null when the payload gave the key no data path, else a
      // closure that encodes the new value through the codec and writes it
      // back (D15 — see the D15 group for the A2uiDataError dispatch).
      expect(
        allKinds,
        contains(
          "onWriteQuery: raw.writable('query') == null ? null : "
          '(String? value) { try { '
          "raw.writable('query')!.set("
          "value == null ? null : string.encode(value, "
          "A2uiComponentCodecContext(key: 'query', props: raw))); }",
        ),
      );
      // No writer helper is emitted: the builder reaches the writer through
      // ComponentProps.writable on the node's resolved props.
      expect(allKinds, isNot(contains('_a2uiWriterFor(')));
    });

    test('enumerated decodes through the generated <enum>Codec constant', () {
      // D11: a structural enum gains a generated codec constant; the field
      // decodes through it, not through a hand-written fromJson recipe.
      expect(
        allKinds,
        contains(
          'const A2uiCodec<TextAlign> textAlignCodec = _TextAlignCodec();',
        ),
      );
      expect(
        allKinds,
        contains('final class _TextAlignCodec extends A2uiCodec<TextAlign> {'),
      );
      expect(
        allKinds,
        contains(
          'TextAlign? decode(Object? raw, A2uiCodecContext ctx) =>\n'
          '      TextAlign.fromJson(A2uiCodecContext.asString(raw));',
        ),
      );
      expect(
        allKinds,
        contains(
          'Object? encode(TextAlign value, A2uiCodecContext ctx) => '
          'value.toJson();',
        ),
      );
      // The field decodes through the generated constant.
      expect(
        allKinds,
        contains(
          'final TextAlign? alignDecoded = textAlignCodec.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['align']),\n"
          "    A2uiComponentCodecContext(key: 'align', props: raw),\n"
          '  );',
        ),
      );
      expect(allKinds, contains('align: alignDecoded,'));
    });

    test(
      'child / childList / action keep the raw.child/children/action recipes',
      () {
        // The role carriers are not A2uiCodec instances (D11): they keep their
        // pre-S2.4 read. The child fields are typed with the SDK's
        // `ComponentNode`, so the reads need no cast.
        expect(allKinds, contains("body: raw.child('body'),"));
        expect(allKinds, contains("items: raw.children('items'),"));
        expect(allKinds, contains("onPress: raw.action('onPress'),"));
      },
    );

    test('arrayOfNestedProps decodes per element through the generated '
        'element codec (D10 assembly)', () {
      // D10/D11: the array-of-nested field is assembled per element — each
      // unwrapped element is decoded through the nested class's generated
      // codec, and the non-null results are collected.
      final String table = emit(happyLibrary, 'TableComponent');
      // The nested class gains a generated codec constant.
      expect(
        table,
        contains('const A2uiCodec<TableTab> tableTabCodec = _TableTabCodec();'),
      );
      // The decode local maps each element through the element codec.
      expect(
        table,
        contains(
          'final Object? tabsRaw = A2uiCodec.unwrapDeep(raw[\'tabs\']);',
        ),
      );
      expect(
        table,
        contains('final List<TableTab>? tabsDecoded = tabsRaw is List'),
      );
      expect(
        table,
        contains(
          '.map((Object? item) => tableTabCodec.decode('
          'A2uiCodec.unwrapDeep(item), ',
        ),
      );
      expect(table, contains('.whereType<TableTab>()'));
      // `tabs` is an OPTIONAL nullable list: presence-aware via the decoded
      // local being null when the key is absent — no D14 fallback (null is a
      // legal value).
      expect(table, contains('tabs: tabsDecoded,'));
    });

    test(
      'nestedProps decodes one object through the generated nested codec',
      () {
        // D11: the nested props class gains a generated codec constant whose
        // decode routes through the generated `<camel>From` sub-decoder.
        expect(
          allKinds,
          contains(
            'const A2uiCodec<HeaderProps> headerPropsCodec = '
            '_HeaderPropsCodec();',
          ),
        );
        expect(
          allKinds,
          contains(
            'HeaderProps? decode(Object? raw, A2uiCodecContext ctx) => '
            'headerPropsFrom(raw);',
          ),
        );
        // The field decodes through the generated constant.
        expect(
          allKinds,
          contains(
            'final HeaderProps? headerDecoded = headerPropsCodec.decode(\n'
            "    A2uiCodec.unwrapDeep(raw['header']),\n"
            "    A2uiComponentCodecContext(key: 'header', props: raw),\n"
            '  );',
          ),
        );
        expect(allKinds, contains('header: headerDecoded,'));
        // The sub-decoder is still emitted (the codec's decode calls it).
        expect(
          allKinds,
          contains('HeaderProps? headerPropsFrom(Object? value)'),
        );
      },
    );
  });

  group('nested required non-nullable enums decode through the generated '
      'codec', () {
    late final String ledger;

    setUpAll(() {
      ledger = emit(kindsLibrary, 'LedgerComponent');
    });

    test('the nested BalanceProps class gains a generated codec constant '
        '(D11)', () {
      expect(
        ledger,
        contains(
          'const A2uiCodec<BalanceProps> balancePropsCodec = '
          '_BalancePropsCodec();',
        ),
      );
      expect(
        ledger,
        contains(
          'final class _BalancePropsCodec extends A2uiCodec<BalanceProps> {',
        ),
      );
    });

    test('the single-nested field decodes through the generated codec', () {
      expect(
        ledger,
        contains(
          'final BalanceProps? balanceDecoded = balancePropsCodec.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['balance']),\n"
          "    A2uiComponentCodecContext(key: 'balance', props: raw),\n"
          '  );',
        ),
      );
      expect(ledger, contains('balance: balanceDecoded,'));
    });

    test('the array-of-nested field decodes per element through the element '
        'codec (D10)', () {
      expect(
        ledger,
        contains(
          'final List<BalanceProps>? historyDecoded = historyRaw is List',
        ),
      );
      expect(
        ledger,
        contains(
          '.map((Object? item) => balancePropsCodec.decode('
          'A2uiCodec.unwrapDeep(item), ',
        ),
      );
      expect(ledger, contains('.whereType<BalanceProps>()'));
      // Required non-nullable: the D14 chain appends the shipped empty-list
      // fallback.
      expect(ledger, contains('history: historyDecoded ?? <BalanceProps>[],'));
    });

    test('the required non-nullable enum field decodes FIRST through the '
        'codec, then falls back to the first member (A2UIGEN_ISSUE #1)', () {
      // The nested sub-decoder builds BalanceProps through the codec-decoded
      // locals; the required `currency` enum keeps the wire value as the
      // decode and the first declared member as the release fallback.
      expect(
        ledger,
        contains('final BadgeTone? currencyDecoded = badgeToneCodec.decode('),
        reason:
            'the generated sub-decoder must decode the wire value through '
            'the enum codec; hardcoding the first declared member silently '
            'drops the wire value',
      );
      expect(
        ledger,
        contains('currency: currencyDecoded ?? BadgeTone.info,'),
        reason:
            'the wire value drives the decode; the first declared member is '
            'only the fallback when the wire value is missing or unknown',
      );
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

    test('List<num> decodes through the shipped numberList codec', () {
      expect(
        component,
        contains(
          'final List<num>? valuesDecoded = numberList.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['values']),\n"
          "    A2uiComponentCodecContext(key: 'values', props: raw),\n"
          '  );',
        ),
      );
      // Required non-nullable: the D14 chain appends the shipped list fallback.
      expect(component, contains('values: valuesDecoded ?? <num>[],'));
    });

    test('List<int> decodes through the shipped numberList codec', () {
      // `levels` is `List<int>?`: the decoded local is passed straight
      // (nullable → no D14 fallback). The element rounding is the codec's
      // business, not the emitter's recipe.
      expect(
        component,
        contains(
          'final List<int>? levelsDecoded = numberList.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['levels']),\n"
          "    A2uiComponentCodecContext(key: 'levels', props: raw),\n"
          '  );',
        ),
      );
      expect(component, contains('levels: levelsDecoded,'));
    });

    test('List<double> decodes through the shipped numberList codec', () {
      // `series` is `List<double>?`: the decoded local is passed straight.
      expect(
        component,
        contains(
          'final List<double>? seriesDecoded = numberList.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['series']),\n"
          "    A2uiComponentCodecContext(key: 'series', props: raw),\n"
          '  );',
        ),
      );
      expect(component, contains('series: seriesDecoded,'));
    });

    test('the raw-map (args) decoder decodes through the shipped codecs', () {
      // The required non-nullable arg flows through the D14 chain (the codec
      // is the shipped `numberList` leaf; the args route uses the function
      // codec context).
      expect(
        args,
        contains(
          'final List<num>? valuesDecoded = numberList.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['values']),\n"
          "    A2uiFunctionCodecContext(key: 'values', args: raw, "
          'dataContext: context),\n'
          '  );',
        ),
      );
      expect(args, contains('values: valuesDecoded ?? <num>[],'));
      // The optional `List<int>?` arg is passed straight (nullable).
      expect(
        args,
        contains(
          'final List<int>? levelsDecoded = numberList.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['levels']),\n"
          "    A2uiFunctionCodecContext(key: 'levels', args: raw, "
          'dataContext: context),\n'
          '  );',
        ),
      );
      expect(args, contains('levels: levelsDecoded,'));
    });
  });

  group('requiredness and fallbacks', () {
    late final String strict;

    setUpAll(() {
      strict = emit(kindsLibrary, 'StrictComponent');
    });

    test('required non-nullable scalars fall back to the shipped zero value '
        '(D14)', () {
      // A required non-nullable field cannot receive null, so the decoded
      // local flows through the D14 chain to the shipped per-kind fallback.
      expect(strict, contains('final String? titleDecoded = string.decode('));
      expect(strict, contains("title: titleDecoded ?? '',"));
      expect(strict, contains('final int? countDecoded = integer.decode('));
      expect(strict, contains('count: countDecoded ?? 0,'));
      expect(strict, contains('final bool? visibleDecoded = boolean.decode('));
      expect(strict, contains('visible: visibleDecoded ?? false,'));
    });

    test('required scalars with a default fall back to the default (D14)', () {
      // The Dart default sits FIRST in the chain, before the codec/shipped
      // fallbacks.
      expect(strict, contains("variant: variantDecoded ?? 'body' ?? '',"));
    });

    test(
      'a required enum with a default falls back through fromJson (D14)',
      () {
        // The `''` zero value is wrong for a typed field: the Dart default maps
        // the wire default through the enum's decode half, and the shipped
        // fallback is the first declared member.
        expect(
          strict,
          contains(
            "tone: toneDecoded ?? BadgeTone.fromJson('warn') ?? "
            'BadgeTone.info,',
          ),
          reason:
              'default-mapped fallback: ?? <EnumType>.fromJson(<wire>) then '
              'the codec/shipped fallback',
        );
        expect(strict, isNot(contains("tone: ''")));
      },
    );

    test('a required enum without a default decodes FIRST, then falls back '
        'to the first member (D14)', () {
      expect(
        strict,
        contains('final BadgeTone? sideDecoded = badgeToneCodec.decode('),
      );
      expect(
        strict,
        contains('side: sideDecoded ?? BadgeTone.info,'),
        reason:
            'the wire value must drive the decode; the first declared '
            'member is only the fallback when the wire value is missing '
            'or unknown (A2UIGEN_ISSUE #1)',
      );
      expect(strict, isNot(contains("side: BadgeTone.info,\n")));
      expect(strict, isNot(contains("side: ''")));
    });

    test('required nullable fields are decoded without a fallback', () {
      // Null is a legal value, so the decoded local is passed straight.
      final String allKinds = emit(kindsLibrary, 'AllKindsComponent');
      expect(allKinds, contains('text: textDecoded,'));
      expect(allKinds, contains('ratio: ratioDecoded,'));
      expect(allKinds, contains('enabled: enabledDecoded,'));
    });

    test('optional fields are decoded without a fallback', () {
      // The defaultValue is the *schema's* (emitted as `default`), not a
      // decoder fallback — the builder reads `props.striped ?? false` itself.
      final String table = emit(happyLibrary, 'TableComponent');
      expect(table, contains('final bool? stripedDecoded = boolean.decode('));
      expect(table, contains('striped: stripedDecoded,'));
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
      // D27: the raw schema map is emitted ONCE as a private top-level const and
      // both consumers reference it — the carrier here, `Schema.fromMap` in the
      // generated api. Pin the shape semantically: name first (the
      // @A2uiGenComponent name, never derived from the class), then that const
      // identifier — NOT a Schema (Schema.fromMap is non-const, so it could
      // never sit in a const field).
      expect(
        RegExp(
          r"const Map<String, Object\?> (_tableSchema) = <String, Object\?>\{",
        ).hasMatch(table),
        isTrue,
        reason: 'the schema map is emitted once as a private top-level const',
      );
      expect(
        RegExp(
          r'static const ComponentSpec spec = ComponentSpec\(\s*'
          r"'Table',\s*_tableSchema,",
        ).hasMatch(table),
        isTrue,
        reason:
            'the carrier carries the contract name as its first positional '
            'argument (the @A2uiGenComponent name, never derived from the class) '
            'and the extracted schema const as its second — the map literal '
            'itself appears exactly once (D27)',
      );
      expect(
        RegExp(
          r'static const ComponentSpec spec = ComponentSpec\(\s*'
          r"'Table',\s*<String, Object\?>\{",
        ).hasMatch(table),
        isFalse,
        reason:
            'the carrier must reference the const, not inline a second copy '
            'of the schema map',
      );
      // The map literal appears exactly once in the whole emission.
      expect(
        RegExp(
          r"const Map<String, Object\?> _tableSchema = <String, Object\?>\{"
          r"'type': 'object'",
        ).allMatches(table).length,
        1,
        reason:
            'D27: the schema map is emitted once, not duplicated per '
            'consumer',
      );
      // name/schema come from the GENERATED api, not a hand-written variable.
      expect(table, contains('name: tableComponentApi.name'));
      expect(table, contains('schema: tableComponentApi.schema'));
      expect(
        table,
        contains('schema: Schema.fromMap(_tableSchema)'),
        reason:
            'the api wraps the SAME extracted const, not a duplicate literal',
      );
      expect(table, isNot(contains('ChildWidgetBuilder buildChild')));
      // The renderer still calls the builder with 4 args; the base drops
      // the 4th as `Object? _`.
      expect(table, contains('Object? _) =>'));
      // TableProps has a writable (query), but the decoder reads the value
      // through a codec, so it takes no BuildContext and the base forwards the
      // raw props plus the node.
      expect(
        table,
        contains(
          'TableComponent.build(\n'
          '          context,\n'
          '          A2uiGenNode(node),\n'
          '          tablePropsFrom(raw, node),\n'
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
          '          cardPropsFrom(raw, node),\n'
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

    test('a model with no child property and no allowedChildren emits a leaf '
        r'$-base (section 3)', () {
      // `allowedChildren: null` is the OMITTED argument. Section 3 makes it a leaf,
      // so the `$`-base must drop `buildChild`, forward three arguments, and publish
      // no `allowedChildren:` key at all — an omitted argument must not reach the
      // wire as "any child".
      final String source = emitter.emitComponent(
        PropsModel(
          componentName: 'Note',
          propsClassName: 'NoteProps',
          componentClassName: 'NoteComponent',
          componentBaseName: r'$NoteComponent',
          builderName: 'build',
          fields: <PropFieldEntry>[
            PropFieldEntry(
              name: 'text',
              kind: PropFieldKind.string,
              required: false,
              nullable: true,
            ),
          ],
        ),
      );
      expect(source, isNot(contains('ChildWidgetBuilder buildChild')));
      expect(source, contains('Object? _) =>'));
      expect(source, isNot(contains('allowedChildren:')));
    });

    test(
      'a writable component forwards the raw props and node to the decoder',
      () {
        final String allKinds = emit(kindsLibrary, 'AllKindsComponent');
        expect(allKinds, contains('allKindsPropsFrom(raw, node),'));
      },
    );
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
      expect(source, contains("id: 'table-catalog'"));
      expect(source, contains('components: components'));
      expect(source, contains('protocolVersion: null'));
      expect(source, contains('title: null'));
      expect(source, contains('description: null'));
      // Section 1: the instructions are ASSEMBLED by the generator from the
      // registered contracts, so the composition writes the assembled text and
      // stops forwarding the definition-class getter (that forwarding is what
      // let the Dart catalog and the catalog JSON drift apart).
      expect(
        source,
        isNot(contains('instructions: definition.instructions')),
        reason:
            'the definition-class `instructions` getter is no longer read; the '
            'emitted catalog carries the generator-assembled text',
      );
      expect(
        source,
        contains('Emit Table components.'),
        reason:
            'the model text (CatalogModel.instructions) is emitted verbatim',
      );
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
    // gate). `emitCatalog` builds the `definitions:` literal from ONE SchemaAssembler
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
    /// deliberately a shape `SchemaAssembler.emitArgs` would never produce for the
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

    /// The `@call`-whitelisted prop: the model half of the annotation's
    /// `call: A2uiCall(calls:, contract: CallContract.callOnly)` carrier —
    /// `PropFieldEntry` still carries the two keys flat (the carrier is the
    /// annotation surface; the model is the reader's output), the Step 1/2
    /// surface the Step 3 demo prop rides.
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
        reason:
            'the catalog composition emits no "definitions:" argument:\n'
            '$source',
      );
      expect(
        source.indexOf(needle, found + needle.length),
        -1,
        reason:
            'the catalog composition emits more than one "definitions:" '
            'argument; the helper pins a single one',
      );
      final int open = source.indexOf('{', found + needle.length);
      expect(
        open,
        greaterThan(found),
        reason:
            'the "definitions:" argument is not a map literal:\n'
            '${source.substring(found)}',
      );
      final _LiteralReader reader = _LiteralReader(source.substring(open));
      final Object? value = reader.value();
      expect(
        value,
        isA<Map<String, Object?>>(),
        reason:
            'the "definitions:" argument is not a map literal: '
            '${reader.remaining}',
      );
      expect(
        reader.remaining.trim(),
        startsWith(','),
        reason:
            'the "definitions:" map literal is not closed where the '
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
            // Second: the call-whitelist prop, whose def only ITS SchemaAssembler
            // run records.
            oneFieldModel('Command', whitelistedField()),
          ],
        ),
      );

      // The Command component's own published spec carries the pointer; that is
      // the marker the catalog definitions must resolve.
      final SchemaAssembler schema = SchemaAssembler();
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
            'the call: A2uiCall(calls:, callOnly) prop must emit a '
            'catalogDefRef marker (Step '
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
      final Map<String, Object?> entry = oneOf.single! as Map<String, Object?>;
      expect(entry['additionalProperties'], isFalse);
      final Map<String, Object?> entryProperties =
          entry['properties']! as Map<String, Object?>;
      expect(
        (entryProperties['@call']! as Map<String, Object?>)['const'],
        'alert',
      );
      expect(entryProperties['args'], kAlertArgsSchema);
    });

    test('the first component\'s own defs are unchanged by the merge (control)', () {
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
      final SchemaAssembler schema = SchemaAssembler();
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
      // The decoder reads the bound value through a codec; no helper.
      expect(first, isNot(contains('_a2uiWriterFor(')));
      expect(
        first,
        contains(
          'AllKindsProps allKindsPropsFrom(ComponentProps raw, '
          'ComponentNode<ComponentImplementation> node)',
        ),
      );
      expect(emitted, isNot(contains('writer')));
    });

    test('the writable field is passed a writer closure built from '
        'raw.writable that encodes through the codec (D15)', () {
      // Alongside the decoded value, the decoder passes `onWrite<Pascal>` so
      // the generated concrete can write a new value back through the SDK's
      // `WritableBinding.set`, encoding the Dart value through the codec.
      final String first = emit(kindsLibrary, 'AllKindsComponent');
      expect(first, contains('query: queryDecoded,'));
      expect(
        first,
        contains(
          "onWriteQuery: raw.writable('query') == null ? null : "
          '(String? value) { try { '
          "raw.writable('query')!.set("
          "value == null ? null : string.encode(value, "
          "A2uiComponentCodecContext(key: 'query', props: raw))); }",
        ),
      );
    });

    test('a component without writables never emits the helper', () {
      final String card = emit(happyLibrary, 'CardComponent');
      expect(card, isNot(contains('_a2uiWriterFor')));
      // No writable → the decoder still takes the node (the signature is
      // uniform), but no writer closure anywhere.
      expect(
        card,
        contains(
          'CardProps cardPropsFrom(ComponentProps raw, '
          'ComponentNode<ComponentImplementation> node)',
        ),
      );
      // ...and no writer closure anywhere.
      expect(card, isNot(contains('raw.writable(')));
      expect(card, isNot(contains('onWrite')));
    });

    test('a writable enum decodes through the generated codec and writes the '
        'wire value back (A2UIGEN_ISSUE #4)', () {
      final String picker = emit(kindsLibrary, 'RangePickerComponent');
      // The generated mixin contract: getter, setter, capability.
      expect(picker, contains('TextAlign? get range;'));
      expect(picker, contains('set range(TextAlign? value);'));
      expect(picker, contains('bool get canWriteRange;'));
      // The writable-over-enum field gains a generated enum codec (D11).
      expect(
        picker,
        contains(
          'const A2uiCodec<TextAlign> textAlignCodec = _TextAlignCodec();',
        ),
      );
      // The read decodes the bound wire string through the generated codec.
      expect(
        picker,
        contains(
          'final TextAlign? rangeDecoded = textAlignCodec.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['range']),\n"
          "    A2uiComponentCodecContext(key: 'range', props: raw),\n"
          '  );',
        ),
      );
      expect(picker, contains('range: rangeDecoded,'));
      // The writer coerces back: the data model holds the enum's wire
      // STRING, never the enum object, so the closure encodes through the
      // codec (whose encode maps through toJson).
      expect(
        picker,
        contains(
          "onWriteRange: raw.writable('range') == null ? null : "
          '(TextAlign? value) { try { '
          "raw.writable('range')!.set("
          "value == null ? null : textAlignCodec.encode(value, "
          "A2uiComponentCodecContext(key: 'range', props: raw))); }",
        ),
      );
    });
  });

  // ===========================================================================
  // S2.4 D15 + D14: the generated decode/encode contracts that replace the old
  // hand-written accessor recipes. These are emission-shape pins — the runtime
  // behaviour they describe (a write's A2uiDataError reaching the surface; a
  // required field's null guarding an error) is exercised end-to-end in the
  // example app's widget tests; here we pin the GENERATED CODE the app compiles.
  // ===========================================================================

  group('S2.4 D15 — writable write-back dispatches A2uiRendererError', () {
    test('the writable onWrite encodes through the codec and catches '
        'A2uiDataError, dispatching an A2uiRendererError on the surface', () {
      final String allKinds = emit(kindsLibrary, 'AllKindsComponent');
      // The whole closure, in order:
      //   1. no writer path => null
      //   2. else try the write, encoding the Dart value through the codec
      //   3. catch A2uiDataError and dispatch an A2uiRendererError on the node's
      //      surface (the decoder's node parameter is what makes this possible).
      expect(
        allKinds,
        contains(
          "onWriteQuery: raw.writable('query') == null ? null : "
          '(String? value) { try { '
          "raw.writable('query')!.set("
          "value == null ? null : string.encode(value, "
          "A2uiComponentCodecContext(key: 'query', props: raw))); } "
          'on A2uiDataError catch (error) { node.context!.surface.dispatchError( '
          'A2uiRendererError( code: error.code, '
          'surfaceId: node.context!.surface.id, '
          'message: error.message, '
          'path: error.path, '
          '), ); } },',
        ),
        reason:
            'a write that fails validation surfaces as an A2uiRendererError '
            'built from the A2uiDataError and dispatched on '
            'node.context!.surface (D15)',
      );
      // The dispatch is conditional on a writer existing AND an A2uiDataError:
      // a successful set must not dispatch, and the catch names A2uiDataError.
      expect(allKinds, contains('on A2uiDataError catch (error)'));
      expect(allKinds, contains('node.context!.surface.dispatchError('));
      expect(allKinds, contains('A2uiRendererError('));
    });

    test('a writable enum encodes the Dart member back through the generated '
        'codec before writing', () {
      final String picker = emit(kindsLibrary, 'RangePickerComponent');
      // The write-back maps the enum member to its wire value via the codec's
      // encode (which delegates to toJson), never writing the enum object.
      expect(
        picker,
        contains(
          "onWriteRange: raw.writable('range') == null ? null : "
          '(TextAlign? value) { try { '
          "raw.writable('range')!.set("
          "value == null ? null : textAlignCodec.encode(value, "
          "A2uiComponentCodecContext(key: 'range', props: raw))); }",
        ),
      );
      expect(picker, contains('on A2uiDataError catch (error)'));
    });

    test(
      'the write error dispatch needs the node parameter on the decoder',
      () {
        // D15 references `node.context!.surface`, so the decoder MUST carry the
        // ComponentNode parameter — a writable component without it could not
        // dispatch.
        final String allKinds = emit(kindsLibrary, 'AllKindsComponent');
        expect(
          allKinds,
          contains(
            'AllKindsProps allKindsPropsFrom(ComponentProps raw, '
            'ComponentNode<ComponentImplementation> node)',
          ),
        );
      },
    );
  });

  /// The D14 trigger fixture: `FormProps` with ONE required, non-nullable,
  /// single nested-props field (`meta` → `MetaProps`), optionally carrying a
  /// user-provided field-level codec (D9 level 4).
  PropsModel requiredNestedForm({CodecRef? codec}) {
    return PropsModel(
      componentName: 'Form',
      propsClassName: 'FormProps',
      componentClassName: 'FormComponent',
      componentBaseName: r'$FormComponent',
      builderName: '',
      fields: <PropFieldEntry>[
        PropFieldEntry(
          name: 'meta',
          kind: PropFieldKind.nestedProps,
          required: true,
          nullable: false,
          codec: codec,
          nested: PropsModel(
            componentName: 'Meta',
            propsClassName: 'MetaProps',
            componentClassName: 'MetaComponent',
            componentBaseName: r'$MetaComponent',
            builderName: '',
            fields: <PropFieldEntry>[
              PropFieldEntry(
                name: 'id',
                kind: PropFieldKind.string,
                required: false,
                nullable: true,
              ),
            ],
          ),
        ),
      ],
    );
  }

  group('S2.4 D14 — required field guards name the field', () {
    test('a required non-nullable field always carries a fallback chain that '
        'terminates in the shipped per-kind fallback', () {
      // The decoded value never silently reaches a non-nullable constructor
      // parameter: it is followed by `?? <shipped per-kind fallback>` (and by
      // `?? <user codec>.fallback` only when a D9 level-4 codec is declared).
      final String strict = emit(kindsLibrary, 'StrictComponent');
      expect(strict, contains("title: titleDecoded ?? '',"));
      expect(strict, contains('count: countDecoded ?? 0,'));
      expect(strict, contains('visible: visibleDecoded ?? false,'));
      // A required string list falls back to the typed empty list.
      expect(strict, contains('tags: tagsDecoded ?? <String>[],'));
    });

    test('a required enum with no value hard-fails naming the field', () {
      // The one required field kind whose "missing value" guard SURVIVES a
      // release build: the unknown-wire enum check is a `throw FormatException`,
      // not an assert, and the message names `<component>.<field>`.
      final String strict = emit(kindsLibrary, 'StrictComponent');
      expect(
        strict,
        contains(
          "throw FormatException('Strict.side: missing required value')",
        ),
        reason:
            'a required non-nullable enum with no wire value must hard-fail '
            'naming the field (D14); this is the reachable guard',
      );
      expect(
        strict,
        contains(
          "throw FormatException("
          "'Strict.side: ' + sideWire + ' is not a BadgeTone value')",
        ),
        reason: 'a present-but-unknown wire value also hard-fails naming it',
      );
      // The wire local reads through the codec unwrap helper, not the old
      // raw.string recipe.
      expect(
        strict,
        contains(
          "final String sideWire = A2uiCodecContext.asString("
          "A2uiCodec.unwrapDeep(raw['side'])) ?? 'null';",
        ),
      );
    });

    test('a required non-nullable nested object with no fallback is a build '
        'error naming the field (D14)', () {
      // The generated `_MetaPropsCodec` overrides `schema`/`decode`/`encode` only,
      // so its `fallback` is provably null; a shipped per-kind fallback does not
      // exist for a single nested object either. With no Dart default, no rung of
      // the D14 chain can produce a non-null `MetaProps`, so the generator fails
      // the BUILD naming the field and its owner instead of emitting a decode that
      // hands null to `required MetaProps meta`.
      Object? thrown;
      String? source;
      try {
        source = emitter.emitComponent(requiredNestedForm());
      } on Object catch (error) {
        thrown = error;
      }
      expect(
        thrown,
        isA<InvalidGenerationSourceError>(),
        reason: 'the shape must fail the build, not emit. Emitted:\n$source',
      );
      final InvalidGenerationSourceError error =
          thrown! as InvalidGenerationSourceError;
      expect(
        error.message,
        'Field "meta" of "FormProps" is required and non-nullable but has no '
        'Dart default, no codec fallback, and no shipped fallback; the '
        'generator cannot produce a safe decode. Provide a Dart default value '
        'or a codec with a fallback.',
        reason: 'the error names the offending field and its props class',
      );
      expect(
        error.message,
        allOf(contains('"meta"'), contains('"FormProps"')),
        reason: 'the error names the offending field and its owner',
      );
    });

    test('the same field with a field-level codec emits, and still guards '
        'presence naming the field', () {
      // Control for the guard the build error replaced: a user codec (D9 level 4)
      // may carry a runtime fallback the generator cannot prove null, so the chain
      // is satisfiable and emission proceeds — and the required non-nullable
      // presence assert (validate on) still reads the unwrapped raw and names
      // `<component>.<field>: missing required value`.
      final String source = emitter.emitComponent(
        requiredNestedForm(
          codec: CodecRef(
            kind: CodecRefKind.userLeaf,
            schema: const <String, Object?>{'type': 'object'},
            typeArgument: 'MetaProps',
            runtimeExpression: 'myMetaCodec',
            codecClassName: 'MetaPropsCodec',
          ),
        ),
      );
      expect(
        source,
        contains('meta: metaDecoded ?? myMetaCodec.fallback,'),
        reason:
            'only a user-provided codec contributes a `.fallback` rung (D14)',
      );
      expect(
        source,
        contains(
          "assert(A2uiCodec.unwrapDeep(raw['meta']) != null, "
          "'Form.meta: missing required value');",
        ),
        reason:
            'a required non-nullable nested object that decodes to null must '
            'guard presence, naming the field',
      );
      expect(
        source,
        isNot(contains('metaPropsCodec.fallback')),
        reason: 'the GENERATED nested codec has no fallback to append',
      );
    });
  });

  group('S2.4 — one decode call per value field', () {
    test('every non-role value field hoists exactly one `<field>Decoded` '
        'local through a codec', () {
      // The shipped kinds (string/number/boolean/stringList) and the generated
      // kinds (enum/nested) each decode through their codec constant; the role
      // carriers (child/childList/action) keep their raw reads.
      final String allKinds = emit(kindsLibrary, 'AllKindsComponent');
      const List<String> valueFields = <String>[
        'text', // string
        'ratio', // number
        'enabled', // boolean
        'tags', // stringList
        'query', // writable (string)
        'align', // enumerated (generated codec)
        'header', // nestedProps (generated codec)
        'tabs', // arrayOfNestedProps (generated element codec, per element)
      ];
      for (final String field in valueFields) {
        final int decoded = RegExp(
          'final [A-Za-z0-9_<>?,\\s]* ${field}Decoded =',
        ).allMatches(allKinds).length;
        expect(
          decoded,
          1,
          reason:
              'value field "$field" must hoist exactly one `<field>Decoded` '
              'local (one decode call per value field); found $decoded',
        );
      }
      // The role carriers are NOT codec-decoded: no `<field>Decoded` local for
      // them.
      for (final String role in <String>['body', 'items', 'onPress']) {
        expect(
          allKinds,
          isNot(contains('${role}Decoded')),
          reason: 'the role carrier "$role" keeps its raw read, not a codec',
        );
      }
    });

    test('the decode call unwraps the raw value through A2uiCodec.unwrapDeep', () {
      final String allKinds = emit(kindsLibrary, 'AllKindsComponent');
      // Every scalar/list decode reads `A2uiCodec.unwrapDeep(raw['<field>'])`.
      for (final String field in <String>[
        'text',
        'ratio',
        'enabled',
        'tags',
        'query',
        'align',
        'header',
      ]) {
        expect(
          allKinds,
          contains("A2uiCodec.unwrapDeep(raw['$field']),"),
          reason: 'field "$field" decodes the recursively unwrapped raw value',
        );
      }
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
      // Decoder with the per-kind codec recipes.
      expect(
        generated,
        contains(
          'TableProps tablePropsFrom(ComponentProps raw, '
          'ComponentNode<ComponentImplementation> node)',
        ),
      );
      expect(
        generated,
        contains(
          'final List<String>? columnsDecoded = stringList.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['columns']),\n"
          "    A2uiComponentCodecContext(key: 'columns', props: raw),\n"
          '  );',
        ),
      );
      expect(generated, contains('striped: stripedDecoded,'));
      expect(generated, contains('query: queryDecoded,'));
      // The writable field also gets its writer closure (D15: it encodes
      // through the codec and dispatches an A2uiRendererError on A2uiDataError).
      expect(
        generated,
        contains(
          "onWriteQuery: raw.writable('query') == null ? null : "
          '(String? value) { try { '
          "raw.writable('query')!.set("
          "value == null ? null : string.encode(value, "
          "A2uiComponentCodecContext(key: 'query', props: raw))); }",
        ),
      );
      // The enum decodes through its generated codec constant (D11).
      expect(
        generated,
        contains(
          'const A2uiCodec<TextAlign> textAlignCodec = _TextAlignCodec();',
        ),
      );
      expect(generated, contains('align: alignDecoded,'));
      // The enum is hand-written: nothing generates a Choice/fromString shim.
      expect(generated, isNot(contains('TableAlignChoice')));
      expect(generated, isNot(contains('Choice')));
      expect(generated, isNot(contains('fromString')));
      // The nested array-of-object class gains a generated codec constant.
      expect(
        generated,
        contains('const A2uiCodec<TableTab> tableTabCodec = _TableTabCodec();'),
      );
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
        generated,
        contains('tablePropsFrom(raw, node),'),
        reason: 'the decoder call now carries the node (D15)',
      );
      expect(
        RegExp(
          r'static const ComponentSpec spec = ComponentSpec\(\s*'
          r"'Card',\s*_cardSchema,",
        ).hasMatch(generated),
        isTrue,
        reason:
            'the child-bearing base carries its own const carrier, with the '
            "@A2uiGenComponent name as the carrier's first positional argument "
            'and the extracted schema const as its second (D27)',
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
    // `ComponentProps` — and decodes every value field through a codec
    // (S2.4), using the `A2uiFunctionCodecContext`. The role carriers keep
    // their raw-map reads; the writable/child/action kinds fail the build.
    late final String allKinds;

    setUpAll(() {
      allKinds = emitFn(functionLibrary, 'AllKindsFunction');
    });

    test('the decoder is <camel>ArgsFrom over a raw map + DataContext '
        'returning the args class', () {
      expect(
        allKinds,
        contains(
          'AllKindsArgs allKindsArgsFrom(Map<String, Object?> raw, '
          'DataContext context)',
        ),
        reason:
            'the decoder signature the contract spells (S2.4): '
            '<ArgsClass> <camel>ArgsFrom(Map<String, Object?> raw, '
            'DataContext context) — the DataContext is threaded to the '
            'function codec context',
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

    test('string / number / boolean decode through their shipped codec', () {
      // All three are required *nullable*: the decoded local is passed
      // straight, read through the function codec context.
      expect(
        allKinds,
        contains(
          'final String? textDecoded = string.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['text']),\n"
          "    A2uiFunctionCodecContext(key: 'text', args: raw, "
          'dataContext: context),\n'
          '  );',
        ),
      );
      expect(allKinds, contains('text: textDecoded,'));
      expect(
        allKinds,
        contains(
          'final double? ratioDecoded = number.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['ratio']),\n"
          "    A2uiFunctionCodecContext(key: 'ratio', args: raw, "
          'dataContext: context),\n'
          '  );',
        ),
      );
      expect(allKinds, contains('ratio: ratioDecoded,'));
      expect(
        allKinds,
        contains(
          'final bool? enabledDecoded = boolean.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['enabled']),\n"
          "    A2uiFunctionCodecContext(key: 'enabled', args: raw, "
          'dataContext: context),\n'
          '  );',
        ),
      );
      expect(allKinds, contains('enabled: enabledDecoded,'));
    });

    test('stringList decodes through the shipped stringList codec', () {
      // Required and non-nullable: the decoded local still flows through the
      // D14 chain (the shipped `<String>[]` fallback is appended) — same as the
      // component pin and the args-route D14 pins.
      expect(
        allKinds,
        contains(
          'final List<String>? tagsDecoded = stringList.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['tags']),\n"
          "    A2uiFunctionCodecContext(key: 'tags', args: raw, "
          'dataContext: context),\n'
          '  );',
        ),
      );
      expect(allKinds, contains('tags: tagsDecoded ?? <String>[],'));
    });

    test(
      'the raw-map list helper is emitted and dedups under the emitted set',
      () {
        // The emitter still produces the raw-map `_a2uiListFrom` backing helper
        // for an args class carrying a list-kind field (`needsListHelper`),
        // deduped under 'list' across the part file.
        expect(
          allKinds,
          contains('List<Object?> _a2uiListFrom(Object? value) =>'),
          reason:
              'a raw map has no list method, so the backing helper is emitted '
              'once when the args class has a list-kind field',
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
          isNot(contains('List<Object?> _a2uiListFrom(Object? value)')),
          reason: 'the helper is emitted once per emitted set, like the writer',
        );
      },
    );

    test('enumerated decodes through the generated <enum>Codec constant', () {
      // D11: a structural enum gains a generated codec constant; the args
      // field decodes through it, not through a hand-written fromJson recipe.
      expect(
        allKinds,
        contains(
          'const A2uiCodec<TextAlign> textAlignCodec = _TextAlignCodec();',
        ),
      );
      expect(
        allKinds,
        contains(
          'final TextAlign? alignDecoded = textAlignCodec.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['align']),\n"
          "    A2uiFunctionCodecContext(key: 'align', args: raw, "
          'dataContext: context),\n'
          '  );',
        ),
      );
      expect(allKinds, contains('align: alignDecoded,'));
      expect(allKinds, isNot(contains('Choice')));
    });

    // The args route's enum contract (S2.4): the generated codec constant owns
    // the hand-written enum's `fromJson`/`toJson` halves, and the unknown-wire
    // hard fail rides the decoded local. These are the args-route twins of the
    // component-route pins further down (and of the enum round-trip contract the
    // `enum_round_trip_test.dart` args group used to carry before the 0.4.0
    // rewrite deleted it).
    test(
      'the args enum codec delegates decode to the hand-written fromJson',
      () {
        expect(
          allKinds,
          contains(
            'final class _TextAlignCodec extends A2uiCodec<TextAlign> {',
          ),
          reason: 'the args chunk owns the generated codec class',
        );
        expect(
          allKinds,
          contains(
            'TextAlign? decode(Object? raw, A2uiCodecContext ctx) =>\n'
            '      TextAlign.fromJson(A2uiCodecContext.asString(raw));',
          ),
          reason:
              'the codec body delegates to the hand-written fromJson over the '
              'codec context\'s string read — the round-trip contract',
        );
        expect(
          allKinds,
          contains(
            'Object? encode(TextAlign value, A2uiCodecContext ctx) => '
            'value.toJson();',
          ),
          reason: 'the encode half writes the member\'s wire value back',
        );
        expect(
          allKinds,
          isNot(contains("align: TextAlign.fromJson(raw['align'] as String?)")),
          reason: 'the pre-S2.4 inline recipe must not return',
        );
        expect(
          allKinds,
          contains(_enumHardFail('allKinds.align', 'alignWire', 'TextAlign')),
          reason:
              'the args route keeps the release-safe hard fail (the label is '
              'the function name + field name)',
        );
        expect(
          allKinds,
          contains(
            "final String alignWire = A2uiCodecContext.asString("
            "A2uiCodec.unwrapDeep(raw['align'])) ?? 'null';",
          ),
          reason: 'the check reads the wire value through the codec unwrap',
        );
        expect(
          allKinds,
          contains(
            _enumWireMessage('allKinds.align', 'alignWire', 'TextAlign'),
          ),
          reason: 'the message carries the raw wire string, never the enum',
        );
        expect(
          allKinds,
          isNot(contains(_enumAssertCheck('TextAlign'))),
          reason: 'the enum unknown-value check must not ride an assert',
        );
        expect(
          allKinds,
          contains("alignWire != 'null'"),
          reason: 'only a PRESENT-but-unknown wire value fires the check',
        );
      },
    );

    group('an args enum field opting out of validation', () {
      const String kArgsEnumOptOut =
          '''
$_kCoreEnums
$_kSdkStandInsComponentRoute
$_kTextAlignEnum

abstract class \$AlignTextFunction extends FunctionImplementation {}

@A2uiGenFunction('alignText', returnType: A2uiReturnType.string)
class AlignTextFunction extends \$AlignTextFunction {
  const AlignTextFunction();

  static String call(AlignArgs args, DataContext context) =>
      throw UnimplementedError();
}

@A2uiGenProps()
abstract class AlignArgs({
  /// Header alignment
  @A2uiGenProp() final TextAlign? align,
  /// Footer alignment
  @A2uiGenProp(validate: false)
  final TextAlign? looseAlign,
}) with _\$AlignArgs;

mixin _\$AlignArgs {
  TextAlign? get align;
  TextAlign? get looseAlign;
}
''';

      late final String optOut;

      setUpAll(() async {
        final LibraryElement library = await _resolveFunctionHost(
          kArgsEnumOptOut,
          'package:my_app/lib/args_enum_opt_out.dart',
        );
        optOut = emitFn(library, 'AlignTextFunction');
      });

      test('the opted-out sibling decodes through the same codec and carries '
          'no check', () {
        expect(
          optOut,
          contains(
            'const A2uiCodec<TextAlign> textAlignCodec = '
            '_TextAlignCodec();',
          ),
          reason: 'one codec constant serves both enum fields',
        );
        expect(
          optOut,
          contains(
            'final TextAlign? looseAlignDecoded = textAlignCodec.decode(\n'
            "    A2uiCodec.unwrapDeep(raw['looseAlign']),\n"
            "    A2uiFunctionCodecContext(key: 'looseAlign', args: raw, "
            'dataContext: context),\n'
            '  );',
          ),
          reason: '`validate: false` does not drop the codec read',
        );
        expect(optOut, contains('looseAlign: looseAlignDecoded,'));
        expect(
          optOut,
          isNot(contains('looseAlignWire')),
          reason: 'the opted-out field gets no wire local',
        );
        expect(
          optOut,
          isNot(
            contains(
              _enumHardFail(
                'alignText.looseAlign',
                'looseAlignWire',
                'TextAlign',
              ),
            ),
          ),
          reason: 'the opted-out field carries no unknown-wire throw',
        );
        // The validated sibling still carries exactly one check.
        expect(
          optOut,
          contains(_enumHardFail('alignText.align', 'alignWire', 'TextAlign')),
        );
        expect(
          'alignText.align: '.allMatches(optOut).length,
          1,
          reason: 'exactly one enum check: the validated field\'s',
        );
      });
    });

    test(
      'nestedProps decodes one object through the generated nested codec',
      () {
        // D11: the nested props class gains a generated codec constant whose
        // decode routes through the generated `<camel>From` sub-decoder; the
        // args route passes the raw map's `Object?` entry.
        expect(
          allKinds,
          contains(
            'const A2uiCodec<HeaderProps> headerPropsCodec = '
            '_HeaderPropsCodec();',
          ),
        );
        expect(
          allKinds,
          contains(
            'final HeaderProps? headerDecoded = headerPropsCodec.decode(\n'
            "    A2uiCodec.unwrapDeep(raw['header']),\n"
            "    A2uiFunctionCodecContext(key: 'header', args: raw, "
            'dataContext: context),\n'
            '  );',
          ),
        );
        expect(allKinds, contains('header: headerDecoded,'));
        expect(
          allKinds,
          contains('HeaderProps? headerPropsFrom(Object? value)'),
        );
      },
    );

    test('arrayOfNestedProps decodes per element through the generated '
        'element codec (D10 assembly)', () {
      expect(
        allKinds,
        contains(
          'const A2uiCodec<HeaderProps> headerPropsCodec = '
          '_HeaderPropsCodec();',
        ),
      );
      expect(
        allKinds,
        contains('final List<HeaderProps>? tabsDecoded = tabsRaw is List'),
      );
      expect(
        allKinds,
        contains(
          '.map((Object? item) => headerPropsCodec.decode('
          'A2uiCodec.unwrapDeep(item), ',
        ),
      );
      expect(allKinds, contains('.whereType<HeaderProps>()'));
      expect(allKinds, contains('tabs: tabsDecoded,'));
    });
  });

  group('emitFunction: requiredness and fallbacks', () {
    late final String strict;

    setUpAll(() {
      strict = emitFn(functionLibrary, 'StrictFunction');
    });

    test('required non-nullable scalars fall back to the shipped zero value '
        '(D14)', () {
      // Same rule as the component decoder: the decoded local flows through the
      // D14 chain to the shipped per-kind fallback. An `int` field decodes
      // through the `integer` codec.
      expect(strict, contains('final String? titleDecoded = string.decode('));
      expect(strict, contains("title: titleDecoded ?? '',"));
      expect(strict, contains('final int? countDecoded = integer.decode('));
      expect(strict, contains('count: countDecoded ?? 0,'));
      expect(strict, contains('final bool? visibleDecoded = boolean.decode('));
      expect(strict, contains('visible: visibleDecoded ?? false,'));
    });

    test('required scalars with a default fall back to the default (D14)', () {
      expect(strict, contains("variant: variantDecoded ?? 'body' ?? '',"));
    });

    test(
      'a required enum with a default falls back through fromJson (D14)',
      () {
        expect(
          strict,
          contains(
            "tone: toneDecoded ?? BadgeTone.fromJson('warn') ?? "
            'BadgeTone.info,',
          ),
          reason:
              'default-mapped fallback: ?? <EnumType>.fromJson(<wire>) then '
              'the codec/shipped fallback — the component decoder\'s rule '
              'transplanted onto the args route',
        );
      },
    );

    test('a required enum without a default decodes FIRST, then falls back '
        'to the first member (D14)', () {
      expect(
        strict,
        contains('final BadgeTone? sideDecoded = badgeToneCodec.decode('),
      );
      expect(
        strict,
        contains('side: sideDecoded ?? BadgeTone.info,'),
        reason:
            'the wire value must drive the decode; the first declared '
            'member is only the fallback (A2UIGEN_ISSUE #1)',
      );
      expect(strict, isNot(contains('side: BadgeTone.info,\n')));
    });

    test(
      'required nullable and optional fields are decoded without a fallback',
      () {
        final String allKinds = emitFn(functionLibrary, 'AllKindsFunction');
        expect(allKinds, contains('text: textDecoded,'));
        expect(allKinds, contains('ratio: ratioDecoded,'));
        expect(allKinds, contains('enabled: enabledDecoded,'));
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
        contains(
          'OpenUrlFunction.call(openUrlArgsFrom(args, context), context);',
        ),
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
        'OpenUrlFunction.call(openUrlArgsFrom(args, context), context);',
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
        contains('formatPriceArgsFrom(args, context)'),
        reason:
            'execute decodes first (the generated execute decodes '
            'the raw map into the typed record, reusing the decoder '
            'recipes, and threads the DataContext to the args decoder)...',
      );
      expect(
        source,
        contains(
          'FormatPriceFunction.call(formatPriceArgsFrom(args, context), '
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
  @A2uiGenProp(writable: A2uiWritable()) String? query,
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
  /// Column headers
  @A2uiGenProp(minItems: 1)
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
  /// Column headers
  @A2uiGenProp(minItems: 1)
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
  /// Column headers
  @A2uiGenProp(minItems: 1, validate: false)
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
  /// Column headers
  @A2uiGenProp(minItems: 1, validate: true)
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

  /// The required-enum fixture: `tone` is required + non-nullable with a Dart
  /// default (the member's wire value is what folds), so the assert fires when
  /// the wire value decodes to null.
  const String kRequiredEnum =
      '''
$kValidateAnnotations
$_kSdkStandIns
$_kBadgeToneEnum

@A2uiGenProps()
abstract class BadgeProps({
  @A2uiGenProp(required: true) final BadgeTone tone = BadgeTone.warn,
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
      // of the pin. S2.4: the check rides the decoded local (the field read is
      // now `columnsDecoded`), not the raw list recipe.
      final String table = emitTable(validatedTable);
      expect(
        table,
        contains(
          "assert((columnsDecoded ?? const []).length >= 1, 'Table.columns: "
          "expected at least 1 item')",
        ),
        reason: 'the minItems check sits on the decoded local (S2.4)',
      );
      expect(
        table,
        contains('final List<String>? columnsDecoded = stringList.decode('),
        reason: 'the field is decoded through the shipped stringList codec',
      );
    });

    test('an enum field decodes through the generated codec and hard-fails an '
        'unknown wire value with the pinned message', () {
      // S2.4: the enum decodes through its generated codec constant; the
      // unknown-wire check is a release-safe `throw FormatException` (П11)
      // whose message carries the raw wire string read through the codec
      // unwrap helper.
      final String table = emitTable(validatedTable);
      expect(
        table,
        contains(
          'const A2uiCodec<TextAlign> textAlignCodec = _TextAlignCodec();',
        ),
        reason: 'the enum decodes through its generated codec (D11)',
      );
      expect(
        table,
        contains('final TextAlign? alignDecoded = textAlignCodec.decode('),
        reason: 'the field decodes through the generated codec',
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
        reason:
            'the check still fires only on a PRESENT-but-unknown wire '
            'value; an absent one stays null',
      );
    });

    test('a required non-nullable Dynamic scalar carries no presence assert', () {
      // `caption` is a required String, which emits the DynamicString union:
      // it may bind a not-yet-set path, so the unwrapped value is legitimately
      // null and the codegen presence assert is dropped (the schema validates
      // presence). The D14 release-mode fallback stays.
      final String table = emitTable(validatedTable);
      expect(
        table,
        contains("caption: captionDecoded ?? ''"),
        reason: 'the release-mode D14 fallback is unchanged',
      );
      expect(
        table,
        isNot(contains("assert(A2uiCodec.unwrapDeep(raw['caption']) != null,")),
        reason: 'a binding-capable scalar carries no presence assert',
      );
    });

    test('validate: false at the component level emits no check at all', () {
      // false means emit NO check at all — the decoder keeps the D14 fallback.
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
      // The decoded locals and their D14 fallbacks are still there (the release
      // path carries them).
      expect(
        table,
        contains('final List<String>? columnsDecoded = stringList.decode('),
      );
      expect(table, contains("caption: captionDecoded ?? ''"));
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
          reason:
              'the other validated fields keep their checks — the enum '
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

    test('an unknown tone wire value hard-fails the enum decode through the '
        'codec fallback', () {
      // The enum check on the D14 fallback spelling (the decoded local plus the
      // wire-default Dart fallback and the shipped first-member fallback): the
      // wire value that decodes to null must HARD-FAIL — П11 keeps the
      // release-safe `throw FormatException`. Same message, same wire local,
      // which now reads through the codec unwrap helper.
      final String badge = emit(requiredEnum, 'BadgeComponent');
      expect(
        badge,
        contains(
          "tone: toneDecoded ?? BadgeTone.fromJson('warn') ?? "
          'BadgeTone.info',
        ),
        reason:
            'the raw wire read is decoded first; the wire default is '
            'the release fallback',
      );
      expect(
        badge,
        contains(_enumWireMessage('Badge.tone', 'toneWire', 'BadgeTone')),
        reason:
            'the message text is unchanged — only the failing vehicle '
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
        reason:
            'a missing wire value still takes the presence spelling; '
            'only a present-but-unknown value is "not a BadgeTone value"',
      );
      expect(
        badge,
        contains(
          "final String toneWire = A2uiCodecContext.asString("
          "A2uiCodec.unwrapDeep(raw['tone'])) ?? 'null';",
        ),
        reason: 'the wire local reads through the codec unwrap helper (S2.4)',
      );
    });

    test(
      'the emitted schema map is identical whether validation is on or off',
      () {
        // The flag is Dart-only ergonomics — never emitted into the schema.
        Map<String, Object?> schemaOf(LibraryElement library) {
          final SchemaAssembler schemaEmitter = SchemaAssembler();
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
  // SKIPPED (with a comment) for a class carrying a `writable: A2uiWritable()`
  // field;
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
  /// Column headers
  @A2uiGenProp() required final List<String> columns,
  final bool? striped = false,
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
  /// Heading
  @A2uiGenProp() required final String? title,
  final List<CardTab>? tabs,
}) with _\$CardProps;

mixin _\$CardProps {
  String? get title;
  List<CardTab>? get tabs;
}

@A2uiGenProps()
abstract class CardTab({
  required final String label,
  final int? span = 1,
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
  @A2uiGenProp(writable: A2uiWritable()) String? query,
  /// Label
  @A2uiGenProp() final String? label,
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
        'writable: A2uiWritable() field', () {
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
      // A `writable: A2uiWritable()` field is a two-way contract: the mixin supplies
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
      // S2.4: the nested route decodes each field through its codec inside the
      // generated sub-decoder, which still takes the runtime `Object?` value
      // (single-nested) / `List<Object?>` items (array), and builds the nested
      // concrete.
      expect(
        nested,
        contains('ChartProps? chartPropsFrom(Object? value)'),
        reason:
            'the single-nested sub-decoder still takes the value '
            'raw.value(...) returns',
      );
      expect(nested, isNot(contains('chartPropsFrom(Map<Object?, Object?>? ')));
      expect(
        listOfNested,
        contains('List<ChartProps> chartPropsListFrom(List<Object?> items)'),
      );
    });

    test('the nestedProps sub-decoder decodes List<num> through the codec', () {
      expect(
        nested,
        contains(
          'final List<num>? valuesDecoded = numberList.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['values']),\n"
          "    A2uiComponentCodecContext(key: 'values', props: raw),\n"
          '  );',
        ),
        reason:
            'the *From sub-decoder decodes the item-map entry through the '
            'shipped numberList codec (the sub-decoder wraps the item map in a '
            'ComponentProps named `raw`)',
      );
      expect(nested, contains('values: valuesDecoded,'));
    });

    test('the nestedProps sub-decoder decodes List<int> through the codec', () {
      expect(
        nested,
        contains(
          'final List<int>? levelsDecoded = numberList.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['levels']),\n",
        ),
      );
      expect(nested, contains('levels: levelsDecoded,'));
    });

    test(
      'the nestedProps sub-decoder decodes List<double> through the codec',
      () {
        expect(
          nested,
          contains(
            'final List<double>? seriesDecoded = numberList.decode(\n'
            "    A2uiCodec.unwrapDeep(raw['series']),\n",
          ),
        );
        expect(nested, contains('series: seriesDecoded,'));
      },
    );

    test(
      'the arrayOfNestedProps sub-decoder applies the same codec recipe',
      () {
        expect(
          listOfNested,
          contains(
            'final List<num>? valuesDecoded = numberList.decode(\n'
            "    A2uiCodec.unwrapDeep(raw['values']),\n",
          ),
          reason:
              'the *ListFrom sub-decoder decodes the same item map, so the '
              'numberList codec is symmetric with the *From half',
        );
        expect(
          listOfNested,
          contains(
            'final List<int>? levelsDecoded = numberList.decode(\n'
            "    A2uiCodec.unwrapDeep(raw['levels']),\n",
          ),
        );
      },
    );

    test('a required non-nullable nested numberList flows through the D14 '
        'chain', () {
      // Same codec as the optional route; the required non-nullable route
      // differs by carrying the D14 fallback chain (the shipped typed list).
      expect(
        nested,
        contains(
          'final List<num>? requiredValuesDecoded = numberList.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['requiredValues']),\n",
        ),
      );
      expect(
        nested,
        contains('requiredValues: requiredValuesDecoded ?? <num>[],'),
        reason:
            'a required non-nullable nested numberList cannot fall back to '
            'null; the D14 chain terminates in the shipped typed list',
      );
    });

    test('the required non-nullable stringList recipe is unchanged (control)', () {
      // The required non-nullable stringList already decodes to a list; the
      // numberList route differs only in the codec, not the presence semantics.
      expect(
        nested,
        contains(
          'final List<String>? requiredLabelsDecoded = stringList.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['requiredLabels']),\n",
        ),
      );
      expect(
        nested,
        contains('requiredLabels: requiredLabelsDecoded ?? <String>[],'),
      );
    });

    test('the nested numberList recipe is not a raw map passthrough', () {
      // Positive pin on the bug: the field decodes through the codec, not a
      // bare `map['values']` passthrough.
      expect(nested, isNot(contains("values: map['values'],")));
      expect(
        nested,
        contains('final List<num>? valuesDecoded = numberList.decode('),
      );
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

    test('an optional any prop decodes through the shipped any codec', () {
      expect(
        _readOf(component, 'payload'),
        'payloadDecoded',
        reason:
            'a PropFieldKind.any component prop passes the resolved raw value '
            'through the codec decode (S2.4), not a hardcoded null',
      );
      expect(
        component,
        contains(
          'final Object? payloadDecoded = any.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['payload']),\n"
          "    A2uiComponentCodecContext(key: 'payload', props: raw),\n"
          '  );',
        ),
      );
    });

    test('a required nullable any prop decodes through the shipped any codec', () {
      // A required *nullable* field is passed straight (the scalar rule): null
      // is a legal value, so no fallback may trail the decoded local.
      expect(_readOf(component, 'meta'), 'metaDecoded');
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
        contains(
          'PayloadProps payloadPropsFrom(ComponentProps raw, '
          'ComponentNode<ComponentImplementation> node)',
        ),
      );
      expect(component, contains('payloadPropsFrom(raw, node),'));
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

    test('an optional stringList decodes through the codec and is '
        'presence-aware via the decoded local', () {
      expect(
        component,
        contains(
          'final List<String>? tagsDecoded = stringList.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['tags']),\n"
          "    A2uiComponentCodecContext(key: 'tags', props: raw),\n"
          '  );',
        ),
      );
      // An optional/nullable list is passed straight: the decoded local is null
      // when the key is absent (the codec returns null for a non-list), so an
      // absent key and an explicit null both decode to null, while a present
      // empty list decodes to [].
      expect(_readOf(component, 'tags'), 'tagsDecoded');
    });

    test('an optional numberList decodes through the codec', () {
      expect(
        component,
        contains(
          'final List<num>? valuesDecoded = numberList.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['values']),\n",
        ),
      );
      expect(_readOf(component, 'values'), 'valuesDecoded');
    });

    test('an optional int-spelled numberList decodes through the codec', () {
      expect(
        component,
        contains(
          'final List<int>? levelsDecoded = numberList.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['levels']),\n",
        ),
      );
      expect(_readOf(component, 'levels'), 'levelsDecoded');
    });

    test('a required non-nullable stringList still decodes to a list', () {
      // The unchanged half of the contract: the type forbids null, so the
      // decoded local flows through the D14 chain to the shipped typed list.
      expect(
        component,
        contains(
          'final List<String>? requiredTagsDecoded = stringList.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['requiredTags']),\n",
        ),
      );
      expect(
        _readOf(component, 'requiredTags'),
        'requiredTagsDecoded ?? <String>[]',
      );
    });

    test('a required non-nullable numberList still decodes to a list', () {
      expect(
        component,
        contains(
          'final List<num>? requiredValuesDecoded = numberList.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['requiredValues']),\n",
        ),
      );
      expect(
        _readOf(component, 'requiredValues'),
        'requiredValuesDecoded ?? <num>[]',
      );
    });

    test('the structural childList read is unchanged (control)', () {
      // childList is a ComponentNode list the SDK owns: it is a role carrier,
      // so the read stays the plain accessor (no codec).
      expect(_readOf(component, 'items'), "raw.children('items')");
    });

    // --- nested route --------------------------------------------------------

    test('a nested optional stringList decodes through the codec', () {
      expect(
        nested,
        contains(
          'final List<String>? tagsDecoded = stringList.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['tags']),\n",
        ),
      );
      expect(_readOf(nested, 'tags'), 'tagsDecoded');
    });

    test('a nested optional numberList decodes through the codec', () {
      expect(
        nested,
        contains(
          'final List<num>? valuesDecoded = numberList.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['values']),\n",
        ),
      );
      expect(_readOf(nested, 'values'), 'valuesDecoded');
    });

    test(
      'the arrayOfNestedProps sub-decoder decodes through the codec too',
      () {
        expect(
          listOfNested,
          contains(
            'final List<String>? tagsDecoded = stringList.decode(\n'
            "    A2uiCodec.unwrapDeep(raw['tags']),\n",
          ),
          reason: 'the *From and *ListFrom halves must agree',
        );
        expect(
          listOfNested,
          contains(
            'final List<num>? valuesDecoded = numberList.decode(\n'
            "    A2uiCodec.unwrapDeep(raw['values']),\n",
          ),
        );
      },
    );

    test('a required non-nullable nested stringList still decodes to a list '
        '(control)', () {
      for (final String chunk in <String>[nested, listOfNested]) {
        expect(
          _readOf(chunk, 'requiredTags'),
          'requiredTagsDecoded ?? <String>[]',
        );
      }
    });

    test(
      'a required non-nullable nested numberList still decodes to a list',
      () {
        for (final String chunk in <String>[nested, listOfNested]) {
          expect(
            _readOf(chunk, 'requiredValues'),
            'requiredValuesDecoded ?? <num>[]',
          );
        }
      },
    );

    // --- args route ----------------------------------------------------------

    test('an optional args stringList decodes through the codec', () {
      expect(
        args,
        contains(
          'final List<String>? tagsDecoded = stringList.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['tags']),\n"
          "    A2uiFunctionCodecContext(key: 'tags', args: raw, "
          'dataContext: context),\n'
          '  );',
        ),
      );
      expect(_readOf(args, 'tags'), 'tagsDecoded');
    });

    test('an optional args numberList decodes through the codec', () {
      expect(
        args,
        contains(
          'final List<num>? valuesDecoded = numberList.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['values']),\n",
        ),
      );
      expect(_readOf(args, 'values'), 'valuesDecoded');
    });

    test('an optional args booleanList decodes through the codec', () {
      expect(
        args,
        contains(
          'final List<bool>? flagsDecoded = booleanList.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['flags']),\n",
        ),
      );
      expect(_readOf(args, 'flags'), 'flagsDecoded');
    });

    test('a required non-nullable args list still decodes to a list', () {
      expect(
        _readOf(args, 'requiredTags'),
        'requiredTagsDecoded ?? <String>[]',
      );
      expect(
        _readOf(args, 'requiredValues'),
        'requiredValuesDecoded ?? <num>[]',
      );
    });

    test('the three routes decode the same field through the same codec '
        '(symmetry)', () {
      // Each route hoists a `<field>Decoded` local for the same optional list
      // field; the component/nested routes use the component codec context and
      // the args route the function codec context.
      expect(component, contains('final List<String>? tagsDecoded ='));
      expect(nested, contains('final List<String>? tagsDecoded ='));
      expect(args, contains('final List<String>? tagsDecoded ='));
      expect(
        component,
        contains("A2uiComponentCodecContext(key: 'tags', props: raw)"),
      );
      expect(
        args,
        contains(
          "A2uiFunctionCodecContext(key: 'tags', args: raw, "
          'dataContext: context)',
        ),
      );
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

    test('the call site reads the resolved value through the codec decode '
        'local (S2.4)', () {
      // S2.4: the field value is the decoded local, not a direct sub-decoder
      // call. The raw resolved value still reaches the sub-decoder — the
      // generated codec's decode routes through it — so the Defect 2 read
      // survives, just one level deeper.
      expect(_readOf(component, 'header'), 'headerDecoded');
      expect(
        component,
        contains(
          'final HeaderProps? headerDecoded = headerPropsCodec.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['header']),\n",
        ),
        reason:
            'the field decodes the resolved value through the generated '
            'nested codec (which calls headerPropsFrom)',
      );
      expect(
        component,
        contains(
          'HeaderProps? decode(Object? raw, A2uiCodecContext ctx) => '
          'headerPropsFrom(raw);',
        ),
        reason:
            'the generated codec still routes decode through the '
            'Object?-typed sub-decoder',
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
        RegExp(r'A2uiCodec\.unwrapDeep\(' + RegExp.escape(parameter) + r'\)')
            .hasMatch(nested.body),
        isTrue,
        reason:
            'the value may be a resolved binding wrapping the object map, so '
            'the decoder unwraps the parameter before matching it (S2.4 uses '
            'A2uiCodec.unwrapDeep): ${nested.body}',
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
        contains('_HeaderProps('),
        reason: 'the valid-map arm still builds the nested props instance',
      );
    });

    test('the field recipes decode through the codec, per kind', () {
      // S2.4: inside the validated-map arm each field decodes through its
      // codec (the sub-decoder wraps the item map in a `ComponentProps raw`),
      // not through the old `ComponentProps.asString/asNumber` statics.
      final _Decoder nested = _decoderNamed(component, 'headerPropsFrom');
      expect(
        nested.body,
        contains(
          'final String? titleDecoded = string.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['title']),\n",
        ),
      );
      expect(
        nested.body,
        contains(
          'final bool? flagDecoded = boolean.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['flag']),\n",
        ),
      );
      // The enum field decodes through its generated codec constant (D11).
      expect(
        nested.body,
        contains(
          'final TextAlign? alignDecoded = textAlignCodec.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['align']),\n",
        ),
      );
      expect(
        nested.body,
        contains(
          'final List<String>? labelsDecoded = stringList.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['labels']),\n",
        ),
      );
      expect(
        nested.body,
        contains(
          'final List<num>? valuesDecoded = numberList.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['values']),\n",
        ),
      );
    });

    test('the array-of-nested-props contract is unchanged', () {
      // S2.4: the array-of-nested field is assembled per element through the
      // generated element codec (D10), so the `headers` field value is the
      // decoded local — not a `raw.list` sub-decoder call. The `*ListFrom`
      // sub-decoder is still emitted with its `List<Object?> items` contract
      // (unchanged by Defect 2), even though the codec route no longer calls it.
      final _Decoder list = _decoderNamed(listOfNested, 'headerPropsListFrom');
      expect(
        list.params,
        'List<Object?> items',
        reason:
            'the list half takes a List<Object?>; widening it to Object? '
            'would change a contract this defect does not touch',
      );
      expect(_readOf(listOfNested, 'headers'), 'headersDecoded');
      // Defect 2 moved the unwrap-and-match step into the shared single
      // sub-decoder, so the list half now delegates each element to it rather
      // than re-spelling the map match. The per-element contract is unchanged
      // end to end — it just lives one level down, which the last assertion
      // pins so the pair cannot silently drop the unwrap.
      expect(
        list.body,
        contains('for (final Object? item in items)'),
        reason: 'the list half still iterates the elements as Object?',
      );
      expect(
        list.body,
        contains(
          'if (headerPropsFrom(item) case final HeaderProps value) value,',
        ),
        reason:
            'each element is handed to the single Object? sub-decoder and '
            'dropped when it decodes to null',
      );
      expect(
        list.body,
        isNot(contains('raw.list(')),
        reason: 'the list half reads its parameter, not the enclosing raw map',
      );
      final _Decoder single = _decoderNamed(listOfNested, 'headerPropsFrom');
      expect(
        single.body,
        contains(
          'if (A2uiCodec.unwrapDeep(value) case final Map<Object?, Object?> '
          'map)',
        ),
        reason:
            'the unwrap-to-map proof the list half used to carry now rides the '
            'shared sub-decoder every element is delegated to',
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
      // S2.4: the args field decodes through the generated nested codec.
      expect(_readOf(args, 'header'), 'headerDecoded');
      expect(
        args,
        contains(
          'final HeaderProps? headerDecoded = headerPropsCodec.decode(\n'
          "    A2uiCodec.unwrapDeep(raw['header']),\n",
        ),
      );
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

    test('the emitted decoder type-checks against an Object? call site '
        '(S2.4 codec harness)', () async {
      // The strongest form of the contract, restated for S2.4: the sub-decoder
      // and an `Object?` call site, spliced into a library that mirrors the
      // SDK's ComponentProps AND the codec runtime (A2uiCodec / A2uiCodecContext
      // / the shipped codec constants / the generated codec + concrete), must
      // compile. Against the old map-typed sub-decoder this fails with
      // `argument_type_not_assignable` — an `Object?` handed to a
      // `Map<Object?, Object?>?` parameter.
      final _Decoder nested = _decoderNamed(component, 'headerPropsFrom');
      await _expectDecoderTypeChecks(
        decoder: nested.declaration,
        call: "headerPropsFrom(raw['header'])",
        receiver:
            "const ComponentProps raw = ComponentProps(<String, Object?>{});",
      );
    });

    test('the emitted args decoder type-checks against the raw map entry '
        '(S2.4 codec harness)', () async {
      // The args route reads `raw['header']` (an `Object?` from the raw map)
      // straight into the SAME Object?-typed sub-decoder.
      final _Decoder nested = _decoderNamed(args, 'headerPropsFrom');
      await _expectDecoderTypeChecks(
        decoder: nested.declaration,
        call: "headerPropsFrom(raw['header'])",
        receiver: "final Map<String, Object?> raw = <String, Object?>{};",
      );
    });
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
      _ => fail(
        'expected a map or list literal after the type arguments: '
        '"$remaining"',
      ),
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
    final Match? number = RegExp(r'-?[0-9]+(\.[0-9]+)?')
        .matchAsPrefix(_source, _at);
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
        'the generated nested sub-decoder and its Object? call site must '
        'compile against the S2.4 codec runtime (A2UIGEN_ISSUE Defect 2). '
        'Diagnostics:\n$report\nSpliced source:\n$source',
  );
}

/// The harness [_expectDecoderTypeChecks] analyzes: the S2.4 codec runtime a
/// generated sub-decoder references — the SDK's `ComponentProps`, the
/// `A2uiCodec` / `A2uiCodecContext` / `A2uiComponentCodecContext` contract, the
/// shipped codec constants, the generated `<type>Codec` constant, and the
/// generated `_<Props>` concrete — transcribed from
/// `package:a2uigen_annotation`'s `codec.dart` / `codecs.dart`.
///
/// The concrete's constructor takes `Object?` parameters on purpose: which
/// codec a scalar decodes through (and whether a `?? <fallback>` chain trails
/// it) is a different contract, pinned by the per-kind groups above. Declaring
/// the constructor loosely keeps this test about the one thing Defect 2 is
/// about — the sub-decoder's parameter type against the `Object?` the caller
/// passes in.
const String _kDecoderHarnessSource = r'''
class ResolvedBinding<T> {
  const ResolvedBinding(this.value);

  final T value;
}

class ComponentProps {
  const ComponentProps(this._values);

  final Map<String, Object?> _values;

  Object? operator [](String key) => _values[key];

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
      value is ResolvedBinding<Object?> ? unwrap(value.value) : value;
}

abstract base class A2uiCodec<T> {
  const A2uiCodec();

  Map<String, Object?> get schema;

  T? decode(Object? raw, A2uiCodecContext ctx);

  Object? encode(T value, A2uiCodecContext ctx);

  T? get fallback => null;

  static Object? unwrapDeep(Object? value) {
    Object? current = value;
    while (current is ResolvedBinding<Object?>) {
      current = current.value;
    }
    if (current is List) {
      return <Object?>[for (final Object? item in current) unwrapDeep(item)];
    }
    if (current is Map) {
      return <String, Object?>{
        for (final MapEntry<Object?, Object?> entry in current.entries)
          '${entry.key}': unwrapDeep(entry.value),
      };
    }
    return current;
  }
}

sealed class A2uiCodecContext {
  const A2uiCodecContext({required this.key});

  final String key;

  Object? sibling(String name);

  static Object? unwrap(Object? value) => ComponentProps.unwrap(value);

  static String? asString(Object? value) => ComponentProps.asString(value);

  static double? asNumber(Object? value) =>
      value is num ? value.toDouble() : null;

  static bool? asBoolean(Object? value) => ComponentProps.asBoolean(value);
}

final class A2uiComponentCodecContext extends A2uiCodecContext {
  const A2uiComponentCodecContext({required super.key, required this.props});

  final ComponentProps props;

  @override
  Object? sibling(String name) => A2uiCodec.unwrapDeep(props[name]);
}

const A2uiCodec<String> string = _StringCodec();

final class _StringCodec extends A2uiCodec<String> {
  const _StringCodec();

  @override
  Map<String, Object?> get schema => const <String, Object?>{};

  @override
  String? decode(Object? raw, A2uiCodecContext ctx) =>
      A2uiCodecContext.asString(raw);

  @override
  Object? encode(String value, A2uiCodecContext ctx) => value;
}

const A2uiCodec<bool> boolean = _BooleanCodec();

final class _BooleanCodec extends A2uiCodec<bool> {
  const _BooleanCodec();

  @override
  Map<String, Object?> get schema => const <String, Object?>{};

  @override
  bool? decode(Object? raw, A2uiCodecContext ctx) =>
      A2uiCodecContext.asBoolean(raw);

  @override
  Object? encode(bool value, A2uiCodecContext ctx) => value;
}

const A2uiCodec<List<String>> stringList = _StringListCodec();

final class _StringListCodec extends A2uiCodec<List<String>> {
  const _StringListCodec();

  @override
  Map<String, Object?> get schema => const <String, Object?>{};

  @override
  List<String>? decode(Object? raw, A2uiCodecContext ctx) {
    if (raw is! List) return null;
    return <String>[for (final Object? item in raw) if (item is String) item];
  }

  @override
  Object? encode(List<String> value, A2uiCodecContext ctx) =>
      <Object?>[...value];
}

const A2uiCodec<List<num>> numberList = _NumberListCodec();

final class _NumberListCodec extends A2uiCodec<List<num>> {
  const _NumberListCodec();

  @override
  Map<String, Object?> get schema => const <String, Object?>{};

  @override
  List<num>? decode(Object? raw, A2uiCodecContext ctx) {
    if (raw is! List) return null;
    return <num>[for (final Object? item in raw) if (item is num) item];
  }

  @override
  Object? encode(List<num> value, A2uiCodecContext ctx) => <Object?>[...value];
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

// The generated concrete the sub-decoder constructs: named parameters typed
// `Object?` so the codec-decoded locals (String?, bool?, TextAlign?,
// List<String>?, List<num>?) all flow in without a type error.
class _HeaderProps implements HeaderProps {
  const _HeaderProps({
    Object? title,
    Object? flag,
    Object? align,
    Object? labels,
    Object? values,
  });
}

// The generated enum codec constant the align field decodes through (D11).
const A2uiCodec<TextAlign> textAlignCodec = _TextAlignCodec();

final class _TextAlignCodec extends A2uiCodec<TextAlign> {
  const _TextAlignCodec();

  @override
  Map<String, Object?> get schema => const <String, Object?>{};

  @override
  TextAlign? decode(Object? raw, A2uiCodecContext ctx) =>
      TextAlign.fromJson(A2uiCodecContext.asString(raw));

  @override
  Object? encode(TextAlign value, A2uiCodecContext ctx) => value.toJson();
}
''';
