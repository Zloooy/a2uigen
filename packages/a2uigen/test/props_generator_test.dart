/// End-to-end tests for the NEW-MODE pipeline — `PropsGenerator.generateLibrary`
/// and the `A2uiGenPropsGenerator` new-mode gate — driven over resolved synthetic
/// libraries. Migrated from the former `generator_test.dart` new-mode groups.
///
/// Like the deleted file, this resolves host libraries with
/// [AnalysisContextCollection] over the physical file system; the stand-in
/// annotations and `a2ui_core` shells come from `synthetic_library.dart` and the
/// host declares the SDK shells it mentions. No `BuildStep` is involved:
/// `PropsGenerator.generateLibrary` is driven directly with the resolved element,
/// and the gate tests pass a `_NoStep` to `A2uiGenPropsGenerator.generate`.
library;

import 'dart:io' as io;

import 'package:a2uigen/src/props_generator.dart';
// `LibraryReader` for the [A2uiGenPropsGenerator] gate tests (the gate
// counts annotated *classes*); `InvalidGenerationSourceError` comes from the
// barrel's `source_gen` re-export.
import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/diagnostic/diagnostic.dart';
import 'package:analyzer/file_system/physical_file_system.dart';
import 'package:build/build.dart' show BuildStep;
import 'package:flutter_test/flutter_test.dart';
import 'package:source_gen/source_gen.dart'
    show InvalidGenerationSourceError, LibraryReader;

import 'synthetic_library.dart';

// -----------------------------------------------------------------------------
// Generator-wiring fixtures: components + functions + catalog in one
// library, and a function-only library.
//
// The annotation and SDK stand-ins come from `synthetic_library.dart`
// ([a2uiFunctionAnnotationStandIns] / [a2uiFunctionSdkStandIns]) — the same
// shapes `props_reader_test.dart` / `function_golden_test.dart` /
// `code_emitter_test.dart` declare. The component-side annotation set below
// matches `code_emitter_test.dart`'s `_kAnnotations` (the reader/generator
// match annotations by *declared class name*).
// -----------------------------------------------------------------------------

/// The annotation stand-ins live in the canonical-URI file: the
/// [resolveGeneratorHost] helper below registers [kCanonicalAnnotationStandIns]
/// (whose `A2uiGenProp` carries the String-valued spellings these fixtures
/// write, and which carries `A2uiGenFunction`/`A2uiGenCatalog`/`ComponentSpec`/
/// `FunctionSpec`/`A2uiReturnType`/`AllowedCallers`) under
/// [kA2uiAnnotationCanonicalUri] and imports it through the barrel. The host
/// declares only the SDK shells and the `$`-base shells.
///
/// The `Table` header alignment vocabulary — the hand-written enum recognized
/// structurally (const constructor, one `String` field, `String toJson()`,
/// `static <EnumType>? fromJson(String?)`), copied from
/// `code_emitter_test.dart`'s `_kTextAlignEnum`.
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

/// The generated `$`-base shells the unified annotated implementation classes
/// `extend` (the reader validates the declared superclass name against
/// the `$<Pascal>Component` / `$<Pascal>Function` convention).
const String _kBaseShells = '''
abstract class \$TableComponent extends ComponentImplementation {}
abstract class \$CardComponent extends ComponentImplementation {}
abstract class \$FormatPriceFunction extends FunctionImplementation {}
abstract class \$GreetFunction extends FunctionImplementation {}
''';

/// The SDK shells the generator fixtures' `build`/`call` signatures mention
/// (empty shells: the reader matches names, not members). The
/// `ComponentImplementation`/`FunctionImplementation` bases ride in
/// [a2uiBaseStandIns] under the trusted `package:a2ui_core` URI (the host
/// imports it); the host declares the remaining shells itself.
const String _kSdkShells =
    '''
import 'package:a2ui_core/a2ui_core.dart';

class BuildContext {}

class Widget {}

class ChildWidgetBuilder {}

/// The plain-named context type the `@A2uiGenFunction` class's `call` method's
/// second positional parameter must be — recognized by *declared name*.
class DataContext {}

/// The `a2ui_core` validator result — the reader's return-type check
/// recognizes it by *declared name* (structural, like `DataContext`).
class ValidationResult {
  final bool valid;
  const ValidationResult(this.valid);
}

$a2uiBaseStandIns
''';

/// Resolves a generator-wiring host library beside the canonical-URI
/// annotation stand-ins ([kCanonicalAnnotationStandIns]: the component and
/// function markers, the catalog annotation, the spec carriers, and the two
/// `a2ui_core` enums) and the trusted core file (the refs and the `$`-base
/// parent shells).
Future<LibraryElement> resolveGeneratorHost(String hostSource) {
  return resolveSyntheticLibraryWith(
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
        '$kA2uiCoreRefStandIns\n$a2uiBaseStandIns',
      ),
      SyntheticFile(
        'package:my_app/lib/synthetic.dart',
        hostSource,
        importsCanonicalAnnotations: true,
      ),
    ],
    entryUri: 'package:my_app/lib/synthetic.dart',
    fullyResolveAllFiles: true,
  );
}

/// The full-library fixture: a leaf `Table` component (with an enum field, so the
/// component chunk carries the generated `textAlignCodec` constant — S2.4), the
/// `formatPrice` function, and a catalog registering BOTH — the shape the
/// Stage-3 wiring must
/// emit into ONE part file. Each `@A2uiGenComponent` / `@A2uiGenFunction` sits on a
/// class that `extend`s the generated `$`-base and carries the static `build` /
/// `call` method, and the catalog lists those classes (`components:
/// [TableComponent.spec]`, `functions: [FormatPriceFunction.spec]` — DECIDED: each
/// entry is the impl class's inherited `static const` spec field, never an
/// instance, because `Schema.fromMap` is non-const).
const String _kMixedSource =
    '''
$_kSdkShells
$_kBaseShells
$_kTextAlignEnum
@A2uiGenProps()
abstract class TableProps({
  /// Column headers
  @A2uiGenProp()
  required final List<String> columns,
  final TextAlign? align,
});
@A2uiGenComponent('Table', allowedChildren: [])
class TableComponent extends \$TableComponent {
  const TableComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    TableProps props,
  ) => throw UnimplementedError();
}
@A2uiGenProps()
abstract class FormatPriceArgs({
  /// The amount
  @A2uiGenProp()
  required final num value,
  final String? currency,
});
@A2uiGenFunction('formatPrice', returnType: A2uiReturnType.string,
    description: 'Formats an amount as currency.')
class FormatPriceFunction extends \$FormatPriceFunction {
  const FormatPriceFunction();

  static String call(FormatPriceArgs args, DataContext context) =>
      throw UnimplementedError();
}
@A2uiGenCatalog(
  id: 'table-catalog',
  instructions: 'Emit Table components.',
  components: [TableComponent.spec],
  functions: [FormatPriceFunction.spec],
)
class TableCatalogDefinition {}
''';

/// The function-only fixture: NO `@A2uiGenProps`-annotated class, NO
/// `@A2uiGenComponent`-annotated class, NO `@A2uiGenCatalog` — only an
/// `@A2uiGenFunction`-annotated implementation class and its args class. Proves the
/// `hasNewMode` gate counts `@A2uiGenFunction` and that
/// [PropsGenerator.generateLibrary] emits the function chunk on its own.
const String _kFunctionOnlySource =
    '''
$_kSdkShells
abstract class \$GreetFunction extends FunctionImplementation {}
@A2uiGenProps()
abstract class GreetArgs({
  /// Who to greet
  @A2uiGenProp()
  required final String? name,
});
@A2uiGenFunction('greet', returnType: A2uiReturnType.string,
    description: 'Greets someone.')
class GreetFunction extends \$GreetFunction {
  const GreetFunction();

  static String call(GreetArgs args, DataContext context) =>
      throw UnimplementedError();
}
''';

