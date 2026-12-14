/// S2.1 — contract tests for reading codecs out of annotations (D13).
///
/// D13 (verbatim): "The generator learns a codec in three ways. Static data
/// comes from constant evaluation of the annotation argument. `T` comes from the
/// supertype `A2uiCodec<T>` of that constant. The runtime reference is the source
/// text of the argument expression, repeated verbatim in the part file, so the
/// expression must resolve at the top level of the host library. A leaf codec
/// whose `schema` is not a final field set by a const constructor is a build
/// error that names the codec class."
///
/// The suite drives `PropsReader.readProps` over a real on-disk project resolved
/// against the REAL `package:a2uigen_annotation` (the harness in
/// `support/analyzer_harness.dart`), because the codec surface is URI-keyed:
/// `a2uiCodecChecker` / `a2uiExactCodecChecker` /
/// `a2uiConstrainedCodecChecker` match the classes `package:a2uigen_annotation`
/// declares, `_codecKind` recognizes a shipped codec by its declaring
/// `package:a2uigen_annotation/` URI, and the shipped constants (`string`,
/// `plainString`, `A2uiRawCodec`, the wrappers) only exist there. A synthetic
/// stand-in cannot produce a `shippedConstant`/`generatedConstant` classification
/// at all.
///
/// ## What is pinned
///
/// * **Reading** — every `CodecRefKind` shape: shipped top-level const, shipped
///   const named through a PREFIXED import, a shipped wrapper created inline, the
///   `A2uiExactCodec` wrapper, the `A2uiConstrainedCodec` wrapper, a user leaf
///   (final `schema` field, and `schema` through the const constructor), and a
///   const declared in a `.a2ui.g.dart` library. For each: `kind`, `schema`,
///   `typeArgument` (the `T` of the `A2uiCodec<T>` supertype),
///   `runtimeExpression` (the argument's verbatim source text), and
///   `codecClassName`.
/// * **Threading** — `PropFieldEntry.codec` on scalar and array fields,
///   `PropsModel.codecs` for the props-class-level `codecs:` list, and both null
///   / empty when no codec is declared.
/// * **D13 errors** — each build error's message names the props class, the
///   field (or the `codecs[i]` location), the offending codec, and the remedy.
///
/// ## EXPECTED-RED (implementation gaps these tests expose)
///
/// None of the gaps is papered over: the assertions are D13's requirements, not
/// the current behavior. The list is the historical gap ledger for this step —
/// each entry says whether the reader still has it, and every entry stays pinned
/// here either way so the behavior cannot drift back.
///
/// 1. CLOSED — `annotation_checkers.dart` pinned the codec checkers to
///    `package:a2uigen_annotation/src/codec.dart#…`, but only `A2uiCodec` lives
///    in `src/codec.dart`: `A2uiExactCodec`, `A2uiConstrainedCodec` and
///    `A2uiRawCodec` are declared in `src/codecs.dart` (plural). A checker
///    pinned to the wrong file matches nothing, so no wrapper could classify as
///    `exactWrapper`/`constrainedWrapper` — they fell through to the
///    `package:a2uigen_annotation/` URI branch and read as `shippedConstant`.
///    Still pinned here, so the pinning cannot drift back: "the codec class
///    checkers name the file the real package declares them in" and the two
///    wrapper kind tests.
/// 2. CLOSED — `AnnotationReader._readCodecSchema` read the schema with
///    `DartObject.getField('schema')`, and analyzer's `getField` returns ONLY
///    instance-field state (`DartObjectImpl.getField` → `state.fields[name]`,
///    analyzer-14.7.0) — it never invokes a getter. So a shipped codec that
///    exposes `schema` as a getter (`_PlainStringCodec`, `_StringCodec`, …) and
///    `A2uiConstrainedCodec` (whose `schema` getter merges `inner.schema` with
///    `traits`) read as "could not be read as a const map". Pinned by the
///    shipped-const and constrained-wrapper groups.
/// 3. CLOSED — `AnnotationReader._codecKind` used to recognize a generated codec
///    only through `constant.variable.library.uri`, and `DartObject.variable` is
///    NULL for a constant reached through an annotation field
///    (`DartObject.getField`): it is populated only for a constant folded
///    straight off a variable's own initializer, so a `.a2ui.g.dart` const read
///    as `userLeaf`. The reader now also keys on the declaring CODEC CLASS's
///    library URI and falls back to the variable recovered from the argument
///    expression (`_variableOfExpression`). Pinned by the generated-constant
///    group.
/// 4. CLOSED — a codec argument whose constant cannot be folded (a non-const
///    `final`, a call) reaches `_readCodecArg` as `null` and is reported "not a
///    const value", which is the right message for one. An INDEX expression is a
///    different case: `codecList[0]` does fold to a constant, and the
///    top-level-shape check runs on the expression BEFORE any fold, so it must
///    report "not a top-level codec reference" — the argument cannot be repeated
///    verbatim in the part file whatever its constant is. Pinned by the
///    `codecList[0]` error test.
///
/// ## Deliberately unpinned
///
/// `AnnotationReader._checkLeafSchemaFinalField` also reports "`schema` is not
/// final" and "no const constructor". Neither is reachable through a codec
/// constant the annotation can fold: a class with a const constructor cannot
/// declare a non-final instance field, and the runtime class of a folded const
/// instance always owns a const constructor (a `const` of a type without one is
/// an analyzer error, so the fixture cannot be written). The getter-only leaf
/// shape (pinned here) is the reachable spelling of D13's leaf rule.
library;

