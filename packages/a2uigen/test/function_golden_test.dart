/// Golden gate — all 14 `a2ui_flutter` basic-catalog functions
/// (`@A2uiGenFunction` — generated `FunctionImplementation` bindings).
///
/// The golden cases are the **14 `FunctionApi` signatures of the basic catalog**
/// that `a2ui_flutter` ships — the v1.0 set in
/// `~/.pub-cache/hosted/pub.dev/a2ui_core-0.7.0/lib/src/basic_catalog/v1_0/`
/// `catalog.g.dart` (`basicFunctionSignaturesV1_0`), which `a2ui_flutter`'s
/// `basicCatalog()` registers as its `functions:`. This file follows the golden
/// convention `schema_emitter_test.dart` pins:
///
/// * **Fixtures**: each of the 14 `argumentSchema` maps copied **verbatim** as
///   `const` maps with the file+line citation beside it (no SDK import), together
///   with the published `name`, `description`, `returnType`, and the
///   `requiresUserActivation: true` on `openUrl`.
/// * **Model construction**: for each function, a synthetic library declaring the
///   args class as an `@A2uiGenProps()` class reproducing the published property set,
///   plus the `@A2uiGenFunction`-annotated implementation class; read through
///   `PropsReader.readFunction`.
/// * **Gate 1 — wire form**: `emitArgsWire(model)` deep-equals the published map.
///   A function args schema carries no `weight` property and does carry
///   `unevaluatedProperties: false`, so every published map is compared verbatim.
/// * **Gate 2 — marker round-trip**: `emitArgs(model)` deep-equals the same
///   fixture after [_unbundleMarkers], this file's replica of `a2ui_core`'s
///   `Catalog._unbundleMarkers`.
///
/// ## The carrier rules (already implemented)
///
/// * `DynamicString`/`DynamicNumber`/`DynamicBoolean` → `String?`/`num?`/`bool?`;
/// * `DynamicValue` (`formatDate.value`) → non-nullable `Object`;
/// * bare `{description}` (`required.value`) → nullable `Object?` (the `any`
///   carrier);
/// * `integer`+`minimum` (`length.min/max`) → `int?` with
///   `@A2uiGenProp(minimum: 0, ...)`;
/// * `number` (`numeric.min/max`) → `num?` **with the `format` passthrough** (see
///   FINDING 1);
/// * `array`+`items`(DynamicBoolean)+`minItems:2` (`and`/`or`.values) →
///   `List<bool>` with `@A2uiGenProp(minItems: 2, ...)`;
/// * `oneOf` (`openUrl.url`) → `@A2uiGenProp(oneOf: [...])` on an `Object?` field;
/// * top-level `anyOf` (`length`/`numeric`) → the class-level `@A2uiGenProp(anyOf:)`
///   escape hatch.
///
/// ## FINDINGS (gaps the current emitter cannot reproduce)
///
/// FINDING 1 (`numeric.min`/`max`): the published shape is the bare
/// `{'type': 'number', 'description': ...}`, but `_emitField` renders every
/// `PropFieldKind.number` field as the `DynamicNumber` union. The fixture declares
/// `min`/`max` as `num?` with `@A2uiGenProp(format: 'number')` as a placeholder
/// carrier; the golden asserts the PUBLISHED map and fails until a bare-number
/// carrier is added. See the `numeric` test.
///
/// FINDING 2 (`and`/`or`.values): the published `items` map is the bare
/// `{'$ref': '.../DynamicBoolean'}` with NO union members, but the `booleanList`
/// branch emits the full union. The fixture asserts the PUBLISHED map and fails
/// until a bare marker map is emitted for array items. See the `and`/`or` tests.
///
/// FINDING 3 (`regex.pattern`) — RESOLVED: the plain-scalar shape now fires on an
/// explicit `@A2uiGenProp(type: 'string')` carrier declared on the fixture, which
/// closes the gap. The published map remains the contract the golden deep-equals.
///
/// FINDING 4 (`formatCurrency`/`formatDate` required order): the published
/// `required` lists are NOT in property-declaration order, while `_emitArgs`
/// builds `required` from constructor-parameter declaration order. The models
/// declare the params in the published required ORDER (property deep-equal is
/// key-order-insensitive).
///
/// FINDING 5 (`openUrl.url` key order): the published property map is
/// `{'description': ..., 'oneOf': [...]}` while `_emitField` merges `oneOf` first.
/// Map deep-equality is order-insensitive, so this is NOT a gate failure.
library;

import 'package:a2uigen/src/code_emitter.dart';
import 'package:a2uigen/src/props_model.dart';
import 'package:a2uigen/src/props_reader.dart';
import 'package:a2uigen/src/schema_emitter.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:flutter_test/flutter_test.dart';

import 'synthetic_library.dart';

// -----------------------------------------------------------------------------
// Dollar-sign helpers
// -----------------------------------------------------------------------------

// The published maps key refs with `$ref` and address them with `#/$defs/...`. A
// raw string cannot sit inside a `'''`-interpolated synthetic source without the
// `$` starting an interpolation, so every dollar spelling is built from `r'$'`
// concatenation.

/// `'$ref'` — the JSON-Schema reference key.
const String kRefKey =
    r'$'
    'ref';

/// `'#/$defs/'` — the local-def address prefix.
const String kDefsPrefix =
    r'#/'
    r'$defs/';

/// `'common_types.json#/$defs/'` — the published wire-form address prefix of a
/// common type (what a `commonTypesRef` marker unbundles to).
const String kCommonTypesPrefix =
    'common_types.json#/'
    r'$defs/';

// -----------------------------------------------------------------------------
// Synthetic sources (self-contained: copied from schema_emitter_test.dart's
// _kAnnotations/_kSdkStandIns so this file is standalone)
// -----------------------------------------------------------------------------

/// The untyped `any` / `DynamicValue` carrier the classifier recognizes by
/// *declared name* (nullable → `any`, non-nullable → `dynamicValue`) and whose
/// declaring library must be the trusted `package:a2ui_core` one. Declared under
/// its own alias and spelled in the args classes through a `typedef` in the host,
/// so a library-wide shadow of `Object` does not poison the return-type check.
const String kA2uiCoreObjectCarrierStandIn = '''
/// The `a2ui_core` untyped carrier (the SDK's own `Object` alias, not
/// `dart:core`'s): nullable → the bare `any` shape, non-nullable → the
/// `DynamicValue` union.
class A2uiObject implements Object {
  const A2uiObject();
}
''';

/// The host-side typedef that spells the untyped carrier `Object` (see
/// [kA2uiCoreObjectCarrierStandIn]).
const String kObjectCarrierTypedef = '''
/// The name the args classes spell the untyped carrier with.
typedef Object = A2uiObject;
''';

/// The `a2ui_core` enums the function fixtures spell on the annotation
/// (`returnType:`, `allowedCallers:`). They live in the HOST, not in the
/// canonical annotation file, so these declarations are the only ones in scope.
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

/// The SDK stand-ins the function bodies' signatures mention. The ref shells and
/// the untyped carriers are registered under the `package:a2ui_core` URI the
/// classifier trusts, so host-declared same-named shells do not stop classifying.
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

/// The `a2ui_core` validator result — the reader recognizes it by *declared
/// name*, so a `call` declaring `returnType: A2uiReturnType.validationResult`
/// must return a type named `ValidationResult`. Used by the five validator
/// goldens.
class ValidationResult {
  final bool valid;
  const ValidationResult(this.valid);
}

$a2uiBaseStandIns

