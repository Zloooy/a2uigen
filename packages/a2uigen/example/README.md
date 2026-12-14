# a2uigen example

The usage example for [`a2uigen`](../) and
[`a2uigen_annotation`](../../a2uigen_annotation/): a Flutter chat app whose
surfaces are agent-generated A2UI, rendered with the app's own Material
widgets. It is also the end-to-end guide for the annotation surface — this
file walks through a props class, a leaf component, a container, a writable
property, a catalog function, and the catalog definition, and shows how to run
`build_runner`.

The app's annotated sources live under [`lib/`](lib):

| File | What it shows |
|---|---|
| `lib/ui/text_component.dart` | A leaf component with a scalar prop and an enum prop |
| `lib/ui/button_component.dart` | Action and whitelisted-call carriers |
| `lib/ui/checkbox_component.dart`, `lib/ui/text_field_component.dart`, `lib/ui/duration_picker_component.dart` | Writable (two-way-bound) props |
| `lib/ui/card_component.dart` | A single-child container |
| `lib/ui/column_component.dart`, `lib/ui/row_component.dart` | Child-list containers |
| `lib/ui/table_component.dart` | A leaf with a nested props class (array of objects) |
| `lib/alert_function.dart`, `lib/set_data_function.dart`, `lib/timer_functions.dart` | Catalog functions |
| `lib/table_catalog.dart` | The catalog definition |
| `lib/surface_renderer.dart` | Composing the generated catalog with the widgets |

## Running the app

```sh
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter run
```

The generator is registered through [`build.yaml`](build.yaml): the
`a2ui_props` builder is declared in the package's own `build.yaml`
(`auto_apply: dependents`) and scoped to `lib/**` here. It is a `PartBuilder`
that writes each generated part as `<name>.a2ui.g.dart` beside its annotated
library (`build_to: source`), and the generated files are committed.

## 1. Props

An `@A2uiGenProps()` class is the single source of truth for one component's
contract: an `abstract class` whose primary-constructor named parameters are
its properties, mixed in with the generated `_$<ClassName>`. The generator
reads the parameters and emits the JSON schema, the `ComponentApi`, the
map→props decoder, and the `$<Name>Component` base class into the part file.

Two things the class itself says, rather than an annotation:

- the parameter's **`///` doc comment** is the schema `description`;
- the parameter's **Dart default value** is the schema `default` and the
  decoder's fallback. A non-nullable optional parameter with no default is a
  build error.

```dart
@A2uiGenProps()
abstract class ButtonProps({
  /// The text shown on the button
  @A2uiGenProp()
  required final String label,
}) with _$ButtonProps;
```

A property's role is one nested const carrier on `@A2uiGenProp` — never a
second annotation on the parameter. At most one carrier per prop; two is a
build error that names the parameter and both keys. What is left on
`@A2uiGenProp` is `required`, `validate`, `codec`, and at most one carrier.

```dart
@A2uiGenProps()
abstract class ButtonProps({
  /// The text shown on the button
  @A2uiGenProp()
  required final String label,

  /// The action to run when the button is pressed
  @A2uiGenProp(action: A2uiAction())
  final NodeAction? onPress,

  /// An optional whitelisted command call
  @A2uiGenProp(
    call: A2uiCall(
      calls: <FunctionSpec>[AlertFunction.spec],
      contract: CallContract.callOnly,
    ),
  )
  final Object? command,
}) with _$ButtonProps;
```

| Carrier | Property |
|---|---|
| `action: A2uiAction(contract:, oneOf:)` | Runs an action — e.g. a button's `onPress`, typed with the SDK's `NodeAction`. |
| `call: A2uiCall(calls:, contract:, oneOf:)` | Carries a call to one whitelisted catalog function. |
| `writable: A2uiWritable()` | Two-way-bound property (see §4). |
| `child: A2uiChild()` | A single child component (see §3). |
| `children: A2uiChildList(minItems:)` | A list of child components (see §3). |

### Enum properties

A property from a fixed vocabulary is typed with a hand-written Dart `enum`
— no marker annotation. The generator recognizes it when the enum declares:
a `const` constructor; exactly one non-synthetic instance `String` field
(conventionally `wire`) every member initializes through it; a `toJson()`
that returns it; and a `static <EnumType>? fromJson(String?)`. Anything else
fails the build naming the enum, the field, and the props class. For a
recognized enum the generator emits a **codec** for it —
`textVariantCodec` in the part file, whose `schema` spells the wire vocabulary
(`{'type': 'string', 'enum': [...]}`) and whose `decode`/`encode` call
`fromJson`/`toJson`. The enum's own declaration stays yours.

