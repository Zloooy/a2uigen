# Changelog

All notable changes to `a2uigen` are documented here.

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
