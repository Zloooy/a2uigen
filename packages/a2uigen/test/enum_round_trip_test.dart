/// Round-trip for the 0.4.0 enum route: an authored catalog document whose
/// property carries an inline `enum` + `default` → `CatalogAnalyzer` →
/// `PropsClassEmitter` → the enum class, wire values equal in order.
///
/// The 0.3.x contract this file used to pin — a hand-written enum class read
/// by `PropsReader`, unbundled through `SchemaAssembler`, and re-emitted by
/// the old `props_class_emitter.dart` as `<Pascal(base)><Pascal(field)>Choice`
/// with a `switch`-arm `fromJson` — is gone. In 0.4.0 (S3.2, D22/D23) the
/// enum TYPE comes from `CatalogAnalyzer.analyze` (the analyzer names it
/// `<Parent><PascalField>`, or `FlexJustify`/`FlexAlign` for the Row/Column
/// pair) and the emitter declares the class in the props file beside the
/// field, named exactly as the analyzer named the type, with:
///
/// * one `member('wire');` constant per schema `enum` value, in order,
/// * `const <Name>(this.wire);` + `final String wire;`,
/// * `String toJson() => wire;`,
/// * a for-loop `static <Name>? fromJson(String? value)` that returns null
///   for an unknown wire (no switch arms, no `A2uiEnum`, no arity workaround),
/// * the field typed with the enum class and the schema `default` as its Dart
///   default (D18), behind `codec: const A2uiExactCodec(<authored>, <name>Codec)`
///   (D23).
///
/// The forward half (hand-written enum → `PropsReader` → generated decoder
/// codec) is the annotation route's contract, owned by `code_emitter_test.dart`
/// and the app-side tests; nothing here re-reads generated code with
/// `PropsReader`.
///
/// Run:
/// ```
/// cd packages/a2uigen && fvm dart test test/enum_round_trip_test.dart
/// ```
library;

import 'dart:convert';
import 'dart:io' as io;

import 'package:a2uigen/src/schema_to_props/catalog_loader.dart';
import 'package:a2uigen/src/schema_to_props/props_class_emitter.dart';
import 'package:test/test.dart';

// -----------------------------------------------------------------------------
// The authored document the loop starts from
// -----------------------------------------------------------------------------

/// The catalog id: the segment before `catalog.json` is the base name the
/// definition file derives from (`enum_round_trip_catalog_definition.dart`).
const String kEnumCatalogId =
    'https://example.com/catalogs/enum_round_trip/catalog.json';

/// The catalog document [loop] emits: an `Align` component whose `align`
/// property is the two-member vocabulary, and a `Justify` component whose
/// `justify` property is the seven-member vocabulary — the arity case the
/// deleted wide-`A2uiEnum` workaround existed for. Both inline the `enum` list
/// and one `default`, exactly as the published basic catalog does for
/// `Text.variant`.
Map<String, Object?> enumDocument() => <String, Object?>{
  r'$schema': 'https://json-schema.org/draft/2020-12/schema',
  r'$id': kEnumCatalogId,
  'protocolVersion': '1.0',
  'catalogId': kEnumCatalogId,
  'title': 'Enum round-trip catalog',
  'description': 'Inline enum vocabularies for the 0.4.0 emitter.',
  'instructions': 'Use the components as documented.',
  r'$defs': const <String, Object?>{},
  'components': <String, Object?>{
    'Align': <String, Object?>{
      'type': 'object',
      'description': 'Aligns its content.',
      'required': <Object?>['component'],
      'properties': <String, Object?>{
        'component': <String, Object?>{'const': 'Align'},
        'align': <String, Object?>{
          'type': 'string',
          'description': 'Header alignment.',
          'enum': <Object?>['left', 'right'],
          'default': 'right',
        },
      },
    },
    'Justify': <String, Object?>{
      'type': 'object',
      'description': 'Justifies its content along the main axis.',
      'required': <Object?>['component'],
      'properties': <String, Object?>{
        'component': <String, Object?>{'const': 'Justify'},
        'justify': <String, Object?>{
          'type': 'string',
          'description': 'Main axis arrangement.',
          'enum': <Object?>[
            'start',
            'center',
            'end',
            'spaceBetween',
            'spaceAround',
            'spaceEvenly',
            'stretch',
          ],
        },
      },
    },
  },
  'functions': const <String, Object?>{},
};

