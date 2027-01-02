library;

import 'dart:io' as io;

import 'package:a2uigen/src/code_emitter.dart';
import 'package:a2uigen/src/props_model.dart'
    show
        A2uiReturnType,
        CodecRef,
        CodecRefKind,
        FunctionModel,
        PropFieldEntry,
        PropFieldKind,
        ReturnAnnotation;
import 'package:a2uigen/src/props_reader.dart' show PropsReader;
import 'package:analyzer/dart/element/element.dart';
import 'package:test/test.dart';
import 'package:source_gen/source_gen.dart' show InvalidGenerationSourceError;

import 'support/analyzer_harness.dart';

/// The array() return codec is an ITEM codec: `TitlesCodec` is an
/// `A2uiCodec<String>` for the `List<String>` return — the same element-codec
/// convention an args field uses (D10).
const String kSource = r'''
import 'package:a2uigen_annotation/a2uigen_annotation.dart';

final class TitlesCodec extends A2uiCodec<String> {
  const TitlesCodec();

  @override
  final Map<String, Object?> schema = const <String, Object?>{
    'type': 'string',
    'maxLength': 12,
  };

  @override
  String? decode(Object? raw, A2uiCodecContext ctx) => raw as String?;

  @override
  Object? encode(String value, A2uiCodecContext ctx) => value;
}

const TitlesCodec titlesCodec = TitlesCodec();

class DataContext {}

abstract class FunctionImplementation {}

abstract class $ListTitles extends FunctionImplementation {}

@A2uiGenFunction('listTitles',
    returnType: A2uiFunctionReturn.array(codec: titlesCodec))
class ListTitlesFunction extends $ListTitles {
  const ListTitlesFunction();

  static List<String> call({
    /// The upper bound on how many titles to list.
    required int count,
    DataContext? dataContext,
  }) => List<String>.filled(count, 'title');
}

abstract class $Mismatch extends FunctionImplementation {}

/// The codec's item type is String, but the call() returns List<int>: the
/// item codec must match the element type of the returned List.
@A2uiGenFunction('mismatch',
    returnType: A2uiFunctionReturn.array(codec: titlesCodec))
class MismatchFunction extends $Mismatch {
  const MismatchFunction();

  static List<int> call({
    /// The upper bound on how many numbers to list.
    required int count,
    DataContext? dataContext,
  }) => List<int>.filled(count, 0);
}

abstract class $NullableItems extends FunctionImplementation {}

/// The codec is a non-nullable item codec (A2uiCodec<String>), but the call()
/// returns List<String?>: a null item would crash the per-item `as String`
/// cast, so this combination is rejected.
@A2uiGenFunction('nullableItems',
    returnType: A2uiFunctionReturn.array(codec: titlesCodec))
class NullableItemsFunction extends $NullableItems {
  const NullableItemsFunction();

  static List<String?> call({
    /// The upper bound on how many titles to list.
    required int count,
    DataContext? dataContext,
  }) => List<String?>.filled(count, 'title');
}
''';