```dart
enum TextVariant {
  h1('h1'),
  caption('caption');

  const TextVariant(this.wire);

  /// The wire string this member encodes.
  final String wire;

  /// The wire spelling of this member.
  String toJson() => wire;

  /// The member [value] names, or null for an unknown or absent wire string.
  static TextVariant? fromJson(String? value) {
    for (final TextVariant candidate in values) {
      if (candidate.wire == value) return candidate;
    }
    return null;
  }
}
```

Used as an ordinary prop:

```dart
/// The heading level to style the text with
@A2uiGenProp()
final TextVariant? variant,
```

### Codecs

Every property's schema and its decode/encode conversion belong to the
`A2uiCodec<T>` that resolves for its Dart type — `string` for a `String`,
`stringList` for a `List<String>`, a generated `<lowerCamelTypeName>Codec` for
this enum or a nested props class. Override the resolution on a single field
with `codec:` (a const expression that resolves at the top level of the host
library), or register codecs for a whole props class or catalog:

```dart
/// The selectable tones, with at least one entry
@A2uiGenProp(codec: A2uiConstrainedCodec(stringList, {'minItems': 1}))
final List<String>? tones,
```

See [`a2uigen`'s README](../README.md#codecs) for the shipped codecs, the
`A2uiExactCodec` / `A2uiConstrainedCodec` / `A2uiRawCodec` wrappers, and the
three registration levels.

## 2. A leaf component

Annotate the implementation class with `@A2uiGenComponent('<name>')` and give
it a `static Widget build(context, node, props)` that draws the widget. A
component with no child property and no `allowedChildren` is a **leaf**: its
`build` takes exactly three positional parameters.

```dart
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

`build` here is the A2UI business-logic method, not a widget `build`; props
arrive only as the typed record. The generated `$ButtonComponent` base declares
a `static const ComponentSpec spec`; the implementation class re-declares its
own (`static const ComponentSpec spec = $ButtonComponent.spec;`) so the catalog
annotation can name this class.

Composition is `@A2uiGenComponent`'s `allowedChildren` / `allowAnyChild`:

- omitted (and no child prop) → a leaf, `build` arity 3;
- `allowedChildren: []` → a leaf, same as omitting it;
- a non-empty list → those component names, and `build` takes a
  `ChildWidgetBuilder` even without a child prop;
- `allowAnyChild: true` → any child without declaring a child prop (an
  explicit opt-in; conflicts with `allowedChildren` or a child prop).

## 3. Containers

A container declares a child carrier on a prop, and its `build` takes the
fourth `ChildWidgetBuilder` parameter.

Single child (`lib/ui/card_component.dart`):

```dart
@A2uiGenProps()
abstract class CardProps({
  /// The single component to frame
  @A2uiGenProp(child: A2uiChild())
  final ComponentNode<ComponentImplementation>? child,
}) with _$CardProps;

@A2uiGenComponent('Card')
class CardComponent extends $CardComponent {
  CardComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    CardProps props,
    ChildWidgetBuilder buildChild,
  ) {
    final ComponentNode<ComponentImplementation>? child = props.child;
    return Card(
      child: child == null
          ? null
          : KeyedSubtree(
              key: NodeKey(child.instanceId),
              child: buildChild(child),
            ),
    );
  }
}
```

Child list (`lib/ui/column_component.dart`):

```dart
@A2uiGenProps()
abstract class ColumnProps({
  /// The child components, stacked top to bottom
  @A2uiGenProp(children: A2uiChildList())
  final List<ComponentNode<ComponentImplementation>>? children,
}) with _$ColumnProps;
```

Each child is wrapped in a `KeyedSubtree` keyed by its `instanceId` — the
SDK's rule for wrapping a child.

A prop whose type is another `@A2uiGenProps()` class is a nested contract: the
generator emits a codec for the nested class too — `tableRowCodec`, whose
`schema` is the row object and whose `decode` delegates to the generated
sub-decoder (`tableRowFrom`) (see `TableRow` in `lib/ui/table_component.dart`).

## 4. Writable (two-way-bound) properties

A `writable:` prop is declared **without** `final` — the setter and the
`canWrite<Pascal>` capability getter come from the generated mixin, so the
parameter stays a bare `String? value` in the primary constructor. The mixin
gives the getter a read of the bound value (unwrapping the resolved binding)
and the setter a write back through the data path the SDK resolved.
`canWriteValue` tells the builder whether a data path is bound at all — a
literal value renders the field disabled (`lib/ui/text_field_component.dart`):

```dart
@A2uiGenProps()
abstract class TextFieldProps({
  /// The text shown above the field
  @A2uiGenProp()
  required final String label,

  /// The data path the field reads and writes
  @A2uiGenProp(writable: A2uiWritable())
  String? value,
}) with _$TextFieldProps;
```

And the builder reads the bound value, enables itself only when a path is
bound, and writes each edit back through the setter — the generated write
closure encodes the value through the field's codec before setting the data
path, and a rejected write is dispatched as an `A2uiRendererError` on the
surface rather than thrown into the widget:

```dart
static Widget build(
  BuildContext context,
  A2uiGenNode node,
  TextFieldProps props,
) {
  return _TextField(
    label: props.label,
    value: props.value ?? '',
    write: props.canWriteValue ? (String text) => props.value = text : null,
  );
}
```

## 5. Catalog functions

A catalog function is an args class plus an implementation class. The args
class is an ordinary `@A2uiGenProps()` class — it may not carry a
`writable`/`child`/`children`/`action` prop, because a function decodes its
arguments from a raw map. The implementation is annotated with
`@A2uiGenFunction` and declares a `static` body whose first parameter is the
args class (`lib/alert_function.dart`):

```dart
@A2uiGenProps()
abstract class AlertArgs({
  /// The text to show in the alert
  @A2uiGenProp()
  required final String text,
}) with _$AlertArgs;

