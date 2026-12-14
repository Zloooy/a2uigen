/// Golden gate — the generated part files of the example app (S0.2 baseline).
///
/// Every example library that owns an `*.a2ui.g.dart` part is regenerated here
/// by running [PropsGenerator.generateLibrary] over the library resolved
/// through the shared harness (`support/analyzer_harness.dart`) against the
/// REAL `package:a2uigen_annotation` / `package:a2ui_core`, and the returned
/// string is compared byte-for-byte with its golden under
/// `test/goldens/parts/`. The golden is exactly what the generator returns —
/// nothing else — so any later change in the pipeline (reader, model, emitter)
/// shows up as a diff in a golden.
///
/// ## Why the on-disk part files are not the golden
///
/// A `.a2ui.g.dart` file is `generateLibrary` output wrapped in the
/// `source_gen` `PartBuilder` envelope (the `// GENERATED CODE …` header, the
/// `// dart format width=80` directive, the `part of '…';` directive and the
/// generator-description banner) and then run through `dart format`
/// (`PartBuilder`'s default `formatOutput`). Both belong to `source_gen`, not
/// to this package, and the formatter is not whitespace-neutral on the raw
/// output: the emitter writes e.g.
///
/// ```text
///   int get hashCode => Object.hashAll(<Object?>[
///       name,
///     ]);
/// ```
///
/// and the committed parts read `Object.hashAll(<Object?>[name]);`. So pinning
/// `generateLibrary`'s own string is the faithful gate; the envelope and the
/// formatting are `source_gen`'s business and are exercised by the example's
/// own build_runner run.
///
/// ## Rewriting
///
/// `A2UIGEN_UPDATE_GOLDENS=1 flutter test test/part_golden_test.dart`
/// rewrites all 14 goldens from the current generator output. A mismatch that
/// is not an intended change is a generator bug: fix the generator, never a
/// golden by hand.
library;

import 'dart:io' as io;

import 'package:a2uigen/src/props_generator.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'support/analyzer_harness.dart';
import 'support/golden_files.dart';

/// The example package directory, relative to the a2uigen package root (the
/// `flutter test` cwd). The example is a resolved package of its own, with a
/// `.dart_tool/package_config.json` that maps `a2uigen_annotation` /
/// `a2ui_core` / `a2ui_flutter` at their real roots.
const String kExampleProject = 'example';

/// The golden subdirectory (under `test/goldens/`) the part goldens live in.
const String kPartsDirectory = 'parts';

/// The suite whose update-mode run captures the part goldens.
const String kPartGoldenSuite = 'test/part_golden_test.dart';

/// The capture command, spelled once for every failure message in this suite.
final String _captureCommand =
    '$kUpdateGoldensVar=1 flutter test $kPartGoldenSuite';

/// One pinned part: the example library whose `generateLibrary` output the
/// golden holds.
class PartGolden {
  /// Creates a pinned part for the example library [source] (relative to the
  /// example package root), captured in golden [golden] (relative to
  /// `test/goldens/parts/`).
  const PartGolden({required this.source, required this.golden});

  /// The host library, relative to the example package root.
  final String source;

  /// The golden file name under `test/goldens/parts/`.
  final String golden;

  /// The part file the host declares beside [source].
  String get partFile =>
      '${source.substring(0, source.length - '.dart'.length)}.a2ui.g.dart';

  /// The golden's path relative to `test/goldens/`.
  String get goldenRelative => p.join(kPartsDirectory, golden);
}

/// The 14 example libraries that own an `*.a2ui.g.dart` part: the 13 under
/// `example/lib` and the decoder-validation fixture under `example/test`.
///
/// The golden name is [PartGolden.source] with `/` folded to `__` plus the
/// `.a2ui.g.part` suffix: derived mechanically from the library path, so it is
/// stable, unique across `lib/` and `test/`, and names the artifact it pins.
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
      // The corpus list is the contract: a part whose host library no longer
      // declares it (or a host that gained a part under a different name) is a
      // corpus bug, not a golden bug.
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

/// Reads [relative] from the example package (cwd is the a2uigen package root).
String readExampleFile(String relative) {
  final String path = p.join(kExampleProject, relative);
  final io.File file = io.File(path);
  if (!file.existsSync()) {
    throw StateError('missing example source file: $path');
  }
  return file.readAsStringSync();
}
