/// Contract tests for `SchemaEmitter` (`lib/src/schema_emitter.dart`).
///
/// The emitter turns a [PropsModel] into the JSON-Schema map a
/// `ComponentApi.schema` holds, mirroring `a2ui_core` 0.7.0's `CommonSchemasV1`
/// shapes. These tests **define** that contract; nothing here is relaxed to
/// make a missing feature pass.
///
/// ## The API contract these tests assume
///
/// These symbols are imported from `package:a2uigen/src/` directly:
/// the published barrel is sealed to the builder factory plus the annotation
/// re-export. The barrel must provide:
///
/// * `class SchemaEmitter` with a no-argument constructor and
///   `Map<String, Object?> emit(PropsModel model)` — the returned map is the
///   component's **authored marker form** (`commonTypesRef`/`catalogDefRef`
///   markers, not `$ref`s), ready for `Schema.fromMap`. **Weight is emitted
///   by default**: every published SDK component carries the shared `weight`
///   property, so the emitter appends it as the last property of every emitted
///   map. There is no `includeWeight` flag.
/// * `Map<String, Object?> emitWire(PropsModel model)` on the same instance —
///   the **unbundled wire form**: what `Catalog._unbundleMarkers` would
///   produce from `emit(model)`'s map, i.e. the published `catalog.g.dart`
///   shape.
/// * `Map<String, Object?>? get lastCatalogDefinitions` on the same instance —
///   the catalog-level `$defs` the emitted maps reference through
///   `catalogDefRef` markers (e.g. `{'Weight': {...}}`), or null when the last
///   `emit`/`emitWire` needed none (both reset it).
/// * Component-level description: `PropsModel` must gain `String? description`
///   sourced from `@A2uiGenComponent(description:)`; the emitter emits it as the
///   top-level `description` (between `type` and `properties`).
///
/// Emission rules the fixtures below pin down:
///
/// * top level: `{'type': 'object', ...description?, 'properties': ...,
///   'required': ...}` — no `additionalProperties`/`unevaluatedProperties`;
/// * the `component` discriminator is the first property,
///   `{'const': '&lt;componentName&gt;'}` — no `'type': 'string'` beside it —
///   and `'component'` is always the first name in `required`;
/// * `required` lists `component` first, then the model's required fields in
///   declaration order;
/// * `@A2uiGenProp(description:)` → the property's `description`;
///   `@A2uiGenProp(defaultValue:)` → `default`; a field with neither emits
///   neither key;
/// * a hand-written enum class field (`PropFieldKind.enumerated`, recognized
///   structurally) → `{'type': 'string', 'description': ..., 'enum': [...],
///   'default': ...}` with `field.enumWireValues` in declaration order;
/// * every other kind is emitted as the `CommonSchemasV1` union carrying the
///   `commonTypesRef` marker `common_types.json#/$defs/&lt;Name&gt;`:
///   - `string`/`number`/`boolean` → `DynamicString`/`DynamicNumber`/
///     `DynamicBoolean`,
///   - `stringList` → `DynamicStringList`,
///   - `writable` → the same union as the matching scalar kind (the write-back
///     is a decoder concern),
///   - `child` → the bare marker map `{'commonTypesRef':
///     '.../$defs/Child'}`,
///   - `childList` → the `ChildList` union,
///   - `action` → the `Action` union,
///   - `nestedProps` → an object schema with the nested model's fields (no
///     `component` discriminator),
///   - `arrayOfNestedProps` → an array of that object;
/// * the shared `weight` property is appended to every emitted map as
///   `{'type': 'number', 'description': &lt;Weight description&gt;,
///   'catalogDefRef': '#/$defs/Weight'}`, and `lastCatalogDefinitions` reports
///   `{'Weight': &lt;the Weight definition&gt;}`.
///
/// ## Golden fixtures
///
/// The three golden maps are copied **verbatim** from
/// `~/.pub-cache/hosted/pub.dev/a2ui_core-0.7.0/lib/src/basic_catalog/v1_0/`
/// (file + line citations beside each fixture). They are const, so copying is
/// safe and the test does not import the SDK.
///
/// The goldens gate twice, proving wire fidelity from both ends:
///
/// 1. `emitWire(model)` must deep-equal `wireFormOf(fixture)`: the published
///    map with weight in the authored three-key spelling (see the
///    weight-exemption note on `wireFormOf`);
/// 2. `emit(model)` must deep-equal the same `wireFormOf(fixture)` after
///    [_unbundleMarkers], a replica of `a2ui_core`'s `Catalog._unbundleMarkers`
///    (`lib/src/core/catalog.dart` lines 2635–2688). A non-annotation key
///    beside a marker, or a mis-spelled marker, fails the round-trip golden.
///
/// The two forms cannot be collapsed into one assertion: a marker-bearing
/// property is `{oneOf: [...], commonTypesRef, description}` in the authored
/// form and `{$ref, description}` on the wire.
library;

import 'package:a2uigen/src/props_model.dart';
import 'package:a2uigen/src/props_reader.dart';
import 'package:a2uigen/src/schema_emitter.dart';
import 'package:a2uigen/src/schema_introspect.dart' show ScalarType;
import 'package:analyzer/dart/element/element.dart';
import 'package:flutter_test/flutter_test.dart';

import 'synthetic_library.dart';

// -----------------------------------------------------------------------------
// Synthetic sources
// -----------------------------------------------------------------------------

/// The `a2ui_core` enums the function fixtures spell on the annotation. They
/// live in the HOST, not in the canonical annotation file (the fixture's
/// canonical file is [kCanonicalAnnotationStandInsWithoutCoreEnums]), so these
/// declarations are the only ones in scope.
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

/// Resolves a fixture host beside the canonical-URI annotation stand-ins with
/// the `a2ui_core` enums declared in the host (see [_kCoreEnums]).
Future<LibraryElement> _resolveHost(String hostSource, String hostUri) {
  return resolveHostWithCanonicalAnnotationsWithoutCoreEnumsAndCoreRefs(
    hostSource,
    hostUri: hostUri,
  );
}

/// The `emitArgs` fixture route: same layout as [_resolveHost] plus the
/// `a2ui_core` `Object` carrier the `any` / `DynamicValue` kinds need.
///
/// [extraFiles] lets a fixture declare the carrier classes in **their own
/// library** (and part files) — the layout the Step 3 aliased-spec fixture needs
/// to look like real generated code.
Future<LibraryElement> _resolveArgsHost(
  String hostSource,
  String hostUri, {
  List<SyntheticFile> extraFiles = const <SyntheticFile>[],
}) {
  return resolveHostWithCanonicalAnnotationsWithoutCoreEnumsAndCoreRefsAndObjectCarrier(
    hostSource,
    hostUri: hostUri,
    extraFiles: extraFiles,
  );
}

/// The SDK stand-ins the `build`/`call` method signatures mention, plus the
/// `$`-base shells the unified annotated implementation classes `extend`.
///
/// The ref shells are registered under the `package:a2ui_core` URI the
/// classifier trusts; the host imports this file, so the shells stay nameable
/// bare.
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
/// A2uiReturnType.validationResult` must return a type named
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
abstract class \$BindableNestedComponent extends ComponentImplementation {}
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

/// The `Text` header alignment vocabulary — a hand-written enum class
/// recognized structurally. Used by the field-kind fixture's
/// `EnumProps.align`; the `Text` golden uses [_kTextVariantEnum] instead.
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

/// The `Text` variant vocabulary (two values, as the published SDK spells it).
/// Used by the `Text` golden's `variant` field.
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

/// The `Column.justify` vocabulary: **seven** values (a plain enum class
/// carries any number of members). Used by the `Column` golden's `justify`
/// field.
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

/// The `Column.align` vocabulary (four values, alphabetical, as published).
/// Used by the `Column` golden's `align` field.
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

/// The published `openUrl.url` `oneOf` member list, spelled as a **Dart
/// expression embedded in a const-interpolated fixture**: the `$ref` keys and
/// the `#/$defs/...` values are built by concatenation because a raw string
/// cannot sit inside a `'''` interpolation without the `$` starting one. The
/// reader's constant folding must yield the plain ref-keyed maps below.
const String _kOneOfUrlMembers =
    '[\n'
    "        <String, Object?>{'type': 'string', 'format': 'uri'},\n"
    "        <String, Object?>{r'\$' 'ref': 'common_types.json#/' r'\$' "
    "'defs/' 'DataBinding'},\n"
    "        <String, Object?>{r'\$' 'ref': 'common_types.json#/' r'\$' "
    "'defs/' 'FunctionCall'},\n"
    '      ]';

/// A five-value enum for the field-kind fixture (five is an ordinary member
/// count now). Used by the field-kind fixture's `EnumProps.five`.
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

/// The `Text` golden: re-declares the SDK's `Text` as a leaf component
/// (`allowedChildren: []`, so its `build` method takes three positional
/// parameters).
const String _kTextSource =
    '''
$_kCoreEnums
$_kSdkStandIns
$_kTextVariantEnum
@A2uiGenProps()
abstract class TextProps({
  @A2uiGenProp(
    description:
        'The text content to display. While simple Markdown formatting is supported (i.e. without HTML, images, or links), utilizing dedicated UI components is generally preferred for a richer and more structured presentation.',
  )
  required final String? text,
  @A2uiGenProp(
    description: 'A hint for the base text style.',
    defaultValue: 'body',
  )
  final TextVariant? variant,
});
@A2uiGenComponent('Text', allowedChildren: [])
class TextComponent extends \$TextComponent {
  const TextComponent();

  static Widget build(BuildContext context, A2uiGenNode node, TextProps props) =>
      throw UnimplementedError();
}
''';

/// The `Column` golden: the child-bearing component (a `ChildList` property,
/// so the `build` method takes a `ChildWidgetBuilder`). `justify` carries
/// seven values.
const String _kColumnSource =
    '''
$_kCoreEnums
$_kSdkStandIns
$_kMainAxisAlignmentEnum
$_kCrossAxisAlignmentEnum
@A2uiGenProps()
abstract class ColumnProps({
  @A2uiGenProp(
    description:
        'Defines the children. Use an array of strings for a fixed set of children, or a template object to generate children from a data list. Children cannot be defined inline, they must be referred to by ID.',
  )
  @A2uiGenChildList()
  required final List<A2uiGenNodeRef>? children,
  @A2uiGenProp(
    description:
        "Defines the arrangement of children along the main axis (vertically). Use 'spaceBetween' to push items to the edges (e.g. header at top, footer at bottom), or 'start'/'end'/'center' to pack them together.",
    defaultValue: 'start',
  )
  final MainAxisAlignment? justify,
  @A2uiGenProp(
    description:
        "Defines the alignment of children along the cross axis (horizontally). This is similar to the CSS 'align-items' property.",
    defaultValue: 'stretch',
  )
  final CrossAxisAlignment? align,
});
@A2uiGenComponent(
  'Column',
  description:
      'A layout component that arranges its children vertically. To create a grid layout, nest Rows within this Column.',
)
class ColumnComponent extends \$ColumnComponent {
  const ColumnComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    ColumnProps props,
    ChildWidgetBuilder buildChild,
  ) => throw UnimplementedError();
}
''';

/// The `CheckBox` golden: the writable / two-way component — its `value` is
/// `CommonSchemasV1.dynamicBoolean`.
const String _kCheckBoxSource =
    '''
$_kCoreEnums
$_kSdkStandIns
@A2uiGenProps()
abstract class CheckBoxProps({
  @A2uiGenProp(description: 'The text to display next to the checkbox.')
  required final String? label,
  @A2uiGenWritable()
  @A2uiGenProp(
    description:
        'The current state of the checkbox (true for checked, false for unchecked).',
  )
  required bool? value,
});
@A2uiGenComponent('CheckBox', allowedChildren: [])
class CheckBoxComponent extends \$CheckBoxComponent {
  const CheckBoxComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    CheckBoxProps props,
  ) => throw UnimplementedError();
}
''';

