/// Section 1 (IMPROVEMENTS.md §1) — the catalog instructions are ASSEMBLED from
/// the component/function contracts the catalog registers, instead of being a
/// hand-written prompt the catalog keeps to itself.
///
/// ## The contract these tests pin (Step 5, implementation pending)
///
/// * `CatalogModel.instructions` (`lib/src/code_emitter.dart`), as produced by
///   `PropsGenerator.resolveCatalog` / `generateLibrary`, is the **assembled
///   text** — never the raw `@A2uiGenCatalog` field. The section order is
///   stable:
///   1. the optional human **preamble** (persona / tone / prohibitions — what
///      the schema cannot say),
///   2. the **generator-owned protocol fragment** (one text per protocol
///      version, not a copy in each catalog): a binding is `@path`, not `path`;
///      the `@call` form; a bound prop re-renders the component,
///   3. one **block per registered component**, in `components:` order: contract
///      name, `description`, each prop (name, requiredness, description, enum
///      wire values, child / children, writable, action / call), plus
///      `allowedChildren` / `allowedParents` when declared,
///   4. one **block per registered function**, in `functions:` order: name,
///      description, args, return type, `allowedCallers`,
///      `requiresUserActivation`.
/// * The SAME text reaches the generated Dart catalog and the catalog JSON (the
///   JSON half is pinned in `catalog_json_export_test.dart`).
/// * The definition-class `String get instructions` is **no longer read**.
/// * `@A2uiGenCatalog(instructions:)` becomes the optional `preamble:`. The old
///   spelling survives only as a legacy alias for the preamble, and a catalog
///   that keeps BOTH a legacy `instructions:` value and an `instructions` getter
///   fails the build naming the two sources — no silent priority, which is the
///   bug that split the Dart catalog from the JSON once.
///
/// ## Why these assert structure, not a golden string
///
/// The exact wording of the assembled text belongs to the implementation; §1
/// binds its *content* and *order*. Every test therefore pins which sections
/// appear, in which order, and that each registered contract fact shows up. The
/// one exception is the protocol fragment: it is generator-owned, so two
/// catalogs of one version must embed the *identical* fragment.
///
/// ## Harness
///
/// The synthetic-library harness (`synthetic_library.dart`), the same layout
/// `catalog_metadata_test.dart` uses: the annotation stand-ins under
/// [kA2uiAnnotationCanonicalUri] (so the canonical URL checkers match), the
/// barrel, the trusted `package:a2ui_core` file for the child/action refs, and a
/// `package:my_app` host.
///
/// `synthetic_library.dart`'s `A2uiGenCatalog` stand-ins carry the §1 shape
/// (`preamble:`, with `instructions:` kept as an optional legacy alias). This
/// file nevertheless declares its OWN annotation stand-in, because the shared
/// [kCanonicalAnnotationStandIns] still carries the PRE-§2 prop surface
/// (`bindable:`, separate `@A2uiGenChild`/`@A2uiGenAction` markers) while these
/// fixtures need the §2 carriers (`child: A2uiChild()`, `action: A2uiAction()`,
/// `call: A2uiCall(...)`) — and its own barrel, because the shared
/// [kCanonicalAnnotationBarrel] does not re-export those carriers.
///
/// These tests FAIL until the implementation lands — that is the point. They
/// are not weakened: the assertions are the acceptance criteria.
library;

import 'package:a2uigen/src/code_emitter.dart';
import 'package:a2uigen/src/props_generator.dart' show PropsGenerator;
import 'package:a2uigen/src/props_model.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:collection/collection.dart';
import 'package:test/test.dart';
import 'package:source_gen/source_gen.dart' show InvalidGenerationSourceError;

import 'synthetic_library.dart';

// -----------------------------------------------------------------------------
// The Section-1 annotation stand-in (canonical URI) + barrel
// -----------------------------------------------------------------------------

/// The Step 2/3 role carriers and named-constructor annotation surface.
/// Mirrors `package:a2uigen_annotation/lib/src/annotations.dart`: roles ride
/// named constructors (`A2uiGenProp.action()`, `.call()`, `.child()`,
/// `.children()`), never flat keys; `variants` carries `A2uiSchema` alternatives;
/// `A2uiWritable<T>` is a typed parameter, not an annotation.
const String _kCarriers = '''
class A2uiAction {
  const A2uiAction({this.contract, this.oneOf});

  final ActionContract? contract;
  final List<Object?>? oneOf;
}

class A2uiCall {
  const A2uiCall({this.calls, this.contract, this.oneOf});

  final List<FunctionSpec>? calls;
  final CallContract? contract;
  final List<Object?>? oneOf;
}

class A2uiWritable<T> {
  const A2uiWritable({required this.value, this.canWrite = false});
  final T value;
  final bool canWrite;
}

class A2uiChild {
  const A2uiChild();
}

class A2uiChildList {
  const A2uiChildList({this.minItems});

  final int? minItems;
}

sealed class A2uiSchema {
  const A2uiSchema();
  const factory A2uiSchema.ref(A2uiGenRef ref) = A2uiRefSchema;
  const factory A2uiSchema.functionCall(FunctionSpec spec) = A2uiFunctionCallSchema;
  const factory A2uiSchema.raw(Map<String, Object?> map) = A2uiRawSchema;
  const factory A2uiSchema.oneOf(List<A2uiSchema> alternatives) = A2uiOneOfSchema;
}

class A2uiRefSchema extends A2uiSchema {
  const A2uiRefSchema(this.ref);
  final A2uiGenRef ref;
}

class A2uiFunctionCallSchema extends A2uiSchema {
  const A2uiFunctionCallSchema(this.spec);
  final FunctionSpec spec;
}

class A2uiRawSchema extends A2uiSchema {
  const A2uiRawSchema(this.map);
  final Map<String, Object?> map;
}

class A2uiOneOfSchema extends A2uiSchema {
  const A2uiOneOfSchema(this.alternatives);
  final List<A2uiSchema> alternatives;
}

class A2uiGenRef {
  final String _ref;
  const A2uiGenRef.def(this._ref);
  String get ref => _ref;
  static const A2uiGenRef dataBinding = A2uiGenRef.def('common_types.json#/\$defs/DataBinding');
  static const A2uiGenRef functionCall = A2uiGenRef.def('common_types.json#/\$defs/FunctionCall');
}
''';

