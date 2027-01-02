/// The data model the props pipeline reads into and emits from: the
/// classification enums and the resolved models.
library;

import 'package:a2ui_core/a2ui_core.dart' show A2uiReturnType, AllowedCallers;
import 'package:a2uigen_annotation/annotations.dart'
    show ActionContract, CallContract, FunctionSpec;

import 'common_schema.dart';

export 'package:a2ui_core/a2ui_core.dart' show A2uiReturnType, AllowedCallers;

/// The parsed `@A2uiGenFunction(returnType:)` annotation payload.
class ReturnAnnotation {
  const ReturnAnnotation({
    required this.wireType,
    required this.variantName,
    this.codec,
  });

  /// The wire return type for FunctionApi/protocol.
  final A2uiReturnType wireType;

  /// The sealed variant name (`string`, `object`, ...).
  final String variantName;

  /// Explicit return codec for `object(codec: ...)`; for `array(codec: ...)`
  /// it is the codec of the list's ITEM type (D10 element convention), not of
  /// the whole list. Null when no codec was declared.
  final CodecRef? codec;

  bool get isObject => variantName == 'object';
  bool get isArray => variantName == 'array';
  bool get isAny => variantName == 'any';
  bool get isVoid => variantName == 'void_';
}

/// How a component's children reach its builder, decided from the schema.
enum ChildMode {
  /// `allowedChildren` is the empty list: no children, no `buildChild` param.
  none,

  /// Children arrive through a `Child`/`ChildList` property; builder takes
  /// `buildChild` to render those nodes.
  props,

  /// Children unconstrained or named types; builder takes `buildChild`.
  buildChild,
}

/// Whether a builder of [ChildMode] takes a `ChildWidgetBuilder buildChild`
/// parameter.
extension ChildModeX on ChildMode {
  bool get takesBuildChild => this != ChildMode.none;
}

/// How the generator learned a codec expression found in an annotation (D13).
enum CodecRefKind {
  /// A top-level const shipped by `package:a2uigen_annotation` (e.g. `string`).
  shippedConstant,

  /// A generated codec constant (e.g. a codec produced for an `@A2uiGenProps`
  /// class).
  generatedConstant,

  /// A user-authored leaf codec (not a wrapper, not shipped).
  userLeaf,

  /// An [A2uiExactCodec] wrapper: schema used verbatim, delegates to `inner`.
  exactWrapper,

  /// An [A2uiConstrainedCodec] wrapper: merges `traits` over `inner.schema`.
  constrainedWrapper,
}

/// A codec expression read from an annotation argument, described for emission
/// and validation (D13).
///
/// [runtimeExpression] is the source text of the argument expression, repeated
/// verbatim in the generated part file, so it must resolve at the top level of
/// the host library. [schema] is the static schema map read from constant
/// evaluation. [typeArgument] is the `T` of the `A2uiCodec<T>` supertype.
class CodecRef {
  /// Creates a codec reference.
  const CodecRef({
    required this.kind,
    required this.schema,
    required this.typeArgument,
    required this.runtimeExpression,
    required this.codecClassName,
  });

  /// How this codec was recognized.
  final CodecRefKind kind;

  /// The complete static schema map for this codec (D13 static data).
  final Map<String, Object?> schema;

  /// The `T` of the `A2uiCodec<T>` supertype, as a display string.
  final String typeArgument;

  /// The source text of the annotation argument expression, emitted verbatim.
  final String runtimeExpression;

  /// The codec class's name, used in diagnostics.
  final String codecClassName;
}

/// How one property of an `@A2uiGenProps()` class is classified, by Dart type plus
/// the field annotation.
enum PropFieldKind {
  /// `String` — a `DynamicString` literal member.
  string,

  /// `num` / `int` / `double` — a `DynamicNumber` literal member.
  number,

  /// `bool` — a `DynamicBoolean` literal member.
  boolean,

  /// `List<String>` — a `DynamicStringList` literal member.
  stringList,

  /// `@A2uiGenWritable()` over a scalar — the matching `Dynamic*` union, decoded
  /// through `raw.writable(k)`.
  writable,

  /// A hand-written enum class field — an `enum` allowed-values list.
  enumerated,

  /// `@A2uiGenChild()` over `A2uiGenNodeRef` — a `Child` ref.
  child,

  /// `@A2uiGenChildList()` over `List<A2uiGenNodeRef>` — a `ChildList` ref.
  childList,

  /// `@A2uiGenAction()` over `A2uiActionRef` — an `Action` ref.
  action,

  /// `List<bool>` — an `array` whose `items` is the bare `DynamicBoolean`
  /// marker. Only the function route uses it.
  booleanList,