/// The field-kind → wire-shape fixtures: one props class per
/// [PropFieldKind], plus the nested / array-of-nested cases and the
/// description / default passthroughs.
const String _kFieldKindSource =
    '''
$_kCoreEnums
$_kSdkStandIns
$_kTextAlignEnum
$_kFiveEnum
@A2uiGenProps()
abstract class ScalarProps({
  @A2uiGenProp(description: 'A string')
  required final String? text,
  @A2uiGenProp(description: 'A number')
  required final double? ratio,
  @A2uiGenProp(description: 'A flag')
  required final bool? enabled,
  @A2uiGenProp(description: 'Tags')
  required final List<String> tags,
});
@A2uiGenComponent('Scalar', allowedChildren: [])
class ScalarComponent extends \$ScalarComponent {
  const ScalarComponent();

  static Widget build(BuildContext context, A2uiGenNode node, ScalarProps props) =>
      throw UnimplementedError();
}
@A2uiGenProps()
abstract class WritableProps({
  @A2uiGenWritable()
  @A2uiGenProp(description: 'Two-way string')
  String? query,
  @A2uiGenWritable()
  @A2uiGenProp(description: 'Two-way number')
  double? amount,
  @A2uiGenWritable()
  @A2uiGenProp(description: 'Two-way flag')
  bool? agreed,
});
@A2uiGenComponent('Writable', allowedChildren: [])
class WritableComponent extends \$WritableComponent {
  const WritableComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    WritableProps props,
  ) => throw UnimplementedError();
}
@A2uiGenProps()
abstract class EnumProps({
  @A2uiGenProp(description: 'How to align', defaultValue: 'right')
  final TextAlign? align,
  final FiveChoice? five,
});
@A2uiGenComponent('Enum', allowedChildren: [])
class EnumComponent extends \$EnumComponent {
  const EnumComponent();

  static Widget build(BuildContext context, A2uiGenNode node, EnumProps props) =>
      throw UnimplementedError();
}
@A2uiGenProps()
abstract class RefProps({
  @A2uiGenProp(description: 'The single child')
  @A2uiGenChild()
  final A2uiGenNodeRef? body,
  @A2uiGenProp(description: 'The children')
  @A2uiGenChildList()
  final List<A2uiGenNodeRef>? items,
  @A2uiGenProp(description: 'What to do')
  @A2uiGenAction()
  final A2uiGenActionRef? onPress,
});
@A2uiGenComponent('Ref')
class RefComponent extends \$RefComponent {
  const RefComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    RefProps props,
    ChildWidgetBuilder buildChild,
  ) => throw UnimplementedError();
}
@A2uiGenProps()
abstract class NestedProps({
  @A2uiGenProp(description: 'The header row')
  final HeaderProps? header,
  @A2uiGenProp(description: 'The tabs')
  final List<HeaderProps>? tabs,
});
@A2uiGenComponent('Nested', allowedChildren: [])
class NestedComponent extends \$NestedComponent {
  const NestedComponent();

  static Widget build(BuildContext context, A2uiGenNode node, NestedProps props) =>
      throw UnimplementedError();
}
@A2uiGenProps()
abstract class HeaderProps({
  @A2uiGenProp(description: 'The title')
  required final String? title,
  @A2uiGenProp(defaultValue: 1)
  final int? span,
});
@A2uiGenProps()
abstract class DefaultsProps({
  @A2uiGenProp(defaultValue: 'body')
  final String? variant,
  @A2uiGenProp(defaultValue: 3)
  final int? count,
  @A2uiGenProp(defaultValue: 1.5)
  final double? ratio,
  @A2uiGenProp(defaultValue: false)
  final bool? striped,
  @A2uiGenProp(defaultValue: <String>['a', 'b'])
  final List<String>? tags,
});
@A2uiGenComponent('Defaults', allowedChildren: [])
class DefaultsComponent extends \$DefaultsComponent {
  const DefaultsComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    DefaultsProps props,
  ) => throw UnimplementedError();
}
@A2uiGenProps()
abstract class BindableNestedProps({
  @A2uiGenProp(description: 'The header row', bindable: true)
  final HeaderProps? header,
  @A2uiGenProp(description: 'The tabs', bindable: true)
  final List<HeaderProps>? tabs,
});
@A2uiGenComponent('BindableNested', allowedChildren: [])
class BindableNestedComponent extends \$BindableNestedComponent {
  const BindableNestedComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    BindableNestedProps props,
  ) => throw UnimplementedError();
}
''';

/// The `emitArgs` fixtures: args classes read through
/// `PropsReader.readFunction` (the same `_readField` classifier as the
/// component fixtures above), plus the `@A2uiGenProp` passthrough shapes the
/// function schemas need and the component emitter never emits.
///
/// ## The assumptions these fixtures pin for the code writer
///
/// * **The `any`/bare-`description` shape**: the published `required.value`
///   arg is a `{description}`-only map. The carrier assumed here is
///   `PropFieldKind` **`any`** paired with `scalar: null`, carried by a Dart
///   `Object?` field, rendered as the bare `{'description': ...}` map.
/// * **The `DynamicValue` shape**: the published `formatDate.value` arg is a
///   `DynamicValue` `$ref`. The carrier assumed here is `PropFieldKind`
///   **`dynamicValue`**, routing through
///   `commonSchemaFallback('dynamicValue')`. The Dart type carrying it is
///   `Object`.
/// * **The passthrough options** (`minimum`, `minItems`, `format`, `oneOf`,
///   `anyOf`) thread from `@A2uiGenProp` through `_readField` onto
///   `PropFieldEntry` and are emitted **verbatim**: `minimum`/`minItems`/
///   `format` merge beside the kind's shape; `oneOf` replaces the property's
///   member list; `anyOf` sits at the **args-schema top level** — emitted
///   after `required`.
const String _kArgsSource =
    '''
$_kCoreEnums
$_kSdkStandIns
$_kTextAlignEnum

// The structural fixture: scalars, a List<String>, an enum, a nested
// @A2uiGenProps class and List<Nested>, and the writable/child/action kinds —
// the same shapes _kFieldKindSource's components carry, so "field-kind reuse"
// compares emitArgs against emit property by property.
@A2uiGenProps()
abstract class StructuralArgs({
  @A2uiGenProp(description: 'A string')
  required final String? text,
  @A2uiGenProp(description: 'A number')
  required final double? ratio,
  @A2uiGenProp(description: 'A flag')
  required final bool? enabled,
  @A2uiGenProp(description: 'Tags')
  required final List<String> tags,
  @A2uiGenProp(description: 'How to align', defaultValue: 'right')
  final TextAlign? align,
  @A2uiGenProp(description: 'The header row')
  final HeaderProps? header,
  @A2uiGenProp(description: 'The tabs')
  final List<HeaderProps>? tabs,
  @A2uiGenWritable()
  @A2uiGenProp(description: 'Two-way string')
  String? query,
  @A2uiGenProp(description: 'The single child')
  @A2uiGenChild()
  final A2uiGenNodeRef? body,
  @A2uiGenProp(description: 'What to do')
  @A2uiGenAction()
  final A2uiGenActionRef? onPress,
});
@A2uiGenFunction('structural', returnType: A2uiReturnType.string,
    description: 'Structural args fixture.')
class StructuralFunction extends \$StructuralFunction {
  const StructuralFunction();

  static String call(StructuralArgs args, DataContext context) =>
      throw UnimplementedError();
}

// No required fields at all: the args form must emit an EMPTY required list
// (a component's would carry at least `component`).
@A2uiGenProps()
abstract class NoRequiredArgs({
  @A2uiGenProp(description: 'Optional one')
  final String? one,
  @A2uiGenProp(description: 'Optional two')
  final double? two,
});

// The nested @A2uiGenProps class the structural fixture references — copied
// verbatim from _kFieldKindSource's HeaderProps (same fields, descriptions and
// default) so "field kinds emit identically to the component emit" compares
// like-for-like. The synthetic library is standalone (no imports), so every
// type a fixture references must be declared here.
@A2uiGenProps()
abstract class HeaderProps({
  @A2uiGenProp(description: 'The title')
  required final String? title,
  @A2uiGenProp(defaultValue: 1)
  final int? span,
});
@A2uiGenFunction('noRequired')
class NoRequiredFunction extends \$NoRequiredFunction {
  const NoRequiredFunction();

  static Object? call(NoRequiredArgs args, DataContext context) =>
      throw UnimplementedError();
}

// The passthrough fixture: every function-specific key the component emitter
// never emits (see the per-field citations beside each fixture).

// The Dart default that lets the non-nullable `Object` DynamicValue carrier
// (dateValue) satisfy the reader's non-nullable-optional rule. It is a
// library-level const so the fold yields null rather than an AnnotationArgs
// blob (an inline `const Object()` creation has no computable constant off the
// parsed AST), and a `default:` keyword is never emitted for the
// dynamicValue kind, so the golden stays verbatim.
const Object _kDateValueDefault = Object();

@A2uiGenProps()
abstract class PassthroughArgs({
  // required's `value`: untyped/any — the bare {description} map.
  @A2uiGenProp(description: 'The value to check')
  final Object? value,
  // length's `min`/`max`: integer + minimum.
  @A2uiGenProp(description: 'The minimum length', minimum: 0)
  final int? min,
  // and/or's `values`: array of DynamicBoolean items with minItems: 2.
  @A2uiGenProp(
    description: 'The values to combine',
    minItems: 2,
  )
  required final List<bool> values,
  // openUrl's `url`: oneOf of a format:uri string, a DataBinding ref, and a
  // FunctionCall ref — the member maps sit inside the property map. The
  // member list is spliced from _kOneOfUrlMembers (the dollar keys cannot be
  // typed literally inside a const-interpolated fixture).
  @A2uiGenProp(
    description: 'The URL to open',
    oneOf: <Object?>$_kOneOfUrlMembers,
  )
  required final Object? url,
  // formatDate's `value`: the DynamicValue union.
  @A2uiGenProp(description: 'The date value', required: true)
  final Object dateValue = _kDateValueDefault,
});
@A2uiGenFunction('passthrough')
class PassthroughFunction extends \$PassthroughFunction {
  const PassthroughFunction();

  static Object? call(PassthroughArgs args, DataContext context) => null;
}

// The top-level anyOf required-branch escape hatch (length's two branches):
// declared on the args class itself, not a field.
@A2uiGenProps()
@A2uiGenProp(
  anyOf: <Object?>[
    <String, Object?>{'required': <Object?>['min']},
    <String, Object?>{'required': <Object?>['max']},
  ],
)
abstract class LengthArgs({
  @A2uiGenProp(description: 'The value to validate')
  required final String? value,
  @A2uiGenProp(description: 'The minimum length', minimum: 0)
  final int? min,
  @A2uiGenProp(description: 'The maximum length', minimum: 0)
  final int? max,
});
@A2uiGenFunction('length', returnType: A2uiReturnType.validationResult,
    description: 'Checks that the value is within a range.')
class LengthFunction extends \$LengthFunction {
  const LengthFunction();

  static ValidationResult call(LengthArgs args, DataContext context) =>
      throw UnimplementedError();
}
''';

/// The `@call` whitelist fixture (Step 1 of the whitelist prop contract):
///
/// * `GreetFunction` — the whitelisted function, annotated exactly as the
///   published surface spells it. Its args class carries a required `int` with
///   `minimum:` and an optional `String` with `format: 'string'` — the two
///   plain-scalar spellings — so the args schema is non-trivial yet carries no
///   `commonTypesRef` marker (the authored and wire forms coincide: see
///   [_kGreetArgsEntries]).
///   `GreetFunction.spec` is the hand-written stand-in for the
///   `static const FunctionSpec spec` `CodeEmitter._emitFunctionImpl` generates
///   for a function base, whose map literal comes from `SchemaEmitter.emitArgs`;
///   the test "the fixture's spec is the emitter's own args schema" checks the
///   two stay equal, so the def's `args` member is pinned exactly.
/// * `CommandComponent.command` — the `Object?` carrier (the `any` kind: the
///   annotation, not the Dart type, decides the wire shape) annotated
///   `calls: <FunctionSpec>[GreetFunction.spec]` plus
///   `contract: CallContract.callOnly`.
/// * `PlainCommandComponent.command` — the same carrier with NO `calls:` /
///   `contract:`: the no-regression pin (it keeps the bare `any` shape).
const String _kCallWhitelistSource =
    '''
$_kCoreEnums
$_kSdkStandIns

@A2uiGenProps()
abstract class GreetArgs({
  // The plain-scalar spellings (the published `length.min` and `regex.pattern`
  // shapes): the args schema carries no commonTypesRef marker, so the authored
  // and wire forms coincide and the def's `args` pin is unambiguous.
  @A2uiGenProp(description: 'How many times to greet', minimum: 0)
  required final int? times,
  @A2uiGenProp(description: 'The greeting to use', format: 'string')
  final String? greeting,
});
@A2uiGenFunction('greet', returnType: A2uiReturnType.string,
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

  static String call(GreetArgs args, DataContext context) =>
      throw UnimplementedError();
}

@A2uiGenProps()
abstract class CommandProps({
  @A2uiGenProp(
    description: 'The command',
    calls: <FunctionSpec>[GreetFunction.spec],
    contract: CallContract.callOnly,
  )
  final Object? command,
});
@A2uiGenComponent('Command', allowedChildren: [])
class CommandComponent extends \$CommandComponent {
  const CommandComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    CommandProps props,
  ) => throw UnimplementedError();
}

@A2uiGenProps()
abstract class PlainCommandProps({
  @A2uiGenProp(description: 'The command') final Object? command,
});
@A2uiGenComponent('PlainCommand', allowedChildren: [])
class PlainCommandComponent extends \$PlainCommandComponent {
  const PlainCommandComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    PlainCommandProps props,
  ) => throw UnimplementedError();
}
''';

/// The `GreetArgs` property entries of [_kCallWhitelistSource]'s
/// `GreetFunction.spec` map, spelled in a **raw** string so the literal
/// survives into the fixture source verbatim (an interpolated `'''` literal
/// would re-read every `$` as an interpolation).
///
/// Both args are the plain-scalar spellings (`minimum:` on an `int`,
/// `format: 'string'` on a `String` — the published `length.min` and
/// `regex.pattern` shapes), so the map carries no `commonTypesRef` marker: the
/// authored marker form and the wire form coincide. That keeps this step's
/// `args` pin unambiguous while the marker-unbundling question for a def's
/// args (which `catalog_json_export` merges into `$defs` verbatim) stays a
/// later step's. The literal otherwise matches what
/// `CodeEmitter._emitFunctionImpl` writes — whose map comes from
/// `SchemaEmitter.emitArgs` — and the test "the fixture's spec is the emitter's
/// own args schema" checks the two stay equal.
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

