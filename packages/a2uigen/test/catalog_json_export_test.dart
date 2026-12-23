@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';
import 'dart:io' as io;

import 'package:a2ui_core/a2ui_core.dart' as core;
import 'package:a2uigen/src/catalog_json_export.dart';
import 'package:a2uigen/src/code_emitter.dart' show CatalogModel;
import 'package:a2uigen/src/props_generator.dart' show PropsGenerator;
import 'package:analyzer/dart/element/element.dart' show LibraryElement;
import 'package:test/test.dart';

import 'catalog_export_fixture.dart';

const Map<String, Object?> kWeightDefinition = <String, Object?>{
  'type': 'number',
  'description':
      "The relative weight of this component within a Row or Column. This is "
      "similar to the CSS 'flex-grow' property. Note: this may ONLY be set "
      "when the component is a direct descendant of a Row or Column.",
};

const String kCommonTypesPrefix =
    'common_types.json#/'
    r'$defs/';

void main() {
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

      final core.CatalogApi parsed = core.CatalogApi.fromJson(
        document,
        protocolVersion: core.A2uiProtocolVersion.v1_0,
      );
      expect(parsed.id, entry0(result).catalogId);
      expect(parsed.components.keys, containsAll(<String>['Panel', 'Card']));
      expect(parsed.functions.keys, containsAll(<String>['greet', 'openUrl']));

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
      final io.Directory project = writeProjectFixture(<String, String>{
        'lib/broken_catalog.dart':
            '''
$kExportSdkShells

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

      expect(
        core.CatalogApi.fromJson(
          jsonDecode(raw)! as Map<String, Object?>,
          protocolVersion: core.A2uiProtocolVersion.v1_0,
        ).id,
        'https://example.com/catalogs/table/v1/catalog.json',
      );
    });
  });

  group(
    'assembled instructions: the JSON document carries the assembled text',
    () {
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

      test(
        'the document instructions carry the generator-owned protocol fragment',
        () {
          expect(json, contains('@path'), reason: '§1.2: @path, not path');
          expect(json, contains('@call'), reason: '§1.2: the @call form');
          expect(
            json.toLowerCase(),
            anyOf(contains('re-render'), contains('rerender')),
            reason: '§1.2: a binding re-renders the component',
          );
        },
      );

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
          anyOf(
            contains('requiresuseractivation'),
            contains('user activation'),
          ),
          reason: '§1.4: openUrl declares requiresUserActivation: true',
        );
      });

      test('the document instructions carry the composition constraints', () {
        expect(json, contains('Row'));
      });

      test('the JSON instructions are the SAME text the generated Dart catalog '
          'carries', () async {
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

      test(
        'the preamble survives as the preamble, not as the whole prompt',
        () {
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
        },
      );
    },
  );
}

const String _kMetadataDeclarations =
    '''
$kExportSdkShells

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

@A2uiGenComponent('Card', allowedChildren: [])
class CardComponent extends \$CardComponent {
  const CardComponent();
  static Widget build({
    /// Heading
    required String? title,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}

@A2uiGenFunction('greet', returnType: A2uiFunctionReturn.string())
class GreetFunction extends \$GreetFunction {
  const GreetFunction();
  static String call({
    /// Who to greet
    required String? name,
    DataContext? dataContext,
  }) => throw UnimplementedError();
}

@A2uiGenFunction('openUrl', returnType: A2uiFunctionReturn.void_())
class OpenUrlFunction extends \$OpenUrlFunction {
  const OpenUrlFunction();
  static void call({
    /// The URL to open
    required String? url,
    DataContext? dataContext,
  }) {}
}
''';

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

CatalogJsonExportEntry entry0(CatalogJsonExportResult result) =>
    result.exports.first;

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