/// The `static const spec` carriers the catalog entries and a `call:` whitelist
/// hold (the same shape [a2uiSchemaMarkerStandIns] declares, restated here
/// because that file also carries the OLD `A2uiGenCatalog`).
const String _kSpecMarkers = '''
class ComponentSpec {
  const ComponentSpec(
    this.name,
    this.schemaMap, {
    this.allowedParents,
    this.allowedChildren,
  });

  final String name;
  final Map<String, Object?> schemaMap;
  final List<String>? allowedParents;
  final List<String>? allowedChildren;
}

class FunctionSpec {
  const FunctionSpec(
    this.name,
    this.argumentSchemaMap, {
    this.returnType,
    this.description,
    this.allowedCallers,
    this.requiresUserActivation,
  });

  final String name;
  final Map<String, Object?> argumentSchemaMap;
  final A2uiReturnType? returnType;
  final String? description;
  final AllowedCallers? allowedCallers;
  final bool? requiresUserActivation;
}

enum A2uiReturnType {
  string,
  number,
  boolean,
  array,
  object,
  validationResult,
  any,
  void_,
}

enum AllowedCallers {
  rendererOnly,
  agentOnly,
  rendererOrAgent,
}
''';

/// The Section-1 catalog annotation: `preamble:` is the new (optional) human
/// text; `instructions:` stays spellable ONLY as a legacy alias so the build can
/// name it in the conflict diagnostic. Neither is a component prompt any more.
///
/// The same shape `synthetic_library.dart`'s `A2uiGenCatalog` stand-ins carry;
/// restated here because this file's fixture set is self-contained (it also
/// carries the §2 role carriers the shared stand-ins do not).
const String _kSection1CatalogStandIn = '''
class A2uiGenCatalog {
  final String id;
  final String? preamble;
  final String? instructions;
  final List<ComponentSpec> components;
  final List<FunctionSpec> functions;
  final String? title;
  final String? description;
  final String? protocolVersion;
  const A2uiGenCatalog({
    required this.id,
    required this.components,
    this.preamble,
    this.instructions,
    this.functions = const [],
    this.title,
    this.description,
    this.protocolVersion,
  });
}
''';

/// The annotation stand-ins these fixtures resolve under
/// [kA2uiAnnotationCanonicalUri].
const String _kSection1AnnotationStandIns =
    '''
$a2uiActionContractStandIn
$a2uiCallContractStandIn
$_kCarriers
$_kSpecMarkers
class A2uiGenProps {
  const A2uiGenProps({this.traits, this.codecs = const <A2uiCodec<Object?>>[]});

  final Map<String, Object?>? traits;
  final List<A2uiCodec<Object?>> codecs;
}

class A2uiGenProp {
  // The general constructor: ordinary props that need only validate/codec.
  const A2uiGenProp({this.validate, this.codec});

  // Role-specific named constructors (Step 2/3 API).
  const A2uiGenProp.action({this.validate, this.codec, this.actionContract, this.variants});
  const A2uiGenProp.call({this.validate, this.codec, this.callContract, this.variants});
  const A2uiGenProp.child({this.validate, this.codec});
  const A2uiGenProp.children({this.validate, this.codec, this.minItems});

  final bool? validate;
  final A2uiCodec<Object?>? codec;
  final ActionContract? actionContract;
  final CallContract? callContract;
  final List<A2uiSchema>? variants;
  final int? minItems;
}

class A2uiGenComponent {
  final String name;
  final String? description;
  final List<String>? allowedParents;
  final List<String>? allowedChildren;
  final bool allowAnyChild;
  final bool? validate;
  const A2uiGenComponent(
    this.name, {
    this.description,
    this.allowedParents,
    this.allowedChildren,
    this.allowAnyChild = false,
    this.validate,
  });
}

class A2uiGenFunction {
  final String name;
  final A2uiReturnType? returnType;
  final String? description;
  final AllowedCallers? allowedCallers;
  final bool? requiresUserActivation;
  const A2uiGenFunction(
    this.name, {
    this.returnType,
    this.description,
    this.allowedCallers,
    this.requiresUserActivation,
  });
}

$_kSection1CatalogStandIn
''';

/// The barrel for [_kSection1AnnotationStandIns] — the same re-export
/// convention as [kCanonicalAnnotationBarrel].
const String _kSection1Barrel = '''
export 'src/a2ui_node.dart' show A2uiGenNode;
export 'src/annotations.dart'
    show
        AllowedCallers,
        ActionContract,
        A2uiAction,
        A2uiCall,
        A2uiChild,
        A2uiChildList,
        A2uiGenCatalog,
        A2uiGenComponent,
        A2uiGenFunction,
        A2uiGenProp,
        A2uiGenProps,
        A2uiGenRef,
        A2uiReturnType,
        A2uiSchema,
        A2uiWritable,
        CallContract,
        ComponentSpec,
        FunctionSpec;
''';

// -----------------------------------------------------------------------------
// The host fixtures
// -----------------------------------------------------------------------------

/// The SDK shells the `build`/`call` signatures mention. `A2uiGenNode` comes
/// from the annotation barrel ([kCanonicalA2uiGenNodeStandIn]); the
/// `ComponentImplementation` / `FunctionImplementation` bases ride in
/// [a2uiBaseStandIns] under the trusted `package:a2ui_core` URI.
const String _kSdkShells =
    '''
import 'package:a2ui_core/a2ui_core.dart';

class BuildContext {}

class Widget {}

class ChildWidgetBuilder {}

/// The plain-named context type the `@A2uiGenFunction` class's `call` method's
/// optional named parameter must be — recognized by *declared name*.
class DataContext {}

/// The `a2ui_core` validator result — the reader's return-type check
/// recognizes it by *declared name* (structural, like `DataContext`).
class ValidationResult {
  final bool valid;
  const ValidationResult(this.valid);
}

$a2uiBaseStandIns
''';

/// The generated `$`-base shells the annotated implementation classes extend.
const String _kBaseShells = '''
abstract class \$TableComponent extends ComponentImplementation {}
abstract class \$CardComponent extends ComponentImplementation {}
abstract class \$PanelComponent extends ComponentImplementation {}
abstract class \$FormatPriceFunction extends FunctionImplementation {}
abstract class \$OpenUrlFunction extends FunctionImplementation {}
abstract class \$ShowToastFunction extends FunctionImplementation {}
''';

/// The hand-written enum the `align` prop carries: its **wire values** (`left`,
/// `right`) must reach the assembled text, not just the Dart member names.
const String _kTextAlignEnum = '''
enum TextAlign {
  left('left'),
  right('right');

  const TextAlign(this.wire);

  final String wire;

  String toJson() => wire;

  static TextAlign? fromJson(String? value) => switch (value) {
    'left' => TextAlign.left,
    'right' => TextAlign.right,
    _ => null,
  };
}
''';

