/// Contract tests for the catalog JSON export feature (Step 1: tests first).
///
/// The feature is a library API plus a thin CLI:
///
/// ```dart
/// Future<CatalogJsonExportResult> generateCatalogJson({
///   required String projectDirectory,
///   required String outputDirectory,
///   List<String> catalogSelectors = const [],
///   bool pretty = true,
/// });
/// ```
///
/// It scans [projectDirectory] with an `AnalysisContextCollection` over the
/// real on-disk package config (NOT a build_runner builder — no `build.yaml`
/// registration), reuses `PropsReader` / `SchemaEmitter` / the catalog
/// resolution, builds the canonical `a2ui_core` `Catalog<ComponentApi,
/// FunctionApi>` and writes `catalog.json`-shaped documents through
/// `Catalog.toJson()`. No user code is executed: everything is read through
/// the AST / element model.
///
/// ## The result contract these tests pin
///
/// * `CatalogJsonExportResult.exports` — one entry per exported catalog.
/// * Each entry exposes `catalogId` (String), `definitionClassName` (String),
///   `sourcePath` (String, the definition's source file), and `outputPath`
///   (String, the written document).
/// * The library run function THROWS (the CLI turns the throw into a non-zero
///   exit + stderr diagnostic):
///   * `CatalogJsonExportException` — invalid arguments (missing package
///     config, no `@A2uiGenCatalog` found, a selector matching no catalog).
///     Carries a human-readable `message` and a `diagnostics` list.
///   * `CatalogJsonExportFailure` — a catalog that cannot be exported.
///     Carries the offending catalog's `sourcePath` and `message`.
///   The run fails as a whole: no partial output is written (no
///   partial-output mode is contracted here).
///
/// ## Output naming
///
/// Deterministic and collision-safe: the definition class name in snake_case
/// (`TableCatalogDefinition` → `table_catalog_definition.json`); on collision
/// the later catalog is disambiguated with a sanitized catalog-id suffix and
/// a warning is emitted through the optional `onWarning` sink. A different
/// catalog is never silently overwritten.
///
/// These tests FAIL until the implementation lands — that is the point. They
/// are not weakened: the assertions are the acceptance criteria.
///
/// Timeout: every test here does real `AnalysisContextCollection` work over an
/// on-disk fixture package (several groups resolve the full package per test),
/// which the default 30-second per-test budget cannot absorb when the whole
/// file runs at default concurrency. The library-level timeout below raises the
/// budget for the file; it changes no assertion.
@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';
import 'dart:io' as io;

import 'package:a2ui_core/a2ui_core.dart' as core;
import 'package:a2uigen/src/catalog_json_export.dart';
import 'package:a2uigen/src/code_emitter.dart' show CatalogModel;
import 'package:a2uigen/src/props_generator.dart' show PropsGenerator;
import 'package:analyzer/dart/element/element.dart' show LibraryElement;
import 'package:flutter_test/flutter_test.dart';

import 'catalog_export_fixture.dart';

/// The published `Weight` catalog definition (`schema_emitter.dart`'s
/// `_weightDefinition()`): the `$defs` entry every component's `weight`
/// `catalogDefRef` resolves against.
const Map<String, Object?> kWeightDefinition = <String, Object?>{
  'type': 'number',
  'description':
      "The relative weight of this component within a Row or Column. This is "
      "similar to the CSS 'flex-grow' property. Note: this may ONLY be set "
      "when the component is a direct descendant of a Row or Column.",
};

/// The `common_types.json#/$defs/<name>` address prefix (dollar spelled via
/// concatenation so it survives `'''` interpolation where needed).
const String kCommonTypesPrefix =
    'common_types.json#/'
    r'$defs/';

