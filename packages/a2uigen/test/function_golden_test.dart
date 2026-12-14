/// Golden gate — all 14 `a2ui_flutter` basic-catalog functions
/// (`@A2uiGenFunction` — generated `FunctionImplementation` bindings).
///
/// The golden cases are the **14 `FunctionApi` signatures of the basic catalog**
/// that `a2ui_flutter` ships — the v1.0 set in
/// `~/.pub-cache/hosted/pub.dev/a2ui_core-0.7.0/lib/src/basic_catalog/v1_0/`
/// `catalog.g.dart` (`basicFunctionSignaturesV1_0`), which `a2ui_flutter`'s
/// `basicCatalog()` registers as its `functions:`. This file follows the golden
/// convention `schema_emitter_test.dart` pins:
///
/// * **Fixtures**: each of the 14 `argumentSchema` maps copied **verbatim** as
///   `const` maps with the file+line citation beside it (no SDK import), together
///   with the published `name`, `description`, `returnType`, and the
///   `requiresUserActivation: true` on `openUrl`.
/// * **Model construction**: for each function, a synthetic library declaring the
///   args class as an `@A2uiGenProps()` class reproducing the published property set,
///   plus the `@A2uiGenFunction`-annotated implementation class; read through
///   `PropsReader.readFunction`.
/// * **Gate 1 — wire form**: `emitArgsWire(model)` deep-equals the published map.
///   A function args schema carries no `weight` property and does carry
///   `unevaluatedProperties: false`, so every published map is compared verbatim.
/// * **Gate 2 — marker round-trip**: `emitArgs(model)` deep-equals the same
///   fixture after [_unbundleMarkers], this file's replica of `a2ui_core`'s
///   `Catalog._unbundleMarkers`.
///
/// ## The carrier rules (0.4.0 annotation surface, post D20)
///
/// D20 removed the schema-shape keys from `@A2uiGenProp` (`description`,
/// `defaultValue`, `minimum`, `minItems`, `format`, `type`) and the
/// `A2uiGenScalar`/`A2uiGenFormat` vocabularies: the static shape now rides
/// `codec:` (a const `A2uiCodec` expression — D13), the description rides the
/// parameter's DOC COMMENT (D18), and the default rides the Dart default. The
/// two fixtures whose published descriptions are unspellable in a `///` comment
/// (`regex.pattern` contains a literal `$`, `formatDate.format` contains hard
/// newlines — a doc comment is one joined line) carry the description inside
/// the codec schema instead.
///
/// * `DynamicString`/`DynamicNumber`/`DynamicBoolean` → `String?`/`num?`/`bool?`
///   (fallback classification, no codec);
/// * `DynamicValue` (`formatDate.value`) → non-nullable `Object`;
/// * bare `{description}` (`required.value`) → nullable `Object?` (the `any`
///   carrier);
/// * `integer`+`minimum` (`length.min/max`) → `int?` with
///   `codec: A2uiExactCodec<int>({'type': 'integer', 'minimum': 0}, integer)`
///   plus the doc comment (exact schema verbatim, D18 description merged);
/// * `number` (`numeric.min/max`) → `num?` with the shipped plain-scalar codec
///   `codec: plainNumber` (see FINDING 1);
/// * `array`+`items`(DynamicBoolean)+`minItems:2` (`and`/`or`.values) →
///   `List<bool>` with
///   `codec: A2uiConstrainedCodec<List<bool>>(booleanList, {'minItems': 2})`;
/// * `oneOf` (`openUrl.url`) → the Step 2 hard-switch shape: the flat
///   `@A2uiGenProp(oneOf:)` key is gone and the members ride the `call:`
///   carrier — `@A2uiGenProp(call: A2uiCall(oneOf: <Object?>[...]))` on an
///   `Object?` field. PM widening: the carrier list is `List<Object?>` and
///   holds all THREE published members verbatim — the plain
///   `{'type': 'string', 'format': 'uri'}` map plus the DataBinding /
///   FunctionCall `$ref` maps (FINDING 6 closed);
/// * top-level `anyOf` (`length`/`numeric`) → the class-level
///   `@A2uiGenProps(anyOf: <Object?>[...])` escape hatch, widened to
///   carry the published inline `{'required': [...]}` branch maps verbatim
///   (the field-level `@A2uiGenProp(anyOf:)` is a hard-switch rejection;
///   FINDING 7 stays closed). The published 0.4.0 marker spells top-level
///   constraints as `traits:`, but the reader's `readClassAnyOf` — the route
///   `emitArgs` uses for `model.topAnyOf` — still keys on the `anyOf`
///   argument, so this harness declares `anyOf` on the stand-in marker.
///
/// ## FINDINGS (wire gaps tracked against the published maps)
///
/// FINDING 1 (`numeric.min`/`max`) — RESOLVED: the published shape is the bare
/// `{'type': 'number', 'description': ...}`, not the `DynamicNumber` union.
/// `min`/`max` declare the shipped plain-scalar codec
/// `@A2uiGenProp(codec: plainNumber)` (whose schema is `{'type': 'number'}`;
/// the D20-removed `type: A2uiGenScalar.number` carrier had exactly this job)
/// and the emitter uses the codec schema as the base with the doc-comment
/// description merged (D18), so the golden deep-equals the PUBLISHED map.
/// See the `numeric` test.
///
/// FINDING 2 (`and`/`or`.values): the published `items` map is the bare
/// `{'$ref': '.../DynamicBoolean'}` with NO union members; the emitter now
/// writes the bare marker map for array items, so the golden deep-equals the
/// PUBLISHED map. See the `and`/`or` tests.
///
/// FINDING 3 (`regex.pattern`) — RESOLVED: the plain-scalar shape now fires on
/// the exact-schema codec `@A2uiGenProp(codec: A2uiExactCodec<String>(...))`
/// (the D20-removed `type: A2uiGenScalar.string` carrier's job) declared on the
/// fixture — the description rides the codec schema because the published text
/// contains a literal `$` a `///` comment cannot fold. That closes the gap; the
/// published map remains the contract the golden deep-equals.
///
/// FINDING 4 (`formatCurrency`/`formatDate` required order): the published
/// `required` lists are NOT in property-declaration order, while `_emitArgs`
/// builds `required` from constructor-parameter declaration order. The models
/// declare the params in the published required ORDER (property deep-equal is
/// key-order-insensitive).
///
/// FINDING 5 (`openUrl.url` key order): the published property map is
/// `{'description': ..., 'oneOf': [...]}` while `_emitField` merges `oneOf` first.
/// Map deep-equality is order-insensitive, so this is NOT a gate failure.
///
/// FINDING 6 (`openUrl.url` oneOf members) — RESOLVED by the PM widening: the
/// `A2uiCall.oneOf` list is `List<Object?>` and may carry raw schema maps, so
/// the fixture declares all THREE published members verbatim — the plain
/// `{'type':'string', 'format':'uri'}` map plus the DataBinding and
/// FunctionCall `$ref` maps — and the golden deep-equals the published
/// three-member list. See the `openUrl` tests.
///
/// FINDING 7 (`length`/`numeric` top-level anyOf branches) — RESOLVED by the
/// PM widening: `A2uiGenProps.anyOf` is `List<Object?>`, so the fixture
/// declares the published inline `{'required': ['min']}` /
/// `{'required': ['max']}` branch maps verbatim and the golden deep-equals
/// them at the args-schema top level. See the `length`/`numeric` tests.
library;

import 'package:a2uigen/src/code_emitter.dart';
import 'package:a2uigen/src/props_model.dart';
import 'package:a2uigen/src/props_reader.dart';
import 'package:a2uigen/src/schema_assembler.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:flutter_test/flutter_test.dart';

import 'synthetic_library.dart';

// -----------------------------------------------------------------------------
// Dollar-sign helpers
// -----------------------------------------------------------------------------

// The published maps key refs with `$ref` and address them with `#/$defs/...`. A
// raw string cannot sit inside a `'''`-interpolated synthetic source without the
// `$` starting an interpolation, so every dollar spelling is built from `r'$'`
// concatenation.

/// `'$ref'` — the JSON-Schema reference key.
const String kRefKey =
    r'$'
    'ref';

/// `'#/$defs/'` — the local-def address prefix.
const String kDefsPrefix =
    r'#/'
    r'$defs/';

/// `'common_types.json#/$defs/'` — the published wire-form address prefix of a
/// common type (what a `commonTypesRef` marker unbundles to).
const String kCommonTypesPrefix =
    'common_types.json#/'
    r'$defs/';

// -----------------------------------------------------------------------------
// Synthetic sources (self-contained: the carrier-stand-in layout follows
// props_reader_test.dart's Step-2 hard-switch harness so this file is
// standalone)
// -----------------------------------------------------------------------------