abstract class \$RequiredFunction extends FunctionImplementation {}
abstract class \$RegexFunction extends FunctionImplementation {}
abstract class \$LengthFunction extends FunctionImplementation {}
abstract class \$NumericFunction extends FunctionImplementation {}
abstract class \$EmailFunction extends FunctionImplementation {}
abstract class \$FormatStringFunction extends FunctionImplementation {}
abstract class \$FormatNumberFunction extends FunctionImplementation {}
abstract class \$FormatCurrencyFunction extends FunctionImplementation {}
abstract class \$FormatDateFunction extends FunctionImplementation {}
abstract class \$PluralizeFunction extends FunctionImplementation {}
abstract class \$OpenUrlFunction extends FunctionImplementation {}
abstract class \$AndFunction extends FunctionImplementation {}
abstract class \$OrFunction extends FunctionImplementation {}
abstract class \$NotFunction extends FunctionImplementation {}
''';

// -----------------------------------------------------------------------------
// The 14 synthetic models
// -----------------------------------------------------------------------------

/// The `openUrl.url` `oneOf` member list, spelled as a Dart expression embedded
/// in a const-interpolated synthetic source. The `$ref` keys and `#/$defs/...`
/// values are built by `r'$'`-concatenation; the reader's constant folding must
/// yield the plain `{'$ref': ...}` maps the published fixture pins.
const String _kOneOfUrlMembers =
    '[\n'
    "        <String, Object?>{'type': 'string', 'format': 'uri'},\n"
    "        <String, Object?>{r'\$' 'ref': 'common_types.json#/' r'\$' "
    "'defs/' 'DataBinding'},\n"
    "        <String, Object?>{r'\$' 'ref': 'common_types.json#/' r'\$' "
    "'defs/' 'FunctionCall'},\n"
    '      ]';

/// The `length`/`numeric` top-level `anyOf` required-branch escape hatch
/// (declared on the args class itself, per the `FunctionModel.topAnyOf`
/// route). Only literal maps — no `$` keys — so it interpolates cleanly.
const String _kAnyOfMinMaxBranches =
    '<Object?>[\n'
    "    <String, Object?>{'required': <Object?>['min']},\n"
    "    <String, Object?>{'required': <Object?>['max']},\n"
    '  ]';

/// The 14 golden models: one `@A2uiGenProps()` args class + one
/// `@A2uiGenFunction`-annotated implementation class (with its static `call`
/// method) per published function, in published order. Every constructor
/// parameter reproduces the published property set using the carrier rules in the
/// library doc; descriptions are copied **verbatim** from `catalog.g.dart`.
///
/// Two deliberate deviations, both flagged FINDINGs (the published maps stay the
/// contract): `NumericArgs.min`/`max` carry a placeholder `format: 'number'`
/// carrier (FINDING 1), and `AndArgs`/`OrArgs.values` declare the agreed
/// `List<bool>` + `minItems: 2` carrier where the emitter emits the full union
/// (FINDING 2).
const String _kFunctionsSource =
    '''
$_kCoreEnums
$_kSdkStandIns

// The Dart default that lets the non-nullable `Object` DynamicValue carrier
// (formatDate.value) satisfy the reader's non-nullable-optional rule. It is a
// library-level const so the fold yields null rather than an AnnotationArgs
// blob (an inline `const Object()` creation has no computable constant off the
// parsed AST), and a `default:` keyword is never emitted for the
// dynamicValue kind, so the golden stays verbatim.
const Object _kDateValueDefault = Object();

// 1. required (catalog.g.dart lines 963-979).
@A2uiGenProps()
abstract class RequiredArgs({
  @A2uiGenProp(description: 'The value to check.')
  required final Object? value,
});
@A2uiGenFunction('required', returnType: A2uiReturnType.validationResult,
    description: 'Checks that the value is not null, undefined, or empty.')
class RequiredFunction extends \$RequiredFunction {
  const RequiredFunction();

  static ValidationResult call(RequiredArgs args, DataContext context) =>
      throw UnimplementedError();
}

// 2. regex (catalog.g.dart lines 980-1003).
// FINDING 3 (resolved): the published `pattern` arg is the PLAIN
// {'type': 'string', 'description':} shape. Without a carrier every String
// parameter emits the DynamicString union; the plain-scalar shape now fires ONLY
// on the explicit @A2uiGenProp(type: 'string') carrier declared below.
@A2uiGenProps()
abstract class RegexArgs({
  @A2uiGenProp()
  required final String? value,
  @A2uiGenProp(
    type: 'string',
    description:
        "The regular expression to search for in the value. Uses the A2UI regex dialect: a portable subset of ECMAScript pattern syntax in Unicode mode with no flags. Matching is case-sensitive, '.' excludes line terminators, and '^' and '\\\$' match only at the ends of the value. Backreferences, lookbehind, named groups and '\\\\p{...}' are not allowed. Patterns longer than 256 code points or that could backtrack catastrophically are rejected.",
  )
  required final String pattern,
});
@A2uiGenFunction('regex', returnType: A2uiReturnType.validationResult,
    description:
        'Checks that the value matches a regular expression string.')
class RegexFunction extends \$RegexFunction {
  const RegexFunction();

  static ValidationResult call(RegexArgs args, DataContext context) =>
      throw UnimplementedError();
}

// 3. length (catalog.g.dart lines 1004-1042).
@A2uiGenProps()
@A2uiGenProp(anyOf: $_kAnyOfMinMaxBranches)
abstract class LengthArgs({
  @A2uiGenProp()
  required final String? value,
  @A2uiGenProp(description: 'The minimum allowed length.', minimum: 0)
  final int? min,
  @A2uiGenProp(description: 'The maximum allowed length.', minimum: 0)
  final int? max,
});
@A2uiGenFunction('length', returnType: A2uiReturnType.validationResult,
    description: 'Checks string length constraints.')
class LengthFunction extends \$LengthFunction {
  const LengthFunction();

  static ValidationResult call(LengthArgs args, DataContext context) =>
      throw UnimplementedError();
}

// 4. numeric (catalog.g.dart lines 1043-1079).
// FINDING 1: min/max are declared `num?` with the format passthrough as a
// placeholder carrier for the bare {'type': 'number'} shape the current
// emitter cannot produce (a plain num? emits the DynamicNumber union).
@A2uiGenProps()
@A2uiGenProp(anyOf: $_kAnyOfMinMaxBranches)
abstract class NumericArgs({
  @A2uiGenProp()
  required final num? value,
  @A2uiGenProp(
    description: 'The minimum allowed value.',
    format: 'number',
  )
  final num? min,
  @A2uiGenProp(
    description: 'The maximum allowed value.',
    format: 'number',
  )
  final num? max,
});
@A2uiGenFunction('numeric', returnType: A2uiReturnType.validationResult,
    description: 'Checks numeric range constraints.')
class NumericFunction extends \$NumericFunction {
  const NumericFunction();

  static ValidationResult call(NumericArgs args, DataContext context) =>
      throw UnimplementedError();
}

// 5. email (catalog.g.dart lines 1080-1096).
@A2uiGenProps()
abstract class EmailArgs({
  @A2uiGenProp()
  required final String? value,
});
@A2uiGenFunction('email', returnType: A2uiReturnType.validationResult,
    description: 'Checks that the value is a valid email address.')
class EmailFunction extends \$EmailFunction {
  const EmailFunction();

  static ValidationResult call(EmailArgs args, DataContext context) =>
      throw UnimplementedError();
}