/// The two declarations the SIMPLE fixtures register (a leaf component and one
/// function). Used by the groups that drive `generateLibrary`, so an emission
/// assertion cannot fail for a reason unrelated to §1.
const String _kSimpleDeclarations =
    '''
$_kSdkShells
$_kBaseShells

@A2uiGenComponent('Panel', allowedChildren: [])
class PanelComponent extends \$PanelComponent {
  const PanelComponent();

  static Widget build({
    /// A short heading
    required String? heading,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenFunction('showToast', returnType: A2uiReturnType.string,
    description: 'Shows a toast message.')
class ShowToastFunction extends \$ShowToastFunction {
  const ShowToastFunction();

  static String call({
    /// The message to show
    required String? message,
    DataContext? dataContext,
  }) => throw UnimplementedError();
}
''';

/// The full contract fixture: components covering every fact §1 says a block
/// must carry (requiredness, enum wire values, `writable`, `child`, `children`,
/// `action`, `call`, `allowedParents` / `allowedChildren`) and functions
/// covering `returnType` / `allowedCallers` / `requiresUserActivation`.
const String _kDeclarations =
    '''
$_kSdkShells
$_kBaseShells
$_kTextAlignEnum

@A2uiGenComponent('Table', description: 'A data table.', allowedChildren: [])
class TableComponent extends \$TableComponent {
  const TableComponent();

  static Widget build({
    /// Column headers
    required List<String> columns,
    /// How the cells align
    TextAlign? align,
    /// The search string it reads and writes
    required A2uiWritable<String?> query,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenComponent(
  'Card',
  description: 'A card container.',
  allowedParents: ['Row'],
  allowedChildren: ['Divider', 'Legend'],
)
class CardComponent extends \$CardComponent {
  const CardComponent();

  static Widget build({
    /// One component to draw on top
    @A2uiGenProp.child() A2uiGenNodeRef? header,
    /// Stacked components
    @A2uiGenProp.children() List<A2uiGenNodeRef>? cells,
    /// Runs when pressed
    @A2uiGenProp.action() A2uiGenActionRef? onPress,
    @A2uiGenProp.call(
      callContract: CallContract.callOnly,
      variants: <A2uiSchema>[
        A2uiSchema.functionCall(CallTargets.formatPrice),
      ],
    )
    String? command,
    required BuildContext context,
    required A2uiGenNode node,
    required ChildWidgetBuilder buildChild,
  }) => throw UnimplementedError();
}

@A2uiGenComponent('Panel', allowedChildren: [])
class PanelComponent extends \$PanelComponent {
  const PanelComponent();

  static Widget build({
    /// A short heading
    required String? heading,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

/// The const [FunctionSpec] carrier the `call:` whitelist on `CardProps.command`
/// lists: the reader folds the spec's own `name`, so `formatPrice` is the
/// callable the assembled Card block must be able to mention.
class CallTargets {
  static const FunctionSpec formatPrice = FunctionSpec(
    'formatPrice',
    <String, Object?>{'type': 'object'},
  );
}

@A2uiGenFunction('formatPrice', returnType: A2uiReturnType.string,
    description: 'Formats an amount as currency.',
    allowedCallers: AllowedCallers.agentOnly)
class FormatPriceFunction extends \$FormatPriceFunction {
  const FormatPriceFunction();

  static String call({
    /// The amount
    required num value,
    /// ISO 4217 code
    String? currency,
    DataContext? dataContext,
  }) => throw UnimplementedError();
}

@A2uiGenFunction('openUrl', returnType: A2uiReturnType.void_,
    description: 'Opens a URL in the browser.', requiresUserActivation: true)
class OpenUrlFunction extends \$OpenUrlFunction {
  const OpenUrlFunction();

  static void call({
    /// The URL to open
    required String? url,
    DataContext? dataContext,
  }) {}
}

@A2uiGenFunction('showToast', returnType: A2uiReturnType.string,
    description: 'Shows a toast message.')
class ShowToastFunction extends \$ShowToastFunction {
  const ShowToastFunction();

  static String call({
    /// The message to show
    required String? message,
    DataContext? dataContext,
  }) => throw UnimplementedError();
}
''';

/// The hand-written prompt the example catalog used to keep on its definition
/// class: a multi-line retelling of the wire format the generator already
/// derives. Fixtures use it as the "manual prompt" source — §1 stops reading it,
/// and the assembled text must never carry it.
const String _kManualPromptGetter = '''
  String get instructions => \'\'\'
Build screens from these components:

- the table widget takes "component": "Table", "columns": a list of column-name
  strings.
- the card widget takes "component": "Card", "header": the id of one component.

Data binding: a binding is the reserved key, and a bound component re-renders
when the path changes.
\'\'\';
''';

/// The `@A2uiGenCatalog` definition class named [className], with the §1
/// metadata spelled through the annotation arguments only.
String _definition(
  String className, {
  required String id,
  String preamble = '',
  String legacyInstructions = '',
  String components = 'components: [TableComponent.spec, CardComponent.spec]',
  String functions =
      'functions: [FormatPriceFunction.spec, OpenUrlFunction.spec]',
  String body = '',
}) {
  final List<String> args = <String>[
    "id: '$id'",
    if (preamble.isNotEmpty) "preamble: '$preamble'",
    if (legacyInstructions.isNotEmpty) "instructions: '$legacyInstructions'",
    components,
    functions,
  ];
  return '''
@A2uiGenCatalog(
  ${args.join(',\n  ')},
)
class $className {
  const $className();
$body
}
''';
}

/// Resolves [definitionSources] (one or more `@A2uiGenCatalog` definition
/// classes) beside [declarations].
Future<LibraryElement> _resolveHost(
  List<String> definitionSources, {
  String declarations = _kDeclarations,
}) {
  return resolveSyntheticLibraryWith(
    <SyntheticFile>[
      const SyntheticFile(
        kA2uiAnnotationCanonicalUri,
        _kSection1AnnotationStandIns,
      ),
      const SyntheticFile(
        kA2uiGenNodeCanonicalUri,
        kCanonicalA2uiGenNodeStandIn,
      ),
      const SyntheticFile(
        'package:a2uigen_annotation/a2uigen_annotation.dart',
        _kSection1Barrel,
      ),
      const SyntheticFile(
        kA2uiCoreUri,
        '$kA2uiCoreRefStandIns\n$a2uiBaseStandIns',
      ),
      SyntheticFile(
        'package:my_app/lib/synthetic.dart',
        '$declarations\n${definitionSources.join('\n')}',
        importsCanonicalAnnotations: true,
      ),
    ],
    entryUri: 'package:my_app/lib/synthetic.dart',
    fullyResolveAllFiles: true,
  );
}

