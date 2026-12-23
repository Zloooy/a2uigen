library;

import 'dart:io' as io;

import 'package:a2uigen/src/props_generator.dart';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/diagnostic/diagnostic.dart';
import 'package:analyzer/file_system/physical_file_system.dart';
import 'package:build/build.dart' show BuildStep;
import 'package:test/test.dart';
import 'package:source_gen/source_gen.dart'
    show InvalidGenerationSourceError, LibraryReader;

import 'synthetic_library.dart';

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

const String _kStep2Annotations =
    '''
$a2uiActionContractStandIn
$a2uiCallContractStandIn
/// The args-class marker. `anyOf` lives HERE (Step 2): the class-level branch
/// list is read off the `@A2uiGenProps` marker, never off a field's
/// `@A2uiGenProp`.
class A2uiGenProps {
  const A2uiGenProps({this.anyOf});

  final List<Object?>? anyOf;
}

class A2uiGenProp {
  // FLAT keys that stay: they describe the value, not the role.
  final String? description;
  final Object? defaultValue;
  final bool? required;
  final num? minimum;
  final int? minItems;
  final String? format;
  final String? type;
  final bool? validate;
  // The role carriers (at most one per annotation).
  final A2uiAction? action;
  final A2uiCall? call;
  final A2uiWritable? writable;
  final A2uiChild? child;
  final A2uiChildList? children;
  // Spellable ONLY so the reader can reject them: `oneOf` belongs to a carrier,
  // `bindable` is gated off (a2ui_core 0.10.0), `calls`/`contract` moved into
  // `A2uiCall`, and `anyOf` moved to the args-class marker above.
  final List<Object?>? oneOf;
  final List<Object?>? anyOf;
  final bool bindable;
  final List<FunctionSpec>? calls;
  final CallContract? contract;
  const A2uiGenProp({
    this.description,
    this.defaultValue,
    this.required,
    this.minimum,
    this.minItems,
    this.format,
    this.type,
    this.validate,
    this.action,
    this.call,
    this.writable,
    this.child,
    this.children,
    this.oneOf,
    this.anyOf,
    this.bindable = false,
    this.calls,
    this.contract,
  });
}

/// The action-role carrier: `@A2uiGenProp(action: A2uiAction(...))`. A const
/// value, not an annotation.
class A2uiAction {
  const A2uiAction({this.contract, this.oneOf});

  final ActionContract? contract;
  final List<Object?>? oneOf;
}

/// The call-role carrier: `@A2uiGenProp(call: A2uiCall(...))`.
class A2uiCall {
  const A2uiCall({this.calls, this.contract, this.oneOf});

  final List<FunctionSpec>? calls;
  final CallContract? contract;
  final List<Object?>? oneOf;
}

/// The writable-role carrier: `@A2uiGenProp(writable: A2uiWritable())`.
class A2uiWritable {
  const A2uiWritable();
}

/// The single-child carrier: `@A2uiGenProp(child: A2uiChild())`.
class A2uiChild {
  const A2uiChild();
}

/// The child-list carrier: `@A2uiGenProp(children: A2uiChildList())`.
class A2uiChildList {
  const A2uiChildList({this.minItems});

  final int? minItems;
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
    'common_types.json#/\$defs/DataBinding',
  );
  static const A2uiGenRef functionCall = A2uiGenRef.def(
    'common_types.json#/\$defs/FunctionCall',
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

const String _kStep2Barrel = '''
export 'src/a2ui_node.dart' show A2uiGenNode;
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

const String _kBaseShells = '''
abstract class \$TableComponent extends ComponentImplementation {}
abstract class \$CardComponent extends ComponentImplementation {}
abstract class \$FormatPriceFunction extends FunctionImplementation {}
abstract class \$GreetFunction extends FunctionImplementation {}
''';

const String _kSdkShells =
    '''
import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2uigen_annotation/a2uigen_annotation.dart';

class BuildContext {}

class Widget {}

class ChildWidgetBuilder {}

/// The plain-named context type the `@A2uiGenFunction` class's `call` method's
/// parameter must be — recognized by *declared name*.
class DataContext {}

/// The `a2ui_core` validator result — the reader's return-type check
/// recognizes it by *declared name* (structural, like `DataContext`).
class ValidationResult {
  final bool valid;
  const ValidationResult(this.valid);
}

$a2uiBaseStandIns
''';