import 'dart:io' as io;

import 'package:a2uigen/src/annotation_checkers.dart'
    show
        a2uiCodecChecker,
        a2uiConstrainedCodecChecker,
        a2uiExactCodecChecker,
        a2uiRawCodecChecker;
import 'package:a2uigen/src/props_model.dart'
    show CodecRef, CodecRefKind, PropFieldEntry, PropFieldKind, PropsModel;
import 'package:a2uigen/src/props_reader.dart' show PropsReader;
import 'package:analyzer/dart/element/element.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:source_gen/source_gen.dart' show InvalidGenerationSourceError;

import 'support/analyzer_harness.dart';

// -----------------------------------------------------------------------------
// The fixture sources (real-package resolution)
// -----------------------------------------------------------------------------

/// The `common_types.json#/$defs/<name>` address prefix (raw string: the `$` is
/// literal).
const String kDefs = r'common_types.json#/$defs/';

/// The user codec classes and the top-level constants the read fixtures name.
///
/// Every leaf shape D13 describes is here: `schema` as a final field with a
/// const initializer (`ColorCodec`), and `schema` arriving through a const
/// constructor parameter (`SpanCodec`). The negative fixtures (not-a-codec,
/// getter-only `schema`, non-const value, a const LIST a verbatim reference
/// cannot spell) ride along so the error group reads one file.
const String kHostCodecsSource = r'''
import 'package:a2uigen_annotation/a2uigen_annotation.dart';

/// A user-authored leaf codec: `schema` is a final field set by a const
/// constructor — the D13-legal leaf shape.
final class ColorCodec extends A2uiCodec<String> {
  const ColorCodec();

  @override
  final Map<String, Object?> schema = const <String, Object?>{
    'type': 'string',
    'description': 'A hex color literal',
  };

  @override
  String? decode(Object? raw, A2uiCodecContext ctx) => raw as String?;

  @override
  Object? encode(String value, A2uiCodecContext ctx) => value;
}

/// The top-level const `codec:` names.
const ColorCodec colorCodec = ColorCodec();

/// A leaf codec whose schema arrives through the const constructor.
final class SpanCodec extends A2uiCodec<List<int>> {
  const SpanCodec(this.schema);

  @override
  final Map<String, Object?> schema;

  @override
  List<int>? decode(Object? raw, A2uiCodecContext ctx) => null;

  @override
  Object? encode(List<int> value, A2uiCodecContext ctx) => value;
}

const SpanCodec spanCodec = SpanCodec(<String, Object?>{'type': 'array'});

/// A leaf codec whose `schema` is a GETTER — not a final field set by a const
/// constructor, so D13 makes it a build error naming the codec class.
final class GetterCodec extends A2uiCodec<String> {
  const GetterCodec();

  @override
  Map<String, Object?> get schema => const <String, Object?>{'type': 'string'};

  @override
  String? decode(Object? raw, A2uiCodecContext ctx) => raw as String?;

  @override
  Object? encode(String value, A2uiCodecContext ctx) => value;
}

const GetterCodec getterCodec = GetterCodec();

/// Not a codec at all — D13: the value must implement `A2uiCodec<T>`.
final class NotCodec {
  const NotCodec();

  final String name = 'nope';
}

const NotCodec notCodec = NotCodec();

/// A non-const top-level value: constant evaluation cannot produce it.
final A2uiCodec<String> runtimeCodec = ColorCodec();

/// A call, not a const expression.
A2uiCodec<String> makeCodec() => ColorCodec();

/// A const LIST: a `codecs:` reference whose per-element source text the reader
/// cannot recover (the list is named by an identifier, not spelled as elements).
const List<A2uiCodec<Object?>> codecList = <A2uiCodec<Object?>>[colorCodec];
''';

