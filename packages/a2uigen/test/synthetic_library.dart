/// Shared analyzer harness for the `a2uigen` tests that need a
/// *resolved* library: synthetic sources are written to a temp directory and
/// resolved with an [AnalysisContextCollection] over the physical file system
/// (the SDK is read from the real disk); no `BuildStep` is involved.
///
/// ## Deprecated (S0.1)
///
/// This is the legacy hand-written **stand-in** harness. The real-package
/// resolution it duplicates now lives in `support/analyzer_harness.dart`, which
/// resolves test sources against the REAL `a2uigen_annotation`, `a2ui_core` and
/// `a2ui_cli`. Per D26 the hand-written annotation stand-ins declared here are
/// slated for removal (step S4.3); a stand-in stays only where a negative test
/// needs a foreign library. Until then this file remains the fixture surface
/// for the suites that still depend on it:
///
/// * `annotation_checkers_test.dart`
/// * `catalog_instructions_test.dart`
/// * `catalog_metadata_test.dart`
/// * `code_emitter_test.dart`
/// * `const_eval_test.dart`
/// * `enum_round_trip_test.dart`
/// * `function_golden_test.dart`
/// * `props_class_emitter_test.dart`
/// * `props_generator_test.dart`
/// * `props_reader_test.dart`
/// * `schema_emitter_test.dart`
///
/// (`ref_diag_scratch.dart`, the last consumer listed here, was deleted in S0.2.)
///
/// The SDK locator is no longer defined here: [dartSdkPath] delegates to the
/// shared harness so no SDK-resolution logic lives outside `test/support/`.
library;

import 'dart:io' as io;

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/file_system/physical_file_system.dart';
import 'package:test/test.dart';

import 'support/analyzer_harness.dart' as harness;

/// The Dart SDK root the analyzer reads.
///
/// Deprecated: the SDK locator now lives in `support/analyzer_harness.dart`;
/// this delegates to it so no SDK-resolution logic exists outside
/// `test/support/`. Existing callers keep working unchanged.
String dartSdkPath() => harness.dartSdkPath();