Future<LibraryElement> resolveGeneratorHost(String hostSource) {
  return resolveSyntheticLibraryWith(
    <SyntheticFile>[
      const SyntheticFile(kA2uiAnnotationCanonicalUri, _kStep2Annotations),
      const SyntheticFile(
        kA2uiGenNodeCanonicalUri,
        kCanonicalA2uiGenNodeStandIn,
      ),
      const SyntheticFile(
        'package:a2uigen_annotation/a2uigen_annotation.dart',
        _kStep2Barrel,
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

const String _kMixedSource =
    '''
$_kCoreEnums
$_kSdkShells
$_kBaseShells
$_kTextAlignEnum

class TableProps {
  const TableProps({
    /// Column headers
    required this.columns,
    this.align,
  });

  final List<String> columns;
  final TextAlign? align;
}

@A2uiGenComponent('Table', allowedChildren: [])
class TableComponent extends \$TableComponent {
  const TableComponent();

  static Widget build({
    required BuildContext context,
    required A2uiGenNode node,
    required List<String> columns,
    TextAlign? align,
  }) => throw UnimplementedError();
}

class FormatPriceArgs {
  const FormatPriceArgs({
    /// The amount
    required this.value,
    this.currency,
  });

  final num value;
  final String? currency;
}

@A2uiGenFunction('formatPrice', returnType: A2uiFunctionReturn.string(),
    description: 'Formats an amount as currency.')
class FormatPriceFunction extends \$FormatPriceFunction {
  const FormatPriceFunction();

  static String call({
    required num value,
    String? currency,
    required DataContext context,
  }) => throw UnimplementedError();
}

@A2uiGenCatalog(
  id: 'table-catalog',
  instructions: 'Emit Table components.',
  components: [TableComponent.spec],
  functions: [FormatPriceFunction.spec],
)
class TableCatalogDefinition {}
''';

const String _kFunctionOnlySource =
    '''
$_kCoreEnums
$_kSdkShells
abstract class \$GreetFunction extends FunctionImplementation {}

class GreetArgs {
  const GreetArgs({
    /// Who to greet
    required this.name,
  });

  final String? name;
}

@A2uiGenFunction('greet', returnType: A2uiFunctionReturn.string(),
    description: 'Greets someone.')
class GreetFunction extends \$GreetFunction {
  const GreetFunction();

  static String call({
    required String? name,
    required DataContext context,
  }) => throw UnimplementedError();
}
''';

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

bool _hasStaticTypeErrorNaming(List<Diagnostic> diagnostics, String marker) {
  return diagnostics.any(
    (Diagnostic d) =>
        (d.severity == Severity.error || d.severity == Severity.warning) &&
        d.message.contains(marker),
  );
}

void main() {
  group('PropsGenerator.generateLibrary: components + functions + catalog', () {
    late final String generated;

    setUpAll(() async {
      final LibraryElement library = await resolveGeneratorHost(_kMixedSource);
      generated = PropsGenerator().generateLibrary(library);
    });

    test('emits the component chunks in the same part file', () {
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
        matches(r'TableComponent\.build\(\s*columns:\s*columnsDecoded'),
        reason: 'the emitter forwards decoded values as named args to build',
      );
    });

    test('emits the function chunks in the same part file', () {
      expect(
        generated,
        contains('final FunctionApi formatPriceFunctionApi = FunctionApi('),
      );
      expect(generated, contains("name: 'formatPrice',"));
      expect(generated, contains('returnType: A2uiFunctionReturn.string(),'));
      expect(
        generated,
        contains('return FormatPriceFunction.call('),
        reason: 'the execute forward calls the function with named args',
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

    test('functions emit after the component chunks', () {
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
    test(
      'a function-only library is new-mode and emits the function chunk',
      () async {
        final LibraryElement library = await resolveGeneratorHost(
          _kFunctionOnlySource,
        );
        final String generated = PropsGenerator().generateLibrary(library);
        expect(
          generated,
          contains('final FunctionApi greetFunctionApi = FunctionApi('),
        );
        expect(generated, contains("name: 'greet',"));
        expect(generated, contains('returnType: A2uiFunctionReturn.string(),'));
        expect(
          generated,
          contains('return GreetFunction.call('),
          reason: 'the execute forward calls the function with named args',
        );
        expect(
          generated,
          contains(r'class $GreetFunction extends FunctionImplementation'),
          reason:
              r'the `$`-base declares the static const FunctionSpec '
              'spec carrier the catalog lists — pin the full header, not just '
              'the extends',
        );

        expect(generated, isNot(contains('final ComponentApi ')));
        expect(generated, isNot(contains('ComponentImplementation')));
        expect(generated, isNot(contains('CatalogImplementation')));
      },
    );
  });

  group('catalog function errors', () {
    const String kMarkerCatalogPrelude =
        '''
$a2uiBaseStandIns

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

$a2uiFunctionAnnotationStandIns
class DataContext {}

class ValidationResult {
  final bool valid;
  const ValidationResult(this.valid);
}
''';

    test('a stray component class in functions: is a compile-time boundary '
        '(marker typing)', () async {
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
    returnType: A2uiFunctionReturn.void_(),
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
      final LibraryElement library = await resolveGeneratorHost('''
$_kCoreEnums
$_kSdkShells
abstract class \$PanelComponent extends ComponentImplementation {}

class PanelProps {
  const PanelProps({
    /// Heading
    required this.title,
  });

  final String? title;
}

@A2uiGenComponent('Panel', allowedChildren: [])
class PanelComponent extends \$PanelComponent {
  const PanelComponent();

  static Widget build({
    required BuildContext context,
    required A2uiGenNode node,
    required String? title,
  }) => throw UnimplementedError();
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

    test('an @A2uiGenFunction with an unsupported param type fails naming the body', () async {
      final LibraryElement library = await resolveGeneratorHost('''
$_kCoreEnums
$_kSdkShells
abstract class \$OrphanFunction extends FunctionImplementation {}
@A2uiGenFunction('orphan', returnType: A2uiFunctionReturn.string())
class OrphanFunction extends \$OrphanFunction {
  const OrphanFunction();

  static String call({required Set<String> tags, required DataContext context}) =>
      throw UnimplementedError();
}
''');
      expect(
        () => PropsGenerator().generateLibrary(library),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(contains('OrphanFunction'), contains('tags')),
          ),
        ),
      );
    });
  });

  group('two props classes and a nested class generate without '
      'name collisions', () {
    const String kTwoPropsSource =
        '''
$_kCoreEnums
$_kSdkShells
abstract class \$TableComponent extends ComponentImplementation {}
abstract class \$CardComponent extends ComponentImplementation {}
$_kTextAlignEnum

class TableProps {
  const TableProps({
    /// Column headers
    required this.columns,
    this.align,
    /// The tabs
    this.tabs,
  });

  final List<String> columns;
  final TextAlign? align;
  final List<TableTab>? tabs;
}

/// The nested `@A2uiGenProps()` class for TableComponent's tabs field.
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
    required BuildContext context,
    required A2uiGenNode node,
    required List<String> columns,
    TextAlign? align,
    List<TableTab>? tabs,
  }) => throw UnimplementedError();
}

class CardProps {
  const CardProps({
    /// Heading
    required this.title,
  });

  final String? title;
}

@A2uiGenComponent('Card', allowedChildren: [])
class CardComponent extends \$CardComponent {
  const CardComponent();

  static Widget build({
    required BuildContext context,
    required A2uiGenNode node,
    required String? title,
  }) => throw UnimplementedError();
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

    test('each component emits its api and builder exactly once', () {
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

      expect(countOf('final ComponentApi tableComponentApi ='), 1);
      expect(countOf('final ComponentApi cardComponentApi ='), 1);
      expect(
        countOf(r'class $TableComponent extends ComponentImplementation'),
        1,
      );
      expect(
        countOf(r'class $CardComponent extends ComponentImplementation'),
        1,
      );
    });

    test('the nested class contributes its sub-decoder without colliding with '
        'the second component', () {
      expect(generated, contains("raw['tabs']"));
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

  group('Step 4: catalog entries resolve to the indexed impl-class models', () {
    const String kEntryResolutionSource =
        '''
$_kCoreEnums
$_kSdkShells
$_kBaseShells

class TableProps {
  const TableProps({
    /// Column headers
    required this.columns,
  });

  final List<String> columns;
}

@A2uiGenComponent('Table', allowedChildren: [])
class TableComponent extends \$TableComponent {
  const TableComponent();

  static Widget build({
    required BuildContext context,
    required A2uiGenNode node,
    required List<String> columns,
  }) => throw UnimplementedError();
}

class PanelProps {
  const PanelProps({
    /// Heading
    required this.title,
  });

  final String? title;
}

@A2uiGenComponent('Panel', allowedChildren: [])
class PanelComponent extends \$PanelComponent {
  const PanelComponent();

  static Widget build({
    required BuildContext context,
    required A2uiGenNode node,
    required String? title,
  }) => throw UnimplementedError();
}

class FormatPriceArgs {
  const FormatPriceArgs({
    /// The amount
    required this.value,
  });

  final num value;
}

@A2uiGenFunction('formatPrice', returnType: A2uiFunctionReturn.string())
class FormatPriceFunction extends \$FormatPriceFunction {
  const FormatPriceFunction();

  static String call({
    required num value,
    required DataContext context,
  }) => throw UnimplementedError();
}

class GreetArgs {
  const GreetArgs({
    /// Who to greet
    required this.name,
  });

  final String? name;
}

@A2uiGenFunction('greet', returnType: A2uiFunctionReturn.string())
class GreetFunction extends \$GreetFunction {
  const GreetFunction();

  static String call({
    required String? name,
    required DataContext context,
  }) => throw UnimplementedError();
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
      expect(generated, contains('final ComponentApi tableComponentApi ='));
      expect(generated, contains('final ComponentApi panelComponentApi ='));
      expect(
        generated,
        contains('return PanelComponent.build('),
        reason: 'the builder forwards to build with named args',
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
        contains('return FormatPriceFunction.call('),
        reason: 'the execute forward calls the function with named args',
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

      expect(
        registry.indexOf('PanelComponent()'),
        lessThan(registry.indexOf('TableComponent()')),
      );
    });

    test(
      'the functions registry instantiates the class the annotation names',
      () {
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

        expect(registry, isNot(contains('GreetFunction()')));
      },
    );
  });

  group('Step 4: catalog `.spec` entries resolve to the indexed impl-class '
      'models', () {
    const String kSchemaEntrySource =
        '''
$_kCoreEnums
$_kSdkShells
$_kBaseShells

class TableProps {
  const TableProps({
    /// Column headers
    required this.columns,
  });

  final List<String> columns;
}

@A2uiGenComponent('Table', allowedChildren: [])
class TableComponent extends \$TableComponent {
  const TableComponent();

  static Widget build({
    required BuildContext context,
    required A2uiGenNode node,
    required List<String> columns,
  }) => throw UnimplementedError();
}

class PanelProps {
  const PanelProps({
    /// Heading
    required this.title,
  });

  final String? title;
}

@A2uiGenComponent('Panel', allowedChildren: [])
class PanelComponent extends \$PanelComponent {
  const PanelComponent();

  static Widget build({
    required BuildContext context,
    required A2uiGenNode node,
    required String? title,
  }) => throw UnimplementedError();
}

class FormatPriceArgs {
  const FormatPriceArgs({
    /// The amount
    required this.value,
  });

  final num value;
}

@A2uiGenFunction('formatPrice', returnType: A2uiFunctionReturn.string())
class FormatPriceFunction extends \$FormatPriceFunction {
  const FormatPriceFunction();

  static String call({
    required num value,
    required DataContext context,
  }) => throw UnimplementedError();
}

class GreetArgs {
  const GreetArgs({
    /// Who to greet
    required this.name,
  });

  final String? name;
}

@A2uiGenFunction('greet', returnType: A2uiFunctionReturn.string())
class GreetFunction extends \$GreetFunction {
  const GreetFunction();

  static String call({
    required String? name,
    required DataContext context,
  }) => throw UnimplementedError();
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
      expect(generated, contains('final ComponentApi tableComponentApi ='));
      expect(generated, contains('final ComponentApi panelComponentApi ='));
      expect(
        generated,
        contains('return PanelComponent.build('),
        reason: 'the builder forwards to build with named args',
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
        contains('return FormatPriceFunction.call('),
        reason: 'the execute forward calls the function with named args',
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

      expect(registry, isNot(contains('GreetFunction()')));
    });
  });

  group('Step 4: an unresolvable catalog entry fails the build', () {
    test('a components: `<Class>.spec` entry naming no @A2uiGenComponent class '
        'fails naming it', () async {
      final LibraryElement library = await resolveGeneratorHost('''
$_kCoreEnums
$_kSdkShells
abstract class \$PanelComponent extends ComponentImplementation {}

class PanelProps {
  const PanelProps({
    /// Heading
    required this.title,
  });

  final String? title;
}

@A2uiGenComponent('Panel', allowedChildren: [])
class PanelComponent extends \$PanelComponent {
  const PanelComponent();

  static Widget build({
    required BuildContext context,
    required A2uiGenNode node,
    required String? title,
  }) => throw UnimplementedError();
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
      final LibraryElement library = await resolveGeneratorHost('''
$_kCoreEnums
$_kSdkShells
abstract class \$PanelComponent extends ComponentImplementation {}

class PanelProps {
  const PanelProps({
    /// Heading
    required this.title,
  });

  final String? title;
}

@A2uiGenComponent('Panel', allowedChildren: [])
class PanelComponent extends \$PanelComponent {
  const PanelComponent();

  static Widget build({
    required BuildContext context,
    required A2uiGenNode node,
    required String? title,
  }) => throw UnimplementedError();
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
      final LibraryElement library = await resolveGeneratorHost('''
$_kCoreEnums
$_kSdkShells
abstract class \$GreetFunction extends FunctionImplementation {}

class GreetArgs {
  const GreetArgs({
    /// Who to greet
    required this.name,
  });

  final String? name;
}

@A2uiGenFunction('greet', returnType: A2uiFunctionReturn.string())
class GreetFunction extends \$GreetFunction {
  const GreetFunction();

  static String call({
    required String? name,
    required DataContext context,
  }) => throw UnimplementedError();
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
      final LibraryElement library = await resolveGeneratorHost('''
$_kCoreEnums
$_kSdkShells
abstract class \$PanelComponent extends ComponentImplementation {}

class PanelProps {
  const PanelProps({
    /// Heading
    required this.title,
  });

  final String? title;
}

@A2uiGenComponent('Panel', allowedChildren: [])
class PanelComponent extends \$PanelComponent {
  const PanelComponent();

  static Widget build({
    required BuildContext context,
    required A2uiGenNode node,
    required String? title,
  }) => throw UnimplementedError();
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
      expect(generated, contains('return PanelComponent.build('));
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
        matches(r'PanelComponent\.build\(\s*title:\s*titleDecoded'),
        reason: 'the builder forwards decoded values as named args to build',
      );
    });

    test(
      'a stray top-level @A2uiGenComponent function is not indexed',
      () async {
        final LibraryElement library = await resolveGeneratorHost('''
$_kCoreEnums
$_kSdkShells

class OrphanProps {
  const OrphanProps({
    /// A label
    required this.label,
  });

  final String? label;
}

@A2uiGenComponent('Orphan', allowedChildren: [])
Widget buildOrphan({
  required BuildContext context,
  required A2uiGenNode node,
  required String? label,
}) => throw UnimplementedError();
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
        final LibraryElement library = await resolveGeneratorHost('''
$_kCoreEnums
$_kSdkShells

class OrphanArgs {
  const OrphanArgs({
    /// Who to greet
    required this.name,
  });

  final String? name;
}

@A2uiGenFunction('orphan', returnType: A2uiFunctionReturn.string())
String greetOrphan({required String? name, required DataContext context}) =>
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
        final LibraryElement library = await resolveGeneratorHost('''
$_kCoreEnums
$_kSdkShells
abstract class \$PanelComponent extends ComponentImplementation {}

class PanelProps {
  const PanelProps({
    /// Heading
    required this.title,
  });

  final String? title;
}

@A2uiGenComponent('Panel', allowedChildren: [])
class PanelComponent extends \$PanelComponent {
  const PanelComponent();

  static Widget build({
    required BuildContext context,
    required A2uiGenNode node,
    required String? title,
  }) => throw UnimplementedError();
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
        final LibraryElement library = await resolveGeneratorHost('''
$_kCoreEnums
$_kSdkShells
abstract class \$GreetFunction extends FunctionImplementation {}

class GreetArgs {
  const GreetArgs({
    /// Who to greet
    required this.name,
  });

  final String? name;
}

@A2uiGenFunction('greet', returnType: A2uiFunctionReturn.string())
class GreetFunction extends \$GreetFunction {
  const GreetFunction();

  static String call({
    required String? name,
    required DataContext context,
  }) => throw UnimplementedError();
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
        final LibraryElement library = await resolveGeneratorHost('''
$_kCoreEnums
$_kSdkShells
@A2uiGenFunction('orphan', returnType: A2uiFunctionReturn.string())
String greetOrphan({required String? name, required DataContext context}) =>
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
      final LibraryElement library = await resolveGeneratorHost('''
$_kCoreEnums
$_kSdkShells
abstract class \$PanelComponent extends ComponentImplementation {}

class PanelProps {
  const PanelProps({
    /// Heading
    required this.title,
  });

  final String? title;
}

@A2uiGenComponent('Panel', allowedChildren: [])
class PanelComponent extends \$PanelComponent {
  const PanelComponent();

  static Widget build({
    required BuildContext context,
    required A2uiGenNode node,
    required String? title,
  }) => throw UnimplementedError();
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

class _NoStep implements BuildStep {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('BuildStep is not used by these tests');
}