void main() {
  // ---------------------------------------------------------------------------
  // 1. Single catalog export — the canonical Catalog.toJson() shape
  // ---------------------------------------------------------------------------

  group('single catalog export: the canonical catalog document', () {
    late final io.Directory project;
    late final io.Directory output;
    late final CatalogJsonExportResult result;

    setUpAll(() async {
      project = writeProjectFixture(<String, String>{
        'lib/table_catalog.dart': kExportFixtureSource,
      });
      output = io.Directory('${project.path}/build/catalogs')
        ..createSync(recursive: true);
      result = await generateCatalogJson(
        projectDirectory: project.path,
        outputDirectory: output.path,
      );
    });

    test(
      'the result reports one export with name/id, source and output path',
      () {
        expect(result.exports, hasLength(1));
        final CatalogJsonExportEntry entry = result.exports.single;
        expect(
          entry.catalogId,
          'https://example.com/catalogs/table/v1/catalog.json',
          reason: 'the entry reports the @A2uiGenCatalog(id:) value',
        );
        expect(
          entry.definitionClassName,
          'TableCatalogDefinition',
          reason:
              'the entry reports the definition class name (read from the '
              'element model, never derived by suffix arithmetic)',
        );
        expect(
          entry.sourcePath,
          endsWith('lib/table_catalog.dart'),
          reason:
              'the entry reports the definition\'s source file for '
              'reporting/error locations',
        );
        expect(
          entry.outputPath,
          endsWith('table_catalog_definition.json'),
          reason: 'default file name: the definition class name in snake_case',
        );
        expect(
          io.File(entry.outputPath).parent.path,
          io.Directory(output.path).absolute.path,
          reason: 'the document lands in the requested output directory',
        );
      },
    );

    test('the exported document is accepted by a2ui_core Catalog.fromJson '
        'and round-trips', () {
      final Map<String, Object?> document = readExportedJson(
        result.exports.single.outputPath,
      );
      // The smoke gate: the SDK itself must accept the document as a v1.0
      // catalog (which also checks identifiers and $ref targets).
      final core.CatalogApi parsed = core.CatalogApi.fromJson(
        document,
        protocolVersion: core.A2uiProtocolVersion.v1_0,
      );
      expect(parsed.id, entry0(result).catalogId);
      expect(parsed.components.keys, containsAll(<String>['Panel', 'Card']));
      expect(parsed.functions.keys, containsAll(<String>['greet', 'openUrl']));
      // toJson() of the parsed model equals the document (up to key order):
      // the export is a canonical catalog document, not an ad-hoc map.
      expect(
        canonical(parsed.toJson()),
        canonical(document),
        reason: 'Catalog.fromJson(document).toJson() must equal the document',
      );
    });

    test('the document declares the catalogId, instructions, and the JSON '
        'Schema dialect', () {
      final Map<String, Object?> document = readExportedJson(
        result.exports.single.outputPath,
      );
      expect(
        document['catalogId'],
        'https://example.com/catalogs/table/v1/catalog.json',
      );
      // Section 1: `instructions` is no longer the hand-written annotation value
      // — it is the text the generator ASSEMBLES from the registered contracts,
      // of which the annotation value is only the preamble. The full shape is
      // pinned by catalog_instructions_test.dart (synthetic) and by the
      // "assembled instructions" group below (real package, same document).
      expect(
        document['instructions'],
        isA<String>(),
        reason: 'the document still carries one instructions string',
      );
      final String instructions = document['instructions']! as String;
      expect(
        instructions,
        contains('Emit Panel and Card components.'),
        reason: 'the declared catalog text survives as the preamble',
      );
      expect(
        instructions,
        allOf(contains('Panel'), contains('Card'), contains('greet')),
        reason: 'and the assembly describes every registered contract',
      );
      expect(
        document[r'$schema'],
        'https://json-schema.org/draft/2020-12/schema',
        reason: 'Catalog.toJson writes the published dialect',
      );
    });

    test('the components map holds the Panel and Card definitions', () {
      final Map<String, Object?> document = readExportedJson(
        result.exports.single.outputPath,
      );
      final Map<String, Object?> components =
          document['components']! as Map<String, Object?>;
      expect(components.keys.toSet(), <String>{'Panel', 'Card'});
      for (final String name in <String>['Panel', 'Card']) {
        final Map<String, Object?> component =
            components[name]! as Map<String, Object?>;
        expect(
          component['type'],
          'object',
          reason: '$name: the SchemaEmitter component shape',
        );
        final Map<String, Object?> properties =
            component['properties']! as Map<String, Object?>;
        expect(properties['component'], <String, Object?>{
          'const': name,
        }, reason: '$name: the component discriminator is the first property');
        expect(
          properties.containsKey('weight'),
          isTrue,
          reason: '$name: every published component carries weight',
        );
        expect((component['required']! as List<Object?>).first, 'component');
      }
    });

    test('the functions map holds greet and openUrl in the v1.0 signature '
        'shape', () {
      final Map<String, Object?> document = readExportedJson(
        result.exports.single.outputPath,
      );
      final Map<String, Object?> functions =
          document['functions']! as Map<String, Object?>;
      expect(functions.keys.toSet(), <String>{'greet', 'openUrl'});
      final Map<String, Object?> greet =
          functions['greet']! as Map<String, Object?>;
      expect(greet['type'], 'object');
      expect(
        greet['returnType'],
        'string',
        reason:
            'from v1.0 the function document carries a top-level '
            'returnType (Catalog._functionDocument)',
      );
      final Map<String, Object?> greetProperties =
          greet['properties']! as Map<String, Object?>;
      expect(greetProperties['@call'], <String, Object?>{
        'const': 'greet',
      }, reason: 'v1.0 spells the call key @call');
      expect((greet['required']! as List<Object?>), contains('@call'));
    });

    test(r'$defs holds the computed anyComponent/anyFunction unions and the '
        'Weight definition', () {
      final Map<String, Object?> document = readExportedJson(
        result.exports.single.outputPath,
      );
      final Map<String, Object?> defs =
          document[r'$defs']! as Map<String, Object?>;
      expect(
        defs['anyComponent'],
        <String, Object?>{
          'oneOf': <Object?>[
            <String, Object?>{r'$ref': '#/components/Panel'},
            <String, Object?>{r'$ref': '#/components/Card'},
          ],
          'discriminator': <String, Object?>{'propertyName': 'component'},
        },
        reason:
            'Catalog.toJson computes anyComponent from the components, '
            'in registration order',
      );
      expect(defs['anyFunction'], <String, Object?>{
        'oneOf': <Object?>[
          <String, Object?>{r'$ref': '#/functions/greet'},
          <String, Object?>{r'$ref': '#/functions/openUrl'},
        ],
      }, reason: 'Catalog.toJson computes anyFunction from the functions');
      expect(
        defs['Weight'],
        kWeightDefinition,
        reason:
            'the SchemaEmitter catalogDefRef markers resolve against the '
            'catalog-level Weight def',
      );
    });

    test('pretty is the default: the file is indented JSON', () {
      final String raw = io.File(result.exports.single.outputPath)
          .readAsStringSync();
      expect(
        raw,
        contains('\n  '),
        reason: 'pretty (the default) writes indented JSON',
      );
    });
  });

  // ---------------------------------------------------------------------------
  // 2. Multiple catalogs — deterministic names, one file each
  // ---------------------------------------------------------------------------

  group('multiple catalogs', () {
    late io.Directory project;
    late io.Directory output;
    late CatalogJsonExportResult result;
    late List<io.Directory> tempDirs;

    setUp(() async {
      tempDirs = <io.Directory>[];
      project = writeProjectFixture(<String, String>{
        'lib/table_catalog.dart': kTwoCatalogSource,
      });
      tempDirs.add(project);
      output = io.Directory('${project.path}/out')..createSync();
      result = await generateCatalogJson(
        projectDirectory: project.path,
        outputDirectory: output.path,
      );
    });

    tearDown(() {
      for (final io.Directory dir in tempDirs) {
        if (dir.existsSync()) {
          dir.deleteSync(recursive: true);
        }
      }
    });

    test('two definitions in one analysis produce two exports', () {
      expect(result.exports, hasLength(2));
      expect(
        result.exports.map((CatalogJsonExportEntry e) => e.definitionClassName),
        containsAll(<String>[
          'TableCatalogDefinition',
          'CardCatalogDefinition',
        ]),
      );
    });

    test(
      'each catalog is written to its own deterministic snake_case file',
      () {
        final List<String> names = io.Directory(output.path)
            .listSync()
            .whereType<io.File>()
            .map((io.File f) => f.uri.pathSegments.last)
            .toList();
        expect(
          names.toSet(),
          <String>{
            'table_catalog_definition.json',
            'card_catalog_definition.json',
          },
          reason: 'one file per catalog, named from the definition class name',
        );
      },
    );

    test(
      'the exports are stable across runs (deterministic ordering)',
      () async {
        final io.Directory secondOutput = io.Directory('${project.path}/out2')
          ..createSync();
        tempDirs.add(secondOutput);
        final CatalogJsonExportResult again = await generateCatalogJson(
          projectDirectory: project.path,
          outputDirectory: secondOutput.path,
        );
        String baseName(CatalogJsonExportEntry e) =>
            io.File(e.outputPath).uri.pathSegments.last;
        expect(
          again.exports.map(baseName).toList(),
          result.exports.map(baseName).toList(),
          reason:
              're-running with the same inputs produces the same files in '
              'the same order — no timestamp/random component',
        );
      },
    );

    test('catalogSelectors restrict the export to the named catalog', () async {
      final CatalogJsonExportResult selected = await generateCatalogJson(
        projectDirectory: project.path,
        outputDirectory: output.path,
        catalogSelectors: const <String>['CardCatalogDefinition'],
      );
      expect(selected.exports, hasLength(1));
      expect(
        selected.exports.single.definitionClassName,
        'CardCatalogDefinition',
      );
      expect(
        readExportedJson(selected.exports.single.outputPath)['catalogId'],
        'https://example.com/catalogs/card/v1/catalog.json',
      );
    });

    test('a selector matching no catalog fails with a clear error', () async {
      await expectLater(
        generateCatalogJson(
          projectDirectory: project.path,
          outputDirectory: output.path,
          catalogSelectors: const <String>['NoSuchCatalogDefinition'],
        ),
        throwsA(
          isA<CatalogJsonExportException>().having(
            (CatalogJsonExportException e) => e.message,
            'message',
            contains('NoSuchCatalogDefinition'),
          ),
        ),
        reason:
            'a selector naming no catalog is an argument error, not a '
            'silent empty export',
      );
    });
  });

  // ---------------------------------------------------------------------------
  // 3. Output directory creation
  // ---------------------------------------------------------------------------

  group('output directory creation', () {
    test('a missing output directory is created (recursively)', () async {
      final io.Directory project = writeProjectFixture(<String, String>{
        'lib/table_catalog.dart': kExportFixtureSource,
      });
      final String output = '${project.path}/deep/nested/catalogs';
      expect(io.Directory(output).existsSync(), isFalse);
      final CatalogJsonExportResult result = await generateCatalogJson(
        projectDirectory: project.path,
        outputDirectory: output,
      );
      expect(io.Directory(output).existsSync(), isTrue);
      expect(io.File(result.exports.single.outputPath).existsSync(), isTrue);
    });
  });

  // ---------------------------------------------------------------------------
  // 4. Component metadata preserved
  // ---------------------------------------------------------------------------

  group('component metadata preserved', () {
    late Map<String, Object?> document;

    setUpAll(() async {
      final io.Directory project = writeProjectFixture(<String, String>{
        'lib/table_catalog.dart': kExportFixtureSource,
      });
      final io.Directory output = io.Directory('${project.path}/out')
        ..createSync();
      final CatalogJsonExportResult result = await generateCatalogJson(
        projectDirectory: project.path,
        outputDirectory: output.path,
      );
      document = readExportedJson(result.exports.single.outputPath);
    });

    Map<String, Object?> component(String name) =>
        (document['components']! as Map<String, Object?>)[name]!
            as Map<String, Object?>;

    test('allowedParents / allowedChildren are written as component keys', () {
      expect(
        component('Panel')['allowedChildren'],
        <Object?>[],
        reason:
            '@A2uiGenComponent(allowedChildren: []) survives as the empty '
            'list (NOT null/absent — the empty list means "no children")',
      );
      expect(component('Card')['allowedParents'], <Object?>['Row']);
      expect(
        component('Card').containsKey('allowedChildren'),
        isFalse,
        reason: 'an unconstrained component declares no allowedChildren key',
      );
    });

    test(
      'the @A2uiGenComponent(description:) reaches the component schema',
      () {
        expect(component('Panel')['description'], 'A panel.');
        expect(component('Card')['description'], 'A card.');
      },
    );

    test('the property description survives next to the unbundled '
        r'common-type $ref, and weight unbundles to #/$defs/Weight', () {
      final Map<String, Object?> panelProps =
          component('Panel')['properties']! as Map<String, Object?>;
      expect(
        panelProps['title'],
        <String, Object?>{
          'description': 'Heading',
          r'$ref': '${kCommonTypesPrefix}DynamicString',
        },
        reason:
            'the commonTypesRef marker unbundles to a bare '
            r"{'$ref'} map with only the annotation keywords kept "
            '(Catalog._unbundleMarkers)',
      );
      final Map<String, Object?> weight =
          panelProps['weight']! as Map<String, Object?>;
      expect(
        weight,
        <String, Object?>{r'$ref': r'#/$defs/Weight'},
        reason:
            'the weight property\'s catalogDefRef marker unbundles to a '
            r'bare $ref (the duplicated description matches the Weight def '
            'and is dropped by _unbundleMarkers)',
      );
    });

    test(
      'the childList property unbundles to the ChildList common-type ref',
      () {
        final Map<String, Object?> cardProps =
            component('Card')['properties']! as Map<String, Object?>;
        expect(
          cardProps['children'],
          <String, Object?>{r'$ref': '${kCommonTypesPrefix}ChildList'},
          reason:
              'the @A2uiGenProp(children: A2uiChildList()) carrier classifies '
              'the field as a child list and emits the ChildList marker',
        );
      },
    );
  });

  // ---------------------------------------------------------------------------
  // 5. Function metadata preserved
  // ---------------------------------------------------------------------------

  group('function metadata preserved', () {
    late Map<String, Object?> document;

    setUpAll(() async {
      final io.Directory project = writeProjectFixture(<String, String>{
        'lib/table_catalog.dart': kExportFixtureSource,
      });
      final io.Directory output = io.Directory('${project.path}/out')
        ..createSync();
      final CatalogJsonExportResult result = await generateCatalogJson(
        projectDirectory: project.path,
        outputDirectory: output.path,
      );
      document = readExportedJson(result.exports.single.outputPath);
    });

    Map<String, Object?> function(String name) =>
        (document['functions']! as Map<String, Object?>)[name]!
            as Map<String, Object?>;

    test('greet keeps returnType, description, allowedCallers', () {
      final Map<String, Object?> greet = function('greet');
      expect(greet['returnType'], 'string');
      expect(greet['description'], 'Greets someone.');
      expect(
        greet['allowedCallers'],
        'agentOnly',
        reason:
            'FunctionApi writes allowedCallers only when declared — '
            'the @A2uiGenFunction value must reach the document',
      );
    });

    test('openUrl keeps requiresUserActivation and its void return type', () {
      final Map<String, Object?> openUrl = function('openUrl');
      expect(openUrl['returnType'], 'void');
      expect(openUrl['requiresUserActivation'], true);
      expect(
        openUrl.containsKey('allowedCallers'),
        isFalse,
        reason:
            'an undeclared allowedCallers is omitted (the SDK default is '
            'rendererOnly, but the document does not state it)',
      );
    });

    test('the argument schema is preserved: properties, required, closure', () {
      final Map<String, Object?> greet = function('greet');
      final Map<String, Object?> args =
          (greet['properties']! as Map<String, Object?>)['args']!
              as Map<String, Object?>;
      expect(args['type'], 'object');
      final Map<String, Object?> properties =
          args['properties']! as Map<String, Object?>;
      expect(properties['name'], <String, Object?>{
        'description': 'Who to greet',
        r'$ref': '${kCommonTypesPrefix}DynamicString',
      });
      expect(args['required'], <Object?>['name']);
      expect(
        args['unevaluatedProperties'],
        false,
        reason: 'the args object is closed by the emitter',
      );
    });
  });

  // ---------------------------------------------------------------------------
  // 6. Optional metadata: annotation fields (primary) and literal getters
  // ---------------------------------------------------------------------------

  group('optional metadata (title / description / protocolVersion)', () {
    test(
      'a catalog with no metadata declares none of the optional keys',
      () async {
        final io.Directory project = writeProjectFixture(<String, String>{
          'lib/table_catalog.dart': kExportFixtureSource,
        });
        final io.Directory output = io.Directory('${project.path}/out')
          ..createSync();
        final CatalogJsonExportResult result = await generateCatalogJson(
          projectDirectory: project.path,
          outputDirectory: output.path,
        );
        final Map<String, Object?> document = readExportedJson(
          result.exports.single.outputPath,
        );
        expect(document.containsKey('title'), isFalse);
        expect(document.containsKey('description'), isFalse);
        expect(document.containsKey('protocolVersion'), isFalse);
      },
    );

    test('annotation metadata fields are the primary source', () async {
      // The @A2uiGenCatalog annotation is EXTENDED (Step 2) with optional
      // title/description/protocolVersion (String semver). When present they
      // win over the definition-class getters.
      final io.Directory project = writeProjectFixture(<String, String>{
        'lib/table_catalog.dart': annotationMetadataCatalogSource(),
      });
      final io.Directory output = io.Directory('${project.path}/out')
        ..createSync();
      final CatalogJsonExportResult result = await generateCatalogJson(
        projectDirectory: project.path,
        outputDirectory: output.path,
      );
      final Map<String, Object?> document = readExportedJson(
        result.exports.single.outputPath,
      );
      expect(document['title'], 'Annotation title');
      expect(document['description'], 'Annotation description');
      expect(
        document['protocolVersion'],
        '1.0',
        reason:
            'the semver string the annotation declares, written as '
            'Catalog.toJson writes it',
      );
    });
  });

  // ---------------------------------------------------------------------------
  // 7. Error cases
  // ---------------------------------------------------------------------------

  group('error cases', () {
    test('a missing package_config.json fails with a clear error', () async {
      final io.Directory project = writeProjectFixtureWithoutPackageConfig(
        <String, String>{'lib/table_catalog.dart': kExportFixtureSource},
      );
      final io.Directory output = io.Directory('${project.path}/out')
        ..createSync();
      await expectLater(
        generateCatalogJson(
          projectDirectory: project.path,
          outputDirectory: output.path,
        ),
        throwsA(
          isA<CatalogJsonExportException>().having(
            (CatalogJsonExportException e) => e.message,
            'message',
            contains('package_config.json'),
          ),
        ),
        reason:
            'the unresolved-analysis-context case names the missing '
            'package config',
      );
    });

    test(
      'a project with no @A2uiGenCatalog definition fails with a clear error',
      () async {
        final io.Directory project = writeProjectFixture(<String, String>{
          'lib/nothing.dart': '''
import 'package:a2uigen_annotation/a2uigen_annotation.dart';
import 'package:a2ui_core/a2ui_core.dart';

class BuildContext {}
class Widget {}

@A2uiGenProps()
abstract class PlainProps({final String? text}) with _\$PlainProps;
mixin _\$PlainProps {
  String? get text;
}
''',
        });
        final io.Directory output = io.Directory('${project.path}/out')
          ..createSync();
        await expectLater(
          generateCatalogJson(
            projectDirectory: project.path,
            outputDirectory: output.path,
          ),
          throwsA(
            isA<CatalogJsonExportException>().having(
              (CatalogJsonExportException e) => e.message,
              'message',
              contains('@A2uiGenCatalog'),
            ),
          ),
          reason:
              'no catalogs selected (none exist) is an error, not an '
              'empty success',
        );
      },
    );

    test('an unreadable catalog fails the run and reports its source '
        'location', () async {
      // `GhostComponent.spec` names no @A2uiGenComponent class: the catalog
      // cannot be exported. The failure names the catalog and carries its
      // source location, and NOTHING is written (no partial incorrect JSON).
      final io.Directory project = writeProjectFixture(<String, String>{
        'lib/broken_catalog.dart':
            '''
$kExportSdkShells

@A2uiGenProps()
abstract class PanelProps({
  /// Heading
  @A2uiGenProp() required final String? title,
}) with _\$PanelProps;

mixin _\$PanelProps {
  String? get title;
}

@A2uiGenComponent('Panel', allowedChildren: [])
class PanelComponent extends \$PanelComponent {
  const PanelComponent();

  static Widget build(BuildContext context, A2uiGenNode node, PanelProps props) =>
      throw UnimplementedError();
}

@A2uiGenCatalog(
  id: 'broken-catalog',
  instructions: 'x',
  components: [PanelComponent.spec, GhostComponent.spec],
)
class BrokenCatalogDefinition {}
''',
      });
      final io.Directory output = io.Directory('${project.path}/out')
        ..createSync();
      await expectLater(
        generateCatalogJson(
          projectDirectory: project.path,
          outputDirectory: output.path,
        ),
        throwsA(
          isA<CatalogJsonExportFailure>()
              .having(
                (CatalogJsonExportFailure e) => e.message,
                'message',
                allOf(
                  contains('BrokenCatalogDefinition'),
                  contains('GhostComponent'),
                ),
              )
              .having(
                (CatalogJsonExportFailure e) => e.sourcePath,
                'sourcePath',
                endsWith('lib/broken_catalog.dart'),
              ),
        ),
      );
      expect(
        io.Directory(output.path).listSync(),
        isEmpty,
        reason: 'the default is fail-the-run: no partial JSON is written',
      );
    });
  });

  // ---------------------------------------------------------------------------
  // 8. Naming: collision handling
  // ---------------------------------------------------------------------------

  group('output file naming', () {
    test('a name collision is disambiguated with a sanitized catalog-id '
        'suffix and warned about', () async {
      final io.Directory project = writeProjectFixture(<String, String>{
        'lib/collide_alpha.dart': kCollisionSourceAlpha,
        'lib/collide_beta.dart': kCollisionSourceBeta,
      });
      final io.Directory output = io.Directory('${project.path}/out')
        ..createSync();
      final List<String> warnings = <String>[];
      final CatalogJsonExportResult result = await generateCatalogJson(
        projectDirectory: project.path,
        outputDirectory: output.path,
        onWarning: warnings.add,
      );
      expect(result.exports, hasLength(2));
      final List<String> names = result.exports
          .map(
            (CatalogJsonExportEntry e) =>
                io.File(e.outputPath).uri.pathSegments.last,
          )
          .toList();
      expect(
        names.toSet().length,
        names.length,
        reason: 'the two exports must not share a file name',
      );
      expect(
        result.exports.map((CatalogJsonExportEntry e) => e.definitionClassName),
        everyElement('CardCatalogDefinition'),
        reason:
            'both definitions share the class name CardCatalogDefinition '
            '(declared in two different libraries): the file names collide '
            'by construction, not by an accident of the fixture',
      );
      expect(
        result.exports.map((CatalogJsonExportEntry e) => e.sourcePath),
        allOf(
          contains(endsWith('lib/collide_alpha.dart')),
          contains(endsWith('lib/collide_beta.dart')),
        ),
        reason: 'each export reports the library its definition lives in',
      );
      // One of them keeps the plain class-name spelling; the other is
      // disambiguated with a sanitized catalog-id suffix.
      expect(names, contains('card_catalog_definition.json'));
      final String disambiguated = names.firstWhere(
        (String n) => n != 'card_catalog_definition.json',
      );
      expect(
        disambiguated,
        allOf(startsWith('card_catalog_definition_'), endsWith('.json')),
        reason:
            'the collision suffix is derived from the catalog id '
            '(sanitized), e.g. card_catalog_definition_beta_v1_catalog.json',
      );
      expect(
        warnings.join('\n').toLowerCase(),
        contains('card_catalog_definition'),
        reason: 'a collision emits a warning naming the contested base name',
      );
      // Both documents are present on disk and distinct — nothing was
      // silently overwritten.
      final List<String> onDisk = io.Directory(output.path)
          .listSync()
          .whereType<io.File>()
          .map((io.File f) => f.uri.pathSegments.last)
          .toList();
      expect(
        onDisk.toSet(),
        unorderedEquals(names.toSet()),
        reason:
            'exactly the two planned documents are written — the second '
            'catalog did not overwrite the first',
      );
      final Map<String, Object?> first = readExportedJson(
        result.exports[0].outputPath,
      );
      final Map<String, Object?> second = readExportedJson(
        result.exports[1].outputPath,
      );
      expect(
        <String>{first['catalogId']! as String, second['catalogId']! as String},
        <String>{
          'https://example.com/catalogs/alpha/v1/catalog.json',
          'https://example.com/catalogs/beta/v1/catalog.json',
        },
      );
      // Each catalog's document must be the one for its own catalog id: the
      // export that kept the plain class-name file is the alpha catalog (the
      // exporter's deterministic ordering gives the plain name to the first
      // definition), and the suffix-disambiguated file holds the beta catalog.
      CatalogJsonExportEntry entryNamed(String fileName) =>
          result.exports.firstWhere(
            (CatalogJsonExportEntry e) =>
                io.File(e.outputPath).uri.pathSegments.last == fileName,
          );
      expect(
        readExportedJson(
          entryNamed('card_catalog_definition.json').outputPath,
        )['catalogId'],
        'https://example.com/catalogs/alpha/v1/catalog.json',
        reason:
            'the plain class-name document belongs to the catalog that '
            'kept the plain name — not an arbitrary one',
      );
      expect(
        readExportedJson(entryNamed(disambiguated).outputPath)['catalogId'],
        'https://example.com/catalogs/beta/v1/catalog.json',
        reason:
            'the disambiguated document belongs to the catalog whose id '
            'the suffix is sanitized from',
      );
      expect(
        disambiguated,
        contains('beta'),
        reason: 'the suffix is derived from the colliding catalog\'s own id',
      );
    });
  });

  // ---------------------------------------------------------------------------
  // 9. pretty flag
  // ---------------------------------------------------------------------------

  group('pretty flag', () {
    test('pretty: false writes single-line JSON', () async {
      final io.Directory project = writeProjectFixture(<String, String>{
        'lib/table_catalog.dart': kExportFixtureSource,
      });
      final io.Directory output = io.Directory('${project.path}/out')
        ..createSync();
      final CatalogJsonExportResult result = await generateCatalogJson(
        projectDirectory: project.path,
        outputDirectory: output.path,
        pretty: false,
      );
      final String raw = io.File(result.exports.single.outputPath)
          .readAsStringSync();
      expect(
        raw.trimRight(),
        raw.trim(),
        reason:
            'the compact form is one line (no newlines inside the '
            'document)',
      );
      // Still a valid catalog document.
      expect(
        core.CatalogApi.fromJson(
          jsonDecode(raw)! as Map<String, Object?>,
          protocolVersion: core.A2uiProtocolVersion.v1_0,
        ).id,
        'https://example.com/catalogs/table/v1/catalog.json',
      );
    });
  });

  // ---------------------------------------------------------------------------
  // 10. Section 1 — the assembled instructions: ONE text, two outputs.
  //
  // §1 retires the hand-written catalog prompt: the generator assembles the
  // agent instructions from the registered component/function contracts, and the
  // SAME text must reach the generated Dart catalog and the catalog JSON. These
  // tests read both outputs from ONE source file (the JSON through the
  // exporter, the Dart text through `PropsGenerator` over the same resolved
  // library), so a drift between them fails here.
  // ---------------------------------------------------------------------------

  group('assembled instructions: the JSON document carries the assembled text', () {
    late io.Directory project;
    late CatalogJsonExportResult result;
    late Map<String, Object?> document;
    late String json;

    setUpAll(() async {
      project = writeProjectFixture(<String, String>{
        'lib/table_catalog.dart': kExportFixtureSource,
      });
      final io.Directory output = io.Directory('${project.path}/out')
        ..createSync();
      result = await generateCatalogJson(
        projectDirectory: project.path,
        outputDirectory: output.path,
      );
      document = readExportedJson(result.exports.single.outputPath);
      json = document['instructions']! as String;
    });

    test('the document instructions mention every registered component', () {
      expect(json, contains('Panel'));
      expect(json, contains('Card'));
      expect(
        json,
        contains('A panel.'),
        reason: 'and the component description',
      );
      expect(json, contains('A card.'));
    });

    test('the document instructions mention every described prop', () {
      expect(json, contains('title'));
      expect(json, contains('Heading'));
      expect(json, contains('children'));
    });

    test('the document instructions mention every registered function', () {
      expect(json, contains('greet'));
      expect(json, contains('Greets someone.'));
      expect(json, contains('openUrl'));
      expect(json, contains('Opens a URL.'));
    });

    test('the document instructions carry the generator-owned protocol fragment', () {
      expect(json, contains('@path'), reason: '§1.2: @path, not path');
      expect(json, contains('@call'), reason: '§1.2: the @call form');
      expect(
        json.toLowerCase(),
        anyOf(contains('re-render'), contains('rerender')),
        reason: '§1.2: a binding re-renders the component',
      );
      // No check that the plain `path` spelling is contrasted: §1.2 binds which
      // spelling IS the binding, not whether the fragment also names the wrong
      // one, and a counter-example showing `{"path": ...}` must not fail here.
    });

    test('the document instructions carry the function constraints', () {
      expect(
        json.toLowerCase(),
        anyOf(
          contains('agentonly'),
          contains('agent only'),
          contains('caller'),
        ),
        reason: '§1.4: greet declares allowedCallers: agentOnly',
      );
      expect(
        json.toLowerCase(),
        anyOf(contains('requiresuseractivation'), contains('user activation')),
        reason: '§1.4: openUrl declares requiresUserActivation: true',
      );
    });

    test('the document instructions carry the composition constraints', () {
      // Card declares allowedParents: ['Row'].
      expect(json, contains('Row'));
    });

    test('the JSON instructions are the SAME text the generated Dart catalog '
        'carries', () async {
      // One source, two outputs: the exporter read this very file, and so does
      // PropsGenerator below. §1 binds the two instruction texts to be equal.
      final LibraryElement library = await resolveProjectLibrary(
        project.path,
        'lib/table_catalog.dart',
      );
      final CatalogModel model = PropsGenerator().resolveCatalog(
        catalogClassNamed(library, 'TableCatalogDefinition'),
      );
      expect(
        model.instructions,
        json,
        reason:
            '§1: the assembled text is computed once — the Dart catalog and '
            'the catalog JSON cannot disagree',
      );
    });

    test('the preamble survives as the preamble, not as the whole prompt', () {
      // D19: `preamble:` is the optional human preamble. The generator
      // assembles the full instructions and places the preamble at the head.
      const String preamble = 'Emit Panel and Card components.';
      expect(json, contains(preamble));
      expect(
        json.indexOf('@path'),
        greaterThan(json.indexOf(preamble)),
        reason: 'the preamble leads the assembled instructions',
      );
      expect(
        json.length,
        greaterThan(preamble.length + 100),
        reason:
            'and the document is no longer JUST that string: the contracts '
            'are what the agent is told',
      );
    });
  });
}

