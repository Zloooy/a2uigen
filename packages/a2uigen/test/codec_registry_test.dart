/// S2.2 — contract tests for the codec registry (`lib/src/codec_registry.dart`).
///
/// D9 (verbatim, binding): "Registration levels. From widest to narrowest:
/// (1) codecs shipped by a2uigen, (2) codecs of the catalog, declared in
/// `@A2uiGenCatalog(codecs:)`, (3) codecs of the props class, declared in
/// `@A2uiGenProps(codecs:)`, (4) the codec of one field, declared as
/// `@A2uiGenProp(codec:)`. A narrower level overrides a wider one. Two codecs
/// for the same type inside one level are a build error. A props class that
/// resolves a type differently in two catalogs it is registered in is a build
/// error naming the type and both catalogs. A type with no codec at any level is
/// a build error asking for `codec:`."
///
/// D10 (verbatim, binding): "Type matching. A codec matches the declared type
/// exactly after removing nullability. For `List<T>` the codec is looked up for
/// `T` and the generator assembles the array schema and the per-element
/// decoding. The shipped list codecs are leaves and match `List<String>` and the
/// other shipped list types directly."
///
/// D11 (verbatim, binding): "Shipped codecs. Every value kind
/// `prop_classifier.dart` recognizes today has exactly one shipped codec
/// constant, and its wire shape is identical to today's output, pinned by the
/// goldens of S0.2. `(new)` Structural enums and nested `@A2uiGenProps` classes
/// get a generated codec constant in the part file, named
/// `<lowerCamelTypeName>Codec`. The role carriers `action`, `child`, `children`
/// and `call` keep their current form; they count as shipped codecs, cannot be
/// combined with `codec:`, and are not `A2uiCodec` instances."
///
/// Per-field resolution is NOT yet wired into generation (the code writer's
/// binding note — wiring it would risk output drift), so the suite drives the
/// registry API directly: `resolveField` / `resolveFieldByTypeKey`, the
/// duplicate checks, `checkCatalogConsistency(ByTypeKey)`, and the static
/// helpers. The two D9 duplicate errors ARE wired into generation today
/// (`PropsReader._read` validates `@A2uiGenProps(codecs:)`, `PropsGenerator._readCatalog`
/// validates `@A2uiGenCatalog(codecs:)`), so those two get end-to-end reads
/// through the real-package harness in addition to the direct-API pins.
///
/// Every message assertion requires the error to NAME the participants (type,
/// owner, both codec expressions, both catalogs) — not merely that a build
/// error was thrown.
library;

import 'dart:io' as io;

import 'package:a2uigen/src/codec_registry.dart';
import 'package:a2uigen/src/props_model.dart'
    show CodecRef, CodecRefKind, PropFieldEntry, PropFieldKind, PropsModel;
import 'package:a2uigen/src/props_reader.dart' show PropsReader;
import 'package:a2uigen/src/props_generator.dart' show PropsGenerator;
import 'package:a2uigen/src/common_schema.dart' show ScalarType;
import 'package:a2uigen_annotation/annotations.dart'
    show CallContract, FunctionSpec;
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:source_gen/source_gen.dart' show InvalidGenerationSourceError;

import 'support/analyzer_harness.dart';

// -----------------------------------------------------------------------------
// The fixture source (real-package resolution, for the D10 DartType keys and
// the two duplicate-check wirings)
// -----------------------------------------------------------------------------

/// The fixture library:
///
/// * `RegistryTypesProps` supplies the real `DartType`s `resolveField` and
///   `checkCatalogConsistency` are driven with (`String?`, `List<String>`,
///   `List<Money>`, `Money`, `List<Money>?`, `Map<String, int?>?`).
/// * `colorString` / `spanListCodec` are D13-legal user leaf codecs (final const
///   schema field) whose `A2uiCodec<T>` type arguments are `String` /
///   `List<int>` — read by `readCodecsList` for the wiring tests.
/// * `PropsLevelDupCodecProps` registers TWO `String` codecs at the props level;
///   `PropsLevelDistinctCodecProps` registers two codecs of DIFFERENT types;
///   `DupCodecCatalogDefinition` registers two `String` codecs at the catalog
///   level. All three exercise the checks `PropsReader` / `PropsGenerator`
///   already call.
const String kFixtureSource = r'''
import 'package:a2uigen_annotation/a2uigen_annotation.dart';

/// A plain value type the registry tests resolve codecs for.
class Money {}

/// The real DartTypes resolveField / checkCatalogConsistency are driven with.
abstract class RegistryTypesProps {
  const RegistryTypesProps({
    this.title,
    this.labels,
    this.prices,
    this.amount,
    this.maybePrices,
    this.lookup,
  });

  final String? title;
  final List<String> labels;
  final List<Money> prices;
  final Money amount;
  final List<Money>? maybePrices;
  final Map<String, int?>? lookup;
}

/// A user leaf codec for `String` (D13-legal: final field, const initializer).
final class ColorStringCodec extends A2uiCodec<String> {
  const ColorStringCodec();

  @override
  final Map<String, Object?> schema = const <String, Object?>{
    'type': 'string',
  };

  @override
  String? decode(Object? raw, A2uiCodecContext ctx) => raw as String?;

  @override
  Object? encode(String value, A2uiCodecContext ctx) => value;
}

const ColorStringCodec colorString = ColorStringCodec();

/// A user leaf codec for `List<int>` — a type distinct from [colorString]'s.
final class SpanListCodec extends A2uiCodec<List<int>> {
  const SpanListCodec();

  @override
  final Map<String, Object?> schema = const <String, Object?>{
    'type': 'array',
  };

  @override
  List<int>? decode(Object? raw, A2uiCodecContext ctx) => null;

  @override
  Object? encode(List<int> value, A2uiCodecContext ctx) => value;
}

const SpanListCodec spanListCodec = SpanListCodec();

/// D9 level 3 with two codecs for `String` (`colorString` and the inline
/// `A2uiExactCodec<String>`). The list is spelled on one line so each element's
/// source text is unambiguous.
@A2uiGenProps(codecs: <A2uiCodec<Object?>>[colorString, A2uiExactCodec<String>(<String, Object?>{'type': 'string', 'maxLength': 8}, plainString)])
abstract class PropsLevelDupCodecProps({
  /// Heading
  @A2uiGenProp() final String? title,
}) {}

/// The legal control: two codecs, two DIFFERENT types.
@A2uiGenProps(codecs: <A2uiCodec<Object?>>[colorString, spanListCodec])
abstract class PropsLevelDistinctCodecProps({
  /// Heading
  @A2uiGenProp() final String? title,
}) {}

/// D9 level 2 with two codecs for `String` inside the catalog's own level.
@A2uiGenCatalog(id: 'dup-codec-catalog', components: <ComponentSpec>[], codecs: <A2uiCodec<Object?>>[colorString, A2uiExactCodec<String>(<String, Object?>{'type': 'string', 'maxLength': 8}, plainString)])
abstract class DupCodecCatalogDefinition {}
''';