// 6. formatString (catalog.g.dart lines 1097-1114). The published `value`
// property carries NO description; the long function description (with
// \${...} escapes) is the annotation's.
@A2uiGenProps()
abstract class FormatStringArgs({
  @A2uiGenProp()
  required final String? value,
});
@A2uiGenFunction('formatString', returnType: A2uiReturnType.string,
    description:
        "Performs string interpolation of data model values and other functions in the catalog functions list and returns the resulting string. The value string can contain interpolated expressions in the `\\\${expression}` format. Supported expression types include: JSON Pointer paths to the data model (e.g., `\\\${/absolute/path}` or `\\\${relative/path}`), and renderer-side function calls (e.g., `\\\${now()}`). Function arguments must be named (e.g., `\\\${formatDate(value:\\\${/currentDate}, format:'MM-dd')}`). To include a literal `\\\${` sequence, escape it as `\\\\\\\${`.")
class FormatStringFunction extends \$FormatStringFunction {
  const FormatStringFunction();

  static String call(FormatStringArgs args, DataContext context) =>
      throw UnimplementedError();
}

// 7. formatNumber (catalog.g.dart lines 1115-1143).
@A2uiGenProps()
abstract class FormatNumberArgs({
  @A2uiGenProp(description: 'The number to format.')
  required final num? value,
  @A2uiGenProp(
    description:
        'Optional. The number of decimal places to show. Defaults to 0 or 2 depending on locale.',
  )
  final num? decimals,
  @A2uiGenProp(
    description:
        "Optional. If true, uses locale-specific grouping separators (e.g. '1,000'). If false, returns raw digits (e.g. '1000'). Defaults to true.",
  )
  final bool? grouping,
});
@A2uiGenFunction('formatNumber', returnType: A2uiReturnType.string,
    description:
        'Formats a number with the specified grouping and decimal precision.')
class FormatNumberFunction extends \$FormatNumberFunction {
  const FormatNumberFunction();

  static String call(FormatNumberArgs args, DataContext context) =>
      throw UnimplementedError();
}

// 8. formatCurrency (catalog.g.dart lines 1144-1176). The published required
// list is ['currency', 'value'] — NOT declaration order. The args class declares
// the params in the PUBLISHED required order and pins requiredness with
// @A2uiGenProp(required:). FINDING 4: the emitter's required list follows
// constructor-parameter declaration order, so the published ORDER is only
// reproducible by declaring the params in that order.
@A2uiGenProps()
abstract class FormatCurrencyArgs({
  @A2uiGenProp(
    description: "The ISO 4217 currency code (e.g., 'USD', 'EUR').",
    required: true,
  )
  final String? currency,
  @A2uiGenProp(
    description: 'The monetary amount.',
    required: true,
  )
  final num? value,
  @A2uiGenProp(
    description:
        'Optional. The number of decimal places to show. Defaults to 0 or 2 depending on locale.',
  )
  final num? decimals,
  @A2uiGenProp(
    description:
        "Optional. If true, uses locale-specific grouping separators (e.g. '1,000'). If false, returns raw digits (e.g. '1000'). Defaults to true.",
  )
  final bool? grouping,
});
@A2uiGenFunction('formatCurrency', returnType: A2uiReturnType.string,
    description: 'Formats a number as a currency string.')
class FormatCurrencyFunction extends \$FormatCurrencyFunction {
  const FormatCurrencyFunction();

  static String call(FormatCurrencyArgs args, DataContext context) =>
      throw UnimplementedError();
}

// 9. formatDate (catalog.g.dart lines 1177-1200). `value` is the
// DynamicValue carrier (non-nullable Object); `format` is the long TR35
// description with \n escapes. The published required list is
// ['format', 'value'] — NOT declaration order (FINDING 4, see
// FormatCurrencyArgs).
@A2uiGenProps()
abstract class FormatDateArgs({
  @A2uiGenProp(
    description:
        "A Unicode TR35 date pattern string.\\n\\nToken Reference:\\n- Year: 'yy' (26), 'yyyy' (2026)\\n- Month: 'M' (1), 'MM' (01), 'MMM' (Jan), 'MMMM' (January)\\n- Day: 'd' (1), 'dd' (01), 'E' (Tue), 'EEEE' (Tuesday)\\n- Hour (12h): 'h' (1-12), 'hh' (01-12) - requires 'a' for AM/PM\\n- Hour (24h): 'H' (0-23), 'HH' (00-23) - Military Time\\n- Minute: 'mm' (00-59)\\n- Second: 'ss' (00-59)\\n- Period: 'a' (AM/PM)\\n\\nExamples:\\n- 'MMM dd, yyyy' -> 'Jan 16, 2026'\\n- 'HH:mm' -> '14:30' (Military)\\n- 'h:mm a' -> '2:30 PM'\\n- 'EEEE, d MMMM' -> 'Friday, 16 January'",
    required: true,
  )
  final String? format,
  @A2uiGenProp(description: 'The date to format.', required: true)
  final Object value = _kDateValueDefault,
  // The DynamicValue union emits no `default` keyword, so the Dart default
  // that satisfies the non-nullable-optional rule above is invisible to the
  // golden; a @A2uiGenProp(defaultValue:) would merge one in and break it.
});
@A2uiGenFunction('formatDate', returnType: A2uiReturnType.string,
    description: 'Formats a timestamp into a string using a pattern.')
class FormatDateFunction extends \$FormatDateFunction {
  const FormatDateFunction();

  static String call(FormatDateArgs args, DataContext context) =>
      throw UnimplementedError();
}

// 10. pluralize (catalog.g.dart lines 1201-1249). Seven properties; the
// published required list is ['value', 'other'] — declaration order for the
// required subset.
@A2uiGenProps()
abstract class PluralizeArgs({
  @A2uiGenProp(
    description:
        'The numeric value used to determine the plural category.',
  )
  required final num? value,
  @A2uiGenProp(description: "String for the 'zero' category (e.g., 0 items).")
  final String? zero,
  @A2uiGenProp(description: "String for the 'one' category (e.g., 1 item).")
  final String? one,
  @A2uiGenProp(
    description:
        "String for the 'two' category (used in Arabic, Welsh, etc.).",
  )
  final String? two,
  @A2uiGenProp(
    description:
        "String for the 'few' category (e.g., small groups in Slavic languages).",
  )
  final String? few,
  @A2uiGenProp(
    description:
        "String for the 'many' category (e.g., large groups in various languages).",
  )
  final String? many,
  @A2uiGenProp(
    description:
        'The default/fallback string (used for general plural cases).',
  )
  required final String? other,
});
@A2uiGenFunction('pluralize', returnType: A2uiReturnType.string,
    description:
        "Returns a localized string based on the Common Locale Data Repository (CLDR) plural category of the count (zero, one, two, few, many, other). Requires an 'other' fallback. For English, just use 'one' and 'other'.")
class PluralizeFunction extends \$PluralizeFunction {
  const PluralizeFunction();

  static String call(PluralizeArgs args, DataContext context) =>
      throw UnimplementedError();
}

// 11. openUrl (catalog.g.dart lines 1250-1280). returnType void_,
// requiresUserActivation: true, url via the oneOf passthrough.
@A2uiGenProps()
abstract class OpenUrlArgs({
  @A2uiGenProp(
    description: 'The URL to open.',
    oneOf: <Object?>$_kOneOfUrlMembers,
  )
  required final Object? url,
});
@A2uiGenFunction('openUrl', returnType: A2uiReturnType.void_,
    description:
        'Opens the specified URL in a browser or handler (requires user activation). This function has no return value.',
    requiresUserActivation: true)
