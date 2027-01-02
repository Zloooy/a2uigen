# Changelog

All notable changes to `a2uigen` are documented here.

## 0.6.4

### Added
- `A2uiFunctionReturn.array(codec: ...)` carries an optional ITEM (element)
  codec for `List<T>` returns — the same element-codec convention an args field
  uses, never a whole-list codec. `execute` encodes every item of the returned
  list through the codec with
  `A2uiFunctionCodecContext(key: 'return', ...)`, e.g.
  `__result.map((__item) => TitlesCodec().encode(__item as String, ...))`.
  The generated `FunctionSpec` literal repeats the codec as
  `A2uiFunctionReturn.array(codec: ...)`, and the wire return type stays
  `A2uiReturnType.array`. Without a codec the return must already be a
  JSON-native list.

### Changed
- Function-level codec fallback (`@A2uiGenFunction(codecs: [...])` without an
  explicit return codec) for the array variant now matches a codec by the
  list's ITEM type key instead of the whole `List<T>` key, matching the
  element-codec convention.

### Fixed
- The array() item codec is validated at build time: the codec's `T` must equal
  the element type of the returned `List<T>`; declaring one on a non-list
  return is an error. A non-nullable item codec on a nullable element type is
  rejected (the generated per-item `as T` cast would crash on a null item) —
  use a nullable item codec (`A2uiCodec<T?>`) or return `List<T>`.

## 0.6.3

### Added
- Codec-schema deduplication: when the same codec schema is embedded by more
  than one model of the generated library (two functions, two components, or a
  component and a function), its schema is recorded once as a shared catalog
  `$defs` definition and every use becomes a `catalogDefRef` reference instead
  of a replicated inline schema. A codec schema used by a single model stays
  inline. Shared definition names derive from the codec's generic type
  argument (`A2uiCodec<int>` → `Int`, `A2uiCodec<String>` → `String`,
  `A2uiCodec<bool>` → `Bool`); colliding names get a numeric suffix. The
  catalog's `definitions` carry the shared defs so the references resolve.
- Codec-schema dedup also fires within one model: two fields of one
  component/function that share the exact same codec schema emit a reference
  to the shared def for the second use.

### Fixed
- A function's `@A2uiGenFunction(codecs: [...])` class-level codec list now
  reaches the generated args schema: a parameter whose type matches a
  declared codec resolves that codec (via the new lenient
  `CodecRegistry.matchProvidedCodec`, match-only — it never raises the
  missing-codec error). Previously such codecs were read but never attached to
  argument fields, so the args schema omitted the codec's schema.

## 0.6.2

### Fixed
- `@A2uiGenProp.call(...)` may now declare `codec:`. The generated component
  decoder decodes the whitelisted function's encoded return value through that
  codec, so a typed call-prop (for example `required Intent intent`) receives
  the resolved Dart value instead of `null`. `action`, `child`, and `children`
  role carriers still reject `codec:`. Call carriers without a codec keep their
  previous decode behavior.

## 0.6.1

### Fixed
- Constant evaluation: an empty `{}` literal is now folded as an empty
  `Map<String, Object?>` instead of an empty `Set`, preventing a
  `CodeEmitter._dartLiteral` crash
  (`not a JSON-representable constant ... _Set len:0`) when emitting schemas or
  catalog definitions that contain an empty map (for example, a function-call
  variant with `args: {}`).
- Call-prop whitelist validation now allows `rendererOnly` functions in
  `@A2uiGenProp.call(..., variants: [A2uiSchema.functionCall(...)])`. Per the
  A2UI spec, `rendererOnly` restricts agent-initiated `callRendererFunction`
  calls; renderer/DataContext evaluation of call props is allowed.

### Changed
- Required non-nullable props decoded through a user-provided codec that owns
  the whole property type no longer fall back to `codec.fallback` or shipped
  per-kind defaults (`''` / `0` / `false`). If an explicit Dart `defaultValue`
  is present, it is used; otherwise the generated decoder throws
  `FormatException('<Owner>.<field>: missing required value')` when the decoded
  value is missing. This avoids inventing data for absent required values and
  keeps debug/release behavior consistent. (`A2uiCodec.fallback` is `T?` and is
  not treated as a required-value guarantee.)

## 0.6.0

### Added
- Support for sealed `A2uiFunctionReturn` in function annotation reading, model,
  validation, and code emission.
- `FunctionModel` now carries `returnCodec`, `resolvedReturnCodec`, and
  `declaredReturnVariant` while keeping wire `A2uiReturnType` for
  `FunctionApi`/protocol emission.
- Generated function `execute` encodes typed object returns via the resolved
  return codec (`A2uiFunctionCodecContext(key: 'return', args: ..., dataContext: ...)`).
- Validation for `@call` return-type compatibility with prop kinds.

### Changed
- **Breaking:** function `returnType` API follows sealed `A2uiFunctionReturn`
  (`A2uiGenFunction` / `FunctionSpec`); generated `FunctionSpec` literals emit
  sealed return types.
- Strict return validation: `object()` without codec accepts only JSON-native
  `Map<String, ...>` returns; `object(codec: ...)` requires codec/return type
  match; inferred non-map interface object returns require an explicit codec,
  JSON map, or `any()`. Bare `Object`/`dynamic` remain permissive for inferred
  returns (backward compatibility).

### Migration
- Update function annotations to `A2uiFunctionReturn.*()` (e.g.
  `A2uiReturnType.void_` -> `A2uiFunctionReturn.void_()`).
- For typed DTO return values, declare
  `returnType: A2uiFunctionReturn.object(codec: MyCodec())` (or register a
  matching function-level codec).

## 0.5.0
### Changed
- Allowed to pass classes without A2uiGenProps annotation to a codecs.

