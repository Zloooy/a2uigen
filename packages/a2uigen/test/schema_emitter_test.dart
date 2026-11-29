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
Future<LibraryElement> _resolveArgsHost(String hostSource, String hostUri) {
  return resolveHostWithCanonicalAnnotationsWithoutCoreEnumsAndCoreRefsAndObjectCarrier(
    hostSource,
    hostUri: hostUri,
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
abstract class \$NestedComponent extends ComponentImplementation {}
abstract class \$BindableNestedComponent extends ComponentImplementation {}
abstract class \$DefaultsComponent extends ComponentImplementation {}

abstract class \$StructuralFunction extends FunctionImplementation {}
abstract class \$NoRequiredFunction extends FunctionImplementation {}
abstract class \$LengthFunction extends FunctionImplementation {}
abstract class \$PassthroughFunction extends FunctionImplementation {}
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

void main() {
  late final LibraryElement textLibrary;
  late final LibraryElement columnLibrary;
  late final LibraryElement checkBoxLibrary;
  late final LibraryElement fieldKindLibrary;
  late final LibraryElement argsLibrary;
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

    test(
      'a nested props class emits a bindable object union when opted in '
      '(A2UIGEN_ISSUE #2)',
      () {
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
      },
    );

    test(
      'List<NestedProps> emits a bindable array union when opted in '
      '(A2UIGEN_ISSUE #2)',
      () {
        final Map<String, Object?> schema = emit(
          fieldKindLibrary,
          'BindableNestedComponent',
        );
        final Map<String, Object?> tabs = property(schema, 'tabs');
        final List<Object?> members = tabs['oneOf']! as List<Object?>;
        expect(members, hasLength(3));
        final Map<String, Object?> array =
            members[0]! as Map<String, Object?>;
        expect(array['type'], 'array');
        expectSchema(members[1]! as Map<String, Object?>, binding());
        expectSchema(members[2]! as Map<String, Object?>, call());
        final List<Object?> itemMembers =
            (array['items']! as Map<String, Object?>)['oneOf']!
                as List<Object?>;
        expect(itemMembers, hasLength(3));
        expectSchema(
          itemMembers[0]! as Map<String, Object?>,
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
          },
        );
        expectSchema(itemMembers[1]! as Map<String, Object?>, binding());
        expectSchema(itemMembers[2]! as Map<String, Object?>, call());
      },
    );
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
        final String hostName =
            kind == PropFieldKind.nestedProps ? 'chart' : 'charts';
        Map<String, Object?> nestedObject = property(schema, hostName);
        if (kind == PropFieldKind.arrayOfNestedProps) {
          expect(nestedObject['type'], 'array');
          nestedObject = nestedObject['items']! as Map<String, Object?>;
        }
        expectSchema(nestedObject, <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'values': property(topLevel, 'values'),
            'levels': property(topLevel, 'levels'),
          },
          'required': <Object?>['values'],
        }, reason:
            'the nested object carries the nested model\'s fields, with no '
            'component discriminator and no weight');
        final Map<String, Object?> nestedValues =
            property(nestedObject, 'values');
        expectSchema(nestedValues, property(topLevel, 'values'), reason:
            'a numberList nested inside props emits the SAME bindable array '
            'union as the same field at the top level: oneOf of an array of '
            'bare DynamicNumber items, a DataBinding and a FunctionCall');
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
}
