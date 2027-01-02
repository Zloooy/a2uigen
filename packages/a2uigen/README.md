# a2uigen

`build_runner` code generator that turns an annotated component or
function class into its schema, decoder, and adapter base. The annotation
surface it reads lives in [`package:a2uigen_annotation`](../a2uigen_annotation);
this package re-exports it from its barrel. It also ships two standalone,
static-analysis CLIs: one exports `@A2uiGenCatalog` definitions as A2UI catalog
JSON (see [Generate catalog JSON](#generate-catalog-json)), the other reads
catalog JSON back and writes the annotated props surface (see
[Catalog JSON back to props](#catalog-json-back-to-props)).

## The model

The annotated class is the **single source of truth** for one contract. There
are no top-level Props/Args carrier classes: the component class declares a
named `build({...})` method and the function class a named `call({...})` method,
and their named parameters are the contract. Nothing else describes it:

- **the parameter list** is the method's named parameters — positional
  parameters are rejected;
- **requiredness** comes only from the Dart `required` modifier — there is no
  `A2uiGenProp.required`;
- **the schema `description`** is the parameter's `///` doc comment —
  `@A2uiGenProp` carries no `description:`;
- **the schema `default`, and the decoder's fallback**, is the parameter's Dart
  default value — `@A2uiGenProp` carries no `defaultValue:`;
- **the wire shape** comes from the codec that resolves for the parameter's Dart
  type (see [Codecs](#codecs)).

A component is an annotated class extending the generated base, with a named
`build`: 

```dart
@A2uiGenComponent('Button')
class ButtonComponent extends $ButtonComponent {
  ButtonComponent();
  static const ComponentSpec spec = $ButtonComponent.spec;

  static Widget build({
    required String label,
    @A2uiGenProp.action() required NodeAction? onPress,
    required A2uiWritable<String> value,
    required BuildContext context,
  }) {
    // ...
  }
}
```

A function is an annotated class extending the generated base, with a named
`call`:

```dart
@A2uiGenFunction('formatPrice')
class FormatPriceFunction extends $FormatPriceFunction {
  FormatPriceFunction();
  static const FunctionSpec spec = $FormatPriceFunction.spec;

  static String call({
    @A2uiGenProp(codec: MoneyCodec()) required Money amount,
    required DataContext dataContext,
  }) {
    // ...
  }
}
```

Declare `returnType:` with `A2uiFunctionReturn` when you want an explicit wire
contract (`.string()`, `.number()`, `.boolean()`, `.array()`, `.any()`,
`.void_()`, `.validationResult()`, `.object(...)`); omit it to infer from the
Dart return type. `A2uiFunctionReturn.object(codec: ...)` makes the generator
encode a typed DTO return value in `execute`; `object()` without a codec accepts
only a JSON-native `Map<String, Object?>` return. `A2uiFunctionReturn.array(codec: ...)`
makes the generator encode every ITEM of a typed `List<T>` return through the
codec (the codec's `T` is the item type, never the whole list); `array()`
without a codec accepts only a JSON-native list return.

### Injected services

Services are injected by declared type, and only when used: `BuildContext` and
`A2uiGenNode` for components; `DataContext` for functions. An undeclared service
consumes no slot — the generated decoder simply does not pass it. Declaring a
service you do not use is not an error; it just costs a parameter.

### Writable properties

`A2uiWritable<T>` is the only writable declaration — a generic runtime binding,
not an annotation carrier. `A2uiWritable<T?>` means a writable nullable value;
`A2uiWritable<T>?` means an optional binding. It exposes `value`, `canWrite`,
and `write(...)` (non-silent: returns `false` when the binding is read-only).
Codec and schema inference uses `T`.

### Nested models

Nested `@A2uiGenProps` models are still allowed for reusable nested object/value
models — they are read through their primary constructor and get a generated
codec. They are not the component/function contract anchor.

### `A2uiGenProp` constructors

| Constructor | Use |
|---|---|
| `A2uiGenProp({validate, codec})` | An ordinary property that needs only an explicit codec or validation setting. Ordinary props need no annotation at all. |
| `A2uiGenProp.action({validate, codec, contract, variants})` | An action property (e.g. a button's `onPress`). |
| `A2uiGenProp.call({validate, codec, contract, variants})` | A call/value property carrying whitelisted function calls. |
| `A2uiGenProp.child({validate, codec})` | A single-child property. |
| `A2uiGenProp.children({validate, codec, minItems})` | A child-list property. |

There is no `.writable`, no `calls`, and no raw `oneOf` on `@A2uiGenProp`:
writability is declared by the `A2uiWritable<T>` type, the call whitelist by
`variants:` holding `A2uiSchema.functionCall(spec)` nodes, and schema alternatives
by `variants:`.

From the annotated class the generator writes, into the library's
`<name>.a2ui.g.dart` part file:

| Emitted | Example (`ButtonComponent`) |
|---|---|
| the assembled schema const | `const Map<String, Object?> _buttonSchema` |
| the contract | `final ComponentApi buttonComponentApi` |
| the wire→props decoder | `ButtonProps buttonPropsFrom(ComponentProps raw, ...)` |
| the adapter base the implementation extends | `class $ButtonComponent` |

A catalog definition library additionally gets its component and function
registries and the `CatalogImplementation` composition
(`a2uiTableCatalogComponents`, `a2uiTableCatalogFunctions`,
`tableCatalogFrom`); a nested `@A2uiGenProps` model or a structural enum gets a
generated codec constant (`tableRowCodec`, `textVariantCodec`).

## Codecs

Every property's schema and its decode/encode conversion belong to an
`A2uiCodec<T>` (`package:a2uigen_annotation`): a const-constructible object with
a static `schema` map, `decode`, `encode`, and an optional `fallback`. Custom
codecs are still supported — they are typed to the underlying `T` and unwrap
`A2uiWritable<T>` first. The generator reads `schema` and assembles the
component or function schema from those static parts — nothing computes a wire
format at runtime.

The shipped codec constants cover the common shapes: `string`, `boolean`,
`integer`, `number`, `stringList`, `numberList`, `booleanList`, `dynamicValue`,
`any`, and the plain-scalar carriers `plainString`, `plainNumber`,
`plainBoolean`. Three wrappers adjust a shipped codec without writing one:

| Wrapper | Effect |
|---|---|
| `A2uiExactCodec(inner.schema, inner)` | uses the given schema map verbatim |
| `A2uiConstrainedCodec(inner, traits)` | shallow-merges `traits` over `inner`'s schema |
| `A2uiRawCodec(schema)` | leaf for `Object?`; decode/encode pass the value through |

A codec can be registered at three levels; the **narrowest one that matches the
field's type wins**, with the shipped/generated default underneath:

1. the field — `@A2uiGenProp(codec: A2uiConstrainedCodec(stringList, {'minItems': 1}))`
2. the component/function declaration — `@A2uiGenComponent(codecs: ...)` /
   `@A2uiGenFunction(codecs: ...)`
3. the catalog — `@A2uiGenCatalog(codecs: <A2uiCodec<Object?>>[...])`

Structural enums and nested `@A2uiGenProps` models need no registration: the
generator emits a codec for them, named `<lowerCamelTypeName>Codec`. Role
carriers (`action`, `child`, `children`) are not codecs and combining one with
`codec:` is a build error. A `call` carrier may declare `codec:` to decode the
whitelisted function's encoded return value into the prop's Dart type; without a
codec the call value keeps its previous decode behavior. A codec argument must be
a const expression that resolves at the top level of the host library — the
generator repeats its source text verbatim in the part file. Two codecs for the
same type in one level, and a type that no codec resolves for, are build errors;
so is one declaration that resolves a type to different codecs in two catalogs.

Decoding runs through the codec. When a required non-nullable field decodes to
nothing, the fallback depends on how the value is decoded:

- a **user-provided codec** that owns the whole property type uses the field's
  explicit **Dart default** when one is present; otherwise the generated decoder
  throws `FormatException('<Owner>.<field>: missing required value')`. The
  codec's `fallback` is not used as a required-value guarantee, and no shipped
  per-kind default is invented.
- for other required non-nullable fields, the fallback chain is the field's
  **Dart default**, then the shipped per-kind fallback; a field with neither is
  a build error naming it.

A nullable or optional field simply stays `null` (a present empty list stays an
empty list).

Write-back does the same in reverse: an `onWrite<Pascal>` closure **encodes
through the field's codec** before setting the data path, and an
`A2uiDataError` the write raises is caught and dispatched on the surface as an
`A2uiRendererError` carrying the same code, message, and path — so a rejected
write surfaces as a renderer error instead of an exception in the widget.

## Schema traits

The catalog exporter merges raw JSON Schema keys onto the document it writes:
`@A2uiGenCatalog(traits:)` at the top level (a `$defs` entry merges by name),
`@A2uiGenComponent(traits:)` into that component's schema, and
`@A2uiGenFunction(traits:)` into that function's document. A key or definition
that collides with what the generator already writes is a build error. The one
structured exception is the `allOf` convention: when `traits` carries `allOf`, the
assembled `type`/`properties`/`required` move into a trailing object member and
the remaining trait keys merge at the top level — which is also how
`props_from_schema` keeps an authored `allOf` mixin when it writes the annotated
classes back.

To constrain a **property's** schema today, register a codec:
`A2uiConstrainedCodec(string, {'minItems': 1})` shallow-merges its traits over the
inner codec's schema. For schema alternatives on action/call properties, use
`variants:` (see [Schema alternatives](#schema-alternatives)).

## Schema alternatives (`variants`)

`A2uiGenProp.variants` is `List<A2uiSchema>?` — it describes **wire schemas**,
not Dart types:

- `null` means the normal schema for that role;
- a non-empty list means emit a JSON Schema `oneOf` over those alternatives;
- an empty list is a generation error.

The call whitelist is expressed as `A2uiSchema.functionCall(spec)` nodes in
`variants`:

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

### `A2uiSchema` constructors

| Constructor | Effect |
|---|---|
| `A2uiSchema.ref(A2uiGenRef)` | A `$ref` node pointing at a published def. |
| `A2uiSchema.functionCall(FunctionSpec)` | A function-call branch described by `spec`. |
| `A2uiSchema.raw(Map<String, Object?>)` | An arbitrary JSON Schema map preserved verbatim. |
| `A2uiSchema.oneOf(List<A2uiSchema>)` | Accepts any of the alternatives. |
| `A2uiSchema.allOf(List<A2uiSchema>)` | Requires all of the alternatives. |
| `A2uiSchema.anyOf(List<A2uiSchema>)` | Accepts any of the alternatives (`anyOf`). |

### Raw schemas

`A2uiSchema.raw` is the explicit escape hatch for unknown JSON Schema keywords or
dialects the typed constructors do not cover. Raw schemas have a **narrower
static guarantee**: the generator preserves the map verbatim but does not validate
its structure against the A2UI schema model, so a malformed raw map fails at
runtime rather than at build time. Prefer the typed constructors when they cover
your shape.

## Catalog instructions

`@A2uiGenCatalog` takes **either** `preamble:` **or** `instructions:`, never
both (a build error):

- `preamble:` — short human-written text (persona, tone, prohibitions). The
  generator assembles the full instruction text from it: preamble, a protocol
  fragment, then one block per registered component and function read off their
  contracts.
- `instructions:` — the exact catalog instructions text, used verbatim.

## Layout

| Path | Purpose |
|---|---|
| `lib/a2uigen.dart` | The published barrel: `a2uiPropsBuilder` plus the `package:a2uigen_annotation` re-export, nothing else |
| `lib/builder.dart` | `Builder` factory named in `build.yaml` — the single `a2ui_props` builder, a `PartBuilder` writing `*.a2ui.g.dart` |
| `lib/src/` | Generator, annotation readers, classifier, codec registry, schema assembler and validator, code emitters, the pinned `sdk_contract.dart`, the catalog JSON exporter, and `schema_to_props/` — private, not published |
| `bin/` | Standalone CLIs: `generate_catalog_json.dart` and `props_from_schema.dart` |
| `example/` | The Flutter app that uses this package — its usage example and the [end-to-end guide](example/README.md) |
| `test/` | Pure Dart golden and behaviour tests (`package:test`), incl. `sdk_contract_test.dart` |
| `example/test/` | Tests that need Flutter or `a2ui_flutter` (`codec_decode_test.dart`, widget and app tests) |

## Tests

```sh
dart test
```

The suites run under `dart test` with no Flutter SDK. The analyzer harness
(`test/support/analyzer_harness.dart`) locates the Dart SDK from the running
executable. The golden tests read the example app's sources through its
`package_config`, so the example's `pub get` must have run first. A test that
imports `a2ui_flutter` or `package:flutter` belongs in `example/test/`.

## SDK compatibility

The emitted shapes and the annotation field types are pinned to
`package:a2ui_core` `^0.12.0` (and `a2ui_cli` `^0.8.0` for the catalog analyzer
the reverse pipeline uses). `a2ui_flutter` is not a dependency of this package;
the example app depends on it.
`lib/src/sdk_contract.dart` records the SDK surface the generator depends on and
`test/sdk_contract_test.dart` asserts it against the resolved a2ui_core, so an
SDK bump fails loudly instead of silently skewing the output.

## Regenerating

From the app root:

```sh
dart run build_runner build --delete-conflicting-outputs
```

Generated `*.a2ui.g.dart` part files are committed; regeneration is only
needed when an annotated component/function class or a nested model changes.

## Generate catalog JSON

Besides the `build_runner` builder, the package ships a standalone CLI that
exports every `@A2uiGenCatalog` definition in a project as an A2UI catalog JSON
document:

```sh
dart run a2uigen:generate_catalog_json <project-directory> <output-directory> [options]
```

From the repository root, the smoke run over the example app is:

```sh
dart run a2uigen:generate_catalog_json packages/a2uigen/example /tmp/a2ui_catalog_json
```

The project directory must have a resolved `.dart_tool/package_config.json`
(run `dart pub get` / `flutter pub get` first). The output directory is created
if missing.

| Option | Effect |
|---|---|
| `--catalog <name>` | Export only catalogs whose definition class name or catalog id matches. Repeatable; a selector that matches nothing is an error. |
| `--pretty` / `--no-pretty` | Pretty-print the JSON (default: pretty). |
| `--stdout` | Print the generated JSON paths to stdout (diagnostic, default: on). Files are written either way. |
| `--check [file]` | Compare the exported document, in canonical form, with the file(s) already at its output path (or with `[file]` for a single catalog) and exit 1 on any difference. Writes nothing. |
| `--title <text>` | Override the exported `title` for the catalogs selected in this run. |
| `--description <text>` | Override the exported `description` for the catalogs selected in this run. |
| `--protocol-version <ver>` | Override the exported `protocolVersion` (semver string such as `1.0`) for the catalogs selected in this run. |
| `--help`, `-h` | Show the usage. The usage itself goes to stderr and exits 0. |

Behaviour:

- One JSON file per selected catalog, named after the snake_case definition
  class name (`TableCatalogDefinition` → `table_catalog_definition.json`). On a
  name collision the catalog id is appended as a sanitized suffix and a warning
  goes to stderr.
- The document is the canonical A2UI catalog JSON exactly as `a2ui_core`'s
  `Catalog.toJson()` emits it — ids, component and function contracts, schema
  refs and `$defs`, and metadata — so `Catalog.fromJson(...)` accepts it and
  re-serializes it unchanged.
- `--help` and invalid arguments print the usage (through stderr, the
  `props_from_schema` CLI convention); errors go to stderr with a non-zero exit
  code (64 for usage errors, 1 for export or `--check` failures). All documents
  are built before any file is written, so a failing catalog leaves no partial
  output on disk.

### Metadata expectations

Catalog metadata comes from the annotation and nothing else — there is no
definition-class getter fallback:

1. the `@A2uiGenCatalog(title:, description:, protocolVersion:)` arguments — the
   primary source (`protocolVersion` is a semver string such as `'1.0'`, mapped
   to `A2uiProtocolVersion` by the exporter);
2. the `--title` / `--description` / `--protocol-version` flags override those,
   for the catalogs selected in that run only.

A catalog that declares none of the three exports without those keys at all; an
undeclared `protocolVersion` is the one exception — it exports as `1.0`.

The tool is **static analysis based and not a build_runner builder**: it
resolves the project with an `AnalysisContextCollection` over the on-disk
package config and reads the annotations from the element model, going through
the same catalog resolver the builder uses (`PropsGenerator.resolveCatalog`) so
the exported contracts match the generated Dart. It runs on its own, with no
`build.yaml` and no build step, and it does not emit any Dart code. The library
API behind it is `lib/src/catalog_json_export.dart` (`generateCatalogJson`,
`CatalogJsonExportResult`, `CatalogJsonExportEntry`, plus
`canonicalizeCatalogJson` / `catalogJsonEquals` for the canonical comparison);
like the rest of `lib/src/` it is not part of the published barrel.

## Catalog JSON back to props

The reverse of the export: a CLI that reads A2UI catalog JSON documents and
writes the annotated component/function classes plus their nested models, so an
existing catalog can become the Dart source of truth instead of being
hand-transcribed.

```sh
dart run a2uigen:props_from_schema --catalog <file.json> [--catalog <file.json> ...] --out <dir> [--check]
```

| Option | Effect |
|---|---|
| `--catalog <file.json>` | Read this catalog document. Required; repeatable. |
| `--out <dir>` | Directory to write into. Required; created as needed. |
| `--check` | Regenerate in memory, compare with the files on disk, print the differences and exit 1. Writes nothing. |

Behaviour:

- Per catalog it writes one props file per component
  (`<snake_component>_props.dart`), one args file per function
  (`<snake_function>_args.dart`), and one catalog definition file
  (`<snake_catalog>_catalog_definition.dart`), plus component and function
  scaffolds. **Scaffolds are only created when absent** — hand-written
  implementation classes are never overwritten. The scaffolds use the new
  named-method shape: a `static Widget build({...})` / `static <T> call({...})`
  with injected services, extending the generated `$<Name>` base.
- Schema `description` becomes a `///` doc comment and schema `default` becomes
  the parameter's Dart default value — the two directions agree on where those
  live.
- A property whose authored schema matches a shipped codec's schema is emitted as
  a plain typed field. When the authored schema differs, the emitter keeps it
  faithful by wrapping the typed codec in an `A2uiExactCodec`; a shape no shipped
  codec covers is left as `Object?` with an `A2uiRawCodec`. Typing comes from
  `CatalogAnalyzer` (`package:a2ui_cli`).
- Every run prints a coverage report:
  `Coverage: N properties (shipped codec: X, exact codec with typed inner: Y, left as Object?: Z)`.
- Exit codes follow the same convention: 64 for usage errors, 66 for an
  unreadable or unparsable catalog, 1 for `--check` differences.

## Children

What the contract decides is whether the hand-written `build` method takes a
`ChildWidgetBuilder` parameter at all:

| Contract | Builder |
|---|---|
| a `child`/`children` role on a prop | takes `buildChild`; the decoder puts the nodes in the named parameters |
| `allowedChildren: [...]` (non-empty) | takes `buildChild` |
| `allowAnyChild: true` | takes `buildChild` |
| no child role and `allowedChildren` omitted (or `[]`) | takes no `buildChild`; the adapter's builder drops the argument |

So a leaf component (a `Table`, say) simply omits `allowedChildren`; the
explicit opt-in for "any child without declaring a child prop" is
`allowAnyChild: true` on `@A2uiGenComponent`. The generator checks the
annotated builder's shape against the contract and fails the build with the
shape it expected.
