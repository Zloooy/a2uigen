/// Golden gate — the catalog JSON document the example catalog exports
/// (S0.2 baseline).
///
/// `generateCatalogJson` over the example package (the real `example/` project,
/// resolved through its own `.dart_tool/package_config.json`) is run for the
/// example's one `@A2uiGenCatalog` definition — `TableCatalogDefinition` in
/// `example/lib/table_catalog.dart` — into a temp directory, and the document
/// it writes is compared byte-for-byte with
/// `test/goldens/catalogs/table_catalog.json`.
///
/// The golden pins the WHOLE exported document: the catalog id, the assembled
/// agent instructions, every component and function schema, the `$defs`
/// (`Weight` and the call-whitelist defs), and the exact pretty-printed
/// encoding (`JsonEncoder.withIndent('  ')` plus a trailing newline). No key is
/// sorted or otherwise normalised before the comparison, so a change in
/// emission ORDER is as visible as a change in content — which is the point of
/// a baseline golden.
///
/// ## Rewriting
///
/// `A2UIGEN_UPDATE_GOLDENS=1 flutter test test/catalog_json_golden_test.dart`
/// re-captures the document from the current exporter.
library;

import 'dart:convert';
import 'dart:io' as io;

import 'package:a2ui_core/a2ui_core.dart' as core;
import 'package:a2uigen/src/catalog_json_export.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'support/golden_files.dart';

/// The example package directory, relative to the a2uigen package root (the
/// `flutter test` cwd).
const String kExampleProject = 'example';

/// The golden (relative to `test/goldens/`) holding the exported document.
const String kCatalogGolden = 'catalogs/table_catalog.json';

/// The example catalog's `@A2uiGenCatalog(id:)` value.
const String kTableCatalogId =
    'https://example.com/catalogs/table/v1/catalog.json';

/// The example catalog's definition class.
const String kTableCatalogDefinition = 'TableCatalogDefinition';

/// The document names the exporter gives it: the definition class name in
/// snake_case.
const String kTableCatalogFileName = 'table_catalog_definition.json';

/// The component names the example catalog registers, in registration order.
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

/// The function names the example catalog registers, in registration order.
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
      // The golden's content gate: the SDK itself must accept the pinned
      // document as the v1.0 catalog it claims to be, and the registries must
      // hold the example's components and functions.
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
      // Pins the golden's SHAPE, not just its content: it must be the exact
      // two-space pretty-print of the decoded document plus one trailing
      // newline — the encoding `generateCatalogJson` writes with `pretty:
      // true`. A golden that was re-saved by another tool fails here.
      final String? golden = readGolden(kCatalogGolden);
      if (golden == null) return; // the check above names the capture command.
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
              'goldens with $kUpdateGoldensVar=1 flutter test '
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