  /// `List<num>` / `List<int>` / `List<double>` — a bindable array whose
  /// `items` is the bare `DynamicNumber` marker (A2UIGEN_ISSUE #3). The
  /// element's int-ness rides [PropFieldEntry.isInteger] for the decoder's
  /// `round()`; `List<double>` shares `num` on the wire.
  numberList,

  /// `Object?` — the untyped/`any` argument, rendered as the bare
  /// `{description}` map. Only the function route uses it.
  any,

  /// `Object` — the `DynamicValue` union, routed through
  /// `commonSchemaFallback('dynamicValue')`. Only the function route uses it.
  dynamicValue,

  /// A property whose type is another `@A2uiGenProps()` class — a nested object.
  nestedProps,

  /// A property whose type is `List<ThatClass>` — an array of object schema.
  arrayOfNestedProps,
}

/// A framework service parameter injected into a build/call method by type.
///
/// The generator supplies it by the parameter's declared name; it is not an
/// A2UI property/argument and does not appear in schema/decoder fields.
class ServiceParam {
  /// Creates a service parameter descriptor.
  const ServiceParam({required this.name, required this.kind});

  /// The parameter name as declared in source.
  final String name;

  /// Which service this parameter is.
  final ServiceParamKind kind;
}

/// The supported injected services.
enum ServiceParamKind {
  /// Flutter `BuildContext` (component build only).
  buildContext,

  /// `A2uiGenNode` (component build only).
  node,

  /// `DataContext` (function call only).
  dataContext,

  /// `ChildWidgetBuilder` (component build only, for child-bearing components).
  buildChild,
}

/// One property of a [PropsModel]: a constructor parameter classified by Dart
/// type and field annotation.
///
/// **Enum contract.** A property's enum is a hand-written Dart enum class: a
/// `const` constructor, exactly one non-synthetic instance `String` field
/// (conventionally `wire`), a `String toJson()` returning it, and a
/// `static <EnumType>? fromJson(String?)`. Recognised structurally; a type that
/// fails it fails the build naming the missing member.
class PropFieldEntry {
  /// Creates a classified field.
  PropFieldEntry({
    required this.name,
    required this.kind,
    required this.required,
    required this.nullable,
    this.description,
    this.defaultValue,
    this.dartDefault,
    this.enumTypeName,
    this.enumWireValues = const <String>[],
    this.enumMemberNames = const <String>[],
    this.scalar,
    this.nested,
    this.minimum,
    this.minItems,
    this.format,
    this.oneOf,
    this.plainType,
    this.type,
    this.isInteger = false,
    this.isDouble = false,
    this.validate = true,
    this.bindable = false,
    this.calls,
    this.contract,
    this.actionContract,
    this.codec,
    this.resolvedCodec,
    this.customDartTypeName,
  });

  /// The constructor parameter's name, e.g. `columns`.
  final String name;

  /// How the field classifies.
  final PropFieldKind kind;

  /// Whether the *constructor parameter* carries `required` (nullability alone
  /// does not decide this: `required String? x` is required *and* nullable).
  final bool required;

  /// The field's Dart nullability.
  final bool nullable;

  /// The `@A2uiGenProp(description:)` value, or null.
  final String? description;

  /// The `@A2uiGenProp(defaultValue:)` value, or null. On the primary-constructor
  /// route this is the **agreed** value: the Dart default is authoritative and
  /// the two must agree — a mismatch fails the build naming both.
  final Object? defaultValue;

  /// The parameter's **Dart default value** (primary-constructor route), folded
  /// from the formal parameter's default clause, or null. The Dart default is
  /// authoritative; a non-constant default folds to null.
  final Object? dartDefault;

  /// The enum class's name (e.g. `TextAlign`) for an
  /// [PropFieldKind.enumerated] field; null otherwise.
  final String? enumTypeName;

  /// The enum's wire values in declaration order; empty for a non-enum field.
  final List<String> enumWireValues;

  /// The enum's member names in declaration order; empty for a non-enum field.
  final List<String> enumMemberNames;

  /// The underlying scalar for the scalar kinds
  /// ([PropFieldKind.string]/[PropFieldKind.number]/[PropFieldKind.boolean]/
  /// [PropFieldKind.writable]); null otherwise.
  final ScalarType? scalar;

  /// The referenced class's own model, for [PropFieldKind.nestedProps] and
  /// [PropFieldKind.arrayOfNestedProps]; null otherwise.
  final PropsModel? nested;

  /// The `@A2uiGenProp(minimum:)` passthrough; null omits the key.
  final num? minimum;