/// The Step-2/D20 canonical annotation stand-ins, mirrored from the published
/// `package:a2uigen_annotation/lib/src/annotations.dart`: the role carriers
/// (`A2uiAction`, `A2uiCall`, `A2uiWritable`, `A2uiChild`, `A2uiChildList`)
/// are const data classes held by `@A2uiGenProp` NAMED parameters — never
/// marker annotations — `oneOf` lives only inside a carrier, and the flat
/// `bindable:` key is gone (gated off, §4 not fixed). Post D20 the marker's
/// schema-shape keys (`description`, `defaultValue`, `minimum`, `minItems`,
/// `format`, `type`) and the `A2uiGenScalar`/`A2uiGenFormat` vocabularies are
/// GONE: the static shape rides `codec:` — a const `A2uiCodec` expression —
/// so this file imports the codec contract declared under
/// `package:a2uigen_annotation/src/codec.dart` ([_kCodecStandIns]).
///
/// PM widening: the carriers' `oneOf` and the marker's `anyOf` are
/// `List<Object?>?` — each member is a raw JSON-Schema map (`{'type': ...,
/// 'format': ...}` or `{'\$ref': ...}`) or an `A2uiGenRef`, so the published
/// union members are spelled verbatim (this closes FINDING 6/7). The
/// top-level `anyOf` stays an `@A2uiGenProps` argument: the published 0.4.0
/// marker spells class-level schema extras as `traits:`, but `readClassAnyOf`
/// — the route `emitArgs` uses for `model.topAnyOf` — still keys on the
/// `anyOf` argument, so the escape hatch is declared here.
///
/// PM widening: the carriers' `oneOf` and the marker's `anyOf` are
/// `List<Object?>?` — each member is a raw JSON-Schema map (`{'type': ...,
/// 'format': ...}` or `{'\$ref': ...}`) or an `A2uiGenRef`, so the published
/// union members are spelled verbatim (this closes FINDING 6/7).
///
/// Like [kCanonicalAnnotationStandInsWithoutCoreEnums] this file omits the two
/// `a2ui_core` enums ([_kCoreEnums] declares them in the HOST), so the
/// `A2uiGenFunction` fields name them unresolved — the layout every existing
/// golden fixture rides. The removed markers are NOT declared: this harness
/// pins the post-hard-switch surface, and the props_reader marker-migration
/// diagnostics are covered there.
const String _kCarrierAnnotationStandIns =
    '''
import 'package:a2uigen_annotation/src/codec.dart';

$a2uiActionContractStandIn
$a2uiCallContractStandIn

/// The `'\$ref'` carrier the widened (`List<Object?>`) `oneOf`/`anyOf` lists
/// MAY hold alongside raw schema maps. A `const class`, not an enum: the ref
/// set is open-ended. (The golden fixtures spell the published members as raw
/// maps; the props_reader fixtures pin the `A2uiGenRef` route.)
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

/// The action-role carrier for `@A2uiGenProp(action: ...)`. Widened per the PM
/// decision: `oneOf` members are raw schema maps or `A2uiGenRef`s.
class A2uiAction {
  final ActionContract? contract;
  final List<Object?>? oneOf;
  const A2uiAction({this.contract, this.oneOf});
}

/// The call-role carrier for `@A2uiGenProp(call: ...)`. Widened per the PM
/// decision: `oneOf` members are raw schema maps or `A2uiGenRef`s.
class A2uiCall {
  final List<FunctionSpec>? calls;
  final CallContract? contract;
  final List<Object?>? oneOf;
  const A2uiCall({this.calls, this.contract, this.oneOf});
}

/// The writable-role carrier for `@A2uiGenProp(writable: ...)`.
class A2uiWritable {
  const A2uiWritable();
}

/// The single-child-role carrier for `@A2uiGenProp(child: ...)`.
class A2uiChild {
  const A2uiChild();
}

/// The child-list-role carrier for `@A2uiGenProp(children: ...)`.
class A2uiChildList {
  final int? minItems;
  const A2uiChildList({this.minItems});
}

/// The args-class marker. `anyOf` lives HERE (Step 2, kept past D20 as the
/// reader's escape hatch): the class-level branch list is read off the
/// `@A2uiGenProps` marker, never off a field. Widened per the PM decision:
/// branches are raw schema maps (e.g. `{'required': [...]}`) or `A2uiGenRef`s.
/// Post D20 the published marker also carries `traits:` (D16/D17) and the
/// props-class codecs (D9 level 3); `emitArgs` only applies traits when the
/// caller passes them, so the golden route exercises `anyOf`/`codecs`.
class A2uiGenProps {
  final Map<String, Object?>? traits;
  final List<A2uiCodec<Object?>> codecs;
  const A2uiGenProps({
    this.traits,
    this.codecs = const <A2uiCodec<Object?>>[],
  });
}

/// Describes one property; its role rides at most one carrier. D20: the
/// schema-shape keys are gone — the shape rides `codec:` (a const
/// `A2uiCodec` expression), the description rides the doc comment (D18), and
/// the default rides the Dart default.
class A2uiGenProp {
  final bool? required;
  final bool? validate;
  final A2uiAction? action;
  final A2uiCall? call;
  final A2uiWritable? writable;
  final A2uiChild? child;
  final A2uiChildList? children;
  final A2uiCodec<Object?>? codec;
  const A2uiGenProp({
    this.required,
    this.validate,
    this.action,
    this.call,
    this.writable,
    this.child,
    this.children,
    this.codec,
  });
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

/// The `A2uiCodec` contract stand-in, registered under the URI the codec
/// checkers pin — `annotation_checkers.dart` declares
/// `a2uiCodecChecker = TypeChecker.fromUrl('package:a2uigen_annotation/
/// src/codec.dart#A2uiCodec')`, so the class MUST be declared in a file at
/// exactly `package:a2uigen_annotation/src/codec.dart` ([_kCodecsStandIns]'s
/// wrapper classes extend it, and `_a2uiCodecSupertype` walks to it). Mirrors
/// the published `lib/src/codec.dart` surface minus the a2ui_core-bound
/// context machinery (the golden fixtures never decode).
const String _kCodecStandIns = '''
abstract class A2uiCodec<T> {
  const A2uiCodec();

  Map<String, Object?> get schema;
  T? decode(Object? raw, A2uiCodecContext ctx);
  Object? encode(T value, A2uiCodecContext ctx);
  T? get fallback => null;
}

abstract class A2uiCodecContext {
  const A2uiCodecContext({required this.key});
  final String key;
  Object? sibling(String name);
}
''';

/// The shipped-codec and wrapper stand-ins, registered under
/// `package:a2uigen_annotation/src/codecs.dart` — the URI the wrapper checkers
/// pin (`A2uiExactCodec`, `A2uiConstrainedCodec`, `A2uiRawCodec` all live in
/// `src/codecs.dart`, PLURAL — `codec_reader_test.dart` pins that a checker
/// aimed at `src/codec.dart` would NOT match them). The schema maps mirror the
/// published ones (marker form, `commonTypesRef` with the
/// `common_types.json#/$defs/...` address spelled through `r'$'`-concatenation
/// so the OUTER string does not interpolate and the synthetic source folds the
/// `$` verbatim). Leaf codecs carry `schema` as a FINAL FIELD (not a getter)
/// so `DartObject.getField('schema')` reads it directly.
const String _kCodecsStandIns = '''
import 'package:a2uigen_annotation/src/codec.dart';

const Map<String, Object?> _dataBinding = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    '@path': <String, Object?>{'type': 'string'},
  },
  'required': <Object?>['@path'],
  'commonTypesRef': 'common_types.json#/' r'\$' 'defs/' 'DataBinding',
};

const Map<String, Object?> _functionCall = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    '@call': <String, Object?>{'type': 'string'},
  },
  'required': <Object?>['@call'],
  'commonTypesRef': 'common_types.json#/' r'\$' 'defs/' 'FunctionCall',
};

const Map<String, Object?> _dynamicStringSchema = <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{'type': 'string'},
    _dataBinding,
    _functionCall,
  ],
  'commonTypesRef': 'common_types.json#/' r'\$' 'defs/' 'DynamicString',
};

const Map<String, Object?> _dynamicNumberSchema = <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{'type': 'number'},
    _dataBinding,
    _functionCall,
  ],
  'commonTypesRef': 'common_types.json#/' r'\$' 'defs/' 'DynamicNumber',
};

const Map<String, Object?> _booleanListSchema = <String, Object?>{
  'type': 'array',
  'items': <String, Object?>{
    'commonTypesRef': 'common_types.json#/' r'\$' 'defs/' 'DynamicBoolean',
  },
};

const Map<String, Object?> _plainStringSchema = <String, Object?>{
  'type': 'string',
};

const Map<String, Object?> _plainNumberSchema = <String, Object?>{
  'type': 'number',
};

const A2uiCodec<String> plainString = _PlainStringCodec();
const A2uiCodec<num> plainNumber = _PlainNumberCodec();
const A2uiCodec<String> string = _StringCodec();
const A2uiCodec<int> integer = _IntegerCodec();
const A2uiCodec<List<bool>> booleanList = _BooleanListCodec();

class _PlainStringCodec extends A2uiCodec<String> {
  const _PlainStringCodec();
  @override
  final Map<String, Object?> schema = _plainStringSchema;
  @override
  String? decode(Object? raw, A2uiCodecContext ctx) =>
      raw is String ? raw : null;
  @override
  Object? encode(String value, A2uiCodecContext ctx) => value;
}

class _PlainNumberCodec extends A2uiCodec<num> {
  const _PlainNumberCodec();
  @override
  final Map<String, Object?> schema = _plainNumberSchema;
  @override
  num? decode(Object? raw, A2uiCodecContext ctx) => raw is num ? raw : null;
  @override
  Object? encode(num value, A2uiCodecContext ctx) => value;
}

class _StringCodec extends A2uiCodec<String> {
  const _StringCodec();
  @override
  final Map<String, Object?> schema = _dynamicStringSchema;
  @override
  String? decode(Object? raw, A2uiCodecContext ctx) =>
      raw is String ? raw : null;
  @override
  Object? encode(String value, A2uiCodecContext ctx) => value;
}

class _IntegerCodec extends A2uiCodec<int> {
  const _IntegerCodec();
  @override
  final Map<String, Object?> schema = _dynamicNumberSchema;
  @override
  int? decode(Object? raw, A2uiCodecContext ctx) =>
      raw is num ? raw.round() : null;
  @override
  Object? encode(int value, A2uiCodecContext ctx) => value;
}

class _BooleanListCodec extends A2uiCodec<List<bool>> {
  const _BooleanListCodec();
  @override
  final Map<String, Object?> schema = _booleanListSchema;
  @override
  List<bool>? decode(Object? raw, A2uiCodecContext ctx) =>
      raw is List ? List<bool>.from(raw) : null;
  @override
  Object? encode(List<bool> value, A2uiCodecContext ctx) => value;
}

/// Exact-schema wrapper: the generator reads `schema` (verbatim) and `inner`
/// as public final fields, keyed by
/// `package:a2uigen_annotation/src/codecs.dart#A2uiExactCodec`.
class A2uiExactCodec<T> extends A2uiCodec<T> {
  const A2uiExactCodec(this.schema, this.inner);
  @override
  final Map<String, Object?> schema;
  final A2uiCodec<T> inner;
  @override
  T? decode(Object? raw, A2uiCodecContext ctx) => inner.decode(raw, ctx);
  @override
  Object? encode(T value, A2uiCodecContext ctx) => inner.encode(value, ctx);
  @override
  T? get fallback => inner.fallback;
}

/// Constrained wrapper: the generator merges `traits` over `inner`'s schema
/// (shallow, top-level), keyed by
/// `package:a2uigen_annotation/src/codecs.dart#A2uiConstrainedCodec`.
class A2uiConstrainedCodec<T> extends A2uiCodec<T> {
  const A2uiConstrainedCodec(this.inner, this.traits);
  final A2uiCodec<T> inner;
  final Map<String, Object?> traits;
  @override
  Map<String, Object?> get schema => <String, Object?>{
    ...inner.schema,
    ...traits,
  };
  @override
  T? decode(Object? raw, A2uiCodecContext ctx) => inner.decode(raw, ctx);
  @override
  Object? encode(T value, A2uiCodecContext ctx) => inner.encode(value, ctx);
  @override
  T? get fallback => inner.fallback;
}