class OpenUrlFunction extends \$OpenUrlFunction {
  const OpenUrlFunction();

  static void call(OpenUrlArgs args, DataContext context) {}
}

// 12. and (catalog.g.dart lines 1281-1303).
@A2uiGenProps()
abstract class AndArgs({
  @A2uiGenProp(
    description: 'The list of boolean values to evaluate.',
    minItems: 2,
  )
  required final List<bool> values,
});
@A2uiGenFunction('and', returnType: A2uiReturnType.boolean,
    description:
        'Performs a logical AND operation on a list of boolean values.')
class AndFunction extends \$AndFunction {
  const AndFunction();

  static bool call(AndArgs args, DataContext context) =>
      throw UnimplementedError();
}

// 13. or (catalog.g.dart lines 1304-1326).
@A2uiGenProps()
abstract class OrArgs({
  @A2uiGenProp(
    description: 'The list of boolean values to evaluate.',
    minItems: 2,
  )
  required final List<bool> values,
});
@A2uiGenFunction('or', returnType: A2uiReturnType.boolean,
    description:
        'Performs a logical OR operation on a list of boolean values.')
class OrFunction extends \$OrFunction {
  const OrFunction();

  static bool call(OrArgs args, DataContext context) =>
      throw UnimplementedError();
}

// 14. not (catalog.g.dart lines 1327-1344).
@A2uiGenProps()
abstract class NotArgs({
  @A2uiGenProp(description: 'The boolean value to negate.')
  required final bool? value,
});
@A2uiGenFunction('not', returnType: A2uiReturnType.boolean,
    description: 'Performs a logical NOT operation on a boolean value.')
class NotFunction extends \$NotFunction {
  const NotFunction();

