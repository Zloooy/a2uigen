/// Golden-file plumbing shared by the generator's golden gates.
///
/// A golden pins ONE generated artifact — a part-file body produced by
/// `PropsGenerator.generateLibrary`, or a catalog document produced by
/// `generateCatalogJson` — as exact text under `test/goldens/`. The rule the
/// gates enforce is byte equality with the captured artifact, so any later
/// change in the generator shows up as a diff. Nothing here normalises,
/// trims, or otherwise forgives a difference.
///
/// ## Rewriting
///
/// `A2UIGEN_UPDATE_GOLDENS=1` switches [expectGolden] from "compare" to
/// "capture": the artifact is written to its golden path (created if needed)
/// and the check passes. That is the ONLY way a golden changes; a gate that
/// fails for any other reason must be fixed in the generator, never by
/// editing a golden by hand.
///
/// ## File shape
///
/// A golden holds the captured artifact followed by exactly one trailing
/// newline (`goldenTextFor`), which is a text-file convention and not part of
/// the compared content: [expectGolden] applies the same normalisation to the
/// freshly generated artifact before comparing.
library;

import 'dart:io' as io;

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// The environment variable that switches the golden gates to capture mode.
const String kUpdateGoldensVar = 'A2UIGEN_UPDATE_GOLDENS';

/// The `--dart-define` spelling of the same switch.
///
/// `flutter test` forwards `--dart-define` into the test isolate but not the
/// process environment, so this is the fallback for a runner that cannot set
/// the environment variable:
/// `flutter test test/part_golden_test.dart --dart-define=A2UIGEN_UPDATE_GOLDENS=1`.
const String kUpdateGoldensDefine = String.fromEnvironment(kUpdateGoldensVar);

/// This package's root directory: `flutter test` runs with the package
/// directory as the process cwd.
String packageRoot() => io.Directory.current.absolute.path;

/// Whether the golden gates should rewrite their goldens instead of comparing.
///
/// Read from [kUpdateGoldensVar] in the process environment, or from the
/// [kUpdateGoldensDefine] `--dart-define` of the same name. Accepted spellings
/// of "on": `1`, `true`, `yes` (case-insensitive). Anything else — including an
/// empty value — means "compare".
bool updateGoldensEnabled([Map<String, String>? environment]) {
  final Map<String, String> env = environment ?? io.Platform.environment;
  final String? raw =
      env[kUpdateGoldensVar] ??
      (kUpdateGoldensDefine.isEmpty ? null : kUpdateGoldensDefine);
  if (raw == null) return false;
  final String value = raw.trim().toLowerCase();
  return value == '1' || value == 'true' || value == 'yes';
}

/// The on-disk path of the golden [relative] to `test/goldens/`.
String goldenPath(String relative) =>
    p.join(packageRoot(), 'test', 'goldens', relative);

/// The exact text a golden file holds for the artifact [generated].
String goldenTextFor(String generated) =>
    generated.endsWith('\n') ? generated : '$generated\n';

/// The golden's contents, or null when the golden does not exist yet.
String? readGolden(String relative) {
  final io.File file = io.File(goldenPath(relative));
  return file.existsSync() ? file.readAsStringSync() : null;
}

/// Writes [generated] to the golden at [relative], creating `test/goldens/…`
/// directories as needed. Returns the package-relative golden path.
String writeGolden(String relative, String generated) {
  final io.File file = io.File(goldenPath(relative));
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(goldenTextFor(generated));
  return p.join('test', 'goldens', relative);
}