/// Raw leaf codec for `Object?` with an explicit schema map.
class A2uiRawCodec extends A2uiCodec<Object?> {
  const A2uiRawCodec(this.schema);
  @override
  final Map<String, Object?> schema;
  @override
  Object? decode(Object? raw, A2uiCodecContext ctx) => raw;
  @override
  Object? encode(Object? value, A2uiCodecContext ctx) => value;
}
''';

/// The barrel for [_kCarrierAnnotationStandIns] — the same re-export convention
/// as the published `a2uigen_annotation` barrel: the annotation surface minus
/// the four removed markers (no longer declared) and the five carriers, plus
/// the codec contract ([_kCodecStandIns]) and the shipped codecs/wrappers
/// ([_kCodecsStandIns]) the fixtures spell as `codec:` values.
const String _kCarrierAnnotationBarrel = '''
export 'src/a2ui_node.dart' show A2uiGenNode;
export 'src/codec.dart' show A2uiCodec, A2uiCodecContext;
export 'src/codecs.dart'
    show
        A2uiConstrainedCodec,
        A2uiExactCodec,
        A2uiRawCodec,
        booleanList,
        integer,
        plainNumber,
        plainString,
        string;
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

/// The untyped `any` / `DynamicValue` carrier layout this file's golden host
/// rides (documented here because the const it names lives in
/// `synthetic_library.dart`): `class Object` under the trusted
/// `package:a2ui_core` URI, recognized by *declared name* (nullable → `any`,
/// non-nullable → `dynamicValue`).
///
/// The 14 golden models resolved against the D20 carrier surface: the
/// canonical-URI annotation files are [_kCarrierAnnotationStandIns] +
/// [_kCodecStandIns] + [_kCodecsStandIns] + [_kCarrierAnnotationBarrel], the
/// trusted core file carries the ref shells and the `Object` carrier, and the
/// host declares the `a2ui_core` enums itself (the [_kCoreEnums] block at the
/// top of the host source).
Future<LibraryElement> resolveFunctionsHostWithCarrierAnnotations(
  String hostSource, {
  required String hostUri,
}) {
  return resolveSyntheticLibraryWith(
    <SyntheticFile>[
      const SyntheticFile(
        'package:a2uigen_annotation/src/codec.dart',
        _kCodecStandIns,
      ),
      const SyntheticFile(
        'package:a2uigen_annotation/src/codecs.dart',
        _kCodecsStandIns,
      ),
      const SyntheticFile(
        kA2uiAnnotationCanonicalUri,
        _kCarrierAnnotationStandIns,
      ),
      const SyntheticFile(
        kA2uiGenNodeCanonicalUri,
        kCanonicalA2uiGenNodeStandIn,
      ),
      const SyntheticFile(
        'package:a2uigen_annotation/a2uigen_annotation.dart',
        _kCarrierAnnotationBarrel,
      ),
      const SyntheticFile(
        kA2uiCoreUri,
        '$kA2uiCoreRefStandIns\n$kA2uiCoreObjectCarrierStandIn',
      ),
      SyntheticFile(hostUri, hostSource, importsCanonicalAnnotations: true),
    ],
    entryUri: hostUri,
    fullyResolveAllFiles: true,
  );
}

/// The `a2ui_core` enums the function fixtures spell on the annotation
/// (`returnType:`, `allowedCallers:`). They live in the HOST, not in the
/// canonical annotation file, so these declarations are the only ones in scope.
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

/// The SDK stand-ins the function bodies' signatures mention. The ref shells and
/// the untyped carriers are registered under the `package:a2ui_core` URI the
/// classifier trusts, so host-declared same-named shells do not stop classifying.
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

/// The `a2ui_core` validator result — the reader recognizes it by *declared
/// name*, so a `call` declaring `returnType: A2uiReturnType.validationResult`
/// must return a type named `ValidationResult`. Used by the five validator
/// goldens.
class ValidationResult {
  final bool valid;
  const ValidationResult(this.valid);
}

$a2uiBaseStandIns

abstract class \$RequiredFunction extends FunctionImplementation {}
abstract class \$RegexFunction extends FunctionImplementation {}
abstract class \$LengthFunction extends FunctionImplementation {}
abstract class \$NumericFunction extends FunctionImplementation {}
abstract class \$EmailFunction extends FunctionImplementation {}
abstract class \$FormatStringFunction extends FunctionImplementation {}
abstract class \$FormatNumberFunction extends FunctionImplementation {}
abstract class \$FormatCurrencyFunction extends FunctionImplementation {}
abstract class \$FormatDateFunction extends FunctionImplementation {}
abstract class \$PluralizeFunction extends FunctionImplementation {}
abstract class \$OpenUrlFunction extends FunctionImplementation {}
abstract class \$AndFunction extends FunctionImplementation {}
abstract class \$OrFunction extends FunctionImplementation {}
abstract class \$NotFunction extends FunctionImplementation {}
''';

// -----------------------------------------------------------------------------
// The 14 synthetic models
// -----------------------------------------------------------------------------

/// The `openUrl.url` `oneOf` member list, spelled as a Dart expression embedded
/// in a const-interpolated synthetic source. PM widening (Step 2): the `call:`
/// carrier's `oneOf` is `List<Object?>` and carries the published members
/// VERBATIM — the plain `{'type': 'string', 'format': 'uri'}` map plus the two
/// `{'$ref': ...}` common-type maps. The `$ref` keys and `#/$defs/...` values
/// are built by `r'$'`-concatenation (`const_eval.dart` folds adjacent strings);
/// the fold must yield the plain maps the published fixture pins.
const String _kOneOfUrlMembers =
    '[\n'
    "        <String, Object?>{'type': 'string', 'format': 'uri'},\n"
    "        <String, Object?>{r'\$' 'ref': 'common_types.json#/' r'\$' "
    "'defs/' 'DataBinding'},\n"
    "        <String, Object?>{r'\$' 'ref': 'common_types.json#/' r'\$' "
    "'defs/' 'FunctionCall'},\n"
    '      ]';

/// The `length`/`numeric` top-level `anyOf` required-branch list, spelled as a
/// Dart expression embedded in a const-interpolated synthetic source. Step 2
/// hard switch: the class-level `@A2uiGenProp(anyOf:)` escape hatch is gone;
/// the branches ride the `A2uiGenProps(anyOf: ...)` marker field. PM widening:
/// the field is `List<Object?>` and carries the published inline
/// `{'required': [...]}` branch maps VERBATIM (this closes FINDING 7). Only
/// literal maps — no `$` keys — so it interpolates cleanly.
const String _kAnyOfMinMaxBranches =
    '<Object?>[\n'
    "    <String, Object?>{'required': <Object?>['min']},\n"
    "    <String, Object?>{'required': <Object?>['max']},\n"
    '  ]';

/// The 14 golden models: one `@A2uiGenProps()` args class + one
/// `@A2uiGenFunction`-annotated implementation class (with its static `call`
/// method) per published function, in published order. Every constructor
/// parameter reproduces the published property set using the carrier rules in the
/// library doc; descriptions are copied **verbatim** from `catalog.g.dart`.
///
/// The historical FINDING 1/2 carriers are declared where the published shape
/// needed a deliberate codec (FINDING 1: `NumericArgs.min`/`max` carry the
/// shipped plain-scalar codec `plainNumber`; FINDING 2: `AndArgs`/`OrArgs.values`
/// declare the agreed `List<bool>` shape as
/// `A2uiConstrainedCodec<List<bool>>(booleanList, {'minItems': 2})`), and the
/// emitter now reproduces the published maps from them — the published maps
/// stay the contract either way.
const String _kFunctionsSource =
    '''
$_kCoreEnums
$_kSdkStandIns

// The Dart default that lets the non-nullable `Object` DynamicValue carrier
// (formatDate.value) satisfy the reader's non-nullable-optional rule. It is a
// library-level const so the fold yields null rather than an AnnotationArgs
// blob (an inline `const Object()` creation has no computable constant off the
// parsed AST), and a `default:` keyword is never emitted for the
// dynamicValue kind, so the golden stays verbatim.
const Object _kDateValueDefault = Object();

// 1. required (catalog.g.dart lines 963-979).
@A2uiGenProps()
abstract class RequiredArgs({
  /// The value to check.
  @A2uiGenProp()
  required final Object? value,
});
@A2uiGenFunction('required', returnType: A2uiReturnType.validationResult,
    description: 'Checks that the value is not null, undefined, or empty.')
class RequiredFunction extends \$RequiredFunction {
  const RequiredFunction();

  static ValidationResult call(RequiredArgs args, DataContext context) =>
      throw UnimplementedError();
}

// 2. regex (catalog.g.dart lines 980-1003).
// FINDING 3 (D20 route): the published `pattern` arg is the PLAIN
// {'type': 'string', 'description':} shape. Without a codec every String
// parameter emits the DynamicString union; the shape now rides the
// exact-schema codec below (the D20-removed `type: A2uiGenScalar.string`
// carrier's job). The published description contains a literal '\$' that a
// `///` doc comment cannot fold, so it rides the codec schema — D18 keeps a
// codec description when the field carries no doc comment.
@A2uiGenProps()
abstract class RegexArgs({
  @A2uiGenProp()
  required final String? value,
  @A2uiGenProp(
    codec: A2uiExactCodec<String>(
      <String, Object?>{
        'type': 'string',
        'description':
            "The regular expression to search for in the value. Uses the A2UI regex dialect: a portable subset of ECMAScript pattern syntax in Unicode mode with no flags. Matching is case-sensitive, '.' excludes line terminators, and '^' and '\\\$' match only at the ends of the value. Backreferences, lookbehind, named groups and '\\\\p{...}' are not allowed. Patterns longer than 256 code points or that could backtrack catastrophically are rejected.",
      },
      plainString,
    ),
  )
  required final String pattern,
});
@A2uiGenFunction('regex', returnType: A2uiReturnType.validationResult,
    description:
        'Checks that the value matches a regular expression string.')
class RegexFunction extends \$RegexFunction {
  const RegexFunction();

  static ValidationResult call(RegexArgs args, DataContext context) =>
      throw UnimplementedError();
}

