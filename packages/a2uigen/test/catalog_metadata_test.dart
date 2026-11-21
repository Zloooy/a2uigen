/// Contract tests for the Step-2 `@A2uiGenCatalog` metadata surface: the optional
/// `title` / `description` / `protocolVersion` fields that map to the catalog
/// document fields, and the metadata source-of-truth order the plan binds:
///
/// 1. the `@A2uiGenCatalog` annotation fields are the PRIMARY source;
/// 2. literal definition-class getters (`String get title => '…'`,
///    `String get description => '…'`,
///    `A2uiProtocolVersion get protocolVersion => A2uiProtocolVersion.v1_0`)
///    are the FALLBACK, read through the AST / element model ONLY — user code
///    is never executed, and a non-literal getter is never guessed;
/// 3. explicit CLI overrides live in `catalog_export_cli_test.dart` (not here).
///
/// `protocolVersion` is a **String semver** on the annotation (`'1.0'`) for
/// const-friendliness; the exporter maps it to `A2uiProtocolVersion`. The
/// literal-getter fallback may see the `A2uiProtocolVersion.v1_0` enum
/// constant, which folds to the bare semver `'1.0'`.
///
/// ## The API contract these tests pin (Step 2, implementation pending)
///
/// * `package:a2uigen_annotation`'s `A2uiGenCatalog` gains
///   `final String? title; final String? description; final String?
///   protocolVersion;` — optional named constructor parameters defaulting to
///   null, so every existing `@A2uiGenCatalog(id:, instructions:, components:,
///   functions:)` usage stays source-compatible.
/// * The parsed catalog model — `CatalogModel` (`lib/src/code_emitter.dart`),
///   produced by `PropsGenerator`'s catalog parsing — carries the same three
///   nullable fields, defaulted to null so every existing construction site
///   (`code_emitter_test.dart`'s `CatalogModel(catalogId:, instructions:,
///   definitionClassName:, components:, functions:)`) compiles unchanged.
/// * `PropsGenerator` exposes the parsed [CatalogModel] through
///   `readCatalogForTest(InterfaceElement definition)` — the reader-side
///   surface these tests drive directly, so the metadata is asserted on the
///   MODEL, never string-scraped off the part file.
///
/// Harness: the synthetic-library harness of `synthetic_library.dart` — the
/// canonical-URI annotation stand-ins (whose `A2uiGenCatalog` mirrors the
/// published Step-2 shape) plus the trusted `package:a2ui_core` shells, exactly
/// as `props_generator_test.dart`'s `resolveGeneratorHost` lays them out. The
/// real-package end-to-end (the exported JSON document) is pinned by
/// `catalog_json_export_test.dart` group 6; these tests pin the reader/model
/// layer.
///
/// These tests FAIL until the implementation lands — that is the point. They
/// are not weakened: the assertions are the acceptance criteria.
library;

import 'package:a2uigen/src/annotation_reader.dart';
import 'package:a2uigen/src/code_emitter.dart';
import 'package:a2uigen/src/element_reader.dart';
import 'package:a2uigen/src/props_generator.dart';
import 'package:a2uigen/src/props_model.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:collection/collection.dart';
import 'package:flutter_test/flutter_test.dart';

import 'synthetic_library.dart';

// -----------------------------------------------------------------------------
// The harness: the same layout `props_generator_test.dart`'s
// `resolveGeneratorHost` builds — canonical-URI annotation stand-ins + barrel +
// the trusted core file — so the canonical checkers match the host's
// annotations and the catalog parsing runs over the resolved element.
// -----------------------------------------------------------------------------

