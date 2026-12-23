/// Shared fixture helpers for the catalog-JSON-export tests
/// (`catalog_json_export_test.dart`, `catalog_export_cli_test.dart`).
///
/// Unlike `synthetic_library.dart`'s `resolveSyntheticLibraryWith` — which
/// registers *stand-in* annotation/core libraries under `package:` URIs — the
/// export feature analyzes a REAL on-disk project directory against the REAL
/// `package:a2uigen_annotation` and `package:a2ui_core` packages. The generator's
/// canonical-URI checkers (`annotation_checkers.dart`) key on
/// `package:a2uigen_annotation/src/annotations.dart#<Marker>`, so a fixture whose
/// annotations resolve to the installed package's declarations matches them
/// exactly, and `a2ui_core`'s real `Catalog`/`ComponentApi`/`FunctionApi`/
/// `Schema` types are available to the fixture sources.
///
/// ## The package_config trick
///
/// The temp project's `.dart_tool/package_config.json` is THIS package's own
/// resolved config with only the `a2uigen` entry repointed at the temp root
/// (see `support/analyzer_harness.dart`). Every other entry —
/// `a2uigen_annotation`, `a2ui_core`, `analyzer`, … — keeps pointing at the
/// real pub cache / path packages the generator resolves against, so the
/// fixture needs no network and no `pub get`. The SDK locator, the
/// package-config copy, the project writer, and the resolver all live in
/// `support/analyzer_harness.dart`; this file only re-exports them and holds
/// the fixture sources.
///
/// ## `$`-escaping
///
/// Fixture sources are `'''` strings interpolated into the templates below, so
/// every generated `$` spelling (`$TableComponent`, `#/$defs/...`) must be
/// written `\$` in the fixture, exactly as `props_generator_test.dart` does.
///
/// ## Step 2/3 carrier surface (hard switch)
///
/// These sources are analyzed against the REAL `package:a2uigen_annotation`,
/// so they use the Step 2/3 named-method API: component `build` and function
/// `call` methods declare their props/args as NAMED parameters directly — no
/// separate `@A2uiGenProps` carrier class for component or function
/// implementations. Requiredness is from Dart's `required` keyword only (no
/// `@A2uiGenProp(required:)`). Services (BuildContext, A2uiGenNode,
/// ChildWidgetBuilder for components; DataContext for functions) are injected
/// by declared type as named params. Role-specific constructors
/// (`@A2uiGenProp.children()`, `.child()`, `.action()`, `.call()`) annotate
/// individual named params where needed.
library;

import 'dart:convert';
import 'dart:io' as io;

import 'package:analyzer/dart/element/element.dart';
import 'package:test/test.dart';

import 'support/analyzer_harness.dart';

export 'support/analyzer_harness.dart'
    show
        dartSdkPath,
        dartExecutable,
        copyPackageConfig,
        writeRealPackageProject,
        packageUriFor,
        analysisContextCollection,
        resolveProjectLibrary;

/// A minimal host package for the CLI's
/// `dart run a2uigen:generate_catalog_json` invocation: a
/// `pubspec.yaml` whose `a2uigen` dependency is a path dependency on
/// the real package, plus a `package_config.json` copied from the real
/// package (via [copyPackageConfig]) so `dart run` resolves the executable
/// without a `pub get` — and therefore without network.
///
/// NOTE: not used by the current suites (the CLI tests invoke the script by
/// path with `--no-pub`). Kept for a later step that pins the
/// `dart run a2uigen:<executable>` spelling.
io.Directory writeCliHost({required String generatorPackageRoot}) {
  final io.Directory temp = io.Directory.systemTemp.createTempSync(
    'a2ui_cli_host_',
  );
  addTearDown(() => temp.deleteSync(recursive: true));
  io.File('${temp.path}/pubspec.yaml').writeAsStringSync('''
name: cli_host
environment:
  sdk: ^3.14.0
dependencies:
  a2uigen:
    path: '${generatorPackageRoot.replaceAll(r'\', '/')}'
''');
  copyPackageConfig(
    projectRoot: temp.path,
    rewritePackageName: 'a2uigen',
    rewriteRootUri: temp.path,
  );
  return temp;
}

