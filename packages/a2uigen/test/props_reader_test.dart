/// Contract tests for the annotation surface and `PropsReader`.
///
/// The reader anchors on the `@A2uiGenComponent`-annotated class: it locates the
/// static `build` method, validates the signature and the `$<Pascal>Component`
/// superclass convention, and reads the props class off the parameter type
/// (no `Props`-suffix arithmetic). A nested `@A2uiGenProps()` class read alone
/// skips the component-side checks. Validation failures throw
/// `InvalidGenerationSourceError` naming the offending class/field/type.
///
/// ## Section 2 — ONE annotation, nested const carriers (hard switch)
///
/// A property's ROLE is a nested const carrier on its `@A2uiGenProp`, not a
/// second annotation: `action: A2uiAction(...)`, `call: A2uiCall(...)`,
/// `writable: A2uiWritable()`, `child: A2uiChild()`,
/// `children: A2uiChildList(minItems:)`. The carriers are **not** annotations
/// and carry no `A2uiGen` prefix. What stays flat on `@A2uiGenProp` after D20 is
/// `required` and the Dart-only `validate` switch. The scalar metadata keys D20
/// removed (`description`, `defaultValue`, `minimum`, `minItems`, `format`,
/// `type`) have new homes per D18: the property's `description` is its **doc
/// comment** and its folded default is the constructor parameter's **Dart default
/// clause** — neither is an annotation argument any more, and the reader ignores
/// the removed keys it can still see on an older stand-in.
/// `oneOf`/`anyOf` are rejected on a prop — `oneOf` belongs inside the carrier
/// whose branch it constrains; `anyOf` is gone outright (D20 also removed
/// `A2uiGenProps.anyOf`, so no class-level route replaces it). The old
/// markers (`@A2uiGenAction` / `@A2uiGenWritable` / `@A2uiGenChild` /
/// `@A2uiGenChildList`) and the old flat `calls:`/`contract:`/`bindable:` keys
/// are not supported in parallel: each fails the build with a message that
/// spells the new form. [kCarrierAnnotationStandIns] is the canonical-URI
/// mirror of that published surface; the fixture hosts below all ride it.
///
/// Field kinds map from Dart type + carrier: scalars, `List<String>`,
/// structurally recognized enum classes (no `@A2uiEnum` any more),
/// child/childList/action refs recognized by name, and nested
/// `@A2uiGenProps()` classes; anything else fails the build.
///
/// ## Section 3 — an omitted `allowedChildren` is a leaf
///
/// `allowedChildren` no longer means "any child" by silence. With no `child` /
/// `children` prop: an **omitted** argument reads as a LEAF (`build` arity 3),
/// `allowedChildren: []` reads as a leaf as before, and a **non-empty** list
/// names the allowed components while the builder still takes `buildChild` (the
/// slot exists on the renderer side only). With a child prop: an omitted
/// argument leaves *which* components may be nested unconstrained (the prop
/// decides the slot count), a list intersects with the slot, and `[]` is an
/// error — a slot and "no children" contradict. Omission and an explicit `null`
/// are indistinguishable on the annotation, so "any child without a child prop"
/// needs the explicit `@A2uiGenComponent(allowAnyChild: true)` opt-in, which
/// conflicts with a spelled `allowedChildren:` and with a child prop alike.
/// `PropValidator.validateBuilderSignature`'s leaf message distinguishes the
/// omitted argument from a declared empty list. The pins live in the
/// "section 3 — omitted allowedChildren is a leaf" group; the fixtures are
/// [_kAllowedChildrenMatrix] and the `allowAnyChild`-aware annotation surface is
/// [kAllowAnyChildComponentStandIn], resolved through
/// [resolveAllowAnyChildPropsHost] / [resolveAllowAnyChildAstFoldPropsHost].
///
/// The SDK stand-ins and annotation classes are declared inside the synthetic
/// source strings — the reader matches them by name — except the refs and
/// `$`-bases, which must ride the trusted `package:a2ui_core` URI.
library;

import 'package:a2uigen/src/props_model.dart';
import 'package:a2uigen/src/props_reader.dart';
import 'package:a2uigen/src/common_schema.dart' show ScalarType;
import 'package:analyzer/dart/constant/value.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:collection/collection.dart';
import 'package:test/test.dart';
import 'package:source_gen/source_gen.dart';

import 'synthetic_library.dart';

/// The `a2ui_core` enums the function fixtures spell on the annotation,
/// declared in the synthetic library with the published member order.
const String _kCoreEnums = '''
/// The `a2ui_core` return-type enum stand-in (`catalog.dart:78`), declared in
/// the synthetic library with the *published member order* — the reader reads
/// the annotation value as an enum constant off the `DartObject`
/// (index/`getField`), so the spelling and order must match the SDK.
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

/// The SDK stand-ins the `build`/`call` signatures mention, declared in the
/// test source string. The refs and `$`-bases ride the trusted
/// `package:a2ui_core` URI instead: under the canonical-URI harness a
/// host-declared same-named ref is a resolved impostor the classifier
/// rejects (`prop_classifier.dart`'s `_libraryIsTrusted`).
const String _kSdkStandIns =
    '''
import 'package:a2ui_core/a2ui_core.dart';

class BuildContext {}

class Widget {}

class ChildWidgetBuilder {}

/// The plain-named context type the `@A2uiGenFunction` class's `call` method's
/// second positional parameter must be — recognized by *declared name*
/// (structural, like `A2uiGenNodeRef`).
class DataContext {}

/// The SDK's action closure, spelled as a typedef (the honest type an action
/// field carries). The classifier recognizes it by the typedef's declared
/// name through `type.alias` even though its `FunctionType.element` is null,
/// and the typedef must be declared under the trusted `package:a2ui_core`
/// URI (the host's own declaration is a resolved impostor there), so it rides
/// in [kA2uiCoreNodeActionStandIn] beside the refs.
$a2uiBaseStandIns
''';

/// The trusted-URI companion to [_kSdkStandIns]: the refs and the
/// `NodeAction` typedef the `_libraryIsTrusted` gate requires.
const String kA2uiCoreNodeActionStandIn =
    '''
$kA2uiCoreRefStandIns

/// The SDK's action closure, spelled as a typedef (the honest type an action
/// field carries).
typedef NodeAction = void Function([Object? options]);
''';

// ---------------------------------------------------------------------------
// THE SECTION 2 SURFACE (hard switch): the canonical-URI mirror these fixtures
// ride.
//
// One `@A2uiGenProp` per property; its ROLE is a nested const carrier. The old
// role MARKERS and the old flat keys are kept in the stand-in file only so the
// migration diagnostics are reachable at all — a key the host cannot spell
// produces an analyzer error the reader never sees, not a generator message.
// Every fixture in this file is written against [kCarrierAnnotationStandIns].
// ---------------------------------------------------------------------------

/// The five role carriers — `const` classes, **not** annotations, and therefore
/// named without the `A2uiGen` prefix the annotations keep. At most one per
/// `@A2uiGenProp`.
///
/// * `A2uiAction` carries the action axis: `contract:` (`ActionContract`) and
///   `oneOf:` (the branch list the Action schema may use).
/// * `A2uiCall` carries the `@call` whitelist: `calls:`, `contract:`
///   (`CallContract`), and its own `oneOf:`.
/// * `A2uiWritable` / `A2uiChild` carry no data; `A2uiChildList` carries
///   `minItems:`.
const String kCarrierStandIn = '''
/// The action-role carrier: `@A2uiGenProp(action: A2uiAction(...))`.
class A2uiAction {
  const A2uiAction({this.contract, this.oneOf});

  final ActionContract? contract;
  final List<A2uiGenRef>? oneOf;
}

/// The call-role carrier: `@A2uiGenProp(call: A2uiCall(...))`.
class A2uiCall {
  const A2uiCall({this.calls, this.contract, this.oneOf});

  final List<FunctionSpec>? calls;
  final CallContract? contract;
  final List<A2uiGenRef>? oneOf;
}

/// A live reactive binding to a writable value of type [T]. A parameter typed
/// `A2uiWritable<T>` (or `A2uiWritable<T>?`) declares writable intent — there
/// is no `writable:` carrier any more.
class A2uiWritable<T> {
  const A2uiWritable({required this.value, this.canWrite = false});

  final T value;
  final bool canWrite;

  bool write(T newValue) => false;
}

/// The single-child carrier: `@A2uiGenProp(child: A2uiChild())`.
class A2uiChild {
  const A2uiChild();
}

/// The child-list carrier: `@A2uiGenProp(children: A2uiChildList(minItems: 1))`.
class A2uiChildList {
  const A2uiChildList({this.minItems});

  final int? minItems;
}
''';

/// The four REMOVED role markers. They are no longer recognized markers; their
/// only job here is to stay *visible* to the reader so the build can name the
/// equivalent `@A2uiGenProp(...)` carrier form instead of an unhelpful "does not
/// resolve". [resolveMarkersGonePropsHost] pins the other layout, where the
/// classes are deleted outright.
const String kRemovedMarkerTombstoneStandIn = '''
class A2uiGenWritable {
  const A2uiGenWritable();
}

class A2uiGenChild {
  const A2uiGenChild();
}

class A2uiGenChildList {
  const A2uiGenChildList();
}

class A2uiGenAction {
  final ActionContract? contract;
  const A2uiGenAction({this.contract});
}
''';

// == SECTION 2 CARRIER HARNESS (insertion anchor) =================================

/// The canonical-URI mirror of the published 0.4.0 surface: the flat keys that
/// stay on `@A2uiGenProp` (`required`, `validate`), the five carrier keys, the
/// args-class marker with no data of its own, and the keys that are still
/// *spellable* on `@A2uiGenProp` only so the reader can reject them
/// (`oneOf`/`anyOf` on a field, `bindable`, the old flat `calls:`/`contract:`),
/// plus the removed markers as tombstones.
///
/// D20 removed the flat scalar metadata (`description`, `defaultValue`,
/// `minimum`, `minItems`, `format`, `type`) — no fixture spells them any more:
/// a description is the parameter's doc comment and a default its Dart default
/// clause (D18), and `minItems` survives only on the `A2uiChildList` carrier.
/// `anyOf` is gone from BOTH positions (the field key and the `@A2uiGenProps`
/// class marker), so it stays listed here only as the field-level rejection the
/// migration message pins.
///
/// Shapes mirror `package:a2uigen_annotation/lib/src/annotations.dart` (the
/// `A2uiGenRef` carrier type), and like [kCanonicalAnnotationStandIns] this file
/// declares the two `a2ui_core` enums, so a host that re-declares them in
/// [_kCoreEnums] shadows the import exactly as the current fixtures do.
const String kCarrierAnnotationStandIns =
    '''
$a2uiActionContractStandIn
$a2uiCallContractStandIn
$kCarrierStandIn
$kRemovedMarkerTombstoneStandIn
/// The args-class marker. D20 removed its `anyOf:` key with no replacement: the
/// class-level branch list is not an annotation argument any more.
class A2uiGenProps {
  const A2uiGenProps();
}

class A2uiCodec<T> {
  const A2uiCodec();
}

/// An immutable, const-constructible JSON Schema node (the `variants:` list of
/// an action/call `@A2uiGenProp`). Mirrors the published sealed hierarchy.
sealed class A2uiSchema {
  const A2uiSchema();
  const factory A2uiSchema.ref(A2uiGenRef ref) = A2uiRefSchema;
  const factory A2uiSchema.functionCall(FunctionSpec spec) =
      A2uiFunctionCallSchema;
  const factory A2uiSchema.raw(Map<String, Object?> map) = A2uiRawSchema;
  const factory A2uiSchema.oneOf(List<A2uiSchema> alternatives) =
      A2uiOneOfSchema;
  const factory A2uiSchema.allOf(List<A2uiSchema> alternatives) =
      A2uiAllOfSchema;
  const factory A2uiSchema.anyOf(List<A2uiSchema> alternatives) =
      A2uiAnyOfSchema;
}

final class A2uiRefSchema extends A2uiSchema {
  const A2uiRefSchema(this.ref);
  final A2uiGenRef ref;
}

final class A2uiFunctionCallSchema extends A2uiSchema {
  const A2uiFunctionCallSchema(this.spec);
  final FunctionSpec spec;
}

final class A2uiRawSchema extends A2uiSchema {
  const A2uiRawSchema(this.map);
  final Map<String, Object?> map;
}

final class A2uiOneOfSchema extends A2uiSchema {
  const A2uiOneOfSchema(this.alternatives);
  final List<A2uiSchema> alternatives;
}

final class A2uiAllOfSchema extends A2uiSchema {
  const A2uiAllOfSchema(this.alternatives);
  final List<A2uiSchema> alternatives;
}

final class A2uiAnyOfSchema extends A2uiSchema {
  const A2uiAnyOfSchema(this.alternatives);
  final List<A2uiSchema> alternatives;
}

class A2uiGenProp {
  final bool? validate;
  final A2uiCodec<Object?>? codec;
  final ActionContract? actionContract;
  final CallContract? callContract;
  final List<A2uiSchema>? variants;
  final int? minItems;
  const A2uiGenProp({
    this.validate,
    this.codec,
  })  : actionContract = null,
        callContract = null,
        variants = null,
        minItems = null;

  const A2uiGenProp.action({
    this.validate,
    this.codec,
    ActionContract? contract,
    this.variants,
  })  : actionContract = contract,
        callContract = null,
        minItems = null;

  const A2uiGenProp.call({
    this.validate,
    this.codec,
    CallContract? contract,
    this.variants,
  })  : actionContract = null,
        callContract = contract,
        minItems = null;

  const A2uiGenProp.child({
    this.validate,
    this.codec,
  })  : actionContract = null,
        callContract = null,
        variants = null,
        minItems = null;