/// The SDK shells the fixtures' `build`/`call` signatures mention (empty
/// shells: the reader matches names, not members). The
/// `ComponentImplementation`/`FunctionImplementation` bases ride in
/// [a2uiBaseStandIns] under the trusted `package:a2ui_core` URI (the host
/// imports it); the host declares the remaining shells itself.
const String _kSdkShells =
    '''
import 'package:a2ui_core/a2ui_core.dart';

class BuildContext {}

class Widget {}

class ChildWidgetBuilder {}

/// The plain-named context type the `@A2uiGenFunction` class's `call` method's
/// second positional parameter must be — recognized by *declared name*.
class DataContext {}

/// The `a2ui_core` validator result — the reader's return-type check
/// recognizes it by *declared name* (structural, like `DataContext`).
class ValidationResult {
  final bool valid;
  const ValidationResult(this.valid);
}

$a2uiBaseStandIns
''';

/// The `a2ui_core` protocol-version enum stand-in the literal-getter fixtures
/// spell (`A2uiProtocolVersion.v1_0`). Declared in the HOST: the fallback
/// reads it structurally by declared class name + member name, the same route
/// the `A2uiReturnType` / `AllowedCallers` annotation enums ride.
const String _kProtocolVersionEnum = '''
/// The `a2ui_core` protocol-version enum stand-in: the getter fallback folds
/// `A2uiProtocolVersion.v1_0` to the bare semver `'1.0'` by *member name*.
enum A2uiProtocolVersion {
  v1_0('1.0');

  const A2uiProtocolVersion(this.semverValue);

  final String semverValue;
}
''';

/// The generated `$`-base shell the leaf `Panel` component extends.
const String _kBaseShells = '''
abstract class \$PanelComponent extends ComponentImplementation {}
''';

/// The leaf Panel component declaration every catalog fixture reuses: one
/// `@A2uiGenProps` class, one `@A2uiGenComponent` class with the static `build`, so
/// the catalog parsing has a real component to register and the catalog half
/// of the pipeline is exercised end to end.
const String _kPanelDeclarations = '''
@A2uiGenProps()
abstract class PanelProps({
  @A2uiGenProp(description: 'Heading')
  required final String? title,
});
@A2uiGenComponent('Panel', allowedChildren: [])
class PanelComponent extends \$PanelComponent {
  const PanelComponent();

  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    PanelProps props,
  ) => throw UnimplementedError();
}
''';

/// Resolves [hostSource] as a generator host beside the canonical-URI
/// annotation stand-ins and the trusted core file — byte-for-byte the layout
/// `props_generator_test.dart`'s `resolveGeneratorHost` builds.
///
/// [preamble] is inserted BEFORE [definitionSource] (a top-level helper or the
/// `A2uiProtocolVersion` enum a getter body references).
Future<LibraryElement> _resolveHost(
  String definitionSource, {
  String preamble = '',
}) {
  return resolveSyntheticLibraryWith(
    <SyntheticFile>[
      const SyntheticFile(
        kA2uiAnnotationCanonicalUri,
        kCanonicalAnnotationStandIns,
      ),
      const SyntheticFile(
        kA2uiGenNodeCanonicalUri,
        kCanonicalA2uiGenNodeStandIn,
      ),
      const SyntheticFile(
        'package:a2uigen_annotation/a2uigen_annotation.dart',
        kCanonicalAnnotationBarrel,
      ),
      const SyntheticFile(
        kA2uiCoreUri,
        '$kA2uiCoreRefStandIns\n$a2uiBaseStandIns',
      ),
      SyntheticFile(
        'package:my_app/lib/synthetic.dart',
        _host(definitionSource, preamble: preamble),
        importsCanonicalAnnotations: true,
      ),
    ],
    entryUri: 'package:my_app/lib/synthetic.dart',
    fullyResolveAllFiles: true,
  );
}

/// The full host source: the SDK shells, the `$`-base shell, the Panel
/// declarations, and [definitionSource] (the `@A2uiGenCatalog` definition class,
/// plus any getter bodies / top-level helpers it needs). [preamble] goes
/// BEFORE the definition class (a top-level helper or enum a getter body
/// references must be declared before use is at least readable in source
/// order).
String _host(String definitionSource, {String preamble = ''}) =>
    '''
$_kSdkShells
$_kBaseShells
$_kPanelDeclarations
$preamble
$definitionSource
''';

