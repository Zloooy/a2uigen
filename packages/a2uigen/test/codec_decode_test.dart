/// S2.4 — codec decoding acceptance tests (`CodeEmitter` + the shipped codecs).
///
/// D11 (verbatim, binding): "Shipped codecs. Every value kind
/// `prop_classifier.dart` recognizes today has exactly one shipped codec
/// constant, and its wire shape is identical to today's output, pinned by the
/// goldens of S0.2. Structural enums and nested `@A2uiGenProps` classes get a
/// generated codec constant in the part file, named `<lowerCamelTypeName>Codec`.
/// The role carriers `action`, `child`, `children` and `call` keep their current
/// form; they count as shipped codecs, cannot be combined with `codec:`, and are
/// not `A2uiCodec` instances."
///
/// D8: the `raw` a codec receives is recursively unwrapped, so a codec sees
/// plain JSON-shaped data and never a `ResolvedBinding`.
/// D14: when `decode` returns null — nullable gets null; required non-nullable
/// gets its Dart default, then the codec `fallback`, then the shipped per-kind
/// fallback; if none exists it is a build error naming the field.
/// D15: a writable field with a codec writes `codec.encode(value, ctx)` through
/// `WritableBinding.set`; an `A2uiDataError` is caught and dispatched to the
/// surface as an `A2uiRendererError` obtained from `node.context`.
///
/// ## What this file adds beside the existing pins
///
/// `code_emitter_test.dart` already pins the emitted decode call for string /
/// number / boolean / stringList / enumerated / nestedProps /
/// arrayOfNestedProps / writable and the role carriers, on both routes, plus the
/// D14 chain text and the D15 closure text. This file closes the remaining gaps:
///
/// * **decode parity, executed.** For every shipped kind the test runs the
///   *actual* shipped `A2uiCodec` constant from
///   `package:a2uigen_annotation/a2uigen_annotation.dart` over a real
///   `ComponentProps` payload and compares the D14 result with the pre-S2.4 read
///   recipe (`CodeEmitter._readExpression`), evaluated against the same payload.
///   This is the behavioural form of "its wire shape is identical to today's
///   output": the generated part file calls exactly these constants, so what
///   they decode is what the app runs.
/// * the same parity for the two GENERATED codec bodies (`_emitEnumCodec` /
///   `_emitNestedPropsCodec`, transcribed here; the emission group pins their
///   text).
/// * the shipped kinds no existing pin covers: `booleanList`, the `int`
///   spelling of `number`, `dynamicValue`, and the three plain-scalar carriers.
/// * D11's name/type contract on the shipped registry.
/// * D8's recursive unwrap, executed.
/// * D15 executed against the real SDK surface: a `WritableBinding.set` that
///   rejects with an `A2uiDataError` reaches the `SurfaceModel` as an
///   `A2uiRendererError`.
/// * D14's per-kind fallback chain, and the build error for a required
///   non-nullable field that has no fallback at all.
///
/// Deterministic throughout: models are built directly (no reader), the codecs
/// are `const`, and no test depends on wall-clock or filesystem state.
library;

import 'dart:async';

import 'package:a2ui_core/a2ui_core.dart' as core;
import 'package:a2ui_flutter/a2ui_flutter.dart' as flutter;
import 'package:a2uigen/src/code_emitter.dart';
import 'package:a2uigen/src/codec_registry.dart';
import 'package:a2uigen/src/props_model.dart'
    show
        CodecRef,
        CodecRefKind,
        FunctionModel,
        PropFieldEntry,
        PropFieldKind,
        PropsModel;
import 'package:a2uigen/src/common_schema.dart' show ScalarType;
import 'package:a2uigen_annotation/a2uigen_annotation.dart' as shipped;
import 'package:flutter_test/flutter_test.dart';
import 'package:source_gen/source_gen.dart' show InvalidGenerationSourceError;

// -----------------------------------------------------------------------------
// The decode oracle
// -----------------------------------------------------------------------------

/// One parity case: the codec constant the generated code resolves a kind to,
/// the pre-S2.4 read recipe for the same kind, the wire fixtures, and (for the
/// required non-nullable shape) the shipped per-kind fallback the generated code
/// appends last.
class _DecodeCase {
  const _DecodeCase({
    required this.label,
    required this.codec,
    required this.legacy,
    required this.fixtures,
    this.kindFallback,
    this.requiredField = false,
    this.roundsToInt = false,
  });

  /// The kind's name, as the test titles spell it.
  final String label;

  /// The codec constant `CodeEmitter` resolves the kind to (D11).
  final shipped.A2uiCodec<Object?> codec;

  /// The pre-S2.4 read recipe, evaluated against the same
  /// [flutter.ComponentProps] built from the fixture map.
  final Object? Function(flutter.ComponentProps props) legacy;

  /// The wire fixtures, keyed by a human-readable name.
  final Map<String, Object?> fixtures;

  /// The shipped per-kind fallback the generated code appends last (D14) — the
  /// literal `_shippedFallback` emits for this kind.
  final Object? kindFallback;

  /// Whether the field is the required non-nullable shape (its decoded local
  /// flows through the D14 chain) or the nullable shape (the constructor
  /// argument receives the local straight).
  final bool requiredField;

  /// Whether the field's declared element type is `int` (a `List<int>` number
  /// list), so the constructor argument rounds what the shipped codec read.
  final bool roundsToInt;

  /// The value the generated constructor argument carries for [decoded].
  Object? resolved(Object? decoded) {
    Object? value = decoded;
    // The emitter types the decode local with the SHIPPED codec's type argument
    // (`numberList` is an `A2uiCodec<List<num>>` even for a `List<int>` field), so
    // a `List<int>` field's argument rounds the decoded elements.
    if (roundsToInt && value is List) {
      value = value.map((Object? item) => (item as num).round()).toList();
    }
    return requiredField
        ? d14Result(
            value,
            codecFallback: codec.fallback,
            shippedFallback: kindFallback,
          )
        : value;
  }
}

/// The D14 chain applied to a decode result: decoded value, then the codec
/// `fallback`, then the shipped per-kind fallback. (The Dart default sits ahead of
/// these; the emission group pins it by text.)
Object? d14Result(
  Object? decoded, {
  required Object? codecFallback,
  required Object? shippedFallback,
}) {
  if (decoded != null) return decoded;
  if (codecFallback != null) return codecFallback;
  return shippedFallback;
}

/// The parity matcher for one decode result.
///
/// Lists compare element by element in order (order is part of the wire
/// contract); everything else compares with `==`. The static element types
/// differ by design — the shipped `numberList` codec is an
/// `A2uiCodec<List<num>>` while the old recipe spelled a `List<int>` /
/// `List<double>` — so a plain `==` on the two lists would fail on their types;
/// elements still compare with `==`, where `1 == 1.0`.
Matcher structural(Object? value) => value is List
    ? allOf(
        isA<List<Object?>>(),
        orderedEquals(value.map((Object? element) => equals(element))),
      )
    : equals(value);

/// The plain scalar / odd-shape fixtures every scalar kind shares. Neither
/// `ComponentProps.asString`/`asNumber`/`asBoolean` nor the shipped codecs depend
/// on anything but the unwrapped value, so both halves must agree on all of them.
const Map<String, Object?> _kScalarFixtures = <String, Object?>{
  'string': 'Alpha',
  'empty string': '',
  'int': 42,
  'double': 2.5,
  'negative': -3,
  'true': true,
  'false': false,
  'absent (null)': null,
  'list': <Object?>['a', 'b'],
  'object': <String, Object?>{'a': 1},
};

/// The string-list fixtures.
const Map<String, Object?> _kStringListFixtures = <String, Object?>{
  'mixed': <Object?>['a', 'b', 1, true],
  'ordered': <Object?>['z', 'a', 'm'],
  'empty list': <Object?>[],
  'absent (null)': null,
  'not a list': 7,
  'nested list': <Object?>[
    'x',
    <Object?>['y'],
  ],
};

/// The number-list fixtures.
const Map<String, Object?> _kNumberListFixtures = <String, Object?>{
  'mixed': <Object?>[1, 2.5, 'x', null],
  'whole': <Object?>[4, 5],
  'empty list': <Object?>[],
  'absent (null)': null,
  'not a list': 7,
};

/// The boolean-list fixtures.
const Map<String, Object?> _kBooleanListFixtures = <String, Object?>{
  'mixed': <Object?>[true, false, 'x', 1],
  'all true': <Object?>[true, true],
  'empty list': <Object?>[],
  'absent (null)': null,
  'not a list': 7,
};

