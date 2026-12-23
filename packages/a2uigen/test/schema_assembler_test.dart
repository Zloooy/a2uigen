library;

import 'package:a2uigen/src/props_model.dart';
import 'package:a2uigen/src/props_reader.dart';
import 'package:a2uigen/src/schema_assembler.dart';
import 'package:a2uigen/src/common_schema.dart' show ScalarType;
import 'package:a2uigen_annotation/annotations.dart'
    show ActionContract, CallContract, FunctionSpec;
import 'package:analyzer/dart/element/element.dart';
import 'package:test/test.dart';
import 'package:source_gen/source_gen.dart';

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

const String kCarrierStandIn = '''
/// The action-role carrier: `@A2uiGenProp(action: A2uiAction(...))`.
class A2uiAction {
  const A2uiAction({this.contract, this.oneOf});

  final ActionContract? contract;
  final List<A2uiGenRef>? oneOf;
}

/// The call-role carrier: `@A2uiGenProp(call: A2uiCall(...))`.
class A2uiCall {
  const A2uiCall({this.calls, this.contract, this.oneOf});

  final List<FunctionSpec>? calls;
  final CallContract? contract;
  final List<A2uiGenRef>? oneOf;
}

/// A live reactive binding to a writable value of type [T]. A parameter typed
/// `A2uiWritable<T>` (or `A2uiWritable<T>?`) declares writable intent — there
/// is no `writable:` carrier any more.
class A2uiWritable<T> {
  const A2uiWritable({required this.value, this.canWrite = false});

  final T value;
  final bool canWrite;

  bool write(T newValue) => false;
}

/// The single-child carrier: `@A2uiGenProp(child: A2uiChild())`.
class A2uiChild {
  const A2uiChild();
}

/// The child-list carrier: `@A2uiGenProp(children: A2uiChildList(minItems: 1))`.
class A2uiChildList {
  const A2uiChildList({this.minItems});

  final int? minItems;
}
''';

const String kRemovedMarkerTombstoneStandIn = '''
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
  final ActionContract? contract;
  const A2uiGenAction({this.contract});
}
''';

const String _kStep2Annotations =
    '''
import 'package:a2uigen_annotation/src/codec.dart';

$a2uiActionContractStandIn
$a2uiCallContractStandIn
$kCarrierStandIn
$kRemovedMarkerTombstoneStandIn
/// The args-class marker. D20 removed its `anyOf:` key with no replacement: the
/// class-level branch list is not an annotation argument any more.
class A2uiGenProps {
  const A2uiGenProps();
}

/// An immutable, const-constructible JSON Schema node (the `variants:` list of
/// an action/call `@A2uiGenProp`). Mirrors the published sealed hierarchy.
sealed class A2uiSchema {
  const A2uiSchema();
  const factory A2uiSchema.ref(A2uiGenRef ref) = A2uiRefSchema;
  const factory A2uiSchema.functionCall(FunctionSpec spec) =
      A2uiFunctionCallSchema;
  const factory A2uiSchema.raw(Map<String, Object?> map) = A2uiRawSchema;
  const factory A2uiSchema.oneOf(List<A2uiSchema> alternatives) =
      A2uiOneOfSchema;
  const factory A2uiSchema.allOf(List<A2uiSchema> alternatives) =
      A2uiAllOfSchema;
  const factory A2uiSchema.anyOf(List<A2uiSchema> alternatives) =
      A2uiAnyOfSchema;
}

final class A2uiRefSchema extends A2uiSchema {
  const A2uiRefSchema(this.ref);
  final A2uiGenRef ref;
}

final class A2uiFunctionCallSchema extends A2uiSchema {
  const A2uiFunctionCallSchema(this.spec);
  final FunctionSpec spec;
}

final class A2uiRawSchema extends A2uiSchema {
  const A2uiRawSchema(this.map);
  final Map<String, Object?> map;
}

final class A2uiOneOfSchema extends A2uiSchema {
  const A2uiOneOfSchema(this.alternatives);
  final List<A2uiSchema> alternatives;
}

final class A2uiAllOfSchema extends A2uiSchema {
  const A2uiAllOfSchema(this.alternatives);
  final List<A2uiSchema> alternatives;
}

final class A2uiAnyOfSchema extends A2uiSchema {
  const A2uiAnyOfSchema(this.alternatives);
  final List<A2uiSchema> alternatives;
}

class A2uiGenProp {
  final bool? validate;
  final A2uiCodec? codec;
  final ActionContract? actionContract;
  final CallContract? callContract;
  final Object? variants;
  final int? minItems;
  const A2uiGenProp({
    this.validate,
    this.codec,
  })  : actionContract = null,
        callContract = null,
        variants = null,
        minItems = null;

  const A2uiGenProp.action({
    this.validate,
    this.codec,
    ActionContract? contract,
    this.variants,
  })  : actionContract = contract,
        callContract = null,
        minItems = null;

  const A2uiGenProp.call({
    this.validate,
    this.codec,
    CallContract? contract,
    this.variants,
  })  : actionContract = null,
        callContract = contract,
        minItems = null;

  const A2uiGenProp.child({
    this.validate,
    this.codec,
  })  : actionContract = null,
        callContract = null,
        variants = null,
        minItems = null;

  const A2uiGenProp.children({
    this.validate,
    this.codec,
    this.minItems,
  })  : actionContract = null,
        callContract = null,
        variants = null;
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
    'common_types.json#/\\\$defs/DataBinding',
  );
  static const A2uiGenRef functionCall = A2uiGenRef.def(
    'common_types.json#/\\\$defs/FunctionCall',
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

const String kA2uiCodecCanonicalUri =
    'package:a2uigen_annotation/src/codec.dart';

const String _kCodecStandIn = '''
abstract base class A2uiCodec<T> {
  const A2uiCodec();

  Map<String, Object?> get schema;
}
''';

final String _kStep2AnnotationsAstRoute = _kStep2Annotations.replaceFirst(
  '  const A2uiGenProp({',
  '  A2uiGenProp({',
);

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
export 'src/codec.dart' show A2uiCodec;
''';

Future<LibraryElement> _resolveHost(
  String hostSource,
  String hostUri, {
  bool astRoute = false,
}) {
  return resolveSyntheticLibraryWith(
    <SyntheticFile>[
      SyntheticFile(
        kA2uiAnnotationCanonicalUri,
        astRoute ? _kStep2AnnotationsAstRoute : _kStep2Annotations,
      ),
      const SyntheticFile(
        kA2uiGenNodeCanonicalUri,
        kCanonicalA2uiGenNodeStandIn,
      ),
      const SyntheticFile(
        'package:a2uigen_annotation/a2uigen_annotation.dart',
        _kStep2Barrel,
      ),
      const SyntheticFile(kA2uiCodecCanonicalUri, _kCodecStandIn),
      const SyntheticFile(kA2uiCoreUri, kA2uiCoreRefStandIns),
      SyntheticFile(hostUri, hostSource, importsCanonicalAnnotations: true),
    ],
    entryUri: hostUri,
    fullyResolveAllFiles: true,
  );
}

Future<LibraryElement> _resolveArgsHost(
  String hostSource,
  String hostUri, {
  List<SyntheticFile> extraFiles = const <SyntheticFile>[],
  bool astRoute = false,
}) {
  return resolveSyntheticLibraryWith(
    <SyntheticFile>[
      SyntheticFile(
        kA2uiAnnotationCanonicalUri,
        astRoute ? _kStep2AnnotationsAstRoute : _kStep2Annotations,
      ),
      const SyntheticFile(
        kA2uiGenNodeCanonicalUri,
        kCanonicalA2uiGenNodeStandIn,
      ),
      const SyntheticFile(
        'package:a2uigen_annotation/a2uigen_annotation.dart',
        _kStep2Barrel,
      ),
      const SyntheticFile(kA2uiCodecCanonicalUri, _kCodecStandIn),
      SyntheticFile(
        kA2uiCoreUri,
        astRoute
            ? '$kA2uiCoreRefStandIns\n$a2uiBaseStandIns\n$kA2uiCoreObjectCarrierStandIn'
            : '$kA2uiCoreRefStandIns\n$kA2uiCoreObjectCarrierStandIn',
      ),
      ...extraFiles,
      SyntheticFile(hostUri, hostSource, importsCanonicalAnnotations: true),
    ],
    entryUri: hostUri,
    fullyResolveAllFiles: true,
  );
}

const String _kSdkStandIns =
    '''
import 'package:a2ui_core/a2ui_core.dart';

class BuildContext {}

class Widget {}

class ChildWidgetBuilder {}

/// The plain-named context type the `@A2uiGenFunction` class's `call` method's
/// second positional parameter must be — recognized by *declared name*
/// (structural, like `A2uiGenNodeRef`).
class DataContext {}

/// The `a2ui_core` validator result (`catalog.dart`) — the reader's
/// `_returnTypeAccepts` recognizes it by *declared name* (structural, like
/// `DataContext`), so a `call` declaring `returnType:
/// A2uiFunctionReturn.validationResult()` must return a type named
/// `ValidationResult`. Used by the `length` fixture and the
/// validator goldens.
class ValidationResult {
  final bool valid;
  const ValidationResult(this.valid);
}

$a2uiBaseStandIns

abstract class \$TextComponent extends ComponentImplementation {}
abstract class \$ColumnComponent extends ComponentImplementation {}
abstract class \$CheckBoxComponent extends ComponentImplementation {}
abstract class \$ScalarComponent extends ComponentImplementation {}
abstract class \$WritableComponent extends ComponentImplementation {}
abstract class \$EnumComponent extends ComponentImplementation {}
abstract class \$RefComponent extends ComponentImplementation {}
abstract class \$EventActionComponent extends ComponentImplementation {}
abstract class \$NestedComponent extends ComponentImplementation {}
abstract class \$BindableTrueComponent extends ComponentImplementation {}
abstract class \$BindableFalseComponent extends ComponentImplementation {}
abstract class \$DefaultsComponent extends ComponentImplementation {}

abstract class \$StructuralFunction extends FunctionImplementation {}
abstract class \$NoRequiredFunction extends FunctionImplementation {}
abstract class \$LengthFunction extends FunctionImplementation {}
abstract class \$PassthroughFunction extends FunctionImplementation {}
abstract class \$GreetFunction extends FunctionImplementation {}
abstract class \$ShoutFunction extends FunctionImplementation {}
abstract class \$MultiCommandComponent extends ComponentImplementation {}
abstract class \$SwappedCommandComponent extends ComponentImplementation {}
abstract class \$PairCommandComponent extends ComponentImplementation {}
abstract class \$SingleCommandComponent extends ComponentImplementation {}
abstract class \$FormCommandComponent extends ComponentImplementation {}
abstract class \$MixedAxisComponent extends ComponentImplementation {}

abstract class \$CommandComponent extends ComponentImplementation {}
abstract class \$PlainCommandComponent extends ComponentImplementation {}

/// The `\$`-base shells the Step 3 aliased-spec fixture's components extend.
abstract class \$AliasedCommandComponent extends ComponentImplementation {}
abstract class \$ChainedCommandComponent extends ComponentImplementation {}
abstract class \$AstWhitelistComponent extends ComponentImplementation {}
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

const String _kTextVariantEnum = '''
enum TextVariant {
  caption('caption'),
  body('body');

  const TextVariant(this.wire);
  final String wire;

  String toJson() => wire;

  static TextVariant? fromJson(String? value) => switch (value) {
    'caption' => TextVariant.caption,
    'body' => TextVariant.body,
    _ => null,
  };
}
''';

const String _kMainAxisAlignmentEnum = '''
enum MainAxisAlignment {
  start('start'),
  center('center'),
  end('end'),
  spaceBetween('spaceBetween'),
  spaceAround('spaceAround'),
  spaceEvenly('spaceEvenly'),
  stretch('stretch');

  const MainAxisAlignment(this.wire);
  final String wire;

  String toJson() => wire;

  static MainAxisAlignment? fromJson(String? value) => switch (value) {
    'start' => MainAxisAlignment.start,
    'center' => MainAxisAlignment.center,
    'end' => MainAxisAlignment.end,
    'spaceBetween' => MainAxisAlignment.spaceBetween,
    'spaceAround' => MainAxisAlignment.spaceAround,
    'spaceEvenly' => MainAxisAlignment.spaceEvenly,
    'stretch' => MainAxisAlignment.stretch,
    _ => null,
  };
}
''';

const String _kCrossAxisAlignmentEnum = '''
enum CrossAxisAlignment {
  center('center'),
  end('end'),
  start('start'),
  stretch('stretch');

  const CrossAxisAlignment(this.wire);
  final String wire;

  String toJson() => wire;

  static CrossAxisAlignment? fromJson(String? value) => switch (value) {
    'center' => CrossAxisAlignment.center,
    'end' => CrossAxisAlignment.end,
    'start' => CrossAxisAlignment.start,
    'stretch' => CrossAxisAlignment.stretch,
    _ => null,
  };
}
''';

const String _kFiveEnum = '''
enum FiveChoice {
  a('a'),
  b('b'),
  c('c'),
  d('d'),
  e('e');

  const FiveChoice(this.wire);
  final String wire;

  String toJson() => wire;

  static FiveChoice? fromJson(String? value) => switch (value) {
    'a' => FiveChoice.a,
    'b' => FiveChoice.b,
    'c' => FiveChoice.c,
    'd' => FiveChoice.d,
    'e' => FiveChoice.e,
    _ => null,
  };
}
''';

const String _kTextSource =
    '''
$_kCoreEnums
$_kSdkStandIns
$_kTextVariantEnum
@A2uiGenComponent('Text', allowedChildren: [])
class TextComponent extends \$TextComponent {
  const TextComponent();

  static Widget build({
      /// The text content to display. While simple Markdown formatting is supported (i.e. without HTML, images, or links), utilizing dedicated UI components is generally preferred for a richer and more structured presentation.
    @A2uiGenProp()
    required String? text,
      /// A hint for the base text style.
    TextVariant? variant = TextVariant.body,
    required BuildContext context,
    required A2uiGenNode node,
  }) =>
      throw UnimplementedError();
}
''';

const String _kColumnSource =
    '''
$_kCoreEnums
$_kSdkStandIns
$_kMainAxisAlignmentEnum
$_kCrossAxisAlignmentEnum
@A2uiGenComponent(
  'Column',
  description:
      'A layout component that arranges its children vertically. To create a grid layout, nest Rows within this Column.',
)
class ColumnComponent extends \$ColumnComponent {
  const ColumnComponent();

  static Widget build({
      /// Defines the children. Use an array of strings for a fixed set of children, or a template object to generate children from a data list. Children cannot be defined inline, they must be referred to by ID.
    @A2uiGenProp.children()
    required List<A2uiGenNodeRef>? children,
      /// Defines the arrangement of children along the main axis (vertically). Use 'spaceBetween' to push items to the edges (e.g. header at top, footer at bottom), or 'start'/'end'/'center' to pack them together.
    MainAxisAlignment? justify = MainAxisAlignment.start,
      /// Defines the alignment of children along the cross axis (horizontally). This is similar to the CSS 'align-items' property.
    CrossAxisAlignment? align = CrossAxisAlignment.stretch,
    required BuildContext context,
    required A2uiGenNode node,
    required ChildWidgetBuilder buildChild,
  }) => throw UnimplementedError();
}
''';

const String _kCheckBoxSource =
    '''
$_kCoreEnums
$_kSdkStandIns
@A2uiGenComponent('CheckBox', allowedChildren: [])
class CheckBoxComponent extends \$CheckBoxComponent {
  const CheckBoxComponent();