/// The Step 3 regression fixture: the `@call` whitelist whose spec is a
/// **const alias** — the shape real generated code has, and the shape
/// [_kCallWhitelistSource] does *not* use.
///
/// `CodeEmitter._emitFunctionImpl` does not construct the `FunctionSpec` in the
/// impl class. It emits `static const FunctionSpec spec = $<Pascal>Function.spec;`
/// in the impl class and the `FunctionSpec(...)` construction on the generated
/// `$`-base (the map literal lives in the generated part). So every real
/// `calls: <FunctionSpec>[Foo.spec]` names an ALIAS field whose initializer is
/// a `PrefixedIdentifier` to another class's const — never a direct
/// `FunctionSpec(...)` creation. The existing fixtures spell the direct
/// construction, which is why they stayed green while the example's emitted
/// `command` schema silently degraded to the bare `any` shape.
///
/// * `$AliasedGreetFunction.spec` — the direct construction, on the base,
///   exactly where the generated `$`-base carries it.
/// * `AliasedGreetFunction.spec` — the alias re-declaration the impl class
///   emits (`static const FunctionSpec spec = $AliasedGreetFunction.spec;`).
///   It must fold to the SAME `name` / `argumentSchemaMap`; nothing here reads
///   the declaring class, so the alias is transparent to the whitelist.
/// * `AliasedCommandComponent.command` — the `Object?` carrier annotated
///   `calls: <FunctionSpec>[AliasedGreetFunction.spec]` + `contract:
///   CallContract.callOnly`: must emit the `catalogDefRef` whitelist marker, and
///   NOT the bare `{description}` any shape.
///
/// The args class is the same `GreetArgs` spelling as
/// [_kCallWhitelistSource] — same annotations, same order — so the aliased
/// fixture's `args` pin reuses [kExpectedGreetArgsSchema] unchanged, and
/// [_kAliasedGreetArgsEntries] is byte-identical to [_kGreetArgsEntries].
const String _kAliasedCallWhitelistSource =
    '''
import 'package:my_app/lib/greet_function.dart';

$_kCoreEnums
$_kSdkStandIns

// The whitelist prop referencing the ALIASED spec carried by another library —
// the regression case.
@A2uiGenProps()
abstract class AliasedCommandProps({
  @A2uiGenProp(
    description: 'The command',
    calls: <FunctionSpec>[AliasedGreetFunction.spec],
    contract: CallContract.callOnly,
  )
  final Object? command,
});
@A2uiGenComponent('AliasedCommand', allowedChildren: [])
class AliasedCommandComponent extends \$AliasedCommandComponent {
  const AliasedCommandComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    AliasedCommandProps props,
  ) => throw UnimplementedError();
}

// The same whitelist reached through an **indirect** alias chain
// (`spec` -> `baseSpec` -> the direct construction): pins that alias resolution
// is not one-level-only.
@A2uiGenProps()
abstract class ChainedCommandProps({
  @A2uiGenProp(
    description: 'The command',
    calls: <FunctionSpec>[ChainedGreetFunction.spec],
    contract: CallContract.callOnly,
  )
  final Object? command,
});
@A2uiGenComponent('ChainedCommand', allowedChildren: [])
class ChainedCommandComponent extends \$ChainedCommandComponent {
  const ChainedCommandComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    ChainedCommandProps props,
  ) => throw UnimplementedError();
}
''';

/// The function-carrier library the aliased fixture imports — a **separate
/// library** with the direct construction in a **part file**, which is the
/// layout real generated code has: `example/lib/alert_function.dart` declares
/// `static const FunctionSpec spec = $AlertFunction.spec;` and the
/// `FunctionSpec(...)` construction lives in `alert_function.a2ui.g.dart`.
///
/// The carrier classes here are deliberately minimal: the reader never reads
/// them (no `@A2uiGenFunction`, no `call` method) — only their `spec` const is
/// consulted, from another library's annotation.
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

/// The `part` file of [_kAliasedGreetLibrary]: the generated `$`-base stand-in,
/// which carries the DIRECT `FunctionSpec` construction — the shape
/// `CodeEmitter._emitFunctionBase` writes into `<file>.a2ui.g.dart`.
const String _kAliasedGreetPart = '''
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

/// The `GreetArgs` property entries of
/// [_kAliasedGreetPart]'s `$AliasedGreetFunction.spec` map — the same
/// raw-string literal as [_kGreetArgsEntries] (it must stay identical, or the
/// aliased fixture would pin an args schema the direct fixture never produces).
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

/// The AST-route whitelist fixture: the same aliased-spec whitelist on a prop
/// whose `@A2uiGenProp` constant the reader cannot compute.
///
/// The trigger is the **non-`const` `A2uiGenProp` constructor** of
/// `kCanonicalAnnotationStandInsUnresolvablePropConst` (see
/// `resolveAstFoldPropsHost`): the annotation element resolves and the canonical
/// URI checker matches, but `computeConstantValue()` is null — the one
/// legitimate AST-fold trigger this harness can produce. (`validate:` with a
/// non-const variable is NOT a route in: `validateFlag` fails the build outright
/// rather than falling back.)
const String _kAstFoldWhitelistSource =
    '''
import 'package:my_app/lib/greet_function.dart';

$_kCoreEnums
$_kSdkStandIns

@A2uiGenProps()
abstract class AstWhitelistProps({
  @A2uiGenProp(
    description: 'The command',
    calls: <FunctionSpec>[AliasedGreetFunction.spec],
    contract: CallContract.callOnly,
  )
  final Object? command,
});
@A2uiGenComponent('AstWhitelist', allowedChildren: [])
class AstWhitelistComponent extends \$AstWhitelistComponent {
  const AstWhitelistComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    AstWhitelistProps props,
  ) => throw UnimplementedError();
}
''';

/// The args schema [_kAstFoldWhitelistSource]'s aliased spec declares — the
/// value its whitelist def's `args` member must carry verbatim.
const Map<String, Object?> kExpectedAstGreetArgsSchema =
    kExpectedGreetArgsSchema;

/// The `ActionContract.eventOnly` fixture (Step 2 of the whitelist prop
/// contract, item 3 — the **separate action axis**):
///
/// * `EventActionComponent.onPress` — `@A2uiGenAction(contract:
///   ActionContract.eventOnly)` on an `A2uiGenActionRef?`: the Action schema
///   must carry ONLY the event branch (no functionCall branch).
/// * `EventActionComponent.onTap` — the same marker with NO `contract:`: the
///   no-regression pin (the published two-branch Action union, unchanged).
/// * `EventActionComponent.onLongPress` — `@A2uiGenAction(contract:
///   ActionContract.any)`: the explicit spelling of the default, so the test
///   pins that `any` is the current behaviour rather than an accident of the
///   null branch.
///
/// Rides [_resolveHost] (the `A2uiGenActionRef` shell comes from the trusted
/// `package:a2ui_core` URI the classifier requires).
const String _kEventActionSource =
    '''
$_kCoreEnums
$_kSdkStandIns

@A2uiGenProps()
abstract class EventActionProps({
  @A2uiGenProp(description: 'Event only')
  @A2uiGenAction(contract: ActionContract.eventOnly)
  final A2uiGenActionRef? onPress,
  @A2uiGenProp(description: 'What to do')
  @A2uiGenAction()
  final A2uiGenActionRef? onTap,
  @A2uiGenProp(description: 'Explicitly both branches')
  @A2uiGenAction(contract: ActionContract.any)
  final A2uiGenActionRef? onLongPress,
});
@A2uiGenComponent('EventAction')
class EventActionComponent extends \$EventActionComponent {
  const EventActionComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    EventActionProps props,
    ChildWidgetBuilder buildChild,
  ) => throw UnimplementedError();
}
''';

/// The `Action` union's published **event** branch — the one member an
/// `@A2uiGenAction(contract: ActionContract.eventOnly)` prop must keep. Read out
/// of [action] rather than re-spelled, so the two cannot drift apart.
Map<String, Object?> eventBranch() =>
    ((action()['anyOf']! as List<Object?>)[0])! as Map<String, Object?>;

/// The `ShoutFunction` args schema [_kMultiCallSource]'s `ShoutFunction.spec`
/// declares — the value the multi-call def must hand to its second `args`
/// member verbatim. A different shape from [kExpectedGreetArgsSchema] so the
/// per-call `args` pin cannot pass by both members borrowing one schema.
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

/// The `@call` whitelist fixture for **multi-call** props (Step 2, items 1 and
/// 2). Every component whitelists the same two specs, in one of two orders, so
/// the only thing that varies between the fixtures is the order and the set:
///
/// * `MultiCommandProps.command` — a two-entry `calls:` list (`GreetFunction.spec`
///   then `ShoutFunction.spec`) + `contract: CallContract.callOnly`: the def's
///   `oneOf`
///   must have exactly 2 entries, one per call, each discriminated by its own
///   `@call` const and carrying THAT function's `argumentSchemaMap`, in
///   declaration order.
/// * `SwappedCommandComponent.command` — the same two specs in the opposite
///   order: pins that `oneOf` follows the calls-list order, not a sorted or
///   name-keyed order.
/// * `PairCommandComponent` — `left` and `right`, two props with the **same**
///   contract + calls list: `$defs` dedup must record ONE def both props
///   reference by the same name.
/// * `SingleCommandComponent.command` — the same contract with a **subset**
///   (one spec): a different calls set must get its own def, so the dedup key
///   cannot be the contract alone.
/// * `FormCommandComponent` — `send` (Greet + Shout, callOnly) and `shoutOnly`
///   (Shout alone, callOnly): two props with different calls sets in one model
///   must get two defs, and the multi-call def must not absorb the single-call
///   one.
///
/// Rides [_resolveArgsHost] like [_kCallWhitelistSource] (the `Object?` carrier
/// needs the trusted `Object` shell).
const String _kMultiCallSource =
    '''
$_kCoreEnums
$_kSdkStandIns

@A2uiGenProps()
abstract class GreetArgs({
  @A2uiGenProp(description: 'How many times to greet', minimum: 0)
  required final int? times,
  @A2uiGenProp(description: 'The greeting to use', format: 'string')
  final String? greeting,
});
@A2uiGenFunction('greet', returnType: A2uiReturnType.string,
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

  static String call(GreetArgs args, DataContext context) =>
      throw UnimplementedError();
}

@A2uiGenProps()
abstract class ShoutArgs({
  @A2uiGenProp(description: 'How loud', minimum: 1)
  required final int? volume,
});
@A2uiGenFunction('shout', returnType: A2uiReturnType.string,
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

  static String call(ShoutArgs args, DataContext context) =>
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

@A2uiGenProps()
abstract class MultiCommandProps({
  @A2uiGenProp(
    description: 'The command',
    calls: kPair,
    contract: CallContract.callOnly,
  )
  final Object? command,
});
@A2uiGenComponent('MultiCommand', allowedChildren: [])
class MultiCommandComponent extends \$MultiCommandComponent {
  const MultiCommandComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    MultiCommandProps props,
  ) => throw UnimplementedError();
}

@A2uiGenProps()
abstract class SwappedCommandProps({
  @A2uiGenProp(
    description: 'The command',
    calls: kSwappedPair,
    contract: CallContract.callOnly,
  )
  final Object? command,
});
@A2uiGenComponent('SwappedCommand', allowedChildren: [])
class SwappedCommandComponent extends \$SwappedCommandComponent {
  const SwappedCommandComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    SwappedCommandProps props,
  ) => throw UnimplementedError();
}

@A2uiGenProps()
abstract class PairCommandProps({
  @A2uiGenProp(
    description: 'The left command',
    calls: kPair,
    contract: CallContract.callOnly,
  )
  final Object? left,
  @A2uiGenProp(
    description: 'The right command',
    calls: kPair,
    contract: CallContract.callOnly,
  )
  final Object? right,
});
@A2uiGenComponent('PairCommand', allowedChildren: [])
class PairCommandComponent extends \$PairCommandComponent {
  const PairCommandComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    PairCommandProps props,
  ) => throw UnimplementedError();
}

@A2uiGenProps()
abstract class SingleCommandProps({
  @A2uiGenProp(
    description: 'The command',
    calls: <FunctionSpec>[GreetFunction.spec],
    contract: CallContract.callOnly,
  )
  final Object? command,
});
@A2uiGenComponent('SingleCommand', allowedChildren: [])
class SingleCommandComponent extends \$SingleCommandComponent {
  const SingleCommandComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    SingleCommandProps props,
  ) => throw UnimplementedError();
}

@A2uiGenProps()
abstract class FormCommandProps({
  @A2uiGenProp(
    description: 'Either command',
    calls: kPair,
    contract: CallContract.callOnly,
  )
  final Object? send,
  @A2uiGenProp(
    description: 'Only the shout',
    calls: <FunctionSpec>[ShoutFunction.spec],
    contract: CallContract.callOnly,
  )
  final Object? shoutOnly,
});
@A2uiGenComponent('FormCommand', allowedChildren: [])
class FormCommandComponent extends \$FormCommandComponent {
  const FormCommandComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    FormCommandProps props,
  ) => throw UnimplementedError();
}