/// The generated-codec library: its file name ends in `.a2ui.g.dart`, which is
/// what `CodecRefKind.generatedConstant` keys on (the codec *variable*'s library
/// URI). Declared as a standalone library rather than a `part` because verified
/// against analyzer 14.7.0: a top-level variable declared in a part reports its
/// `library.uri` as the part-OF host's URI, so a part-declared const could never
/// end in `.a2ui.g.dart`. A standalone generated library is the shape the check
/// can actually match.
const String kGeneratedCodecsSource = r'''
import 'package:a2uigen_annotation/a2uigen_annotation.dart';

/// The codec constant a generated part would declare for a props class.
final class GeneratedSpanCodec extends A2uiCodec<List<int>> {
  const GeneratedSpanCodec();

  @override
  final Map<String, Object?> schema = const <String, Object?>{
    'type': 'array',
    'items': <String, Object?>{'type': 'integer'},
  };

  @override
  List<int>? decode(Object? raw, A2uiCodecContext ctx) => null;

  @override
  Object? encode(List<int> value, A2uiCodecContext ctx) => value;
}

const A2uiCodec<List<int>> generatedSpanCodec = GeneratedSpanCodec();
''';

/// The props classes the POSITIVE reads ride: one per codec shape, so a failure
/// names exactly one shape.
///
/// The props classes are read through the nested route (`PropsReader.readProps`
/// on a class with no `@A2uiGenComponent`): no `build` method and no `$`-base
/// mixin is needed, only the primary constructor's named parameters. The source
/// is a RAW string so the `$`-free fixture text lands verbatim.
const String kCodecReadSource = r'''
import 'package:a2uigen_annotation/a2uigen_annotation.dart';
import 'package:a2uigen_annotation/a2uigen_annotation.dart' as shipped;
import 'package:my_app/generated_codecs.a2ui.g.dart';
import 'package:my_app/host_codecs.dart' as host;
import 'package:my_app/host_codecs.dart';

@A2uiGenProps()
abstract class ShippedConstProps({
  /// Heading
  @A2uiGenProp(codec: plainString) final String? title,
}) {}

@A2uiGenProps()
abstract class PrefixedShippedProps({
  /// Heading
  @A2uiGenProp(codec: shipped.string) final String? title,
}) {}

@A2uiGenProps()
abstract class ShippedWrapperProps({
  /// Anything
  @A2uiGenProp(codec: A2uiRawCodec(<String, Object?>{'type': 'object'}))
  final Object? payload,
}) {}

@A2uiGenProps()
abstract class UserLeafProps({
  /// Color
  @A2uiGenProp(codec: host.colorCodec) final String? color,
}) {}

@A2uiGenProps()
abstract class UserLeafCtorProps({
  /// Span
  @A2uiGenProp(codec: spanCodec) final List<int>? span,
}) {}

@A2uiGenProps()
abstract class ExactWrapperProps({
  /// Title
  @A2uiGenProp(codec: A2uiExactCodec(<String, Object?>{'type': 'string', 'maxLength': 8}, plainString))
  final String? title,
}) {}

/// The same wrapper with its type argument spelled: `A2uiExactCodec<T>`'s `T` is
/// not inferred from `inner` at a const creation inside an annotation, so this is
/// the spelling whose `A2uiCodec<T>` supertype reads `String`.
@A2uiGenProps()
abstract class ExactTypedWrapperProps({
  /// Title
  @A2uiGenProp(codec: A2uiExactCodec<String>(<String, Object?>{'type': 'string', 'maxLength': 8}, plainString))
  final String? title,
}) {}

@A2uiGenProps()
abstract class ConstrainedWrapperProps({
  /// Title
  @A2uiGenProp(codec: A2uiConstrainedCodec(plainString, <String, Object?>{'description': 'Constrained'}))
  final String? title,
}) {}

@A2uiGenProps()
abstract class GeneratedConstProps({
  /// Span
  @A2uiGenProp(codec: generatedSpanCodec)
  final List<int>? span,
}) {}

/// The props-class level `codecs:` list (D9 level 3), read into
/// `PropsModel.codecs`. The element spellings are kept on one line each so the
/// `runtimeExpression` text is unambiguous.
@A2uiGenProps(codecs: <A2uiCodec<Object?>>[
  colorCodec,
  A2uiRawCodec(<String, Object?>{'type': 'integer'}),
])
abstract class CodecsListProps({
  /// Heading
  @A2uiGenProp() final String? title,
}) {}

/// A codec threaded onto a non-scalar field kind.
@A2uiGenProps()
abstract class CodecOnListFieldProps({
  /// Items
  @A2uiGenProp(codec: spanCodec)
  final List<String>? items,
}) {}

/// No codec anywhere: neither a field `codec:` nor a class `codecs:`.
@A2uiGenProps()
abstract class NoCodecProps({
  /// Heading
  @A2uiGenProp() final String? title,
}) {}
''';

