/// The annotation surface for the props-class → A2UI schema direction.
///
/// An annotated props class is the single source of truth; the generator reads
/// it via the canonical package URI checker contract, so a local re-declaration
/// is a build error.
///
/// ## Enum properties: the hand-written enum-class contract
///
/// A property from a fixed vocabulary is typed with a hand-written Dart `enum`
/// — no marker annotation. The reader classifies a parameter as an A2UI enum
/// when its type declares: a `const` constructor; exactly one non-synthetic
/// `String` field (conventionally `wire`) every member initializes through it;
/// `toJson()` returning `String`; and `static <EnumType>? fromJson(String?)`.
/// Anything else fails the build naming the enum, field, and props class.
library;

import 'dart:convert';

import 'package:a2ui_core/a2ui_core.dart';

import 'codec.dart';

/// The `'$ref'` carrier the `A2uiAction.oneOf` / `A2uiCall.oneOf` keys and
/// [`A2uiGenProps.anyOf`] hold.
/// A `const class`, not an enum: the ref set is open-ended.
class A2uiGenRef {
  // ignore: unused_field
  final String _ref;

  /// Creates the ref carrying [$ref].
  const A2uiGenRef.def(this._ref);

  /// The raw `$ref` string this carrier holds.
  String get ref => _ref;

  /// The published `DataBinding` def ref.
  static const A2uiGenRef dataBinding = A2uiGenRef.def(
    'common_types.json#/\$defs/DataBinding',
  );

  /// The published `FunctionCall` def ref.
  static const A2uiGenRef functionCall = A2uiGenRef.def(
    'common_types.json#/\$defs/FunctionCall',
  );
}

/// Marks a props class as the source of truth for one A2UI component — or, when
/// it is the first positional parameter of an
/// [`@A2uiGenFunction`](#A2uiGenFunction) body, for one catalog function's arguments.
/// The class is an `abstract class` with a primary constructor whose named
/// parameters are the properties, and it mixes in the generated
/// `_$<ClassName>`: `abstract class ButtonProps({final ...}) with _$ButtonProps;`.
/// The marker carries no data.
class A2uiGenProps {
  /// Creates the marker for a props/args class.
  const A2uiGenProps({this.traits, this.codecs = const <A2uiCodec<Object?>>[]});

  /// Schema traits merged into the generated object schema for this props/args
  /// class. Every key is merged at the object-schema level; a key that collides
  /// with an assembled key is a build error, except the `required` key which
  /// merges by union per D17.
  final Map<String, Object?>? traits;

  /// Codecs registered at the props-class level (D9 level 3). A narrower level
  /// overrides a wider one; two codecs for the same type inside this level are
  /// a build error.
  final List<A2uiCodec<Object?>> codecs;
}

/// Names the component an implementation class renders, and constrains how it
/// composes. Annotate the implementation class, not the props class.
class A2uiGenComponent {
  /// Creates the annotation for the component named [name].
  const A2uiGenComponent(
    this.name, {
    this.description,
    this.allowedParents,
    this.allowedChildren,
    this.allowAnyChild = false,
    this.validate,
    this.traits,
    this.codecs = const <A2uiCodec<Object?>>[],
  });

  /// The component's contract name, the `ComponentApi.name` (e.g. `'Table'`).
  final String name;

  /// The component's documentation, emitted as the schema `description`.
  final String? description;

  /// Components this one may appear inside of, or `null` for unconstrained.
  final List<String>? allowedParents;

  /// Components this one may contain, or `null` for unconstrained; an empty
  /// list makes it a leaf.
  final List<String>? allowedChildren;

  /// When true, the component may contain any child without declaring a child prop.
  /// Conflicts with `allowedChildren` or a child prop are build errors (enforced by generator).
  final bool allowAnyChild;

  /// Dart-only switch for whether `CodeEmitter` emits the decoder's `assert`
  /// checks; `null` means enabled.
  final bool? validate;

  /// Schema traits merged into the emitted object schema (moved from top-level
  /// Props class in the named-method API).
  final Map<String, Object?>? traits;

  /// Codecs registered at the component declaration level.
  final List<A2uiCodec<Object?>> codecs;
}

