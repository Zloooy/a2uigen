library;

import 'dart:io' as io;

import 'package:a2uigen/src/code_emitter.dart' show CatalogModel, CodeEmitter;
import 'package:a2uigen/src/props_model.dart' show FunctionModel, PropsModel;
import 'package:a2uigen/src/props_reader.dart' show PropsReader;
import 'package:a2uigen/src/schema_assembler.dart' show SchemaAssembler;
import 'package:analyzer/dart/element/element.dart';
import 'package:test/test.dart';

import 'support/analyzer_harness.dart';

/// A user leaf codec for `String` with a distinctive schema, used by TWO
/// functions and a component in the same library: the dedup registry must
/// record it once and every use references it.
const String kDedupSource = r'''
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

abstract class $Farewell extends FunctionImplementation {}

@A2uiGenFunction('farewell', returnType: A2uiReturnType.string,
    codecs: <A2uiCodec<Object?>>[titleCodec])
class FarewellFunction extends $Farewell {
  const FarewellFunction();

  static String call({
    /// The farewell text.
    required String name,
    DataContext? dataContext,
  }) => name;
}

abstract class ComponentImplementation {}

abstract class $Banner extends ComponentImplementation {}

@A2uiGenComponent('Banner', returnType: A2uiReturnType.string,
    codecs: <A2uiCodec<Object?>>[titleCodec])
class BannerComponent extends $Banner {
  const BannerComponent();

  static String build({
    /// The banner title.
    required String title,
  }) => title;
}
''';

void main() {
  late final io.Directory project;
  late final LibraryElement lib;

  setUpAll(() async {
    project = writeRealPackageProject(<String, String>{
      'lib/dedup_lib.dart': kDedupSource,
    });
    lib = await resolveProjectLibrary(project.path, 'lib/dedup_lib.dart');
  });

  FunctionModel readFn(String name) =>
      PropsReader().readFunction(lib.getClass(name)! as InterfaceElement);

  PropsModel readComponent(String name) =>
      PropsReader().readProps(lib.getClass(name)! as InterfaceElement);

  test(
    'a codec used by two functions is recorded once and referenced twice',
    () {
      final FunctionModel greet = readFn('GreetFunction');
      final FunctionModel farewell = readFn('FarewellFunction');

      // The shared def is computed over the library's models.
      final Map<String, Object?> shared = SchemaAssembler.dedupLibrary(
        <PropsModel>[],
        <FunctionModel>[greet, farewell],
      );
      expect(
        shared.keys,
        contains('String'),
        reason:
            'the codec used by two functions must be recorded once as a shared '
            'def named after its generic argument',
      );
      expect(shared['String'], <String, Object?>{
        'type': 'string',
        'maxLength': 12,
      });

      // Both emits reference the shared def (no inline replication).
      final CodeEmitter emitter = CodeEmitter(dedup: true, sharedDefs: shared);
      final String greetSchema = emitter.emitFunction(greet);
      final String farewellSchema = emitter.emitFunction(farewell);
      expect(
        greetSchema,
        contains("'catalogDefRef': '#/\\\$defs/String'"),
        reason: 'the first function references the shared def',
      );
      expect(
        farewellSchema,
        contains("'catalogDefRef': '#/\\\$defs/String'"),
        reason: 'the second function references the same shared def',
      );
      // Neither emits the replicated schema inline.
      expect(greetSchema, isNot(contains("'maxLength': 12")));
      expect(farewellSchema, isNot(contains("'maxLength': 12")));
    },
  );

  test('a codec used by one function only stays inline', () {
    final FunctionModel greet = readFn('GreetFunction');

    final Map<String, Object?> shared = SchemaAssembler.dedupLibrary(
      <PropsModel>[],
      <FunctionModel>[greet],
    );
    expect(
      shared,
      isEmpty,
      reason: 'a single-use codec must not be recorded as shared',
    );

    final CodeEmitter emitter = CodeEmitter(dedup: true, sharedDefs: shared);
    final String schema = emitter.emitFunction(greet);
    expect(
      schema,
      contains("'maxLength': 12"),
      reason: 'the single-use codec stays inline',
    );
    expect(
      schema,
      isNot(contains('catalogDefRef')),
      reason: 'a single-use codec emits no reference',
    );
  });

  test('a codec used by a component and a function is deduped', () {
    final PropsModel banner = readComponent('BannerComponent');
    final FunctionModel greet = readFn('GreetFunction');

    final Map<String, Object?> shared = SchemaAssembler.dedupLibrary(
      <PropsModel>[banner],
      <FunctionModel>[greet],
    );
    expect(
      shared.keys,
      contains('String'),
      reason: 'a codec used by a component and a function is shared',
    );

    final CodeEmitter emitter = CodeEmitter(dedup: true, sharedDefs: shared);
    final String componentSchema = emitter.emitComponent(banner);
    final String functionSchema = emitter.emitFunction(greet);
    expect(
      componentSchema,
      contains("'catalogDefRef': '#/\\\$defs/String'"),
      reason: 'the component references the shared def',
    );
    expect(
      functionSchema,
      contains("'catalogDefRef': '#/\\\$defs/String'"),
      reason: 'the function references the same shared def',
    );
  });

  test('the catalog carries the shared def so the references resolve', () {
    final PropsModel banner = readComponent('BannerComponent');
    final FunctionModel greet = readFn('GreetFunction');

    final Map<String, Object?> shared = SchemaAssembler.dedupLibrary(
      <PropsModel>[banner],
      <FunctionModel>[greet],
    );
    final CatalogModel catalog = CatalogModel(
      catalogId: 'dedup.test',
      instructions: '',
      definitionClassName: 'DedupCatalogDefinition',
      components: <PropsModel>[banner],
      functions: <FunctionModel>[greet],
    );
    final CodeEmitter emitter = CodeEmitter(dedup: true, sharedDefs: shared);
    final String emitted = emitter.emitCatalog(catalog);
    expect(
      emitted,
      contains("'String': <String, Object?>{"),
      reason: 'the shared def must be in the catalog definitions',
    );
    expect(emitted, contains("'maxLength': 12"));
  });
}
