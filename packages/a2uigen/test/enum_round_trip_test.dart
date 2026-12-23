library;

import 'dart:convert';
import 'dart:io' as io;

import 'package:a2uigen/src/schema_to_props/catalog_loader.dart';
import 'package:a2uigen/src/schema_to_props/props_class_emitter.dart';
import 'package:test/test.dart';

const String kEnumCatalogId =
    'https://example.com/catalogs/enum_round_trip/catalog.json';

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

String fileOf(CatalogEmission emission, String name) {
  final String? source = emission.files[name];
  if (source == null) {
    throw StateError(
      'the emission has no "$name"; it has ${emission.files.keys.toList()}',
    );
  }
  return source;
}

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
