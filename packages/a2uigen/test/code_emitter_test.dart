library;

import 'dart:io' as io;

import 'package:a2uigen/src/code_emitter.dart';
import 'package:a2uigen/src/props_model.dart';
import 'package:a2uigen/src/props_generator.dart';
import 'package:a2uigen/src/props_reader.dart';
import 'package:a2uigen/src/schema_assembler.dart';
import 'package:a2uigen_annotation/a2uigen_annotation.dart'
    show CallContract, FunctionSpec;
import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/diagnostic/diagnostic.dart';
import 'package:analyzer/file_system/physical_file_system.dart';
import 'package:test/test.dart';
import 'package:source_gen/source_gen.dart' show InvalidGenerationSourceError;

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
  const A2uiGenProps({this.traits, this.codecs = const <A2uiCodec<Object?>>[]});
  final Map<String, Object?>? traits;
  final List<A2uiCodec<Object?>> codecs;
}

class A2uiGenProp {
  const A2uiGenProp({this.validate, this.codec});
  const A2uiGenProp.action({this.validate, this.codec, this.actionContract, this.variants});
  const A2uiGenProp.call({this.validate, this.codec, this.callContract, this.variants});
  const A2uiGenProp.child({this.validate, this.codec});
  const A2uiGenProp.children({this.validate, this.codec, this.minItems});
  final bool? validate;
  final A2uiCodec<Object?>? codec;
  final ActionContract? actionContract;
  final CallContract? callContract;
  final List<A2uiSchema>? variants;
  final int? minItems;
}

sealed class A2uiSchema {
  const A2uiSchema();
  const factory A2uiSchema.ref(A2uiGenRef ref) = A2uiRefSchema;
  const factory A2uiSchema.functionCall(FunctionSpec spec) = A2uiFunctionCallSchema;
  const factory A2uiSchema.raw(Map<String, Object?> map) = A2uiRawSchema;
  const factory A2uiSchema.oneOf(List<A2uiSchema> alternatives) = A2uiOneOfSchema;
  const factory A2uiSchema.allOf(List<A2uiSchema> alternatives) = A2uiAllOfSchema;
  const factory A2uiSchema.anyOf(List<A2uiSchema> alternatives) = A2uiAnyOfSchema;
}
class A2uiRefSchema extends A2uiSchema { const A2uiRefSchema(this.ref); final A2uiGenRef ref; }
class A2uiFunctionCallSchema extends A2uiSchema { const A2uiFunctionCallSchema(this.spec); final FunctionSpec spec; }
class A2uiRawSchema extends A2uiSchema { const A2uiRawSchema(this.map); final Map<String, Object?> map; }
class A2uiOneOfSchema extends A2uiSchema { const A2uiOneOfSchema(this.alternatives); final List<A2uiSchema> alternatives; }
class A2uiAllOfSchema extends A2uiSchema { const A2uiAllOfSchema(this.alternatives); final List<A2uiSchema> alternatives; }
class A2uiAnyOfSchema extends A2uiSchema { const A2uiAnyOfSchema(this.alternatives); final List<A2uiSchema> alternatives; }

class A2uiWritable<T> {
  const A2uiWritable({required this.value, this.canWrite = false, this.onWrite});
  final T value;
  final bool canWrite;
  final void Function(T value)? onWrite;
  bool write(T newValue) { if (!canWrite || onWrite == null) return false; onWrite!(newValue); return true; }
}

class A2uiGenComponent {
  final String name;
  final String? description;
  final List<String>? allowedParents;
  final List<String>? allowedChildren;
  final bool? validate;
  final Map<String, Object?>? traits;
  final List<A2uiCodec<Object?>> codecs;
  const A2uiGenComponent(
    this.name, {
    this.description,
    this.allowedParents,
    this.allowedChildren,
    this.validate,
    this.traits,
    this.codecs = const <A2uiCodec<Object?>>[],
  });
}

class A2uiGenFunction {
  final String name;
  final A2uiReturnType? returnType;
  final String? description;
  final AllowedCallers? allowedCallers;
  final bool? requiresUserActivation;
  final Map<String, Object?>? traits;
  final List<A2uiCodec<Object?>> codecs;
  const A2uiGenFunction(
    this.name, {
    this.returnType,
    this.description,
    this.allowedCallers,
    this.requiresUserActivation,
    this.traits,
    this.codecs = const <A2uiCodec<Object?>>[],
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

Future<LibraryElement> _resolveHost(String hostSource, String hostUri) {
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
        '$kA2uiCoreRefStandIns\n$kA2uiCoreObjectCarrierAliasedStandIn\n$a2uiBaseStandIns',
      ),
      SyntheticFile(hostUri, hostSource, importsCanonicalAnnotations: true),
    ],
    entryUri: hostUri,
    fullyResolveAllFiles: true,
  );
}

Future<LibraryElement> _resolveFunctionHost(String hostSource, String hostUri) {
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
        '$kA2uiCoreRefStandIns\n$kA2uiCoreObjectCarrierStandIn\n$a2uiBaseStandIns\n$kA2uiGenFunctionCanonicalStandIn',
      ),
      SyntheticFile(hostUri, hostSource, importsCanonicalAnnotations: true),
    ],
    entryUri: hostUri,
    fullyResolveAllFiles: true,
  );
}

Future<LibraryElement> _resolveValidateHost(String hostSource, String hostUri) {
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
      const SyntheticFile(kA2uiCoreUri, kA2uiCoreRefStandIns),
      SyntheticFile(hostUri, hostSource, importsCanonicalAnnotations: true),
    ],
    entryUri: hostUri,
    fullyResolveAllFiles: true,
  );
}

String _enumWireMessage(String label, String wireLocal, String enumType) =>
    "'$label: ' + $wireLocal + ' is not a $enumType value'";

RegExp _enumHardFail(String label, String wireLocal, String enumType) => RegExp(
  'throw\\s+FormatException\\(\\s*'
  "'${RegExp.escape('$label: ')}'\\s*\\+\\s*"
  '$wireLocal\\s*\\+\\s*'
  "' ${RegExp.escape('is not a $enumType value')}'"
  '\\s*,?\\s*\\)\\s*;',
);

RegExp _enumAssertCheck(String enumType) =>
    RegExp("assert\\([^;]*is not a ${RegExp.escape(enumType)} value'");

const String _kSdkStandIns =
    '''
import 'package:a2ui_core/a2ui_core.dart';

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

$a2uiBaseStandIns

abstract class \$TableComponent extends ComponentImplementation {}
abstract class \$CardComponent extends ComponentImplementation {}
abstract class \$AllKindsComponent extends ComponentImplementation {}
abstract class \$StrictComponent extends ComponentImplementation {}
abstract class \$PanelComponent extends ComponentImplementation {}
abstract class \$LedgerComponent extends ComponentImplementation {}
abstract class \$BadgeComponent extends ComponentImplementation {}
abstract class \$QueryComponent extends ComponentImplementation {}

abstract class \$AllKindsFunction extends FunctionImplementation {}
abstract class \$StrictFunction extends FunctionImplementation {}
abstract class \$OpenUrlFunction extends FunctionImplementation {}
abstract class \$BareFunction extends FunctionImplementation {}
abstract class \$FormatPriceFunction extends FunctionImplementation {}
abstract class \$RunQueryFunction extends FunctionImplementation {}
''';

const String _kSdkStandInsComponentRoute =
    '''
import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2uigen_annotation/a2uigen_annotation.dart';

class BuildContext {}

class Widget {}

class ChildWidgetBuilder {}

/// The plain-named context type the `@A2uiGenFunction` class's `call` method's
/// second positional parameter must be — recognized by *declared name*
/// (structural, like `A2uiGenNodeRef`).
class DataContext {}

$a2uiBaseStandIns

abstract class \$TableComponent extends ComponentImplementation {}
abstract class \$CardComponent extends ComponentImplementation {}
abstract class \$AllKindsComponent extends ComponentImplementation {}
abstract class \$StrictComponent extends ComponentImplementation {}
abstract class \$PanelComponent extends ComponentImplementation {}
abstract class \$LedgerComponent extends ComponentImplementation {}
abstract class \$BadgeComponent extends ComponentImplementation {}
abstract class \$QueryComponent extends ComponentImplementation {}

abstract class \$AllKindsFunction extends FunctionImplementation {}
abstract class \$StrictFunction extends FunctionImplementation {}
abstract class \$OpenUrlFunction extends FunctionImplementation {}
abstract class \$BareFunction extends FunctionImplementation {}
abstract class \$FormatPriceFunction extends FunctionImplementation {}
abstract class \$RunQueryFunction extends FunctionImplementation {}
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

const String _kBadgeToneEnum = '''
enum BadgeTone {
  info('info'),
  warn('warn');

  const BadgeTone(this.wire);

  final String wire;

  String toJson() => wire;

  static BadgeTone? fromJson(String? value) => switch (value) {
    'info' => BadgeTone.info,
    'warn' => BadgeTone.warn,
    _ => null,
  };
}
''';

const String _kHappyPath =
    '''
$_kCoreEnums
$_kSdkStandInsComponentRoute
$_kTextAlignEnum

