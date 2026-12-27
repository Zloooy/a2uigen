library;

import 'dart:io' as io;

import 'package:a2uigen/src/props_model.dart'
    show FunctionModel, PropFieldEntry;
import 'package:a2uigen/src/props_reader.dart' show PropsReader;
import 'package:a2uigen/src/schema_assembler.dart' show SchemaAssembler;
import 'package:analyzer/dart/element/element.dart';
import 'package:test/test.dart';

import 'support/analyzer_harness.dart';

/// A user leaf codec for `String` with a distinctive schema.
const String kReproSource = r'''
import 'package:a2uigen_annotation/a2uigen_annotation.dart';

final class TitleCodec extends A2uiCodec<String> {
  const TitleCodec();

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

const TitleCodec titleCodec = TitleCodec();

final class FlagsCodec extends A2uiCodec<List<bool>> {
  const FlagsCodec();

  @override
  final Map<String, Object?> schema = const <String, Object?>{
    'type': 'array',
    'items': <String, Object?>{'type': 'boolean'},
    'minItems': 1,
  };

  @override
  List<bool>? decode(Object? raw, A2uiCodecContext ctx) => null;

  @override
  Object? encode(List<bool> value, A2uiCodecContext ctx) => value;
}

const FlagsCodec flagsCodec = FlagsCodec();

class DataContext {}

abstract class FunctionImplementation {}

abstract class $Greet extends FunctionImplementation {}

@A2uiGenFunction('greet', returnType: A2uiReturnType.string,
    codecs: <A2uiCodec<Object?>>[titleCodec])
class GreetFunction extends $Greet {
  const GreetFunction();

  static String call({
    /// The greeting text.
    required String name,
    DataContext? dataContext,
  }) => name;
}

abstract class $Vote extends FunctionImplementation {}

@A2uiGenFunction('vote', returnType: A2uiReturnType.boolean,
    codecs: <A2uiCodec<Object?>>[flagsCodec])
class VoteFunction extends $Vote {
  const VoteFunction();

  static bool call({
    /// The votes to tally.
    required List<bool> ballots,
    DataContext? dataContext,
  }) => ballots.any((bool b) => b);
}
''';

void main() {
  late final io.Directory project;
  late final LibraryElement lib;

  setUpAll(() async {
    project = writeRealPackageProject(<String, String>{
      'lib/repro_function.dart': kReproSource,
    });
    lib = await resolveProjectLibrary(project.path, 'lib/repro_function.dart');
  });

  test('a class-level codec reaches the args schema of a function param', () {
    final InterfaceElement klass =
        lib.getClass('GreetFunction')! as InterfaceElement;
    final FunctionModel model = PropsReader().readFunction(klass);

    // The class-level codecs list must have read.
    expect(model.codecs, hasLength(1));
    expect(model.codecs.first.typeArgument, 'String');

    // The field must carry the resolved codec.
    final PropFieldEntry nameField = model.fields.firstWhere(
      (PropFieldEntry f) => f.name == 'name',
    );
    expect(
      nameField.resolvedCodec,
      isNotNull,
      reason:
          'the D9 level-3 codec on @A2uiGenFunction(codecs:) must resolve onto '
          'the matching parameter',
    );

    // And its schema must reach the emitted args schema.
    final Map<String, Object?> wire = SchemaAssembler().emitArgsWire(model);
    final Map<String, Object?> props =
        wire['properties']! as Map<String, Object?>;
    expect(props['name'], <String, Object?>{
      'type': 'string',
      'maxLength': 12,
      'description': 'The greeting text.',
    }, reason: 'the codec schema must be the base of the property schema');
  });

  test(
    'a class-level codec on the element type assembles the array schema',
    () {
      final InterfaceElement klass =
          lib.getClass('VoteFunction')! as InterfaceElement;
      final FunctionModel model = PropsReader().readFunction(klass);

      final PropFieldEntry ballots = model.fields.firstWhere(
        (PropFieldEntry f) => f.name == 'ballots',
      );
      expect(
        ballots.resolvedCodec,
        isNotNull,
        reason: 'the D9 level-3 element codec must resolve onto List<bool>',
      );
      expect(ballots.resolvedCodec!.typeArgument, 'List<bool>');

      final Map<String, Object?> wire = SchemaAssembler().emitArgsWire(model);
      final Map<String, Object?> props =
          wire['properties']! as Map<String, Object?>;
      expect(props['ballots'], <String, Object?>{
        'type': 'array',
        'items': <String, Object?>{'type': 'boolean'},
        'minItems': 1,
        'description': 'The votes to tally.',
      }, reason: 'the element codec must assemble the array schema (D10)');
    },
  );
}