// -----------------------------------------------------------------------------
// Metadata fixture sources
// -----------------------------------------------------------------------------

/// The Panel/Card/greet/openUrl declarations (from [kExportFixtureSource],
/// minus its trailing `TableCatalogDefinition`) that the metadata fixtures
/// below reuse.
///
/// Unlike [kExportFixtureSource]'s Card (a child-list component:
/// `@A2uiGenProp(children: A2uiChildList())` and NO `allowedChildren:`), this
/// Card is a LEAF (`allowedChildren: []`): the validator rejects a child-list
/// property on a leaf, and these fixtures pin catalog METADATA, not child
/// lists. So no children field, no mixin getter, no `ChildWidgetBuilder`
/// parameter.
const String _kMetadataDeclarations =
    '''
$kExportSdkShells

@A2uiGenProps()
abstract class PanelProps({
  /// Heading
  @A2uiGenProp() required final String? title,
}) with _\$PanelProps;
mixin _\$PanelProps {
  String? get title;
}
@A2uiGenComponent('Panel', allowedChildren: [])
class PanelComponent extends \$PanelComponent {
  const PanelComponent();
  static Widget build(BuildContext context, A2uiGenNode node, PanelProps props) =>
      throw UnimplementedError();
}

@A2uiGenProps()
abstract class CardProps({
  /// Heading
  @A2uiGenProp() required final String? title,
}) with _\$CardProps;
mixin _\$CardProps {
  String? get title;
}
@A2uiGenComponent('Card', allowedChildren: [])
class CardComponent extends \$CardComponent {
  const CardComponent();
  static Widget build(BuildContext context, A2uiGenNode node, CardProps props) =>
      throw UnimplementedError();
}

@A2uiGenProps()
abstract class GreetArgs({
  /// Who to greet
  @A2uiGenProp() required final String? name,
}) with _\$GreetArgs;
mixin _\$GreetArgs {
  String? get name;
}
@A2uiGenFunction('greet', returnType: A2uiReturnType.string)
class GreetFunction extends \$GreetFunction {
  const GreetFunction();
  static String call(GreetArgs args, DataContext context) =>
      throw UnimplementedError();
}

@A2uiGenProps()
abstract class OpenUrlArgs({
  /// The URL to open
  @A2uiGenProp() required final String? url,
}) with _\$OpenUrlArgs;
mixin _\$OpenUrlArgs {
  String? get url;
}
@A2uiGenFunction('openUrl', returnType: A2uiReturnType.void_)
class OpenUrlFunction extends \$OpenUrlFunction {
  const OpenUrlFunction();
  static void call(OpenUrlArgs args, DataContext context) {}
}
''';