/// Wire values, spelled independently of the document above.
const List<String> kAlignWires = <String>['left', 'right'];
const List<String> kJustifyWires = <String>[
  'start',
  'center',
  'end',
  'spaceBetween',
  'spaceAround',
  'spaceEvenly',
  'stretch',
];

/// Loads [enumDocument] through the CLI's loader and emits the catalog.
CatalogEmission loop() {
  final List<String> errors = <String>[];
  final LoadedCatalog? loaded = loadCatalogDocument(
    jsonEncode(enumDocument()),
    path: 'enum_round_trip.json',
    stderr: errors.add,
  );
  if (loaded == null) {
    throw StateError('the fixture document did not load: $errors');
  }
  return PropsClassEmitter().emitCatalog(loaded);
}

/// The emitted file [name], with a readable failure when the naming rule moved.
String fileOf(CatalogEmission emission, String name) {
  final String? source = emission.files[name];
  if (source == null) {
    throw StateError(
      'the emission has no "$name"; it has ${emission.files.keys.toList()}',
    );
  }
  return source;
}

/// The `enum <name> { ... }` [source] declares (brace-balanced scan).
String enumDeclaration(String source, String name) {
  final int start = source.indexOf('enum $name {');
  expect(
    start,
    isNonNegative,
    reason: 'the emitted source declares no "enum $name":\n$source',
  );
  int depth = 0;
  for (int i = start + 'enum $name'.length; i < source.length; i++) {
    if (source[i] == '{') {
      depth++;
    } else if (source[i] == '}') {
      depth--;
      if (depth == 0) return source.substring(start, i + 1);
    }
  }
  throw StateError('unbalanced braces in the "enum $name" declaration');
}

/// The `(member, wire)` pairs of the leading constant list of `enum [name]`.
List<(String, String)> enumMembers(String source, String name) {
  final String decl = enumDeclaration(source, name);
  final int open = decl.indexOf('{');
  final int semicolon = decl.indexOf(';', open);
  expect(
    semicolon,
    isNonNegative,
    reason: 'the enum declaration has no constant-list terminator:\n$decl',
  );
  return <(String, String)>[
    for (final RegExpMatch m in RegExp(
      r"([A-Za-z_$][A-Za-z0-9_$]*)\('([^']*)'\)",
    ).allMatches(decl.substring(open + 1, semicolon)))
      (m.group(1)!, m.group(2)!),
  ];
}

/// The parameter declaration line for [name] in [source], or null.
String? parameterLine(String source, String name) {
  final RegExp tail = RegExp(r'\b' + RegExp.escape(name) + r'(?:\s*=.*)?,\s*$');
  for (final String line in source.split('\n')) {
    final String trimmed = line.trim();
    if (trimmed.isEmpty || trimmed.startsWith('//')) continue;
    if (trimmed.startsWith('abstract class')) continue;
    if (trimmed.startsWith('enum ')) continue;
    if (tail.hasMatch(trimmed)) return trimmed;
  }
  return null;
}