// 3. length (catalog.g.dart lines 1004-1042).
// Step 2: the top-level anyOf rides @A2uiGenProps(anyOf:) — the widened
// List<Object?> carries the published inline required-branch maps verbatim
// (FINDING 7 closed). D20: min/max carry the exact integer+minimum codec (the
// removed `minimum: 0` key's job); the description rides the doc comment
// (D18) and the emitter merges it into the codec schema.
@A2uiGenProps(traits: <String, Object?>{'anyOf': $_kAnyOfMinMaxBranches})
abstract class LengthArgs({
  @A2uiGenProp()
  required final String? value,
  /// The minimum allowed length.
  @A2uiGenProp(
    codec: A2uiExactCodec<int>(
      <String, Object?>{'type': 'integer', 'minimum': 0},
      integer,
    ),
  )
  final int? min,
  /// The maximum allowed length.
  @A2uiGenProp(
    codec: A2uiExactCodec<int>(
      <String, Object?>{'type': 'integer', 'minimum': 0},
      integer,
    ),
  )
  final int? max,
});
@A2uiGenFunction('length', returnType: A2uiReturnType.validationResult,
    description: 'Checks string length constraints.')
class LengthFunction extends \$LengthFunction {
  const LengthFunction();

  static ValidationResult call(LengthArgs args, DataContext context) =>
      throw UnimplementedError();
}

// 4. numeric (catalog.g.dart lines 1043-1079).
// FINDING 1 — RESOLVED (D20 route): min/max are declared `num?` with the
// shipped plain-scalar codec `codec: plainNumber` (whose schema is the bare
// {'type': 'number'} — the old `type: A2uiGenScalar.number` carrier's job; a
// plain num? without a codec emits the DynamicNumber union). The descriptions
// ride the doc comments (D18).
// Step 2: the top-level anyOf rides @A2uiGenProps(anyOf:) (FINDING 7 — closed
// by the List<Object?> widening).
@A2uiGenProps(traits: <String, Object?>{'anyOf': $_kAnyOfMinMaxBranches})
abstract class NumericArgs({
  @A2uiGenProp()
  required final num? value,
  /// The minimum allowed value.
  @A2uiGenProp(codec: plainNumber)
  final num? min,
  /// The maximum allowed value.
  @A2uiGenProp(codec: plainNumber)
  final num? max,
});
@A2uiGenFunction('numeric', returnType: A2uiReturnType.validationResult,
    description: 'Checks numeric range constraints.')
class NumericFunction extends \$NumericFunction {
  const NumericFunction();

  static ValidationResult call(NumericArgs args, DataContext context) =>
      throw UnimplementedError();
}

// 5. email (catalog.g.dart lines 1080-1096).
@A2uiGenProps()
abstract class EmailArgs({
  @A2uiGenProp()
  required final String? value,
});
@A2uiGenFunction('email', returnType: A2uiReturnType.validationResult,
    description: 'Checks that the value is a valid email address.')
class EmailFunction extends \$EmailFunction {
  const EmailFunction();

  static ValidationResult call(EmailArgs args, DataContext context) =>
      throw UnimplementedError();
}

// 6. formatString (catalog.g.dart lines 1097-1114). The published `value`
// property carries NO description; the long function description (with
// \${...} escapes) is the annotation's.
@A2uiGenProps()
abstract class FormatStringArgs({
  @A2uiGenProp()
  required final String? value,
});
@A2uiGenFunction('formatString', returnType: A2uiReturnType.string,
    description:
        "Performs string interpolation of data model values and other functions in the catalog functions list and returns the resulting string. The value string can contain interpolated expressions in the `\\\${expression}` format. Supported expression types include: JSON Pointer paths to the data model (e.g., `\\\${/absolute/path}` or `\\\${relative/path}`), and renderer-side function calls (e.g., `\\\${now()}`). Function arguments must be named (e.g., `\\\${formatDate(value:\\\${/currentDate}, format:'MM-dd')}`). To include a literal `\\\${` sequence, escape it as `\\\\\\\${`.")
class FormatStringFunction extends \$FormatStringFunction {
  const FormatStringFunction();

  static String call(FormatStringArgs args, DataContext context) =>
      throw UnimplementedError();
}

// 7. formatNumber (catalog.g.dart lines 1115-1143).
@A2uiGenProps()
abstract class FormatNumberArgs({
  /// The number to format.
  @A2uiGenProp()
  required final num? value,
  /// Optional. The number of decimal places to show. Defaults to 0 or 2 depending on locale.
  @A2uiGenProp()
  final num? decimals,
  /// Optional. If true, uses locale-specific grouping separators (e.g. '1,000'). If false, returns raw digits (e.g. '1000'). Defaults to true.
  @A2uiGenProp()
  final bool? grouping,
});
@A2uiGenFunction('formatNumber', returnType: A2uiReturnType.string,
    description:
        'Formats a number with the specified grouping and decimal precision.')
class FormatNumberFunction extends \$FormatNumberFunction {
  const FormatNumberFunction();

  static String call(FormatNumberArgs args, DataContext context) =>
      throw UnimplementedError();
}

// 8. formatCurrency (catalog.g.dart lines 1144-1176). The published required
// list is ['currency', 'value'] — NOT declaration order. The args class declares
// the params in the PUBLISHED required order and pins requiredness with
// @A2uiGenProp(required:). FINDING 4: the emitter's required list follows
// constructor-parameter declaration order, so the published ORDER is only
// reproducible by declaring the params in that order.
@A2uiGenProps()
abstract class FormatCurrencyArgs({
  /// The ISO 4217 currency code (e.g., 'USD', 'EUR').
  @A2uiGenProp(required: true)
  final String? currency,
  /// The monetary amount.
  @A2uiGenProp(required: true)
  final num? value,
  /// Optional. The number of decimal places to show. Defaults to 0 or 2 depending on locale.
  @A2uiGenProp()
  final num? decimals,
  /// Optional. If true, uses locale-specific grouping separators (e.g. '1,000'). If false, returns raw digits (e.g. '1000'). Defaults to true.
  @A2uiGenProp()
  final bool? grouping,
});
@A2uiGenFunction('formatCurrency', returnType: A2uiReturnType.string,
    description: 'Formats a number as a currency string.')
class FormatCurrencyFunction extends \$FormatCurrencyFunction {
  const FormatCurrencyFunction();

  static String call(FormatCurrencyArgs args, DataContext context) =>
      throw UnimplementedError();
}

// 9. formatDate (catalog.g.dart lines 1177-1200). `value` is the
// DynamicValue carrier (non-nullable Object), described by its doc comment
// (D18); `format` carries the long TR35 description — which contains hard
// newlines a `///` comment cannot spell (a doc comment joins to one line) —
// inside a constrained codec over the shipped `string` codec: the merged
// schema keeps the DynamicString union marker and the description rides
// verbatim (the field has no doc comment to override it). The published
// required list is ['format', 'value'] — NOT declaration order (FINDING 4,
// see FormatCurrencyArgs).
@A2uiGenProps()
abstract class FormatDateArgs({
  @A2uiGenProp(
    required: true,
    codec: A2uiConstrainedCodec<String>(
      string,
      <String, Object?>{
        'description':
            "A Unicode TR35 date pattern string.\\n\\nToken Reference:\\n- Year: 'yy' (26), 'yyyy' (2026)\\n- Month: 'M' (1), 'MM' (01), 'MMM' (Jan), 'MMMM' (January)\\n- Day: 'd' (1), 'dd' (01), 'E' (Tue), 'EEEE' (Tuesday)\\n- Hour (12h): 'h' (1-12), 'hh' (01-12) - requires 'a' for AM/PM\\n- Hour (24h): 'H' (0-23), 'HH' (00-23) - Military Time\\n- Minute: 'mm' (00-59)\\n- Second: 'ss' (00-59)\\n- Period: 'a' (AM/PM)\\n\\nExamples:\\n- 'MMM dd, yyyy' -> 'Jan 16, 2026'\\n- 'HH:mm' -> '14:30' (Military)\\n- 'h:mm a' -> '2:30 PM'\\n- 'EEEE, d MMMM' -> 'Friday, 16 January'",
      },
    ),
  )
  final String? format,
  /// The date to format.
  @A2uiGenProp(required: true)
  final Object value = _kDateValueDefault,
  // The DynamicValue union emits no `default` keyword, so the Dart default
  // that satisfies the non-nullable-optional rule above is invisible to the
  // golden; D20 makes the Dart default the only `default` source, and an
  // unfoldable one (this marker const) writes no key at all.
});
@A2uiGenFunction('formatDate', returnType: A2uiReturnType.string,
    description: 'Formats a timestamp into a string using a pattern.')
class FormatDateFunction extends \$FormatDateFunction {
  const FormatDateFunction();

  static String call(FormatDateArgs args, DataContext context) =>
      throw UnimplementedError();
}

// 10. pluralize (catalog.g.dart lines 1201-1249). Seven properties; the
// published required list is ['value', 'other'] — declaration order for the
// required subset.
@A2uiGenProps()
abstract class PluralizeArgs({
  /// The numeric value used to determine the plural category.
  @A2uiGenProp()
  required final num? value,
  /// String for the 'zero' category (e.g., 0 items).
  @A2uiGenProp()
  final String? zero,
  /// String for the 'one' category (e.g., 1 item).
  @A2uiGenProp()
  final String? one,
  /// String for the 'two' category (used in Arabic, Welsh, etc.).
  @A2uiGenProp()
  final String? two,
  /// String for the 'few' category (e.g., small groups in Slavic languages).
  @A2uiGenProp()
  final String? few,
  /// String for the 'many' category (e.g., large groups in various languages).
  @A2uiGenProp()
  final String? many,
  /// The default/fallback string (used for general plural cases).
  @A2uiGenProp()
  required final String? other,
});
@A2uiGenFunction('pluralize', returnType: A2uiReturnType.string,
    description:
        "Returns a localized string based on the Common Locale Data Repository (CLDR) plural category of the count (zero, one, two, few, many, other). Requires an 'other' fallback. For English, just use 'one' and 'other'.")
class PluralizeFunction extends \$PluralizeFunction {
  const PluralizeFunction();

  static String call(PluralizeArgs args, DataContext context) =>
      throw UnimplementedError();
}

// 11. openUrl (catalog.g.dart lines 1250-1280). returnType void_,
// requiresUserActivation: true, url via the call carrier's oneOf (Step 2:
// the flat @A2uiGenProp(oneOf:) key is gone; the widened List<Object?>
// carrier holds the three published members verbatim — FINDING 6 closed).
@A2uiGenProps()
abstract class OpenUrlArgs({
  /// The URL to open.
  @A2uiGenProp(call: A2uiCall(oneOf: <Object?>$_kOneOfUrlMembers),
  )
  required final Object? url,
});
@A2uiGenFunction('openUrl', returnType: A2uiReturnType.void_,
    description:
        'Opens the specified URL in a browser or handler (requires user activation). This function has no return value.',
    requiresUserActivation: true)