/// Creates a temp project directory holding [sources] (path → contents, e.g.
/// `'lib/table_catalog.dart'`), a minimal `pubspec.yaml`, and a
/// `package_config.json` copied from THIS package with the `a2uigen`
/// entry repointed at the temp root (see the library doc comment).
///
/// Thin wrapper over the shared harness's [writeRealPackageProject].
///
/// The directory is deleted in `addTearDown`.
io.Directory writeProjectFixture(
  Map<String, String> sources, {
  String name = 'my_app',
}) {
  return writeRealPackageProject(sources, name: name);
}

/// Creates a temp project directory like [writeProjectFixture] but WITHOUT a
/// `.dart_tool/package_config.json` — the missing-package-config error case.
io.Directory writeProjectFixtureWithoutPackageConfig(
  Map<String, String> sources, {
  String name = 'my_app',
}) {
  return writeRealPackageProject(sources, name: name, withPackageConfig: false);
}

/// The `@A2uiGenCatalog`-annotated class named [className] in [library].
InterfaceElement catalogClassNamed(LibraryElement library, String className) {
  for (final InterfaceElement klass in library.classes) {
    if (klass.name == className) return klass;
  }
  throw StateError('the fixture library declares no $className class');
}

// -----------------------------------------------------------------------------
// The shared fixture sources
// -----------------------------------------------------------------------------

/// The SDK shells the fixture's `build`/`call` signatures mention, plus the
/// `$`-base shells the annotated implementation classes extend.
///
/// Step 2/3 API: components and functions use named parameters directly on
/// build/call methods. No separate @A2uiGenProps carrier classes for component
/// or function implementations — those are only for nested models with traits/codecs.
///
/// The refs — the child ref `ComponentNode<T extends ComponentApi>`
/// (`src/resolution/component_node.dart`) and the action ref `NodeAction`
/// typedef (`src/core/metadata.dart`) — the `Object` carrier, and the
/// `ComponentApi`/`ComponentImplementation`/`FunctionApi`/
/// `FunctionImplementation` bases come from the REAL `package:a2ui_core` (the
/// classifier's `_libraryIsTrusted` trusts that URI and rejects a resolved
/// same-named impostor), so the host imports it and declares only the plain
/// shells. The two refs are declared in the SDK's own `src/` libraries and
/// RE-EXPORTED through the `a2ui_core.dart` barrel, which is why the bare
/// spellings resolve from the single import below.
///
/// NOTE: the generator ALSO recognizes the older `A2uiGenNodeRef`/`A2uiGenActionRef`
/// spellings (`sdk_contract.dart`'s `childRefNames`/`actionRefNames`), but
/// those are generator-side stand-in names: they are declared NOWHERE in the
/// installed `a2ui_core 0.9.0`. A fixture analyzed against the real package —
/// unlike the synthetic-harness fixtures, which declare them as host shells —
/// must spell the child ref `ComponentNode<ComponentApi>` and the action ref
/// `NodeAction`, or the lexeme does not resolve and the field classifies as an
/// unknown type.
///
/// The `A2uiReturnType`/`AllowedCallers` values the annotations spell
/// are the real `a2ui_core` enums too.
const String kExportSdkShells = '''
import 'package:a2uigen_annotation/a2uigen_annotation.dart';
import 'package:a2ui_core/a2ui_core.dart';

class BuildContext {}

class A2uiGenNode {}

class Widget {}

class ChildWidgetBuilder {}

/// The plain-named context type the `@A2uiGenFunction` class's `call` method's
/// DataContext parameter — recognized by *declared name*.
class DataContext {}

/// The `a2ui_core` validator result — the reader's return-type check
/// recognizes it by *declared name* (structural, like `DataContext`).
class ValidationResult {
  final bool valid;
  const ValidationResult(this.valid);
}

abstract class \$PanelComponent extends ComponentImplementation {}

abstract class \$CardComponent extends ComponentImplementation {}

abstract class \$GreetFunction extends FunctionImplementation {}

abstract class \$OpenUrlFunction extends FunctionImplementation {}
''';