@A2uiGenFunction(
  'alert',
  returnType: A2uiReturnType.void_,
  description:
      'Shows the given text in a modal alert dialog. Requires a user '
      'activation, so call it from a component action such as a Button\'s '
      'onPress. This function has no return value.',
  requiresUserActivation: true,
)
class AlertFunction extends $AlertFunction {
  AlertFunction();

  static void call(AlertArgs args, DataContext context) {
    alertDialogHandler?.call(args.text);
  }
}
```

`returnType` may be omitted — the reader then infers it from the `call`
method's Dart return type. `requiresUserActivation` means the function runs
only from a user-triggered action, so a streamed surface cannot pop a modal
on its own.

## 6. The catalog definition

`@A2uiGenCatalog` declares the catalog: its `id`, a short human-written
`preamble`, the components and functions it registers, and the metadata the
catalog JSON export carries. The entries are the `spec` static consts of the
implementation classes — const field references, no instances.

```dart
@A2uiGenCatalog(
  id: 'https://example.com/catalogs/table/v1/catalog.json',
  title: 'Table catalog',
  description:
      'A mobile-app catalog: Table, Button, Column, Row, Card, Text, CheckBox, '
      'TextField, and DurationPicker components, with alert, setData, '
      'startTimer, stopTimer, and formatTime functions.',
  protocolVersion: '1.0',
  preamble:
      'Build mobile-app screens from Text, Table, Button, CheckBox, TextField, '
      'and DurationPicker, laid out with Column, Row, and Card, and made '
      'reactive with the setData, startTimer, stopTimer, and formatTime '
      'functions.',
  components: [
    TableComponent.spec,
    ButtonComponent.spec,
    ColumnComponent.spec,
    // …
  ],
  functions: [
    AlertFunction.spec,
    SetDataFunction.spec,
    // …
  ],
)
class TableCatalogDefinition {
  const TableCatalogDefinition();
}
```

The agent-facing `instructions` are **assembled by the generator** from the
registered components' and functions' contracts — the preamble above, a
protocol fragment, and one block per component and function (see
`tableCatalogFrom` in `lib/table_catalog.a2ui.g.dart` for the assembled text).
The `preamble` is the instruction text a human writes here; it is
persona/tone/prohibitions, not a retelling of component wire formats. To pin
the text instead of assembling it, set `instructions:` — the exact catalog
instructions — and `preamble:` and `instructions:` are mutually exclusive, so
setting both is a build error. `title`, `description`, and `protocolVersion`
come from the annotation only; the definition class declares no getters for
them.

The generated part provides the component registry
(`a2uiTableCatalogComponents`), the function registry
(`a2uiTableCatalogFunctions`), and the `tableCatalogFrom` composition; the
renderer pairs them with the widget builders in `lib/surface_renderer.dart`.

To export the catalog as canonical A2UI catalog JSON (no build step), run
from the repository root:

```sh
dart run a2uigen:generate_catalog_json packages/a2uigen/example /tmp/a2ui_catalog_json
```

Add `--check` to compare the export with the files on disk instead of rewriting
them. The reverse direction is also a CLI: point it at a catalog JSON document
and it writes the props/args classes, the catalog definition, and untouched
implementation scaffolds for it —

```sh
dart run a2uigen:props_from_schema --catalog /tmp/a2ui_catalog_json/table_catalog_definition.json --out lib/regenerated
```

See [`a2uigen`'s README](../README.md#generate-catalog-json) and
[Catalog JSON back to props](../README.md#catalog-json-back-to-props) for the
CLI options.