/// The annotation-metadata fixture: `@A2uiGenCatalog` carries the Step-2 optional
/// `title` / `description` / `protocolVersion` fields (primary source).
///
/// This source DOES NOT COMPILE until Step 2 extends the annotation — the
/// test fails (compile + behavior) until the implementation exists, which is
/// the expected Step-1 state.
String annotationMetadataCatalogSource() {
  return '''
$_kMetadataDeclarations

@A2uiGenCatalog(
  id: 'https://example.com/catalogs/metadata/v1/catalog.json',
  preamble: 'Emit Panel and Card components.',
  title: 'Annotation title',
  description: 'Annotation description',
  protocolVersion: '1.0',
  components: [PanelComponent.spec, CardComponent.spec],
  functions: [GreetFunction.spec, OpenUrlFunction.spec],
)
class MetadataCatalogDefinition {}
''';
}

/// The literal-getter fixture: the annotation declares no metadata; the
/// definition class carries literal `title`/`description`/`protocolVersion`
/// getters the exporter reads through the AST/element model only.
String literalGetterCatalogSource() {
  return '''
$_kMetadataDeclarations

@A2uiGenCatalog(
  id: 'https://example.com/catalogs/literal/v1/catalog.json',
  preamble: 'Emit Panel and Card components.',
  components: [PanelComponent.spec, CardComponent.spec],
  functions: [GreetFunction.spec, OpenUrlFunction.spec],
)
class LiteralMetadataCatalogDefinition {
  const LiteralMetadataCatalogDefinition();

  String get title => 'Table catalog';
  String get description => 'A catalog for tables.';
  A2uiProtocolVersion get protocolVersion => A2uiProtocolVersion.v1_0;
}
''';
}

