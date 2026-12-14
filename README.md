# A2UI Experiment

A2UI code generation in Flutter, organized as a monorepo of publishable
packages under [`packages/`](packages), in the style of
[`freezed`](https://github.com/rrousselGit/freezed).

| Package | What it is |
|---|---|
| [`packages/a2uigen_annotation/`](packages/a2uigen_annotation) | **The annotations package.** The `@A2uiGenProps`, `@A2uiGenComponent`, `@A2uiGenFunction`, and `@A2uiGenCatalog` marker surface an app declares, including optional catalog metadata (`title`, `description`, `protocolVersion`). Published. |
| [`packages/a2uigen/`](packages/a2uigen) | **The main package.** A `build_runner` code generator that turns annotated A2UI components into typed props records, their decoders, and the `ComponentImplementation` adapters. It also provides a static-analysis CLI to export `@A2uiGenCatalog` definitions as canonical A2UI catalog JSON. This is what gets published. |
| [`packages/a2uigen/example/`](packages/a2uigen/example) | A Flutter app that uses `a2uigen`. It is the main package's usage example, not published — like freezed's, the example lives inside the package it demonstrates. |

The generator depends on the annotations package the way freezed depends on
`freezed_annotation`: a published version constraint in `pubspec.yaml`, with a
local `path:` `dependency_overrides` in `pubspec_overrides.yaml` so the two
packages develop together in this repository.

## Quick start

```sh
cd packages/a2uigen
flutter pub get
flutter test
```

## Guide and example app

The end-to-end guide — props, a leaf component, a container, a writable
property, a catalog function, the catalog definition, and how to run
`build_runner` — is
[`packages/a2uigen/example/README.md`](packages/a2uigen/example/README.md).

```sh
cd packages/a2uigen/example
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter run
```

The example depends on both packages via local path dependencies and
registers the generator's builder through
`packages/a2uigen/example/build.yaml`.

## License

MIT — see [`packages/a2uigen/LICENSE`](packages/a2uigen/LICENSE).