  static bool call(NotArgs args, DataContext context) =>
      throw UnimplementedError();
}
''';

// -----------------------------------------------------------------------------
// The 14 published fixtures — argumentSchema maps copied verbatim from
// ~/.pub-cache/hosted/pub.dev/a2ui_core-0.7.0/lib/src/basic_catalog/v1_0/
// catalog.g.dart (basicFunctionSignaturesV1_0, lines 962–1345). No SDK import:
// these const maps ARE the contract.
// -----------------------------------------------------------------------------

/// 1. `required` — catalog.g.dart lines 967–978 (the `Schema.fromMap` map of
/// `FunctionApi(name: 'required', ...)`, whose declaration begins at line 963).
const Map<String, Object?> kExpectedRequiredSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'value': <String, Object?>{'description': 'The value to check.'},
  },
  'required': <Object?>['value'],
  'unevaluatedProperties': false,
};

/// 2. `regex` — catalog.g.dart lines 985–1002 (declaration begins at line 980).
const Map<String, Object?> kExpectedRegexSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'value': <String, Object?>{kRefKey: '${kCommonTypesPrefix}DynamicString'},
    'pattern': <String, Object?>{
      'type': 'string',
      'description': "The regular expression to search for in the value. Uses the A2UI regex dialect: a portable subset of ECMAScript pattern syntax in Unicode mode with no flags. Matching is case-sensitive, '.' excludes line terminators, and '^' and '\$' match only at the ends of the value. Backreferences, lookbehind, named groups and '\\p{...}' are not allowed. Patterns longer than 256 code points or that could backtrack catastrophically are rejected.",
    },
  },
  'required': <Object?>['value', 'pattern'],
  'unevaluatedProperties': false,
};

/// 3. `length` — catalog.g.dart lines 1008–1041 (declaration begins at
/// line 1004).
const Map<String, Object?> kExpectedLengthSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'value': <String, Object?>{kRefKey: '${kCommonTypesPrefix}DynamicString'},
    'min': <String, Object?>{
      'type': 'integer',
      'minimum': 0,
      'description': 'The minimum allowed length.',
    },
    'max': <String, Object?>{
      'type': 'integer',
      'minimum': 0,
      'description': 'The maximum allowed length.',
    },
  },
  'required': <Object?>['value'],
  'anyOf': <Object?>[
    <String, Object?>{
      'required': <Object?>['min'],
    },
    <String, Object?>{
      'required': <Object?>['max'],
    },
  ],
  'unevaluatedProperties': false,
};

/// 4. `numeric` — catalog.g.dart lines 1047–1078 (declaration begins at
/// line 1043).
///
/// FINDING 1: `min`/`max` are the bare `{'type': 'number', 'description':}`
/// shape — NOT the DynamicNumber union. The current emitter cannot produce
/// this (see the library doc); this golden is expected to FAIL until the code
/// writer adds a bare-number carrier.
const Map<String, Object?> kExpectedNumericSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'value': <String, Object?>{kRefKey: '${kCommonTypesPrefix}DynamicNumber'},
    'min': <String, Object?>{
      'type': 'number',
      'description': 'The minimum allowed value.',
    },
    'max': <String, Object?>{
      'type': 'number',
      'description': 'The maximum allowed value.',
    },
  },
  'required': <Object?>['value'],
  'anyOf': <Object?>[
    <String, Object?>{
      'required': <Object?>['min'],
    },
    <String, Object?>{
      'required': <Object?>['max'],
    },
  ],
  'unevaluatedProperties': false,
};

/// 5. `email` — catalog.g.dart lines 1084–1095 (declaration begins at
/// line 1080).
const Map<String, Object?> kExpectedEmailSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'value': <String, Object?>{kRefKey: '${kCommonTypesPrefix}DynamicString'},
  },
  'required': <Object?>['value'],
  'unevaluatedProperties': false,
};

/// 6. `formatString` — catalog.g.dart lines 1102–1113 (declaration begins at
/// line 1097). The published `value` property carries NO description.
const Map<String, Object?> kExpectedFormatStringSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'value': <String, Object?>{kRefKey: '${kCommonTypesPrefix}DynamicString'},
  },
  'required': <Object?>['value'],
  'unevaluatedProperties': false,
};

/// 7. `formatNumber` — catalog.g.dart lines 1120–1142 (declaration begins at
/// line 1115).
const Map<String, Object?> kExpectedFormatNumberSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'value': <String, Object?>{
      kRefKey: '${kCommonTypesPrefix}DynamicNumber',
      'description': 'The number to format.',
    },
    'decimals': <String, Object?>{
      kRefKey: '${kCommonTypesPrefix}DynamicNumber',
      'description': 'Optional. The number of decimal places to show. Defaults to 0 or 2 depending on locale.',
    },
    'grouping': <String, Object?>{
      kRefKey: '${kCommonTypesPrefix}DynamicBoolean',
      'description': "Optional. If true, uses locale-specific grouping separators (e.g. '1,000'). If false, returns raw digits (e.g. '1000'). Defaults to true.",
    },
  },
  'required': <Object?>['value'],
  'unevaluatedProperties': false,
};

/// 8. `formatCurrency` — catalog.g.dart lines 1148–1175 (declaration begins at
/// line 1144). The published required list is `['currency', 'value']` — NOT
/// declaration order (the properties declare `value` first); this pins the
/// required-list logic.
const Map<String, Object?> kExpectedFormatCurrencySchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'value': <String, Object?>{
      kRefKey: '${kCommonTypesPrefix}DynamicNumber',
      'description': 'The monetary amount.',
    },
    'currency': <String, Object?>{
      kRefKey: '${kCommonTypesPrefix}DynamicString',
      'description': "The ISO 4217 currency code (e.g., 'USD', 'EUR').",
    },
    'decimals': <String, Object?>{
      kRefKey: '${kCommonTypesPrefix}DynamicNumber',
      'description': 'Optional. The number of decimal places to show. Defaults to 0 or 2 depending on locale.',
    },
    'grouping': <String, Object?>{
      kRefKey: '${kCommonTypesPrefix}DynamicBoolean',
      'description': "Optional. If true, uses locale-specific grouping separators (e.g. '1,000'). If false, returns raw digits (e.g. '1000'). Defaults to true.",
    },
  },
  'required': <Object?>['currency', 'value'],
  'unevaluatedProperties': false,
};

/// 9. `formatDate` — catalog.g.dart lines 1181–1199 (declaration begins at
/// line 1177). `value` is the `DynamicValue` `$ref` (the
/// `commonSchemaFallback` table entry must match the published
/// `common_types.json` shape — Gate 2 proves the marker spelling).
const Map<String, Object?> kExpectedFormatDateSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'value': <String, Object?>{
      kRefKey: '${kCommonTypesPrefix}DynamicValue',
      'description': 'The date to format.',
    },
    'format': <String, Object?>{
      kRefKey: '${kCommonTypesPrefix}DynamicString',
      'description': "A Unicode TR35 date pattern string.\n\nToken Reference:\n- Year: 'yy' (26), 'yyyy' (2026)\n- Month: 'M' (1), 'MM' (01), 'MMM' (Jan), 'MMMM' (January)\n- Day: 'd' (1), 'dd' (01), 'E' (Tue), 'EEEE' (Tuesday)\n- Hour (12h): 'h' (1-12), 'hh' (01-12) - requires 'a' for AM/PM\n- Hour (24h): 'H' (0-23), 'HH' (00-23) - Military Time\n- Minute: 'mm' (00-59)\n- Second: 'ss' (00-59)\n- Period: 'a' (AM/PM)\n\nExamples:\n- 'MMM dd, yyyy' -> 'Jan 16, 2026'\n- 'HH:mm' -> '14:30' (Military)\n- 'h:mm a' -> '2:30 PM'\n- 'EEEE, d MMMM' -> 'Friday, 16 January'",
    },
  },
  'required': <Object?>['format', 'value'],
  'unevaluatedProperties': false,
};

/// 10. `pluralize` — catalog.g.dart lines 1206–1248 (declaration begins at
/// line 1201). Seven `DynamicString`/`DynamicNumber` properties; partial
/// required `['value', 'other']`.
const Map<String, Object?> kExpectedPluralizeSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'value': <String, Object?>{
      kRefKey: '${kCommonTypesPrefix}DynamicNumber',
      'description': 'The numeric value used to determine the plural category.',
    },
    'zero': <String, Object?>{
      kRefKey: '${kCommonTypesPrefix}DynamicString',
      'description': "String for the 'zero' category (e.g., 0 items).",
    },
    'one': <String, Object?>{
      kRefKey: '${kCommonTypesPrefix}DynamicString',
      'description': "String for the 'one' category (e.g., 1 item).",
    },
    'two': <String, Object?>{
      kRefKey: '${kCommonTypesPrefix}DynamicString',
      'description':
          "String for the 'two' category (used in Arabic, Welsh, etc.).",
    },
    'few': <String, Object?>{
      kRefKey: '${kCommonTypesPrefix}DynamicString',
      'description': "String for the 'few' category (e.g., small groups in Slavic languages).",
    },
    'many': <String, Object?>{
      kRefKey: '${kCommonTypesPrefix}DynamicString',
      'description': "String for the 'many' category (e.g., large groups in various languages).",
    },
    'other': <String, Object?>{
      kRefKey: '${kCommonTypesPrefix}DynamicString',
      'description':
          'The default/fallback string (used for general plural cases).',
    },
  },
  'required': <Object?>['value', 'other'],
  'unevaluatedProperties': false,
};

/// 11. `openUrl` — catalog.g.dart lines 1255–1278 (declaration begins at
/// line 1250). `oneOf` of a `format: uri` string and the DataBinding /
/// FunctionCall refs; `returnType: void_`; `requiresUserActivation: true`.
const Map<String, Object?> kExpectedOpenUrlSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'url': <String, Object?>{
      'description': 'The URL to open.',
      'oneOf': <Object?>[
        <String, Object?>{'type': 'string', 'format': 'uri'},
        <String, Object?>{kRefKey: '${kCommonTypesPrefix}DataBinding'},
        <String, Object?>{kRefKey: '${kCommonTypesPrefix}FunctionCall'},
      ],
    },
  },
  'required': <Object?>['url'],
  'unevaluatedProperties': false,
};

/// 12. `and` — catalog.g.dart lines 1286–1302 (declaration begins at
/// line 1281).
///
/// FINDING 2: the published `items` is the BARE `{'$ref':
/// 'common_types.json#/$defs/DynamicBoolean'}` with no union members; the
/// current emitter's `booleanList` branch emits the full union. This golden is
/// expected to FAIL until the code writer emits a bare marker for array items.
const Map<String, Object?> kExpectedAndSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'values': <String, Object?>{
      'type': 'array',
      'description': 'The list of boolean values to evaluate.',
      'items': <String, Object?>{
        kRefKey: '${kCommonTypesPrefix}DynamicBoolean',
      },
      'minItems': 2,
    },
  },
  'required': <Object?>['values'],
  'unevaluatedProperties': false,
};

/// 13. `or` — catalog.g.dart lines 1309–1325 (declaration begins at
/// line 1304). Same shape as `and` (FINDING 2 applies).
const Map<String, Object?> kExpectedOrSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'values': <String, Object?>{
      'type': 'array',
      'description': 'The list of boolean values to evaluate.',
      'items': <String, Object?>{
        kRefKey: '${kCommonTypesPrefix}DynamicBoolean',
      },
      'minItems': 2,
    },
  },
  'required': <Object?>['values'],
  'unevaluatedProperties': false,
};

/// 14. `not` — catalog.g.dart lines 1331–1343 (declaration begins at
/// line 1327).
const Map<String, Object?> kExpectedNotSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'value': <String, Object?>{
      kRefKey: '${kCommonTypesPrefix}DynamicBoolean',
      'description': 'The boolean value to negate.',
    },
  },
  'required': <Object?>['value'],
  'unevaluatedProperties': false,
};

// -----------------------------------------------------------------------------
// _unbundleMarkers: replica of a2ui_core's Catalog._unbundleMarkers
// (copied from schema_emitter_test.dart — this file needs its own copy)
// -----------------------------------------------------------------------------

/// The annotation keywords `a2ui_core`'s `Catalog._unbundleMarkers` keeps beside
/// an unwrapped marker (`catalog.dart` 2680–2688).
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
/// `commonTypesRef` becomes a `common_types.json` `$ref` keeping only its
/// annotations, each `catalogDefRef`-marked schema becomes a local `#/$defs/...`
/// `$ref` keeping only the annotations that differ from the target, and everything
/// else is copied as is.
///
/// Pure-Dart replica of `a2ui_core-0.7.0` `Catalog._unbundleMarkers`
/// (`lib/src/core/catalog.dart`) plus its helpers. Used by the golden round-trip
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
        kRefKey: _externalRef(marker),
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
        kRefKey: catalogDefMarker,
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

/// [ref], a reference into some spelling of `common_types.json`, as the relative
/// `common_types.json#...` a catalog document uses.
String _externalRef(String ref) {
  final int hash = ref.indexOf('#');
  return hash == -1 ? ref : 'common_types.json${ref.substring(hash)}';
}

/// The definition [ref] (`#/$defs/<Name>`) names in [defs], or null.
Map<String, Object?>? _lookupDef(String ref, Map<String, Object?> defs) {
  if (!ref.startsWith(kDefsPrefix)) return null;
  final String tail = ref.substring(8);
  if (tail.contains('/')) return null;
  final String defName = tail.replaceAll('~1', '/').replaceAll('~0', '~');
  final Object? target = defs[defName];
  if (target is! Map) return null;
  return target.cast<String, Object?>();
}

/// A deep copy of the JSON value [value].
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

/// Whether the JSON values [a] and [b] are equal.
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
// CommonSchemasV1 building blocks (for the FINDING diagnostics — the shapes
// the CURRENT emitter produces where it cannot reproduce the published map)
// -----------------------------------------------------------------------------

/// The `commonTypesRef` marker as `a2ui_core`'s `_withRef` writes it — the
/// spelling `schema_eval.dart`'s `commonTypesRef()` helper produces.
Map<String, Object?> ref(String name) => <String, Object?>{
  'commonTypesRef': 'common_types.json#/\$defs/$name',
};

/// The `DataBinding` member of a `CommonSchemasV1` union.
Map<String, Object?> binding() => <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    '@path': <String, Object?>{'type': 'string'},
  },
  'required': <Object?>['@path'],
  ...ref('DataBinding'),
};

/// The `FunctionCall` member of a `CommonSchemasV1` union.
Map<String, Object?> call() => <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    '@call': <String, Object?>{'type': 'string'},
  },
  'required': <Object?>['@call'],
  ...ref('FunctionCall'),
};

/// The `CommonSchemasV1.dynamicString` shape.
Map<String, Object?> dynamicString() => <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{'type': 'string'},
    binding(),
    call(),
  ],
  ...ref('DynamicString'),
};

/// The `CommonSchemasV1.dynamicNumber` shape.
Map<String, Object?> dynamicNumber() => <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{'type': 'number'},
    binding(),
    call(),
  ],
  ...ref('DynamicNumber'),
};

/// The `CommonSchemasV1.dynamicBoolean` shape.
Map<String, Object?> dynamicBoolean() => <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{'type': 'boolean'},
    binding(),
    call(),
  ],
  ...ref('DynamicBoolean'),
};

// -----------------------------------------------------------------------------
// The golden cases
// -----------------------------------------------------------------------------

/// One golden: the published `FunctionApi`'s identity (name/description/
/// return type/user activation), its verbatim `argumentSchema` fixture, and
/// the synthetic args class + annotated implementation class (with its static
/// `call` method) that must reproduce it.
class GoldenCase {
  const GoldenCase({
    required this.functionName,
    required this.argsClass,
    required this.functionClass,
    required this.returnType,
    required this.description,
    required this.expected,
    this.requiresUserActivation,
  });

  /// The published `FunctionApi.name` (also the annotated class's contract name).
  final String functionName;

  /// The synthetic args class's name in [_kFunctionsSource].
  final String argsClass;

  /// The synthetic `@A2uiGenFunction`-annotated implementation class's name in
  /// [_kFunctionsSource] (the annotated class carries the static `call` method).
  final String functionClass;

  /// The published `FunctionApi.returnType`.
  final A2uiReturnType returnType;

  /// The published `FunctionApi.description`.
  final String description;

  /// The published `argumentSchema` map, copied verbatim from catalog.g.dart.
  final Map<String, Object?> expected;

  /// The published `FunctionApi.requiresUserActivation` — only `openUrl` has it.
  final bool? requiresUserActivation;
}

/// The 14 cases in published order (catalog.g.dart lines 962–1345).
const List<GoldenCase> kGoldenCases = <GoldenCase>[
  GoldenCase(
    functionName: 'required',
    argsClass: 'RequiredArgs',
    functionClass: 'RequiredFunction',
    returnType: A2uiReturnType.validationResult,
    description: 'Checks that the value is not null, undefined, or empty.',
    expected: kExpectedRequiredSchema,
  ),
  GoldenCase(
    functionName: 'regex',
    argsClass: 'RegexArgs',
    functionClass: 'RegexFunction',
    returnType: A2uiReturnType.validationResult,
    description: 'Checks that the value matches a regular expression string.',
    expected: kExpectedRegexSchema,
  ),
  GoldenCase(
    functionName: 'length',
    argsClass: 'LengthArgs',
    functionClass: 'LengthFunction',
    returnType: A2uiReturnType.validationResult,
    description: 'Checks string length constraints.',
    expected: kExpectedLengthSchema,
  ),
  GoldenCase(
    functionName: 'numeric',
    argsClass: 'NumericArgs',
    functionClass: 'NumericFunction',
    returnType: A2uiReturnType.validationResult,
    description: 'Checks numeric range constraints.',
    expected: kExpectedNumericSchema,
  ),
  GoldenCase(
    functionName: 'email',
    argsClass: 'EmailArgs',
    functionClass: 'EmailFunction',
    returnType: A2uiReturnType.validationResult,
    description: 'Checks that the value is a valid email address.',
    expected: kExpectedEmailSchema,
  ),
  GoldenCase(
    functionName: 'formatString',
    argsClass: 'FormatStringArgs',
    functionClass: 'FormatStringFunction',
    returnType: A2uiReturnType.string,
    description: "Performs string interpolation of data model values and other functions in the catalog functions list and returns the resulting string. The value string can contain interpolated expressions in the `\${expression}` format. Supported expression types include: JSON Pointer paths to the data model (e.g., `\${/absolute/path}` or `\${relative/path}`), and renderer-side function calls (e.g., `\${now()}`). Function arguments must be named (e.g., `\${formatDate(value:\${/currentDate}, format:'MM-dd')}`). To include a literal `\${` sequence, escape it as `\\\${`.",
    expected: kExpectedFormatStringSchema,
  ),
  GoldenCase(
    functionName: 'formatNumber',
    argsClass: 'FormatNumberArgs',
    functionClass: 'FormatNumberFunction',
    returnType: A2uiReturnType.string,
    description:
        'Formats a number with the specified grouping and decimal precision.',
    expected: kExpectedFormatNumberSchema,
  ),
  GoldenCase(
    functionName: 'formatCurrency',
    argsClass: 'FormatCurrencyArgs',
    functionClass: 'FormatCurrencyFunction',
    returnType: A2uiReturnType.string,
    description: 'Formats a number as a currency string.',
    expected: kExpectedFormatCurrencySchema,
  ),
  GoldenCase(
    functionName: 'formatDate',
    argsClass: 'FormatDateArgs',
    functionClass: 'FormatDateFunction',
    returnType: A2uiReturnType.string,
    description: 'Formats a timestamp into a string using a pattern.',
    expected: kExpectedFormatDateSchema,
  ),
  GoldenCase(
    functionName: 'pluralize',
    argsClass: 'PluralizeArgs',
    functionClass: 'PluralizeFunction',
    returnType: A2uiReturnType.string,
    description: "Returns a localized string based on the Common Locale Data Repository (CLDR) plural category of the count (zero, one, two, few, many, other). Requires an 'other' fallback. For English, just use 'one' and 'other'.",
    expected: kExpectedPluralizeSchema,
  ),
  GoldenCase(
    functionName: 'openUrl',
    argsClass: 'OpenUrlArgs',
    functionClass: 'OpenUrlFunction',
    returnType: A2uiReturnType.void_,
    description: 'Opens the specified URL in a browser or handler (requires user activation). This function has no return value.',
    expected: kExpectedOpenUrlSchema,
    requiresUserActivation: true,
  ),
  GoldenCase(
    functionName: 'and',
    argsClass: 'AndArgs',
    functionClass: 'AndFunction',
    returnType: A2uiReturnType.boolean,
    description:
        'Performs a logical AND operation on a list of boolean values.',
    expected: kExpectedAndSchema,
  ),
  GoldenCase(
    functionName: 'or',
    argsClass: 'OrArgs',
    functionClass: 'OrFunction',
    returnType: A2uiReturnType.boolean,
    description: 'Performs a logical OR operation on a list of boolean values.',
    expected: kExpectedOrSchema,
  ),
  GoldenCase(
    functionName: 'not',
    argsClass: 'NotArgs',
    functionClass: 'NotFunction',
    returnType: A2uiReturnType.boolean,
    description: 'Performs a logical NOT operation on a boolean value.',
    expected: kExpectedNotSchema,
  ),
];

void main() {
  late final LibraryElement functionsLibrary;
  late final PropsReader reader;

  setUpAll(() async {
    functionsLibrary =
        await resolveHostWithCanonicalAnnotationsWithoutCoreEnumsAndCoreRefsAndObjectCarrier(
          _kFunctionsSource,
          hostUri: 'package:my_app/lib/functions.dart',
        );
    reader = PropsReader();
  });

  /// Reads the [FunctionModel] of the golden's annotated implementation class via
  /// `PropsReader.readFunction` — the reader's entry point (it locates the static
  /// `call` method and reads the args class off its parameter type).
  FunctionModel readFn(GoldenCase golden) =>
      reader.readFunction(classNamed(functionsLibrary, golden.functionClass));

  /// The `properties` map of an emitted [schema].
  Map<String, Object?> properties(Map<String, Object?> schema) {
    expect(
      schema['properties'],
      isA<Map<String, Object?>>(),
      reason: 'emitted schema has no "properties" map: $schema',
    );
    return schema['properties']! as Map<String, Object?>;
  }

  /// Asserts [actual] deep-equals [expected].
  void expectSchema(
    Map<String, Object?> actual,
    Map<String, Object?> expected, {
    String? reason,
  }) {
    expect(
      actual,
      equals(expected),
      reason: reason ?? 'emitted schema differs from the published map',
    );
  }

  group('golden wire tests', () {
    for (final GoldenCase golden in kGoldenCases) {
      // FINDING 1/2: numeric (bare {'type': 'number'}) and and/or (bare
      // items $ref) cannot be reproduced by the current emitter. The
      // assertions are NOT weakened — these two cases fail until the code
      // writer closes the gap.
      test(
        '${golden.functionName}: wire form deep-equals the published map',
        () {
          final FunctionModel model = readFn(golden);
          expectSchema(
            SchemaEmitter().emitArgsWire(model),
            golden.expected,
            reason:
                'the wire form must deep-equal the published '
                'argumentSchema verbatim (no weight, unevaluatedProperties: '
                'false — the weight-exemption the component goldens use is '
                'N/A for functions)',
          );
        },
      );

      test(
        '${golden.functionName}: marker form round-trips to the published map',
        () {
          final FunctionModel model = readFn(golden);
          expectSchema(
            _unbundleMarkers(
              SchemaEmitter().emitArgs(model),
              const <String, Object?>{},
            ) as Map<String, Object?>,
            golden.expected,
            reason:
                'the marker form run through the _unbundleMarkers replica '
                'must deep-equal the published argumentSchema — a mis-spelled '
                'commonTypesRef marker fails here',
          );
        },
      );
    }
  });

  group('return-type coverage', () {
    // validationResult × 5 validators, string × 5 formatters + formatString,
    // boolean × 3 logic, void_ × openUrl — asserted on the model the generated
    // FunctionApi literal is built from.
    test('the 14 return types cover every published family', () {
      final Map<A2uiReturnType, List<String>> byFamily =
          <A2uiReturnType, List<String>>{};
      for (final GoldenCase golden in kGoldenCases) {
        final FunctionModel model = readFn(golden);
        expect(
          model.returnType,
          golden.returnType,
          reason:
              '${golden.functionName}: the model must carry the '
              'published returnType',
        );
        byFamily
            .putIfAbsent(golden.returnType, () => <String>[])
            .add(golden.functionName);
      }
      expect(byFamily[A2uiReturnType.validationResult], <String>[
        'required',
        'regex',
        'length',
        'numeric',
        'email',
      ], reason: 'five validators return ValidationResult');
      expect(byFamily[A2uiReturnType.string], <String>[
        'formatString',
        'formatNumber',
        'formatCurrency',
        'formatDate',
        'pluralize',
      ], reason: 'five formatters (formatString included) return String');
      expect(byFamily[A2uiReturnType.boolean], <String>[
        'and',
        'or',
        'not',
      ], reason: 'three logic functions return bool');
      expect(byFamily[A2uiReturnType.void_], <String>[
        'openUrl',
      ], reason: 'openUrl returns void');
    });

    test('openUrl declares requiresUserActivation true; the rest null', () {
      for (final GoldenCase golden in kGoldenCases) {
        final FunctionModel model = readFn(golden);
        expect(
          model.requiresUserActivation,
          golden.requiresUserActivation,
          reason:
              '${golden.functionName}: requiresUserActivation must match '
              'the published FunctionApi (only openUrl declares it)',
        );
      }
    });

    test('the FunctionApi literal carries returnType and user activation', () {
      // The generated literal (CodeEmitter.emitFunction): returnType is
      // forwarded verbatim, and requiresUserActivation is emitted only when
      // declared.
      final CodeEmitter emitter = CodeEmitter();
      final String openUrlCode = emitter.emitFunction(
        readFn(
          kGoldenCases.firstWhere(
            (GoldenCase g) => g.functionName == 'openUrl',
          ),
        ),
      );
      expect(
        openUrlCode,
        contains('returnType: A2uiReturnType.void_,'),
        reason:
            'the FunctionApi literal must forward the declared return '
            'type',
      );
      expect(
        openUrlCode,
        contains('requiresUserActivation: true,'),
        reason:
            'openUrl declares user activation: the key must be emitted '
            'verbatim',
      );
      final String requiredCode = emitter.emitFunction(
        readFn(kGoldenCases.first),
      );
      expect(
        requiredCode,
        contains('returnType: A2uiReturnType.validationResult,'),
      );
      expect(
        requiredCode,
        isNot(contains('requiresUserActivation')),
        reason:
            'omit-by-default: a function that does not declare user '
            'activation emits no key',
      );
    });
  });

  group('function descriptions', () {
    test('every model carries the published description verbatim', () {
      for (final GoldenCase golden in kGoldenCases) {
        final FunctionModel model = readFn(golden);
        expect(
          model.description,
          golden.description,
          reason:
              '${golden.functionName}: the @A2uiGenFunction(description:) '
              'must reach the model byte-identical (escapes included)',
        );
      }
    });
  });

  group('required-list logic', () {
    test('formatCurrency requires currency before value (not declaration '
        'order)', () {
      // The published required list is ['currency', 'value'] while the
      // properties declare value first: the emitter's required list follows model
      // declaration order. This pins the published list and the model's required
      // SET (FINDING 4).
      final FunctionModel model = readFn(
        kGoldenCases.firstWhere(
          (GoldenCase g) => g.functionName == 'formatCurrency',
        ),
      );
      expect(
        model.fields
            .where((PropFieldEntry f) => f.required)
            .map((PropFieldEntry f) => f.name)
            .toSet(),
        <String>{'currency', 'value'},
        reason: 'the required SET is exactly {currency, value}',
      );
      expect(
        kExpectedFormatCurrencySchema['required'],
        <Object?>['currency', 'value'],
        reason:
            'the published list is currency-first — NOT the property '
            'declaration order',
      );
    });

    test('formatDate requires format before value (not declaration order)', () {
      final FunctionModel model = readFn(
        kGoldenCases.firstWhere(
          (GoldenCase g) => g.functionName == 'formatDate',
        ),
      );
      expect(
        model.fields
            .where((PropFieldEntry f) => f.required)
            .map((PropFieldEntry f) => f.name)
            .toSet(),
        <String>{'format', 'value'},
      );
      expect(kExpectedFormatDateSchema['required'], <Object?>[
        'format',
        'value',
      ]);
    });

    test('pluralize requires value and other (partial required)', () {
      final Map<String, Object?> wire = SchemaEmitter().emitArgsWire(
        readFn(
          kGoldenCases.firstWhere(
            (GoldenCase g) => g.functionName == 'pluralize',
          ),
        ),
      );
      expect(wire['required'], <Object?>['value', 'other']);
    });
  });

  group('coverage checklist', () {
    // Every published arg shape appears in at least one golden and is
    // reproduced by the classifier.
    test('bare description-only map (required.value)', () {
      final Map<String, Object?> wire = SchemaEmitter().emitArgsWire(
        readFn(kGoldenCases.first),
      );
      expect(properties(wire)['value'], <String, Object?>{
        'description': 'The value to check.',
      }, reason: 'the any carrier (Object?) emits the bare {description} map');
    });

    test('DynamicString \$ref + plain string (regex)', () {
      final Map<String, Object?> wire = SchemaEmitter().emitArgsWire(
        readFn(
          kGoldenCases.firstWhere((GoldenCase g) => g.functionName == 'regex'),
        ),
      );
      expect(properties(wire)['value'], <String, Object?>{
        kRefKey: '${kCommonTypesPrefix}DynamicString',
      });
      expect(
        properties(wire)['pattern'],
        <String, Object?>{
          'type': 'string',
          'description':
              ((kExpectedRegexSchema['properties']!
                      as Map<String, Object?>)['pattern']!
                  as Map<String, Object?>)['description'],
        },
        reason:
            'FINDING 3: the published pattern is the plain '
            "{'type': 'string'}; the emitter must gain a plain-string "
            'carrier (every String field currently emits the DynamicString '
            'union)',
      );
    });

    test('integer + minimum (length.min/max)', () {
      final Map<String, Object?> wire = SchemaEmitter().emitArgsWire(
        readFn(
          kGoldenCases.firstWhere((GoldenCase g) => g.functionName == 'length'),
        ),
      );
      expect(properties(wire)['min'], <String, Object?>{
        'type': 'integer',
        'minimum': 0,
        'description': 'The minimum allowed length.',
      });
    });

    test('anyOf with two required branches (length/numeric)', () {
      for (final String name in <String>['length', 'numeric']) {
        final Map<String, Object?> wire = SchemaEmitter().emitArgsWire(
          readFn(
            kGoldenCases.firstWhere((GoldenCase g) => g.functionName == name),
          ),
        );
        expect(
          wire['anyOf'],
          equals(<Object?>[
            <String, Object?>{
              'required': <Object?>['min'],
            },
            <String, Object?>{
              'required': <Object?>['max'],
            },
          ]),
          reason:
              '$name: the class-level anyOf escape hatch must reach the '
              'top level verbatim',
        );
      }
    });

    test('DynamicValue \$ref (formatDate.value)', () {
      final Map<String, Object?> wire = SchemaEmitter().emitArgsWire(
        readFn(
          kGoldenCases.firstWhere(
            (GoldenCase g) => g.functionName == 'formatDate',
          ),
        ),
      );
      expect(
        properties(wire)['value'],
        <String, Object?>{
          kRefKey: '${kCommonTypesPrefix}DynamicValue',
          'description': 'The date to format.',
        },
        reason:
            'the non-nullable Object carrier routes through '
            'commonSchemaFallback(dynamicValue)',
      );
    });

    test(
      'oneOf of string+format:uri, DataBinding, FunctionCall (openUrl.url)',
      () {
        final Map<String, Object?> wire = SchemaEmitter().emitArgsWire(
          readFn(
            kGoldenCases.firstWhere(
              (GoldenCase g) => g.functionName == 'openUrl',
            ),
          ),
        );
        expect(
          properties(wire)['url'],
          (kExpectedOpenUrlSchema['properties']!
              as Map<String, Object?>)['url'],
          reason:
              'the oneOf passthrough emits the declared members verbatim; '
              'they sit inside the property map so unbundling preserves them',
        );
      },
    );

    test('partial required (pluralize value+other)', () {
      final Map<String, Object?> wire = SchemaEmitter().emitArgsWire(
        readFn(
          kGoldenCases.firstWhere(
            (GoldenCase g) => g.functionName == 'pluralize',
          ),
        ),
      );
      expect(wire['required'], <Object?>['value', 'other']);
    });

    test('array + items + minItems (and/or.values) — FINDING 2 diagnostic', () {
      // The published shape (the gate): items is a BARE $ref. The current
      // emitter produces the full DynamicBoolean union instead — this test
      // pins the published shape (fails) and documents the gap.
      final Map<String, Object?> wire = SchemaEmitter().emitArgsWire(
        readFn(
          kGoldenCases.firstWhere((GoldenCase g) => g.functionName == 'and'),
        ),
      );
      expect(
        properties(wire)['values'],
        (kExpectedAndSchema['properties']! as Map<String, Object?>)['values'],
        reason:
            'FINDING 2: the published items is the bare '
            "{'\$ref': '.../DynamicBoolean'}; the emitter must stop expanding "
            'the union inside array items',
      );
    });

    test('bare number (numeric.min/max) — FINDING 1 diagnostic', () {
      // The published shape (the gate): {'type': 'number', 'description':}.
      // The current emitter produces the DynamicNumber union — this test pins
      // the published shape (fails) and documents the gap.
      final Map<String, Object?> wire = SchemaEmitter().emitArgsWire(
        readFn(
          kGoldenCases.firstWhere(
            (GoldenCase g) => g.functionName == 'numeric',
          ),
        ),
      );
      expect(
        properties(wire)['min'],
        (kExpectedNumericSchema['properties']! as Map<String, Object?>)['min'],
        reason:
            'FINDING 1: the published min/max are the bare '
            "{'type': 'number'}; the emitter must gain a plain-number carrier",
      );
    });
  });

  group('args-form invariants (all 14)', () {
    test(
      'no component discriminator, no weight, unevaluatedProperties false',
      () {
        for (final GoldenCase golden in kGoldenCases) {
          final SchemaEmitter emitter = SchemaEmitter();
          final Map<String, Object?> schema = emitter.emitArgs(readFn(golden));
          expect(
            properties(schema).containsKey('component'),
            isFalse,
            reason:
                '${golden.functionName}: args schemas have no component '
                'discriminator',
          );
          expect(
            properties(schema).containsKey('weight'),
            isFalse,
            reason: '${golden.functionName}: function args carry no weight',
          );
          expect(
            emitter.lastCatalogDefinitions,
            isNot(contains('Weight')),
            reason:
                '${golden.functionName}: an args emit must not record the '
                'Weight catalog definition',
          );
          expect(
            schema['unevaluatedProperties'],
            false,
            reason:
                '${golden.functionName}: every published args schema '
                'closes with unevaluatedProperties: false',
          );
        }
      },
    );
  });
}
