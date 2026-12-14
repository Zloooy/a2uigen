# Changelog

All notable changes to `a2uigen_annotation` are documented here.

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