  /// The `@A2uiGenProp(minItems:)` passthrough; null omits the key.
  final int? minItems;

  /// The `@A2uiGenProp(format:)` passthrough; null omits the key.
  final String? format;

  /// The `@A2uiGenProp(oneOf:)` passthrough: the member list emitted verbatim as
  /// the property's `oneOf`, replacing the kind's own shape; null omits the key.
  final List<Object?>? oneOf;

  /// The `@A2uiGenProp(type:)` **plain-scalar carrier**: `'string'`, `'number'`,
  /// `'boolean'`, or `'integer'`. A scalar field whose published wire shape is
  /// the *plain* JSON scalar rather than the `Dynamic*` union carries the JSON
  /// type here, and [SchemaEmitter.emitArgs] emits `{'type': <plainType>}`.
  /// Null keeps the kind's own shape.
  final String? plainType;

  /// The `@A2uiGenProp(type:)` override folded to the plain JSON type string, or
  /// null when the annotation omits `type:`. Distinguishes an *explicit*
  /// `type: RemovedScalar.string` from an untyped scalar whose Dart type merely
  /// happens to be `String`: only an explicit declaration pins the wire type.
  final String? type;

  /// Whether a [PropFieldKind.number] (or [PropFieldKind.writable] over a
  /// number) field is declared `int` rather than `double`/`num`. [ScalarType]
  /// has no `integer` member, so int-ness rides this flag.
  final bool isInteger;

  /// Whether the field's declared spelling is `double` (a `double` scalar, a
  /// `@A2uiGenWritable()` over `double`, or a `List<double>` element).
  /// [ScalarType] folds `int`/`double`/`num` into `number`, so the *declared*
  /// spelling rides these flags: the generated concrete class must store the
  /// user's exact type or its `implements` half fails to compile.
  final bool isDouble;

  /// Whether `CodeEmitter` emits this field's decoder `assert` checks. The
  /// **resolved** tri-state (`@A2uiGenProp.validate` → `@A2uiGenComponent.validate` →
  /// enabled), decided by the reader and never null. Dart-only: never reaches
  /// the emitted schema map.
  final bool validate;

  /// Whether this `nestedProps` / `arrayOfNestedProps` field opts into a
  /// whole-value `oneOf [literal, DataBinding, FunctionCall]` schema union.
  /// Defaults to false. **CAUTION:** a2ui_core 0.9.0 GenericBinder does not
  /// shape-recurse such unions; inner literal bindings may be silently
  /// unresolved at runtime. See `A2uiGenProp.bindable`.
  final bool bindable;

  /// The whitelisted [FunctionSpec]s this prop may carry as `@call` values.
  /// Null means no call whitelist.
  final List<FunctionSpec>? calls;

  /// The value-form axis for this prop when [calls] are declared.
  /// Null means no explicit contract.
  final CallContract? contract;

  /// The action-kind axis for an action prop, or null when absent.
  final ActionContract? actionContract;

  /// The codec for this property, read from `@A2uiGenProp(codec:)` (D9 level 4),
  /// or null when the property declares no codec.
  final CodecRef? codec;

  /// The effective user-provided codec chosen by D9 resolution for this field's
  /// value type (levels 4/3/2/1), when a level 2/3/4 codec wins. Null means the
  /// emitter should use its existing shipped/generated/default behavior.
  CodecRef? resolvedCodec;

  /// The declared Dart type name for an opaque/custom-typed field whose
  /// deserialization is handled by a handwritten codec (not by generated
  /// nested-props decoding). When set, this overrides the type name emitted by
  /// codegen and the type key used for codec resolution.
  final String? customDartTypeName;
}

/// One `@A2uiGenProps()` class resolved for emission: the component's name, its
/// classified fields, and the composition constraints read off the builder's
/// `@A2uiGenComponent` annotation.
class PropsModel {
  /// Creates a resolved props model.
  PropsModel({
    required this.componentName,
    required this.propsClassName,
    required this.componentClassName,
    required this.componentBaseName,
    required this.builderName,
    required this.fields,
    this.description,
    this.allowedParents,
    this.allowedChildren,
    this.allowAnyChild = false,
    this.validate,
    this.codecs = const <CodecRef>[],
    this.traits,
    this.serviceParams = const <ServiceParam>[],
    this.directParams = false,
  });

  /// The component's contract name, from the required `@A2uiGenComponent(name)`
  /// value; never derived from a class name by suffix arithmetic.
  final String componentName;

  /// The annotated props class's name, e.g. `TableProps`.
  final String propsClassName;

  /// The developer's annotated implementation class name, e.g. `TableComponent`.
  final String componentClassName;