/// The shipped-codec parity table: one row per kind whose decode the generated
/// part file routes through a shipped constant.
///
/// The list rows use the required non-nullable shape, because that is the shape
/// whose result the props constructor consumes without a presence branch (the old
/// recipe was `base`, not `raw.value(k) == null ? null : base`); the nullable
/// shape is pinned in text by `code_emitter_test.dart`.
final List<_DecodeCase> _kDecodeCases = <_DecodeCase>[
  // ---- scalars -------------------------------------------------------------
  _DecodeCase(
    label: 'string',
    codec: shipped.string,
    // Pre-S2.4 component recipe: `raw.string('v')`.
    legacy: (flutter.ComponentProps p) => p.string('v'),
    fixtures: _kScalarFixtures,
  ),
  _DecodeCase(
    label: 'boolean',
    codec: shipped.boolean,
    // Pre-S2.4 component recipe: `raw.boolean('v')`.
    legacy: (flutter.ComponentProps p) => p.boolean('v'),
    fixtures: _kScalarFixtures,
  ),
  _DecodeCase(
    label: 'number (num)',
    codec: shipped.number,
    // Pre-S2.4 component recipe: `raw.number('v')`.
    legacy: (flutter.ComponentProps p) => p.number('v'),
    fixtures: _kScalarFixtures,
  ),
  _DecodeCase(
    label: 'number (int spelling)',
    codec: shipped.integer,
    // Pre-S2.4 component recipe for an `int` field: `raw.number('v')?.round()`.
    legacy: (flutter.ComponentProps p) => p.number('v')?.round(),
    fixtures: _kScalarFixtures,
  ),
  // ---- plain carriers (the `@A2uiGenProp(type:)` override) ------------------
  _DecodeCase(
    label: 'plain string',
    codec: shipped.plainString,
    legacy: (flutter.ComponentProps p) => p.string('v'),
    fixtures: _kScalarFixtures,
  ),
  _DecodeCase(
    label: 'plain number',
    codec: shipped.plainNumber,
    legacy: (flutter.ComponentProps p) => p.number('v'),
    fixtures: _kScalarFixtures,
  ),
  _DecodeCase(
    label: 'plain boolean',
    codec: shipped.plainBoolean,
    legacy: (flutter.ComponentProps p) => p.boolean('v'),
    fixtures: _kScalarFixtures,
  ),
  // ---- lists ---------------------------------------------------------------
  _DecodeCase(
    label: 'stringList',
    codec: shipped.stringList,
    // Pre-S2.4 component recipe: `raw.list('v').whereType<String>().toList()`.
    legacy: (flutter.ComponentProps p) =>
        p.list('v').whereType<String>().toList(),
    fixtures: _kStringListFixtures,
    kindFallback: <String>[],
    requiredField: true,
  ),
  _DecodeCase(
    label: 'numberList (num)',
    codec: shipped.numberList,
    // Pre-S2.4 component recipe: `raw.list('v').map(ComponentProps.asNumber)`
    // `.whereType<num>().toList()`.
    legacy: (flutter.ComponentProps p) => p
        .list('v')
        .map(flutter.ComponentProps.asNumber)
        .whereType<num>()
        .toList(),
    fixtures: _kNumberListFixtures,
    kindFallback: <num>[],
    requiredField: true,
  ),
  _DecodeCase(
    label: 'numberList (int spelling)',
    codec: shipped.numberList,
    // Pre-S2.4 component recipe for a `List<int>` field: the same read, then
    // `.map((num n) => n.round())`. The decode local carries the SHIPPED codec's
    // type argument (`A2uiCodec<List<num>>`) even for a `List<int>` field, so the
    // constructor argument applies the rounding the local type does not.
    legacy: (flutter.ComponentProps p) => p
        .list('v')
        .map(flutter.ComponentProps.asNumber)
        .whereType<num>()
        .map((num n) => n.round())
        .toList(),
    fixtures: _kNumberListFixtures,
    kindFallback: <num>[],
    requiredField: true,
    roundsToInt: true,
  ),
  _DecodeCase(
    label: 'booleanList',
    codec: shipped.booleanList,
    // Pre-S2.4 args recipe: `raw.list('v').whereType<bool>().toList()`;
    // `ComponentProps.list` is the same unwrap-and-default-to-empty read.
    legacy: (flutter.ComponentProps p) =>
        p.list('v').whereType<bool>().toList(),
    fixtures: _kBooleanListFixtures,
    kindFallback: <bool>[],
    requiredField: true,
  ),
  // ---- untyped carriers ----------------------------------------------------
  _DecodeCase(
    label: 'any',
    codec: shipped.any,
    // Pre-S2.4 component recipe: `raw.value('v')`.
    legacy: (flutter.ComponentProps p) => p.value('v'),
    fixtures: _kScalarFixtures,
  ),
  _DecodeCase(
    label: 'dynamicValue',
    codec: shipped.dynamicValue,
    // Pre-S2.4 args recipe: `raw['v'] as Object?`, whose value half is the same
    // unwrap `ComponentProps.value` performs.
    legacy: (flutter.ComponentProps p) => p['v'] == null ? null : p.value('v'),
    fixtures: _kScalarFixtures,
  ),
];

// -----------------------------------------------------------------------------
// The generated codecs, transcribed from the emitter
// -----------------------------------------------------------------------------

/// The `TextAlign` vocabulary the structural rows reuse: two members, the first
/// (`left`) the shipped per-kind fallback resolves to.
const List<String> _kAlignMembers = <String>['left', 'right'];
const List<String> _kAlignWires = <String>['left', 'right'];

/// The test's stand-in for the app's enum class: a `wire` field, a
/// `String toJson()`, and a `static <EnumType>? fromJson(String?)` — the
/// structural contract the reader recognises.
enum _TextAlign {
  left('left'),
  right('right');

  const _TextAlign(this.wire);

  /// The wire spelling this member encodes to and decodes from.
  final String wire;

  String toJson() => wire;

  static _TextAlign? fromJson(String? value) => switch (value) {
    'left' => _TextAlign.left,
    'right' => _TextAlign.right,
    _ => null,
  };
}

/// The generated enum codec, transcribed from `_emitEnumCodec` — the emission
/// group pins this exact text. `A2uiCodec` is an `abstract base class`, so the
/// generated class (and this stand-in) is `final ... extends`. It overrides
/// `schema`/`decode`/`encode` only, so its `fallback` stays `A2uiCodec`'s default
/// (`null`): a required field's chain must still end in the shipped per-kind
/// fallback.
final class _GeneratedTextAlignCodec extends shipped.A2uiCodec<_TextAlign> {
  const _GeneratedTextAlignCodec();

  @override
  Map<String, Object?> get schema => const <String, Object?>{
    'type': 'string',
    'enum': <Object?>[..._kAlignWires],
  };

  @override
  _TextAlign? decode(Object? raw, shipped.A2uiCodecContext ctx) =>
      _TextAlign.fromJson(shipped.A2uiCodecContext.asString(raw));

  @override
  Object? encode(_TextAlign value, shipped.A2uiCodecContext ctx) =>
      value.toJson();
}

/// The test's stand-in for the app's nested props class.
class _MetaProps {
  const _MetaProps({this.id, this.span});

  final String? id;
  final int? span;

  @override
  bool operator ==(Object other) =>
      other is _MetaProps && other.id == id && other.span == span;

  @override
  int get hashCode => Object.hash(id, span);

  @override
  String toString() => '_MetaProps(id: $id, span: $span)';
}

/// The generated nested-props codec, transcribed from `_emitNestedPropsCodec`:
/// the codec routes through the generated sub-decoder ([metaPropsFrom]) and
/// encodes each field as its own entry. No `fallback` override, as in the
/// emitted class.
final class _GeneratedMetaPropsCodec extends shipped.A2uiCodec<_MetaProps> {
  const _GeneratedMetaPropsCodec();

  @override
  Map<String, Object?> get schema => const <String, Object?>{
    'type': 'object',
    'properties': <String, Object?>{
      'id': <String, Object?>{'type': 'string'},
      'span': <String, Object?>{'type': 'number'},
    },
    'required': <Object?>[],
  };

  @override
  _MetaProps? decode(Object? raw, shipped.A2uiCodecContext ctx) =>
      _metaPropsFrom(raw);