// -----------------------------------------------------------------------------
// Helpers
// -----------------------------------------------------------------------------

/// A hand-built codec reference for the direct-API pins: only `typeArgument`
/// and `runtimeExpression` drive registry matching / messages.
CodecRef codecRef(
  String typeArgument,
  String runtimeExpression, {
  CodecRefKind kind = CodecRefKind.userLeaf,
}) {
  return CodecRef(
    kind: kind,
    schema: const <String, Object?>{'type': 'string'},
    typeArgument: typeArgument,
    runtimeExpression: runtimeExpression,
    codecClassName: 'TestCodec',
  );
}

/// A minimal classified field for the string-keyed registry routes.
PropFieldEntry entry(
  String name,
  PropFieldKind kind, {
  CodecRef? codec,
  String? enumTypeName,
  PropsModel? nested,
  ScalarType? scalar,
  bool isInteger = false,
  bool isDouble = false,
  CallContract? contract,
  List<FunctionSpec>? calls,
}) {
  return PropFieldEntry(
    name: name,
    kind: kind,
    required: false,
    nullable: false,
    codec: codec,
    enumTypeName: enumTypeName,
    nested: nested,
    scalar: scalar,
    isInteger: isInteger,
    isDouble: isDouble,
    contract: contract,
    calls: calls,
  );
}

/// A nested model carrying only the props class NAME the registry keys on.
PropsModel nestedModel(String className) {
  return PropsModel(
    componentName: className,
    propsClassName: className,
    componentClassName: '${className}Component',
    componentBaseName: '\$${className}Component',
    builderName: '',
    fields: const <PropFieldEntry>[],
  );
}

/// Runs [body], requires an [InvalidGenerationSourceError], and returns it.
InvalidGenerationSourceError expectRegistryError(
  void Function() body, {
  String? expecting,
}) {
  Object? thrown;
  try {
    body();
  } on Object catch (error) {
    thrown = error;
  }
  expect(
    thrown,
    isA<InvalidGenerationSourceError>(),
    reason:
        'expected an InvalidGenerationSourceError${expecting == null ? '' : ' for $expecting'}, got $thrown',
  );
  return thrown! as InvalidGenerationSourceError;
}

/// Asserts [error]'s message contains every fragment in [fragments].
void expectMessage(InvalidGenerationSourceError error, List<String> fragments) {
  for (final String fragment in fragments) {
    expect(
      error.message,
      contains(fragment),
      reason: 'the message must contain "$fragment": ${error.message}',
    );
  }
}

