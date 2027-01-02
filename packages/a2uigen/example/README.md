# a2uigen example

The usage example for [`a2uigen`](../) and
[`a2uigen_annotation`](../../a2uigen_annotation/): a Flutter chat app whose
surfaces are agent-generated A2UI, rendered with the app's own Material
widgets. It is also the end-to-end guide for the annotation surface — this
file walks through an annotated component class and its named `build` method,
a container, a writable property, a catalog function, and the catalog
definition, and shows how to run `build_runner`.

The app's annotated sources live under [`lib/`](lib):

| File | What it shows |
|---|---|
| `lib/ui/text_component.dart` | A leaf component with a scalar prop and an enum prop |
| `lib/ui/button_component.dart` | An action prop and a whitelisted-call prop |
| `lib/ui/checkbox_component.dart`, `lib/ui/text_field_component.dart`, `lib/ui/duration_picker_component.dart` | Writable (two-way-bound) props |
| `lib/ui/card_component.dart` | A single-child container |
| `lib/ui/column_component.dart`, `lib/ui/row_component.dart` | Child-list containers |
| `lib/ui/table_component.dart` | A leaf with a nested props model (array of objects) |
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

## 1. Component classes and named methods

The annotated class is the **single source of truth** for one contract. There
are no top-level Props/Args carrier classes: the component class declares a
named `build({...})` method and the function class a named `call({...})`
method, and their named parameters are the contract. The generator reads the
parameter list and emits the JSON schema, the contract (`ComponentApi` /
`FunctionApi`), the wire→params decoder, and the `$<Name>` adapter base into
the part file.

Three things the class itself says, rather than an annotation:

- the parameter's **`///` doc comment** is the schema `description`;
- the parameter's **Dart default value** is the schema `default` and the
  decoder's fallback. A non-nullable optional parameter with no default is a
  build error;
- **requiredness** comes only from the Dart `required` modifier — there is no
  `A2uiGenProp.required`.

A property's role is one constructor on `@A2uiGenProp` — never a second
annotation on the parameter. At most one role per parameter; two is a build
error that names the parameter and both roles. What is left on `@A2uiGenProp`
is `validate`, `codec`, `contract`, `variants`, and at most one role.

```dart
// lib/ui/button_component.dart
@A2uiGenComponent('Button')
class ButtonComponent extends $ButtonComponent {
  ButtonComponent();

  static Widget build({
    /// The text shown on the button
    required String label,

    /// The action to run when the button is pressed
    @A2uiGenProp.action() NodeAction? onPress,

    /// An optional whitelisted command call
    @A2uiGenProp.call(
      contract: CallContract.callOnly,
      variants: [A2uiSchema.functionCall(AlertFunction.spec)],
    )
    Object? command,
  }) {
    // ...
  }
}
```

| Constructor | Role |
|---|---|
| `A2uiGenProp.action()` | Runs an action — e.g. a button's `onPress`, typed with the SDK's `NodeAction`. |
| `A2uiGenProp.call(contract:, variants:)` | Carries a call to one whitelisted catalog function; the whitelist is `variants:` holding `A2uiSchema.functionCall(spec)` nodes. |
| `A2uiGenProp.child()` | A single child component (see §2). |
| `A2uiGenProp.children()` | A list of child components (see §2). |

There is no `.writable` carrier: writability is declared by typing the
parameter `A2uiWritable<T>` (see §3). Ordinary props need no annotation at
all.

### Injected services

Services are injected by declared type, and only when used: `BuildContext` and
`A2uiGenNode` for components; `DataContext` for functions. An undeclared
service consumes no slot — the generated decoder simply does not pass it.
Declaring a service you do not use is not an error; it just costs a parameter.
`lib/ui/text_component.dart` declares `required BuildContext context` because
its body reads the theme off it.

### Enum parameters