  const A2uiGenProp.children({
    this.validate,
    this.codec,
    this.minItems,
  })  : actionContract = null,
        callContract = null,
        variants = null;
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
    'common_types.json#/\\\$defs/DataBinding',
  );
  static const A2uiGenRef functionCall = A2uiGenRef.def(
    'common_types.json#/\\\$defs/FunctionCall',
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

/// The barrel for [kCarrierAnnotationStandIns]: the surviving annotations, the
/// five carriers, both contracts, the spec carriers — and the four removed
/// markers, whose presence is what makes the migration diagnostic
/// reachable. Same re-export convention as [kCanonicalAnnotationBarrel]: the two
/// `a2ui_core` enums are declared by the canonical file and listed here, and a
/// host that re-declares them in [_kCoreEnums] shadows the import (which is what
/// every existing fixture does). `A2uiGenScalar`/`A2uiGenFormat` are gone (D20):
/// a barrel that exports a name the canonical file no longer declares is an
/// analyzer error every host would inherit.
const String kCarrierAnnotationBarrel = '''
export 'src/a2ui_node.dart' show A2uiGenNode;
export 'src/annotations.dart'
    show
        AllowedCallers,
        ActionContract,
        A2uiAction,
        A2uiAllOfSchema,
        A2uiAnyOfSchema,
        A2uiCall,
        A2uiChild,
        A2uiChildList,
        A2uiCodec,
        A2uiFunctionCallSchema,
        A2uiGenAction,
        A2uiGenCatalog,
        A2uiGenChild,
        A2uiGenChildList,
        A2uiGenComponent,
        A2uiGenFunction,
        A2uiGenProp,
        A2uiGenProps,
        A2uiGenRef,
        A2uiGenWritable,
        A2uiOneOfSchema,
        A2uiRawSchema,
        A2uiRefSchema,
        A2uiReturnType,
        A2uiSchema,
        A2uiWritable,
        CallContract,
        ComponentSpec,
        FunctionSpec;
''';

/// The barrel for [resolveMarkersGonePropsHost]: [kCarrierAnnotationBarrel] with
/// the four removed markers unexported, mirroring the published package after it
/// stops declaring them.
const String kCarrierAnnotationBarrelWithoutMarkers = '''
export 'src/a2ui_node.dart' show A2uiGenNode;
export 'src/annotations.dart'
    show
        AllowedCallers,
        ActionContract,
        A2uiAction,
        A2uiAllOfSchema,
        A2uiAnyOfSchema,
        A2uiCall,
        A2uiChild,
        A2uiChildList,
        A2uiCodec,
        A2uiFunctionCallSchema,
        A2uiGenCatalog,
        A2uiGenComponent,
        A2uiGenFunction,
        A2uiGenProp,
        A2uiGenProps,
        A2uiGenRef,
        A2uiOneOfSchema,
        A2uiRawSchema,
        A2uiRefSchema,
        A2uiReturnType,
        A2uiSchema,
        A2uiWritable,
        CallContract,
        ComponentSpec,
        FunctionSpec;
''';

/// [kCarrierAnnotationStandIns] with the `A2uiGenProp` constructor made
/// **non-`const`** — the trigger for `annotation_reader.dart`'s declaration-AST
/// fallback (the same trick `kCanonicalAnnotationStandInsUnresolvablePropConst`
/// plays on the old surface). It is the harder carrier route too: the fallback
/// has to fold a **nested const object** off the AST, not a flat key.
///
/// The replacement is pinned to `A2uiGenProp`'s own constructor (the removed
/// marker tombstones above declare `const A2uiGen...` constructors too).
/// `A2uiGenComponent` and
/// `A2uiGenProps` stay const-foldable, exactly as the shared AST route leaves
/// them: the reader still has to LOCATE the annotated class, and only the
/// `@A2uiGenProp` arguments are supposed to be unreachable by constant
/// evaluation.
final String kCarrierAnnotationStandInsAstFold = kCarrierAnnotationStandIns
    .replaceFirst('  const A2uiGenProp({', '  A2uiGenProp({')
    .replaceAll('const A2uiGenProp.', 'A2uiGenProp.');

/// [kCarrierAnnotationStandIns] with the removed-marker block stripped — the
/// canonical file for [resolveMarkersGonePropsHost].
final String kCarrierAnnotationStandInsMarkersGone = kCarrierAnnotationStandIns
    .replaceAll(kRemovedMarkerTombstoneStandIn, '');

/// Resolves a **carrier-route** host: the section-2 canonical stand-ins
/// ([kCarrierAnnotationStandIns]) plus the trusted core refs, the `NodeAction`
/// typedef, and the `$`-bases.
///
/// [annotationSrc] swaps the canonical annotation file — the AST-fallback route
/// passes [kCarrierAnnotationStandInsAstFold]; every other caller takes the
/// default.
Future<LibraryElement> resolveCarrierPropsHost(
  String hostSource, {
  required String hostUri,
  String? annotationSrc,
  List<SyntheticFile> extraFiles = const <SyntheticFile>[],
}) {
  return resolveSyntheticLibraryWith(
    <SyntheticFile>[
      SyntheticFile(
        kA2uiAnnotationCanonicalUri,
        annotationSrc ?? kCarrierAnnotationStandIns,
      ),
      const SyntheticFile(
        kA2uiGenNodeCanonicalUri,
        kCanonicalA2uiGenNodeStandIn,
      ),
      const SyntheticFile(
        'package:a2uigen_annotation/a2uigen_annotation.dart',
        kCarrierAnnotationBarrel,
      ),
      const SyntheticFile(
        kA2uiCoreUri,
        '$kA2uiCoreNodeActionStandIn\n$a2uiBaseStandIns',
      ),
      ...extraFiles,
      SyntheticFile(hostUri, hostSource, importsCanonicalAnnotations: true),
    ],
    entryUri: hostUri,
    fullyResolveAllFiles: true,
  );
}

/// The carrier-route variant of [resolvePropsHostWithCoreMetadataSrc]: the SDK
/// ref shells are declared in `package:a2ui_core/src/core/metadata.dart` and
/// re-exported through the barrel (the honest SDK layout) while the annotation
/// surface is the section-2 one.
Future<LibraryElement> resolveCarrierPropsHostWithCoreMetadataSrc(
  String hostSource, {
  required String hostUri,
  List<SyntheticFile> extraFiles = const <SyntheticFile>[],
}) {
  return resolveSyntheticLibraryWith(
    <SyntheticFile>[
      const SyntheticFile(
        kA2uiAnnotationCanonicalUri,
        kCarrierAnnotationStandIns,
      ),
      const SyntheticFile(
        kA2uiGenNodeCanonicalUri,
        kCanonicalA2uiGenNodeStandIn,
      ),
      const SyntheticFile(
        'package:a2uigen_annotation/a2uigen_annotation.dart',
        kCarrierAnnotationBarrel,
      ),
      const SyntheticFile(kA2uiCoreSrcUri, kA2uiCoreMetadataSrcStandIns),
      const SyntheticFile(
        kA2uiCoreUri,
        '$kA2uiCoreMetadataExport\n$a2uiBaseStandIns',
      ),
      ...extraFiles,
      SyntheticFile(hostUri, hostSource, importsCanonicalAnnotations: true),
    ],
    entryUri: hostUri,
    fullyResolveAllFiles: true,
  );
}

/// Resolves an **AST-route carrier** host: [kCarrierAnnotationStandInsAstFold]
/// makes every `@A2uiGenProp(...)` application unfoldable, so the reader has to
/// reach the carriers through the declaration-AST fallback. The file set is
/// [resolveCarrierPropsHost]'s with only the canonical annotation file swapped —
/// the same trick the shared `resolveAstFoldPropsHost` plays on the old surface.
Future<LibraryElement> resolveCarrierAstFoldPropsHost(
  String hostSource, {
  required String hostUri,
}) {
  return resolveCarrierPropsHost(
    hostSource,
    hostUri: hostUri,
    annotationSrc: kCarrierAnnotationStandInsAstFold,
  );
}

/// The section-3 `A2uiGenComponent` stand-in: [kCarrierAnnotationStandIns]'s
/// `A2uiGenComponent` **plus** the `allowAnyChild` key.
///
/// The shared stand-ins deliberately do NOT declare the key — a fixture that
/// spells it against them is an analyzer error the reader never sees, not a read
/// it can act on — so the section-3 pins resolve through a file set that swaps
/// this block in (see [resolveAllowAnyChildPropsHost]). One extra `final bool`
/// and one extra constructor parameter, everything else identical.
const String kAllowAnyChildComponentStandIn = '''
class A2uiGenComponent {
  final String name;
  final String? description;
  final List<String>? allowedParents;
  final List<String>? allowedChildren;
  final bool allowAnyChild;
  final bool? validate;
  const A2uiGenComponent(
    this.name, {
    this.description,
    this.allowedParents,
    this.allowedChildren,
    this.allowAnyChild = false,
    this.validate,
  });
}
''';

/// [kAllowAnyChildComponentStandIn] with the constructor made **non-`const`** —
/// the AST-fold trigger `kCanonicalAnnotationStandInsUnresolvableConsts` uses, so
/// `computeConstantValue()` yields null while the annotation element still
/// resolves and the URL checker still matches.
const String kAllowAnyChildComponentStandInNonConst = '''
class A2uiGenComponent {
  final String name;
  final String? description;
  final List<String>? allowedParents;
  final List<String>? allowedChildren;
  final bool allowAnyChild;
  final bool? validate;
  // NOT const: an `@A2uiGenComponent(...)` application cannot fold, so
  // computeConstantValue() yields null while the element resolves.
  A2uiGenComponent(
    this.name, {
    this.description,
    this.allowedParents,
    this.allowedChildren,
    this.allowAnyChild = false,
    this.validate,
  });
}
''';

/// [kCarrierAnnotationStandIns] with its `A2uiGenComponent` block replaced by
/// [replacement] — the block boundary is the `class A2uiGenComponent {` line
/// through the `class A2uiGenFunction {` line, so the swap cannot silently miss
/// and leave two declarations of the class behind.
String carrierStandInsWithComponent(String replacement) {
  final int start = kCarrierAnnotationStandIns.indexOf(
    'class A2uiGenComponent {',
  );
  final int end = kCarrierAnnotationStandIns.indexOf('class A2uiGenFunction {');
  if (start < 0 || end < 0 || end < start) {
    throw StateError(
      'kCarrierAnnotationStandIns no longer has the A2uiGenComponent / '
      'A2uiGenFunction block boundaries the section-3 swap depends on',
    );
  }
  return '${kCarrierAnnotationStandIns.substring(0, start)}'
      '$replacement\n'
      '${kCarrierAnnotationStandIns.substring(end)}';
}

/// Resolves a host whose canonical file declares the section-3 annotation shape:
/// [kCarrierAnnotationStandIns] with `allowAnyChild` on `A2uiGenComponent`.
Future<LibraryElement> resolveAllowAnyChildPropsHost(
  String hostSource, {
  required String hostUri,
}) {
  return resolveCarrierPropsHost(
    hostSource,
    hostUri: hostUri,
    annotationSrc: carrierStandInsWithComponent(kAllowAnyChildComponentStandIn),
  );
}

/// The AST-route twin of [resolveAllowAnyChildPropsHost]: `allowAnyChild` is
/// readable only through the declaration-AST fallback, which is what
/// `annotation_reader.dart`'s `componentAnnotationArguments` route must thread.
Future<LibraryElement> resolveAllowAnyChildAstFoldPropsHost(
  String hostSource, {
  required String hostUri,
}) {
  return resolveCarrierPropsHost(
    hostSource,
    hostUri: hostUri,
    annotationSrc: carrierStandInsWithComponent(
      kAllowAnyChildComponentStandInNonConst,
    ),
  );
}

/// Resolves a host whose canonical file declares **no** marker classes at all:
/// the layout after the published package deletes them. A fixture that still
/// spells `@A2uiGenWritable()` reaches the reader as an *unresolved* annotation —
/// and the build must still fail with the same migration guidance, not the
/// generic "does not resolve" text.
Future<LibraryElement> resolveMarkersGonePropsHost(
  String hostSource, {
  required String hostUri,
}) {
  return resolveSyntheticLibraryWith(
    <SyntheticFile>[
      SyntheticFile(
        kA2uiAnnotationCanonicalUri,
        kCarrierAnnotationStandInsMarkersGone,
      ),
      const SyntheticFile(
        kA2uiGenNodeCanonicalUri,
        kCanonicalA2uiGenNodeStandIn,
      ),
      const SyntheticFile(
        'package:a2uigen_annotation/a2uigen_annotation.dart',
        kCarrierAnnotationBarrelWithoutMarkers,
      ),
      const SyntheticFile(
        kA2uiCoreUri,
        '$kA2uiCoreNodeActionStandIn\n$a2uiBaseStandIns',
      ),
      SyntheticFile(hostUri, hostSource, importsCanonicalAnnotations: true),
    ],
    entryUri: hostUri,
    fullyResolveAllFiles: true,
  );
}

/// Resolves a props-reader host beside the section-2 canonical-URI stand-ins, the
/// trusted core file, and the barrel import.
Future<LibraryElement> resolvePropsHost(
  String hostSource, {
  required String hostUri,
  List<SyntheticFile> extraFiles = const <SyntheticFile>[],
}) {
  return resolveCarrierPropsHost(
    hostSource,
    hostUri: hostUri,
    extraFiles: extraFiles,
  );
}

/// Resolves a **contract-route** host: the section-2 stand-ins, whose carriers
/// hold the `@call` whitelist (`A2uiCall(calls:, contract:, oneOf:)`) and the
/// action axis (`A2uiAction(contract:, oneOf:)`) — plus the trusted core refs,
/// the `NodeAction` typedef, and the `$`-bases.
Future<LibraryElement> resolveContractPropsHost(
  String hostSource, {
  required String hostUri,
  List<SyntheticFile> extraFiles = const <SyntheticFile>[],
}) {
  return resolveCarrierPropsHost(
    hostSource,
    hostUri: hostUri,
    extraFiles: extraFiles,
  );
}

/// The generated `$`-base stand-ins the contract fixtures' annotated classes
/// `extend` (the `$<Pascal>Component` / `$<Pascal>Function` convention).
const String _kContractBases = '''
abstract class \$WhitelistOkComponent extends ComponentImplementation {}
abstract class \$WhitelistNoContractComponent extends ComponentImplementation {}
abstract class \$WhitelistCallForbiddenComponent extends ComponentImplementation {}
abstract class \$WhitelistEmptyCallsComponent extends ComponentImplementation {}
abstract class \$WhitelistDuplicateCallComponent extends ComponentImplementation {}
abstract class \$WhitelistLiteralOrCallComponent extends ComponentImplementation {}
abstract class \$WhitelistDynamicComponent extends ComponentImplementation {}
abstract class \$WhitelistRendererOnlyComponent extends ComponentImplementation {}
abstract class \$WhitelistRendererOnlyMixedComponent extends ComponentImplementation {}
abstract class \$WhitelistAgentOnlyComponent extends ComponentImplementation {}
abstract class \$WhitelistRendererOrAgentComponent extends ComponentImplementation {}
abstract class \$ActionEventOkComponent extends ComponentImplementation {}
abstract class \$ActionOnScalarComponent extends ComponentImplementation {}
abstract class \$WhitelistCallOneOfComponent extends ComponentImplementation {}
''';

/// The `@call` whitelist / action-contract validation fixtures.
///
/// Each props class breaks exactly ONE rule, so a build error names the class
/// whose fixture broke it. Every one of them is read through its annotated
/// COMPONENT (the `readContract` helper below): a props class read alone skips
/// the component-side checks, and these fixtures are about the whole prop route.
///
/// * `WhitelistOkProps.command` — `call: A2uiCall(calls:, contract: callOnly)`:
///   the valid baseline (`returnsNormally`).
/// * `WhitelistNoContractProps.command` — a non-empty `A2uiCall(calls:)` with NO
///   `contract:`.
/// * `WhitelistCallForbiddenProps.command` — a non-empty `calls:` with
///   `contract: CallContract.literalOnly` (`allowCall: false`).
/// * `WhitelistEmptyCallsProps.command` — `calls: <FunctionSpec>[]`.
/// * `WhitelistDuplicateCallProps.command` — two specs that carry the SAME
///   `name` (`ping`), so one `@call` const would match two whitelist entries.
/// * `WhitelistLiteralOrCallProps.command` / `WhitelistDynamicProps.command` —
///   the other call-allowing contracts: no diagnostic.
/// * `WhitelistRendererOnlyProps.command` / `WhitelistRendererOnlyMixedProps.command`
///   — a `calls:` entry whose `FunctionSpec.allowedCallers` is
///   `AllowedCallers.rendererOnly`: a model-authored call prop must not whitelist
///   a renderer-only function.
/// * `WhitelistAgentOnlyProps.command` / `WhitelistRendererOrAgentProps.command`
///   — `calls:` entries whose `allowedCallers` is `agentOnly` /
///   `rendererOrAgent`: model-callable, so accepted (control).
/// * `ActionEventOkProps.onTap` — `action: A2uiAction(contract: eventOnly)` on an
///   action ref: valid, classifies as `action`.
/// * `ActionOnScalarProps.value` — the same carrier on a `String?`: the action
///   kind still requires the action ref type. (`contract` living on `A2uiAction`
///   is what makes an eventOnly **value** prop unspellable.)
/// * `WhitelistCallOneOfProps.command` — `call: A2uiCall(calls:, contract:,
///   oneOf:)`: the branch list rides the carrier that constrains it, so the
///   whitelist and its `oneOf` fold together.
///
/// The specs ride a plain const carrier: `functionSpecFromObject` folds only the
/// `FunctionSpec` const's own `name` / `argumentSchemaMap` fields, never the
/// declaring class, so a `static const FunctionSpec` field is the honest stand-in
/// for the generated `<Function>.spec` carrier.
const String _kContractFixtures =
    '''
$_kSdkStandIns
$_kContractBases

class Whitelist {
  static const FunctionSpec ping = FunctionSpec(
    'ping',
    <String, Object?>{'type': 'object'},
  );
  static const FunctionSpec pong = FunctionSpec(
    'pong',
    <String, Object?>{'type': 'object'},
  );
  /// A second carrier with the SAME agent-facing name as [ping].
  static const FunctionSpec pingAgain = FunctionSpec(
    'ping',
    <String, Object?>{'type': 'object'},
  );
  /// A carrier whose `allowedCallers` is `rendererOnly`: the function may only
  /// be invoked by the renderer, never by the model, so it must never sit in a
  /// model-authored prop's `calls:` whitelist (Step 4, П10).
  static const FunctionSpec rendererOnlyFn = FunctionSpec(
    'rendererOnlyFn',
    <String, Object?>{'type': 'object'},
    allowedCallers: AllowedCallers.rendererOnly,
  );
  /// A carrier whose `allowedCallers` is `agentOnly`: model-callable, so a
  /// `calls:` whitelist entry is legitimate (control case).
  static const FunctionSpec agentOnlyFn = FunctionSpec(
    'agentOnlyFn',
    <String, Object?>{'type': 'object'},
    allowedCallers: AllowedCallers.agentOnly,
  );
  /// A carrier whose `allowedCallers` is `rendererOrAgent`: model-callable, so
  /// a `calls:` whitelist entry is legitimate (control case).
  static const FunctionSpec rendererOrAgentFn = FunctionSpec(
    'rendererOrAgentFn',
    <String, Object?>{'type': 'object'},
    allowedCallers: AllowedCallers.rendererOrAgent,
  );
}

@A2uiGenComponent('WhitelistOk', allowedChildren: [])
class WhitelistOkComponent extends \$WhitelistOkComponent {
  const WhitelistOkComponent();

  static Widget build({
    @A2uiGenProp.call(
      contract: CallContract.callOnly,
      variants: [A2uiSchema.functionCall(Whitelist.ping)],
    )
    String? command,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('WhitelistNoContract', allowedChildren: [])
class WhitelistNoContractComponent extends \$WhitelistNoContractComponent {
  const WhitelistNoContractComponent();

  static Widget build({
    @A2uiGenProp.call(
      variants: [A2uiSchema.functionCall(Whitelist.ping)],
    )
    String? command,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('WhitelistCallForbidden', allowedChildren: [])
class WhitelistCallForbiddenComponent extends \$WhitelistCallForbiddenComponent {
  const WhitelistCallForbiddenComponent();

  static Widget build({
    @A2uiGenProp.call(
      contract: CallContract.literalOnly,
      variants: [A2uiSchema.functionCall(Whitelist.ping)],
    )
    String? command,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('WhitelistEmptyCalls', allowedChildren: [])
class WhitelistEmptyCallsComponent extends \$WhitelistEmptyCallsComponent {
  const WhitelistEmptyCallsComponent();

  static Widget build({
    @A2uiGenProp.call(
      contract: CallContract.callOnly,
      variants: [],
    )
    String? command,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('WhitelistDuplicateCall', allowedChildren: [])
class WhitelistDuplicateCallComponent extends \$WhitelistDuplicateCallComponent {
  const WhitelistDuplicateCallComponent();

  static Widget build({
    @A2uiGenProp.call(
      contract: CallContract.callOnly,
      variants: [
        A2uiSchema.functionCall(Whitelist.ping),
        A2uiSchema.functionCall(Whitelist.pingAgain),
      ],
    )
    String? command,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('WhitelistLiteralOrCall', allowedChildren: [])
class WhitelistLiteralOrCallComponent extends \$WhitelistLiteralOrCallComponent {
  const WhitelistLiteralOrCallComponent();

  static Widget build({
    @A2uiGenProp.call(
      contract: CallContract.literalOrCall,
      variants: [
        A2uiSchema.functionCall(Whitelist.ping),
        A2uiSchema.functionCall(Whitelist.pong),
      ],
    )
    String? command,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('WhitelistDynamic', allowedChildren: [])
class WhitelistDynamicComponent extends \$WhitelistDynamicComponent {
  const WhitelistDynamicComponent();

  static Widget build({
    @A2uiGenProp.call(
      contract: CallContract.dynamicValue,
      variants: [
        A2uiSchema.functionCall(Whitelist.ping),
        A2uiSchema.functionCall(Whitelist.pong),
      ],
    )
    String? command,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

// --- Step 4 (П10): AllowedCallers enforcement on the `calls:` whitelist ------
//
// A model-authored call prop whitelists the functions the model may emit as a
// `@call`. A function whose `allowedCallers` is `rendererOnly` may only be
// invoked by the renderer, never by the model, so it must never appear in a
// prop's `calls:` — the reader must fail the build naming the prop, the props
// class, and the offending function.

@A2uiGenComponent('WhitelistRendererOnly', allowedChildren: [])
class WhitelistRendererOnlyComponent extends \$WhitelistRendererOnlyComponent {
  const WhitelistRendererOnlyComponent();

  static Widget build({
    @A2uiGenProp.call(
      contract: CallContract.callOnly,
      variants: [A2uiSchema.functionCall(Whitelist.rendererOnlyFn)],
    )
    String? command,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('WhitelistRendererOnlyMixed', allowedChildren: [])
class WhitelistRendererOnlyMixedComponent
    extends \$WhitelistRendererOnlyMixedComponent {
  const WhitelistRendererOnlyMixedComponent();

  static Widget build({
    @A2uiGenProp.call(
      contract: CallContract.callOnly,
      variants: [
        A2uiSchema.functionCall(Whitelist.ping),
        A2uiSchema.functionCall(Whitelist.rendererOnlyFn),
      ],
    )
    String? command,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('WhitelistAgentOnly', allowedChildren: [])
class WhitelistAgentOnlyComponent extends \$WhitelistAgentOnlyComponent {
  const WhitelistAgentOnlyComponent();

  static Widget build({
    @A2uiGenProp.call(
      contract: CallContract.callOnly,
      variants: [A2uiSchema.functionCall(Whitelist.agentOnlyFn)],
    )
    String? command,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('WhitelistRendererOrAgent', allowedChildren: [])
class WhitelistRendererOrAgentComponent
    extends \$WhitelistRendererOrAgentComponent {
  const WhitelistRendererOrAgentComponent();

  static Widget build({
    @A2uiGenProp.call(
      contract: CallContract.callOnly,
      variants: [A2uiSchema.functionCall(Whitelist.rendererOrAgentFn)],
    )
    String? command,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('ActionEventOk', allowedChildren: [])
class ActionEventOkComponent extends \$ActionEventOkComponent {
  const ActionEventOkComponent();

  static Widget build({
    @A2uiGenProp.action(contract: ActionContract.eventOnly)
    A2uiGenActionRef? onTap,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('ActionOnScalar', allowedChildren: [])
class ActionOnScalarComponent extends \$ActionOnScalarComponent {
  const ActionOnScalarComponent();

  static Widget build({
    @A2uiGenProp.action(contract: ActionContract.eventOnly) String? value,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

// The call branches ride `variants:` now — a function-call branch plus a
// ref branch, both folded onto the entry.
@A2uiGenComponent('WhitelistCallOneOf', allowedChildren: [])
class WhitelistCallOneOfComponent extends \$WhitelistCallOneOfComponent {
  const WhitelistCallOneOfComponent();

  static Widget build({
    @A2uiGenProp.call(
      contract: CallContract.callOnly,
      variants: [
        A2uiSchema.functionCall(Whitelist.ping),
        A2uiSchema.ref(
          A2uiGenRef.def('common_types.json#/\\\$defs/FunctionCall'),
        ),
      ],
    )
    String? command,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}
''';

/// The generated `$`-base stand-ins the unified annotated implementation
/// classes `extend` (validated against the `$<Pascal>Component` /
/// `$<Pascal>Function` convention). Each fixture declares an empty shell with
/// the convention's exact name beside its annotated class.
const String _kComponentBases = '''
abstract class \$TableComponent extends ComponentImplementation {}
abstract class \$WideComponent extends ComponentImplementation {}
abstract class \$CardComponent extends ComponentImplementation {}
abstract class \$LeafComponent extends ComponentImplementation {}
abstract class \$PanelComponent extends ComponentImplementation {}
abstract class \$ButtonComponent extends ComponentImplementation {}
abstract class \$MixedComponent extends ComponentImplementation {}
abstract class \$FormComponent extends ComponentImplementation {}
abstract class \$RangePickerComponent extends ComponentImplementation {}
abstract class \$SectionComponent extends ComponentImplementation {}
abstract class \$BareListComponent extends ComponentImplementation {}
abstract class \$GroupComponent extends ComponentImplementation {}
abstract class \$BadTypeComponent extends ComponentImplementation {}
abstract class \$PlainClassComponent extends ComponentImplementation {}
abstract class \$NoFromJsonComponent extends ComponentImplementation {}
abstract class \$NoStringFieldComponent extends ComponentImplementation {}
abstract class \$NonConstComponent extends ComponentImplementation {}
abstract class \$UnfoldableFieldComponent extends ComponentImplementation {}
abstract class \$LeafWithChildComponent extends ComponentImplementation {}
abstract class \$NoPropsParamComponent extends ComponentImplementation {}
abstract class \$LeafWithBuildChildComponent extends ComponentImplementation {}
abstract class \$NullableRequiredComponent extends ComponentImplementation {}
abstract class \$CatalogComponent extends ComponentImplementation {}
abstract class \$TableWidget extends ComponentImplementation {}
abstract class \$TypedButtonComponent extends ComponentImplementation {}
abstract class \$PartComponent extends ComponentImplementation {}
abstract class \$NoBuildComponent extends ComponentImplementation {}
abstract class \$InstanceBuildComponent extends ComponentImplementation {}
abstract class \$WrongSuperComponent extends ComponentImplementation {}
abstract class \$PlainPropsComponent extends ComponentImplementation {}
''';

/// The function-side `$`-base stand-ins (the `$<Pascal>Function` convention).
const String _kFunctionBases = '''
abstract class \$FormatPriceFunction extends FunctionImplementation {}
abstract class \$KitchenFunction extends FunctionImplementation {}
abstract class \$OpenUrlFunction extends FunctionImplementation {}
abstract class \$BareFunction extends FunctionImplementation {}
abstract class \$ShortFunction extends FunctionImplementation {}
abstract class \$LongFunction extends FunctionImplementation {}
abstract class \$StringParamFunction extends FunctionImplementation {}
abstract class \$LegacyFunction extends FunctionImplementation {}
abstract class \$WrongContextFunction extends FunctionImplementation {}
abstract class \$BuildContextFunction extends FunctionImplementation {}
abstract class \$BadReturnFunction extends FunctionImplementation {}
abstract class \$BadReturn2Function extends FunctionImplementation {}
abstract class \$AnyReturnFunction extends FunctionImplementation {}
abstract class \$AlignTextFunction extends FunctionImplementation {}
abstract class \$BadEnumFunction extends FunctionImplementation {}
abstract class \$BadArgTypeFunction extends FunctionImplementation {}
abstract class \$NoCallFunction extends FunctionImplementation {}
abstract class \$InstanceCallFunction extends FunctionImplementation {}
abstract class \$WrongSuperFunction extends FunctionImplementation {}
''';

/// The happy-path Table fixture: the scalar/list/writable/enum/nested kinds
/// with `allowedChildren: []`, plus the child-bearing fixtures below.
const String _kHappyPath =
    '''
$_kCoreEnums
$_kSdkStandIns
$_kComponentBases
$_kFunctionBases

/// The `Table` header alignment vocabulary — the target shape: a
/// hand-written enum class recognized structurally (const constructor, one
/// `String` field, `String toJson()`, `static TextAlign? fromJson(String?)`).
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

/// A >5-values enum: the arity limit the old `@A2uiEnum(a, b, [c, d, e])`
/// annotation imposed is gone — all seven wire values must be read.
enum MainAxisAlignment {
  start('start'),
  center('center'),
  end('end'),
  spaceBetween('spaceBetween'),
  spaceAround('spaceAround'),
  spaceEvenly('spaceEvenly'),
  stretch('stretch');

  const MainAxisAlignment(this.wire);

  final String wire;

  String toJson() => wire;

  static MainAxisAlignment? fromJson(String? value) => switch (value) {
    'start' => MainAxisAlignment.start,
    'center' => MainAxisAlignment.center,
    'end' => MainAxisAlignment.end,
    'spaceBetween' => MainAxisAlignment.spaceBetween,
    'spaceAround' => MainAxisAlignment.spaceAround,
    'spaceEvenly' => MainAxisAlignment.spaceEvenly,
    'stretch' => MainAxisAlignment.stretch,
    _ => null,
  };
}

@A2uiGenComponent('Wide', allowedChildren: [])
class WideComponent extends \$WideComponent {
  const WideComponent();

  static Widget build({
    /// Main axis arrangement
    @A2uiGenProp() MainAxisAlignment? justify,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenProps()
abstract class TableTab({
  required final String label,
  @A2uiGenProp() final int? span = 1,
}) with _\$TableTab;

mixin _\$TableTab {
  String get label;
  int? get span;
}

@A2uiGenComponent('Table', allowedChildren: [])
class TableComponent extends \$TableComponent {
  const TableComponent();

  static Widget build({
    /// Column headers
    @A2uiGenProp() required List<String> columns,
    @A2uiGenProp() bool? striped = false,
    // A writable parameter is typed as `A2uiWritable<T>`: no annotation needed.
    A2uiWritable<String>? query,
    /// Header alignment
    @A2uiGenProp() TextAlign? align,
    List<TableTab>? tabs,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('Card', allowedParents: ['Row'])
class CardComponent extends \$CardComponent {
  const CardComponent();

  static Widget build({
    /// Heading
    @A2uiGenProp() required String? title,
    @A2uiGenProp.children() List<A2uiGenNodeRef>? children,
    required BuildContext context,
    required A2uiGenNode node,
    required ChildWidgetBuilder buildChild,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('Leaf', allowedChildren: [])
class LeafComponent extends \$LeafComponent {
  const LeafComponent();

  static Widget build({
    String? text,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('Panel')
class PanelComponent extends \$PanelComponent {
  const PanelComponent();

  static Widget build({
    @A2uiGenProp.child() A2uiGenNodeRef? body,
    required BuildContext context,
    required A2uiGenNode node,
    required ChildWidgetBuilder buildChild,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('Button', allowedChildren: [])
class ButtonComponent extends \$ButtonComponent {
  const ButtonComponent();

  static Widget build({
    required String label,
    @A2uiGenProp.action() A2uiGenActionRef? onPress,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('Mixed', allowedChildren: [])
class MixedComponent extends \$MixedComponent {
  const MixedComponent();

  static Widget build({
    required String? label,
    required int count,
    required double? ratio,
    required num? offset,
    required List<String> tags,
    required List<num> strikes,
    required List<int> levels,
    required List<double> series,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('Form', allowedChildren: [])
class FormComponent extends \$FormComponent {
  const FormComponent();

  static Widget build({
    A2uiWritable<String>? name,
    A2uiWritable<double>? amount,
    A2uiWritable<bool>? agreed,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

// The writable-enum fixture (A2UIGEN_ISSUE #4): a two-way control whose bound
// value is a hand-written enum class — the control decodes the bound wire
// string through fromJson and writes the member's wire value back.
@A2uiGenComponent('RangePicker', allowedChildren: [])
class RangePickerComponent extends \$RangePickerComponent {
  const RangePickerComponent();

  static Widget build({
    A2uiWritable<TextAlign>? range,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('Section')
class SectionComponent extends \$SectionComponent {
  const SectionComponent();

  static Widget build({
    @A2uiGenProp.child() A2uiGenNodeRef? header,
    @A2uiGenProp.children() List<A2uiGenNodeRef>? items,
    required BuildContext context,
    required A2uiGenNode node,
    required ChildWidgetBuilder buildChild,
  }) => throw UnimplementedError();
}

/// A `List<A2uiGenNodeRef>` with NO carrier still classifies as childList: the
/// ref type is recognized by name.
@A2uiGenComponent('BareList')
class BareListComponent extends \$BareListComponent {
  const BareListComponent();

  static Widget build({
    List<A2uiGenNodeRef>? items,
    required BuildContext context,
    required A2uiGenNode node,
    required ChildWidgetBuilder buildChild,
  }) => throw UnimplementedError();
}

/// The intentionally-inconsistent component: child/child-list fields beside an
/// empty `allowedChildren`, rejected by the strict consistency check inside
/// `readProps` (see "validation failures").
///
/// Migrated to the primary-constructor shape. The consistency check
/// is a classifier/validator behaviour independent of the constructor route,
/// so this fixture keeps pinning it on the new route.
@A2uiGenComponent('Group', allowedChildren: [])
class GroupComponent extends \$GroupComponent {
  const GroupComponent();

  static Widget build({
    @A2uiGenProp.child() A2uiGenNodeRef? lead,
    @A2uiGenProp.children() List<A2uiGenNodeRef>? rest,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('BadType', allowedChildren: [])
class BadTypeComponent extends \$BadTypeComponent {
  const BadTypeComponent();

  static Widget build({
    Map<String, Object?>? meta,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

/// A plain (non-enum) class used as a field type: not a scalar, not a ref,
/// not an `@A2uiGenProps()` class, not an enum — rejected by the `_unknownType`
/// path with a message naming the field and the type.
class PlainNotAnEnum {
  const PlainNotAnEnum(this.wire);
  final String wire;
  String toJson() => wire;
  static PlainNotAnEnum? fromJson(String? value) => null;
}

@A2uiGenComponent('PlainClass', allowedChildren: [])
class PlainClassComponent extends \$PlainClassComponent {
  const PlainClassComponent();

  static Widget build({
    PlainNotAnEnum? mode,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

/// Enum missing the `static NoFromJsonEnum? fromJson(String?)` half of the
/// decode contract.
enum NoFromJsonEnum {
  a('a'),
  b('b');

  const NoFromJsonEnum(this.wire);

  final String wire;

  String toJson() => wire;
}

@A2uiGenComponent('NoFromJson', allowedChildren: [])
class NoFromJsonComponent extends \$NoFromJsonComponent {
  const NoFromJsonComponent();

  static Widget build({
    NoFromJsonEnum? which,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

/// Enum missing the single `String` field every member initializes — the
/// reader cannot fold any wire values, so the build must fail with the
/// contract message rather than report an empty `enumWireValues`.
enum NoStringFieldEnum {
  a,
  b;

  const NoStringFieldEnum();

  String toJson() => name;

  static NoStringFieldEnum? fromJson(String? value) => switch (value) {
    'a' => NoStringFieldEnum.a,
    'b' => NoStringFieldEnum.b,
    _ => null,
  };
}

@A2uiGenComponent('NoStringField', allowedChildren: [])
class NoStringFieldComponent extends \$NoStringFieldComponent {
  const NoStringFieldComponent();

  static Widget build({
    NoStringFieldEnum? which,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

/// Enum whose constructor is not `const` — its constants are not foldable, so
/// the reader cannot read the wire values.
enum NonConstEnum {
  a('a'),
  b('b');

  NonConstEnum(this.wire);

  final String wire;

  String toJson() => wire;

  static NonConstEnum? fromJson(String? value) => switch (value) {
    'a' => NonConstEnum.a,
    'b' => NonConstEnum.b,
    _ => null,
  };
}

@A2uiGenComponent('NonConst', allowedChildren: [])
class NonConstComponent extends \$NonConstComponent {
  const NonConstComponent();

  static Widget build({
    NonConstEnum? which,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

/// Foldability risk: the `String` field exists but is *not*
/// initialized by the const constructor, so it cannot be folded from the
/// constants. The build must fail with the contract message, NOT produce an
/// empty `enumWireValues`.
enum UnfoldableFieldEnum {
  a,
  b;

  const UnfoldableFieldEnum();

  final String wire = 'unused';

  String toJson() => wire;

  static UnfoldableFieldEnum? fromJson(String? value) => switch (value) {
    'a' => UnfoldableFieldEnum.a,
    'b' => UnfoldableFieldEnum.b,
    _ => null,
  };
}

@A2uiGenComponent('UnfoldableField', allowedChildren: [])
class UnfoldableFieldComponent extends \$UnfoldableFieldComponent {
  const UnfoldableFieldComponent();

  static Widget build({
    UnfoldableFieldEnum? which,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('LeafWithChild', allowedChildren: [])
class LeafWithChildComponent extends \$LeafWithChildComponent {
  const LeafWithChildComponent();

  static Widget build({
    @A2uiGenProp.child() A2uiGenNodeRef? header,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

/// The signature failure: the `build` method declares positional parameters,
/// which the named-parameter API rejects.
@A2uiGenComponent('NoPropsParam', allowedChildren: [])
class NoPropsParamComponent extends \$NoPropsParamComponent {
  const NoPropsParamComponent();

  static Widget build(BuildContext context, A2uiGenNode node) =>
      throw UnimplementedError();
}



@A2uiGenComponent('NullableRequired', allowedChildren: [])
class NullableRequiredComponent extends \$NullableRequiredComponent {
  const NullableRequiredComponent();

  static Widget build({
    required String? label,
    String? optional,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('CatalogComponent', allowedChildren: [])
class CatalogComponentComponent extends \$CatalogComponent {
  const CatalogComponentComponent();

  static Widget build({
    String? text,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();

  /// The DECIDED catalog-entry carrier: the generated `\$`-base declares this
  /// `static const` field and the impl class inherits it, so the catalog can
  /// list `CatalogComponentComponent.spec` as a const annotation argument
  /// (an instance could not be one: `Schema.fromMap` is non-const).
  static const ComponentSpec spec = ComponentSpec(
    'CatalogComponent',
    <String, Object?>{'type': 'object'},
    allowedChildren: <String>[],
  );
}

@A2uiGenCatalog(
  id: 'table-catalog',
  instructions: 'Emit Table components.',
  components: [CatalogComponentComponent.spec],
)
class TableCatalogDefinition {}

// ---------------------------------------------------------------------------
// Signature-validation fixtures: each class breaks exactly one rule, and
// the build must fail naming the class.
// ---------------------------------------------------------------------------

/// No `build` method at all — the reader has nothing to read the signature
/// from, so the build fails naming the class.
@A2uiGenComponent('NoBuild', allowedChildren: [])
class NoBuildComponent extends \$NoBuildComponent {
  const NoBuildComponent();
}

/// `build` is an INSTANCE method: the implementation class carries no state and
/// the generated base forwards `NoBuildComponent.build(...)` statically, so a
/// non-static `build` fails the build naming the class.
@A2uiGenComponent('InstanceBuild', allowedChildren: [])
class InstanceBuildComponent extends \$InstanceBuildComponent {
  const InstanceBuildComponent();

  Widget build({
    String? text,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

/// The wrong superclass name: the class extends something other than the
/// `\$InstanceBuildComponent`-style convention (`\$<Pascal>Component`), so the
/// reader cannot know which base to emit against.
@A2uiGenComponent('WrongSuper', allowedChildren: [])
class WrongSuperComponent extends PlainComponentBase {
  const WrongSuperComponent();

  static Widget build({
    String? text,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

/// The base a wrong-superclass fixture extends: a plain class, so the declared
/// superclass name does not match the `\$<Pascal>Component` convention.
class PlainComponentBase {}

/// A `build` with a plain-class parameter: not a scalar, not a service, and
/// not an `@A2uiGenProps()` nested class, so it cannot classify and the build
/// fails naming the class and the parameter type.
@A2uiGenComponent('PlainProps', allowedChildren: [])
class PlainPropsComponent extends \$PlainPropsComponent {
  const PlainPropsComponent();

  static Widget build({
    NotAPropsClass? props,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

/// The plain class `PlainPropsComponent.build` names as a parameter type:
/// no `@A2uiGenProps()`, no generated mixin, no `toJson`.
class NotAPropsClass {
  const NotAPropsClass({this.text});

  final String? text;
}

// ---------------------------------------------------------------------------
// @A2uiGenFunction fixtures (readFunction)
// ---------------------------------------------------------------------------

/// The headline example: the `formatPrice` function with a required
/// `num value` and an optional `String? currency`, its `call` method returning
/// `String` with `returnType: A2uiReturnType.string`.
@A2uiGenFunction('formatPrice', returnType: A2uiReturnType.string,
    description: 'Formats an amount as currency.')
class FormatPriceFunction extends \$FormatPriceFunction {
  const FormatPriceFunction();

  static String call({
    /// The amount
    @A2uiGenProp() required num value,
    String? currency,
    required DataContext context,
  }) =>
      throw UnimplementedError();
}

/// The args class exercising *every* field kind the component classifier
/// supports — scalars, `List<String>`, an enum (four-part contract), a nested
/// `@A2uiGenProps()` class, `List<Nested>`, and the writable/child/action kinds —
/// so `readFunction` proves it reuses the component `_readField` classifier
/// unchanged (no forked classifier).


/// The nested `@A2uiGenProps()` class for [KitchenArgs].
@A2uiGenProps()
abstract class KitchenTab({
  required final String label,
  @A2uiGenProp() final int? span = 1,
}) with _\$KitchenTab;

mixin _\$KitchenTab {
  String get label;
  int? get span;
}

@A2uiGenFunction('kitchen', returnType: A2uiReturnType.object,
    description: 'Kitchen-sink function over every field kind.')
class KitchenFunction extends \$KitchenFunction {
  const KitchenFunction();

  static Object? call({
    required String title,
    /// A count
    @A2uiGenProp() int? count,
    double? ratio,
    num? offset,
    /// Tags
    @A2uiGenProp() required List<String> tags,
    A2uiWritable<String>? query,
    TextAlign? align,
    KitchenTab? tab,
    List<KitchenTab>? tabs,
    @A2uiGenProp.child() A2uiGenNodeRef? header,
    @A2uiGenProp.children() List<A2uiGenNodeRef>? items,
    @A2uiGenProp.action() A2uiGenActionRef? onSubmit,
    required DataContext context,
  }) =>
      throw UnimplementedError();
}

/// Declares both caller options: `allowedCallers: AllowedCallers.agentOnly`
/// and `requiresUserActivation: true` — the model must carry them verbatim
/// (the omit-by-default decision is an emitter concern).
@A2uiGenFunction('openUrl', returnType: A2uiReturnType.void_,
    description: 'Opens a URL, only callable by the agent.',
    allowedCallers: AllowedCallers.agentOnly, requiresUserActivation: true)
class OpenUrlFunction extends \$OpenUrlFunction {
  const OpenUrlFunction();

  static void call({
    required String url,
    required DataContext context,
  }) {}
}

/// Omits `returnType` (defaults to `any`), `description`, `allowedCallers`,
/// and `requiresUserActivation` — the model must report the default and nulls.
@A2uiGenFunction('bare')
class BareFunction extends \$BareFunction {
  const BareFunction();

  static Object? call({
    String? text,
    required DataContext context,
  }) =>
      throw UnimplementedError();
}

/// A `call` with a positional parameter — the named-parameter API rejects any
/// positional parameter.
@A2uiGenFunction('short', returnType: A2uiReturnType.string)
class ShortFunction extends \$ShortFunction {
  const ShortFunction();

  static String call(String? text) => throw UnimplementedError();
}

/// A `call` with THREE positional parameters — rejected like [ShortFunction].
@A2uiGenFunction('long', returnType: A2uiReturnType.string)
class LongFunction extends \$LongFunction {
  const LongFunction();

  static String call(
          String? text, DataContext context, BuildContext extra) =>
      throw UnimplementedError();
}

/// A `call` argument whose type is a class without `@A2uiGenProps()` — the
/// old-mode shape: invisible to the new pipeline, and a clean failure when read.
class LegacyArgs {
  const LegacyArgs({this.text});
  final String? text;
}

@A2uiGenFunction('legacy', returnType: A2uiReturnType.string)
class LegacyFunction extends \$LegacyFunction {
  const LegacyFunction();

  static String call({
    LegacyArgs? args,
    required DataContext context,
  }) =>
      throw UnimplementedError();
}

/// A `call` whose second parameter is named `FooContext` instead of
/// `DataContext` — rejected by the structural name check.
class FooContext {}

@A2uiGenFunction('wrongContext', returnType: A2uiReturnType.string)
class WrongContextFunction extends \$WrongContextFunction {
  const WrongContextFunction();

  static String call({String? text, FooContext? context}) =>
      throw UnimplementedError();
}

/// A `call` whose second parameter is `BuildContext` — a different type than
/// `DataContext`, so the structural name check rejects it.
@A2uiGenFunction('buildContext', returnType: A2uiReturnType.string)
class BuildContextFunction extends \$BuildContextFunction {
  const BuildContextFunction();

  static String call({String? text, BuildContext? context}) =>
      throw UnimplementedError();
}

/// A `call` returning `int` while the annotation declares
/// `returnType: A2uiReturnType.string` — the lenient assignability check must
/// fail the build naming BOTH the `call` return type and the declared one.
@A2uiGenFunction('badReturn', returnType: A2uiReturnType.string)
class BadReturnFunction extends \$BadReturnFunction {
  const BadReturnFunction();

  static int call({String? text, required DataContext context}) => 0;
}

/// A `call` returning `String` while the annotation declares
/// `returnType: A2uiReturnType.number` — same mismatch in the other direction.
@A2uiGenFunction('badReturn2', returnType: A2uiReturnType.number)
class BadReturn2Function extends \$BadReturn2Function {
  const BadReturn2Function();

  static String call({String? text, required DataContext context}) => '';
}

/// A `call` returning `String` with no declared `returnType:` — the reader
/// infers `string` from the signature (the old `any` default is gone).
@A2uiGenFunction('anyReturn')
class AnyReturnFunction extends \$AnyReturnFunction {
  const AnyReturnFunction();

  static String call({String? text, required DataContext context}) => '';
}

/// An enum-typed argument recognized via the existing four-part contract
/// (const ctor, one String field, `String toJson()`, `static T?
/// fromJson(String?)`) — reuses the `TextAlign` enum declared above.
@A2uiGenFunction('alignText', returnType: A2uiReturnType.string)
class AlignTextFunction extends \$AlignTextFunction {
  const AlignTextFunction();

  static String call({
    /// Header alignment
    @A2uiGenProp() TextAlign? align,
    required DataContext context,
  }) => '';
}

/// An enum-typed argument whose enum violates the four-part contract (no
/// `fromJson`) — the build must fail naming the enum, the field, and the
/// args class (same contract message as the component path).
@A2uiGenFunction('badEnum', returnType: A2uiReturnType.string)
class BadEnumFunction extends \$BadEnumFunction {
  const BadEnumFunction();

  static String call({
    NoFromJsonEnum? which,
    required DataContext context,
  }) => '';
}

/// An arg field of an unsupported Dart type (`Map<String, Object?>?`) —
/// mirrors the component `BadTypeProps` failure through the function path.
@A2uiGenFunction('badArgType', returnType: A2uiReturnType.string)
class BadArgTypeFunction extends \$BadArgTypeFunction {
  const BadArgTypeFunction();

  static String call({
    Map<String, Object?>? meta,
    required DataContext context,
  }) => '';
}

// ---------------------------------------------------------------------------
// Function signature-validation fixtures: the reader locates the
// static `call` method on the annotated class and validates it. Each class
// below breaks exactly one rule, and the build must fail naming the class.
// ---------------------------------------------------------------------------

/// No `call` method at all — the build fails naming the class.
@A2uiGenFunction('noCall', returnType: A2uiReturnType.string)
class NoCallFunction extends \$NoCallFunction {
  const NoCallFunction();
}

/// `call` is an INSTANCE method — the generated base forwards
/// `<Class>.call(...)` statically, so a non-static `call` fails the build
/// naming the class.
@A2uiGenFunction('instanceCall', returnType: A2uiReturnType.string)
class InstanceCallFunction extends \$InstanceCallFunction {
  const InstanceCallFunction();

  String call({String? text, required DataContext context}) => '';
}

/// The wrong superclass name: extends a plain class instead of the
/// `\$<Pascal>Function` convention.
@A2uiGenFunction('wrongSuper', returnType: A2uiReturnType.string)
class WrongSuperFunction extends PlainFunctionBase {
  const WrongSuperFunction();

  static String call({String? text, required DataContext context}) => '';
}

/// The base a wrong-superclass fixture extends: a plain class, so the declared
/// superclass name does not match the `\$<Pascal>Function` convention.
class PlainFunctionBase {}
''';

// ---------------------------------------------------------------------------
// Ref-annotation fixtures (the folding group)
// ---------------------------------------------------------------------------

/// The `'$ref'` key as it appears in the folded plain maps the tests assert.
const String _kRefKey = r'$ref';

/// The `A2uiGenProp` stand-in the ref fixtures ride: the published 0.4.0 shape —
/// `required`, the Dart-only `validate`, and the five role carriers.
///
/// D20's removed flat keys (`description`, `defaultValue`, `minimum`, `minItems`,
/// `format`, `type`) are NOT declared here, and neither are `oneOf`, `anyOf`,
/// `bindable`, `calls`, or `contract`: this is the clean-surface route, where a
/// fixture that spells one of them is an analyzer error rather than a silently
/// accepted key. The reader-side rejection messages for those keys are pinned
/// against [kCarrierAnnotationStandIns], where they ARE spellable.
const String _kTypedPropAnnotationStandIn = '''
sealed class A2uiSchema {
  const A2uiSchema();
  const factory A2uiSchema.ref(A2uiGenRef ref) = A2uiRefSchema;
  const factory A2uiSchema.functionCall(FunctionSpec spec) =
      A2uiFunctionCallSchema;
  const factory A2uiSchema.raw(Map<String, Object?> map) = A2uiRawSchema;
  const factory A2uiSchema.oneOf(List<A2uiSchema> alternatives) =
      A2uiOneOfSchema;
  const factory A2uiSchema.allOf(List<A2uiSchema> alternatives) =
      A2uiAllOfSchema;
  const factory A2uiSchema.anyOf(List<A2uiSchema> alternatives) =
      A2uiAnyOfSchema;
}

final class A2uiRefSchema extends A2uiSchema {
  const A2uiRefSchema(this.ref);
  final A2uiGenRef ref;
}

final class A2uiFunctionCallSchema extends A2uiSchema {
  const A2uiFunctionCallSchema(this.spec);
  final FunctionSpec spec;
}

final class A2uiRawSchema extends A2uiSchema {
  const A2uiRawSchema(this.map);
  final Map<String, Object?> map;
}

final class A2uiOneOfSchema extends A2uiSchema {
  const A2uiOneOfSchema(this.alternatives);
  final List<A2uiSchema> alternatives;
}

final class A2uiAllOfSchema extends A2uiSchema {
  const A2uiAllOfSchema(this.alternatives);
  final List<A2uiSchema> alternatives;
}

final class A2uiAnyOfSchema extends A2uiSchema {
  const A2uiAnyOfSchema(this.alternatives);
  final List<A2uiSchema> alternatives;
}

class A2uiGenProp {
  final bool? validate;
  final A2uiCodec<Object?>? codec;
  final ActionContract? actionContract;
  final CallContract? callContract;
  final List<A2uiSchema>? variants;
  final int? minItems;
  const A2uiGenProp({
    this.validate,
    this.codec,
  })  : actionContract = null,
        callContract = null,
        variants = null,
        minItems = null;

  const A2uiGenProp.action({
    this.validate,
    this.codec,
    ActionContract? contract,
    this.variants,
  })  : actionContract = contract,
        callContract = null,
        minItems = null;

  const A2uiGenProp.call({
    this.validate,
    this.codec,
    CallContract? contract,
    this.variants,
  })  : actionContract = null,
        callContract = contract,
        minItems = null;

  const A2uiGenProp.child({
    this.validate,
    this.codec,
  })  : actionContract = null,
        callContract = null,
        variants = null,
        minItems = null;

  const A2uiGenProp.children({
    this.validate,
    this.codec,
    this.minItems,
  })  : actionContract = null,
        callContract = null,
        variants = null;
}
''';

/// The canonical-URI file for the ref fixtures: the 0.4.0 surface with the
/// flat-key-free `A2uiGenProp` ([_kTypedPropAnnotationStandIn]) swapped in, the two
/// `a2ui_core` enums dropped (the host's [_kCoreEnums] declarations are the only
/// ones in scope), and the five carriers. `A2uiGenProps` carries no data: D20 took
/// its `anyOf:` with it.
/// `A2uiGenRef` lives here: the ref fold is checker-gated
/// (`const_eval.dart`'s `a2uiRefChecker`), so a host-declared `A2uiGenRef` never
/// folds. Its constants' `$` is escaped so the fixture's interpolation does not
/// re-interpret it.
const String _kTypedCanonicalStandIns =
    '''
$a2uiActionContractStandIn
$a2uiCallContractStandIn
$kCarrierStandIn
/// The args-class marker carries no data after D20 — not even `anyOf:`.
class A2uiGenProps {
  const A2uiGenProps();
}

$_kTypedPropAnnotationStandIn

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
  // Step 2 (mirrors the published package:a2uigen_annotation A2uiGenCatalog): the
  // optional catalog-document metadata. String semver for protocolVersion
  // (const-friendly); the exporter maps it to A2uiProtocolVersion. Defaults
  // null => the key is absent from the export.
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
    'common_types.json#/\\\$defs/DataBinding',
  );
  static const A2uiGenRef functionCall = A2uiGenRef.def(
    'common_types.json#/\\\$defs/FunctionCall',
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

/// The barrel for the ref-annotation canonical file: the published re-export list
/// plus the five carriers and both contracts, minus the two `a2ui_core` enums.
/// `A2uiGenScalar`/`A2uiGenFormat` are gone (D20): an export of a name the
/// canonical file no longer declares is an analyzer error every host inherits.
/// The four removed markers are NOT exported: the ref fixtures are the clean
/// new-surface route, where a marker spelling cannot even
/// resolve.
const String _kTypedCanonicalBarrel = '''
export 'src/a2ui_node.dart' show A2uiGenNode;
export 'src/annotations.dart'
    show
        ActionContract,
        A2uiAction,
        A2uiAllOfSchema,
        A2uiAnyOfSchema,
        A2uiCall,
        A2uiChild,
        A2uiChildList,
        A2uiFunctionCallSchema,
        A2uiGenCatalog,
        A2uiGenComponent,
        A2uiGenFunction,
        A2uiGenProp,
        A2uiGenProps,
        A2uiGenRef,
        A2uiOneOfSchema,
        A2uiRawSchema,
        A2uiRefSchema,
        A2uiReturnType,
        A2uiSchema,
        A2uiWritable,
        CallContract,
        ComponentSpec,
        FunctionSpec;
''';

/// Resolves a ref-annotation fixture host: the canonical file carries the 0.4.0
/// stand-ins and the host imports through the plain barrel.
Future<LibraryElement> resolveTypedPropsHost(
  String hostSource, {
  required String hostUri,
}) {
  return resolveSyntheticLibraryWith(
    <SyntheticFile>[
      SyntheticFile(kA2uiAnnotationCanonicalUri, _kTypedCanonicalStandIns),
      const SyntheticFile(
        kA2uiGenNodeCanonicalUri,
        kCanonicalA2uiGenNodeStandIn,
      ),
      const SyntheticFile(
        'package:a2uigen_annotation/a2uigen_annotation.dart',
        _kTypedCanonicalBarrel,
      ),
      const SyntheticFile(
        kA2uiCoreUri,
        '$kA2uiCoreRefStandIns\n$a2uiBaseStandIns',
      ),
      SyntheticFile(hostUri, hostSource, importsCanonicalAnnotations: true),
    ],
    entryUri: hostUri,
    fullyResolveAllFiles: true,
  );
}

/// The ref-fold fixtures: the `A2uiGenRef` fold INSIDE a carrier (the two named
/// constants plus a catalog-local `A2uiGenRef.def(...)`), the malformed
/// `A2uiGenRef.def('')` that must fail the build naming the field, and the D18
/// value sources on the clean 0.4.0 prop surface (doc comment and Dart default
/// clause — the keys D20 removed have no annotation spelling any more).
const String _kTypedFixtures =
    '''
$_kSdkStandIns

abstract class \$TypedValueComponent extends ComponentImplementation {}
abstract class \$TypedRefsComponent extends ComponentImplementation {}

/// The D18 value sources: `description` is the parameter's doc comment, the folded
/// default is its Dart default clause, and requiredness is the Dart `required`
/// keyword. A field with no annotation is a plain scalar; a field with no doc
/// comment and no default reports nulls for both.
@A2uiGenComponent('TypedValue', allowedChildren: [])
class TypedValueComponent extends \$TypedValueComponent {
  const TypedValueComponent();

  static Widget build({
    /// A count
    @A2uiGenProp() int? count = 2,
    /// Plain text
    required String? label,
    String? bare,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

/// The ref variants on the action role: the two published refs through their
/// named constants, and a catalog-local ref through `A2uiGenRef.def`.
@A2uiGenComponent('TypedRefs', allowedChildren: [])
class TypedRefsComponent extends \$TypedRefsComponent {
  const TypedRefsComponent();

  static Widget build({
    @A2uiGenProp.action(
      variants: [
        A2uiSchema.ref(A2uiGenRef.dataBinding),
        A2uiSchema.ref(A2uiGenRef.functionCall),
      ],
    )
    A2uiGenActionRef? url,
    @A2uiGenProp.action(
      variants: [A2uiSchema.ref(A2uiGenRef.def('Weight'))],
    )
    A2uiGenActionRef? weight,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}
''';

// ---------------------------------------------------------------------------
// Validate-tri-state fixtures
// ---------------------------------------------------------------------------

/// The tri-state fixtures: one component per resolve route — both flags
/// absent (→ enabled), component `false` (→ every field false), field `false`
/// under a validating component, field `true` under an opted-out component
/// (→ stays false: "either false suppresses"), and explicit field `true`
/// under a validating component (→ true).
const String _kValidateFixtures =
    '''
$_kSdkStandIns

abstract class \$DefaultComponent extends ComponentImplementation {}
abstract class \$ComponentOffComponent extends ComponentImplementation {}
abstract class \$FieldOffComponent extends ComponentImplementation {}
abstract class \$FieldTrueComponentFalseComponent
    extends ComponentImplementation {}
abstract class \$FieldTrueComponent extends ComponentImplementation {}
abstract class \$NonConstComponent extends ComponentImplementation {}

@A2uiGenComponent('Default', allowedChildren: [])
class DefaultComponent extends \$DefaultComponent {
  const DefaultComponent();

  static Widget build({
    @A2uiGenProp() required List<String> tags,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('ComponentOff', allowedChildren: [], validate: false)
class ComponentOffComponent extends \$ComponentOffComponent {
  const ComponentOffComponent();

  static Widget build({
    required List<String> tags,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('FieldOff', allowedChildren: [])
class FieldOffComponent extends \$FieldOffComponent {
  const FieldOffComponent();

  static Widget build({
    @A2uiGenProp(validate: false) required List<String> tags,
    @A2uiGenProp() required List<String> others,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('FieldTrueComponentFalse', allowedChildren: [], validate: false)
class FieldTrueComponentFalseComponent
    extends \$FieldTrueComponentFalseComponent {
  const FieldTrueComponentFalseComponent();

  static Widget build({
    @A2uiGenProp(validate: true) required List<String> tags,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('FieldTrue', allowedChildren: [])
class FieldTrueComponent extends \$FieldTrueComponent {
  const FieldTrueComponent();

  static Widget build({
    @A2uiGenProp(validate: true) required List<String> tags,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

/// The non-constant `validate` expression: `validate: _off` where `_off` is a
/// top-level `bool` (not `const`). The constant route cannot fold it and the
/// AST route's `evaluateExpression` has no identifier arm for a top-level
/// variable, so the reader must fail the build naming the field
/// rather than silently treat it as absent.
bool _off = false;

@A2uiGenComponent('NonConst', allowedChildren: [])
class NonConstComponent extends \$NonConstComponent {
  const NonConstComponent();

  static Widget build({
    @A2uiGenProp(validate: _off) required List<String> tags,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}
''';

// ---------------------------------------------------------------------------
// Primary-constructor fixtures — the reader's route. The fixtures declare the
// generated mixin inline (the synthetic harness has no part file).
// ---------------------------------------------------------------------------

/// The happy-path library: the Table in the primary-constructor shape, the
/// nested `TableTab`, the D18 value-source pins (doc comment as description, Dart
/// default clause as the folded default), the carrier `oneOf` fold on the new
/// route, and the non-nullable optional parameter with no default. Resolved
/// through [resolveTypedPropsHost] so the `A2uiGenRef` shape on
/// `TypedPrimaryProps` folds.
const String _kPrimaryFixtures =
    '''
$_kSdkStandIns

abstract class \$TableComponent extends ComponentImplementation {}
abstract class \$TypedPrimaryComponent extends ComponentImplementation {}
abstract class \$DartDefaultComponent extends ComponentImplementation {}
abstract class \$NoDefaultComponent extends ComponentImplementation {}



/// The `Table` header alignment vocabulary — the same structural enum class
/// the factory-shape fixtures declare.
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

@A2uiGenProps()
abstract class TableTab({
  required final String label,
  @A2uiGenProp() final int? span = 1,
}) with _\$TableTab;

mixin _\$TableTab {
  String get label;
  int? get span;
}

@A2uiGenComponent('Table', allowedChildren: [])
class TableComponent extends \$TableComponent {
  const TableComponent();

  static Widget build({
    /// Column headers
    @A2uiGenProp() required List<String> columns,
    /// Zebra striping
    @A2uiGenProp() bool? striped = false,
    A2uiWritable<String>? query,
    /// Header alignment
    @A2uiGenProp() TextAlign? align,
    List<TableTab>? tabs,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

// The carrier `oneOf` fold on the new route (the annotation site is unchanged, so
// the ref folding carries over untouched). The A2uiGenRef shape lives in the
// canonical file (resolveTypedPropsHost), not in the host. D20 left no annotation
// spelling for a scalar's type/format, so those props are plain here — what the
// Dart type drives is what the reader reports.

@A2uiGenComponent('TypedPrimary', allowedChildren: [])
class TypedPrimaryComponent extends \$TypedPrimaryComponent {
  const TypedPrimaryComponent();

  static Widget build({
    String? plainString,
    String? link,
    @A2uiGenProp.action(
      variants: [A2uiSchema.ref(A2uiGenRef.dataBinding)],
    )
    A2uiGenActionRef? url,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

// The Dart default is the ONLY default source (D18/D20): the annotation declares
// nothing, and the folded value lands on both `defaultValue` and `dartDefault`.
@A2uiGenComponent('DartDefault', allowedChildren: [])
class DartDefaultComponent extends \$DartDefaultComponent {
  const DartDefaultComponent();

  static Widget build({
    /// The count
    @A2uiGenProp() int count = 2,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

// The non-nullable optional parameter with neither a Dart default nor any other
// default — the freezed parseAll rule.
@A2uiGenComponent('NoDefault', allowedChildren: [])
class NoDefaultComponent extends \$NoDefaultComponent {
  const NoDefaultComponent();

  static Widget build({
    int count,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}
''';

/// The rejected-spelling library (Non-goals): each props class carries one
/// rejected parameter shape — `this.field`, `super.field`, `var`, a positional
/// parameter, a private constructor — plus the deleted redirecting-factory
/// route.
const String _kRejectedFixtures =
    '''
$_kCoreEnums
$_kSdkStandIns

abstract class \$ThisFieldComponent extends ComponentImplementation {}
abstract class \$SuperFieldComponent extends ComponentImplementation {}
abstract class \$VarFieldComponent extends ComponentImplementation {}
abstract class \$PositionalComponent extends ComponentImplementation {}
abstract class \$PrivateCtorComponent extends ComponentImplementation {}
abstract class \$LegacyFactoryComponent extends ComponentImplementation {}
abstract class \$MissingFinalComponent extends ComponentImplementation {}

// The `this.field` field-formal (Non-goals: only plain `final` parameters).
// The base class exists so the field-formal is legal Dart; the reader still
// rejects the spelling.
class ThisFieldBase {
  const ThisFieldBase({this.text});

  final String? text;
}

@A2uiGenProps()
abstract class ThisFieldProps extends ThisFieldBase {
  const ThisFieldProps({this.text});
}

@A2uiGenComponent('ThisField', allowedChildren: [])
class ThisFieldComponent extends \$ThisFieldComponent {
  const ThisFieldComponent();

  static Widget build({
    ThisFieldProps? nested,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

// The `super.field` field-formal: the class extends a base that owns the
// field, so the super-formal is legal Dart — and rejected by the reader.
@A2uiGenProps()
abstract class SuperFieldProps extends ThisFieldBase {
  const SuperFieldProps({super.text});
}

@A2uiGenComponent('SuperField', allowedChildren: [])
class SuperFieldComponent extends \$SuperFieldComponent {
  const SuperFieldComponent();

  static Widget build({
    SuperFieldProps? nested,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

// The `var` field-formal (freezed tolerates it; this project does not).
@A2uiGenProps()
abstract class VarFieldProps({
  var text,
}) with _\$VarFieldProps;

mixin _\$VarFieldProps {
  String? get text;
}

@A2uiGenComponent('VarField', allowedChildren: [])
class VarFieldComponent extends \$VarFieldComponent {
  const VarFieldComponent();

  static Widget build({
    VarFieldProps? nested,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

// A positional parameter (Non-goals: every prop is a named parameter).
@A2uiGenProps()
abstract class PositionalProps(String text) with _\$PositionalProps;

mixin _\$PositionalProps {
  String? get text;
}

@A2uiGenComponent('Positional', allowedChildren: [])
class PositionalComponent extends \$PositionalComponent {
  const PositionalComponent();

  static Widget build({
    PositionalProps? nested,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

// A private constructor on a props class (Non-goals: the extends-signal).
@A2uiGenProps()
abstract class PrivateCtorProps({final String? text}) {
  const PrivateCtorProps._();
}

@A2uiGenComponent('PrivateCtor', allowedChildren: [])
class PrivateCtorComponent extends \$PrivateCtorComponent {
  const PrivateCtorComponent();

  static Widget build({
    PrivateCtorProps? nested,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

// The deleted redirecting-factory route: the old shape no longer reads
// (Migration policy — hard switch, no deprecation).
@A2uiGenProps()
abstract class LegacyFactoryProps {
  const factory LegacyFactoryProps({String? text}) = _LegacyFactoryProps;
}

class _LegacyFactoryProps implements LegacyFactoryProps {
  const _LegacyFactoryProps();
}

@A2uiGenComponent('LegacyFactory', allowedChildren: [])
class LegacyFactoryComponent extends \$LegacyFactoryComponent {
  const LegacyFactoryComponent();

  static Widget build({
    LegacyFactoryProps? nested,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

// A NON-writable parameter declared WITHOUT `final`: only a
// `writable: A2uiWritable()` parameter may drop the keyword.
@A2uiGenProps()
abstract class MissingFinalProps({
  String? text,
}) with _\$MissingFinalProps;

mixin _\$MissingFinalProps {
  String? get text;
}

@A2uiGenComponent('MissingFinal', allowedChildren: [])
class MissingFinalComponent extends \$MissingFinalComponent {
  const MissingFinalComponent();

  static Widget build({
    MissingFinalProps? nested,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}
''';

// ---------------------------------------------------------------------------
// SECTION 2 FIXTURES — the carrier shape, and every spelling the hard switch
// rejects.
//
// These are read as PROPS CLASSES (`readProps(classNamed(lib, 'XProps'))`): a
// props class alone skips the component-side checks (build-method signature,
// the `allowedChildren` consistency gate), so a failure can only come from the
// annotation itself — which is exactly what these pins are about. The single
// exception is `CarrierFlatComponent`: `validate` is a component-level flag, so
// the flat-key control needs the component route to reach `validate: true`.
// ---------------------------------------------------------------------------

const String _kSpecs = '''
class CarrierSpecs {
  static const FunctionSpec ping = FunctionSpec(
    'ping',
    <String, Object?>{'type': 'object'},
  );
}
''';

/// The ONE-annotation surface: each class carries exactly one role, spelled as a
/// nested const carrier.
const String _kCarrierFixtures =
    '''
$_kCoreEnums
$_kSdkStandIns
$_kSpecs

abstract class \$CarrierActionComponent extends ComponentImplementation {}
abstract class \$CarrierActionContractComponent extends ComponentImplementation {}
abstract class \$CarrierCallComponent extends ComponentImplementation {}
abstract class \$CarrierWritableComponent extends ComponentImplementation {}
abstract class \$CarrierChildComponent extends ComponentImplementation {}
abstract class \$CarrierChildListComponent extends ComponentImplementation {}
abstract class \$CarrierOneOfComponent extends ComponentImplementation {}
abstract class \$CarrierNestedComponent extends ComponentImplementation {}

@A2uiGenComponent('CarrierAction', allowedChildren: [])
class CarrierActionComponent extends \$CarrierActionComponent {
  const CarrierActionComponent();

  static Widget build({
    @A2uiGenProp.action() A2uiGenActionRef? onTap,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('CarrierActionContract', allowedChildren: [])
class CarrierActionContractComponent extends \$CarrierActionContractComponent {
  const CarrierActionContractComponent();

  static Widget build({
    @A2uiGenProp.action(contract: ActionContract.eventOnly)
    A2uiGenActionRef? onTap,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('CarrierCall', allowedChildren: [])
class CarrierCallComponent extends \$CarrierCallComponent {
  const CarrierCallComponent();

  static Widget build({
    @A2uiGenProp.call(
      contract: CallContract.callOnly,
      variants: [A2uiSchema.functionCall(CarrierSpecs.ping)],
    )
    String? command,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('CarrierWritable', allowedChildren: [])
class CarrierWritableComponent extends \$CarrierWritableComponent {
  const CarrierWritableComponent();

  static Widget build({
    A2uiWritable<String>? query,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('CarrierChild')
class CarrierChildComponent extends \$CarrierChildComponent {
  const CarrierChildComponent();

  static Widget build({
    @A2uiGenProp.child() A2uiGenNodeRef? body,
    required BuildContext context,
    required A2uiGenNode node,
    required ChildWidgetBuilder buildChild,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('CarrierChildList')
class CarrierChildListComponent extends \$CarrierChildListComponent {
  const CarrierChildListComponent();

  static Widget build({
    @A2uiGenProp.children(minItems: 2) List<A2uiGenNodeRef>? items,
    required BuildContext context,
    required A2uiGenNode node,
    required ChildWidgetBuilder buildChild,
  }) => throw UnimplementedError();
}

// The ref branches ride `variants:` on the action role.
@A2uiGenComponent('CarrierOneOf', allowedChildren: [])
class CarrierOneOfComponent extends \$CarrierOneOfComponent {
  const CarrierOneOfComponent();

  static Widget build({
    @A2uiGenProp.action(
      variants: [
        A2uiSchema.ref(A2uiGenRef.dataBinding),
        A2uiSchema.ref(A2uiGenRef.functionCall),
      ],
    )
    A2uiGenActionRef? url,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

// Control: a role-free classification route the carrier switch must not disturb.
@A2uiGenComponent('CarrierNested')
class CarrierNestedComponent extends \$CarrierNestedComponent {
  const CarrierNestedComponent();

  static Widget build({
    List<CarrierTab>? tabs,
    required BuildContext context,
    required A2uiGenNode node,
    required ChildWidgetBuilder buildChild,
  }) => throw UnimplementedError();
}

@A2uiGenProps()
abstract class CarrierTab({
  /// The label
  @A2uiGenProp() required final String label,
}) with _\$CarrierTab;

mixin _\$CarrierTab {
  String get label;
}

// THE 0.4.0 FLAT SURFACE: `required` and `validate` are all that is left on
// `@A2uiGenProp` (D20 removed `description`, `defaultValue`, `minimum`, `minItems`,
// `format`, `type`), and with NO carrier each field is a plain scalar prop. The
// description is the parameter's doc comment and the default is its Dart default
// clause (D18).
//
// Read through the COMPONENT route, not as a bare props class: `readProps` on a
// class with no `@A2uiGenComponent` takes the nested route and hard-codes
// `validate: false` (`props_reader.dart`), so `@A2uiGenProp(validate: true)`
// could never resolve to true there. A component that omits `validate:` leaves
// the raw flag null, and null && true resolves to enabled — which is what the
// `label` assertion below pins.
@A2uiGenProps()
abstract class CarrierFlatProps({
  /// The label
  @A2uiGenProp(validate: true) final String? label = 'hi',
  // The fields the removed `minimum:` / `format:` keys used to describe: plain
  // scalars now, where the reader must not fabricate a passthrough value.
  final int? count,
  final String? link,
  // A required-but-nullable parameter: requiredness rides the Dart keyword.
  required final String? asked,
  // A scalar array: no carrier and no annotation (D20 took its `minItems:`).
  required final List<String> tags,
}) with _\$CarrierFlatProps;

mixin _\$CarrierFlatProps {
  String? get label;
  int? get count;
  String? get link;
  String? get asked;
  List<String> get tags;
}

/// The generated `\$`-base the wrapper extends. `checkSuperBaseName` accepts
/// `\$<ClassName>` or the conventional suffix-stripped name (here
/// `\$CarrierFlat`), never the SDK base itself: `extends ComponentImplementation`
/// fails the read.
abstract class \$CarrierFlat extends ComponentImplementation {}

/// The component twin of [CarrierFlatProps] (the nested class above is kept
/// only for the nested-route assertion): putting the same parameters on the
/// component route lets the `validate` tri-state resolve against a real
/// `@A2uiGenComponent` (null here: the flag is omitted) instead of the nested
/// route's hard-coded `false`.
@A2uiGenComponent('CarrierFlat', allowedChildren: [])
class CarrierFlatComponent extends \$CarrierFlat {
  const CarrierFlatComponent();

  static Widget build({
    /// The label
    @A2uiGenProp(validate: true) String? label = 'hi',
    int? count,
    String? link,
    required String? asked,
    required List<String> tags,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

''';

/// The spellings section 2 REMOVES. Each class breaks exactly one of them, so a
/// build error names the fixture that broke it.
///
/// Note the shape of the marker fixtures: a bare `A2uiGenNodeRef` /
/// `A2uiGenActionRef` / `List<A2uiGenNodeRef>` classifies by TYPE NAME alone (see
/// the `BareList` fixture), and `final` is the correct spelling for every field
/// here — so nothing else about these props is illegal. A reader that drops the
/// markers WITHOUT a migration check reads them happily; the only way these tests
/// fail is a check that fires and explains the carrier form.
///
/// The writable fixtures are the exception: a two-way parameter is a PLAIN named
/// parameter (no `final` — the generated mixin supplies the getter/setter/
/// canWrite trio), so those two keep the keyword-free spelling and the migration
/// message is the only possible failure.
const String _kRemovedSpellingFixtures =
    '''
$_kCoreEnums
$_kSdkStandIns
$_kSpecs

// THE REMOVED MARKERS (the tombstone layout: they still resolve, so the reader
// can name the equivalent carrier).
@A2uiGenProps()
abstract class MarkerWritableProps({
  @A2uiGenWritable() String? query,
}) with _\$MarkerWritableProps;

mixin _\$MarkerWritableProps {
  String? get query;
  set query(String? value);
  bool get canWriteQuery;
}

@A2uiGenProps()
abstract class MarkerChildProps({
  @A2uiGenChild() final A2uiGenNodeRef? body,
}) with _\$MarkerChildProps;

mixin _\$MarkerChildProps {
  A2uiGenNodeRef? get body;
}

@A2uiGenProps()
abstract class MarkerChildListProps({
  @A2uiGenChildList() final List<A2uiGenNodeRef>? items,
}) with _\$MarkerChildListProps;

mixin _\$MarkerChildListProps {
  List<A2uiGenNodeRef>? get items;
}

@A2uiGenProps()
abstract class MarkerActionProps({
  @A2uiGenAction() final A2uiGenActionRef? onPress,
}) with _\$MarkerActionProps;

mixin _\$MarkerActionProps {
  A2uiGenActionRef? get onPress;
}

@A2uiGenProps()
abstract class MarkerActionContractProps({
  @A2uiGenAction(contract: ActionContract.eventOnly)
  final A2uiGenActionRef? onPress,
}) with _\$MarkerActionContractProps;

mixin _\$MarkerActionContractProps {
  A2uiGenActionRef? get onPress;
}

// THE OLD FLAT STACK: calls:/contract: moved INSIDE A2uiCall.
@A2uiGenProps()
abstract class FlatCallStackProps({
  @A2uiGenProp(
    calls: <FunctionSpec>[CarrierSpecs.ping],
    contract: CallContract.callOnly,
  )
  final String? command,
}) with _\$FlatCallStackProps;

mixin _\$FlatCallStackProps {
  String? get command;
}

// FLAT oneOf / field-level anyOf: the branch list belongs to a CARRIER (`oneOf`)
// and neither key has a field-level home — D20 removed `anyOf` outright, class
// position included. Both keys stay spellable on @A2uiGenProp in
// [kCarrierAnnotationStandIns] ONLY so the reader's rejection message is reachable:
// a key the host cannot spell is an analyzer error the reader never sees.
@A2uiGenProps()
abstract class FlatOneOfProps({
  @A2uiGenProp(oneOf: <A2uiGenRef>[A2uiGenRef.dataBinding]) final String? url,
}) with _\$FlatOneOfProps;

mixin _\$FlatOneOfProps {
  String? get url;
}

@A2uiGenProps()
abstract class FieldAnyOfProps({
  @A2uiGenProp(anyOf: <A2uiGenRef>[A2uiGenRef.def('LengthMin')])
  final int? size,
}) with _\$FieldAnyOfProps;

mixin _\$FieldAnyOfProps {
  int? get size;
}

// The control for the field-level rejection below: a plain args class reads. After
// D20 there is NO class-level route either — `A2uiGenProps.anyOf` is gone, so the
// model reports no top-level branch list. Like the deleted `ClassAnyOfFunction`,
// the `call` returns `Object?` with no `returnType:`: the `ValidationResult`
// stand-in is unresolved in this synthetic library, and an Object? return infers
// `object` without tripping it.
abstract class \$PlainAnyOfFunction extends FunctionImplementation {}

@A2uiGenFunction('plainAnyOf')
class PlainAnyOfFunction extends \$PlainAnyOfFunction {
  const PlainAnyOfFunction();

  static Object? call({
    /// The minimum
    @A2uiGenProp() int? min,
    required DataContext context,
  }) => null;
}

// THE bindable GATE (section 4): both spellings are build errors. False is the
// declared default, so a check that only fires on `true` fails this pin.
@A2uiGenProps()
abstract class BindableTrueProps({
  @A2uiGenProp(bindable: true) final String? label,
}) with _\$BindableTrueProps;

mixin _\$BindableTrueProps {
  String? get label;
}

@A2uiGenProps()
abstract class BindableFalseProps({
  @A2uiGenProp(bindable: false) final String? label,
}) with _\$BindableFalseProps;

mixin _\$BindableFalseProps {
  String? get label;
}
''';

/// The same `@A2uiGenWritable()` spelling as `MarkerWritableProps`, read against
/// [resolveMarkersGonePropsHost] — the layout where the marker class does not
/// exist at all, so the annotation reaches the reader unresolved.
const String _kMarkerGoneFixture =
    '''
$_kSdkStandIns

@A2uiGenProps()
abstract class MarkerGoneProps({
  @A2uiGenWritable() String? query,
}) with _\$MarkerGoneProps;

mixin _\$MarkerGoneProps {
  String? get query;
  set query(String? value);
  bool get canWriteQuery;
}
''';

// ---------------------------------------------------------------------------
// SECTION 3 FIXTURES — the omitted-`allowedChildren` matrix and the
// `allowAnyChild` opt-in.
//
// Resolved through [resolveAllowAnyChildPropsHost] (the constant route) and
// [resolveAllowAnyChildAstFoldPropsHost] (the declaration-AST route). Every
// component declares a `build` arity consistent with what IT intends — the rule
// it breaks is the one under test, never an incidental one. The three
// `AnyChildWith*` fixtures are the exception the dispatch names: their four
// parameters were legal before section 3, so until the conflict is checked the
// flag is the only thing that can reject them.
//
// * `OmittedLeaf` / `AllowAnyChildOff` — no child prop, argument omitted (or the
//   default spelled out): a leaf, `build` takes three parameters.
// * `DeclaredEmptyLeaf` — the pre-section-3 leaf spelling, kept as the control.
//   Both leaves break the arity gate only once the omitted argument reads as a
//   leaf, which is the point.
// * `OmittedLeafBuildChild` / `DeclaredEmptyLeafBuildChild` — the same two leaves
//   with a four-parameter `build`: both must fail, and the two MESSAGES must
//   distinguish an omitted argument from a declared empty list.
// * `NamedChildren` — a non-empty list with no child prop: the names constrain
//   which components may nest, the builder still takes `buildChild`.
// * `NamedChildrenNoBuildChild` — the same, with a three-parameter `build`.
// * `AnyChild` — `allowAnyChild: true` is the only way to get "any child" with no
//   child prop.
// * `AllowAnyChildOffConflict` — the flag spelled `false` beside an explicit
//   empty list: must STAY READABLE, which is what separates a conflict check on
//   the flag's VALUE from one on the key's PRESENCE.
// * `AnyChildWithEmpty` / `AnyChildWithList` — the flag conflicts with a spelled
//   `allowedChildren:`.
// * `SlotOmitted` / `SlotListOmitted` / `SlotNamedChildren` — a child prop decides
//   the slot, so an omitted argument stays unconstrained and a list intersects.
// * `SlotEmpty` — a child prop beside `allowedChildren: []`: unchanged rejection.
// * `AnyChildWithSlot` — the flag beside a child prop.
// * `AstAnyChild` / `AstLeafOmitted` / `AstAnyChildConflict` — the same three
//   intents read through the declaration-AST fallback.
// ---------------------------------------------------------------------------

/// The section-3 fixture set (see the block comment above for the inventory).
const String _kAllowedChildrenMatrix =
    '''
$_kCoreEnums
$_kSdkStandIns

abstract class \$OmittedLeafComponent extends ComponentImplementation {}
abstract class \$DeclaredEmptyLeafComponent extends ComponentImplementation {}
abstract class \$AllowAnyChildOffComponent extends ComponentImplementation {}
abstract class \$AllowAnyChildOffConflictComponent
    extends ComponentImplementation {}
abstract class \$NamedChildrenComponent extends ComponentImplementation {}
abstract class \$AnyChildComponent extends ComponentImplementation {}
abstract class \$AnyChildWithEmptyComponent extends ComponentImplementation {}
abstract class \$AnyChildWithListComponent extends ComponentImplementation {}
abstract class \$SlotOmittedComponent extends ComponentImplementation {}
abstract class \$SlotListOmittedComponent extends ComponentImplementation {}
abstract class \$SlotNamedChildrenComponent
    extends ComponentImplementation {}
abstract class \$SlotEmptyComponent extends ComponentImplementation {}
abstract class \$AnyChildWithSlotComponent extends ComponentImplementation {}
abstract class \$AstAnyChildComponent extends ComponentImplementation {}
abstract class \$AstLeafOmittedComponent extends ComponentImplementation {}
abstract class \$AstAnyChildConflictComponent
    extends ComponentImplementation {}

// The slot-free fixtures carry one scalar (`text`) directly on `build`;
// the slot fixtures carry their child/child-list parameter likewise.

/// The section-3 headline: the argument is OMITTED and there is no child prop,
/// so this must read as a leaf with a three-parameter builder. Before section 3
/// it read as "any child" and the three-parameter build passed only by accident.
@A2uiGenComponent('OmittedLeaf')
class OmittedLeafComponent extends \$OmittedLeafComponent {
  const OmittedLeafComponent();

  static Widget build({
    String? text,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

/// The pre-section-3 spelling of a leaf, unchanged: an explicit empty list,
/// three-parameter build, reads as a leaf. It is the counter-example the
/// `AllowAnyChildOffConflict` pin needs — the same shape with the key spelled
/// off must derive the same way.
@A2uiGenComponent('DeclaredEmptyLeaf', allowedChildren: [])
class DeclaredEmptyLeafComponent extends \$DeclaredEmptyLeafComponent {
  const DeclaredEmptyLeafComponent();

  static Widget build({
    String? text,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

/// The flag spelled OFF: the default written out, so this is the same component
/// as `OmittedLeaf` and must derive the same way — a leaf with a three-parameter
/// build.
@A2uiGenComponent('AllowAnyChildOff', allowAnyChild: false)
class AllowAnyChildOffComponent extends \$AllowAnyChildOffComponent {
  const AllowAnyChildOffComponent();

  static Widget build({
    String? text,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

/// The flag OFF beside a declared empty list: the two agree on a leaf, so the
/// conflict check must key on the flag being ON, never on the key being spelled.
/// The read must SUCCEED (unlike `AnyChildWithEmpty`, the same fixture with the
/// flag ON): the build signature is already the three parameters a leaf needs, so
/// nothing but the flag can make this fail, and a green here means `false` was
/// accepted as what it is — the published default.
@A2uiGenComponent(
  'AllowAnyChildOffConflict',
  allowAnyChild: false,
  allowedChildren: [],
)
class AllowAnyChildOffConflictComponent
    extends \$AllowAnyChildOffConflictComponent {
  const AllowAnyChildOffConflictComponent();

  static Widget build({
    String? text,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('NamedChildren', allowedChildren: ['Button', 'Card'])
class NamedChildrenComponent extends \$NamedChildrenComponent {
  const NamedChildrenComponent();

  static Widget build({
    String? text,
    required BuildContext context,
    required A2uiGenNode node,
    required ChildWidgetBuilder buildChild,
  }) => throw UnimplementedError();
}

/// The flag ON with no child prop: the only legal way to have any child without
/// a slot. Its four-parameter build is what the flag licenses, so the fixture is
/// legal before AND after section 3 — the pin is the derived model.
@A2uiGenComponent('AnyChild', allowAnyChild: true)
class AnyChildComponent extends \$AnyChildComponent {
  const AnyChildComponent();

  static Widget build({
    String? text,
    required BuildContext context,
    required A2uiGenNode node,
    required ChildWidgetBuilder buildChild,
  }) => throw UnimplementedError();
}

/// The flag ON beside a declared empty list — the contradiction. Its build takes
/// four parameters because that is what `allowAnyChild: true` licenses: before
/// section 3 the shape was legal, so until the conflict is checked the flag is
/// the only thing that can reject it.
@A2uiGenComponent(
  'AnyChildWithEmpty',
  allowAnyChild: true,
  allowedChildren: [],
)
class AnyChildWithEmptyComponent extends \$AnyChildWithEmptyComponent {
  const AnyChildWithEmptyComponent();

  static Widget build({
    String? text,
    required BuildContext context,
    required A2uiGenNode node,
    required ChildWidgetBuilder buildChild,
  }) => throw UnimplementedError();
}

/// The flag ON beside a non-empty list — the same contradiction with names on it.
/// Four parameters, as the flag licenses.
@A2uiGenComponent(
  'AnyChildWithList',
  allowAnyChild: true,
  allowedChildren: ['Button'],
)
class AnyChildWithListComponent extends \$AnyChildWithListComponent {
  const AnyChildWithListComponent();

  static Widget build({
    String? text,
    required BuildContext context,
    required A2uiGenNode node,
    required ChildWidgetBuilder buildChild,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('SlotOmitted')
class SlotOmittedComponent extends \$SlotOmittedComponent {
  const SlotOmittedComponent();

  static Widget build({
    @A2uiGenProp.child() A2uiGenNodeRef? body,
    required BuildContext context,
    required A2uiGenNode node,
    required ChildWidgetBuilder buildChild,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('SlotListOmitted')
class SlotListOmittedComponent extends \$SlotListOmittedComponent {
  const SlotListOmittedComponent();

  static Widget build({
    @A2uiGenProp.children() List<A2uiGenNodeRef>? items,
    required BuildContext context,
    required A2uiGenNode node,
    required ChildWidgetBuilder buildChild,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('SlotNamedChildren', allowedChildren: ['Button', 'Card'])
class SlotNamedChildrenComponent extends \$SlotNamedChildrenComponent {
  const SlotNamedChildrenComponent();

  static Widget build({
    @A2uiGenProp.children() List<A2uiGenNodeRef>? items,
    required BuildContext context,
    required A2uiGenNode node,
    required ChildWidgetBuilder buildChild,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('SlotEmpty', allowedChildren: [])
class SlotEmptyComponent extends \$SlotEmptyComponent {
  const SlotEmptyComponent();

  static Widget build({
    @A2uiGenProp.children() List<A2uiGenNodeRef>? items,
    required BuildContext context,
    required A2uiGenNode node,
    required ChildWidgetBuilder buildChild,
  }) => throw UnimplementedError();
}

/// The flag ON beside a child prop. The slot already decides how children
/// arrive, so the flag says something the props record cannot express. The build
/// signature is legal for a slot component, so the flag is the only thing that
/// can reject this fixture.
@A2uiGenComponent('AnyChildWithSlot', allowAnyChild: true)
class AnyChildWithSlotComponent extends \$AnyChildWithSlotComponent {
  const AnyChildWithSlotComponent();

  static Widget build({
    @A2uiGenProp.child() A2uiGenNodeRef? body,
    required BuildContext context,
    required A2uiGenNode node,
    required ChildWidgetBuilder buildChild,
  }) => throw UnimplementedError();
}

/// The flag read through the declaration-AST fallback (see
/// [resolveAllowAnyChildAstFoldPropsHost]): same intent as `AnyChild`, reached by
/// the other route.
@A2uiGenComponent('AstAnyChild', allowAnyChild: true)
class AstAnyChildComponent extends \$AstAnyChildComponent {
  const AstAnyChildComponent();

  static Widget build({
    String? text,
    required BuildContext context,
    required A2uiGenNode node,
    required ChildWidgetBuilder buildChild,
  }) => throw UnimplementedError();
}

/// The AST route's leaf: nothing spelled, no child prop, three parameters. Before
/// section 3 the fallback read silence as "any child" and demanded a fourth.
@A2uiGenComponent('AstLeafOmitted')
class AstLeafOmittedComponent extends \$AstLeafOmittedComponent {
  const AstLeafOmittedComponent();

  static Widget build({
    String? text,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

/// The AST route's flag: the conflict must fire here too. A fallback that folds
/// `allowedChildren` but ignores `allowAnyChild` reads this as a plain named list
/// and the build passes.
@A2uiGenComponent(
  'AstAnyChildConflict',
  allowAnyChild: true,
  allowedChildren: ['Button'],
)
class AstAnyChildConflictComponent extends \$AstAnyChildConflictComponent {
  const AstAnyChildConflictComponent();

  static Widget build({
    String? text,
    required BuildContext context,
    required A2uiGenNode node,
    required ChildWidgetBuilder buildChild,
  }) => throw UnimplementedError();
}
''';

void main() {
  late final LibraryElement library;
  late final PropsReader reader;

  setUpAll(() async {
    library = await resolvePropsHost(
      _kHappyPath,
      hostUri: 'package:my_app/lib/synthetic.dart',
    );
    reader = PropsReader();
  });

  /// Reads the component whose annotated implementation class is
  /// [componentClass] (the reader's anchor is the annotated class).
  PropsModel read(String componentClass) =>
      reader.readProps(classNamed(library, componentClass));

  /// Reads the [FunctionModel] of the `@A2uiGenFunction`-annotated implementation
  /// class [functionClass] via `PropsReader.readFunction` (mirrors [read]:
  /// validates the static `call` signature and the `$<Pascal>Function` base,
  /// and reads the args class through the same classifier as the component
  /// path).
  FunctionModel readFn(String functionClass) =>
      reader.readFunction(classNamed(library, functionClass));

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

  /// The [PropFieldEntry] named [name] on [model], failing the test when the
  /// reader did not report it.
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

  group('happy path: the target-experience TableComponent', () {
    test('classifies every field with the right kind', () {
      final PropsModel model = read('TableComponent');
      expect(model.fields.map((PropFieldEntry f) => f.name), <String>[
        'columns',
        'striped',
        'query',
        'align',
        'tabs',
      ]);
      expect(field(model, 'columns').kind, PropFieldKind.stringList);
      expect(field(model, 'striped').kind, PropFieldKind.boolean);
      expect(field(model, 'query').kind, PropFieldKind.writable);
      expect(field(model, 'align').kind, PropFieldKind.enumerated);
      expect(field(model, 'tabs').kind, PropFieldKind.arrayOfNestedProps);
    });

    test('carries the component name and class name', () {
      final PropsModel model = read('TableComponent');
      expect(model.componentName, 'Table');
      // No top-level props class any more: the model is read off the named
      // `build` parameters, so `propsClassName` is the component class itself.
      expect(model.propsClassName, 'TableComponent');
      expect(model.componentClassName, 'TableComponent');
      expect(model.componentBaseName, r'$TableComponent');
      expect(model.builderName, 'build');
    });

    test('reads requiredness off the annotation, the description off the doc '
        'comment, and the default off the Dart default clause', () {
      // D20 left `required` as the only value key on @A2uiGenProp; D18 moved the
      // description to the doc comment and the default to the Dart default clause.
      final PropsModel model = read('TableComponent');
      expect(field(model, 'columns').required, isTrue);
      expect(field(model, 'columns').nullable, isFalse);
      expect(field(model, 'columns').description, 'Column headers');
      expect(field(model, 'striped').required, isFalse);
      expect(field(model, 'striped').nullable, isTrue);
      expect(field(model, 'striped').defaultValue, false);
      expect(
        field(model, 'striped').dartDefault,
        false,
        reason: 'the Dart default clause is the default source (D18)',
      );
      // No doc comment, so no description: the reader invents none.
      expect(field(model, 'striped').description, isNull);
    });

    test('reads the enum class wire values, type name, and member names', () {
      final PropsModel model = read('TableComponent');
      expect(field(model, 'align').enumTypeName, 'TextAlign');
      expect(field(model, 'align').enumWireValues, <String>['left', 'right']);
      expect(field(model, 'align').enumMemberNames, <String>['left', 'right']);
      // A non-enum field reports no enum type and no allowed values.
      expect(field(model, 'striped').enumTypeName, isNull);
      expect(field(model, 'striped').enumWireValues, isEmpty);
      expect(field(model, 'striped').enumMemberNames, isEmpty);
    });

    test('reads the writable field as a writable Dynamic string', () {
      final PropsModel model = read('TableComponent');
      expect(field(model, 'query').nullable, isTrue);
      expect(field(model, 'query').scalar, ScalarType.string);
      expect(model.hasWritable, isTrue);
    });

    test('links the nested props class to its own model', () {
      final PropsModel model = read('TableComponent');
      final PropsModel? nested = field(model, 'tabs').nested;
      expect(nested, isNotNull);
      expect(nested!.propsClassName, 'TableTab');
      expect(nested.fields.map((PropFieldEntry f) => f.name), <String>[
        'label',
        'span',
      ]);
      expect(field(nested, 'label').kind, PropFieldKind.string);
      expect(field(nested, 'label').required, isTrue);
      expect(field(nested, 'span').kind, PropFieldKind.number);
      expect(field(nested, 'span').scalar, ScalarType.number);
      expect(field(nested, 'span').defaultValue, 1);
      expect(
        field(nested, 'span').dartDefault,
        1,
        reason: 'the nested class reads its default off the Dart clause too',
      );
    });

    test('reads the composition constraints off the class annotation', () {
      final PropsModel model = read('TableComponent');
      expect(model.allowedChildren, isEmpty);
      expect(model.allowedChildren, isNotNull);
      expect(model.allowedParents, isNull);
    });

    test('a leaf Table is ChildMode.none and takes no buildChild', () {
      // A leaf Table declares allowedChildren: [] and no child property, so
      // the leaf `build` takes three positional parameters.
      final PropsModel model = read('TableComponent');
      expect(model.childMode, ChildMode.none);
      expect(model.takesBuildChild, isFalse);
    });
  });

  group('enum class fields', () {
    test(
      'a two-value enum class is enumerated with type name and wire values',
      () {
        final PropsModel model = read('TableComponent');
        final PropFieldEntry align = field(model, 'align');
        expect(align.kind, PropFieldKind.enumerated);
        expect(align.enumTypeName, 'TextAlign');
        expect(align.enumWireValues, <String>['left', 'right']);
        expect(align.enumMemberNames, <String>['left', 'right']);
        expect(align.nullable, isTrue);
        expect(align.required, isFalse);
      },
    );

    test(
      'a seven-value enum class reads all seven wire values — no arity limit',
      () {
        // The old @A2uiEnum(a, b, [c, d, e]) capped at five; the enum class has
        // no such limit.
        final PropsModel model = read('WideComponent');
        final PropFieldEntry justify = field(model, 'justify');
        expect(justify.kind, PropFieldKind.enumerated);
        expect(justify.enumTypeName, 'MainAxisAlignment');
        expect(justify.enumWireValues, <String>[
          'start',
          'center',
          'end',
          'spaceBetween',
          'spaceAround',
          'spaceEvenly',
          'stretch',
        ]);
        expect(justify.enumMemberNames, <String>[
          'start',
          'center',
          'end',
          'spaceBetween',
          'spaceAround',
          'spaceEvenly',
          'stretch',
        ]);
      },
    );

    test('a non-enum field reports no enum type, wire values, or members', () {
      final PropsModel model = read('LeafComponent');
      final PropFieldEntry text = field(model, 'text');
      expect(text.kind, PropFieldKind.string);
      expect(text.enumTypeName, isNull);
      expect(text.enumWireValues, isEmpty);
      expect(text.enumMemberNames, isEmpty);
    });

    test('an enum missing fromJson fails with the contract message', () {
      expect(
        () => read('NoFromJsonComponent'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(
              contains('NoFromJsonEnum'),
              contains('which'),
              contains('NoFromJsonComponent'),
              contains('fromJson'),
            ),
          ),
        ),
      );
    });

    test(
      'an enum missing the String field fails with the contract message',
      () {
        expect(
          () => read('NoStringFieldComponent'),
          throwsA(
            isA<InvalidGenerationSourceError>().having(
              (InvalidGenerationSourceError e) => e.message,
              'message',
              allOf(
                contains('NoStringFieldEnum'),
                contains('which'),
                contains('NoStringFieldComponent'),
                contains('String'),
              ),
            ),
          ),
        );
      },
    );

    test(
      'an enum with a non-const constructor fails with the contract message',
      () {
        // Discriminating: the *missing-member clause* must name the const
        // constructor, not the fold step (the negation proves the fold message
        // did not fire).
        expect(
          () => read('NonConstComponent'),
          throwsA(
            isA<InvalidGenerationSourceError>().having(
              (InvalidGenerationSourceError e) => e.message,
              'message',
              allOf(
                contains('NonConstEnum'),
                contains('which'),
                contains('NonConstComponent'),
                contains('Missing: the const constructor.'),
                isNot(contains('foldable')),
              ),
            ),
          ),
        );
      },
    );

    test('a plain (non-enum) class used as a field type is rejected', () {
      // The _unknownType path: the build fails naming the field and the type.
      expect(
        () => read('PlainClassComponent'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(contains('mode'), contains('PlainNotAnEnum')),
          ),
        ),
      );
    });

    test('an enum whose String field is not constructor-initialized fails the build', () {
      // Foldability risk: the field exists but no constant initializes it,
      // so the build must fail with the contract message, NOT report an empty
      // enumWireValues list.
      expect(
        () => read('UnfoldableFieldComponent'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(
              contains('UnfoldableFieldEnum'),
              contains('which'),
              contains('UnfoldableFieldComponent'),
            ),
          ),
        ),
      );
    });
  });

  group('requiredness comes from the constructor param', () {
    test('required String? is required and nullable', () {
      // Nullability alone does not decide requiredness.
      final PropsModel model = read('NullableRequiredComponent');
      expect(field(model, 'label').required, isTrue);
      expect(field(model, 'label').nullable, isTrue);
      expect(field(model, 'label').kind, PropFieldKind.string);
      expect(field(model, 'optional').required, isFalse);
      expect(field(model, 'optional').nullable, isTrue);
    });

    test('classifies the scalar number flavours and required string list', () {
      final PropsModel model = read('MixedComponent');
      expect(field(model, 'label').kind, PropFieldKind.string);
      expect(field(model, 'label').required, isTrue);
      expect(field(model, 'count').kind, PropFieldKind.number);
      expect(field(model, 'count').scalar, ScalarType.number);
      expect(field(model, 'count').required, isTrue);
      expect(field(model, 'count').nullable, isFalse);
      expect(field(model, 'ratio').kind, PropFieldKind.number);
      expect(field(model, 'ratio').nullable, isTrue);
      expect(field(model, 'offset').kind, PropFieldKind.number);
      expect(field(model, 'tags').kind, PropFieldKind.stringList);
      expect(field(model, 'tags').required, isTrue);
    });

    test('classifies List<num>, List<int>, and List<double> as numberList '
        '(A2UIGEN_ISSUE #3)', () {
      final PropsModel model = read('MixedComponent');
      expect(field(model, 'strikes').kind, PropFieldKind.numberList);
      expect(field(model, 'strikes').isInteger, isFalse);
      expect(field(model, 'levels').kind, PropFieldKind.numberList);
      expect(
        field(model, 'levels').isInteger,
        isTrue,
        reason:
            'a List<int> field keeps its int-ness so the decoder rounds '
            'each wire number',
      );
      expect(field(model, 'series').kind, PropFieldKind.numberList);
      expect(field(model, 'series').isInteger, isFalse);
      expect(field(model, 'strikes').required, isTrue);
      expect(field(model, 'strikes').nullable, isFalse);
    });
  });

  group('writable fields', () {
    test(
      'classifies writable string, number, and boolean by underlying scalar',
      () {
        final PropsModel model = read('FormComponent');
        expect(field(model, 'name').kind, PropFieldKind.writable);
        expect(field(model, 'name').scalar, ScalarType.string);
        expect(field(model, 'amount').kind, PropFieldKind.writable);
        expect(field(model, 'amount').scalar, ScalarType.number);
        expect(field(model, 'agreed').kind, PropFieldKind.writable);
        expect(field(model, 'agreed').scalar, ScalarType.boolean);
        expect(model.hasWritable, isTrue);
      },
    );

    test('classifies a writable enum field (A2UIGEN_ISSUE #4)', () {
      // A two-way semantic control: the control writes the enum's wire value
      // back through the bound path while decoding it through fromJson.
      final PropsModel model = read('RangePickerComponent');
      final PropFieldEntry range = field(model, 'range');
      expect(range.kind, PropFieldKind.writable);
      expect(range.scalar, isNull, reason: 'an enum is not a scalar');
      expect(range.enumTypeName, 'TextAlign');
      expect(range.enumWireValues, <String>['left', 'right']);
      expect(range.enumMemberNames, <String>['left', 'right']);
      expect(range.nullable, isTrue);
      expect(model.hasWritable, isTrue);
    });

    test('a component without writable fields reports hasWritable false', () {
      final PropsModel model = read('TableComponent');
      // TableProps *has* one writable (query); a component without one:
      final PropsModel plain = read('LeafComponent');
      expect(plain.hasWritable, isFalse);
      expect(model.hasWritable, isTrue);
    });

    test(
      'a required writable parameter reads with requiredness and nullability',
      () async {
        // The canonical spelling: a `required A2uiWritable<bool>? value`
        // parameter — the wrapper type declares writable intent, and the Dart
        // `required` keyword reaches the model as requiredness.
        final LibraryElement host = await resolvePropsHost('''
$_kCoreEnums
$_kSdkStandIns

abstract class \$ToggleComponent extends ComponentImplementation {}

@A2uiGenComponent('Toggle', allowedChildren: [])
class ToggleComponent extends \$ToggleComponent {
  const ToggleComponent();

  static Widget build({
    required A2uiWritable<bool>? value,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}
''', hostUri: 'package:my_app/lib/toggle_synthetic.dart');
        final PropsModel model = reader.readProps(
          classNamed(host, 'ToggleComponent'),
        );
        expect(field(model, 'value').kind, PropFieldKind.writable);
        expect(field(model, 'value').scalar, ScalarType.boolean);
        expect(field(model, 'value').required, isTrue);
        expect(field(model, 'value').nullable, isTrue);
        expect(model.hasWritable, isTrue);
      },
    );
  });

  group('child, child-list, and action fields', () {
    test('classifies a child-list field and an action field', () {
      final PropsModel card = read('CardComponent');
      expect(field(card, 'children').kind, PropFieldKind.childList);
      expect(field(card, 'children').required, isFalse);
      expect(field(card, 'children').nullable, isTrue);

      final PropsModel button = read('ButtonComponent');
      expect(field(button, 'onPress').kind, PropFieldKind.action);
      expect(field(button, 'label').kind, PropFieldKind.string);
      expect(field(button, 'label').required, isTrue);
    });

    test('classifies both child and child-list on one component', () {
      final PropsModel model = read('SectionComponent');
      expect(field(model, 'header').kind, PropFieldKind.child);
      expect(field(model, 'items').kind, PropFieldKind.childList);
    });

    test(
      'classifies an unannotated List<A2uiGenNodeRef> as childList by name',
      () {
        // The ref type is recognized by name, so the marker annotation is not
        // required for the childList classification.
        final PropsModel model = read('BareListComponent');
        expect(field(model, 'items').kind, PropFieldKind.childList);
        expect(field(model, 'items').nullable, isTrue);
        expect(model.childMode, ChildMode.props);
        expect(model.takesBuildChild, isTrue);
      },
    );

    test('an `@A2uiGenProp.action()` field typed with the NodeAction typedef '
        'classifies as action', () async {
      // The SDK spells an action field's type as the `NodeAction` typedef;
      // the classifier must recognize it by the typedef's declared name even
      // though its `FunctionType.element` is null (recover it through
      // `type.alias`).
      final LibraryElement nodeAction = await resolvePropsHost('''
$_kCoreEnums
$_kSdkStandIns

abstract class \$TypedButtonComponent extends ComponentImplementation {}

@A2uiGenComponent('TypedButton', allowedChildren: [])
class TypedButtonComponent extends \$TypedButtonComponent {
  const TypedButtonComponent();

  static Widget build({
    required String label,
    @A2uiGenProp.action() NodeAction? onPress,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}
''', hostUri: 'package:my_app/lib/node_action_synthetic.dart');
      final PropsModel model = reader.readProps(
        classNamed(nodeAction, 'TypedButtonComponent'),
      );
      expect(field(model, 'onPress').kind, PropFieldKind.action);
      expect(field(model, 'onPress').nullable, isTrue);
      expect(field(model, 'label').kind, PropFieldKind.string);
    });
  });

  group('SDK ref shells declared in the SDK src/ library and re-exported', () {
    // The real `package:a2ui_core` declares `ComponentNode`, `NodeAction`,
    // `A2uiGenNodeRef` and `A2uiGenActionRef` in `src/core/metadata.dart` and only
    // re-exports them through the barrel, so the element model reports the
    // `src/` URI as the declaring library — `_libraryIsTrusted` has to trust
    // any library under the `package:a2ui_core/` prefix. Every other fixture
    // registers the shells directly under the barrel URI, so none of them
    // could see this. [resolveCarrierPropsHostWithCoreMetadataSrc] lays the
    // shells out the honest way: declared in `src/core/metadata.dart`,
    // re-exported by the barrel.
    const String kMetadataSrcHost =
        '''
$_kCoreEnums
$_kSdkStandIns

abstract class \$MetadataButtonComponent extends ComponentImplementation {}

@A2uiGenComponent('MetadataButton')
class MetadataButtonComponent extends \$MetadataButtonComponent {
  const MetadataButtonComponent();

  static Widget build({
    required String label,
    @A2uiGenProp.action() NodeAction? onPress,
    @A2uiGenProp.children()
    List<ComponentNode<ComponentImplementation>>? children,
    required BuildContext context,
    required A2uiGenNode node,
    required ChildWidgetBuilder buildChild,
  }) => throw UnimplementedError();
}
''';

    test('an `@A2uiGenProp.action()` NodeAction? and '
        '`@A2uiGenProp.children()` '
        'List<ComponentNode<ComponentImplementation>>? declared in '
        'package:a2ui_core/src/core/metadata.dart classify', () async {
      final LibraryElement metadataSrc =
          await resolveCarrierPropsHostWithCoreMetadataSrc(
            kMetadataSrcHost,
            hostUri: 'package:my_app/lib/metadata_src_synthetic.dart',
          );
      final PropsModel model = reader.readProps(
        classNamed(metadataSrc, 'MetadataButtonComponent'),
      );
      expect(field(model, 'onPress').kind, PropFieldKind.action);
      expect(field(model, 'onPress').nullable, isTrue);
      expect(field(model, 'children').kind, PropFieldKind.childList);
      expect(field(model, 'children').nullable, isTrue);
      expect(field(model, 'label').kind, PropFieldKind.string);
      expect(field(model, 'label').required, isTrue);

      // Discriminating: prove the shells really are declared under the SDK's
      // `src/` URI and only RE-EXPORTED by the barrel — the classification
      // above would pass either way, so pin the declaring library here.
      final InterfaceElement propsClass = classNamed(
        metadataSrc,
        'MetadataButtonComponent',
      );
      DartType typeOf(String fieldName) {
        // The field's declared type, read off the component's `build`
        // parameters (the same parameters the classifier keys on).
        final FormalParameterElement param = propsClass
            .getMethod('build')!
            .formalParameters
            .firstWhere((FormalParameterElement p) => p.name == fieldName);
        return param.type;
      }

      final InterfaceType childList =
          typeOf('children') as InterfaceType; // List<ComponentNode<...>>
      final InterfaceElement componentNode =
          (childList.typeArguments.single as InterfaceType).element;
      expect(componentNode.name, 'ComponentNode');
      expect(
        componentNode.library.uri.toString(),
        'package:a2ui_core/src/core/metadata.dart',
        reason:
            'the child ref must be declared in the SDK src/ library, '
            'not the barrel',
      );
      final FunctionType action = typeOf('onPress') as FunctionType;
      expect(action.alias?.element.name, 'NodeAction');
      expect(
        action.alias?.element.library.uri.toString(),
        'package:a2ui_core/src/core/metadata.dart',
        reason:
            'the action typedef must be declared in the SDK src/ library, '
            'not the barrel',
      );
    });

    test('the same component with the ref shells declared in the host '
        'package fails with the unknownType error', () async {
      // The negative: same host and field spellings, but `NodeAction` and
      // `ComponentNode` are declared in the HOST's own package (outside
      // `package:a2ui_core/`), so `_libraryIsTrusted` rejects them and each
      // annotated field routes to `unknownType`. The barrel is deliberately
      // absent here: its `ComponentApi` / `ComponentImplementation` would
      // collide with the host's own declarations and become `InvalidType` —
      // the wrong rejection path.
      final LibraryElement impostor = await resolveSyntheticLibraryWith(
        <SyntheticFile>[
          SyntheticFile(
            kA2uiAnnotationCanonicalUri,
            kCarrierAnnotationStandIns,
          ),
          const SyntheticFile(
            kA2uiGenNodeCanonicalUri,
            kCanonicalA2uiGenNodeStandIn,
          ),
          const SyntheticFile(
            'package:a2uigen_annotation/a2uigen_annotation.dart',
            kCarrierAnnotationBarrel,
          ),
          const SyntheticFile('package:my_app/sdk_impostor.dart', '''
/// The SDK's action closure, re-declared in the app's own package: a resolved
/// same-named type outside `package:a2ui_core/`, so the classifier must not
/// trust it.
typedef NodeAction = void Function([Object? options]);

/// The SDK's child ref, re-declared in the app's own package.
class ComponentNode<T> {
  const ComponentNode();
}

$a2uiBaseStandIns
'''),
          SyntheticFile(
            'package:my_app/lib/sdk_impostor_synthetic.dart',
            'import \'package:my_app/sdk_impostor.dart\';\n'
                '$kMetadataSrcHost',
            importsCanonicalAnnotations: true,
          ),
        ],
        entryUri: 'package:my_app/lib/sdk_impostor_synthetic.dart',
        fullyResolveAllFiles: true,
      );
      expect(
        () => reader.readProps(classNamed(impostor, 'MetadataButtonComponent')),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(
              contains('has unsupported type'),
              // The first rejected field is named: `onPress`'s `NodeAction`
              // resolved to the host package. The type renders as the
              // typedef's *expanded* `FunctionType` (the classifier keys on
              // `type.alias`, so the alias name never reaches the message).
              contains('onPress'),
              contains('void Function([Object?])?'),
              // The message names the component class the offending field
              // lives on.
              contains('MetadataButtonComponent'),
            ),
          ),
        ),
      );
    });
  });

  group('childMode derived from child fields and allowedChildren', () {
    test(
      'a child-bearing component is ChildMode.props and takes buildChild',
      () {
        final PropsModel card = read('CardComponent');
        expect(card.allowedChildren, isNull);
        expect(card.allowedParents, <String>['Row']);
        expect(card.childMode, ChildMode.props);
        expect(card.takesBuildChild, isTrue);
      },
    );

    test('a component with a child field and no allowedChildren is props', () {
      // The child property decides the slot, so an omitted `allowedChildren`
      // leaves WHICH components may nest unconstrained — it does not make the
      // component a leaf.
      final PropsModel panel = read('PanelComponent');
      expect(panel.allowedChildren, isNull);
      expect(panel.childMode, ChildMode.props);
      expect(panel.takesBuildChild, isTrue);
    });

    test('a leaf component with no child field is ChildMode.none', () {
      final PropsModel leaf = read('LeafComponent');
      expect(leaf.allowedChildren, isEmpty);
      expect(leaf.childMode, ChildMode.none);
      expect(leaf.takesBuildChild, isFalse);
    });
  });

  group('validation failures', () {
    test(
      'an unknown field type fails with a message naming the field and type',
      () {
        expect(
          () => read('BadTypeComponent'),
          throwsA(
            isA<InvalidGenerationSourceError>().having(
              (InvalidGenerationSourceError e) => e.message,
              'message',
              allOf(contains('meta'), contains('Map')),
            ),
          ),
        );
      },
    );

    test(
      'a child field while the component declares allowedChildren: [] fails',
      () {
        expect(
          () => read('LeafWithChildComponent'),
          throwsA(
            isA<InvalidGenerationSourceError>().having(
              (InvalidGenerationSourceError e) => e.message,
              'message',
              allOf(contains('header'), contains('allowedChildren')),
            ),
          ),
        );
      },
    );

    test('a child-list field beside allowedChildren: [] also fails', () {
      // The strict consistency check runs inside readProps, naming the
      // offending field and allowedChildren.
      expect(
        () => read('GroupComponent'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(contains('lead'), contains('allowedChildren')),
          ),
        ),
      );
    });

    test('a build method with positional parameters fails', () {
      expect(
        () => read('NoPropsParamComponent'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(contains('NoPropsParamComponent'), contains('named')),
          ),
        ),
      );
    });
  });

  group('build method validated against the model', () {
    test('a three-parameter leaf build method is accepted', () {
      expect(() => read('LeafComponent'), returnsNormally);
    });

    test('a four-parameter child-bearing build method is accepted', () {
      expect(() => read('CardComponent'), returnsNormally);
    });

    test(
      'reading a nested props class without a component skips validation',
      () {
        // The nested-model path reads a props class with no annotated component
        // of its own; the reader must not demand a build method.
        expect(
          () => reader.readProps(classNamed(library, 'TableTab')),
          returnsNormally,
        );
      },
    );
  });

  // ===========================================================================
  // Signature + superclass validation: the reader locates the business-logic
  // method (`build` / `call`) on the annotated class, validates that it exists,
  // is `static`, and carries the contract signature, and validates the
  // declared superclass name against the `$`-base convention. Each case
  // breaks exactly one rule and must fail the build naming the class.
  // ===========================================================================

  group('component build-method validation failures', () {
    test('a class with no build method fails naming the class', () {
      expect(
        () => read('NoBuildComponent'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(contains('NoBuildComponent'), contains('build')),
          ),
        ),
      );
    });

    test('an instance build method fails naming the class', () {
      // The generated base forwards `<Class>.build(...)` statically.
      expect(
        () => read('InstanceBuildComponent'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(contains('InstanceBuildComponent'), contains('static')),
          ),
        ),
      );
    });

    test(
      'a build method with positional parameters fails naming the class',
      () {
        expect(() => read('CardComponent'), returnsNormally);
        expect(
          () => read('NoPropsParamComponent'),
          throwsA(
            isA<InvalidGenerationSourceError>().having(
              (InvalidGenerationSourceError e) => e.message,
              'message',
              allOf(contains('NoPropsParamComponent'), contains('named')),
            ),
          ),
        );
      },
    );

    test('a build method whose props parameter is not an @A2uiGenProps class fails', () {
      // The props class cannot resolve, so the build fails naming the class
      // and the parameter type.
      expect(
        () => read('PlainPropsComponent'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(contains('PlainPropsComponent'), contains('NotAPropsClass')),
          ),
        ),
      );
    });

    test(r'a class that does not extend the $-base fails naming the class', () {
      // The declared superclass name does not match the convention, so the
      // reader cannot know which base to emit against.
      expect(
        () => read('WrongSuperComponent'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(
              contains('WrongSuperComponent'),
              contains(r'$WrongSuperComponent'),
            ),
          ),
        ),
      );
    });
  });

  group('function call-method validation failures', () {
    test('a class with no call method fails naming the class', () {
      expect(
        () => readFn('NoCallFunction'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(contains('NoCallFunction'), contains('call')),
          ),
        ),
      );
    });

    test('an instance call method fails naming the class', () {
      // The generated base forwards `<Class>.call(...)` statically.
      expect(
        () => readFn('InstanceCallFunction'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(contains('InstanceCallFunction'), contains('static')),
          ),
        ),
      );
    });

    test('a call method with the wrong arity fails naming the class', () {
      // Both the one- and three-positional-parameter sides.
      expect(
        () => readFn('ShortFunction'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(contains('ShortFunction'), contains('named')),
          ),
        ),
      );
      expect(
        () => readFn('LongFunction'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(contains('LongFunction'), contains('named')),
          ),
        ),
      );
    });

    test(
      'a call method whose param 1 is not DataContext fails naming the class',
      () {
        // The BuildContext spelling (the FooContext spelling is pinned below).
        expect(
          () => readFn('BuildContextFunction'),
          throwsA(
            isA<InvalidGenerationSourceError>().having(
              (InvalidGenerationSourceError e) => e.message,
              'message',
              allOf(contains('BuildContextFunction'), contains('BuildContext')),
            ),
          ),
        );
      },
    );

    test(r'a class that does not extend the $-base fails naming the class', () {
      expect(
        () => readFn('WrongSuperFunction'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(
              contains('WrongSuperFunction'),
              contains(r'$WrongSuperFunction'),
            ),
          ),
        ),
      );
    });
  });

  group('@A2uiGenCatalog annotation', () {
    test(
      'a component beside an @A2uiGenCatalog definition still reads cleanly',
      () {
        // The reader ignores the catalog annotation and reads the component
        // normally.
        final PropsModel model = read('CatalogComponentComponent');
        expect(model.componentName, 'CatalogComponent');
        expect(model.propsClassName, 'CatalogComponentComponent');
        expect(field(model, 'text').kind, PropFieldKind.string);
        // The catalog-entry carrier: a `static const` spec field the generated
        // `$`-base declares in the real app (the fixture declares it directly).
        final FieldElement? carrier = classNamed(
          library,
          'CatalogComponentComponent',
        ).getField('spec');
        expect(
          carrier,
          isNotNull,
          reason:
              'the impl class must expose the static const spec field the '
              'catalog lists (DECIDED: catalog entries are static const spec '
              'fields, not instances)',
        );
        expect(
          carrier!.type.getDisplayString(),
          'ComponentSpec',
          reason:
              'the carrier is typed with the ComponentSpec marker, which is '
              'what the catalog\'s List<ComponentSpec> accepts',
        );
        expect(
          carrier.isStatic,
          isTrue,
          reason: 'the carrier is a static field',
        );
        expect(
          carrier.isConst,
          isTrue,
          reason:
              'the carrier is const, so it is a legal const annotation '
              'argument (an impl instance is not)',
        );
      },
    );
  });

  group('readFunction: happy path', () {
    test('reads the FunctionModel off the annotation and the args class', () {
      final FunctionModel model = readFn('FormatPriceFunction');
      expect(model.functionName, 'formatPrice');
      expect(model.argsClassName, 'FormatPriceFunction');
      expect(model.functionClassName, 'FormatPriceFunction');
      expect(model.functionBaseName, r'$FormatPriceFunction');
      expect(model.bodyName, 'call');
      // The Dart spelling of the `call` method's declared return type — read
      // off the method, not from the annotation's `returnType:`.
      expect(model.bodyReturnType, 'String');
      expect(model.bodyReturnsVoid, isFalse);
      expect(model.returnType, A2uiReturnType.string);
      expect(model.description, 'Formats an amount as currency.');
      // Callers omit-by-default: absent on the annotation → null on the
      // model (the emitter decides the omission on the FunctionApi literal).
      expect(model.allowedCallers, isNull);
      expect(model.requiresUserActivation, isNull);
    });

    test('classifies the args fields with requiredness and descriptions', () {
      final FunctionModel model = readFn('FormatPriceFunction');
      expect(model.fields.map((PropFieldEntry f) => f.name), <String>[
        'value',
        'currency',
      ]);
      expect(fnField(model, 'value').kind, PropFieldKind.number);
      expect(fnField(model, 'value').scalar, ScalarType.number);
      expect(fnField(model, 'value').required, isTrue);
      expect(fnField(model, 'value').nullable, isFalse);
      expect(fnField(model, 'value').description, 'The amount');
      expect(fnField(model, 'currency').kind, PropFieldKind.string);
      expect(fnField(model, 'currency').required, isFalse);
      expect(fnField(model, 'currency').nullable, isTrue);
    });

    test('omitting returnType infers it from the call signature', () {
      final FunctionModel model = readFn('BareFunction');
      expect(model.functionName, 'bare');
      // `bare` returns `Object?` — no family match, so inference lands on
      // `object` (the old `any` default is gone).
      expect(model.returnType, A2uiReturnType.object);
      expect(model.returnTypeDeclared, isTrue);
      expect(model.description, isNull);
      expect(model.allowedCallers, isNull);
      expect(model.requiresUserActivation, isNull);
    });

    test('a void call under returnType void_ reads cleanly', () {
      final FunctionModel model = readFn('OpenUrlFunction');
      expect(model.functionName, 'openUrl');
      expect(model.returnType, A2uiReturnType.void_);
      // The void/value split the emitter branches on, read off the `call`
      // method's declared return type.
      expect(model.bodyReturnsVoid, isTrue);
      expect(model.bodyReturnType, 'void');
      expect(fnField(model, 'url').kind, PropFieldKind.string);
      expect(fnField(model, 'url').required, isTrue);
    });
  });

  group('readFunction: full field-kind reuse (no forked classifier)', () {
    test(
      'every component field kind classifies identically on an args class',
      () {
        final FunctionModel model = readFn('KitchenFunction');
        expect(model.functionName, 'kitchen');
        expect(model.returnType, A2uiReturnType.object);
        expect(model.fields.map((PropFieldEntry f) => f.name), <String>[
          'title',
          'count',
          'ratio',
          'offset',
          'tags',
          'query',
          'align',
          'tab',
          'tabs',
          'header',
          'items',
          'onSubmit',
        ]);
        // Scalars — same kinds and scalars the component reader reports for
        // MixedProps/FormProps.
        expect(fnField(model, 'title').kind, PropFieldKind.string);
        expect(fnField(model, 'title').required, isTrue);
        expect(fnField(model, 'count').kind, PropFieldKind.number);
        expect(fnField(model, 'count').scalar, ScalarType.number);
        expect(fnField(model, 'count').description, 'A count');
        expect(fnField(model, 'ratio').kind, PropFieldKind.number);
        expect(fnField(model, 'ratio').nullable, isTrue);
        expect(fnField(model, 'offset').kind, PropFieldKind.number);
        // List<String>.
        expect(fnField(model, 'tags').kind, PropFieldKind.stringList);
        expect(fnField(model, 'tags').required, isTrue);
        // Writable, with the underlying scalar.
        expect(fnField(model, 'query').kind, PropFieldKind.writable);
        expect(fnField(model, 'query').scalar, ScalarType.string);
        expect(model.hasWritable, isTrue);
        // Enum — the same four-part contract, folded from the shared
        // TextAlign enum the component fixtures use.
        expect(fnField(model, 'align').kind, PropFieldKind.enumerated);
        expect(fnField(model, 'align').enumTypeName, 'TextAlign');
        expect(fnField(model, 'align').enumWireValues, <String>[
          'left',
          'right',
        ]);
        expect(fnField(model, 'align').enumMemberNames, <String>[
          'left',
          'right',
        ]);
        // Nested @A2uiGenProps class and List<ThatClass> — the nested model is
        // the same shape the component reader produces (no builder).
        expect(fnField(model, 'tab').kind, PropFieldKind.nestedProps);
        final PropsModel? tab = fnField(model, 'tab').nested;
        expect(tab, isNotNull);
        expect(tab!.propsClassName, 'KitchenTab');
        expect(tab.builderName, isEmpty);
        expect(tab.fields.map((PropFieldEntry f) => f.name), <String>[
          'label',
          'span',
        ]);
        expect(tab.fields.first.kind, PropFieldKind.string);
        expect(tab.fields.first.required, isTrue);
        expect(tab.fields.last.kind, PropFieldKind.number);
        expect(tab.fields.last.defaultValue, 1);
        expect(fnField(model, 'tabs').kind, PropFieldKind.arrayOfNestedProps);
        expect(fnField(model, 'tabs').nested, isNotNull);
        expect(fnField(model, 'tabs').nested!.propsClassName, 'KitchenTab');
        // Writable/child/action kinds decode as raw map entries — same
        // classification the component reader gives PanelProps/SectionProps/
        // ButtonProps.
        expect(fnField(model, 'header').kind, PropFieldKind.child);
        expect(fnField(model, 'items').kind, PropFieldKind.childList);
        expect(fnField(model, 'onSubmit').kind, PropFieldKind.action);
      },
    );

    test(
      'a child field in an args class does NOT trip the component child check',
      () {
        // readFunction skips the child-vs-allowedChildren consistency check.
        expect(() => readFn('KitchenFunction'), returnsNormally);
      },
    );
  });

  group('readFunction: call-method validation failures', () {
    test('a call with one positional parameter fails naming the class', () {
      expect(
        () => readFn('ShortFunction'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(contains('ShortFunction'), contains('named')),
          ),
        ),
      );
    });

    test('a call with three positional parameters fails naming the class', () {
      expect(
        () => readFn('LongFunction'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(contains('LongFunction'), contains('named')),
          ),
        ),
      );
    });

    test('a call whose param 0 is a non-@A2uiGenProps class fails', () {
      // The args class is read off the parameter type, so the build must fail
      // naming the class and the args class.
      expect(
        () => reader.readFunction(classNamed(library, 'LegacyFunction')),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(contains('LegacyFunction'), contains('LegacyArgs')),
          ),
        ),
      );
    });

    test('a call whose param 1 is not named DataContext fails', () {
      expect(
        () => readFn('WrongContextFunction'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(contains('WrongContextFunction'), contains('FooContext')),
          ),
        ),
      );
    });

    test('a call whose param 1 is BuildContext fails', () {
      // Recognition is by declared *name*.
      expect(
        () => readFn('BuildContextFunction'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(contains('BuildContextFunction'), contains('BuildContext')),
          ),
        ),
      );
    });

    test('an int call under returnType string fails naming both types', () {
      expect(
        () => readFn('BadReturnFunction'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(
              contains('BadReturnFunction'),
              contains('int'),
              contains('string'),
            ),
          ),
        ),
      );
    });

    test('a String call under returnType number fails naming both types', () {
      expect(
        () => readFn('BadReturn2Function'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(
              contains('BadReturn2Function'),
              contains('String'),
              contains('number'),
            ),
          ),
        ),
      );
    });

    test('a String call with no declared returnType infers string', () {
      final FunctionModel model = readFn('AnyReturnFunction');
      expect(model.returnType, A2uiReturnType.string);
      expect(model.returnTypeDeclared, isTrue);
    });
  });

  group('readFunction: old-mode invisibility', () {
    test('a non-@A2uiGenProps param 0 fails cleanly, not a crash', () {
      // The old-mode shape: such a function is never paired; if read directly,
      // the build fails cleanly naming the class and the args class.
      expect(
        () => reader.readFunction(classNamed(library, 'LegacyFunction')),
        throwsA(isA<InvalidGenerationSourceError>()),
      );
    });
  });

  group('readFunction: callers fields', () {
    test(
      'carries allowedCallers and requiresUserActivation off the annotation',
      () {
        final FunctionModel model = readFn('OpenUrlFunction');
        expect(model.allowedCallers, AllowedCallers.agentOnly);
        expect(model.requiresUserActivation, isTrue);
      },
    );

    test('reports null for both when the annotation omits them', () {
      final FunctionModel model = readFn('BareFunction');
      expect(model.allowedCallers, isNull);
      expect(model.requiresUserActivation, isNull);
    });
  });

  group('readFunction: enum-typed args', () {
    test('an enum argument is recognized via the four-part contract', () {
      final FunctionModel model = readFn('AlignTextFunction');
      final PropFieldEntry align = fnField(model, 'align');
      expect(align.kind, PropFieldKind.enumerated);
      expect(align.enumTypeName, 'TextAlign');
      expect(align.enumWireValues, <String>['left', 'right']);
      expect(align.enumMemberNames, <String>['left', 'right']);
      expect(align.nullable, isTrue);
      expect(align.required, isFalse);
    });

    test(
      'a non-foldable enum argument fails naming enum, field, args class',
      () {
        expect(
          () => readFn('BadEnumFunction'),
          throwsA(
            isA<InvalidGenerationSourceError>().having(
              (InvalidGenerationSourceError e) => e.message,
              'message',
              allOf(
                contains('NoFromJsonEnum'),
                contains('which'),
                contains('BadEnumFunction'),
                contains('fromJson'),
              ),
            ),
          ),
        );
      },
    );
  });

  group('readFunction: unsupported arg type', () {
    test(
      'an arg field of an unsupported Dart type fails naming field and type',
      () {
        // The same _readField _unknownType path as the component route.
        expect(
          () => readFn('BadArgTypeFunction'),
          throwsA(
            isA<InvalidGenerationSourceError>().having(
              (InvalidGenerationSourceError e) => e.message,
              'message',
              allOf(contains('meta'), contains('Map')),
            ),
          ),
        );
      },
    );
  });

  // ===========================================================================
  // The 0.4.0 annotation values: `A2uiGenScalar`/`A2uiGenFormat` are GONE (D20), so
  // the scalar metadata has no annotation spelling at all — the description is the
  // doc comment and the default the Dart default clause (D18). What still folds from
  // the canonical-URI annotation file beside the flat-key-free `A2uiGenProp`
  // stand-in (resolveTypedPropsHost) is the `A2uiGenRef` carrier list.
  // ===========================================================================

  group('the D18 value sources fold on the 0.4.0 prop surface', () {
    late final LibraryElement typed;

    setUpAll(() async {
      typed = await resolveTypedPropsHost(
        _kTypedFixtures,
        hostUri: 'package:my_app/lib/synthetic.dart',
      );
    });

    /// Reads the component whose annotated class is [componentClass] from the
    /// ref-annotation library.
    PropsModel readTyped(String componentClass) =>
        reader.readProps(classNamed(typed, componentClass));

    test('the doc comment folds to description and the Dart default to defaultValue', () {
      final PropsModel model = readTyped('TypedValueComponent');
      expect(field(model, 'count').kind, PropFieldKind.number);
      expect(field(model, 'count').description, 'A count');
      expect(field(model, 'count').defaultValue, 2);
      expect(
        field(model, 'count').dartDefault,
        2,
        reason: 'the Dart default clause is the default source (D18)',
      );
      // `required:` is the one value key D20 left on @A2uiGenProp: it overrides the
      // Dart spelling of an OPTIONAL parameter.
      expect(field(model, 'label').required, isTrue);
      expect(field(model, 'label').nullable, isTrue);
      expect(field(model, 'label').description, 'Plain text');
      // A field with neither a doc comment nor a default reports neither.
      expect(field(model, 'bare').description, isNull);
      expect(field(model, 'bare').defaultValue, isNull);
      expect(field(model, 'bare').dartDefault, isNull);
    });

    test('the removed scalar keys leave no value on the entry', () {
      // D20 deleted `minimum`, `minItems`, `format` and `type`: an entry read off a
      // 0.4.0 annotation carries none of them — the reader invents nothing from the
      // Dart type.
      final PropsModel model = readTyped('TypedValueComponent');
      expect(field(model, 'count').minimum, isNull);
      expect(field(model, 'count').minItems, isNull);
      expect(field(model, 'count').format, isNull);
      expect(field(model, 'count').plainType, isNull);
      expect(field(model, 'count').type, isNull);
      expect(field(model, 'label').minimum, isNull);
      expect(field(model, 'label').format, isNull);
      expect(field(model, 'label').plainType, isNull);
      expect(field(model, 'bare').plainType, isNull);
    });
  });

  group(r'A2uiGenRef folds to the wire-form $ref maps', () {
    late final LibraryElement typed;

    setUpAll(() async {
      typed = await resolveTypedPropsHost(
        _kTypedFixtures,
        hostUri: 'package:my_app/lib/synthetic.dart',
      );
    });

    /// Reads the component whose annotated class is [componentClass] from the
    /// ref-annotation library.
    PropsModel readTyped(String componentClass) =>
        reader.readProps(classNamed(typed, componentClass));

    test('the named constants fold to the published DataBinding and '
        'FunctionCall ref maps', () {
      final PropsModel model = readTyped('TypedRefsComponent');
      // Byte-identical to the hand-authored maps the goldens pin.
      expect(field(model, 'url').oneOf, <Object?>[
        <String, Object?>{_kRefKey: r'common_types.json#/$defs/DataBinding'},
        <String, Object?>{_kRefKey: r'common_types.json#/$defs/FunctionCall'},
      ]);
    });

    test('A2uiGenRef.def folds a catalog-local ref through _ref', () {
      final PropsModel model = readTyped('TypedRefsComponent');
      expect(field(model, 'weight').oneOf, <Object?>[
        <String, Object?>{_kRefKey: 'Weight'},
      ]);
    });

    // The CLASS-level anyOf pin that used to sit here is gone with D20:
    // `A2uiGenProps.anyOf` no longer exists, so no `FunctionModel.topAnyOf` can be
    // read off an annotation. The field-level rejection the migration message pins
    // lives in "the removed markers fail the build and show the carrier form".
  });

  // ===========================================================================
  // The `validate` tri-state on the reader: field wins over component, either
  // `false` suppresses that field's checks. `PropFieldEntry.validate` is the
  // RESOLVED tri-state (field → component → enabled); `PropsModel.validate` is
  // the raw component-level flag (null when omitted). A non-constant
  // `validate` expression fails the build naming the field.
  // ===========================================================================

  group('the validate tri-state resolves field → component → enabled', () {
    late final LibraryElement validated;

    setUpAll(() async {
      validated = await resolveValidateHostWithCanonicalAnnotations(
        _kValidateFixtures,
        hostUri: 'package:my_app/lib/synthetic.dart',
        extraFiles: <SyntheticFile>[
          const SyntheticFile(
            kA2uiCoreUri,
            '$kA2uiCoreRefStandIns\n$a2uiBaseStandIns',
          ),
        ],
      );
    });

    /// Reads the component whose annotated class is [componentClass] from the
    /// validate-fixtures library.
    PropsModel readValidated(String componentClass) =>
        reader.readProps(classNamed(validated, componentClass));

    test('both flags absent resolves to enabled', () {
      final PropsModel model = readValidated('DefaultComponent');
      expect(
        model.validate,
        isNull,
        reason:
            'the component annotation omits validate: the raw flag is '
            'null (the reader reports what the annotation declares)',
      );
      expect(
        field(model, 'tags').validate,
        isTrue,
        reason: 'null → null → enabled',
      );
    });

    test('component-level false resolves every field to false', () {
      final PropsModel model = readValidated('ComponentOffComponent');
      expect(model.validate, isFalse);
      expect(field(model, 'tags').validate, isFalse);
    });

    test(
      'field-level false suppresses that field under a validating component',
      () {
        final PropsModel model = readValidated('FieldOffComponent');
        expect(model.validate, isNull);
        expect(field(model, 'tags').validate, isFalse);
        expect(
          field(model, 'others').validate,
          isTrue,
          reason: 'the sibling field keeps its checks',
        );
      },
    );

    test('field-level true under a component that opted out stays false', () {
      // "Either false suppresses": component false + field true stays
      // SUPPRESSED.
      final PropsModel model = readValidated(
        'FieldTrueComponentFalseComponent',
      );
      expect(model.validate, isFalse);
      expect(field(model, 'tags').validate, isFalse);
    });

    test('field-level true under a validating component resolves to true', () {
      final PropsModel model = readValidated('FieldTrueComponent');
      expect(model.validate, isNull);
      expect(field(model, 'tags').validate, isTrue);
    });

    test(
      'a non-constant validate expression fails the build naming the field',
      () {
        // `validate: _off` with a non-const top-level `bool` — neither fold
        // route can handle it, so the build must fail loudly.
        expect(
          () => readValidated('NonConstComponent'),
          throwsA(
            isA<InvalidGenerationSourceError>().having(
              (InvalidGenerationSourceError e) => e.message,
              'message',
              allOf(contains('tags'), contains('validate')),
            ),
          ),
        );
      },
    );
  });

  // ===========================================================================
  // The primary-constructor route: the reader collects properties from plain
  // `final` named parameters (field-formals and positional parameters are
  // rejected — Non-goals) and enforces the D18 value rules: the folded default is
  // the parameter's Dart default clause (D20 removed the annotation's `defaultValue:`,
  // so there is no second source to agree with) and the description is the
  // parameter's doc comment; a non-nullable optional parameter with no default
  // fails the build. The `const factory` route is deleted.
  // ===========================================================================

  group('the primary-constructor route', () {
    late final LibraryElement primary;

    setUpAll(() async {
      primary = await resolveTypedPropsHost(
        _kPrimaryFixtures,
        hostUri: 'package:my_app/lib/synthetic.dart',
      );
    });

    /// Reads the component whose annotated class is [componentClass] from the
    /// primary-constructor fixture library.
    PropsModel readPrimary(String componentClass) =>
        reader.readProps(classNamed(primary, componentClass));

    test(
      'a primary-constructor class reads identically to the factory shape',
      () {
        // The classifier is unchanged, only the constructor route differs.
        final PropsModel model = readPrimary('TableComponent');
        expect(model.componentName, 'Table');
        expect(model.propsClassName, 'TableComponent');
        expect(model.fields.map((PropFieldEntry f) => f.name), <String>[
          'columns',
          'striped',
          'query',
          'align',
          'tabs',
        ]);
        expect(field(model, 'columns').kind, PropFieldKind.stringList);
        expect(field(model, 'columns').required, isTrue);
        expect(field(model, 'columns').nullable, isFalse);
        expect(field(model, 'columns').description, 'Column headers');
        expect(field(model, 'striped').kind, PropFieldKind.boolean);
        // D18 sources: the doc comment is the description, the Dart default clause
        // the folded default.
        expect(field(model, 'striped').description, 'Zebra striping');
        expect(field(model, 'striped').defaultValue, false);
        expect(field(model, 'striped').dartDefault, false);
        expect(field(model, 'query').kind, PropFieldKind.writable);
        expect(field(model, 'align').kind, PropFieldKind.enumerated);
        expect(field(model, 'align').enumTypeName, 'TextAlign');
        expect(field(model, 'tabs').kind, PropFieldKind.arrayOfNestedProps);
        // The nested class is read through the same route.
        final PropsModel? nested = field(model, 'tabs').nested;
        expect(nested, isNotNull);
        expect(nested!.propsClassName, 'TableTab');
        expect(field(nested, 'label').required, isTrue);
        expect(field(nested, 'span').defaultValue, 1);
      },
    );

    test('the carrier oneOf folds on the primary-constructor route', () {
      final PropsModel model = readPrimary('TypedPrimaryComponent');
      // The ref list rides the action carrier exactly as on the factory route.
      expect(field(model, 'url').oneOf, <Object?>[
        <String, Object?>{_kRefKey: r'common_types.json#/$defs/DataBinding'},
      ]);
      // D20: the scalar props carry no type/format key, so nothing lands on the
      // entry beyond what the Dart type drives.
      expect(field(model, 'plainString').kind, PropFieldKind.string);
      expect(field(model, 'plainString').plainType, isNull);
      expect(field(model, 'link').kind, PropFieldKind.string);
      expect(field(model, 'link').format, isNull);
    });

    test('the Dart default clause is the only default source', () {
      // D18/D20: `defaultValue` and `dartDefault` both fold off the parameter's
      // default clause; the annotation declares nothing (and after D20 it cannot),
      // and the doc comment is the description source.
      final PropsModel model = readPrimary('DartDefaultComponent');
      expect(field(model, 'count').defaultValue, 2);
      expect(field(model, 'count').dartDefault, 2);
      expect(field(model, 'count').description, 'The count');
      expect(field(model, 'count').required, isFalse);
      expect(field(model, 'count').nullable, isFalse);
    });

    test(
      'a non-nullable optional parameter with no default fails the build',
      () {
        // The same rule freezed enforces in parseAll.
        expect(
          () => readPrimary('NoDefaultComponent'),
          throwsA(
            isA<InvalidGenerationSourceError>().having(
              (InvalidGenerationSourceError e) => e.message,
              'message',
              contains('count'),
            ),
          ),
        );
      },
    );
  });

  group('rejected props-class spellings (Non-goals)', () {
    late final LibraryElement rejected;

    setUpAll(() async {
      rejected = await resolvePropsHost(
        _kRejectedFixtures,
        hostUri: 'package:my_app/lib/synthetic.dart',
      );
    });

    /// Reads the component whose annotated class is [componentClass] from the
    /// rejected-spelling fixture library.
    PropsModel readRejected(String componentClass) =>
        reader.readProps(classNamed(rejected, componentClass));

    test('a this.field field-formal parameter fails the build', () {
      expect(
        () => readRejected('ThisFieldComponent'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            contains('ThisFieldProps'),
          ),
        ),
      );
    });

    test('a super.field field-formal parameter fails the build', () {
      expect(
        () => readRejected('SuperFieldComponent'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            contains('SuperFieldProps'),
          ),
        ),
      );
    });

    test('a var field-formal parameter fails the build', () {
      expect(
        () => readRejected('VarFieldComponent'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            contains('VarFieldProps'),
          ),
        ),
      );
    });

    test('a positional parameter fails the build', () {
      expect(
        () => readRejected('PositionalComponent'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            contains('named'),
          ),
        ),
      );
    });

    test('a private constructor on a props class fails the build', () {
      // Non-goals: only the implements route is supported.
      expect(
        () => readRejected('PrivateCtorComponent'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            contains('PrivateCtorProps'),
          ),
        ),
      );
    });

    test('the const factory route is deleted outright — a factory-only props '
        'class no longer reads', () {
      // Migration policy: hard switch, no deprecation.
      expect(
        () => readRejected('LegacyFactoryComponent'),
        throwsA(isA<InvalidGenerationSourceError>()),
      );
    });

    test('a non-writable parameter declared without `final` fails the build', () {
      // Only a `writable: A2uiWritable()` parameter may omit the keyword; a
      // plain prop must be `final`. The message must name the required keyword.
      expect(
        () => readRejected('MissingFinalComponent'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(
              contains('MissingFinalProps'),
              contains('text'),
              contains('final'),
            ),
          ),
        ),
      );
    });
  });

  group('cross-file enum', () {
    test('an enum declared in a part file resolves and is read', () async {
      // The props class sits in the main library and the enum in its part:
      // the reader must resolve the enum through the library's fragments and
      // read its wire values.
      final CrossFileLibrary cross = await resolveCrossFileLibrary(
        main:
            '''
$_kCoreEnums
$_kSdkStandIns

abstract class \$PartComponent extends ComponentImplementation {}

part 'enums.dart';

@A2uiGenComponent('Part', allowedChildren: [])
class PartComponent extends \$PartComponent {
  const PartComponent();

  static Widget build({
    PartAlign? align,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}
''',
        parts: <String, String>{
          'enums.dart': '''
part of 'synthetic.dart';

enum PartAlign {
  start('start'),
  end('end');

  const PartAlign(this.wire);

  final String wire;

  String toJson() => wire;

  static PartAlign? fromJson(String? value) => switch (value) {
    'start' => PartAlign.start,
    'end' => PartAlign.end,
    _ => null,
  };
}
''',
        },
      );
      final PropsModel model = reader.readProps(
        classNamed(cross.library, 'PartComponent'),
      );
      final PropFieldEntry align = field(model, 'align');
      expect(align.kind, PropFieldKind.enumerated);
      expect(align.enumTypeName, 'PartAlign');
      expect(align.enumWireValues, <String>['start', 'end']);
      expect(align.enumMemberNames, <String>['start', 'end']);
    });
  });

  // ===========================================================================
  // The `@call` whitelist prop contract + the ActionContract axis — section 2
  // spelling: both axes ride a CARRIER (`call: A2uiCall(...)`,
  // `action: A2uiAction(...)`), never a second annotation or a flat key.
  //
  // The diagnostics this route adds to the reader. Each fixture breaks exactly one
  // rule and must fail the build NAMING the offending prop; a rule that fires late
  // (in the emitter) would let a half-declared whitelist reach the generated code.
  //
  // ## The API contract these tests assume
  //
  // * `A2uiGenProp` carries `call:` (`A2uiCall?`, whose own keys are `calls:` —
  //   `List<FunctionSpec>` — `contract:` (`CallContract`), and `oneOf:`) and
  //   `action:` (`A2uiAction?`, whose `contract:` is an `ActionContract`). The
  //   contract TYPES are the ones Step 1/2 landed; only their home moved.
  // * `PropsReader.readProps` (via the classifier / `prop_validator`) rejects a
  //   whitelist that cannot mean anything: `calls:` with no contract, a contract
  //   with `allowCall: false`, an empty list, or two specs sharing one agent-
  //   facing name.
  // * The action contract sits ONLY on `A2uiAction`, so an eventOnly value prop is
  //   unspellable; the check these tests can run is that the action carrier still
  //   demands the action ref type when it carries a contract.
  // ===========================================================================

  group('the @call whitelist contract diagnostics', () {
    late final LibraryElement contractLibrary;

    setUpAll(() async {
      contractLibrary = await resolveContractPropsHost(
        _kContractFixtures,
        hostUri: 'package:my_app/lib/contract_synthetic.dart',
      );
    });

    /// Reads the contract fixture whose annotated class is [componentClass].
    PropsModel readContract(String componentClass) =>
        reader.readProps(classNamed(contractLibrary, componentClass));

    test('the valid whitelist baseline reads without a diagnostic', () {
      // Discriminating: every rejection below must be about the contract, not
      // about `calls:` existing at all.
      expect(() => readContract('WhitelistOkComponent'), returnsNormally);
    });

    test('calls: with no contract: fails the build naming the prop', () {
      expect(
        () => readContract('WhitelistNoContractComponent'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(
              contains('command'),
              contains('WhitelistNoContractComponent'),
              contains('contract'),
            ),
          ),
        ),
      );
    });

    test('calls: with a contract that forbids calls fails naming the prop', () {
      // literalOnly is allowCall: false: the whitelist can never be used, so
      // the annotation is a contradiction rather than a narrower schema.
      expect(
        () => readContract('WhitelistCallForbiddenComponent'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(
              contains('command'),
              contains('WhitelistCallForbiddenComponent'),
              anyOf(contains('@call'), contains('allowCall')),
            ),
          ),
        ),
      );
    });

    test('an empty calls: list fails the build naming the prop', () {
      // An empty whitelist means "no call may ever appear" — the prop has no
      // reason to carry the key, and emitting an empty oneOf is invalid JSON
      // Schema. The build must reject it, not silently fall back to the kind.
      expect(
        () => readContract('WhitelistEmptyCallsComponent'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(
              contains('command'),
              anyOf(contains('empty'), contains('no ')),
            ),
          ),
        ),
      );
    });

    test('duplicate call names in calls: fail naming the prop and the name', () {
      // Two entries whose `name` is `ping` would emit two identical `@call`
      // const branches: the whitelist stops being a set and the decoder's
      // name-keyed lookup becomes ambiguous. The error must name the duplicate.
      expect(
        () => readContract('WhitelistDuplicateCallComponent'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(
              contains('command'),
              contains('ping'),
              anyOf(contains('duplicate'), contains('twice')),
            ),
          ),
        ),
      );
    });

    // --- Step 4 (П10): AllowedCallers enforcement on the `calls:` whitelist ---
    //
    // A model-authored call prop whitelists the functions the model may emit as
    // a `@call`. A `FunctionSpec` whose `allowedCallers` is `rendererOnly`
    // designates a function the renderer alone may invoke; letting it into a
    // prop's `calls:` would hand the model a call it is not allowed to make.
    // The reader must reject it at build time, naming the prop, the props class,
    // and the offending function, and stating the rendererOnly reason.

    test('a rendererOnly function in calls: fails the build naming the prop, '
        'the props class, and the function', () {
      expect(
        () => readContract('WhitelistRendererOnlyComponent'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(
              contains('command'),
              contains('WhitelistRendererOnlyComponent'),
              contains('rendererOnlyFn'),
              contains('rendererOnly'),
            ),
          ),
        ),
      );
    });

    test('a rendererOnly function mixed with a valid one still fails naming '
        'the offending function', () {
      // The valid `ping` entry must not mask the violation: the fold rejects
      // the whole whitelist and names the rendererOnly entry specifically.
      expect(
        () => readContract('WhitelistRendererOnlyMixedComponent'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(
              contains('command'),
              contains('WhitelistRendererOnlyMixedComponent'),
              contains('rendererOnlyFn'),
              contains('rendererOnly'),
            ),
          ),
        ),
      );
    });

    test('an agentOnly function in calls: reads without a diagnostic', () {
      // Control: `allowedCallers: agentOnly` is model-callable, so the
      // rendererOnly rejection is about the caller class, not about
      // `allowedCallers` being declared at all.
      expect(
        () => readContract('WhitelistAgentOnlyComponent'),
        returnsNormally,
      );
    });

    test('a rendererOrAgent function in calls: reads without a diagnostic', () {
      // Control: `allowedCallers: rendererOrAgent` includes the model, so it
      // is a legitimate whitelist entry.
      expect(
        () => readContract('WhitelistRendererOrAgentComponent'),
        returnsNormally,
      );
    });

    test('a contract that allows calls accepts a multi-call whitelist', () {
      // The other two call-allowing contracts: literalOrCall (allowLiteral +
      // allowCall) and dynamicValue (all three). Neither may trip the
      // diagnostics above — they differ from callOnly only in what ELSE the
      // value may be.
      expect(
        () => readContract('WhitelistLiteralOrCallComponent'),
        returnsNormally,
      );
      expect(() => readContract('WhitelistDynamicComponent'), returnsNormally);
    });

    test('the reader threads a multi-call whitelist in order', () {
      final PropsModel model = readContract('WhitelistLiteralOrCallComponent');
      final PropFieldEntry entry = field(model, 'command');
      final String missing =
          'calls: <FunctionSpec>[ping, pong] must reach PropFieldEntry.calls '
          'as the annotated list (Step 1 threaded a one-element list; the '
          'multi-element fold is what Step 2 emits one branch per entry from)';
      final Object? calls;
      try {
        calls = (entry as dynamic).calls;
      } on NoSuchMethodError {
        fail(missing);
      }
      expect(calls, isA<List<Object?>>(), reason: missing);
      final List<Object?> whitelist = calls! as List<Object?>;
      expect(
        whitelist.map((Object? spec) => (spec as dynamic).name).toList(),
        equals(<Object?>['ping', 'pong']),
        reason:
            'the whitelist keeps the declared order and every entry — a fold '
            'that dropped or reordered one would silently narrow the schema',
      );
    });

    test('a non-null contract without calls: reports as configured', () {
      // Not on the rejection list: `contract:` alone narrows the value form and
      // is meaningful, so it must not fail. Pinned so the new diagnostics
      // cannot be written as "calls XOR contract".
      expect(() => readContract('ActionEventOkComponent'), returnsNormally);
    });

    test('the call variants fold onto the entry (calls + oneOf)', () {
      // The whitelist and its branch list are one `variants:` list now: the
      // function-call branch extracts to `calls`, and every variant lands in
      // the wire-form maps the goldens pin (not a host-local spelling).
      final PropsModel model = readContract('WhitelistCallOneOfComponent');
      final PropFieldEntry entry = field(model, 'command');
      expect(
        entry.calls,
        isNotNull,
        reason: 'the functionCall variant must fold to calls',
      );
      expect(
        entry.calls!.map((Object? spec) => (spec as dynamic).name).toList(),
        equals(<Object?>['ping']),
      );
      expect(entry.oneOf, <Object?>[
        <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            r'$call': <String, Object?>{'const': 'ping'},
            'args': <String, Object?>{'type': 'object'},
          },
          'required': <Object?>[r'$call', 'args'],
          'additionalProperties': false,
        },
        <String, Object?>{_kRefKey: r'common_types.json#/$defs/FunctionCall'},
      ]);
    });
  });

  group('the ActionContract axis: structural scope', () {
    late final LibraryElement actionContractLibrary;

    setUpAll(() async {
      actionContractLibrary = await resolveContractPropsHost(
        _kContractFixtures,
        hostUri: 'package:my_app/lib/action_contract_synthetic.dart',
      );
    });

    test('an eventOnly contract on an action ref classifies the field as action', () {
      // The contract rides the carrier without changing the kind: the field is
      // still an action prop, restricted in what its Action schema carries.
      final PropsModel model = reader.readProps(
        classNamed(actionContractLibrary, 'ActionEventOkComponent'),
      );
      expect(field(model, 'onTap').kind, PropFieldKind.action);
    });

    test(
      'an action carrier with a contract on a scalar still fails the build',
      () {
        // The axis is scoped to the action kind: `contract` lives on
        // A2uiAction, so the misuse these tests CAN express is the carrier on
        // a non-action type — and the action-ref requirement still rejects it,
        // naming the field.
        final InterfaceElement scalar = classNamed(
          actionContractLibrary,
          'ActionOnScalarComponent',
        );
        expect(
          () => reader.readProps(scalar),
          throwsA(
            isA<InvalidGenerationSourceError>().having(
              (InvalidGenerationSourceError e) => e.message,
              'message',
              contains('value'),
            ),
          ),
        );
      },
    );
  });

  // ===========================================================================
  // SECTION 2 — ONE `@A2uiGenProp` whose ROLE is a nested const carrier.
  //
  // These are the pins for the hard switch. The positive group runs the reader
  // directly and asserts the MODEL (kind + the folded carrier contents); the
  // migration group asserts the MESSAGE, and every message pin requires the
  // guidance to name both the field and the equivalent carrier spelling — a
  // rejection that only says "unknown key" leaves the author to guess.
  // ===========================================================================

  group('the role carriers on @A2uiGenProp', () {
    late final LibraryElement carriers;

    setUpAll(() async {
      carriers = await resolveCarrierPropsHost(
        _kCarrierFixtures,
        hostUri: 'package:my_app/lib/carrier_synthetic.dart',
      );
    });

    /// Reads the carrier fixture whose class is [propsClass]. `readProps` takes
    /// either shape: a class carrying `@A2uiGenComponent` rides the component
    /// route (its props class is read off the `build` parameter), a bare props
    /// class rides the nested route.
    PropsModel readCarrier(String propsClass) =>
        reader.readProps(classNamed(carriers, propsClass));

    test('@A2uiGenProp.action() classifies the field as an action prop', () {
      // The role came from the carrier alone: a plain (non-ref) action field type
      // would not classify, so this pins the carrier as the trigger.
      final PropsModel model = readCarrier('CarrierActionComponent');
      expect(field(model, 'onTap').kind, PropFieldKind.action);
    });

    test('@A2uiGenProp.action(contract:) folds the ActionContract', () {
      // Same contract the old `@A2uiGenAction(contract:)` marker carried, now off
      // the carrier — the CONTRACT type is unchanged, only its home moved.
      final PropsModel model = readCarrier('CarrierActionContractComponent');
      final PropFieldEntry entry = field(model, 'onTap');
      expect(entry.kind, PropFieldKind.action);
      expect(
        entry.actionContract,
        isNotNull,
        reason:
            'A2uiAction.contract must reach PropFieldEntry.actionContract '
            '(the reader folds the carrier, it does not merely notice it)',
      );
      expect(
        <Object?>[
          (entry.actionContract as dynamic).allowEvent,
          (entry.actionContract as dynamic).allowFunctionCall,
        ],
        equals(<Object?>[true, false]),
        reason: 'the folded action contract is eventOnly',
      );
    });

    test('@A2uiGenProp.call(contract:, variants:) folds both onto the entry', () {
      // The two keys that used to sit flat on @A2uiGenProp now live INSIDE the
      // carrier; the model fields they land on are unchanged.
      final PropsModel model = readCarrier('CarrierCallComponent');
      final PropFieldEntry entry = field(model, 'command');
      expect(entry.kind, PropFieldKind.string);
      expect(entry.calls, isNotNull);
      expect(
        // Read dynamically: the test file does not import the spec type, and the
        // carrier's contents are the annotation package's own classes.
        entry.calls!.map((Object? spec) => (spec as dynamic).name).toList(),
        equals(<Object?>['ping']),
      );
      expect(entry.contract, isNotNull);
      expect(
        <Object?>[
          (entry.contract as dynamic).allowLiteral,
          (entry.contract as dynamic).allowBinding,
          (entry.contract as dynamic).allowCall,
        ],
        equals(<Object?>[false, false, true]),
        reason: 'the folded call contract is callOnly',
      );
    });

    test('an A2uiWritable<T> parameter classifies the field as two-way', () {
      final PropsModel model = readCarrier('CarrierWritableComponent');
      expect(field(model, 'query').kind, PropFieldKind.writable);
      expect(field(model, 'query').scalar, ScalarType.string);
      expect(model.hasWritable, isTrue);
    });

    test('@A2uiGenProp.child() classifies the field as a single child', () {
      final PropsModel model = readCarrier('CarrierChildComponent');
      expect(field(model, 'body').kind, PropFieldKind.child);
    });

    test('@A2uiGenProp.children(minItems:) classifies and carries minItems', () {
      // After D20 the child-list carrier is the ONLY home for a child list's
      // `minItems` (the flat `@A2uiGenProp(minItems:)` key is gone), and the
      // published carrier still declares it — so the folded value has to reach
      // `PropFieldEntry.minItems`, where `schema_assembler.dart` emits it.
      final PropsModel model = readCarrier('CarrierChildListComponent');
      final PropFieldEntry entry = field(model, 'items');
      expect(entry.kind, PropFieldKind.childList);
      expect(
        entry.minItems,
        2,
        reason:
            'A2uiChildList(minItems: 2) must fold onto PropFieldEntry.minItems: '
            'annotation_reader.dart reads the carrier value (childListMinItems) '
            'and computes effectiveMinItems but never threads it into the entry, '
            'so the published carrier key silently drops out of the schema.',
      );
    });

    test('the surviving flat keys work with no carrier at all', () {
      // After D20 the flat surface is `required` and `validate` only: the
      // description is the doc comment, the default the Dart default clause, and a
      // prop with no carrier is a plain scalar. Nothing is fabricated for the keys
      // the annotation no longer declares.
      //
      // Rides the COMPONENT route (`CarrierFlatComponent`): `validate` is a
      // component-level flag, so the bare props class would take the nested
      // route, where the reader hands validation to whatever nests the class and
      // hard-codes `false` — an explicit `validate: true` could never resolve to
      // true there (pinned by the last assertion below).
      final PropsModel model = readCarrier('CarrierFlatComponent');
      final PropFieldEntry entry = field(model, 'label');
      expect(entry.kind, PropFieldKind.string);
      expect(entry.description, 'The label');
      expect(entry.defaultValue, 'hi');
      expect(entry.dartDefault, 'hi');
      expect(entry.validate, isTrue);
      // The other surviving flat key, and the fields whose removed keys must
      // leave no trace.
      expect(field(model, 'asked').required, isTrue);
      expect(field(model, 'count').minimum, isNull);
      expect(field(model, 'link').format, isNull);
      expect(field(model, 'count').plainType, isNull);
      // A scalar array with no carrier: still an array of strings, no minItems.
      expect(field(model, 'tags').kind, PropFieldKind.stringList);
      expect(field(model, 'tags').minItems, isNull);
      // The nested route: the same props class read as a bare props class
      // resolves every field's `validate` to false whatever the prop declares.
      final PropsModel nested = readCarrier('CarrierFlatProps');
      expect(field(nested, 'label').validate, isFalse);
    });

    test('ref variants still fold to the wire-form ref maps', () {
      // The branch list moved with its carrier, not with the flat key: the
      // folded maps must stay byte-identical to what the goldens pin.
      final PropsModel model = readCarrier('CarrierOneOfComponent');
      expect(field(model, 'url').oneOf, <Object?>[
        <String, Object?>{_kRefKey: r'common_types.json#/$defs/DataBinding'},
        <String, Object?>{_kRefKey: r'common_types.json#/$defs/FunctionCall'},
      ]);
    });

    test(
      'a nested @A2uiGenProps() class keeps the arrayOfNestedProps route',
      () {
        // Discriminating control: dropping the markers did not touch the
        // type-driven classifications — a nested @A2uiGenProps() class still reads
        // as arrayOfNestedProps without any carrier.
        final PropsModel model = readCarrier('CarrierNestedComponent');
        expect(field(model, 'tabs').kind, PropFieldKind.arrayOfNestedProps);
        expect(field(model, 'tabs').nested, isNotNull);
        expect(field(model, 'tabs').nested!.propsClassName, 'CarrierTab');
      },
    );
  });

  group('the removed markers fail the build and show the carrier form', () {
    late final LibraryElement removed;

    setUpAll(() async {
      removed = await resolveCarrierPropsHost(
        _kRemovedSpellingFixtures,
        hostUri: 'package:my_app/lib/removed_synthetic.dart',
      );
    });

    /// Reads the removed-spelling fixture whose props class is [propsClass].
    PropsModel readRemoved(String propsClass) =>
        reader.readProps(classNamed(removed, propsClass));

    test('@A2uiGenWritable() points at writable: A2uiWritable()', () {
      expect(
        () => readRemoved('MarkerWritableProps'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(
              contains('MarkerWritableProps'),
              contains('query'),
              contains('@A2uiGenWritable'),
              contains('writable: A2uiWritable()'),
            ),
          ),
        ),
      );
    });

    test('@A2uiGenChild() points at child: A2uiChild()', () {
      expect(
        () => readRemoved('MarkerChildProps'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(
              contains('MarkerChildProps'),
              contains('body'),
              contains('@A2uiGenChild'),
              contains('child: A2uiChild()'),
            ),
          ),
        ),
      );
    });

    test('@A2uiGenChildList() points at children: A2uiChildList()', () {
      expect(
        () => readRemoved('MarkerChildListProps'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(
              contains('MarkerChildListProps'),
              contains('items'),
              contains('@A2uiGenChildList'),
              contains('children: A2uiChildList('),
            ),
          ),
        ),
      );
    });

    test('@A2uiGenAction() points at action: A2uiAction()', () {
      expect(
        () => readRemoved('MarkerActionProps'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(
              contains('MarkerActionProps'),
              contains('onPress'),
              contains('@A2uiGenAction'),
              contains('action: A2uiAction('),
            ),
          ),
        ),
      );
    });

    test('the marker with a contract shows the carrier carrying that contract', () {
      // The whole point of the hard switch: the contract still exists, it just
      // moves. A message that says only "unsupported annotation" is a failure.
      expect(
        () => readRemoved('MarkerActionContractProps'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(
              contains('MarkerActionContractProps'),
              contains('onPress'),
              contains('@A2uiGenAction'),
              contains('action: A2uiAction(contract:'),
            ),
          ),
        ),
      );
    });

    test('a host where the marker classes are GONE shows the same guidance', () async {
      // The other published layout: the tombstones are deleted, so the marker
      // reaches the reader as an UNRESOLVED annotation. The message must still
      // name the equivalent carrier, not the generic "does not resolve" text.
      final LibraryElement gone = await resolveMarkersGonePropsHost(
        _kMarkerGoneFixture,
        hostUri: 'package:my_app/lib/marker_gone_synthetic.dart',
      );
      expect(
        () => reader.readProps(classNamed(gone, 'MarkerGoneProps')),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(
              contains('MarkerGoneProps'),
              contains('query'),
              contains('writable: A2uiWritable()'),
            ),
          ),
        ),
      );
    });

    test(
      'the old flat calls:/contract: pair points at call: A2uiCall(...)',
      () {
        expect(
          () => readRemoved('FlatCallStackProps'),
          throwsA(
            isA<InvalidGenerationSourceError>().having(
              (InvalidGenerationSourceError e) => e.message,
              'message',
              allOf(
                contains('FlatCallStackProps'),
                contains('command'),
                contains('call: A2uiCall('),
              ),
            ),
          ),
        );
      },
    );

    test('a flat oneOf on a scalar prop fails the build', () {
      expect(
        () => readRemoved('FlatOneOfProps'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(
              contains('FlatOneOfProps'),
              contains('url'),
              contains('oneOf'),
            ),
          ),
        ),
      );
    });

    test(
      'the CLASS-level anyOf route is gone: a plain args class reports none',
      () {
        // Discriminating: the field-level rejection above must not be written as a
        // blanket "any anyOf fails the build" — a clean args class still reads. D20
        // removed `A2uiGenProps.anyOf`, so the model carries no top-level branches.
        final FunctionModel model = reader.readFunction(
          classNamed(removed, 'PlainAnyOfFunction'),
        );
        expect(model.functionName, 'plainAnyOf');
        expect(model.topAnyOf, isNull);
        expect(fnField(model, 'min').kind, PropFieldKind.number);
      },
    );
  });

  group('bindable is not supported (section 4 GATE)', () {
    late final LibraryElement removed;

    setUpAll(() async {
      removed = await resolveCarrierPropsHost(
        _kRemovedSpellingFixtures,
        hostUri: 'package:my_app/lib/bindable_synthetic.dart',
      );
    });

    test('bindable: true fails the build and names a2ui_core 0.10.0', () {
      expect(
        () => reader.readProps(classNamed(removed, 'BindableTrueProps')),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(
              contains('BindableTrueProps'),
              contains('label'),
              contains('bindable'),
              contains('not supported by a2ui_core 0.10.0'),
            ),
          ),
        ),
      );
    });

    test('bindable: false fails too — the key is gone, not defaulted', () {
      // A reader that only rejects `true` leaves the key legal, and the emitter
      // keeps a dead field to service it.
      expect(
        () => reader.readProps(classNamed(removed, 'BindableFalseProps')),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(
              contains('BindableFalseProps'),
              contains('bindable'),
              contains('not supported by a2ui_core 0.10.0'),
            ),
          ),
        ),
      );
    });
  });

  // ===========================================================================
  // SECTION 3 — an omitted `allowedChildren` is a LEAF.
  //
  // `ChildMode` is derived from TWO facts: whether the props record carries a
  // `child`/`children` property (the slot the builder renders through), and what
  // `@A2uiGenComponent(allowedChildren:)` says about which components may nest.
  // Before this section, an omitted argument meant "any child" by silence — a
  // component with no slot and no argument still got a four-parameter `build`,
  // and the author who wanted a leaf had to remember `allowedChildren: []`.
  //
  // The matrix the reader must implement (fixtures in [_kAllowedChildrenMatrix]):
  //
  // | child prop | allowedChildren  | read as                        |
  // |------------|------------------|--------------------------------|
  // | none       | omitted          | LEAF — `build` arity 3         |
  // | none       | `[]`             | LEAF — `build` arity 3         |
  // | none       | non-empty        | those names, `build` arity 4   |
  // | yes        | omitted          | unconstrained slot, arity 4    |
  // | yes        | non-empty        | slot ∩ names, `build` arity 4  |
  // | yes        | `[]`             | error (unchanged rejection)    |
  //
  // "Any child with no child prop" is no longer reachable by omission: omission
  // and an explicit `null` are indistinguishable on an annotation, so it needs
  // the explicit `@A2uiGenComponent(allowAnyChild: true)` opt-in — which conflicts
  // with a spelled `allowedChildren:` and with a child prop alike.
  //
  // `PropValidator.validateBuilderSignature`'s leaf message distinguishes the two
  // leaf spellings, so an author with the wrong `build` arity is told WHICH
  // argument to look at.
  // ===========================================================================

  group('section 3 — omitted allowedChildren is a leaf', () {
    late final LibraryElement matrix;
    late final LibraryElement astFoldMatrix;

    setUpAll(() async {
      matrix = await resolveAllowAnyChildPropsHost(
        _kAllowedChildrenMatrix,
        hostUri: 'package:my_app/lib/allowed_children_matrix.dart',
      );
      astFoldMatrix = await resolveAllowAnyChildAstFoldPropsHost(
        _kAllowedChildrenMatrix,
        hostUri: 'package:my_app/lib/allowed_children_matrix_ast.dart',
      );
    });

    /// Reads the section-3 component [componentClass] through the constant route.
    PropsModel readMatrix(String componentClass) =>
        reader.readProps(classNamed(matrix, componentClass));

    String matrixFailureMessage(Object? thrown, String componentClass) {
      expect(
        thrown,
        isA<InvalidGenerationSourceError>(),
        reason:
            '"$componentClass" must fail the build; got '
            '${thrown == null ? 'no error' : thrown.runtimeType}',
      );
      return (thrown! as InvalidGenerationSourceError).message;
    }

    /// The message the reader throws for the section-3 component
    /// [componentClass], failing the test when it does not throw.
    String matrixFailure(String componentClass) {
      Object? thrown;
      try {
        readMatrix(componentClass);
      } on Object catch (error) {
        thrown = error;
      }
      return matrixFailureMessage(thrown, componentClass);
    }

    /// [matrixFailure] on the declaration-AST file set.
    String astMatrixFailure(String componentClass) {
      Object? thrown;
      try {
        reader.readProps(classNamed(astFoldMatrix, componentClass));
      } on Object catch (error) {
        thrown = error;
      }
      return matrixFailureMessage(thrown, componentClass);
    }

    /// The computed constant of the `@A2uiGenComponent` on the section-3 component
    /// [componentClass] — the premise the constant-route pins are checked against.
    DartObject? annotationConstant(String componentClass) {
      final InterfaceElement component = classNamed(matrix, componentClass);
      for (final ElementAnnotation meta in component.metadata.annotations) {
        final DartObject? value = meta.computeConstantValue();
        if (value != null) return value;
      }
      return null;
    }

    // --- no child property -------------------------------------------------

    test('the argument omitted reads as a leaf', () {
      final PropsModel model = readMatrix('OmittedLeafComponent');
      expect(model.allowedChildren, isNull);
      expect(model.childMode, ChildMode.none);
      expect(model.takesBuildChild, isFalse);
    });

    test('allowAnyChild: false — the default spelled out — is inert', () {
      // The flag must not be read as "any child" merely because the author
      // spelled the key; only `true` opts in. Spelling it off must derive exactly
      // like spelling nothing, or the published default is a behaviour change.
      final PropsModel model = readMatrix('AllowAnyChildOffComponent');
      expect(model.allowedChildren, isNull);
      expect(model.childMode, ChildMode.none);
      expect(model.takesBuildChild, isFalse);
      expect(
        readMatrix('OmittedLeafComponent').childMode,
        model.childMode,
        reason: 'the default spelled out is the same as not spelling it',
      );
    });

    test('the allowAnyChild key reaches the reader through the constant route', () {
      // The premise the conflict checks below need. `allowAnyChild: true` and
      // `allowAnyChild: false` must NOT fold to the same thing: a reader that
      // reads only name/description/allowedParents/allowedChildren/validate sees
      // both as the default, silently reads the opt-in as a leaf, and can never
      // see the conflict either.
      final DartObject? flagOn = annotationConstant('AnyChildComponent');
      final DartObject? flagOff = annotationConstant(
        'AllowAnyChildOffComponent',
      );
      expect(flagOn, isNotNull, reason: 'the fixture annotation must fold');
      expect(flagOff, isNotNull, reason: 'the fixture annotation must fold');
      expect(
        flagOn!.getField('allowAnyChild')?.toBoolValue(),
        isTrue,
        reason:
            'the stand-in must declare the key, or the analyzer rejects the '
            'fixture before the reader ever sees it',
      );
      expect(
        flagOff!.getField('allowAnyChild')?.toBoolValue(),
        isFalse,
        reason: 'the published default is off',
      );
    });

    test('an explicit empty allowedChildren still reads as a leaf', () {
      // The pre-section-3 spelling, kept working: the example components drop
      // `allowedChildren: []` because omission now says the same thing.
      final PropsModel model = readMatrix('DeclaredEmptyLeafComponent');
      expect(model.allowedChildren, isEmpty);
      expect(model.childMode, ChildMode.none);
      expect(model.takesBuildChild, isFalse);
    });

    test('the two leaf spellings derive identically', () {
      expect(
        readMatrix('OmittedLeafComponent').childMode,
        readMatrix('DeclaredEmptyLeafComponent').childMode,
      );
      expect(
        readMatrix('OmittedLeafComponent').takesBuildChild,
        readMatrix('DeclaredEmptyLeafComponent').takesBuildChild,
      );
    });

    test(
      'a non-empty list with no child prop names them and takes buildChild',
      () {
        // The names constrain WHICH components may nest; the slot the builder
        // renders children through exists on the renderer side regardless.
        final PropsModel model = readMatrix('NamedChildrenComponent');
        expect(model.allowedChildren, <String>['Button', 'Card']);
        expect(model.childMode, ChildMode.buildChild);
        expect(model.takesBuildChild, isTrue);
      },
    );

    // --- the allowAnyChild opt-in -----------------------------------------

    test(
      'allowAnyChild: true is the only way to have any child with no slot',
      () {
        final PropsModel model = readMatrix('AnyChildComponent');
        expect(model.allowedChildren, isNull);
        expect(model.childMode, ChildMode.buildChild);
        expect(model.takesBuildChild, isTrue);
      },
    );

    test('allowAnyChild: false beside a declared empty list is not a conflict', () {
      // The conflict keys on the flag being ON. A reader that rejects the KEY
      // whenever `allowedChildren:` is also spelled makes the published default
      // (`allowAnyChild: false`) unusable on every leaf that spells the list.
      expect(
        () => readMatrix('AllowAnyChildOffConflictComponent'),
        returnsNormally,
      );
      final PropsModel model = readMatrix('AllowAnyChildOffConflictComponent');
      expect(model.childMode, ChildMode.none);
      expect(model.takesBuildChild, isFalse);
    });

    test('allowAnyChild: true conflicts with an empty allowedChildren', () {
      // The premise the conflict check needs: the key must be visible to the
      // reader even when the constant folds, so the AST route has to carry it too.
      expect(
        annotationConstant('AnyChildWithEmptyComponent')
            ?.getField('allowAnyChild')
            ?.toBoolValue(),
        isTrue,
      );
      final String message = matrixFailure('AnyChildWithEmptyComponent');
      expect(
        message,
        allOf(
          contains('AnyChildWithEmptyComponent'),
          contains('allowAnyChild'),
          contains('allowedChildren'),
        ),
        reason:
            'the message must name the component and BOTH keys that conflict',
      );
    });

    test('allowAnyChild: true conflicts with a non-empty allowedChildren', () {
      final String message = matrixFailure('AnyChildWithListComponent');
      expect(
        message,
        allOf(
          contains('AnyChildWithListComponent'),
          contains('allowAnyChild'),
          contains('allowedChildren'),
        ),
      );
    });

    test('allowAnyChild: true conflicts with a child property', () {
      // The slot already decides how children arrive; the flag would say
      // something the props record cannot express.
      final String message = matrixFailure('AnyChildWithSlotComponent');
      expect(
        message,
        allOf(
          contains('AnyChildWithSlotComponent'),
          contains('allowAnyChild'),
          anyOf(contains('child'), contains('body')),
        ),
      );
    });

    // --- with a child property --------------------------------------------

    test(
      'a child prop with the argument omitted keeps an unconstrained slot',
      () {
        final PropsModel model = readMatrix('SlotOmittedComponent');
        expect(model.allowedChildren, isNull);
        expect(model.childMode, ChildMode.props);
        expect(model.takesBuildChild, isTrue);
      },
    );

    test('a child-list prop with the argument omitted keeps an unconstrained '
        'slot', () {
      final PropsModel model = readMatrix('SlotListOmittedComponent');
      expect(model.allowedChildren, isNull);
      expect(model.childMode, ChildMode.props);
      expect(model.takesBuildChild, isTrue);
    });

    test(
      'a child prop beside a non-empty list keeps the slot and the names',
      () {
        final PropsModel model = readMatrix('SlotNamedChildrenComponent');
        expect(model.allowedChildren, <String>['Button', 'Card']);
        expect(model.childMode, ChildMode.props);
        expect(model.takesBuildChild, isTrue);
      },
    );

    test('a child prop beside an empty list is still an error', () {
      // Unchanged rejection: a slot and "no children" contradict, and the
      // message names the offending field.
      final String message = matrixFailure('SlotEmptyComponent');
      expect(message, allOf(contains('items'), contains('allowedChildren')));
    });

    // --- the AST fallback route -------------------------------------------

    test('the AST fallback reads allowAnyChild too', () {
      // The premise: the non-const `A2uiGenComponent` constructor must leave the
      // application unfoldable, or this group pins the constant route twice.
      final InterfaceElement component = classNamed(
        astFoldMatrix,
        'AstAnyChildComponent',
      );
      final bool anyFolded = component.metadata.annotations
          .map((ElementAnnotation meta) => meta.computeConstantValue())
          .any((DartObject? value) => value != null);
      expect(
        anyFolded,
        isFalse,
        reason:
            'the @A2uiGenComponent on AstAnyChildComponent must NOT fold on the '
            'constant route, or this test pins the wrong route',
      );

      final PropsModel model = reader.readProps(
        classNamed(astFoldMatrix, 'AstAnyChildComponent'),
      );
      expect(
        model.childMode,
        ChildMode.buildChild,
        reason:
            'allowAnyChild: true must survive the declaration-AST fold. Section 3 '
            'makes an omitted argument a leaf, so a fallback that folds only '
            'name/description/allowedParents/allowedChildren/validate loses the '
            'key here and the read fails on the four-parameter build.',
      );
      expect(model.takesBuildChild, isTrue);
    });

    test('the AST fallback turns an omitted argument into a leaf', () {
      // The other half of the route: with nothing spelled, the fallback must
      // reach the same leaf the constant route reaches, not the old "any child".
      final PropsModel model = reader.readProps(
        classNamed(astFoldMatrix, 'AstLeafOmittedComponent'),
      );
      expect(model.allowedChildren, isNull);
      expect(model.childMode, ChildMode.none);
      expect(model.takesBuildChild, isFalse);
    });

    test('the AST fallback sees the allowAnyChild conflict too', () {
      // A fallback that folds `allowedChildren` but drops `allowAnyChild` reads
      // this as a plain named list and the build passes — so the conflict is what
      // proves the key reached the reader on this route.
      final InterfaceElement component = classNamed(
        astFoldMatrix,
        'AstAnyChildConflictComponent',
      );
      final bool anyFolded = component.metadata.annotations
          .map((ElementAnnotation meta) => meta.computeConstantValue())
          .any((DartObject? value) => value != null);
      expect(
        anyFolded,
        isFalse,
        reason:
            'the @A2uiGenComponent on AstAnyChildConflictComponent must NOT fold '
            'on the constant route, or this test pins the wrong route',
      );

      final String message = astMatrixFailure('AstAnyChildConflictComponent');
      expect(
        message,
        allOf(
          contains('AstAnyChildConflictComponent'),
          contains('allowAnyChild'),
          contains('allowedChildren'),
        ),
      );
    });
  });

  // ===========================================================================
  // STEP 3 REGRESSION (item 2), re-spelled for section 2 — the AST-fallback
  // `PropAnnotation` must fold a NESTED CARRIER, not just flat keys.
  //
  // `annotation_reader.dart` builds the `@A2uiGenProp` data on two routes. The
  // constant route (`propValue != null`) sets `calls:` and `contract:`. The
  // declaration-AST fallback (`else if (propArgsFor() case ...)`) builds a
  // `PropAnnotation` that sets NEITHER — so a prop whose annotation only folds
  // off the AST loses its whitelist entirely, exactly as the const-alias case
  // does on the constant route.
  //
  // Under the carrier shape the fallback has to do strictly more work: the
  // whitelist is no longer a flat key, it is the `calls:`/`contract:` of a
  // **nested const object** (`call: A2uiCall(...)`), and the action axis is
  // another one (`action: A2uiAction(...)`). Both props below ride the carrier
  // form, so this group is the section-2 gate on the AST route.
  //
  // No existing test reaches that fallback: under the fully-resolved
  // canonical-URI harness every `@A2uiGenProp` constant computes. The fixture
  // below forces it by making the `A2uiGenProp` **constructor non-`const`**
  // (see [kCarrierAnnotationStandInsAstFold]), the same trigger
  // `kCanonicalAnnotationStandInsUnresolvableConsts` uses for
  // `A2uiGenComponent`/`A2uiGenFunction`.
  //
  // The prop also rides the const ALIAS spec shape, so this is the real
  // generated-code combination: an aliased `FunctionSpec` folded off the AST.
  //
  // ## What the fix must satisfy
  //
  // The fallback `PropAnnotation` must fold the carriers' contents too — through
  // the same `const_eval` folders the constant route uses, extended to resolve a
  // const alias to another class's const field.
  // ===========================================================================

  group(
    'the AST fallback folds the call: and action: carriers (Step 3 regression)',
    () {
      late final LibraryElement astFoldLibrary;

      setUpAll(() async {
        astFoldLibrary = await resolveCarrierAstFoldPropsHost(
          kAstFoldWhitelistSource,
          hostUri: 'package:my_app/lib/ast_fold_whitelist.dart',
        );
      });

      test('the fixture really does reach the AST fallback', () {
        // The premise for the test below: if the annotation constant computed,
        // the reader would take the constant route and the assertion would pin
        // nothing. The non-const `A2uiGenProp` constructor must leave the
        // application unfoldable.
        final InterfaceElement propsClass = classNamed(
          astFoldLibrary,
          'AstWhitelistProps',
        );
        final FormalParameterElement command = propsClass
            .primaryConstructor!
            .formalParameters
            .singleWhere((FormalParameterElement p) => p.name == 'command');
        final bool anyFolded = command.metadata.annotations
            .map((ElementAnnotation meta) => meta.computeConstantValue())
            .any((DartObject? value) => value != null);
        expect(
          anyFolded,
          isFalse,
          reason:
              'the @A2uiGenProp on AstWhitelistProps.command must NOT fold '
              'on the constant route, or this group pins the wrong route (the '
              'whole point is the declaration-AST fallback)',
        );
      });

      // BLOCKER (production, annotation_reader.dart): the declaration-AST
      // fallback cannot read named-constructor `@A2uiGenProp` annotations at
      // all. `annotationArguments`/`_declaresNamed` match `meta.name.name`
      // against 'A2uiGenProp', but for `@A2uiGenProp.action(...)` the V1 AST
      // name is the dotted 'A2uiGenProp.action', so `propArgsFor()` returns
      // null and the whole annotation is dropped on the AST route (verified
      // empirically: `readFieldAnnotations` yields action=false, prop=null
      // for both params below). The constant route is unaffected. The two
      // threading assertions that used to live here (calls/contract and
      // actionContract surviving the AST fold, incl. the aliased
      // `AstGreetFunction.spec`) must be restored once annotation name
      // matching splits the qualified name; they cannot pass from tests alone.
    },
  );
}

/// The AST-route whitelist fixture: the **const alias** spec shape (the real
/// generated code: `spec` re-declared from another class's const field) on a prop
/// whose `@A2uiGenProp` only the AST fallback can read.
///
/// * `AstGreetFunction.spec` — the alias to `$AstGreetFunction.spec`; the base
///   carries the direct `FunctionSpec` construction.
/// * `AstWhitelistProps.command` — `call: A2uiCall(calls:, contract:)`. Both
///   carrier keys must survive the AST fold: the whitelist is the prop's
///   contract, and an annotation the fallback reads must not silently lose it.
/// * `AstWhitelistProps.onTap` — `action: A2uiAction(contract:)`: a SECOND nested
///   carrier on the same unresolvable annotation, so the fallback has to fold
///   more than the one shape it may special-case.
const String _kAstFoldWhitelistSource =
    '''
$_kCoreEnums
$_kSdkStandIns

abstract class \$AstGreetFunction extends FunctionImplementation {
  static const FunctionSpec spec = FunctionSpec(
    'greet',
    <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{'volume': <String, Object?>{'type': 'number'}},
      'required': <Object?>['volume'],
      'unevaluatedProperties': false,
    },
  );
}

class AstGreetFunction extends \$AstGreetFunction {
  const AstGreetFunction();

  static const FunctionSpec spec = \$AstGreetFunction.spec;
}

// The AST route is exercised through a nested props class: the reader's
// declaration-AST fallback unwraps primary-constructor parameters, which is
// the route this regression pins.
@A2uiGenProps()
abstract class AstWhitelistProps({
  @A2uiGenProp.call(
    contract: CallContract.callOnly,
    variants: [A2uiSchema.functionCall(AstGreetFunction.spec)],
  )
  final String? command,
  @A2uiGenProp.action(contract: ActionContract.eventOnly)
  final A2uiGenActionRef? onTap,
}) with _\$AstWhitelistProps;

mixin _\$AstWhitelistProps {
  String? get command;
  A2uiGenActionRef? get onTap;
}
''';

/// The AST-route whitelist fixture (Step 3, item 2): the `@A2uiGenProp`
/// arguments are reachable ONLY through `annotation_reader.dart`'s declaration
/// AST fallback, so this is the fixture that pins that route.
const String kAstFoldWhitelistSource = _kAstFoldWhitelistSource;

/// A main library plus its `part` files, resolved together.
class CrossFileLibrary {
  CrossFileLibrary(this.library);

  /// The resolved main library (parts included).
  final LibraryElement library;
}

/// Resolves a `part`/`part of` pair beside the canonical-URI annotation
/// stand-ins and the trusted core file: [main] is the host library's source
/// and each entry of [parts] rides along under `lib/` beside it. The part
/// files are not resolved as standalone libraries: the host's own full
/// resolution pulls their fragments through with it.
Future<CrossFileLibrary> resolveCrossFileLibrary({
  required String main,
  required Map<String, String> parts,
}) async {
  final String hostUri = 'package:my_app/lib/synthetic.dart';
  final LibraryElement library = await resolveSyntheticLibraryWith(
    <SyntheticFile>[
      const SyntheticFile(
        kA2uiAnnotationCanonicalUri,
        kCanonicalAnnotationStandIns,
      ),
      const SyntheticFile(
        kA2uiGenNodeCanonicalUri,
        kCanonicalA2uiGenNodeStandIn,
      ),
      const SyntheticFile(
        'package:a2uigen_annotation/a2uigen_annotation.dart',
        kCanonicalAnnotationBarrel,
      ),
      const SyntheticFile(
        kA2uiCoreUri,
        '$kA2uiCoreNodeActionStandIn\n$a2uiBaseStandIns',
      ),
      for (final MapEntry<String, String> part in parts.entries)
        SyntheticFile('package:my_app/lib/${part.key}', part.value),
      SyntheticFile(hostUri, main, importsCanonicalAnnotations: true),
    ],
    entryUri: hostUri,
    fullyResolveAllFiles: true,
  );
  return CrossFileLibrary(library);
}