void main() {
  final CodecRegistry registry = CodecRegistry.shipped();

  late final io.Directory project;
  late final LibraryElement fixtureLib;
  late final InterfaceElement typesClass;
  late final Element anchor;

  setUpAll(() async {
    project = writeRealPackageProject(<String, String>{
      'lib/codec_registry_fixture.dart': kFixtureSource,
    });
    fixtureLib = await resolveProjectLibrary(
      project.path,
      'lib/codec_registry_fixture.dart',
    );
    final InterfaceElement? klass = fixtureLib.getClass('RegistryTypesProps');
    expect(
      klass,
      isNotNull,
      reason: 'the fixture library declares no RegistryTypesProps class',
    );
    typesClass = klass!;
    anchor = typesClass;
  });

  DartType fieldType(String name) {
    final FieldElement? field = typesClass.getField(name);
    expect(field, isNotNull, reason: 'the fixture has no field "$name"');
    return field!.type;
  }

  // =========================================================================
  // 1. D11 reserved naming: `<lowerCamelTypeName>Codec`.
  // =========================================================================

  group('generatedCodecName reserves the D11 constant name', () {
    test('PascalCase types lowercase only the first character', () {
      expect(CodecRegistry.generatedCodecName('Money'), 'moneyCodec');
      expect(CodecRegistry.generatedCodecName('SpanProps'), 'spanPropsCodec');
      expect(CodecRegistry.generatedCodecName('TextAlign'), 'textAlignCodec');
    });

    test('an empty type name falls back to "codec"', () {
      expect(CodecRegistry.generatedCodecName(''), 'codec');
    });
  });

  // =========================================================================
  // 2. D9 level 1 / D11: the shipped codecs resolve for every recognized kind.
  // =========================================================================

  group('shipped codecs (D9 level 1, D11)', () {
    test('every shipped type key resolves to a shipped leaf with no ref', () {
      // D11: every value kind prop_classifier recognizes today has exactly one
      // shipped codec constant; the keys are the D10 non-nullable type keys.
      const Map<String, String> nameByKey = <String, String>{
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
      nameByKey.forEach((String typeKey, String constantName) {
        expect(
          CodecRegistry.shippedCodecNameForTypeKey(typeKey),
          constantName,
          reason: 'the shipped registry must key "$typeKey" at $constantName',
        );
        final ResolvedCodec resolved = registry.resolveFieldByTypeKey(
          field: entry('value', PropFieldKind.string),
          typeKey: typeKey,
          propsClassName: 'ShippedProps',
          element: anchor,
        );
        expect(
          resolved.kind,
          ResolvedCodecKind.shippedLeaf,
          reason: '"$typeKey" must resolve to the shipped codec',
        );
        expect(resolved.codec, isNull);
        expect(resolved.typeKey, typeKey);
        expect(
          resolved.isArrayAssembly,
          isFalse,
          reason: '"$typeKey" matches the leaf directly (D10)',
        );
      });
    });

    test('a shipped codec constant exists for each plain scalar carrier', () {
      expect(CodecRegistry.shippedPlainCodecName('string'), 'plainString');
      expect(CodecRegistry.shippedPlainCodecName('number'), 'plainNumber');
      expect(CodecRegistry.shippedPlainCodecName('boolean'), 'plainBoolean');
      expect(CodecRegistry.shippedPlainCodecName('integer'), 'plainNumber');
      expect(CodecRegistry.shippedPlainCodecName('array'), isNull);
    });

    test('unregistered type keys have no shipped codec', () {
      expect(CodecRegistry.shippedCodecNameForTypeKey('Money'), isNull);
      expect(CodecRegistry.shippedCodecNameForTypeKey('DynamicString'), isNull);
    });
  });

  // =========================================================================
  // 3. D9 override ordering: narrower level wins.
  // =========================================================================

  group('registration levels override wider ones (D9)', () {
    test('the catalog level overrides the shipped codec', () {
      final CodecRef catalog = codecRef('String', 'catalogStringCodec');
      final ResolvedCodec resolved = registry.resolveFieldByTypeKey(
        field: entry('title', PropFieldKind.string),
        typeKey: 'String',
        propsClassName: 'LevelProps',
        element: anchor,
        catalogCodecs: <CodecRef>[catalog],
      );
      expect(resolved.kind, ResolvedCodecKind.provided);
      expect(resolved.codec, same(catalog));
      expect(resolved.typeKey, 'String');
      expect(resolved.isArrayAssembly, isFalse);
    });

    test('the props level overrides the catalog level', () {
      final CodecRef props = codecRef('String', 'propsStringCodec');
      final CodecRef catalog = codecRef('String', 'catalogStringCodec');
      final ResolvedCodec resolved = registry.resolveFieldByTypeKey(
        field: entry('title', PropFieldKind.string),
        typeKey: 'String',
        propsClassName: 'LevelProps',
        element: anchor,
        catalogCodecs: <CodecRef>[catalog],
        propsCodecs: <CodecRef>[props],
      );
      expect(resolved.kind, ResolvedCodecKind.provided);
      expect(resolved.codec, same(props));
    });

    test('the field level overrides the props and catalog levels', () {
      final CodecRef fieldCodec = codecRef('String', 'fieldStringCodec');
      final CodecRef props = codecRef('String', 'propsStringCodec');
      final CodecRef catalog = codecRef('String', 'catalogStringCodec');
      final ResolvedCodec resolved = registry.resolveFieldByTypeKey(
        field: entry('title', PropFieldKind.string, codec: fieldCodec),
        typeKey: 'String',
        propsClassName: 'LevelProps',
        element: anchor,
        catalogCodecs: <CodecRef>[catalog],
        propsCodecs: <CodecRef>[props],
      );
      expect(resolved.kind, ResolvedCodecKind.provided);
      expect(resolved.codec, same(fieldCodec));
    });

    test('matching removes nullability from the codec type (D10)', () {
      // A codec declared `A2uiCodec<String?>` matches the declared type
      // `String` — nullability is stripped before the comparison.
      final CodecRef fieldCodec = codecRef('String?', 'nullableStringCodec');
      final ResolvedCodec resolved = registry.resolveFieldByTypeKey(
        field: entry('title', PropFieldKind.string, codec: fieldCodec),
        typeKey: 'String',
        propsClassName: 'LevelProps',
        element: anchor,
      );
      expect(resolved.kind, ResolvedCodecKind.provided);
      expect(resolved.codec, same(fieldCodec));
    });

    test('a field codec of a DIFFERENT type does not shadow the levels', () {
      // The field registers a codec for Money but the declared type is String:
      // level 4 does not match, so the catalog's String codec still resolves.
      final CodecRef mismatched = codecRef('Money', 'moneyCodec');
      final CodecRef catalog = codecRef('String', 'catalogStringCodec');
      final ResolvedCodec resolved = registry.resolveFieldByTypeKey(
        field: entry('title', PropFieldKind.string, codec: mismatched),
        typeKey: 'String',
        propsClassName: 'LevelProps',
        element: anchor,
        catalogCodecs: <CodecRef>[catalog],
      );
      expect(resolved.kind, ResolvedCodecKind.provided);
      expect(resolved.codec, same(catalog));
    });
  });

  // =========================================================================
  // 4. D10 array assembly for List<T>.
  // =========================================================================

  group('array assembly for List<T> (D10)', () {
    test('List<Money> resolves through the props-level codec for Money', () {
      final CodecRef money = codecRef('Money', 'moneyCodec');
      final ResolvedCodec resolved = registry.resolveFieldByTypeKey(
        field: entry('prices', PropFieldKind.string),
        typeKey: 'List<Money>',
        propsClassName: 'ArrayProps',
        element: anchor,
        propsCodecs: <CodecRef>[money],
      );
      expect(resolved.kind, ResolvedCodecKind.provided);
      expect(resolved.codec, same(money));
      expect(resolved.typeKey, 'List<Money>');
      expect(resolved.elementTypeKey, 'Money');
      expect(
        resolved.isArrayAssembly,
        isTrue,
        reason:
            'the generator assembles the array schema for the element codec',
      );
    });

    test('the catalog level can supply the element codec too', () {
      final CodecRef money = codecRef('Money', 'catalogMoneyCodec');
      final ResolvedCodec resolved = registry.resolveFieldByTypeKey(
        field: entry('prices', PropFieldKind.string),
        typeKey: 'List<Money>',
        propsClassName: 'ArrayProps',
        element: anchor,
        catalogCodecs: <CodecRef>[money],
      );
      expect(resolved.isArrayAssembly, isTrue);
      expect(resolved.elementTypeKey, 'Money');
      expect(resolved.codec, same(money));
    });

    test(
      'a field codec for the WHOLE list type matches directly (no assembly)',
      () {
        // D9: the field codec applies to the property's declared type. A codec
        // for `List<Money>` matches List<Money> exactly — the generator uses it
        // verbatim instead of assembling per element.
        final CodecRef whole = codecRef('List<Money>', 'moneyListCodec');
        final ResolvedCodec resolved = registry.resolveFieldByTypeKey(
          field: entry('prices', PropFieldKind.string, codec: whole),
          typeKey: 'List<Money>',
          propsClassName: 'ArrayProps',
          element: anchor,
        );
        expect(resolved.kind, ResolvedCodecKind.provided);
        expect(resolved.codec, same(whole));
        expect(resolved.isArrayAssembly, isFalse);
        expect(resolved.elementTypeKey, isNull);
      },
    );

    test('shipped list codecs match directly as leaves; an element-level '
        'catalog codec does not hijack them', () {
      // D10 (verbatim): "The shipped list codecs are leaves and match
      // List<String> and the other shipped list types directly." A String codec
      // registered by the catalog applies to `String`, not to `List<String>`.
      final ResolvedCodec plain = registry.resolveFieldByTypeKey(
        field: entry('labels', PropFieldKind.stringList),
        typeKey: 'List<String>',
        propsClassName: 'ArrayProps',
        element: anchor,
      );
      expect(plain.kind, ResolvedCodecKind.shippedLeaf);
      expect(plain.isArrayAssembly, isFalse);
      expect(plain.elementTypeKey, isNull);

      final ResolvedCodec overridden = registry.resolveFieldByTypeKey(
        field: entry('labels', PropFieldKind.stringList),
        typeKey: 'List<String>',
        propsClassName: 'ArrayProps',
        element: anchor,
        catalogCodecs: <CodecRef>[codecRef('String', 'catalogStringCodec')],
      );
      expect(
        overridden.kind,
        ResolvedCodecKind.shippedLeaf,
        reason: 'List<String> must still match the shipped leaf directly',
      );
      expect(overridden.isArrayAssembly, isFalse);
    });

    test(
      'a catalog codec for the LIST type itself overrides the shipped leaf',
      () {
        final CodecRef listCodec = codecRef('List<String>', 'catalogListCodec');
        final ResolvedCodec resolved = registry.resolveFieldByTypeKey(
          field: entry('labels', PropFieldKind.stringList),
          typeKey: 'List<String>',
          propsClassName: 'ArrayProps',
          element: anchor,
          catalogCodecs: <CodecRef>[listCodec],
        );
        expect(resolved.kind, ResolvedCodecKind.provided);
        expect(resolved.codec, same(listCodec));
        expect(resolved.isArrayAssembly, isFalse);
      },
    );

    test('listElementTypeKeyOf parses List<T> keys structurally', () {
      expect(CodecRegistry.listElementTypeKeyOf('List<String>'), 'String');
      expect(
        CodecRegistry.listElementTypeKeyOf('List<Map<String, int>>'),
        'Map<String, int>',
      );
      expect(CodecRegistry.listElementTypeKeyOf('Money'), isNull);
      expect(CodecRegistry.listElementTypeKeyOf('List<>'), isNull);
    });
  });

  // =========================================================================
  // 5. D11 generated-codec cases (structural enums, nested props classes).
  // =========================================================================

  group('generated codecs (D11)', () {
    test('a structural enum resolves to a generated codec', () {
      final ResolvedCodec resolved = registry.resolveFieldByTypeKey(
        field: entry(
          'align',
          PropFieldKind.enumerated,
          enumTypeName: 'TextAlign',
        ),
        typeKey: 'TextAlign',
        propsClassName: 'EnumProps',
        element: anchor,
      );
      expect(resolved.kind, ResolvedCodecKind.generated);
      expect(resolved.typeKey, 'TextAlign');
      expect(resolved.codec, isNull);
      expect(resolved.isArrayAssembly, isFalse);
    });

    test('a nested @A2uiGenProps class resolves to a generated codec', () {
      final ResolvedCodec resolved = registry.resolveFieldByTypeKey(
        field: entry(
          'span',
          PropFieldKind.nestedProps,
          nested: nestedModel('SpanProps'),
        ),
        typeKey: 'SpanProps',
        propsClassName: 'NestedProps',
        element: anchor,
      );
      expect(resolved.kind, ResolvedCodecKind.generated);
      expect(resolved.typeKey, 'SpanProps');
    });

    test('a writable structural enum is a generated-codec case', () {
      final ResolvedCodec resolved = registry.resolveFieldByTypeKey(
        field: entry(
          'align',
          PropFieldKind.writable,
          enumTypeName: 'TextAlign',
        ),
        typeKey: 'TextAlign',
        propsClassName: 'EnumProps',
        element: anchor,
      );
      expect(resolved.kind, ResolvedCodecKind.generated);
    });

    test('List<NestedProps> assembles against the nested generated codec', () {
      final ResolvedCodec resolved = registry.resolveFieldByTypeKey(
        field: entry(
          'spans',
          PropFieldKind.arrayOfNestedProps,
          nested: nestedModel('SpanProps'),
        ),
        typeKey: 'List<SpanProps>',
        propsClassName: 'NestedProps',
        element: anchor,
      );
      expect(resolved.kind, ResolvedCodecKind.generated);
      expect(resolved.isArrayAssembly, isTrue);
      expect(resolved.elementTypeKey, 'SpanProps');
      expect(resolved.typeKey, 'List<SpanProps>');
    });

    test('a provided codec at any level still wins over the generated one', () {
      final CodecRef alignCodec = codecRef('TextAlign', 'textAlignCodec');
      final ResolvedCodec resolved = registry.resolveFieldByTypeKey(
        field: entry(
          'align',
          PropFieldKind.enumerated,
          enumTypeName: 'TextAlign',
        ),
        typeKey: 'TextAlign',
        propsClassName: 'EnumProps',
        element: anchor,
        catalogCodecs: <CodecRef>[alignCodec],
      );
      expect(resolved.kind, ResolvedCodecKind.provided);
      expect(resolved.codec, same(alignCodec));
    });

    test('the consistency record reserves the <lowerCamel>Codec name', () {
      // The generated kind's resolution identity must name the D11 constant,
      // so the cross-catalog error messages point at the reserved name.
      final Map<String, CatalogResolution> seen = <String, CatalogResolution>{};
      registry.checkCatalogConsistencyByTypeKey(
        field: entry(
          'align',
          PropFieldKind.enumerated,
          enumTypeName: 'TextAlign',
        ),
        typeKey: 'TextAlign',
        propsClassName: 'EnumProps',
        catalogName: 'alpha',
        element: anchor,
        catalogCodecs: const <CodecRef>[],
        propsCodecs: const <CodecRef>[],
        seenByTypeKey: seen,
      );
      expect(seen.keys, <String>['TextAlign']);
      expect(
        seen['TextAlign']!.identity,
        contains('generated codec textAlignCodec for TextAlign'),
        reason: 'the identity must name the reserved generated constant',
      );
    });
  });

  // =========================================================================
  // 6. D11 role carriers: shipped-as-they-are, never combined with codec:.
  // =========================================================================

  group('role carriers (D11)', () {
    test('isRoleCarrierKind covers exactly action, child and children', () {
      expect(CodecRegistry.isRoleCarrierKind(PropFieldKind.action), isTrue);
      expect(CodecRegistry.isRoleCarrierKind(PropFieldKind.child), isTrue);
      expect(CodecRegistry.isRoleCarrierKind(PropFieldKind.childList), isTrue);
      expect(CodecRegistry.isRoleCarrierKind(PropFieldKind.string), isFalse);
      expect(
        CodecRegistry.isRoleCarrierKind(PropFieldKind.nestedProps),
        isFalse,
      );
    });

    test('action, child and children resolve as role carriers with no ref', () {
      const Map<PropFieldKind, String> carriers = <PropFieldKind, String>{
        PropFieldKind.action: 'A2uiActionRef',
        PropFieldKind.child: 'A2uiGenNodeRef',
        PropFieldKind.childList: 'List<A2uiGenNodeRef>',
      };
      carriers.forEach((PropFieldKind kind, String typeKey) {
        final ResolvedCodec resolved = registry.resolveFieldByTypeKey(
          field: entry('target', kind),
          typeKey: typeKey,
          propsClassName: 'CarrierProps',
          element: anchor,
        );
        expect(
          resolved.kind,
          ResolvedCodecKind.roleCarrier,
          reason: '$kind must resolve as a role carrier',
        );
        expect(resolved.codec, isNull);
        expect(resolved.isArrayAssembly, isFalse);
      });
    });

    test('a calls whitelist or contract makes the field a call carrier', () {
      final ResolvedCodec viaCalls = registry.resolveFieldByTypeKey(
        field: entry(
          'command',
          PropFieldKind.any,
          calls: const <FunctionSpec>[
            FunctionSpec('alert', <String, Object?>{}),
          ],
        ),
        typeKey: 'Object',
        propsClassName: 'CarrierProps',
        element: anchor,
      );
      expect(viaCalls.kind, ResolvedCodecKind.roleCarrier);
      final ResolvedCodec viaContract = registry.resolveFieldByTypeKey(
        field: entry(
          'command',
          PropFieldKind.any,
          contract: CallContract.callOnly,
        ),
        typeKey: 'Object',
        propsClassName: 'CarrierProps',
        element: anchor,
      );
      expect(viaContract.kind, ResolvedCodecKind.roleCarrier);
    });

    test('a role carrier combined with codec: is a build error naming the '
        'carrier and the codec', () {
      final InvalidGenerationSourceError error = expectRegistryError(
        () => registry.resolveFieldByTypeKey(
          field: entry(
            'onTap',
            PropFieldKind.action,
            codec: codecRef('A2uiActionRef', 'tapCodec'),
          ),
          typeKey: 'A2uiActionRef',
          propsClassName: 'CarrierProps',
          element: anchor,
        ),
        expecting: 'an action carrier combined with codec:',
      );
      expect(error.element?.name, 'RegistryTypesProps');
      expectMessage(error, <String>[
        'Field "onTap" of @A2uiGenProps class "CarrierProps"',
        'action (a role carrier) and cannot be combined with codec: tapCodec',
      ]);
    });

    test('a call carrier combined with codec: names "call" in the error', () {
      final InvalidGenerationSourceError error = expectRegistryError(
        () => registry.resolveFieldByTypeKey(
          field: entry(
            'command',
            PropFieldKind.any,
            contract: CallContract.callOnly,
            codec: codecRef('Object', 'commandCodec'),
          ),
          typeKey: 'Object',
          propsClassName: 'CarrierProps',
          element: anchor,
        ),
        expecting: 'a call carrier combined with codec:',
      );
      expectMessage(error, <String>[
        'call (a role carrier) and cannot be combined with codec: commandCodec',
      ]);
    });
  });

  // =========================================================================
  // 7. D9 missing-codec error.
  // =========================================================================

  group('a type with no codec at any level (D9)', () {
    test('the error names the field, the props class and the type, and asks '
        'for codec:', () {
      final InvalidGenerationSourceError error = expectRegistryError(
        () => registry.resolveFieldByTypeKey(
          field: entry('amount', PropFieldKind.string),
          typeKey: 'Money',
          propsClassName: 'MoneyProps',
          element: anchor,
        ),
        expecting: 'a missing codec for Money',
      );
      expect(error.element?.name, 'RegistryTypesProps');
      expectMessage(error, <String>[
        'Field "amount" of @A2uiGenProps class "MoneyProps"',
        'has type "Money" but no codec resolves for it',
        'Add a codec: argument',
        '@A2uiGenProp(codec: ...)',
        '@A2uiGenProps(codecs: ...)',
        '@A2uiGenCatalog(codecs: ...)',
      ]);
      expect(
        error.message,
        isNot(contains('catalog "')),
        reason: 'no catalog name is known, so the message must not invent one',
      );
    });

    test(
      'the message names the catalog when the resolution is catalog-scoped',
      () {
        final InvalidGenerationSourceError error = expectRegistryError(
          () => registry.resolveFieldByTypeKey(
            field: entry('amount', PropFieldKind.string),
            typeKey: 'Money',
            propsClassName: 'MoneyProps',
            element: anchor,
            catalogName: 'primary',
          ),
          expecting: 'a missing codec inside a named catalog',
        );
        expectMessage(error, <String>['catalog "primary"']);
      },
    );

    test(
      'a field codec registered for another type does not satisfy the field',
      () {
        final InvalidGenerationSourceError error = expectRegistryError(
          () => registry.resolveFieldByTypeKey(
            field: entry(
              'amount',
              PropFieldKind.string,
              codec: codecRef('Money', 'moneyCodec'),
            ),
            typeKey: 'Widget',
            propsClassName: 'MoneyProps',
            element: anchor,
          ),
          expecting: 'a mismatched field codec',
        );
        expectMessage(error, <String>['has type "Widget"']);
      },
    );
  });

  // =========================================================================
  // 8. D9 duplicate-codec-in-one-level error.
  // =========================================================================

  group('two codecs for the same type in one level (D9)', () {
    test('checkDuplicateCodecsInLevel names the level, owner, type and both '
        'codec expressions', () {
      final InvalidGenerationSourceError error = expectRegistryError(
        () => CodecRegistry.checkDuplicateCodecsInLevel(
          codecs: <CodecRef>[
            codecRef('Money', 'moneyCodecA'),
            codecRef('Money', 'moneyCodecB'),
          ],
          levelName: 'props class',
          ownerName: 'MoneyProps',
          element: anchor,
        ),
        expecting: 'duplicate codecs at the props level',
      );
      expect(error.element?.name, 'RegistryTypesProps');
      expectMessage(error, <String>[
        'The props class "MoneyProps" registers two codecs for the same type '
            '"Money": moneyCodecA and moneyCodecB',
        'Keep only one codec for each type in a single registration level',
      ]);
    });

    test('nullability does not dodge the duplicate check', () {
      // 'Money' and 'Money?' are the same D10 type key once nullability is
      // removed, so they collide inside one level.
      final InvalidGenerationSourceError error = expectRegistryError(
        () => CodecRegistry.checkDuplicateCodecsInLevel(
          codecs: <CodecRef>[
            codecRef('Money', 'moneyCodecA'),
            codecRef('Money?', 'moneyCodecB'),
          ],
          levelName: 'catalog',
          ownerName: 'TableCatalog',
          element: anchor,
        ),
        expecting: 'Money vs Money? at one level',
      );
      expectMessage(error, <String>[
        'The catalog "TableCatalog" registers two codecs for the same type '
            '"Money"',
      ]);
    });

    test('distinct types and empty level lists pass', () {
      expect(
        () => CodecRegistry.checkDuplicateCodecsInLevel(
          codecs: <CodecRef>[
            codecRef('Money', 'moneyCodec'),
            codecRef('String', 'stringCodec'),
            codecRef('List<Money>', 'moneyListCodec'),
          ],
          levelName: 'props class',
          ownerName: 'MoneyProps',
          element: anchor,
        ),
        returnsNormally,
      );
      expect(
        () => CodecRegistry.checkDuplicateCodecsInLevel(
          codecs: const <CodecRef>[],
          levelName: 'props class',
          ownerName: 'MoneyProps',
          element: anchor,
        ),
        returnsNormally,
      );
    });

    test('validateNoDuplicateCodecs delegates with the catalog level name', () {
      final InvalidGenerationSourceError error = expectRegistryError(
        () => CodecRegistry.validateNoDuplicateCodecs(
          codecs: <CodecRef>[
            codecRef('Money', 'moneyCodecA'),
            codecRef('Money', 'moneyCodecB'),
          ],
          levelName: '@A2uiGenCatalog',
          ownerName: 'TableCatalog',
          element: anchor,
        ),
        expecting: 'validateNoDuplicateCodecs delegation',
      );
      expectMessage(error, <String>[
        'The @A2uiGenCatalog "TableCatalog" registers two codecs for the same '
            'type "Money"',
      ]);
    });
  });

  // =========================================================================
  // 9. D9 duplicate checks as WIRED into generation.
  // =========================================================================

  group('the duplicate checks are wired into generation (D9)', () {
    test('reading a props class with two String codecs fails naming both', () {
      final InterfaceElement dupClass = fixtureLib.getClass(
        'PropsLevelDupCodecProps',
      )!;
      final InvalidGenerationSourceError error = expectRegistryError(
        () => PropsReader().readProps(dupClass),
        expecting: '@A2uiGenProps(codecs:) with two String codecs',
      );
      expect(error.element?.name, 'PropsLevelDupCodecProps');
      expectMessage(error, <String>[
        'The @A2uiGenProps "PropsLevelDupCodecProps" registers two codecs for '
            'the same type "String"',
        'colorString',
        'A2uiExactCodec<String>',
      ]);
    });

    test('reading a props class with distinct codec types succeeds', () {
      final InterfaceElement okClass = fixtureLib.getClass(
        'PropsLevelDistinctCodecProps',
      )!;
      final PropsModel model = PropsReader().readProps(okClass);
      expect(model.codecs.map((CodecRef c) => c.typeArgument).toSet(), <String>{
        'String',
        'List<int>',
      }, reason: 'the props-level codecs list must thread through the reader');
      expect(
        () => CodecRegistry.validateNoDuplicateCodecs(
          codecs: model.codecs,
          levelName: '@A2uiGenProps',
          ownerName: 'PropsLevelDistinctCodecProps',
          element: okClass,
        ),
        returnsNormally,
      );
    });

    test('reading a catalog with two String codecs fails at the catalog level', () {
      final InterfaceElement definition = fixtureLib.getClass(
        'DupCodecCatalogDefinition',
      )!;
      final InvalidGenerationSourceError error = expectRegistryError(
        () => PropsGenerator().resolveCatalog(definition),
        expecting: '@A2uiGenCatalog(codecs:) with two String codecs',
      );
      expect(error.element?.name, 'DupCodecCatalogDefinition');
      expectMessage(error, <String>[
        'The @A2uiGenCatalog "DupCodecCatalogDefinition" registers two codecs '
            'for the same type "String"',
        'colorString',
        'A2uiExactCodec<String>',
      ]);
    });
  });

  // =========================================================================
  // 10. D9 cross-catalog consistency.
  // =========================================================================

  group('cross-catalog consistency (D9)', () {
    test('resolving a type differently in two catalogs throws naming the '
        'type and both catalogs', () {
      final Map<String, CatalogResolution> seen = <String, CatalogResolution>{};
      final PropFieldEntry price = entry('price', PropFieldKind.string);
      registry.checkCatalogConsistencyByTypeKey(
        field: price,
        typeKey: 'Money',
        propsClassName: 'MoneyProps',
        catalogName: 'alpha',
        element: anchor,
        catalogCodecs: <CodecRef>[codecRef('Money', 'moneyCodecA')],
        propsCodecs: const <CodecRef>[],
        seenByTypeKey: seen,
      );
      expect(seen['Money']!.catalogName, 'alpha');
      final InvalidGenerationSourceError error = expectRegistryError(
        () => registry.checkCatalogConsistencyByTypeKey(
          field: price,
          typeKey: 'Money',
          propsClassName: 'MoneyProps',
          catalogName: 'beta',
          element: anchor,
          catalogCodecs: <CodecRef>[codecRef('Money', 'moneyCodecB')],
          propsCodecs: const <CodecRef>[],
          seenByTypeKey: seen,
        ),
        expecting: 'Money resolved differently in two catalogs',
      );
      expect(error.element?.name, 'RegistryTypesProps');
      expectMessage(error, <String>[
        'The @A2uiGenProps class "MoneyProps" resolves type "Money" '
            'differently in catalog "alpha"',
        'catalog "beta"',
        'moneyCodecA',
        'moneyCodecB',
      ]);
    });

    test('the same resolution identity in both catalogs passes', () {
      final Map<String, CatalogResolution> seen = <String, CatalogResolution>{};
      final PropFieldEntry price = entry('price', PropFieldKind.string);
      expect(
        () {
          registry.checkCatalogConsistencyByTypeKey(
            field: price,
            typeKey: 'Money',
            propsClassName: 'MoneyProps',
            catalogName: 'alpha',
            element: anchor,
            catalogCodecs: <CodecRef>[codecRef('Money', 'moneyCodec')],
            propsCodecs: const <CodecRef>[],
            seenByTypeKey: seen,
          );
          registry.checkCatalogConsistencyByTypeKey(
            field: price,
            typeKey: 'Money',
            propsClassName: 'MoneyProps',
            catalogName: 'beta',
            element: anchor,
            catalogCodecs: <CodecRef>[codecRef('Money', 'moneyCodec')],
            propsCodecs: const <CodecRef>[],
            seenByTypeKey: seen,
          );
        },
        returnsNormally,
        reason: 'the same runtime reference in both catalogs is one identity',
      );
      expect(seen.length, 1);
    });

    test('shipped resolutions never conflict across catalogs', () {
      final Map<String, CatalogResolution> seen = <String, CatalogResolution>{};
      final PropFieldEntry title = entry('title', PropFieldKind.string);
      registry.checkCatalogConsistencyByTypeKey(
        field: title,
        typeKey: 'String',
        propsClassName: 'ShippedProps',
        catalogName: 'alpha',
        element: anchor,
        catalogCodecs: const <CodecRef>[],
        propsCodecs: const <CodecRef>[],
        seenByTypeKey: seen,
      );
      expect(
        () => registry.checkCatalogConsistencyByTypeKey(
          field: title,
          typeKey: 'String',
          propsClassName: 'ShippedProps',
          catalogName: 'beta',
          element: anchor,
          catalogCodecs: const <CodecRef>[],
          propsCodecs: const <CodecRef>[],
          seenByTypeKey: seen,
        ),
        returnsNormally,
      );
      expect(seen['String']!.identity, contains('shipped codec for String'));
    });

    test('array assembly conflicts are keyed by the ELEMENT type', () {
      final Map<String, CatalogResolution> seen = <String, CatalogResolution>{};
      final PropFieldEntry prices = entry(
        'prices',
        PropFieldKind.arrayOfNestedProps,
        nested: nestedModel('Money'),
      );
      registry.checkCatalogConsistencyByTypeKey(
        field: prices,
        typeKey: 'List<Money>',
        propsClassName: 'ArrayProps',
        catalogName: 'alpha',
        element: anchor,
        catalogCodecs: <CodecRef>[codecRef('Money', 'moneyCodecA')],
        propsCodecs: const <CodecRef>[],
        seenByTypeKey: seen,
      );
      expect(seen.keys, <String>[
        'Money',
      ], reason: 'the assembly must be recorded under the element type key');
      final InvalidGenerationSourceError error = expectRegistryError(
        () => registry.checkCatalogConsistencyByTypeKey(
          field: prices,
          typeKey: 'List<Money>',
          propsClassName: 'ArrayProps',
          catalogName: 'beta',
          element: anchor,
          catalogCodecs: <CodecRef>[codecRef('Money', 'moneyCodecB')],
          propsCodecs: const <CodecRef>[],
          seenByTypeKey: seen,
        ),
        expecting: 'conflicting element codecs for List<Money>',
      );
      expectMessage(error, <String>[
        'resolves type "Money" differently in catalog "alpha"',
        'catalog "beta"',
      ]);
    });

    test(
      'the DartType form checkCatalogConsistency drives the same conflict',
      () {
        final Map<String, CatalogResolution> seen =
            <String, CatalogResolution>{};
        final PropFieldEntry prices = entry(
          'prices',
          PropFieldKind.arrayOfNestedProps,
          nested: nestedModel('Money'),
        );
        final DartType listType = fieldType('prices'); // List<Money>
        registry.checkCatalogConsistency(
          field: prices,
          dartType: listType,
          propsClassName: 'ArrayProps',
          catalogName: 'alpha',
          element: anchor,
          catalogCodecs: <CodecRef>[codecRef('Money', 'moneyCodecA')],
          propsCodecs: const <CodecRef>[],
          seenByTypeKey: seen,
        );
        final InvalidGenerationSourceError error = expectRegistryError(
          () => registry.checkCatalogConsistency(
            field: prices,
            dartType: listType,
            propsClassName: 'ArrayProps',
            catalogName: 'beta',
            element: anchor,
            catalogCodecs: <CodecRef>[codecRef('Money', 'moneyCodecB')],
            propsCodecs: const <CodecRef>[],
            seenByTypeKey: seen,
          ),
          expecting: 'the DartType-form cross-catalog conflict',
        );
        expectMessage(error, <String>[
          'resolves type "Money" differently in catalog "alpha"',
          'catalog "beta"',
        ]);
      },
    );
  });

  // =========================================================================
  // 11. resolveField with real DartTypes (D10 key derivation).
  // =========================================================================

  group('resolveField derives the D10 key from the declared DartType', () {
    test('a nullable String field matches the shipped String leaf', () {
      // `String?` — nullability is removed before matching (D10).
      final ResolvedCodec resolved = registry.resolveField(
        field: entry('title', PropFieldKind.string),
        dartType: fieldType('title'),
        propsClassName: 'RegistryTypesProps',
        element: anchor,
      );
      expect(resolved.kind, ResolvedCodecKind.shippedLeaf);
      expect(resolved.typeKey, 'String');
    });

    test('a List<String> field matches the shipped list leaf directly', () {
      final ResolvedCodec resolved = registry.resolveField(
        field: entry('labels', PropFieldKind.stringList),
        dartType: fieldType('labels'),
        propsClassName: 'RegistryTypesProps',
        element: anchor,
      );
      expect(resolved.kind, ResolvedCodecKind.shippedLeaf);
      expect(resolved.typeKey, 'List<String>');
      expect(resolved.isArrayAssembly, isFalse);
    });

    test(
      'a List<Money> field assembles through the props-level Money codec',
      () {
        final CodecRef money = codecRef('Money', 'moneyCodec');
        final ResolvedCodec resolved = registry.resolveField(
          field: entry('prices', PropFieldKind.arrayOfNestedProps),
          dartType: fieldType('prices'),
          propsClassName: 'RegistryTypesProps',
          element: anchor,
          propsCodecs: <CodecRef>[money],
        );
        expect(resolved.kind, ResolvedCodecKind.provided);
        expect(resolved.codec, same(money));
        expect(resolved.typeKey, 'List<Money>');
        expect(resolved.elementTypeKey, 'Money');
        expect(resolved.isArrayAssembly, isTrue);
      },
    );

    test('a nullable list field derives a non-nullable element key', () {
      // `List<Money>?` — the top-level `?` and the element type both reach
      // the registry without nullability markers.
      final CodecRef money = codecRef('Money', 'catalogMoneyCodec');
      final ResolvedCodec resolved = registry.resolveField(
        field: entry('maybePrices', PropFieldKind.arrayOfNestedProps),
        dartType: fieldType('maybePrices'),
        propsClassName: 'RegistryTypesProps',
        element: anchor,
        catalogCodecs: <CodecRef>[money],
      );
      expect(resolved.typeKey, 'List<Money>');
      expect(resolved.elementTypeKey, 'Money');
      expect(resolved.isArrayAssembly, isTrue);
    });

    test('a bare Money field with no codec throws naming Money', () {
      final InvalidGenerationSourceError error = expectRegistryError(
        () => registry.resolveField(
          field: entry('amount', PropFieldKind.string),
          dartType: fieldType('amount'),
          propsClassName: 'RegistryTypesProps',
          element: anchor,
        ),
        expecting: 'a Money field with no codec',
      );
      expectMessage(error, <String>['has type "Money"']);
    });

    test('the key helpers strip nullability at different depths', () {
      // nonNullableTypeKey removes only the TOP-LEVEL marker (so `List<Money>?`
      // becomes `List<Money>`); typeKeyOf removes every marker.
      expect(CodecRegistry.nonNullableTypeKey(fieldType('title')), 'String');
      expect(
        CodecRegistry.nonNullableTypeKey(fieldType('maybePrices')),
        'List<Money>',
      );
      expect(
        CodecRegistry.nonNullableTypeKey(fieldType('prices')),
        'List<Money>',
      );
      expect(CodecRegistry.typeKeyOf(fieldType('lookup')), 'Map<String, int>');
      expect(
        CodecRegistry.nonNullableTypeKey(fieldType('lookup')),
        'Map<String, int?>',
      );
      expect(
        CodecRegistry.listElementTypeOf(fieldType('prices')),
        isA<InterfaceType>(),
      );
      expect(
        CodecRegistry.listElementTypeOf(fieldType('amount')),
        isNull,
        reason: 'Money is not a List, so there is no element type',
      );
    });
  });

  // =========================================================================
  // 12. typeKeyOfField: the model-side D10 key for every recognized kind.
  // =========================================================================

  group('typeKeyOfField maps every classifier kind to its type key', () {
    test('scalars, lists and carriers map to their D10 keys', () {
      const Map<PropFieldKind, String> plain = <PropFieldKind, String>{
        PropFieldKind.string: 'String',
        PropFieldKind.number: 'num',
        PropFieldKind.boolean: 'bool',
        PropFieldKind.stringList: 'List<String>',
        PropFieldKind.booleanList: 'List<bool>',
        PropFieldKind.numberList: 'List<num>',
        PropFieldKind.any: 'Object?',
        PropFieldKind.dynamicValue: 'Object',
        PropFieldKind.child: 'A2uiGenNodeRef',
        PropFieldKind.childList: 'List<A2uiGenNodeRef>',
        PropFieldKind.action: 'A2uiActionRef',
      };
      plain.forEach((PropFieldKind kind, String key) {
        expect(
          CodecRegistry.typeKeyOfField(entry('f', kind)),
          key,
          reason: 'kind ${kind.name} must map to "$key"',
        );
      });
    });

    test('int/double spellings ride the isInteger / isDouble flags', () {
      expect(
        CodecRegistry.typeKeyOfField(
          entry('f', PropFieldKind.number, isInteger: true),
        ),
        'int',
      );
      expect(
        CodecRegistry.typeKeyOfField(
          entry('f', PropFieldKind.number, isDouble: true),
        ),
        'double',
      );
      expect(
        CodecRegistry.typeKeyOfField(
          entry('f', PropFieldKind.numberList, isInteger: true),
        ),
        'List<int>',
      );
      expect(
        CodecRegistry.typeKeyOfField(
          entry('f', PropFieldKind.numberList, isDouble: true),
        ),
        'List<double>',
      );
    });

    test('structural kinds map to the enum / nested class names', () {
      expect(
        CodecRegistry.typeKeyOfField(
          entry('f', PropFieldKind.enumerated, enumTypeName: 'TextAlign'),
        ),
        'TextAlign',
      );
      expect(
        CodecRegistry.typeKeyOfField(entry('f', PropFieldKind.enumerated)),
        'String',
        reason: 'an enum without a recorded type name falls back to String',
      );
      expect(
        CodecRegistry.typeKeyOfField(
          entry(
            'f',
            PropFieldKind.nestedProps,
            nested: nestedModel('SpanProps'),
          ),
        ),
        'SpanProps',
      );
      expect(
        CodecRegistry.typeKeyOfField(
          entry(
            'f',
            PropFieldKind.arrayOfNestedProps,
            nested: nestedModel('SpanProps'),
          ),
        ),
        'List<SpanProps>',
      );
    });

    test('writable fields map by scalar, with the enum name winning', () {
      expect(
        CodecRegistry.typeKeyOfField(
          entry('f', PropFieldKind.writable, scalar: ScalarType.string),
        ),
        'String',
      );
      expect(
        CodecRegistry.typeKeyOfField(
          entry('f', PropFieldKind.writable, scalar: ScalarType.boolean),
        ),
        'bool',
      );
      expect(
        CodecRegistry.typeKeyOfField(
          entry('f', PropFieldKind.writable, scalar: ScalarType.number),
        ),
        'num',
      );
      expect(
        CodecRegistry.typeKeyOfField(
          entry(
            'f',
            PropFieldKind.writable,
            scalar: ScalarType.number,
            isInteger: true,
          ),
        ),
        'int',
      );
      expect(
        CodecRegistry.typeKeyOfField(
          entry(
            'f',
            PropFieldKind.writable,
            scalar: ScalarType.number,
            isDouble: true,
          ),
        ),
        'double',
      );
      expect(
        CodecRegistry.typeKeyOfField(
          entry(
            'f',
            PropFieldKind.writable,
            scalar: ScalarType.string,
            enumTypeName: 'TextAlign',
          ),
        ),
        'TextAlign',
        reason:
            'a writable structural enum keys on the enum class, not the '
            'scalar',
      );
    });
  });
}