/// The declared return type of an `@A2uiGenFunction`.
///
/// Each variant maps to a wire [A2uiReturnType] carried by the generated
/// `FunctionApi`/protocol. The [A2uiFunctionReturn.object] variant may optionally
/// carry a codec used by the generator to encode the Dart return value in
/// `execute`.
sealed class A2uiFunctionReturn {
  /// Creates a function return-type descriptor.
  const A2uiFunctionReturn();

  /// The wire return type emitted into `FunctionApi`/protocol.
  A2uiReturnType get wireType;

  /// A string return.
  const factory A2uiFunctionReturn.string() = A2uiStringReturn;

  /// A number return.
  const factory A2uiFunctionReturn.number() = A2uiNumberReturn;

  /// A boolean return.
  const factory A2uiFunctionReturn.boolean() = A2uiBooleanReturn;

  /// An array return. When [codec] is provided, it is the codec of the list's
  /// ITEM type (the same element-codec convention an args field uses): the
  /// generator encodes every item of the returned `List<T>` through it in
  /// `execute`, and the codec's `T` must be the item type.
  const factory A2uiFunctionReturn.array({A2uiCodec<Object?>? codec}) =
      A2uiArrayReturn;

  /// An unconstrained return (escape hatch, no serialization guarantees).
  const factory A2uiFunctionReturn.any() = A2uiAnyReturn;

  /// No return value.
  const factory A2uiFunctionReturn.void_() = A2uiVoidReturn;

  /// A validation-result return.
  const factory A2uiFunctionReturn.validationResult() =
      A2uiValidationResultReturn;

  /// An object return. When [codec] is provided, the generator encodes the
  /// typed Dart return value through it in `execute`.
  const factory A2uiFunctionReturn.object({A2uiCodec<Object?>? codec}) =
      A2uiObjectReturn;
}

/// String return variant.
final class A2uiStringReturn extends A2uiFunctionReturn {
  /// Creates a string return descriptor.
  const A2uiStringReturn();

  @override
  A2uiReturnType get wireType => A2uiReturnType.string;
}

/// Number return variant.
final class A2uiNumberReturn extends A2uiFunctionReturn {
  /// Creates a number return descriptor.
  const A2uiNumberReturn();

  @override
  A2uiReturnType get wireType => A2uiReturnType.number;
}

/// Boolean return variant.
final class A2uiBooleanReturn extends A2uiFunctionReturn {
  /// Creates a boolean return descriptor.
  const A2uiBooleanReturn();

  @override
  A2uiReturnType get wireType => A2uiReturnType.boolean;
}

/// Array return variant.
final class A2uiArrayReturn extends A2uiFunctionReturn {
  /// Creates an array return descriptor.
  const A2uiArrayReturn({this.codec});

  /// Codec of the list's item type, used to encode each item of the typed Dart
  /// return value in generated `execute`. When `null`, the return value must
  /// already be a JSON-native array list.
  final A2uiCodec<Object?>? codec;

  @override
  A2uiReturnType get wireType => A2uiReturnType.array;
}

/// Any return variant (escape hatch).
final class A2uiAnyReturn extends A2uiFunctionReturn {
  /// Creates an any return descriptor.
  const A2uiAnyReturn();

  @override
  A2uiReturnType get wireType => A2uiReturnType.any;
}

/// Void return variant.
final class A2uiVoidReturn extends A2uiFunctionReturn {
  /// Creates a void return descriptor.
  const A2uiVoidReturn();

  @override
  A2uiReturnType get wireType => A2uiReturnType.void_;
}

/// Validation-result return variant.
final class A2uiValidationResultReturn extends A2uiFunctionReturn {
  /// Creates a validation-result return descriptor.
  const A2uiValidationResultReturn();

  @override
  A2uiReturnType get wireType => A2uiReturnType.validationResult;
}

/// Object return variant.
final class A2uiObjectReturn extends A2uiFunctionReturn {
  /// Creates an object return descriptor.
  const A2uiObjectReturn({this.codec});

  /// Codec used to encode a typed Dart return value in generated `execute`.
  /// When `null`, the return value must already be a JSON-native object map.
  final A2uiCodec<Object?>? codec;