A parameter from a fixed vocabulary is typed with a hand-written Dart `enum`
— no marker annotation. The generator recognizes it when the enum declares:
a `const` constructor; exactly one non-synthetic instance `String` field
(conventionally `wire`) every member initializes through it; a `toJson()`
that returns it; and a `static <EnumType>? fromJson(String?)`. Anything else
fails the build naming the enum, the field, and the component class. For a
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

Used as an ordinary parameter:

```dart
/// The heading level to style the text with
TextVariant? variant,
```

### Codecs

Every parameter's schema and its decode/encode conversion belong to the
`A2uiCodec<T>` that resolves for its Dart type — `string` for a `String`,
`stringList` for a `List<String>`, a generated `<lowerCamelTypeName>Codec` for
this enum or a nested model. Override the resolution on a single parameter
with `codec:` (a const expression that resolves at the top level of the host
library), or register codecs for a whole component/function declaration or
catalog:

```dart
/// The selectable tones, with at least one entry
@A2uiGenProp(codec: A2uiConstrainedCodec(stringList, {'minItems': 1}))
List<String>? tones,
```

See [`a2uigen`'s README](../README.md#codecs) for the shipped codecs, the
`A2uiExactCodec` / `A2uiConstrainedCodec` / `A2uiRawCodec` wrappers, and the
registration levels.

## 2. Leaf vs. container

Annotate the implementation class with `@A2uiGenComponent('<name>')` and give
it a named `static Widget build({...})` that draws the widget. A component
with no child parameter and no `allowedChildren` is a **leaf**: its `build`
takes no `ChildWidgetBuilder`.

```dart
// lib/ui/text_component.dart
@A2uiGenComponent('Text')
class TextComponent extends $TextComponent {
  TextComponent();

  /// Re-declared from `$TextComponent` so the catalog annotation can name this class.
  static const ComponentSpec spec = $TextComponent.spec;

  static Widget build({
    /// The text to show
    required String text,

    /// The heading level to style the text with
    TextVariant? variant,
    required BuildContext context,
  }) {
    // ...
  }
}
```

`build` here is the A2UI business-logic method, not a widget `build`; params
arrive only as the typed named parameters. The generated `$TextComponent` base
declares a `static const ComponentSpec spec`; the implementation class
re-declares its own so the catalog annotation can name this class.

Composition is `@A2uiGenComponent`'s `allowedChildren` / `allowAnyChild`:

- omitted (and no child param) → a leaf, no `buildChild`;
- `allowedChildren: []` → a leaf, same as omitting it;
- a non-empty list → those component names, and `build` takes a
  `ChildWidgetBuilder` even without a child param;
- `allowAnyChild: true` → any child without declaring a child param (an
  explicit opt-in; conflicts with `allowedChildren` or a child param).

### Containers

A container declares a child role on a parameter, and its `build` takes the
`ChildWidgetBuilder` parameter.

Single child (`lib/ui/card_component.dart`):

```dart
@A2uiGenComponent('Card')
class CardComponent extends $CardComponent {
  CardComponent();

  static Widget build({
    /// The single component to frame
    @A2uiGenProp.child()
    ComponentNode<ComponentImplementation>? child,
    required ChildWidgetBuilder buildChild,
  }) {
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
@A2uiGenComponent('Column')
class ColumnComponent extends $ColumnComponent {
  ColumnComponent();

  static Widget build({
    /// The child components, stacked top to bottom
    @A2uiGenProp.children()
    List<ComponentNode<ComponentImplementation>>? children,
    required ChildWidgetBuilder buildChild,
  }) {
    // ...
  }
}
```

Each child is wrapped in a `KeyedSubtree` keyed by its `instanceId` — the
SDK's rule for wrapping a child.

### Nested models

A parameter whose type is another `@A2uiGenProps()` class is a nested model:
the generator emits a codec for the nested class too — `tableRowCodec`, whose
`schema` is the row object and whose `decode` delegates to the generated
sub-decoder (`tableRowFrom`) (see `TableRow` in `lib/ui/table_component.dart`).
Nested models are value shapes, not contract anchors — the contract remains
the component's named `build`.

## 3. Writable (two-way-bound) parameters

`A2uiWritable<T>` is the only writable declaration — a generic runtime
binding, not an annotation carrier. Type the parameter `A2uiWritable<T>`;
it exposes `value`, `canWrite`, and `write(...)`. `A2uiWritable<T?>` means a
writable nullable value; `A2uiWritable<T>?` means an optional binding. Codec
and schema inference uses `T`.

`lib/ui/text_field_component.dart` binds a `String?` to a data path — the
builder reads the bound value, enables itself only when a path is bound, and
writes each edit back through `write(...)`:

```dart
@A2uiGenComponent('TextField')
class TextFieldComponent extends $TextFieldComponent {
  TextFieldComponent();

  static Widget build({
    /// The text shown above the field
    required String label,

    /// The data path the field reads and writes
    required A2uiWritable<String?> value,
  }) {
    final String text = value.value ?? '';
    return _TextField(
      label: label,
      value: text,
      write: value.canWrite ? (String next) => value.write(next) : null,
    );
  }
}
```

The generated write closure encodes the value through the parameter's codec
before setting the data path, and a rejected write is dispatched as an
`A2uiRendererError` on the surface rather than thrown into the widget.
`CheckboxComponent` and `DurationPickerComponent` follow the same pattern for
`bool` and `Duration?` respectively.

## 4. Catalog functions

The function class is the contract: annotate it with `@A2uiGenFunction` and
give it a named `static call({...})` method whose named parameters are the
arguments. There is no separate args class (`lib/alert_function.dart`):

```dart
@A2uiGenFunction(
  'alert',
  returnType: A2uiFunctionReturn.void_(),
  description:
      'Shows the given text in a modal alert dialog. Requires a user '
      'activation, so call it from a component action such as a Button\'s '
      'onPress. This function has no return value.',
  requiresUserActivation: true,
)
class AlertFunction extends $AlertFunction {
  AlertFunction();

  /// Re-declared from `$AlertFunction` so the catalog annotation can name this class.
  static const FunctionSpec spec = $AlertFunction.spec;

  static void call({
    /// The text to show in the alert
    required String text,
  }) {
    alertDialogHandler?.call(text);
  }
}
```

`returnType` may be omitted — the reader then infers it from the `call`
method's Dart return type. When declared, use the sealed
`A2uiFunctionReturn` (`.string()`, `.number()`, `.boolean()`, `.array()`,
`.any()`, `.void_()`, `.validationResult()`, `.object(...)`). For a typed
object result, `A2uiFunctionReturn.object(codec: ...)` lets the generator
encode the Dart return value in `execute`; `object()` without a codec accepts
only a JSON-native `Map<String, Object?>` return. For a typed list result,
`A2uiFunctionReturn.array(codec: ...)` lets the generator encode every item of
the returned list through the codec — the codec's `T` is the ITEM type, never
the whole list; `array()` without a codec accepts only a JSON-native list.

`requiresUserActivation` means the function runs only from a user-triggered
action, so a streamed surface cannot pop a modal on its own.

A function that needs the session's data model declares `DataContext` among
its parameters and the runtime injects it (`lib/set_data_function.dart`):

```dart
@A2uiGenFunction('setData', ...)
class SetDataFunction extends $SetDataFunction {
  SetDataFunction();

  static void call({
    /// The data path to write, e.g. "/form/name"
    required String path,

    /// The value to store at the path
    required Object? value,
    required DataContext context,
  }) {
    context.dataModel.set(path, value);
  }
}
```

## 5. The catalog definition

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
and it writes the annotated component/function classes (with their nested
models), the catalog definition, and untouched implementation scaffolds in the
named-method shape for it —

```sh
dart run a2uigen:props_from_schema --catalog /tmp/a2ui_catalog_json/table_catalog_definition.json --out lib/regenerated
```

See [`a2uigen`'s README](../README.md#generate-catalog-json) and
[Catalog JSON back to props](../README.md#catalog-json-back-to-props) for the
CLI options.
