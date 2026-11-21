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
import 'package:a2uigen_annotation/a2uigen_annotation.dart';

@A2uiGenProps()
abstract class TableProps {
  const factory TableProps({
    @A2uiGenProp(description: 'Column headers') required List<String> columns,
    @A2uiGenProp(defaultValue: false) bool? striped,
    @A2uiGenChild() A2uiGenNodeRef? header,
  }) = _TableProps;
}

@A2uiGenComponent('Table', allowedChildren: [])
class TableComponent extends $TableComponent {
  const TableComponent();

  static Widget build(BuildContext context, A2uiGenNode node, TableProps props) {
    ...
  }
}
```

## The annotations

| Annotation | Goes on | Carries |
|---|---|---|
| [`@A2uiGenProps`](lib/src/annotations.dart) | props/args class | nothing — the marker selects the class for the reader |
| [`@A2uiGenComponent`](lib/src/annotations.dart) | implementation class | contract `name`, `description`, `allowedParents`, `allowedChildren`, `validate` |
| [`@A2uiGenFunction`](lib/src/annotations.dart) | function implementation class | `name`, `returnType`, `description`, `allowedCallers`, `requiresUserActivation` |
| [`@A2uiGenCatalog`](lib/src/annotations.dart) | catalog definition class | `id`, `instructions`, `components`, `functions`, `title`, `description`, `protocolVersion` |
| [`@A2uiGenProp`](lib/src/annotations.dart) | props constructor parameter | `description`, `defaultValue`, `required`, `minimum`, `minItems`, `format`, `oneOf`, `anyOf`, `type`, `validate` |
| [`@A2uiGenWritable`](lib/src/annotations.dart) | props constructor parameter | two-way-bound (`writable`) property |
| [`@A2uiGenChild`](lib/src/annotations.dart) / [`@A2uiGenChildList`](lib/src/annotations.dart) | props constructor parameter | child / children property |
| [`@A2uiGenAction`](lib/src/annotations.dart) | props constructor parameter | action property |

Value types and carriers: `A2uiGenScalar`, `A2uiGenFormat`, `A2uiGenRef`
(`A2uiGenRef.dataBinding` / `A2uiGenRef.functionCall` / `A2uiGenRef.def(...)`),
`ComponentSpec`, `FunctionSpec`. `A2uiReturnType` and `AllowedCallers` are
`a2ui_core` types (`package:a2ui_core/a2ui_core.dart`), not re-declared here.

`@A2uiGenCatalog`'s `title`, `description`, and `protocolVersion` are optional
catalog metadata, exported as the catalog document's `title`, `description`, and
`protocolVersion`. `protocolVersion` is a semver string such as `'1.0'` — kept a
`String` so the annotation stays const; the exporter maps it to
`A2uiProtocolVersion`. The same three are read off expression-bodied literal
getters on the definition class when the annotation omits them; see
[`a2uigen`'s README](../a2uigen/README.md#generate-catalog-json).

## Recognition contract

The generator recognizes every annotation through the canonical package URI
checker contract — `TypeChecker.fromUrl('package:a2uigen_annotation/src/annotations.dart#X')`
— and every SDK type it matches (`DataContext`, `A2uiGenNodeRef`, `A2uiGenActionRef`,
`ComponentApi`, `ValidationResult`) through its canonical
`package:a2ui_core/a2ui_core.dart` URI (pinned in the generator's
`sdk_contract.dart`). An app must import `package:a2uigen_annotation`; a local
re-declaration of these classes is an error the build reports. The reader
folds `A2uiGenRef` (`_ref`) and the `a2ui_core` enum values off the analyzer's
`DartObject` field by field.

## Usage

```yaml
dependencies:
  a2uigen_annotation: ^0.1.0
  a2ui_core: ^0.9.0

dev_dependencies:
  a2uigen: ^0.1.0
  build_runner: ^2.17.1
```

See the [example app](../a2uigen/example) for a complete catalog, and
[`a2uigen`'s README](../a2uigen/README.md) for the generation
pipeline and the [catalog JSON export](../a2uigen/README.md#generate-catalog-json).

## License

MIT — see [LICENSE](LICENSE).