  @override
  A2uiReturnType get wireType => A2uiReturnType.object;
}

/// Names the catalog function an implementation class implements, and declares
/// its return type and calling constraints. The mirror of
/// [`@A2uiGenComponent`](#A2uiGenComponent). [returnType] has **no default**: when
/// omitted, the reader infers it from the `call` method's Dart return type.
class A2uiGenFunction {
  /// Creates the annotation for the function named [name].
  const A2uiGenFunction(
    this.name, {
    this.returnType,
    this.description,
    this.allowedCallers,
    this.requiresUserActivation,
    this.traits,
    this.codecs = const <A2uiCodec<Object?>>[],
  });

  /// The function's contract name, the `FunctionApi.name` (e.g. `'formatPrice'`).
  final String name;

  /// The function's return type; `null` (default) means infer it from the
  /// body's Dart return type.
  final A2uiFunctionReturn? returnType;

  /// The function's documentation, emitted as the `FunctionApi`'s `description`.
  final String? description;

  /// Which side of the protocol may invoke the function.
  final AllowedCallers? allowedCallers;

  /// Whether the function runs only from a user activation.
  final bool? requiresUserActivation;

  /// Schema traits merged into this function's generated document. Every key is
  /// merged at the top level; a key or `$defs` entry that collides with what the
  /// generator already writes is a build error.
  final Map<String, Object?>? traits;

  /// Codecs registered at the function declaration level.
  final List<A2uiCodec<Object?>> codecs;
}

/// The value-form axis for a property that carries `@call`-whitelisted values.
final class CallContract {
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

/// The action-kind axis for an `@A2uiGenProp(action: ...)` property.
final class ActionContract {
  const ActionContract({
    required this.allowEvent,
    required this.allowFunctionCall,
  });
  final bool allowEvent;
  final bool allowFunctionCall;
  static const ActionContract any = ActionContract(
    allowEvent: true,
    allowFunctionCall: true,
  );
  static const ActionContract eventOnly = ActionContract(
    allowEvent: true,
    allowFunctionCall: false,
  );
}

/// The action-role carrier for an `@A2uiGenProp(action: ...)` property.
///
/// Not an annotation: a const value held by [A2uiGenProp.action].
class A2uiAction {
  /// Creates the action carrier.
  const A2uiAction({this.contract, this.oneOf});

  /// The action-kind axis, or null for the unrestricted published union.
  final ActionContract? contract;

  /// The `oneOf` member list constraining the action branch, or null when absent.
  ///
  /// Members may be [A2uiGenRef] refs and/or raw schema maps (`Object?`) as
  /// needed by the schema.
  final List<Object?>? oneOf;
}

/// The call-role carrier for an `@A2uiGenProp(call: ...)` property.
///
/// Not an annotation: a const value held by [A2uiGenProp.call].
class A2uiCall {
  /// Creates the call carrier.
  const A2uiCall({this.calls, this.contract, this.oneOf});

  /// The whitelisted [FunctionSpec]s this prop may carry as `@call` values.
  /// Null means no call whitelist.
  final List<FunctionSpec>? calls;

  /// The value-form axis for this prop when [calls] are declared.
  /// Null means no explicit contract.
  final CallContract? contract;

  /// The `oneOf` member list constraining the call branch, or null when absent.
  ///
  /// Members may be [A2uiGenRef] refs and/or raw schema maps (`Object?`) as
  /// needed by the schema.
  final List<Object?>? oneOf;
}

/// A live reactive binding to a writable A2UI value of type [T].
///
/// A parameter of type `A2uiWritable<T>` declares writable intent. The wrapper
/// represents a live reactive binding, not a copied [T]: reads expose the
/// current value and writes flow back through the bound data path when the
/// binding is writable.
///
/// [A2uiWritable<T?>] means a writable nullable value; `A2uiWritable<T>?` means
/// an optional binding.
class A2uiWritable<T> {
  /// Creates a writable binding wrapper.
  ///
  /// [value] is the current bound value. [canWrite] reports whether this
  /// binding currently accepts writes. [_onWrite], when provided, applies a write
  /// through the bound data path.
  const A2uiWritable({
    required this.value,
    this.canWrite = false,
    this._onWrite,
  });

