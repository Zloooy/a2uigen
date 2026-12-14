# a2uigen_annotation

The annotation surface for [`a2uigen`](../a2uigen), published as
its own package so an app depends on annotations only — never on the
generator, `build_runner`, or the analyzer at runtime.

Annotate a props class and its implementation classes; `a2uigen`'s
`build_runner` builder reads these markers and emits the JSON schema, the
map→props decoder, and the catalog registries. The same markers feed
`a2uigen`'s standalone catalog JSON exporter, which reads them by static
analysis and needs no build step.

```dart
import 'package:flutter/material.dart';

import 'package:a2uigen_annotation/a2uigen_annotation.dart';

@A2uiGenProps()
abstract class ButtonProps({
  /// The text shown on the button
  @A2uiGenProp()
  @override
  required final String label,
}) with _$ButtonProps;

@A2uiGenComponent('Button')
class ButtonComponent extends $ButtonComponent {
  ButtonComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    ButtonProps props,
  ) => OutlinedButton(onPressed: null, child: Text(props.label));
}
```

A props class is an `abstract class` whose primary-constructor named
parameters are the properties, mixed in with the generated `_$<ClassName>`.
The generated concrete implementation comes from the mixin; you never write
it. `_$ButtonProps` and `$ButtonComponent` are emitted into the generated part,
so the library that declares them needs a
`part '<file_name>.a2ui.g.dart';` directive (see
[`a2uigen`](../a2uigen/README.md#regenerating) for the build step).

## The annotations

| Annotation | Goes on | Carries |
|---|---|---|
| [`@A2uiGenProps`](lib/src/annotations.dart) | props/args class | `traits`, `codecs` |
| [`@A2uiGenComponent`](lib/src/annotations.dart) | implementation class | contract `name`, `description`, `allowedParents`, `allowedChildren`, `allowAnyChild`, `validate` |
| [`@A2uiGenFunction`](lib/src/annotations.dart) | function implementation class | `name`, `returnType`, `description`, `allowedCallers`, `requiresUserActivation`, `traits` |
| [`@A2uiGenCatalog`](lib/src/annotations.dart) | catalog definition class | `id`, `preamble` *or* `instructions`, `components`, `functions`, `title`, `description`, `protocolVersion`, `traits`, `codecs` |
| [`@A2uiGenProp`](lib/src/annotations.dart) | props constructor parameter | `required`, `validate`, `codec`, plus at most one role carrier (`action`, `call`, `writable`, `child`, `children`) |

Descriptions and defaults are **not** annotation arguments (D18): the
parameter's `///` doc comment is the schema `description`, and its Dart default
value is the schema `default` and the decoder's fallback. A non-nullable
optional parameter with no Dart default is a build error.

A property's role is one nested const carrier on `@A2uiGenProp` — never a
second annotation on the parameter:

| Carrier | Property |
|---|---|
| `action: A2uiAction(contract:, oneOf:)` | runs an action (e.g. a button's `onPress`) |
| `call: A2uiCall(calls:, contract:, oneOf:)` | carries a whitelisted function call |
| `writable: A2uiWritable()` | two-way-bound property (getter, setter, `canWrite<Pascal>` from the mixin) |
| `child: A2uiChild()` | a single child component |
| `children: A2uiChildList(minItems:)` | a list of child components |

At most one carrier per `@A2uiGenProp`; declaring two is a build error that
names the parameter and both keys. `oneOf` belongs only to the carrier whose
branch it constrains (`A2uiAction`, `A2uiCall`); on a plain prop it is a build
error, and so is a carrier combined with `codec:` — role carriers are not
codecs. The carriers hold `A2uiGenRef` refs (`A2uiGenRef.dataBinding` /
`.functionCall` / `.def(...)`) and raw schema maps where a branch is
constrained by `$ref`.

`@A2uiGenComponent`'s `allowedChildren` decides composition: omitting it on a
component with no child property makes it a leaf (its `build` takes three
positional parameters); a non-empty list names the components it may contain;
`allowAnyChild: true` is the explicit opt-in for "any child without declaring
a child prop".

`A2uiReturnType` and `AllowedCallers` are `a2ui_core` types
(`package:a2ui_core/a2ui_core.dart`), not re-declared here.

### Removed in 0.4.0

The props class — its parameter types, doc comments, and Dart defaults — is the
source of truth, so the schema-metadata keys that duplicated it are gone:

- `@A2uiGenProp`: `defaultValue`, `description`, `minimum`, `minItems`,
  `format`, `type` (`A2uiChildList.minItems` remains for child lists, and a
  codec schema carries its own constraints);
- `@A2uiGenProps.anyOf` — constrain a property's shape with a codec instead
  (`A2uiExactCodec`, `A2uiConstrainedCodec`);
- the `A2uiGenScalar` and `A2uiGenFormat` enums.

Declaring a removed key is a compile error on the annotation, not a migration
diagnostic: there is no removed-marker check to fall back on.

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
field's type wins:

1. field — `@A2uiGenProp(codec: A2uiConstrainedCodec(stringList, {'minItems': 1}))`
2. props/args class — `@A2uiGenProps(codecs: <A2uiCodec<Object?>>[...])`
3. catalog — `@A2uiGenCatalog(codecs: <A2uiCodec<Object?>>[...])`

Below them the generator resolves a shipped codec by Dart type, and emits a
generated codec constant (`<lowerCamelTypeName>Codec`) for a structural enum or
a nested `@A2uiGenProps` class. A codec argument must be a const expression
resolvable at the top level of the host library — its source text is repeated
verbatim in the generated part. Two codecs for the same type in one level, or a
type no codec resolves for, are build errors.

Codecs also drive write-back: a `writable:` field's setter encodes through the
field's codec before writing the data path.

## Traits

`traits:` is a raw JSON Schema map the **catalog exporter** merges onto the
document it writes: `@A2uiGenCatalog(traits:)` at the top level (a `$defs` entry
merges by name) and `@A2uiGenFunction(traits:)` into that function's document. A
key or definition that collides with what the generator already writes is a build
error; `allOf` is the supported exception — the assembled structural keys move
into a trailing object member.

To constrain a *property*, register a codec instead:
`A2uiConstrainedCodec(inner, traits)` shallow-merges its traits over the inner
codec's schema, and `A2uiExactCodec` replaces the schema outright.
`@A2uiGenProps(traits:)` is accepted on the annotation (and written by
`props_from_schema` when a catalog document carries an `allOf` mixin), but no
pipeline stage reads it yet — it does not change the generated schema.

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

## Recognition contract

The generator recognizes every annotation through the canonical package URI
checker contract — `TypeChecker.fromUrl('package:a2uigen_annotation/src/annotations.dart#X')`
— and every SDK type it matches (`DataContext`, `A2uiGenNodeRef`,
`A2uiGenActionRef`, `ComponentApi`, `FunctionImplementation`,
`ValidationResult`) through its canonical
`package:a2ui_core/a2ui_core.dart` URI (pinned in the generator's
`sdk_contract.dart`). An app must import `package:a2uigen_annotation`; a local
re-declaration of these classes is an error the build reports. The reader folds
`A2uiGenRef` (`_ref`) and the `a2ui_core` enum values off the analyzer's
`DartObject` field by field.

## Usage

```yaml
dependencies:
  a2uigen_annotation: ^0.4.0
  a2ui_core: ^0.11.0
  a2ui_flutter: ^0.7.0

dev_dependencies:
  a2uigen: ^0.4.0
  build_runner: ^2.17.1
```

See the [example app](../a2uigen/example) — its
[README](../a2uigen/example/README.md) is the end-to-end guide — for a
complete catalog, and [`a2uigen`'s README](../a2uigen/README.md) for the
generation pipeline, the codecs, and the
[catalog JSON export](../a2uigen/README.md#generate-catalog-json).

## License

MIT — see [LICENSE](LICENSE).