  @override
  Object? encode(_MetaProps value, shipped.A2uiCodecContext ctx) =>
      <String, Object?>{'id': value.id, 'span': value.span};
}

/// The generated sub-decoder body (`_emitNestedDecoder`, single-nested form):
/// `unwrapDeep(value)` matches a map, the entries read through the component
/// statics; anything else is null. The emitted name is `<propsClass>From`.
_MetaProps? _metaPropsFrom(Object? value) {
  if (shipped.A2uiCodec.unwrapDeep(value)
      case final Map<Object?, Object?> map) {
    return _MetaProps(
      id: shipped.A2uiCodecContext.asString(map['id']),
      span: shipped.A2uiCodecContext.asNumber(map['span'])?.round(),
    );
  }
  return null;
}

/// The structural parity rows: the generated codecs against the pre-S2.4 recipes.
final List<_DecodeCase> _kGeneratedCases = <_DecodeCase>[
  _DecodeCase(
    label: 'generated enum codec',
    codec: const _GeneratedTextAlignCodec(),
    // Pre-S2.4 component recipe for a required non-nullable enum
    // (`_enumFallback`): `<Enum>.fromJson(raw.string('v')) ?? <Enum>.<first>`.
    legacy: (flutter.ComponentProps p) =>
        _TextAlign.fromJson(p.string('v')) ?? _TextAlign.left,
    fixtures: const <String, Object?>{
      'known member': 'left',
      'other member': 'right',
      'unknown member': 'middle',
      'wrong type': 7,
      'absent (null)': null,
      'bound wire value': core.ResolvedBinding<Object?>('right'),
    },
    kindFallback: _TextAlign.left,
    requiredField: true,
  ),
  _DecodeCase(
    label: 'generated nested-props codec',
    codec: const _GeneratedMetaPropsCodec(),
    // Pre-S2.4 component recipe: `metaPropsFrom(raw.value('v'))` — the old
    // sub-decoder read the nested map's fields with the same statics.
    legacy: (flutter.ComponentProps p) => _metaPropsFrom(p.value('v')),
    fixtures: const <String, Object?>{
      'full object': <String, Object?>{'id': 'a', 'span': 2},
      'optional absent': <String, Object?>{},
      'odd inner types': <String, Object?>{'id': 5, 'span': 'x'},
      'wrong type': 7,
      'absent (null)': null,
      'bound object': core.ResolvedBinding<Object?>(<String, Object?>{
        'id': 'b',
      }),
    },
  ),
];

/// Runs one parity case: the recipe against the payload, then the codec against
/// the same payload exactly as the generated decoder calls it (D8 unwrap, then
/// the route's context, then the D14 chain), and compares.
void _expectDecodeParity(_DecodeCase d) {
  for (final MapEntry<String, Object?> fixture in d.fixtures.entries) {
    final Map<String, Object?> raw = <String, Object?>{'v': fixture.value};
    final flutter.ComponentProps props = flutter.ComponentProps(raw);
    final Object? before = d.legacy(props);
    final Object? decoded = d.codec.decode(
      shipped.A2uiCodec.unwrapDeep(raw['v']),
      shipped.A2uiComponentCodecContext(key: 'v', props: props),
    );
    final Object? after = d.resolved(decoded);
    expect(
      after,
      structural(before),
      reason:
          'kind "${d.label}", fixture "${fixture.key}" = ${fixture.value}: '
          'the pre-S2.4 recipe read ${before.runtimeType}($before), the codec + '
          'D14 chain reads ${after.runtimeType}($after). D11 pins a shipped '
          'codec to the same output as today.',
    );
  }
}

// -----------------------------------------------------------------------------
// Model builders for the emission group
// -----------------------------------------------------------------------------

/// A component model named after [propsClassName] (`<X>Props` → component `<X>`).
PropsModel probeModel(String propsClassName, List<PropFieldEntry> fields) {
  final String component = propsClassName.substring(
    0,
    propsClassName.length - 'Props'.length,
  );
  return PropsModel(
    componentName: component,
    propsClassName: propsClassName,
    componentClassName: '${component}Component',
    componentBaseName: '\$${component}Component',
    builderName: '',
    allowedChildren: const <String>[],
    fields: fields,
  );
}

/// A props model carrying exactly one field.
PropsModel oneField(PropFieldEntry field) =>
    probeModel('CodecProbeProps', <PropFieldEntry>[field]);

/// A hand-built args model for the function route. `returnTypeDeclared: false`
/// keeps the emitted `FunctionApi` free of a `returnType:` key; the decoder half
/// is what this file reads.
FunctionModel probeArgs(List<PropFieldEntry> fields) => FunctionModel(
  functionName: 'probeValues',
  argsClassName: 'ProbeArgs',
  functionClassName: 'ProbeValuesFunction',
  functionBaseName: r'$ProbeValuesFunction',
  bodyName: 'call',
  bodyReturnType: 'void',
  returnType: core.A2uiReturnType.string,
  returnTypeDeclared: false,
  bodyReturnsVoid: true,
  fields: fields,
);

/// An args model carrying exactly one field.
FunctionModel oneArg(PropFieldEntry field) =>
    probeArgs(<PropFieldEntry>[field]);

/// A nested `@A2uiGenProps` model for the structural kinds: two optional fields,
/// matching `metaPropsFrom` above (a required inner field would add the D14 chain
/// inside the sub-decoder, which the top-level pins already cover).
PropsModel nestedModel([List<PropFieldEntry>? fields]) => PropsModel(
  componentName: 'Meta',
  propsClassName: 'MetaProps',
  componentClassName: 'MetaComponent',
  componentBaseName: r'$MetaComponent',
  builderName: '',
  fields:
      fields ??
      <PropFieldEntry>[
        PropFieldEntry(
          name: 'id',
          kind: PropFieldKind.string,
          required: false,
          nullable: true,
        ),
        PropFieldEntry(
          name: 'span',
          kind: PropFieldKind.number,
          required: false,
          nullable: true,
          isInteger: true,
        ),
      ],
);

/// A codec reference standing in for `@A2uiGenProp(codec:)` (D9 level 4).
CodecRef codecRef(String typeArgument, String runtimeExpression) => CodecRef(
  kind: CodecRefKind.userLeaf,
  schema: const <String, Object?>{'type': 'string'},
  typeArgument: typeArgument,
  runtimeExpression: runtimeExpression,
  codecClassName: 'ProbeCodec',
);

/// The exact decode block `CodeEmitter` hoists for one codec-decoded field
/// (`_codecDecodeLocalsForComponent` / `_codecDecodeLocalsForFunction`).
///
/// [type] is the local's declared type *including* the trailing `?` the emitter
/// always adds (the decode result is nullable per D14).
String decodeBlock(
  String type,
  String field,
  String codec, {
  required bool component,
}) {
  final String context = component
      ? "A2uiComponentCodecContext(key: '$field', props: raw)"
      : "A2uiFunctionCodecContext(key: '$field', args: raw, "
            'dataContext: context)';
  return '  final $type ${field}Decoded = $codec.decode(\n'
      "    A2uiCodec.unwrapDeep(raw['$field']),\n"
      '    $context,\n'
      '  );';
}

/// Asserts [source] hoists exactly one decode block for [field] through [codec]
/// (D11's "one decode call per value field") and reads the local back.
void expectDecodeCall(
  String source, {
  required String field,
  required String type,
  required String codec,
  required bool component,
}) {
  expect(
    source,
    contains(decodeBlock(type, field, codec, component: component)),
    reason:
        'field "$field" must hoist exactly the decode block S2.4 spells on the '
        '${component ? 'component' : 'function-args'} route:\n'
        '${decodeBlock(type, field, codec, component: component)}',
  );
  expect(
    RegExp('final [^=\\n]* ${RegExp.escape(field)}Decoded = ')
        .allMatches(source),
    hasLength(1),
    reason: 'exactly one decode call per value field',
  );
  expect(
    source,
    contains('$field: ${field}Decoded'),
    reason: 'the constructor argument reads the decoded local',
  );
}

/// Runs [body], requires an [InvalidGenerationSourceError], and returns it — so
/// the assertion can check what the error NAMES (the offending class/field).
InvalidGenerationSourceError expectThrows(void Function() body, String why) {
  Object? thrown;
  try {
    body();
  } on Object catch (error) {
    thrown = error;
  }
  expect(
    thrown,
    isA<InvalidGenerationSourceError>(),
    reason: '$why: expected an InvalidGenerationSourceError, got $thrown',
  );
  return thrown! as InvalidGenerationSourceError;
}