  final void Function(T value)? _onWrite;

  /// The current bound value.
  final T value;

  /// Whether this binding currently accepts writes.
  final bool canWrite;

  /// Writes [newValue] back through the bound data path.
  ///
  /// Returns `true` when the write was accepted. Returns `false` when this
  /// binding is read-only; the write is not applied and is not silently dropped.
  bool write(T newValue) {
    final void Function(T value)? apply = _onWrite;
    if (!canWrite || apply == null) {
      return false;
    }
    apply(newValue);
    return true;
  }
}

/// The single-child-role carrier for an `@A2uiGenProp(child: ...)` property.
///
/// Not an annotation: a const value held by [A2uiGenProp.child].
class A2uiChild {
  /// Creates the child carrier.
  const A2uiChild();
}

/// The child-list-role carrier for an `@A2uiGenProp(children: ...)` property.
///
/// Not an annotation: a const value held by [A2uiGenProp.children].
class A2uiChildList {
  /// Creates the child-list carrier.
  const A2uiChildList({this.minItems});

  /// Child-list carrier constraint emitted as the schema `minItems`. Null omits
  /// the key.
  final int? minItems;
}

/// Describes one property of an `@A2uiGenProps()` class for the emitted schema.
///
/// Use the role-specific named constructors for actions, calls, child, and
/// child-list properties. The general constructor is for ordinary properties
/// that need only an explicit codec or validation setting. Ordinary props need
/// no annotation.
class A2uiGenProp {
  /// Creates the description for an ordinary property.
  const A2uiGenProp({this.validate, this.codec})
    : actionContract = null,
      callContract = null,
      variants = null,
      minItems = null;

  /// Creates the description for an action property.
  const A2uiGenProp.action({
    this.validate,
    this.codec,
    ActionContract? contract,
    this.variants,
  }) : actionContract = contract,
       callContract = null,
       minItems = null;

  /// Creates the description for a call/value property.
  const A2uiGenProp.call({
    this.validate,
    this.codec,
    CallContract? contract,
    this.variants,
  }) : actionContract = null,
       callContract = contract,
       minItems = null;

  /// Creates the description for a single-child property.
  const A2uiGenProp.child({this.validate, this.codec})
    : actionContract = null,
      callContract = null,
      variants = null,
      minItems = null;

  /// Creates the description for a child-list property.
  const A2uiGenProp.children({this.validate, this.codec, this.minItems})
    : actionContract = null,
      callContract = null,
      variants = null;

  /// Dart-only switch for whether `CodeEmitter` emits this field's decoder
  /// `assert` checks; `null` (default) **inherits the component's**
  /// [`@A2uiGenComponent.validate`](#A2uiGenComponent).
  final bool? validate;

  /// The codec for this property (D9 level 4). When set, it overrides any
  /// catalog/props-class/global codec for the property's type. `null` (default)
  /// means resolve the codec by type from the enclosing registration levels.
  final A2uiCodec<Object?>? codec;

  /// The action-kind axis for an action property.
  final ActionContract? actionContract;

  /// The value-form axis for a call property.
  final CallContract? callContract;

  /// Schema alternatives for action/call properties.
  ///
  /// `null` means use the normal schema for that role. A non-empty list means
  /// emit a JSON Schema `oneOf` over those alternatives. An empty list is a
  /// generation error.
  final List<A2uiSchema>? variants;

  /// Child-list minimum item count, or null when unconstrained.
  final int? minItems;
}

/// An immutable, const-constructible JSON Schema node.
///
/// Use typed constructors for common A2UI schema references and function-call
/// branches, [A2uiSchema.raw] for an arbitrary JSON Schema map, and composition
/// constructors like [A2uiSchema.oneOf] to combine alternatives.
sealed class A2uiSchema {
  const A2uiSchema();

  /// A schema reference node pointing at [ref].
  const factory A2uiSchema.ref(A2uiGenRef ref) = A2uiRefSchema;

  /// A function-call branch described by [spec].
  const factory A2uiSchema.functionCall(FunctionSpec spec) =
      A2uiFunctionCallSchema;