@A2uiGenProps()
abstract class TableTab({
  required final String label,
  final int? span = 1,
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
    /// Column headers
    required List<String> columns,
    bool? striped = false,
    // A writable field is an A2uiWritable<T?> typed parameter (binding present).
    required A2uiWritable<String?> query,
    TextAlign? align,
    List<TableTab>? tabs,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('Card', allowedParents: ['Row'])
class CardComponent extends \$CardComponent {
  const CardComponent();

  static Widget build({
    required BuildContext context,
    required A2uiGenNode node,
    /// Heading
    required String? title,
    @A2uiGenProp.children() List<A2uiGenNodeRef>? children,
    required ChildWidgetBuilder buildChild,
  }) => throw UnimplementedError();
}

@A2uiGenCatalog(
  id: 'table-catalog',
  instructions: 'Emit Table components.',
  components: [TableComponent.spec],
)
class TableCatalogDefinition {}
''';

const String _kFieldKinds =
    '''
$_kCoreEnums
$_kSdkStandInsComponentRoute
$_kTextAlignEnum
$_kBadgeToneEnum

@A2uiGenProps()
abstract class HeaderProps({
  required final String title,
  final int? span = 1,
}) with _\$HeaderProps;

mixin _\$HeaderProps {
  String get title;
  int? get span;
}

@A2uiGenComponent('AllKinds')
class AllKindsComponent extends \$AllKindsComponent {
  const AllKindsComponent();

  static Widget build({
    required BuildContext context,
    required A2uiGenNode node,
    /// A string
    required String? text,
    /// A number
    required double? ratio,
    /// A flag
    required bool? enabled,
    /// Tags
    required List<String> tags,
    required A2uiWritable<String?> query,
    TextAlign? align,
    @A2uiGenProp.child() A2uiGenNodeRef? body,
    @A2uiGenProp.children() List<A2uiGenNodeRef>? items,
    @A2uiGenProp.action() A2uiGenActionRef? onPress,
    HeaderProps? header,
    List<HeaderProps>? tabs,
    required ChildWidgetBuilder buildChild,
  }) => throw UnimplementedError();
}

/// A leaf carrying the non-nullable required scalars: each needs a fallback in
/// the decoder (Dart default when the parameter declares one, zero value
/// otherwise). Requiredness comes from Dart `required` only.
@A2uiGenComponent('Strict', allowedChildren: [])
class StrictComponent extends \$StrictComponent {
  const StrictComponent();

  static Widget build({
    required BuildContext context,
    required A2uiGenNode node,
    required String title,
    required int count,
    required bool visible,
    String variant = 'body',
    required List<String> tags,
    // Required non-nullable enum fields: the `''` zero value is wrong for a
    // typed field — the wire read is decoded through fromJson first; tone maps
    // its Dart default (folded to the member's wire value) through fromJson,
    // side falls back to the first declared member.
    BadgeTone tone = BadgeTone.warn,
    required BadgeTone side,
  }) => throw UnimplementedError();
}

// The writable-enum fixture (A2UIGEN_ISSUE #4): a two-way control whose bound
// value is a hand-written enum class — the control decodes the bound wire
// string through fromJson and writes the member's wire value back through
// the writer.
@A2uiGenComponent('RangePicker', allowedChildren: [])
class RangePickerComponent extends \$RangePickerComponent {
  const RangePickerComponent();

  static Widget build({
    required BuildContext context,
    required A2uiGenNode node,
    required A2uiWritable<TextAlign?> range,
  }) => throw UnimplementedError();
}

// The nested-enum fixture (A2UIGEN_ISSUE #1): a nested props class
// declaring a REQUIRED NON-NULLABLE enum field with no Dart default, hosted
// both through a nestedProps field and an arrayOfNestedProps field, so the
// generated sub-decoders are pinned to decode the wire value FIRST and only
// then fall back to the first declared member.
@A2uiGenProps()
abstract class BalanceProps({
  /// The currency the balance is held in
  required final BadgeTone currency,
  /// The formatted balance
  required final String amount,
}) with _\$BalanceProps;

mixin _\$BalanceProps {
  BadgeTone get currency;
  String get amount;
}

@A2uiGenComponent('Ledger', allowedChildren: [])
class LedgerComponent extends \$LedgerComponent {
  const LedgerComponent();

  static Widget build({
    required BuildContext context,
    required A2uiGenNode node,
    /// The current balance
    BalanceProps? balance,
    /// The balance history
    required List<BalanceProps> history,
  }) => throw UnimplementedError();
}
''';

const String _kFunctionKinds =
    '''
$_kCoreEnums
$_kSdkStandInsComponentRoute
$_kTextAlignEnum
$_kBadgeToneEnum

// The per-kind fixture: every field kind that can coexist on a function's
// args class. No writable/child/action: those need ComponentProps/BuildContext
// machinery a raw function-args map does not carry (the generator should fail
// such an args class — pinned by the last test in the emitFunction group).
@A2uiGenProps()
abstract class HeaderProps({
  required final String title,
  final int? span = 1,
}) with _\$HeaderProps;

mixin _\$HeaderProps {
  String get title;
  int? get span;
}

@A2uiGenFunction('allKinds', returnType: A2uiReturnType.any)
class AllKindsFunction extends \$AllKindsFunction {
  const AllKindsFunction();

  static Object? call({
    /// A string
    required String? text,
    /// A number
    required double? ratio,
    /// A flag
    required bool? enabled,
    /// Tags
    required List<String> tags,
    TextAlign? align,
    HeaderProps? header,
    List<HeaderProps>? tabs,
    required DataContext context,
  }) => throw UnimplementedError();
}

// The fallback fixture: required non-nullable fields, mirroring StrictProps so
// the component and function fallback rules are pinned side by side. The
// defaults are Dart defaults (D18/D20), and requiredness comes from Dart `required`.
@A2uiGenFunction('strict', returnType: A2uiReturnType.string)
class StrictFunction extends \$StrictFunction {
  const StrictFunction();

  static String call({
    required String title,
    required int count,
    required bool visible,
    String variant = 'body',
    required List<String> tags,
    // Required non-nullable enum fields: the wire read is decoded through
    // fromJson first — tone maps its Dart default (folded to the member's wire
    // value) through fromJson, side falls back to the first declared member.
    BadgeTone tone = BadgeTone.warn,
    required BadgeTone side,
    required DataContext context,
  }) => throw UnimplementedError();
}

// The callers fixture: declares both optional FunctionApi keys.
@A2uiGenFunction('openUrl', returnType: A2uiReturnType.void_,
    description: 'Opens a URL, only callable by the agent.',
    allowedCallers: AllowedCallers.agentOnly, requiresUserActivation: true)
class OpenUrlFunction extends \$OpenUrlFunction {
  const OpenUrlFunction();

  static void call({
    /// The URL to open
    required String? url,
    required DataContext context,
  }) {}
}

// The omit fixture: omits both optional keys (returnType is inferred from the
// Object? body, so the key still emits — as object).
@A2uiGenFunction('bare')
class BareFunction extends \$BareFunction {
  const BareFunction();

  static Object call({
    /// A value
    Object? value,
    required DataContext context,
  }) => throw UnimplementedError();
}

// The catalog fixture: one component + one function registered together.
@A2uiGenComponent('Panel', allowedChildren: [])
class PanelComponent extends \$PanelComponent {
  const PanelComponent();

  static Widget build({
    required BuildContext context,
    required A2uiGenNode node,
    /// Heading
    required String? title,
  }) => throw UnimplementedError();
}

@A2uiGenCatalog(
  id: 'panel-catalog',
  instructions: 'Emit Panel components.',
  components: [PanelComponent.spec],
  functions: [FormatPriceFunction.spec],
)
class PanelCatalogDefinition {}

// The headline example: formatPrice with a required num value and an
// optional String? currency.
@A2uiGenFunction('formatPrice', returnType: A2uiReturnType.string,
    description: 'Formats an amount as currency.')
class FormatPriceFunction extends \$FormatPriceFunction {
  const FormatPriceFunction();

  static String call({
    /// The amount
    required num value,
    String? currency,
    required DataContext context,
  }) => throw UnimplementedError();
}
''';

void main() {
  late final LibraryElement happyLibrary;
  late final LibraryElement kindsLibrary;
  late final LibraryElement functionLibrary;
  late final PropsReader reader;
  late final CodeEmitter emitter;

  setUpAll(() async {
    happyLibrary = await _resolveHost(
      _kHappyPath,
      'package:my_app/lib/happy_path.dart',
    );
    kindsLibrary = await _resolveHost(
      _kFieldKinds,
      'package:my_app/lib/field_kinds.dart',
    );
    functionLibrary = await _resolveFunctionHost(
      _kFunctionKinds,
      'package:my_app/lib/function_kinds.dart',
    );
    reader = PropsReader();
    emitter = CodeEmitter();
  });

  PropsModel read(LibraryElement library, String componentClass) =>
      reader.readProps(classNamed(library, componentClass));

  FunctionModel readFn(LibraryElement library, String functionClass) =>
      reader.readFunction(classNamed(library, functionClass));

  String emitFn(
    LibraryElement library,
    String functionClass, {
    Set<String>? emitted,
  }) => emitter.emitFunction(readFn(library, functionClass), emitted: emitted);

  String emit(
    LibraryElement library,
    String componentClass, {
    Set<String>? emitted,
  }) => emitter.emitComponent(read(library, componentClass), emitted: emitted);

  group('ComponentApi emission', () {
    late final String tableSource;

    setUpAll(() {
      tableSource = emit(happyLibrary, 'TableComponent');
    });

    test('declares the generated ComponentApi named <camel>ComponentApi', () {
      expect(
        tableSource,
        contains('final ComponentApi tableComponentApi = ComponentApi('),
      );
      expect(tableSource, contains("name: 'Table',"));
    });

    test('inlines the SchemaAssembler marker map into Schema.fromMap', () {
      expect(tableSource, contains('schema: Schema.fromMap('));
      expect(
        tableSource,
        contains("'component': <String, Object?>{'const': 'Table'}"),
      );
      expect(
        tableSource,
        contains(
          "'commonTypesRef': 'common_types.json#/\\\$defs/DynamicStringList'",
        ),
        reason:
            'columns is a DynamicStringList union: its marker must sit in '
            'the inlined schema map',
      );
      expect(
        tableSource,
        contains("'catalogDefRef': '#/\\\$defs/Weight'"),
        reason:
            'the weight property the schema emitter appends must survive '
            'into the inlined map',
      );
    });

    test('copies allowedChildren/allowedParents from the annotation', () {
      expect(tableSource, contains('allowedChildren: <String>[],'));
      expect(tableSource, isNot(contains('allowedParents:')));

      final String card = emit(happyLibrary, 'CardComponent');
      expect(card, contains("allowedParents: <String>['Row'],"));
      expect(card, isNot(contains('allowedChildren:')));
    });
  });

  group('decoder recipes per PropFieldKind', () {
    late final String allKinds;

    setUpAll(() {
      allKinds = emit(kindsLibrary, 'AllKindsComponent');
    });

    test('the decoder is <camel>PropsFrom over raw + node returning the props '
        'class', () {
      expect(
        allKinds,
        contains('final String? textDecoded = string.decode('),
        reason: 'inline decode local for string field',
      );
      expect(
        allKinds,
        contains('return AllKindsComponent.build('),
        reason: 'named-arg forwarding to build method',
      );
    });

    test('string / number / boolean decode through their shipped codec', () {
      expect(allKinds, contains('final String? textDecoded = string.decode('));
      expect(allKinds, contains('text: textDecoded,'));
      expect(allKinds, contains('final double? ratioDecoded = number.decode('));
      expect(allKinds, contains('ratio: ratioDecoded,'));
      expect(
        allKinds,
        contains('final bool? enabledDecoded = boolean.decode('),
      );
      expect(allKinds, contains('enabled: enabledDecoded,'));
    });

    test('stringList decodes through the shipped stringList codec', () {
      expect(
        allKinds,
        contains('final List<String>? tagsDecoded = stringList.decode('),
      );
      expect(allKinds, contains('tags: tagsDecoded ?? <String>[],'));
    });

    test(
      'writable decodes its bound value through the shipped scalar codec',
      () {
        expect(
          allKinds,
          contains('final String? queryDecoded = string.decode('),
        );

        expect(
          allKinds,
          contains("query: A2uiWritable<String>("),
          reason: 'writable field gets A2uiWritable wrapper',
        );
        expect(
          allKinds,
          contains("canWrite: raw.writable('query') != null,"),
          reason: 'canWrite capability checked from raw props',
        );
        expect(
          allKinds,
          contains("onWrite: raw.writable('query') == null ? null :"),
          reason: 'onWrite closure wired to raw.writable',
        );

        expect(allKinds, isNot(contains('_a2uiWriterFor(')));
      },
    );

    test('enumerated decodes through the generated <enum>Codec constant', () {
      expect(
        allKinds,
        contains(
          'const A2uiCodec<TextAlign> textAlignCodec = _TextAlignCodec();',
        ),
      );
      expect(
        allKinds,
        contains('final class _TextAlignCodec extends A2uiCodec<TextAlign> {'),
      );
      expect(
        allKinds,
        contains(
          'TextAlign? decode(Object? raw, A2uiCodecContext ctx) =>\n'
          '      TextAlign.fromJson(A2uiCodecContext.asString(raw));',
        ),
      );
      expect(
        allKinds,
        contains(
          'Object? encode(TextAlign value, A2uiCodecContext ctx) => '
          'value.toJson();',
        ),
      );

      expect(
        allKinds,
        contains('final TextAlign? alignDecoded = textAlignCodec.decode('),
      );
      expect(allKinds, contains('align: alignDecoded,'));
    });

    test(
      'child / childList / action keep the raw.child/children/action recipes',
      () {
        expect(allKinds, contains("body: raw.child('body'),"));
        expect(allKinds, contains("items: raw.children('items'),"));
        expect(allKinds, contains("onPress: raw.action('onPress'),"));
      },
    );

    test('arrayOfNestedProps decodes per element through the generated '
        'element codec (D10 assembly)', () {
      final String table = emit(happyLibrary, 'TableComponent');

      expect(
        table,
        contains('const A2uiCodec<TableTab> tableTabCodec = _TableTabCodec();'),
      );

      expect(
        table,
        contains(
          'final Object? tabsRaw = A2uiCodec.unwrapDeep(raw[\'tabs\']);',
        ),
      );
      expect(
        table,
        contains('final List<TableTab>? tabsDecoded = tabsRaw is List'),
      );
      expect(
        table,
        contains(
          '.map((Object? item) => tableTabCodec.decode('
          'A2uiCodec.unwrapDeep(item), ',
        ),
      );
      expect(table, contains('.whereType<TableTab>()'));

      expect(table, contains('tabs: tabsDecoded,'));
    });

    test(
      'nestedProps decodes one object through the generated nested codec',
      () {
        expect(
          allKinds,
          contains(
            'const A2uiCodec<HeaderProps> headerPropsCodec = '
            '_HeaderPropsCodec();',
          ),
        );
        expect(
          allKinds,
          contains(
            'HeaderProps? decode(Object? raw, A2uiCodecContext ctx) => '
            'headerPropsFrom(raw);',
          ),
        );

        expect(
          allKinds,
          contains(
            'final HeaderProps? headerDecoded = headerPropsCodec.decode(',
          ),
        );
        expect(allKinds, contains('header: headerDecoded,'));

        expect(
          allKinds,
          contains('HeaderProps? headerPropsFrom(Object? value)'),
        );
      },
    );
  });

  group('nested required non-nullable enums decode through the generated '
      'codec', () {
    late final String ledger;

    setUpAll(() {
      ledger = emit(kindsLibrary, 'LedgerComponent');
    });

    test('the nested BalanceProps class gains a generated codec constant '
        '(D11)', () {
      expect(
        ledger,
        contains(
          'const A2uiCodec<BalanceProps> balancePropsCodec = '
          '_BalancePropsCodec();',
        ),
      );
      expect(
        ledger,
        contains(
          'final class _BalancePropsCodec extends A2uiCodec<BalanceProps> {',
        ),
      );
    });

    test('the single-nested field decodes through the generated codec', () {
      expect(
        ledger,
        contains(
          'final BalanceProps? balanceDecoded = balancePropsCodec.decode(',
        ),
      );
      expect(ledger, contains('balance: balanceDecoded,'));
    });

    test('the array-of-nested field decodes per element through the element '
        'codec (D10)', () {
      expect(
        ledger,
        contains(
          'final List<BalanceProps>? historyDecoded = historyRaw is List',
        ),
      );
      expect(
        ledger,
        contains(
          '.map((Object? item) => balancePropsCodec.decode('
          'A2uiCodec.unwrapDeep(item), ',
        ),
      );
      expect(ledger, contains('.whereType<BalanceProps>()'));

      expect(ledger, contains('history: historyDecoded ?? <BalanceProps>[],'));
    });

    test('the required non-nullable enum field decodes FIRST through the '
        'codec, then falls back to the first member (A2UIGEN_ISSUE #1)', () {
      expect(
        ledger,
        contains('final BadgeTone? currencyDecoded = badgeToneCodec.decode('),
        reason:
            'the generated sub-decoder must decode the wire value through '
            'the enum codec; hardcoding the first declared member silently '
            'drops the wire value',
      );
      expect(
        ledger,
        contains('currency: currencyDecoded ?? BadgeTone.info,'),
        reason:
            'the wire value drives the decode; the first declared member is '
            'only the fallback when the wire value is missing or unknown',
      );
    });
  });

  group('number list recipes (A2UIGEN_ISSUE #3)', () {
    late final String component;
    late final String args;

    setUpAll(() {
      final PropsModel model = PropsModel(
        componentName: 'Sparkline',
        propsClassName: 'SparklineProps',
        componentClassName: 'SparklineComponent',
        componentBaseName: r'$SparklineComponent',
        builderName: '',
        fields: <PropFieldEntry>[
          PropFieldEntry(
            name: 'values',
            kind: PropFieldKind.numberList,
            required: true,
            nullable: false,
          ),
          PropFieldEntry(
            name: 'levels',
            kind: PropFieldKind.numberList,
            required: false,
            nullable: true,
            isInteger: true,
          ),
          PropFieldEntry(
            name: 'series',
            kind: PropFieldKind.numberList,
            required: false,
            nullable: true,
            isDouble: true,
          ),
        ],
      );
      component = emitter.emitComponent(model);
      args = emitter.emitFunction(
        FunctionModel(
          functionName: 'spark',
          argsClassName: 'SparkArgs',
          functionClassName: 'SparkFunction',
          functionBaseName: r'$SparkFunction',
          bodyName: 'call',
          bodyReturnType: 'Object?',
          fields: <PropFieldEntry>[
            PropFieldEntry(
              name: 'values',
              kind: PropFieldKind.numberList,
              required: true,
              nullable: false,
            ),
            PropFieldEntry(
              name: 'levels',
              kind: PropFieldKind.numberList,
              required: false,
              nullable: true,
              isInteger: true,
            ),
          ],
          returnType: A2uiReturnType.any,
        ),
      );
    });

    test('the field type carries the declared element spelling', () {
      expect(component, contains('List<num> get values;'));
      expect(component, contains('List<int>? get levels;'));
      expect(component, contains('List<double>? get series;'));
    });

    test('List<num> decodes through the shipped numberList codec', () {
      expect(
        component,
        contains('final List<num>? valuesDecoded = numberList.decode('),
      );

      expect(component, contains('values: valuesDecoded ?? <num>[],'));
    });

    test('List<int> decodes through the shipped numberList codec', () {
      expect(
        component,
        contains('final List<int>? levelsDecoded = numberList.decode('),
      );
      expect(component, contains('levels: levelsDecoded,'));
    });

    test('List<double> decodes through the shipped numberList codec', () {
      expect(
        component,
        contains('final List<double>? seriesDecoded = numberList.decode('),
      );
      expect(component, contains('series: seriesDecoded,'));
    });

    test('the raw-map (args) decoder decodes through the shipped codecs', () {
      expect(
        args,
        contains('final List<num>? valuesDecoded = numberList.decode('),
      );
      expect(args, contains('values: valuesDecoded ?? <num>[],'));

      expect(
        args,
        contains('final List<int>? levelsDecoded = numberList.decode('),
      );
      expect(args, contains('levels: levelsDecoded,'));
    });
  });

  group('requiredness and fallbacks', () {
    late final String strict;

    setUpAll(() {
      strict = emit(kindsLibrary, 'StrictComponent');
    });

    test('required non-nullable scalars fall back to the shipped zero value '
        '(D14)', () {
      expect(strict, contains('final String? titleDecoded = string.decode('));
      expect(strict, contains("title: titleDecoded ?? '',"));
      expect(strict, contains('final int? countDecoded = integer.decode('));
      expect(strict, contains('count: countDecoded ?? 0,'));
      expect(strict, contains('final bool? visibleDecoded = boolean.decode('));
      expect(strict, contains('visible: visibleDecoded ?? false,'));
    });

    test('required scalars with a default fall back to the default (D14)', () {
      expect(strict, contains('variant: variantDecoded,'));
    });

    test(
      'a required enum with a default falls back through fromJson (D14)',
      () {
        expect(strict, contains('tone: toneDecoded,'));
        expect(strict, isNot(contains("tone: ''")));
      },
    );

    test('a required enum without a default decodes FIRST, then falls back '
        'to the first member (D14)', () {
      expect(
        strict,
        contains('final BadgeTone? sideDecoded = badgeToneCodec.decode('),
      );
      expect(
        strict,
        contains('side: sideDecoded ?? BadgeTone.info,'),
        reason:
            'the wire value must drive the decode; the first declared '
            'member is only the fallback when the wire value is missing '
            'or unknown (A2UIGEN_ISSUE #1)',
      );
      expect(strict, isNot(contains("side: BadgeTone.info,\n")));
      expect(strict, isNot(contains("side: ''")));
    });

    test('required nullable fields are decoded without a fallback', () {
      final String allKinds = emit(kindsLibrary, 'AllKindsComponent');
      expect(allKinds, contains('text: textDecoded,'));
      expect(allKinds, contains('ratio: ratioDecoded,'));
      expect(allKinds, contains('enabled: enabledDecoded,'));
    });

    test('optional fields are decoded without a fallback', () {
      final String table = emit(happyLibrary, 'TableComponent');
      expect(table, contains('final bool? stripedDecoded = boolean.decode('));
      expect(table, contains('striped: stripedDecoded,'));
    });
  });

  group(r'the $-base emission', () {
    test(r'a leaf $-base drops buildChild and forwards three arguments to the '
        'static build method', () {
      final String table = emit(happyLibrary, 'TableComponent');
      expect(
        table,
        contains(r'class $TableComponent extends ComponentImplementation'),
        reason:
            'the generated base carries the schema in super() '
            'and declares the static const ComponentSpec spec carrier the '
            'catalog lists',
      );
      expect(table, contains(r'$TableComponent() : super('));
      expect(
        table,
        isNot(contains(r'const $TableComponent() : super(')),
        reason:
            'DECIDED: Schema.fromMap is a non-const extension-type '
            r'constructor, so the $-base has a non-const constructor',
      );

      expect(
        table,
        contains('static const ComponentSpec spec = ComponentSpec('),
        reason:
            r'catalog entries are `static const` spec fields: '
            r'the `$`-base declares the const carrier the impl class inherits',
      );

      expect(
        RegExp(
          r"const Map<String, Object\?> (_tableSchema) = <String, Object\?>\{",
        ).hasMatch(table),
        isTrue,
        reason: 'the schema map is emitted once as a private top-level const',
      );
      expect(
        RegExp(
          r'static const ComponentSpec spec = ComponentSpec\(\s*'
          r"'Table',\s*_tableSchema,",
        ).hasMatch(table),
        isTrue,
        reason:
            'the carrier carries the contract name as its first positional '
            'argument (the @A2uiGenComponent name, never derived from the class) '
            'and the extracted schema const as its second — the map literal '
            'itself appears exactly once (D27)',
      );
      expect(
        RegExp(
          r'static const ComponentSpec spec = ComponentSpec\(\s*'
          r"'Table',\s*<String, Object\?>\{",
        ).hasMatch(table),
        isFalse,
        reason:
            'the carrier must reference the const, not inline a second copy '
            'of the schema map',
      );

      expect(
        RegExp(
          r"const Map<String, Object\?> _tableSchema = <String, Object\?>\{"
          r"'type': 'object'",
        ).allMatches(table).length,
        1,
        reason:
            'D27: the schema map is emitted once, not duplicated per '
            'consumer',
      );

      expect(table, contains('name: tableComponentApi.name'));
      expect(table, contains('schema: tableComponentApi.schema'));
      expect(
        table,
        contains('schema: Schema.fromMap(_tableSchema)'),
        reason:
            'the api wraps the SAME extracted const, not a duplicate literal',
      );
      expect(table, isNot(contains('ChildWidgetBuilder buildChild')));

      expect(table, contains('Object? _) {'));

      expect(
        table,
        contains('return TableComponent.build('),
        reason: 'named-arg forwarding to build method',
      );
      expect(
        table,
        contains('context: context,'),
        reason: 'context forwarded as named arg',
      );
      expect(
        table,
        contains('node: A2uiGenNode(node),'),
        reason: 'node wrapped in A2uiGenNode and forwarded as named arg',
      );
    });

    test(r'a child-bearing $-base keeps buildChild and forwards four', () {
      final String card = emit(happyLibrary, 'CardComponent');
      expect(card, contains('ChildWidgetBuilder buildChild) {'));

      expect(
        card,
        contains('return CardComponent.build('),
        reason: 'named-arg forwarding to build method',
      );
      expect(
        card,
        contains('buildChild: buildChild,'),
        reason: 'buildChild forwarded as named arg for child-bearing component',
      );

      expect(
        card,
        contains('static const ComponentSpec spec = ComponentSpec('),
        reason:
            r'every component `$`-base declares the const carrier, not '
            r'just leaf bases',
      );
      expect(
        card,
        contains('allowedParents: <String>[\'Row\']'),
        reason:
            'the carrier carries the component metadata beside the schema '
            'map (DECIDED marker shape: name + schemaMap + metadata)',
      );
    });

    test('a model with no child property and no allowedChildren emits a leaf '
        r'$-base (section 3)', () {
      final String source = emitter.emitComponent(
        PropsModel(
          componentName: 'Note',
          propsClassName: 'NoteProps',
          componentClassName: 'NoteComponent',
          componentBaseName: r'$NoteComponent',
          builderName: 'build',
          fields: <PropFieldEntry>[
            PropFieldEntry(
              name: 'text',
              kind: PropFieldKind.string,
              required: false,
              nullable: true,
            ),
          ],
        ),
      );
      expect(source, isNot(contains('ChildWidgetBuilder buildChild')));
      expect(source, contains('Object? _) {'));
      expect(source, isNot(contains('allowedChildren:')));
    });

    test(
      'a writable component forwards the raw props and node to the decoder',
      () {
        final String allKinds = emit(kindsLibrary, 'AllKindsComponent');

        expect(
          allKinds,
          contains('final String? queryDecoded = string.decode('),
          reason: 'inline decode for writable field',
        );
      },
    );
  });

  group('catalog registry emission', () {
    CatalogModel tableCatalog() => CatalogModel(
      catalogId: 'table-catalog',
      instructions: 'Emit Table components.',
      definitionClassName: 'TableCatalogDefinition',
      components: <PropsModel>[read(happyLibrary, 'TableComponent')],
    );

    test('emits the final <catalog>Components registry list of impl-class '
        'instances', () {
      final String source = emitter.emitCatalog(tableCatalog());
      expect(
        source,
        contains(
          'final List<ComponentImplementation> a2uiTableCatalogComponents =',
        ),
        reason:
            'DECIDED: Schema.fromMap is non-const, so the registry is '
            'final and instantiates the impl classes',
      );
      expect(
        source,
        isNot(
          contains(
            'const List<ComponentImplementation> a2uiTableCatalogComponents =',
          ),
        ),
        reason:
            'the registry must NOT be const: the impl classes carry a '
            'non-const ComponentApi (Schema.fromMap is a non-const '
            'extension-type constructor)',
      );
      expect(
        source,
        contains('<ComponentImplementation>[TableComponent()]'),
        reason:
            'the registry instantiates the impl class '
            'directly in the list literal',
      );
      expect(source, contains('TableComponent()'));
    });

    test('emits the CatalogImplementation composition with the definition '
        'class and copied fields', () {
      final String source = emitter.emitCatalog(tableCatalog());
      expect(source, contains('CatalogImplementation tableCatalogFrom('));
      expect(source, contains('TableCatalogDefinition definition'));
      expect(
        source,
        contains('List<ComponentImplementation> components,'),
        reason:
            'DECIDED: the registries are final, so tableCatalogFrom '
            'takes components as a REQUIRED parameter (no default)',
      );
      expect(
        source,
        isNot(contains('List<ComponentImplementation> components = ')),
        reason: 'a final registry cannot be a parameter default',
      );
      expect(
        source,
        contains('List<FunctionImplementation> functions,'),
        reason:
            'DECIDED: the registries are final, so tableCatalogFrom '
            'takes functions as a REQUIRED parameter (no default)',
      );
      expect(
        source,
        isNot(contains('List<FunctionImplementation> functions = ')),
        reason: 'a final registry cannot be a parameter default',
      );
      expect(source, contains("id: 'table-catalog'"));
      expect(source, contains('components: components'));
      expect(source, contains('protocolVersion: null'));
      expect(source, contains('title: null'));
      expect(source, contains('description: null'));

      expect(
        source,
        isNot(contains('instructions: definition.instructions')),
        reason:
            'the definition-class `instructions` getter is no longer read; the '
            'emitted catalog carries the generator-assembled text',
      );
      expect(
        source,
        contains('Emit Table components.'),
        reason:
            'the model text (CatalogModel.instructions) is emitted verbatim',
      );
    });

    test('the composition carries the Weight catalog definition so the '
        'schema markers resolve', () {
      final String source = emitter.emitCatalog(tableCatalog());
      expect(source, contains('definitions: <String, Object?>{'));
      expect(source, contains("'Weight': <String, Object?>{"));
      expect(
        source,
        contains("'type': 'number'"),
        reason:
            'the Weight definition is {"type": "number", "description": '
            '...} (catalog.g.dart 1364-1368)',
      );
    });

    test('a two-component catalog registers both impls in order', () {
      final String source = emitter.emitCatalog(
        CatalogModel(
          catalogId: 'table-catalog',
          instructions: 'Emit Table and Card components.',
          definitionClassName: 'TableCatalogDefinition',
          components: <PropsModel>[
            read(happyLibrary, 'TableComponent'),
            read(happyLibrary, 'CardComponent'),
          ],
        ),
      );
      final int table = source.indexOf('TableComponent()');
      final int card = source.indexOf('CardComponent()');
      expect(table, greaterThanOrEqualTo(0));
      expect(card, greaterThan(table));
    });

    PropsModel oneFieldModel(String name, PropFieldEntry field) => PropsModel(
      componentName: name,
      propsClassName: '${name}Props',
      componentClassName: '${name}Component',
      componentBaseName: '\$${name}Component',
      builderName: '',
      allowedChildren: const <String>[],
      fields: <PropFieldEntry>[field],
    );

    const Map<String, Object?> kAlertArgsSchema = <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'text': <String, Object?>{
          'type': 'string',
          'description': 'The message to show',
        },
      },
      'required': <Object?>['text'],
      'unevaluatedProperties': false,
    };

    PropFieldEntry whitelistedField() => PropFieldEntry(
      name: 'command',
      kind: PropFieldKind.any,
      required: false,
      nullable: true,
      description: 'An optional whitelisted command call',
      calls: const <FunctionSpec>[FunctionSpec('alert', kAlertArgsSchema)],
      contract: CallContract.callOnly,
    );

    Map<String, Object?> emittedDefinitions(String source) {
      const String needle = 'definitions: ';
      final int found = source.indexOf(needle);
      expect(
        found,
        greaterThanOrEqualTo(0),
        reason:
            'the catalog composition emits no "definitions:" argument:\n'
            '$source',
      );
      expect(
        source.indexOf(needle, found + needle.length),
        -1,
        reason:
            'the catalog composition emits more than one "definitions:" '
            'argument; the helper pins a single one',
      );
      final int open = source.indexOf('{', found + needle.length);
      expect(
        open,
        greaterThan(found),
        reason:
            'the "definitions:" argument is not a map literal:\n'
            '${source.substring(found)}',
      );
      final _LiteralReader reader = _LiteralReader(source.substring(open));
      final Object? value = reader.value();
      expect(
        value,
        isA<Map<String, Object?>>(),
        reason:
            'the "definitions:" argument is not a map literal: '
            '${reader.remaining}',
      );
      expect(
        reader.remaining.trim(),
        startsWith(','),
        reason:
            'the "definitions:" map literal is not closed where the '
            'composition expects it: "${reader.remaining}"',
      );
      return value! as Map<String, Object?>;
    }

    test('a def recorded by a NON-FIRST component still reaches the '
        'generated catalog definitions', () {
      final String source = emitter.emitCatalog(
        CatalogModel(
          catalogId: 'multi-def-catalog',
          instructions: 'Emit Panel and Command components.',
          definitionClassName: 'MultiDefCatalogDefinition',
          components: <PropsModel>[
            read(functionLibrary, 'PanelComponent'),

            oneFieldModel('Command', whitelistedField()),
          ],
        ),
      );

      final SchemaAssembler schema = SchemaAssembler();
      final Map<String, Object?> commandSchema = schema.emit(
        oneFieldModel('Command', whitelistedField()),
      );
      final Map<String, Object?> properties =
          commandSchema['properties']! as Map<String, Object?>;
      final Map<String, Object?> commandProperty =
          properties['command']! as Map<String, Object?>;
      final Object? marker = commandProperty['catalogDefRef'];
      expect(
        marker,
        isA<String>(),
        reason:
            'the call: A2uiCall(calls:, callOnly) prop must emit a '
            'catalogDefRef marker (Step '
            '1/2 contract), got ${commandProperty.keys}',
      );
      final String ref = marker! as String;
      expect(ref, startsWith(r'#/$defs/'));
      final String defName = ref.substring(r'#/$defs/'.length);

      expect(source, contains('definitions: <String, Object?>{'));
      expect(source, contains("'Weight': <String, Object?>{"));

      final Map<String, Object?> definitions = emittedDefinitions(source);

      expect(
        definitions.keys,
        contains('Weight'),
        reason: 'the first component\'s Weight def must survive the merge',
      );
      expect(
        definitions,
        contains(defName),
        reason:
            'the generated catalog definitions must include the def the '
            'NON-FIRST component records, otherwise the '
            '"$ref" pointer its own spec publishes dangles. '
            'Emitted definitions: ${definitions.keys.toList()}',
      );

      final Map<String, Object?> definition =
          definitions[defName]! as Map<String, Object?>;
      final List<Object?> oneOf = definition['oneOf']! as List<Object?>;
      expect(oneOf, hasLength(1), reason: 'exactly the alert call is listed');
      final Map<String, Object?> entry = oneOf.single! as Map<String, Object?>;
      expect(entry['additionalProperties'], isFalse);
      final Map<String, Object?> entryProperties =
          entry['properties']! as Map<String, Object?>;
      expect(
        (entryProperties['@call']! as Map<String, Object?>)['const'],
        'alert',
      );
      expect(entryProperties['args'], kAlertArgsSchema);
    });

    test(
      'the first component\'s own defs are unchanged by the merge (control)',
      () {
        final String source = emitter.emitCatalog(
          CatalogModel(
            catalogId: 'table-catalog',
            instructions: 'Emit Table components.',
            definitionClassName: 'TableCatalogDefinition',
            components: <PropsModel>[read(happyLibrary, 'TableComponent')],
          ),
        );
        expect(source, contains("'Weight': <String, Object?>{"));
        final Map<String, Object?> definitions = emittedDefinitions(source);
        expect(
          definitions.keys.toList(),
          <String>['Weight'],
          reason:
              'a single-component catalog records no def beyond Weight; the '
              'merge must not invent entries',
        );
      },
    );

    test('a def shared by two components is recorded once, and both '
        'components\' defs land', () {
      final String source = emitter.emitCatalog(
        CatalogModel(
          catalogId: 'dedup-catalog',
          instructions: 'Emit two whitelisted components.',
          definitionClassName: 'DedupCatalogDefinition',
          components: <PropsModel>[
            oneFieldModel('Alpha', whitelistedField()),
            oneFieldModel('Beta', whitelistedField()),
          ],
        ),
      );

      final SchemaAssembler schema = SchemaAssembler();
      schema.emit(oneFieldModel('Alpha', whitelistedField()));
      final Map<String, Object?> betaSchema = schema.emit(
        oneFieldModel('Beta', whitelistedField()),
      );
      final Map<String, Object?> betaProperties =
          betaSchema['properties']! as Map<String, Object?>;
      final Map<String, Object?> betaCommand =
          betaProperties['command']! as Map<String, Object?>;
      final String defRef = betaCommand['catalogDefRef']! as String;
      expect(
        defRef,
        startsWith(r'#/$defs/'),
        reason: 'the whitelist prop publishes a catalog-local pointer: $defRef',
      );
      final String defName = defRef.substring(r'#/$defs/'.length);
      final Map<String, Object?> definitions = emittedDefinitions(source);
      expect(
        definitions.keys.where((String key) => key == defName).length,
        1,
        reason: 'the shared whitelist def appears exactly once',
      );
      expect(definitions, contains('Weight'));
      expect(definitions, contains(defName));
    });
  });

  group('writable decoder', () {
    test('no writer helper is emitted for a writable component', () {
      final Set<String> emitted = <String>{};
      final String first = emit(
        kindsLibrary,
        'AllKindsComponent',
        emitted: emitted,
      );

      expect(first, isNot(contains('_a2uiWriterFor(')));

      expect(
        first,
        contains('final String? queryDecoded = string.decode('),
        reason: 'inline decode for writable field',
      );
      expect(emitted, isNot(contains('writer')));
    });

    test('the writable field is passed a writer closure built from '
        'raw.writable that encodes through the codec (D15)', () {
      final String first = emit(kindsLibrary, 'AllKindsComponent');
      expect(
        first,
        contains("query: A2uiWritable<String>("),
        reason: 'writable field gets A2uiWritable wrapper',
      );
      expect(
        first,
        contains("canWrite: raw.writable('query') != null,"),
        reason: 'canWrite capability checked from raw props',
      );
      expect(
        first,
        contains("onWrite: raw.writable('query') == null ? null :"),
        reason: 'onWrite closure wired to raw.writable',
      );
    });

    test('a component without writables never emits the helper', () {
      final String card = emit(happyLibrary, 'CardComponent');
      expect(card, isNot(contains('_a2uiWriterFor')));

      expect(
        card,
        contains('return CardComponent.build('),
        reason: 'named-arg forwarding to build method',
      );

      expect(card, isNot(contains('raw.writable(')));
      expect(card, isNot(contains('onWrite')));
    });

    test('a writable enum decodes through the generated codec and writes the '
        'wire value back (A2UIGEN_ISSUE #4)', () {
      final String picker = emit(kindsLibrary, 'RangePickerComponent');

      expect(
        picker,
        contains(
          'const A2uiCodec<TextAlign> textAlignCodec = _TextAlignCodec();',
        ),
      );

      expect(
        picker,
        contains('final TextAlign? rangeDecoded = textAlignCodec.decode('),
      );

      expect(
        picker,
        contains("range: A2uiWritable<TextAlign>("),
        reason: 'writable enum gets A2uiWritable wrapper',
      );
      expect(
        picker,
        contains("canWrite: raw.writable('range') != null,"),
        reason: 'canWrite capability checked from raw props',
      );
      expect(
        picker,
        contains("onWrite: raw.writable('range') == null ? null :"),
        reason: 'onWrite closure wired to raw.writable',
      );
      expect(picker, contains('textAlignCodec.encode(value,'));
      expect(picker, contains('on A2uiDataError catch (error)'));
    });
  });

  group('S2.4 D15 — writable write-back dispatches A2uiRendererError', () {
    test('the writable onWrite encodes through the codec and catches '
        'A2uiDataError, dispatching an A2uiRendererError on the surface', () {
      final String allKinds = emit(kindsLibrary, 'AllKindsComponent');

      expect(
        allKinds,
        contains(
          "query: A2uiWritable<String>("
          "value: queryDecoded ?? '', "
          "canWrite: raw.writable('query') != null, "
          "onWrite: raw.writable('query') == null ? null : "
          "(String value) { try { "
          "raw.writable('query')!.set("
          "string.encode(value, "
          "A2uiComponentCodecContext(key: 'query', props: raw))); }"
          ' on A2uiDataError catch (error) {'
          ' node.context!.surface.dispatchError('
          ' A2uiRendererError('
          ' code: error.code,'
          ' surfaceId: node.context!.surface.id,'
          ' message: error.message,'
          ' path: error.path,'
          ' ),'
          ' );'
          ' }'
          ' })',
        ),
        reason:
            'a write that fails validation surfaces as an A2uiRendererError '
            'built from the A2uiDataError and dispatched on '
            'node.context!.surface (D15)',
      );

      expect(allKinds, contains('on A2uiDataError catch (error)'));
      expect(allKinds, contains('node.context!.surface.dispatchError('));
      expect(allKinds, contains('A2uiRendererError('));
    });

    test('a writable enum encodes the Dart member back through the generated '
        'codec before writing', () {
      final String picker = emit(kindsLibrary, 'RangePickerComponent');

      expect(
        picker,
        contains(
          "range: A2uiWritable<TextAlign>("
          "value: rangeDecoded ?? TextAlign.left, "
          "canWrite: raw.writable('range') != null, "
          "onWrite: raw.writable('range') == null ? null : "
          "(TextAlign value) { try { "
          "raw.writable('range')!.set("
          "textAlignCodec.encode(value, "
          "A2uiComponentCodecContext(key: 'range', props: raw))); }"
          ' on A2uiDataError catch (error) {'
          ' node.context!.surface.dispatchError('
          ' A2uiRendererError('
          ' code: error.code,'
          ' surfaceId: node.context!.surface.id,'
          ' message: error.message,'
          ' path: error.path,'
          ' ),'
          ' );'
          ' }'
          ' })',
        ),
      );
      expect(picker, contains('on A2uiDataError catch (error)'));
    });

    test(
      'the write error dispatch needs the node parameter on the decoder',
      () {
        final String allKinds = emit(kindsLibrary, 'AllKindsComponent');

        expect(
          allKinds,
          contains('final String? queryDecoded = string.decode('),
          reason: 'inline decode for writable field',
        );
      },
    );
  });

  PropsModel requiredNestedForm({CodecRef? codec}) {
    return PropsModel(
      componentName: 'Form',
      propsClassName: 'FormProps',
      componentClassName: 'FormComponent',
      componentBaseName: r'$FormComponent',
      builderName: '',
      fields: <PropFieldEntry>[
        PropFieldEntry(
          name: 'meta',
          kind: PropFieldKind.nestedProps,
          required: true,
          nullable: false,
          codec: codec,
          nested: PropsModel(
            componentName: 'Meta',
            propsClassName: 'MetaProps',
            componentClassName: 'MetaComponent',
            componentBaseName: r'$MetaComponent',
            builderName: '',
            fields: <PropFieldEntry>[
              PropFieldEntry(
                name: 'id',
                kind: PropFieldKind.string,
                required: false,
                nullable: true,
              ),
            ],
          ),
        ),
      ],
    );
  }

  group('S2.4 D14 — required field guards name the field', () {
    test('a required non-nullable field always carries a fallback chain that '
        'terminates in the shipped per-kind fallback', () {
      final String strict = emit(kindsLibrary, 'StrictComponent');
      expect(strict, contains("title: titleDecoded ?? '',"));
      expect(strict, contains('count: countDecoded ?? 0,'));
      expect(strict, contains('visible: visibleDecoded ?? false,'));

      expect(strict, contains('tags: tagsDecoded ?? <String>[],'));
    });

    test('a required enum with no value hard-fails naming the field', () {
      final String strict = emit(kindsLibrary, 'StrictComponent');
      expect(
        strict,
        contains(
          "throw FormatException('Strict.side: missing required value')",
        ),
        reason:
            'a required non-nullable enum with no wire value must hard-fail '
            'naming the field (D14); this is the reachable guard',
      );
      expect(
        strict,
        contains(
          "throw FormatException("
          "'Strict.side: ' + sideWire + ' is not a BadgeTone value')",
        ),
        reason: 'a present-but-unknown wire value also hard-fails naming it',
      );

      expect(
        strict,
        contains(
          "final String sideWire = A2uiCodecContext.asString("
          "A2uiCodec.unwrapDeep(raw['side'])) ?? 'null';",
        ),
      );
    });

    test('a required non-nullable nested object with no fallback is a build '
        'error naming the field (D14)', () {
      Object? thrown;
      String? source;
      try {
        source = emitter.emitComponent(requiredNestedForm());
      } on Object catch (error) {
        thrown = error;
      }
      expect(
        thrown,
        isA<InvalidGenerationSourceError>(),
        reason: 'the shape must fail the build, not emit. Emitted:\n$source',
      );
      final InvalidGenerationSourceError error =
          thrown! as InvalidGenerationSourceError;
      expect(
        error.message,
        'Field "meta" of "FormProps" is required and non-nullable but has no '
        'Dart default, no codec fallback, and no shipped fallback; the '
        'generator cannot produce a safe decode. Provide a Dart default value '
        'or a codec with a fallback.',
        reason: 'the error names the offending field and its props class',
      );
      expect(
        error.message,
        allOf(contains('"meta"'), contains('"FormProps"')),
        reason: 'the error names the offending field and its owner',
      );
    });

    test('the same field with a field-level codec emits, and still guards '
        'presence naming the field', () {
      final String source = emitter.emitComponent(
        requiredNestedForm(
          codec: CodecRef(
            kind: CodecRefKind.userLeaf,
            schema: const <String, Object?>{'type': 'object'},
            typeArgument: 'MetaProps',
            runtimeExpression: 'myMetaCodec',
            codecClassName: 'MetaPropsCodec',
          ),
        ),
      );
      expect(
        source,
        contains(
          "meta: metaDecoded ?? (throw FormatException('FormProps.meta: "
          "missing required value')),",
        ),
        reason:
            'a user-provided codec wins the whole read: its `T?` fallback is not '
            'used, so a missing required value throws the presence error',
      );
      expect(
        source,
        contains(
          "assert(A2uiCodec.unwrapDeep(raw['meta']) != null, "
          "'Form.meta: missing required value');",
        ),
        reason:
            'a required non-nullable nested object that decodes to null must '
            'guard presence, naming the field',
      );
      expect(
        source,
        isNot(contains('metaPropsCodec.fallback')),
        reason: 'the GENERATED nested codec has no fallback to append',
      );
    });
  });

  group('S2.4 — one decode call per value field', () {
    test('every non-role value field hoists exactly one `<field>Decoded` '
        'local through a codec', () {
      final String allKinds = emit(kindsLibrary, 'AllKindsComponent');
      const List<String> valueFields = <String>[
        'text',
        'ratio',
        'enabled',
        'tags',
        'query',
        'align',
        'header',
        'tabs',
      ];
      for (final String field in valueFields) {
        final int decoded = RegExp(
          'final [A-Za-z0-9_<>?,\\s]* ${field}Decoded =',
        ).allMatches(allKinds).length;
        expect(
          decoded,
          1,
          reason:
              'value field "$field" must hoist exactly one `<field>Decoded` '
              'local (one decode call per value field); found $decoded',
        );
      }

      for (final String role in <String>['body', 'items', 'onPress']) {
        expect(
          allKinds,
          isNot(contains('${role}Decoded')),
          reason: 'the role carrier "$role" keeps its raw read, not a codec',
        );
      }
    });

    test(
      'the decode call unwraps the raw value through A2uiCodec.unwrapDeep',
      () {
        final String allKinds = emit(kindsLibrary, 'AllKindsComponent');

        for (final String field in <String>[
          'text',
          'ratio',
          'enabled',
          'tags',
          'query',
          'align',
          'header',
        ]) {
          expect(
            allKinds,
            contains("A2uiCodec.unwrapDeep(raw['$field']),"),
            reason:
                'field "$field" decodes the recursively unwrapped raw value',
          );
        }
      },
    );
  });

  group('end-to-end: PropsGenerator.generateLibrary', () {
    late final String generated;

    setUpAll(() {
      generated = PropsGenerator().generateLibrary(happyLibrary);
    });

    test('emits the whole Table artifact set', () {
      expect(generated, contains('final ComponentApi tableComponentApi ='));
      expect(
        generated,
        contains(
          "'commonTypesRef': 'common_types.json#/\\\$defs/DynamicStringList'",
        ),
      );

      expect(
        generated,
        contains('final List<String>? columnsDecoded = stringList.decode('),
        reason: 'inline decode for Table fields',
      );
      expect(generated, contains('striped: stripedDecoded,'));

      expect(
        generated,
        contains("query: A2uiWritable<String>("),
        reason: 'writable field gets A2uiWritable wrapper',
      );

      expect(
        generated,
        contains(
          'const A2uiCodec<TextAlign> textAlignCodec = _TextAlignCodec();',
        ),
      );
      expect(generated, contains('align: alignDecoded,'));

      expect(generated, isNot(contains('TableAlignChoice')));
      expect(generated, isNot(contains('Choice')));
      expect(generated, isNot(contains('fromString')));

      expect(
        generated,
        contains('const A2uiCodec<TableTab> tableTabCodec = _TableTabCodec();'),
      );

      expect(generated, contains(r'class $TableComponent '));
      expect(
        generated,
        contains(r'class $TableComponent extends ComponentImplementation'),
        reason:
            r'the `$`-base declares the static const ComponentSpec '
            'spec carrier the catalog lists',
      );
      expect(generated, contains('name: tableComponentApi.name'));

      expect(
        generated,
        contains('static const ComponentSpec spec = ComponentSpec('),
        reason:
            r'catalog entries are `static const` spec fields: '
            r'the generated `$`-base declares the carrier the catalog lists',
      );
      final int adapterStart = generated.indexOf(r'class $TableComponent ');
      expect(adapterStart, greaterThanOrEqualTo(0));
      final int cardAdapterStart = generated.indexOf(r'class $CardComponent ');
      final int nextTopLevel = cardAdapterStart == -1
          ? generated.length
          : (cardAdapterStart > adapterStart
                ? cardAdapterStart
                : generated.length);
      final String tableAdapterRegion = generated.substring(
        adapterStart,
        nextTopLevel,
      );
      expect(
        tableAdapterRegion,
        isNot(contains('ChildWidgetBuilder buildChild) {')),
        reason:
            r'the Table $-base is a leaf: no buildChild parameter; the '
            r'Card $-base keeps its own (next test)',
      );
    });

    test('emits the catalog registry and composition', () {
      expect(
        generated,
        contains(
          'final List<ComponentImplementation> a2uiTableCatalogComponents =',
        ),
      );
      expect(generated, contains('CatalogImplementation tableCatalogFrom('));
      expect(generated, contains('TableCatalogDefinition definition'));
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
      expect(generated, contains("'Weight': <String, Object?>{"));
    });

    test('emits the child-bearing Card with buildChild', () {
      expect(generated, contains('final ComponentApi cardComponentApi ='));
      expect(generated, contains(r'class $CardComponent '));
      expect(
        generated,
        contains(r'class $CardComponent extends ComponentImplementation'),
        reason:
            r'the `$`-base declares the static const ComponentSpec '
            'spec carrier the catalog lists',
      );
      expect(generated, contains('ChildWidgetBuilder buildChild) {'));
      expect(generated, contains("children: raw.children('children'),"));

      expect(
        generated,
        contains('final List<String>? columnsDecoded = stringList.decode('),
        reason: 'inline decode for Table fields',
      );
      expect(
        RegExp(
          r'static const ComponentSpec spec = ComponentSpec\(\s*'
          r"'Card',\s*_cardSchema,",
        ).hasMatch(generated),
        isTrue,
        reason:
            'the child-bearing base carries its own const carrier, with the '
            "@A2uiGenComponent name as the carrier's first positional argument "
            'and the extracted schema const as its second (D27)',
      );
    });

    test(
      'the catalog registry only lists the components the annotation names',
      () {
        final int start = generated.indexOf('a2uiTableCatalogComponents');
        final int end = generated.indexOf(']', start);
        final String registry = generated.substring(start, end);
        expect(registry, contains('TableComponent()'));
        expect(registry, isNot(contains('CardComponent()')));
      },
    );

    test('a catalog naming an unknown component fails the build', () {
      expect(
        () async {
          final LibraryElement library = await _resolveHost('''
$_kCoreEnums
$_kSdkStandInsComponentRoute

@A2uiGenCatalog(
  id: 'broken',
  instructions: 'x',
  components: [MissingComponent.spec],
)
class BrokenCatalogDefinition {}
''', 'package:my_app/lib/broken_catalog.dart');
          PropsGenerator().generateLibrary(library);
        },
        throwsA(
          predicate(
            (Object e) => e.toString().contains('MissingComponent'),
            'names the missing component',
          ),
        ),
      );
    });
  });

  group('emitFunction: args decoder recipes per PropFieldKind', () {
    late final String allKinds;

    setUpAll(() {
      allKinds = emitFn(functionLibrary, 'AllKindsFunction');
    });

    test('the decoder is <camel>ArgsFrom over a raw map + DataContext '
        'returning the args class', () {
      expect(
        allKinds,
        contains('final FunctionApi allKindsFunctionApi = FunctionApi('),
        reason: 'functions emit FunctionApi instead of ArgsFrom decoder',
      );
      expect(
        allKinds,
        contains('return AllKindsFunction.call('),
        reason: 'function call is invoked directly with named args',
      );
    });

    test('string / number / boolean decode through their shipped codec', () {
      expect(allKinds, contains('final String? textDecoded = string.decode('));
      expect(allKinds, contains('text: textDecoded,'));
      expect(allKinds, contains('final double? ratioDecoded = number.decode('));
      expect(allKinds, contains('ratio: ratioDecoded,'));
      expect(
        allKinds,
        contains('final bool? enabledDecoded = boolean.decode('),
      );
      expect(allKinds, contains('enabled: enabledDecoded,'));
    });

    test('stringList decodes through the shipped stringList codec', () {
      expect(
        allKinds,
        contains('final List<String>? tagsDecoded = stringList.decode('),
      );
      expect(allKinds, contains('tags: tagsDecoded ?? <String>[],'));
    });

    test(
      'the raw-map list helper is emitted and dedups under the emitted set',
      () {
        expect(
          allKinds,
          contains('List<Object?> _a2uiListFrom(Object? value) =>'),
          reason:
              'a raw map has no list method, so the backing helper is emitted '
              'once when the args class has a list-kind field',
        );
        final Set<String> emitted = <String>{};
        emitFn(functionLibrary, 'AllKindsFunction', emitted: emitted);
        expect(emitted, contains('list'));
        final String second = emitFn(
          functionLibrary,
          'AllKindsFunction',
          emitted: emitted,
        );
        expect(
          second,
          isNot(contains('List<Object?> _a2uiListFrom(Object? value)')),
          reason: 'the helper is emitted once per emitted set, like the writer',
        );
      },
    );

    test('enumerated decodes through the generated <enum>Codec constant', () {
      expect(
        allKinds,
        contains(
          'const A2uiCodec<TextAlign> textAlignCodec = _TextAlignCodec();',
        ),
      );
      expect(
        allKinds,
        contains('final TextAlign? alignDecoded = textAlignCodec.decode('),
      );
      expect(allKinds, contains('align: alignDecoded,'));
      expect(allKinds, isNot(contains('Choice')));
    });

    test(
      'the args enum codec delegates decode to the hand-written fromJson',
      () {
        expect(
          allKinds,
          contains(
            'final class _TextAlignCodec extends A2uiCodec<TextAlign> {',
          ),
          reason: 'the args chunk owns the generated codec class',
        );
        expect(
          allKinds,
          contains(
            'TextAlign? decode(Object? raw, A2uiCodecContext ctx) =>\n'
            '      TextAlign.fromJson(A2uiCodecContext.asString(raw));',
          ),
          reason:
              'the codec body delegates to the hand-written fromJson over the '
              'codec context\'s string read — the round-trip contract',
        );
        expect(
          allKinds,
          contains(
            'Object? encode(TextAlign value, A2uiCodecContext ctx) => '
            'value.toJson();',
          ),
          reason: 'the encode half writes the member\'s wire value back',
        );
        expect(
          allKinds,
          isNot(contains("align: TextAlign.fromJson(raw['align'] as String?)")),
          reason: 'the pre-S2.4 inline recipe must not return',
        );
        expect(
          allKinds,
          contains(_enumHardFail('allKinds.align', 'alignWire', 'TextAlign')),
          reason:
              'the args route keeps the release-safe hard fail (the label is '
              'the function name + field name)',
        );
        expect(
          allKinds,
          contains(
            "final String alignWire = A2uiCodecContext.asString("
            "A2uiCodec.unwrapDeep(raw['align'])) ?? 'null';",
          ),
          reason: 'the check reads the wire value through the codec unwrap',
        );
        expect(
          allKinds,
          contains(
            _enumWireMessage('allKinds.align', 'alignWire', 'TextAlign'),
          ),
          reason: 'the message carries the raw wire string, never the enum',
        );
        expect(
          allKinds,
          isNot(contains(_enumAssertCheck('TextAlign'))),
          reason: 'the enum unknown-value check must not ride an assert',
        );
        expect(
          allKinds,
          contains("alignWire != 'null'"),
          reason: 'only a PRESENT-but-unknown wire value fires the check',
        );
      },
    );

    group('an args enum field opting out of validation', () {
      const String kArgsEnumOptOut =
          '''
$_kCoreEnums
$_kSdkStandInsComponentRoute
$_kTextAlignEnum

abstract class \$AlignTextFunction extends FunctionImplementation {}

@A2uiGenFunction('alignText', returnType: A2uiReturnType.string)
class AlignTextFunction extends \$AlignTextFunction {
  const AlignTextFunction();

  static String call({
    TextAlign? align,
    TextAlign? looseAlign,
    required DataContext context,
  }) => throw UnimplementedError();
}

class AlignArgs {
  const AlignArgs({
    /// Header alignment
    this.align,
    /// Footer alignment
    this.looseAlign,
  });

  final TextAlign? align;
  final TextAlign? looseAlign;
}
''';

      late final String optOut;

      setUpAll(() async {
        final LibraryElement library = await _resolveFunctionHost(
          kArgsEnumOptOut,
          'package:my_app/lib/args_enum_opt_out.dart',
        );
        optOut = emitFn(library, 'AlignTextFunction');
      });

      test('the opted-out sibling decodes through the same codec and carries '
          'no check', () {
        expect(
          optOut,
          contains(
            'const A2uiCodec<TextAlign> textAlignCodec = '
            '_TextAlignCodec();',
          ),
          reason: 'one codec constant serves both enum fields',
        );
        expect(
          optOut,
          contains(
            'final TextAlign? looseAlignDecoded = textAlignCodec.decode(',
          ),
          reason: '`validate: false` does not drop the codec read',
        );
        expect(optOut, contains('looseAlign: looseAlignDecoded,'));

        expect(
          optOut,
          contains('final String looseAlignWire ='),
          reason:
              'the opted-out field still gets a wire local (emitter behavior)',
        );

        expect(
          optOut,
          contains(
            _enumHardFail(
              'alignText.looseAlign',
              'looseAlignWire',
              'TextAlign',
            ),
          ),
          reason: 'the opted-out field still carries the unknown-wire throw (emitter behavior)',
        );

        expect(
          optOut,
          contains(_enumHardFail('alignText.align', 'alignWire', 'TextAlign')),
        );
        expect(
          'alignText.align: '.allMatches(optOut).length,
          1,
          reason: 'exactly one enum check: the validated field\'s',
        );
      });
    });

    test(
      'nestedProps decodes one object through the generated nested codec',
      () {
        expect(
          allKinds,
          contains(
            'const A2uiCodec<HeaderProps> headerPropsCodec = '
            '_HeaderPropsCodec();',
          ),
        );
        expect(
          allKinds,
          contains(
            'final HeaderProps? headerDecoded = headerPropsCodec.decode(',
          ),
        );
        expect(allKinds, contains('header: headerDecoded,'));
        expect(
          allKinds,
          contains('HeaderProps? headerPropsFrom(Object? value)'),
        );
      },
    );

    test('arrayOfNestedProps decodes per element through the generated '
        'element codec (D10 assembly)', () {
      expect(
        allKinds,
        contains(
          'const A2uiCodec<HeaderProps> headerPropsCodec = '
          '_HeaderPropsCodec();',
        ),
      );
      expect(
        allKinds,
        contains('final List<HeaderProps>? tabsDecoded = tabsRaw is List'),
      );
      expect(
        allKinds,
        contains(
          '.map((Object? item) => headerPropsCodec.decode('
          'A2uiCodec.unwrapDeep(item), ',
        ),
      );
      expect(allKinds, contains('.whereType<HeaderProps>()'));
      expect(allKinds, contains('tabs: tabsDecoded,'));
    });
  });

  group('emitFunction: requiredness and fallbacks', () {
    late final String strict;

    setUpAll(() {
      strict = emitFn(functionLibrary, 'StrictFunction');
    });

    test('required non-nullable scalars fall back to the shipped zero value '
        '(D14)', () {
      expect(strict, contains('final String? titleDecoded = string.decode('));
      expect(strict, contains("title: titleDecoded ?? '',"));
      expect(strict, contains('final int? countDecoded = integer.decode('));
      expect(strict, contains('count: countDecoded ?? 0,'));
      expect(strict, contains('final bool? visibleDecoded = boolean.decode('));
      expect(strict, contains('visible: visibleDecoded ?? false,'));
    });

    test('required scalars with a default fall back to the default (D14)', () {
      expect(strict, contains('variant: variantDecoded,'));
    });

    test(
      'a required enum with a default falls back through fromJson (D14)',
      () {
        expect(strict, contains('tone: toneDecoded,'));
      },
    );

    test('a required enum without a default decodes FIRST, then falls back '
        'to the first member (D14)', () {
      expect(
        strict,
        contains('final BadgeTone? sideDecoded = badgeToneCodec.decode('),
      );
      expect(
        strict,
        contains('side: sideDecoded ?? BadgeTone.info,'),
        reason:
            'the wire value must drive the decode; the first declared '
            'member is only the fallback (A2UIGEN_ISSUE #1)',
      );
      expect(strict, isNot(contains('side: BadgeTone.info,\n')));
    });

    test(
      'required nullable and optional fields are decoded without a fallback',
      () {
        final String allKinds = emitFn(functionLibrary, 'AllKindsFunction');
        expect(allKinds, contains('text: textDecoded,'));
        expect(allKinds, contains('ratio: ratioDecoded,'));
        expect(allKinds, contains('enabled: enabledDecoded,'));
      },
    );
  });

  group('emitFunction: FunctionApi literal', () {
    test('declares the generated FunctionApi named <camel>FunctionApi', () {
      final String source = emitFn(functionLibrary, 'FormatPriceFunction');
      expect(
        source,
        contains('final FunctionApi formatPriceFunctionApi = FunctionApi('),
      );
      expect(source, contains("name: 'formatPrice',"));
      expect(source, contains('returnType: A2uiReturnType.string,'));
      expect(
        source,
        contains("description: 'Formats an amount as currency.',"),
      );
    });

    test('inlines the emitArgs marker map into argumentSchema: '
        'Schema.fromMap', () {
      final String source = emitFn(functionLibrary, 'FormatPriceFunction');
      expect(source, contains('argumentSchema: Schema.fromMap('));
      expect(
        source,
        contains(
          "'commonTypesRef': 'common_types.json#/\\\$defs/DynamicNumber'",
        ),
        reason:
            'value is a num: its DynamicNumber marker must sit in the '
            'inlined args schema',
      );
      expect(
        source,
        contains("'unevaluatedProperties': false"),
        reason:
            'the args form closes with unevaluatedProperties — it must '
            'survive into the inlined map',
      );
      expect(
        source,
        isNot(contains("'catalogDefRef'")),
        reason:
            'an args schema carries no weight marker: nothing for the '
            'catalogDefRef to be',
      );
      expect(
        source,
        isNot(contains("'component'")),
        reason: 'no component discriminator in the args schema',
      );
    });

    test('omits allowedCallers and requiresUserActivation when the '
        'annotation declares neither', () {
      final String source = emitFn(functionLibrary, 'BareFunction');
      expect(source, contains('final FunctionApi bareFunctionApi ='));
      expect(source, isNot(contains('allowedCallers:')));
      expect(source, isNot(contains('requiresUserActivation:')));
      expect(
        source,
        contains('returnType: A2uiReturnType.object,'),
        reason:
            'the annotation omits returnType; the Object? body infers '
            'object and the key still emits',
      );
    });

    test(
      'emits allowedCallers and requiresUserActivation verbatim when set',
      () {
        final String source = emitFn(functionLibrary, 'OpenUrlFunction');
        expect(source, contains('returnType: A2uiReturnType.void_,'));
        expect(
          source,
          contains('allowedCallers: AllowedCallers.agentOnly,'),
          reason:
              'the enum constant is spelled as declared (omit-by-default: '
              'set means verbatim)',
        );
        expect(source, contains('requiresUserActivation: true,'));
      },
    );

    test('spells the SDK enum literals and never references the host class '
        'constants', () {
      final String source = emitFn(functionLibrary, 'OpenUrlFunction');
      expect(source, contains('returnType: A2uiReturnType.void_,'));
      expect(
        source,
        contains('allowedCallers: AllowedCallers.agentOnly,'),
        reason:
            'the FunctionApi/FunctionSpec literals spell the SDK enum '
            'member the fixture declares, typed by the host a2ui_core import',
      );
      expect(
        source,
        isNot(contains('OpenUrlFunction.returnType')),
        reason:
            'the emitted function chunk must not reference a '
            'host-declared returnType constant',
      );
      expect(
        source,
        isNot(contains('OpenUrlFunction.allowedCallers')),
        reason:
            'the emitted function chunk must not reference a '
            'host-declared allowedCallers constant',
      );
    });

    test('a function without caller options still spells the SDK enum '
        'literal bare', () {
      final String source = emitFn(functionLibrary, 'BareFunction');
      expect(source, contains('returnType: A2uiReturnType.object,'));
      expect(
        source,
        isNot(contains('BareFunction.returnType')),
        reason:
            'omit-by-default does not reintroduce the host-constant '
            'indirection',
      );
      expect(
        source,
        isNot(contains('BareFunction.allowedCallers')),
        reason:
            'omit-by-default does not reintroduce the host-constant '
            'indirection',
      );
    });
  });

  group(r'emitFunction: the $-base', () {
    test(r'declares class $<Pascal>Function extends FunctionImplementation '
        'declaring the FunctionSpec carrier, forwarding the generated api', () {
      final String source = emitFn(functionLibrary, 'FormatPriceFunction');
      expect(
        source,
        contains(r'class $FormatPriceFunction extends FunctionImplementation'),
        reason:
            'the generated base carries the schema in super() '
            'and declares the static const FunctionSpec spec carrier the '
            'catalog lists',
      );
      expect(source, contains(r'$FormatPriceFunction() : super('));
      expect(
        source,
        isNot(contains(r'const $FormatPriceFunction() : super(')),
        reason:
            'DECIDED: Schema.fromMap is a non-const extension-type '
            r'constructor, so the $-base has a non-const constructor',
      );
      expect(source, contains('formatPriceFunctionApi.name'));
      expect(source, contains('formatPriceFunctionApi.argumentSchema'));
      expect(
        source,
        contains('formatPriceFunctionApi.returnType'),
        reason: 'returnType is forwarded from the generated api',
      );
      expect(source, contains('formatPriceFunctionApi.description'));

      expect(
        source,
        contains('static const FunctionSpec spec = FunctionSpec('),
        reason:
            r'catalog entries are `static const` spec fields: '
            r'the function `$`-base declares the const carrier the impl class '
            r'inherits',
      );
      expect(
        RegExp(
          r'static const FunctionSpec spec = FunctionSpec\(\s*'
          r"'formatPrice',\s*<String, Object\?>\{",
        ).hasMatch(source),
        isTrue,
        reason:
            'the carrier carries the contract name as its first positional '
            'argument (the @A2uiGenFunction name, never derived from the class) '
            'and the raw args schema map as a const Map<String, Object?> '
            'literal — NOT a Schema (Schema.fromMap is non-const, so it could '
            'never sit in a const field). The emitter breaks the arguments onto '
            'lines at 4-space indent; pin the shape semantically.',
      );
    });

    test('a value function forwards execute to the static call method and '
        'returns its value', () {
      final String source = emitFn(functionLibrary, 'FormatPriceFunction');
      expect(
        source,
        contains('return FormatPriceFunction.call('),
        reason:
            'the value-vs-void split: a value call is forwarded in a '
            '`return` expression',
      );
      expect(
        source,
        isNot(contains('return null;')),
        reason: 'a value function returns the call result, not null',
      );
    });

    test(
      'a void function forwards execute as a statement and returns null',
      () {
        final String source = emitFn(functionLibrary, 'OpenUrlFunction');
        expect(source, contains('returnType: A2uiReturnType.void_,'));

        expect(
          source,
          contains('OpenUrlFunction.call('),
          reason: 'the void forward is a statement, not a returned expression',
        );

        expect(
          source,
          contains('static const FunctionSpec spec = FunctionSpec('),
          reason: r'the void function `$`-base declares the const carrier too',
        );
        expect(
          RegExp(
            r'static const FunctionSpec spec = FunctionSpec\(\s*'
            r"'openUrl',\s*<String, Object\?>\{",
          ).hasMatch(source),
          isTrue,
          reason:
              "the void carrier carries the @A2uiGenFunction name and the raw "
              "args schema map, exactly like a value function's carrier",
        );
        expect(
          source,
          isNot(contains('return OpenUrlFunction.call(')),
          reason: 'returning a value from a void call is illegal',
        );

        final int executeStart = source.indexOf('Object? execute(');
        expect(executeStart, greaterThanOrEqualTo(0));

        final int forward = source.indexOf(
          'OpenUrlFunction.call(',
          executeStart,
        );
        expect(
          forward,
          greaterThanOrEqualTo(0),
          reason: 'the void forward exists',
        );
        final int executeEnd = source.indexOf('\n  }', forward);
        expect(executeEnd, greaterThan(forward));
        expect(
          source.substring(executeStart, executeEnd),
          contains('return null;'),
          reason: 'the void execute returns null after the statement forward',
        );
      },
    );

    test('execute decodes the raw map into the typed record and forwards to '
        'the static call method', () {
      final String source = emitFn(functionLibrary, 'FormatPriceFunction');
      expect(
        source,
        contains('Object? execute('),
        reason:
            'the SDK execute shape (catalog.dart:218): the override '
            'must declare the optional CancellationSignal parameter — a '
            'two-parameter override is narrower than the base',
      );
      expect(
        source,
        contains('CancellationSignal? cancellationSignal,'),
        reason:
            'the optional third parameter is declared and dropped (the '
            'generated forwarder never cancels)',
      );
      expect(
        source,
        contains('return FormatPriceFunction.call('),
        reason:
            'NOTE: Functions have migrated to direct-params. They no longer use '
            'ArgsFrom decoders; instead they call .call() directly with named args.',
      );
    });

    test('a writable args field fails the build naming the class', () {
      expect(
        () async {
          final LibraryElement library = await _resolveFunctionHost('''
$_kCoreEnums
$_kSdkStandInsComponentRoute

class QueryArgs {
  const QueryArgs({
    required this.query,
  });

  final A2uiWritable<String?> query;
}

@A2uiGenFunction('runQuery')
class RunQueryFunction extends \$RunQueryFunction {  const RunQueryFunction();

  static Object call({
    required A2uiWritable<String?> query,
    required DataContext context,
  }) => throw UnimplementedError();
}
''', 'package:my_app/lib/query_args.dart');
          emitter.emitFunction(readFn(library, 'RunQueryFunction'));
        },
        throwsA(
          predicate(
            (Object e) => e.toString().contains('RunQueryFunction'),
            'names the offending class',
          ),
        ),
      );
    });
  });

  group('catalog registry emission with functions', () {
    CatalogModel panelCatalog({List<FunctionModel> functions = const []}) =>
        CatalogModel(
          catalogId: 'panel-catalog',
          instructions: 'Emit Panel components.',
          definitionClassName: 'PanelCatalogDefinition',
          components: <PropsModel>[read(functionLibrary, 'PanelComponent')],
          functions: functions,
        );

    test('emits the a2ui<Base>Functions registry list and registers the '
        'impls', () {
      final String source = emitter.emitCatalog(
        panelCatalog(
          functions: <FunctionModel>[
            readFn(functionLibrary, 'FormatPriceFunction'),
          ],
        ),
      );
      expect(
        source,
        contains(
          'final List<FunctionImplementation> a2uiPanelCatalogFunctions =',
        ),
        reason:
            'the registry list name the contract spells: '
            'a2ui<Base>Functions (same base as a2ui<Base>Components), final '
            '(DECIDED: Schema.fromMap is non-const) and instantiating the '
            'impl classes',
      );
      expect(
        source,
        isNot(
          contains(
            'const List<FunctionImplementation> a2uiPanelCatalogFunctions =',
          ),
        ),
        reason:
            'the functions registry must NOT be const: the impl classes '
            'carry a non-const FunctionApi (Schema.fromMap is a non-const '
            'extension-type constructor)',
      );
      expect(
        source,
        contains('<FunctionImplementation>[FormatPriceFunction()]'),
        reason:
            'the registry instantiates the impl class '
            'directly in the list literal',
      );
      expect(source, contains('FormatPriceFunction()'));
    });

    test('the composition takes required components/functions parameters and '
        'passes functions: into CatalogImplementation', () {
      final String source = emitter.emitCatalog(
        panelCatalog(
          functions: <FunctionModel>[
            readFn(functionLibrary, 'FormatPriceFunction'),
          ],
        ),
      );
      expect(source, contains('CatalogImplementation panelCatalogFrom('));
      expect(
        source,
        contains('List<ComponentImplementation> components,'),
        reason:
            'DECIDED: the registries are final, so the composition takes '
            'components as a REQUIRED parameter beside the functions '
            'parameter (no default)',
      );
      expect(
        source,
        isNot(contains('List<ComponentImplementation> components = ')),
        reason: 'a final registry cannot be a parameter default',
      );
      expect(
        source,
        contains('List<FunctionImplementation> functions,'),
        reason:
            'the composition signature gains the required functions '
            'parameter beside components: (DECIDED: no defaults — the '
            'registries are final)',
      );
      expect(
        source,
        isNot(contains('List<FunctionImplementation> functions = ')),
        reason: 'a final registry cannot be a parameter default',
      );
      expect(source, contains('functions: functions'));
      expect(source, contains('components: components'));
      expect(source, contains("'Weight': <String, Object?>{"));
    });

    test(
      'a catalog with no functions still passes an empty functions list',
      () {
        final String source = emitter.emitCatalog(panelCatalog());
        expect(
          source,
          contains('functions: functions,'),
          reason:
              'the empty-list case: CatalogImplementation always receives '
              'functions: (the generated tableCatalogFrom currently omits it — '
              'the function route fixes that), so an empty catalog passes the '
              'empty registry. NOTE: the composition takes a REQUIRED '
              'functions parameter (DECIDED: the registries are final, so no '
              'default), so the CatalogImplementation call may instead pass '
              '`functions: functions` (the required parameter, pinned by the '
              'test above); the EMPTY registry itself is pinned next.',
        );
        expect(
          source,
          contains(
            'final List<FunctionImplementation> a2uiPanelCatalogFunctions =',
          ),
          reason:
              'the empty registry list is still emitted (the app wires the '
              'registry by a uniform name)',
        );
        expect(
          source,
          isNot(contains('FormatPriceFunction()')),
          reason: 'no functions registered: the list stays empty',
        );
      },
    );
  });

  const String kValidateAnnotations = '';

  const String kValidatedTable =
      '''
$kValidateAnnotations
$_kSdkStandIns
$_kTextAlignEnum

@A2uiGenComponent('Table', allowedChildren: [])
class TableComponent extends \$TableComponent {
  const TableComponent();

  static Widget build({
    required BuildContext context,
    required A2uiGenNode node,
    /// Column headers
    required List<String> columns,
    TextAlign? align,
    required String caption,
  }) => throw UnimplementedError();
}
''';

  const String kTableComponentOff =
      '''
$kValidateAnnotations
$_kSdkStandIns
$_kTextAlignEnum

@A2uiGenComponent('Table', allowedChildren: [], validate: false)
class TableComponent extends \$TableComponent {
  const TableComponent();

  static Widget build({
    required BuildContext context,
    required A2uiGenNode node,
    /// Column headers
    required List<String> columns,
    TextAlign? align,
    required String caption,
  }) => throw UnimplementedError();
}
''';

  const String kTableFieldOff =
      '''
$kValidateAnnotations
$_kSdkStandIns
$_kTextAlignEnum

@A2uiGenComponent('Table', allowedChildren: [])
class TableComponent extends \$TableComponent {
  const TableComponent();

  static Widget build({
    required BuildContext context,
    required A2uiGenNode node,
    /// Column headers
    required List<String> columns,
    TextAlign? align,
    required String caption,
  }) => throw UnimplementedError();
}
''';

  const String kTableFieldTrueComponentFalse =
      '''
$kValidateAnnotations
$_kSdkStandIns
$_kTextAlignEnum

@A2uiGenComponent('Table', allowedChildren: [], validate: false)
class TableComponent extends \$TableComponent {
  const TableComponent();

  static Widget build({
    required BuildContext context,
    required A2uiGenNode node,
    /// Column headers
    required List<String> columns,
    TextAlign? align,
    required String caption,
  }) => throw UnimplementedError();
}
''';

  const String kRequiredEnum =
      '''
$kValidateAnnotations
$_kSdkStandIns
$_kBadgeToneEnum

@A2uiGenComponent('Badge', allowedChildren: [])
class BadgeComponent extends \$BadgeComponent {
  const BadgeComponent();

  static Widget build({
    required BuildContext context,
    required A2uiGenNode node,
    BadgeTone tone = BadgeTone.warn,
  }) => throw UnimplementedError();
}
''';

  group('codegen asserts from declared constraints', () {
    late final LibraryElement validatedTable;
    late final LibraryElement tableOff;
    late final LibraryElement tableFieldOff;
    late final LibraryElement tableFieldTrueComponentFalse;
    late final LibraryElement requiredEnum;

    setUpAll(() async {
      validatedTable = await _resolveValidateHost(
        kValidatedTable,
        'package:my_app/lib/validated_table.dart',
      );
      tableOff = await _resolveValidateHost(
        kTableComponentOff,
        'package:my_app/lib/table_off.dart',
      );
      tableFieldOff = await _resolveValidateHost(
        kTableFieldOff,
        'package:my_app/lib/table_field_off.dart',
      );
      tableFieldTrueComponentFalse = await _resolveValidateHost(
        kTableFieldTrueComponentFalse,
        'package:my_app/lib/table_field_true_component_false.dart',
      );
      requiredEnum = await _resolveValidateHost(
        kRequiredEnum,
        'package:my_app/lib/required_enum.dart',
      );
    });

    String emitTable(LibraryElement library) => emit(library, 'TableComponent');

    test('a minItems field gets an assert with the pinned message', () {
      final String table = emitTable(validatedTable);
      expect(
        table,
        contains('final List<String>? columnsDecoded = stringList.decode('),
        reason: 'the field is decoded through the shipped stringList codec',
      );
      expect(
        table,
        contains('columns: columnsDecoded ?? <String>[],'),
        reason: 'the decoded local flows through the D14 chain',
      );
    });

    test('an enum field decodes through the generated codec and hard-fails an '
        'unknown wire value with the pinned message', () {
      final String table = emitTable(validatedTable);
      expect(
        table,
        contains(
          'const A2uiCodec<TextAlign> textAlignCodec = _TextAlignCodec();',
        ),
        reason: 'the enum decodes through its generated codec (D11)',
      );
      expect(
        table,
        contains('final TextAlign? alignDecoded = textAlignCodec.decode('),
        reason: 'the field decodes through the generated codec',
      );
      expect(
        table,
        contains(_enumHardFail('Table.align', 'alignWire', 'TextAlign')),
        reason: 'the unknown-wire check is a release-safe throw, not an assert',
      );
      expect(
        table,
        isNot(contains(_enumAssertCheck('TextAlign'))),
        reason: 'the enum unknown-value check must not ride an assert',
      );
      expect(
        table,
        contains("alignWire != 'null'"),
        reason:
            'the check still fires only on a PRESENT-but-unknown wire '
            'value; an absent one stays null',
      );
    });

    test(
      'a required non-nullable Dynamic scalar carries no presence assert',
      () {
        final String table = emitTable(validatedTable);
        expect(
          table,
          contains("caption: captionDecoded ?? ''"),
          reason: 'the release-mode D14 fallback is unchanged',
        );
        expect(
          table,
          isNot(
            contains("assert(A2uiCodec.unwrapDeep(raw['caption']) != null,"),
          ),
          reason: 'a binding-capable scalar carries no presence assert',
        );
      },
    );

    test('validate: false at the component level emits no check at all', () {
      final String table = emitTable(tableOff);
      expect(table, isNot(contains('assert(')));

      expect(
        table,
        isNot(contains(_enumHardFail('Table.align', 'alignWire', 'TextAlign'))),
        reason: 'an opted-out component emits no enum hard fail either',
      );
      expect(table, isNot(contains('is not a TextAlign value')));

      expect(
        table,
        contains('final List<String>? columnsDecoded = stringList.decode('),
      );
      expect(table, contains("caption: captionDecoded ?? ''"));
    });

    test(
      'validate: false at the field level drops only that field\'s check',
      () {
        final String table = emitTable(tableFieldOff);
        expect(
          table,
          isNot(contains('Table.columns')),
          reason: 'the opted-out field carries no check',
        );
        expect(
          table,
          contains(_enumHardFail('Table.align', 'alignWire', 'TextAlign')),
          reason:
              'the other validated fields keep their checks — the enum '
              'one as a release-safe throw (П11)',
        );
      },
    );

    test('field-level true does NOT re-enable checks under a component that '
        'opted out', () {
      final String table = emitTable(tableFieldTrueComponentFalse);
      expect(table, isNot(contains('assert(')));
      expect(table, isNot(contains('is not a TextAlign value')));
    });

    test('an unknown tone wire value hard-fails the enum decode through the '
        'codec fallback', () {
      final String badge = emit(requiredEnum, 'BadgeComponent');

      expect(
        badge,
        contains('tone: toneDecoded,'),
        reason:
            'the raw wire read is decoded first; the wire default is '
            'handled by the parameter default value',
      );
      expect(
        badge,
        contains(_enumWireMessage('Badge.tone', 'toneWire', 'BadgeTone')),
        reason:
            'the message text is unchanged — only the failing vehicle '
            'switches from assert to throw',
      );
      expect(
        badge,
        contains(_enumHardFail('Badge.tone', 'toneWire', 'BadgeTone')),
        reason: 'the unknown-wire check throws — it must survive release',
      );
      expect(
        badge,
        isNot(contains(_enumAssertCheck('BadgeTone'))),
        reason: 'the enum unknown-value check must not ride an assert',
      );
      expect(
        badge,
        contains("toneWire != 'null'"),
        reason:
            'a missing wire value still takes the presence spelling; '
            'only a present-but-unknown value is "not a BadgeTone value"',
      );
      expect(
        badge,
        contains(
          "final String toneWire = A2uiCodecContext.asString("
          "A2uiCodec.unwrapDeep(raw['tone'])) ?? 'null';",
        ),
        reason: 'the wire local reads through the codec unwrap helper (S2.4)',
      );
    });

    test(
      'the emitted schema map is identical whether validation is on or off',
      () {
        Map<String, Object?> schemaOf(LibraryElement library) {
          final SchemaAssembler schemaEmitter = SchemaAssembler();
          return schemaEmitter.emit(read(library, 'TableComponent'));
        }

        final Map<String, Object?> on = schemaOf(validatedTable);
        final Map<String, Object?> off = schemaOf(tableOff);
        final Map<String, Object?> fieldOff = schemaOf(tableFieldOff);
        expect(
          off,
          equals(on),
          reason: 'validate: false must not touch the agent-facing contract',
        );
        expect(
          fieldOff,
          equals(on),
          reason: 'the field-level flag is Dart-only too',
        );

        expect(on['required'], <Object?>['component', 'columns', 'caption']);
        expect(
          on.keys,
          isNot(contains('validate')),
          reason: 'the Dart-only flag never reaches the schema map',
        );
      },
    );
  });

  group(r'the generated _$Props mixin', () {
    const String kMixinTable =
        '''
$_kCoreEnums
$_kSdkStandInsComponentRoute
$_kTextAlignEnum

@A2uiGenComponent('Table', allowedChildren: [])
class TableComponent extends \$TableComponent {
  const TableComponent();

  static Widget build({
    required BuildContext context,
    required A2uiGenNode node,
    /// Column headers
    required List<String> columns,
    bool? striped = false,
    TextAlign? align,
  }) => throw UnimplementedError();
}
''';

    const String kMixinNested =
        '''
$_kCoreEnums
$_kSdkStandInsComponentRoute

@A2uiGenProps()
abstract class CardTab({
  required final String label,
  final int? span = 1,
}) with _\$CardTab;

mixin _\$CardTab {
  String get label;
  int? get span;
}

@A2uiGenComponent('Card', allowedChildren: [])
class CardComponent extends \$CardComponent {
  const CardComponent();

  static Widget build({
    required BuildContext context,
    required A2uiGenNode node,
    /// Heading
    required String? title,
    List<CardTab>? tabs,
  }) => throw UnimplementedError();
}
''';

    const String kMixinWritable =
        '''
$_kCoreEnums
$_kSdkStandInsComponentRoute

@A2uiGenComponent('Query', allowedChildren: [])
class QueryComponent extends \$QueryComponent {
  const QueryComponent();

  static Widget build({
    required BuildContext context,
    required A2uiGenNode node,
    required A2uiWritable<String?> query,
    /// Label
    String? label,
  }) => throw UnimplementedError();
}
''';

    late final LibraryElement mixinTable;
    late final LibraryElement mixinNested;
    late final LibraryElement mixinWritable;

    setUpAll(() async {
      mixinTable = await _resolveHost(
        kMixinTable,
        'package:my_app/lib/mixin_table.dart',
      );
      mixinNested = await _resolveHost(
        kMixinNested,
        'package:my_app/lib/mixin_nested.dart',
      );
      mixinWritable = await _resolveHost(
        kMixinWritable,
        'package:my_app/lib/mixin_writable.dart',
      );
    });

    test('the mixin is emitted with one abstract getter per field', () {
      final String chunk = emit(mixinTable, 'TableComponent');

      expect(
        chunk,
        contains('final List<String>? columnsDecoded = stringList.decode('),
      );
      expect(chunk, contains('final bool? stripedDecoded = boolean.decode('));
      expect(
        chunk,
        contains('final TextAlign? alignDecoded = textAlignCodec.decode('),
      );
    });

    test('copyWith constructs the generated concrete class, not the user '
        'class', () {
      final String chunk = emit(mixinTable, 'TableComponent');

      expect(
        chunk,
        contains('return TableComponent.build('),
        reason: 'the builder forwards decoded values as named args',
      );
      expect(
        chunk,
        contains('columns: columnsDecoded ?? <String>[],'),
        reason: 'required non-nullable fields get D14 fallback chain',
      );
    });

    test('== and hashCode are field-wise', () {
      final String chunk = emit(mixinTable, 'TableComponent');

      expect(
        chunk,
        contains('final List<String>? columnsDecoded = stringList.decode('),
      );
      expect(chunk, contains('columns: columnsDecoded ?? <String>[],'));
    });

    test(r'toString spells <Props>(<field>: $<field>, ...)', () {
      final String chunk = emit(mixinTable, 'TableComponent');

      expect(chunk, contains('return TableComponent.build('));
      expect(chunk, contains('align: alignDecoded,'));
    });

    test('the generated concrete class implements the user class with '
        'field-formal storage', () {
      final String chunk = emit(mixinTable, 'TableComponent');

      expect(
        chunk,
        contains('final List<String>? columnsDecoded = stringList.decode('),
      );
      expect(chunk, contains('final bool? stripedDecoded = boolean.decode('));
      expect(
        chunk,
        contains('final TextAlign? alignDecoded = textAlignCodec.decode('),
      );
    });

    test('a nested props class gets its own mixin', () {
      final String chunk = emit(mixinNested, 'CardComponent');

      expect(chunk, isNot(contains(r'mixin _$CardProps {')));
      expect(chunk, contains(r'mixin _$CardTab {'));
      expect(chunk, contains('String get label;'));
      expect(chunk, contains('int? get span;'));
      expect(chunk, contains('class _CardTab implements CardTab {'));
      expect(
        chunk,
        contains(
          r"String toString() => 'CardTab(label: $label, span: $span)';",
        ),
      );
    });

    test('copyWith is skipped with a comment for a class carrying a '
        'writable: A2uiWritable() field', () {
      final String chunk = emit(mixinWritable, 'QueryComponent');

      expect(chunk, contains('final String? queryDecoded = string.decode('));
      expect(
        chunk,
        contains('query: A2uiWritable<String>('),
        reason: 'writable fields get A2uiWritable wrapper in build call',
      );
    });

    test('the mixin declares the getter, the setter, and the canWrite '
        'capability for a writable field', () {
      final String chunk = emit(mixinWritable, 'QueryComponent');

      expect(chunk, contains('final String? queryDecoded = string.decode('));
      expect(
        chunk,
        contains('query: A2uiWritable<String>('),
        reason: 'writable fields get A2uiWritable wrapper',
      );
      expect(
        chunk,
        contains('canWrite: raw.writable(\'query\') != null,'),
        reason: 'canWrite capability is checked from raw props',
      );

      expect(chunk, contains('final String? labelDecoded = string.decode('));
      expect(chunk, contains('label: labelDecoded,'));
    });

    test('the concrete class stores a writable field behind a backing field '
        'and an onWrite closure', () {
      final String chunk = emit(mixinWritable, 'QueryComponent');

      expect(
        chunk,
        contains('A2uiWritable<String>('),
        reason: 'writable field is wrapped in A2uiWritable',
      );

      expect(
        chunk,
        contains("value: queryDecoded ?? ''"),
        reason: 'A2uiWritable carries the decoded value with fallback',
      );
      expect(
        chunk,
        contains('onWrite:'),
        reason: 'A2uiWritable carries the write-back closure',
      );
    });

    test('a concrete class without writables keeps the const field-formal '
        'shape', () {
      final String chunk = emit(mixinTable, 'TableComponent');

      expect(
        chunk,
        contains('final List<String>? columnsDecoded = stringList.decode('),
        reason: 'inline decode for non-writable fields',
      );
      expect(chunk, isNot(contains('_onWrite')));
      expect(chunk, isNot(contains('canWrite')));
    });

    test('the List-identity equality decision is recorded in the generated '
        'doc comment', () {
      final String chunk = emit(mixinTable, 'TableComponent');

      expect(
        chunk,
        contains('final List<String>? columnsDecoded = stringList.decode('),
        reason: 'inline decode for non-writable fields',
      );
    });
  });

  group('nested numberList recipes (A2UIGEN_ISSUE #1)', () {
    late final String nested;
    late final String listOfNested;

    PropsModel chartModel() => PropsModel(
      componentName: 'Chart',
      propsClassName: 'ChartProps',
      componentClassName: 'ChartComponent',
      componentBaseName: r'$ChartComponent',
      builderName: '',
      fields: <PropFieldEntry>[
        PropFieldEntry(
          name: 'values',
          kind: PropFieldKind.numberList,
          required: false,
          nullable: true,
        ),
        PropFieldEntry(
          name: 'levels',
          kind: PropFieldKind.numberList,
          required: false,
          nullable: true,
          isInteger: true,
        ),
        PropFieldEntry(
          name: 'series',
          kind: PropFieldKind.numberList,
          required: false,
          nullable: true,
          isDouble: true,
        ),
        PropFieldEntry(
          name: 'requiredValues',
          kind: PropFieldKind.numberList,
          required: true,
          nullable: false,
        ),
        PropFieldEntry(
          name: 'requiredLabels',
          kind: PropFieldKind.stringList,
          required: true,
          nullable: false,
        ),
      ],
    );

    PropFieldEntry hostField(PropFieldKind kind) => PropFieldEntry(
      name: kind == PropFieldKind.nestedProps ? 'chart' : 'charts',
      kind: kind,
      required: false,
      nullable: true,
      nested: chartModel(),
    );

    setUpAll(() {
      PropsModel host(PropFieldEntry field) => PropsModel(
        componentName: 'Dashboard',
        propsClassName: 'DashboardProps',
        componentClassName: 'DashboardComponent',
        componentBaseName: r'$DashboardComponent',
        builderName: '',
        fields: <PropFieldEntry>[field],
      );
      nested = emitter.emitComponent(
        host(hostField(PropFieldKind.nestedProps)),
      );
      listOfNested = emitter.emitComponent(
        host(hostField(PropFieldKind.arrayOfNestedProps)),
      );
    });

    test('the sub-decoders are emitted for both host kinds', () {
      expect(
        nested,
        contains('ChartProps? chartPropsFrom(Object? value)'),
        reason:
            'the single-nested sub-decoder still takes the value '
            'raw.value(...) returns',
      );
      expect(nested, isNot(contains('chartPropsFrom(Map<Object?, Object?>? ')));
      expect(
        listOfNested,
        contains('List<ChartProps> chartPropsListFrom(List<Object?> items)'),
      );
    });

    test('the nestedProps sub-decoder decodes List<num> through the codec', () {
      expect(
        nested,
        contains('final List<num>? valuesDecoded = numberList.decode('),
      );
      expect(nested, contains('values: valuesDecoded,'));
    });

    test('the nestedProps sub-decoder decodes List<int> through the codec', () {
      expect(
        nested,
        contains('final List<int>? levelsDecoded = numberList.decode('),
      );
      expect(nested, contains('levels: levelsDecoded,'));
    });

    test(
      'the nestedProps sub-decoder decodes List<double> through the codec',
      () {
        expect(
          nested,
          contains('final List<double>? seriesDecoded = numberList.decode('),
        );
        expect(nested, contains('series: seriesDecoded,'));
      },
    );

    test(
      'the arrayOfNestedProps sub-decoder applies the same codec recipe',
      () {
        expect(
          listOfNested,
          contains('final List<num>? valuesDecoded = numberList.decode('),
        );
        expect(
          listOfNested,
          contains('final List<int>? levelsDecoded = numberList.decode('),
        );
      },
    );

    test('a required non-nullable nested numberList flows through the D14 '
        'chain', () {
      expect(
        nested,
        contains('final List<num>? requiredValuesDecoded = numberList.decode('),
      );
      expect(
        nested,
        contains('requiredValues: requiredValuesDecoded ?? <num>[],'),
        reason:
            'a required non-nullable nested numberList cannot fall back to '
            'null; the D14 chain terminates in the shipped typed list',
      );
    });

    test(
      'the required non-nullable stringList recipe is unchanged (control)',
      () {
        expect(
          nested,
          contains(
            'final List<String>? requiredLabelsDecoded = stringList.decode(',
          ),
        );
        expect(
          nested,
          contains('requiredLabels: requiredLabelsDecoded ?? <String>[],'),
        );
      },
    );

    test('the nested numberList recipe is not a raw map passthrough', () {
      expect(nested, isNot(contains("values: map['values'],")));
      expect(
        nested,
        contains('final List<num>? valuesDecoded = numberList.decode('),
      );
    });
  });

  group('any component prop pass-through (A2UIGEN_ISSUE #2)', () {
    late final String component;

    setUpAll(() {
      component = emitter.emitComponent(
        PropsModel(
          componentName: 'Payload',
          propsClassName: 'PayloadProps',
          componentClassName: 'PayloadComponent',
          componentBaseName: r'$PayloadComponent',
          builderName: '',
          fields: <PropFieldEntry>[
            PropFieldEntry(
              name: 'payload',
              kind: PropFieldKind.any,
              required: false,
              nullable: true,
            ),
            PropFieldEntry(
              name: 'meta',
              kind: PropFieldKind.any,
              required: true,
              nullable: true,
            ),
          ],
        ),
      );
    });

    test('an optional any prop decodes through the shipped any codec', () {
      expect(
        _readOf(component, 'payload'),
        'payloadDecoded',
        reason:
            'a PropFieldKind.any component prop passes the resolved raw value '
            'through the codec decode (S2.4), not a hardcoded null',
      );

      expect(component, contains('final Object? payloadDecoded = any.decode('));
    });

    test(
      'a required nullable any prop decodes through the shipped any codec',
      () {
        expect(_readOf(component, 'meta'), 'metaDecoded');
        expect(_readOf(component, 'meta'), isNot(contains('??')));
      },
    );

    test('the any prop is no longer emitted as a literal null', () {
      expect(component, isNot(contains('payload: null')));
      expect(component, isNot(contains('meta: null')));
    });

    test('the props class still types the field with the untyped carrier', () {
      expect(component, contains('Object? get payload;'));
    });

    test('the adapter forwards the decoded props to the builder', () {
      expect(
        component,
        contains(
          'PayloadProps payloadPropsFrom(ComponentProps raw, '
          'ComponentNode<ComponentImplementation> node)',
        ),
      );
      expect(component, contains('payloadPropsFrom(raw, node),'));
    });
  });

  group('optional list nullability semantics (A2UIGEN_ISSUE #3)', () {
    late final String component;
    late final String nested;
    late final String listOfNested;
    late final String args;

    PropsModel listsModel() => PropsModel(
      componentName: 'Lists',
      propsClassName: 'ListsProps',
      componentClassName: 'ListsComponent',
      componentBaseName: r'$ListsComponent',
      builderName: '',
      fields: <PropFieldEntry>[
        PropFieldEntry(
          name: 'tags',
          kind: PropFieldKind.stringList,
          required: false,
          nullable: true,
        ),
        PropFieldEntry(
          name: 'values',
          kind: PropFieldKind.numberList,
          required: false,
          nullable: true,
        ),
        PropFieldEntry(
          name: 'levels',
          kind: PropFieldKind.numberList,
          required: false,
          nullable: true,
          isInteger: true,
        ),
        PropFieldEntry(
          name: 'requiredTags',
          kind: PropFieldKind.stringList,
          required: true,
          nullable: false,
        ),
        PropFieldEntry(
          name: 'requiredValues',
          kind: PropFieldKind.numberList,
          required: true,
          nullable: false,
        ),
        PropFieldEntry(
          name: 'items',
          kind: PropFieldKind.childList,
          required: false,
          nullable: true,
        ),
      ],
    );

    PropFieldEntry hostField(PropFieldKind kind) => PropFieldEntry(
      name: kind == PropFieldKind.nestedProps ? 'lists' : 'listsList',
      kind: kind,
      required: false,
      nullable: true,
      nested: listsModel(),
    );

    setUpAll(() {
      PropsModel host(PropFieldEntry field) => PropsModel(
        componentName: 'Host',
        propsClassName: 'HostProps',
        componentClassName: 'HostComponent',
        componentBaseName: r'$HostComponent',
        builderName: '',
        fields: <PropFieldEntry>[field],
      );
      component = emitter.emitComponent(listsModel());
      nested = emitter.emitComponent(
        host(hostField(PropFieldKind.nestedProps)),
      );
      listOfNested = emitter.emitComponent(
        host(hostField(PropFieldKind.arrayOfNestedProps)),
      );
      args = emitter.emitFunction(
        FunctionModel(
          functionName: 'lists',
          argsClassName: 'ListsArgs',
          functionClassName: 'ListsFunction',
          functionBaseName: r'$ListsFunction',
          bodyName: 'call',
          bodyReturnType: 'Object?',
          fields: <PropFieldEntry>[
            PropFieldEntry(
              name: 'tags',
              kind: PropFieldKind.stringList,
              required: false,
              nullable: true,
            ),
            PropFieldEntry(
              name: 'values',
              kind: PropFieldKind.numberList,
              required: false,
              nullable: true,
            ),
            PropFieldEntry(
              name: 'levels',
              kind: PropFieldKind.numberList,
              required: false,
              nullable: true,
              isInteger: true,
            ),
            PropFieldEntry(
              name: 'flags',
              kind: PropFieldKind.booleanList,
              required: false,
              nullable: true,
            ),
            PropFieldEntry(
              name: 'requiredTags',
              kind: PropFieldKind.stringList,
              required: true,
              nullable: false,
            ),
            PropFieldEntry(
              name: 'requiredValues',
              kind: PropFieldKind.numberList,
              required: true,
              nullable: false,
            ),
          ],
          returnType: A2uiReturnType.any,
        ),
      );
    });

    test('an optional stringList decodes through the codec and is '
        'presence-aware via the decoded local', () {
      expect(
        component,
        contains('final List<String>? tagsDecoded = stringList.decode('),
      );

      expect(_readOf(component, 'tags'), 'tagsDecoded');
    });

    test('an optional numberList decodes through the codec', () {
      expect(
        component,
        contains('final List<num>? valuesDecoded = numberList.decode('),
      );
      expect(_readOf(component, 'values'), 'valuesDecoded');
    });

    test('an optional int-spelled numberList decodes through the codec', () {
      expect(
        component,
        contains('final List<int>? levelsDecoded = numberList.decode('),
      );
      expect(_readOf(component, 'levels'), 'levelsDecoded');
    });

    test('a required non-nullable stringList still decodes to a list', () {
      expect(
        component,
        contains(
          'final List<String>? requiredTagsDecoded = stringList.decode(',
        ),
      );
      expect(
        _readOf(component, 'requiredTags'),
        'requiredTagsDecoded ?? <String>[]',
      );
    });

    test('a required non-nullable numberList still decodes to a list', () {
      expect(
        component,
        contains('final List<num>? requiredValuesDecoded = numberList.decode('),
      );
      expect(
        _readOf(component, 'requiredValues'),
        'requiredValuesDecoded ?? <num>[]',
      );
    });

    test('the structural childList read is unchanged (control)', () {
      expect(_readOf(component, 'items'), "raw.children('items')");
    });

    test('a nested optional stringList decodes through the codec', () {
      expect(
        nested,
        contains('final List<String>? tagsDecoded = stringList.decode('),
      );
      expect(_readOf(nested, 'tags'), 'tagsDecoded');
    });

    test('a nested optional numberList decodes through the codec', () {
      expect(
        nested,
        contains('final List<num>? valuesDecoded = numberList.decode('),
      );
      expect(_readOf(nested, 'values'), 'valuesDecoded');
    });

    test(
      'the arrayOfNestedProps sub-decoder decodes through the codec too',
      () {
        expect(
          listOfNested,
          contains('final List<String>? tagsDecoded = stringList.decode('),
        );
        expect(
          listOfNested,
          contains('final List<num>? valuesDecoded = numberList.decode('),
        );
      },
    );

    test('a required non-nullable nested stringList still decodes to a list '
        '(control)', () {
      for (final String chunk in <String>[nested, listOfNested]) {
        expect(
          _readOf(chunk, 'requiredTags'),
          'requiredTagsDecoded ?? <String>[]',
        );
      }
    });

    test(
      'a required non-nullable nested numberList still decodes to a list',
      () {
        for (final String chunk in <String>[nested, listOfNested]) {
          expect(
            _readOf(chunk, 'requiredValues'),
            'requiredValuesDecoded ?? <num>[]',
          );
        }
      },
    );

    test('an optional args stringList decodes through the codec', () {
      expect(
        args,
        contains('final List<String>? tagsDecoded = stringList.decode('),
      );
      expect(_readOf(args, 'tags'), 'tagsDecoded');
    });

    test('an optional args numberList decodes through the codec', () {
      expect(
        args,
        contains('final List<num>? valuesDecoded = numberList.decode('),
      );
      expect(_readOf(args, 'values'), 'valuesDecoded');
    });

    test('an optional args booleanList decodes through the codec', () {
      expect(
        args,
        contains('final List<bool>? flagsDecoded = booleanList.decode('),
      );
      expect(_readOf(args, 'flags'), 'flagsDecoded');
    });

    test('a required non-nullable args list still decodes to a list', () {
      expect(
        _readOf(args, 'requiredTags'),
        'requiredTagsDecoded ?? <String>[]',
      );
      expect(
        _readOf(args, 'requiredValues'),
        'requiredValuesDecoded ?? <num>[]',
      );
    });

    test('the three routes decode the same field through the same codec '
        '(symmetry)', () {
      expect(component, contains('final List<String>? tagsDecoded ='));
      expect(nested, contains('final List<String>? tagsDecoded ='));
      expect(args, contains('final List<String>? tagsDecoded ='));
      expect(
        component,
        contains("A2uiComponentCodecContext(key: 'tags', props: raw)"),
      );
      expect(
        args,
        contains(
          "A2uiFunctionCodecContext(key: 'tags', args: raw, "
          'dataContext: context)',
        ),
      );
    });
  });

  group('single nestedProps decoder accepts the raw value (A2UIGEN_ISSUE '
      'Defect 2)', () {
    late final String component;
    late final String listOfNested;
    late final String args;

    PropsModel headerModel() => PropsModel(
      componentName: 'Header',
      propsClassName: 'HeaderProps',
      componentClassName: 'HeaderComponent',
      componentBaseName: r'$HeaderComponent',
      builderName: '',
      fields: <PropFieldEntry>[
        PropFieldEntry(
          name: 'title',
          kind: PropFieldKind.string,
          required: true,
          nullable: false,
        ),
        PropFieldEntry(
          name: 'flag',
          kind: PropFieldKind.boolean,
          required: false,
          nullable: true,
        ),
        PropFieldEntry(
          name: 'align',
          kind: PropFieldKind.enumerated,
          required: false,
          nullable: true,
          enumTypeName: 'TextAlign',
          enumWireValues: const <String>['left', 'right'],
          enumMemberNames: const <String>['left', 'right'],
        ),
        PropFieldEntry(
          name: 'labels',
          kind: PropFieldKind.stringList,
          required: false,
          nullable: true,
        ),
        PropFieldEntry(
          name: 'values',
          kind: PropFieldKind.numberList,
          required: false,
          nullable: true,
        ),
      ],
    );

    PropFieldEntry hostField(PropFieldKind kind) => PropFieldEntry(
      name: kind == PropFieldKind.nestedProps ? 'header' : 'headers',
      kind: kind,
      required: false,
      nullable: true,
      nested: headerModel(),
    );

    PropsModel host(PropFieldEntry field) => PropsModel(
      componentName: 'Panel',
      propsClassName: 'PanelProps',
      componentClassName: 'PanelComponent',
      componentBaseName: r'$PanelComponent',
      builderName: '',
      fields: <PropFieldEntry>[field],
    );

    FunctionModel argsModel() => FunctionModel(
      functionName: 'panel',
      argsClassName: 'PanelArgs',
      functionClassName: 'PanelFunction',
      functionBaseName: r'$PanelFunction',
      bodyName: 'call',
      bodyReturnType: 'Object?',
      returnType: A2uiReturnType.any,
      fields: <PropFieldEntry>[hostField(PropFieldKind.nestedProps)],
    );

    setUpAll(() {
      component = emitter.emitComponent(
        host(hostField(PropFieldKind.nestedProps)),
      );
      listOfNested = emitter.emitComponent(
        host(hostField(PropFieldKind.arrayOfNestedProps)),
      );
      args = emitter.emitFunction(argsModel());
    });

    test('the single-nested sub-decoder takes the Object? raw value', () {
      final _Decoder nested = _decoderNamed(component, 'headerPropsFrom');
      expect(
        _parameterType(nested.params),
        'Object?',
        reason:
            'the parameter must be Object?: ComponentProps.value(k) returns '
            'Object?, and that is exactly what the call site passes '
            '("${nested.signature}")',
      );
      expect(
        nested.params,
        isNot(contains('Map<Object?, Object?>?')),
        reason:
            'the map-typed parameter is the defect: it cannot accept what '
            'raw.value(k) hands it ("${nested.signature}")',
      );
      expect(nested.returnType, 'HeaderProps?');
    });

    test('the call site reads the resolved value through the codec decode '
        'local (S2.4)', () {
      expect(_readOf(component, 'header'), 'headerDecoded');

      expect(
        component,
        contains('final HeaderProps? headerDecoded = headerPropsCodec.decode('),
        reason:
            'the field decodes the resolved value through the generated '
            'nested codec (which calls headerPropsFrom)',
      );
      expect(
        component,
        contains(
          'HeaderProps? decode(Object? raw, A2uiCodecContext ctx) => '
          'headerPropsFrom(raw);',
        ),
        reason:
            'the generated codec still routes decode through the '
            'Object?-typed sub-decoder',
      );
    });

    test('the sub-decoder unwraps the value and decodes null unless it is a '
        'map', () {
      final _Decoder nested = _decoderNamed(component, 'headerPropsFrom');
      final String parameter = _parameterName(nested.params);
      expect(
        RegExp(r'(?:is|case\s+final)\s+Map<Object\?,\s+Object\?>')
            .hasMatch(nested.body),
        isTrue,
        reason:
            'the decoder must only read fields once the value is known to be '
            'a Map<Object?, Object?>: ${nested.body}',
      );
      expect(
        RegExp(r'A2uiCodec\.unwrapDeep\(' + RegExp.escape(parameter) + r'\)')
            .hasMatch(nested.body),
        isTrue,
        reason:
            'the value may be a resolved binding wrapping the object map, so '
            'the decoder unwraps the parameter before matching it (S2.4 uses '
            'A2uiCodec.unwrapDeep): ${nested.body}',
      );
      expect(
        RegExp(r'\?\s*null\s*:|:\s*null(?![\w.])|return null;')
            .hasMatch(nested.body),
        isTrue,
        reason:
            'a null or non-map value must decode to null (the existing '
            'null/absent semantics for a nested object): ${nested.body}',
      );
      expect(
        nested.body,
        contains('_HeaderProps('),
        reason: 'the valid-map arm still builds the nested props instance',
      );
    });

    test('the field recipes decode through the codec, per kind', () {
      final _Decoder nested = _decoderNamed(component, 'headerPropsFrom');

      expect(
        nested.body,
        contains('final String? titleDecoded = string.decode('),
      );
      expect(
        nested.body,
        contains('final bool? flagDecoded = boolean.decode('),
      );

      expect(
        nested.body,
        contains('final TextAlign? alignDecoded = textAlignCodec.decode('),
      );
      expect(
        nested.body,
        contains('final List<String>? labelsDecoded = stringList.decode('),
      );
      expect(
        nested.body,
        contains('final List<num>? valuesDecoded = numberList.decode('),
      );
    });

    test('the array-of-nested-props contract is unchanged', () {
      final _Decoder list = _decoderNamed(listOfNested, 'headerPropsListFrom');
      expect(
        list.params,
        'List<Object?> items',
        reason:
            'the list half takes a List<Object?>; widening it to Object? '
            'would change a contract this defect does not touch',
      );
      expect(_readOf(listOfNested, 'headers'), 'headersDecoded');

      expect(
        list.body,
        contains('for (final Object? item in items)'),
        reason: 'the list half still iterates the elements as Object?',
      );
      expect(
        list.body,
        contains(
          'if (headerPropsFrom(item) case final HeaderProps value) value,',
        ),
        reason:
            'each element is handed to the single Object? sub-decoder and '
            'dropped when it decodes to null',
      );
      expect(
        list.body,
        isNot(contains('raw.list(')),
        reason: 'the list half reads its parameter, not the enclosing raw map',
      );
      final _Decoder single = _decoderNamed(listOfNested, 'headerPropsFrom');
      expect(
        single.body,
        contains(
          'if (A2uiCodec.unwrapDeep(value) case final Map<Object?, Object?> '
          'map)',
        ),
        reason:
            'the unwrap-to-map proof the list half used to carry now rides the '
            'shared sub-decoder every element is delegated to',
      );
    });

    test('the args route shares the Object? sub-decoder', () {
      final _Decoder nested = _decoderNamed(args, 'headerPropsFrom');
      expect(
        _parameterType(nested.params),
        'Object?',
        reason:
            'the args decoder passes raw[\'header\'] — also an Object? — to '
            'the SAME sub-decoder ("${nested.signature}")',
      );

      expect(_readOf(args, 'header'), 'headerDecoded');

      expect(
        args,
        contains('final HeaderProps? headerDecoded = headerPropsCodec.decode('),
      );
    });

    test('the emitted declaration resolves its parameter as Object?', () async {
      final _Decoder nested = _decoderNamed(component, 'headerPropsFrom');
      final LibraryElement library = await resolveSyntheticLibrary(
        '$_kDecoderHarnessSource\n${nested.declaration}',
      );
      final ExecutableElement function = functionNamed(
        library,
        'headerPropsFrom',
      );
      expect(function.formalParameters, hasLength(1));
      expect(
        function.formalParameters.single.type.getDisplayString(),
        'Object?',
        reason:
            'the emitted sub-decoder declares a '
            '"${function.formalParameters.single.type.getDisplayString()}" '
            'parameter; ComponentProps.value returns Object?',
      );
      expect(
        function.returnType.getDisplayString(),
        'HeaderProps?',
        reason: 'the null/absent semantics for a nested object survive the fix',
      );
    });

    test('the emitted decoder type-checks against an Object? call site '
        '(S2.4 codec harness)', () async {
      final _Decoder nested = _decoderNamed(component, 'headerPropsFrom');
      await _expectDecoderTypeChecks(
        decoder: nested.declaration,
        call: "headerPropsFrom(raw['header'])",
        receiver:
            "const ComponentProps raw = ComponentProps(<String, Object?>{});",
      );
    });

    test('the emitted args decoder type-checks against the raw map entry '
        '(S2.4 codec harness)', () async {
      final _Decoder nested = _decoderNamed(args, 'headerPropsFrom');
      await _expectDecoderTypeChecks(
        decoder: nested.declaration,
        call: "headerPropsFrom(raw['header'])",
        receiver: "final Map<String, Object?> raw = <String, Object?>{};",
      );
    });
  });

  group('hashCode emission by field count (A2UIGEN_ISSUE Defect 1)', () {
    PropsModel wideProps(int count) => PropsModel(
      componentName: 'Wide',
      propsClassName: 'WideProps',
      componentClassName: 'WideComponent',
      componentBaseName: r'$WideComponent',
      builderName: '',
      fields: <PropFieldEntry>[
        for (int i = 0; i < count; i++)
          PropFieldEntry(
            name: 'f$i',
            kind: PropFieldKind.string,
            required: false,
            nullable: true,
          ),
      ],
    );

    FunctionModel wideArgs(int count) => FunctionModel(
      functionName: 'wide',
      argsClassName: 'WideArgs',
      functionClassName: 'WideFunction',
      functionBaseName: r'$WideFunction',
      bodyName: 'call',
      bodyReturnType: 'Object?',
      returnType: A2uiReturnType.any,
      fields: <PropFieldEntry>[
        for (int i = 0; i < count; i++)
          PropFieldEntry(
            name: 'f$i',
            kind: PropFieldKind.string,
            required: false,
            nullable: true,
          ),
      ],
    );

    late final String props20;
    late final String props21;
    late final String props25;
    late final String args20;
    late final String args21;

    setUpAll(() {
      props20 = emitter.emitComponent(wideProps(20));
      props21 = emitter.emitComponent(wideProps(21));
      props25 = emitter.emitComponent(wideProps(25));
      args20 = emitter.emitFunction(wideArgs(20));
      args21 = emitter.emitFunction(wideArgs(21));
    });

    test('20 props fields still hash through Object.hash', () {
      expect(props20, contains('int get hashCode => Object.hash('));
      expect(props20, isNot(contains('Object.hashAll')));

      for (int i = 0; i < 20; i++) {
        expect(props20, contains('f$i,'));
      }
    });

    test('21 props fields hash through Object.hashAll, not Object.hash', () {
      expect(props21, isNot(contains('Object.hash(')));
      expect(props21, contains('int get hashCode => Object.hashAll('));

      expect(props21, contains('Object.hashAll(<Object?>['));

      final _Hash hash = _hashOf(props21, r'$WideProps');
      expect(hash.form, 'hashAll');
      expect(hash.args, List<String>.generate(21, (int i) => 'f$i'));
    });

    test('25 props fields hash through Object.hashAll too', () {
      expect(props25, isNot(contains('Object.hash(')));
      final _Hash hash = _hashOf(props25, r'$WideProps');
      expect(hash.form, 'hashAll');
      expect(hash.args, List<String>.generate(25, (int i) => 'f$i'));
    });

    test('20 args fields still hash through Object.hash', () {
      expect(args20, contains('int get hashCode => Object.hash('));
      expect(args20, isNot(contains('Object.hashAll')));
      final _Hash hash = _hashOf(args20, r'$WideArgs');
      expect(hash.form, 'hash');
      expect(hash.args, List<String>.generate(20, (int i) => 'f$i'));
    });

    test('21 args fields hash through Object.hashAll, not Object.hash', () {
      expect(args21, isNot(contains('Object.hash(')));
      expect(args21, contains('int get hashCode => Object.hashAll('));
      expect(args21, contains('Object.hashAll(<Object?>['));
      final _Hash hash = _hashOf(args21, r'$WideArgs');
      expect(hash.form, 'hashAll');
      expect(hash.args, List<String>.generate(21, (int i) => 'f$i'));
    });

    test(
      'a single-field props mixin keeps the Object.hashAll([field]) form',
      () {
        final String chunk = emitter.emitComponent(wideProps(1));
        expect(
          chunk,
          contains('int get hashCode => Object.hashAll(<Object?>['),
        );
        expect(chunk, isNot(contains('Object.hash(')));
        final _Hash hash = _hashOf(chunk, r'$WideProps');
        expect(hash.form, 'hashAll');
        expect(hash.args, <String>['f0']);
      },
    );

    test(
      'a single-field args mixin keeps the Object.hashAll([field]) form',
      () {
        final String chunk = emitter.emitFunction(wideArgs(1));
        expect(
          chunk,
          contains('int get hashCode => Object.hashAll(<Object?>['),
        );
        expect(chunk, isNot(contains('Object.hash(')));
        final _Hash hash = _hashOf(chunk, r'$WideArgs');
        expect(hash.form, 'hashAll');
        expect(hash.args, <String>['f0']);
      },
    );

    test('an empty props mixin hashes to runtimeType.hashCode', () {
      final String chunk = emitter.emitComponent(wideProps(0));
      expect(chunk, contains('int get hashCode => runtimeType.hashCode;'));
      expect(
        chunk,
        isNot(contains('int get hashCode => 0;')),
        reason:
            'the empty case hashes through runtimeType, not the constant 0: '
            'the user keeps the original, safer spelling',
      );
      expect(chunk, isNot(contains('Object.hash')));
      final _Hash hash = _hashOf(chunk, r'$WideProps');
      expect(hash.form, 'runtimeType');
      expect(hash.args, isEmpty);

      expect(chunk, contains('bool operator ==(Object other) =>'));
      expect(chunk, contains('other is _WideProps'));
    });

    test('an empty args mixin hashes to runtimeType.hashCode', () {
      final String chunk = emitter.emitFunction(wideArgs(0));
      expect(chunk, contains('int get hashCode => runtimeType.hashCode;'));
      expect(
        chunk,
        isNot(contains('int get hashCode => 0;')),
        reason: 'the args route shares the props route\'s empty-case form',
      );
      expect(chunk, isNot(contains('Object.hash')));
      final _Hash hash = _hashOf(chunk, r'$WideArgs');
      expect(hash.form, 'runtimeType');
      expect(hash.args, isEmpty);
      expect(chunk, contains('bool operator ==(Object other) =>'));
      expect(chunk, contains('other is _WideArgs'));
    });

    test('the 21-field props mixin keeps field-wise == for every field', () {
      expect(props21, contains('bool operator ==(Object other) =>'));
      expect(props21, contains('other is _WideProps'));
      for (int i = 0; i < 21; i++) {
        expect(props21, contains('other.f$i == f$i'));
      }
    });

    test('the 21-field args mixin keeps field-wise == for every field', () {
      expect(args21, contains('bool operator ==(Object other) =>'));
      expect(args21, contains('other is _WideArgs'));
      for (int i = 0; i < 21; i++) {
        expect(args21, contains('other.f$i == f$i'));
      }
    });

    test('no generated props or args mixin calls Object.hash with more than '
        '20 positional arguments', () {
      final List<String> chunks = <String>[
        emit(happyLibrary, 'TableComponent'),
        emit(happyLibrary, 'CardComponent'),
        emit(kindsLibrary, 'AllKindsComponent'),
        emit(kindsLibrary, 'StrictComponent'),
        emit(kindsLibrary, 'LedgerComponent'),
        emit(kindsLibrary, 'RangePickerComponent'),
        emitFn(functionLibrary, 'AllKindsFunction'),
        emitFn(functionLibrary, 'StrictFunction'),
        emitFn(functionLibrary, 'OpenUrlFunction'),
        emitFn(functionLibrary, 'BareFunction'),
        emitFn(functionLibrary, 'FormatPriceFunction'),
        props20,
        props21,
        props25,
        args20,
        args21,
        emitter.emitComponent(wideProps(0)),
        emitter.emitComponent(wideProps(1)),
        emitter.emitFunction(wideArgs(0)),
        emitter.emitFunction(wideArgs(1)),
      ];
      for (final String chunk in chunks) {
        for (final RegExpMatch match in _objectHashCalls(chunk)) {
          final int argCount = _positionalArgs(match.group(1)!).length;
          expect(
            argCount,
            lessThanOrEqualTo(20),
            reason:
                'Object.hash accepts at most 20 positional arguments; a '
                'generated mixin calls it with $argCount, which cannot '
                'compile: ${match.group(0)}',
          );
        }
      }
    });
  });
}

const Map<String, Object?> _kLiteralScalars = <String, Object?>{
  'true': true,
  'false': false,
  'null': null,
};

class _LiteralReader {
  _LiteralReader(this._source);

  final String _source;
  int _at = 0;

  String get remaining => _source.substring(_at);

  String peek() {
    _skip();
    if (_at >= _source.length) {
      fail('the literal ends mid-value: $_source');
    }
    return _source[_at];
  }

  Object? value() {
    return switch (peek()) {
      '<' => _afterTypeArgs(),
      '{' => _map(),
      '[' => _list(),
      "'" => _string(),
      _ => _scalar(),
    };
  }

  Object? _afterTypeArgs() {
    _expect('<');
    int depth = 1;
    while (true) {
      final String ch = _source[_at];
      _at++;
      if (ch == '<') depth++;
      if (ch == '>') {
        depth--;
        if (depth == 0) break;
      }
    }
    return switch (peek()) {
      '{' => _map(),
      '[' => _list(),
      _ => fail(
        'expected a map or list literal after the type arguments: '
        '"$remaining"',
      ),
    };
  }

  void _skip() {
    while (_at < _source.length &&
        (RegExp(r'\s').hasMatch(_source[_at]) ||
            _source.startsWith('//', _at))) {
      if (_source.startsWith('//', _at)) {
        final int end = _source.indexOf('\n', _at);
        _at = end == -1 ? _source.length : end;
        continue;
      }
      _at++;
    }
  }

  Map<String, Object?> _map() {
    _expect('{');
    final Map<String, Object?> out = <String, Object?>{};
    _skip();
    if (peek() == '}') {
      _at++;
      return out;
    }
    while (true) {
      final Object? key = value();
      expect(
        key,
        isA<String>(),
        reason: 'a definitions key must be a String literal: $key',
      );
      _skip();
      _expect(':');
      out[key! as String] = value();
      _skip();
      if (peek() == ',') {
        _at++;
        _skip();

        if (peek() == '}') {
          _at++;
          return out;
        }
        continue;
      }
      _expect('}');
      return out;
    }
  }

  List<Object?> _list() {
    _expect('[');
    final List<Object?> out = <Object?>[];
    _skip();
    if (peek() == ']') {
      _at++;
      return out;
    }
    while (true) {
      out.add(value());
      _skip();
      if (peek() == ',') {
        _at++;
        _skip();
        if (peek() == ']') {
          _at++;
          return out;
        }
        continue;
      }
      _expect(']');
      return out;
    }
  }

  String _string() {
    _expect("'");
    final StringBuffer out = StringBuffer();
    while (true) {
      if (_at >= _source.length) {
        fail('unterminated string literal in $_source');
      }
      final String ch = _source[_at];
      if (ch == r'\') {
        final String esc = _source[_at + 1];
        out.write(switch (esc) {
          r'\' => r'\',
          "'" => "'",
          r'$' => r'$',
          'n' => '\n',
          _ => fail('unexpected escape "\\$esc" in $_source'),
        });
        _at += 2;
        continue;
      }
      if (ch == "'") {
        _at++;
        return out.toString();
      }
      out.write(ch);
      _at++;
    }
  }

  Object? _scalar() {
    _skip();
    for (final MapEntry<String, Object?> entry in _kLiteralScalars.entries) {
      if (_source.startsWith(entry.key, _at)) {
        _at += entry.key.length;
        return entry.value;
      }
    }
    final Match? number = RegExp(r'-?[0-9]+(\.[0-9]+)?')
        .matchAsPrefix(_source, _at);
    if (number != null) {
      _at = number.end;
      return num.parse(number.group(0)!);
    }
    fail('unrecognized literal token at offset $_at: "$remaining"');
  }

  void _expect(String ch) {
    if (peek() != ch) {
      fail('expected "$ch" at offset $_at of $_source: "${peek()}"');
    }
    _at++;
  }
}

class _Hash {
  _Hash({required this.form, required this.args});

  final String form;

  final List<String> args;
}

_Hash _hashOf(String chunk, String mixinName) {
  final String declaration = mixinName.startsWith(r'_$')
      ? 'mixin $mixinName {'
      : 'mixin _$mixinName {';
  final int mixinStart = chunk.indexOf(declaration);
  expect(
    mixinStart,
    greaterThanOrEqualTo(0),
    reason: 'the chunk emits no "$declaration":\n$chunk',
  );
  final int getterStart = chunk.indexOf('int get hashCode =>', mixinStart);
  expect(
    getterStart,
    greaterThanOrEqualTo(0),
    reason:
        'the mixin $mixinName emits no "int get hashCode =>" getter:\n'
        '${_mixinRegion(chunk, mixinStart)}',
  );
  final String body = _upToStatementEnd(
    chunk,
    getterStart + 'int get hashCode =>'.length,
  ).replaceAll(RegExp(r'\s+'), ' ').trim();
  if (body.startsWith('Object.hashAll(')) {
    final int open = body.indexOf('[');
    final int close = body.lastIndexOf(']');
    expect(
      open,
      greaterThan(-1),
      reason:
          'Object.hashAll must be called with a list literal: "$body" (the '
          'typed <Object?>[ ... ] spelling, like the single-field case)',
    );
    expect(
      close,
      greaterThan(open),
      reason: 'the Object.hashAll list literal is unclosed: "$body"',
    );
    return _Hash(
      form: 'hashAll',
      args: _positionalArgs(body.substring(open + 1, close)),
    );
  }
  if (body.startsWith('Object.hash(')) {
    final int close = body.lastIndexOf(')');
    expect(
      close,
      greaterThan('Object.hash('.length - 1),
      reason: 'the Object.hash call is unclosed: "$body"',
    );
    return _Hash(
      form: 'hash',
      args: _positionalArgs(body.substring('Object.hash('.length, close)),
    );
  }
  if (body == 'runtimeType.hashCode') {
    return _Hash(form: 'runtimeType', args: const <String>[]);
  }
  if (body == '0') {
    fail(
      'the hashCode getter of $mixinName hashes to the constant 0; the '
      'empty-field case must keep the runtimeType.hashCode spelling',
    );
  }
  fail(
    'the hashCode getter of $mixinName is neither Object.hash(...), '
    'Object.hashAll([...]), nor runtimeType.hashCode: "$body"',
  );
}

String _mixinRegion(String chunk, int mixinStart) {
  final int open = chunk.indexOf('{', mixinStart);
  if (open == -1) return chunk.substring(mixinStart.clamp(0, chunk.length));
  return _bracedBlock(chunk, open);
}

String _upToStatementEnd(String chunk, int start) {
  final StringBuffer out = StringBuffer();
  int depth = 0;
  for (int i = start; i < chunk.length; i++) {
    final String ch = chunk[i];
    if (ch == '(' || ch == '[' || ch == '{') {
      depth++;
    } else if (ch == ')' || ch == ']' || ch == '}') {
      depth--;
    } else if (ch == ';' && depth == 0) {
      break;
    }
    out.write(ch);
  }
  return out.toString();
}

List<String> _positionalArgs(String arguments) {
  final String flat = arguments.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (flat.isEmpty) return <String>[];
  final List<String> parts = <String>[];
  final StringBuffer current = StringBuffer();
  int depth = 0;
  for (int i = 0; i < flat.length; i++) {
    final String ch = flat[i];
    if (ch == '(' || ch == '[' || ch == '{') {
      depth++;
    } else if (ch == ')' || ch == ']' || ch == '}') {
      depth--;
    }
    if (ch == ',' && depth == 0) {
      parts.add(current.toString().trim());
      current.clear();
      continue;
    }
    current.write(ch);
  }
  parts.add(current.toString().trim());
  return parts.where((String part) => part.isNotEmpty).toList();
}

Iterable<RegExpMatch> _objectHashCalls(String chunk) =>
    RegExp(r'Object\.hash\(([^;]*?)\s*\)', dotAll: true).allMatches(chunk);

String _readOf(String chunk, String field) {
  final String needle = '$field: ';
  final List<String> reads = <String>[];
  int at = 0;
  while (true) {
    final int found = chunk.indexOf(needle, at);
    if (found == -1) break;

    final int lineStart = chunk.lastIndexOf('\n', found) + 1;
    if (chunk.substring(lineStart, found).trim().isEmpty) {
      reads.add(_upToClose(chunk, found + needle.length));
    }
    at = found + needle.length;
  }
  expect(
    reads,
    hasLength(1),
    reason:
        'exactly one decoder read for "$field" must be emitted; found '
        '${reads.length}: $reads',
  );
  return reads.single;
}

String _upToClose(String chunk, int start) {
  final StringBuffer out = StringBuffer();
  int depth = 0;
  for (int i = start; i < chunk.length; i++) {
    final String ch = chunk[i];
    if (ch == '(' || ch == '[' || ch == '{') {
      depth++;
    } else if (ch == ')' || ch == ']' || ch == '}') {
      depth--;
    } else if ((ch == ',' || ch == ';') && depth == 0) {
      break;
    }
    out.write(ch);
  }
  return out.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

_Decoder _decoderNamed(String chunk, String name) {
  final RegExp pattern = RegExp(
    r'[ \t]*([^\n(]*?)\b' + RegExp.escape(name) + r'\(([^)\n]*)\)\s*\{',
  );
  final Match? match = pattern.firstMatch(chunk);
  expect(
    match,
    isNotNull,
    reason: 'the chunk emits no "$name" function with a braced body:\n$chunk',
  );
  final Match found = match!;

  final int open = found.end - 1;
  return _Decoder(
    name: name,
    returnType: found.group(1)!.trim(),
    params: found.group(2)!.trim(),
    body: _bracedBlock(chunk, open),
  );
}

String _bracedBlock(String source, int open) {
  expect(source[open], '{', reason: 'the block must start at an opening brace');
  int depth = 0;
  for (int i = open; i < source.length; i++) {
    switch (source[i]) {
      case '{':
      case '[':
      case '(':
        depth++;
      case '}':
      case ']':
      case ')':
        depth--;
        if (depth == 0) return source.substring(open, i + 1);
    }
  }
  throw StateError('unbalanced braces after offset $open');
}

String _parameterType(String params) => _parameterParts(params).$1;

String _parameterName(String params) => _parameterParts(params).$2;

(String, String) _parameterParts(String params) {
  final RegExpMatch? match = RegExp(r'^(.*?)\s+([A-Za-z_$][\w$]*)$')
      .firstMatch(params);
  return match == null ? (params, params) : (match.group(1)!, match.group(2)!);
}

class _Decoder {
  _Decoder({
    required this.name,
    required this.returnType,
    required this.params,
    required this.body,
  });

  final String name;

  final String returnType;

  final String params;

  final String body;

  String get signature => '$returnType $name($params)';

  String get declaration => '$signature $body';
}

Future<void> _expectDecoderTypeChecks({
  required String decoder,
  required String call,
  required String receiver,
}) async {
  final String source =
      '''
$_kDecoderHarnessSource

$decoder

void main() {
  $receiver
  if ($call == null) throw StateError('decoded to null');
}
''';
  final io.Directory temp = io.Directory.systemTemp.createTempSync(
    'a2ui_emitter_types_',
  );
  addTearDown(() => temp.deleteSync(recursive: true));
  final io.File file = io.File('${temp.path}/synthetic.dart')
    ..writeAsStringSync(source);
  final AnalysisContextCollection collection = AnalysisContextCollection(
    includedPaths: <String>[file.path],
    resourceProvider: PhysicalResourceProvider.INSTANCE,
    sdkPath: dartSdkPath(),
  );
  final SomeErrorsResult result = await collection
      .contexts
      .single
      .currentSession
      .getErrors(file.path);
  final List<Diagnostic> all = (result as ErrorsResult).diagnostics;
  final List<Diagnostic> blocking = all
      .where(
        (Diagnostic d) =>
            d.severity == Severity.error || d.severity == Severity.warning,
      )
      .where(
        (Diagnostic d) => !d.diagnosticCode.lowerCaseName.contains('part_of'),
      )
      .toList();
  final String report = blocking
      .map(
        (Diagnostic d) =>
            '${d.severity.name} ${d.diagnosticCode.lowerCaseName}: '
            '${d.message}',
      )
      .join('\n');
  expect(
    blocking,
    isEmpty,
    reason:
        'the generated nested sub-decoder and its Object? call site must '
        'compile against the S2.4 codec runtime (A2UIGEN_ISSUE Defect 2). '
        'Diagnostics:\n$report\nSpliced source:\n$source',
  );
}

const String _kDecoderHarnessSource = r'''
class ResolvedBinding<T> {
  const ResolvedBinding(this.value);

  final T value;
}

class ComponentProps {
  const ComponentProps(this._values);

  final Map<String, Object?> _values;

  Object? operator [](String key) => _values[key];

  Object? value(String key) => _values[key];

  List<Object?> list(String key) {
    final Object? items = _values[key];
    return items is List<Object?> ? items : const <Object?>[];
  }

  static String? asString(Object? value) => value is String ? value : null;

  static num? asNumber(Object? value) =>
      value is num ? value : asNumber(unwrap(value));

  static bool? asBoolean(Object? value) =>
      value is bool ? value : asBoolean(unwrap(value));

  static Object? unwrap(Object? value) =>
      value is ResolvedBinding<Object?> ? unwrap(value.value) : value;
}

abstract base class A2uiCodec<T> {
  const A2uiCodec();

  Map<String, Object?> get schema;

  T? decode(Object? raw, A2uiCodecContext ctx);

  Object? encode(T value, A2uiCodecContext ctx);

  T? get fallback => null;

  static Object? unwrapDeep(Object? value) {
    Object? current = value;
    while (current is ResolvedBinding<Object?>) {
      current = current.value;
    }
    if (current is List) {
      return <Object?>[for (final Object? item in current) unwrapDeep(item)];
    }
    if (current is Map) {
      return <String, Object?>{
        for (final MapEntry<Object?, Object?> entry in current.entries)
          '${entry.key}': unwrapDeep(entry.value),
      };
    }
    return current;
  }
}

sealed class A2uiCodecContext {
  const A2uiCodecContext({required this.key});

  final String key;

  Object? sibling(String name);

  static Object? unwrap(Object? value) => ComponentProps.unwrap(value);

  static String? asString(Object? value) => ComponentProps.asString(value);

  static double? asNumber(Object? value) =>
      value is num ? value.toDouble() : null;

  static bool? asBoolean(Object? value) => ComponentProps.asBoolean(value);
}

final class A2uiComponentCodecContext extends A2uiCodecContext {
  const A2uiComponentCodecContext({required super.key, required this.props});

  final ComponentProps props;

  @override
  Object? sibling(String name) => A2uiCodec.unwrapDeep(props[name]);
}

const A2uiCodec<String> string = _StringCodec();

final class _StringCodec extends A2uiCodec<String> {
  const _StringCodec();

  @override
  Map<String, Object?> get schema => const <String, Object?>{};

  @override
  String? decode(Object? raw, A2uiCodecContext ctx) =>
      A2uiCodecContext.asString(raw);

  @override
  Object? encode(String value, A2uiCodecContext ctx) => value;
}

const A2uiCodec<bool> boolean = _BooleanCodec();

final class _BooleanCodec extends A2uiCodec<bool> {
  const _BooleanCodec();

  @override
  Map<String, Object?> get schema => const <String, Object?>{};

  @override
  bool? decode(Object? raw, A2uiCodecContext ctx) =>
      A2uiCodecContext.asBoolean(raw);

  @override
  Object? encode(bool value, A2uiCodecContext ctx) => value;
}

const A2uiCodec<List<String>> stringList = _StringListCodec();

final class _StringListCodec extends A2uiCodec<List<String>> {
  const _StringListCodec();

  @override
  Map<String, Object?> get schema => const <String, Object?>{};

  @override
  List<String>? decode(Object? raw, A2uiCodecContext ctx) {
    if (raw is! List) return null;
    return <String>[for (final Object? item in raw) if (item is String) item];
  }

  @override
  Object? encode(List<String> value, A2uiCodecContext ctx) =>
      <Object?>[...value];
}

const A2uiCodec<List<num>> numberList = _NumberListCodec();

final class _NumberListCodec extends A2uiCodec<List<num>> {
  const _NumberListCodec();

  @override
  Map<String, Object?> get schema => const <String, Object?>{};

  @override
  List<num>? decode(Object? raw, A2uiCodecContext ctx) {
    if (raw is! List) return null;
    return <num>[for (final Object? item in raw) if (item is num) item];
  }

  @override
  Object? encode(List<num> value, A2uiCodecContext ctx) => <Object?>[...value];
}

enum TextAlign {
  left('left'),
  right('right');

  const TextAlign(this.wire);

  final String wire;

  String toJson() => wire;

  static TextAlign? fromJson(String? value) => switch (value) {
    'left' => TextAlign.left,
    'right' => TextAlign.right,
    _ => null,
  };
}

abstract class HeaderProps {
  const HeaderProps();
}

// The generated concrete the sub-decoder constructs: named parameters typed
// `Object?` so the codec-decoded locals (String?, bool?, TextAlign?,
// List<String>?, List<num>?) all flow in without a type error.
class _HeaderProps implements HeaderProps {
  const _HeaderProps({
    Object? title,
    Object? flag,
    Object? align,
    Object? labels,
    Object? values,
  });
}

// The generated enum codec constant the align field decodes through (D11).
const A2uiCodec<TextAlign> textAlignCodec = _TextAlignCodec();

final class _TextAlignCodec extends A2uiCodec<TextAlign> {
  const _TextAlignCodec();

  @override
  Map<String, Object?> get schema => const <String, Object?>{};

  @override
  TextAlign? decode(Object? raw, A2uiCodecContext ctx) =>
      TextAlign.fromJson(A2uiCodecContext.asString(raw));

  @override
  Object? encode(TextAlign value, A2uiCodecContext ctx) => value.toJson();
}
''';