/// The Panel + Card + greet + openUrl fixture: the components carry
/// `description:` / `allowedParents:` / `allowedChildren:` and the functions
/// carry `returnType:` / `description:` / `allowedCallers:` /
/// `requiresUserActivation:`, so the export's component/function metadata
/// assertions ride it.
///
/// Step 2/3 API: no separate @A2uiGenProps carrier classes for component or
/// function implementations. Fields are direct named parameters on build/call
/// methods. Requiredness is from Dart `required` keyword only. Services are
/// injected by declared type as named params.
///
/// `TableCatalogDefinition` is the single-catalog fixture; the two-catalog
/// fixtures reuse these declarations and add their own definition classes.
const String kExportFixtureSource =
    '''
$kExportSdkShells

@A2uiGenComponent('Panel', description: 'A panel.', allowedChildren: [])
class PanelComponent extends \$PanelComponent {
  const PanelComponent();

  static Widget build({
    /// Heading
    required String? title,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('Card', description: 'A card.', allowedParents: ['Row'])
class CardComponent extends \$CardComponent {
  const CardComponent();

  static Widget build({
    /// Heading
    required String? title,
    @A2uiGenProp.children() List<ComponentNode<ComponentApi>>? children,
    required BuildContext context,
    required A2uiGenNode node,
    required ChildWidgetBuilder buildChild,
  }) => throw UnimplementedError();
}

@A2uiGenFunction('greet', returnType: A2uiFunctionReturn.string(),
    description: 'Greets someone.', allowedCallers: AllowedCallers.agentOnly)
class GreetFunction extends \$GreetFunction {
  const GreetFunction();

  static String call({
    /// Who to greet
    required String? name,
    DataContext? dataContext,
  }) => throw UnimplementedError();
}

@A2uiGenFunction('openUrl', returnType: A2uiFunctionReturn.void_(),
    description: 'Opens a URL.', requiresUserActivation: true)
class OpenUrlFunction extends \$OpenUrlFunction {
  const OpenUrlFunction();

  static void call({
    /// The URL to open
    required String? url,
    DataContext? dataContext,
  }) {}
}

@A2uiGenCatalog(
  id: 'https://example.com/catalogs/table/v1/catalog.json',
  preamble: 'Emit Panel and Card components.',
  components: [PanelComponent.spec, CardComponent.spec],
  functions: [GreetFunction.spec, OpenUrlFunction.spec],
)
class TableCatalogDefinition {}
''';

/// The two-catalog source: two `@A2uiGenCatalog` definitions whose definition
/// class names snake_case to DIFFERENT file names
/// (`table_catalog_definition.json` / `card_catalog_definition.json`).
///
/// Step 2/3 API: named parameters on build/call, no separate Props carrier classes.
const String kTwoCatalogSource =
    '''
$kExportSdkShells

@A2uiGenComponent('Panel', allowedChildren: [])
class PanelComponent extends \$PanelComponent {
  const PanelComponent();

  static Widget build({
    /// Heading
    required String? title,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('Card', allowedChildren: [])
class CardComponent extends \$CardComponent {
  const CardComponent();

  static Widget build({
    /// Heading
    required String? title,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenCatalog(
  id: 'https://example.com/catalogs/table/v1/catalog.json',
  preamble: 'Emit Panel components.',
  components: [PanelComponent.spec],
)
class TableCatalogDefinition {}

@A2uiGenCatalog(
  id: 'https://example.com/catalogs/card/v1/catalog.json',
  preamble: 'Emit Card components.',
  components: [CardComponent.spec],
)
class CardCatalogDefinition {}
''';