void main() {
  late final CatalogEmission emission;
  late final String align;
  late final String justify;

  setUpAll(() {
    emission = loop();
    align = fileOf(emission, 'align_props.dart');
    justify = fileOf(emission, 'justify_props.dart');
  });

  group('the emitter declares the analyzer-named enum class in the props file', () {
    test(
      'a two-member vocabulary round-trips with its wire values in order',
      () {
        expect(
          align,
          contains('enum AlignAlign {'),
          reason:
              'D22: the class is named exactly as CatalogAnalyzer names the '
              'type (<Parent><PascalField>); the old <Props><Field>Choice name '
              'is gone',
        );
        expect(
          enumMembers(
            align,
            'AlignAlign',
          ).map(((String, String) m) => m.$2).toList(),
          kAlignWires,
          reason:
              'the re-emitted wire values must equal the originals in order',
        );
        final String decl = enumDeclaration(align, 'AlignAlign');
        expect(decl, contains('const AlignAlign(this.wire);'));
        expect(decl, contains('final String wire;'));
        expect(
          RegExp(r'String\s+toJson\(\)\s*=>\s*wire\s*;').hasMatch(decl),
          isTrue,
          reason: 'the encode half is `String toJson() => wire;`',
        );
        expect(
          decl,
          contains('static AlignAlign? fromJson(String? value)'),
          reason: 'the decode half is the generated fromJson the codec calls',
        );
        expect(
          RegExp(r'for \(final AlignAlign v in values\)').hasMatch(decl),
          isTrue,
          reason: 'the decode half is a for-loop over the members',
        );
        expect(
          RegExp(r'return null;').hasMatch(decl),
          isTrue,
          reason: 'an unknown wire value decodes to null, not a throw',
        );
        expect(
          decl,
          isNot(contains('switch')),
          reason: 'the 0.3.x switch-arm fromJson must not return',
        );
      },
    );

    test('the field is typed with the enum class and carries the schema '
        'default as its Dart default (D18) behind an exact codec (D23)', () {
      final String? line = parameterLine(align, 'align');
      expect(line, isNotNull);
      expect(
        line,
        contains('AlignAlign align = '),
        reason: 'the schema `default: right` becomes the Dart default',
      );
      expect(line, contains("= 'right'"));
      expect(line, contains('A2uiExactCodec('));
      expect(
        line,
        contains(', alignAlignCodec)'),
        reason:
            'the inner is the generated codec constant <lowerCamel(type)>Codec',
      );
      expect(
        align,
        contains('/// Header alignment.'),
        reason: 'D18: the property description rides the doc comment',
      );
    });

    test('a seven-member vocabulary survives with no arity note', () {
      // The deleted five-slot wide-`A2uiEnum` workaround must not return.
      expect(
        enumMembers(
          justify,
          'JustifyJustify',
        ).map(((String, String) m) => m.$2).toList(),
        kJustifyWires,
        reason: 'all seven wire values must be re-emitted, in order',
      );
      expect(justify, isNot(contains('note:')));
      expect(justify, isNot(contains('wide')));
      expect(justify, isNot(contains('five slots')));
      expect(justify, isNot(contains('A2uiEnum')));
    });
  });

  group('the published vocabularies survive the loop unchanged', () {
    late final CatalogEmission v1;

    setUpAll(() {
      // The vendored copy of the published v1.0 basic catalog committed in
      // test/fixtures/catalogs/ — byte-identical to the upstream document
      // (see that directory's NOTICE), so the suite needs no a2ui checkout.
      const String path = 'test/fixtures/catalogs/basic_v1_catalog.json';
      final io.File file = io.File(path);
      if (!file.existsSync()) {
        throw StateError('the vendored catalog fixture is missing: $path');
      }
      final List<String> errors = <String>[];
      final LoadedCatalog? loaded = loadCatalogDocument(
        file.readAsStringSync(),
        path: path,
        stderr: errors.add,
      );
      if (loaded == null) {
        throw StateError('the published catalog did not load: $errors');
      }
      v1 = PropsClassEmitter().emitCatalog(loaded);
    });

    test('Text.variant keeps its two wire values and its default', () {
      final String text = fileOf(v1, 'text_props.dart');
      expect(
        enumMembers(
          text,
          'TextVariant',
        ).map(((String, String) m) => m.$2).toList(),
        <String>['caption', 'body'],
      );
      expect(parameterLine(text, 'variant'), contains("TextVariant variant ="));
      expect(parameterLine(text, 'variant'), contains("= 'body'"));
    });

    test(
      'the seven-member FlexJustify vocabulary survives with no arity note',
      () {
        final String column = fileOf(v1, 'column_props.dart');
        expect(
          enumMembers(
            column,
            'FlexJustify',
          ).map(((String, String) m) => m.$2).toList(),
          kJustifyWires,
          reason: 'seven values, no arity limit',
        );
        expect(column, isNot(contains('A2uiEnum')));
        expect(
          enumDeclaration(column, 'FlexJustify'),
          contains('static FlexJustify? fromJson(String? value)'),
        );
      },
    );

    test('the member names are the wire spellings, sanitized', () {
      final String column = fileOf(v1, 'column_props.dart');
      expect(
        enumMembers(
          column,
          'FlexJustify',
        ).map(((String, String) m) => m.$1).toList(),
        kJustifyWires,
        reason: 'a camelCase wire value keeps its spelling as the member name',
      );
    });
  });
}