/// The single `@A2uiGenCatalog` definition class in [library], failing when the
/// fixture declares none (or more than one).
InterfaceElement _catalogDefinition(LibraryElement library) {
  final List<InterfaceElement> definitions = library.classes
      .where(
        (InterfaceElement klass) =>
            klass.name != null && klass.name!.endsWith('CatalogDefinition'),
      )
      .toList();
  expect(
    definitions,
    hasLength(1),
    reason: 'the fixture declares exactly one *CatalogDefinition class',
  );
  return definitions.single;
}

/// The [CatalogModel] the Step-2 catalog parsing produces for the single
/// `@A2uiGenCatalog` definition class in [library].
///
/// EXPECTED-RED until the implementation lands: neither
/// `PropsGenerator.readCatalogForTest` nor `CatalogModel`'s
/// `title` / `description` / `protocolVersion` exist yet, so this is a compile
/// error; once they exist, the parsing must fill them from the annotation
/// (primary) or the literal definition-class getters (fallback).
CatalogModel _readCatalogModel(LibraryElement library) =>
    // The Step-2 contract: the parsed catalog model carries the optional
    // metadata, nullable, defaulted so existing constructions stay source
    // compatible.
    PropsGenerator().readCatalogForTest(_catalogDefinition(library));

void main() {
  // ---------------------------------------------------------------------------
  // 1. Annotation surface pin: A2uiGenCatalog carries the Step-2 metadata,
  //    nullable and const-compatible, and the published fields are unchanged.
  // ---------------------------------------------------------------------------

  group('annotation surface: @A2uiGenCatalog metadata fields', () {
    late LibraryElement annotationLibrary;

    setUpAll(() async {
      annotationLibrary = await resolveSyntheticLibraryWith(
        const <SyntheticFile>[
          SyntheticFile(
            kA2uiAnnotationCanonicalUri,
            kCanonicalAnnotationStandIns,
          ),
          SyntheticFile(kA2uiGenNodeCanonicalUri, kCanonicalA2uiGenNodeStandIn),
          SyntheticFile(
            'package:a2uigen_annotation/a2uigen_annotation.dart',
            kCanonicalAnnotationBarrel,
          ),
        ],
        entryUri: kA2uiAnnotationCanonicalUri,
      );
    });

    test(
      'A2uiGenCatalog declares title/description/protocolVersion as String?',
      () {
        final InterfaceElement catalog = classNamed(
          annotationLibrary,
          'A2uiGenCatalog',
        );
        for (final String field in <String>[
          'title',
          'description',
          'protocolVersion',
        ]) {
          final FieldElement? element = catalog.getField(field);
          expect(
            element,
            isNotNull,
            reason:
                'A2uiGenCatalog must declare the optional metadata field '
                '"$field" (Step 2: it maps to the catalog document field)',
          );
          expect(
            element!.type.getDisplayString(),
            'String?',
            reason:
                'the metadata fields are nullable Strings — protocolVersion '
                'is a semver STRING on the annotation (const-friendly); the '
                'exporter maps it to A2uiProtocolVersion',
          );
        }
      },
    );

    test('the published fields keep their types (source compatibility)', () {
      final InterfaceElement catalog = classNamed(
        annotationLibrary,
        'A2uiGenCatalog',
      );
      expect(catalog.getField('id')!.type.getDisplayString(), 'String');
      expect(
        catalog.getField('instructions')!.type.getDisplayString(),
        'String',
      );
      expect(
        catalog.getField('components')!.type.getDisplayString(),
        'List<ComponentSpec>',
        reason:
            'components stays List<ComponentSpec> — the marker typing is '
            'the compile-time boundary for a wrong-kind entry',
      );
      expect(
        catalog.getField('functions')!.type.getDisplayString(),
        'List<FunctionSpec>',
      );
      // On analyzer 14.x, an unnamed constructor's name is 'new', not ''.
      final ConstructorElement? ctor = catalog.constructors.firstWhereOrNull(
        (ConstructorElement c) => c.name == 'new',
      );
      expect(ctor, isNotNull, reason: 'the unnamed const constructor remains');
      expect(
        ctor!.isConst,
        isTrue,
        reason:
            'the annotation stays const-constructible — the metadata '
            'fields are const-compatible (String literals)',
      );
      // The new parameters are OPTIONAL: id/instructions/components stay the
      // only required ones, so every existing usage compiles unchanged.
      final Map<String, bool> requiredness = <String, bool>{
        for (final FormalParameterElement parameter in ctor.formalParameters)
          parameter.name!: parameter.isRequired,
      };
      expect(
        requiredness,
        <String, bool>{
          'id': true,
          'instructions': true,
          'components': true,
          'functions': false,
          'title': false,
          'description': false,
          'protocolVersion': false,
        },
        reason:
            'the Step-2 fields are optional named parameters; the '
            'published requiredness is unchanged (backward compatible, no '
            'deprecation shims)',
      );
    });
  });

  // ---------------------------------------------------------------------------
  // 2. The catalog parsing carries the annotation metadata (primary source).
  // ---------------------------------------------------------------------------

  group('catalog parsing: annotation metadata is the primary source', () {
    test('title/description/protocolVersion declared on @A2uiGenCatalog reach '
        'the catalog model', () async {
      final LibraryElement library = await _resolveHost('''
@A2uiGenCatalog(
  id: 'metadata-catalog',
  instructions: 'Emit Panel components.',
  title: 'Annotation title',
  description: 'Annotation description',
  protocolVersion: '1.0',
  components: [PanelComponent.spec],
)
class MetadataCatalogDefinition {}
''');
      final CatalogModel model = _readCatalogModel(library);
      expect(model.catalogId, 'metadata-catalog');
      expect(model.instructions, 'Emit Panel components.');
      expect(
        model.title,
        'Annotation title',
        reason: 'the @A2uiGenCatalog(title:) value reaches the parsed model',
      );
      expect(
        model.description,
        'Annotation description',
        reason:
            'the @A2uiGenCatalog(description:) value reaches the parsed model',
      );
      expect(
        model.protocolVersion,
        '1.0',
        reason:
            'the semver STRING the annotation declares reaches the model '
            'verbatim (the exporter maps it to A2uiProtocolVersion)',
      );
    });

    test('a metadata catalog still registers its components (no parsing '
        'regression)', () async {
      final LibraryElement library = await _resolveHost('''
@A2uiGenCatalog(
  id: 'metadata-catalog',
  instructions: 'Emit Panel components.',
  title: 'Annotation title',
  description: 'Annotation description',
  protocolVersion: '1.0',
  components: [PanelComponent.spec],
)
class MetadataCatalogDefinition {}
''');
      final CatalogModel model = _readCatalogModel(library);
      expect(
        model.components.map((PropsModel m) => m.componentClassName),
        <String>['PanelComponent'],
        reason:
            'the metadata fields are additive: the components registry '
            'is read exactly as before',
      );
    });
  });

  // ---------------------------------------------------------------------------
  // 3. Absent metadata reads null (backward compatible).
  // ---------------------------------------------------------------------------

  group('catalog parsing: absent metadata reads null', () {
    test('a catalog declaring none of the metadata fields reads all three as '
        'null', () async {
      final LibraryElement library = await _resolveHost('''
@A2uiGenCatalog(
  id: 'plain-catalog',
  instructions: 'Emit Panel components.',
  components: [PanelComponent.spec],
)
class PlainCatalogDefinition {}
''');
      final CatalogModel model = _readCatalogModel(library);
      expect(model.catalogId, 'plain-catalog');
      expect(
        model.title,
        isNull,
        reason:
            'an undeclared title is null (the export omits the key) — '
            'NOT an empty string',
      );
      expect(
        model.description,
        isNull,
        reason: 'an undeclared description is null — NOT an empty string',
      );
      expect(
        model.protocolVersion,
        isNull,
        reason:
            'an undeclared protocolVersion is null — the exporter must '
            'not invent a version',
      );
    });
  });

  // ---------------------------------------------------------------------------
  // 4. Literal definition-class getter fallback (AST / element model only).
  // ---------------------------------------------------------------------------

  group('catalog parsing: literal definition-class getter fallback', () {
    test('literal title/description getters are read when the annotation '
        'declares none', () async {
      final LibraryElement library = await _resolveHost('''
@A2uiGenCatalog(
  id: 'literal-catalog',
  instructions: 'Emit Panel components.',
  components: [PanelComponent.spec],
)
class LiteralCatalogDefinition {
  const LiteralCatalogDefinition();

  String get title => 'Table catalog';
  String get description => 'A catalog for tables.';
}
''');
      final CatalogModel model = _readCatalogModel(library);
      expect(
        model.title,
        'Table catalog',
        reason:
            'the literal `String get title => ...` getter is the '
            'fallback source when the annotation declares none',
      );
      expect(
        model.description,
        'A catalog for tables.',
        reason:
            'the literal `String get description => ...` getter is the '
            'fallback source when the annotation declares none',
      );
      expect(
        model.protocolVersion,
        isNull,
        reason: 'no getter and no annotation field: null',
      );
    });

    test(
      'an A2uiProtocolVersion.v1_0 getter folds to the bare semver "1.0"',
      () async {
        final LibraryElement library = await _resolveHost('''
@A2uiGenCatalog(
  id: 'version-catalog',
  instructions: 'Emit Panel components.',
  components: [PanelComponent.spec],
)
class VersionCatalogDefinition {
  const VersionCatalogDefinition();

  A2uiProtocolVersion get protocolVersion => A2uiProtocolVersion.v1_0;
}
''', preamble: _kProtocolVersionEnum);
        final CatalogModel model = _readCatalogModel(library);
        expect(
          model.protocolVersion,
          '1.0',
          reason:
              'the enum-constant getter folds by DECLARED CLASS NAME + '
              'MEMBER NAME (the structural route the A2uiReturnType / '
              'AllowedCallers annotation enums ride) to the bare semver "1.0" '
              '(A2uiProtocolVersion.semverValue)',
        );
      },
    );

    test('the getters are read through the AST/element model only — the '
        'definition class is never instantiated', () async {
      // The class's `title` getter THROWS if it ever runs: the fallback must
      // read the literal off the declaration AST / element model. A runtime
      // execution of user code is a contract violation, and this fixture turns
      // it into a loud failure.
      final LibraryElement library = await _resolveHost('''
@A2uiGenCatalog(
  id: 'never-run-catalog',
  instructions: 'Emit Panel components.',
  components: [PanelComponent.spec],
)
class NeverRunCatalogDefinition {
  const NeverRunCatalogDefinition();

  String get title {
    throw StateError('user code must never be executed by the generator');
  }

  String get description => 'Literal description.';
}
''');
      final CatalogModel model = _readCatalogModel(library);
      expect(
        model.title,
        isNull,
        reason:
            'a getter whose body is not a literal expression is NOT '
            'guessed and NOT executed — the value reads as null',
      );
      expect(
        model.description,
        'Literal description.',
        reason: 'the fold is per-getter: the literal description still reads',
      );
    });
  });

  // ---------------------------------------------------------------------------
  // 5. Non-literal getters are not guessed.
  // ---------------------------------------------------------------------------

  group('catalog parsing: non-literal getters are not guessed', () {
    test('a getter returning a non-literal expression is skipped while the '
        'literal sibling still exports', () async {
      final LibraryElement library = await _resolveHost('''
final List<String> _kTitles = <String>['Computed title'];

@A2uiGenCatalog(
  id: 'nonliteral-catalog',
  instructions: 'Emit Panel components.',
  components: [PanelComponent.spec],
)
class NonLiteralCatalogDefinition {
  const NonLiteralCatalogDefinition();

  String get title => _kTitles.first;
  String get description => 'Still exported.';
}
''');
      final CatalogModel model = _readCatalogModel(library);
      expect(
        model.title,
        isNull,
        reason:
            'a getter whose body references a variable is not a literal: '
            'the reader must NOT guess a value for it (and must not crash)',
      );
      expect(
        model.description,
        'Still exported.',
        reason:
            'the literal description getter still reaches the model — '
            'one unfoldable getter does not discard the foldable one',
      );
    });

    test(
      'a getter whose body is a String interpolation is not guessed',
      () async {
        final LibraryElement library = await _resolveHost('''
final String _kName = 'tables';

@A2uiGenCatalog(
  id: 'interp-catalog',
  instructions: 'Emit Panel components.',
  components: [PanelComponent.spec],
)
class InterpolationCatalogDefinition {
  const InterpolationCatalogDefinition();

  String get title => 'Catalog for \$_kName';
}
''');
        final CatalogModel model = _readCatalogModel(library);
        expect(
          model.title,
          isNull,
          reason: 'a genuinely interpolated body is not a constant: no guess',
        );
      },
    );
  });

  // ---------------------------------------------------------------------------
  // 6. Precedence: annotation field wins; annotation null falls through.
  // ---------------------------------------------------------------------------

  group('catalog parsing: metadata source-of-truth precedence', () {
    test(
      'the annotation field wins over a same-named literal getter',
      () async {
        final LibraryElement library = await _resolveHost('''
@A2uiGenCatalog(
  id: 'precedence-catalog',
  instructions: 'Emit Panel components.',
  title: 'From the annotation',
  description: 'Annotation description',
  protocolVersion: '1.0',
  components: [PanelComponent.spec],
)
class PrecedenceCatalogDefinition {
  const PrecedenceCatalogDefinition();

  String get title => 'From the getter';
  String get description => 'Getter description';
}
''');
        final CatalogModel model = _readCatalogModel(library);
        expect(
          model.title,
          'From the annotation',
          reason:
              'the @A2uiGenCatalog annotation is the PRIMARY source: a '
              'declared field beats the definition-class getter',
        );
        expect(
          model.description,
          'Annotation description',
          reason: 'same for description',
        );
        expect(
          model.protocolVersion,
          '1.0',
          reason: 'same for protocolVersion',
        );
      },
    );

    test(
      'an absent annotation field falls through to the literal getter',
      () async {
        // Per-field fallthrough: the annotation declares ONLY title; the
        // description/protocolVersion getters are consulted because those
        // annotation fields are null.
        final LibraryElement library = await _resolveHost('''
@A2uiGenCatalog(
  id: 'partial-catalog',
  instructions: 'Emit Panel components.',
  title: 'Annotation wins',
  components: [PanelComponent.spec],
)
class PartialCatalogDefinition {
  const PartialCatalogDefinition();

  String get title => 'Getter loses';
  String get description => 'Getter description';
  A2uiProtocolVersion get protocolVersion => A2uiProtocolVersion.v1_0;
}
''', preamble: _kProtocolVersionEnum);
        final CatalogModel model = _readCatalogModel(library);
        expect(
          model.title,
          'Annotation wins',
          reason: 'the declared annotation field wins over the getter',
        );
        expect(
          model.description,
          'Getter description',
          reason:
              'the undeclared description falls through to the literal '
              'getter — fallthrough is PER FIELD, not all-or-nothing',
        );
        expect(
          model.protocolVersion,
          '1.0',
          reason:
              'the undeclared protocolVersion falls through to the enum-'
              'constant getter and folds to the semver',
        );
      },
    );
  });

  // ---------------------------------------------------------------------------
  // 7. Additive / no regression: a no-metadata catalog generates exactly the
  //    part-file output the pre-Step-2 pipeline generated.
  // ---------------------------------------------------------------------------

  group('no-metadata catalogs generate unchanged (additive change)', () {
    test(
      'the catalog registry chunk is unaffected by the new fields',
      () async {
        final LibraryElement library = await _resolveHost('''
@A2uiGenCatalog(
  id: 'plain-catalog',
  instructions: 'Emit Panel components.',
  components: [PanelComponent.spec],
)
class PlainCatalogDefinition {}
''');
        final String generated = PropsGenerator().generateLibrary(library);
        // The pinned registry/composition spelling from code_emitter_test.dart:
        // unchanged by Step 2 — the composition still forwards the definition's
        // getters (which are absent/null here), and the registries keep their
        // final, instance-instantiating shape.
        expect(
          generated,
          contains(
            'final List<ComponentImplementation> a2uiPlainCatalogComponents =',
          ),
        );
        expect(
          generated,
          contains('<ComponentImplementation>[PanelComponent()]'),
        );
        expect(generated, contains('plainCatalogFrom('));
        expect(generated, contains('id: definition.id'));
        expect(generated, contains('instructions: definition.instructions'));
        expect(
          generated,
          isNot(contains('const List<ComponentImplementation>')),
          reason: 'DECIDED: the registry is final, not const — unchanged',
        );
      },
    );

    test('CatalogModel stays constructible without the metadata fields '
        '(existing call sites compile)', () {
      // The Step-2 fields must be OPTIONAL on the model too: the existing
      // `CatalogModel(catalogId:, instructions:, definitionClassName:,
      // components:, functions:)` spelling (code_emitter_test.dart) compiles
      // and reads null for all three.
      final CatalogModel model = CatalogModel(
        catalogId: 'hand-built',
        instructions: 'Emit nothing.',
        definitionClassName: 'HandBuiltCatalogDefinition',
        components: const <PropsModel>[],
      );
      expect(model.catalogId, 'hand-built');
      expect(model.title, isNull);
      expect(model.description, isNull);
      expect(model.protocolVersion, isNull);
    });
  });

  // ---------------------------------------------------------------------------
  // 8. The AST fold reads the metadata arguments off the annotation node
  //    (the route the reader takes when the constant cannot be computed).
  // ---------------------------------------------------------------------------

  group('AST fold: metadata arguments off the declaration node', () {
    test('AnnotationArgs for @A2uiGenCatalog fold the literal metadata '
        'arguments', () async {
      final LibraryElement library = await _resolveHost('''
@A2uiGenCatalog(
  id: 'ast-catalog',
  instructions: 'Emit Panel components.',
  title: 'AST title',
  description: 'AST description',
  protocolVersion: '1.0',
  components: [PanelComponent.spec],
)
class AstCatalogDefinition {}
''');
      final InterfaceElement definition = _catalogDefinition(library);
      final AnnotationArgs? args = AnnotationReader.classAnnotationArguments(
        ElementReader().declarationNode(definition),
        'A2uiGenCatalog',
      );
      expect(args, isNotNull, reason: 'the class carries @A2uiGenCatalog');
      expect(args!.fields['id'], 'ast-catalog');
      expect(
        args.fields['title'],
        'AST title',
        reason:
            'the AST fold (const_eval.evaluateExpression over the named '
            'arguments) folds the metadata string literals the same way it '
            'folds id/instructions',
      );
      expect(args.fields['description'], 'AST description');
      expect(args.fields['protocolVersion'], '1.0');
    });
  });
}
