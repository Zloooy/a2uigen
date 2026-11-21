# a2uigen

`build_runner` code generator that generates the A2UI component binding from a
schema. The annotation surface it reads lives in
[`package:a2uigen_annotation`](../a2uigen_annotation); this package re-exports it
from its barrel. It also ships a standalone, static-analysis CLI that exports
`@A2uiGenCatalog` definitions as A2UI catalog JSON — see
[Generate catalog JSON](#generate-catalog-json). Scaffold only — the staged
delivery is tracked by the project manager.

## Layout

| Path | Stage | Purpose |
|---|---|---|
| `lib/a2uigen.dart` | — | The published barrel: `a2uiPropsBuilder` plus the `package:a2uigen_annotation` re-export, nothing else |
| `lib/builder.dart` | 1 | `Builder` factory named in `build.yaml` — the single `a2ui_props` builder, a `PartBuilder` writing `*.a2ui.g.dart` |
| `lib/src/` | 1-5 | Generator, readers, classifier, validators, schema/code emitters, the pinned `sdk_contract.dart`, and the catalog JSON exporter — private, not published |
| `bin/` | — | Standalone CLIs: `generate_catalog_json.dart` (see [Generate catalog JSON](#generate-catalog-json)) and `props_from_schema.dart` |
| `example/` | — | The Flutter app that uses this package (its usage example) |
| `test/` | 1+ | Golden and behaviour tests, incl. `sdk_contract_test.dart` |

## SDK compatibility

The emitted shapes and the annotation field types are pinned to
`package:a2ui_core` 0.9.0: `lib/src/sdk_contract.dart` records the SDK surface
the generator depends on and `test/sdk_contract_test.dart` asserts it against
a2ui_core 0.9.0, so an SDK bump fails loudly instead of silently skewing the
output.

## Regenerating

From the app root:

```sh
fvm dart run build_runner build --delete-conflicting-outputs
```

Generated `*.g.dart` files are committed; regeneration is only needed when a
`ComponentApi` schema changes.

## Generate catalog JSON

Besides the `build_runner` builder, the package ships a standalone CLI that
exports every `@A2uiGenCatalog` definition in a project as an A2UI catalog JSON
document:

```sh
dart run a2uigen:generate_catalog_json <project-directory> <output-directory> [options]
```

From the repository root, the smoke run over the example app is:

```sh
fvm dart run a2uigen:generate_catalog_json packages/a2uigen/example /tmp/a2ui_catalog_json
```

The project directory must have a resolved `.dart_tool/package_config.json`
(run `dart pub get` / `flutter pub get` first). The output directory is created
if missing.

| Option | Effect |
|---|---|
| `--catalog <name>` | Export only catalogs whose definition class name or catalog id matches. Repeatable; a selector that matches nothing is an error. |
| `--pretty` / `--no-pretty` | Pretty-print the JSON (default: pretty). |
| `--stdout` | Print the generated JSON paths to stdout (diagnostic, default: on). Files are written either way. |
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
  code (64 for usage errors, 1 for export failures). All documents are built
  before any file is written, so a failing catalog leaves no partial output on
  disk.

### Metadata expectations

`title`, `description`, and `protocolVersion` are read per field, in this
order:

1. the `@A2uiGenCatalog(title:, description:, protocolVersion:)` arguments — the
   primary source (`protocolVersion` is a semver string such as `'1.0'`);
2. otherwise, expression-bodied literal getters on the definition class
   (`String get title => 'Table catalog';`,
   `A2uiProtocolVersion get protocolVersion => A2uiProtocolVersion.v1_0;`),
   folded from the declaration AST / element model — user code is never
   executed, and non-literal getters are not guessed;
3. the `--title` / `--description` / `--protocol-version` flags override both,
   for the catalogs selected in that run only.

A catalog that declares none of the three exports without those keys at all; an
undeclared `protocolVersion` is the one exception — it exports as `1.0`.

The tool is **static analysis based and not a build_runner builder**: it
resolves the project with an `AnalysisContextCollection` over the on-disk
package config and reads the annotations and literal getters from the element
model. It runs on its own, with no `build.yaml` and no build step, and it does
not emit any Dart code. The library API behind it is
`lib/src/catalog_json_export.dart` (`generateCatalogJson`,
`CatalogJsonExportResult`, `CatalogJsonExportEntry`); like the rest of
`lib/src/` it is not part of the published barrel.

## Children

The renderer always hands a component builder four positional arguments, so the
generated adapter's builder must match the hand-written one exactly. What the
contract decides is whether the hand-written builder takes a
`ChildWidgetBuilder` at all:

| Contract | Builder |
|---|---|
| a `Child`/`ChildList` property | takes `buildChild`; the decoder puts the nodes in the props record |
| `allowedChildren` null (unconstrained) or non-empty | takes `buildChild` |
| no child property and `allowedChildren: []` | takes three parameters; the adapter's builder drops the fourth argument |

So a leaf component (a `Table`, say) declares `allowedChildren: const []` on its
`ComponentApi`; omitting it means "any child is allowed", not "no children".
The generator checks the annotated builder's arity against the schema and fails
the build with the shape it expected.
