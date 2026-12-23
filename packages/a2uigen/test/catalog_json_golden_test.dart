library;

import 'dart:convert';
import 'dart:io' as io;

import 'package:a2ui_core/a2ui_core.dart' as core;
import 'package:a2uigen/src/catalog_json_export.dart';
import 'package:test/test.dart';
import 'package:path/path.dart' as p;

import 'support/golden_files.dart';

const String kExampleProject = 'example';

const String kCatalogGolden = 'catalogs/table_catalog.json';

const String kTableCatalogId =
    'https://example.com/catalogs/table/v1/catalog.json';

const String kTableCatalogDefinition = 'TableCatalogDefinition';

const String kTableCatalogFileName = 'table_catalog_definition.json';

const List<String> kTableCatalogComponents = <String>[
  'Table',
  'Button',
  'Column',
  'Row',
  'Card',
  'Text',
  'CheckBox',
  'TextField',
  'DurationPicker',
];

const List<String> kTableCatalogFunctions = <String>[
  'alert',
  'setData',
  'startTimer',
  'stopTimer',
  'formatTime',
];

void main() {
  group('catalog golden: the example catalog document', () {
    late final io.Directory output;
    late final CatalogJsonExportResult result;
    late final String produced;

    setUpAll(() async {
      output = io.Directory.systemTemp.createTempSync('a2ui_catalog_golden_');
      result = await generateCatalogJson(
        projectDirectory: p.join(packageRoot(), kExampleProject),
        outputDirectory: output.path,
        catalogSelectors: const <String>[kTableCatalogDefinition],
      );
      expect(
        result.exports,
        hasLength(1),
        reason: 'the selector names exactly the example catalog',
      );
      produced = io.File(result.exports.single.outputPath).readAsStringSync();
    });

    tearDownAll(() {
      if (output.existsSync()) output.deleteSync(recursive: true);
    });

    test('the export reports the example catalog', () {
      final CatalogJsonExportEntry entry = result.exports.single;
      expect(entry.catalogId, kTableCatalogId);
      expect(entry.definitionClassName, kTableCatalogDefinition);
      expect(
        entry.sourcePath,
        endsWith(p.join('example', 'lib', 'table_catalog.dart')),
        reason: 'the document is exported from the example catalog definition',
      );
      expect(
        p.basename(entry.outputPath),
        kTableCatalogFileName,
        reason: 'the snake_case definition-class name',
      );
      expect(
        p.dirname(entry.outputPath),
        io.Directory(output.path).absolute.path,
        reason:
            'the document lands in the requested output directory (and '
            'nowhere in the repo)',
      );
    });

    test('the exported document is a canonical a2ui_core catalog', () {
      final Map<String, Object?> document =
          jsonDecode(produced)! as Map<String, Object?>;
      final core.CatalogApi parsed = core.CatalogApi.fromJson(
        document,
        protocolVersion: core.A2uiProtocolVersion.v1_0,
      );
      expect(parsed.id, kTableCatalogId);
      expect(
        parsed.components.keys.toList(),
        kTableCatalogComponents,
        reason: 'the components, in the order @A2uiGenCatalog registers them',
      );
      expect(
        parsed.functions.keys.toList(),
        kTableCatalogFunctions,
        reason: 'the functions, in the order @A2uiGenCatalog registers them',
      );
    });

    test('the exported document is byte-identical to the golden', () {
      expectGolden(
        golden: kCatalogGolden,
        generated: produced,
        label:
            'generateCatalogJson($kExampleProject, $kTableCatalogDefinition)',
        suite: 'test/catalog_json_golden_test.dart',
      );
    }, timeout: const Timeout(Duration(minutes: 10)));

    test('the golden holds the exporter\'s own pretty-printed encoding', () {
      final String? golden = readGolden(kCatalogGolden);
      if (golden == null) return;
      final Object? decoded = jsonDecode(golden);
      final String reEncoded =
          '${const JsonEncoder.withIndent('  ').convert(decoded)}\n';
      expect(
        golden,
        reEncoded,
        reason:
            'the golden must be re-encodable byte-for-byte: same keys, '
            'same order, same indentation',
      );
    });

    test(
      'test/goldens/catalogs holds exactly the pinned catalog documents',
      () {
        final io.Directory dir = io.Directory(goldenPath('catalogs'));
        expect(
          dir.existsSync(),
          isTrue,
          reason:
              'missing ${p.join('test', 'goldens', 'catalogs')}: capture the '
              'goldens with $kUpdateGoldensVar=1 dart test '
              'test/catalog_json_golden_test.dart',
        );
        final Set<String> onDisk = dir
            .listSync()
            .whereType<io.File>()
            .map((io.File f) => p.basename(f.path))
            .where((String name) => !name.startsWith('.'))
            .toSet();
        expect(onDisk, <String>{'table_catalog.json'});
      },
    );
  });
}
