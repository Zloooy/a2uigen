# a2uigen

`build_runner` code generator (0.4.0) that turns an annotated props class into
the schema, its decoder, and the `ComponentImplementation` adapter. The
annotation surface it reads lives in
[`package:a2uigen_annotation`](../a2uigen_annotation); this package re-exports it
from its barrel. It also ships two standalone, static-analysis CLIs: one exports
`@A2uiGenCatalog` definitions as A2UI catalog JSON (see
[Generate catalog JSON](#generate-catalog-json)), the other reads catalog JSON
back and writes the annotated props surface (see
[Catalog JSON back to props](#catalog-json-back-to-props)).

## The model

An `@A2uiGenProps()` class is the **single source of truth** for one component
contract — or, when it is the first positional parameter of an
`@A2uiGenFunction` body, for one catalog function's arguments. Nothing else
describes the contract:

- **the property list** is the class's primary-constructor named parameters;
- **the schema `description`** is the parameter's `///` doc comment —
  `@A2uiGenProp` carries no `description:`;
- **the schema `default`, and the decoder's fallback**, is the parameter's Dart
  default value — `@A2uiGenProp` carries no `defaultValue:`;
- **the wire shape** comes from the codec that resolves for the parameter's Dart
  type (see [Codecs](#codecs)).

```dart
@A2uiGenProps()
abstract class ButtonProps({
  /// The text shown on the button
  @A2uiGenProp()
  @override
  required final String label,

  /// The action to run when the button is pressed
  @A2uiGenProp(action: A2uiAction())
  @override
  final NodeAction? onPress,
}) with _$ButtonProps;
```

A non-nullable optional parameter with no Dart default is a build error: give it
a default.

From that class the generator writes, into the library's `<name>.a2ui.g.dart`
part file:

| Emitted | Example (`ButtonProps`) |
|---|---|
| props mixin (getters, `copyWith`, `==`, `hashCode`) | `mixin _$ButtonProps` |
| concrete props class the user class never writes | `class _ButtonProps` |
| the assembled schema const | `const Map<String, Object?> _buttonSchema` |
| the contract | `final ComponentApi buttonComponentApi` |
| the wire→props decoder | `ButtonProps buttonPropsFrom(ComponentProps raw, ...)` |
| the adapter base the implementation extends | `class $ButtonComponent` |

A catalog definition library additionally gets its component and function
registries and the `CatalogImplementation` composition
(`a2uiTableCatalogComponents`, `a2uiTableCatalogFunctions`,
`tableCatalogFrom`); a props class used as a nested contract or a structural enum
gets a generated codec constant (`tableRowCodec`, `textVariantCodec`).

## Codecs

Every property's schema and its decode/encode conversion belong to an
`A2uiCodec<T>` (`package:a2uigen_annotation`): a const-constructible object with
a static `schema` map, `decode`, `encode`, and an optional `fallback`. The
generator reads `schema` and assembles the component or args schema from those
static parts — nothing computes a wire format at runtime.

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
2. the props/args class — `@A2uiGenProps(codecs: <A2uiCodec<Object?>>[...])`
3. the catalog — `@A2uiGenCatalog(codecs: <A2uiCodec<Object?>>[...])`

Structural enums and nested `@A2uiGenProps` classes need no registration: the
generator emits a codec for them, named `<lowerCamelTypeName>Codec`. Role
carriers (`action`, `call`, `child`, `children`) are not codecs and combining one
with `codec:` is a build error. A codec argument must be a const expression that
resolves at the top level of the host library — the generator repeats its source
text verbatim in the part file. Two codecs for the same type in one level, and a
type that no codec resolves for, are build errors; so is one props class that
resolves a type to different codecs in two catalogs.

Decoding runs through the codec. When a required non-nullable field decodes to
nothing, the fallback chain is the field's **Dart default**, then a
**user-provided codec's `fallback`**, then the shipped per-kind fallback; a
field with none of those is a build error naming it. A nullable or optional
field simply stays `null` (a present empty list stays an empty list).

Write-back does the same in reverse: an `onWrite<Pascal>` closure **encodes
through the field's codec** before setting the data path, and an
`A2uiDataError` the write raises is caught and dispatched on the surface as an
`A2uiRendererError` carrying the same code, message, and path — so a rejected
write surfaces as a renderer error instead of an exception in the widget.

## Schema traits

The catalog exporter merges raw JSON Schema keys onto the document it writes:
`@A2uiGenCatalog(traits:)` at the top level (a `$defs` entry merges by name) and
`@A2uiGenFunction(traits:)` into that function's document. A key or definition
that collides with what the generator already writes is a build error. The one
structured exception is the `allOf` convention: when `traits` carries `allOf`, the
assembled `type`/`properties`/`required` move into a trailing object member and
the remaining trait keys merge at the top level — which is also how
`props_from_schema` keeps an authored `allOf` mixin when it writes props classes
back.

To constrain a **property's** schema today, register a codec:
`A2uiConstrainedCodec(string, {'minItems': 1})` shallow-merges its traits over the
inner codec's schema. `@A2uiGenProps(traits:)` is accepted on the annotation
surface but no pipeline stage reads it yet, so it changes neither the generated
Dart schema nor the exported document.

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
| `lib/src/` | Generator, props/annotation readers, classifier, codec registry, schema assembler and validator, code emitters, the pinned `sdk_contract.dart`, the catalog JSON exporter, and `schema_to_props/` — private, not published |
| `bin/` | Standalone CLIs: `generate_catalog_json.dart` and `props_from_schema.dart` |
| `example/` | The Flutter app that uses this package — its usage example and the [end-to-end guide](example/README.md) |
| `test/` | Golden and behaviour tests, incl. `sdk_contract_test.dart` |

## SDK compatibility

The emitted shapes and the annotation field types are pinned to
`package:a2ui_core` `^0.11.0` (with `a2ui_flutter` `^0.7.0`, and `a2ui_cli`
`^0.7.0` for the catalog analyzer the reverse pipeline uses):
`lib/src/sdk_contract.dart` records the SDK surface the generator depends on and
`test/sdk_contract_test.dart` asserts it against the resolved a2ui_core, so an
SDK bump fails loudly instead of silently skewing the output.

## Regenerating

From the app root:

```sh
dart run build_runner build --delete-conflicting-outputs
```

Generated `*.a2ui.g.dart` part files are committed; regeneration is only
needed when an annotated props class or contract changes.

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
writes the annotated props surface, so an existing catalog can become the Dart
source of truth instead of being hand-transcribed.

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
  implementation classes are never overwritten.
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

The renderer always hands a component builder four positional arguments, so the
generated adapter's builder must match the hand-written one exactly. What the
contract decides is whether the hand-written builder takes a
`ChildWidgetBuilder` at all:

| Contract | Builder |
|---|---|
| a `child`/`children` carrier on a prop | takes `buildChild`; the decoder puts the nodes in the props record |
| `allowedChildren: [...]` (non-empty) | takes `buildChild` |
| `allowAnyChild: true` | takes `buildChild` |
| no child prop and `allowedChildren` omitted (or `[]`) | takes three parameters; the adapter's builder drops the fourth argument |

So a leaf component (a `Table`, say) simply omits `allowedChildren`; the
explicit opt-in for "any child without declaring a child prop" is
`allowAnyChild: true` on `@A2uiGenComponent`. The generator checks the
annotated builder's arity against the contract and fails the build with the
shape it expected.
