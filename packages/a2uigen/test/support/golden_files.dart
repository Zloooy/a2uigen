library;

import 'dart:io' as io;

import 'package:test/test.dart';
import 'package:path/path.dart' as p;

const String kUpdateGoldensVar = 'A2UIGEN_UPDATE_GOLDENS';

const String kUpdateGoldensDefine = String.fromEnvironment(kUpdateGoldensVar);

String packageRoot() => io.Directory.current.absolute.path;

bool updateGoldensEnabled([Map<String, String>? environment]) {
  final Map<String, String> env = environment ?? io.Platform.environment;
  final String? raw =
      env[kUpdateGoldensVar] ??
      (kUpdateGoldensDefine.isEmpty ? null : kUpdateGoldensDefine);
  if (raw == null) return false;
  final String value = raw.trim().toLowerCase();
  return value == '1' || value == 'true' || value == 'yes';
}

String goldenPath(String relative) =>
    p.join(packageRoot(), 'test', 'goldens', relative);

String goldenTextFor(String generated) =>
    generated.endsWith('\n') ? generated : '$generated\n';

String? readGolden(String relative) {
  final io.File file = io.File(goldenPath(relative));
  return file.existsSync() ? file.readAsStringSync() : null;
}

String writeGolden(String relative, String generated) {
  final io.File file = io.File(goldenPath(relative));
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(goldenTextFor(generated));
  return p.join('test', 'goldens', relative);
}

void expectGolden({
  required String golden,
  required String generated,
  required String label,
  required String suite,
}) {
  final String goldenRelative = p.join('test', 'goldens', golden);
  if (updateGoldensEnabled()) {
    final String written = writeGolden(golden, generated);

    print('a2uigen: rewrote $written from $label');
    return;
  }
  final String? existing = readGolden(golden);
  if (existing == null) {
    fail(
      'no golden for $label at $goldenRelative. Capture the current generator '
      'output with:\n'
      '    $kUpdateGoldensVar=1 dart test $suite',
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
    '    $kUpdateGoldensVar=1 dart test $suite',
  );
  final String report = buffer.toString();
  return report.endsWith('\n') ? report : '$report\n';
}

String _clip(String line) =>
    line.length <= 200 ? line : '${line.substring(0, 200)}…';
