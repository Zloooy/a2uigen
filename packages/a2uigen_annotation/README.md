# a2uigen_annotation

The annotation surface for [`a2uigen`](../a2uigen), published as
its own package so an app depends on annotations only — never on the
generator, `build_runner`, or the analyzer at runtime.

Annotate a component or function implementation class; `a2uigen`'s
`build_runner` builder reads these markers and emits the JSON schema, the
decoder/adapter, and the catalog registries. The same markers feed
`a2uigen`'s standalone catalog JSON exporter, which reads them by static
analysis and needs no build step.

```dart
import 'package:flutter/material.dart';

import 'package:a2uigen_annotation/a2uigen_annotation.dart';

@A2uiGenComponent('Button')
class ButtonComponent extends $ButtonComponent {
  ButtonComponent();

  static const ComponentSpec spec = $ButtonComponent.spec;

  static Widget build({
    /// The text shown on the button
    required String label,
    @A2uiGenProp.action() required NodeAction? onPress,
    required A2uiWritable<String> value,
    required BuildContext context,
  }) {
    // ...
  }
}
```

The annotated class is the contract container: it extends the generated
`$<Name>` base and exposes a `static const spec`. The named `build({...})`
(for components) or `call({...})` (for functions) method declares the
contract's named parameters. `$ButtonComponent` is emitted into the generated
part, so the library that declares it needs a `part '<file_name>.a2ui.g.dart';`
directive (see [`a2uigen`](../a2uigen/README.md#regenerating) for the build step).

## The annotations

| Annotation | Goes on | Carries |
|---|---|---|
| [`@A2uiGenComponent`](lib/src/annotations.dart) | implementation class | contract `name`, `description`, `allowedParents`, `allowedChildren`, `allowAnyChild`, `validate`, `traits`, `codecs` |
| [`@A2uiGenFunction`](lib/src/annotations.dart) | function implementation class | `name`, `returnType` (`A2uiFunctionReturn?`), `description`, `allowedCallers`, `requiresUserActivation`, `traits`, `codecs` |
| [`@A2uiGenProps`](lib/src/annotations.dart) | nested model class | `traits`, `codecs` (reusable nested object/value models only; not a component/function contract anchor) |
| [`@A2uiGenCatalog`](lib/src/annotations.dart) | catalog definition class | `id`, `preamble` *or* `instructions`, `components`, `functions`, `title`, `description`, `protocolVersion`, `traits`, `codecs` |
| [`@A2uiGenProp`](lib/src/annotations.dart) | `build` / `call` parameter (or nested-model field) | `validate`, `codec`, plus role-specific constructor settings |

`ComponentSpec` and `FunctionSpec` are the const carriers emitted as
`static const spec` on generated bases, so `@A2uiGenCatalog` can register them
by typed reference.

## Named parameters, requiredness, and services

All `build` and `call` parameters are named; positional parameters are a build
error. **Requiredness comes only from the Dart `required` modifier** — there is
no `A2uiGenProp.required`.

A closed set of framework services is injected by declared type (not by name or
position), and only when used:

| Service | Components | Functions |
|---|---:|---:|
| `BuildContext` | yes | no |
| `A2uiGenNode` | yes | no |
| `DataContext` | no | yes |

An undeclared service consumes no slot. Duplicate or unsupported injection
declarations are rejected.

## `A2uiGenProp` constructors

Ordinary properties need no annotation. Use a role-specific constructor when the
property is an action, call, child, or child list:

| Constructor | Use |
|---|---|
| `A2uiGenProp({validate, codec})` | Ordinary property needing only an explicit codec or validation setting. |
| `A2uiGenProp.action({validate, codec, contract, variants})` | Action property (e.g. a button `onPress`). |
| `A2uiGenProp.call({validate, codec, contract, variants})` | Call/value property carrying whitelisted function calls. |
| `A2uiGenProp.child({validate, codec})` | Single-child property. |
| `A2uiGenProp.children({validate, codec, minItems})` | Child-list property. |

There is no `.writable`, no `required`, no `calls`, and no raw `oneOf` on
`A2uiGenProp`: writability is declared by the `A2uiWritable<T>` type,
requiredness by Dart, and schema alternatives/call whitelists by `variants`.

Descriptions and defaults are **not** annotation arguments: the parameter's
`///` doc comment is the schema `description`, and its Dart default value is the
schema `default` and the decoder's fallback. A non-nullable optional parameter
with no Dart default is a build error.

## Writable properties

`A2uiWritable<T>` is the only writable declaration — a generic runtime binding
type, not an annotation carrier:

```dart
static Widget build({
  required String label,
  required A2uiWritable<String?> value,
}) { /* ... */ }
```

- `A2uiWritable<T?>` means a writable nullable value; `A2uiWritable<T>?` means an
  optional binding.
- It exposes `value`, `canWrite`, and `write(...)`. `write(...)` is non-silent:
  it returns `false` when the binding is read-only.
- Codec and schema inference operate on `T`, not on the wrapper.

## Schema alternatives (`A2uiSchema`)

`A2uiGenProp.variants` is `List<A2uiSchema>?` and describes **wire schemas**
(not Dart types):

- `null` means use the normal schema for that role;
- a non-empty list means emit a JSON Schema `oneOf` over those alternatives;
- an empty list is a generation error.

The call whitelist is expressed as `A2uiSchema.functionCall(spec)` nodes:

```dart
@A2uiGenProp.call(
  contract: CallContract.callOnly,
  variants: [A2uiSchema.functionCall(AlertFunction.spec)],
)
Object? command,
```

For a typed call result, add `codec:` so the generated decoder converts the
function's encoded return value into the prop's Dart type (for example
`codec: IntentCodec()` on a `required Intent intent` prop).

`A2uiSchema` constructors:

| Constructor | Effect |
|---|---|
| `A2uiSchema.ref(A2uiGenRef)` | A `$ref` node pointing at a published def. |
| `A2uiSchema.functionCall(FunctionSpec)` | A function-call branch described by `spec`. |
| `A2uiSchema.raw(Map<String, Object?>)` | An arbitrary JSON Schema map preserved verbatim. |
| `A2uiSchema.oneOf(List<A2uiSchema>)` | Accepts any of the alternatives (`oneOf`). |
| `A2uiSchema.allOf(List<A2uiSchema>)` | Requires all of the alternatives (`allOf`). |
| `A2uiSchema.anyOf(List<A2uiSchema>)` | Accepts any of the alternatives (`anyOf`). |

`A2uiSchema.raw` is the explicit escape hatch for unknown JSON Schema keywords
or dialects. Raw schemas have a narrower static guarantee: the generator
preserves the map verbatim but does not validate its structure against the A2UI
schema model. Prefer the typed constructors when they cover your shape.

## Codecs

An `A2uiCodec<T>` (in `lib/src/codec.dart`) owns one property's complete static
schema *and* its conversion: `schema`, `decode(raw, ctx)`, `encode(value, ctx)`,
and an optional `fallback`. The generator reads `schema` when it assembles the
component or args schema — nothing computes a wire format at runtime. The value
a codec decodes has already been unwrapped recursively (`A2uiCodec.unwrapDeep`),
so a codec sees plain JSON-shaped data, never a `ResolvedBinding`; the
`A2uiCodecContext` it receives carries the property key and a `sibling(name)`
lookup, but never the node or a `BuildContext`.

The shipped constants (top-level in the barrel) map the Dart types the reader
recognizes onto the published wire shapes:

| Dart type | Shipped codec | Schema |
|---|---|---|
| `String` | `string` | `DynamicString` (string, `@path`, `@call`) |
| `bool` | `boolean` | `DynamicBoolean` |
| `int` | `integer` | `DynamicNumber`, decoded with `round()` |
| `num`, `double` | `number` | `DynamicNumber` |
| `List<String>` | `stringList` | array-of-strings union with the bindings |
| `List<num>` / `List<int>` / `List<double>` | `numberList` | array of `DynamicNumber` union with the bindings |
| `List<bool>` | `booleanList` | array whose items are `DynamicBoolean` |
| `Object` | `dynamicValue` | `DynamicValue` |
| `Object?` | `any` | unconstrained (`{}`) |

`plainString`, `plainNumber`, and `plainBoolean` are the plain `{'type': …}`
scalar carriers. They are not selected by Dart type — nothing resolves to them
automatically; name one where you need a property to carry the bare JSON scalar
instead of the `Dynamic*` union.

Wrappers (in `lib/src/codecs.dart`) adapt a shipped codec without writing one:

| Wrapper | Effect |
|---|---|
| `A2uiExactCodec(schema, inner)` | uses `schema` verbatim, delegates decode/encode to `inner` |
| `A2uiConstrainedCodec(inner, traits)` | shallow-merges `traits` over `inner.schema`, delegates to `inner` |
| `A2uiRawCodec(schema)` | leaf for `Object?`; decode/encode return the value unchanged |

Registration lives at three levels, narrowest first; the narrowest match for the
field's type wins (after unwrapping `A2uiWritable<T>` to `T`):

1. field/parameter — `@A2uiGenProp(codec: A2uiConstrainedCodec(stringList, {'minItems': 1}))`
2. component/function declaration — `@A2uiGenComponent(codecs: ...)` / `@A2uiGenFunction(codecs: ...)` / nested `@A2uiGenProps(codecs: ...)`
3. catalog — `@A2uiGenCatalog(codecs: <A2uiCodec<Object?>>[...])`

Below them the generator resolves a shipped codec by Dart type, and emits a
generated codec constant (`<lowerCamelTypeName>Codec`) for a structural enum or
a nested `@A2uiGenProps` class. A codec argument must be a const expression
resolvable at the top level of the host library — its source text is repeated
verbatim in the generated part. Two codecs for the same type in one level, or a
type no codec resolves for, are build errors.

Codecs also drive write-back: a writable field's setter encodes through the
field's codec before writing the data path.

## Traits

`traits:` is a raw JSON Schema map the **catalog exporter** merges onto the
document it writes: `@A2uiGenCatalog(traits:)` at the top level (a `$defs` entry
merges by name), `@A2uiGenComponent(traits:)` / `@A2uiGenFunction(traits:)` into
that contract's document, and `@A2uiGenProps(traits:)` on a nested model. A key
or definition that collides with what the generator already writes is a build
error; `allOf` is the supported exception — the assembled structural keys move
into a trailing object member.

To constrain a *property*, register a codec instead:
`A2uiConstrainedCodec(inner, traits)` shallow-merges its traits over the inner
codec's schema, and `A2uiExactCodec` replaces the schema outright.

## Catalog metadata

`@A2uiGenCatalog`'s `preamble` is the short human-written text (persona, tone,
prohibitions) prepended to the agent instructions the generator assembles from
the registered components' and functions' contracts — it is not a place to
retell component wire formats. Set `instructions:` instead to pin the exact
catalog instruction text; the two are mutually exclusive and setting both is a
build error.

`title`, `description`, and `protocolVersion` are optional catalog metadata,
exported as the catalog document's `title`, `description`, and
`protocolVersion`. `protocolVersion` is a semver string such as `'1.0'` — kept a
`String` so the annotation stays const; the exporter maps it to
`A2uiProtocolVersion`. These three come from the annotation only; there is no
getter fallback on the definition class. See
[`a2uigen`'s README](../a2uigen/README.md#generate-catalog-json).

## Function return types

`A2uiGenFunction.returnType` uses the sealed `A2uiFunctionReturn` (or `null` to
infer from the `call` return type):

- `A2uiFunctionReturn.string()` / `.number()` / `.boolean()` / `.array()` /
  `.any()` / `.void_()` / `.validationResult()` — map to the corresponding wire
  `A2uiReturnType`.
- `A2uiFunctionReturn.array({A2uiCodec<Object?>? codec})` — wire type is
  `array`. With `codec`, the codec is the list's ITEM (element) type codec —
  the same element-codec convention an args field uses, never the whole list
  type: `execute` encodes every item of the returned `List<T>` through it via
  `A2uiFunctionCodecContext(key: 'return', ...)`, and the codec's `T` must be
  the item type. Without a codec, the return value must already be a
  JSON-native list.
- `A2uiFunctionReturn.object({A2uiCodec<Object?>? codec})` — wire type is
  `object`. With `codec`, the generator encodes the typed Dart return value in
  `execute` via `A2uiFunctionCodecContext(key: 'return', ...)`. Without a codec,
  the return value must already be a JSON-native `Map<String, Object?>`.

## Recognition contract

The generator recognizes every annotation through the canonical package URI
checker contract — `TypeChecker.fromUrl('package:a2uigen_annotation/src/annotations.dart#X')`
— and every SDK type it matches (`DataContext`, `A2uiGenNode`,
`ComponentApi`, `FunctionImplementation`, `ValidationResult`) through its
canonical `package:a2ui_core/a2ui_core.dart` / `package:a2ui_flutter/...` URIs
(pinned in the generator's `sdk_contract.dart`). An app must import
`package:a2uigen_annotation`; a local re-declaration of these classes is an
error the build reports.

## Usage

```yaml
dependencies:
  a2uigen_annotation: ^0.6.4
  a2ui_core: ^0.12.0
  a2ui_flutter: ^0.8.0

dev_dependencies:
  a2uigen: ^0.6.4
  build_runner: ^2.17.1
```

See the [example app](../a2uigen/example) — its
[README](../a2uigen/example/README.md) is the end-to-end guide — for a
complete catalog, and [`a2uigen`'s README](../a2uigen/README.md) for the
generation pipeline, the codecs, and the
[catalog JSON export](../a2uigen/README.md#generate-catalog-json).

## License

MIT — see [LICENSE](LICENSE).
