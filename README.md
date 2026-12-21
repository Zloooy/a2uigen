# A2UI Experiment

A2UI code generation in Flutter, organized as a monorepo of publishable
packages under [`packages/`](packages), in the style of
[`freezed`](https://github.com/rrousselGit/freezed).

| Package | What it is |
|---|---|
| [`packages/a2uigen_annotation/`](packages/a2uigen_annotation) | **The annotations package.** The `@A2uiGenProps`, `@A2uiGenComponent`, `@A2uiGenFunction`, and `@A2uiGenCatalog` marker surface an app declares, including optional catalog metadata (`title`, `description`, `protocolVersion`). Published. |
| [`packages/a2uigen/`](packages/a2uigen) | **The main package.** A pure Dart `build_runner` code generator that turns an annotated component or function class into its schema, decoder, and adapter base. It also provides a static-analysis CLI to export `@A2uiGenCatalog` definitions as canonical A2UI catalog JSON. This is what gets published. |
| [`packages/a2uigen/example/`](packages/a2uigen/example) | A Flutter app that uses `a2uigen`. It is the main package's usage example, not published — like freezed's, the example lives inside the package it demonstrates. It is the only place that depends on Flutter and `a2ui_flutter`. |

The generator depends on the annotations package the way freezed depends on
`freezed_annotation`: a published version constraint in `pubspec.yaml`, with a
local `path:` `dependency_overrides` in `pubspec_overrides.yaml` so the two
packages develop together in this repository. Neither package depends on
Flutter, so `build_runner` runs without the Flutter SDK.

## Quick start

Pure Dart tests for the generator and annotations:

```sh
cd packages/a2uigen
dart pub get
dart test
```

Flutter-dependent tests live in the example app:

```sh
cd packages/a2uigen/example
flutter pub get
flutter test
```

## Guide and example app

The end-to-end guide — the annotated component class, its named `build`
method, injected services, a writable property, a catalog function, the
catalog definition, and how to run `build_runner` — is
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
