library;

import 'dart:io' as io;

import 'package:a2uigen/a2uigen.dart' as api;
import 'package:build/build.dart' show Builder, BuilderOptions;
import 'package:test/test.dart';

const List<String> kAllowedExports = <String>[
  "export 'package:a2uigen_annotation/a2uigen_annotation.dart';",
  "export 'builder.dart' show a2uiPropsBuilder;",
];

String _normalize(String line) => line.replaceAll(RegExp(r'\s+'), ' ').trim();

String _barrelSource() {
  final io.File barrel = io.File('lib/a2uigen.dart');
  expect(
    barrel.existsSync(),
    isTrue,
    reason:
        'the published barrel must exist at lib/a2uigen.dart '
        '(read relative to the package root; cwd is ${io.Directory.current})',
  );
  return barrel.readAsStringSync();
}

List<String> _exportDirectives(String source) {
  return source
      .split('\n')
      .join('\n')
      .split(RegExp(r';\s*\n'))
      .map((String chunk) {
        final int start = chunk.indexOf('export ');
        if (start < 0) return null;

        final String directive = chunk.substring(start).trim();
        return _normalize('$directive;');
      })
      .whereType<String>()
      .toList();
}

void main() {
  group('sealed public API: the barrel exposes exactly the builder factory '
      'plus the annotation re-export', () {
    test('a2uiPropsBuilder is exported and is a Builder factory', () {
      final Builder Function(BuilderOptions options) factory =
          api.a2uiPropsBuilder;
      expect(factory, isNotNull);
      expect(
        factory,
        isA<Builder Function(BuilderOptions)>(),
        reason:
            'the barrel must export the build_runner factory with the '
            'Builder Function(BuilderOptions) signature named in build.yaml',
      );
    });

    test(
      'the annotation re-export is live (const A2uiGenProps() constructs)',
      () {
        const api.A2uiGenProps marker = api.A2uiGenProps();
        expect(marker, isA<api.A2uiGenProps>());
        expect(
          marker.runtimeType.toString(),
          'A2uiGenProps',
          reason:
              'the re-exported marker must be the annotation class itself, '
              'not a same-named stand-in',
        );
      },
    );

    test('the barrel source declares EXACTLY the two allowed export lines', () {
      final List<String> exports = _exportDirectives(_barrelSource());
      expect(
        exports,
        equals(kAllowedExports.map(_normalize).toList()),
        reason:
            'the published barrel must export only '
            '${kAllowedExports.join(' and ')}. An internal (src/…) export has '
            'leaked back into the public surface — move the test that needs '
            'it to a direct package:a2uigen/src/… import instead. '
            'Found: $exports',
      );
    });

    test('no export line references src/', () {
      final List<String> offenders = _exportDirectives(_barrelSource())
          .where((String line) => line.contains('src/'))
          .toList();
      expect(
        offenders,
        isEmpty,
        reason:
            'the barrel must not export anything from src/; offenders: '
            '$offenders',
      );
    });
  });
}