/// The class named [className] in [library], failing when the fixture declares
/// no such class.
InterfaceElement _class(LibraryElement library, String className) {
  final InterfaceElement? element = library.classes.firstWhereOrNull(
    (InterfaceElement klass) => klass.name == className,
  );
  expect(element, isNotNull, reason: 'the fixture declares $className');
  return element!;
}

/// The assembled agent instructions for [model] — the text the generated Dart
/// catalog and the catalog JSON must both carry.
///
/// §1 binds `CatalogModel.instructions` to be that assembled text (the JSON
/// export reads the same field). If the implementation exposes the assembled
/// text under another name, THIS one-line indirection is the only place to
/// change.
String _instructionsOf(CatalogModel model) => model.instructions;

/// The assembled instructions for the single definition class [className].
Future<String> _assembled(
  String className, {
  required List<String> definitions,
  String declarations = _kDeclarations,
}) async {
  final LibraryElement library = await _resolveHost(
    definitions,
    declarations: declarations,
  );
  return _instructionsOf(
    PropsGenerator().resolveCatalog(_class(library, className)),
  );
}

/// Asserts [markers] all appear in [text], in that order. A missing marker
/// fails (its index is `-1`), and the reason carries the whole text.
void _expectOrder(String text, List<String> markers) {
  int previous = -1;
  for (int i = 0; i < markers.length; i++) {
    final String marker = markers[i];
    final int at = text.indexOf(marker);
    expect(
      at,
      greaterThan(previous),
      reason:
          'section ${i + 1} of the assembled instructions must be "$marker", '
          'placed after ${i == 0 ? 'nothing' : '"${markers[i - 1]}"'}.\n'
          '---- assembled ----\n$text\n-----------------------',
    );
    previous = at;
  }
}

/// The first line of [text] containing [needle] (empty when none does, which
/// the caller's `contains` reports).
///
/// [after] restricts the scan to the text following that marker — the component
/// block whose prop the assertion is about, so a word that also appears in an
/// earlier block's description cannot be the line that comes back.
String _lineNaming(String text, String needle, {String after = ''}) {
  final int start = after.isEmpty ? 0 : text.indexOf(after);
  expect(
    start,
    greaterThanOrEqualTo(0),
    reason: 'no "$after" in the text:\n$text',
  );
  for (final String line in text.substring(start).split('\n')) {
    if (line.contains(needle)) return line;
  }
  return '';
}

/// The [width] characters of [text] from the first occurrence of [anchor];
/// empty when the anchor is absent. [after] scopes the search to the text
/// following that marker (a component block, so an earlier mention cannot be the
/// window that comes back).
String _window(
  String text,
  String anchor, {
  int width = 260,
  String after = '',
}) {
  final int start = after.isEmpty ? 0 : text.indexOf(after);
  expect(
    start,
    greaterThanOrEqualTo(0),
    reason: 'no "$after" in the text:\n$text',
  );
  final int at = text.indexOf(anchor, start);
  if (at < 0) return '';
  final int end = (at + width) > text.length ? text.length : at + width;
  return text.substring(at, end);
}

/// The generator-owned protocol fragment of [text]: everything between the end
/// of the human [preamble] and the start of the first component block (marked by
/// [firstContract]). Fails when the sections are out of that order.
String _protocolFragment(
  String text, {
  required String preamble,
  required String firstContract,
}) {
  final int block = text.indexOf(firstContract);
  expect(
    block,
    greaterThanOrEqualTo(0),
    reason: 'no component block for "$firstContract".\n$text',
  );
  final int head = preamble.isEmpty ? 0 : text.indexOf(preamble);
  expect(
    head,
    greaterThanOrEqualTo(0),
    reason:
        'the preamble "$preamble" is not part of the assembled text.\n$text',
  );
  final int start = head + preamble.length;
  expect(
    start,
    lessThan(block),
    reason:
        'the preamble must lead and the component blocks must follow the '
        'protocol fragment.\n---- assembled ----\n$text\n-----------------------',
  );
  return text.substring(start, block).trim();
}

/// The Dart string literal the generated catalog composition passes to
/// `instructions:`, decoded back to the text the runtime catalog receives.
///
/// Accepts the spellings an emitter may choose for a long multi-line text:
/// `r'''...'''`, `'''...'''`, `"""..."""`, `'...'`, `"..."` — raw prefixes and
/// backslash escapes are undone, including `\$`. A named constant
/// (`instructions: kEmbedCatalogInstructions` / a `const ... =` declaration) is
/// followed to its literal, because folding the text into a constant is an
/// equivalent emission and must not read as a failure.
String _emittedInstructions(String source) {
  const String needle = 'instructions:';
  final int found = source.indexOf(needle);
  expect(
    found,
    greaterThanOrEqualTo(0),
    reason:
        'the generated catalog composition passes no "instructions:" '
        'argument:\n$source',
  );
  final String rest = source
      .substring(found + needle.length)
      .replaceFirst(RegExp(r'^\s+'), '');
  if (rest.startsWith('r') || rest.startsWith("'") || rest.startsWith('"')) {
    return _decodeLiteral(rest);
  }
  final RegExpMatch? name = RegExp(r'^[A-Za-z_$][A-Za-z0-9_$]*')
      .firstMatch(rest);
  expect(
    name,
    isNotNull,
    reason:
        'the emitted "instructions:" argument is neither a string literal '
        'nor a name: ${rest.substring(0, rest.length < 40 ? rest.length : 40)}',
  );
  final String constant = name![0]!;
  // The only regex-special character an identifier may hold is `$`.
  final RegExpMatch? assigned = RegExp(
    '${constant.replaceAll(r'$', r'\$')}'
    r'\s*=\s*',
  ).firstMatch(source);
  expect(
    assigned,
    isNotNull,
    reason:
        'the part file passes "$constant" to instructions: but never '
        'declares it',
  );
  return _decodeLiteral(source.substring(assigned!.end));
}

/// Decodes the Dart string literal [rest] starts with (see
/// [_emittedInstructions]).
String _decodeLiteral(String rest) {
  final bool raw = rest.startsWith('r');
  final int cursor = raw ? 1 : 0;
  String quote;
  if (rest.startsWith("'''", cursor)) {
    quote = "'''";
  } else if (rest.startsWith('"""', cursor)) {
    quote = '"""';
  } else if (rest.startsWith("'", cursor)) {
    quote = "'";
  } else if (rest.startsWith('"', cursor)) {
    quote = '"';
  } else {
    final int preview = rest.length < 40 ? rest.length : 40;
    fail(
      'the emitted instructions literal is not a string literal this test can '
      'decode; it starts with: ${rest.substring(0, preview)}',
    );
  }
  final int bodyStart = cursor + quote.length;
  final int end = rest.indexOf(quote, bodyStart);
  expect(
    end,
    greaterThan(bodyStart),
    reason: 'the emitted "instructions:" literal is not closed',
  );
  final String body = rest.substring(bodyStart, end);
  if (raw) return body;
  final StringBuffer out = StringBuffer();
  for (int i = 0; i < body.length; i++) {
    final String char = body[i];
    if (char == r'\' && i + 1 < body.length) {
      final String next = body[++i];
      switch (next) {
        case 'n':
          out.write('\n');
        case 't':
          out.write('\t');
        case 'r':
          out.write('\r');
        default:
          // `\\`, `\'`, `\"`, `\$` and friends: the escaped character itself.
          out.write(next);
      }
    } else {
      out.write(char);
    }
  }
  return out.toString();
}

