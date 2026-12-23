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
import 'package:test/test.dart';
import 'package:source_gen/source_gen.dart' show InvalidGenerationSourceError;

import 'support/analyzer_harness.dart';

const String kDefs = r'common_types.json#/$defs/';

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

PropsModel readPropsModel(InterfaceElement propsClass) =>
    PropsReader().readProps(propsClass);

InterfaceElement propsClassNamed(LibraryElement library, String className) {
  final InterfaceElement? klass = library.getClass(className);
  expect(
    klass,
    isNotNull,
    reason: 'the fixture library declares no $className class',
  );
  return klass!;
}

PropFieldEntry fieldNamed(PropsModel model, String name) {
  final PropFieldEntry? entry = model.fields
      .where((PropFieldEntry f) => f.name == name)
      .firstOrNull;
  expect(entry, isNotNull, reason: 'the model declares no field "$name"');
  return entry!;
}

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

  group('reading a shipped constant codec', () {
    test('the kind, T, runtime reference and class name of plainString', () {
      final PropsModel model = readPropsModel(
        propsClassNamed(readLib, 'ShippedConstProps'),
      );
      final CodecRef? codec = fieldNamed(model, 'title').codec;
      expect(codec, isNotNull, reason: 'codec: plainString must read');
      expect(codec!.kind, CodecRefKind.shippedConstant);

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

    test(
      'a shipped const named through a prefixed import keeps its source text',
      () {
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
      },
    );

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

  group('codecs are threaded onto the model', () {
    test('every wrapper/leaf shape lands on its own field entry', () {
      final PropsModel model = readPropsModel(
        propsClassNamed(readLib, 'CodecOnListFieldProps'),
      );
      final PropFieldEntry items = fieldNamed(model, 'items');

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
