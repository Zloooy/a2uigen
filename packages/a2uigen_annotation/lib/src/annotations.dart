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

import 'package:a2ui_core/a2ui_core.dart';

/// The JSON scalar vocabulary the `@A2uiGenProp(type:)` key carries.
enum A2uiGenScalar { string, number, integer, boolean }

/// The JSON Schema `format` vocabulary the `@A2uiGenProp(format:)` key carries.
enum A2uiGenFormat { dateTime, email, uri }

/// The `'$ref'` carrier the `@A2uiGenProp(oneOf:)` / `@A2uiGenProp(anyOf:)` keys carry.
/// A `const class`, not an enum: the ref set is open-ended.
class A2uiGenRef {
  // ignore: unused_field
  final String _ref;

  /// Creates the ref carrying [$ref].
  const A2uiGenRef.def(this._ref);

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
/// The class declares a single `const factory` redirecting to a private
/// implementation; the marker carries no data.
class A2uiGenProps {
  const A2uiGenProps();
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
    this.validate,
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

  /// Dart-only switch for whether `CodeEmitter` emits the decoder's `assert`
  /// checks; `null` means enabled.
  final bool? validate;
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
  });

  /// The function's contract name, the `FunctionApi.name` (e.g. `'formatPrice'`).
  final String name;

  /// The function's return type; `null` (default) means infer it from the
  /// body's Dart return type.
  final A2uiReturnType? returnType;

  /// The function's documentation, emitted as the `FunctionApi`'s `description`.
  final String? description;

  /// Which side of the protocol may invoke the function.
  final AllowedCallers? allowedCallers;

  /// Whether the function runs only from a user activation.
  final bool? requiresUserActivation;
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

/// The action-kind axis for an `@A2uiGenAction()` property.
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

/// Describes one property of an `@A2uiGenProps()` class for the emitted schema.
class A2uiGenProp {
  /// Creates the description for one property.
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

  /// The property's documentation, emitted as the schema `description`.
  final String? description;

  /// The property's default value, emitted as the schema `default` and used as
  /// the decoder's fallback. Must be a JSON-representable constant.
  final Object? defaultValue;

  /// Overrides the requiredness read off the constructor parameter.
  final bool? required;

  /// Emitted verbatim as the schema `minimum`. Null omits the key.
  final num? minimum;

  /// Emitted verbatim as the schema `minItems`. Null omits the key.
  final int? minItems;

  /// Emitted as the schema `format`. Null omits the key.
  final A2uiGenFormat? format;

  /// Emitted as the schema `oneOf` member list, replacing the kind's own shape.
  /// Null omits the key.
  final List<A2uiGenRef>? oneOf;

  /// The top-level `anyOf` branch list, read **only when the annotation sits
  /// on an `@A2uiGenProps` args class**. On a field it is ignored.
  final List<A2uiGenRef>? anyOf;

  /// The **plain-scalar carrier**: emits `{'type': <type>}` instead of the
  /// kind's union shape. Null (the default) keeps the kind's own shape.
  final A2uiGenScalar? type;

  /// Dart-only switch for whether `CodeEmitter` emits this field's decoder
  /// `assert` checks; `null` (default) **inherits the component's**
  /// [`@A2uiGenComponent.validate`](#A2uiGenComponent).
  final bool? validate;

  /// Whether a `nestedProps` / `arrayOfNestedProps` field may be bound as a
  /// **whole value** from the DataModel (`{"@path": ...}`) or a function call
  /// (`{"@call": ...}`), in addition to a literal object/array.
  ///
  /// When `true`, the emitted schema wraps the literal nested object/array in a
  /// `oneOf [<literal>, DataBinding, FunctionCall]` union. When `false` (the
  /// default), the schema emits only the literal object/array shape.
  ///
  /// **CAUTION — requires an a2ui_core GenericBinder fix (not supported by
  /// a2ui_core 0.9.0).** With a2ui_core 0.9.0, `GenericBinder` classifies a
  /// union that contains `DataBinding`/`FunctionCall` as opaque `dynamic` and
  /// does **not** recurse into the literal object's `shape` / array's
  /// `element`. Consequences at runtime (no compile-time error):
  /// - A literal nested payload whose inner fields/items contain `@path` /
  ///   `@call` bindings will have those inner bindings left **unresolved**
  ///   (silent `null`/fallback values; debug asserts on required fields).
  /// - A top-level whole-value `@path`/`@call` resolves only as an opaque
  ///   dynamic value, not through the typed shape-aware path.
  ///
  /// Keep this `false` (default) until a2ui_core ships the shape-aware
  /// dynamic+literal recursion fix. Only set to `true` when you control the
  /// runtime and have verified the binder handles this shape end-to-end.
  final bool bindable;

  /// The whitelisted [FunctionSpec]s this prop may carry as `@call` values.
  /// Null means no call whitelist.
  final List<FunctionSpec>? calls;

  /// The value-form axis for this prop when [calls] are declared.
  /// Null means no explicit contract.
  final CallContract? contract;
}

/// Marks a property that writes back to the data model.
///
/// A `@A2uiGenWritable()` parameter is a **plain** primary-constructor
/// parameter: declared without the `final`, `var` or `const` keyword and
/// without a `this.`/`super.` prefix. The generated mixin supplies the
/// getter, the setter, and the `canWrite<Pascal>` capability getter, so a
/// field-formal spelling would clash with the mixin and fails the build.
class A2uiGenWritable {
  const A2uiGenWritable();
}

// The `A2uiEnum` annotation is deleted (hard switch): the Dart enum type is
// the source of truth; its contract is documented in the library doc above.

/// Marks a property that holds a single child node.
class A2uiGenChild {
  const A2uiGenChild();
}

/// Marks a property that holds an ordered list of child nodes.
class A2uiGenChildList {
  const A2uiGenChildList();
}

/// Marks a property that holds a user action.
class A2uiGenAction {
  const A2uiGenAction({this.contract});

  /// The action-kind axis, or null for the unrestricted published union.
  final ActionContract? contract;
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
  final A2uiReturnType? returnType;

  /// The agent-facing description, or `null` when the annotation declared none.
  final String? description;

  /// Who may call the function, or `null` when the annotation declared none.
  final AllowedCallers? allowedCallers;

  /// Whether the call requires user activation, or `null` when the annotation
  /// declared none.
  final bool? requiresUserActivation;
}

/// Declares a catalog: the id, the agent instructions, the components and
/// functions it registers, and optional metadata exported by the catalog JSON
/// generator (`title`, `description`, `protocolVersion`).
class A2uiGenCatalog {
  /// Creates the catalog declaration.
  const A2uiGenCatalog({
    required this.id,
    required this.instructions,
    required this.components,
    this.functions = const [],
    this.title,
    this.description,
    this.protocolVersion,
  });

  /// The catalog's id, e.g. `'table-catalog'`.
  final String id;

  /// The instructions the agent is prompted with for this catalog.
  final String instructions;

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
}