class OpenUrlFunction extends \$OpenUrlFunction {
  const OpenUrlFunction();

  static void call(OpenUrlArgs args, DataContext context) {}
}

// 12. and (catalog.g.dart lines 1281-1303).
@A2uiGenProps()
abstract class AndArgs({
  /// The list of boolean values to evaluate.
  @A2uiGenProp(
    codec: A2uiConstrainedCodec<List<bool>>(
      booleanList,
      <String, Object?>{'minItems': 2},
    ),
  )
  required final List<bool> values,
});
@A2uiGenFunction('and', returnType: A2uiReturnType.boolean,
    description:
        'Performs a logical AND operation on a list of boolean values.')
class AndFunction extends \$AndFunction {
  const AndFunction();

  static bool call(AndArgs args, DataContext context) =>
      throw UnimplementedError();
}

// 13. or (catalog.g.dart lines 1304-1326).
@A2uiGenProps()
abstract class OrArgs({
  /// The list of boolean values to evaluate.
  @A2uiGenProp(
    codec: A2uiConstrainedCodec<List<bool>>(
      booleanList,
      <String, Object?>{'minItems': 2},
    ),
  )
  required final List<bool> values,
});
@A2uiGenFunction('or', returnType: A2uiReturnType.boolean,
    description:
        'Performs a logical OR operation on a list of boolean values.')
class OrFunction extends \$OrFunction {
  const OrFunction();

  static bool call(OrArgs args, DataContext context) =>
      throw UnimplementedError();
}

// 14. not (catalog.g.dart lines 1327-1344).
@A2uiGenProps()
abstract class NotArgs({
  /// The boolean value to negate.
  @A2uiGenProp()
  required final bool? value,
});
@A2uiGenFunction('not', returnType: A2uiReturnType.boolean,
    description: 'Performs a logical NOT operation on a boolean value.')
class NotFunction extends \$NotFunction {
  const NotFunction();