/// The non-literal-getter fixture: `title` is computed (not a literal), so the
/// exporter must not guess it; the literal `description` still exports.
String nonLiteralMetadataCatalogSource() {
  return '''
$_kMetadataDeclarations

final List<String> _kTitles = <String>['Computed title'];

@A2uiGenCatalog(
  id: 'https://example.com/catalogs/nonliteral/v1/catalog.json',
  preamble: 'Emit Panel and Card components.',
  components: [PanelComponent.spec, CardComponent.spec],
  functions: [GreetFunction.spec, OpenUrlFunction.spec],
)
class NonLiteralMetadataCatalogDefinition {
  const NonLiteralMetadataCatalogDefinition();

  String get title => _kTitles.first;
  String get description => 'Still exported.';
}
''';
}

// -----------------------------------------------------------------------------
// Helpers
// -----------------------------------------------------------------------------

/// The first export entry (the single-catalog fixtures).
CatalogJsonExportEntry entry0(CatalogJsonExportResult result) =>
    result.exports.first;

/// A canonical, order-normalized copy of a decoded JSON value: object keys
/// sorted, `required` lists sorted, everything else kept as-is. Two documents
/// that differ only in key order or `required` order compare equal
/// (`Catalog.toJson` documents this round-trip guarantee).
Object? canonical(Object? value) {
  if (value is Map) {
    final Map<String, Object?> map = value.cast<String, Object?>();
    final List<String> keys = map.keys.toList()..sort();
    return <String, Object?>{
      for (final String key in keys)
        key: (key == 'required' || key == 'enum') && map[key] is List
            ? ((map[key]! as List<Object?>).map(canonical).toList()
                ..sort((Object? a, Object? b) => '$a'.compareTo('$b')))
            : canonical(map[key]),
    };
  }
  if (value is List) {
    return value.map(canonical).toList();
  }
  return value;
}
