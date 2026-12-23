library;

import 'package:a2uigen/src/annotation_reader.dart';
import 'package:a2uigen/src/code_emitter.dart';
import 'package:a2uigen/src/element_reader.dart';
import 'package:a2uigen/src/props_generator.dart';
import 'package:a2uigen/src/props_model.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:collection/collection.dart';
import 'package:test/test.dart';

import 'synthetic_library.dart';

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

const String _kProtocolVersionEnum = '''
/// The `a2ui_core` protocol-version enum stand-in. Since D20 the resolver never
/// folds a definition-class `protocolVersion` getter: the enum exists here only
/// so the ignored-getter fixtures compile.
enum A2uiProtocolVersion {
  v1_0('1.0');

  const A2uiProtocolVersion(this.semverValue);

  final String semverValue;
}
''';

const String _kBaseShells = '''
abstract class \$PanelComponent extends ComponentImplementation {}
''';

const String _kPanelDeclarations = '''
@A2uiGenComponent('Panel', allowedChildren: [])
class PanelComponent extends \$PanelComponent {
  const PanelComponent();

  static Widget build({
    /// Heading
    required String? title,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}
''';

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

String _host(String definitionSource, {String preamble = ''}) =>
    '''
$_kSdkShells
$_kBaseShells
$_kPanelDeclarations
$preamble
$definitionSource
''';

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

CatalogModel _readCatalogModel(LibraryElement library) =>
    PropsGenerator().resolveCatalog(_catalogDefinition(library));

void main() {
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
        'String?',
        reason:
            'the legacy instructions field is optional now — a catalog that '
            'only spells `preamble:` must keep compiling',
      );
      expect(
        catalog.getField('preamble')!.type.getDisplayString(),
        'String?',
        reason: 'section 1 renames the human text to `preamble`',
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

      final Map<String, bool> requiredness = <String, bool>{
        for (final FormalParameterElement parameter in ctor.formalParameters)
          parameter.name!: parameter.isRequired,
      };
      expect(
        requiredness,
        <String, bool>{
          'id': true,

          'instructions': false,
          'preamble': false,
          'components': true,
          'functions': false,
          'title': false,
          'description': false,
          'protocolVersion': false,
        },
        reason:
            'the Step-2 fields are optional named parameters; section 1 makes '
            'the catalog text optional too (a catalog with no human preamble '
            'still assembles a complete prompt)',
      );
    });
  });

  group('catalog parsing: annotation metadata is the only source', () {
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

      expect(
        model.instructions,
        contains('Emit Panel components.'),
        reason:
            'the declared catalog text survives as the preamble of the '
            'assembled instructions (pinned in full by '
            'catalog_instructions_test.dart)',
      );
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

  group('catalog parsing: definition-class getters are not a source (D20)', () {
    test('literal title/description getters are ignored when the annotation '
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
        isNull,
        reason:
            'D20: a literal `String get title => ...` on the definition class '
            'is NOT a metadata source — only @A2uiGenCatalog(title:) is',
      );
      expect(
        model.description,
        isNull,
        reason:
            'D20: the literal `String get description => ...` getter is '
            'ignored too; the field is absent, not guessed',
      );
      expect(
        model.protocolVersion,
        isNull,
        reason: 'no annotation field and no getter: null',
      );
    });

    test(
      'an A2uiProtocolVersion.v1_0 getter is not folded into a semver',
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
          isNull,
          reason:
              'D20: the `A2uiProtocolVersion` enum-constant getter is no '
              'longer read off the declaration AST — a catalog that wants a '
              'version must spell `protocolVersion:` on the annotation',
        );
      },
    );

    test('a same-named getter is neither read nor executed', () async {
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
        reason: 'the throwing getter is never read, so never runs',
      );
      expect(
        model.description,
        isNull,
        reason:
            'D20: the literal sibling is not read either — there is no '
            'per-getter fold left to keep',
      );
    });
  });

  group('catalog parsing: the annotation is the only metadata source', () {
    test('annotation fields are used even when the class declares same-named '
        'getters', () async {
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
            'the @A2uiGenCatalog annotation is the ONLY source: the getter '
            'value never surfaces, not even as a tie-break',
      );
      expect(
        model.description,
        'Annotation description',
        reason: 'same for description',
      );
      expect(model.protocolVersion, '1.0', reason: 'same for protocolVersion');
    });

    test(
      'an absent annotation field does not fall through to a getter',
      () async {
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
          reason: 'the declared annotation field is the value',
        );
        expect(
          model.description,
          isNull,
          reason:
              'D20: an undeclared description reads null — it does NOT fall '
              'through to the literal getter',
        );
        expect(
          model.protocolVersion,
          isNull,
          reason:
              'D20: an undeclared protocolVersion reads null — the '
              'enum-constant getter is no longer folded to a semver',
        );
      },
    );
  });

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

        expect(generated, contains("id: 'plain-catalog'"));
        expect(
          generated,
          isNot(contains('definition.id')),
          reason: 'the definition-class `id` getter is not read',
        );

        expect(
          generated,
          isNot(contains('instructions: definition.instructions')),
          reason: 'the definition-class `instructions` getter is not read',
        );

        for (final String field in <String>['title', 'description']) {
          expect(
            generated,
            isNot(contains('$field: definition.$field')),
            reason: 'D20: the `$field` getter is not forwarded',
          );
        }
        expect(
          generated,
          contains('Emit Panel components.'),
          reason:
              'the declared catalog text survives as the preamble, and '
              '§1.3: the assembly names the registered component',
        );
        expect(generated, contains('Panel'));
        expect(
          generated,
          isNot(contains('const List<ComponentImplementation>')),
          reason: 'DECIDED: the registry is final, not const — unchanged',
        );
      },
    );

    test('CatalogModel stays constructible without the metadata fields '
        '(existing call sites compile)', () {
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

  group('emission: annotation metadata is written into the composition', () {
    test('title/description/protocolVersion reach the generated literals and '
        'the same-named getters never surface', () async {
      final LibraryElement library = await _resolveHost('''
@A2uiGenCatalog(
  id: 'emitted-catalog',
  instructions: 'Emit Panel components.',
  title: 'Emitted title',
  description: 'Emitted description',
  protocolVersion: '1.0',
  components: [PanelComponent.spec],
)
class EmittedCatalogDefinition {
  const EmittedCatalogDefinition();

  String get title => 'Getter title';
  String get description => 'Getter description';
  A2uiProtocolVersion get protocolVersion => A2uiProtocolVersion.v1_0;
}
''', preamble: _kProtocolVersionEnum);
      final String generated = PropsGenerator().generateLibrary(library);
      expect(
        generated,
        contains("title: 'Emitted title'"),
        reason: 'the annotation value is written into the composition',
      );
      expect(generated, contains("description: 'Emitted description'"));
      expect(
        generated,
        contains("A2uiProtocolVersion.tryParseSemVer('1.0')"),
        reason:
            'the annotation semver STRING is mapped to A2uiProtocolVersion '
            'at emission time',
      );

      expect(generated, isNot(contains('Getter title')));
      expect(generated, isNot(contains('Getter description')));
      for (final String field in <String>[
        'id',
        'title',
        'description',
        'protocolVersion',
      ]) {
        expect(
          generated,
          isNot(contains('definition.$field')),
          reason:
              'D20: the composition never forwards `$field` off the '
              'definition class',
        );
      }
    });
  });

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
