/// Contract tests for the golden-file plumbing in `support/golden_files.dart`
/// (S0.2 baseline).
///
/// The two golden gates (`part_golden_test.dart`, `catalog_json_golden_test.dart`)
/// are only as trustworthy as this plumbing, so its own behaviour is pinned
/// here — including the acceptance requirement that a mismatch FAILS WITH A
/// DIFF rather than a bare "not equal".
///
/// These tests never touch the real `test/goldens/` tree: [expectGolden] is
/// exercised against a temp package root, reached by running the calls in an
/// [io.Directory] whose cwd is a scratch directory (see [inDirectory]).
library;

import 'dart:io' as io;

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'support/golden_files.dart';

void main() {
  group('updateGoldensEnabled', () {
    test('only 1 / true / yes (any case) enable capture mode', () {
      for (final String value in <String>['1', 'true', 'TRUE', ' yes ']) {
        expect(
          updateGoldensEnabled(<String, String>{kUpdateGoldensVar: value}),
          isTrue,
          reason: '"$value" means capture',
        );
      }
      for (final String value in <String>['', '0', 'false', 'no', 'maybe']) {
        expect(
          updateGoldensEnabled(<String, String>{kUpdateGoldensVar: value}),
          isFalse,
          reason: '"$value" means compare',
        );
      }
      expect(updateGoldensEnabled(<String, String>{}), isFalse);
    });

    test('the flag is named A2UIGEN_UPDATE_GOLDENS', () {
      expect(kUpdateGoldensVar, 'A2UIGEN_UPDATE_GOLDENS');
    });
  });

  group('goldenTextFor', () {
    test('a golden holds the artifact plus exactly one trailing newline', () {
      expect(goldenTextFor('abc'), 'abc\n');
      expect(goldenTextFor('abc\n'), 'abc\n');
      expect(goldenTextFor('abc\n\n'), 'abc\n\n');
      expect(goldenTextFor(''), '\n');
    });
  });

  group('diffReport', () {
    test('a mismatch names the golden, the first differing line, and both '
        'sides of the change', () {
      final String report = diffReport(
        'line one\nline two\nline three\n',
        'line one\nLINE TWO CHANGED\nline three\n',
        label: 'generateLibrary(example/lib/foo.dart)',
        golden: 'test/goldens/parts/foo.part',
        suite: 'test/part_golden_test.dart',
      );
      expect(report, contains('generateLibrary(example/lib/foo.dart)'));
      expect(report, contains('test/goldens/parts/foo.part'));
      expect(report, contains('first differing line: 2'));
      expect(report, contains('-line two'), reason: 'the golden side');
      expect(
        report,
        contains('+LINE TWO CHANGED'),
        reason: 'the generated side',
      );
      expect(report, contains('line one'), reason: 'leading context');
      expect(report, contains('line three'), reason: 'trailing context');
      expect(
        report,
        contains(
          'A2UIGEN_UPDATE_GOLDENS=1 flutter test '
          'test/part_golden_test.dart',
        ),
        reason: 'the report names the capture command',
      );
    });

    test('the diff is trimmed to the changed region', () {
      final List<String> golden = List<String>.generate(
        500,
        (int i) => 'unchanged line $i',
      );
      final List<String> actual = List<String>.of(golden);
      actual[250] = 'CHANGED';
      final String report = diffReport(
        '${golden.join('\n')}\n',
        '${actual.join('\n')}\n',
        label: 'big',
        golden: 'big.part',
        suite: 'big_test.dart',
      );
      expect(report, contains('-unchanged line 250'));
      expect(report, contains('+CHANGED'));
      expect(
        report.split('\n').length,
        lessThan(40),
        reason: 'the 499 identical lines must not flood the report',
      );
    });

    test('an added block shows as generated-only lines', () {
      final String report = diffReport(
        'a\nb\n',
        'a\ninserted\nb\n',
        label: 'added',
        golden: 'added.part',
        suite: 'added_test.dart',
      );
      expect(report, contains('+inserted'));
    });
  });

  group('expectGolden against a scratch package root', () {
    late String scratch;

    setUp(() {
      scratch = io.Directory.systemTemp
          .createTempSync('a2ui_golden_plumbing_')
          .absolute
          .path;
    });

    tearDown(() {
      final io.Directory dir = io.Directory(scratch);
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    test('a missing golden fails and names the capture command', () {
      expect(
        () => inDirectory(scratch, () {
          expectGolden(
            golden: 'parts/missing.part',
            generated: 'body',
            label: 'missing',
            suite: 'test/part_golden_test.dart',
          );
        }),
        throwsA(
          isA<TestFailure>().having(
            (TestFailure e) => e.message,
            'message',
            allOf(
              contains('no golden for missing'),
              contains('test/goldens/parts/missing.part'),
              contains(
                'A2UIGEN_UPDATE_GOLDENS=1 flutter test '
                'test/part_golden_test.dart',
              ),
            ),
          ),
        ),
      );
    });

    test('a mismatch fails with the diff', () {
      inDirectory(scratch, () {
        writeGolden('parts/mismatch.part', 'one\ntwo\n');
      });
      expect(
        () => inDirectory(scratch, () {
          expectGolden(
            golden: 'parts/mismatch.part',
            generated: 'one\nTWO\n',
            label: 'mismatch',
            suite: 'test/part_golden_test.dart',
          );
        }),
        throwsA(
          isA<TestFailure>().having(
            (TestFailure e) => e.message,
            'message',
            allOf(
              contains('golden mismatch for mismatch'),
              contains('-two'),
              contains('+TWO'),
            ),
          ),
        ),
      );
    });

    test('an identical artifact passes without rewriting the golden', () {
      inDirectory(scratch, () {
        writeGolden('parts/same.part', 'a\nb\n');
        final DateTime before = io.File(goldenPath('parts/same.part'))
            .lastModifiedSync();
        expectGolden(
          golden: 'parts/same.part',
          generated: 'a\nb',
          label: 'same',
          suite: 'test/part_golden_test.dart',
        );
        final io.File file = io.File(goldenPath('parts/same.part'));
        expect(file.readAsStringSync(), 'a\nb\n');
        expect(file.lastModifiedSync(), before);
      });
    });

    test('a missing golden is never silently created', () {
      Object? failure;
      final bool created = inDirectory(scratch, () {
        try {
          expectGolden(
            golden: 'nested/deep/absent.part',
            generated: 'captured body',
            label: 'absent',
            suite: 'test/part_golden_test.dart',
          );
        } catch (error) {
          failure = error;
        }
        return io.File(goldenPath('nested/deep/absent.part')).existsSync();
      });
      expect(
        failure,
        isA<TestFailure>(),
        reason: 'compare mode fails on a missing golden — it does not write',
      );
      expect(
        created,
        isFalse,
        reason: 'a gate run must not create the artifact it is meant to pin',
      );
    });

    test('writeGolden creates the directories and captures the artifact', () {
      inDirectory(scratch, () {
        final String written = writeGolden('nested/deep/captured.part', 'body');
        expect(written, p.join('test', 'goldens', 'nested/deep/captured.part'));
        expect(
          io.File(goldenPath('nested/deep/captured.part')).readAsStringSync(),
          'body\n',
          reason: 'the captured text is the artifact plus one trailing newline',
        );
        // …and from then on the gate passes on the same artifact.
        expectGolden(
          golden: 'nested/deep/captured.part',
          generated: 'body',
          label: 'captured',
          suite: 'test/part_golden_test.dart',
        );
      });
    });
  });
}

/// Runs [body] with the process cwd set to [directory] — the way `flutter
/// test` sets the cwd to the package root, which is what [goldenPath] reads.
T inDirectory<T>(String directory, T Function() body) {
  final String previous = io.Directory.current.path;
  io.Directory.current = directory;
  try {
    return body();
  } finally {
    io.Directory.current = previous;
  }
}