/// The props classes the D13 ERROR fixtures ride, one class per error so each
/// read throws exactly one message.
const String kCodecErrorSource = r'''
import 'package:a2uigen_annotation/a2uigen_annotation.dart';
import 'package:my_app/host_codecs.dart';

@A2uiGenProps()
abstract class NotConstCallProps({
  /// Color
  @A2uiGenProp(codec: makeCodec()) final String? color,
}) {}

@A2uiGenProps()
abstract class NotConstVariableProps({
  /// Color
  @A2uiGenProp(codec: runtimeCodec) final String? color,
}) {}

@A2uiGenProps()
abstract class NotACodecProps({
  /// Color
  @A2uiGenProp(codec: notCodec) final String? color,
}) {}

@A2uiGenProps()
abstract class IndexExpressionProps({
  /// Color
  @A2uiGenProp(codec: codecList[0]) final String? color,
}) {}

@A2uiGenProps()
abstract class LeafGetterSchemaProps({
  /// Color
  @A2uiGenProp(codec: getterCodec) final String? color,
}) {}

/// A `codecs:` list named by an identifier: no per-element source text exists.
@A2uiGenProps(codecs: codecList)
abstract class CodecsNamedListProps({
  /// Heading
  @A2uiGenProp() final String? title,
}) {}

/// The bad entry sits at index 1, so the message must name `codecs[1]`.
@A2uiGenProps(codecs: <A2uiCodec<Object?>>[colorCodec, notCodec])
abstract class CodecsBadElementProps({
  /// Heading
  @A2uiGenProp() final String? title,
}) {}
''';

// -----------------------------------------------------------------------------
// Helpers
// -----------------------------------------------------------------------------

/// Reads [propsClass] as a props model (the nested route: no
/// `@A2uiGenComponent`, so the component-side checks are skipped and the class's
/// own `@A2uiGenProps(codecs:)` list is read).
PropsModel readPropsModel(InterfaceElement propsClass) =>
    PropsReader().readProps(propsClass);

/// The props class named [className] in [library], failing the test when absent.
InterfaceElement propsClassNamed(LibraryElement library, String className) {
  final InterfaceElement? klass = library.getClass(className);
  expect(
    klass,
    isNotNull,
    reason: 'the fixture library declares no $className class',
  );
  return klass!;
}

/// The field named [name] of [model], failing the test when absent.
PropFieldEntry fieldNamed(PropsModel model, String name) {
  final PropFieldEntry? entry = model.fields
      .where((PropFieldEntry f) => f.name == name)
      .firstOrNull;
  expect(entry, isNotNull, reason: 'the model declares no field "$name"');
  return entry!;
}

/// [library] and every library reachable from it through imports and exports,
/// breadth-first (the same walk `AnnotationReader.visibleLibraries` performs,
/// inlined so this file does not import `annotation_reader.dart`).
Iterable<LibraryElement> _visibleLibraries(LibraryElement library) {
  final Set<LibraryElement> seen = <LibraryElement>{library};
  final List<LibraryElement> queue = <LibraryElement>[library];
  final List<LibraryElement> result = <LibraryElement>[];
  while (queue.isNotEmpty) {
    final LibraryElement current = queue.removeAt(0);
    result.add(current);
    for (final LibraryImport import in current.firstFragment.libraryImports) {
      if (import.importedLibrary case final LibraryElement imported) {
        if (seen.add(imported)) queue.add(imported);
      }
    }
    for (final LibraryExport export in current.firstFragment.libraryExports) {
      if (export.exportedLibrary case final LibraryElement exported) {
        if (seen.add(exported)) queue.add(exported);
      }
    }
  }
  return result;
}

/// The class named [name] in ANY library visible from [library] — the route to
/// the REAL `package:a2uigen_annotation` declarations the checkers must match.
InterfaceElement? declaredInAnyVisibleLibrary(
  LibraryElement library,
  String name,
) {
  for (final LibraryElement visible in _visibleLibraries(library)) {
    final InterfaceElement? klass = visible.getClass(name);
    if (klass != null) return klass;
  }
  return null;
}

/// Asserts [body] throws an [InvalidGenerationSourceError] whose message names
/// the props class, the field/location, and every fragment in [fragments] —
/// D13's required message shape (class, field, remedy).
void expectCodecError(
  void Function() body, {
  required String className,
  required String location,
  required List<String> fragments,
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
    reason: 'expected an InvalidGenerationSourceError, got $thrown',
  );
  final InvalidGenerationSourceError error =
      thrown! as InvalidGenerationSourceError;
  expect(
    error.element?.name,
    className,
    reason:
        'the error must be reported against the props class: ${error.message}',
  );
  expect(
    error.message,
    contains('field "$location"'),
    reason: 'the message must name the field/list location: ${error.message}',
  );
  expect(
    error.message,
    contains('@A2uiGenProps class "$className"'),
    reason: 'the message must name the props class: ${error.message}',
  );
  for (final String fragment in fragments) {
    expect(
      error.message,
      contains(fragment),
      reason: 'the message must contain "$fragment": ${error.message}',
    );
  }
}