/// Resolves [source] as a standalone library and returns its [LibraryElement].
///
/// The source must be self-contained (no imports): the SDK/annotation stand-ins
/// are declared inside it.
Future<LibraryElement> resolveSyntheticLibrary(String source) async {
  final io.Directory temp = io.Directory.systemTemp.createTempSync(
    'a2ui_props_reader_',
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
  final SomeResolvedLibraryResult result = await collection
      .contexts
      .single
      .currentSession
      .getResolvedLibrary(diskPath);
  return (result as ResolvedLibraryResult).element;
}

// -----------------------------------------------------------------------------
// Multi-file synthetic libraries (canonical-URI annotation stand-ins)
// -----------------------------------------------------------------------------

/// The canonical source URI every A2UI annotation class is declared under —
/// the URI the `TypeChecker.fromUrl` constants in
/// `src/annotation_checkers.dart` pin (`<uri>#<ClassName>`). Annotations used
/// via the barrel still normalize to this declaring URI.
const String kA2uiAnnotationCanonicalUri =
    'package:a2uigen_annotation/src/annotations.dart';

/// The URI the `A2uiGenNode` stand-in is registered under. The generator
/// recognizes `A2uiGenNode` by declared name (`a2uiNodeClassName`), so this URI
/// only places the stand-in in a synthetic library.
const String kA2uiGenNodeCanonicalUri =
    'package:a2uigen_annotation/src/a2ui_node.dart';

/// The minimal `A2uiGenNode` stand-in declared under [kA2uiGenNodeCanonicalUri].
/// The checker keys on the declaring URI and class name, not the interface.
const String kCanonicalA2uiGenNodeStandIn = '''
class A2uiGenNode {}
''';

/// The URI a FOREIGN stand-in library is registered under for the negative
/// tests: a same-named annotation declared here must NOT match the canonical
/// URL checkers.
const String kForeignAnnotationUri = 'package:my_app/annotations.dart';

/// One file of a synthetic multi-file library passed to
/// [resolveSyntheticLibraryWith].
///
/// [uri] is the `package:` URI the file is registered under; [source] is the
/// file's contents; when [importsCanonicalAnnotations] is true the harness
/// prepends the `package:a2uigen_annotation` barrel import.
class SyntheticFile {
  const SyntheticFile(
    this.uri,
    this.source, {
    this.importsCanonicalAnnotations = false,
  });

  /// The `package:` URI this file is declared under.
  final String uri;

  /// The file's Dart source.
  final String source;

  /// Whether to prepend the `package:a2uigen_annotation` barrel import.
  final bool importsCanonicalAnnotations;

  /// The file's contents as written to disk (with the optional barrel import
  /// prepended).
  String get effectiveSource => importsCanonicalAnnotations
      ? "import 'package:a2uigen_annotation/a2uigen_annotation.dart';\n$source"
      : source;
}

/// Resolves several synthetic files as ONE analysis session and returns the
/// [LibraryElement] of the file whose [SyntheticFile.uri] is [entryUri].
///
/// The files are laid out on disk as a package tree plus a
/// `.dart_tool/package_config.json`, so `package:` imports between the
/// synthetic files resolve. This is how a test registers stand-in annotation
/// classes under the canonical URI [kA2uiAnnotationCanonicalUri] (so the
/// `TypeChecker.fromUrl` constants match them) or under a foreign URI like
/// [kForeignAnnotationUri] (so they must NOT match).
///
/// When [fullyResolveAllFiles] is true, every synthetic file is additionally
/// pushed through the driver's full `getResolvedLibrary` route (resolution
/// plus constant computation) before the entry library is returned, so every
/// file's annotation ASTs carry resolved references and every annotation
/// constant has been evaluated.
Future<LibraryElement> resolveSyntheticLibraryWith(
  List<SyntheticFile> files, {
  required String entryUri,
  bool fullyResolveAllFiles = false,
}) async {
  final io.Directory temp = io.Directory.systemTemp.createTempSync(
    'a2ui_synthetic_',
  );
  addTearDown(() => temp.deleteSync(recursive: true));

  // Map each package name to the directory holding its `lib/`.
  final Map<String, String> packages = <String, String>{};
  String entryPath = '';
  for (final SyntheticFile file in files) {
    final Uri uri = Uri.parse(file.uri);
    if (uri.scheme != 'package') {
      throw ArgumentError.value(file.uri, 'uri', 'must be a package: URI');
    }
    final String packageName = uri.pathSegments.first;
    final List<String> rest = uri.pathSegments.skip(1).toList();
    final String root = '${temp.path}/pkgs/$packageName';
    final io.File out = io.File('$root/lib/${rest.join('/')}')
      ..createSync(recursive: true)
      ..writeAsStringSync(file.effectiveSource);
    packages[packageName] = root;
    if (file.uri == entryUri) entryPath = out.path;
  }
  if (entryPath.isEmpty) {
    throw ArgumentError.value(
      entryUri,
      'entryUri',
      'no file declares this URI',
    );
  }

  // .dart_tool/package_config.json at the temp root so package: imports
  // between the synthetic files resolve.
  final StringBuffer config = StringBuffer('{"configVersion":2,"packages":[');
  bool first = true;
  packages.forEach((String name, String root) {
    if (!first) config.write(',');
    first = false;
    config.write(
      '{"name":"$name","rootUri":"file://$root","packageUri":"lib/",'
      '"languageVersion":"3.14"}',
    );
  });
  config.write(']}');
  io.Directory('${temp.path}/.dart_tool').createSync(recursive: true);
  io.File('${temp.path}/.dart_tool/package_config.json')
      .writeAsStringSync(config.toString());

  final AnalysisContextCollection collection = AnalysisContextCollection(
    includedPaths: <String>[temp.path],
    resourceProvider: PhysicalResourceProvider.INSTANCE,
    sdkPath: dartSdkPath(),
  );
  if (fullyResolveAllFiles) {
    // Fully analyze every synthetic file before the entry library, so the
    // reader sees resolved annotation references and evaluated constants.
    for (final SyntheticFile file in files) {
      final Uri uri = Uri.parse(file.uri);
      final String root = '${temp.path}/pkgs/${uri.pathSegments.first}';
      final List<String> rest = uri.pathSegments.skip(1).toList();
      final String path = '$root/lib/${rest.join('/')}';
      final SomeResolvedLibraryResult full = await collection
          .contexts
          .single
          .currentSession
          .getResolvedLibrary(path);
      if (full is NotLibraryButPartResult) continue;
      if (full is! ResolvedLibraryResult) {
        throw StateError(
          'full resolution of ${file.uri} produced ${full.runtimeType}',
        );
      }
    }
  }
  final SomeResolvedLibraryResult result = await collection
      .contexts
      .single
      .currentSession
      .getResolvedLibrary(entryPath);
  return (result as ResolvedLibraryResult).element;
}

/// The top-level class [name] declared in [library], failing the test when it
/// is absent.
InterfaceElement classNamed(LibraryElement library, String name) {
  final InterfaceElement? element =
      library.getClass(name) ?? library.getEnum(name) ?? library.getMixin(name);
  expect(
    element,
    isNotNull,
    reason: 'no class "$name" found in the synthetic library',
  );
  return element!;
}

/// The sentinel every fixture throws from its stand-in mixin getters, so a
/// fixture that accidentally *calls* a mixin getter fails loudly.
const String kPrivateConstructorUsedError =
    "const Object _privateConstructorUsedError = Object();\n";

/// A stand-in for the part-file output the emitter generates for the
/// props class [name] with parameters [fields]: the `mixin _$<name>` abstract
/// getters. The synthetic fixtures cannot `part` the emitter's real output;
/// the emitter's own output is pinned in `code_emitter_test.dart`.
///
/// The stand-in deliberately declares **no `toJson`**: the mixin contract is
/// getters + copyWith + equality + toString only.
String kMixinStandIn(String name, List<String> fields) {
  final StringBuffer buffer = StringBuffer('mixin _\$$name {\n');
  for (final String field in fields) {
    final String decl = field.trim().replaceAll(RegExp(r'\s*=\s*.*$'), '');
    final String withoutRequired = decl.startsWith('required ')
        ? decl.substring('required '.length)
        : decl;
    final int space = withoutRequired.lastIndexOf(' ');
    final String type = withoutRequired.substring(0, space);
    final String fieldName = withoutRequired.substring(space + 1);
    buffer.writeln(
      '  $type get $fieldName => throw _privateConstructorUsedError;',
    );
  }
  buffer.writeln('}');
  return buffer.toString();
}

/// The SDK shells the generated `$`-bases extend, declared in the synthetic
/// library so a fixture's `class TableComponent extends $TableComponent`
/// resolves. The real bases are emitted by `code_emitter.dart` and are not
/// available to a synthetic library.
///
/// Empty shells: the reader matches names, not members.
const String a2uiBaseStandIns = '''
class ComponentApi {
  const ComponentApi();
}

class ComponentImplementation extends ComponentApi {
  const ComponentImplementation();
}

class FunctionApi {
  const FunctionApi();
}

class FunctionImplementation extends FunctionApi {
  const FunctionImplementation();
}
''';

/// The top-level function [name] declared in [library], failing the test when
/// it is absent.
TopLevelFunctionElement functionNamed(LibraryElement library, String name) {
  final TopLevelFunctionElement? element = library.getTopLevelFunction(name);
  expect(
    element,
    isNotNull,
    reason: 'no function "$name" found in the synthetic library',
  );
  return element!;
}

// -----------------------------------------------------------------------------
// Shared `@A2uiGenFunction` stand-ins (generator wiring)
// -----------------------------------------------------------------------------

/// The "static const spec field" marker shapes: the catalog entries are
/// `static const` spec fields, not instances. `Schema.fromMap` is non-const,
/// so no impl instance can sit in a `const @A2uiGenCatalog(...)` annotation; the
/// markers are const data carriers holding the raw schema map plus the
/// contract name and metadata. The catalog lists `TableComponent.spec` /
/// `AlertFunction.spec` — const, properly typed, no instance.
///
/// The reader recovers the implementation class from each entry by reading the
/// catalog list via AST as a property access `<Class>.spec` and taking the
/// target of the `.spec` selector.
const String a2uiSchemaMarkerStandIns = '''
class ComponentSpec {
  const ComponentSpec(
    this.name,
    this.schemaMap, {
    this.allowedParents,
    this.allowedChildren,
  });

  /// The agent-facing contract name (the `@A2uiGenComponent('Table')` value).
  final String name;

  /// The raw schema map — a const `Map<String, Object?>`, because
  /// `Schema.fromMap` is non-const and cannot sit in a const annotation.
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

  /// The agent-facing contract name (the `@A2uiGenFunction('alert')` value).
  final String name;

  /// The raw args schema map (const for the same reason as
  /// [ComponentSpec.schemaMap]).
  final Map<String, Object?> argumentSchemaMap;

  final A2uiReturnType? returnType;
  final String? description;
  final AllowedCallers? allowedCallers;
  final bool? requiresUserActivation;
}

class A2uiGenCatalog {
  final String id;
  // Section 1: the catalog no longer OWNS a prompt. `instructions` stays as the
  // OPTIONAL legacy spelling of the human preamble (an un-migrated catalog keeps
  // compiling, and the build can name it in the two-sources conflict), and
  // `preamble` is the new name. What the agent is told is the text the generator
  // ASSEMBLES from the registered contracts — pinned by
  // catalog_instructions_test.dart.
  final String? instructions;
  final String? preamble;
  final List<ComponentSpec> components;
  final List<FunctionSpec> functions;
  // Step 2 (mirrors the published package:a2uigen_annotation A2uiGenCatalog): the
  // optional catalog-document metadata. String semver for protocolVersion
  // (const-friendly); the exporter maps it to A2uiProtocolVersion. Defaults
  // null => the key is absent from the export.
  final String? title;
  final String? description;
  final String? protocolVersion;
  const A2uiGenCatalog({
    required this.id,
    required this.components,
    this.preamble,
    this.instructions,
    this.functions = const [],
    this.title,
    this.description,
    this.protocolVersion,
  });
}
''';

/// The annotation stand-ins the `@A2uiGenFunction` route needs, declared in the
/// synthetic library the way `lib/src/annotations.dart` ships them (the
/// reader/generator match them by *declared class name*):
/// `A2uiGenFunction`, the `ComponentSpec`/`FunctionSpec` const data carriers
/// (spelled once in [a2uiSchemaMarkerStandIns] and spliced in here), the
/// `A2uiReturnType` and `AllowedCallers` enums, and `A2uiGenCatalog`.
///
/// Append this to a synthetic source alongside [a2uiFunctionSdkStandIns] and
/// the test's own `A2uiGenProps`/`A2uiGenProp`/... set.
const String a2uiFunctionAnnotationStandIns =
    '''
$a2uiSchemaMarkerStandIns

/// The `@A2uiGenFunction` annotation, declared in the synthetic library the way
/// `lib/src/annotations.dart` ships it (the reader/generator match it by class
/// name, exactly as they match `A2uiGenComponent`).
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

/// The SDK stand-ins the `@A2uiGenFunction` route's generated part references by
/// *declared name* (structural recognition, like `A2uiGenNodeRef`), plus the
/// builder-side shells a mixed component + function library needs:
/// `DataContext`, `ValidationResult`, `FunctionApi`/`FunctionImplementation`,
/// and the component-side shells.
const String a2uiFunctionSdkStandIns = '''
class BuildContext {}

class Widget {}

class ChildWidgetBuilder {}

/// The plain-named child ref the reader recognizes by name.
class A2uiGenNodeRef {}

/// The plain-named action ref the reader recognizes by name.
class A2uiGenActionRef {}

/// The plain-named context type the `@A2uiGenFunction` class's `call` method's
/// second positional parameter must be — recognized by *declared name*
/// (structural, like `A2uiGenNodeRef`).
class DataContext {}

/// The `a2ui_core` validator result (`catalog.dart`) — the reader's
/// return-type check recognizes it by *declared name* (structural, like
/// `DataContext`), so a `call` declaring `returnType:
/// A2uiReturnType.validationResult` must return a type named
/// `ValidationResult`.
class ValidationResult {
  final bool valid;
  const ValidationResult(this.valid);
}

/// The `a2ui_core` function contract (`catalog.dart:146`) the generated
/// `<camel>FunctionApi` literal references bare. Empty shell: the generator
/// matches names, not members.
class FunctionApi {
  const FunctionApi();
}

/// The `a2ui_core` implementation contract (`catalog.dart:206`) the generated
/// `<Pascal>Function` subclass extends. Empty shell: the generator matches
/// names, not members.
class FunctionImplementation extends FunctionApi {
  const FunctionImplementation();
}
''';

// -----------------------------------------------------------------------------
// Shared stand-ins (codegen asserts, `validate:` opt-out)
// -----------------------------------------------------------------------------

/// The `A2uiGenComponent` stand-in: the published parameter set plus
/// `validate` (`bool?`, default `null` → enabled), read off the annotation and
/// never emitted into the schema.
const String a2uiComponentValidateStandIn = '''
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
''';

/// The `A2uiGenProp` stand-in: the published parameter set plus
/// `validate` (`bool?`, default `null` → inherit the component). The
/// field-level override beside the component-level flag.
const String a2uiPropValidateStandIn = '''
class A2uiGenProp {
  final String? description;
  final Object? defaultValue;
  final bool? required;
  final num? minimum;
  final int? minItems;
  final String? format;
  final List<Object?>? oneOf;
  final List<Object?>? anyOf;
  final String? type;
  final bool? validate;
  final bool bindable;
  const A2uiGenProp({
    this.description,
    this.defaultValue,
    this.required,
    this.minimum,
    this.minItems,
    this.format,
    this.oneOf,
    this.anyOf,
    this.type,
    this.validate,
    this.bindable = false,
  });
}
''';

/// The `CallContract` stand-in, declared in the canonical annotation library the
/// way `lib/src/annotations.dart` ships it (Step 1 of the `@call` whitelist
/// contract): the **closed const set** carrying one prop's value-form axis —
/// literal / `@path` binding / `@call` — plus whether a call shape stays closed.
///
/// Splice into a canonical-URI stand-in file beside an `A2uiGenProp` that carries
/// the `calls:` / `contract:` keys, and export it from that file's barrel so a
/// fixture host can spell `contract: CallContract.callOnly`.
const String a2uiCallContractStandIn = '''
abstract final class CallContract {
  const CallContract({
    required this.allowLiteral,
    required this.allowBinding,
    required this.allowCall,
    this.additionalProperties = true,
  });

  final bool allowLiteral;
  final bool allowBinding;
  final bool allowCall;
  final bool additionalProperties;

  static const CallContract callOnly = CallContract(
    allowLiteral: false,
    allowBinding: false,
    allowCall: true,
    additionalProperties: false,
  );
  static const CallContract literalOrCall = CallContract(
    allowLiteral: true,
    allowBinding: false,
    allowCall: true,
  );
  static const CallContract dynamicValue = CallContract(
    allowLiteral: true,
    allowBinding: true,
    allowCall: true,
  );
  static const CallContract literalOnly = CallContract(
    allowLiteral: true,
    allowBinding: false,
    allowCall: false,
  );
}
''';

/// The `ActionContract` stand-in, declared in the canonical annotation library
/// the way `lib/src/annotations.dart` ships it (Step 2 of the `@call` whitelist
/// contract): the **closed const set** for the separate **action axis** — which
/// branches an `@A2uiGenAction` prop's Action schema may carry.
///
/// It is deliberately NOT folded into [a2uiCallContractStandIn]: `CallContract`
/// is a prop's value-form axis (literal / `@path` binding / `@call`), this is the
/// action's payload-branch axis (event / functionCall). The two stay orthogonal,
/// as does `@A2uiGenWritable`.
///
/// Splice into every canonical-URI stand-in file that carries
/// [a2uiGenActionContractStandIn] (the widened `A2uiGenAction` below refers to it)
/// and export it from that file's barrel.
const String a2uiActionContractStandIn = '''
abstract final class ActionContract {
  const ActionContract({
    required this.allowEvent,
    required this.allowFunctionCall,
  });

  final bool allowEvent;
  final bool allowFunctionCall;

  /// The current behaviour: the published Action union, both branches.
  static const ActionContract any = ActionContract(
    allowEvent: true,
    allowFunctionCall: true,
  );

  /// An action that fires an event and cannot carry a function call.
  static const ActionContract eventOnly = ActionContract(
    allowEvent: true,
    allowFunctionCall: false,
  );
}
''';

/// The `A2uiGenAction` marker stand-in **widened** to carry the action-contract
/// axis (Step 2): `@A2uiGenAction(contract: ActionContract.eventOnly)`.
///
/// `contract` defaults to null — "no explicit contract", which keeps the
/// published two-branch Action union. The widening is purely additive, so every
/// existing bare `@A2uiGenAction()` spelling is unaffected.
///
/// Placing `contract` on the action marker (rather than on `A2uiGenProp`) makes
/// the "eventOnly on a non-action prop" misuse **structurally impossible**: there
/// is nowhere to spell it.
const String a2uiGenActionContractStandIn = '''
class A2uiGenAction {
  final ActionContract? contract;
  const A2uiGenAction({this.contract});
}
''';

// -----------------------------------------------------------------------------
// Canonical-URI annotation stand-ins
// -----------------------------------------------------------------------------

/// The twelve annotation/marker classes the generator's URL checkers recognize,
/// declared under the canonical URI [kA2uiAnnotationCanonicalUri] so a
/// `TypeChecker.fromUrl('package:a2uigen_annotation/src/annotations.dart#X')`
/// matches them.
///
/// Use with [resolveSyntheticLibraryWith] as
/// `SyntheticFile(kA2uiAnnotationCanonicalUri, kCanonicalAnnotationStandIns)`.
const String kCanonicalAnnotationStandIns =
    '''
$a2uiActionContractStandIn
class A2uiGenProps {
  const A2uiGenProps();
}

class A2uiGenProp {
  final String? description;
  final Object? defaultValue;
  final bool? required;
  final num? minimum;
  final int? minItems;
  final String? format;
  final List<Object?>? oneOf;
  final List<Object?>? anyOf;
  final String? type;
  final bool? validate;
  final bool bindable;
  const A2uiGenProp({
    this.description,
    this.defaultValue,
    this.required,
    this.minimum,
    this.minItems,
    this.format,
    this.oneOf,
    this.anyOf,
    this.type,
    this.validate,
    this.bindable = false,
  });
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
  // Section 1: the catalog no longer OWNS a prompt. `instructions` stays as the
  // OPTIONAL legacy spelling of the human preamble (an un-migrated catalog keeps
  // compiling, and the build can name it in the two-sources conflict), and
  // `preamble` is the new name. What the agent is told is the text the generator
  // ASSEMBLES from the registered contracts — pinned by
  // catalog_instructions_test.dart.
  final String? instructions;
  final String? preamble;
  final List<ComponentSpec> components;
  final List<FunctionSpec> functions;
  // Step 2 (mirrors the published package:a2uigen_annotation A2uiGenCatalog): the
  // optional catalog-document metadata. String semver for protocolVersion
  // (const-friendly); the exporter maps it to A2uiProtocolVersion. Defaults
  // null => the key is absent from the export.
  final String? title;
  final String? description;
  final String? protocolVersion;
  const A2uiGenCatalog({
    required this.id,
    required this.components,
    this.preamble,
    this.instructions,
    this.functions = const [],
    this.title,
    this.description,
    this.protocolVersion,
  });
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

$a2uiGenActionContractStandIn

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

enum AllowedCallers {
  rendererOnly,
  agentOnly,
  rendererOrAgent,
}
''';

/// The [kCanonicalAnnotationStandIns] field sets with two shapes widened for
/// the `const_eval_test.dart` fixtures:
///
/// * `A2uiGenComponent.allowedChildren` widened to `List<Object?>?` — with the
///   published element type, the `MixedList` fixture's mixed literal makes the
///   whole `@A2uiGenComponent` constant invalid before `_stringList` sees it.
/// * `A2uiGenProp.type` widened to `String?` — the fixtures spell `type: 'string'`.
///
/// Use with [resolveConstEvalHostWithCanonicalAnnotations].
const String kCanonicalAnnotationStandInsConstEvalWidened =
    '''
$a2uiActionContractStandIn
class A2uiGenProps {
  const A2uiGenProps();
}

class A2uiGenProp {
  final String? description;
  final Object? defaultValue;
  final bool? required;
  final num? minimum;
  final int? minItems;
  final String? format;
  final List<Object?>? oneOf;
  final List<Object?>? anyOf;
  final String? type;
  final bool? validate;
  final bool bindable;
  const A2uiGenProp({
    this.description,
    this.defaultValue,
    this.required,
    this.minimum,
    this.minItems,
    this.format,
    this.oneOf,
    this.anyOf,
    this.type,
    this.validate,
    this.bindable = false,
  });
}

class A2uiGenComponent {
  final String name;
  final String? description;
  final List<String>? allowedParents;
  // Widened from the published `List<String>?` for the MixedList fixture
  // (see the constant's doc comment).
  final List<Object?>? allowedChildren;
  const A2uiGenComponent(
    this.name, {
    this.description,
    this.allowedParents,
    this.allowedChildren,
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
  // Section 1: the catalog no longer OWNS a prompt. `instructions` stays as the
  // OPTIONAL legacy spelling of the human preamble (an un-migrated catalog keeps
  // compiling, and the build can name it in the two-sources conflict), and
  // `preamble` is the new name. What the agent is told is the text the generator
  // ASSEMBLES from the registered contracts — pinned by
  // catalog_instructions_test.dart.
  final String? instructions;
  final String? preamble;
  final List<ComponentSpec> components;
  final List<FunctionSpec> functions;
  // Step 2 (mirrors the published package:a2uigen_annotation A2uiGenCatalog): the
  // optional catalog-document metadata. String semver for protocolVersion
  // (const-friendly); the exporter maps it to A2uiProtocolVersion. Defaults
  // null => the key is absent from the export.
  final String? title;
  final String? description;
  final String? protocolVersion;
  const A2uiGenCatalog({
    required this.id,
    required this.components,
    this.preamble,
    this.instructions,
    this.functions = const [],
    this.title,
    this.description,
    this.protocolVersion,
  });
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

$a2uiGenActionContractStandIn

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

enum AllowedCallers {
  rendererOnly,
  agentOnly,
  rendererOrAgent,
}
''';

/// The [kCanonicalAnnotationStandInsConstEvalWidened] stand-ins with
/// `A2uiGenProp`'s constructor made **non-`const`** — the AST-route fixture for
/// `const_eval_test.dart`: the prop arguments are only reachable through the
/// declaration-AST fold.
///
/// `A2uiGenComponent` and `A2uiGenFunction` stay const-constructible: their constant
/// route has no AST fallback for a null constant.
const String kCanonicalAnnotationStandInsConstEvalAstRoute =
    '''
$a2uiActionContractStandIn
class A2uiGenProps {
  const A2uiGenProps();
}

class A2uiGenProp {
  final String? description;
  final Object? defaultValue;
  final bool? required;
  final num? minimum;
  final int? minItems;
  final String? format;
  final List<Object?>? oneOf;
  final List<Object?>? anyOf;
  final String? type;
  final bool? validate;
  final bool bindable;
  // NOT const: an `@A2uiGenProp(...)` application cannot fold, so
  // computeConstantValue() yields null while the element resolves and the URL
  // checker still matches — the only legitimate AST-fold trigger.
  A2uiGenProp({
    this.description,
    this.defaultValue,
    this.required,
    this.minimum,
    this.minItems,
    this.format,
    this.oneOf,
    this.anyOf,
    this.type,
    this.validate,
    this.bindable = false,
  });
}

class A2uiGenComponent {
  final String name;
  final String? description;
  final List<String>? allowedParents;
  // Widened (see kCanonicalAnnotationStandInsConstEvalWidened).
  final List<Object?>? allowedChildren;
  // const-constructible: readComponentAnnotation has no AST fallback.
  const A2uiGenComponent(
    this.name, {
    this.description,
    this.allowedParents,
    this.allowedChildren,
  });
}

class A2uiGenFunction {
  final String name;
  final A2uiReturnType? returnType;
  final String? description;
  final AllowedCallers? allowedCallers;
  final bool? requiresUserActivation;
  // const-constructible: readFunctionAnnotation has no AST fallback.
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
  // Section 1: the catalog no longer OWNS a prompt. `instructions` stays as the
  // OPTIONAL legacy spelling of the human preamble (an un-migrated catalog keeps
  // compiling, and the build can name it in the two-sources conflict), and
  // `preamble` is the new name. What the agent is told is the text the generator
  // ASSEMBLES from the registered contracts — pinned by
  // catalog_instructions_test.dart.
  final String? instructions;
  final String? preamble;
  final List<ComponentSpec> components;
  final List<FunctionSpec> functions;
  // Step 2 (mirrors the published package:a2uigen_annotation A2uiGenCatalog): the
  // optional catalog-document metadata. String semver for protocolVersion
  // (const-friendly); the exporter maps it to A2uiProtocolVersion. Defaults
  // null => the key is absent from the export.
  final String? title;
  final String? description;
  final String? protocolVersion;
  const A2uiGenCatalog({
    required this.id,
    required this.components,
    this.preamble,
    this.instructions,
    this.functions = const [],
    this.title,
    this.description,
    this.protocolVersion,
  });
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

$a2uiGenActionContractStandIn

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

enum AllowedCallers {
  rendererOnly,
  agentOnly,
  rendererOrAgent,
}
''';

/// The [resolveHostWithCanonicalAnnotations] variant the
/// `const_eval_test.dart` fixtures ride: the canonical file carries the
/// widened (or AST-route) stand-ins instead of the published shapes.
///
/// The `@A2uiGenFunction` stand-in the function fixtures write, declared in the
/// canonical annotation file so the canonical-URI checkers match it.
const String kA2uiGenFunctionCanonicalStandIn = '''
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

enum AllowedCallers {
  rendererOnly,
  agentOnly,
  rendererOrAgent,
}
''';

/// Resolves a function-emitter host library that rides the canonical
/// annotation route: the canonical file carries the function/return-type/enum
/// stand-ins and the trusted core file carries the `Object` carrier the
/// `object` return-type family needs.
Future<LibraryElement> resolveFunctionHostWithCanonicalAnnotations(
  String hostSource, {
  required String hostUri,
}) {
  return resolveSyntheticLibraryWith(
    <SyntheticFile>[
      SyntheticFile(
        kA2uiAnnotationCanonicalUri,
        kCanonicalAnnotationStandIns + kA2uiGenFunctionCanonicalStandIn,
      ),
      const SyntheticFile(
        kA2uiGenNodeCanonicalUri,
        kCanonicalA2uiGenNodeStandIn,
      ),
      const SyntheticFile(kA2uiCoreUri, kA2uiCoreObjectCarrierStandIn),
      SyntheticFile(hostUri, hostSource),
    ],
    entryUri: hostUri,
    fullyResolveAllFiles: true,
  );
}

Future<LibraryElement> resolveConstEvalHostWithCanonicalAnnotations(
  String hostSource, {
  required String hostUri,
  bool astRoute = false,
}) {
  return resolveSyntheticLibraryWith(
    <SyntheticFile>[
      SyntheticFile(
        kA2uiAnnotationCanonicalUri,
        astRoute
            ? kCanonicalAnnotationStandInsConstEvalAstRoute
            : kCanonicalAnnotationStandInsConstEvalWidened,
      ),
      const SyntheticFile(
        kA2uiGenNodeCanonicalUri,
        kCanonicalA2uiGenNodeStandIn,
      ),
      const SyntheticFile(
        'package:a2uigen_annotation/a2uigen_annotation.dart',
        kCanonicalAnnotationBarrel,
      ),
      // The trusted core file: the `Object` carrier the `Object?`/`Object`
      // untyped-carrier classification needs on a `package:` host
      // (prop_classifier's `_libraryIsTrusted` only trusts this URI), plus
      // the plain-named ref shells the SDK stand-ins used to declare.
      const SyntheticFile(
        kA2uiCoreUri,
        '$kA2uiCoreRefStandIns\n$kA2uiCoreObjectCarrierStandIn',
      ),
      SyntheticFile(
        hostUri,
        '$kA2uiCoreImport\n$hostSource',
        importsCanonicalAnnotations: true,
      ),
    ],
    entryUri: hostUri,
    fullyResolveAllFiles: true,
  );
}

// -----------------------------------------------------------------------------
// Host + canonical-standins layout (the common legacy-fixture route)
// -----------------------------------------------------------------------------

/// The canonical-URI annotation package: the [kCanonicalAnnotationStandIns]
/// file registered under [kA2uiAnnotationCanonicalUri] plus the
/// [kCanonicalAnnotationBarrel] re-export.
///
/// [hostSource] is the fixture's own source with its annotation declarations
/// removed; [extraFiles] lets a fixture add further synthetic files (the host
/// is appended after them). Every file rides the full `getResolvedLibrary`
/// route (see [resolveSyntheticLibraryWith]'s [fullyResolveAllFiles] doc).
Future<LibraryElement> resolveHostWithCanonicalAnnotations(
  String hostSource, {
  required String hostUri,
  List<SyntheticFile> extraFiles = const <SyntheticFile>[],
}) {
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
      ...extraFiles,
      SyntheticFile(hostUri, hostSource, importsCanonicalAnnotations: true),
    ],
    entryUri: hostUri,
    fullyResolveAllFiles: true,
  );
}

/// The barrel import [resolveHostWithCanonicalAnnotations] prepends to the
/// host source — exported here so a fixture that builds its host source with
/// its own import lines can spell the canonical import identically.
const String kCanonicalAnnotationBarrelImport =
    "import 'package:a2uigen_annotation/a2uigen_annotation.dart';";

/// The `package:a2ui_core` library the classifier trusts for the name-recognized
/// SDK ref types (`prop_classifier.dart`'s `_sdkUri` / `_libraryIsTrusted`):
/// a ref type that RESOLVES must be declared under exactly this URI.
const String kA2uiCoreUri = 'package:a2ui_core/a2ui_core.dart';

/// The SDK ref shells registered under [kA2uiCoreUri].
const String kA2uiCoreRefStandIns = '''
/// The plain-named child ref the classifier recognizes by name.
class A2uiGenNodeRef {}

/// The plain-named action ref the classifier recognizes by name.
class A2uiGenActionRef {}
''';

/// The `a2ui_core` untyped carrier the classifier recognizes by
/// *declared name* (`prop_classifier.dart`'s `_isNamedRef(type, {'Object'})`:
/// nullable `Object?` → `PropFieldKind.any`, non-nullable `Object` →
/// `dynamicValue`). It must be declared under [kA2uiCoreUri]; the SDK's own
/// `Object` is `dart:core`'s and the classifier does not trust that URI.
///
/// The fixture's host brings it in with a hidden `Object` import so its own
/// `Object` spelling keeps resolving to `dart:core`'s.
const String kA2uiCoreObjectCarrierStandIn = '''
/// The `a2ui_core` untyped carrier (the SDK's own `Object`, not
/// `dart:core`'s): nullable → the bare `any` shape, non-nullable → the
/// `DynamicValue` union.
class Object {
  const Object();
}
''';

/// The [kA2uiCoreObjectCarrierStandIn] variant for a host that must keep
/// `dart:core`'s `Object` as the *return* type of its `call` methods: the
/// carrier is named `A2uiObject` and the host reaches it under the name
/// `Object` through a typedef (the classifier's typedef route recovers the
/// declared name).
const String kA2uiCoreObjectCarrierAliasedStandIn = '''
/// The `a2ui_core` untyped carrier: nullable → the bare `any` shape,
/// non-nullable → the `DynamicValue` union. The fixture's host spells it
/// `Object` through a typedef.
class A2uiObject implements Object {
  const A2uiObject();
}
''';

/// The import line a host adds to name the shells registered under
/// [kA2uiCoreUri] bare.
const String kA2uiCoreImport = "import 'package:a2ui_core/a2ui_core.dart';";

/// The barrel's own re-export line for the `src/` file a fixture registers
/// under [kA2uiCoreSrcUri] — the route the real SDK takes for the ref shells it
/// declares in `package:a2ui_core/src/core/metadata.dart`.
const String kA2uiCoreMetadataExport = "export 'src/core/metadata.dart';";

/// The `package:a2ui_core` **`src/`** URI the real SDK declares its ref shells
/// under (`package:a2ui_core/src/core/metadata.dart`) and re-exports through
/// the [kA2uiCoreUri] barrel. `prop_classifier.dart`'s `_libraryIsTrusted`
/// trusts any library under the `package:a2ui_core/` prefix; a fixture that
/// registers the shells here is the honest layout the app rides.
const String kA2uiCoreSrcUri = 'package:a2ui_core/src/core/metadata.dart';

/// The SDK ref shells in their honest `src/` declaration: the marker refs
/// ([kA2uiCoreRefStandIns]), the `NodeAction` typedef, and the generic
/// `ComponentNode` child-ref class. Registered under [kA2uiCoreSrcUri] and
/// re-exported through the barrel by [kA2uiCoreMetadataExport].
const String kA2uiCoreMetadataSrcStandIns =
    '''
$kA2uiCoreRefStandIns

/// The SDK's action closure, spelled as a typedef (the honest type an action
/// field carries).
typedef NodeAction = void Function([Object? options]);

/// The SDK's child ref, generic over the implementation type the node carries
/// (the honest type `ComponentProps.child(k)`/`children(k)` return, and what an
/// app's `@A2uiGenChildList()` field spells). Empty shell: the classifier matches
/// the declared *name*, not members.
class ComponentNode<T> {
  const ComponentNode();
}
''';

/// The [resolveHostWithCanonicalAnnotations]-shaped layout with the SDK ref
/// shells declared in the SDK's own `src/` library ([kA2uiCoreSrcUri] /
/// [kA2uiCoreMetadataSrcStandIns]) and re-exported through the [kA2uiCoreUri]
/// barrel — the layout the real `package:a2ui_core` ships.
///
/// The refs must not also be declared under the barrel URI, or the test would
/// pin the barrel shortcut rather than the `src/` declaration route.
Future<LibraryElement> resolvePropsHostWithCoreMetadataSrc(
  String hostSource, {
  required String hostUri,
  List<SyntheticFile> extraFiles = const <SyntheticFile>[],
}) {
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
      const SyntheticFile(kA2uiCoreSrcUri, kA2uiCoreMetadataSrcStandIns),
      const SyntheticFile(
        kA2uiCoreUri,
        '$kA2uiCoreMetadataExport\n$a2uiBaseStandIns',
      ),
      ...extraFiles,
      SyntheticFile(hostUri, hostSource, importsCanonicalAnnotations: true),
    ],
    entryUri: hostUri,
    fullyResolveAllFiles: true,
  );
}

/// The import for a host that declares its OWN `A2uiGenNodeRef` / `A2uiGenActionRef`
/// shells (the classifier's name-only stand-in-library route) while still
/// importing the trusted `package:a2ui_core` library for other shells: the
/// host's declarations are hidden from the import so they do not collide.
const String kA2uiCoreImportHideRefs =
    "import 'package:a2ui_core/a2ui_core.dart' hide A2uiGenNodeRef, A2uiGenActionRef;";

/// The import for a host that declares its OWN `A2uiGenNodeRef` / `A2uiGenActionRef`
/// shells and wants the trusted `package:a2ui_core` file present without the
/// imported names colliding with the host's declarations: a prefix makes the
/// import inert for bare-name lookup.
const String kA2uiCoreImportPrefixed =
    "import 'package:a2ui_core/a2ui_core.dart' as _a2ui_core;";

/// The [resolveHostWithCanonicalAnnotations] variant for a fixture whose props
/// classes carry child / child-list / action fields: the ref shells come from
/// [kA2uiCoreRefStandIns] under [kA2uiCoreUri], and [hostSource] imports that
/// URI itself.
Future<LibraryElement> resolveHostWithCanonicalAnnotationsAndCoreRefs(
  String hostSource, {
  required String hostUri,
  List<SyntheticFile> extraFiles = const <SyntheticFile>[],
}) {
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
      const SyntheticFile(kA2uiCoreUri, kA2uiCoreRefStandIns),
      ...extraFiles,
      SyntheticFile(hostUri, hostSource, importsCanonicalAnnotations: true),
    ],
    entryUri: hostUri,
    fullyResolveAllFiles: true,
  );
}

/// The [resolveHostWithCanonicalAnnotationsWithoutCoreEnums] variant that also
/// registers [kA2uiCoreRefStandIns] under [kA2uiCoreUri] — the layout the
/// `schema_emitter_test.dart` fixtures ride.
Future<LibraryElement>
resolveHostWithCanonicalAnnotationsWithoutCoreEnumsAndCoreRefs(
  String hostSource, {
  required String hostUri,
  List<SyntheticFile> extraFiles = const <SyntheticFile>[],
}) {
  return resolveSyntheticLibraryWith(
    <SyntheticFile>[
      const SyntheticFile(
        kA2uiAnnotationCanonicalUri,
        kCanonicalAnnotationStandInsWithoutCoreEnums,
      ),
      const SyntheticFile(
        kA2uiGenNodeCanonicalUri,
        kCanonicalA2uiGenNodeStandIn,
      ),
      const SyntheticFile(
        'package:a2uigen_annotation/a2uigen_annotation.dart',
        kCanonicalAnnotationBarrelWithoutCoreEnums,
      ),
      const SyntheticFile(kA2uiCoreUri, kA2uiCoreRefStandIns),
      ...extraFiles,
      SyntheticFile(hostUri, hostSource, importsCanonicalAnnotations: true),
    ],
    entryUri: hostUri,
    fullyResolveAllFiles: true,
  );
}

/// The [resolveHostWithCanonicalAnnotationsWithoutCoreEnums] variant for a
/// fixture whose host declares its OWN `A2uiGenNodeRef` / `A2uiGenActionRef` shells
/// beside the trusted core file: the host hides the imported ref names
/// ([kA2uiCoreImportHideRefs]) so they do not collide.
Future<LibraryElement>
resolveHostWithCanonicalAnnotationsWithoutCoreEnumsAndCoreRefsHidden(
  String hostSource, {
  required String hostUri,
  List<SyntheticFile> extraFiles = const <SyntheticFile>[],
}) {
  return resolveSyntheticLibraryWith(
    <SyntheticFile>[
      const SyntheticFile(
        kA2uiAnnotationCanonicalUri,
        kCanonicalAnnotationStandInsWithoutCoreEnums,
      ),
      const SyntheticFile(
        kA2uiGenNodeCanonicalUri,
        kCanonicalA2uiGenNodeStandIn,
      ),
      const SyntheticFile(
        'package:a2uigen_annotation/a2uigen_annotation.dart',
        kCanonicalAnnotationBarrelWithoutCoreEnums,
      ),
      const SyntheticFile(kA2uiCoreUri, kA2uiCoreRefStandIns),
      ...extraFiles,
      SyntheticFile(
        hostUri,
        '$kA2uiCoreImportHideRefs\n$hostSource',
        importsCanonicalAnnotations: true,
      ),
    ],
    entryUri: hostUri,
    fullyResolveAllFiles: true,
  );
}

/// The [resolveHostWithCanonicalAnnotationsWithoutCoreEnums] variant that also
/// registers [kA2uiCoreRefStandIns] and [kA2uiCoreObjectCarrierStandIn] under
/// [kA2uiCoreUri] — the layout the `function_golden_test.dart` fixtures ride.
Future<LibraryElement>
resolveHostWithCanonicalAnnotationsWithoutCoreEnumsAndCoreRefsAndObjectCarrier(
  String hostSource, {
  required String hostUri,
  List<SyntheticFile> extraFiles = const <SyntheticFile>[],
}) {
  return resolveSyntheticLibraryWith(
    <SyntheticFile>[
      const SyntheticFile(
        kA2uiAnnotationCanonicalUri,
        kCanonicalAnnotationStandInsWithoutCoreEnums,
      ),
      const SyntheticFile(
        kA2uiGenNodeCanonicalUri,
        kCanonicalA2uiGenNodeStandIn,
      ),
      const SyntheticFile(
        'package:a2uigen_annotation/a2uigen_annotation.dart',
        kCanonicalAnnotationBarrelWithoutCoreEnums,
      ),
      const SyntheticFile(
        kA2uiCoreUri,
        '$kA2uiCoreRefStandIns\n$kA2uiCoreObjectCarrierStandIn',
      ),
      ...extraFiles,
      SyntheticFile(hostUri, hostSource, importsCanonicalAnnotations: true),
    ],
    entryUri: hostUri,
    fullyResolveAllFiles: true,
  );
}

/// The canonical-URI file for a fixture whose host library declares the
/// `A2uiReturnType` / `AllowedCallers` enums **itself**: the canonical file
/// omits those two enums, so the host's declarations are the only ones in
/// scope. Every other marker keeps the published shape.
const String kCanonicalAnnotationStandInsWithoutCoreEnums =
    '''
$a2uiActionContractStandIn
$a2uiCallContractStandIn
class A2uiGenProps {
  const A2uiGenProps();
}

class A2uiGenProp {
  final String? description;
  final Object? defaultValue;
  final bool? required;
  final num? minimum;
  final int? minItems;
  final String? format;
  final List<Object?>? oneOf;
  final List<Object?>? anyOf;
  final String? type;
  final bool? validate;
  final bool bindable;
  // Step 1 (mirrors the published package:a2uigen_annotation A2uiGenProp): the
  // `@call` whitelist (`calls:`) plus the value-form axis (`contract:`). Both
  // null (the default) keep the kind's own shape.
  final List<FunctionSpec>? calls;
  final CallContract? contract;
  const A2uiGenProp({
    this.description,
    this.defaultValue,
    this.required,
    this.minimum,
    this.minItems,
    this.format,
    this.oneOf,
    this.anyOf,
    this.type,
    this.validate,
    this.bindable = false,
    this.calls,
    this.contract,
  });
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
  // Section 1: the catalog no longer OWNS a prompt. `instructions` stays as the
  // OPTIONAL legacy spelling of the human preamble (an un-migrated catalog keeps
  // compiling, and the build can name it in the two-sources conflict), and
  // `preamble` is the new name. What the agent is told is the text the generator
  // ASSEMBLES from the registered contracts — pinned by
  // catalog_instructions_test.dart.
  final String? instructions;
  final String? preamble;
  final List<ComponentSpec> components;
  final List<FunctionSpec> functions;
  // Step 2 (mirrors the published package:a2uigen_annotation A2uiGenCatalog): the
  // optional catalog-document metadata. String semver for protocolVersion
  // (const-friendly); the exporter maps it to A2uiProtocolVersion. Defaults
  // null => the key is absent from the export.
  final String? title;
  final String? description;
  final String? protocolVersion;
  const A2uiGenCatalog({
    required this.id,
    required this.components,
    this.preamble,
    this.instructions,
    this.functions = const [],
    this.title,
    this.description,
    this.protocolVersion,
  });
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

$a2uiGenActionContractStandIn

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

/// The barrel for [kCanonicalAnnotationStandInsWithoutCoreEnums] — the same
/// re-export list minus the two `a2ui_core` enums the host declares.
const String kCanonicalAnnotationBarrelWithoutCoreEnums = '''
export 'src/a2ui_node.dart' show A2uiGenNode;
export 'src/annotations.dart'
    show
        ActionContract,
        A2uiGenAction,
        A2uiGenCatalog,
        A2uiGenChild,
        A2uiGenChildList,
        A2uiGenComponent,
        A2uiGenFunction,
        A2uiGenProp,
        A2uiGenProps,
        A2uiGenRef,
        A2uiGenWritable,
        CallContract,
        ComponentSpec,
        FunctionSpec;
''';

/// The [resolveHostWithCanonicalAnnotations] variant for a fixture whose host
/// declares `A2uiReturnType` / `AllowedCallers` itself.
Future<LibraryElement> resolveHostWithCanonicalAnnotationsWithoutCoreEnums(
  String hostSource, {
  required String hostUri,
  List<SyntheticFile> extraFiles = const <SyntheticFile>[],
}) {
  return resolveSyntheticLibraryWith(
    <SyntheticFile>[
      const SyntheticFile(
        kA2uiAnnotationCanonicalUri,
        kCanonicalAnnotationStandInsWithoutCoreEnums,
      ),
      const SyntheticFile(
        kA2uiGenNodeCanonicalUri,
        kCanonicalA2uiGenNodeStandIn,
      ),
      const SyntheticFile(
        'package:a2uigen_annotation/a2uigen_annotation.dart',
        kCanonicalAnnotationBarrelWithoutCoreEnums,
      ),
      ...extraFiles,
      SyntheticFile(hostUri, hostSource, importsCanonicalAnnotations: true),
    ],
    entryUri: hostUri,
    fullyResolveAllFiles: true,
  );
}

/// The canonical-URI stand-ins with the `validate`-carrying `A2uiGenComponent`
/// and `A2uiGenProp` — byte-identical to [kCanonicalAnnotationStandIns] apart
/// from those two classes.
const String kValidateCarryingAnnotationStandIns =
    '''
$a2uiActionContractStandIn
class A2uiGenProps {
  const A2uiGenProps();
}

$a2uiPropValidateStandIn
$a2uiComponentValidateStandIn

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
  // Section 1: the catalog no longer OWNS a prompt. `instructions` stays as the
  // OPTIONAL legacy spelling of the human preamble (an un-migrated catalog keeps
  // compiling, and the build can name it in the two-sources conflict), and
  // `preamble` is the new name. What the agent is told is the text the generator
  // ASSEMBLES from the registered contracts — pinned by
  // catalog_instructions_test.dart.
  final String? instructions;
  final String? preamble;
  final List<ComponentSpec> components;
  final List<FunctionSpec> functions;
  // Step 2 (mirrors the published package:a2uigen_annotation A2uiGenCatalog): the
  // optional catalog-document metadata. String semver for protocolVersion
  // (const-friendly); the exporter maps it to A2uiProtocolVersion. Defaults
  // null => the key is absent from the export.
  final String? title;
  final String? description;
  final String? protocolVersion;
  const A2uiGenCatalog({
    required this.id,
    required this.components,
    this.preamble,
    this.instructions,
    this.functions = const [],
    this.title,
    this.description,
    this.protocolVersion,
  });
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

$a2uiGenActionContractStandIn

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

enum AllowedCallers {
  rendererOnly,
  agentOnly,
  rendererOrAgent,
}
''';

/// The [resolveHostWithCanonicalAnnotations] variant for a fixture whose host
/// spells `validate:` on `@A2uiGenComponent` / `@A2uiGenProp`: the canonical file
/// carries [kValidateCarryingAnnotationStandIns].
Future<LibraryElement> resolveValidateHostWithCanonicalAnnotations(
  String hostSource, {
  required String hostUri,
  List<SyntheticFile> extraFiles = const <SyntheticFile>[],
}) {
  return resolveSyntheticLibraryWith(
    <SyntheticFile>[
      const SyntheticFile(
        kA2uiAnnotationCanonicalUri,
        kValidateCarryingAnnotationStandIns,
      ),
      const SyntheticFile(
        kA2uiGenNodeCanonicalUri,
        kCanonicalA2uiGenNodeStandIn,
      ),
      const SyntheticFile(
        'package:a2uigen_annotation/a2uigen_annotation.dart',
        kCanonicalAnnotationBarrel,
      ),
      ...extraFiles,
      SyntheticFile(hostUri, hostSource, importsCanonicalAnnotations: true),
    ],
    entryUri: hostUri,
    fullyResolveAllFiles: true,
  );
}

/// [kValidateCarryingAnnotationStandIns] minus the two `a2ui_core` enums — the
/// canonical file for a `validate:` fixture whose host declares
/// `A2uiReturnType` / `AllowedCallers` itself (see
/// [kCanonicalAnnotationStandInsWithoutCoreEnums]).
const String kValidateCarryingAnnotationStandInsWithoutCoreEnums =
    '''
$a2uiActionContractStandIn
class A2uiGenProps {
  const A2uiGenProps();
}

$a2uiPropValidateStandIn
$a2uiComponentValidateStandIn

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
  // Section 1: the catalog no longer OWNS a prompt. `instructions` stays as the
  // OPTIONAL legacy spelling of the human preamble (an un-migrated catalog keeps
  // compiling, and the build can name it in the two-sources conflict), and
  // `preamble` is the new name. What the agent is told is the text the generator
  // ASSEMBLES from the registered contracts — pinned by
  // catalog_instructions_test.dart.
  final String? instructions;
  final String? preamble;
  final List<ComponentSpec> components;
  final List<FunctionSpec> functions;
  // Step 2 (mirrors the published package:a2uigen_annotation A2uiGenCatalog): the
  // optional catalog-document metadata. String semver for protocolVersion
  // (const-friendly); the exporter maps it to A2uiProtocolVersion. Defaults
  // null => the key is absent from the export.
  final String? title;
  final String? description;
  final String? protocolVersion;
  const A2uiGenCatalog({
    required this.id,
    required this.components,
    this.preamble,
    this.instructions,
    this.functions = const [],
    this.title,
    this.description,
    this.protocolVersion,
  });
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

$a2uiGenActionContractStandIn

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

/// The barrel `package:a2uigen_annotation/a2uigen_annotation.dart` re-exporting the
/// canonical stand-ins — the file an app actually imports.
const String kCanonicalAnnotationBarrel = '''
export 'src/a2ui_node.dart' show A2uiGenNode;
export 'src/annotations.dart'
    show
        AllowedCallers,
        A2uiGenAction,
        A2uiGenCatalog,
        A2uiGenChild,
        A2uiGenChildList,
        A2uiGenComponent,
        A2uiGenFunction,
        A2uiGenProp,
        A2uiGenProps,
        A2uiGenRef,
        A2uiReturnType,
        A2uiGenWritable,
        ComponentSpec,
        FunctionSpec;
''';

/// The Step 3 AST-fold-trigger annotation stand-ins:
/// [kCanonicalAnnotationStandInsWithoutCoreEnums] with the **`A2uiGenProp`
/// constructor made non-`const`** — the same trick
/// `kCanonicalAnnotationStandInsUnresolvableConsts` plays on
/// `A2uiGenComponent` / `A2uiGenFunction`.
///
/// It is the only way this harness reaches `annotation_reader.dart`'s AST
/// fallback `PropAnnotation` (the `else if (propArgsFor() case ...)` branch):
/// that branch requires `computeConstantValue()` to be null on the marker while
/// the canonical URI checker still matches. Under the fully-resolved
/// canonical-URI harness every `@A2uiGenProp` folds, so the constant route is
/// always taken and the fallback `PropAnnotation` — which sets neither
/// `calls:` nor `contract:` — is built by no other test.
///
/// Only the constructor's `const` keyword changes; every field (including
/// `calls`/`contract`) keeps the published shape, so an AST-route fixture spells
/// its arguments exactly as the constant-route fixtures do.
final String kCanonicalAnnotationStandInsUnresolvablePropConst =
    kCanonicalAnnotationStandInsWithoutCoreEnums.replaceFirst(
      '  const A2uiGenProp({',
      '  A2uiGenProp({',
    );

/// Resolves an **AST-route** host: the canonical stand-ins that carry the
/// `@call` whitelist surface, with `A2uiGenProp`'s constructor made non-`const`
/// ([kCanonicalAnnotationStandInsUnresolvablePropConst]) so every
/// `@A2uiGenProp(...)` application is an unresolvable constant and the reader
/// must fold its arguments off the declaration AST. The host declares the two
/// `a2ui_core` enums itself and the trusted core file supplies the refs, the
/// `NodeAction` typedef and the `$`-bases.
Future<LibraryElement> resolveAstFoldPropsHost(
  String hostSource, {
  required String hostUri,
  List<SyntheticFile> extraFiles = const <SyntheticFile>[],
}) {
  return resolveSyntheticLibraryWith(
    <SyntheticFile>[
      SyntheticFile(
        kA2uiAnnotationCanonicalUri,
        kCanonicalAnnotationStandInsUnresolvablePropConst,
      ),
      const SyntheticFile(
        kA2uiGenNodeCanonicalUri,
        kCanonicalA2uiGenNodeStandIn,
      ),
      const SyntheticFile(
        'package:a2uigen_annotation/a2uigen_annotation.dart',
        kCanonicalAnnotationBarrelWithoutCoreEnums,
      ),
      const SyntheticFile(
        kA2uiCoreUri,
        '$kA2uiCoreRefStandIns\n$a2uiBaseStandIns\n$kA2uiCoreObjectCarrierStandIn',
      ),
      ...extraFiles,
      SyntheticFile(hostUri, hostSource, importsCanonicalAnnotations: true),
    ],
    entryUri: hostUri,
    fullyResolveAllFiles: true,
  );
}

/// The twelve same-named stand-ins declared under a FOREIGN URI
/// ([kForeignAnnotationUri]) — the negative-test fixture. A same-named
/// annotation declared here must NOT match the canonical URL checkers.
///
/// The field sets are deliberately identical to [kCanonicalAnnotationStandIns]:
/// the only difference the checker may key on is the declaring URI.
const String kForeignAnnotationStandIns = kCanonicalAnnotationStandIns;

/// The AST-fold fixture: the canonical-URI stand-ins with the
/// `A2uiGenComponent`/`A2uiGenFunction` **constructors made non-`const`**, so
/// `computeConstantValue()` yields null while the annotation *element* still
/// resolves and the URL checker still matches — the only legitimate AST-fold
/// trigger.
const String kCanonicalAnnotationStandInsUnresolvableConsts =
    '''
$a2uiActionContractStandIn
class A2uiGenProps {
  const A2uiGenProps();
}

class A2uiGenProp {
  final String? description;
  final Object? defaultValue;
  final bool? required;
  final num? minimum;
  final int? minItems;
  final String? format;
  final List<Object?>? oneOf;
  final List<Object?>? anyOf;
  final String? type;
  final bool? validate;
  final bool bindable;
  const A2uiGenProp({
    this.description,
    this.defaultValue,
    this.required,
    this.minimum,
    this.minItems,
    this.format,
    this.oneOf,
    this.anyOf,
    this.type,
    this.validate,
    this.bindable = false,
  });
}

class A2uiGenComponent {
  final String name;
  final String? description;
  final List<String>? allowedParents;
  final List<String>? allowedChildren;
  final bool? validate;
  // NOT const: an `@A2uiGenComponent(...)` application cannot fold, so
  // computeConstantValue() yields null while the element resolves.
  A2uiGenComponent(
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
  // NOT const: same unresolvable-constant trigger as A2uiGenComponent.
  A2uiGenFunction(
    this.name, {
    this.returnType,
    this.description,
    this.allowedCallers,
    this.requiresUserActivation,
  });
}

class A2uiGenCatalog {
  final String id;
  // Section 1: the catalog no longer OWNS a prompt. `instructions` stays as the
  // OPTIONAL legacy spelling of the human preamble (an un-migrated catalog keeps
  // compiling, and the build can name it in the two-sources conflict), and
  // `preamble` is the new name. What the agent is told is the text the generator
  // ASSEMBLES from the registered contracts — pinned by
  // catalog_instructions_test.dart.
  final String? instructions;
  final String? preamble;
  final List<ComponentSpec> components;
  final List<FunctionSpec> functions;
  // Step 2 (mirrors the published package:a2uigen_annotation A2uiGenCatalog): the
  // optional catalog-document metadata. String semver for protocolVersion
  // (const-friendly); the exporter maps it to A2uiProtocolVersion. Defaults
  // null => the key is absent from the export.
  final String? title;
  final String? description;
  final String? protocolVersion;
  const A2uiGenCatalog({
    required this.id,
    required this.components,
    this.preamble,
    this.instructions,
    this.functions = const [],
    this.title,
    this.description,
    this.protocolVersion,
  });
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

$a2uiGenActionContractStandIn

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

enum AllowedCallers {
  rendererOnly,
  agentOnly,
  rendererOrAgent,
}
''';
