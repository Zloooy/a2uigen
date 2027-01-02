# Changelog

All notable changes to `a2uigen_annotation` are documented here.

## 0.6.4

- Version bump for release alignment with `a2uigen` 0.6.4.
- `A2uiFunctionReturn.array` gained the same optional `codec` argument as
  `object`: `A2uiFunctionReturn.array({A2uiCodec<Object?>? codec})`. The codec
  is the ITEM (element) type of the returned list — the same element-codec
  convention an args field uses — never the whole list type. See `a2uigen`
  0.6.4 for the generator-side support.

## 0.6.3

- Version bump for release alignment with `a2uigen` 0.6.3. No annotation API
  changes.

## 0.6.2

- Version bump for release alignment with `a2uigen` 0.6.2. No annotation API
  changes.

## 0.6.1

- Version bump for release alignment with `a2uigen` 0.6.1. No annotation API
  changes.

## 0.6.0

### Added
- `A2uiFunctionReturn` sealed return-type descriptor for `@A2uiGenFunction` with
  variants `.string()`, `.number()`, `.boolean()`, `.array()`, `.any()`,
  `.void_()`, `.validationResult()`, and `.object({A2uiCodec<Object?>? codec})`.
- `A2uiFunctionReturn.object(codec: ...)` carries an optional codec for
  generator-side encoding of typed object return values.

### Changed
- **Breaking:** `A2uiGenFunction.returnType` changed from `A2uiReturnType?` to
  `A2uiFunctionReturn?`.
- **Breaking:** `FunctionSpec.returnType` changed from `A2uiReturnType?` to
  `A2uiFunctionReturn?`.

### Migration
- Replace `returnType: A2uiReturnType.string` (and other enum values) with
  `returnType: A2uiFunctionReturn.string()` (and the matching sealed variant).
- For typed DTO object returns, use
  `A2uiFunctionReturn.object(codec: MyCodec())`.

## 0.5.0

### Added
- `A2uiWritable<T>`: a generic runtime binding type that declares writable intent
  by parameter type (replacing the zero-argument `A2uiWritable()` carrier).
  Exposes `value`, `canWrite`, and `write(...)` (non-silent: returns `false`
  when the binding is read-only).
- `A2uiSchema`: an immutable, const-constructible JSON Schema node type with
  `ref`, `functionCall`, `raw`, `oneOf`, `allOf`, and `anyOf` constructors.
- `A2uiGenProp` role-specific named constructors: `.action`, `.call`, `.child`,
  and `.children`, alongside the general constructor. `variants` carries schema
  alternatives; `minItems` applies to child lists.
- `A2uiGenComponent` and `A2uiGenFunction` now carry `traits` and `codecs`.
- `ComponentSpec` and `FunctionSpec` const carriers for typed catalog
  registration.

### Changed
- Annotation surface moved to the class-container + named-method model:
  components and functions are annotated implementation classes whose named
  `build({...})` / `call({...})` parameters are the contract.
- `A2uiGenProp` no longer carries `required`, `writable`, `calls`, or a raw
  `oneOf`: requiredness comes from Dart's `required`, writability from
  `A2uiWritable<T>`, and the call whitelist from `variants`.
- Codec resolution unwraps `A2uiWritable<T>` first; codec generic compatibility
  is checked via analyzer types rather than type-name strings.
- `A2uiGenProp.variants == null` means use the normal schema for that role; a
  non-empty list emits a JSON Schema `oneOf`; an empty list is a generation
  error.

### Removed
- Top-level Props/Args carrier classes as the component/function contract
  anchor (nested `@A2uiGenProps` models remain for reusable nested value
  models).
- `A2uiGenProp.required`, `.writable`, `.calls`, and direct `.oneOf`.

### Migration
- Move property declarations onto named parameters of `build` / `call`.
- Replace `@A2uiGenProp(writable: A2uiWritable())` with an `A2uiWritable<T>`
  parameter type.
- Express call whitelists as `A2uiSchema.functionCall(spec)` nodes in
  `variants`.

## 0.4.0

### Changed
- Bumped `a2ui_core` dependency to `^0.11.0` and `a2ui_flutter` to `^0.7.0`.

### Added
- `A2uiCodec<T>` base type plus shipped codecs/wrappers: `A2uiExactCodec`,
  `A2uiConstrainedCodec`, `A2uiRawCodec`.
- `@A2uiGenProp(codec:)`, `@A2uiGenProps(traits:, codecs:)`,
  `@A2uiGenCatalog(traits:, codecs:, preamble:, instructions:)` parameters.

### Removed
- `A2uiGenScalar`, `A2uiGenFormat`.
- `@A2uiGenProp` fields: `description`, `defaultValue`, `minimum`, `minItems`,
  `format`, `type`.
- `@A2uiGenProps.anyOf`.
- Catalog definition-class metadata getter fallback (annotation is the source).

### Migration
- Move property descriptions to Dart doc comments and defaults to Dart default
  parameter values.
- Use `preamble:` for assembled catalog instructions; `instructions:` is now the
  exact catalog instructions text (mutually exclusive with `preamble:`).

## 0.3.1

- No public API changes. Version bumped to align with `a2uigen` 0.3.1.

## 0.1.0

Initial release.
