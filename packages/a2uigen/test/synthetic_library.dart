library;

import 'dart:io' as io;

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/file_system/physical_file_system.dart';
import 'package:test/test.dart';

import 'support/analyzer_harness.dart' as harness;

String dartSdkPath() => harness.dartSdkPath();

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

const String kA2uiAnnotationCanonicalUri =
    'package:a2uigen_annotation/src/annotations.dart';

const String kA2uiGenNodeCanonicalUri =
    'package:a2uigen_annotation/src/a2ui_node.dart';

const String kCanonicalA2uiGenNodeStandIn = '''
class A2uiGenNode {}
''';

const String kForeignAnnotationUri = 'package:my_app/annotations.dart';

class SyntheticFile {
  const SyntheticFile(
    this.uri,
    this.source, {
    this.importsCanonicalAnnotations = false,
  });

  final String uri;

  final String source;

  final bool importsCanonicalAnnotations;

  String get effectiveSource => importsCanonicalAnnotations
      ? "import 'package:a2uigen_annotation/a2uigen_annotation.dart';\n$source"
      : source;
}

Future<LibraryElement> resolveSyntheticLibraryWith(
  List<SyntheticFile> files, {
  required String entryUri,
  bool fullyResolveAllFiles = false,
}) async {
  final io.Directory temp = io.Directory.systemTemp.createTempSync(
    'a2ui_synthetic_',
  );
  addTearDown(() => temp.deleteSync(recursive: true));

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

const String kPrivateConstructorUsedError =
    "const Object _privateConstructorUsedError = Object();\n";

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

TopLevelFunctionElement functionNamed(LibraryElement library, String name) {
  final TopLevelFunctionElement? element = library.getTopLevelFunction(name);
  expect(
    element,
    isNotNull,
    reason: 'no function "$name" found in the synthetic library',
  );
  return element!;
}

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

  final Object? returnType;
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

const String a2uiFunctionAnnotationStandIns =
    '''
$a2uiSchemaMarkerStandIns

class A2uiFunctionReturn {
  const A2uiFunctionReturn();
  A2uiReturnType get wireType => A2uiReturnType.any;
  const factory A2uiFunctionReturn.string() = A2uiStringReturn;
  const factory A2uiFunctionReturn.number() = A2uiNumberReturn;
  const factory A2uiFunctionReturn.boolean() = A2uiBooleanReturn;
  const factory A2uiFunctionReturn.array({A2uiCodec? codec}) = A2uiArrayReturn;
  const factory A2uiFunctionReturn.any() = A2uiAnyReturn;
  const factory A2uiFunctionReturn.void_() = A2uiVoidReturn;
  const factory A2uiFunctionReturn.validationResult() = A2uiValidationResultReturn;
  const factory A2uiFunctionReturn.object({A2uiCodec? codec}) = A2uiObjectReturn;
}
class A2uiStringReturn extends A2uiFunctionReturn { const A2uiStringReturn(); @override A2uiReturnType get wireType => A2uiReturnType.string; }
class A2uiNumberReturn extends A2uiFunctionReturn { const A2uiNumberReturn(); @override A2uiReturnType get wireType => A2uiReturnType.number; }
class A2uiBooleanReturn extends A2uiFunctionReturn { const A2uiBooleanReturn(); @override A2uiReturnType get wireType => A2uiReturnType.boolean; }
class A2uiArrayReturn extends A2uiFunctionReturn { const A2uiArrayReturn({this.codec}); final A2uiCodec? codec; @override A2uiReturnType get wireType => A2uiReturnType.array; }
class A2uiAnyReturn extends A2uiFunctionReturn { const A2uiAnyReturn(); @override A2uiReturnType get wireType => A2uiReturnType.any; }
class A2uiVoidReturn extends A2uiFunctionReturn { const A2uiVoidReturn(); @override A2uiReturnType get wireType => A2uiReturnType.void_; }
class A2uiValidationResultReturn extends A2uiFunctionReturn { const A2uiValidationResultReturn(); @override A2uiReturnType get wireType => A2uiReturnType.validationResult; }
class A2uiObjectReturn extends A2uiFunctionReturn { const A2uiObjectReturn({this.codec}); final A2uiCodec? codec; @override A2uiReturnType get wireType => A2uiReturnType.object; }
class A2uiCodec { const A2uiCodec(); }

/// The `@A2uiGenFunction` annotation, declared in the synthetic library the way
/// `lib/src/annotations.dart` ships it (the reader/generator match it by class
/// name, exactly as they match `A2uiGenComponent`).
class A2uiGenFunction {
  final String name;
  final A2uiFunctionReturn? returnType;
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
/// A2uiFunctionReturn.validationResult()` must return a type named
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

const String a2uiGenActionContractStandIn = '''
class A2uiGenAction {
  final ActionContract? contract;
  const A2uiGenAction({this.contract});
}
''';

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

const String kCanonicalAnnotationBarrelImport =
    "import 'package:a2uigen_annotation/a2uigen_annotation.dart';";

const String kA2uiCoreUri = 'package:a2ui_core/a2ui_core.dart';

const String kA2uiCoreRefStandIns = '''
/// The plain-named child ref the classifier recognizes by name.
class A2uiGenNodeRef {}

/// The plain-named action ref the classifier recognizes by name.
class A2uiGenActionRef {}
''';

const String kA2uiCoreObjectCarrierStandIn = '''
/// The `a2ui_core` untyped carrier (the SDK's own `Object`, not
/// `dart:core`'s): nullable → the bare `any` shape, non-nullable → the
/// `DynamicValue` union.
class Object {
  const Object();
}
''';

const String kA2uiCoreObjectCarrierAliasedStandIn = '''
/// The `a2ui_core` untyped carrier: nullable → the bare `any` shape,
/// non-nullable → the `DynamicValue` union. The fixture's host spells it
/// `Object` through a typedef.
class A2uiObject implements Object {
  const A2uiObject();
}
''';

const String kA2uiCoreImport = "import 'package:a2ui_core/a2ui_core.dart';";

const String kA2uiCoreMetadataExport = "export 'src/core/metadata.dart';";

const String kA2uiCoreSrcUri = 'package:a2ui_core/src/core/metadata.dart';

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

const String kA2uiCoreImportHideRefs =
    "import 'package:a2ui_core/a2ui_core.dart' hide A2uiGenNodeRef, A2uiGenActionRef;";

const String kA2uiCoreImportPrefixed =
    "import 'package:a2ui_core/a2ui_core.dart' as _a2ui_core;";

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

final String kCanonicalAnnotationStandInsUnresolvablePropConst =
    kCanonicalAnnotationStandInsWithoutCoreEnums.replaceFirst(
      '  const A2uiGenProp({',
      '  A2uiGenProp({',
    );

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

const String kForeignAnnotationStandIns = kCanonicalAnnotationStandIns;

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