  static bool call(NotArgs args, DataContext context) =>
      throw UnimplementedError();
}
''';

// -----------------------------------------------------------------------------
// The 14 published fixtures — argumentSchema maps copied verbatim from
// ~/.pub-cache/hosted/pub.dev/a2ui_core-0.7.0/lib/src/basic_catalog/v1_0/
// catalog.g.dart (basicFunctionSignaturesV1_0, lines 962–1345). No SDK import:
// these const maps ARE the contract.
// -----------------------------------------------------------------------------

/// 1. `required` — catalog.g.dart lines 967–978 (the `Schema.fromMap` map of
/// `FunctionApi(name: 'required', ...)`, whose declaration begins at line 963).
const Map<String, Object?> kExpectedRequiredSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'value': <String, Object?>{'description': 'The value to check.'},
  },
  'required': <Object?>['value'],
  'unevaluatedProperties': false,
};

/// 2. `regex` — catalog.g.dart lines 985–1002 (declaration begins at line 980).
const Map<String, Object?> kExpectedRegexSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'value': <String, Object?>{kRefKey: '${kCommonTypesPrefix}DynamicString'},
    'pattern': <String, Object?>{
      'type': 'string',
      'description': "The regular expression to search for in the value. Uses the A2UI regex dialect: a portable subset of ECMAScript pattern syntax in Unicode mode with no flags. Matching is case-sensitive, '.' excludes line terminators, and '^' and '\$' match only at the ends of the value. Backreferences, lookbehind, named groups and '\\p{...}' are not allowed. Patterns longer than 256 code points or that could backtrack catastrophically are rejected.",
    },
  },
  'required': <Object?>['value', 'pattern'],
  'unevaluatedProperties': false,
};

/// 3. `length` — catalog.g.dart lines 1008–1041 (declaration begins at
/// line 1004).
const Map<String, Object?> kExpectedLengthSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'value': <String, Object?>{kRefKey: '${kCommonTypesPrefix}DynamicString'},
    'min': <String, Object?>{
      'type': 'integer',
      'minimum': 0,
      'description': 'The minimum allowed length.',
    },
    'max': <String, Object?>{
      'type': 'integer',
      'minimum': 0,
      'description': 'The maximum allowed length.',
    },
  },
  'required': <Object?>['value'],
  'anyOf': <Object?>[
    <String, Object?>{
      'required': <Object?>['min'],
    },
    <String, Object?>{
      'required': <Object?>['max'],
    },
  ],
  'unevaluatedProperties': false,
};

/// 4. `numeric` — catalog.g.dart lines 1047–1078 (declaration begins at
/// line 1043).
///
/// FINDING 1 (resolved): `min`/`max` are the bare `{'type': 'number',
/// 'description':}` shape — NOT the DynamicNumber union — produced by the
/// shipped `plainNumber` codec (see the library doc); this golden
/// deep-equals the PUBLISHED map verbatim.
const Map<String, Object?> kExpectedNumericSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'value': <String, Object?>{kRefKey: '${kCommonTypesPrefix}DynamicNumber'},
    'min': <String, Object?>{
      'type': 'number',
      'description': 'The minimum allowed value.',
    },
    'max': <String, Object?>{
      'type': 'number',
      'description': 'The maximum allowed value.',
    },
  },
  'required': <Object?>['value'],
  'anyOf': <Object?>[
    <String, Object?>{
      'required': <Object?>['min'],
    },
    <String, Object?>{
      'required': <Object?>['max'],
    },
  ],
  'unevaluatedProperties': false,
};

/// 5. `email` — catalog.g.dart lines 1084–1095 (declaration begins at
/// line 1080).
const Map<String, Object?> kExpectedEmailSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'value': <String, Object?>{kRefKey: '${kCommonTypesPrefix}DynamicString'},
  },
  'required': <Object?>['value'],
  'unevaluatedProperties': false,
};

/// 6. `formatString` — catalog.g.dart lines 1102–1113 (declaration begins at
/// line 1097). The published `value` property carries NO description.
const Map<String, Object?> kExpectedFormatStringSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'value': <String, Object?>{kRefKey: '${kCommonTypesPrefix}DynamicString'},
  },
  'required': <Object?>['value'],
  'unevaluatedProperties': false,
};

/// 7. `formatNumber` — catalog.g.dart lines 1120–1142 (declaration begins at
/// line 1115).
const Map<String, Object?> kExpectedFormatNumberSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'value': <String, Object?>{
      kRefKey: '${kCommonTypesPrefix}DynamicNumber',
      'description': 'The number to format.',
    },
    'decimals': <String, Object?>{
      kRefKey: '${kCommonTypesPrefix}DynamicNumber',
      'description': 'Optional. The number of decimal places to show. Defaults to 0 or 2 depending on locale.',
    },
    'grouping': <String, Object?>{
      kRefKey: '${kCommonTypesPrefix}DynamicBoolean',
      'description': "Optional. If true, uses locale-specific grouping separators (e.g. '1,000'). If false, returns raw digits (e.g. '1000'). Defaults to true.",
    },
  },
  'required': <Object?>['value'],
  'unevaluatedProperties': false,
};

/// 8. `formatCurrency` — catalog.g.dart lines 1148–1175 (declaration begins at
/// line 1144). The published required list is `['currency', 'value']` — NOT
/// declaration order (the properties declare `value` first); this pins the
/// required-list logic.
const Map<String, Object?> kExpectedFormatCurrencySchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'value': <String, Object?>{
      kRefKey: '${kCommonTypesPrefix}DynamicNumber',
      'description': 'The monetary amount.',
    },
    'currency': <String, Object?>{
      kRefKey: '${kCommonTypesPrefix}DynamicString',
      'description': "The ISO 4217 currency code (e.g., 'USD', 'EUR').",
    },
    'decimals': <String, Object?>{
      kRefKey: '${kCommonTypesPrefix}DynamicNumber',
      'description': 'Optional. The number of decimal places to show. Defaults to 0 or 2 depending on locale.',
    },
    'grouping': <String, Object?>{
      kRefKey: '${kCommonTypesPrefix}DynamicBoolean',
      'description': "Optional. If true, uses locale-specific grouping separators (e.g. '1,000'). If false, returns raw digits (e.g. '1000'). Defaults to true.",
    },
  },
  'required': <Object?>['currency', 'value'],
  'unevaluatedProperties': false,
};

/// 9. `formatDate` — catalog.g.dart lines 1181–1199 (declaration begins at
/// line 1177). `value` is the `DynamicValue` `$ref` (the
/// `commonSchemaFallback` table entry must match the published
/// `common_types.json` shape — Gate 2 proves the marker spelling).
const Map<String, Object?> kExpectedFormatDateSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'value': <String, Object?>{
      kRefKey: '${kCommonTypesPrefix}DynamicValue',
      'description': 'The date to format.',
    },
    'format': <String, Object?>{
      kRefKey: '${kCommonTypesPrefix}DynamicString',
      'description': "A Unicode TR35 date pattern string.\n\nToken Reference:\n- Year: 'yy' (26), 'yyyy' (2026)\n- Month: 'M' (1), 'MM' (01), 'MMM' (Jan), 'MMMM' (January)\n- Day: 'd' (1), 'dd' (01), 'E' (Tue), 'EEEE' (Tuesday)\n- Hour (12h): 'h' (1-12), 'hh' (01-12) - requires 'a' for AM/PM\n- Hour (24h): 'H' (0-23), 'HH' (00-23) - Military Time\n- Minute: 'mm' (00-59)\n- Second: 'ss' (00-59)\n- Period: 'a' (AM/PM)\n\nExamples:\n- 'MMM dd, yyyy' -> 'Jan 16, 2026'\n- 'HH:mm' -> '14:30' (Military)\n- 'h:mm a' -> '2:30 PM'\n- 'EEEE, d MMMM' -> 'Friday, 16 January'",
    },
  },
  'required': <Object?>['format', 'value'],
  'unevaluatedProperties': false,
};

/// 10. `pluralize` — catalog.g.dart lines 1206–1248 (declaration begins at
/// line 1201). Seven `DynamicString`/`DynamicNumber` properties; partial
/// required `['value', 'other']`.
const Map<String, Object?> kExpectedPluralizeSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'value': <String, Object?>{
      kRefKey: '${kCommonTypesPrefix}DynamicNumber',
      'description': 'The numeric value used to determine the plural category.',
    },
    'zero': <String, Object?>{
      kRefKey: '${kCommonTypesPrefix}DynamicString',
      'description': "String for the 'zero' category (e.g., 0 items).",
    },
    'one': <String, Object?>{
      kRefKey: '${kCommonTypesPrefix}DynamicString',
      'description': "String for the 'one' category (e.g., 1 item).",
    },
    'two': <String, Object?>{
      kRefKey: '${kCommonTypesPrefix}DynamicString',
      'description':
          "String for the 'two' category (used in Arabic, Welsh, etc.).",
    },
    'few': <String, Object?>{
      kRefKey: '${kCommonTypesPrefix}DynamicString',
      'description': "String for the 'few' category (e.g., small groups in Slavic languages).",
    },
    'many': <String, Object?>{
      kRefKey: '${kCommonTypesPrefix}DynamicString',
      'description': "String for the 'many' category (e.g., large groups in various languages).",
    },
    'other': <String, Object?>{
      kRefKey: '${kCommonTypesPrefix}DynamicString',
      'description':
          'The default/fallback string (used for general plural cases).',
    },
  },
  'required': <Object?>['value', 'other'],
  'unevaluatedProperties': false,
};

/// 11. `openUrl` — catalog.g.dart lines 1255–1278 (declaration begins at
/// line 1250). `oneOf` of a `format: uri` string and the DataBinding /
/// FunctionCall refs; `returnType: void_`; `requiresUserActivation: true`.
const Map<String, Object?> kExpectedOpenUrlSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'url': <String, Object?>{
      'description': 'The URL to open.',
      'oneOf': <Object?>[
        <String, Object?>{'type': 'string', 'format': 'uri'},
        <String, Object?>{kRefKey: '${kCommonTypesPrefix}DataBinding'},
        <String, Object?>{kRefKey: '${kCommonTypesPrefix}FunctionCall'},
      ],
    },
  },
  'required': <Object?>['url'],
  'unevaluatedProperties': false,
};

/// 12. `and` — catalog.g.dart lines 1286–1302 (declaration begins at
/// line 1281).
///
/// FINDING 2 (resolved): the published `items` is the BARE `{'$ref':
/// 'common_types.json#/$defs/DynamicBoolean'}` with no union members; the
/// emitter now writes the bare marker for array items, and this golden
/// deep-equals the PUBLISHED map verbatim.
const Map<String, Object?> kExpectedAndSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'values': <String, Object?>{
      'type': 'array',
      'description': 'The list of boolean values to evaluate.',
      'items': <String, Object?>{
        kRefKey: '${kCommonTypesPrefix}DynamicBoolean',
      },
      'minItems': 2,
    },
  },
  'required': <Object?>['values'],
  'unevaluatedProperties': false,
};

/// 13. `or` — catalog.g.dart lines 1309–1325 (declaration begins at
/// line 1304). Same shape as `and` (FINDING 2 applies).
const Map<String, Object?> kExpectedOrSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'values': <String, Object?>{
      'type': 'array',
      'description': 'The list of boolean values to evaluate.',
      'items': <String, Object?>{
        kRefKey: '${kCommonTypesPrefix}DynamicBoolean',
      },
      'minItems': 2,
    },
  },
  'required': <Object?>['values'],
  'unevaluatedProperties': false,
};

/// 14. `not` — catalog.g.dart lines 1331–1343 (declaration begins at
/// line 1327).
const Map<String, Object?> kExpectedNotSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'value': <String, Object?>{
      kRefKey: '${kCommonTypesPrefix}DynamicBoolean',
      'description': 'The boolean value to negate.',
    },
  },
  'required': <Object?>['value'],
  'unevaluatedProperties': false,
};

// -----------------------------------------------------------------------------
// _unbundleMarkers: replica of a2ui_core's Catalog._unbundleMarkers
// (copied from schema_emitter_test.dart — this file needs its own copy)
// -----------------------------------------------------------------------------

/// The annotation keywords `a2ui_core`'s `Catalog._unbundleMarkers` keeps beside
/// an unwrapped marker (`catalog.dart` 2680–2688).
const Set<String> _annotationKeywords = <String>{
  'description',
  'title',
  'default',
  'deprecated',
  'readOnly',
  'writeOnly',
  'examples',
};

/// [node] as a catalog defined in code writes it: each schema marked with a
/// `commonTypesRef` becomes a `common_types.json` `$ref` keeping only its
/// annotations, each `catalogDefRef`-marked schema becomes a local `#/$defs/...`
/// `$ref` keeping only the annotations that differ from the target, and everything
/// else is copied as is.
///
/// Pure-Dart replica of `a2ui_core-0.7.0` `Catalog._unbundleMarkers`
/// (`lib/src/core/catalog.dart`) plus its helpers. Used by the golden round-trip
/// to prove the emitter's marker spelling is wire-equivalent to the published
/// `$ref` maps.
Object? _unbundleMarkers(
  Object? node,
  Map<String, Object?> definitions, {
  bool isPropertiesMap = false,
}) {
  if (node is List) {
    return <Object?>[
      for (final Object? item in node) _unbundleMarkers(item, definitions),
    ];
  }
  if (node is! Map) return node;
  if (!isPropertiesMap) {
    final Object? marker = node['commonTypesRef'];
    if (marker is String) {
      return <String, Object?>{
        kRefKey: _externalRef(marker),
        for (final MapEntry<Object?, Object?> entry in node.entries)
          if (_annotationKeywords.contains(entry.key))
            entry.key! as String: _deepCopyValue(entry.value),
      };
    }
    final Object? catalogDefMarker = node['catalogDefRef'];
    if (catalogDefMarker is String) {
      final Map<String, Object?>? targetDef = _lookupDef(
        catalogDefMarker,
        definitions,
      );
      return <String, Object?>{
        kRefKey: catalogDefMarker,
        for (final MapEntry<Object?, Object?> entry in node.entries)
          if (_annotationKeywords.contains(entry.key) &&
              (targetDef == null ||
                  !_jsonEquals(entry.value, targetDef[entry.key])))
            entry.key! as String: _deepCopyValue(entry.value),
      };
    }
  }
  return <String, Object?>{
    for (final MapEntry<Object?, Object?> entry in node.entries)
      entry.key! as String: _unbundleMarkers(
        entry.value,
        definitions,
        isPropertiesMap: !isPropertiesMap && entry.key == 'properties',
      ),
  };
}

/// [ref], a reference into some spelling of `common_types.json`, as the relative
/// `common_types.json#...` a catalog document uses.
String _externalRef(String ref) {
  final int hash = ref.indexOf('#');
  return hash == -1 ? ref : 'common_types.json${ref.substring(hash)}';
}

/// The definition [ref] (`#/$defs/<Name>`) names in [defs], or null.
Map<String, Object?>? _lookupDef(String ref, Map<String, Object?> defs) {
  if (!ref.startsWith(kDefsPrefix)) return null;
  final String tail = ref.substring(8);
  if (tail.contains('/')) return null;
  final String defName = tail.replaceAll('~1', '/').replaceAll('~0', '~');
  final Object? target = defs[defName];
  if (target is! Map) return null;
  return target.cast<String, Object?>();
}

/// A deep copy of the JSON value [value].
Object? _deepCopyValue(Object? value) {
  if (value is Map) {
    return <String, Object?>{
      for (final MapEntry<Object?, Object?> entry in value.entries)
        entry.key! as String: _deepCopyValue(entry.value),
    };
  }
  if (value is List) {
    return <Object?>[for (final Object? item in value) _deepCopyValue(item)];
  }
  return value;
}

/// Whether the JSON values [a] and [b] are equal.
bool _jsonEquals(Object? a, Object? b) {
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final MapEntry<Object?, Object?> entry in a.entries) {
      if (!b.containsKey(entry.key) ||
          !_jsonEquals(entry.value, b[entry.key])) {
        return false;
      }
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_jsonEquals(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

// -----------------------------------------------------------------------------
// CommonSchemasV1 building blocks (for the FINDING diagnostics — the shapes
// the CURRENT emitter produces where it cannot reproduce the published map)
// -----------------------------------------------------------------------------

/// The `commonTypesRef` marker as `a2ui_core`'s `_withRef` writes it — the
/// spelling `schema_eval.dart`'s `commonTypesRef()` helper produces.
Map<String, Object?> ref(String name) => <String, Object?>{
  'commonTypesRef': 'common_types.json#/\$defs/$name',
};

/// The `DataBinding` member of a `CommonSchemasV1` union.
Map<String, Object?> binding() => <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    '@path': <String, Object?>{'type': 'string'},
  },
  'required': <Object?>['@path'],
  ...ref('DataBinding'),
};

/// The `FunctionCall` member of a `CommonSchemasV1` union.
Map<String, Object?> call() => <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    '@call': <String, Object?>{'type': 'string'},
  },
  'required': <Object?>['@call'],
  ...ref('FunctionCall'),
};

/// The `CommonSchemasV1.dynamicString` shape.
Map<String, Object?> dynamicString() => <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{'type': 'string'},
    binding(),
    call(),
  ],
  ...ref('DynamicString'),
};

/// The `CommonSchemasV1.dynamicNumber` shape.
Map<String, Object?> dynamicNumber() => <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{'type': 'number'},
    binding(),
    call(),
  ],
  ...ref('DynamicNumber'),
};

/// The `CommonSchemasV1.dynamicBoolean` shape.
Map<String, Object?> dynamicBoolean() => <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{'type': 'boolean'},
    binding(),
    call(),
  ],
  ...ref('DynamicBoolean'),
};

// -----------------------------------------------------------------------------
// The golden cases
// -----------------------------------------------------------------------------

/// One golden: the published `FunctionApi`'s identity (name/description/
/// return type/user activation), its verbatim `argumentSchema` fixture, and
/// the synthetic args class + annotated implementation class (with its static
/// `call` method) that must reproduce it.
class GoldenCase {
  const GoldenCase({
    required this.functionName,
    required this.argsClass,
    required this.functionClass,
    required this.returnType,
    required this.description,
    required this.expected,
    this.requiresUserActivation,
  });

  /// The published `FunctionApi.name` (also the annotated class's contract name).
  final String functionName;

  /// The synthetic args class's name in [_kFunctionsSource].
  final String argsClass;

  /// The synthetic `@A2uiGenFunction`-annotated implementation class's name in
  /// [_kFunctionsSource] (the annotated class carries the static `call` method).
  final String functionClass;

  /// The published `FunctionApi.returnType`.
  final A2uiReturnType returnType;

  /// The published `FunctionApi.description`.
  final String description;

  /// The published `argumentSchema` map, copied verbatim from catalog.g.dart.
  final Map<String, Object?> expected;

  /// The published `FunctionApi.requiresUserActivation` — only `openUrl` has it.
  final bool? requiresUserActivation;
}

/// The 14 cases in published order (catalog.g.dart lines 962–1345).
const List<GoldenCase> kGoldenCases = <GoldenCase>[
  GoldenCase(
    functionName: 'required',
    argsClass: 'RequiredArgs',
    functionClass: 'RequiredFunction',
    returnType: A2uiReturnType.validationResult,
    description: 'Checks that the value is not null, undefined, or empty.',
    expected: kExpectedRequiredSchema,
  ),
  GoldenCase(
    functionName: 'regex',
    argsClass: 'RegexArgs',
    functionClass: 'RegexFunction',
    returnType: A2uiReturnType.validationResult,
    description: 'Checks that the value matches a regular expression string.',
    expected: kExpectedRegexSchema,
  ),
  GoldenCase(
    functionName: 'length',
    argsClass: 'LengthArgs',
    functionClass: 'LengthFunction',
    returnType: A2uiReturnType.validationResult,
    description: 'Checks string length constraints.',
    expected: kExpectedLengthSchema,
  ),
  GoldenCase(
    functionName: 'numeric',
    argsClass: 'NumericArgs',
    functionClass: 'NumericFunction',
    returnType: A2uiReturnType.validationResult,
    description: 'Checks numeric range constraints.',
    expected: kExpectedNumericSchema,
  ),
  GoldenCase(
    functionName: 'email',
    argsClass: 'EmailArgs',
    functionClass: 'EmailFunction',
    returnType: A2uiReturnType.validationResult,
    description: 'Checks that the value is a valid email address.',
    expected: kExpectedEmailSchema,
  ),
  GoldenCase(
    functionName: 'formatString',
    argsClass: 'FormatStringArgs',
    functionClass: 'FormatStringFunction',
    returnType: A2uiReturnType.string,
    description: "Performs string interpolation of data model values and other functions in the catalog functions list and returns the resulting string. The value string can contain interpolated expressions in the `\${expression}` format. Supported expression types include: JSON Pointer paths to the data model (e.g., `\${/absolute/path}` or `\${relative/path}`), and renderer-side function calls (e.g., `\${now()}`). Function arguments must be named (e.g., `\${formatDate(value:\${/currentDate}, format:'MM-dd')}`). To include a literal `\${` sequence, escape it as `\\\${`.",
    expected: kExpectedFormatStringSchema,
  ),
  GoldenCase(
    functionName: 'formatNumber',
    argsClass: 'FormatNumberArgs',
    functionClass: 'FormatNumberFunction',
    returnType: A2uiReturnType.string,
    description:
        'Formats a number with the specified grouping and decimal precision.',
    expected: kExpectedFormatNumberSchema,
  ),
  GoldenCase(
    functionName: 'formatCurrency',
    argsClass: 'FormatCurrencyArgs',
    functionClass: 'FormatCurrencyFunction',
    returnType: A2uiReturnType.string,
    description: 'Formats a number as a currency string.',
    expected: kExpectedFormatCurrencySchema,
  ),
  GoldenCase(
    functionName: 'formatDate',
    argsClass: 'FormatDateArgs',
    functionClass: 'FormatDateFunction',
    returnType: A2uiReturnType.string,
    description: 'Formats a timestamp into a string using a pattern.',
    expected: kExpectedFormatDateSchema,
  ),
  GoldenCase(
    functionName: 'pluralize',
    argsClass: 'PluralizeArgs',
    functionClass: 'PluralizeFunction',
    returnType: A2uiReturnType.string,
    description: "Returns a localized string based on the Common Locale Data Repository (CLDR) plural category of the count (zero, one, two, few, many, other). Requires an 'other' fallback. For English, just use 'one' and 'other'.",
    expected: kExpectedPluralizeSchema,
  ),
  GoldenCase(
    functionName: 'openUrl',
    argsClass: 'OpenUrlArgs',
    functionClass: 'OpenUrlFunction',
    returnType: A2uiReturnType.void_,
    description: 'Opens the specified URL in a browser or handler (requires user activation). This function has no return value.',
    expected: kExpectedOpenUrlSchema,
    requiresUserActivation: true,
  ),
  GoldenCase(
    functionName: 'and',
    argsClass: 'AndArgs',
    functionClass: 'AndFunction',
    returnType: A2uiReturnType.boolean,
    description:
        'Performs a logical AND operation on a list of boolean values.',
    expected: kExpectedAndSchema,
  ),
  GoldenCase(
    functionName: 'or',
    argsClass: 'OrArgs',
    functionClass: 'OrFunction',
    returnType: A2uiReturnType.boolean,
    description: 'Performs a logical OR operation on a list of boolean values.',
    expected: kExpectedOrSchema,
  ),
  GoldenCase(
    functionName: 'not',
    argsClass: 'NotArgs',
    functionClass: 'NotFunction',
    returnType: A2uiReturnType.boolean,
    description: 'Performs a logical NOT operation on a boolean value.',
    expected: kExpectedNotSchema,
  ),
];

void main() {
  late final LibraryElement functionsLibrary;
  late final PropsReader reader;

  setUpAll(() async {
    functionsLibrary = await resolveFunctionsHostWithCarrierAnnotations(
      _kFunctionsSource,
      hostUri: 'package:my_app/lib/functions.dart',
    );
    reader = PropsReader();
  });

  /// Reads the [FunctionModel] of the golden's annotated implementation class via
  /// `PropsReader.readFunction` — the reader's entry point (it locates the static
  /// `call` method and reads the args class off its parameter type).
  FunctionModel readFn(GoldenCase golden) =>
      reader.readFunction(classNamed(functionsLibrary, golden.functionClass));

  /// The `properties` map of an emitted [schema].
  Map<String, Object?> properties(Map<String, Object?> schema) {
    expect(
      schema['properties'],
      isA<Map<String, Object?>>(),
      reason: 'emitted schema has no "properties" map: $schema',
    );
    return schema['properties']! as Map<String, Object?>;
  }

  /// Asserts [actual] deep-equals [expected].
  void expectSchema(
    Map<String, Object?> actual,
    Map<String, Object?> expected, {
    String? reason,
  }) {
    expect(
      actual,
      equals(expected),
      reason: reason ?? 'emitted schema differs from the published map',
    );
  }

  group('golden wire tests', () {
    for (final GoldenCase golden in kGoldenCases) {
      // FINDING 1/2 (resolved): numeric (bare {'type': 'number'} via the
      // plain-scalar carrier) and and/or (bare items $ref) reproduce the
      // published maps. The assertions are NOT weakened — the published maps
      // are the contract.
      test(
        '${golden.functionName}: wire form deep-equals the published map',
        () {
          final FunctionModel model = readFn(golden);
          expectSchema(
            SchemaAssembler().emitArgsWire(model),
            golden.expected,
            reason:
                'the wire form must deep-equal the published '
                'argumentSchema verbatim (no weight, unevaluatedProperties: '
                'false — the weight-exemption the component goldens use is '
                'N/A for functions)',
          );
        },
      );

      test(
        '${golden.functionName}: marker form round-trips to the published map',
        () {
          final FunctionModel model = readFn(golden);
          expectSchema(
            _unbundleMarkers(
              SchemaAssembler().emitArgs(model),
              const <String, Object?>{},
            ) as Map<String, Object?>,
            golden.expected,
            reason:
                'the marker form run through the _unbundleMarkers replica '
                'must deep-equal the published argumentSchema — a mis-spelled '
                'commonTypesRef marker fails here',
          );
        },
      );
    }
  });

  group('return-type coverage', () {
    // validationResult × 5 validators, string × 5 formatters + formatString,
    // boolean × 3 logic, void_ × openUrl — asserted on the model the generated
    // FunctionApi literal is built from.
    test('the 14 return types cover every published family', () {
      final Map<A2uiReturnType, List<String>> byFamily =
          <A2uiReturnType, List<String>>{};
      for (final GoldenCase golden in kGoldenCases) {
        final FunctionModel model = readFn(golden);
        expect(
          model.returnType,
          golden.returnType,
          reason:
              '${golden.functionName}: the model must carry the '
              'published returnType',
        );
        byFamily
            .putIfAbsent(golden.returnType, () => <String>[])
            .add(golden.functionName);
      }
      expect(byFamily[A2uiReturnType.validationResult], <String>[
        'required',
        'regex',
        'length',
        'numeric',
        'email',
      ], reason: 'five validators return ValidationResult');
      expect(byFamily[A2uiReturnType.string], <String>[
        'formatString',
        'formatNumber',
        'formatCurrency',
        'formatDate',
        'pluralize',
      ], reason: 'five formatters (formatString included) return String');
      expect(byFamily[A2uiReturnType.boolean], <String>[
        'and',
        'or',
        'not',
      ], reason: 'three logic functions return bool');
      expect(byFamily[A2uiReturnType.void_], <String>[
        'openUrl',
      ], reason: 'openUrl returns void');
    });

    test('openUrl declares requiresUserActivation true; the rest null', () {
      for (final GoldenCase golden in kGoldenCases) {
        final FunctionModel model = readFn(golden);
        expect(
          model.requiresUserActivation,
          golden.requiresUserActivation,
          reason:
              '${golden.functionName}: requiresUserActivation must match '
              'the published FunctionApi (only openUrl declares it)',
        );
      }
    });

    test('the FunctionApi literal carries returnType and user activation', () {
      // The generated literal (CodeEmitter.emitFunction): returnType is
      // forwarded verbatim, and requiresUserActivation is emitted only when
      // declared.
      final CodeEmitter emitter = CodeEmitter();
      final String openUrlCode = emitter.emitFunction(
        readFn(
          kGoldenCases.firstWhere(
            (GoldenCase g) => g.functionName == 'openUrl',
          ),
        ),
      );
      expect(
        openUrlCode,
        contains('returnType: A2uiReturnType.void_,'),
        reason:
            'the FunctionApi literal must forward the declared return '
            'type',
      );
      expect(
        openUrlCode,
        contains('requiresUserActivation: true,'),
        reason:
            'openUrl declares user activation: the key must be emitted '
            'verbatim',
      );
      final String requiredCode = emitter.emitFunction(
        readFn(kGoldenCases.first),
      );
      expect(
        requiredCode,
        contains('returnType: A2uiReturnType.validationResult,'),
      );
      expect(
        requiredCode,
        isNot(contains('requiresUserActivation')),
        reason:
            'omit-by-default: a function that does not declare user '
            'activation emits no key',
      );
    });
  });

  group('function descriptions', () {
    test('every model carries the published description verbatim', () {
      for (final GoldenCase golden in kGoldenCases) {
        final FunctionModel model = readFn(golden);
        expect(
          model.description,
          golden.description,
          reason:
              '${golden.functionName}: the @A2uiGenFunction(description:) '
              'must reach the model byte-identical (escapes included)',
        );
      }
    });
  });

  group('required-list logic', () {
    test('formatCurrency requires currency before value (not declaration '
        'order)', () {
      // The published required list is ['currency', 'value'] while the
      // properties declare value first: the emitter's required list follows model
      // declaration order. This pins the published list and the model's required
      // SET (FINDING 4).
      final FunctionModel model = readFn(
        kGoldenCases.firstWhere(
          (GoldenCase g) => g.functionName == 'formatCurrency',
        ),
      );
      expect(
        model.fields
            .where((PropFieldEntry f) => f.required)
            .map((PropFieldEntry f) => f.name)
            .toSet(),
        <String>{'currency', 'value'},
        reason: 'the required SET is exactly {currency, value}',
      );
      expect(
        kExpectedFormatCurrencySchema['required'],
        <Object?>['currency', 'value'],
        reason:
            'the published list is currency-first — NOT the property '
            'declaration order',
      );
    });

    test('formatDate requires format before value (not declaration order)', () {
      final FunctionModel model = readFn(
        kGoldenCases.firstWhere(
          (GoldenCase g) => g.functionName == 'formatDate',
        ),
      );
      expect(
        model.fields
            .where((PropFieldEntry f) => f.required)
            .map((PropFieldEntry f) => f.name)
            .toSet(),
        <String>{'format', 'value'},
      );
      expect(kExpectedFormatDateSchema['required'], <Object?>[
        'format',
        'value',
      ]);
    });

    test('pluralize requires value and other (partial required)', () {
      final Map<String, Object?> wire = SchemaAssembler().emitArgsWire(
        readFn(
          kGoldenCases.firstWhere(
            (GoldenCase g) => g.functionName == 'pluralize',
          ),
        ),
      );
      expect(wire['required'], <Object?>['value', 'other']);
    });
  });

  group('coverage checklist', () {
    // Every published arg shape appears in at least one golden and is
    // reproduced by the classifier.
    test('bare description-only map (required.value)', () {
      final Map<String, Object?> wire = SchemaAssembler().emitArgsWire(
        readFn(kGoldenCases.first),
      );
      expect(properties(wire)['value'], <String, Object?>{
        'description': 'The value to check.',
      }, reason: 'the any carrier (Object?) emits the bare {description} map');
    });

    test('DynamicString \$ref + plain string (regex)', () {
      final Map<String, Object?> wire = SchemaAssembler().emitArgsWire(
        readFn(
          kGoldenCases.firstWhere((GoldenCase g) => g.functionName == 'regex'),
        ),
      );
      expect(properties(wire)['value'], <String, Object?>{
        kRefKey: '${kCommonTypesPrefix}DynamicString',
      });
      expect(
        properties(wire)['pattern'],
        <String, Object?>{
          'type': 'string',
          'description':
              ((kExpectedRegexSchema['properties']!
                      as Map<String, Object?>)['pattern']!
                  as Map<String, Object?>)['description'],
        },
        reason:
            'FINDING 3 (resolved): the published pattern is the plain '
            "{'type': 'string'}; the @A2uiGenProp(codec: A2uiExactCodec"
            '<String>(...)) exact codec fires the shape (without it every '
            'String field emits the DynamicString union)',
      );
    });

    test('integer + minimum (length.min/max)', () {
      final Map<String, Object?> wire = SchemaAssembler().emitArgsWire(
        readFn(
          kGoldenCases.firstWhere((GoldenCase g) => g.functionName == 'length'),
        ),
      );
      expect(properties(wire)['min'], <String, Object?>{
        'type': 'integer',
        'minimum': 0,
        'description': 'The minimum allowed length.',
      });
    });

    test('anyOf with two required branches via traits (length/numeric)', () {
      for (final String name in <String>['length', 'numeric']) {
        final Map<String, Object?> wire = SchemaAssembler().emitArgsWire(
          readFn(
            kGoldenCases.firstWhere((GoldenCase g) => g.functionName == name),
          ),
        );
        expect(
          wire['anyOf'],
          equals(<Object?>[
            <String, Object?>{
              'required': <Object?>['min'],
            },
            <String, Object?>{
              'required': <Object?>['max'],
            },
          ]),
          reason:
              '$name: the @A2uiGenProps(traits.anyOf) must reach the '
              'top level verbatim (FINDING 7 closed: the widened '
              'List<Object?> carries the published inline {required:} branch '
              'maps verbatim)',
        );
      }
    });

    test('DynamicValue \$ref (formatDate.value)', () {
      final Map<String, Object?> wire = SchemaAssembler().emitArgsWire(
        readFn(
          kGoldenCases.firstWhere(
            (GoldenCase g) => g.functionName == 'formatDate',
          ),
        ),
      );
      expect(
        properties(wire)['value'],
        <String, Object?>{
          kRefKey: '${kCommonTypesPrefix}DynamicValue',
          'description': 'The date to format.',
        },
        reason:
            'the non-nullable Object carrier routes through '
            'commonSchemaFallback(dynamicValue)',
      );
    });

    test(
      'oneOf of string+format:uri, DataBinding, FunctionCall (openUrl.url)',
      () {
        final Map<String, Object?> wire = SchemaAssembler().emitArgsWire(
          readFn(
            kGoldenCases.firstWhere(
              (GoldenCase g) => g.functionName == 'openUrl',
            ),
          ),
        );
        expect(
          properties(wire)['url'],
          (kExpectedOpenUrlSchema['properties']!
              as Map<String, Object?>)['url'],
          reason:
              'the call: A2uiCall(oneOf:) carrier members emit verbatim; '
              'they sit inside the property map so unbundling preserves '
              'them (FINDING 6 closed: the widened List<Object?> holds the '
              'uri map plus the two \$ref maps)',
        );
      },
    );

    test('carrier oneOf: all three declared members reach the property oneOf '
        '(openUrl.url)', () {
      final Map<String, Object?> wire = SchemaAssembler().emitArgsWire(
        readFn(
          kGoldenCases.firstWhere(
            (GoldenCase g) => g.functionName == 'openUrl',
          ),
        ),
      );
      final Map<String, Object?> url =
          properties(wire)['url']! as Map<String, Object?>;
      final Object? members = url['oneOf'];
      expect(
        members,
        isA<List<Object?>>(),
        reason: 'the carrier oneOf reaches the property as a list: $url',
      );
      expect(
        members! as List<Object?>,
        hasLength(3),
        reason: 'the declared carrier has exactly the three published members',
      );
      expect(
        members,
        containsAll(<Object?>[
          <String, Object?>{'type': 'string', 'format': 'uri'},
          <String, Object?>{kRefKey: '${kCommonTypesPrefix}DataBinding'},
          <String, Object?>{kRefKey: '${kCommonTypesPrefix}FunctionCall'},
        ]),
        reason:
            'the widened call: A2uiCall(oneOf:) members — the uri map and '
            'the two \$ref maps — must reach the property oneOf verbatim '
            '(FINDING 6 closed; order is pinned by the golden above)',
      );
    });

    test('partial required (pluralize value+other)', () {
      final Map<String, Object?> wire = SchemaAssembler().emitArgsWire(
        readFn(
          kGoldenCases.firstWhere(
            (GoldenCase g) => g.functionName == 'pluralize',
          ),
        ),
      );
      expect(wire['required'], <Object?>['value', 'other']);
    });

    test('array + items + minItems (and/or.values) — FINDING 2 pin', () {
      // The published shape (the gate): items is a BARE $ref. The emitter
      // writes the bare marker for array items; this test pins the published
      // shape verbatim.
      final Map<String, Object?> wire = SchemaAssembler().emitArgsWire(
        readFn(
          kGoldenCases.firstWhere((GoldenCase g) => g.functionName == 'and'),
        ),
      );
      expect(
        properties(wire)['values'],
        (kExpectedAndSchema['properties']! as Map<String, Object?>)['values'],
        reason:
            'FINDING 2 (resolved): the published items is the bare '
            "{'\$ref': '.../DynamicBoolean'}; the emitter keeps the union "
            'expanded nowhere inside array items',
      );
    });

    test('bare number (numeric.min/max) — FINDING 1 pin', () {
      // The published shape (the gate): {'type': 'number', 'description':},
      // produced by the shipped plainNumber codec (the D20-removed
      // type: A2uiGenScalar.number carrier's job); this test pins the
      // published shape verbatim.
      final Map<String, Object?> wire = SchemaAssembler().emitArgsWire(
        readFn(
          kGoldenCases.firstWhere(
            (GoldenCase g) => g.functionName == 'numeric',
          ),
        ),
      );
      expect(
        properties(wire)['min'],
        (kExpectedNumericSchema['properties']! as Map<String, Object?>)['min'],
        reason:
            'FINDING 1 (resolved): the published min/max are the bare '
            "{'type': 'number'}; the plain-scalar carrier fires the shape",
      );
    });
  });

  group('args-form invariants (all 14)', () {
    test(
      'no component discriminator, no weight, unevaluatedProperties false',
      () {
        for (final GoldenCase golden in kGoldenCases) {
          final SchemaAssembler emitter = SchemaAssembler();
          final Map<String, Object?> schema = emitter.emitArgs(readFn(golden));
          expect(
            properties(schema).containsKey('component'),
            isFalse,
            reason:
                '${golden.functionName}: args schemas have no component '
                'discriminator',
          );
          expect(
            properties(schema).containsKey('weight'),
            isFalse,
            reason: '${golden.functionName}: function args carry no weight',
          );
          expect(
            emitter.lastCatalogDefinitions,
            isNot(contains('Weight')),
            reason:
                '${golden.functionName}: an args emit must not record the '
                'Weight catalog definition',
          );
          expect(
            schema['unevaluatedProperties'],
            false,
            reason:
                '${golden.functionName}: every published args schema '
                'closes with unevaluatedProperties: false',
          );
        }
      },
    );
  });
}
