/// Pin for the sealed public API (G3): compile-time references to the barrel's
/// two members, plus a source-level guard that it exports nothing from `src/`.
library;

import 'dart:io' as io;

import 'package:a2uigen/a2uigen.dart' as api;
import 'package:build/build.dart' show Builder, BuilderOptions;
import 'package:flutter_test/flutter_test.dart';

/// The barrel's two allowed export directives, in order, normalised.
const List<String> kAllowedExports = <String>[
  "export 'package:a2uigen_annotation/a2uigen_annotation.dart';",
  "export 'builder.dart' show a2uiPropsBuilder;",
];

/// Collapses whitespace so the pin compares directives, not formatting.
String _normalize(String line) => line.replaceAll(RegExp(r'\s+'), ' ').trim();

/// The barrel's source, read relative to the package root.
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

/// The `export` directives in [source], normalised, in source order.
List<String> _exportDirectives(String source) {
  return source
      .split('\n')
      // an export runs until its terminating semicolon.
      .join('\n')
      .split(RegExp(r';\s*\n'))
      .map((String chunk) {
        final int start = chunk.indexOf('export ');
        if (start < 0) return null;
        // re-append the ';' the split consumed.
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
      // compile-time: pins `Builder Function(BuilderOptions)`.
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
        // compile-time: only resolves via the a2uigen_annotation re-export.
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
      // names the offending line directly.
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