  /// The generated base's name, e.g. `$TableComponent`.
  final String componentBaseName;

  /// The annotated class's business-logic **method** name, always `build`;
  /// empty when read without a build method (the nested-model path).
  final String builderName;

  /// The classified properties, in constructor-parameter declaration order.
  final List<PropFieldEntry> fields;

  /// The component's documentation, from `@A2uiGenComponent(description:)`; null
  /// when omitted. The schema emitter writes it as the top-level `description`.
  final String? description;

  /// Copied from the builder's `@A2uiGenComponent`, or null when omitted.
  final List<String>? allowedParents;

  /// Copied from the builder's `@A2uiGenComponent`, or null when omitted. The empty
  /// list says the component may contain nothing; null leaves children
  /// unconstrained. See [childMode].
  final List<String>? allowedChildren;

  /// Whether the component accepts any child type, from the builder's
  /// `@A2uiGenComponent(allowAnyChild:)`. Defaults to false.
  final bool allowAnyChild;

  /// The raw component-level `validate` flag, copied from the builder's
  /// `@A2uiGenComponent`, or null when omitted (null means *enabled*). The
  /// per-field resolved value is [PropFieldEntry.validate]; Dart-only.
  final bool? validate;

  /// Codecs registered at the props-class level (D9 level 3), read from
  /// `@A2uiGenProps(codecs:)`.
  final List<CodecRef> codecs;

  /// Schema traits merged into the emitted object schema (D16/D17), read from
  /// `@A2uiGenProps(traits:)`.
  final Map<String, Object?>? traits;

  /// Injected framework service parameters (named, type-recognized), in
  /// declaration order among all params is not preserved here; only service
  /// params are listed.
  final List<ServiceParam> serviceParams;

  /// Whether this model was read from direct named build/call parameters
  /// rather than a top-level @A2uiGenProps class.
  final bool directParams;

  /// How this component's children reach its builder: a child / child-list
  /// field → [ChildMode.props]; otherwise `allowAnyChild` or a non-empty
  /// `allowedChildren` → [ChildMode.buildChild]; otherwise [ChildMode.none]
  /// (omitted `allowedChildren` or explicit empty list).
  ChildMode get childMode {
    if (fields.any(
      (PropFieldEntry f) =>
          f.kind == PropFieldKind.child || f.kind == PropFieldKind.childList,
    )) {
      return ChildMode.props;
    }
    if (allowAnyChild) return ChildMode.buildChild;
    if (allowedChildren != null && allowedChildren!.isNotEmpty) {
      return ChildMode.buildChild;
    }
    return ChildMode.none;
  }

  /// Whether the builder and the generated adapter take a
  /// `ChildWidgetBuilder buildChild` parameter.
  bool get takesBuildChild => childMode.takesBuildChild;

  /// Whether any field writes back through the generated writer helper.
  bool get hasWritable =>
      fields.any((PropFieldEntry f) => f.kind == PropFieldKind.writable);

  /// The fields that need a nested schema (object / array-of-object).
  List<PropFieldEntry> get nestedFields => fields
      .where(
        (PropFieldEntry f) =>
            f.kind == PropFieldKind.nestedProps ||
            f.kind == PropFieldKind.arrayOfNestedProps,
      )
      .toList();
}

// The `A2uiReturnType` and `AllowedCallers` values are the SDK's own — imported
// above from `package:a2ui_core` and re-exported here so existing
// `props_model.A2uiReturnType` / `props_model.AllowedCallers` imports keep
// resolving. The reader recognizes the annotation's `returnType` and
// `allowedCallers` structurally and maps members by name; the member sets and
// order mirror the published SDK, `void_` included.

/// One `@A2uiGenFunction` resolved for emission: the function's name, its
/// classified args fields, and the return type and calling constraints read off
/// the body's `@A2uiGenFunction` annotation — the [PropsModel] analog for the
/// function half of the pipeline.
class FunctionModel {
  /// Creates a resolved function model.
  FunctionModel({
    required this.functionName,
    required this.argsClassName,
    required this.functionClassName,
    required this.functionBaseName,
    required this.bodyName,
    required this.bodyReturnType,
    required this.fields,
    required this.returnType,
    this.returnTypeDeclared = true,
    this.bodyReturnsVoid = false,
    this.description,
    this.allowedCallers,
    this.requiresUserActivation,
    this.topAnyOf,
    this.codecs = const <CodecRef>[],
    this.traits,
    this.serviceParams = const <ServiceParam>[],
    this.directParams = false,
    this.returnCodec,
    this.resolvedReturnCodec,
    this.declaredReturnVariant,
  });