void main() {
  late final io.Directory project;
  late final LibraryElement lib;

  setUpAll(() async {
    project = writeRealPackageProject(<String, String>{
      'lib/array_return_codec.dart': kSource,
    });
    lib = await resolveProjectLibrary(
      project.path,
      'lib/array_return_codec.dart',
    );
  });

  FunctionModel readFunction(String className) {
    final InterfaceElement? klass = lib.getClass(className);
    expect(
      klass,
      isNotNull,
      reason: 'the fixture library declares no $className class',
    );
    return PropsReader().readFunction(klass!);
  }

  test('array(codec:) reaches the model with the ITEM codec set', () {
    final FunctionModel model = readFunction('ListTitlesFunction');

    expect(model.declaredReturnVariant, 'array');
    expect(model.returnTypeDeclared, isTrue);

    expect(
      model.returnCodec,
      isNotNull,
      reason: 'the array(codec:) annotation must read onto returnCodec',
    );
    expect(
      model.returnCodec!.typeArgument,
      'String',
      reason: 'the array codec is the ITEM type, never the whole list type',
    );
    expect(model.returnCodec!.runtimeExpression, 'titlesCodec');
    expect(model.returnCodec!.codecClassName, 'TitlesCodec');

    expect(
      model.resolvedReturnCodec,
      isNotNull,
      reason: 'the declared codec must survive resolution unchanged',
    );
    expect(model.resolvedReturnCodec!.typeArgument, 'String');
    expect(
      model.resolvedReturnCodec!.runtimeExpression,
      'titlesCodec',
      reason: 'the codec expression is emitted verbatim into the part file',
    );
  });

  test('the emitted chunk carries the array(codec:) literal and the per-item '
      'encode body', () {
    final FunctionModel model = readFunction('ListTitlesFunction');
    final String chunk = CodeEmitter().emitFunction(model);

    // The FunctionSpec literal repeats the declared codec.
    expect(
      chunk,
      contains('A2uiFunctionReturn.array(codec: titlesCodec)'),
      reason:
          'the emitted spec must repeat the declared codec so the generated '
          'FunctionSpec carries it',
    );
    // The wire type stays the plain array enum member.
    expect(chunk, contains('returnType: A2uiReturnType.array,'));

    // The execute body encodes EVERY ITEM of the typed Dart result through
    // the item codec (the D10 element convention), not the whole list.
    expect(
      chunk,
      contains('final __result = ListTitlesFunction.call('),
      reason: 'the body result must be bound for the encode step',
    );
    expect(
      chunk,
      contains('.map((Object? __item) =>'),
      reason: 'the encode step must map over the returned list items',
    );
    expect(
      chunk,
      contains('titlesCodec.encode('),
      reason: 'each item must be encoded through the declared item codec',
    );
    expect(
      chunk,
      contains('__item as String,'),
      reason: 'each item must be cast to the codec ITEM type',
    );
    expect(
      chunk,
      contains('.toList();'),
      reason: 'the mapped items must be collected back into a list',
    );
    expect(
      chunk,
      contains("A2uiFunctionCodecContext(key: 'return', args: raw,"),
      reason: 'the encode step must carry the return-keyed codec context',
    );
    expect(
      chunk,
      isNot(contains('__result as String,')),
      reason:
          'the whole list must never be cast to the item codec type: the '
          'codec is the item type, not the list type',
    );
  });

  test('an item codec type mismatch on array() fails the build', () {
    Object? thrown;
    try {
      readFunction('MismatchFunction');
    } on Object catch (error) {
      thrown = error;
    }
    expect(
      thrown,
      isA<InvalidGenerationSourceError>(),
      reason: 'a codec/item-type mismatch must fail the build: $thrown',
    );
    final InvalidGenerationSourceError error =
        thrown! as InvalidGenerationSourceError;
    expect(
      error.element?.name,
      'call',
      reason: 'the error must be reported against the call() body: '
          '${error.message}',
    );
    expect(
      error.message,
      contains('array() return codec'),
      reason: 'the message must name the array variant: ${error.message}',
    );
    expect(
      error.message,
      contains('item type "String"'),
      reason: 'the message must name the codec item type: ${error.message}',
    );
    expect(
      error.message,
      contains('must match the item type'),
      reason: 'the message must state the remedy: ${error.message}',
    );
  });

  test('a non-nullable item codec on a nullable element list fails the build', () {
    Object? thrown;
    try {
      readFunction('NullableItemsFunction');
    } on Object catch (error) {
      thrown = error;
    }
    expect(
      thrown,
      isA<InvalidGenerationSourceError>(),
      reason: 'a non-nullable item codec on a nullable element list must '
          'fail the build: $thrown',
    );
    final InvalidGenerationSourceError error =
        thrown! as InvalidGenerationSourceError;
    expect(
      error.element?.name,
      'call',
      reason: 'the error must be reported against the call() body: '
          '${error.message}',
    );
    expect(
      error.message,
      contains('items are nullable'),
      reason: 'the message must name the nullable item problem: '
          '${error.message}',
    );
    expect(
      error.message,
      contains('A2uiCodec<String?>'),
      reason: 'the message must state the nullable-codec remedy: '
          '${error.message}',
    );
  });

  group('the return-annotation model shape', () {
    test('ReturnAnnotation.isArray keys the array variant', () {
      const ReturnAnnotation array = ReturnAnnotation(
        wireType: A2uiReturnType.array,
        variantName: 'array',
      );
      expect(array.isArray, isTrue);
      expect(array.isObject, isFalse);

      const ReturnAnnotation object = ReturnAnnotation(
        wireType: A2uiReturnType.object,
        variantName: 'object',
      );
      expect(object.isObject, isTrue);
      expect(object.isArray, isFalse);
    });

    test('a hand-built model emits the literal from returnCodec alone', () {
      const CodecRef codec = CodecRef(
        kind: CodecRefKind.userLeaf,
        schema: <String, Object?>{'type': 'string'},
        typeArgument: 'String',
        runtimeExpression: 'titlesCodec',
        codecClassName: 'TitlesCodec',
      );
      final FunctionModel model = FunctionModel(
        functionName: 'listTitles',
        argsClassName: 'ListTitlesArgs',
        functionClassName: 'ListTitlesFunction',
        functionBaseName: r'$ListTitlesFunction',
        bodyName: 'call',
        bodyReturnType: 'List<String>',
        fields: <PropFieldEntry>[
          PropFieldEntry(
            name: 'count',
            kind: PropFieldKind.number,
            required: true,
            nullable: false,
            isInteger: true,
          ),
        ],
        returnType: A2uiReturnType.array,
        directParams: true,
        returnCodec: codec,
        resolvedReturnCodec: codec,
        declaredReturnVariant: 'array',
      );
      final String chunk = CodeEmitter().emitFunction(model);

      expect(chunk, contains('A2uiFunctionReturn.array(codec: titlesCodec)'));
      expect(chunk, contains('titlesCodec.encode('));
      expect(chunk, contains('__item as String,'));
      expect(
        chunk,
        isNot(contains('A2uiFunctionReturn.array()')),
        reason: 'the codec spelling must replace the bare array() literal',
      );
    });

    test('array() without a codec emits the bare literal', () {
      final FunctionModel model = FunctionModel(
        functionName: 'listTitles',
        argsClassName: 'ListTitlesArgs',
        functionClassName: 'ListTitlesFunction',
        functionBaseName: r'$ListTitlesFunction',
        bodyName: 'call',
        bodyReturnType: 'List<Map<String, Object?>>',
        fields: <PropFieldEntry>[],
        returnType: A2uiReturnType.array,
        directParams: true,
      );
      final String chunk = CodeEmitter().emitFunction(model);

      expect(chunk, contains('A2uiFunctionReturn.array()'));
      expect(chunk, isNot(contains('.encode(')));
    });
  });
}