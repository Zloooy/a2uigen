library;

import 'dart:io' as io;

import 'package:a2uigen/src/props_generator.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:test/test.dart';
import 'package:path/path.dart' as p;

import 'support/analyzer_harness.dart';
import 'support/golden_files.dart';

const String kExampleProject = 'example';

const String kPartsDirectory = 'parts';

const String kPartGoldenSuite = 'test/part_golden_test.dart';

final String _captureCommand =
    '$kUpdateGoldensVar=1 dart test $kPartGoldenSuite';

class PartGolden {
  const PartGolden({required this.source, required this.golden});

  final String source;

  final String golden;

  String get partFile =>
      '${source.substring(0, source.length - '.dart'.length)}.a2ui.g.dart';

  String get goldenRelative => p.join(kPartsDirectory, golden);
}

const List<PartGolden> kPartGoldens = <PartGolden>[
  PartGolden(
    source: 'lib/alert_function.dart',
    golden: 'lib__alert_function.a2ui.g.part',
  ),
  PartGolden(
    source: 'lib/set_data_function.dart',
    golden: 'lib__set_data_function.a2ui.g.part',
  ),
  PartGolden(
    source: 'lib/table_catalog.dart',
    golden: 'lib__table_catalog.a2ui.g.part',
  ),
  PartGolden(
    source: 'lib/timer_functions.dart',
    golden: 'lib__timer_functions.a2ui.g.part',
  ),
  PartGolden(
    source: 'lib/ui/button_component.dart',
    golden: 'lib__ui__button_component.a2ui.g.part',
  ),
  PartGolden(
    source: 'lib/ui/card_component.dart',
    golden: 'lib__ui__card_component.a2ui.g.part',
  ),
  PartGolden(
    source: 'lib/ui/checkbox_component.dart',
    golden: 'lib__ui__checkbox_component.a2ui.g.part',
  ),
  PartGolden(
    source: 'lib/ui/column_component.dart',
    golden: 'lib__ui__column_component.a2ui.g.part',
  ),
  PartGolden(
    source: 'lib/ui/duration_picker_component.dart',
    golden: 'lib__ui__duration_picker_component.a2ui.g.part',
  ),
  PartGolden(
    source: 'lib/ui/row_component.dart',
    golden: 'lib__ui__row_component.a2ui.g.part',
  ),
  PartGolden(
    source: 'lib/ui/table_component.dart',
    golden: 'lib__ui__table_component.a2ui.g.part',
  ),
  PartGolden(
    source: 'lib/ui/text_component.dart',
    golden: 'lib__ui__text_component.a2ui.g.part',
  ),
  PartGolden(
    source: 'lib/ui/text_field_component.dart',
    golden: 'lib__ui__text_field_component.a2ui.g.part',
  ),
  PartGolden(
    source: 'test/decoder_validation_fixture.dart',
    golden: 'test__decoder_validation_fixture.a2ui.g.part',
  ),
];

void main() {
  group('the pinned part corpus', () {
    test('the example has 13 lib parts and 1 test part', () {
      expect(kPartGoldens, hasLength(14));
      expect(
        kPartGoldens.where((PartGolden g) => g.source.startsWith('lib/')),
        hasLength(13),
      );
      expect(
        kPartGoldens.where((PartGolden g) => g.source.startsWith('test/')),
        hasLength(1),
      );
      expect(
        kPartGoldens.map((PartGolden g) => g.golden).toSet(),
        hasLength(14),
        reason: 'one golden per library — no name collisions',
      );
    });

    test('every pinned library declares its part file', () {
      for (final PartGolden entry in kPartGoldens) {
        final String host = readExampleFile(entry.source);
        expect(
          host,
          contains("part '${p.basename(entry.partFile)}';"),
          reason:
              '${entry.source} must declare part '
              "'${p.basename(entry.partFile)}'",
        );
      }
    });

    test('test/goldens/parts holds exactly one golden per pinned library', () {
      final io.Directory dir = io.Directory(goldenPath(kPartsDirectory));
      expect(
        dir.existsSync(),
        isTrue,
        reason:
            'missing ${p.join('test', 'goldens', kPartsDirectory)}: '
            'capture the goldens with $_captureCommand',
      );
      final Set<String> onDisk = dir
          .listSync()
          .whereType<io.File>()
          .map((io.File f) => p.basename(f.path))
          .where((String name) => !name.startsWith('.'))
          .toSet();
      expect(
        onDisk,
        kPartGoldens.map((PartGolden g) => g.golden).toSet(),
        reason:
            'a stale or missing golden file means the pinned corpus and '
            'test/goldens/parts/ have drifted apart',
      );
    });
  });

  group('PropsGenerator.generateLibrary goldens: the example parts', () {
    for (final PartGolden entry in kPartGoldens) {
      test(
        'the golden pins generateLibrary(example/${entry.source})',
        () async {
          final LibraryElement library = await resolveProjectLibrary(
            kExampleProject,
            entry.source,
          );
          final String generated = PropsGenerator().generateLibrary(library);
          expect(
            generated,
            isNotEmpty,
            reason:
                '${entry.source} carries new-mode declarations, so the '
                'generator must emit a part body',
          );
          expectGolden(
            golden: entry.goldenRelative,
            generated: generated,
            label: 'generateLibrary(example/${entry.source})',
            suite: kPartGoldenSuite,
          );
        },
        timeout: const Timeout(Duration(minutes: 10)),
      );
    }
  });
}

String readExampleFile(String relative) {
  final String path = p.join(kExampleProject, relative);
  final io.File file = io.File(path);
  if (!file.existsSync()) {
    throw StateError('missing example source file: $path');
  }
  return file.readAsStringSync();
}
