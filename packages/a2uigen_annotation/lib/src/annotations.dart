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

import 'codec.dart';

/// The `'$ref'` carrier the `A2uiAction.oneOf` / `A2uiCall.oneOf` keys and
/// [`A2uiGenProps.anyOf`] hold.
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

  /// Schema traits merged into this function's generated document. Every key is
  /// merged at the top level; a key or `$defs` entry that collides with what the
  /// generator already writes is a build error.
  final Map<String, Object?>? traits;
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

/// The writable-role carrier for an `@A2uiGenProp(writable: ...)` property.
///
/// Not an annotation: a const value held by [A2uiGenProp.writable]. A writable
/// property is a plain primary-constructor parameter declared without `final`,
/// `var` or `const` and without a `this.`/`super.` prefix; the generated mixin
/// supplies the getter, setter, and `canWrite<Pascal>` capability getter.
class A2uiWritable {
  /// Creates the writable carrier.
  const A2uiWritable();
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
/// The property's role is carried by at most one nested carrier (`action`,
/// `call`, `writable`, `child`, or `children`); declaring more than one is a
/// build error. Use [codec] to override the inferred codec for this property.
class A2uiGenProp {
  /// Creates the description for one property.
  const A2uiGenProp({
    this.required,
    this.validate,
    this.action,
    this.call,
    this.writable,
    this.child,
    this.children,
    this.codec,
  });

  /// Overrides the requiredness read off the constructor parameter.
  final bool? required;

  /// Dart-only switch for whether `CodeEmitter` emits this field's decoder
  /// `assert` checks; `null` (default) **inherits the component's**
  /// [`@A2uiGenComponent.validate`](#A2uiGenComponent).
  final bool? validate;

  /// The action-role carrier, or null when this property is not an action.
  final A2uiAction? action;

  /// The call-role carrier, or null when this property is not a call.
  final A2uiCall? call;

  /// The writable-role carrier, or null when this property is not writable.
  final A2uiWritable? writable;

  /// The single-child-role carrier, or null when this property is not a child.
  final A2uiChild? child;

  /// The child-list-role carrier, or null when this property is not a child list.
  final A2uiChildList? children;

  /// The codec for this property (D9 level 4). When set, it overrides any
  /// catalog/props-class/global codec for the property's type. `null` (default)
  /// means resolve the codec by type from the enclosing registration levels.
  final A2uiCodec<Object?>? codec;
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