/// The two axes in ONE model (the orthogonality fixture): `command` rides the
/// value-form axis (`calls:` + `CallContract.callOnly`), `onPress` rides the
/// action axis (`@A2uiGenAction(contract: ActionContract.eventOnly)`). Neither
/// may disturb the other.
@A2uiGenProps()
abstract class MixedAxisProps({
  @A2uiGenProp(
    description: 'The command',
    calls: <FunctionSpec>[GreetFunction.spec],
    contract: CallContract.callOnly,
  )
  final Object? command,
  @A2uiGenProp(description: 'Event only')
  @A2uiGenAction(contract: ActionContract.eventOnly)
  final A2uiGenActionRef? onPress,
});
@A2uiGenComponent('MixedAxis', allowedChildren: [])
class MixedAxisComponent extends \$MixedAxisComponent {
  const MixedAxisComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    MixedAxisProps props,
  ) => throw UnimplementedError();
}
''';

/// The args schema [_kCallWhitelistSource]'s `GreetFunction.spec` declares —
/// the value the `@call` whitelist def must hand to its `args` member verbatim,
/// and the value `SchemaEmitter` produces for `GreetArgs` in either form.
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

/// The closed call shape the whitelist def must emit for the function named
/// [name] with the args schema [args]: `type: object`, the `@call` **const**
/// discriminator (not the published free-form `{'type': 'string'}`), the
/// function's own args schema, both keys required, and
/// `additionalProperties: false` — callOnly means closed.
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

// -----------------------------------------------------------------------------
// Golden fixtures copied verbatim from the SDK
// -----------------------------------------------------------------------------

/// `a2ui_core-0.7.0/lib/src/basic_catalog/v1_0/catalog.g.dart` lines 31–61
/// (the `Schema.fromMap` map of `ComponentApi(name: 'Text', ...)`, whose
/// declaration begins at line 28).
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

/// `a2ui_core-0.7.0/lib/src/basic_catalog/v1_0/catalog.g.dart` lines 341–391
/// (the `Schema.fromMap` map of `ComponentApi(name: 'Column', ...)`, whose
/// declaration begins at line 338).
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

/// `a2ui_core-0.7.0/lib/src/basic_catalog/v1_0/catalog.g.dart` lines 683–710
/// (the inline `allOf` branch of `ComponentApi(name: 'CheckBox', ...)`, whose
/// declaration begins at line 675).
///
/// The published `CheckBox` is `{'type': 'object', 'allOf': [{'$ref':`
/// `'common_types.json#/$defs/Checkable'}, &lt;this map&gt;]}`. The `Checkable`
/// mixin contributes only the `checks` property (see
/// `a2ui_core/lib/src/validation/common_types.g.dart` lines 620–632), which the
/// props class does not model, so the golden compares against the component's
/// own branch: the emitter's output must equal this map, and the `allOf`
/// envelope is the SDK's authored choice, not something a props class can
/// express.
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

/// The `Weight` catalog definition the three fixtures' `catalogDefRef` markers
/// point at.
///
/// `a2ui_core-0.7.0/lib/src/basic_catalog/v1_0/catalog.g.dart` lines 1364–1368
/// (`basicCatalogV1_0`'s `definitions:` argument, which begins at line 1363).
const Map<String, Object?> kExpectedWeightDefinition = <String, Object?>{
  'type': 'number',
  'description': "The relative weight of this component within a Row or Column. This is similar to the CSS 'flex-grow' property. Note: this may ONLY be set when the component is a direct descendant of a Row or Column.",
};

/// The catalog `$defs` the published fixtures' `catalogDefRef` markers resolve
/// against (catalog.g.dart line 1363: `basicCatalogV1_0`'s `definitions:`).
const Map<String, Object?> kExpectedCatalogDefinitions = <String, Object?>{
  'Weight': kExpectedWeightDefinition,
};

// -----------------------------------------------------------------------------
// _unbundleMarkers: replica of a2ui_core's Catalog._unbundleMarkers
// -----------------------------------------------------------------------------

/// The annotation keywords `a2ui_core`'s `Catalog._unbundleMarkers` keeps
/// beside an unwrapped marker.
///
/// `a2ui_core-0.7.0/lib/src/core/catalog.dart` lines 2680–2688
/// (`_annotationKeywords`).
const Set<String> _annotationKeywords = <String>{
  'description',
  'title',
  'default',
  'deprecated',
  'readOnly',
  'writeOnly',
  'examples',
};

/// [node] as a catalog defined in code writes it: each schema marked with a
/// `commonTypesRef` becomes a `common_types.json` `$ref` that keeps only the
/// schema's annotations, each schema marked with a `catalogDefRef` becomes a
/// local `#/$defs/...` `$ref` keeping only the annotations that differ from
/// the target definition, and everything else is copied as it is.
///
/// Pure-Dart replica of `a2ui_core-0.7.0` `Catalog._unbundleMarkers`
/// (`lib/src/core/catalog.dart` lines 2635–2671) plus its helpers
/// `_externalRef` (2675–2678), `_annotationKeywords` (2680–2688),
/// `_lookupDefInMap` (2203–2231, simplified: the fixtures use plain,
/// non-chained defs), `_deepCopyValue` (3415–3430, without the inlining
/// bookkeeping), and `_jsonEquals` (3433–3452). Used by the golden round-trip
/// to prove the emitter's marker spelling is wire-equivalent to the published
/// `$ref` maps.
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

/// [ref], a reference into some spelling of `common_types.json`, as the
/// relative `common_types.json#...` a catalog document uses
/// (`catalog.dart` 2675–2678).
String _externalRef(String ref) {
  final int hash = ref.indexOf('#');
  return hash == -1 ? ref : 'common_types.json${ref.substring(hash)}';
}

/// The definition [ref] (`#/$defs/&lt;Name&gt;`) names in [defs], or null
/// (`catalog.dart` 2203–2231, without the `$ref`-chasing branch).
Map<String, Object?>? _lookupDef(String ref, Map<String, Object?> defs) {
  if (!ref.startsWith(r'#/$defs/')) return null;
  final String tail = ref.substring(8);
  if (tail.contains('/')) return null;
  final String defName = tail.replaceAll('~1', '/').replaceAll('~0', '~');
  final Object? target = defs[defName];
  if (target is! Map) return null;
  return target.cast<String, Object?>();
}

/// A deep copy of the JSON value [value] (`catalog.dart` 3415–3430).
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

/// Whether the JSON values [a] and [b] are equal (`catalog.dart` 3433–3452).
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

// -----------------------------------------------------------------------------
// CommonSchemasV1 building blocks
// -----------------------------------------------------------------------------

/// The `commonTypesRef` marker as `a2ui_core`'s `_withRef` writes it
/// (`lib/src/core/common_schemas.dart` lines 17–26) — the spelling
/// `schema_eval.dart`'s `commonTypesRef()` helper produces.
Map<String, Object?> ref(String name) => <String, Object?>{
  'commonTypesRef': 'common_types.json#/\$defs/$name',
};

/// The `DataBinding` member of a `CommonSchemasV1` union
/// (`common_schemas.dart` lines 228–240).
Map<String, Object?> binding() => <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    '@path': <String, Object?>{'type': 'string'},
  },
  'required': <Object?>['@path'],
  ...ref('DataBinding'),
};

/// The `FunctionCall` member of a `CommonSchemasV1` union
/// (`common_schemas.dart` lines 242–260).
Map<String, Object?> call() => <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    '@call': <String, Object?>{'type': 'string'},
  },
  'required': <Object?>['@call'],
  ...ref('FunctionCall'),
};

/// The `CommonSchemasV1.dynamicString` shape (`common_schemas.dart` 262–268).
Map<String, Object?> dynamicString() => <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{'type': 'string'},
    binding(),
    call(),
  ],
  ...ref('DynamicString'),
};

/// The `CommonSchemasV1.dynamicNumber` shape (`common_schemas.dart` 270–276).
Map<String, Object?> dynamicNumber() => <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{'type': 'number'},
    binding(),
    call(),
  ],
  ...ref('DynamicNumber'),
};

/// The `CommonSchemasV1.dynamicBoolean` shape (`common_schemas.dart` 278–284).
Map<String, Object?> dynamicBoolean() => <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{'type': 'boolean'},
    binding(),
    call(),
  ],
  ...ref('DynamicBoolean'),
};

/// The `DynamicValue` union as `schema_eval.dart`'s
/// `commonSchemaFallback('dynamicValue')` spells it (lines 641–651): `oneOf`
/// of the four JSON scalar/array types plus the DataBinding and FunctionCall
/// members. `formatDate.value`'s published shape (the table
/// entry must match the published `common_types.json` shape — the
/// golden verifies; here the marker routing is what is pinned).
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

/// The `CommonSchemasV1.dynamicStringList` shape (`common_schemas.dart`
/// 286–292).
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

/// The **bare** `DynamicNumber` marker map — the shape an array `items` uses
/// (the booleanList precedent, FINDING 2): just the `commonTypesRef` marker.
Map<String, Object?> dynamicNumberRef() => <String, Object?>{
  'commonTypesRef': r'common_types.json#/$defs/DynamicNumber',
};

/// The `ChildList` union as `schema_eval.dart`'s
/// `commonSchemaFallback('childList')` spells it (lines 651–664): `anyOf` of a
/// `ComponentId` array and the template object.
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

/// The `Action` union as `schema_eval.dart`'s `commonSchemaFallback('action')`
/// spells it (lines 667–683).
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

/// The `child` member as `schema_eval.dart`'s `commonSchemaFallback('child')`
/// spells it (line 665): a bare marker map.
Map<String, Object?> child() => ref('Child');

/// Whether the JSON-Schema node [node] references the `common_types.json`
/// common type [name] at ANY depth (through a `commonTypesRef` marker or an
/// unbundled `$ref`). Used to prove a restricted union really lost a branch
/// rather than merely reordering it.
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

/// The union an emitted action property actually offers, resolved through
/// whichever channel the emitter chose: the inline `anyOf` on the property, or
/// the catalog `$defs` entry its authored-form `catalogDefRef` marker (or
/// wire-form local `$ref`) points at.
///
/// The ACTION axis pins its shape this way on purpose. The channel is the
/// emitter's business — but `_unbundleMarkers` **drops** any union sitting
/// beside a `commonTypesRef` (only the annotation keywords survive that rewrite:
/// see the weight and DynamicString goldens), so a restriction expressed next to
/// the shared `Action` marker is void on the wire. The wire-form test below
/// pins exactly that, which is why the shape assertions here do not also demand
/// the marker.
Map<String, Object?> resolveActionUnion(
  Map<String, Object?> property,
  Map<String, Object?>? definitions,
) {
  if (property['anyOf'] is List<Object?> || property['oneOf'] is List<Object?>) {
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

/// The `anyOf` branches of the union [shape] presents, failing the test when the
/// restricted Action abandoned the published union keyword.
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

/// Whether the JSON-Schema node [node] carries the object key [key] at ANY
/// depth. Used to prove a restricted union really lost a branch rather than
/// merely reordering it.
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

/// The `weight` property every SDK component carries, as the **authored
/// marker form** spells it (`catalog.g.dart` lines 50–55: `type`, the `Weight`
/// definition's `description`, then the `catalogDefRef` marker).
Map<String, Object?> weightProperty() => <String, Object?>{
  'type': 'number',
  'description': kExpectedWeightDefinition['description'],
  'catalogDefRef': r'#/$defs/Weight',
};

/// The weight property after the SDK's unbundling: `{'$ref':
/// '#/$defs/Weight'}`.
///
/// The published authored map (`catalog.g.dart` lines 50–55: `type`, the
/// `Weight` definition's `description`, `catalogDefRef`) run through
/// `Catalog._unbundleMarkers` (`a2ui_core-0.7.0/lib/src/core/catalog.dart`
/// lines 2650–2662) loses the `description` — it `_jsonEquals` the `Weight`
/// definition (lines 1364–1368) — and its marker becomes `$ref`. Pinned by
/// the test "weight round-trips to a bare local ref like the SDK's
/// unbundler".
const Map<String, Object?> kExpectedWireWeight = <String, Object?>{
  r'$ref': r'#/$defs/Weight',
};

/// [fixture] with its `properties.weight` rewritten to the **published
/// authored** three-key map (`catalog.g.dart` lines 50–55: `type`, the
/// `Weight` definition's `description`, then the `catalogDefRef` marker).
///
/// ## The weight exemption (PM ruling on Finding B, cited)
///
/// The published weight property is an SDK **authored-form** artifact: it
/// carries `description` verbatim from the `Weight` catalog definition
/// (`catalog.g.dart` lines 1364–1368) beside the `catalogDefRef` marker. The
/// SDK's own unbundler (`a2ui_core-0.7.0/lib/src/core/catalog.dart` lines
/// 2650–2662) rewrites `catalogDefRef` to `$ref` and DROPS annotation keywords
/// whose value `_jsonEquals` the target definition — so unbundling the
/// published property yields `{'$ref': '#/$defs/Weight'}` (see
/// [kExpectedWireWeight]), NOT the published map itself: the published map is
/// not a fixed point of unbundling for weight.
///
/// Both golden assertions therefore compare against `wireFormOf(fixture)`:
/// every NON-weight property is still compared verbatim (that is where wire
/// fidelity lives), and weight is compared in the published authored
/// spelling — which is exactly what the emitter authors (the marker form) and
/// what `emitWire` re-serializes. The exemption is pinned honestly by the test
/// "weight round-trips to a bare local ref like the SDK's unbundler".
Map<String, Object?> wireFormOf(Map<String, Object?> fixture) {
  final Map<String, Object?> props = Map<String, Object?>.from(
    fixture['properties']! as Map<String, Object?>,
  );
  props['weight'] = kExpectedWireWeight;
  return <String, Object?>{...fixture, 'properties': props};
}

/// `[entry]`'s `calls` member, failing the test with [whenMissing] when the
/// model does not declare it. Dynamic: the model surface is read through a
/// bridge so this file keeps compiling even if the field is renamed or removed
/// (a plain `entry.calls` would not compile, and this file must keep compiling
/// so the wire-fidelity goldens stay runnable). The bridge turns "field
/// missing" into a named failure instead of a raw NoSuchMethodError.
Object? callsOf(PropFieldEntry entry, String whenMissing) {
  try {
    return (entry as dynamic).calls;
  } on NoSuchMethodError {
    fail(whenMissing);
  }
}

/// `[entry]`'s `contract` member, failing the test with [whenMissing] when the
/// model does not declare it. Dynamic for the same reason as [callsOf].
Object? contractOf(PropFieldEntry entry, String whenMissing) {
  try {
    return (entry as dynamic).contract;
  } on NoSuchMethodError {
    fail(whenMissing);
  }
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
    // The `@call` whitelist fixture rides the args-host route: its `command`
    // carrier is an `Object?`, and only that layout registers the
    // `package:a2ui_core` `Object` shell the `any` kind needs.
    callWhitelistLibrary = await _resolveArgsHost(
      _kCallWhitelistSource,
      'package:my_app/lib/command.dart',
    );
    // The Step 3 regression fixture rides the same args-host route, but its
    // aliased spec lives in ANOTHER library whose direct construction sits in a
    // part file — the layout real generated code has.
    aliasedCallWhitelistLibrary = await _resolveArgsHost(
      _kAliasedCallWhitelistSource,
      'package:my_app/lib/aliased_command.dart',
      extraFiles: <SyntheticFile>[
        SyntheticFile(
          'package:my_app/lib/greet_function.dart',
          _kAliasedGreetLibrary,
        ),
        SyntheticFile('package:my_app/lib/greet_function.g.dart', _kAliasedGreetPart),
      ],
    );
    // The multi-call / dedup fixtures ride the same args-host route: their
    // whitelisted carriers are `Object?`.
    multiCallLibrary = await _resolveArgsHost(
      _kMultiCallSource,
      'package:my_app/lib/multi_command.dart',
    );
    // The two-axes fixture rides the same args-host route: its whitelisted
    // carrier is an `Object?` and its action carrier the trusted action ref.
    mixedAxisLibrary = await _resolveArgsHost(
      _kMultiCallSource,
      'package:my_app/lib/mixed_axis.dart',
    );
    // The ActionContract fixture's carrier is the trusted `A2uiGenActionRef`
    // shell, so it rides the plain host route (no Object carrier needed).
    eventActionLibrary = await _resolveHost(
      _kEventActionSource,
      'package:my_app/lib/event_action.dart',
    );
    reader = PropsReader();
  });

  /// Reads the component whose annotated implementation class is
  /// [componentClass] from [library] (the reader's anchor is the
  /// annotated class; it locates the static `build` method and reads the props
  /// class off its parameter type).
  PropsModel read(LibraryElement library, String componentClass) =>
      reader.readProps(classNamed(library, componentClass));

  /// The schema map the component [componentClass] emits, read from [library].
  Map<String, Object?> emit(LibraryElement library, String componentClass) =>
      SchemaEmitter().emit(read(library, componentClass));

  /// The `properties` map of an emitted [schema].
  Map<String, Object?> properties(Map<String, Object?> schema) {
    expect(
      schema['properties'],
      isA<Map<String, Object?>>(),
      reason: 'emitted schema has no "properties" map: $schema',
    );
    return schema['properties']! as Map<String, Object?>;
  }

  /// The property named [name] of an emitted [schema], failing the test when
  /// the emitter dropped it.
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

  /// Asserts [actual] deep-equals [expected]: key sets must match exactly, map
  /// key order is irrelevant, list order is not.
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

  /// Reads the [FunctionModel] of the `@A2uiGenFunction`-annotated implementation
  /// class [functionClass] from [library] (the reader locates the static
  /// `call` method and reads the args class off its parameter type).
  ///
  /// `FunctionModel PropsReader.readFunction(InterfaceElement functionClass)`
  /// — the function entry point.
  FunctionModel readFn(LibraryElement library, String functionClass) =>
      reader.readFunction(classNamed(library, functionClass));

  /// The args schema map the function [functionClass] emits through [emitter]
  /// (marker form), read from [library].
  Map<String, Object?> emitArgsWith(
    SchemaEmitter emitter,
    LibraryElement library,
    String functionClass,
  ) => emitter.emitArgs(readFn(library, functionClass));

  /// The args schema map the function [functionClass] emits (marker form),
  /// read from [library].
  Map<String, Object?> emitArgs(LibraryElement library, String functionClass) =>
      emitArgsWith(SchemaEmitter(), library, functionClass);

  /// The **wire form** of the args schema the function [functionClass] emits,
  /// read from [library].
  Map<String, Object?> emitArgsWire(
    LibraryElement library,
    String functionClass,
  ) => SchemaEmitter().emitArgsWire(readFn(library, functionClass));

  group('golden wire tests', () {
    test('Text re-declared as a props class emits the SDK Text schema', () {
      final PropsModel model = read(textLibrary, 'TextComponent');
      expectSchema(
        SchemaEmitter().emitWire(model),
        wireFormOf(kExpectedTextSchema),
        reason:
            'the wire form must deep-equal catalog.g.dart lines 31-61 '
            'with weight in the unbundled spelling (see kExpectedWireWeight)',
      );
      expectSchema(
        _unbundleMarkers(
          SchemaEmitter().emit(model),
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
        SchemaEmitter().emitWire(model),
        wireFormOf(kExpectedColumnSchema),
        reason:
            'the wire form must deep-equal catalog.g.dart lines 341-391 '
            'with weight in the unbundled spelling (see kExpectedWireWeight), '
            "including the top-level description the reader sources from "
            "@A2uiGenComponent(description:)",
      );
      expectSchema(
        _unbundleMarkers(
          SchemaEmitter().emit(model),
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
          SchemaEmitter().emitWire(model),
          wireFormOf(kExpectedCheckBoxSchema),
          reason:
              'the wire form must deep-equal the inline allOf branch of '
              'catalog.g.dart lines 683-710 with weight in the unbundled '
              'spelling (see kExpectedWireWeight; the Checkable mixin only '
              'contributes `checks`, which the props class does not model)',
        );
        expectSchema(
          _unbundleMarkers(
            SchemaEmitter().emit(model),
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
      final SchemaEmitter emitter = SchemaEmitter();
      final Map<String, Object?> withWeight = emitter.emit(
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
        emitter.lastCatalogDefinitions,
        equals(<String, Object?>{'Weight': kExpectedWeightDefinition}),
        reason:
            'the Weight definition the catalogDefRef marker points at '
            'must be reported for the catalog composition',
      );
    });

    test('weight round-trips to a bare local ref like the SDK\'s unbundler', () {
      // Pins the weight exemption the goldens rely on (see wireFormOf): the
      // published authored weight property is NOT a fixed point of the SDK's
      // own unbundling — its `description` `_jsonEquals` the Weight definition
      // and is dropped, and `catalogDefRef` becomes `$ref`
      // (a2ui_core catalog.dart 2650–2662; catalog.g.dart 1364–1368).
      // 1. The emitted weight property, unbundled, is the bare local ref.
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
      // 2. The published authored weight differs from its unbundled form
      // exactly because the description is definition-equal.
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
    });

    test('the golden fixtures keep the published required lists', () {
      // Guards the fixtures themselves: `required` is compared as a list, so
      // the emitter must reproduce the published order.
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
        // `RefProps` is annotated `@A2uiGenComponent('Ref')`: the emitter uses the
        // model's componentName, never the props class name.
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

    test('@A2uiGenWritable emits the matching Dynamic* union', () {
      // The SDK spells a two-way prop (CheckBox.value, TextField.value,
      // Slider.value, ChoicePicker.value) as a plain Dynamic* union: the
      // write-back is a decoder concern (raw.writable(k)), not a schema one.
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
      // The wide-A2uiEnum arity workaround is gone: seven members is
      // an ordinary enum declaration now, and every wire value must reach the
      // schema in declaration order.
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

    test('@A2uiGenChild emits the bare Child marker', () {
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

    test('@A2uiGenChildList emits the ChildList union', () {
      final Map<String, Object?> schema = emit(
        fieldKindLibrary,
        'RefComponent',
      );
      expectSchema(property(schema, 'items'), <String, Object?>{
        ...childList(),
        'description': 'The children',
      });
    });

    test('@A2uiGenAction emits the Action union', () {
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
            'nested props are literal-only by default; whole-value '
            'DataBinding/FunctionCall requires bindable: true '
            '(A2UIGEN_ISSUE #2, gated by a2ui_core 0.9.0 binder limitation)',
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
            'array-of-nested-props is literal-only by default; '
            'whole-value binding requires bindable: true (A2UIGEN_ISSUE #2)',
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

    test('a nested props class emits a bindable object union when opted in '
        '(A2UIGEN_ISSUE #2)', () {
      final Map<String, Object?> schema = emit(
        fieldKindLibrary,
        'BindableNestedComponent',
      );
      final Map<String, Object?> header = property(schema, 'header');
      final List<Object?> members = header['oneOf']! as List<Object?>;
      expect(members, hasLength(3));
      expectSchema(members[0]! as Map<String, Object?>, <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'title': <String, Object?>{
            ...dynamicString(),
            'description': 'The title',
          },
          'span': <String, Object?>{...dynamicNumber(), 'default': 1},
        },
        'required': <Object?>['title'],
      });
      expectSchema(members[1]! as Map<String, Object?>, binding());
      expectSchema(members[2]! as Map<String, Object?>, call());
      expect(header['description'], 'The header row');
    });

    test('List<NestedProps> emits a bindable array union when opted in '
        '(A2UIGEN_ISSUE #2)', () {
      final Map<String, Object?> schema = emit(
        fieldKindLibrary,
        'BindableNestedComponent',
      );
      final Map<String, Object?> tabs = property(schema, 'tabs');
      final List<Object?> members = tabs['oneOf']! as List<Object?>;
      expect(members, hasLength(3));
      final Map<String, Object?> array = members[0]! as Map<String, Object?>;
      expect(array['type'], 'array');
      expectSchema(members[1]! as Map<String, Object?>, binding());
      expectSchema(members[2]! as Map<String, Object?>, call());
      final List<Object?> itemMembers =
          (array['items']! as Map<String, Object?>)['oneOf']! as List<Object?>;
      expect(itemMembers, hasLength(3));
      expectSchema(itemMembers[0]! as Map<String, Object?>, <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'title': <String, Object?>{
            ...dynamicString(),
            'description': 'The title',
          },
          'span': <String, Object?>{...dynamicNumber(), 'default': 1},
        },
        'required': <Object?>['title'],
      });
      expectSchema(itemMembers[1]! as Map<String, Object?>, binding());
      expectSchema(itemMembers[2]! as Map<String, Object?>, call());
    });
  });

  group('description and default passthrough', () {
    test('defaultValue becomes the schema default per scalar kind', () {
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
      final Map<String, Object?> schema = SchemaEmitter().emit(model);
      final List<Object?> members =
          property(schema, 'values')['oneOf']! as List<Object?>;
      expect(members, hasLength(3));
      expectSchema(members[0]! as Map<String, Object?>, <String, Object?>{
        'type': 'array',
        'items': dynamicNumberRef(),
      }, reason: 'the literal array member carries DynamicNumber items');
      expectSchema(members[1]! as Map<String, Object?>, binding());
      expectSchema(members[2]! as Map<String, Object?>, call());
      // The integer spelling shares the wire shape: JSON numbers carry both,
      // and int-ness is a decode concern (each element is rounded).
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
        final Map<String, Object?> schema = SchemaEmitter().emit(model);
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
      // The emitter must work on the public PropsModel/PropFieldEntry
      // constructors alone — the registry composition and the
      // CLI round-trip depend on that.
      final PropsModel model = PropsModel(
        componentName: 'Badge',
        // Unified shape: the annotated implementation class and the generated
        // base it extends.
        componentClassName: 'BadgeComponent',
        componentBaseName: r'$BadgeComponent',
        propsClassName: 'BadgeProps',
        // Unified shape: builderName carries the business-logic method name.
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

      expectSchema(SchemaEmitter().emit(model), <String, Object?>{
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
      // The nested object's fields go through the SAME property emission as a
      // component's, so a numberList nested one level deep must carry the
      // identical bindable array union the top-level test above pins — and the
      // nested object itself stays a plain object (no `component`
      // discriminator, no `weight`).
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

      // The top-level spelling, as the component route emits it.
      final Map<String, Object?> topLevel = SchemaEmitter().emit(chart);
      final List<Object?> topMembers =
          property(topLevel, 'values')['oneOf']! as List<Object?>;

      for (final PropFieldKind kind in <PropFieldKind>[
        PropFieldKind.nestedProps,
        PropFieldKind.arrayOfNestedProps,
      ]) {
        final Map<String, Object?> schema = SchemaEmitter().emit(host(kind));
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
        // Unified shape: builderName carries the business-logic method name.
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
      final Map<String, Object?> schema = SchemaEmitter().emit(model);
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
    // The args-form contract: the SAME property emission as
    // `emit`, minus the component half, plus `unevaluatedProperties: false`
    // and the function-specific passthrough keys.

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
        final SchemaEmitter emitter = SchemaEmitter();
        final Map<String, Object?> schema = emitArgsWith(
          emitter,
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
          emitter.lastCatalogDefinitions,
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
      // emit/emitWire reset lastCatalogDefinitions at the start of every call;
      // emitArgs must do the same, or a stale Weight def leaks into the
      // catalog composition through the function route.
      final SchemaEmitter emitter = SchemaEmitter();
      emitter.emit(read(textLibrary, 'TextComponent'));
      expect(
        emitter.lastCatalogDefinitions,
        contains('Weight'),
        reason: 'precondition: the component emit records Weight',
      );
      emitArgsWith(emitter, argsLibrary, 'NoRequiredFunction');
      expect(
        emitter.lastCatalogDefinitions,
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
      // Full field-kind reuse: the SAME PropFieldEntry/_readField classifier —
      // emitArgs consumes FunctionModel.fields exactly as emit consumes
      // PropsModel.fields. Compared property by property against the
      // component fixture's shapes (_kFieldKindSource's ScalarProps /
      // EnumProps / RefProps / NestedProps).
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
      // The published `required.value` arg (catalog.g.dart's `required`
      // function) is a {description}-only map — no type, no marker. The
      // classifier carrier assumed here is PropFieldKind `any` over an
      // `Object?` field (see the _kArgsSource note for the code writer).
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
      // length.min/max (catalog.g.dart): {'type': 'integer', 'minimum': 0}.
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
            '@A2uiGenProp(minimum:) on an int field emits integer + '
            'minimum (NOT the DynamicNumber union): the published length '
            'args are plain integers',
      );
    });

    test('the minItems passthrough emits array plus items plus minItems', () {
      // and/or.values (catalog.g.dart:1294): {'type': 'array', 'items':
      // {'$ref': 'common_types.json#/$defs/DynamicBoolean'}, 'minItems': 2}.
      // The published wire form has items as the BARE $ref — in the authored
      // (marker) form, the bare commonTypesRef map — NOT the full
      // DynamicBoolean union. The golden is the wire-fidelity gate, so this
      // expectation is re-pinned to the published bare marker.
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
            '@A2uiGenProp(minItems:) on a List<bool> field emits the array '
            'shape with items as the BARE commonTypesRef marker (the '
            'published and/or shape, catalog.g.dart:1294) and minItems '
            'verbatim',
      );
    });

    test('the oneOf passthrough emits the member list verbatim', () {
      // openUrl.url (catalog.g.dart): oneOf of a format:uri string and the
      // DataBinding/FunctionCall $refs. The member maps sit INSIDE the
      // property map, so _unbundleMarkers preserves them.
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
            '@A2uiGenProp(oneOf:) emits the declared member list verbatim '
            '(the members are wire-form \$refs authored by the developer)',
      );
    });

    test(
      'the DynamicValue property routes through the common fallback table',
      () {
        // formatDate.value (catalog.g.dart): a DynamicValue $ref. The marker
        // form must carry commonTypesRef '.../$defs/DynamicValue' (the
        // marker-spelling proof; the golden deep-equals the published
        // map) and the wire form must be the bare $ref.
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
      // length's two required branches (catalog.g.dart): the args schema's
      // top-level anyOf, declared via the @A2uiGenProp(anyOf:) escape hatch on
      // the args class (see _kArgsSource for the placement assumption).
      final Map<String, Object?> schema = emitArgs(
        argsLibrary,
        'LengthFunction',
      );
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
      // The branch list sits outside any marker, so it survives unbundling.
      final Map<String, Object?> wire = emitArgsWire(
        argsLibrary,
        'LengthFunction',
      );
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
      // The two-gate convention on a small synthetic args class (NOT the 14
      // published functions — that is function_golden_test.dart):
      // _unbundleMarkers(emitArgs(model)) deep-equals emitArgsWire(model),
      // so a mis-spelled commonTypesRef marker fails.
      final SchemaEmitter markerEmitter = SchemaEmitter();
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
            'replica, must equal the emitter\'s own wire form',
      );
      // And the wire form is the published function shape: every Dynamic*
      // property is a bare $ref + description, the schema closes with
      // unevaluatedProperties, and no weight/component appears anywhere.
      expect(property(wire, 'text'), <String, Object?>{
        r'$ref': r'common_types.json#/$defs/DynamicString',
        'description': 'A string',
      });
      expect(wire['unevaluatedProperties'], false);
      expect(properties(wire).containsKey('weight'), isFalse);
      expect(properties(wire).containsKey('component'), isFalse);
    });

    test('a hand-built FunctionModel emits without the analyzer', () {
      // Same contract the component group pins for PropsModel/PropFieldEntry:
      // The registry composition builds FunctionModels directly.
      final FunctionModel model = FunctionModel(
        functionName: 'formatPrice',
        functionClassName: 'FormatPriceFunction',
        functionBaseName: r'$FormatPriceFunction',
        argsClassName: 'FormatPriceArgs',
        // Unified shape: bodyName carries the business-logic method name.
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
      expectSchema(SchemaEmitter().emitArgs(model), <String, Object?>{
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

  // ===========================================================================
  // The `@call` whitelist prop contract (Step 1).
  //
  // A prop annotated `calls: <FunctionSpec>[X.spec]` plus
  // `contract: CallContract.callOnly` emits a `catalogDefRef` marker to a
  // catalog `$defs/<Name>` entry whose body is a `oneOf` of the closed call
  // shapes — one per whitelisted function — and NOTHING else: no literal
  // branch, no `@path` DataBinding branch, no free-form FunctionCall branch,
  // no `commonTypesRef` marker. The prop's own map keeps only the annotation
  // keywords (`description`/`default`).
  //
  // The def is recorded in `SchemaEmitter.lastCatalogDefinitions` (the same
  // channel `weight` uses), so `emitWire` unbundles the marker to
  // `{'$ref': '#/$defs/<Name>'}`.
  //
  // The def NAME is deliberately not pinned: the design doc's
  // `#/$defs/CommandCall` is an example. Every assertion here resolves the
  // marker the emitter actually chose and asserts against the def recorded
  // under that same key.
  //
  // ## The API contract this group assumes
  //
  // * `package:a2uigen_annotation` gains `CallContract` — the closed const set
  //   `callOnly` / `literalOrCall` / `dynamicValue` / `literalOnly`, each
  //   carrying `allowLiteral` / `allowBinding` / `allowCall` plus
  //   `additionalProperties` — and `A2uiGenProp` gains
  //   `final List<FunctionSpec>? calls;` plus `final CallContract? contract;`.
  //   Both null by default, so every existing prop keeps its kind's own shape.
  // * `PropFieldEntry` gains the same two fields and
  //   `PropClassifier.readField` threads them.
  // * `SchemaEmitter` renders a `calls:`-bearing field as the `catalogDefRef`
  //   marker (instead of the kind's own shape) and records the def through
  //   `_recordCatalogDef`, the channel `weight` already uses.
  // ===========================================================================

  group('the @call whitelist prop contract', () {
    /// The `#/$defs/<Name>` the `command` property's `catalogDefRef` marker
    /// points at, failing the test when the property carries no such marker.
    String defRefOf(Map<String, Object?> commandProperty) {
      expect(
        commandProperty.containsKey('catalogDefRef'),
        isTrue,
        reason:
            'a calls:+callOnly prop must emit a catalogDefRef marker, got '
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

    /// The catalog definition the `command` property of the emitted
    /// [schema] references, taken from the emitter's [emitter]'s
    /// [SchemaEmitter.lastCatalogDefinitions] under the same key the marker
    /// names.
    Map<String, Object?> defFor(
      SchemaEmitter emitter,
      Map<String, Object?> schema,
    ) {
      final Map<String, Object?> commandProperty = property(schema, 'command');
      final String ref = defRefOf(commandProperty);
      final Map<String, Object?>? defs = emitter.lastCatalogDefinitions;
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

    test('the fixture\'s spec is the emitter\'s own args schema', () {
      // The hand-written GreetFunction.spec stands in for the literal
      // CodeEmitter._emitFunctionImpl generates, whose map comes from
      // SchemaEmitter.emitArgs. If this drifts, every args assertion below
      // pins a schema the generator would never produce. The plain-scalar
      // args make the authored and wire forms coincide, so both are checked.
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
      final SchemaEmitter emitter = SchemaEmitter();
      final Map<String, Object?> schema =
          emitter.emit(read(callWhitelistLibrary, 'CommandComponent'));
      final Map<String, Object?> command = property(schema, 'command');
      final String ref = defRefOf(command);

      // The prop's own map is the marker plus the annotation keywords only:
      // no literal / @path / DataBinding / FunctionCall / DynamicValue branch
      // survives (the design doc's §9 success criterion).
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

      // The def itself: a oneOf of exactly the whitelisted call shapes.
      final Map<String, Object?> def = defFor(emitter, schema);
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
      final SchemaEmitter emitter = SchemaEmitter();
      final Map<String, Object?> schema =
          emitter.emit(read(callWhitelistLibrary, 'CommandComponent'));
      final Map<String, Object?> def = defFor(emitter, schema);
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
      final SchemaEmitter emitter = SchemaEmitter();
      final Map<String, Object?> markerForm = emitter.emit(model);
      final String ref = defRefOf(property(markerForm, 'command'));

      // emitWire unbundles the marker the same way the SDK's unbundler does:
      // {'$ref': '#/$defs/<Name>'} plus the annotation keywords that do not
      // _jsonEquals the target def. The whitelist def carries no description,
      // so the prop's description survives (unlike weight, whose description
      // _jsonEquals the Weight definition and is dropped — see
      // kExpectedWireWeight).
      expectSchema(
        SchemaEmitter().emitWire(model),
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
        reason: 'the wire form unbundles catalogDefRef to $ref',
      );

      // Cross-check against the local replica of a2ui_core's unbundler.
      expectSchema(
        _unbundleMarkers(markerForm, emitter.lastCatalogDefinitions!)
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

    test(
      'a carrier prop without calls:/contract: keeps the bare any shape',
      () {
        // The no-regression pin: the same Object? carrier with no
        // calls:/contract: stays the {description}-only map, and no extra def
        // is recorded.
        final SchemaEmitter emitter = SchemaEmitter();
        final Map<String, Object?> schema = emitter.emit(
          read(callWhitelistLibrary, 'PlainCommandComponent'),
        );
        expectSchema(
          property(schema, 'command'),
          <String, Object?>{'description': 'The command'},
          reason:
              'without calls:/contract: the any carrier keeps its published '
              'bare {description} shape',
        );
        expect(
          emitter.lastCatalogDefinitions,
          equals(kExpectedCatalogDefinitions),
          reason: 'no whitelist def is recorded for a plain any prop',
        );
      },
    );

    test('the whitelist def carries no per-prop annotation keyword', () {
      // Dedup invariant (§5.3): two props with the same contract + calls set
      // share ONE def, so a per-prop keyword must never move into the def
      // body. If the def carried the prop's `description`, a second prop with
      // the same whitelist but a different description would have to be given
      // its own def (or silently borrow the first one's text).
      final SchemaEmitter emitter = SchemaEmitter();
      final Map<String, Object?> schema =
          emitter.emit(read(callWhitelistLibrary, 'CommandComponent'));
      final Map<String, Object?> def = defFor(emitter, schema);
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

    // ---------------------------------------------------------------------
    // The reader half: `calls:` / `contract:` reach PropFieldEntry.
    //
    // PropFieldEntry does not declare the two fields yet, so the model surface
    // is read through a dynamic bridge (a plain `entry.calls` would not
    // compile, and this file must keep compiling so the wire-fidelity goldens
    // stay runnable). The bridge turns "field missing" into a named failure
    // instead of a raw NoSuchMethodError. Once `calls`/`contract` land, delete
    // [callsOf] / [contractOf] and use the typed getters.
    // ---------------------------------------------------------------------

    test(
      'the reader threads the whitelist and the contract onto the entry',
      () {
        final PropsModel model = read(
          callWhitelistLibrary,
          'CommandComponent',
        );
        final PropFieldEntry entry = model.fields.singleWhere(
          (PropFieldEntry f) => f.name == 'command',
        );

        final Object? calls = callsOf(
          entry,
          'calls: <FunctionSpec>[GreetFunction.spec] must reach '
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
        final Object? spec = whitelist.single;
        expect(
          (spec as dynamic).name,
          equals('greet'),
          reason:
              'the whitelist entry is the FunctionSpec read off the annotation '
              "const (spec.name is the @call discriminator's source) — not a "
              'String and not a Type token',
        );

        final dynamic contract = contractOf(
          entry,
          'contract: CallContract.callOnly must reach '
              'PropFieldEntry.contract: add `final CallContract? contract;` '
              'to PropFieldEntry and thread it in PropClassifier.readField',
        );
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

    test('a prop with no calls:/contract: reports them as null', () {
      final PropsModel model = read(
        callWhitelistLibrary,
        'PlainCommandComponent',
      );
      final PropFieldEntry entry = model.fields.singleWhere(
        (PropFieldEntry f) => f.name == 'command',
      );
      final String missing =
          'a prop with no calls:/contract: must still report both keys on '
          'PropFieldEntry (null) — the emitter branches on them';
      expect(
        callsOf(entry, missing),
        isNull,
        reason: 'no calls: => no whitelist',
      );
      expect(
        contractOf(entry, missing),
        isNull,
        reason: 'no contract: => the kind keeps its own shape',
      );
    });
  });

  // ===========================================================================
  // STEP 3 REGRESSION — the `@call` whitelist survives the shapes real generated
  // code produces.
  //
  // `CodeEmitter._emitFunctionImpl` never constructs the `FunctionSpec` in the
  // impl class. It emits
  //
  //     static const FunctionSpec spec = $<Pascal>Function.spec;
  //
  // and puts the `FunctionSpec(...)` construction on the generated `$`-base. So
  // in real generated code every `calls: <FunctionSpec>[Foo.spec]` names a
  // *const alias to another class's const field*, declared in a part file of a
  // library the annotated component only imports. `example/lib/alert_function.dart`
  // plus `alert_function.a2ui.g.dart` are exactly that shape.
  //
  // The Step 1/2 fixtures all spelled the direct construction
  // (`static const FunctionSpec spec = FunctionSpec('greet', {...})`) on the impl
  // class itself, in the same library as the prop. So nothing pinned the real
  // shape, and the example silently lost its whitelist: `command` emitted the
  // bare `{description: ...}` any shape and no catalog `$defs` entry appeared.
  //
  // ## Measured state of the two reader routes (measured, not assumed)
  //
  // * **Constant route + const alias: WORKS.** The four "const alias" tests
  //   below pass today, including across a library/part boundary and through a
  //   two-hop alias chain. `functionSpecFromObject` receives the alias's
  //   *resolved* `DartObject` from `toListValue()`, so it never has to peel the
  //   alias itself. The evaluator's stated root cause ("`functionSpecFromObject`
  //   does not resolve the const alias") does NOT reproduce in-process — and
  //   reading the current `example/lib/ui/button_component.a2ui.g.dart` shows
  //   `command: {catalogDefRef: #/$defs/FunctionCall_callOnly_alert}`, so the
  //   example's committed output is already the fixed shape.
  // * **Declaration-AST route: BROKEN.** `annotation_reader.dart`'s fallback
  //   `PropAnnotation` sets neither `calls:` nor `contract:`, so a prop whose
  //   `@A2uiGenProp` constant cannot be computed loses the whitelist and degrades
  //   to the bare any shape. That is what the last test in this group pins, and
  //   it FAILS today.
  //
  // The silent degradation is what all of these tests forbid: a whitelist the
  // reader cannot fold must fail loudly, never fall through to bare `any`.
  //
  // ## What the fix must satisfy
  //
  // * `annotation_reader.dart`'s AST-fallback `PropAnnotation` must fold
  //   `calls:`/`contract:` too (it currently sets neither).
  // * The const-alias behaviour the tests below already pin must be *kept* —
  //   they are the guard against a fix that regresses the constant route.
  //   If the build-time failure the example showed turns out to be a stale
  //   generated file rather than a code defect, these tests still stay green.
  // ===========================================================================

  group('the @call whitelist reads a const alias (Step 3 regression)', () {
    /// The `$defs` key a `#/$defs/<Name>` marker names.
    String defNameOf(String ref) => ref.substring(r'#/$defs/'.length);

    /// The catalog definition the `command` property of [schema] references,
    /// resolved through the marker the emitter actually chose (def names are not
    /// pinned — same ruling as Step 1/2).
    Map<String, Object?> aliasedDefFor(
      SchemaEmitter emitter,
      Map<String, Object?> schema,
    ) {
      final Map<String, Object?> command = property(schema, 'command');
      final Object? marker = command['catalogDefRef'];
      expect(
        marker,
        isA<String>(),
        reason:
            'calls: <FunctionSpec>[AliasedGreetFunction.spec] must emit a '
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
      final Map<String, Object?>? defs = emitter.lastCatalogDefinitions;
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

    /// The catalog definition the direct-construction fixture's `command`
    /// property references — the comparison target for the aliased def.
    Map<String, Object?> directDefFor(
      SchemaEmitter emitter,
      Map<String, Object?> schema,
    ) {
      final Object? marker = property(schema, 'command')['catalogDefRef'];
      expect(
        marker,
        isA<String>(),
        reason: 'the direct-construction fixture must emit the marker: $marker',
      );
      final Map<String, Object?>? defs = emitter.lastCatalogDefinitions;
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

    test(
      'the reader folds the aliased spec into a non-empty calls list',
      () {
        // The critical regression pin. The direct-construction fixture passes
        // this exact assertion; the alias must not behave differently.
        final PropsModel model = read(
          aliasedCallWhitelistLibrary,
          'AliasedCommandComponent',
        );
        final PropFieldEntry entry = model.fields.singleWhere(
          (PropFieldEntry f) => f.name == 'command',
        );

        final Object? calls = callsOf(
          entry,
          'calls: <FunctionSpec>[AliasedGreetFunction.spec] must reach '
              'PropFieldEntry.calls: add the field and thread it in '
              'PropClassifier.readField',
        );
        expect(
          calls,
          isA<List<Object?>>(),
          reason:
              'calls: <FunctionSpec>[AliasedGreetFunction.spec] must reach '
              'PropFieldEntry.calls — an alias to another class\'s const field '
              'is not a reason to fold the whole list to null',
        );
        final List<Object?> whitelist = calls! as List<Object?>;
        expect(
          whitelist,
          hasLength(1),
          reason: 'the fixture whitelists exactly one function',
        );

        final Object? spec = whitelist.single;
        expect(
          (spec as dynamic).name,
          equals('greet'),
          reason:
              "the aliased spec's FunctionSpec.name must fold to 'greet' — it is "
              "the @call discriminator's source. A null here means the alias "
              'resolved to nothing',
        );
        expect(
          (spec as dynamic).argumentSchemaMap,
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
        expect(
          <Object?>[
            (contract as dynamic).allowLiteral,
            (contract as dynamic).allowBinding,
            (contract as dynamic).allowCall,
            (contract as dynamic).additionalProperties,
          ],
          equals(<Object?>[false, false, true, false]),
          reason: 'the folded contract is callOnly',
        );
      },
    );

    test(
      'the aliased whitelist emits the catalogDefRef marker, not bare any',
      () {
        // The wire-visible half of the regression: before the fix this property
        // was exactly {'description': 'The command'} and no def was recorded —
        // indistinguishable from a prop that never declared calls: at all.
        final SchemaEmitter emitter = SchemaEmitter();
        final Map<String, Object?> schema =
            emitter.emit(read(aliasedCallWhitelistLibrary, 'AliasedCommandComponent'));
        final Map<String, Object?> command = property(schema, 'command');

        expect(
          command,
          isNot(
            equals(<String, Object?>{'description': 'The command'}),
          ),
          reason:
              'the bare any shape is the regression: an aliased FunctionSpec '
              'must not silently degrade the prop to {description} only',
        );

        final Map<String, Object?> def = aliasedDefFor(emitter, schema);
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

    test(
      'an alias chain several fields deep folds to the same spec',
      () {
        // `spec` -> `baseSpec` -> the direct construction on the base. Pins that
        // alias resolution is not one-level-only: a fix that peels exactly one
        // hop still fails here.
        final SchemaEmitter emitter = SchemaEmitter();
        final Map<String, Object?> schema =
            emitter.emit(
              read(aliasedCallWhitelistLibrary, 'ChainedCommandComponent'),
            );
        final Map<String, Object?> def = aliasedDefFor(emitter, schema);
        expect(
          def['oneOf'],
          equals(<Object?>[
            kExpectedCallShape('greet', kExpectedGreetArgsSchema),
          ]),
          reason: 'the chained alias must reach the same closed call shape',
        );
      },
    );

    test(
      'the aliased def is byte-for-byte the direct-construction def',
      () {
        // The two fixtures differ ONLY in how the spec field is spelled, so every
        // part of the def the direct fixture emits must be identical here. Def
        // NAMES are allowed to differ (not pinned by design); the def BODIES must
        // not.
        final SchemaEmitter aliased = SchemaEmitter();
        final Map<String, Object?> aliasedSchema =
            aliased.emit(read(aliasedCallWhitelistLibrary, 'AliasedCommandComponent'));
        final SchemaEmitter direct = SchemaEmitter();
        final Map<String, Object?> directSchema =
            direct.emit(read(callWhitelistLibrary, 'CommandComponent'));
        expect(
          aliasedDefFor(aliased, aliasedSchema),
          equals(directDefFor(direct, directSchema)),
          reason:
              'an aliased FunctionSpec and a direct construction of the same '
              'spec must emit the same whitelist def body',
        );
      },
    );

    test(
      'the AST-fold route emits the same whitelist def for the aliased spec',
      () async {
        // The second half of the Step 3 regression, on the OTHER reader route.
        // `annotation_reader.dart`'s declaration-AST fallback builds a
        // PropAnnotation that sets neither calls: nor contract:, so a prop whose
        // @A2uiGenProp constant cannot be computed loses the whitelist the same
        // way — and the emitter then has nothing to branch on.
        //
        // The AST route is forced by `kCanonicalAnnotationStandInsUnresolvablePropConst`
        // (see `resolveAstFoldPropsHost`): `A2uiGenProp`'s constructor is non-`const`,
        // so every `@A2uiGenProp(...)` application is an unresolvable constant and the
        // reader must fold its arguments off the declaration AST. The spec the whitelist
        // names is the const ALIAS shape, declared in an imported library.
        final LibraryElement astLibrary = await resolveAstFoldPropsHost(
          _kAstFoldWhitelistSource,
          hostUri: 'package:my_app/lib/ast_fold_command.dart',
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
        final SchemaEmitter emitter = SchemaEmitter();
        final Map<String, Object?> schema = emitter.emit(
          read(astLibrary, 'AstWhitelistComponent'),
        );
        final Map<String, Object?> def = aliasedDefFor(emitter, schema);
        expect(
          def['oneOf'],
          equals(<Object?>[
            kExpectedCallShape('greet', kExpectedAstGreetArgsSchema),
          ]),
          reason:
              'the declaration-AST fallback must thread calls:/contract: so the '
              'whitelist def is emitted there too, not just on the constant route',
        );
      },
    );
  });

  // ===========================================================================
  // The `@call` whitelist prop contract (Step 2).
  //
  // Step 1 proved the machinery with exactly ONE whitelisted call. Step 2 pins
  // the parts that only show up at N > 1, the $defs dedup, and the separate
  // ACTION axis:
  //
  // 1. a prop with `calls: <FunctionSpec>[A.spec, B.spec]` +
  //    `contract: CallContract.callOnly` emits a def whose `oneOf` has exactly
  //    one entry per call, in the calls-list (declaration) order, each
  //    discriminated by its own `@call` const and carrying THAT function's
  //    `argumentSchemaMap`;
  // 2. two props with the same (contract + calls list) share ONE `$defs` entry
  //    under the same def name; a different calls set/contract gets its own;
  // 3. `ActionContract.eventOnly` on `@A2uiGenAction` restricts the Action
  //    schema to the event branch — a separate, orthogonal axis to
  //    `CallContract` and to writable.
  //
  // The def NAMES are deliberately not pinned (same ruling as Step 1): every
  // assertion resolves the marker the emitter actually chose. What IS pinned is
  // that the names two identically-contracted props get are EQUAL — that is
  // what dedup means on the wire.
  //
  // ## The API contract this group assumes
  //
  // * `package:a2uigen_annotation` gains `ActionContract` — the closed const set
  //   `any` / `eventOnly`, each carrying `allowEvent` / `allowFunctionCall` —
  //   and `A2uiGenAction` gains `final ActionContract? contract;` (null = the
  //   published two-branch union). Nothing new lands on `CallContract`.
  // * `PropFieldEntry` gains the action-contract read (surfaced as
  //   `actionContract`; read through a dynamic bridge below so this file keeps
  //   compiling before it lands).
  // * `SchemaEmitter._callDefinition` iterates the whole calls list;
  //   `_callDefName` keys on the full ordered list; `_recordCatalogDef` dedups
  //   identical (contract + calls) entries; the action kind consults the
  //   contract before returning the published union.
  // ===========================================================================

  group('the @call whitelist prop contract: multi-call and dedup', () {
    /// The property named [name] of an emitted [schema].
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

    /// The `#/$defs/<Name>` the property [name] of [schema] references, failing
    /// the test when it carries no `catalogDefRef` marker.
    String defRef(Map<String, Object?> schema, String name) {
      final Map<String, Object?> property = prop(schema, name);
      expect(
        property.containsKey('catalogDefRef'),
        isTrue,
        reason:
            'a calls:+callOnly prop must emit a catalogDefRef marker, got '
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

    /// The catalog definition the property [name] of [schema] references,
    /// resolved through [emitter]'s [SchemaEmitter.lastCatalogDefinitions]
    /// under the key the marker names.
    Map<String, Object?> defOf(
      SchemaEmitter emitter,
      Map<String, Object?> schema,
      String name,
    ) {
      final String ref = defRef(schema, name);
      final Map<String, Object?>? defs = emitter.lastCatalogDefinitions;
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

    /// The `oneOf` member list of the whitelist def the property [name] of
    /// [schema] references, failing the test when the def carries none.
    List<Object?> oneOfOf(
      SchemaEmitter emitter,
      Map<String, Object?> schema,
      String name,
    ) {
      final Map<String, Object?> def = defOf(emitter, schema, name);
      expect(
        def['oneOf'],
        isA<List<Object?>>(),
        reason:
            'the whitelist def body must be a oneOf of the closed call shapes: '
            '${def.keys}',
      );
      return def['oneOf']! as List<Object?>;
    }

    /// The `@call` const a oneOf member [member] discriminates on.
    String? callNameOf(Object? member) {
      if (member is! Map<String, Object?>) return null;
      final Object? props = member['properties'];
      if (props is! Map<String, Object?>) return null;
      final Object? discriminator = props['@call'];
      if (discriminator is! Map<String, Object?>) return null;
      return discriminator['const']! as String;
    }

    /// The `args` schema a oneOf member [member] carries.
    Object? argsOf(Object? member) {
      if (member is! Map<String, Object?>) return null;
      final Object? props = member['properties'];
      if (props is! Map<String, Object?>) return null;
      return props['args'];
    }

    test('the fixture\'s second spec is the emitter\'s own args schema', () {
      // Same discipline as Step 1's pin, for the NEW spec: if the hand-written
      // ShoutFunction.spec drifts from SchemaEmitter.emitArgs, the multi-call
      // args assertion below pins a schema the generator would never produce.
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
      final SchemaEmitter emitter = SchemaEmitter();
      final Map<String, Object?> schema =
          emitter.emit(read(multiCallLibrary, 'MultiCommandComponent'));
      final List<Object?> members = oneOfOf(emitter, schema, 'command');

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
        equals(<Object?>[
          kExpectedGreetArgsSchema,
          kExpectedShoutArgsSchema,
        ]),
        reason:
            'each entry carries THAT function\'s own argumentSchemaMap '
            'verbatim — not one shared args schema, not the union of both',
      );
    });

    test('each multi-call entry is its own closed call shape', () {
      final SchemaEmitter emitter = SchemaEmitter();
      final Map<String, Object?> schema =
          emitter.emit(read(multiCallLibrary, 'MultiCommandComponent'));
      final List<Object?> members = oneOfOf(emitter, schema, 'command');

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
      // Discriminating against an implementation that keys the branches by name
      // (or sorts them): the same two specs, spelled in the opposite order,
      // must yield the opposite branch order.
      final SchemaEmitter emitter = SchemaEmitter();
      final Map<String, Object?> schema =
          emitter.emit(read(multiCallLibrary, 'SwappedCommandComponent'));
      final List<Object?> members = oneOfOf(emitter, schema, 'command');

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
      final SchemaEmitter emitter = SchemaEmitter();
      final Map<String, Object?> schema =
          emitter.emit(read(multiCallLibrary, 'MultiCommandComponent'));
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
      // $defs dedup: the same (contract + calls list) on two props of one model
      // must produce ONE def entry, referenced by the SAME name from both.
      final SchemaEmitter emitter = SchemaEmitter();
      final Map<String, Object?> schema =
          emitter.emit(read(multiCallLibrary, 'PairCommandComponent'));

      final String leftRef = defRef(schema, 'left');
      final String rightRef = defRef(schema, 'right');
      expect(
        leftRef,
        equals(rightRef),
        reason:
            'identical (contract + calls) must resolve to the same def name, '
            'otherwise the catalog carries a duplicate: $leftRef vs $rightRef',
      );

      // The Weight def every component carries, plus exactly ONE whitelist def.
      final Map<String, Object?>? emittedDefs = emitter.lastCatalogDefinitions;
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
      // The dedup key cannot be the contract alone: the same contract with a
      // SUBSET of the calls must not borrow the pair's def.
      final SchemaEmitter pairEmitter = SchemaEmitter();
      final Map<String, Object?> pairSchema =
          pairEmitter.emit(read(multiCallLibrary, 'PairCommandComponent'));
      final SchemaEmitter singleEmitter = SchemaEmitter();
      final Map<String, Object?> singleSchema =
          singleEmitter.emit(read(multiCallLibrary, 'SingleCommandComponent'));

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
      final SchemaEmitter emitter = SchemaEmitter();
      final Map<String, Object?> schema =
          emitter.emit(read(multiCallLibrary, 'FormCommandComponent'));

      final String sendRef = defRef(schema, 'send');
      final String shoutRef = defRef(schema, 'shoutOnly');
      expect(
        sendRef,
        isNot(equals(shoutRef)),
        reason: 'two different whitelists in one model are two defs',
      );

      final Map<String, Object?> defs = emitter.lastCatalogDefinitions!;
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
        oneOfOf(emitter, schema, 'send').map(callNameOf).toList(),
        equals(<Object?>['greet', 'shout']),
        reason: 'the multi-call def keeps both branches',
      );
      expect(
        oneOfOf(emitter, schema, 'shoutOnly').map(callNameOf).toList(),
        equals(<Object?>['shout']),
        reason:
            'the single-call def keeps only its own branch (the defs are '
            'independent, not slices of one accumulated list)',
      );
    });

    test('def naming is deterministic across emitters and re-emits', () {
      // The catalog is a build artifact: the same model must produce the same
      // def name every time, or two builds diff for no reason.
      final PropsModel model = read(multiCallLibrary, 'MultiCommandComponent');
      final String firstName = defRef(SchemaEmitter().emit(model), 'command');
      expect(
        defRef(SchemaEmitter().emit(model), 'command'),
        equals(firstName),
        reason: 'a fresh emitter names the same whitelist the same way',
      );
      final SchemaEmitter reused = SchemaEmitter();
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
      final SchemaEmitter emitter = SchemaEmitter();
      final Map<String, Object?> markerForm = emitter.emit(model);
      final String ref = defRef(markerForm, 'command');

      expectSchema(
        SchemaEmitter().emitWire(model),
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
        _unbundleMarkers(markerForm, emitter.lastCatalogDefinitions!)
            as Map<String, Object?>,
        SchemaEmitter().emitWire(model),
        reason:
            'the marker form round-tripped through the SDK unbundler replica '
            'must agree with emitWire',
      );
    });

    test('the multi-call def carries no per-prop annotation keyword', () {
      // The dedup invariant at N > 1: a shared def must stay prop-independent,
      // or a second prop with the same whitelist but a different description
      // would silently borrow the first one's text.
      final SchemaEmitter emitter = SchemaEmitter();
      final Map<String, Object?> schema =
          emitter.emit(read(multiCallLibrary, 'MultiCommandComponent'));
      final Map<String, Object?> def = defOf(emitter, schema, 'command');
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
    // The action axis is a SEPARATE axis: it restricts which branches the
    // published Action union may carry. It is not folded into CallContract and
    // it is orthogonal to writable.
    //
    // The reader half is read through a dynamic bridge (like Step 1's
    // callsOf/contractOf) so this file keeps compiling until the field lands.

    /// `[entry]`'s action-contract member, failing with [whenMissing] when the
    /// model does not declare it. Dynamic: the field does not exist yet, and a
    /// plain `entry.actionContract` would not compile — this file must keep
    /// compiling so the wire-fidelity goldens stay runnable. The bridge turns
    /// "field missing" into a named failure instead of a raw NoSuchMethodError.
    /// Once the field lands, delete this and use the typed getter.
    Object? actionContractOf(PropFieldEntry entry, String whenMissing) {
      try {
        return (entry as dynamic).actionContract;
      } on NoSuchMethodError {
        fail(whenMissing);
      }
    }

    test('eventOnly emits the Action schema with only the event branch', () {
      final PropsModel model = read(eventActionLibrary, 'EventActionComponent');
      final SchemaEmitter emitter = SchemaEmitter();
      final Map<String, Object?> schema = emitter.emit(model);
      final Map<String, Object?> onPress = property(schema, 'onPress');

      final Map<String, Object?> union = resolveActionUnion(
        onPress,
        emitter.lastCatalogDefinitions,
      );
      expect(
        unionBranches(union),
        equals(<Object?>[eventBranch()]),
        reason:
            'an @A2uiGenAction(contract: ActionContract.eventOnly) prop keeps '
            'the published event member and loses the functionCall member',
      );
      expect(
        onPress['description'],
        equals('Event only'),
        reason: 'the annotation keyword still rides on the property',
      );
    });

    test('eventOnly leaves no functionCall branch anywhere in the shape', () {
      final PropsModel model = read(eventActionLibrary, 'EventActionComponent');
      final SchemaEmitter emitter = SchemaEmitter();
      final Map<String, Object?> schema = emitter.emit(model);
      final Map<String, Object?> onPress = property(schema, 'onPress');

      // The restriction must be visible on the WHOLE emitted property, however
      // the emitter spells it: neither the property nor any def it points at may
      // mention the FunctionCall common type or carry a functionCall key.
      final Map<String, Object?> union = resolveActionUnion(
        onPress,
        emitter.lastCatalogDefinitions,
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
        emitter.lastCatalogDefinitions,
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
      // Control: the UNRESTRICTED action in the same model does carry it, so the
      // sweep above is not vacuously true.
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
      // THE gate for this axis. `a2ui_core`'s unbundler rewrites a node that
      // carries a `commonTypesRef` into a bare `$ref` that keeps ONLY the JSON
      // Schema annotation keywords — so an implementation that narrows the union
      // while leaving the shared `Action` marker beside it emits a wire map with
      // no restriction at all: the published two-branch Action union, i.e.
      // exactly the behaviour eventOnly exists to forbid. The restriction has to
      // live where unbundling cannot delete it: a local `$defs` entry, or the
      // property with no common-type marker. Which of the two, is the emitter's
      // choice — `resolveActionUnion` follows either.
      final PropsModel model = read(eventActionLibrary, 'EventActionComponent');
      final SchemaEmitter wireEmitter = SchemaEmitter();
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
      // The no-regression pin: the bare `@A2uiGenAction()` spelling is exactly
      // what the existing '@A2uiGenAction emits the Action union' test pins.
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
      // `any` is the explicit spelling of the default, so the default behaviour
      // is pinned as a value rather than as an accident of the null branch.
      final Map<String, Object?> schema = emit(
        eventActionLibrary,
        'EventActionComponent',
      );
      expectSchema(
        property(schema, 'onLongPress'),
        <String, Object?>{
          ...action(),
          'description': 'Explicitly both branches',
        },
        reason: 'any is the current behaviour: both branches, unchanged',
      );
    });

    test('the restricted union is the only shape the axis adds', () {
      // The axis must not leak: beyond the shared Weight def, an eventOnly model
      // introduces at most ONE new definition (its restricted union), and it is
      // not a whitelist call union.
      final SchemaEmitter emitter = SchemaEmitter();
      emitter.emit(read(eventActionLibrary, 'EventActionComponent'));
      final Map<String, Object?> defs = emitter.lastCatalogDefinitions!;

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
        model.fields.singleWhere(
          (PropFieldEntry f) => f.name == 'onPress',
        ),
        missing,
      );
      expect(
        onPress,
        isNotNull,
        reason: 'the eventOnly contract must reach the model, not stay on the '
            'annotation',
      );
      final dynamic contract = onPress;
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
        reason: 'a bare @A2uiGenAction() reports no explicit contract',
      );

      final dynamic any = actionContractOf(
        model.fields.singleWhere((PropFieldEntry f) => f.name == 'onLongPress'),
        missing,
      );
      expect(
        <Object?>[any.allowEvent, any.allowFunctionCall],
        equals(<Object?>[true, true]),
        reason:
            'an explicit contract: any reaches the model as a VALUE (both '
            'branches on), not as null — otherwise the emitter cannot tell an '
            'author\'s explicit any from an absent contract',
      );
    });

    test('the action axis is orthogonal to the call whitelist', () {
      // The reverse direction of orthogonality: an eventOnly action in a model
      // that ALSO carries a calls:+callOnly prop must not disturb the whitelist
      // def, and the action prop must not be routed through the whitelist
      // channel.
      final SchemaEmitter emitter = SchemaEmitter();
      final Map<String, Object?> schema =
          emitter.emit(read(mixedAxisLibrary, 'MixedAxisComponent'));

      final Map<String, Object?> command = property(schema, 'command');
      expect(
        command['catalogDefRef'],
        isA<String>(),
        reason:
            'the calls:+callOnly prop still emits its whitelist marker: '
            '${command.keys}',
      );
      final String defName =
          (command['catalogDefRef']! as String).substring(r'#/$defs/'.length);
      final Map<String, Object?> defs = emitter.lastCatalogDefinitions!;
      expect(
        defs.containsKey(defName),
        isTrue,
        reason: 'the whitelist def is recorded beside the action prop: '
            '${defs.keys}',
      );

      final Map<String, Object?> onPress = property(schema, 'onPress');
      // The action axis must not be routed through the WHITELIST channel: the
      // prop's marker must not point at the whitelist's def.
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
      // The restriction itself is pinned on the WIRE form of this same model:
      // an inline narrowing beside the shared `Action` marker is deleted by the
      // unbundler, so the authored form cannot prove anything here.
      final SchemaEmitter wireEmitter = SchemaEmitter();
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
      // And the whitelist def itself is exactly the one-call union, unchanged by
      // the action prop sitting in the same model.
      expect(
        (defs[defName]! as Map<String, Object?>)['oneOf'],
        equals(<Object?>[
          kExpectedCallShape('greet', kExpectedGreetArgsSchema),
        ]),
        reason: 'the whitelist def is exactly the one-call union, unchanged',
      );
    });
  });
}