/// Resolves [source] as a standalone library and returns its **error- and
/// warning-level** diagnostics — the compile-time boundary check for the
/// marker-typed catalog: a wrong-kind catalog entry must show up as an analyzer
/// diagnostic, not merely fail at generation time.
///
/// analyzer 14.x: `ErrorsResult.errors` is `List<Diagnostic>`, each carrying a
/// `diagnosticCode` and a formatted `message`.
Future<List<Diagnostic>> _diagnosticsFor(String source) async {
  final io.Directory temp = io.Directory.systemTemp.createTempSync(
    'a2uigen_diag_',
  );
  addTearDown(() => temp.deleteSync(recursive: true));
  final io.File file = io.File('${temp.path}/synthetic.dart');
  file.writeAsStringSync(source);
  final String diskPath = file.path;
  final AnalysisContextCollection collection = AnalysisContextCollection(
    includedPaths: <String>[diskPath],
    resourceProvider: PhysicalResourceProvider.INSTANCE,
    sdkPath: dartSdkPath(),
  );
  final SomeErrorsResult result = await collection
      .contexts
      .single
      .currentSession
      .getErrors(diskPath);
  return (result as ErrorsResult).diagnostics
      .where(
        (Diagnostic d) =>
            d.severity == Severity.error || d.severity == Severity.warning,
      )
      .toList();
}

/// Whether [diagnostics] contains an error- or warning-severity diagnostic naming
/// [marker]: the wrong-kind catalog entry rejected at compile time by the marker
/// typing.
///
/// The gate is **severity-based**, not `DiagnosticType`-based: the analyzer
/// reports the wrong-kind entry as the error-severity
/// `list_element_type_not_assignable` code, which a
/// `DiagnosticType.STATIC_WARNING` gate would never match. [_diagnosticsFor]
/// already pre-filters to error+warning.
///
/// The predicate matches the **slot's marker type**, not the offending class: a
/// wrong-kind entry is not a subtype of the element type, so the analyzer reports
/// `The element type 'ComponentSpec' can't be assigned to the list type
/// 'FunctionSpec'` (or, when the expression degrades to `InvalidType`, the same
/// message without the source type). Either way the message names the **target
/// marker** of the slot — `ComponentSpec` for a wrong-kind `components:` entry,
/// `FunctionSpec` for a wrong-kind `functions:` entry — which is exactly the
/// compile-time boundary, so that is what this asserts.
bool _hasStaticTypeErrorNaming(List<Diagnostic> diagnostics, String marker) {
  return diagnostics.any(
    (Diagnostic d) =>
        (d.severity == Severity.error || d.severity == Severity.warning) &&
        d.message.contains(marker),
  );
}