/// [text] with the leading indentation of every line removed: the comparison
/// form for the emitted literal, which may re-indent the assembled text when it
/// writes it into the part file (Dart also strips a multi-line literal's base
/// indentation, which this undoes too).
String _dedented(String text) => text
    .split('\n')
    .map((String line) => line.replaceFirst(RegExp(r'^[ \t]+'), ''))
    .join('\n');

void main() {
  // ---------------------------------------------------------------------------
  // 1. The annotation surface: `instructions:` is now an optional preamble.
  // ---------------------------------------------------------------------------

  group('section 1 annotation surface: @A2uiGenCatalog', () {
    late LibraryElement annotationLibrary;

    setUpAll(() async {
      annotationLibrary = await resolveSyntheticLibraryWith(
        const <SyntheticFile>[
          SyntheticFile(
            kA2uiAnnotationCanonicalUri,
            _kSection1AnnotationStandIns,
          ),
          SyntheticFile(kA2uiGenNodeCanonicalUri, kCanonicalA2uiGenNodeStandIn),
          SyntheticFile(
            'package:a2uigen_annotation/a2uigen_annotation.dart',
            _kSection1Barrel,
          ),
        ],
        entryUri: kA2uiAnnotationCanonicalUri,
      );
    });

    test('the catalog declares an optional String? preamble — the only human '
        'text', () {
      final InterfaceElement catalog = classNamed(
        annotationLibrary,
        'A2uiGenCatalog',
      );
      final FieldElement? preamble = catalog.getField('preamble');
      expect(
        preamble,
        isNotNull,
        reason:
            '§1: @A2uiGenCatalog gains `preamble:` — the renamed optional human '
            'text (persona / tone / prohibitions), never a component retelling',
      );
      expect(preamble!.type.getDisplayString(), 'String?');
    });

    test('only id and components are required', () {
      final InterfaceElement catalog = classNamed(
        annotationLibrary,
        'A2uiGenCatalog',
      );
      final ConstructorElement? ctor = catalog.constructors.firstWhereOrNull(
        (ConstructorElement c) => c.name == 'new',
      );
      expect(ctor, isNotNull, reason: 'the unnamed const constructor remains');
      final Map<String, bool> requiredness = <String, bool>{
        for (final FormalParameterElement parameter in ctor!.formalParameters)
          parameter.name!: parameter.isRequired,
      };
      expect(
        requiredness,
        <String, bool>{
          'id': true,
          'components': true,
          // §1: the old prompt is gone, so nothing may REQUIRE it.
          'instructions': false,
          'preamble': false,
          'functions': false,
          'title': false,
          'description': false,
          'protocolVersion': false,
        },
        reason:
            'preamble is optional (a catalog with no human text still assembles '
            'a complete prompt) and the legacy instructions alias is optional '
            'too; a required `instructions:` is the old contract',
      );
    });
  });

  // ---------------------------------------------------------------------------
  // 2. The assembled text: section order.
  // ---------------------------------------------------------------------------

  group('assembled instructions: stable section order', () {
    late String text;

    setUpAll(() async {
      text = await _assembled(
        'AssembledCatalogDefinition',
        definitions: <String>[
          _definition(
            'AssembledCatalogDefinition',
            id: 'assembled-catalog',
            preamble: 'Be terse. Never invent a field.',
          ),
        ],
      );
    });

    test('preamble, then the protocol fragment, then components, then '
        'functions', () {
      _expectOrder(text, <String>[
        'Be terse. Never invent a field.',
        '@path',
        'Table',
        'Card',
        'formatPrice',
        'openUrl',
      ]);
    });

    test('the protocol fragment is generator-owned: @path (not path), the '
        '@call form, and that a binding re-renders the component', () {
      expect(
        text,
        contains('@path'),
        reason: '§1.2: the binding spelling is `@path`, not `path`',
      );
      expect(text, contains('@call'), reason: '§1.2: the @call form');
      expect(
        text.toLowerCase(),
        anyOf(contains('re-render'), contains('rerender')),
        reason: '§1.2: a bound prop re-renders the component',
      );
      // NOTE: no assertion here that the plain `path` spelling is *contrasted*.
      // §1.2 ("`@path`, а не `path`") binds which spelling the fragment teaches as
      // the binding, not whether it also names the wrong one — and a fragment that
      // shows `{"path": ...}` as a counter-example would trip any such check.
    });

    test(
      'the preamble is preserved verbatim and is not a component retelling',
      () {
        expect(text, contains('Be terse. Never invent a field.'));
        expect(
          text,
          isNot(contains('Build screens from these components:')),
          reason: 'the retired hand-written prompt must not be re-derived',
        );
      },
    );
  });

  // ---------------------------------------------------------------------------
  // 3. The component blocks.
  // ---------------------------------------------------------------------------

  group('assembled instructions: each component block carries its contract', () {
    late CatalogModel catalog;
    late String text;

    setUpAll(() async {
      final LibraryElement library = await _resolveHost(<String>[
        _definition(
          'ComponentsCatalogDefinition',
          id: 'components-catalog',
          preamble: 'Be terse.',
        ),
      ]);
      catalog = PropsGenerator().resolveCatalog(
        _class(library, 'ComponentsCatalogDefinition'),
      );
      text = _instructionsOf(catalog);
    });

    test('the contract name and the component description appear', () {
      expect(text, contains('Table'));
      expect(text, contains('A data table.'));
      expect(text, contains('Card'));
      expect(text, contains('A card container.'));
    });

    test('a prop line states requiredness', () {
      expect(
        _lineNaming(text, 'columns').toLowerCase(),
        contains('required'),
        reason:
            '§1.3: the prop line carries requiredness (`columns` is a '
            'required parameter)',
      );
      expect(
        _lineNaming(text, 'align').toLowerCase(),
        isNot(contains('required')),
        reason: 'an optional prop must not be described as required',
      );
    });

    test('a prop line carries its description', () {
      expect(_lineNaming(text, 'columns'), contains('Column headers'));
      expect(_lineNaming(text, 'align'), contains('How the cells align'));
    });

    test('an enum prop lists its WIRE values', () {
      final String window = _window(text, 'align', after: 'A data table.');
      expect(window, contains('left'));
      expect(window, contains('right'));
    });

    test('a writable prop says so', () {
      expect(
        _lineNaming(text, 'query').toLowerCase(),
        contains('writable'),
        reason: '§1.3: writable is part of the prop contract the model needs',
      );
    });

    test('a child prop and a children prop are both described', () {
      expect(
        _lineNaming(text, 'header', after: 'A card container.').toLowerCase(),
        contains('child'),
      );
      expect(
        // `cells` also sits inside the Table block's "How the cells align", so the
        // scan starts at the Card block.
        _lineNaming(text, 'cells', after: 'A card container.').toLowerCase(),
        contains('child'),
      );
    });

    test('an action prop is described as an action', () {
      expect(_lineNaming(text, 'onPress').toLowerCase(), contains('action'));
    });

    test('a component the catalog does not register is not described', () {
      // The library also declares PanelComponent; the registry lists only Table
      // and Card, so nothing about Panel may reach the text.
      expect(text, isNot(contains('A short heading')));
      expect(text, isNot(contains('PanelComponent')));
      expect(text, isNot(contains('PanelProps')));
    });

    test('a call prop carries the whitelist', () {
      final String line = _lineNaming(text, 'command');
      // The generator emits the callable name verbatim from the spec
      // (`call: formatPrice`), so the needle must be matched case-sensitively —
      // lowercasing the line would make `formatPrice` unreachable.
      expect(
        line,
        anyOf(contains('formatPrice'), contains('@call')),
        reason:
            '§1.3: the prop block carries the action / call information, and '
            'naming the whitelisted callable is what makes a whitelist usable to '
            'the model',
      );
    });

    test('a whitelisted callable is named in its block AND gets a function '
        'block', () {
      // `formatPrice` is both the whitelist target of `CardProps.command` and a
      // registered function, so the assembly must mention it twice: the call
      // slot needs the name, the function block needs the signature.
      int occurrences = 0;
      for (
        int at = text.indexOf('formatPrice');
        at >= 0;
        at = text.indexOf('formatPrice', at + 1)
      ) {
        occurrences++;
      }
      expect(
        occurrences,
        greaterThanOrEqualTo(2),
        reason:
            'the component block and the function block both need the '
            'callable name.\n---- assembled ----\n$text\n-----------------------',
      );
    });

    test('allowedParents and allowedChildren appear when declared', () {
      expect(text, contains('Row'), reason: 'Card declares allowedParents');
      expect(text, contains('Divider'));
      expect(text, contains('Legend'), reason: 'Card declares allowedChildren');
      expect(
        _window(text, 'A card container.', width: 400).toLowerCase(),
        anyOf(contains('parent'), contains('child')),
      );
    });

    test('the block describes the contract, not the Dart classes', () {
      expect(
        text,
        isNot(contains('TableProps')),
        reason:
            'the block carries the agent-facing contract (names, props, '
            'constraints); Dart class names are not something the model can '
            'send on the wire',
      );
      expect(text, isNot(contains(r'$TableComponent')));
      expect(text, isNot(contains('@A2uiGenComponent')));
    });

    test('every registered component and every described prop appears '
        '(the §1 criterion, read off the models)', () {
      for (final PropsModel component in catalog.components) {
        expect(
          text,
          contains(component.componentName),
          reason: '${component.componentName} is registered but never named',
        );
        if (component.description != null) {
          expect(text, contains(component.description));
        }
        for (final PropFieldEntry field in component.fields) {
          expect(
            text,
            contains(field.name),
            reason: '${component.componentName}.${field.name} is missing',
          );
          if (field.description != null) {
            expect(
              text,
              contains(field.description),
              reason:
                  '${component.componentName}.${field.name} loses its '
                  'description — §1: editing a prop description must change the '
                  'assembled text',
            );
          }
          for (final String wire in field.enumWireValues) {
            expect(text, contains(wire));
          }
        }
      }
      for (final FunctionModel function in catalog.functions) {
        expect(text, contains(function.functionName));
        if (function.description != null) {
          expect(text, contains(function.description));
        }
        for (final PropFieldEntry arg in function.fields) {
          expect(text, contains(arg.name));
          if (arg.description != null) {
            expect(text, contains(arg.description));
          }
        }
      }
    });
  });

  // ---------------------------------------------------------------------------
  // 4. The function blocks.
  // ---------------------------------------------------------------------------

  group('assembled instructions: each function block carries its contract', () {
    late String text;

    setUpAll(() async {
      text = await _assembled(
        'FunctionsCatalogDefinition',
        definitions: <String>[
          _definition(
            'FunctionsCatalogDefinition',
            id: 'functions-catalog',
            preamble: 'Be terse.',
          ),
        ],
      );
    });

    test('the function block names its return type', () {
      // Case-insensitive: the block may spell the declared Dart type (`String`)
      // or the wire one (`string`).
      expect(
        _window(text, 'Formats an amount as currency.').toLowerCase(),
        contains('string'),
        reason: '§1.4: the function block carries the return type',
      );
      expect(
        _window(text, 'Opens a URL in the browser.').toLowerCase(),
        anyOf(contains('void'), contains('nothing'), contains('no value')),
        reason: 'openUrl returns void — the block says so',
      );
    });

    test('the function block lists its args', () {
      final String block = _window(text, 'Formats an amount as currency.');
      expect(block, contains('value'), reason: 'the arg name');
      expect(block, contains('The amount'), reason: 'and its description');
      expect(block, contains('currency'));
      expect(block, contains('ISO 4217 code'));
    });

    test('the function block carries allowedCallers when declared', () {
      expect(
        _window(text, 'Formats an amount as currency.').toLowerCase(),
        anyOf(
          contains('agentonly'),
          contains('agent only'),
          contains('caller'),
        ),
        reason: '§1.4: formatPrice declares allowedCallers: agentOnly',
      );
      expect(
        _window(text, 'Opens a URL in the browser.').toLowerCase(),
        isNot(anyOf(contains('agentonly'), contains('agent only'))),
        reason:
            'openUrl declares no allowedCallers: its block must not claim a '
            'caller restriction the contract does not have',
      );
    });

    test('the function block carries requiresUserActivation when declared', () {
      final String block = _window(
        text,
        'Opens a URL in the browser.',
      ).toLowerCase();
      expect(
        block,
        anyOf(contains('requiresuseractivation'), contains('user activation')),
        reason: '§1.4: requiresUserActivation rides the function block',
      );
      expect(
        block,
        contains('the url to open'),
        reason: 'and it lists the args like a component block lists props',
      );
    });
  });

  // ---------------------------------------------------------------------------
  // 5. The protocol fragment belongs to the generator: one text per protocol
  //    version, embedded identically in every catalog.
  // ---------------------------------------------------------------------------

  group('the protocol fragment is shared, not copied per catalog', () {
    late String first;
    late String second;

    setUpAll(() async {
      final LibraryElement library = await _resolveHost(<String>[
        _definition(
          'AlphaCatalogDefinition',
          id: 'alpha-catalog',
          preamble: 'Be terse.',
          components: 'components: [PanelComponent.spec, TableComponent.spec]',
          functions: 'functions: [ShowToastFunction.spec]',
        ),
        _definition(
          'BetaCatalogDefinition',
          id: 'beta-catalog',
          preamble: 'Always answer in English.',
          components: 'components: [PanelComponent.spec, CardComponent.spec]',
          functions: 'functions: [OpenUrlFunction.spec]',
        ),
      ]);
      first = _instructionsOf(
        PropsGenerator().resolveCatalog(
          _class(library, 'AlphaCatalogDefinition'),
        ),
      );
      second = _instructionsOf(
        PropsGenerator().resolveCatalog(
          _class(library, 'BetaCatalogDefinition'),
        ),
      );
    });

    test('two catalogs of one protocol version embed the same fragment', () {
      final String fragmentA = _protocolFragment(
        first,
        preamble: 'Be terse.',
        firstContract: 'Panel',
      );
      final String fragmentB = _protocolFragment(
        second,
        preamble: 'Always answer in English.',
        firstContract: 'Panel',
      );
      expect(fragmentA, isNotEmpty);
      expect(
        fragmentA,
        fragmentB,
        reason:
            '§1.2: the protocol text is generator-owned — one text per protocol '
            'version, not a per-catalog copy the app has to keep in sync',
      );
    });

    test('only the human text differs between the two catalogs', () {
      expect(first, contains('Be terse.'));
      expect(first, isNot(contains('Always answer in English.')));
      expect(second, contains('Always answer in English.'));
      expect(second, isNot(contains('Be terse.')));
    });
  });

  // ---------------------------------------------------------------------------
  // 6. Assembly follows the registry.
  // ---------------------------------------------------------------------------

  group('the assembly is per catalog, from the registered contracts', () {
    late String tablesOnly;
    late String panelOnly;

    setUpAll(() async {
      final LibraryElement library = await _resolveHost(<String>[
        _definition(
          'TablesOnlyCatalogDefinition',
          id: 'tables-only',
          preamble: 'Be terse.',
          functions: 'functions: [FormatPriceFunction.spec]',
        ),
        _definition(
          'PanelOnlyCatalogDefinition',
          id: 'panel-only',
          preamble: 'Be terse.',
          components: 'components: [PanelComponent.spec]',
          functions: 'functions: [ShowToastFunction.spec]',
        ),
      ]);
      tablesOnly = _instructionsOf(
        PropsGenerator().resolveCatalog(
          _class(library, 'TablesOnlyCatalogDefinition'),
        ),
      );
      panelOnly = _instructionsOf(
        PropsGenerator().resolveCatalog(
          _class(library, 'PanelOnlyCatalogDefinition'),
        ),
      );
    });

    test('a catalog describes only its own components', () {
      expect(tablesOnly, contains('Table'));
      expect(tablesOnly, contains('Card'));
      expect(panelOnly, contains('Panel'));
      expect(
        panelOnly,
        isNot(contains('Column headers')),
        reason: 'Table is not registered: nothing about it belongs in the text',
      );
      expect(
        panelOnly,
        isNot(contains('A card container.')),
        reason: 'the same for Card',
      );
    });

    test('a catalog describes only its own functions', () {
      expect(panelOnly, contains('showToast'));
      expect(panelOnly, contains('Shows a toast message.'));
      expect(panelOnly, isNot(contains('openUrl')));
      expect(tablesOnly, isNot(contains('showToast')));
    });

    test(
      'a catalog with no preamble still assembles the whole contract text',
      () async {
        final String text = await _assembled(
          'BareCatalogDefinition',
          declarations: _kSimpleDeclarations,
          definitions: <String>[
            _definition(
              'BareCatalogDefinition',
              id: 'bare-catalog',
              components: 'components: [PanelComponent.spec]',
              functions: 'functions: [ShowToastFunction.spec]',
            ),
          ],
        );
        // The protocol fragment leads, then the component block, then the
        // function block. (`A short heading` is Panel's prop line — the anchor,
        // because the fragment itself may name no component.)
        _expectOrder(text, <String>['@path', 'showToast']);
        expect(text, contains('A short heading'));
      },
    );

    test(
      'the assembly is deterministic: two reads of one library agree',
      () async {
        final LibraryElement library = await _resolveHost(<String>[
          _definition(
            'DeterminismCatalogDefinition',
            id: 'determinism-catalog',
            preamble: 'Be terse.',
          ),
        ]);
        final String definitionName = 'DeterminismCatalogDefinition';
        final CatalogModel model = PropsGenerator().resolveCatalog(
          _class(library, definitionName),
        );
        final CatalogModel again = PropsGenerator().resolveCatalog(
          _class(library, definitionName),
        );
        expect(
          _instructionsOf(model),
          _instructionsOf(again),
          reason:
              'a stable text means a stable part file and a stable JSON diff',
        );
      },
    );
  });

  // ---------------------------------------------------------------------------
  // 7. The definition-class `instructions` getter is not read.
  // ---------------------------------------------------------------------------

  group('the definition-class instructions getter is no longer read', () {
    test('a getter value never reaches the assembled text', () async {
      final String text = await _assembled(
        'GetterCatalogDefinition',
        declarations: _kSimpleDeclarations,
        definitions: <String>[
          _definition(
            'GetterCatalogDefinition',
            id: 'getter-catalog',
            preamble: 'Be terse.',
            components: 'components: [PanelComponent.spec]',
            functions: 'functions: [ShowToastFunction.spec]',
            body: _kManualPromptGetter,
          ),
        ],
      );
      expect(
        text,
        isNot(contains('Build screens from these components:')),
        reason: '§1: the getter is not a source any more',
      );
      expect(text, isNot(contains('the table widget takes')));
      expect(
        text,
        contains('A short heading'),
        reason: 'the component facts come from the contract, not the getter',
      );
    });

    test(
      'the generated catalog stops forwarding `definition.instructions`',
      () async {
        final LibraryElement library = await _resolveHost(<String>[
          _definition(
            'EmissionCatalogDefinition',
            id: 'emission-catalog',
            preamble: 'Be terse.',
            components: 'components: [PanelComponent.spec]',
            functions: 'functions: [ShowToastFunction.spec]',
            body: _kManualPromptGetter,
          ),
        ], declarations: _kSimpleDeclarations);
        final String generated = PropsGenerator().generateLibrary(library);
        expect(
          generated,
          isNot(contains('instructions: definition.instructions')),
          reason:
              '§1: the part used to forward the hand-written getter, which is how '
              'the Dart catalog and the catalog JSON drifted apart',
        );
        expect(generated, contains('instructions:'));
      },
    );
  });

  // ---------------------------------------------------------------------------
  // 8. D19: preamble vs instructions are mutually exclusive.
  // ---------------------------------------------------------------------------

  group('catalog instructions/preamble conflicts (D19)', () {
    test('a `preamble:` value plus an `instructions:` value is a build error', () async {
      final LibraryElement library = await _resolveHost(<String>[
        _definition(
          'BothPreamblesCatalogDefinition',
          id: 'both-preambles-catalog',
          preamble: 'Be terse.',
          legacyInstructions: 'Always answer in English.',
          components: 'components: [PanelComponent.spec]',
          functions: 'functions: []',
        ),
      ], declarations: _kSimpleDeclarations);
      expect(
        () => PropsGenerator().resolveCatalog(
          _class(library, 'BothPreamblesCatalogDefinition'),
        ),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (InvalidGenerationSourceError e) => e.message,
            'message',
            allOf(
              contains('BothPreamblesCatalogDefinition'),
              contains('preamble'),
              contains('instructions'),
            ),
          ),
        ),
        reason:
            'D19: preamble and instructions fill one slot; declaring both is a '
            'build error',
      );
    });

    test('an `instructions:` value alone is the exact catalog text (D19)', () async {
      // D19: `instructions` is the exact catalog document text, not a preamble.
      final String text = await _assembled(
        'ExactInstructionsCatalogDefinition',
        declarations: _kSimpleDeclarations,
        definitions: <String>[
          _definition(
            'ExactInstructionsCatalogDefinition',
            id: 'exact-instructions-catalog',
            legacyInstructions: 'Exact catalog instructions.',
            components: 'components: [PanelComponent.spec]',
            functions: 'functions: [ShowToastFunction.spec]',
          ),
        ],
      );
      expect(text, equals('Exact catalog instructions.'));
    });
  });

  // ---------------------------------------------------------------------------
  // 9. The generated Dart catalog carries the assembled text.
  // ---------------------------------------------------------------------------

  group('the generated catalog embeds the assembled text', () {
    late String generated;
    late String assembled;

    setUpAll(() async {
      final LibraryElement library = await _resolveHost(<String>[
        _definition(
          'EmbedCatalogDefinition',
          id: 'embed-catalog',
          preamble: 'Be terse.',
          components: 'components: [PanelComponent.spec]',
          functions: 'functions: [ShowToastFunction.spec]',
        ),
      ], declarations: _kSimpleDeclarations);
      assembled = _instructionsOf(
        PropsGenerator().resolveCatalog(
          _class(library, 'EmbedCatalogDefinition'),
        ),
      );
      generated = PropsGenerator().generateLibrary(library);
    });

    test('every assembled line reaches the part file', () {
      // Read off the DECODED literal, so no escaping spelling (`\$`, `\'`, a raw
      // literal) can make a present line look absent. The whole-text equality is
      // pinned by the next test; this one only makes a partial emission name the
      // line that got lost.
      final String emitted = _dedented(_emittedInstructions(generated));
      final List<String> lines = _dedented(assembled)
          .split('\n')
          .where((String line) => line.trim().isNotEmpty)
          .toList();
      expect(lines, isNotEmpty, reason: 'the assembly produced no text');
      for (final String line in lines) {
        expect(
          emitted,
          contains(line),
          reason: 'the generated catalog text loses an assembled line: "$line"',
        );
      }
    });

    test('the emitted literal decodes to exactly the assembled text', () {
      expect(
        _dedented(_emittedInstructions(generated)),
        _dedented(assembled),
        reason:
            '§1: ONE assembled text feeds the generated Dart catalog — the same '
            'string the catalog JSON carries',
      );
    });

    test('the §1 change leaves the registry and composition shape alone', () {
      expect(
        generated,
        contains(
          'final List<ComponentImplementation> a2uiEmbedCatalogComponents =',
        ),
      );
      expect(
        generated,
        contains('<ComponentImplementation>[PanelComponent()]'),
      );
      expect(
        generated,
        contains('<FunctionImplementation>[ShowToastFunction()]'),
      );
      expect(generated, contains('CatalogImplementation('));
      expect(generated, contains('definitions:'));
    });
  });

  // ---------------------------------------------------------------------------
  // 10. The §1 criterion: editing a prop description updates the catalog with
  //     the catalog file itself unchanged.
  // ---------------------------------------------------------------------------

  group('a prop description edit updates the catalog, not the catalog file', () {
    const String definition = 'DriftCatalogDefinition';
    final String before = _kSimpleDeclarations;
    final String after = _kSimpleDeclarations.replaceFirst(
      'A short heading',
      'The heading shown above the panel',
    );

    test('the assembled text and the emitted literal both follow the '
        'description', () async {
      final String catalogSource = _definition(
        definition,
        id: 'drift-catalog',
        preamble: 'Be terse.',
        components: 'components: [PanelComponent.spec]',
        functions: 'functions: [ShowToastFunction.spec]',
      );
      // The catalog source is the SAME string in both runs: nothing in the
      // catalog changes, only the prop's `description:`.
      final LibraryElement oldLibrary = await _resolveHost(<String>[
        catalogSource,
      ], declarations: before);
      final LibraryElement newLibrary = await _resolveHost(<String>[
        catalogSource,
      ], declarations: after);
      final String oldText = _instructionsOf(
        PropsGenerator().resolveCatalog(_class(oldLibrary, definition)),
      );
      final CatalogModel newModel = PropsGenerator().resolveCatalog(
        _class(newLibrary, definition),
      );
      final String newText = _instructionsOf(newModel);

      expect(oldText, contains('A short heading'));
      expect(oldText, isNot(contains('The heading shown above the panel')));
      expect(newText, contains('The heading shown above the panel'));
      expect(
        newText,
        isNot(contains('A short heading')),
        reason:
            '§1: a prop description edit changes the instructions with no edit '
            'to the catalog file',
      );
      expect(
        _emittedInstructions(PropsGenerator().generateLibrary(newLibrary)),
        contains('The heading shown above the panel'),
        reason: 'and the generated Dart catalog follows the same text',
      );
    });
  });
}