void main() {
  late final io.Directory project;
  late final LibraryElement readLib;
  late final LibraryElement errorLib;

  setUpAll(() async {
    project = writeRealPackageProject(<String, String>{
      'lib/host_codecs.dart': kHostCodecsSource,
      'lib/generated_codecs.a2ui.g.dart': kGeneratedCodecsSource,
      'lib/codec_read.dart': kCodecReadSource,
      'lib/codec_error.dart': kCodecErrorSource,
    });
    readLib = await resolveProjectLibrary(project.path, 'lib/codec_read.dart');
    errorLib = await resolveProjectLibrary(
      project.path,
      'lib/codec_error.dart',
    );
  });

  // =========================================================================
  // 0. The checkers the classifier keys on match the real declarations.
  // =========================================================================

  group('the codec class checkers hit the real package declarations', () {
    test('A2uiCodec matches the shipped base class', () async {
      final InterfaceElement? codec = declaredInAnyVisibleLibrary(
        readLib,
        'A2uiCodec',
      );
      expect(
        codec,
        isNotNull,
        reason: 'A2uiCodec must be visible from the host',
      );
      expect(
        a2uiCodecChecker.isExactly(codec!),
        isTrue,
        reason:
            'a2uiCodecChecker must match the class package:a2uigen_annotation '
            'declares: $a2uiCodecChecker',
      );
    });

    test(
      'the wrapper checkers name the file the real package declares them in',
      () {
        // A2uiExactCodec / A2uiConstrainedCodec / A2uiRawCodec live in
        // `package:a2uigen_annotation/src/codecs.dart` (plural); only A2uiCodec
        // lives in `src/codec.dart`. A checker pinned to the wrong file matches
        // nothing, so no wrapper can ever classify as exactWrapper or
        // constrainedWrapper.
        final InterfaceElement? exact = declaredInAnyVisibleLibrary(
          readLib,
          'A2uiExactCodec',
        );
        final InterfaceElement? constrained = declaredInAnyVisibleLibrary(
          readLib,
          'A2uiConstrainedCodec',
        );
        final InterfaceElement? raw = declaredInAnyVisibleLibrary(
          readLib,
          'A2uiRawCodec',
        );
        expect(exact, isNotNull);
        expect(constrained, isNotNull);
        expect(raw, isNotNull);
        expect(
          a2uiExactCodecChecker.isExactly(exact!),
          isTrue,
          reason:
              'a2uiExactCodecChecker is spelled $a2uiExactCodecChecker but '
              'A2uiExactCodec is declared in '
              'package:a2uigen_annotation/src/codecs.dart',
        );
        expect(
          a2uiConstrainedCodecChecker.isExactly(constrained!),
          isTrue,
          reason:
              'a2uiConstrainedCodecChecker is spelled '
              '$a2uiConstrainedCodecChecker but A2uiConstrainedCodec is '
              'declared in package:a2uigen_annotation/src/codecs.dart',
        );
        expect(
          a2uiRawCodecChecker.isExactly(raw!),
          isTrue,
          reason:
              'a2uiRawCodecChecker is spelled $a2uiRawCodecChecker but '
              'A2uiRawCodec is declared in package:a2uigen_annotation/src/codecs.dart',
        );
      },
    );
  });

  // =========================================================================
  // 1. Shipped codecs.
  // =========================================================================

  group('reading a shipped constant codec', () {
    test('the kind, T, runtime reference and class name of plainString', () {
      final PropsModel model = readPropsModel(
        propsClassNamed(readLib, 'ShippedConstProps'),
      );
      final CodecRef? codec = fieldNamed(model, 'title').codec;
      expect(codec, isNotNull, reason: 'codec: plainString must read');
      expect(codec!.kind, CodecRefKind.shippedConstant);
      // The constant's RUNTIME type is the concrete implementation class, which
      // is private to the package; the diagnostics name that class.
      expect(codec.codecClassName, '_PlainStringCodec');
      expect(codec.typeArgument, 'String');
      expect(
        codec.runtimeExpression,
        'plainString',
        reason: 'the runtime reference is the argument expression source text',
      );
    });

    test('the static data is the shipped DynamicString schema map', () {
      final PropsModel model = readPropsModel(
        propsClassNamed(readLib, 'ShippedConstProps'),
      );
      final CodecRef? codec = fieldNamed(model, 'title').codec;
      expect(
        codec?.schema,
        <String, Object?>{'type': 'string'},
        reason:
            'plainString owns the plain scalar schema; constant evaluation must '
            'read it even though the shipped codec exposes `schema` as a getter',
      );
    });

    test('a shipped const named through a prefixed import keeps its source text', () {
      // `codec: shipped.string` — the expression text must be repeated verbatim
      // (it is what lands in the part file), and T comes from A2uiCodec<String>.
      final PropsModel model = readPropsModel(
        propsClassNamed(readLib, 'PrefixedShippedProps'),
      );
      final CodecRef? codec = fieldNamed(model, 'title').codec;
      expect(codec, isNotNull);
      expect(codec!.kind, CodecRefKind.shippedConstant);
      expect(codec.codecClassName, '_StringCodec');
      expect(codec.runtimeExpression, 'shipped.string');
      expect(codec.typeArgument, 'String');
      expect(codec.schema, <String, Object?>{
        'oneOf': <Object?>[
          <String, Object?>{'type': 'string'},
          <String, Object?>{
            'type': 'object',
            'properties': <String, Object?>{
              '@path': <String, Object?>{'type': 'string'},
            },
            'required': <Object?>['@path'],
            'commonTypesRef': '${kDefs}DataBinding',
          },
          <String, Object?>{
            'type': 'object',
            'properties': <String, Object?>{
              '@call': <String, Object?>{'type': 'string'},
            },
            'required': <Object?>['@call'],
            'commonTypesRef': '${kDefs}FunctionCall',
          },
        ],
        'commonTypesRef': '${kDefs}DynamicString',
      }, reason: 'the complete static schema of the shipped `string` codec');
    });

    test('a shipped wrapper created inline reads its own const schema', () {
      final PropsModel model = readPropsModel(
        propsClassNamed(readLib, 'ShippedWrapperProps'),
      );
      final CodecRef? codec = fieldNamed(model, 'payload').codec;
      expect(codec, isNotNull);
      expect(codec!.kind, CodecRefKind.shippedConstant);
      expect(codec.codecClassName, 'A2uiRawCodec');
      expect(codec.typeArgument, 'Object?');
      expect(
        codec.runtimeExpression,
        "A2uiRawCodec(<String, Object?>{'type': 'object'})",
        reason: 'the whole creation expression is the runtime reference',
      );
      expect(codec.schema, <String, Object?>{'type': 'object'});
    });
  });

  // =========================================================================
  // 2. User leaf codecs.
  // =========================================================================

  group('reading a user leaf codec', () {
    test('a top-level const leaf with a final schema field', () {
      final PropsModel model = readPropsModel(
        propsClassNamed(readLib, 'UserLeafProps'),
      );
      final CodecRef? codec = fieldNamed(model, 'color').codec;
      expect(codec, isNotNull);
      expect(
        codec!.kind,
        CodecRefKind.userLeaf,
        reason: 'a host-declared codec class is a user leaf, never shipped',
      );
      expect(codec.codecClassName, 'ColorCodec');
      expect(codec.typeArgument, 'String');
      expect(
        codec.runtimeExpression,
        'host.colorCodec',
        reason: 'a prefixed top-level const reference is preserved verbatim',
      );
      expect(codec.schema, <String, Object?>{
        'type': 'string',
        'description': 'A hex color literal',
      });
    });

    test('a leaf whose schema is set by the const constructor parameter', () {
      final PropsModel model = readPropsModel(
        propsClassNamed(readLib, 'UserLeafCtorProps'),
      );
      final CodecRef? codec = fieldNamed(model, 'span').codec;
      expect(codec, isNotNull);
      expect(codec!.kind, CodecRefKind.userLeaf);
      expect(codec.codecClassName, 'SpanCodec');
      expect(codec.typeArgument, 'List<int>');
      expect(codec.runtimeExpression, 'spanCodec');
      expect(codec.schema, <String, Object?>{'type': 'array'});
    });
  });

  // =========================================================================
  // 3. Generated constants.
  // =========================================================================

  group('reading a generated codec constant', () {
    test('a const declared in a .a2ui.g.dart library is generatedConstant', () {
      final PropsModel model = readPropsModel(
        propsClassNamed(readLib, 'GeneratedConstProps'),
      );
      final CodecRef? codec = fieldNamed(model, 'span').codec;
      expect(codec, isNotNull);
      expect(
        codec!.kind,
        CodecRefKind.generatedConstant,
        reason:
            'the codec VARIABLE is declared in a library whose URI ends in '
            '.a2ui.g.dart (gap 3: DartObject.variable is null on the '
            'annotation-reached constant, so the reader must also key on the '
            'declaring codec class URI / the variable of the expression)',
      );
      expect(codec.codecClassName, 'GeneratedSpanCodec');
      expect(codec.typeArgument, 'List<int>');
      expect(codec.runtimeExpression, 'generatedSpanCodec');
      expect(codec.schema, <String, Object?>{
        'type': 'array',
        'items': <String, Object?>{'type': 'integer'},
      });
    });
  });

  // =========================================================================
  // 4. Wrappers.
  // =========================================================================

  group('reading the A2uiExactCodec wrapper', () {
    test(
      'its schema is used verbatim and its runtime reference is verbatim',
      () {
        final PropsModel model = readPropsModel(
          propsClassNamed(readLib, 'ExactWrapperProps'),
        );
        final CodecRef? codec = fieldNamed(model, 'title').codec;
        expect(codec, isNotNull);
        expect(
          codec!.schema,
          <String, Object?>{'type': 'string', 'maxLength': 8},
          reason: 'the exact wrapper owns its schema verbatim (a final field)',
        );
        expect(
          codec.runtimeExpression,
          'A2uiExactCodec(<String, Object?>{\'type\': \'string\', '
          '\'maxLength\': 8}, plainString)',
          reason: 'the whole creation expression is repeated verbatim',
        );
      },
    );

    test('the constant\'s own A2uiCodec<T> supertype supplies T', () {
      // D13: "`T` comes from the supertype `A2uiCodec<T>` of that constant."
      // `A2uiExactCodec<T>`'s `T` is NOT inferred from `inner` at a const
      // creation, so the bare spelling's constant is `A2uiExactCodec<Object?>`
      // and the explicit spelling's is `A2uiExactCodec<String>`: the reader
      // reports the supertype argument of each, verbatim.
      final CodecRef bare = fieldNamed(
        readPropsModel(propsClassNamed(readLib, 'ExactWrapperProps')),
        'title',
      ).codec!;
      expect(bare.typeArgument, 'Object?');
      final CodecRef explicit = fieldNamed(
        readPropsModel(propsClassNamed(readLib, 'ExactTypedWrapperProps')),
        'title',
      ).codec!;
      expect(
        explicit.typeArgument,
        'String',
        reason: 'a spelled type argument is the constant\'s A2uiCodec<T>',
      );
      expect(explicit.codecClassName, 'A2uiExactCodec');
      expect(explicit.schema, <String, Object?>{
        'type': 'string',
        'maxLength': 8,
      });
    });

    test('it classifies as exactWrapper', () {
      final PropsModel model = readPropsModel(
        propsClassNamed(readLib, 'ExactWrapperProps'),
      );
      final CodecRef? codec = fieldNamed(model, 'title').codec;
      expect(
        codec?.kind,
        CodecRefKind.exactWrapper,
        reason:
            'A2uiExactCodec is the exact-wrapper shape; classifying it as a '
            'shipped constant loses the wrapper distinction D13 records '
            '(the checker must name src/codecs.dart, where the class is '
            'declared)',
      );
      expect(codec?.codecClassName, 'A2uiExactCodec');
    });
  });

  group('reading the A2uiConstrainedCodec wrapper', () {
    test('its runtime reference is the whole creation expression', () {
      final PropsModel model = readPropsModel(
        propsClassNamed(readLib, 'ConstrainedWrapperProps'),
      );
      final CodecRef? codec = fieldNamed(model, 'title').codec;
      expect(codec, isNotNull);
      expect(
        codec!.runtimeExpression,
        'A2uiConstrainedCodec(plainString, <String, Object?>{'
        '\'description\': \'Constrained\'})',
      );
      expect(codec.codecClassName, 'A2uiConstrainedCodec');
    });

    test('its schema is traits merged over the inner schema', () {
      final PropsModel model = readPropsModel(
        propsClassNamed(readLib, 'ConstrainedWrapperProps'),
      );
      final CodecRef? codec = fieldNamed(model, 'title').codec;
      expect(codec, isNotNull);
      // D12/D13: the constrained wrapper owns
      // `<...inner.schema, ...traits>` (shallow at the top level). Neither half
      // is instance-field state: `plainString`'s `_PlainStringCodec` exposes
      // `schema` as a getter and so does the wrapper, so a `getField`-only read
      // finds nothing (see gap 2 in the library doc comment).
      expect(codec!.schema, <String, Object?>{
        'type': 'string',
        'description': 'Constrained',
      });
      expect(codec.typeArgument, 'Object?');
    });

    test('it classifies as constrainedWrapper', () {
      final PropsModel model = readPropsModel(
        propsClassNamed(readLib, 'ConstrainedWrapperProps'),
      );
      final CodecRef? codec = fieldNamed(model, 'title').codec;
      expect(
        codec?.kind,
        CodecRefKind.constrainedWrapper,
        reason: 'A2uiConstrainedCodec is the constrained-wrapper shape',
      );
      expect(codec?.codecClassName, 'A2uiConstrainedCodec');
    });
  });

  // =========================================================================
  // 5. Threading: fields, the props-class list, absence.
  // =========================================================================

  group('codecs are threaded onto the model', () {
    test('every wrapper/leaf shape lands on its own field entry', () {
      final PropsModel model = readPropsModel(
        propsClassNamed(readLib, 'CodecOnListFieldProps'),
      );
      final PropFieldEntry items = fieldNamed(model, 'items');
      // The array field still classifies by Dart type; the codec rides the entry.
      expect(items.kind, PropFieldKind.stringList);
      expect(items.codec, isNotNull);
      expect(items.codec?.kind, CodecRefKind.userLeaf);
      expect(items.codec?.codecClassName, 'SpanCodec');
      expect(items.codec?.runtimeExpression, 'spanCodec');
    });

    test('the props-class codecs: list reads every element in order', () {
      final PropsModel model = readPropsModel(
        propsClassNamed(readLib, 'CodecsListProps'),
      );
      expect(model.codecs, hasLength(2));
      expect(model.codecs[0].kind, CodecRefKind.userLeaf);
      expect(model.codecs[0].codecClassName, 'ColorCodec');
      expect(model.codecs[0].runtimeExpression, 'colorCodec');
      expect(model.codecs[0].typeArgument, 'String');
      expect(model.codecs[1].kind, CodecRefKind.shippedConstant);
      expect(model.codecs[1].codecClassName, 'A2uiRawCodec');
      expect(
        model.codecs[1].runtimeExpression,
        "A2uiRawCodec(<String, Object?>{'type': 'integer'})",
      );
      expect(model.codecs[1].schema, <String, Object?>{'type': 'integer'});
      // A class-level registration is not a field-level codec.
      expect(fieldNamed(model, 'title').codec, isNull);
    });

    test('no codec declared reads as null / empty', () {
      final PropsModel model = readPropsModel(
        propsClassNamed(readLib, 'NoCodecProps'),
      );
      expect(fieldNamed(model, 'title').codec, isNull);
      expect(model.codecs, isEmpty);
    });
  });

  // =========================================================================
  // 6. D13 build errors.
  // =========================================================================

  group('D13 errors name the class, the field, and the remedy', () {
    test('a codec argument that is not const-evaluable (a call)', () {
      expectCodecError(
        () => readPropsModel(propsClassNamed(errorLib, 'NotConstCallProps')),
        className: 'NotConstCallProps',
        location: 'color',
        fragments: <String>[
          'codec: makeCodec()',
          'not a const value the generator can evaluate',
          'Make the codec a const expression',
          'resolves at the top level of the host library',
        ],
      );
    });

    test('a codec argument that names a non-const top-level value', () {
      expectCodecError(
        () =>
            readPropsModel(propsClassNamed(errorLib, 'NotConstVariableProps')),
        className: 'NotConstVariableProps',
        location: 'color',
        fragments: <String>[
          'codec: runtimeCodec',
          'not a const value the generator can evaluate',
          'top-level const or a const constructor invocation',
        ],
      );
    });

    test('a codec value that does not implement A2uiCodec<T>', () {
      expectCodecError(
        () => readPropsModel(propsClassNamed(errorLib, 'NotACodecProps')),
        className: 'NotACodecProps',
        location: 'color',
        fragments: <String>[
          'codec: notCodec',
          'NotCodec does not implement A2uiCodec<T>',
          'Use a codec that extends A2uiCodec<T>',
        ],
      );
    });

    test('a codec expression that is not a top-level reference', () {
      // `codecList[0]` cannot be repeated verbatim in the part file as a
      // top-level codec reference — that is what D13's top-level rule is for.
      // The constant DOES fold (it is a const list), so the shape check must
      // fire on the expression and report the top-level message, not "not a
      // const value" (see gap 4 in the library doc comment).
      expectCodecError(
        () => readPropsModel(propsClassNamed(errorLib, 'IndexExpressionProps')),
        className: 'IndexExpressionProps',
        location: 'color',
        fragments: <String>[
          'codec: codecList[0]',
          'is not a top-level codec reference',
          'repeated verbatim in the generated part file',
          'resolves at the top level of the host library',
        ],
      );
    });

    test('a leaf codec whose schema is a getter, not a final field', () {
      expectCodecError(
        () =>
            readPropsModel(propsClassNamed(errorLib, 'LeafGetterSchemaProps')),
        className: 'LeafGetterSchemaProps',
        location: 'color',
        fragments: <String>[
          'codec: GetterCodec',
          'GetterCodec does not declare a `schema` field',
          "A leaf codec's `schema` must be a final field set by a const "
              'constructor',
        ],
      );
    });

    test('a codecs: list named by an identifier has no verbatim element text', () {
      expectCodecError(
        () => readPropsModel(propsClassNamed(errorLib, 'CodecsNamedListProps')),
        className: 'CodecsNamedListProps',
        location: 'codecs[0]',
        fragments: <String>[
          'declares a codec: but the codec expression could not be read',
          'Provide a const A2uiCodec expression that resolves at the top level '
              'of the host library',
        ],
      );
    });

    test('a codecs: element that is not a codec names its list index', () {
      expectCodecError(
        () =>
            readPropsModel(propsClassNamed(errorLib, 'CodecsBadElementProps')),
        className: 'CodecsBadElementProps',
        location: 'codecs[1]',
        fragments: <String>[
          'codec: notCodec',
          'NotCodec does not implement A2uiCodec<T>',
          'Use a codec that extends A2uiCodec<T>',
        ],
      );
    });
  });
}