  /// The function's contract name, from the required `@A2uiGenFunction(name)`
  /// value; never derived from a class name by suffix arithmetic.
  final String functionName;

  /// The annotated args class's name, e.g. `FormatPriceArgs`.
  final String argsClassName;

  /// The developer's annotated implementation class name, e.g. `AlertFunction`.
  final String functionClassName;

  /// The generated base's name, e.g. `$AlertFunction`.
  final String functionBaseName;

  /// The annotated class's business-logic **method** name, always `call`; empty
  /// when read without a call method.
  final String bodyName;

  /// The Dart spelling of the `call` method's declared return type, e.g.
  /// `'void'` or `'String'`. The emitter uses it for the void-vs-value split;
  /// [bodyReturnsVoid] stays the bool the split branches on.
  final String bodyReturnType;

  /// The classified arguments, in constructor-parameter declaration order — read
  /// by the *same* classifier as a component's props, so every field kind
  /// decodes identically.
  final List<PropFieldEntry> fields;

  /// The function's return type, from `@A2uiGenFunction(returnType:)`; when omitted,
  /// inferred from the body's Dart return type, or [A2uiReturnType.any] for a
  /// model read without a body.
  final A2uiReturnType returnType;

  /// Whether the emitted `FunctionApi` carries the `returnType` key: true when
  /// the body *spells* `returnType:` or the type was inferred from a body's
  /// signature. Only a model read without a body reports false, and the emitter
  /// then omits the key. Hand-built models default to true.
  final bool returnTypeDeclared;

  /// The explicit codec declared on `A2uiFunctionReturn.object(codec: ...)` —
  /// or, for `A2uiFunctionReturn.array(codec: ...)`, the codec of the list's
  /// ITEM type (D10 element convention). Null when no explicit return codec was
  /// declared.
  final CodecRef? returnCodec;

  /// The effective return codec after resolution (explicit or inferred by type).
  /// For the array variant this is the resolved ITEM codec.
  final CodecRef? resolvedReturnCodec;

  /// Declared return variant name (`string`, `object`, `any`, ...), or null when
  /// return type was inferred.
  final String? declaredReturnVariant;

  /// Whether the hand-written `call` method's Dart return type is `void`. The
  /// generated `execute` cannot `return` a void call, so a void body is forwarded
  /// as a statement followed by `return null;`. See [bodyReturnType].
  final bool bodyReturnsVoid;

  /// The function's documentation, from `@A2uiGenFunction(description:)`; null when
  /// omitted. The schema emitter writes it as the `FunctionApi`'s `description`.
  final String? description;

  /// Copied from the body's `@A2uiGenFunction`, or null when omitted — the
  /// omit-by-default decision is the emitter's.
  final AllowedCallers? allowedCallers;

  /// Copied from the body's `@A2uiGenFunction`, or null when omitted (see
  /// [allowedCallers]).
  final bool? requiresUserActivation;

  /// The args class's `@A2uiGenProp(anyOf:)` escape hatch: the required-branch list
  /// emitted at the **args-schema top level** after `required`. Read off the
  /// class itself, not a field; null when the class declares no `@A2uiGenProp`.
  final List<Object?>? topAnyOf;

  /// Codecs registered at the args-class level (D9 level 3), read from
  /// `@A2uiGenProps(codecs:)`.
  final List<CodecRef> codecs;

  /// Schema traits merged into the emitted args object schema (D16/D17), read
  /// from `@A2uiGenProps(traits:)` on the args class.
  final Map<String, Object?>? traits;

  /// Injected framework service parameters (named, type-recognized).
  final List<ServiceParam> serviceParams;

  /// Whether this model was read from direct named call parameters.
  final bool directParams;

  /// Whether any field writes back through the generated writer helper.
  bool get hasWritable =>
      fields.any((PropFieldEntry f) => f.kind == PropFieldKind.writable);

  /// The fields that need a nested schema (object / array-of-object).
  List<PropFieldEntry> get nestedFields => fields
      .where(
        (PropFieldEntry f) =>
            f.kind == PropFieldKind.nestedProps ||
            f.kind == PropFieldKind.arrayOfNestedProps,
      )
      .toList();

  /// Whether the raw-map decoder reads a list through `raw.list(k)` (and so
  /// needs the generated `_a2uiListFrom` helper).
  bool get needsListHelper => fields.any(
    (PropFieldEntry f) =>
        f.kind == PropFieldKind.stringList ||
        f.kind == PropFieldKind.booleanList ||
        f.kind == PropFieldKind.numberList ||
        f.kind == PropFieldKind.arrayOfNestedProps,
  );
}