/// The two-file source that DOES produce a real class-name collision: the
/// SAME definition class name `CardCatalogDefinition` declared in two
/// different Dart libraries (legal — each file is its own library), whose
/// snake_case file name is therefore identical (`card_catalog_definition.json`).
///
/// Pass to [writeProjectFixture] as
/// `{'lib/collide_alpha.dart': kCollisionSourceAlpha, 'lib/collide_beta.dart': kCollisionSourceBeta}`.
/// The exporter scans every `.dart` file under the project, so both catalogs
/// are discovered in one analysis. Discovery sorts by source path, so the
/// alpha file (`lib/collide_alpha.dart`) claims the plain
/// `card_catalog_definition.json` and beta is the one disambiguated with a
/// sanitized catalog-id suffix.
///
/// Step 2/3 API: named parameters on build, no separate Props carrier classes.
const String kCollisionSourceAlpha =
    '''
$kExportSdkShells

@A2uiGenComponent('Panel', allowedChildren: [])
class PanelComponent extends \$PanelComponent {
  const PanelComponent();

  static Widget build({
    /// Heading
    required String? title,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenCatalog(
  id: 'https://example.com/catalogs/alpha/v1/catalog.json',
  preamble: 'Emit Panel components.',
  components: [PanelComponent.spec],
)
class CardCatalogDefinition {}
''';

/// The beta half of the [kCollisionSourceAlpha] collision: its own library
/// with its own `CardComponent` declaration (each file is a separate library,
/// so the names do not clash) and a `CardCatalogDefinition` whose name is
/// IDENTICAL to the alpha file's definition class — the collision the exporter
/// must disambiguate (sanitized catalog-id suffix), warn about, and never
/// silently overwrite.
///
/// Step 2/3 API: named parameters on build, no separate Props carrier classes.
const String kCollisionSourceBeta =
    '''
$kExportSdkShells

@A2uiGenComponent('Card', allowedChildren: [])
class CardComponent extends \$CardComponent {
  const CardComponent();

  static Widget build({
    /// Heading
    required String? title,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenCatalog(
  id: 'https://example.com/catalogs/beta/v1/catalog.json',
  preamble: 'Emit Card components.',
  components: [CardComponent.spec],
)
class CardCatalogDefinition {}
''';

/// The catalog definition class named [className] registering Panel + Card +
/// greet + openUrl with the given [id] / [instructions], written with NO
/// metadata getters (the no-metadata baseline).
///
/// NOTE: not used by the current suites (the no-metadata baseline rides
/// [kExportFixtureSource] verbatim). Kept as the shared spelling for a later
/// step that needs several catalogs in one fixture. Pair with the
/// declarations half of [kExportFixtureSource] (everything above its trailing
/// `TableCatalogDefinition`).
String catalogDefinition(
  String className, {
  required String id,
  String instructions = 'Emit Panel and Card components.',
}) {
  return '''
@A2uiGenCatalog(
  id: '$id',
  preamble: '$instructions',
  components: [PanelComponent.spec, CardComponent.spec],
  functions: [GreetFunction.spec, OpenUrlFunction.spec],
)
class $className {}
''';
}

/// The catalog definition class named [className] whose class body carries
/// literal metadata getters — the AST-only fallback the exporter reads when
/// the annotation declares none (no runtime execution: the getters return
/// string literals / the `A2uiProtocolVersion.v1_0` const).
///
/// NOTE: not used by the current suites (the literal-getter fixture spells
/// its definition inline in `catalog_json_export_test.dart`). Kept as the
/// shared spelling for a later step.
String catalogDefinitionWithLiteralGetters(
  String className, {
  required String id,
  required String title,
  required String description,
}) {
  return '''
@A2uiGenCatalog(
  id: '$id',
  preamble: 'Emit Panel and Card components.',
  components: [PanelComponent.spec, CardComponent.spec],
  functions: [GreetFunction.spec, OpenUrlFunction.spec],
)
class $className {
  const $className();

  String get id => '$id';
  String get title => '$title';
  String get description => '$description';
  A2uiProtocolVersion get protocolVersion => A2uiProtocolVersion.v1_0;
}
''';
}

/// The JSON document at [path], decoded.
///
/// Fails the test (naming the path) when the file is absent or not a JSON
/// object.
Map<String, Object?> readExportedJson(String path) {
  final io.File file = io.File(path);
  expect(
    file.existsSync(),
    isTrue,
    reason: 'the exported catalog document must exist at "$path"',
  );
  final Object? decoded = jsonDecode(file.readAsStringSync());
  expect(
    decoded,
    isA<Map<String, Object?>>(),
    reason: 'the exported document at "$path" must be a JSON object',
  );
  return decoded! as Map<String, Object?>;
}