  /// An arbitrary JSON Schema map preserved verbatim.
  const factory A2uiSchema.raw(Map<String, Object?> map) = A2uiRawSchema;

  /// A composition that accepts any of [alternatives].
  const factory A2uiSchema.oneOf(List<A2uiSchema> alternatives) =
      A2uiOneOfSchema;

  /// A composition that requires all of [alternatives].
  const factory A2uiSchema.allOf(List<A2uiSchema> alternatives) =
      A2uiAllOfSchema;

  /// A composition that accepts any of [alternatives] (JSON Schema `anyOf`).
  const factory A2uiSchema.anyOf(List<A2uiSchema> alternatives) =
      A2uiAnyOfSchema;

  /// Reconstructs a schema node from a JSON-encoded schema [json] string.
  ///
  /// The decoded value must be a JSON object (a map). The resulting node
  /// preserves the map verbatim and round-trips through [toJson].
  factory A2uiSchema.fromJson(String json) {
    final Object? decoded = jsonDecode(json);
    if (decoded is! Map) {
      throw ArgumentError.value(
        json,
        'json',
        'A2uiSchema.fromJson expects a JSON object.',
      );
    }
    return A2uiSchema.raw(_deepCastMap(decoded));
  }

  /// Serializes this schema node to a JSON Schema map.
  Map<String, Object?> toJson();

  static Map<String, Object?> _deepCastMap(Map<Object?, Object?> value) {
    return <String, Object?>{
      for (final MapEntry<Object?, Object?> entry in value.entries)
        '${entry.key}': _deepCastValue(entry.value),
    };
  }

  static Object? _deepCastValue(Object? value) {
    if (value is Map) {
      return _deepCastMap(value.cast<Object?, Object?>());
    }
    if (value is List) {
      return <Object?>[for (final Object? item in value) _deepCastValue(item)];
    }
    return value;
  }
}

/// A schema node that references a known A2UI `$ref`.
final class A2uiRefSchema extends A2uiSchema {
  /// Creates a ref node for [ref].
  const A2uiRefSchema(this.ref);

  /// The referenced A2UI schema definition.
  final A2uiGenRef ref;

  @override
  Map<String, Object?> toJson() => <String, Object?>{r'$ref': ref.ref};
}

/// A schema node representing a function-call branch for [spec].
final class A2uiFunctionCallSchema extends A2uiSchema {
  /// Creates a function-call node for [spec].
  const A2uiFunctionCallSchema(this.spec);

  /// The function specification this branch calls.
  final FunctionSpec spec;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'type': 'object',
    'properties': <String, Object?>{
      r'$call': <String, Object?>{'const': spec.name},
      'args': spec.argumentSchemaMap,
    },
    'required': <Object?>[r'$call', 'args'],
    'additionalProperties': false,
  };
}

/// A raw JSON Schema map preserved verbatim.
final class A2uiRawSchema extends A2uiSchema {
  /// Creates a raw schema node wrapping [map].
  const A2uiRawSchema(this.map);

  /// The underlying JSON Schema map.
  final Map<String, Object?> map;

  @override
  Map<String, Object?> toJson() => map;
}

/// A JSON Schema `oneOf` composition.
final class A2uiOneOfSchema extends A2uiSchema {
  /// Creates a `oneOf` composition over [alternatives].
  const A2uiOneOfSchema(this.alternatives);

  /// The alternative schemas.
  final List<A2uiSchema> alternatives;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'oneOf': <Object?>[
      for (final A2uiSchema alternative in alternatives) alternative.toJson(),
    ],
  };
}

/// A JSON Schema `allOf` composition.
final class A2uiAllOfSchema extends A2uiSchema {
  /// Creates an `allOf` composition over [alternatives].
  const A2uiAllOfSchema(this.alternatives);

  /// The composed schemas.
  final List<A2uiSchema> alternatives;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'allOf': <Object?>[
      for (final A2uiSchema alternative in alternatives) alternative.toJson(),
    ],
  };
}

/// A JSON Schema `anyOf` composition.
final class A2uiAnyOfSchema extends A2uiSchema {
  /// Creates an `anyOf` composition over [alternatives].
  const A2uiAnyOfSchema(this.alternatives);