/// Compares the freshly produced artifact [generated] with the golden at
/// [relative] (a path under `test/goldens/`).
///
/// * In update mode ([updateGoldensEnabled]) the golden is rewritten from
///   [generated] and the check passes.
/// * When the golden is missing, the failure names the capture command.
/// * When it differs, the failure carries a line diff ([diffReport]).
///
/// [label] names the artifact being pinned (the library / catalog) and [suite]
/// is the test file whose update-mode run captures it.
void expectGolden({
  required String golden,
  required String generated,
  required String label,
  required String suite,
}) {
  final String goldenRelative = p.join('test', 'goldens', golden);
  if (updateGoldensEnabled()) {
    final String written = writeGolden(golden, generated);
    // ignore: avoid_print
    print('a2uigen: rewrote $written from $label');
    return;
  }
  final String? existing = readGolden(golden);
  if (existing == null) {
    fail(
      'no golden for $label at $goldenRelative. Capture the current generator '
      'output with:\n'
      '    $kUpdateGoldensVar=1 flutter test $suite',
    );
  }
  final String expected = goldenTextFor(generated);
  if (existing == expected) return;
  fail(
    diffReport(
      existing,
      expected,
      label: label,
      golden: goldenRelative,
      suite: suite,
    ),
  );
}

/// A readable, deterministic line diff between the captured [expected] golden
/// and the freshly produced [actual] artifact.
///
/// The common head and tail are trimmed; the changed region is printed with
/// `-` (golden) and `+` (generated) markers and 3 lines of surrounding context,
/// capped at [maxLines] printed lines so a large drift still fits in a test
/// report (the cap is announced when it bites).
String diffReport(
  String expected,
  String actual, {
  required String label,
  required String golden,
  required String suite,
  int maxLines = 160,
}) {
  final List<String> goldenLines = expected.split('\n');
  final List<String> actualLines = actual.split('\n');

  int head = 0;
  while (head < goldenLines.length &&
      head < actualLines.length &&
      goldenLines[head] == actualLines[head]) {
    head++;
  }
  int tail = 0;
  while (tail < goldenLines.length - head &&
      tail < actualLines.length - head &&
      goldenLines[goldenLines.length - 1 - tail] ==
          actualLines[actualLines.length - 1 - tail]) {
    tail++;
  }
  final List<String> goldenMid = goldenLines.sublist(
    head,
    goldenLines.length - tail,
  );
  final List<String> actualMid = actualLines.sublist(
    head,
    actualLines.length - tail,
  );

  final StringBuffer buffer = StringBuffer()
    ..writeln('golden mismatch for $label')
    ..writeln('  golden:    $golden (${goldenLines.length} lines)')
    ..writeln('  generated: (${actualLines.length} lines)')
    ..writeln('  first differing line: ${head + 1}')
    ..writeln('  --- $golden (golden)');
  const int context = 3;
  final int contextHead = head < context ? head : context;
  for (int i = head - contextHead; i < head; i++) {
    buffer.writeln(' ${_clip(goldenLines[i])}');
  }
  int printed = 0;
  void emit(List<String> lines, String marker) {
    for (final String line in lines) {
      if (printed >= maxLines) return;
      buffer.writeln('$marker${_clip(line)}');
      printed++;
    }
  }

  emit(goldenMid, '-');
  buffer.writeln('  +++ generated');
  emit(actualMid, '+');
  if (printed >= maxLines) {
    buffer.writeln(
      '  … diff truncated at $maxLines printed lines '
      '(${goldenMid.length} golden / ${actualMid.length} generated lines '
      'differ)',
    );
  } else {
    final int contextTail = tail < context ? tail : context;
    for (
      int i = goldenLines.length - tail;
      i < goldenLines.length - tail + contextTail;
      i++
    ) {
      buffer.writeln(' ${_clip(goldenLines[i])}');
    }
  }
  buffer.writeln(
    'Re-capture the goldens only when the difference is intended:\n'
    '    $kUpdateGoldensVar=1 flutter test $suite',
  );
  final String report = buffer.toString();
  return report.endsWith('\n') ? report : '$report\n';
}

/// Keeps a single diff line to a printable width (long schema literals are
/// emitted on one line by the generator and would otherwise flood the report).
String _clip(String line) =>
    line.length <= 200 ? line : '${line.substring(0, 200)}…';