  static Widget build({
      /// The text to display next to the checkbox.
    @A2uiGenProp()
    required String? label,
      /// The current state of the checkbox (true for checked, false for unchecked).
    required A2uiWritable<bool>? value,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}
''';

const String _kFieldKindSource =
    '''
$_kCoreEnums
$_kSdkStandIns
$_kTextAlignEnum
$_kFiveEnum
@A2uiGenComponent('Scalar', allowedChildren: [])
class ScalarComponent extends \$ScalarComponent {
  const ScalarComponent();

  static Widget build({
      /// A string
    @A2uiGenProp()
    required String? text,
      /// A number
    @A2uiGenProp()
    required double? ratio,
      /// A flag
    @A2uiGenProp()
    required bool? enabled,
      /// Tags
    @A2uiGenProp()
    required List<String> tags,
    required BuildContext context,
    required A2uiGenNode node,
  }) =>
      throw UnimplementedError();
}
@A2uiGenComponent('Writable', allowedChildren: [])
class WritableComponent extends \$WritableComponent {
  const WritableComponent();

  static Widget build({
      /// Two-way string
    A2uiWritable<String>? query,
      /// Two-way number
    A2uiWritable<double>? amount,
      /// Two-way flag
    A2uiWritable<bool>? agreed,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}
@A2uiGenComponent('Enum', allowedChildren: [])
class EnumComponent extends \$EnumComponent {
  const EnumComponent();

  static Widget build({
      /// How to align
    TextAlign? align = TextAlign.right,
      FiveChoice? five,
    required BuildContext context,
    required A2uiGenNode node,
  }) =>
      throw UnimplementedError();
}
@A2uiGenComponent('Ref')
class RefComponent extends \$RefComponent {
  const RefComponent();

  static Widget build({
      /// The single child
    @A2uiGenProp.child()
    A2uiGenNodeRef? body,
      /// The children
    @A2uiGenProp.children()
    List<A2uiGenNodeRef>? items,
      /// What to do
    @A2uiGenProp.action()
    A2uiGenActionRef? onPress,
    required BuildContext context,
    required A2uiGenNode node,
    required ChildWidgetBuilder buildChild,
  }) => throw UnimplementedError();
}
@A2uiGenComponent('Nested', allowedChildren: [])
class NestedComponent extends \$NestedComponent {
  const NestedComponent();

  static Widget build({
      /// The header row
    @A2uiGenProp()
    HeaderProps? header,
      /// The tabs
    @A2uiGenProp()
    List<HeaderProps>? tabs,
    required BuildContext context,
    required A2uiGenNode node,
  }) =>
      throw UnimplementedError();
}
@A2uiGenProps()
abstract class HeaderProps({
  /// The title
  @A2uiGenProp()
  required final String? title,
  final int? span = 1,
});
@A2uiGenComponent('Defaults', allowedChildren: [])
class DefaultsComponent extends \$DefaultsComponent {
  const DefaultsComponent();

  static Widget build({
      String? variant = 'body',
      int? count = 3,
      double? ratio = 1.5,
      bool? striped = false,
      List<String>? tags = <String>['a', 'b'],
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}
// The §4 GATE fixture: `bindable` is not part of the new surface (a2ui_core
// 0.10.0 does not shape-recurse whole-value unions), so BOTH spellings are a
// build error. The key stays spellable on the stand-in `A2uiGenProp` only so the
// rejection message is reachable — a key the host cannot spell is an analyzer
// error the reader never sees.
@A2uiGenComponent('BindableTrue', allowedChildren: [])
class BindableTrueComponent extends \$BindableTrueComponent {
  const BindableTrueComponent();

  static Widget build({
      /// The header row
    @A2uiGenProp(bindable: true)
    HeaderProps? header,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}
@A2uiGenComponent('BindableFalse', allowedChildren: [])
class BindableFalseComponent extends \$BindableFalseComponent {
  const BindableFalseComponent();

  static Widget build({
      /// The tabs
    @A2uiGenProp(bindable: false)
    List<HeaderProps>? tabs,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}
''';

const String _kArgsSource =
    '''
$_kCoreEnums
$_kSdkStandIns
$_kTextAlignEnum

// The structural fixture: scalars, a List<String>, an enum, a nested
// @A2uiGenProps class and List<Nested>, and the writable/child/action kinds —
// the same shapes _kFieldKindSource's components carry, so "field-kind reuse"
// compares emitArgs against emit property by property.
@A2uiGenFunction('structural', returnType: A2uiFunctionReturn.string(),
    description: 'Structural args fixture.')
class StructuralFunction extends \$StructuralFunction {
  const StructuralFunction();

  static String call({
      /// A string
    @A2uiGenProp()
    required String? text,
      /// A number
    @A2uiGenProp()
    required double? ratio,
      /// A flag
    @A2uiGenProp()
    required bool? enabled,
      /// Tags
    @A2uiGenProp()
    required List<String> tags,
      /// How to align
    TextAlign? align = TextAlign.right,
      /// The header row
    @A2uiGenProp()
    HeaderProps? header,
      /// The tabs
    @A2uiGenProp()
    List<HeaderProps>? tabs,
      /// Two-way string
    A2uiWritable<String>? query,
      /// The single child
    @A2uiGenProp.child()
    A2uiGenNodeRef? body,
      /// What to do
    @A2uiGenProp.action()
    A2uiGenActionRef? onPress,
    DataContext? dataContext,
  }) =>
      throw UnimplementedError();
}

// No required fields at all: the args form must emit an EMPTY required list
// (a component's would carry at least `component`).

// The nested @A2uiGenProps class the structural fixture references — copied
// verbatim from _kFieldKindSource's HeaderProps (same fields, descriptions and
// default) so "field kinds emit identically to the component emit" compares
// like-for-like. The synthetic library is standalone (no imports), so every
// type a fixture references must be declared here.
@A2uiGenProps()
abstract class HeaderProps({
  /// The title
  @A2uiGenProp()
  required final String? title,
  final int? span = 1,
});
@A2uiGenFunction('noRequired')
class NoRequiredFunction extends \$NoRequiredFunction {
  const NoRequiredFunction();

  static Object? call({
      /// Optional one
    @A2uiGenProp()
    String? one,
      /// Optional two
    @A2uiGenProp()
    double? two,
    DataContext? dataContext,
  }) =>
      throw UnimplementedError();
}

// The passthrough fixture: every function-specific key the component assembler
// never emits (see the per-field citations beside each fixture).

// The Dart default that lets the non-nullable `Object` DynamicValue carrier
// (dateValue) satisfy the reader's non-nullable-optional rule. It is a
// library-level const so the fold yields null rather than an AnnotationArgs
// blob (an inline `const Object()` creation has no computable constant off the
// parsed AST), and a `default:` keyword is never emitted for the
// dynamicValue kind, so the golden stays verbatim.
const Object _kDateValueDefault = Object();

// The D18 codec carriers for the keys that no longer spell flat on the
// annotation: `MinCodec.schema` is the published `required.min` shape
// (integer + minimum 0) and `TwoBoolListCodec.schema` the published
// `and.values` shape (array + DynamicBoolean items + minItems 2). Each
// `schema` is a final field set by a const constructor — the D13 shape the
// reader requires of a user-leaf codec (these classes live in the host).
final class MinCodec extends A2uiCodec<int> {
  const MinCodec();

  @override
  final Map<String, Object?> schema = const <String, Object?>{
    'type': 'integer',
    'minimum': 0,
  };
}

final class TwoBoolListCodec extends A2uiCodec<List<bool>> {
  const TwoBoolListCodec();

  @override
  final Map<String, Object?> schema = const <String, Object?>{
    'type': 'array',
    // The dollar-key and dollar-defs text is split with the adjacent-literal
    // trick (see [_kOneOfUrlMembers]): a bare dollar sign inside this
    // interpolated fixture literal would re-read as an interpolation of the
    // TEST file, not the host.
    'items': <String, Object?>{
      'commonTypesRef': r'common_types.json#/\$defs/DynamicBoolean',
    },
    'minItems': 2,
  };
}

@A2uiGenFunction('passthrough')
class PassthroughFunction extends \$PassthroughFunction {
  const PassthroughFunction();

  static Object? call({
      // required's `value`: untyped/any — the bare {description} map.
    /// The value to check
    @A2uiGenProp()
    Object? value,
      // length's `min`: integer + minimum — now the codec's schema verbatim.
    /// The minimum length
    @A2uiGenProp(codec: MinCodec())
    int? min,
      // and/or's `values`: array of DynamicBoolean items with minItems: 2 — the
    // codec carries the whole array shape.
    /// The values to combine
    @A2uiGenProp(codec: TwoBoolListCodec())
    required List<bool> values,
      // openUrl's `url`: oneOf of a format:uri string, a DataBinding ref, and a
    // FunctionCall ref — the member maps sit inside the property map. The
    // member list is spliced from _kOneOfUrlMembers (the dollar keys cannot be
    // typed literally inside a const-interpolated fixture).
    //
    // Step 2 leaves a branch list nowhere but a carrier, and the CALL carrier is
    // the only one that keeps this fixture's pin: the action carrier's field must
    // name an action ref (prop_classifier's `_isActionRef`), which would re-classify
    // the `Object?` field, while the call carrier leaves the field type
    // unconstrained — so `url` stays the `any` kind and the member list still
    // reaches the property verbatim.
    /// The URL to open
    @A2uiGenProp.call(
      variants: [
        A2uiSchema.raw(const <String, Object?>{'type': 'string', 'format': 'uri'}),
        A2uiSchema.ref(A2uiGenRef.dataBinding),
        A2uiSchema.ref(A2uiGenRef.functionCall),
      ],
    )
    required Object? url,
      // formatDate's `value`: the DynamicValue union.
    /// The date value
    Object dateValue = _kDateValueDefault,
    DataContext? dataContext,
  }) => null;
}

// The top-level anyOf required-branch escape hatch (length's two branches):
// declared on the args class itself, not a field — Step 2 moved it from a
// class-level `@A2uiGenProp(anyOf:)` to the `@A2uiGenProps` marker.
@A2uiGenFunction('length', returnType: A2uiFunctionReturn.validationResult(),
    description: 'Checks that the value is within a range.')
class LengthFunction extends \$LengthFunction {
  const LengthFunction();

  static ValidationResult call({
      /// The value to validate
    @A2uiGenProp()
    required String? value,
      /// The minimum length
    @A2uiGenProp(codec: MinCodec())
    int? min,
      /// The maximum length
    @A2uiGenProp(codec: MinCodec())
    int? max,
    DataContext? dataContext,
  }) =>
      throw UnimplementedError();
}
''';

const String _kCallWhitelistSource =
    '''
$_kCoreEnums
$_kSdkStandIns

// The D18 codec carriers for the two plain-scalar args (see
// [_kGreetArgsEntries]): each `schema` is a final field set by a const
// constructor, the D13 shape a user-leaf codec requires.
final class MinCodec extends A2uiCodec<int> {
  const MinCodec();

  @override
  final Map<String, Object?> schema = const <String, Object?>{
    'type': 'integer',
    'minimum': 0,
  };
}

final class PlainStringCodec extends A2uiCodec<String> {
  const PlainStringCodec();

  @override
  final Map<String, Object?> schema = const <String, Object?>{'type': 'string'};
}

@A2uiGenFunction('greet', returnType: A2uiFunctionReturn.string(),
    description: 'Greets someone.')
class GreetFunction extends \$GreetFunction {
  const GreetFunction();

  static const FunctionSpec spec = FunctionSpec(
    'greet',
    <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
$_kGreetArgsEntries
      },
      'required': <Object?>['times'],
      'unevaluatedProperties': false,
    },
  );

  static String call({
      // The codec spellings (the published `length.min` and `regex.pattern`
    // shapes): the args schema carries no commonTypesRef marker, so the authored
    // and wire forms coincide and the def's `args` pin is unambiguous.
    /// How many times to greet
    @A2uiGenProp(codec: MinCodec())
    required int? times,
      /// The greeting to use
    @A2uiGenProp(codec: PlainStringCodec())
    String? greeting,
    DataContext? dataContext,
  }) =>
      throw UnimplementedError();
}

class Whitelist {
  static const FunctionSpec ping = FunctionSpec('ping', <String, Object?>{'type': 'object'});
}

@A2uiGenComponent('Command', allowedChildren: [])
class CommandComponent extends \$CommandComponent {
  const CommandComponent();

  static Widget build({
      /// The command
    @A2uiGenProp.call(
      contract: CallContract.callOnly,
      variants: [A2uiSchema.functionCall(GreetFunction.spec)],
    )
    Object? command,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('PlainCommand', allowedChildren: [])
class PlainCommandComponent extends \$PlainCommandComponent {
  const PlainCommandComponent();

  static Widget build({
      /// The command
    @A2uiGenProp() Object? command,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}
''';

const String _kGreetArgsEntries = r'''
        'times': <String, Object?>{
          'type': 'integer', 'minimum': 0,
          'description': 'How many times to greet',
        },
        'greeting': <String, Object?>{
          'type': 'string',
          'description': 'The greeting to use',
        },
''';

const String _kAliasedCallWhitelistSource =
    '''
import 'package:my_app/lib/greet_function.dart';

$_kCoreEnums
$_kSdkStandIns

// The whitelist prop referencing the ALIASED spec carried by another library —
// the regression case.
@A2uiGenComponent('AliasedCommand', allowedChildren: [])
class AliasedCommandComponent extends \$AliasedCommandComponent {
  const AliasedCommandComponent();

  static Widget build({
      /// The command
    @A2uiGenProp.call(
      contract: CallContract.callOnly,
      variants: [A2uiSchema.functionCall(AliasedGreetFunction.spec)],
    )
    Object? command,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

// The same whitelist reached through an **indirect** alias chain
// (`spec` -> `baseSpec` -> the direct construction): pins that alias resolution
// is not one-level-only.
@A2uiGenComponent('ChainedCommand', allowedChildren: [])
class ChainedCommandComponent extends \$ChainedCommandComponent {
  const ChainedCommandComponent();

  static Widget build({
      /// The command
    @A2uiGenProp.call(
      contract: CallContract.callOnly,
      variants: [A2uiSchema.functionCall(ChainedGreetFunction.spec)],
    )
    Object? command,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}
''';

const String _kAliasedGreetLibrary = '''
import 'package:a2uigen_annotation/a2uigen_annotation.dart';

part 'greet_function.g.dart';

// The impl class: `spec` is a const ALIAS to the base's const field, which the
// part file declares.
class AliasedGreetFunction extends \$AliasedGreetFunction {
  const AliasedGreetFunction();

  static const FunctionSpec spec = \$AliasedGreetFunction.spec;
}

// The impl class for the two-hop chain: `spec` aliases this class's own
// `baseSpec`, which aliases the part-declared base's direct construction.
class ChainedGreetFunction extends \$ChainedGreetFunction {
  const ChainedGreetFunction();

  static const FunctionSpec baseSpec = \$ChainedGreetFunction.spec;
  static const FunctionSpec spec = baseSpec;
}
''';

const String _kAliasedGreetPart =
    '''
part of 'greet_function.dart';

abstract class \$AliasedGreetFunction {
  static const FunctionSpec spec = FunctionSpec(
    'greet',
    <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
$_kAliasedGreetArgsEntries
      },
      'required': <Object?>['times'],
      'unevaluatedProperties': false,
    },
  );
}

abstract class \$ChainedGreetFunction {
  static const FunctionSpec spec = FunctionSpec(
    'greet',
    <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
$_kAliasedGreetArgsEntries
      },
      'required': <Object?>['times'],
      'unevaluatedProperties': false,
    },
  );
}
''';

const String _kAliasedGreetArgsEntries = r'''
        'times': <String, Object?>{
          'type': 'integer', 'minimum': 0,
          'description': 'How many times to greet',
        },
        'greeting': <String, Object?>{
          'type': 'string',
          'description': 'The greeting to use',
        },
''';

const String _kAstFoldWhitelistSource =
    '''
import 'package:my_app/lib/greet_function.dart';

$_kCoreEnums
$_kSdkStandIns

@A2uiGenComponent('AstWhitelist', allowedChildren: [])
class AstWhitelistComponent extends \$AstWhitelistComponent {
  const AstWhitelistComponent();

  static Widget build({
      /// The command
    @A2uiGenProp.call(
      contract: CallContract.callOnly,
      variants: [A2uiSchema.functionCall(AliasedGreetFunction.spec)],
    )
    Object? command,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}
''';

const Map<String, Object?> kExpectedAstGreetArgsSchema =
    kExpectedGreetArgsSchema;

const String _kEventActionSource =
    '''
$_kCoreEnums
$_kSdkStandIns

/// The three action props sit on a component with **no child property**, so
/// section 3 reads the omitted `allowedChildren:` as a leaf and the `build`
/// method takes three positional parameters (before section 3, silence meant
/// "any child" and the fixture needed the fourth).
@A2uiGenComponent('EventAction')
class EventActionComponent extends \$EventActionComponent {
  const EventActionComponent();

  static Widget build({
      /// Event only
    @A2uiGenProp.action(contract: ActionContract.eventOnly)
    A2uiGenActionRef? onPress,
      /// What to do
    @A2uiGenProp.action()
    A2uiGenActionRef? onTap,
      /// Explicitly both branches
    @A2uiGenProp.action(contract: ActionContract.any)
    A2uiGenActionRef? onLongPress,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}
''';

Map<String, Object?> eventBranch() =>
    ((action()['anyOf']! as List<Object?>)[0])! as Map<String, Object?>;

const Map<String, Object?> kExpectedShoutArgsSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'volume': <String, Object?>{
      'type': 'integer',
      'minimum': 1,
      'description': 'How loud',
    },
  },
  'required': <Object?>['volume'],
  'unevaluatedProperties': false,
};

const String _kMultiCallSource =
    '''
$_kCoreEnums
$_kSdkStandIns

// The D18 codec carriers for the plain-scalar args (see
// [_kGreetArgsEntries] and kExpectedShoutArgsSchema).
final class MinCodec extends A2uiCodec<int> {
  const MinCodec();

  @override
  final Map<String, Object?> schema = const <String, Object?>{
    'type': 'integer',
    'minimum': 0,
  };
}

final class MinOneCodec extends A2uiCodec<int> {
  const MinOneCodec();

  @override
  final Map<String, Object?> schema = const <String, Object?>{
    'type': 'integer',
    'minimum': 1,
  };
}

final class PlainStringCodec extends A2uiCodec<String> {
  const PlainStringCodec();

  @override
  final Map<String, Object?> schema = const <String, Object?>{'type': 'string'};
}

@A2uiGenFunction('greet', returnType: A2uiFunctionReturn.string(),
    description: 'Greets someone.')
class GreetFunction extends \$GreetFunction {
  const GreetFunction();

  static const FunctionSpec spec = FunctionSpec(
    'greet',
    <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
$_kGreetArgsEntries
      },
      'required': <Object?>['times'],
      'unevaluatedProperties': false,
    },
  );

  static String call({
      /// How many times to greet
    @A2uiGenProp(codec: MinCodec())
    required int? times,
      /// The greeting to use
    @A2uiGenProp(codec: PlainStringCodec())
    String? greeting,
    DataContext? dataContext,
  }) =>
      throw UnimplementedError();
}

@A2uiGenFunction('shout', returnType: A2uiFunctionReturn.string(),
    description: 'Shouts something.')
class ShoutFunction extends \$ShoutFunction {
  const ShoutFunction();

  static const FunctionSpec spec = FunctionSpec(
    'shout',
    <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'volume': <String, Object?>{
          'type': 'integer', 'minimum': 1,
          'description': 'How loud',
        },
      },
      'required': <Object?>['volume'],
      'unevaluatedProperties': false,
    },
  );

  static String call({
      /// How loud
    @A2uiGenProp(codec: MinOneCodec())
    required int? volume,
    DataContext? dataContext,
  }) =>
      throw UnimplementedError();
}

const List<FunctionSpec> kPair = <FunctionSpec>[
  GreetFunction.spec,
  ShoutFunction.spec,
];
const List<FunctionSpec> kSwappedPair = <FunctionSpec>[
  ShoutFunction.spec,
  GreetFunction.spec,
];

@A2uiGenComponent('MultiCommand', allowedChildren: [])
class MultiCommandComponent extends \$MultiCommandComponent {
  const MultiCommandComponent();

  static Widget build({
      /// The command
    @A2uiGenProp.call(
      contract: CallContract.callOnly,
      variants: [A2uiSchema.functionCall(GreetFunction.spec), A2uiSchema.functionCall(ShoutFunction.spec)],
    )
    Object? command,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('SwappedCommand', allowedChildren: [])
class SwappedCommandComponent extends \$SwappedCommandComponent {
  const SwappedCommandComponent();

  static Widget build({
      /// The command
    @A2uiGenProp.call(
      contract: CallContract.callOnly,
      variants: [A2uiSchema.functionCall(ShoutFunction.spec), A2uiSchema.functionCall(GreetFunction.spec)],
    )
    Object? command,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('PairCommand', allowedChildren: [])
class PairCommandComponent extends \$PairCommandComponent {
  const PairCommandComponent();

  static Widget build({
      /// The left command
    @A2uiGenProp.call(
      contract: CallContract.callOnly,
      variants: [A2uiSchema.functionCall(GreetFunction.spec), A2uiSchema.functionCall(ShoutFunction.spec)],
    )
    Object? left,
      /// The right command
    @A2uiGenProp.call(
      contract: CallContract.callOnly,
      variants: [A2uiSchema.functionCall(GreetFunction.spec), A2uiSchema.functionCall(ShoutFunction.spec)],
    )
    Object? right,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('SingleCommand', allowedChildren: [])
class SingleCommandComponent extends \$SingleCommandComponent {
  const SingleCommandComponent();

  static Widget build({
      /// The command
    @A2uiGenProp.call(
      contract: CallContract.callOnly,
      variants: [A2uiSchema.functionCall(GreetFunction.spec)],
    )
    Object? command,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('FormCommand', allowedChildren: [])
class FormCommandComponent extends \$FormCommandComponent {
  const FormCommandComponent();

  static Widget build({
      /// Either command
    @A2uiGenProp.call(
      contract: CallContract.callOnly,
      variants: [A2uiSchema.functionCall(GreetFunction.spec), A2uiSchema.functionCall(ShoutFunction.spec)],
    )
    Object? send,
      /// Only the shout
    @A2uiGenProp.call(
      contract: CallContract.callOnly,
      variants: [A2uiSchema.functionCall(ShoutFunction.spec)],
    )
    Object? shoutOnly,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

/// The two axes in ONE model (the orthogonality fixture): `command` rides the
/// value-form axis (`call: A2uiCall(calls:, contract: callOnly)`), `onPress`
/// rides the action axis (`action: A2uiAction(contract:
/// ActionContract.eventOnly)`). Neither may disturb the other.
@A2uiGenComponent('MixedAxis', allowedChildren: [])
class MixedAxisComponent extends \$MixedAxisComponent {
  const MixedAxisComponent();

  static Widget build({
      /// The command
    @A2uiGenProp.call(
      contract: CallContract.callOnly,
      variants: [A2uiSchema.functionCall(GreetFunction.spec)],
    )
    Object? command,
      /// Event only
    @A2uiGenProp.action(contract: ActionContract.eventOnly)
    A2uiGenActionRef? onPress,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}
''';

const Map<String, Object?> kExpectedGreetArgsSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'times': <String, Object?>{
      'type': 'integer',
      'minimum': 0,
      'description': 'How many times to greet',
    },
    'greeting': <String, Object?>{
      'type': 'string',
      'description': 'The greeting to use',
    },
  },
  'required': <Object?>['times'],
  'unevaluatedProperties': false,
};

Map<String, Object?> kExpectedCallShape(
  String name,
  Map<String, Object?> args,
) {
  return <String, Object?>{
    'type': 'object',
    'properties': <String, Object?>{
      '@call': <String, Object?>{'const': name},
      'args': args,
    },
    'required': <Object?>['@call', 'args'],
    'additionalProperties': false,
  };
}

const Map<String, Object?> kExpectedTextSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'component': <String, Object?>{'const': 'Text'},
    'text': <String, Object?>{
      r'$ref': r'common_types.json#/$defs/DynamicString',
      'description': 'The text content to display. While simple Markdown formatting is supported (i.e. without HTML, images, or links), utilizing dedicated UI components is generally preferred for a richer and more structured presentation.',
    },
    'variant': <String, Object?>{
      'type': 'string',
      'description': 'A hint for the base text style.',
      'enum': <Object?>['caption', 'body'],
      'default': 'body',
    },
    'weight': <String, Object?>{
      'type': 'number',
      'description': "The relative weight of this component within a Row or Column. This is similar to the CSS 'flex-grow' property. Note: this may ONLY be set when the component is a direct descendant of a Row or Column.",
      'catalogDefRef': r'#/$defs/Weight',
    },
  },
  'required': <Object?>['component', 'text'],
};

const Map<String, Object?> kExpectedColumnSchema = <String, Object?>{
  'type': 'object',
  'description': 'A layout component that arranges its children vertically. To create a grid layout, nest Rows within this Column.',
  'properties': <String, Object?>{
    'component': <String, Object?>{'const': 'Column'},
    'children': <String, Object?>{
      'description': 'Defines the children. Use an array of strings for a fixed set of children, or a template object to generate children from a data list. Children cannot be defined inline, they must be referred to by ID.',
      r'$ref': r'common_types.json#/$defs/ChildList',
    },
    'justify': <String, Object?>{
      'type': 'string',
      'description': "Defines the arrangement of children along the main axis (vertically). Use 'spaceBetween' to push items to the edges (e.g. header at top, footer at bottom), or 'start'/'end'/'center' to pack them together.",
      'enum': <Object?>[
        'start',
        'center',
        'end',
        'spaceBetween',
        'spaceAround',
        'spaceEvenly',
        'stretch',
      ],
      'default': 'start',
    },
    'align': <String, Object?>{
      'type': 'string',
      'description': "Defines the alignment of children along the cross axis (horizontally). This is similar to the CSS 'align-items' property.",
      'enum': <Object?>['center', 'end', 'start', 'stretch'],
      'default': 'stretch',
    },
    'weight': <String, Object?>{
      'type': 'number',
      'description': "The relative weight of this component within a Row or Column. This is similar to the CSS 'flex-grow' property. Note: this may ONLY be set when the component is a direct descendant of a Row or Column.",
      'catalogDefRef': r'#/$defs/Weight',
    },
  },
  'required': <Object?>['component', 'children'],
};

const Map<String, Object?> kExpectedCheckBoxSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'component': <String, Object?>{'const': 'CheckBox'},
    'label': <String, Object?>{
      r'$ref': r'common_types.json#/$defs/DynamicString',
      'description': 'The text to display next to the checkbox.',
    },
    'value': <String, Object?>{
      r'$ref': r'common_types.json#/$defs/DynamicBoolean',
      'description': 'The current state of the checkbox (true for checked, false for unchecked).',
    },
    'weight': <String, Object?>{
      'type': 'number',
      'description': "The relative weight of this component within a Row or Column. This is similar to the CSS 'flex-grow' property. Note: this may ONLY be set when the component is a direct descendant of a Row or Column.",
      'catalogDefRef': r'#/$defs/Weight',
    },
  },
  'required': <Object?>['component', 'label', 'value'],
};

const Map<String, Object?> kExpectedWeightDefinition = <String, Object?>{
  'type': 'number',
  'description': "The relative weight of this component within a Row or Column. This is similar to the CSS 'flex-grow' property. Note: this may ONLY be set when the component is a direct descendant of a Row or Column.",
};

const Map<String, Object?> kExpectedCatalogDefinitions = <String, Object?>{
  'Weight': kExpectedWeightDefinition,
};

const Set<String> _annotationKeywords = <String>{
  'description',
  'title',
  'default',
  'deprecated',
  'readOnly',
  'writeOnly',
  'examples',
};

Object? _unbundleMarkers(
  Object? node,
  Map<String, Object?> definitions, {
  bool isPropertiesMap = false,
}) {
  if (node is List) {
    return <Object?>[
      for (final Object? item in node) _unbundleMarkers(item, definitions),
    ];
  }
  if (node is! Map) return node;
  if (!isPropertiesMap) {
    final Object? marker = node['commonTypesRef'];
    if (marker is String) {
      return <String, Object?>{
        r'$ref': _externalRef(marker),
        for (final MapEntry<Object?, Object?> entry in node.entries)
          if (_annotationKeywords.contains(entry.key))
            entry.key! as String: _deepCopyValue(entry.value),
      };
    }
    final Object? catalogDefMarker = node['catalogDefRef'];
    if (catalogDefMarker is String) {
      final Map<String, Object?>? targetDef = _lookupDef(
        catalogDefMarker,
        definitions,
      );
      return <String, Object?>{
        r'$ref': catalogDefMarker,
        for (final MapEntry<Object?, Object?> entry in node.entries)
          if (_annotationKeywords.contains(entry.key) &&
              (targetDef == null ||
                  !_jsonEquals(entry.value, targetDef[entry.key])))
            entry.key! as String: _deepCopyValue(entry.value),
      };
    }
  }
  return <String, Object?>{
    for (final MapEntry<Object?, Object?> entry in node.entries)
      entry.key! as String: _unbundleMarkers(
        entry.value,
        definitions,
        isPropertiesMap: !isPropertiesMap && entry.key == 'properties',
      ),
  };
}

String _externalRef(String ref) {
  final int hash = ref.indexOf('#');
  return hash == -1 ? ref : 'common_types.json${ref.substring(hash)}';
}

Map<String, Object?>? _lookupDef(String ref, Map<String, Object?> defs) {
  if (!ref.startsWith(r'#/$defs/')) return null;
  final String tail = ref.substring(8);
  if (tail.contains('/')) return null;
  final String defName = tail.replaceAll('~1', '/').replaceAll('~0', '~');
  final Object? target = defs[defName];
  if (target is! Map) return null;
  return target.cast<String, Object?>();
}

Object? _deepCopyValue(Object? value) {
  if (value is Map) {
    return <String, Object?>{
      for (final MapEntry<Object?, Object?> entry in value.entries)
        entry.key! as String: _deepCopyValue(entry.value),
    };
  }
  if (value is List) {
    return <Object?>[for (final Object? item in value) _deepCopyValue(item)];
  }
  return value;
}

bool _jsonEquals(Object? a, Object? b) {
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final MapEntry<Object?, Object?> entry in a.entries) {
      if (!b.containsKey(entry.key) ||
          !_jsonEquals(entry.value, b[entry.key])) {
        return false;
      }
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_jsonEquals(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

Map<String, Object?> ref(String name) => <String, Object?>{
  'commonTypesRef': 'common_types.json#/\$defs/$name',
};

Map<String, Object?> binding() => <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    '@path': <String, Object?>{'type': 'string'},
  },
  'required': <Object?>['@path'],
  ...ref('DataBinding'),
};

Map<String, Object?> call() => <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    '@call': <String, Object?>{'type': 'string'},
  },
  'required': <Object?>['@call'],
  ...ref('FunctionCall'),
};

Map<String, Object?> dynamicString() => <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{'type': 'string'},
    binding(),
    call(),
  ],
  ...ref('DynamicString'),
};

Map<String, Object?> dynamicNumber() => <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{'type': 'number'},
    binding(),
    call(),
  ],
  ...ref('DynamicNumber'),
};

Map<String, Object?> dynamicBoolean() => <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{'type': 'boolean'},
    binding(),
    call(),
  ],
  ...ref('DynamicBoolean'),
};

Map<String, Object?> dynamicValue() => <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{'type': 'string'},
    <String, Object?>{'type': 'number'},
    <String, Object?>{'type': 'boolean'},
    <String, Object?>{'type': 'array'},
    binding(),
    call(),
  ],
  ...ref('DynamicValue'),
};

Map<String, Object?> dynamicStringList() => <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{
      'type': 'array',
      'items': <String, Object?>{'type': 'string'},
    },
    binding(),
    call(),
  ],
  ...ref('DynamicStringList'),
};

Map<String, Object?> dynamicNumberRef() => <String, Object?>{
  'commonTypesRef': r'common_types.json#/$defs/DynamicNumber',
};

Map<String, Object?> childList() => <String, Object?>{
  'anyOf': <Object?>[
    <String, Object?>{'type': 'array', 'items': ref('ComponentId')},
    <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'componentId': ref('ComponentId'),
        'path': <String, Object?>{'type': 'string'},
      },
      'required': <Object?>['componentId', 'path'],
    },
  ],
  ...ref('ChildList'),
};

Map<String, Object?> action() => <String, Object?>{
  'anyOf': <Object?>[
    <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'event': <String, Object?>{'type': 'object'},
      },
      'required': <Object?>['event'],
    },
    <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{'functionCall': call()},
      'required': <Object?>['functionCall'],
    },
  ],
  ...ref('Action'),
};

Map<String, Object?> child() => ref('Child');

bool _containsCommonRef(Object? node, String name) {
  if (node is Map) {
    for (final MapEntry<Object?, Object?> entry in node.entries) {
      final Object? value = entry.value;
      if ((entry.key == 'commonTypesRef' || entry.key == r'$ref') &&
          value is String &&
          value.endsWith('#/\$defs/$name')) {
        return true;
      }
      if (_containsCommonRef(value, name)) return true;
    }
    return false;
  }
  if (node is List) {
    return node.any((Object? item) => _containsCommonRef(item, name));
  }
  return false;
}

Map<String, Object?> resolveActionUnion(
  Map<String, Object?> property,
  Map<String, Object?>? definitions,
) {
  if (property['anyOf'] is List<Object?> ||
      property['oneOf'] is List<Object?>) {
    return property;
  }
  for (final Object? marker in <Object?>[
    property['catalogDefRef'],
    property[r'$ref'],
  ]) {
    if (marker is String && definitions != null) {
      final Map<String, Object?>? def = _lookupDef(marker, definitions);
      if (def != null) return def;
    }
  }
  fail(
    'the restricted action carries no resolvable union of its own and no '
    'pointer to one: ${property.keys}',
  );
}

List<Object?> unionBranches(Map<String, Object?> shape) {
  expect(
    shape.containsKey('oneOf'),
    isFalse,
    reason:
        'the Action union is spelled anyOf (a2ui_core CommonSchemasV1); a '
        'restricted Action narrows that union, it does not replace it with a '
        'different keyword',
  );
  expect(
    shape['anyOf'],
    isA<List<Object?>>(),
    reason:
        'the restricted Action stays an anyOf union of its branches: '
        '${shape.keys}',
  );
  return shape['anyOf']! as List<Object?>;
}

bool _mentionsKey(Object? node, String key) {
  if (node is Map) {
    if (node.containsKey(key)) return true;
    return node.values.any((Object? value) => _mentionsKey(value, key));
  }
  if (node is List) {
    return node.any((Object? item) => _mentionsKey(item, key));
  }
  return false;
}

Map<String, Object?> weightProperty() => <String, Object?>{
  'type': 'number',
  'description': kExpectedWeightDefinition['description'],
  'catalogDefRef': r'#/$defs/Weight',
};

const Map<String, Object?> kExpectedWireWeight = <String, Object?>{
  r'$ref': r'#/$defs/Weight',
};

Map<String, Object?> wireFormOf(Map<String, Object?> fixture) {
  final Map<String, Object?> props = Map<String, Object?>.from(
    fixture['properties']! as Map<String, Object?>,
  );
  props['weight'] = kExpectedWireWeight;
  return <String, Object?>{...fixture, 'properties': props};
}

Object? callsOf(PropFieldEntry entry, String whenMissing) {
  return entry.calls;
}

Object? contractOf(PropFieldEntry entry, String whenMissing) {
  return entry.contract;
}

void main() {
  late final LibraryElement textLibrary;
  late final LibraryElement columnLibrary;
  late final LibraryElement checkBoxLibrary;
  late final LibraryElement fieldKindLibrary;
  late final LibraryElement argsLibrary;
  late final LibraryElement callWhitelistLibrary;
  late final LibraryElement aliasedCallWhitelistLibrary;
  late final LibraryElement multiCallLibrary;
  late final LibraryElement mixedAxisLibrary;
  late final LibraryElement eventActionLibrary;
  late final PropsReader reader;

  setUpAll(() async {
    textLibrary = await _resolveHost(
      _kTextSource,
      'package:my_app/lib/text.dart',
    );
    columnLibrary = await _resolveHost(
      _kColumnSource,
      'package:my_app/lib/column.dart',
    );
    checkBoxLibrary = await _resolveHost(
      _kCheckBoxSource,
      'package:my_app/lib/check_box.dart',
    );
    fieldKindLibrary = await _resolveHost(
      _kFieldKindSource,
      'package:my_app/lib/field_kinds.dart',
    );
    argsLibrary = await _resolveArgsHost(
      _kArgsSource,
      'package:my_app/lib/args.dart',
    );

    callWhitelistLibrary = await _resolveArgsHost(
      _kCallWhitelistSource,
      'package:my_app/lib/command.dart',
    );

    aliasedCallWhitelistLibrary = await _resolveArgsHost(
      _kAliasedCallWhitelistSource,
      'package:my_app/lib/aliased_command.dart',
      extraFiles: <SyntheticFile>[
        SyntheticFile(
          'package:my_app/lib/greet_function.dart',
          _kAliasedGreetLibrary,
        ),
        SyntheticFile(
          'package:my_app/lib/greet_function.g.dart',
          _kAliasedGreetPart,
        ),
      ],
    );

    multiCallLibrary = await _resolveArgsHost(
      _kMultiCallSource,
      'package:my_app/lib/multi_command.dart',
    );

    mixedAxisLibrary = await _resolveArgsHost(
      _kMultiCallSource,
      'package:my_app/lib/mixed_axis.dart',
    );

    eventActionLibrary = await _resolveHost(
      _kEventActionSource,
      'package:my_app/lib/event_action.dart',
    );
    reader = PropsReader();
  });

  PropsModel read(LibraryElement library, String componentClass) =>
      reader.readProps(classNamed(library, componentClass));

  Map<String, Object?> emit(LibraryElement library, String componentClass) =>
      SchemaAssembler().emit(read(library, componentClass));

  Map<String, Object?> properties(Map<String, Object?> schema) {
    expect(
      schema['properties'],
      isA<Map<String, Object?>>(),
      reason: 'emitted schema has no "properties" map: $schema',
    );
    return schema['properties']! as Map<String, Object?>;
  }

  Map<String, Object?> property(Map<String, Object?> schema, String name) {
    final Map<String, Object?> props = properties(schema);
    expect(
      props.containsKey(name),
      isTrue,
      reason: 'emitted schema has no property "$name": ${props.keys}',
    );
    final Object? value = props[name];
    expect(
      value,
      isA<Map<String, Object?>>(),
      reason: 'property "$name" is not a schema map: $value',
    );
    return value! as Map<String, Object?>;
  }

  void expectSchema(
    Map<String, Object?> actual,
    Map<String, Object?> expected, {
    String? reason,
  }) {
    expect(
      actual,
      equals(expected),
      reason: reason ?? 'emitted schema differs from the expected map',
    );
  }

  FunctionModel readFn(LibraryElement library, String functionClass) =>
      reader.readFunction(classNamed(library, functionClass));

  Map<String, Object?> emitArgsWith(
    SchemaAssembler assembler,
    LibraryElement library,
    String functionClass,
  ) => assembler.emitArgs(readFn(library, functionClass));

  Map<String, Object?> emitArgs(LibraryElement library, String functionClass) =>
      emitArgsWith(SchemaAssembler(), library, functionClass);

  Map<String, Object?> emitArgsWire(
    LibraryElement library,
    String functionClass,
  ) => SchemaAssembler().emitArgsWire(readFn(library, functionClass));

  group('golden wire tests', () {
    test('Text re-declared as a props class emits the SDK Text schema', () {
      final PropsModel model = read(textLibrary, 'TextComponent');
      expectSchema(
        SchemaAssembler().emitWire(model),
        wireFormOf(kExpectedTextSchema),
        reason:
            'the wire form must deep-equal catalog.g.dart lines 31-61 '
            'with weight in the unbundled spelling (see kExpectedWireWeight)',
      );
      expectSchema(
        _unbundleMarkers(
          SchemaAssembler().emit(model),
          kExpectedCatalogDefinitions,
        ) as Map<String, Object?>,
        wireFormOf(kExpectedTextSchema),
        reason:
            'the marker form round-tripped through _unbundleMarkers must '
            'deep-equal catalog.g.dart lines 31-61 (weight compared in the '
            'published authored spelling — see wireFormOf)',
      );
    });

    test('Column re-declared as a props class emits the SDK Column schema', () {
      final PropsModel model = read(columnLibrary, 'ColumnComponent');
      expectSchema(
        SchemaAssembler().emitWire(model),
        wireFormOf(kExpectedColumnSchema),
        reason:
            'the wire form must deep-equal catalog.g.dart lines 341-391 '
            'with weight in the unbundled spelling (see kExpectedWireWeight), '
            "including the top-level description the reader sources from "
            "@A2uiGenComponent(description:)",
      );
      expectSchema(
        _unbundleMarkers(
          SchemaAssembler().emit(model),
          kExpectedCatalogDefinitions,
        ) as Map<String, Object?>,
        wireFormOf(kExpectedColumnSchema),
        reason:
            'the marker form round-tripped through _unbundleMarkers must '
            'deep-equal catalog.g.dart lines 341-391 (weight compared in the '
            'published authored spelling — see wireFormOf)',
      );
    });

    test(
      'CheckBox re-declared as a props class emits the SDK CheckBox schema',
      () {
        final PropsModel model = read(checkBoxLibrary, 'CheckBoxComponent');
        expectSchema(
          SchemaAssembler().emitWire(model),
          wireFormOf(kExpectedCheckBoxSchema),
          reason:
              'the wire form must deep-equal the inline allOf branch of '
              'catalog.g.dart lines 683-710 with weight in the unbundled '
              'spelling (see kExpectedWireWeight; the Checkable mixin only '
              'contributes `checks`, which the props class does not model)',
        );
        expectSchema(
          _unbundleMarkers(
            SchemaAssembler().emit(model),
            kExpectedCatalogDefinitions,
          ) as Map<String, Object?>,
          wireFormOf(kExpectedCheckBoxSchema),
          reason:
              'the marker form round-tripped through _unbundleMarkers '
              'must deep-equal the inline allOf branch of catalog.g.dart '
              'lines 683-710 (weight compared in the published authored '
              'spelling — see wireFormOf)',
        );
      },
    );

    test('the weight property is emitted by default and reports its catalog '
        'definition', () {
      final SchemaAssembler assembler = SchemaAssembler();
      final Map<String, Object?> withWeight = assembler.emit(
        read(textLibrary, 'TextComponent'),
      );
      expect(
        properties(withWeight).containsKey('weight'),
        isTrue,
        reason:
            'every published component carries weight: it must be '
            'present by default',
      );
      expectSchema(property(withWeight, 'weight'), weightProperty());
      expect(
        assembler.lastCatalogDefinitions,
        equals(<String, Object?>{'Weight': kExpectedWeightDefinition}),
        reason:
            'the Weight definition the catalogDefRef marker points at '
            'must be reported for the catalog composition',
      );
    });

    test(
      'weight round-trips to a bare local ref like the SDK\'s unbundler',
      () {
        final Map<String, Object?> emitted = emit(textLibrary, 'TextComponent');
        expect(
          _unbundleMarkers(
            property(emitted, 'weight'),
            kExpectedCatalogDefinitions,
          ),
          equals(kExpectedWireWeight),
          reason:
              'the emitted weight must unbundled-match what the SDK\'s '
              'unbundler produces from the published authored property',
        );

        final Map<String, Object?> publishedWeight = property(
          kExpectedTextSchema,
          'weight',
        );
        expect(
          _unbundleMarkers(publishedWeight, kExpectedCatalogDefinitions),
          equals(kExpectedWireWeight),
          reason:
              'unbundling the PUBLISHED authored weight yields the same '
              'bare ref — proving the published map is not a fixed point of '
              'unbundling for weight (the goldens\' cited exemption)',
        );
        expect(
          publishedWeight['description'],
          kExpectedWeightDefinition['description'],
          reason:
              'the authored description equals the Weight definition\'s '
              'own (catalog.g.dart 1364-1368), which is exactly why the '
              'unbundler drops it (catalog.dart 2656-2659)',
        );
        expect(
          publishedWeight.containsKey('catalogDefRef'),
          isTrue,
          reason:
              'the authored form carries the marker; the unbundled form '
              'carries $ref instead — the two differ only in these keys',
        );
      },
    );

    test('the golden fixtures keep the published required lists', () {
      expect(
        properties(kExpectedTextSchema).keys,
        containsAllInOrder(<String>['component', 'text', 'variant', 'weight']),
      );
      expect(kExpectedTextSchema['required'], <Object?>['component', 'text']);
      expect(
        properties(kExpectedColumnSchema).keys,
        containsAllInOrder(<String>[
          'component',
          'children',
          'justify',
          'align',
          'weight',
        ]),
      );
      expect(kExpectedColumnSchema['required'], <Object?>[
        'component',
        'children',
      ]);
      expect(kExpectedCheckBoxSchema['required'], <Object?>[
        'component',
        'label',
        'value',
      ]);
    });
  });

  group('component discriminator', () {
    test('is {"const": name} and first in properties and required', () {
      final Map<String, Object?> schema = emit(
        fieldKindLibrary,
        'ScalarComponent',
      );
      expectSchema(property(schema, 'component'), <String, Object?>{
        'const': 'Scalar',
      }, reason: 'the discriminator is a bare const — no "type": "string"');
      expect(
        properties(schema).keys.first,
        'component',
        reason: 'the discriminator leads the property list',
      );
      expect(
        (schema['required']! as List<Object?>).first,
        'component',
        reason: 'component is always the first required name',
      );
    });

    test('required lists component first, then required fields in order', () {
      final Map<String, Object?> schema = emit(
        fieldKindLibrary,
        'ScalarComponent',
      );
      expect(schema['required'], <Object?>[
        'component',
        'text',
        'ratio',
        'enabled',
        'tags',
      ]);
    });

    test('a component with no required fields still requires component', () {
      final Map<String, Object?> schema = emit(
        fieldKindLibrary,
        'DefaultsComponent',
      );
      expect(schema['required'], <Object?>['component']);
    });

    test(
      'the component name comes from @A2uiGenComponent, not the class name',
      () {
        final Map<String, Object?> schema = emit(
          fieldKindLibrary,
          'RefComponent',
        );
        expectSchema(property(schema, 'component'), <String, Object?>{
          'const': 'Ref',
        });
      },
    );
  });

  group('field kinds → wire shapes', () {
    test('string / number / boolean emit the Dynamic* unions', () {
      final Map<String, Object?> schema = emit(
        fieldKindLibrary,
        'ScalarComponent',
      );
      expectSchema(
        property(schema, 'text'),
        <String, Object?>{...dynamicString(), 'description': 'A string'},
        reason: 'String → DynamicString carrying the @A2uiGenProp description',
      );
      expectSchema(property(schema, 'ratio'), <String, Object?>{
        ...dynamicNumber(),
        'description': 'A number',
      });
      expectSchema(property(schema, 'enabled'), <String, Object?>{
        ...dynamicBoolean(),
        'description': 'A flag',
      });
    });

    test('List<String> emits the DynamicStringList union', () {
      final Map<String, Object?> schema = emit(
        fieldKindLibrary,
        'ScalarComponent',
      );
      expectSchema(property(schema, 'tags'), <String, Object?>{
        ...dynamicStringList(),
        'description': 'Tags',
      });
    });

    test('writable: A2uiWritable() emits the matching Dynamic* union', () {
      final Map<String, Object?> schema = emit(
        fieldKindLibrary,
        'WritableComponent',
      );
      expectSchema(property(schema, 'query'), <String, Object?>{
        ...dynamicString(),
        'description': 'Two-way string',
      });
      expectSchema(property(schema, 'amount'), <String, Object?>{
        ...dynamicNumber(),
        'description': 'Two-way number',
      });
      expectSchema(property(schema, 'agreed'), <String, Object?>{
        ...dynamicBoolean(),
        'description': 'Two-way flag',
      });
    });

    test(
      'an enum class field emits type/enum/default in declaration order',
      () {
        final Map<String, Object?> schema = emit(
          fieldKindLibrary,
          'EnumComponent',
        );
        expectSchema(
          property(schema, 'align'),
          <String, Object?>{
            'type': 'string',
            'description': 'How to align',
            'enum': <Object?>['left', 'right'],
            'default': 'right',
          },
          reason:
              'a hand-written enum class field emits the same wire shape '
              'the old @A2uiEnum spelling did: enumWireValues in declaration '
              'order',
        );
        expectSchema(property(schema, 'five'), <String, Object?>{
          'type': 'string',
          'enum': <Object?>['a', 'b', 'c', 'd', 'e'],
        }, reason: 'an enum without a default emits no "default" key');
      },
    );

    test('a seven-member enum class emits all wire values in order', () {
      final Map<String, Object?> schema = emit(
        columnLibrary,
        'ColumnComponent',
      );
      expectSchema(property(schema, 'justify'), <String, Object?>{
        'type': 'string',
        'description': "Defines the arrangement of children along the main axis (vertically). Use 'spaceBetween' to push items to the edges (e.g. header at top, footer at bottom), or 'start'/'end'/'center' to pack them together.",
        'enum': <Object?>[
          'start',
          'center',
          'end',
          'spaceBetween',
          'spaceAround',
          'spaceEvenly',
          'stretch',
        ],
        'default': 'start',
      });
    });

    test('child: A2uiChild() emits the bare Child marker', () {
      final Map<String, Object?> schema = emit(
        fieldKindLibrary,
        'RefComponent',
      );
      expectSchema(
        property(schema, 'body'),
        <String, Object?>{...child(), 'description': 'The single child'},
        reason:
            'Child is a bare commonTypesRef marker, like the '
            'CommonSchemasV1 child member',
      );
    });

    test('children: A2uiChildList() emits the ChildList union', () {
      final Map<String, Object?> schema = emit(
        fieldKindLibrary,
        'RefComponent',
      );
      expectSchema(property(schema, 'items'), <String, Object?>{
        ...childList(),
        'description': 'The children',
      });
    });

    test('action: A2uiAction() emits the Action union', () {
      final Map<String, Object?> schema = emit(
        fieldKindLibrary,
        'RefComponent',
      );
      expectSchema(property(schema, 'onPress'), <String, Object?>{
        ...action(),
        'description': 'What to do',
      });
    });

    test('a nested props class emits a plain object by default', () {
      final Map<String, Object?> schema = emit(
        fieldKindLibrary,
        'NestedComponent',
      );
      final Map<String, Object?> header = property(schema, 'header');
      expect(
        header['oneOf'],
        isNull,
        reason:
            'nested props are literal-only; whole-value '
            'DataBinding/FunctionCall unions are not supported by a2ui_core '
            '0.10.0 (A2UIGEN_ISSUE #2, §4 — the bindable opt-in is gone)',
      );
      expectSchema(header, <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'title': <String, Object?>{
            ...dynamicString(),
            'description': 'The title',
          },
          'span': <String, Object?>{...dynamicNumber(), 'default': 1},
        },
        'required': <Object?>['title'],
        'description': 'The header row',
      });
    });

    test('List<NestedProps> emits a plain array by default', () {
      final Map<String, Object?> schema = emit(
        fieldKindLibrary,
        'NestedComponent',
      );
      final Map<String, Object?> tabs = property(schema, 'tabs');
      expect(
        tabs['oneOf'],
        isNull,
        reason:
            'array-of-nested-props is literal-only; whole-value binding is '
            'not supported by a2ui_core 0.10.0 (A2UIGEN_ISSUE #2, §4)',
      );
      expectSchema(tabs, <String, Object?>{
        'type': 'array',
        'items': <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'title': <String, Object?>{
              ...dynamicString(),
              'description': 'The title',
            },
            'span': <String, Object?>{...dynamicNumber(), 'default': 1},
          },
          'required': <Object?>['title'],
        },
        'description': 'The tabs',
      });
    });
  });

  group('bindable is not supported (§4 GATE)', () {
    test('bindable: true on a nested prop fails the build, names the field and '
        'a2ui_core 0.10.0', () {
      expect(
        () => read(fieldKindLibrary, 'BindableTrueComponent'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(
              contains('BindableTrueComponent'),
              contains('header'),
              contains('bindable'),
              contains('not supported by a2ui_core 0.10.0'),
            ),
          ),
        ),
      );
    });

    test('bindable: false fails too — the key is gone, not defaulted off', () {
      expect(
        () => read(fieldKindLibrary, 'BindableFalseComponent'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(
              contains('BindableFalseComponent'),
              contains('tabs'),
              contains('bindable'),
              contains('not supported by a2ui_core 0.10.0'),
            ),
          ),
        ),
      );
    });
  });

  group('description and default passthrough', () {
    test('the Dart default becomes the schema default per scalar kind', () {
      final Map<String, Object?> schema = emit(
        fieldKindLibrary,
        'DefaultsComponent',
      );
      expect(property(schema, 'variant')['default'], 'body');
      expect(property(schema, 'count')['default'], 3);
      expect(property(schema, 'ratio')['default'], 1.5);
      expect(property(schema, 'striped')['default'], false);
      expect(property(schema, 'tags')['default'], <Object?>['a', 'b']);
    });

    test('a field without a default emits no default key', () {
      final Map<String, Object?> schema = emit(
        fieldKindLibrary,
        'EnumComponent',
      );
      expect(property(schema, 'five').containsKey('default'), isFalse);
    });

    test('a field without a description emits no description key', () {
      final Map<String, Object?> schema = emit(
        fieldKindLibrary,
        'EnumComponent',
      );
      expect(property(schema, 'five').containsKey('description'), isFalse);
    });
  });

  group('hand-built PropsModels', () {
    test('a number list emits a bindable array union (A2UIGEN_ISSUE #3)', () {
      final PropsModel model = PropsModel(
        componentName: 'Sparkline',
        componentClassName: 'SparklineComponent',
        componentBaseName: r'$SparklineComponent',
        propsClassName: 'SparklineProps',
        builderName: 'build',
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
      );
      final Map<String, Object?> schema = SchemaAssembler().emit(model);
      final List<Object?> members =
          property(schema, 'values')['oneOf']! as List<Object?>;
      expect(members, hasLength(3));
      expectSchema(members[0]! as Map<String, Object?>, <String, Object?>{
        'type': 'array',
        'items': dynamicNumberRef(),
      }, reason: 'the literal array member carries DynamicNumber items');
      expectSchema(members[1]! as Map<String, Object?>, binding());
      expectSchema(members[2]! as Map<String, Object?>, call());

      expect(
        property(schema, 'levels')['oneOf'],
        members,
        reason:
            'List<int> emits the same DynamicNumber union — int-ness '
            'never reaches the schema',
      );
    });

    test(
      'a writable enum emits the bindable enum union (A2UIGEN_ISSUE #4)',
      () {
        final PropsModel model = PropsModel(
          componentName: 'RangePicker',
          componentClassName: 'RangePickerComponent',
          componentBaseName: r'$RangePickerComponent',
          propsClassName: 'RangePickerProps',
          builderName: 'build',
          fields: <PropFieldEntry>[
            PropFieldEntry(
              name: 'range',
              kind: PropFieldKind.writable,
              required: false,
              nullable: true,
              enumTypeName: 'ChartRange',
              enumWireValues: const <String>['week', 'month', 'year'],
              enumMemberNames: const <String>['week', 'month', 'year'],
            ),
          ],
        );
        final Map<String, Object?> schema = SchemaAssembler().emit(model);
        final List<Object?> members =
            property(schema, 'range')['oneOf']! as List<Object?>;
        expect(members, hasLength(3));
        expectSchema(members[0]! as Map<String, Object?>, <String, Object?>{
          'type': 'string',
          'enum': <Object?>['week', 'month', 'year'],
        }, reason: 'the literal member is the published enum list shape');
        expectSchema(members[1]! as Map<String, Object?>, binding());
        expectSchema(members[2]! as Map<String, Object?>, call());
      },
    );

    test('emits from a model constructed without the analyzer', () {
      final PropsModel model = PropsModel(
        componentName: 'Badge',

        componentClassName: 'BadgeComponent',
        componentBaseName: r'$BadgeComponent',
        propsClassName: 'BadgeProps',

        builderName: 'build',
        allowedChildren: const <String>[],
        fields: <PropFieldEntry>[
          PropFieldEntry(
            name: 'label',
            kind: PropFieldKind.string,
            required: true,
            nullable: true,
            description: 'The badge label',
            scalar: ScalarType.string,
          ),
          PropFieldEntry(
            name: 'tone',
            kind: PropFieldKind.enumerated,
            required: false,
            nullable: true,
            enumTypeName: 'BadgeTone',
            enumWireValues: const <String>['info', 'warn'],
            enumMemberNames: const <String>['info', 'warn'],
            defaultValue: 'info',
          ),
          PropFieldEntry(
            name: 'count',
            kind: PropFieldKind.writable,
            required: false,
            nullable: true,
            scalar: ScalarType.number,
          ),
        ],
      );

      expectSchema(SchemaAssembler().emit(model), <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'component': <String, Object?>{'const': 'Badge'},
          'label': <String, Object?>{
            ...dynamicString(),
            'description': 'The badge label',
          },
          'tone': <String, Object?>{
            'type': 'string',
            'enum': <Object?>['info', 'warn'],
            'default': 'info',
          },
          'count': dynamicNumber(),
          'weight': weightProperty(),
        },
        'required': <Object?>['component', 'label'],
      });
    });

    test('a numberList inside nested props emits the top-level union (symmetry)', () {
      final PropsModel chart = PropsModel(
        componentName: 'Chart',
        componentClassName: 'ChartComponent',
        componentBaseName: r'$ChartComponent',
        propsClassName: 'ChartProps',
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
        ],
      );
      PropsModel host(PropFieldKind kind) => PropsModel(
        componentName: 'Dashboard',
        componentClassName: 'DashboardComponent',
        componentBaseName: r'$DashboardComponent',
        propsClassName: 'DashboardProps',
        builderName: 'build',
        fields: <PropFieldEntry>[
          PropFieldEntry(
            name: kind == PropFieldKind.nestedProps ? 'chart' : 'charts',
            kind: kind,
            required: true,
            nullable: false,
            nested: chart,
          ),
        ],
      );

      final Map<String, Object?> topLevel = SchemaAssembler().emit(chart);
      final List<Object?> topMembers =
          property(topLevel, 'values')['oneOf']! as List<Object?>;

      for (final PropFieldKind kind in <PropFieldKind>[
        PropFieldKind.nestedProps,
        PropFieldKind.arrayOfNestedProps,
      ]) {
        final Map<String, Object?> schema = SchemaAssembler().emit(host(kind));
        final String hostName = kind == PropFieldKind.nestedProps
            ? 'chart'
            : 'charts';
        Map<String, Object?> nestedObject = property(schema, hostName);
        if (kind == PropFieldKind.arrayOfNestedProps) {
          expect(nestedObject['type'], 'array');
          nestedObject = nestedObject['items']! as Map<String, Object?>;
        }
        expectSchema(
          nestedObject,
          <String, Object?>{
            'type': 'object',
            'properties': <String, Object?>{
              'values': property(topLevel, 'values'),
              'levels': property(topLevel, 'levels'),
            },
            'required': <Object?>['values'],
          },
          reason:
              'the nested object carries the nested model\'s fields, with no '
              'component discriminator and no weight',
        );
        final Map<String, Object?> nestedValues = property(
          nestedObject,
          'values',
        );
        expectSchema(
          nestedValues,
          property(topLevel, 'values'),
          reason:
              'a numberList nested inside props emits the SAME bindable array '
              'union as the same field at the top level: oneOf of an array of '
              'bare DynamicNumber items, a DataBinding and a FunctionCall',
        );
        expect(
          nestedValues['oneOf']! as List<Object?>,
          topMembers,
          reason: 'the union members are identical, not merely equivalent',
        );
      }
    });

    test('a nested model built by hand emits its object schema', () {
      final PropsModel nested = PropsModel(
        componentName: 'Tab',
        componentClassName: 'TabComponent',
        componentBaseName: r'$TabComponent',
        propsClassName: 'TabProps',
        builderName: '',
        fields: <PropFieldEntry>[
          PropFieldEntry(
            name: 'title',
            kind: PropFieldKind.string,
            required: true,
            nullable: false,
            scalar: ScalarType.string,
          ),
        ],
      );
      final PropsModel model = PropsModel(
        componentName: 'Tabs',
        componentClassName: 'TabsComponent',
        componentBaseName: r'$TabsComponent',
        propsClassName: 'TabsProps',

        builderName: 'build',
        fields: <PropFieldEntry>[
          PropFieldEntry(
            name: 'tabs',
            kind: PropFieldKind.arrayOfNestedProps,
            required: true,
            nullable: false,
            nested: nested,
          ),
        ],
      );
      final Map<String, Object?> schema = SchemaAssembler().emit(model);
      expectSchema(property(schema, 'tabs'), <String, Object?>{
        'type': 'array',
        'items': <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{'title': dynamicString()},
          'required': <Object?>['title'],
        },
      });
      expect(schema['required'], <Object?>['component', 'tabs']);
    });
  });

  group('emitArgs structural rules', () {
    test('emits no component discriminator and no component in required', () {
      final Map<String, Object?> schema = emitArgs(
        argsLibrary,
        'StructuralFunction',
      );
      expect(
        properties(schema).containsKey('component'),
        isFalse,
        reason:
            'the args schema has no component discriminator: the '
            'FunctionApi carries the name',
      );
      expect(
        schema['required'],
        isNot(contains('component')),
        reason: 'required lists only the args fields — no component prefix',
      );
    });

    test(
      'emits no weight property and records no Weight catalog definition',
      () {
        final SchemaAssembler assembler = SchemaAssembler();
        final Map<String, Object?> schema = emitArgsWith(
          assembler,
          argsLibrary,
          'StructuralFunction',
        );
        expect(
          properties(schema).containsKey('weight'),
          isFalse,
          reason:
              'weight belongs to a component inside a Row/Column; a '
              'function argument never carries it',
        );
        expect(
          assembler.lastCatalogDefinitions,
          isNot(contains('Weight')),
          reason:
              'an args emit must not record the Weight def (null, or a map '
              'without Weight — the catalog composition must not gain it from '
              'a function)',
        );
      },
    );

    test('the Weight recording from a previous component emit is reset by an '
        'args emit', () {
      final SchemaAssembler assembler = SchemaAssembler();
      assembler.emit(read(textLibrary, 'TextComponent'));
      expect(
        assembler.lastCatalogDefinitions,
        contains('Weight'),
        reason: 'precondition: the component emit records Weight',
      );
      emitArgsWith(assembler, argsLibrary, 'NoRequiredFunction');
      expect(
        assembler.lastCatalogDefinitions,
        isNot(contains('Weight')),
        reason: 'the args emit resets the recording: no Weight survives it',
      );
    });

    test('the args schema carries unevaluatedProperties false at the top', () {
      final Map<String, Object?> schema = emitArgs(
        argsLibrary,
        'StructuralFunction',
      );
      expect(
        schema['unevaluatedProperties'],
        false,
        reason:
            'all 14 published function schemas close the args object '
            'with unevaluatedProperties: false',
      );
      expect(
        schema.containsKey('additionalProperties'),
        isFalse,
        reason:
            'the published args schemas spell unevaluatedProperties, not '
            'additionalProperties',
      );
    });

    test('required lists the args fields in declaration order', () {
      final Map<String, Object?> schema = emitArgs(
        argsLibrary,
        'StructuralFunction',
      );
      expect(
        schema['required'],
        <Object?>['text', 'ratio', 'enabled', 'tags'],
        reason:
            'required is the model\'s required fields in '
            'constructor-parameter declaration order, no component prefix',
      );
    });

    test(
      'an args class with no required fields emits an empty required list',
      () {
        final Map<String, Object?> schema = emitArgs(
          argsLibrary,
          'NoRequiredFunction',
        );
        expect(
          schema['required'],
          isEmpty,
          reason:
              'unlike a component (which always requires `component`), an '
              'args schema with no required fields requires nothing',
        );
      },
    );

    test('field kinds emit identically to the component emit (minus '
        'component and weight)', () {
      final Map<String, Object?> schema = emitArgs(
        argsLibrary,
        'StructuralFunction',
      );
      expectSchema(property(schema, 'text'), <String, Object?>{
        ...dynamicString(),
        'description': 'A string',
      });
      expectSchema(property(schema, 'ratio'), <String, Object?>{
        ...dynamicNumber(),
        'description': 'A number',
      });
      expectSchema(property(schema, 'enabled'), <String, Object?>{
        ...dynamicBoolean(),
        'description': 'A flag',
      });
      expectSchema(property(schema, 'tags'), <String, Object?>{
        ...dynamicStringList(),
        'description': 'Tags',
      });
      expectSchema(property(schema, 'align'), <String, Object?>{
        'type': 'string',
        'description': 'How to align',
        'enum': <Object?>['left', 'right'],
        'default': 'right',
      });
      expectSchema(
        property(schema, 'header'),
        <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'title': <String, Object?>{
              ...dynamicString(),
              'description': 'The title',
            },
            'span': <String, Object?>{...dynamicNumber(), 'default': 1},
          },
          'required': <Object?>['title'],
          'description': 'The header row',
        },
        reason:
            'a nested @A2uiGenProps arg is the same plain object the '
            'component emit produces by default (no component, no weight, no '
            'unevaluatedProperties inside a nested object)',
      );
      expectSchema(property(schema, 'tabs'), <String, Object?>{
        'type': 'array',
        'items': <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'title': <String, Object?>{
              ...dynamicString(),
              'description': 'The title',
            },
            'span': <String, Object?>{...dynamicNumber(), 'default': 1},
          },
          'required': <Object?>['title'],
        },
        'description': 'The tabs',
      });
      expectSchema(property(schema, 'query'), <String, Object?>{
        ...dynamicString(),
        'description': 'Two-way string',
      });
      expectSchema(property(schema, 'body'), <String, Object?>{
        ...child(),
        'description': 'The single child',
      });
      expectSchema(property(schema, 'onPress'), <String, Object?>{
        ...action(),
        'description': 'What to do',
      });
    });

    test('the any-shaped property emits a bare description-only map', () {
      final Map<String, Object?> schema = emitArgs(
        argsLibrary,
        'PassthroughFunction',
      );
      expectSchema(
        property(schema, 'value'),
        <String, Object?>{'description': 'The value to check'},
        reason:
            'the any/untyped shape is the bare {description} map: no '
            'type, no commonTypesRef marker',
      );
    });

    test('the minimum passthrough emits integer plus minimum', () {
      final Map<String, Object?> schema = emitArgs(
        argsLibrary,
        'PassthroughFunction',
      );
      expectSchema(
        property(schema, 'min'),
        <String, Object?>{
          'type': 'integer',
          'minimum': 0,
          'description': 'The minimum length',
        },
        reason:
            'the codec schema is the field base (D18): MinCodec\'s schema on '
            'an int field emits integer + minimum (NOT the DynamicNumber '
            'union): the published length args are plain integers',
      );
    });

    test('the minItems passthrough emits array plus items plus minItems', () {
      final Map<String, Object?> schema = emitArgs(
        argsLibrary,
        'PassthroughFunction',
      );
      expectSchema(
        property(schema, 'values'),
        <String, Object?>{
          'type': 'array',
          'items': ref('DynamicBoolean'),
          'minItems': 2,
          'description': 'The values to combine',
        },
        reason:
            'the codec schema is the field base (D18): TwoBoolListCodec on a '
            'List<bool> field emits the array shape with items as the BARE '
            'commonTypesRef marker (the published and/or shape, '
            'catalog.g.dart:1294) and minItems verbatim',
      );
    });

    test('the oneOf passthrough emits the member list verbatim', () {
      final Map<String, Object?> schema = emitArgs(
        argsLibrary,
        'PassthroughFunction',
      );
      expectSchema(
        property(schema, 'url'),
        <String, Object?>{
          'oneOf': <Object?>[
            <String, Object?>{'type': 'string', 'format': 'uri'},
            <String, Object?>{r'$ref': r'common_types.json#/$defs/DataBinding'},
            <String, Object?>{
              r'$ref': r'common_types.json#/$defs/FunctionCall',
            },
          ],
          'description': 'The URL to open',
        },
        reason:
            'call: A2uiCall(oneOf:) emits the declared member list verbatim '
            '(the members are wire-form \$refs authored by the developer)',
      );
    });

    test(
      'the DynamicValue property routes through the common fallback table',
      () {
        final Map<String, Object?> schema = emitArgs(
          argsLibrary,
          'PassthroughFunction',
        );
        expectSchema(
          property(schema, 'dateValue'),
          <String, Object?>{...dynamicValue(), 'description': 'The date value'},
          reason:
              'a DynamicValue-shaped arg emits the commonSchemaFallback('
              '"dynamicValue") union carrying the commonTypesRef marker',
        );
        final Map<String, Object?> wire = emitArgsWire(
          argsLibrary,
          'PassthroughFunction',
        );
        expect(
          property(wire, 'dateValue'),
          <String, Object?>{
            r'$ref': r'common_types.json#/$defs/DynamicValue',
            'description': 'The date value',
          },
          reason:
              'the wire form unbundles the marker to the published $ref '
              'shape, keeping the description',
        );
      },
    );

    test('the anyOf escape hatch emits at the args-schema top level', () {
      final FunctionModel model = FunctionModel(
        functionName: 'length',
        argsClassName: 'LengthArgs',
        functionClassName: 'LengthFunction',
        functionBaseName: r'$LengthFunction',
        bodyName: 'call',
        bodyReturnType: 'ValidationResult',
        fields: <PropFieldEntry>[
          PropFieldEntry(
            name: 'value',
            kind: PropFieldKind.string,
            scalar: ScalarType.string,
            required: true,
            description: 'The value to validate',
            nullable: true,
          ),
          PropFieldEntry(
            name: 'min',
            kind: PropFieldKind.number,
            scalar: ScalarType.number,
            required: false,
            description: 'The minimum length',
            nullable: true,
            isInteger: true,
          ),
          PropFieldEntry(
            name: 'max',
            kind: PropFieldKind.number,
            scalar: ScalarType.number,
            required: false,
            description: 'The maximum length',
            nullable: true,
            isInteger: true,
          ),
        ],
        returnType: A2uiReturnType.validationResult,
        description: 'Checks that the value is within a range.',
        topAnyOf: <Object?>[
          <String, Object?>{
            'required': <Object?>['min'],
          },
          <String, Object?>{
            'required': <Object?>['max'],
          },
        ],
      );
      final SchemaAssembler assembler = SchemaAssembler();
      final Map<String, Object?> schema = assembler.emitArgs(model);
      expect(
        schema['anyOf'],
        equals(<Object?>[
          <String, Object?>{
            'required': <Object?>['min'],
          },
          <String, Object?>{
            'required': <Object?>['max'],
          },
        ]),
        reason:
            'the declared anyOf branch list must reach the top level '
            'verbatim',
      );
      final Map<String, Object?> wire = assembler.emitArgsWire(model);
      expect(
        wire['anyOf'],
        equals(schema['anyOf']),
        reason:
            'anyOf sits outside any marker, so _unbundleMarkers '
            'preserves it',
      );
    });

    test('the marker form round-trips to the wire form like the component '
        'goldens', () {
      final SchemaAssembler markerEmitter = SchemaAssembler();
      final Map<String, Object?> markers = emitArgsWith(
        markerEmitter,
        argsLibrary,
        'StructuralFunction',
      );
      final Map<String, Object?> wire = emitArgsWire(
        argsLibrary,
        'StructuralFunction',
      );
      expect(
        _unbundleMarkers(markers, const <String, Object?>{}),
        equals(wire),
        reason:
            'the args marker form, run through the _unbundleMarkers '
            'replica, must equal the assembler\'s own wire form',
      );

      expect(property(wire, 'text'), <String, Object?>{
        r'$ref': r'common_types.json#/$defs/DynamicString',
        'description': 'A string',
      });
      expect(wire['unevaluatedProperties'], false);
      expect(properties(wire).containsKey('weight'), isFalse);
      expect(properties(wire).containsKey('component'), isFalse);
    });

    test('a hand-built FunctionModel emits without the analyzer', () {
      final FunctionModel model = FunctionModel(
        functionName: 'formatPrice',
        functionClassName: 'FormatPriceFunction',
        functionBaseName: r'$FormatPriceFunction',
        argsClassName: 'FormatPriceArgs',

        bodyName: 'call',
        bodyReturnType: 'String',
        returnType: A2uiReturnType.string,
        description: 'Formats an amount as currency.',
        fields: <PropFieldEntry>[
          PropFieldEntry(
            name: 'value',
            kind: PropFieldKind.number,
            required: true,
            nullable: false,
            description: 'The amount',
            scalar: ScalarType.number,
          ),
          PropFieldEntry(
            name: 'currency',
            kind: PropFieldKind.string,
            required: false,
            nullable: true,
          ),
        ],
      );
      expectSchema(SchemaAssembler().emitArgs(model), <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'value': <String, Object?>{
            ...dynamicNumber(),
            'description': 'The amount',
          },
          'currency': dynamicString(),
        },
        'required': <Object?>['value'],
        'unevaluatedProperties': false,
      });
    });
  });

  group('the @call whitelist prop contract', () {
    String defRefOf(Map<String, Object?> commandProperty) {
      expect(
        commandProperty.containsKey('catalogDefRef'),
        isTrue,
        reason:
            'a call: A2uiCall(calls:, callOnly) prop must emit a catalogDefRef '
            'marker, got '
            '${commandProperty.keys}',
      );
      final Object? marker = commandProperty['catalogDefRef'];
      expect(
        marker,
        isA<String>(),
        reason: 'the catalogDefRef marker must be a String, got $marker',
      );
      final String ref = marker! as String;
      expect(
        ref,
        startsWith(r'#/$defs/'),
        reason: 'the marker must reference a catalog definition: $ref',
      );
      return ref;
    }

    Map<String, Object?> defFor(
      SchemaAssembler assembler,
      Map<String, Object?> schema,
    ) {
      final Map<String, Object?> commandProperty = property(schema, 'command');
      final String ref = defRefOf(commandProperty);
      final Map<String, Object?>? defs = assembler.lastCatalogDefinitions;
      expect(
        defs,
        isA<Map<String, Object?>>(),
        reason:
            'the whitelist def must be recorded in lastCatalogDefinitions '
            '(the same channel weight uses), otherwise the marker never '
            'resolves',
      );
      final String defName = ref.substring(r'#/$defs/'.length);
      expect(
        defs!.containsKey(defName),
        isTrue,
        reason:
            'lastCatalogDefinitions has no "$defName" (the marker points at '
            '${defs.keys})',
      );
      final Object? def = defs[defName];
      expect(
        def,
        isA<Map<String, Object?>>(),
        reason: 'the "$defName" definition is not a schema map: $def',
      );
      return def! as Map<String, Object?>;
    }

    test('the fixture\'s spec is the assembler\'s own args schema', () {
      expectSchema(
        emitArgs(callWhitelistLibrary, 'GreetFunction'),
        kExpectedGreetArgsSchema,
      );
      expectSchema(
        emitArgsWire(callWhitelistLibrary, 'GreetFunction'),
        kExpectedGreetArgsSchema,
      );
    });

    test('the whitelist prop emits a catalogDefRef marker and no union', () {
      final SchemaAssembler assembler = SchemaAssembler();
      final Map<String, Object?> schema = assembler.emit(
        read(callWhitelistLibrary, 'CommandComponent'),
      );
      final Map<String, Object?> command = property(schema, 'command');
      final String ref = defRefOf(command);

      expect(
        command,
        equals(<String, Object?>{
          'catalogDefRef': ref,
          'description': 'The command',
        }),
        reason:
            'the whitelist prop is the catalogDefRef marker plus the '
            'annotation keywords: no oneOf, no commonTypesRef, no type',
      );
      expect(
        command.containsKey('oneOf'),
        isFalse,
        reason: 'the literal and @path branches must be gone from the prop',
      );
      expect(
        command.containsKey('commonTypesRef'),
        isFalse,
        reason:
            'the prop must not reference a common type: the call union is '
            'catalog-local',
      );

      final Map<String, Object?> def = defFor(assembler, schema);
      final Map<String, Object?> callShape = kExpectedCallShape(
        'greet',
        kExpectedGreetArgsSchema,
      );
      expect(
        def['oneOf'],
        equals(<Object?>[callShape]),
        reason:
            'the def is a oneOf with one closed call shape per whitelisted '
            'function: {"@call": {"const": "greet"}, "args": <spec args>}',
      );
    });

    test('the call shape is closed and discriminates on the const name', () {
      final SchemaAssembler assembler = SchemaAssembler();
      final Map<String, Object?> schema = assembler.emit(
        read(callWhitelistLibrary, 'CommandComponent'),
      );
      final Map<String, Object?> def = defFor(assembler, schema);
      expect(
        def['oneOf'],
        isA<List<Object?>>(),
        reason:
            'the whitelist def body must be a oneOf of the closed call shapes '
            '(the prop keeps no union of its own): ${def.keys}',
      );
      final List<Object?> members = def['oneOf']! as List<Object?>;
      expect(members, hasLength(1));
      final Object? raw = members.single;
      expect(
        raw,
        isA<Map<String, Object?>>(),
        reason: 'the oneOf member must be a schema map: $raw',
      );
      final Map<String, Object?> shape = raw! as Map<String, Object?>;

      expect(
        shape['type'],
        equals('object'),
        reason: 'a call shape is an object',
      );
      final Map<String, Object?> props =
          shape['properties']! as Map<String, Object?>;
      expect(
        props['@call'],
        equals(<String, Object?>{'const': 'greet'}),
        reason:
            'the @call discriminator is the CONST of the function name from '
            'FunctionSpec.name — not the published free-form '
            r"{type: 'string'}",
      );
      expect(
        props['args'],
        equals(kExpectedGreetArgsSchema),
        reason:
            'args is the whitelisted function\'s own argumentSchemaMap, '
            'verbatim (the wire form the generated spec carries)',
      );
      expect(
        shape['required'],
        equals(<Object?>['@call', 'args']),
        reason: 'both keys are required',
      );
      expect(
        shape['additionalProperties'],
        isFalse,
        reason: 'callOnly means closed',
      );
    });

    test('the whitelist prop unbundles to a bare local ref on the wire', () {
      final PropsModel model = read(callWhitelistLibrary, 'CommandComponent');
      final SchemaAssembler assembler = SchemaAssembler();
      final Map<String, Object?> markerForm = assembler.emit(model);
      final String ref = defRefOf(property(markerForm, 'command'));

      expectSchema(SchemaAssembler().emitWire(model), <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'component': <String, Object?>{'const': 'Command'},
          'command': <String, Object?>{
            r'$ref': ref,
            'description': 'The command',
          },
          'weight': kExpectedWireWeight,
        },
        'required': <Object?>['component'],
      }, reason: 'the wire form unbundles catalogDefRef to $ref');

      expectSchema(
        _unbundleMarkers(markerForm, assembler.lastCatalogDefinitions!)
            as Map<String, Object?>,
        <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'component': <String, Object?>{'const': 'Command'},
            'command': <String, Object?>{
              r'$ref': ref,
              'description': 'The command',
            },
            'weight': kExpectedWireWeight,
          },
          'required': <Object?>['component'],
        },
        reason:
            'the marker form round-tripped through _unbundleMarkers must '
            'agree with emitWire',
      );
    });

    test('a prop without a call: carrier keeps the bare any shape', () {
      final SchemaAssembler assembler = SchemaAssembler();
      final Map<String, Object?> schema = assembler.emit(
        read(callWhitelistLibrary, 'PlainCommandComponent'),
      );
      expectSchema(
        property(schema, 'command'),
        <String, Object?>{'description': 'The command'},
        reason:
            'without a call: carrier the any carrier keeps its published '
            'bare {description} shape',
      );
      expect(
        assembler.lastCatalogDefinitions,
        equals(kExpectedCatalogDefinitions),
        reason: 'no whitelist def is recorded for a plain any prop',
      );
    });

    test('the whitelist def carries no per-prop annotation keyword', () {
      final SchemaAssembler assembler = SchemaAssembler();
      final Map<String, Object?> schema = assembler.emit(
        read(callWhitelistLibrary, 'CommandComponent'),
      );
      final Map<String, Object?> def = defFor(assembler, schema);
      for (final String keyword in _annotationKeywords) {
        expect(
          def.containsKey(keyword),
          isFalse,
          reason:
              'the whitelist def must stay prop-independent: "$keyword" '
              'belongs on the property, not on the shared def',
        );
      }
    });

    test(
      'the reader threads the whitelist and the contract onto the entry',
      () {
        final PropsModel model = read(callWhitelistLibrary, 'CommandComponent');
        final PropFieldEntry entry = model.fields.singleWhere(
          (PropFieldEntry f) => f.name == 'command',
        );

        final Object? calls = callsOf(
          entry,
          'calls: [GreetFunction.spec] must reach '
          'PropFieldEntry.calls: add `final List<FunctionSpec>? calls;` to '
          'PropFieldEntry and thread it in PropClassifier.readField',
        );
        expect(
          calls,
          isA<List<Object?>>(),
          reason:
              'the whitelist must arrive as the annotated FunctionSpec list',
        );
        final List<Object?> whitelist = calls! as List<Object?>;
        expect(
          whitelist,
          hasLength(1),
          reason: 'the fixture whitelists exactly one function',
        );
        final FunctionSpec spec = whitelist.single as FunctionSpec;
        expect(
          spec.name,
          equals('greet'),
          reason:
              'the whitelist entry is the FunctionSpec read off the annotation '
              "const (spec.name is the @call discriminator's source) — not a "
              'String and not a Type token',
        );

        final CallContract contract = contractOf(
          entry,
          'contract: CallContract.callOnly must reach '
          'PropFieldEntry.contract: add `final CallContract? contract;` '
          'to PropFieldEntry and thread it in PropClassifier.readField',
        ) as CallContract;
        expect(
          <Object?>[
            contract.allowLiteral,
            contract.allowBinding,
            contract.allowCall,
            contract.additionalProperties,
          ],
          equals(<Object?>[false, false, true, false]),
          reason:
              'callOnly is the closed form: literal off, binding off, call on, '
              'and no extra keys on a call shape',
        );
      },
    );

    test('a prop with no call: carrier reports them as null', () {
      final PropsModel model = read(
        callWhitelistLibrary,
        'PlainCommandComponent',
      );
      final PropFieldEntry entry = model.fields.singleWhere(
        (PropFieldEntry f) => f.name == 'command',
      );
      final String missing =
          'a prop with no call: carrier must still report both keys on '
          'PropFieldEntry (null) — the assembler branches on them';
      expect(
        callsOf(entry, missing),
        isNull,
        reason: 'no call: carrier => no whitelist',
      );
      expect(
        contractOf(entry, missing),
        isNull,
        reason: 'no contract: => the kind keeps its own shape',
      );
    });
  });

  group('the @call whitelist reads a const alias (Step 3 regression)', () {
    String defNameOf(String ref) => ref.substring(r'#/$defs/'.length);

    Map<String, Object?> aliasedDefFor(
      SchemaAssembler assembler,
      Map<String, Object?> schema,
    ) {
      final Map<String, Object?> command = property(schema, 'command');
      final Object? marker = command['catalogDefRef'];
      expect(
        marker,
        isA<String>(),
        reason:
            'calls: [AliasedGreetFunction.spec] must emit a '
            'catalogDefRef marker, not the bare any shape. Got keys '
            '${command.keys} — the spec did not survive the reader fold. On the '
            'constant route the suspect is const_eval.functionSpecFromObject '
            '(it does not resolve a const alias to another class\'s const '
            'field); on the declaration-AST route it is the fallback '
            'PropAnnotation, which sets neither calls: nor contract:.',
      );
      final String ref = marker! as String;
      expect(
        ref,
        startsWith(r'#/$defs/'),
        reason: 'the marker must reference a catalog definition: $ref',
      );
      final Map<String, Object?>? defs = assembler.lastCatalogDefinitions;
      expect(
        defs,
        isA<Map<String, Object?>>(),
        reason: 'the whitelist def must be recorded in lastCatalogDefinitions',
      );
      final Object? def = defs![defNameOf(ref)];
      expect(
        def,
        isA<Map<String, Object?>>(),
        reason: 'lastCatalogDefinitions has no entry for "$ref" (${defs.keys})',
      );
      return def! as Map<String, Object?>;
    }

    Map<String, Object?> directDefFor(
      SchemaAssembler assembler,
      Map<String, Object?> schema,
    ) {
      final Object? marker = property(schema, 'command')['catalogDefRef'];
      expect(
        marker,
        isA<String>(),
        reason: 'the direct-construction fixture must emit the marker: $marker',
      );
      final Map<String, Object?>? defs = assembler.lastCatalogDefinitions;
      expect(
        defs,
        isA<Map<String, Object?>>(),
        reason: 'the direct fixture must record its def',
      );
      final Object? def = defs![defNameOf(marker! as String)];
      expect(
        def,
        isA<Map<String, Object?>>(),
        reason: 'the direct fixture has no entry for "$marker"',
      );
      return def! as Map<String, Object?>;
    }

    test('the reader folds the aliased spec into a non-empty calls list', () {
      final PropsModel model = read(
        aliasedCallWhitelistLibrary,
        'AliasedCommandComponent',
      );
      final PropFieldEntry entry = model.fields.singleWhere(
        (PropFieldEntry f) => f.name == 'command',
      );

      final Object? calls = callsOf(
        entry,
        'calls: [AliasedGreetFunction.spec] must reach '
        'PropFieldEntry.calls: add the field and thread it in '
        'PropClassifier.readField',
      );
      expect(
        calls,
        isA<List<Object?>>(),
        reason:
            'calls: [AliasedGreetFunction.spec] must reach '
            'PropFieldEntry.calls — an alias to another class\'s const field '
            'is not a reason to fold the whole list to null',
      );
      final List<Object?> whitelist = calls! as List<Object?>;
      expect(
        whitelist,
        hasLength(1),
        reason: 'the fixture whitelists exactly one function',
      );

      final FunctionSpec spec = whitelist.single as FunctionSpec;
      expect(
        spec.name,
        equals('greet'),
        reason:
            "the aliased spec's FunctionSpec.name must fold to 'greet' — it is "
            "the @call discriminator's source. A null here means the alias "
            'resolved to nothing',
      );
      expect(
        spec.argumentSchemaMap,
        equals(kExpectedGreetArgsSchema),
        reason:
            'the aliased spec must carry the declaring base\'s '
            'argumentSchemaMap INTACT (every key, nested properties included) '
            '— not an empty or partial map',
      );

      final Object? contract = contractOf(
        entry,
        'contract: CallContract.callOnly must reach PropFieldEntry.contract '
        'for an aliased spec too',
      );
      expect(
        contract,
        isNotNull,
        reason: 'contract: CallContract.callOnly must survive the alias too',
      );
      final CallContract typedContract = contract as CallContract;
      expect(
        <Object?>[
          typedContract.allowLiteral,
          typedContract.allowBinding,
          typedContract.allowCall,
          typedContract.additionalProperties,
        ],
        equals(<Object?>[false, false, true, false]),
        reason: 'the folded contract is callOnly',
      );
    });

    test(
      'the aliased whitelist emits the catalogDefRef marker, not bare any',
      () {
        final SchemaAssembler assembler = SchemaAssembler();
        final Map<String, Object?> schema = assembler.emit(
          read(aliasedCallWhitelistLibrary, 'AliasedCommandComponent'),
        );
        final Map<String, Object?> command = property(schema, 'command');

        expect(
          command,
          isNot(equals(<String, Object?>{'description': 'The command'})),
          reason:
              'the bare any shape is the regression: an aliased FunctionSpec '
              'must not silently degrade the prop to {description} only',
        );

        final Map<String, Object?> def = aliasedDefFor(assembler, schema);
        expect(
          def['oneOf'],
          equals(<Object?>[
            kExpectedCallShape('greet', kExpectedGreetArgsSchema),
          ]),
          reason:
              'the aliased spec must produce the SAME whitelist def the direct '
              'construction does: one closed call shape, @call const "greet", '
              'args = the declaring base\'s argumentSchemaMap',
        );
      },
    );

    test('an alias chain several fields deep folds to the same spec', () {
      final SchemaAssembler assembler = SchemaAssembler();
      final Map<String, Object?> schema = assembler.emit(
        read(aliasedCallWhitelistLibrary, 'ChainedCommandComponent'),
      );
      final Map<String, Object?> def = aliasedDefFor(assembler, schema);
      expect(
        def['oneOf'],
        equals(<Object?>[
          kExpectedCallShape('greet', kExpectedGreetArgsSchema),
        ]),
        reason: 'the chained alias must reach the same closed call shape',
      );
    });

    test('the aliased def is byte-for-byte the direct-construction def', () {
      final SchemaAssembler aliased = SchemaAssembler();
      final Map<String, Object?> aliasedSchema = aliased.emit(
        read(aliasedCallWhitelistLibrary, 'AliasedCommandComponent'),
      );
      final SchemaAssembler direct = SchemaAssembler();
      final Map<String, Object?> directSchema = direct.emit(
        read(callWhitelistLibrary, 'CommandComponent'),
      );
      expect(
        aliasedDefFor(aliased, aliasedSchema),
        equals(directDefFor(direct, directSchema)),
        reason:
            'an aliased FunctionSpec and a direct construction of the same '
            'spec must emit the same whitelist def body',
      );
    });

    test(
      'the AST-fold route emits the same whitelist def for the aliased spec',
      () async {
        final LibraryElement astLibrary = await _resolveArgsHost(
          _kAstFoldWhitelistSource,
          'package:my_app/lib/ast_fold_command.dart',
          astRoute: true,
          extraFiles: <SyntheticFile>[
            SyntheticFile(
              'package:my_app/lib/greet_function.dart',
              _kAliasedGreetLibrary,
            ),
            SyntheticFile(
              'package:my_app/lib/greet_function.g.dart',
              _kAliasedGreetPart,
            ),
          ],
        );
        final SchemaAssembler assembler = SchemaAssembler();
        final Map<String, Object?> schema = assembler.emit(
          read(astLibrary, 'AstWhitelistComponent'),
        );
        final Map<String, Object?> def = aliasedDefFor(assembler, schema);
        expect(
          def['oneOf'],
          equals(<Object?>[
            kExpectedCallShape('greet', kExpectedAstGreetArgsSchema),
          ]),
          reason:
              'the declaration-AST fallback must fold the nested call: carrier '
              'and thread calls:/contract: so the '
              'whitelist def is emitted there too, not just on the constant route',
        );
      },
    );
  });

  group('the @call whitelist prop contract: multi-call and dedup', () {
    Map<String, Object?> prop(Map<String, Object?> schema, String name) {
      final Map<String, Object?> props =
          schema['properties']! as Map<String, Object?>;
      expect(
        props.containsKey(name),
        isTrue,
        reason: 'emitted schema has no property "$name": ${props.keys}',
      );
      return props[name]! as Map<String, Object?>;
    }

    String defRef(Map<String, Object?> schema, String name) {
      final Map<String, Object?> property = prop(schema, name);
      expect(
        property.containsKey('catalogDefRef'),
        isTrue,
        reason:
            'a call: A2uiCall(calls:, callOnly) prop must emit a catalogDefRef '
            'marker, got '
            '${property.keys}',
      );
      final Object? marker = property['catalogDefRef'];
      expect(
        marker,
        isA<String>(),
        reason: 'the catalogDefRef marker must be a String, got $marker',
      );
      final String ref = marker! as String;
      expect(
        ref,
        startsWith(r'#/$defs/'),
        reason: 'the marker must reference a catalog definition: $ref',
      );
      return ref;
    }

    Map<String, Object?> defOf(
      SchemaAssembler assembler,
      Map<String, Object?> schema,
      String name,
    ) {
      final String ref = defRef(schema, name);
      final Map<String, Object?>? defs = assembler.lastCatalogDefinitions;
      expect(
        defs,
        isA<Map<String, Object?>>(),
        reason:
            'the whitelist def must be recorded in lastCatalogDefinitions '
            '(the same channel weight uses)',
      );
      final String defName = ref.substring(r'#/$defs/'.length);
      expect(
        defs!.containsKey(defName),
        isTrue,
        reason:
            'lastCatalogDefinitions has no "$defName" (the marker points at '
            '${defs.keys})',
      );
      return defs[defName]! as Map<String, Object?>;
    }

    List<Object?> oneOfOf(
      SchemaAssembler assembler,
      Map<String, Object?> schema,
      String name,
    ) {
      final Map<String, Object?> def = defOf(assembler, schema, name);
      expect(
        def['oneOf'],
        isA<List<Object?>>(),
        reason:
            'the whitelist def body must be a oneOf of the closed call shapes: '
            '${def.keys}',
      );
      return def['oneOf']! as List<Object?>;
    }

    String? callNameOf(Object? member) {
      if (member is! Map<String, Object?>) return null;
      final Object? props = member['properties'];
      if (props is! Map<String, Object?>) return null;
      final Object? discriminator = props['@call'];
      if (discriminator is! Map<String, Object?>) return null;
      return discriminator['const']! as String;
    }

    Object? argsOf(Object? member) {
      if (member is! Map<String, Object?>) return null;
      final Object? props = member['properties'];
      if (props is! Map<String, Object?>) return null;
      return props['args'];
    }

    test('the fixture\'s second spec is the assembler\'s own args schema', () {
      expectSchema(
        emitArgs(multiCallLibrary, 'ShoutFunction'),
        kExpectedShoutArgsSchema,
      );
      expectSchema(
        emitArgsWire(multiCallLibrary, 'ShoutFunction'),
        kExpectedShoutArgsSchema,
      );
    });

    test('two whitelisted calls emit a oneOf with exactly two entries', () {
      final SchemaAssembler assembler = SchemaAssembler();
      final Map<String, Object?> schema = assembler.emit(
        read(multiCallLibrary, 'MultiCommandComponent'),
      );
      final List<Object?> members = oneOfOf(assembler, schema, 'command');

      expect(
        members,
        hasLength(2),
        reason:
            'one entry per whitelisted call — a def that collapses the list or '
            'emits one shared shape is wrong: $members',
      );
      expect(
        members.map(callNameOf).toList(),
        equals(<Object?>['greet', 'shout']),
        reason:
            'each entry discriminates on its OWN @call const, in the order the '
            'calls list declares them (declaration order, not sorted)',
      );
      expect(
        members.map(argsOf).toList(),
        equals(<Object?>[kExpectedGreetArgsSchema, kExpectedShoutArgsSchema]),
        reason:
            'each entry carries THAT function\'s own argumentSchemaMap '
            'verbatim — not one shared args schema, not the union of both',
      );
    });

    test('each multi-call entry is its own closed call shape', () {
      final SchemaAssembler assembler = SchemaAssembler();
      final Map<String, Object?> schema = assembler.emit(
        read(multiCallLibrary, 'MultiCommandComponent'),
      );
      final List<Object?> members = oneOfOf(assembler, schema, 'command');

      expect(
        members,
        equals(<Object?>[
          kExpectedCallShape('greet', kExpectedGreetArgsSchema),
          kExpectedCallShape('shout', kExpectedShoutArgsSchema),
        ]),
        reason:
            'the whole def body, entry for entry: type object, the const @call, '
            'the function\'s args, both keys required, additionalProperties '
            'false (callOnly means closed)',
      );
    });

    test('the oneOf follows the calls list order, not a sorted order', () {
      final SchemaAssembler assembler = SchemaAssembler();
      final Map<String, Object?> schema = assembler.emit(
        read(multiCallLibrary, 'SwappedCommandComponent'),
      );
      final List<Object?> members = oneOfOf(assembler, schema, 'command');

      expect(
        members.map(callNameOf).toList(),
        equals(<Object?>['shout', 'greet']),
        reason:
            'the calls list is the author\'s declaration order and the schema '
            'must preserve it (a sorted or name-keyed order silently rewrites '
            'the author\'s intent)',
      );
    });

    test('the multi-call prop\'s own map stays marker plus annotations', () {
      final SchemaAssembler assembler = SchemaAssembler();
      final Map<String, Object?> schema = assembler.emit(
        read(multiCallLibrary, 'MultiCommandComponent'),
      );
      final Map<String, Object?> command = prop(schema, 'command');
      final String ref = defRef(schema, 'command');

      expect(
        command,
        equals(<String, Object?>{
          'catalogDefRef': ref,
          'description': 'The command',
        }),
        reason:
            'N calls change nothing about the property: the union lives in the '
            'def, the property stays the marker plus the annotation keywords',
      );
    });

    test('two props with the same contract and calls share ONE def', () {
      final SchemaAssembler assembler = SchemaAssembler();
      final Map<String, Object?> schema = assembler.emit(
        read(multiCallLibrary, 'PairCommandComponent'),
      );

      final String leftRef = defRef(schema, 'left');
      final String rightRef = defRef(schema, 'right');
      expect(
        leftRef,
        equals(rightRef),
        reason:
            'identical (contract + calls) must resolve to the same def name, '
            'otherwise the catalog carries a duplicate: $leftRef vs $rightRef',
      );

      final Map<String, Object?>? emittedDefs =
          assembler.lastCatalogDefinitions;
      expect(
        emittedDefs,
        isA<Map<String, Object?>>(),
        reason: 'the emit records catalog \$defs (weight plus the whitelist)',
      );
      final Map<String, Object?> defs = emittedDefs!;
      expect(
        defs.keys.where((String name) => name != 'Weight'),
        hasLength(1),
        reason:
            'two identical whitelists must record exactly one def, got '
            '${defs.keys}',
      );
      expect(
        defs.keys,
        containsAll(<String>['Weight', leftRef.substring(r'#/$defs/'.length)]),
        reason: 'the shared def is recorded under the name both markers name',
      );
      expect(
        defs['Weight'],
        equals(kExpectedWeightDefinition),
        reason: 'the shared Weight def is unaffected by the whitelist defs',
      );
    });

    test('a different calls set gets its own def', () {
      final SchemaAssembler pairEmitter = SchemaAssembler();
      final Map<String, Object?> pairSchema = pairEmitter.emit(
        read(multiCallLibrary, 'PairCommandComponent'),
      );
      final SchemaAssembler singleEmitter = SchemaAssembler();
      final Map<String, Object?> singleSchema = singleEmitter.emit(
        read(multiCallLibrary, 'SingleCommandComponent'),
      );

      final String pairRef = defRef(pairSchema, 'left');
      final String singleRef = defRef(singleSchema, 'command');
      expect(
        singleRef,
        isNot(equals(pairRef)),
        reason:
            'a one-call whitelist and a two-call whitelist are different '
            'contracts on the wire: sharing a def would silently widen one of '
            'them ($singleRef == $pairRef)',
      );
      expect(
        oneOfOf(singleEmitter, singleSchema, 'command'),
        equals(<Object?>[
          kExpectedCallShape('greet', kExpectedGreetArgsSchema),
        ]),
        reason: 'the subset prop\'s def carries exactly its own one call',
      );
    });

    test('one model with two different whitelists records two defs', () {
      final SchemaAssembler assembler = SchemaAssembler();
      final Map<String, Object?> schema = assembler.emit(
        read(multiCallLibrary, 'FormCommandComponent'),
      );

      final String sendRef = defRef(schema, 'send');
      final String shoutRef = defRef(schema, 'shoutOnly');
      expect(
        sendRef,
        isNot(equals(shoutRef)),
        reason: 'two different whitelists in one model are two defs',
      );

      final Map<String, Object?> defs = assembler.lastCatalogDefinitions!;
      expect(
        defs.keys.where((String name) => name != 'Weight').toSet(),
        equals(<String>{
          sendRef.substring(r'#/$defs/'.length),
          shoutRef.substring(r'#/$defs/'.length),
        }),
        reason:
            'exactly the two defs the two markers name, plus Weight: '
            '${defs.keys}',
      );
      expect(
        oneOfOf(assembler, schema, 'send').map(callNameOf).toList(),
        equals(<Object?>['greet', 'shout']),
        reason: 'the multi-call def keeps both branches',
      );
      expect(
        oneOfOf(assembler, schema, 'shoutOnly').map(callNameOf).toList(),
        equals(<Object?>['shout']),
        reason:
            'the single-call def keeps only its own branch (the defs are '
            'independent, not slices of one accumulated list)',
      );
    });

    test('def naming is deterministic across assemblers and re-emits', () {
      final PropsModel model = read(multiCallLibrary, 'MultiCommandComponent');
      final String firstName = defRef(SchemaAssembler().emit(model), 'command');
      expect(
        defRef(SchemaAssembler().emit(model), 'command'),
        equals(firstName),
        reason: 'a fresh assembler names the same whitelist the same way',
      );
      final SchemaAssembler reused = SchemaAssembler();
      reused.emit(model);
      reused.emit(model);
      expect(
        defRef(reused.emit(model), 'command'),
        equals(firstName),
        reason: 're-emitting through one instance keeps the name stable too',
      );
    });

    test('a multi-call whitelist unbundles to a bare local ref on the wire', () {
      final PropsModel model = read(multiCallLibrary, 'MultiCommandComponent');
      final SchemaAssembler assembler = SchemaAssembler();
      final Map<String, Object?> markerForm = assembler.emit(model);
      final String ref = defRef(markerForm, 'command');

      expectSchema(
        SchemaAssembler().emitWire(model),
        <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'component': <String, Object?>{'const': 'MultiCommand'},
            'command': <String, Object?>{
              r'$ref': ref,
              'description': 'The command',
            },
            'weight': kExpectedWireWeight,
          },
          'required': <Object?>['component'],
        },
        reason:
            'emitWire unbundles the multi-call marker exactly as it does the '
            'single-call one (the def carries no per-prop description, so the '
            'prop\'s own survives)',
      );
      expectSchema(
        _unbundleMarkers(markerForm, assembler.lastCatalogDefinitions!)
            as Map<String, Object?>,
        SchemaAssembler().emitWire(model),
        reason:
            'the marker form round-tripped through the SDK unbundler replica '
            'must agree with emitWire',
      );
    });

    test('the multi-call def carries no per-prop annotation keyword', () {
      final SchemaAssembler assembler = SchemaAssembler();
      final Map<String, Object?> schema = assembler.emit(
        read(multiCallLibrary, 'MultiCommandComponent'),
      );
      final Map<String, Object?> def = defOf(assembler, schema, 'command');
      for (final String keyword in _annotationKeywords) {
        expect(
          def.containsKey(keyword),
          isFalse,
          reason:
              'the whitelist def must stay prop-independent: "$keyword" '
              'belongs on the property, not on the shared def',
        );
      }
    });
  });

  group('the ActionContract action axis', () {
    Object? actionContractOf(PropFieldEntry entry, String whenMissing) {
      return entry.actionContract;
    }

    test('eventOnly emits the Action schema with only the event branch', () {
      final PropsModel model = read(eventActionLibrary, 'EventActionComponent');
      final SchemaAssembler assembler = SchemaAssembler();
      final Map<String, Object?> schema = assembler.emit(model);
      final Map<String, Object?> onPress = property(schema, 'onPress');

      final Map<String, Object?> union = resolveActionUnion(
        onPress,
        assembler.lastCatalogDefinitions,
      );
      expect(
        unionBranches(union),
        equals(<Object?>[eventBranch()]),
        reason:
            'an action: A2uiAction(contract: ActionContract.eventOnly) prop '
            'keeps the published event member and loses the functionCall member',
      );
      expect(
        onPress['description'],
        equals('Event only'),
        reason: 'the annotation keyword still rides on the property',
      );
    });

    test('eventOnly leaves no functionCall branch anywhere in the shape', () {
      final PropsModel model = read(eventActionLibrary, 'EventActionComponent');
      final SchemaAssembler assembler = SchemaAssembler();
      final Map<String, Object?> schema = assembler.emit(model);
      final Map<String, Object?> onPress = property(schema, 'onPress');

      final Map<String, Object?> union = resolveActionUnion(
        onPress,
        assembler.lastCatalogDefinitions,
      );
      expect(
        unionBranches(union),
        equals(<Object?>[eventBranch()]),
        reason:
            'exactly one branch survives eventOnly; the functionCall branch '
            'must be gone, not merely reordered: ${union['anyOf']}',
      );
      for (final Object? node in <Object?>[
        onPress,
        assembler.lastCatalogDefinitions,
      ]) {
        expect(
          _containsCommonRef(node, 'FunctionCall'),
          isFalse,
          reason:
              'no member of an eventOnly Action may reference the FunctionCall '
              'common type (that ref re-admits the branch it must forbid)',
        );
        expect(
          _mentionsKey(node, 'functionCall'),
          isFalse,
          reason: 'no functionCall property key may survive anywhere',
        );
      }

      final Map<String, Object?> onTap = property(schema, 'onTap');
      expect(
        _containsCommonRef(onTap, 'FunctionCall'),
        isTrue,
        reason: 'control — an unrestricted Action still admits a call',
      );
      expect(
        _mentionsKey(onTap, 'functionCall'),
        isTrue,
        reason: 'control — the functionCall key really is spelled there',
      );
    });

    test('the eventOnly restriction survives the unbundling to the wire', () {
      final PropsModel model = read(eventActionLibrary, 'EventActionComponent');
      final SchemaAssembler wireEmitter = SchemaAssembler();
      final Map<String, Object?> wire = wireEmitter.emitWire(model);
      final Map<String, Object?> onPress = property(wire, 'onPress');

      expect(
        _containsCommonRef(onPress, 'FunctionCall'),
        isFalse,
        reason:
            'the wire form of an eventOnly Action must not reach the '
            'FunctionCall common type',
      );
      expect(
        _mentionsKey(onPress, 'functionCall'),
        isFalse,
        reason: 'no functionCall key may survive on the wire',
      );
      expect(
        unionBranches(
          resolveActionUnion(onPress, wireEmitter.lastCatalogDefinitions),
        ),
        equals(<Object?>[eventBranch()]),
        reason:
            'the wire map must present the restricted union (a bare \$ref to '
            'the Action common type resolves to the UNRESTRICTED union — the '
            'marker deleted the narrowing)',
      );
      expect(
        onPress['description'],
        equals('Event only'),
        reason: 'the annotation keyword survives the unbundling with the shape',
      );
      expect(
        wireEmitter.lastCatalogDefinitions!['Weight'],
        equals(kExpectedWeightDefinition),
        reason: 'the action axis never disturbs the shared Weight def',
      );
    });

    test('an action with no contract keeps the published union unchanged', () {
      final Map<String, Object?> schema = emit(
        eventActionLibrary,
        'EventActionComponent',
      );
      expectSchema(
        property(schema, 'onTap'),
        <String, Object?>{...action(), 'description': 'What to do'},
        reason:
            'no contract: means the published two-branch Action union, '
            'byte-identical to the existing pin',
      );
    });

    test('contract: ActionContract.any is the published union too', () {
      final Map<String, Object?> schema = emit(
        eventActionLibrary,
        'EventActionComponent',
      );
      expectSchema(property(schema, 'onLongPress'), <String, Object?>{
        ...action(),
        'description': 'Explicitly both branches',
      }, reason: 'any is the current behaviour: both branches, unchanged');
    });

    test('the restricted union is the only shape the axis adds', () {
      final SchemaAssembler assembler = SchemaAssembler();
      assembler.emit(read(eventActionLibrary, 'EventActionComponent'));
      final Map<String, Object?> defs = assembler.lastCatalogDefinitions!;

      expect(
        defs['Weight'],
        equals(kExpectedWeightDefinition),
        reason: 'the shared Weight def is untouched',
      );
      final List<String> extra = defs.keys
          .where((String name) => name != 'Weight')
          .toList();
      expect(
        extra.length,
        lessThanOrEqualTo(1),
        reason:
            'an eventOnly action records at most one def (none, if the union '
            'stays inline): ${defs.keys}',
      );
      for (final String name in extra) {
        expect(
          unionBranches(defs[name]! as Map<String, Object?>),
          equals(<Object?>[eventBranch()]),
          reason:
              'the only def the action axis may add is the restricted Action '
              'union itself',
        );
      }
    });

    test('the reader threads the action contract onto the entry', () {
      final PropsModel model = read(eventActionLibrary, 'EventActionComponent');
      final String missing =
          'contract: ActionContract.eventOnly must reach PropFieldEntry: add '
          'the action-contract field (suggested name `actionContract`) to '
          'PropFieldEntry and thread it in PropClassifier.readField';
      final Object? onPress = actionContractOf(
        model.fields.singleWhere((PropFieldEntry f) => f.name == 'onPress'),
        missing,
      );
      expect(
        onPress,
        isNotNull,
        reason:
            'the eventOnly contract must reach the model, not stay on the '
            'annotation',
      );
      final ActionContract contract = onPress as ActionContract;
      expect(
        <Object?>[contract.allowEvent, contract.allowFunctionCall],
        equals(<Object?>[true, false]),
        reason: 'eventOnly is event on, functionCall off',
      );

      final Object? onTap = actionContractOf(
        model.fields.singleWhere((PropFieldEntry f) => f.name == 'onTap'),
        missing,
      );
      expect(
        onTap,
        isNull,
        reason: 'a bare action: A2uiAction() reports no explicit contract',
      );

      final ActionContract any = actionContractOf(
        model.fields.singleWhere((PropFieldEntry f) => f.name == 'onLongPress'),
        missing,
      ) as ActionContract;
      expect(
        <Object?>[any.allowEvent, any.allowFunctionCall],
        equals(<Object?>[true, true]),
        reason:
            'an explicit contract: any reaches the model as a VALUE (both '
            'branches on), not as null — otherwise the assembler cannot tell an '
            'author\'s explicit any from an absent contract',
      );
    });

    test('the action axis is orthogonal to the call whitelist', () {
      final SchemaAssembler assembler = SchemaAssembler();
      final Map<String, Object?> schema = assembler.emit(
        read(mixedAxisLibrary, 'MixedAxisComponent'),
      );

      final Map<String, Object?> command = property(schema, 'command');
      expect(
        command['catalogDefRef'],
        isA<String>(),
        reason:
            'the calls:+callOnly prop still emits its whitelist marker: '
            '${command.keys}',
      );
      final String defName = (command['catalogDefRef']! as String).substring(
        r'#/$defs/'.length,
      );
      final Map<String, Object?> defs = assembler.lastCatalogDefinitions!;
      expect(
        defs.containsKey(defName),
        isTrue,
        reason:
            'the whitelist def is recorded beside the action prop: '
            '${defs.keys}',
      );

      final Map<String, Object?> onPress = property(schema, 'onPress');

      final Object? actionMarker = onPress['catalogDefRef'];
      if (actionMarker is String) {
        expect(
          actionMarker,
          isNot(equals(command['catalogDefRef'])),
          reason:
              'an eventOnly action and a calls:+callOnly prop are different '
              'shapes; they must not resolve to one definition',
        );
      }

      final SchemaAssembler wireEmitter = SchemaAssembler();
      final Map<String, Object?> wire = wireEmitter.emitWire(
        read(mixedAxisLibrary, 'MixedAxisComponent'),
      );
      final Map<String, Object?> wireOnPress = property(wire, 'onPress');
      expect(
        _containsCommonRef(wireOnPress, 'FunctionCall'),
        isFalse,
        reason:
            'the eventOnly restriction must survive unbundling beside a '
            'whitelist prop',
      );
      expect(
        _mentionsKey(wireOnPress, 'functionCall'),
        isFalse,
        reason: 'no functionCall key may survive on the wire',
      );
      expect(
        unionBranches(
          resolveActionUnion(wireOnPress, wireEmitter.lastCatalogDefinitions),
        ),
        equals(<Object?>[eventBranch()]),
        reason:
            'the restricted action must still present the narrowed union on the '
            'wire, beside the whitelist prop',
      );

      expect(
        (defs[defName]! as Map<String, Object?>)['oneOf'],
        equals(<Object?>[
          kExpectedCallShape('greet', kExpectedGreetArgsSchema),
        ]),
        reason: 'the whitelist def is exactly the one-call union, unchanged',
      );
    });
  });

  group('D16 traits merge and conflicts', () {
    PropsModel traitComponent({String? description}) => PropsModel(
      componentName: 'Trait',
      componentClassName: 'TraitComponent',
      componentBaseName: r'$TraitComponent',
      propsClassName: 'TraitProps',
      builderName: 'build',
      description: description,
      fields: <PropFieldEntry>[
        PropFieldEntry(
          name: 'label',
          kind: PropFieldKind.string,
          required: true,
          nullable: true,
          description: 'The label',
          scalar: ScalarType.string,
        ),
      ],
    );

    Map<String, Object?> assembled({String? description}) =>
        SchemaAssembler().emit(traitComponent(description: description));

    FunctionModel traitArgs({List<Object?>? topAnyOf}) => FunctionModel(
      functionName: 'traitNoop',
      functionClassName: 'TraitFunction',
      functionBaseName: r'$TraitFunction',
      argsClassName: 'TraitArgs',
      bodyName: 'call',
      bodyReturnType: 'Object?',
      returnType: A2uiReturnType.any,
      topAnyOf: topAnyOf,
      fields: <PropFieldEntry>[
        PropFieldEntry(
          name: 'text',
          kind: PropFieldKind.string,
          required: true,
          nullable: false,
          description: 'The text',
          scalar: ScalarType.string,
        ),
        PropFieldEntry(
          name: 'other',
          kind: PropFieldKind.string,
          required: false,
          nullable: true,
        ),
      ],
    );

    Matcher traitConflict(String owner, String key) =>
        isA<InvalidGenerationSourceError>().having(
          (InvalidGenerationSourceError e) => e.message,
          'message',
          allOf(contains(owner), contains('"$key"'), contains('collid')),
        );

    test('a non-colliding trait merges beside the assembled keys', () {
      final Map<String, Object?> plain = assembled();
      expectSchema(
        SchemaAssembler().emit(
          traitComponent(),
          traits: <String, Object?>{
            'title': 'Trait title',
            'additionalProperties': false,
          },
        ),
        <String, Object?>{
          ...plain,
          'title': 'Trait title',
          'additionalProperties': false,
        },
        reason:
            'D16: traits merge into the assembled object; type/properties/'
            'required (and the shared weight property) keep their assembled '
            'shape',
      );
    });

    test('an empty traits map is a no-op', () {
      expectSchema(
        SchemaAssembler().emit(traitComponent(), traits: <String, Object?>{}),
        assembled(),
        reason: 'no traits must not change one key of the assembled schema',
      );
    });

    test('required keeps declaration order after a traits merge', () {
      final Map<String, Object?> schema = SchemaAssembler().emit(
        traitComponent(),
        traits: <String, Object?>{'title': 'T'},
      );
      expect(
        schema['required'],
        equals(<Object?>['component', 'label']),
        reason:
            'D16: properties and required follow declaration order — merging '
            'traits must not re-order or extend the assembled required list',
      );
      expect(
        (schema['properties']! as Map<String, Object?>).keys.toList(),
        equals(<String>['component', 'label', 'weight']),
        reason: 'the assembled property order survives the merge',
      );
    });

    test(
      'each assembled key — type, properties, required — is a collision',
      () {
        for (final MapEntry<String, Object?> collision in <String, Object?>{
          'type': 'array',
          'properties': <String, Object?>{},
          'required': <Object?>['elsewhere'],
        }.entries) {
          expect(
            () => SchemaAssembler().emit(
              traitComponent(),
              traits: <String, Object?>{collision.key: collision.value},
            ),
            throwsA(traitConflict('Trait', collision.key)),
            reason:
                'a trait "${collision.key}" collides with the assembled '
                'key and must fail the build naming the component',
          );
        }
      },
    );

    test(
      'a trait description collides only when the component declares one',
      () {
        expectSchema(
          SchemaAssembler().emit(
            traitComponent(),
            traits: <String, Object?>{'description': 'From traits'},
          ),
          <String, Object?>{...assembled(), 'description': 'From traits'},
          reason:
              'a description trait on a description-less component is the '
              'description, not a collision',
        );

        expect(
          () => SchemaAssembler().emit(
            traitComponent(description: 'From the component'),
            traits: <String, Object?>{'description': 'From traits'},
          ),
          throwsA(traitConflict('Trait', 'description')),
          reason:
              'the component description and a description trait cannot both '
              'own the top-level description key',
        );
      },
    );

    test(
      'a trait colliding with the always-assembled args keys fails the build',
      () {
        expect(
          () => SchemaAssembler().emitArgs(
            traitArgs(),
            traits: <String, Object?>{'unevaluatedProperties': true},
          ),
          throwsA(traitConflict('TraitArgs', 'unevaluatedProperties')),
          reason:
              'an args trait colliding with the assembled '
              'unevaluatedProperties must name the args class',
        );

        final Map<String, Object?> merged = SchemaAssembler().emitArgs(
          traitArgs(),
          traits: <String, Object?>{'minProperties': 1},
        );
        expectSchema(merged, <String, Object?>{
          ...SchemaAssembler().emitArgs(traitArgs()),
          'minProperties': 1,
        });
      },
    );

    test('the top-level anyOf makes a traits anyOf a collision', () {
      expect(
        () => SchemaAssembler().emitArgs(
          traitArgs(
            topAnyOf: <Object?>[
              <String, Object?>{
                'required': <Object?>['text'],
              },
            ],
          ),
          traits: <String, Object?>{
            'anyOf': <Object?>[
              <String, Object?>{
                'required': <Object?>['other'],
              },
            ],
          },
        ),
        throwsA(traitConflict('TraitArgs', 'anyOf')),
        reason:
            'an args class with a top-level anyOf cannot also receive one '
            'through traits',
      );

      expect(
        SchemaAssembler()
            .emitArgs(
              traitArgs(),
              traits: <String, Object?>{
                'anyOf': <Object?>[
                  <String, Object?>{
                    'required': <Object?>['other'],
                  },
                ],
              },
            )
            .containsKey('anyOf'),
        isTrue,
        reason: 'an args class with NO top-level anyOf accepts the trait',
      );
    });

    test('merged trait values are copies, not the authored maps', () {
      final Map<String, Object?> traits = <String, Object?>{
        'examples': <Object?>['first', 'second'],
      };
      final Map<String, Object?> schema = SchemaAssembler().emit(
        traitComponent(),
        traits: traits,
      );
      expect(schema['examples'], equals(<Object?>['first', 'second']));

      (schema['examples']! as List<Object?>).add('third');
      expect(
        traits['examples'],
        equals(<Object?>['first', 'second']),
        reason: 'the authored traits map must be immutable to the emission',
      );
    });
  });

  group('D17 the allOf convention (forward)', () {
    PropsModel allOfComponent({String? description}) => PropsModel(
      componentName: 'Mixin',
      componentClassName: 'MixinComponent',
      componentBaseName: r'$MixinComponent',
      propsClassName: 'MixinProps',
      builderName: 'build',
      description: description,
      fields: <PropFieldEntry>[
        PropFieldEntry(
          name: 'label',
          kind: PropFieldKind.string,
          required: true,
          nullable: true,
          description: 'The label',
          scalar: ScalarType.string,
        ),
      ],
    );

    Map<String, Object?> checkableRef() => <String, Object?>{
      r'$ref': 'common_types.json#/\$defs/Checkable',
    };

    Map<String, Object?> assembledMixin({String? description}) =>
        SchemaAssembler().emit(allOfComponent(description: description));

    Map<String, Object?> expectedMember() {
      final Map<String, Object?> plain = assembledMixin();
      return <String, Object?>{
        'type': 'object',
        'properties': plain['properties'],
        'required': plain['required'],
      };
    }

    test('traits.allOf suppresses the top-level type/properties/required', () {
      final Map<String, Object?> envelope = SchemaAssembler().emit(
        allOfComponent(),
        traits: <String, Object?>{
          'allOf': <Object?>[checkableRef()],
        },
      );
      for (final String structural in <String>[
        'type',
        'properties',
        'required',
      ]) {
        expect(
          envelope.containsKey(structural),
          isFalse,
          reason:
              'D17: with an allOf convention the structural keys live in the '
              'appended member, never at the top level — found "$structural"',
        );
      }
      expect(
        envelope['allOf'],
        isA<List<Object?>>(),
        reason: 'the envelope is an allOf list: ${envelope.keys}',
      );
    });

    test('the assembled object is appended as the LAST allOf member', () {
      final Map<String, Object?> constraint = <String, Object?>{
        'type': 'object',
        'required': <Object?>['checks'],
      };
      final Map<String, Object?> envelope = SchemaAssembler().emit(
        allOfComponent(),
        traits: <String, Object?>{
          'allOf': <Object?>[checkableRef(), constraint],
        },
      );
      final List<Object?> members = envelope['allOf']! as List<Object?>;
      expect(
        members,
        hasLength(3),
        reason:
            'the authored members plus exactly one appended object member: '
            '${members.length}',
      );
      expectSchema(
        members[0]! as Map<String, Object?>,
        checkableRef(),
        reason: 'the authored members keep their order',
      );
      expectSchema(
        members[1]! as Map<String, Object?>,
        constraint,
        reason:
            'an authored member that carries no properties is kept verbatim',
      );
      expectSchema(
        members[2]! as Map<String, Object?>,
        expectedMember(),
        reason:
            'D17: exactly one object member {type, properties, required} with '
            'the assembled properties (component discriminator, fields, weight) '
            'and required (component first) — appended LAST',
      );
    });

    test(
      'the appended member keeps the weight property and its catalog def',
      () {
        final SchemaAssembler assembler = SchemaAssembler();
        final Map<String, Object?> envelope = assembler.emit(
          allOfComponent(),
          traits: <String, Object?>{
            'allOf': <Object?>[checkableRef()],
          },
        );
        final List<Object?> members = envelope['allOf']! as List<Object?>;
        final Map<String, Object?> member =
            members.last! as Map<String, Object?>;
        expectSchema(
          (member['properties']! as Map<String, Object?>)['weight']!
              as Map<String, Object?>,
          weightProperty(),
          reason:
              'the allOf form does not exempt the component from the shared '
              'weight property',
        );
        expect(
          assembler.lastCatalogDefinitions,
          isNotNull,
          reason:
              'the marker written inside the member must still record its '
              'catalog-level \$defs entry',
        );
        expect(
          assembler.lastCatalogDefinitions!['Weight'],
          equals(kExpectedWeightDefinition),
          reason: 'the recorded Weight definition is the published one',
        );
      },
    );

    test('other trait keys stay at the top level beside allOf', () {
      final Map<String, Object?> envelope = SchemaAssembler().emit(
        allOfComponent(),
        traits: <String, Object?>{
          'allOf': <Object?>[checkableRef()],
          'description': 'A mixed-in component',
          'additionalProperties': false,
        },
      );
      expect(
        envelope['description'],
        'A mixed-in component',
        reason:
            'D17 suppresses only type/properties/required; an annotation '
            'keyword trait still sits at the top level',
      );
      expect(envelope['additionalProperties'], isFalse);
      expect(
        envelope.containsKey('type'),
        isFalse,
        reason: 'the structural keys stay suppressed whatever else merges',
      );
    });

    test(
      'a traits allOf that is not a list fails the build, naming the owner',
      () {
        expect(
          () => SchemaAssembler().emit(
            allOfComponent(),
            traits: <String, Object?>{
              'allOf': r'common_types.json#/$defs/Checkable',
            },
          ),
          throwsA(
            isA<InvalidGenerationSourceError>().having(
              (InvalidGenerationSourceError e) => e.message,
              'message',
              allOf(
                contains('Mixin'),
                contains('allOf'),
                contains('not a list'),
              ),
            ),
          ),
          reason:
              'a scalar traits.allOf must fail the build naming the '
              'component, not be coerced into a one-element list',
        );
        expect(
          () => SchemaAssembler().emitArgs(
            traitArgsForAllOf(),
            traits: <String, Object?>{
              'allOf': <String, Object?>{r'$ref': 'x'},
            },
          ),
          throwsA(
            isA<InvalidGenerationSourceError>().having(
              (InvalidGenerationSourceError e) => e.message,
              'message',
              allOf(
                contains('AllOfArgs'),
                contains('allOf'),
                contains('not a list'),
              ),
            ),
          ),
          reason: 'the args spelling names the ARGS CLASS as the owner',
        );
      },
    );

    test('authored allOf members are deep-copied, not aliased', () {
      final Map<String, Object?> authored = <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'matrix': <String, Object?>{'type': 'boolean'},
        },
      };
      final Map<String, Object?> envelope = SchemaAssembler().emit(
        allOfComponent(),
        traits: <String, Object?>{
          'allOf': <Object?>[authored],
        },
      );
      final Map<String, Object?> kept =
          (envelope['allOf']! as List<Object?>)[0]! as Map<String, Object?>;
      expectSchema(kept, authored, reason: 'the member is kept verbatim');
      expect(
        identical(kept, authored),
        isFalse,
        reason: 'the emitted envelope must not hand back the authored const',
      );
      kept['required'] = <Object?>['mutated'];
      expect(
        authored.containsKey('required'),
        isFalse,
        reason:
            'mutating the emission must not write through to the authored '
            'annotation constant',
      );
    });

    test('a component description is not lost by the allOf form', () {
      const String description = 'A mixed component with its own docs';
      final Map<String, Object?> envelope = SchemaAssembler().emit(
        allOfComponent(description: description),
        traits: <String, Object?>{
          'allOf': <Object?>[checkableRef()],
        },
      );
      final Map<String, Object?> member =
          (envelope['allOf']! as List<Object?>).last! as Map<String, Object?>;
      final List<Object?> spellings = <Object?>[
        envelope['description'],
        member['description'],
      ];
      expect(
        spellings.where((Object? value) => value == description).length,
        1,
        reason:
            'D17 suppresses only type/properties/required, so the component\'s '
            'own description must survive the allOf form exactly once (either '
            'at the top level, like the published authored map, or on the '
            'appended object member) — got '
            'top=${envelope['description']} member=${member['description']}',
      );
    });

    test('the allOf form reproduces the published ChoicePicker shape', () {
      final Map<String, Object?> envelope = SchemaAssembler().emit(
        allOfComponent(
          description:
              'A component that allows selecting one or '
              'more options from a list.',
        ),
        traits: <String, Object?>{
          'allOf': <Object?>[checkableRef()],
        },
      );
      expect(
        envelope.keys.toList(),
        equals(<String>['description', 'allOf']),
        reason:
            'the published envelope carries the description beside allOf '
            '(the top-level `type` it also spells is the key D17 suppresses, '
            'since the appended member declares its own)',
      );
      final Map<String, Object?> member =
          (envelope['allOf']! as List<Object?>).last! as Map<String, Object?>;
      expect(
        member.keys.toList(),
        equals(<String>['type', 'properties', 'required']),
        reason:
            'the appended object member carries exactly the three '
            'structural keys — no description of its own',
      );
    });

    test('the allOf envelope survives the unbundling to the wire', () {
      final SchemaAssembler assembler = SchemaAssembler();
      final Map<String, Object?> wire = assembler.emitWire(
        allOfComponent(),
        traits: <String, Object?>{
          'allOf': <Object?>[checkableRef()],
        },
      );
      final List<Object?> members = wire['allOf']! as List<Object?>;
      expect(members, hasLength(2));
      expectSchema(members[0]! as Map<String, Object?>, checkableRef());
      final Map<String, Object?> member = members[1]! as Map<String, Object?>;
      expectSchema(
        property(member, 'label'),
        <String, Object?>{
          r'$ref': r'common_types.json#/$defs/DynamicString',
          'description': 'The label',
        },
        reason:
            'the marker inside the appended member unbundles like any '
            'other property',
      );
      expectSchema(
        property(member, 'weight'),
        kExpectedWireWeight,
        reason: 'the local catalogDefRef marker becomes a bare local \$ref',
      );
      expect(
        _mentionsKey(wire, 'commonTypesRef'),
        isFalse,
        reason:
            'no marker key may survive into the wire form, in or out of '
            'an allOf member',
      );
      expect(
        _mentionsKey(wire, 'catalogDefRef'),
        isFalse,
        reason:
            'no marker key may survive into the wire form, in or out of '
            'an allOf member',
      );
    });
  });

  group('D17 the allOf convention (reverse: splitAllOf)', () {
    List<Object?> authoredEnvelope(Map<String, Object?> objectMember) {
      return <Object?>[
        <String, Object?>{r'$ref': r'common_types.json#/$defs/Checkable'},
        objectMember,
      ];
    }

    test('the one member carrying properties becomes the object member', () {
      final Map<String, Object?> objectMember = <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'component': <String, Object?>{'const': 'CheckBox'},
        },
        'required': <Object?>['component'],
      };
      final ({List<Object?> keptMembers, Map<String, Object?>? objectMember})
      split = SchemaAssembler.splitAllOf(authoredEnvelope(objectMember));
      expectSchema(
        split.objectMember!,
        objectMember,
        reason:
            'D17 reverse: the member with `properties` is the component\'s '
            'own object member, taken with every key it carries',
      );
      expect(
        split.keptMembers,
        equals(<Object?>[
          <String, Object?>{r'$ref': r'common_types.json#/$defs/Checkable'},
        ]),
        reason:
            'the mixin members are kept verbatim, in order, for the caller '
            'to hand back through traits.allOf',
      );
    });

    test('a member carrying only constraints is NOT the object member', () {
      final List<Object?> branches = <Object?>[
        <String, Object?>{
          'type': 'object',
          'required': <Object?>['checks'],
        },
        <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'value': <String, Object?>{'type': 'boolean'},
          },
          'required': <Object?>['value'],
        },
      ];
      final ({List<Object?> keptMembers, Map<String, Object?>? objectMember})
      split = SchemaAssembler.splitAllOf(branches);
      expectSchema(
        split.objectMember!,
        branches[1]! as Map<String, Object?>,
        reason: '`properties` is the discriminator, not `type` and not order',
      );
      expect(
        split.keptMembers,
        equals(<Object?>[branches[0]]),
        reason: 'the constraint-only member stays a kept mixin',
      );
    });

    test('an allOf with no object member splits to kept members only', () {
      final List<Object?> branches = <Object?>[
        <String, Object?>{r'$ref': r'common_types.json#/$defs/Checkable'},
        <String, Object?>{r'$ref': r'common_types.json#/$defs/Layout'},
      ];
      final ({List<Object?> keptMembers, Map<String, Object?>? objectMember})
      split = SchemaAssembler.splitAllOf(branches);
      expect(
        split.objectMember,
        isNull,
        reason:
            'nothing carries properties, so there is no object member to '
            'take — the caller assembles an empty one',
      );
      expect(
        split.keptMembers,
        equals(branches),
        reason: 'every member is kept, in order',
      );
    });

    test('two members carrying properties fail the build', () {
      final List<Object?> branches = <Object?>[
        <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{'a': <String, Object?>{}},
        },
        <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{'b': <String, Object?>{}},
        },
      ];
      expect(
        () => SchemaAssembler.splitAllOf(branches),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(contains('allOf'), contains('properties'), contains('one')),
          ),
        ),
        reason:
            'D17 allows exactly one object member; picking the first or '
            'last silently would drop a property set',
      );
    });

    test('splitAllOf copies the authored envelope', () {
      final Map<String, Object?> objectMember = <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'value': <String, Object?>{'type': 'boolean'},
        },
      };
      final List<Object?> allOf = authoredEnvelope(objectMember);
      final ({List<Object?> keptMembers, Map<String, Object?>? objectMember})
      split = SchemaAssembler.splitAllOf(allOf);
      expect(
        identical(split.objectMember, objectMember),
        isFalse,
        reason: 'the returned member must not be the authored map itself',
      );
      (split.objectMember!['properties']! as Map<String, Object?>)['value'] =
          <String, Object?>{'type': 'string'};
      expectSchema(
        objectMember['properties']! as Map<String, Object?>,
        <String, Object?>{
          'value': <String, Object?>{'type': 'boolean'},
        },
        reason:
            'mutating the split result must not write through to the '
            'authored schema',
      );
    });

    test(
      'forward then reverse reproduces the assembled object (round trip)',
      () {
        final PropsModel model = allOfRoundTrip();
        final Map<String, Object?> plain = SchemaAssembler().emit(model);
        final Map<String, Object?> envelope = SchemaAssembler().emit(
          model,
          traits: <String, Object?>{
            'allOf': <Object?>[
              <String, Object?>{r'$ref': r'common_types.json#/$defs/Checkable'},
            ],
          },
        );
        final ({List<Object?> keptMembers, Map<String, Object?>? objectMember})
        split = SchemaAssembler.splitAllOf(envelope['allOf']! as List<Object?>);
        expect(
          split.objectMember,
          isNotNull,
          reason: 'the envelope the assembler built carries an object member',
        );
        expectSchema(
          split.objectMember!['properties']! as Map<String, Object?>,
          plain['properties']! as Map<String, Object?>,
          reason:
              'the round trip loses no property (component, fields, weight)',
        );
        expect(
          split.objectMember!['required'],
          equals(plain['required']),
          reason: 'the round trip keeps required — component first',
        );
        expect(
          split.keptMembers,
          equals(<Object?>[
            <String, Object?>{r'$ref': r'common_types.json#/$defs/Checkable'},
          ]),
          reason: 'the authored mixin comes back out untouched',
        );

        expectSchema(
          SchemaAssembler().emit(
            model,
            traits: <String, Object?>{'allOf': split.keptMembers},
          ),
          envelope,
          reason: 'splitAllOf + emit is the identity on an allOf-shaped schema',
        );
      },
    );
  });

  group('D18 the codec schema is the field base', () {
    CodecRef codecRef(CodecRefKind kind, Map<String, Object?> schema) =>
        CodecRef(
          kind: kind,
          schema: schema,
          typeArgument: 'DateTime',
          runtimeExpression: 'whenCodec',
          codecClassName: 'WhenCodec',
        );

    PropsModel codecComponent(
      CodecRef codec, {
      String? description,
      Object? defaultValue,
      bool withMinimum = false,
    }) => PropsModel(
      componentName: 'Coded',
      componentClassName: 'CodedComponent',
      componentBaseName: r'$CodedComponent',
      propsClassName: 'CodedProps',
      builderName: 'build',
      fields: <PropFieldEntry>[
        PropFieldEntry(
          name: 'when',
          kind: PropFieldKind.number,
          required: false,
          nullable: true,
          scalar: ScalarType.number,
          description: description,
          defaultValue: defaultValue,
          minimum: withMinimum ? 0 : null,
          codec: codec,
        ),
      ],
    );

    FunctionModel codecArgs(CodecRef codec, {String? description}) =>
        FunctionModel(
          functionName: 'when',
          functionClassName: 'WhenFunction',
          functionBaseName: r'$WhenFunction',
          argsClassName: 'WhenArgs',
          bodyName: 'call',
          bodyReturnType: 'Object?',
          returnType: A2uiReturnType.any,
          fields: <PropFieldEntry>[
            PropFieldEntry(
              name: 'when',
              kind: PropFieldKind.number,
              required: false,
              nullable: true,
              scalar: ScalarType.number,
              description: description,
              minimum: 0,
              codec: codec,
            ),
          ],
        );

    Map<String, Object?> codecProperty(
      CodecRef codec, {
      String? description,
      Object? defaultValue,
    }) => property(
      SchemaAssembler().emit(
        codecComponent(
          codec,
          description: description,
          defaultValue: defaultValue,
        ),
      ),
      'when',
    );

    Matcher codecConflict(String key) =>
        isA<InvalidGenerationSourceError>().having(
          (InvalidGenerationSourceError e) => e.message,
          'message',
          allOf(contains('when'), contains(key)),
        );

    test('the resolved codec schema is the property, verbatim', () {
      expectSchema(
        codecProperty(
          codecRef(CodecRefKind.userLeaf, <String, Object?>{
            'type': 'string',
            'format': 'date-time',
          }),
        ),
        <String, Object?>{'type': 'string', 'format': 'date-time'},
        reason:
            'D18: the codec schema IS the base — the kind\'s own Dynamic* '
            'union must not be added beside it',
      );
    });

    test('a field description overrides the codec description', () {
      for (final CodecRefKind kind in <CodecRefKind>[
        CodecRefKind.userLeaf,
        CodecRefKind.generatedConstant,
        CodecRefKind.shippedConstant,
        CodecRefKind.constrainedWrapper,
      ]) {
        expectSchema(
          codecProperty(
            codecRef(kind, <String, Object?>{
              'type': 'number',
              'description': 'What the codec says',
            }),
            description: 'What the field says',
          ),
          <String, Object?>{
            'type': 'number',
            'description': 'What the field says',
          },
          reason:
              'D18: for a non-exact codec ($kind) the field description '
              'wins and the rest of the codec schema survives',
        );
      }
    });

    test('a codec description survives when the field declares none', () {
      expectSchema(
        codecProperty(
          codecRef(CodecRefKind.userLeaf, <String, Object?>{
            'type': 'number',
            'description': 'What the codec says',
          }),
        ),
        <String, Object?>{
          'type': 'number',
          'description': 'What the codec says',
        },
      );
    });

    test('the Dart default is the only source of the schema default', () {
      for (final CodecRefKind kind in <CodecRefKind>[
        CodecRefKind.userLeaf,
        CodecRefKind.generatedConstant,
        CodecRefKind.shippedConstant,
        CodecRefKind.constrainedWrapper,
      ]) {
        final Map<String, Object?> emitted = codecProperty(
          codecRef(kind, <String, Object?>{'type': 'number', 'default': 7}),
        );
        expect(
          emitted.containsKey('default'),
          isFalse,
          reason:
              'D18: a codec default with no Dart default is dropped '
              '($kind) — got ${emitted.keys}',
        );
        expectSchema(emitted, <String, Object?>{
          'type': 'number',
        }, reason: 'dropping the default must not drop anything else ($kind)');
      }

      expectSchema(
        codecProperty(
          codecRef(CodecRefKind.userLeaf, <String, Object?>{
            'type': 'number',
            'default': 7,
          }),
          defaultValue: 9,
        ),
        <String, Object?>{'type': 'number', 'default': 9},
      );
    });

    test('an exact codec whose description differs fails the build', () {
      expect(
        () => codecProperty(
          codecRef(CodecRefKind.exactWrapper, <String, Object?>{
            'type': 'number',
            'description': 'Codec text',
          }),
          description: 'Field text',
        ),
        throwsA(codecConflict('description')),
        reason:
            'D18: an exact codec is verbatim, so a differing field '
            'description names the field and fails the build',
      );
    });

    test('an exact codec whose default differs fails the build', () {
      expect(
        () => codecProperty(
          codecRef(CodecRefKind.exactWrapper, <String, Object?>{
            'type': 'number',
            'default': 7,
          }),
          defaultValue: 9,
        ),
        throwsA(codecConflict('default')),
        reason:
            'D18: a field default that disagrees with the exact codec '
            'default names the field and fails the build',
      );
    });

    test('an exact codec default with no Dart default fails the build', () {
      expect(
        () => codecProperty(
          codecRef(CodecRefKind.exactWrapper, <String, Object?>{
            'type': 'number',
            'default': 7,
          }),
        ),
        throwsA(codecConflict('default')),
        reason:
            'D18: the Dart default is the only source of `default`, and an '
            'exact codec may not be silently stripped of the one it declares — '
            'the field must be named',
      );
    });

    test('an exact codec the field agrees with emits verbatim', () {
      final Map<String, Object?> schema = <String, Object?>{
        'type': 'integer',
        'minimum': 0,
        'description': 'Same text',
        'default': 3,
      };
      expectSchema(
        codecProperty(
          codecRef(CodecRefKind.exactWrapper, schema),
          description: 'Same text',
          defaultValue: 3,
        ),
        schema,
        reason:
            'agreement is not a conflict: the exact schema passes through '
            'unchanged, minimum included',
      );
    });

    test('the codec schema is copied, never aliased into the emission', () {
      final CodecRef shared = codecRef(CodecRefKind.userLeaf, <String, Object?>{
        'type': 'string',
        'enum': <Object?>['a', 'b'],
      });
      final Map<String, Object?> first = codecProperty(
        shared,
        description: 'First',
      );
      (first['enum']! as List<Object?>).removeAt(0);
      expect(
        shared.schema['enum'],
        equals(<Object?>['a', 'b']),
        reason:
            'one emission must not corrupt the codec shared by every other '
            'field and component',
      );

      expectSchema(codecProperty(shared), <String, Object?>{
        'type': 'string',
        'enum': <Object?>['a', 'b'],
      }, reason: 'the second emission sees the codec as the reader folded it');
    });

    test('an args codec field keeps the passthrough keys the codec omits', () {
      final Map<String, Object?> schema = SchemaAssembler().emitArgs(
        codecArgs(
          codecRef(CodecRefKind.userLeaf, <String, Object?>{'type': 'number'}),
          description: 'When',
        ),
      );
      expectSchema(
        property(schema, 'when'),
        <String, Object?>{
          'type': 'number',
          'minimum': 0,
          'description': 'When',
        },
        reason:
            'D18 replaces the kind\'s shape, not the passthrough keys: the '
            'args route still merges `minimum` the codec does not declare',
      );
    });

    test('a component codec field does not gain args passthrough keys', () {
      final Map<String, Object?> schema = SchemaAssembler().emit(
        codecComponent(
          codecRef(CodecRefKind.userLeaf, <String, Object?>{'type': 'number'}),
          withMinimum: true,
        ),
      );
      expectSchema(
        property(schema, 'when'),
        <String, Object?>{'type': 'number'},
        reason:
            'the component route emits the codec schema as the base; '
            'D18 pins the base, the args passthrough merge is the args route',
      );
    });
  });
}

FunctionModel traitArgsForAllOf() => FunctionModel(
  functionName: 'allOfNoop',
  functionClassName: 'AllOfFunction',
  functionBaseName: r'$AllOfFunction',
  argsClassName: 'AllOfArgs',
  bodyName: 'call',
  bodyReturnType: 'Object?',
  returnType: A2uiReturnType.any,
  fields: <PropFieldEntry>[
    PropFieldEntry(
      name: 'text',
      kind: PropFieldKind.string,
      required: true,
      nullable: false,
      scalar: ScalarType.string,
    ),
  ],
);

PropsModel allOfRoundTrip() => PropsModel(
  componentName: 'RoundTrip',
  componentClassName: 'RoundTripComponent',
  componentBaseName: r'$RoundTripComponent',
  propsClassName: 'RoundTripProps',
  builderName: 'build',
  fields: <PropFieldEntry>[
    PropFieldEntry(
      name: 'label',
      kind: PropFieldKind.string,
      required: true,
      nullable: true,
      description: 'The label',
      scalar: ScalarType.string,
    ),
    PropFieldEntry(
      name: 'checks',
      kind: PropFieldKind.stringList,
      required: false,
      nullable: true,
    ),
  ],
);