/// The Dart SDK root the analyzer reads comes from the shared harness
/// (`dartSdkPath`, via `synthetic_library.dart`); no SDK locator lives here.
void main() {
  // ---------------------------------------------------------------------------
  // Generator wiring: functions indexed, paired, emitted, and
  // registered beside components in one part file.
  // ---------------------------------------------------------------------------

  group('PropsGenerator.generateLibrary: components + functions + catalog', () {
    late final String generated;

    setUpAll(() async {
      final LibraryElement library = await resolveGeneratorHost(_kMixedSource);
      generated = PropsGenerator().generateLibrary(library);
    });

    test('emits the component chunks in the same part file', () {
      // The Table component half is unchanged: generated api, decoder with the
      // S2.4 enum codec, and the `$`-base whose builder forwards to
      // `TableComponent.build`.
      expect(generated, contains('final ComponentApi tableComponentApi ='));
      expect(
        generated,
        contains(
          'const A2uiCodec<TextAlign> textAlignCodec = _TextAlignCodec();',
        ),
        reason:
            'S2.4 (D11): the enum field gains a generated codec constant; the '
            'component chunk no longer carries an inline fromJson recipe',
      );
      expect(
        generated,
        contains('align: alignDecoded,'),
        reason: 'the field decodes through the generated codec local',
      );
      expect(
        generated,
        contains('final TextAlign? alignDecoded = textAlignCodec.decode('),
        reason:
            'the constant is actually USED by the component decoder, not '
            'just declared in the part file',
      );
      expect(
        generated,
        isNot(contains("align: TextAlign.fromJson(raw.string('align'))")),
        reason: 'the pre-S2.4 inline fromJson recipe must not return',
      );
      expect(
        generated,
        contains(r'class $TableComponent extends ComponentImplementation'),
        reason:
            r'the `$`-base declares the static const ComponentSpec '
            'spec carrier the catalog lists — pin the full header, not just '
            'the extends',
      );
      expect(
        generated,
        matches(r'TableComponent\.build\(\s*context,\s*A2uiGenNode\(node\)'),
        reason:
            'the emitter breaks the forwarding call args onto lines at '
            '10-space indent; pin the forwarding semantically',
      );
    });

    test('emits the function chunks in the same part file', () {
      // The generated FunctionApi literal, the raw-map args decoder, and the
      // generated `$`-base whose execute forwards to `FormatPriceFunction.call`.
      expect(
        generated,
        contains('final FunctionApi formatPriceFunctionApi = FunctionApi('),
      );
      expect(generated, contains("name: 'formatPrice',"));
      expect(generated, contains('returnType: A2uiReturnType.string,'));
      expect(
        generated,
        contains(
          'FormatPriceArgs formatPriceArgsFrom(Map<String, Object?> raw, '
          'DataContext context)',
        ),
        reason:
            'S2.4: the args decoder takes the DataContext it threads into '
            'the function codec context',
      );
      expect(
        generated,
        contains(r'class $FormatPriceFunction extends FunctionImplementation'),
        reason:
            r'the `$`-base declares the static const FunctionSpec '
            'spec carrier the catalog lists — pin the full header, not just '
            'the extends',
      );
      expect(
        generated,
        contains(
          'FormatPriceFunction.call(formatPriceArgsFrom(args, context), '
          'context)',
        ),
        reason: 'S2.4: the execute forward passes the context to the decoder',
      );
    });

    test('functions emit after the component chunks', () {
      // Function chunks come after component chunks.
      final int component = generated.indexOf(
        r'class $TableComponent extends ComponentImplementation',
      );
      final int function = generated.indexOf(
        'final FunctionApi formatPriceFunctionApi',
      );
      expect(component, greaterThanOrEqualTo(0));
      expect(function, greaterThan(component));
    });

    test('the catalog registers both the component and the function', () {
      // emitCatalog with functions: the a2ui<Base>Components and
      // a2ui<Base>Functions registries (the impl classes instantiated, final —
      // DECIDED: Schema.fromMap is a non-const extension-type constructor) plus
      // the functions: argument into CatalogImplementation.
      expect(
        generated,
        contains(
          'final List<ComponentImplementation> a2uiTableCatalogComponents =',
        ),
      );
      expect(
        generated,
        isNot(
          contains(
            'const List<ComponentImplementation> a2uiTableCatalogComponents =',
          ),
        ),
        reason:
            'DECIDED: the registry is final, not const (Schema.fromMap '
            'is a non-const extension-type constructor)',
      );
      expect(
        generated,
        contains('<ComponentImplementation>[TableComponent()]'),
        reason: 'the registry instantiates the impl classes',
      );
      expect(
        generated,
        contains(
          'final List<FunctionImplementation> a2uiTableCatalogFunctions =',
        ),
        reason:
            'the functions registry shares the base spelling: '
            'a2ui<Base>Functions (final — DECIDED: not const)',
      );
      expect(
        generated,
        isNot(
          contains(
            'const List<FunctionImplementation> a2uiTableCatalogFunctions =',
          ),
        ),
        reason: 'DECIDED: the functions registry is final, not const',
      );
      expect(
        generated,
        contains('<FunctionImplementation>[FormatPriceFunction()]'),
        reason: 'the functions registry instantiates the impl class',
      );
      expect(
        generated,
        contains('tableCatalogFrom('),
        reason: 'the composition is <lowerFirst(base)>CatalogFrom',
      );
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
      expect(generated, contains('functions: functions'));
      expect(generated, contains('components: components'));
    });
  });

  group('hasNewMode gate counts @A2uiGenFunction', () {
    test('a function-only library is new-mode and emits the function chunk', () async {
      // No @A2uiGenProps class, no @A2uiGenComponent-annotated class, no @A2uiGenCatalog —
      // only an @A2uiGenFunction-annotated implementation class. The gate must treat
      // it as new-mode and generateLibrary must emit the function chunk.
      final LibraryElement library = await resolveGeneratorHost(
        _kFunctionOnlySource,
      );
      final String generated = PropsGenerator().generateLibrary(library);
      expect(
        generated,
        contains('final FunctionApi greetFunctionApi = FunctionApi('),
      );
      expect(generated, contains("name: 'greet',"));
      expect(generated, contains('returnType: A2uiReturnType.string,'));
      expect(
        generated,
        contains(
          'GreetArgs greetArgsFrom(Map<String, Object?> raw, '
          'DataContext context)',
        ),
        reason: 'S2.4: the args decoder signature carries the DataContext',
      );
      expect(
        generated,
        contains(r'class $GreetFunction extends FunctionImplementation'),
        reason:
            r'the `$`-base declares the static const FunctionSpec '
            'spec carrier the catalog lists — pin the full header, not just '
            'the extends',
      );
      expect(
        generated,
        contains('GreetFunction.call(greetArgsFrom(args, context), context)'),
        reason: 'S2.4: the execute forward passes the context to the decoder',
      );
      // No components and no catalog in the library: no component or catalog chunk
      // is invented. (The decoder's return type is the args class name `GreetArgs`,
      // so match the component *declarations* specifically rather than the bare
      // `ComponentApi` substring.)
      expect(generated, isNot(contains('final ComponentApi ')));
      expect(generated, isNot(contains('ComponentImplementation')));
      expect(generated, isNot(contains('CatalogImplementation')));
    });
  });

  group('catalog function errors', () {
    // The marker boundary, pinned three ways over one fixture family: a
    // right-kind catalog compiles clean, and swapping an entry into the wrong
    // slot is an error-severity diagnostic that names the slot's marker.
    //
    // The entries are the DECIDED `<Class>.spec` form: each impl class declares
    // a `static const` field of the matching marker type (the generated `$`-base
    // declares it and the impl class inherits it; a synthetic fixture has no
    // generated part file to inherit from, so it declares the field directly).
    // The field is a const expression — the marker is a const data carrier
    // holding a const `Map<String, Object?>` — so it is a legal `const
    // @A2uiGenCatalog(...)` argument, which an INSTANCE of the impl class is not
    // (`Schema.fromMap` is non-const).
    //
    // The classes do NOT `implements` the marker: the markers are const data
    // carriers with instance fields, so `implements` would demand concrete
    // overrides the fixture does not have. In the real app the impl class
    // INHERITS the marker via `extends $<Class>`. For the catalog slot check only
    // the `static const` field's type matters.
    //
    // They also carry no `@A2uiGenComponent` / `@A2uiGenFunction` and no `build` /
    // `call` members: this group pins the catalog's TYPE boundary through the
    // analyzer's diagnostics only (never `generateLibrary`), so the fixture only
    // needs the marker-typed `spec` field the catalog reads.
    //
    // The marker-catalog fixtures are diagnostics-only, so they keep the
    // self-contained legacy route: one import-free source string, resolved
    // standalone. The annotation and marker shapes come from the shared
    // [a2uiFunctionAnnotationStandIns] constant, spliced beside the component-side
    // markers declared inline below. `a2uiBaseStandIns` is appended first so
    // `ComponentImplementation` / `FunctionImplementation` are declared before the
    // marker stand-ins reference them. It ALSO declares `FunctionApi` /
    // `FunctionImplementation`; the shared [a2uiFunctionSdkStandIns] declares those
    // same two names too, so concatenating BOTH would put two declarations of each
    // in one synthetic library. The function-SDK types the fixture needs beyond
    // [a2uiBaseStandIns] — `DataContext` and `ValidationResult` — are therefore
    // declared inline here, and ONLY those.
    const String kMarkerCatalogPrelude =
        '''
class A2uiGenProps {
  const A2uiGenProps();
}

class A2uiGenComponent {
  final String name;
  final String? description;
  final List<String>? allowedParents;
  final List<String>? allowedChildren;
  const A2uiGenComponent(
    this.name, {
    this.description,
    this.allowedParents,
    this.allowedChildren,
  });
}

class A2uiGenProp {
  final String? description;
  final Object? defaultValue;
  final bool? required;
  const A2uiGenProp({this.description, this.defaultValue, this.required});
}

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
  const A2uiGenAction();
}

$a2uiBaseStandIns
$a2uiFunctionAnnotationStandIns
class DataContext {}

class ValidationResult {
  final bool valid;
  const ValidationResult(this.valid);
}
''';

    test('a stray component class in functions: is a compile-time boundary '
        '(marker typing)', () async {
      // The catalog annotation is restricted by type — functions: is
      // List<FunctionSpec>, so putting a component class's `static const
      // ComponentSpec spec` there is a COMPILE error, not a runtime build failure.
      // The synthetic harness resolves with throwIfDiagnostics: false, so pin the
      // boundary by observing the analyzer's own diagnostics on the source. The
      // class does NOT `implements` the marker: the slot check compares the FIELD's
      // type, so the `static const ComponentSpec spec` field alone makes
      // `TableComponent.spec` a wrong-kind entry in a List<FunctionSpec> slot.
      const String source =
          '''
$kMarkerCatalogPrelude
class TableComponent extends ComponentImplementation {
  const TableComponent();

  static const ComponentSpec spec = ComponentSpec(
    'Table',
    <String, Object?>{'type': 'object'},
    allowedChildren: <String>[],
  );
}
@A2uiGenCatalog(
  id: 'wrong-kind',
  instructions: 'x',
  components: [],
  functions: [TableComponent.spec],
)
class WrongKindCatalogDefinition {}
''';
      final LibraryElement library = await resolveSyntheticLibrary(source);
      // The marker classes exist and the catalog's functions field is typed
      // with the function marker (not List<Object>, which would accept
      // anything).
      expect(
        library.getClass('ComponentSpec'),
        isNotNull,
        reason:
            'the synthetic stand-ins must declare the ComponentSpec '
            'marker',
      );
      expect(
        library.getClass('FunctionSpec'),
        isNotNull,
        reason:
            'the synthetic stand-ins must declare the FunctionSpec '
            'marker',
      );
      final FieldElement functionsField = library
          .getClass('A2uiGenCatalog')!
          .getField('functions')!;
      expect(
        functionsField.type.getDisplayString(),
        'List<FunctionSpec>',
        reason:
            'A2uiGenCatalog.functions must be typed List<FunctionSpec> — '
            'the marker typing makes a stray component a compile error',
      );
      // The marker is a const DATA CARRIER, not an empty marker: it carries a const
      // `Map<String, Object?>` schema plus the contract name, which is what makes
      // `<Class>.spec` a legal const annotation argument.
      final FieldElement schemaMapField = library
          .getClass('ComponentSpec')!
          .getField('schemaMap')!;
      expect(
        schemaMapField.type.getDisplayString(),
        'Map<String, Object?>',
        reason:
            'the ComponentSpec carrier must hold the raw schema map as a '
            'const Map<String, Object?> — NOT a Schema (Schema.fromMap is '
            'non-const, so it could never sit in a const annotation)',
      );
      expect(
        library.getClass('ComponentSpec')!.getField('name'),
        isNotNull,
        reason: 'the carrier carries the contract name beside the schema map',
      );
      // And the analyzer rejects the wrong-kind entry at compile time. The
      // diagnostic names the slot's marker (`FunctionSpec`), not the offending
      // class — see [_hasStaticTypeErrorNaming].
      expect(
        _hasStaticTypeErrorNaming(
          await _diagnosticsFor(source),
          'FunctionSpec',
        ),
        isTrue,
        reason:
            'functions: [TableComponent.spec] (a ComponentSpec in a '
            'List<FunctionSpec> slot) must be a compile-time type error — '
            'the marker typing is the compile-time boundary',
      );
    });

    test('a stray function class in components: is a compile-time boundary '
        '(marker typing)', () async {
      // The mirror of the wrong-kind case: components: is List<ComponentSpec>, so
      // an impl class whose static field is a FunctionSpec is rejected at compile
      // time. Like the other fixtures, the class does not `implements` the marker.
      const String source =
          '''
$kMarkerCatalogPrelude
class AlertFunction extends FunctionImplementation {
  const AlertFunction();

  static const FunctionSpec spec = FunctionSpec(
    'alert',
    <String, Object?>{'type': 'object'},
  );
}
@A2uiGenCatalog(
  id: 'wrong-kind',
  instructions: 'x',
  components: [AlertFunction.spec],
)
class WrongKindCatalogDefinition {}
''';
      // The diagnostic names the slot's marker (`ComponentSpec`), not the
      // offending class — see [_hasStaticTypeErrorNaming].
      expect(
        _hasStaticTypeErrorNaming(
          await _diagnosticsFor(source),
          'ComponentSpec',
        ),
        isTrue,
        reason:
            'components: [AlertFunction.spec] (a FunctionSpec in a '
            'List<ComponentSpec> slot) must be a compile-time type error',
      );
    });

    test('a correctly marker-typed catalog compiles clean', () async {
      // The positive control for the two tests above: with each entry under the
      // matching marker the same source reports no error diagnostics, so the
      // failures above are the marker boundary, not a broken harness. The entries
      // are the DECIDED `<Class>.spec` form (a `static const` field of the matching
      // marker type), and the fixture classes deliberately do NOT `implements` the
      // marker — the slot check only reads the FIELD's type. This is the
      // catalog-TYPING positive control (analyzer diagnostics only, never
      // `generateLibrary`), not a generation fixture.
      const String source =
          '''
$kMarkerCatalogPrelude
class TableComponent extends ComponentImplementation {
  const TableComponent();

  static const ComponentSpec spec = ComponentSpec(
    'Table',
    <String, Object?>{'type': 'object'},
    allowedChildren: <String>[],
  );
}
class AlertFunction extends FunctionImplementation {
  const AlertFunction();

  static const FunctionSpec spec = FunctionSpec(
    'alert',
    <String, Object?>{'type': 'object'},
    returnType: A2uiReturnType.void_,
    requiresUserActivation: true,
  );
}
@A2uiGenCatalog(
  id: 'right-kind',
  instructions: 'x',
  components: [TableComponent.spec],
  functions: [AlertFunction.spec],
)
class RightKindCatalogDefinition {}
''';
      expect(
        await _diagnosticsFor(source),
        isEmpty,
        reason: 'a marker-correct catalog must report no error diagnostics',
      );
    });

    test('@A2uiGenCatalog(functions: [Unknown.spec]) fails the build naming '
        'the class', () async {
      // Mirror of the unknown-component failure: an unknown functions: entry —
      // a class neither declared nor imported, so no `spec` field to read —
      // fails the build and names it.
      final LibraryElement library = await resolveGeneratorHost('''
$_kSdkShells
abstract class \$PanelComponent extends ComponentImplementation {}
@A2uiGenProps()
abstract class PanelProps({
  /// Heading
  @A2uiGenProp()
  required final String? title,
});
@A2uiGenComponent('Panel', allowedChildren: [])
class PanelComponent extends \$PanelComponent {
  const PanelComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    PanelProps props,
  ) => throw UnimplementedError();
}
@A2uiGenCatalog(
  id: 'broken-functions',
  instructions: 'x',
  components: [PanelComponent.spec],
  functions: [Unknown.spec],
)
class BrokenCatalogDefinition {}
''');
      expect(
        () => PropsGenerator().generateLibrary(library),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(contains('Unknown'), contains('functions')),
          ),
        ),
      );
    });

    test(
      'an @A2uiGenFunction whose args class is missing fails naming the body',
      () async {
        // Param 0's declared type names no @A2uiGenProps class the library declares
        // or imports: pairing fails and the error names the body.
        final LibraryElement library = await resolveGeneratorHost('''
$_kSdkShells
abstract class \$OrphanFunction extends FunctionImplementation {}
@A2uiGenFunction('orphan', returnType: A2uiReturnType.string)
class OrphanFunction extends \$OrphanFunction {
  const OrphanFunction();

  static String call(MissingArgs args, DataContext context) =>
      throw UnimplementedError();
}
''');
        expect(
          () => PropsGenerator().generateLibrary(library),
          throwsA(
            isA<InvalidGenerationSourceError>().having(
              (InvalidGenerationSourceError e) => e.message,
              'message',
              allOf(contains('OrphanFunction'), contains('MissingArgs')),
            ),
          ),
        );
      },
    );
  });

  // ===========================================================================
  // A library with TWO props classes and a NESTED class generates
  // without name collisions.
  // ===========================================================================

  group('two props classes and a nested class generate without '
      'name collisions', () {
    // The generated identifiers per component are the mixin `_$<Props>`, the
    // concrete `_<Props>`, `<camel>ComponentApi`, `<camel>PropsFrom`, and
    // `<camel>Component`; the nested class adds its own mixin/concrete/`From`
    // sub-decoders. Every name derives from a distinct class name, so one library
    // with TableProps(+ TableTab nested) and CardProps declares each once.
    const String kTwoPropsSource =
        '''
$_kSdkShells
abstract class \$TableComponent extends ComponentImplementation {}
abstract class \$CardComponent extends ComponentImplementation {}
$_kTextAlignEnum
@A2uiGenProps()
abstract class TableProps({
  /// Column headers
  @A2uiGenProp()
  required final List<String> columns,
  final TextAlign? align,
  /// The tabs
  @A2uiGenProp()
  final List<TableTab>? tabs,
}) with _\$TableProps;

mixin _\$TableProps {
  List<String> get columns;
  TextAlign? get align;
  List<TableTab>? get tabs;
}
@A2uiGenProps()
abstract class TableTab({
  required final String label,
  @A2uiGenProp(defaultValue: 1)
  final int? span,
}) with _\$TableTab;

mixin _\$TableTab {
  String get label;
  int? get span;
}
@A2uiGenComponent('Table', allowedChildren: [])
class TableComponent extends \$TableComponent {
  const TableComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    TableProps props,
  ) => throw UnimplementedError();
}
@A2uiGenProps()
abstract class CardProps({
  /// Heading
  @A2uiGenProp()
  required final String? title,
}) with _\$CardProps;

mixin _\$CardProps {
  String? get title;
}
@A2uiGenComponent('Card', allowedChildren: [])
class CardComponent extends \$CardComponent {
  const CardComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    CardProps props,
  ) => throw UnimplementedError();
}
@A2uiGenCatalog(
  id: 'two-catalog',
  instructions: 'Emit Table and Card components.',
  components: [TableComponent.spec, CardComponent.spec],
)
class TwoCatalogDefinition {}
''';

    late final String generated;

    setUpAll(() async {
      final LibraryElement library = await resolveGeneratorHost(
        kTwoPropsSource,
      );
      generated = PropsGenerator().generateLibrary(library);
    });

    test('both components emit their full artifact set', () {
      expect(generated, contains('final ComponentApi tableComponentApi ='));
      expect(generated, contains('final ComponentApi cardComponentApi ='));
      expect(
        generated,
        contains('TableProps tablePropsFrom(ComponentProps raw'),
      );
      expect(generated, contains('CardProps cardPropsFrom(ComponentProps raw'));
      expect(
        generated,
        contains(r'class $TableComponent extends ComponentImplementation'),
        reason:
            r'the `$`-base declares the static const ComponentSpec '
            'spec carrier the catalog lists — pin the full header, not just '
            'the extends',
      );
      expect(
        generated,
        contains(r'class $CardComponent extends ComponentImplementation'),
        reason:
            r'the `$`-base declares the static const ComponentSpec '
            'spec carrier the catalog lists — pin the full header, not just '
            'the extends',
      );
    });

    test('each props class gets its own mixin and concrete class, declared '
        'exactly once', () {
      int countOf(String needle) {
        int count = 0;
        for (
          int index = generated.indexOf(needle);
          index != -1;
          index = generated.indexOf(needle, index + needle.length)
        ) {
          count++;
        }
        return count;
      }

      expect(countOf('mixin _\$TableProps {'), 1);
      expect(countOf('mixin _\$TableTab {'), 1);
      expect(countOf('mixin _\$CardProps {'), 1);
      expect(countOf('class _TableProps implements TableProps {'), 1);
      expect(countOf('class _TableTab implements TableTab {'), 1);
      expect(countOf('class _CardProps implements CardProps {'), 1);
    });

    test('the nested class contributes its sub-decoder without colliding with '
        'the second component', () {
      // The nested TableTab's sub-decoders are camelCase of the NESTED class
      // name — distinct from cardPropsFrom — so nothing shadows anything.
      expect(generated, contains('tableTabListFrom('));
      expect(generated, isNot(contains('cardTab')));
    });

    test('the catalog registers both components', () {
      final int start = generated.indexOf('a2uiTwoCatalogComponents');
      expect(start, greaterThanOrEqualTo(0));
      final int end = generated.indexOf(']', start);
      final String registry = generated.substring(start, end);
      expect(
        generated.substring(
          generated.lastIndexOf('final', start),
          start + 'a2uiTwoCatalogComponents'.length,
        ),
        contains('final List<ComponentImplementation>'),
        reason:
            'DECIDED: the registry is final (Schema.fromMap is a '
            'non-const extension-type constructor)',
      );
      expect(
        generated.substring(
          generated.lastIndexOf('final', start),
          start + 'a2uiTwoCatalogComponents'.length,
        ),
        isNot(contains('const List<ComponentImplementation>')),
        reason: 'the registry must not be const',
      );
      expect(registry, contains('TableComponent()'));
      expect(registry, contains('CardComponent()'));
    });
  });

  // ===========================================================================
  // Step 4 — the catalog annotation lists the impl class's `static const` spec
  // FIELD (`<Class>.spec`). `components:`/`functions:` are typed
  // `List<ComponentSpec>` / `List<FunctionSpec>`, and DECIDED: `Schema.fromMap`
  // is non-const, so the impl-class constructor is non-const and no instance can
  // appear in the `const @A2uiGenCatalog(...)` annotation. The generated `$`-base
  // therefore declares `static const ComponentSpec spec = ...` (the function base
  // a `static const FunctionSpec spec = ...`), the impl class inherits it, and the
  // catalog lists `components: [TableComponent.spec, ...]` /
  // `functions: [FormatPriceFunction.spec]`. `_readCatalogAst` must accept a
  // `PrefixedIdentifier` / `PropertyAccess` entry whose property is `spec` and
  // recover the TARGET of the selector, resolving it to the `PropsModel` /
  // `FunctionModel` the generator indexed for that class.
  // ===========================================================================

  group('Step 4: catalog entries resolve to the indexed impl-class models', () {
    // A catalog whose `components:`/`functions:` list the impl classes' `static
    // const` spec fields. The generator indexes those classes during emission and
    // `_readCatalog` resolves each `<Class>.spec` entry to its `PropsModel` /
    // `FunctionModel`, so the emitted registries instantiate exactly the classes
    // the annotation names, in annotation order.
    const String kEntryResolutionSource =
        '''
$_kSdkShells
$_kBaseShells
@A2uiGenProps()
abstract class TableProps({
  /// Column headers
  @A2uiGenProp()
  required final List<String> columns,
});
@A2uiGenComponent('Table', allowedChildren: [])
class TableComponent extends \$TableComponent {
  const TableComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    TableProps props,
  ) => throw UnimplementedError();
}
@A2uiGenProps()
abstract class PanelProps({
  /// Heading
  @A2uiGenProp()
  required final String? title,
});
@A2uiGenComponent('Panel', allowedChildren: [])
class PanelComponent extends \$PanelComponent {
  const PanelComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    PanelProps props,
  ) => throw UnimplementedError();
}
@A2uiGenProps()
abstract class FormatPriceArgs({
  /// The amount
  @A2uiGenProp()
  required final num value,
});
@A2uiGenFunction('formatPrice', returnType: A2uiReturnType.string)
class FormatPriceFunction extends \$FormatPriceFunction {
  const FormatPriceFunction();

  static String call(FormatPriceArgs args, DataContext context) =>
      throw UnimplementedError();
}
@A2uiGenProps()
abstract class GreetArgs({
  /// Who to greet
  @A2uiGenProp()
  required final String? name,
});
@A2uiGenFunction('greet', returnType: A2uiReturnType.string)
class GreetFunction extends \$GreetFunction {
  const GreetFunction();

  static String call(GreetArgs args, DataContext context) =>
      throw UnimplementedError();
}
@A2uiGenCatalog(
  id: 'entry-catalog',
  instructions: 'Emit Table and Panel.',
  components: [PanelComponent.spec, TableComponent.spec],
  functions: [FormatPriceFunction.spec],
)
class EntryCatalogDefinition {}
''';

    late final String generated;

    setUpAll(() async {
      final LibraryElement library = await resolveGeneratorHost(
        kEntryResolutionSource,
      );
      generated = PropsGenerator().generateLibrary(library);
    });

    test('a components: `<Class>.spec` entry resolves to its model and emits '
        'that component chunk', () {
      // Each entry is a `<Class>.spec` property access; the generator recovers
      // `<Class>` from the selector target and resolves it to the PropsModel it
      // indexed, so the component chunk (api + decoder + `$`-base) for BOTH
      // entries exists.
      expect(generated, contains('final ComponentApi tableComponentApi ='));
      expect(generated, contains('final ComponentApi panelComponentApi ='));
      expect(
        generated,
        contains('TableProps tablePropsFrom(ComponentProps raw'),
      );
      expect(
        generated,
        contains('PanelProps panelPropsFrom(ComponentProps raw'),
      );
      expect(
        generated,
        contains(r'class $TableComponent extends ComponentImplementation'),
        reason:
            r'the `$`-base declares the static const ComponentSpec '
            'spec carrier the catalog lists — pin the full header, not just '
            'the extends',
      );
      expect(
        generated,
        contains(r'class $PanelComponent extends ComponentImplementation'),
        reason:
            r'the `$`-base declares the static const ComponentSpec '
            'spec carrier the catalog lists — pin the full header, not just '
            'the extends',
      );
    });

    test('a functions: `<Class>.spec` entry resolves to its model and emits '
        'that function chunk', () {
      expect(
        generated,
        contains('final FunctionApi formatPriceFunctionApi = FunctionApi('),
      );
      expect(
        generated,
        contains(
          'FormatPriceArgs formatPriceArgsFrom(Map<String, Object?> raw, '
          'DataContext context)',
        ),
        reason: 'S2.4: the args decoder signature carries the DataContext',
      );
      expect(
        generated,
        contains(r'class $FormatPriceFunction extends FunctionImplementation'),
        reason:
            r'the `$`-base declares the static const FunctionSpec '
            'spec carrier the catalog lists — pin the full header, not just '
            'the extends',
      );
    });

    test('the components registry instantiates the classes the annotation '
        'names, in annotation order', () {
      final int start = generated.indexOf('a2uiEntryCatalogComponents');
      expect(start, greaterThanOrEqualTo(0));
      expect(
        generated.substring(
          generated.lastIndexOf('final', start),
          start + 'a2uiEntryCatalogComponents'.length,
        ),
        contains('final List<ComponentImplementation>'),
        reason:
            'DECIDED: the registry is final (Schema.fromMap is a '
            'non-const extension-type constructor)',
      );
      expect(
        generated.substring(
          generated.lastIndexOf('final', start),
          start + 'a2uiEntryCatalogComponents'.length,
        ),
        isNot(contains('const List<ComponentImplementation>')),
        reason: 'the registry must not be const',
      );
      final int end = generated.indexOf(']', start);
      final String registry = generated.substring(start, end);
      expect(registry, contains('PanelComponent()'));
      expect(registry, contains('TableComponent()'));
      // Annotation order (`components: [PanelComponent.spec,
      // TableComponent.spec]`) is preserved, not the library's declaration
      // order.
      expect(
        registry.indexOf('PanelComponent()'),
        lessThan(registry.indexOf('TableComponent()')),
      );
    });

    test('the functions registry instantiates the class the annotation names', () {
      final int start = generated.indexOf('a2uiEntryCatalogFunctions');
      expect(start, greaterThanOrEqualTo(0));
      expect(
        generated.substring(
          generated.lastIndexOf('final', start),
          start + 'a2uiEntryCatalogFunctions'.length,
        ),
        contains('final List<FunctionImplementation>'),
        reason:
            'DECIDED: the functions registry is final (Schema.fromMap is '
            'a non-const extension-type constructor)',
      );
      expect(
        generated.substring(
          generated.lastIndexOf('final', start),
          start + 'a2uiEntryCatalogFunctions'.length,
        ),
        isNot(contains('const List<FunctionImplementation>')),
        reason: 'the functions registry must not be const',
      );
      final int end = generated.indexOf(']', start);
      final String registry = generated.substring(start, end);
      expect(registry, contains('FormatPriceFunction()'));
      // The catalog names one function; the library declares another. An entry
      // resolving to the wrong model would leak it into the registry.
      expect(registry, isNot(contains('GreetFunction()')));
    });
  });

  // ===========================================================================
  // DECIDED: "static const spec field" — the SAME `.spec` spelling exercised over
  // a second library shape, pinning that the reader recovers the class from the
  // `.spec` selector target and preserves annotation order for both registries.
  // `components: [TableComponent.spec, ...]` / `functions: [AlertFunction.spec]`
  // is the only accepted developer-facing spelling (`Schema.fromMap` is non-const,
  // so no instance can appear in the `const @A2uiGenCatalog(...)` annotation).
  // `_readCatalogAst` must accept a `PrefixedIdentifier` / `PropertyAccess` entry
  // whose property is `spec` and recover the TARGET of the selector.
  // ===========================================================================

  group('Step 4: catalog `.spec` entries resolve to the indexed impl-class '
      'models', () {
    // Byte-for-byte the same library shape as `kEntryResolutionSource` above —
    // same `@A2uiGenComponent` / `@A2uiGenFunction` classes, same props/args classes,
    // same annotation order — with the DECIDED catalog spelling:
    // `components: [TableComponent.spec, PanelComponent.spec]` /
    // `functions: [FormatPriceFunction.spec]`.
    //
    // EXPECTED-RED until the code-writer extends the reader: today
    // `_readCatalogAst` / `_typeName` only accept bare `Identifier` and
    // `InstanceCreationExpression` entries, so a `<Class>.spec` entry is
    // silently dropped and the registries come out empty.
    const String kSchemaEntrySource =
        '''
$_kSdkShells
$_kBaseShells
@A2uiGenProps()
abstract class TableProps({
  /// Column headers
  @A2uiGenProp()
  required final List<String> columns,
});
@A2uiGenComponent('Table', allowedChildren: [])
class TableComponent extends \$TableComponent {
  const TableComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    TableProps props,
  ) => throw UnimplementedError();
}
@A2uiGenProps()
abstract class PanelProps({
  /// Heading
  @A2uiGenProp()
  required final String? title,
});
@A2uiGenComponent('Panel', allowedChildren: [])
class PanelComponent extends \$PanelComponent {
  const PanelComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    PanelProps props,
  ) => throw UnimplementedError();
}
@A2uiGenProps()
abstract class FormatPriceArgs({
  /// The amount
  @A2uiGenProp()
  required final num value,
});
@A2uiGenFunction('formatPrice', returnType: A2uiReturnType.string)
class FormatPriceFunction extends \$FormatPriceFunction {
  const FormatPriceFunction();

  static String call(FormatPriceArgs args, DataContext context) =>
      throw UnimplementedError();
}
@A2uiGenProps()
abstract class GreetArgs({
  /// Who to greet
  @A2uiGenProp()
  required final String? name,
});
@A2uiGenFunction('greet', returnType: A2uiReturnType.string)
class GreetFunction extends \$GreetFunction {
  const GreetFunction();

  static String call(GreetArgs args, DataContext context) =>
      throw UnimplementedError();
}
@A2uiGenCatalog(
  id: 'schema-catalog',
  instructions: 'Emit Table and Panel.',
  components: [TableComponent.spec, PanelComponent.spec],
  functions: [FormatPriceFunction.spec],
)
class SchemaCatalogDefinition {}
''';

    late final String generated;

    setUpAll(() async {
      final LibraryElement library = await resolveGeneratorHost(
        kSchemaEntrySource,
      );
      generated = PropsGenerator().generateLibrary(library);
    });

    test('`.spec` entries resolve to their models and emit the component and '
        'function chunks', () {
      // Each `<Class>.spec` entry resolves to the model indexed for `<Class>`:
      // the full artifact set for BOTH components and the named function emits.
      expect(generated, contains('final ComponentApi tableComponentApi ='));
      expect(generated, contains('final ComponentApi panelComponentApi ='));
      expect(
        generated,
        contains('TableProps tablePropsFrom(ComponentProps raw'),
      );
      expect(
        generated,
        contains('PanelProps panelPropsFrom(ComponentProps raw'),
      );
      expect(
        generated,
        contains(r'class $TableComponent extends ComponentImplementation'),
        reason:
            r'the `$`-base declares the static const ComponentSpec '
            'spec carrier the catalog lists — pin the full header, not just '
            'the extends',
      );
      expect(
        generated,
        contains(r'class $PanelComponent extends ComponentImplementation'),
        reason:
            r'the `$`-base declares the static const ComponentSpec '
            'spec carrier the catalog lists — pin the full header, not just '
            'the extends',
      );
      expect(
        generated,
        contains('final FunctionApi formatPriceFunctionApi = FunctionApi('),
      );
      expect(
        generated,
        contains(
          'FormatPriceArgs formatPriceArgsFrom(Map<String, Object?> raw, '
          'DataContext context)',
        ),
        reason: 'S2.4: the args decoder signature carries the DataContext',
      );
      expect(
        generated,
        contains(r'class $FormatPriceFunction extends FunctionImplementation'),
        reason:
            r'the `$`-base declares the static const FunctionSpec '
            'spec carrier the catalog lists — pin the full header, not just '
            'the extends',
      );
    });

    test('the components registry instantiates the classes the `.spec` '
        'entries name, in annotation order', () {
      final int start = generated.indexOf('a2uiSchemaCatalogComponents');
      expect(start, greaterThanOrEqualTo(0));
      expect(
        generated.substring(
          generated.lastIndexOf('final', start),
          start + 'a2uiSchemaCatalogComponents'.length,
        ),
        contains('final List<ComponentImplementation>'),
        reason:
            'DECIDED: the registry is final (Schema.fromMap is a '
            'non-const extension-type constructor)',
      );
      expect(
        generated.substring(
          generated.lastIndexOf('final', start),
          start + 'a2uiSchemaCatalogComponents'.length,
        ),
        isNot(contains('const List<ComponentImplementation>')),
        reason: 'the registry must not be const',
      );
      final int end = generated.indexOf(']', start);
      final String registry = generated.substring(start, end);
      expect(
        registry,
        contains('TableComponent()'),
        reason:
            'a `TableComponent.spec` catalog entry resolves to the '
            'TableComponent model and the registry instantiates it',
      );
      expect(
        registry,
        contains('PanelComponent()'),
        reason:
            'a `PanelComponent.spec` catalog entry resolves to the '
            'PanelComponent model and the registry instantiates it',
      );
      // Annotation order (`components: [TableComponent.spec,
      // PanelComponent.spec]`) is preserved, not the library's declaration
      // order.
      expect(
        registry.indexOf('TableComponent()'),
        lessThan(registry.indexOf('PanelComponent()')),
      );
    });

    test('the functions registry instantiates the class the `.spec` entry '
        'names', () {
      final int start = generated.indexOf('a2uiSchemaCatalogFunctions');
      expect(start, greaterThanOrEqualTo(0));
      expect(
        generated.substring(
          generated.lastIndexOf('final', start),
          start + 'a2uiSchemaCatalogFunctions'.length,
        ),
        contains('final List<FunctionImplementation>'),
        reason:
            'DECIDED: the functions registry is final (Schema.fromMap is '
            'a non-const extension-type constructor)',
      );
      expect(
        generated.substring(
          generated.lastIndexOf('final', start),
          start + 'a2uiSchemaCatalogFunctions'.length,
        ),
        isNot(contains('const List<FunctionImplementation>')),
        reason: 'the functions registry must not be const',
      );
      final int end = generated.indexOf(']', start);
      final String registry = generated.substring(start, end);
      expect(
        registry,
        contains('FormatPriceFunction()'),
        reason:
            'a `FormatPriceFunction.spec` catalog entry resolves '
            'to the FormatPriceFunction model and the registry instantiates it',
      );
      // The catalog names one function; the library declares another. An entry
      // resolving to the wrong model would leak it into the registry.
      expect(registry, isNot(contains('GreetFunction()')));
    });
  });

  group('Step 4: an unresolvable catalog entry fails the build', () {
    test('a components: `<Class>.spec` entry naming no @A2uiGenComponent class '
        'fails naming it', () async {
      // `GhostComponent` is neither declared nor imported and carries no
      // @A2uiGenComponent: `_readCatalog` cannot resolve the `GhostComponent.spec`
      // entry to a model, so the build fails naming the entry (fail
      // the build on an unresolvable entry).
      final LibraryElement library = await resolveGeneratorHost('''
$_kSdkShells
abstract class \$PanelComponent extends ComponentImplementation {}
@A2uiGenProps()
abstract class PanelProps({
  /// Heading
  @A2uiGenProp()
  required final String? title,
});
@A2uiGenComponent('Panel', allowedChildren: [])
class PanelComponent extends \$PanelComponent {
  const PanelComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    PanelProps props,
  ) => throw UnimplementedError();
}
@A2uiGenCatalog(
  id: 'ghost',
  instructions: 'x',
  components: [PanelComponent.spec, GhostComponent.spec],
)
class GhostCatalogDefinition {}
''');
      expect(
        () => PropsGenerator().generateLibrary(library),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            contains('GhostComponent'),
          ),
        ),
      );
    });

    test('a components: `<Class>.spec` entry naming a declared class that is '
        'not an @A2uiGenComponent fails naming it', () async {
      // `PlainWidget` IS declared — but it carries no @A2uiGenComponent, so it is
      // not a model the generator indexes and the `PlainWidget.spec` entry is
      // unresolvable.
      final LibraryElement library = await resolveGeneratorHost('''
$_kSdkShells
abstract class \$PanelComponent extends ComponentImplementation {}
@A2uiGenProps()
abstract class PanelProps({
  /// Heading
  @A2uiGenProp()
  required final String? title,
});
@A2uiGenComponent('Panel', allowedChildren: [])
class PanelComponent extends \$PanelComponent {
  const PanelComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    PanelProps props,
  ) => throw UnimplementedError();
}
class PlainWidget {
  const PlainWidget();

  static const ComponentSpec spec = ComponentSpec(
    'Plain',
    <String, Object?>{'type': 'object'},
  );
}
@A2uiGenCatalog(
  id: 'stray',
  instructions: 'x',
  components: [PanelComponent.spec, PlainWidget.spec],
)
class StrayCatalogDefinition {}
''');
      expect(
        () => PropsGenerator().generateLibrary(library),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            contains('PlainWidget'),
          ),
        ),
      );
    });

    test('a functions: `<Class>.spec` entry naming no @A2uiGenFunction class '
        'fails naming it', () async {
      // The mirror of the component case for `functions:` — `GhostFunction`
      // names no annotated function class the library declares or imports.
      final LibraryElement library = await resolveGeneratorHost('''
$_kSdkShells
abstract class \$GreetFunction extends FunctionImplementation {}
@A2uiGenProps()
abstract class GreetArgs({
  /// Who to greet
  @A2uiGenProp()
  required final String? name,
});
@A2uiGenFunction('greet', returnType: A2uiReturnType.string)
class GreetFunction extends \$GreetFunction {
  const GreetFunction();

  static String call(GreetArgs args, DataContext context) =>
      throw UnimplementedError();
}
@A2uiGenCatalog(
  id: 'ghost-functions',
  instructions: 'x',
  components: [],
  functions: [GreetFunction.spec, GhostFunction.spec],
)
class GhostFunctionCatalogDefinition {}
''');
      expect(
        () => PropsGenerator().generateLibrary(library),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(contains('GhostFunction'), contains('functions')),
          ),
        ),
      );
    });
  });

  group('Step 4: annotated classes are indexed, top-level functions are not', () {
    test('a library whose components are class-anchored generates', () async {
      // Only class-anchored components (each `@A2uiGenComponent` sits on a class
      // with a static `build` extending the `$`-base): the whole artifact set
      // emits, so the class route is the live one.
      final LibraryElement library = await resolveGeneratorHost('''
$_kSdkShells
abstract class \$PanelComponent extends ComponentImplementation {}
@A2uiGenProps()
abstract class PanelProps({
  /// Heading
  @A2uiGenProp()
  required final String? title,
});
@A2uiGenComponent('Panel', allowedChildren: [])
class PanelComponent extends \$PanelComponent {
  const PanelComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    PanelProps props,
  ) => throw UnimplementedError();
}
@A2uiGenCatalog(
  id: 'class-only',
  instructions: 'Emit Panel.',
  components: [PanelComponent.spec],
)
class ClassOnlyCatalogDefinition {}
''');
      final String generated = PropsGenerator().generateLibrary(library);
      expect(generated, contains('final ComponentApi panelComponentApi ='));
      expect(
        generated,
        contains('PanelProps panelPropsFrom(ComponentProps raw'),
      );
      expect(
        generated,
        contains(r'class $PanelComponent extends ComponentImplementation'),
        reason:
            r'the `$`-base declares the static const ComponentSpec '
            'spec carrier the catalog lists — pin the full header, not just '
            'the extends',
      );
      expect(
        generated,
        matches(r'PanelComponent\.build\(\s*context,\s*A2uiGenNode\(node\)'),
        reason:
            'the emitter breaks the forwarding call args onto lines at '
            '10-space indent; pin the forwarding semantically',
      );
    });

    test(
      'a stray top-level @A2uiGenComponent function is not indexed',
      () async {
        // The old route is gone: `generateLibrary` indexes `library.classes`, so a
        // top-level `@A2uiGenComponent` function is invisible to it. The class route
        // runs and emits nothing for the stray function.
        final LibraryElement library = await resolveGeneratorHost('''
$_kSdkShells
@A2uiGenProps()
abstract class OrphanProps({
  /// A label
  @A2uiGenProp()
  required final String? label,
});
@A2uiGenComponent('Orphan', allowedChildren: [])
Widget buildOrphan(
  BuildContext context,
  A2uiGenNode node,
  OrphanProps props,
) => throw UnimplementedError();
''');
        final String generated = PropsGenerator().generateLibrary(library);
        expect(generated, isNot(contains('final ComponentApi ')));
        expect(generated, isNot(contains('orphanComponentApi')));
        expect(generated, isNot(contains(r'class $OrphanComponent ')));
        expect(generated, isNot(contains('buildOrphan')));
      },
    );

    test(
      'a stray top-level @A2uiGenFunction function is not indexed',
      () async {
        // The function mirror: a top-level `@A2uiGenFunction` body is invisible to
        // the class-indexing generator, so no function chunk is emitted for it.
        final LibraryElement library = await resolveGeneratorHost('''
$_kSdkShells
@A2uiGenProps()
abstract class OrphanArgs({
  /// Who to greet
  @A2uiGenProp()
  required final String? name,
});
@A2uiGenFunction('orphan', returnType: A2uiReturnType.string)
String greetOrphan(OrphanArgs args, DataContext context) =>
    throw UnimplementedError();
''');
        final String generated = PropsGenerator().generateLibrary(library);
        expect(generated, isNot(contains('final FunctionApi ')));
        expect(generated, isNot(contains('orphanFunctionApi')));
        expect(generated, isNot(contains(r'class $OrphanFunction ')));
      },
    );

    test(
      'the new-mode gate counts an @A2uiGenComponent-annotated class',
      () async {
        // A2uiGenPropsGenerator.generate decides whether PartBuilder emits output by
        // scanning library.classes for new-mode declarations. A library whose only
        // new-mode declaration is an @A2uiGenComponent-annotated CLASS must be treated
        // as new-mode.
        final LibraryElement library = await resolveGeneratorHost('''
$_kSdkShells
abstract class \$PanelComponent extends ComponentImplementation {}
@A2uiGenProps()
abstract class PanelProps({
  /// Heading
  @A2uiGenProp()
  required final String? title,
});
@A2uiGenComponent('Panel', allowedChildren: [])
class PanelComponent extends \$PanelComponent {
  const PanelComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    PanelProps props,
  ) => throw UnimplementedError();
}
''');
        final String output = await A2uiGenPropsGenerator().generate(
          LibraryReader(library),
          _NoStep(),
        );
        expect(
          output,
          isNotEmpty,
          reason:
              'a library whose only new-mode declaration is an '
              '@A2uiGenComponent-annotated class must be new-mode',
        );
      },
    );

    test(
      'the new-mode gate counts an @A2uiGenFunction-annotated class',
      () async {
        // The function mirror: the only new-mode declaration is an
        // @A2uiGenFunction-annotated CLASS.
        final LibraryElement library = await resolveGeneratorHost('''
$_kSdkShells
abstract class \$GreetFunction extends FunctionImplementation {}
@A2uiGenProps()
abstract class GreetArgs({
  /// Who to greet
  @A2uiGenProp()
  required final String? name,
});
@A2uiGenFunction('greet', returnType: A2uiReturnType.string)
class GreetFunction extends \$GreetFunction {
  const GreetFunction();

  static String call(GreetArgs args, DataContext context) =>
      throw UnimplementedError();
}
''');
        final String output = await A2uiGenPropsGenerator().generate(
          LibraryReader(library),
          _NoStep(),
        );
        expect(
          output,
          isNotEmpty,
          reason:
              'a library whose only new-mode declaration is an '
              '@A2uiGenFunction-annotated class must be new-mode',
        );
      },
    );

    test(
      'the new-mode gate ignores a stray top-level @A2uiGenFunction function',
      () async {
        // The old top-level-function route is gone from the gate too: a library with
        // NO new-mode class declaration and only a top-level @A2uiGenFunction function
        // is NOT new-mode, so the generator returns the empty string.
        final LibraryElement library = await resolveGeneratorHost('''
$_kSdkShells
@A2uiGenFunction('orphan', returnType: A2uiReturnType.string)
String greetOrphan(String args, DataContext context) =>
    throw UnimplementedError();
''');
        final String output = await A2uiGenPropsGenerator().generate(
          LibraryReader(library),
          _NoStep(),
        );
        expect(
          output,
          isEmpty,
          reason:
              'a top-level @A2uiGenFunction function is no longer a new-mode '
              'declaration; only annotated classes are',
        );
      },
    );

    test('the new-mode gate still counts an @A2uiGenComponent-annotated class '
        '(positive control)', () async {
      // Positive control for the gate test above: a library whose only new-mode
      // declaration is an @A2uiGenComponent-annotated CLASS returns non-empty output,
      // so the empty result above is the gate rejecting the top-level function, not
      // a broken harness.
      final LibraryElement library = await resolveGeneratorHost('''
$_kSdkShells
abstract class \$PanelComponent extends ComponentImplementation {}
@A2uiGenProps()
abstract class PanelProps({
  /// Heading
  @A2uiGenProp()
  required final String? title,
});
@A2uiGenComponent('Panel', allowedChildren: [])
class PanelComponent extends \$PanelComponent {
  const PanelComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    PanelProps props,
  ) => throw UnimplementedError();
}
''');
      final String output = await A2uiGenPropsGenerator().generate(
        LibraryReader(library),
        _NoStep(),
      );
      expect(
        output,
        isNotEmpty,
        reason:
            'an @A2uiGenComponent-annotated class is a new-mode declaration '
            'the gate counts and generateLibrary emits a chunk for',
      );
    });
  });
}

/// A [BuildStep] that is never touched: [A2uiGenPropsGenerator.generate] reads
/// only the [LibraryReader]'s element, so the gate tests need a non-null
/// argument and nothing more.
class _NoStep implements BuildStep {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('BuildStep is not used by these tests');
}