## 0.5.0

### Added
- Reader, validator, and model support for the class-container + named-method
  API: components declare `static ... build({...})`, functions declare
  `static ... call({...})`, and every named parameter becomes a contract field.
- Injected services by declared type: `BuildContext` and `A2uiGenNode` for
  components, `DataContext` for functions. Only declared services are passed;
  undeclared services consume no slot.
- `A2uiWritable<T>` writable bindings in generated decoders and adapter bases,
  including non-silent `write(...)` results surfaced as renderer errors.
- Schema alternatives via `A2uiGenProp.variants` (`A2uiSchema` nodes), including
  `FunctionSpec` call branches and arbitrary raw JSON Schema maps.
- Codec/schema compatibility validation during generation, including codec +
  `variants` composition as `allOf`.
- Reverse pipeline (`props_from_schema`) emits the new named-method
  component/function contracts and scaffolds.

### Changed
- Hard switch to the class-container + named-method public API; the top-level
  Props/Args declaration route is removed (no deprecation shim).
- Requiredness is read only from Dart's `required` named-parameter modifier.
- Services are identified from analyzer type information, not names or order.
- `A2uiWritable<T>` unwrapping for codec and schema inference.
- Version bumped to 0.5.0 to match the published README.

### Removed
- Support for top-level Props/Args carrier classes as the contract anchor.
- Old positional signatures (rejected with pinned diagnostics).

### Migration
- Migrate components/functions to annotated classes with named `build`/`call`.
- Regenerate `*.a2ui.g.dart` part files with `build_runner`.
- Move codec/traits/argument-schema settings from top-level Props/Args classes
  to the component/function declaration.

## 0.4.0

### Changed
- Bumped `a2ui_core` dependency to `^0.11.0` and `a2ui_flutter` to `^0.7.0`.
- Added `a2ui_cli` (`^0.7.0`) dependency.
- Generator emits codec-based decode/encode (`A2uiCodec`) for value fields;
  structural enums and nested props get generated codec constants.
- D18: schema `description` comes from the field/parameter doc comment; schema
  `default` and decoder fallback come from the Dart default value.
- D19: `@A2uiGenCatalog(instructions:)` is the exact catalog instructions text;
  `preamble:` is the human preamble used for assembled instructions.
- Catalog metadata (`title`/`description`/`protocolVersion`) is read from the
  annotation (no definition-class getter fallback).
- `props_from_schema` reads catalog JSON documents (`--catalog`, repeatable),
  supports `--check`, and reports D25 coverage.

### Added
- Codec registry/resolution (field/props/catalog levels) and wrappers
  (`A2uiExactCodec`, `A2uiConstrainedCodec`, `A2uiRawCodec`).
- Reverse pipeline (`schema_to_props/`) using `CatalogAnalyzer` with exact-codec
  fallback and scaffold emission.

### Removed
- Removed 0.3.x annotation metadata surface support (`A2uiGenProp` description/
  defaultValue/minimum/minItems/format/type, `A2uiGenProps.anyOf`,
  `A2uiGenScalar`/`A2uiGenFormat`).
- Removed `schema_eval.dart` and the old Dart-source reverse path.

## 0.3.1

### Fixed
- Single `nestedProps` field decoders now accept `Object?` (the value returned
  by `ComponentProps.value(...)`), unwrap bindings via `ComponentProps.unwrap`,
  and return `null` unless the unwrapped value is a `Map<Object?, Object?>`
  before decoding fields from the validated map. This fixes the
  `Object?`-to-`Map<Object?, Object?>?` compile error for single nested props
  objects; call sites remain `...From(raw.value('field'))` and array-of-nested
  props decoding is unchanged.
- Generated props/args mixin `hashCode` emission is now count-based: 0 fields
  => `runtimeType.hashCode`, 1 field => `Object.hashAll([f])`, 2-20 fields =>
  `Object.hash(...)`, and more than 20 fields => `Object.hashAll([...])`. This
  fixes the `Object.hash` positional-argument overflow compile error for models
  with 21+ fields. Structural `==` semantics are unchanged.

## 0.2.0

### Fixed
- Required non-nullable enum fields (top-level, in function args, and inside
  nested `@A2uiGenProps` sub-decoders) now decode the wire value through
  `<Enum>.fromJson(...)` FIRST and only fall back to the annotated default or
  the first declared member. The old recipe discarded the wire read entirely
  (hardcoding the first member) and was not even type-correct.

### Added
- `@A2uiGenProp(bindable: true)` opts a `nestedProps` or `arrayOfNestedProps`
  field into a bindable `oneOf` union — the literal object/array schema plus
  the `DataBinding` (`{"@path": ...}`) and `FunctionCall` (`{"@call": ...}`)
  members — so the agent can bind whole objects and arrays from the
  `DataModel` instead of inlining rows with per-index bindings. The flag
  defaults to `false`: with a2ui_core 0.9.0, `GenericBinder` classifies such
  unions as opaque dynamic and does not recurse into literal nested content,
  so inner `@path`/`@call` bindings inside a literal payload can be silently
  unresolved at runtime. Keep the default until a2ui_core ships the
  shape-aware binder fix.
- `List<num>`, `List<int>`, and `List<double>` component/args properties are
  supported (`PropFieldKind.numberList`): they emit a bindable array union of
  `DynamicNumber` items and decode through `ComponentProps.asNumber`
  (with `round()`/`toDouble()` per element for `List<int>`/`List<double>`).
- `@A2uiGenWritable()` is allowed on structural enum classes: the field is
  typed with the hand-written enum, emits the enum-list-plus-bindings union,
  decodes through `fromJson`, and writes the member's wire value back through
  `toJson` so the `DataModel` keeps holding strings.

## 0.1.0

Initial release.