  /// The alternative schemas.
  final List<A2uiSchema> alternatives;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'anyOf': <Object?>[
      for (final A2uiSchema alternative in alternatives) alternative.toJson(),
    ],
  };
}

/// The const data carrier the generated component base declares as a
/// `static const spec` of, so [`@A2uiGenCatalog`](#A2uiGenCatalog) can restrict its
/// `components:` entries by type.
class ComponentSpec {
  /// Creates the carrier from the contract [name], the raw [schemaMap], and the
  /// optional parent/child restrictions.
  const ComponentSpec(
    this.name,
    this.schemaMap, {
    this.allowedParents,
    this.allowedChildren,
  });

  /// The agent-facing contract name (the `@A2uiGenComponent('Table')` value).
  final String name;

  /// The raw schema map — a const `Map<String, Object?>`.
  final Map<String, Object?> schemaMap;

  /// The parent component names the annotation declared, or `null` when none.
  final List<String>? allowedParents;

  /// The child component names the annotation declared, or `null` when none.
  final List<String>? allowedChildren;
}

/// The const data carrier the generated function base declares as a
/// `static const spec` of, so [`@A2uiGenCatalog`](#A2uiGenCatalog) can restrict its
/// `functions:` entries by type.
class FunctionSpec {
  /// Creates the carrier from the contract [name], the raw [argumentSchemaMap],
  /// and the optional function metadata.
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

  /// The declared return type, or `null` when the annotation declared none.
  final A2uiFunctionReturn? returnType;

  /// The agent-facing description, or `null` when the annotation declared none.
  final String? description;

  /// Who may call the function, or `null` when the annotation declared none.
  final AllowedCallers? allowedCallers;

  /// Whether the call requires user activation, or `null` when the annotation
  /// declared none.
  final bool? requiresUserActivation;
}

/// Declares a catalog: the id, the optional human preamble, the components and
/// functions it registers, and optional metadata exported by the catalog JSON
/// generator (`title`, `description`, `protocolVersion`).
class A2uiGenCatalog {
  /// Creates the catalog declaration.
  const A2uiGenCatalog({
    required this.id,
    this.preamble,
    this.instructions,
    required this.components,
    this.functions = const [],
    this.title,
    this.description,
    this.protocolVersion,
    this.traits,
    this.codecs = const <A2uiCodec<Object?>>[],
  });

  /// The catalog's id, e.g. `'table-catalog'`.
  final String id;

  /// Optional human preamble (persona, tone, or prohibitions not expressed in
  /// the schema). The generator assembles the full instruction text from the
  /// registered components/functions plus a protocol fragment and this preamble;
  /// this is not a place to retell component wire formats.
  final String? preamble;

  /// The exact instructions text for the catalog document (D19). When set, this
  /// is used verbatim as the catalog instructions instead of assembling from
  /// [preamble] and the registered contracts. Mutually exclusive with [preamble].
  final String? instructions;

  /// The components the catalog registers, each the `static const spec` of an
  /// `@A2uiGenComponent` class (`TableComponent.spec`).
  final List<ComponentSpec> components;

  /// The functions the catalog registers, each the `static const spec` of an
  /// `@A2uiGenFunction` implementation class (`AlertFunction.spec`).
  final List<FunctionSpec> functions;

  /// The catalog's display title, exported as the catalog document `title`.
  final String? title;

  /// The catalog's description, exported as the catalog document `description`.
  final String? description;

  /// The protocol version as a semver string such as `'1.0'`, exported as the
  /// catalog document `protocolVersion`. Kept as a String on the annotation for
  /// const-friendliness; the exporter maps it to `A2uiProtocolVersion`.
  final String? protocolVersion;

  /// Schema traits merged into the exported catalog document. Every key is
  /// merged at the top level, and a `$defs` entry merges by name; a key or
  /// definition that collides with what the generator already writes is a build
  /// error.
  final Map<String, Object?>? traits;

  /// Codecs registered at the catalog level (D9 level 2). A narrower level
  /// overrides a wider one; two codecs for the same type inside this level are
  /// a build error.
  final List<A2uiCodec<Object?>> codecs;
}