/// The generated `onWrite<Pascal>` closure argument for [field] (D15), taken
/// from [source] — everything from the closure's parameter list to the end of
/// its statement.
String onWriteClosure(String source, String field) {
  final String pascal = '${field[0].toUpperCase()}${field.substring(1)}';
  final RegExpMatch? match = RegExp('onWrite$pascal: (.*value.*)')
      .firstMatch(source);
  expect(
    match,
    isNotNull,
    reason: 'a writable field must emit its onWrite closure:\n$source',
  );
  return match![1]!;
}

/// The generated constructor argument expression for [field] (its D14 chain).
String fieldValue(String source, String field) {
  final RegExpMatch? match = RegExp(
    '^ +${RegExp.escape(field)}: (${RegExp.escape(field)}Decoded.*),\$',
    multiLine: true,
  ).firstMatch(source);
  expect(
    match,
    isNotNull,
    reason: 'the decoder must pass "$field" from its decoded local:\n$source',
  );
  return match![1]!;
}

void main() {
  final CodeEmitter emitter = CodeEmitter();

  // ===========================================================================
  // D11 — the shipped codec registry
  // ===========================================================================

  group('S2.4 D11 — every value kind has exactly one shipped codec constant', () {
    test('the shipped registry names one codec per recognized Dart type key', () {
      // D10: the key is the declared type with nullability removed; the three
      // list spellings share the leaf codec.
      const Map<String, String> expected = <String, String>{
        'String': 'string',
        'bool': 'boolean',
        'int': 'integer',
        'num': 'number',
        'double': 'number',
        'List<String>': 'stringList',
        'List<num>': 'numberList',
        'List<int>': 'numberList',
        'List<double>': 'numberList',
        'List<bool>': 'booleanList',
        'Object': 'dynamicValue',
        'Object?': 'any',
      };
      for (final MapEntry<String, String> entry in expected.entries) {
        expect(
          CodecRegistry.shippedCodecNameForTypeKey(entry.key),
          entry.value,
          reason: 'type key "${entry.key}" resolves to exactly one codec',
        );
      }
      // An unregistered key resolves to no shipped codec at all, so the caller
      // falls through to the generated-constant or provided-ref route.
      expect(
        CodecRegistry.shippedCodecNameForTypeKey('Duration'),
        isNull,
        reason: 'a type with no shipped codec must not silently resolve',
      );
    });

    test('the plain-scalar carriers resolve to the plain shipped codecs', () {
      expect(CodecRegistry.shippedPlainCodecName('string'), 'plainString');
      expect(CodecRegistry.shippedPlainCodecName('number'), 'plainNumber');
      expect(CodecRegistry.shippedPlainCodecName('boolean'), 'plainBoolean');
      expect(CodecRegistry.shippedPlainCodecName('integer'), 'plainNumber');
      expect(CodecRegistry.shippedPlainCodecName('unknown'), isNull);
    });

    test('every named codec constant exists with the pinned type argument', () {
      // Compile pins: a renamed or retyped shipped constant breaks here, which is
      // what keeps the emitter's bare names (`string`, `numberList`, …) honest.
      expect(shipped.string, isA<shipped.A2uiCodec<String>>());
      expect(shipped.boolean, isA<shipped.A2uiCodec<bool>>());
      expect(shipped.integer, isA<shipped.A2uiCodec<int>>());
      expect(shipped.number, isA<shipped.A2uiCodec<num>>());
      expect(shipped.stringList, isA<shipped.A2uiCodec<List<String>>>());
      expect(shipped.numberList, isA<shipped.A2uiCodec<List<num>>>());
      expect(shipped.booleanList, isA<shipped.A2uiCodec<List<bool>>>());
      expect(shipped.any, isA<shipped.A2uiCodec<Object?>>());
      expect(shipped.dynamicValue, isA<shipped.A2uiCodec<Object?>>());
      expect(shipped.plainString, isA<shipped.A2uiCodec<String>>());
      expect(shipped.plainNumber, isA<shipped.A2uiCodec<num>>());
      expect(shipped.plainBoolean, isA<shipped.A2uiCodec<bool>>());
    });

    test('the generated codec name is <lowerCamelTypeName>Codec', () {
      expect(CodecRegistry.generatedCodecName('TextAlign'), 'textAlignCodec');
      expect(
        CodecRegistry.generatedCodecName('MetaProps'),
        'metaPropsCodec',
        reason: 'a nested props class is named after ITS OWN class name',
      );
      expect(CodecRegistry.generatedCodecName(''), 'codec');
    });

    test('the role carriers are not codec kinds', () {
      for (final PropFieldKind kind in <PropFieldKind>[
        PropFieldKind.action,
        PropFieldKind.child,
        PropFieldKind.childList,
      ]) {
        expect(
          CodecRegistry.isRoleCarrierKind(kind),
          isTrue,
          reason: '$kind keeps its current form and is not an A2uiCodec',
        );
      }
      for (final PropFieldKind kind in <PropFieldKind>[
        PropFieldKind.string,
        PropFieldKind.booleanList,
        PropFieldKind.enumerated,
        PropFieldKind.nestedProps,
        PropFieldKind.arrayOfNestedProps,
        PropFieldKind.writable,
      ]) {
        expect(
          CodecRegistry.isRoleCarrierKind(kind),
          isFalse,
          reason: '$kind is a value kind and decodes through a codec',
        );
      }
    });
  });

  // ===========================================================================
  // D11 — decode parity, executed
  // ===========================================================================

  group('S2.4 — a codec decodes the same fixtures as the recipe it replaced', () {
    for (final _DecodeCase d in _kDecodeCases) {
      test(
        '${d.label} decodes to the same result as the recipe it replaced',
        () => _expectDecodeParity(d),
      );
    }

    test('the shipped constants declare no fallback, so the chain needs the '
        'shipped per-kind rung', () {
      // `_emitCodecConstantsForModel` never overrides `fallback` and none of the
      // shipped constants does either: `?? <codec>.fallback` in the generated
      // code is always null, so D14's LAST rung (the shipped per-kind fallback)
      // is the one that makes a required field safe.
      for (final shipped.A2uiCodec<Object?> codec
          in <shipped.A2uiCodec<Object?>>[
            shipped.string,
            shipped.boolean,
            shipped.integer,
            shipped.number,
            shipped.stringList,
            shipped.numberList,
            shipped.booleanList,
            shipped.any,
            shipped.dynamicValue,
            shipped.plainString,
            shipped.plainNumber,
            shipped.plainBoolean,
            const _GeneratedTextAlignCodec(),
            const _GeneratedMetaPropsCodec(),
          ]) {
        expect(codec.fallback, isNull);
      }
    });

    test('the generated enum codec writes the member back as its wire value', () {
      // D15 / A2UIGEN_ISSUE #4: the data model holds the wire STRING, never the
      // enum object.
      final flutter.ComponentProps props = flutter.ComponentProps(
        <String, Object?>{'align': 'left'},
      );
      expect(
        const _GeneratedTextAlignCodec().encode(
          _TextAlign.right,
          shipped.A2uiComponentCodecContext(key: 'align', props: props),
        ),
        'right',
      );
    });
  });

  group('S2.4 — the generated codecs decode the same fixtures as the recipes '
      'they replaced', () {
    for (final _DecodeCase d in _kGeneratedCases) {
      test(
        '${d.label} decodes to the same result as the recipe it replaced',
        () => _expectDecodeParity(d),
      );
    }

    test(
      'the nested codec routes through the sub-decoder for the same value',
      () {
        // `_emitNestedPropsCodec` emits `decode(...) => metaPropsFrom(raw)`, so the
        // codec and the standalone sub-decoder cannot disagree.
        const Map<String, Object?> map = <String, Object?>{
          'id': 'a',
          'span': 2,
        };
        final flutter.ComponentProps props = flutter.ComponentProps(
          <String, Object?>{'meta': map},
        );
        expect(
          const _GeneratedMetaPropsCodec().decode(
            map,
            shipped.A2uiComponentCodecContext(key: 'meta', props: props),
          ),
          _metaPropsFrom(map),
        );
      },
    );
  });

  // ===========================================================================
  // D8 — the raw value is recursively unwrapped
  // ===========================================================================

  group('S2.4 D8 — a codec sees plain JSON-shaped data, never a binding', () {
    test('unwrapDeep collapses a binding chain to the plain value', () {
      final core.ResolvedBinding<Object?> bound = core.ResolvedBinding<Object?>(
        core.ResolvedBinding<Object?>('deep'),
      );
      expect(
        shipped.A2uiCodec.unwrapDeep(bound),
        'deep',
        reason:
            'D8: the raw a codec receives is recursively unwrapped, so a '
            'multi-level binding still decodes (one level is all '
            'ComponentProps.unwrap strips)',
      );
    });

    test('unwrapDeep unwraps into list elements and map values', () {
      final Map<String, Object?> bound = <String, Object?>{
        'items': <Object?>[
          core.ResolvedBinding<Object?>('a'),
          'b',
          <String, Object?>{'nested': core.ResolvedBinding<Object?>(7)},
        ],
      };
      expect(
        shipped.A2uiCodec.unwrapDeep(bound),
        <String, Object?>{
          'items': <Object?>[
            'a',
            'b',
            <String, Object?>{'nested': 7},
          ],
        },
        reason: 'a codec must never see a ResolvedBinding anywhere in the tree',
      );
    });

    test('a binding-wrapped scalar decodes to the scalar the recipe read', () {
      final flutter.ComponentProps props = flutter.ComponentProps(
        <String, Object?>{'v': core.ResolvedBinding<Object?>('bound')},
      );
      final Object? decoded = shipped.string.decode(
        shipped.A2uiCodec.unwrapDeep(props['v']),
        shipped.A2uiComponentCodecContext(key: 'v', props: props),
      );
      expect(
        decoded,
        props.string('v'),
        reason:
            'a single-level binding is where the old recipe and the codec '
            'already agreed; S2.4 must not regress it',
      );
      expect(decoded, 'bound');
    });

    test('a binding nested inside a list still decodes', () {
      // The old `raw.list(k).whereType<String>()` dropped a bound element (it is
      // not a `String`); `unwrapDeep` strips it first, and the list rows above
      // pin that both halves keep dropping it. This pins the unwrap itself.
      final List<Object?> bound = <Object?>[
        core.ResolvedBinding<Object?>('a'),
        'b',
      ];
      expect(shipped.A2uiCodec.unwrapDeep(bound), <Object?>['a', 'b']);
      expect(
        shipped.stringList.decode(
          shipped.A2uiCodec.unwrapDeep(bound),
          shipped.A2uiComponentCodecContext(
            key: 'v',
            props: flutter.ComponentProps(<String, Object?>{'v': bound}),
          ),
        ),
        <String>['a', 'b'],
        reason: 'D8: the codec receives plain data, so a bound element decodes',
      );
    });

    test('plain JSON-shaped values pass through unwrapDeep unchanged', () {
      for (final Object? value in <Object?>[
        'plain',
        42,
        2.5,
        true,
        null,
        <Object?>['a', 1],
        <String, Object?>{'a': 1},
      ]) {
        expect(shipped.A2uiCodec.unwrapDeep(value), structural(value));
      }
    });
  });

  // ===========================================================================
  // The generated decode call — the kinds the existing recipe pins omit
  // ===========================================================================

  group('S2.4 — one decode call for the shipped kinds the recipe pins omit', () {
    test('booleanList decodes through the shipped booleanList codec', () {
      final PropFieldEntry field = PropFieldEntry(
        name: 'flags',
        kind: PropFieldKind.booleanList,
        required: false,
        nullable: true,
      );
      expectDecodeCall(
        emitter.emitComponent(oneField(field)),
        field: 'flags',
        type: 'List<bool>?',
        codec: 'booleanList',
        component: true,
      );
      expectDecodeCall(
        emitter.emitFunction(oneArg(field)),
        field: 'flags',
        type: 'List<bool>?',
        codec: 'booleanList',
        component: false,
      );
    });

    test(
      'the int spelling of number decodes through the shipped integer codec',
      () {
        final PropFieldEntry field = PropFieldEntry(
          name: 'count',
          kind: PropFieldKind.number,
          required: false,
          nullable: true,
          isInteger: true,
          scalar: ScalarType.number,
        );
        expectDecodeCall(
          emitter.emitComponent(oneField(field)),
          field: 'count',
          type: 'int?',
          codec: 'integer',
          component: true,
        );
        expectDecodeCall(
          emitter.emitFunction(oneArg(field)),
          field: 'count',
          type: 'int?',
          codec: 'integer',
          component: false,
        );
      },
    );

    test('the plain string carrier decodes through plainString', () {
      final PropFieldEntry field = PropFieldEntry(
        name: 'label',
        kind: PropFieldKind.string,
        required: false,
        nullable: true,
        plainType: 'string',
        scalar: ScalarType.string,
      );
      expectDecodeCall(
        emitter.emitComponent(oneField(field)),
        field: 'label',
        type: 'String?',
        codec: 'plainString',
        component: true,
      );
      expectDecodeCall(
        emitter.emitFunction(oneArg(field)),
        field: 'label',
        type: 'String?',
        codec: 'plainString',
        component: false,
      );
    });

    test('the plain number carrier decodes through plainNumber', () {
      final PropFieldEntry field = PropFieldEntry(
        name: 'amount',
        kind: PropFieldKind.number,
        required: false,
        nullable: true,
        plainType: 'number',
        scalar: ScalarType.number,
      );
      expectDecodeCall(
        emitter.emitComponent(oneField(field)),
        field: 'amount',
        type: 'num?',
        codec: 'plainNumber',
        component: true,
      );
      expectDecodeCall(
        emitter.emitFunction(oneArg(field)),
        field: 'amount',
        type: 'num?',
        codec: 'plainNumber',
        component: false,
      );
    });

    test('the plain boolean carrier decodes through plainBoolean', () {
      final PropFieldEntry field = PropFieldEntry(
        name: 'flag',
        kind: PropFieldKind.boolean,
        required: false,
        nullable: true,
        plainType: 'boolean',
        scalar: ScalarType.boolean,
      );
      expectDecodeCall(
        emitter.emitComponent(oneField(field)),
        field: 'flag',
        type: 'bool?',
        codec: 'plainBoolean',
        component: true,
      );
      expectDecodeCall(
        emitter.emitFunction(oneArg(field)),
        field: 'flag',
        type: 'bool?',
        codec: 'plainBoolean',
        component: false,
      );
    });

    test('dynamicValue decodes through the shipped dynamicValue codec', () {
      final PropFieldEntry field = PropFieldEntry(
        name: 'value',
        kind: PropFieldKind.dynamicValue,
        required: false,
        nullable: true,
      );
      expectDecodeCall(
        emitter.emitComponent(oneField(field)),
        field: 'value',
        type: 'Object?',
        codec: 'dynamicValue',
        component: true,
      );
      expectDecodeCall(
        emitter.emitFunction(oneArg(field)),
        field: 'value',
        type: 'Object?',
        codec: 'dynamicValue',
        component: false,
      );
    });

    test('a structural enum emits its generated codec constant and decodes '
        'through it on both routes', () {
      final PropFieldEntry field = PropFieldEntry(
        name: 'align',
        kind: PropFieldKind.enumerated,
        required: false,
        nullable: true,
        enumTypeName: 'TextAlign',
        enumWireValues: _kAlignWires,
        enumMemberNames: _kAlignMembers,
      );
      const String declaration =
          'const A2uiCodec<TextAlign> textAlignCodec = _TextAlignCodec();';
      const String handWrittenDecode =
          'TextAlign? decode(Object? raw, A2uiCodecContext ctx) =>\n'
          '      TextAlign.fromJson(A2uiCodecContext.asString(raw));';
      const String writeBack =
          'Object? encode(TextAlign value, A2uiCodecContext ctx) => '
          'value.toJson();';

      final Map<bool, String> routes = <bool, String>{
        true: emitter.emitComponent(oneField(field)),
        false: emitter.emitFunction(oneArg(field)),
      };
      for (final MapEntry<bool, String> route in routes.entries) {
        final String source = route.value;
        expect(source, contains(declaration));
        expect(
          source,
          contains(handWrittenDecode),
          reason:
              'the enum class keeps its hand-written fromJson; the '
              'generated codec calls it',
        );
        expect(source, contains(writeBack));
        expectDecodeCall(
          source,
          field: 'align',
          type: 'TextAlign?',
          codec: 'textAlignCodec',
          component: route.key,
        );
        expect(
          source,
          isNot(contains("TextAlign.fromJson(raw['align']")),
          reason: 'the pre-S2.4 inline recipe must not return',
        );
      }
    });

    test('a nested props class emits its generated codec constant and decodes '
        'through it on both routes', () {
      final PropFieldEntry field = PropFieldEntry(
        name: 'meta',
        kind: PropFieldKind.nestedProps,
        required: false,
        nullable: true,
        nested: nestedModel(),
      );
      const String declaration =
          'const A2uiCodec<MetaProps> metaPropsCodec = _MetaPropsCodec();';
      final Map<bool, String> routes = <bool, String>{
        true: emitter.emitComponent(oneField(field)),
        false: emitter.emitFunction(oneArg(field)),
      };
      for (final MapEntry<bool, String> route in routes.entries) {
        final String source = route.value;
        expect(
          source,
          contains(declaration),
          reason: 'D11: the nested class name drives the codec name',
        );
        expect(
          source,
          contains(
            'MetaProps? decode(Object? raw, A2uiCodecContext ctx) => '
            'metaPropsFrom(raw);',
          ),
          reason: 'the nested codec routes through the generated sub-decoder',
        );
        expect(source, contains('MetaProps? metaPropsFrom(Object? value)'));
        expectDecodeCall(
          source,
          field: 'meta',
          type: 'MetaProps?',
          codec: 'metaPropsCodec',
          component: route.key,
        );
      }
    });

    test(
      'a writable field on an args class is a build error naming the field',
      () {
        // The writer needs the node's resolved props (and the builder), which a
        // function's raw args map does not have: the emitter rejects the shape
        // rather than emitting a decode the route cannot write.
        final PropFieldEntry field = PropFieldEntry(
          name: 'query',
          kind: PropFieldKind.writable,
          required: false,
          nullable: true,
          scalar: ScalarType.string,
        );
        final InvalidGenerationSourceError error = expectThrows(
          () => emitter.emitFunction(oneArg(field)),
          'the args route rejects a writable field',
        );
        expect(
          error.message,
          allOf(
            contains('"query"'),
            contains('"ProbeArgs"'),
            contains('writable'),
          ),
          reason:
              'the build error names the offending field and its args class:\n'
              '${error.message}',
        );
        // The component route accepts the same field and decodes it.
        expectDecodeCall(
          emitter.emitComponent(oneField(field)),
          field: 'query',
          type: 'String?',
          codec: 'string',
          component: true,
        );
      },
    );

    test('a field-level codec (D9 level 4) overrides the shipped constant in '
        'the decode call', () {
      // The field codec's type argument must equal the field's D10 type key
      // (`CodecRegistry.typeKeyOfField`), so a `List<String>` field carries a
      // `List<String>` codec.
      final PropFieldEntry field = PropFieldEntry(
        name: 'tags',
        kind: PropFieldKind.stringList,
        required: false,
        nullable: true,
        codec: codecRef('List<String>', 'myStringListCodec'),
      );
      expect(
        emitter.emitComponent(oneField(field)),
        contains(
          decodeBlock(
            'List<String>?',
            'tags',
            'myStringListCodec',
            component: true,
          ),
        ),
        reason:
            'a field codec that matches the whole property type wins (D9 '
            'level 4), and the generated code references its runtime expression',
      );
      expect(
        emitter.emitFunction(oneArg(field)),
        contains(
          decodeBlock(
            'List<String>?',
            'tags',
            'myStringListCodec',
            component: false,
          ),
        ),
        reason: 'the args route resolves the same level-4 codec',
      );
      // The scalar spelling: a `String` field carrying a `String` codec.
      final PropFieldEntry scalar = PropFieldEntry(
        name: 'title',
        kind: PropFieldKind.string,
        required: false,
        nullable: true,
        codec: codecRef('String', 'myStringCodec'),
      );
      expect(
        emitter.emitComponent(oneField(scalar)),
        contains(
          decodeBlock('String?', 'title', 'myStringCodec', component: true),
        ),
        reason: 'a scalar field codec replaces the shipped `string` constant',
      );
      expect(
        emitter.emitFunction(oneArg(scalar)),
        contains(
          decodeBlock('String?', 'title', 'myStringCodec', component: false),
        ),
        reason: 'the args route resolves the same level-4 codec',
      );
    });
  });

  // ===========================================================================
  // D15 — a rejected write reaches the surface as an A2uiRendererError
  // ===========================================================================

  group('S2.4 D15 — an A2uiDataError from a write reaches the surface as an '
      'A2uiRendererError', () {
    test('the generated onWrite closure encodes through the codec, catches '
        'A2uiDataError, and dispatches on node.context!.surface', () {
      final PropFieldEntry field = PropFieldEntry(
        name: 'query',
        kind: PropFieldKind.writable,
        required: false,
        nullable: true,
        scalar: ScalarType.string,
      );
      final String source = emitter.emitComponent(oneField(field));
      // The whole closure, in order: the writer guard, the null-guarded codec
      // encode, the catch, and the dispatch — the statement sequence the runtime
      // half of this group then executes against the real SDK.
      expect(
        source,
        contains(
          "onWriteQuery: raw.writable('query') == null ? null : "
          '(String? value) { try { '
          "raw.writable('query')!.set("
          'value == null ? null : string.encode(value, '
          "A2uiComponentCodecContext(key: 'query', props: raw))); } "
          'on A2uiDataError catch (error) { node.context!.surface.dispatchError( '
          'A2uiRendererError( code: error.code, '
          'surfaceId: node.context!.surface.id, '
          'message: error.message, '
          'path: error.path, '
          '), ); } },',
        ),
        reason:
            'a rejected write becomes an A2uiRendererError built from the '
            "A2uiDataError and dispatched on the node's surface, and a null "
            'value is written as null instead of being handed to `encode` (D15)',
      );
      expect(
        source,
        contains(
          'CodecProbeProps codecProbePropsFrom(ComponentProps raw, '
          'ComponentNode<ComponentImplementation> node)',
        ),
        reason: 'the dispatch reaches the surface through the decoder\'s node',
      );
    });

    test('a writable over an enum writes the member back as its WIRE VALUE', () {
      // A2UIGEN_ISSUE #4: the data model holds the wire STRING, never the enum
      // object — so the closure encodes through the GENERATED enum codec, and the
      // closure's parameter is the enum type the builder hands it.
      final String source = emitter.emitComponent(
        oneField(
          PropFieldEntry(
            name: 'side',
            kind: PropFieldKind.writable,
            required: false,
            nullable: true,
            scalar: ScalarType.string,
            enumTypeName: 'TextAlign',
            enumWireValues: _kAlignWires,
            enumMemberNames: _kAlignMembers,
          ),
        ),
      );
      final String closure = onWriteClosure(source, 'side');
      expect(
        closure,
        contains('(TextAlign? value)'),
        reason: 'the writer takes the enum value the two-way builder exposes',
      );
      expect(
        closure,
        // A null is written as null; only a non-null value reaches `encode`
        // (the next test owns that null-safety criterion — this one pins the
        // ROUTE through the generated enum codec).
        contains('value == null ? null : textAlignCodec.encode(value'),
        reason:
            'the member is encoded through the generated enum codec, whose '
            'encode returns `value.toJson()` — the wire string',
      );
      expect(
        closure,
        contains("A2uiComponentCodecContext(key: 'side', props: raw))"),
        reason: 'the encode carries the field\'s component codec context',
      );
      expect(
        closure,
        isNot(contains('.set(value)')),
        reason: 'the enum OBJECT must never reach the data model',
      );
      expect(closure, contains('on A2uiDataError catch (error)'));
      expect(closure, contains('node.context!.surface.dispatchError('));
    });

    test('a nullable write-back guards the null BEFORE encoding, or the emitted '
        'part will not compile', () {
      // The two-way builder's parameter is the field's DECLARED Dart type, which
      // for a nullable writable is `(String? value)` / `(TextAlign? value)`, while
      // the codec it writes through is `A2uiCodec<String>` / `A2uiCodec<TextAlign>`
      // whose `encode` takes a NON-NULL value. Handing the bare parameter to
      // `encode` is a static error in the GENERATED part — and the example has
      // exactly this shape three times over (`TextField.value`, `CheckBox.value`,
      // `DurationPicker.value`), so both the goldens and the example build depend
      // on the emitted closure. Guarding (`value == null ? null : …`) is required,
      // not just forcing: `encode` returns `Object?`, so a `value!` would compile
      // and then throw on a null write instead of clearing the path.
      final Map<String, String> codecs = <String, String>{
        'query': 'string',
        'side': 'textAlignCodec',
      };
      final Map<String, PropFieldEntry> nullable = <String, PropFieldEntry>{
        'query': PropFieldEntry(
          name: 'query',
          kind: PropFieldKind.writable,
          required: false,
          nullable: true,
          scalar: ScalarType.string,
        ),
        'side': PropFieldEntry(
          name: 'side',
          kind: PropFieldKind.writable,
          required: false,
          nullable: true,
          scalar: ScalarType.string,
          enumTypeName: 'TextAlign',
          enumWireValues: _kAlignWires,
          enumMemberNames: _kAlignMembers,
        ),
      };
      for (final MapEntry<String, PropFieldEntry> entry in nullable.entries) {
        final String closure = onWriteClosure(
          emitter.emitComponent(oneField(entry.value)),
          entry.key,
        );
        final String codec = codecs[entry.key]!;
        expect(
          closure,
          contains('.set(value == null ? null : $codec.encode(value, '),
          reason:
              'a null must reach the data model as null and only a non-null '
              'value may be encoded (D15):\n    $closure',
        );
        expect(
          closure,
          isNot(contains('.set($codec.encode(value, ')),
          reason:
              'the bare nullable parameter must never be handed to an '
              '`encode` whose parameter is non-nullable:\n    $closure',
        );
      }
      // The control: a NON-nullable writable needs nothing — the parameter is
      // already the codec's argument type.
      final String plain = onWriteClosure(
        emitter.emitComponent(
          oneField(
            PropFieldEntry(
              name: 'query',
              kind: PropFieldKind.writable,
              required: true,
              nullable: false,
              scalar: ScalarType.string,
            ),
          ),
        ),
        'query',
      );
      expect(
        plain,
        contains('(String value) { try { '),
        reason: 'the non-nullable closure takes the plain declared type',
      );
      expect(
        plain,
        contains('.set(string.encode(value, '),
        reason: 'a non-nullable writable encodes the value directly',
      );
      expect(
        plain,
        isNot(contains('value == null')),
        reason: 'there is no null to guard on a non-nullable writable',
      );
    });

    test('executing the generated statement sequence delivers the error on the '
        'real surface', () async {
      // The surface the generated closure resolves through
      // `node.context!.surface` is a real `SurfaceModel`; only the node hop is
      // replaced by the surface itself, so everything past `set` is the SDK's own
      // path (dispatchError → microtask → onError).
      final core.SurfaceModel<core.ComponentApi> surface =
          core.SurfaceModel<core.ComponentApi>('surface-d15');
      addTearDown(surface.dispose);
      final List<core.A2uiRendererError> received = <core.A2uiRendererError>[];
      final core.Subscription subscription = surface.onError.subscribe(
        (core.A2uiRendererError error) => received.add(error),
      );
      addTearDown(subscription.unsubscribe);

      // A genuine data-model rejection: `DataModel.set` refuses a write whose
      // parent resolved to a primitive, with an `A2uiDataError` that names the
      // path — exactly what a `WritableBinding.set` throws on a rejected write.
      surface.dataModel.set('/blocked', 'primitive');
      final core.WritableBinding<Object?> binding =
          core.WritableBinding<Object?>(
            'old',
            (Object? value) => surface.dataModel.set('/blocked/query', value),
            '/blocked/query',
          );
      final flutter.ComponentProps raw = flutter.ComponentProps(
        <String, Object?>{'query': binding},
      );

      // The generated closure body, transcribed — the shape D15 emits.
      // `A2uiCodec<T>.encode` takes a NON-NULL `T` while the builder's parameter
      // for a nullable writable is `String?`, so a null is written as null and only
      // a non-null value is encoded (handing the bare `String?` to `encode` is a
      // static error in the generated part — see the closure-shape test above).
      final void Function(String?)? onWrite = raw.writable('query') == null
          ? null
          : (String? value) {
              try {
                raw
                    .writable('query')!
                    .set(
                      value == null
                          ? null
                          : shipped.string.encode(
                              value,
                              shipped.A2uiComponentCodecContext(
                                key: 'query',
                                props: raw,
                              ),
                            ),
                    );
              } on core.A2uiDataError catch (error) {
                unawaited(
                  surface.dispatchError(
                    core.A2uiRendererError(
                      code: error.code,
                      surfaceId: surface.id,
                      message: error.message,
                      path: error.path,
                    ),
                  ),
                );
              }
            };

      expect(onWrite, isNotNull, reason: 'a bound key yields a writer');
      onWrite!('new value');

      // `dispatchError` emits in a microtask; a timer turn drains it.
      await Future<void>.delayed(Duration.zero);

      expect(
        received,
        hasLength(1),
        reason: 'the rejected write surfaced exactly one renderer error',
      );
      final core.A2uiRendererError error = received.single;
      expect(error.code, 'DATA_ERROR');
      expect(error.surfaceId, 'surface-d15');
      expect(error.message, contains('/blocked/query'));
      expect(error.path, '/blocked/query');
    });

    test('a successful write dispatches nothing on the surface', () async {
      final core.SurfaceModel<core.ComponentApi> surface =
          core.SurfaceModel<core.ComponentApi>('surface-ok');
      addTearDown(surface.dispose);
      final List<core.A2uiRendererError> received = <core.A2uiRendererError>[];
      final core.Subscription subscription = surface.onError.subscribe(
        (core.A2uiRendererError error) => received.add(error),
      );
      addTearDown(subscription.unsubscribe);

      final core.WritableBinding<Object?> binding =
          core.WritableBinding<Object?>(
            'old',
            (Object? value) => surface.dataModel.set('/query', value),
            '/query',
          );
      final flutter.ComponentProps raw = flutter.ComponentProps(
        <String, Object?>{'query': binding},
      );
      // The generated write: `raw.writable(key)!.set(codec.encode(value, ctx))`.
      raw
          .writable('query')!
          .set(
            shipped.string.encode(
              'typed',
              shipped.A2uiComponentCodecContext(key: 'query', props: raw),
            ),
          );

      await Future<void>.delayed(Duration.zero);
      expect(
        received,
        isEmpty,
        reason: 'only an A2uiDataError from the write reaches the surface',
      );
      expect(surface.dataModel.get('/query'), 'typed');

      // The null branch of the generated guard: a cleared value is written as
      // plain null and never reaches `encode`, so nothing throws and nothing
      // reaches the surface.
      final void Function(String?)? onWrite = raw.writable('query') == null
          ? null
          : (String? value) {
              try {
                raw
                    .writable('query')!
                    .set(
                      value == null
                          ? null
                          : shipped.string.encode(
                              value,
                              shipped.A2uiComponentCodecContext(
                                key: 'query',
                                props: raw,
                              ),
                            ),
                    );
              } on core.A2uiDataError catch (error) {
                unawaited(
                  surface.dispatchError(
                    core.A2uiRendererError(
                      code: error.code,
                      surfaceId: surface.id,
                      message: error.message,
                      path: error.path,
                    ),
                  ),
                );
              }
            };
      onWrite!(null);

      await Future<void>.delayed(Duration.zero);
      expect(
        surface.dataModel.get('/query'),
        isNull,
        reason: 'a null write clears the path rather than encoding null',
      );
      expect(
        received,
        isEmpty,
        reason: 'a cleared write is not an error: nothing is dispatched',
      );
    });

    test('a key with no writer path yields no closure at all', () {
      // The generated `raw.writable(key) == null ? null : ...` guard: an
      // unbound literal cannot be written, so no closure and no dispatch.
      final flutter.ComponentProps raw = flutter.ComponentProps(
        <String, Object?>{'query': 'literal'},
      );
      expect(raw.writable('query'), isNull);
    });
  });

  // ===========================================================================
  // D14 — the fallback chain, and the build error when there is none
  // ===========================================================================

  group('S2.4 D14 — a required non-nullable field resolves through the '
      'fallback chain or fails the build', () {
    test('the kinds with a shipped per-kind fallback resolve through it', () {
      // Every control here is required AND non-nullable with no Dart default, so
      // the chain's last rung must be the shipped per-kind fallback — and the
      // build must NOT fail.
      final Map<String, PropFieldEntry> controls = <String, PropFieldEntry>{
        'string': PropFieldEntry(
          name: 'title',
          kind: PropFieldKind.string,
          required: true,
          nullable: false,
          scalar: ScalarType.string,
        ),
        'number': PropFieldEntry(
          name: 'amount',
          kind: PropFieldKind.number,
          required: true,
          nullable: false,
          scalar: ScalarType.number,
        ),
        'integer': PropFieldEntry(
          name: 'count',
          kind: PropFieldKind.number,
          required: true,
          nullable: false,
          isInteger: true,
          scalar: ScalarType.number,
        ),
        'boolean': PropFieldEntry(
          name: 'visible',
          kind: PropFieldKind.boolean,
          required: true,
          nullable: false,
          scalar: ScalarType.boolean,
        ),
        'stringList': PropFieldEntry(
          name: 'tags',
          kind: PropFieldKind.stringList,
          required: true,
          nullable: false,
        ),
        'numberList': PropFieldEntry(
          name: 'values',
          kind: PropFieldKind.numberList,
          required: true,
          nullable: false,
        ),
        'booleanList': PropFieldEntry(
          name: 'flags',
          kind: PropFieldKind.booleanList,
          required: true,
          nullable: false,
        ),
        'writable scalar': PropFieldEntry(
          name: 'query',
          kind: PropFieldKind.writable,
          required: true,
          nullable: false,
          scalar: ScalarType.string,
        ),
        'enumerated': PropFieldEntry(
          name: 'align',
          kind: PropFieldKind.enumerated,
          required: true,
          nullable: false,
          enumTypeName: 'TextAlign',
          enumWireValues: _kAlignWires,
          enumMemberNames: _kAlignMembers,
        ),
        'writable enum': PropFieldEntry(
          name: 'range',
          kind: PropFieldKind.writable,
          required: true,
          nullable: false,
          scalar: ScalarType.string,
          enumTypeName: 'TextAlign',
          enumWireValues: _kAlignWires,
          enumMemberNames: _kAlignMembers,
        ),
        'arrayOfNestedProps': PropFieldEntry(
          name: 'metas',
          kind: PropFieldKind.arrayOfNestedProps,
          required: true,
          nullable: false,
          nested: nestedModel(),
        ),
      };

      // D14 (as implemented): the chain is the Dart default, then a USER codec's
      // `.fallback` (only a level-4 codec can carry one we cannot prove null), then
      // the shipped per-kind fallback. A generated enum/nested codec's `.fallback`
      // and a shipped constant's `.fallback` are provably null, so they are NOT
      // counted as rungs — appending them would mask the missing-fallback error.
      final Map<String, String> chains = <String, String>{
        'string': "titleDecoded ?? ''",
        'number': 'amountDecoded ?? 0',
        'integer': 'countDecoded ?? 0',
        'boolean': 'visibleDecoded ?? false',
        'stringList': 'tagsDecoded ?? <String>[]',
        'numberList': 'valuesDecoded ?? <num>[]',
        'booleanList': 'flagsDecoded ?? <bool>[]',
        'writable scalar': "queryDecoded ?? ''",
        'enumerated': 'alignDecoded ?? TextAlign.left',
        'writable enum': 'rangeDecoded ?? TextAlign.left',
        'arrayOfNestedProps': 'metasDecoded ?? <MetaProps>[]',
      };

      for (final MapEntry<String, PropFieldEntry> control in controls.entries) {
        final String label =
            '${control.key} (${control.value.name}: ${control.value.kind.name})';
        expect(
          () => emitter.emitComponent(oneField(control.value)),
          returnsNormally,
          reason:
              '$label: D14 resolves through the shipped per-kind fallback, so '
              'it must NOT be a build error',
        );
        final String chain = fieldValue(
          emitter.emitComponent(oneField(control.value)),
          control.value.name,
        );
        expect(
          chain,
          chains[control.key]!,
          reason: '$label must terminate in the shipped per-kind fallback',
        );
        expect(
          chain,
          isNot(contains('.fallback')),
          reason:
              '$label has no user codec, so no `.fallback` rung may be '
              'appended (generated and shipped codecs fall back to null)',
        );
      }
    });

    test('a Dart default sits ahead of the shipped fallback', () {
      // D14's first rung: `@A2uiGenProp(defaultValue:)` comes before the shipped
      // per-kind fallback.
      final PropFieldEntry field = PropFieldEntry(
        name: 'title',
        kind: PropFieldKind.string,
        required: true,
        nullable: false,
        defaultValue: 'Untitled',
        scalar: ScalarType.string,
      );
      expect(
        fieldValue(emitter.emitComponent(oneField(field)), 'title'),
        "titleDecoded ?? 'Untitled' ?? ''",
      );
    });

    test('a field-level codec supplies the codec-fallback rung', () {
      // D14's "then the codec fallback" rung: a required field carrying a
      // `codec:` whose type argument is the property type falls back to it, and
      // the shipped per-kind fallback still trails it. This is the ONLY spelling
      // of a `.fallback` rung the emitter produces (D9 level 4).
      final PropFieldEntry field = PropFieldEntry(
        name: 'title',
        kind: PropFieldKind.string,
        required: true,
        nullable: false,
        codec: codecRef('String', 'myStringCodec'),
      );
      expect(
        fieldValue(emitter.emitComponent(oneField(field)), 'title'),
        "titleDecoded ?? myStringCodec.fallback ?? ''",
      );
    });

    test('a nullable or optional field is passed the decoded local straight', () {
      // D14's first clause: "nullable gets null" — no fallback may trail it, or
      // an absent value would invent one the agent never sent.
      for (final PropFieldKind kind in <PropFieldKind>[
        PropFieldKind.string,
        PropFieldKind.number,
        PropFieldKind.boolean,
        PropFieldKind.stringList,
        PropFieldKind.numberList,
        PropFieldKind.booleanList,
      ]) {
        final PropFieldEntry field = PropFieldEntry(
          name: 'value',
          kind: kind,
          required: true,
          nullable: true,
        );
        expect(
          fieldValue(emitter.emitComponent(oneField(field)), 'value'),
          'valueDecoded',
          reason: '$kind: a required NULLABLE field carries no fallback',
        );
      }
    });

    test('a required non-nullable field whose only rung is a codec with no '
        'fallback is a build error naming the field', () {
      // D14's LAST clause: "if none exists it is a build error naming the field".
      // A required, non-nullable, SINGLE nested-props field with no Dart default
      // and no field-level codec has exactly that shape: the generated
      // `_MetaPropsCodec` declares no `fallback` (pinned above) and no shipped
      // per-kind fallback exists for the nested object kind, so no rung can
      // produce a non-null `MetaProps`.
      final PropsModel model = oneField(
        PropFieldEntry(
          name: 'meta',
          kind: PropFieldKind.nestedProps,
          required: true,
          nullable: false,
          nested: nestedModel(),
        ),
      );

      final InvalidGenerationSourceError error = expectThrows(
        () => emitter.emitComponent(model),
        'a required non-nullable nested object with no fallback must fail the '
        'build',
      );
      expect(
        error.message,
        'Field "meta" of "CodecProbeProps" is required and non-nullable but '
        'has no Dart default, no codec fallback, and no shipped fallback; '
        'the generator cannot produce a safe decode. Provide a '
        'Dart default value or a codec with a fallback.',
        reason: 'the message names the offending field and its owner',
      );
    });

    test(
      'a required non-nullable dynamicValue with no default is a build error '
      'naming the field',
      () {
        // The other truly-fallback-less shape: `dynamicValue` has no shipped per-kind
        // fallback either, so a required non-nullable one with no Dart default has no
        // rung at all.
        final InvalidGenerationSourceError error = expectThrows(
          () => emitter.emitComponent(
            oneField(
              PropFieldEntry(
                name: 'payload',
                kind: PropFieldKind.dynamicValue,
                required: true,
                nullable: false,
              ),
            ),
          ),
          'a required non-nullable dynamicValue with no default must fail the '
          'build',
        );
        expect(
          error.message,
          allOf(contains('"payload"'), contains('"CodecProbeProps"')),
          reason:
              'the error names the offending field and its owner:\n'
              '${error.message}',
        );
      },
    );

    test('the same shape on the function-args route names the args class', () {
      final PropFieldEntry field = PropFieldEntry(
        name: 'meta',
        kind: PropFieldKind.nestedProps,
        required: true,
        nullable: false,
        nested: nestedModel(),
      );
      final InvalidGenerationSourceError error = expectThrows(
        () => emitter.emitFunction(oneArg(field)),
        'the args decoder applies the same D14 chain as the component decoder',
      );
      expect(
        error.message,
        contains('Field "meta" of "ProbeArgs"'),
        reason:
            'the args route names the ARGS class as the owner:\n'
            '${error.message}',
      );
    });
  });
}
