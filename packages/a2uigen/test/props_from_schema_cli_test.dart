/// Contract tests for the `props_from_schema` CLI: catalog JSON in, the 0.4.0
/// props surface out.
///
/// These tests own the CLI surface: argument parsing, exit codes, the
/// `--catalog` / `--out` interface, the document-level failure paths, and the
/// D24 output set a run writes (one props file per component, one args file
/// per function, one catalog definition file per catalog, and scaffold
/// component/function classes that are created only when absent). The
/// per-property emission rules (D17/D18/D22/D23) are pinned by the emitter
/// contract tests in `props_class_emitter_test.dart`; this file asserts only
/// the CLI-level consequences of them, so a rule change has exactly one
/// failing file.
///
/// The input fixtures are **builder-emitted wire**: the map shape a
/// `@A2uiGenCatalogDef(builder:)` function returns and the catalog-JSON export
/// path writes verbatim — raw `const` discriminators, raw `{'$ref':
/// '#/$defs/…'}` pointers into the document's own `$defs`, `commonTypesRef`
/// markers with the `oneOf` union spelled inline beside them, and inline
/// `enum` + `default`. That is the shape `propsFromSchema` ingests, and it is
/// not the `@const`/`@ref` marker form the annotation route's schema emits.
/// Nothing here reuses `props_class_emitter_test.dart`'s in-file maps.
///
/// Exit codes are the sysexits subset the CLI documents: `0` success, `64`
/// (`EX_USAGE`) for argument errors, `66` (`EX_DATAERR`) for a document the run
/// cannot consume — unreadable, not JSON, not an object, or carrying a
/// lint-Catalog error finding.
///
/// Run:
/// ```
/// cd packages/a2uigen && fvm flutter test test/props_from_schema_cli_test.dart
/// ```
library;

import 'dart:convert';
import 'dart:io' as io;

import 'package:a2uigen/src/schema_to_props/props_from_schema.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/analyzer_harness.dart' show dartExecutable;

// -----------------------------------------------------------------------------
// Builder-emitted wire fixtures
// -----------------------------------------------------------------------------

/// The `DataBinding` union member in builder-emitted wire form (the shape
/// `test/goldens/catalogs/table_catalog.json` carries for a builder map).
const Map<String, Object?> kWireBinding = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    '@path': <String, Object?>{'type': 'string'},
  },
  'required': <Object?>['@path'],
  'commonTypesRef': 'common_types.json#/\$defs/DataBinding',
};

/// The `FunctionCall` union member in builder-emitted wire form.
const Map<String, Object?> kWireCall = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    '@call': <String, Object?>{'type': 'string'},
  },
  'required': <Object?>['@call'],
  'commonTypesRef': 'common_types.json#/\$defs/FunctionCall',
};

/// The document-local `$defs` the fixtures point at with a raw
/// `{'$ref': '#/$defs/…'}`.
const Map<String, Object?> kWireDefs = <String, Object?>{
  'Weight': <String, Object?>{
    'type': 'number',
    'description':
        "The relative weight of this component within a Row or Column. This "
        "is similar to the CSS 'flex-grow' property.",
  },
  'TableRows': <String, Object?>{
    'type': 'array',
    'description': 'The rows of the table.',
    'items': <String, Object?>{
      'type': 'object',
      'description': 'One row of the table.',
      'required': <Object?>['label'],
      'properties': <String, Object?>{
        'label': <String, Object?>{
          'description': 'The row label.',
          'type': 'string',
        },
        'value': <String, Object?>{
          'description': 'The row value.',
          'type': 'string',
        },
      },
    },
  },
};

/// The builder-emitted `Text` component: the raw `const` discriminator, an
/// inline `oneOf` DynamicString, an inline `enum` with a `default`, and a raw
/// `$defs` pointer for `weight`.
const Map<String, Object?> kWireTextComponent = <String, Object?>{
  'type': 'object',
  'description': 'Displays text to the user.',
  'required': <Object?>['component', 'text'],
  'properties': <String, Object?>{
    'component': <String, Object?>{'const': 'Text'},
    'text': <String, Object?>{
      'description': 'The text content to display.',
      'oneOf': <Object?>[
        <String, Object?>{'type': 'string'},
        kWireBinding,
        kWireCall,
      ],
      'commonTypesRef': 'common_types.json#/\$defs/DynamicString',
    },
    'variant': <String, Object?>{
      'description': 'A hint for the base text style.',
      'type': 'string',
      'enum': <Object?>['caption', 'body'],
      'default': 'body',
    },
    'weight': <String, Object?>{r'$ref': r'#/$defs/Weight'},
  },
};

/// The builder-emitted `Table` component: the allOf-composed envelope plus an
/// object branch whose `rows` property is a **bare `$ref` into `#/$defs`**
/// (array-of-object, singular def name so the analyzer names the model
/// `TableRows`) and whose `weight` is a bare `$ref` to a scalar def.
const Map<String, Object?> kWireTableComponent = <String, Object?>{
  'type': 'object',
  'description': 'A table of label/value rows.',
  'allOf': <Object?>[
    <String, Object?>{r'$ref': r'common_types.json#/$defs/ComponentCommon'},
    <String, Object?>{
      'type': 'object',
      'required': <Object?>['component', 'rows'],
      'properties': <String, Object?>{
        'component': <String, Object?>{'const': 'Table'},
        'rows': <String, Object?>{r'$ref': r'#/$defs/TableRows'},
        'weight': <String, Object?>{r'$ref': r'#/$defs/Weight'},
      },
    },
  ],
};

/// The builder-emitted `CheckBox` component: the `Checkable` mixin as an
/// `allOf` member, plus the own branch whose `value` is a `DynamicBoolean`.
const Map<String, Object?> kWireCheckBoxComponent = <String, Object?>{
  'type': 'object',
  'description': 'A checkbox the user toggles.',
  'allOf': <Object?>[
    <String, Object?>{r'$ref': r'common_types.json#/$defs/Checkable'},
    <String, Object?>{
      'type': 'object',
      'required': <Object?>['component', 'label', 'value'],
      'properties': <String, Object?>{
        'component': <String, Object?>{'const': 'CheckBox'},
        'label': <String, Object?>{
          'description': 'The text shown beside the box.',
          'oneOf': <Object?>[
            <String, Object?>{'type': 'string'},
            kWireBinding,
            kWireCall,
          ],
          'commonTypesRef': 'common_types.json#/\$defs/DynamicString',
        },
        'value': <String, Object?>{
          'description': 'The current state of the checkbox.',
          'oneOf': <Object?>[
            <String, Object?>{'type': 'boolean'},
            kWireBinding,
            kWireCall,
          ],
          'commonTypesRef': 'common_types.json#/\$defs/DynamicBoolean',
        },
        'weight': <String, Object?>{r'$ref': r'#/$defs/Weight'},
      },
    },
  ],
};

/// The builder-emitted `Card` component: the single-child `Child` union.
const Map<String, Object?> kWireCardComponent = <String, Object?>{
  'type': 'object',
  'description': 'Frames a single child component.',
  'required': <Object?>['component', 'child'],
  'properties': <String, Object?>{
    'component': <String, Object?>{'const': 'Card'},
    'child': <String, Object?>{
      'description': 'The ID of the single child component.',
      'anyOf': <Object?>[
        <String, Object?>{'type': 'string'},
        <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'componentId': <String, Object?>{
              'commonTypesRef': 'common_types.json#/\$defs/ComponentId',
            },
            'path': <String, Object?>{'type': 'string'},
          },
          'required': <Object?>['componentId', 'path'],
        },
      ],
      'commonTypesRef': 'common_types.json#/\$defs/Child',
    },
    'weight': <String, Object?>{r'$ref': r'#/$defs/Weight'},
  },
};

/// The builder-emitted `DateTimeInput` component: the multi-word name whose
/// snake_case form (`date_time_input`) the file-naming rule pins.
const Map<String, Object?> kWireDateTimeInputComponent = <String, Object?>{
  'type': 'object',
  'description': 'Picks a date and/or time.',
  'required': <Object?>['component'],
  'properties': <String, Object?>{
    'component': <String, Object?>{'const': 'DateTimeInput'},
    'label': <String, Object?>{
      'description': 'The label above the field.',
      'type': 'string',
    },
  },
};

/// The builder-emitted `openUrl` function: `properties.args` holds the argument
/// object, with a required `url` and an optional plain-string `target`.
const Map<String, Object?> kWireOpenUrlFunction = <String, Object?>{
  'type': 'object',
  'description': 'Opens the specified URL in a browser or handler.',
  'returnType': 'void',
  'requiresUserActivation': true,
  'allowedCallers': 'rendererOnly',
  'required': <Object?>['@call', 'args'],
  'properties': <String, Object?>{
    '@call': <String, Object?>{'const': 'openUrl'},
    'args': <String, Object?>{
      'type': 'object',
      'description': 'Arguments for the openUrl call.',
      'required': <Object?>['url'],
      'properties': <String, Object?>{
        'url': <String, Object?>{
          'description': 'The URL to open.',
          'oneOf': <Object?>[
            <String, Object?>{'type': 'string', 'format': 'uri'},
            kWireBinding,
            kWireCall,
          ],
          'commonTypesRef': 'common_types.json#/\$defs/DynamicString',
        },
        'target': <String, Object?>{
          'description': 'Where to open it.',
          'type': 'string',
        },
      },
    },
  },
};

/// The builder-emitted `formatString` function: one required `value` argument.
const Map<String, Object?> kWireFormatStringFunction = <String, Object?>{
  'type': 'object',
  'description': 'Formats a string with \${...} placeholders.',
  'returnType': 'string',
  'required': <Object?>['@call', 'args'],
  'properties': <String, Object?>{
    '@call': <String, Object?>{'const': 'formatString'},
    'args': <String, Object?>{
      'type': 'object',
      'description': 'Arguments for the formatString call.',
      'required': <Object?>['value'],
      'properties': <String, Object?>{
        'value': <String, Object?>{
          'description': 'The string with placeholders to format.',
          'oneOf': <Object?>[
            <String, Object?>{'type': 'string'},
            kWireBinding,
            kWireCall,
          ],
          'commonTypesRef': 'common_types.json#/\$defs/DynamicString',
        },
      },
    },
  },
};

/// A builder-emitted v1.0 catalog document (the default five components and
/// two functions the cases below read).
///
/// The `catalogId`'s segment before `catalog.json` is the catalog base name
/// (`_catalogBaseName`), so the definition file this document produces is
/// `wire_catalog_definition.dart`.
Map<String, Object?> wireDocument({
  Map<String, Object?> components = const <String, Object?>{
    'Text': kWireTextComponent,
    'Table': kWireTableComponent,
    'CheckBox': kWireCheckBoxComponent,
    'Card': kWireCardComponent,
    'DateTimeInput': kWireDateTimeInputComponent,
  },
  Map<String, Object?> functions = const <String, Object?>{
    'openUrl': kWireOpenUrlFunction,
    'formatString': kWireFormatStringFunction,
  },
  Map<String, Object?> defs = kWireDefs,
  String catalogId = 'https://example.com/catalogs/wire/catalog.json',
}) => <String, Object?>{
  r'$schema': 'https://json-schema.org/draft/2020-12/schema',
  r'$id': catalogId,
  'protocolVersion': '1.0',
  'catalogId': catalogId,
  'title': 'Builder wire catalog',
  'description':
      'A builder-emitted v1.0 catalog for the props_from_schema CLI.',
  'instructions': 'Use the components as documented.',
  r'$defs': defs,
  'components': components,
  'functions': functions,
};

/// The D24 file set [wireDocument] must produce, in write order: each
/// component's props file followed by its scaffold, each function's args file
/// followed by its scaffold, and the catalog definition file last.
const List<String> kWireOutFiles = <String>[
  'text_props.dart',
  'text_component.dart',
  'table_props.dart',
  'table_component.dart',
  'check_box_props.dart',
  'check_box_component.dart',
  'card_props.dart',
  'card_component.dart',
  'date_time_input_props.dart',
  'date_time_input_component.dart',
  'open_url_args.dart',
  'open_url_function.dart',
  'format_string_args.dart',
  'format_string_function.dart',
  'wire_catalog_definition.dart',
];

/// A second, unrelated builder-emitted document for the repeatable
/// `--catalog` cases: one component (`Badge`), no functions.
Map<String, Object?> otherWireDocument() => wireDocument(
  catalogId: 'https://example.com/catalogs/badge/catalog.json',
  components: <String, Object?>{
    'Badge': <String, Object?>{
      'type': 'object',
      'description': 'A small status pill.',
      'required': <Object?>['component'],
      'properties': <String, Object?>{
        'component': <String, Object?>{'const': 'Badge'},
        'tone': <String, Object?>{
          'description': 'The colour role of the pill.',
          'type': 'string',
          'enum': <Object?>['info', 'warning'],
          'default': 'info',
        },
      },
    },
  },
  functions: const <String, Object?>{},
);

/// The D24 file set [otherWireDocument] must produce.
const List<String> kBadgeOutFiles = <String>[
  'badge_props.dart',
  'badge_component.dart',
  'badge_catalog_definition.dart',
];

/// The published v1.0 basic catalog (`a2ui/catalogs/basic/v1/catalog.json`),
/// read from the specification checkout. This is the real-world input
/// acceptance item (a) names. Returns null when the checkout is absent (the
/// file lives outside `packages/a2uigen/`, so a packaged checkout has no
/// `../../a2ui` sibling); the cases that read it then return early.
Map<String, Object?>? readPublishedBasicCatalog() {
  const String path = '../../a2ui/catalogs/basic/v1/catalog.json';
  final io.File file = io.File(path);
  if (!file.existsSync()) return null;
  return jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
}

// -----------------------------------------------------------------------------
// CLI harness
// -----------------------------------------------------------------------------

/// An in-memory file system plus captured stderr for the pure
/// [propsFromSchema] run function.
class _Capture {
  /// Fake file system: path → contents. Pre-seeding a path here is how the
  /// D24 "scaffolds only when absent" rule is exercised without touching disk.
  final Map<String, String> files = <String, String>{};

  /// The files the CLI wrote: path → contents.
  final Map<String, String> written = <String, String>{};

  final StringBuffer err = StringBuffer();

  /// What the run printed through the optional `stdout` sink (D25: the coverage
  /// report goes to stdout when a sink is supplied, and to stderr as the
  /// fallback).
  final StringBuffer out = StringBuffer();

  String read(String path) {
    final String? content = files[path];
    if (content == null) {
      throw io.FileSystemException('no such file', path);
    }
    return content;
  }

  void write(String path, String content) => written[path] = content;

  void writeErr(String message) => err.write(message);

  void writeOut(String message) => out.write(message);

  /// The exit code of the last [_emit] run against this capture (`-1` before a
  /// run has happened).
  int exitCode = -1;
}

/// Runs the CLI over [args] with [capture] wired to all three effects.
Future<int> _run(List<String> args, _Capture capture) => propsFromSchema(
  args,
  read: capture.read,
  write: capture.write,
  stderr: capture.writeErr,
);

/// Runs the CLI over [args] with [capture] wired to all effects **plus** the
/// `stdout` sink (what `bin/props_from_schema.dart` passes): this is the route
/// the D25 coverage report is contracted to print on.
Future<int> _runOut(List<String> args, _Capture capture) => propsFromSchema(
  args,
  read: capture.read,
  write: capture.write,
  stderr: capture.writeErr,
  stdout: capture.writeOut,
);

/// Runs the CLI over [document] (installed at `catalogs/wire.json`) writing into
/// `out`, records the exit code on the capture, and returns it.
Future<_Capture> _emit(
  Map<String, Object?> document, {
  List<String> extra = const <String>[],
}) async {
  final _Capture capture = _Capture()
    ..files['catalogs/wire.json'] = _json(document);
  capture.exitCode = await _run(<String>[
    '--catalog',
    'catalogs/wire.json',
    '--out',
    'out',
    ...extra,
  ], capture);
  return capture;
}

/// Runs the CLI twice over [document]: the first run writes into `out`, the
/// second re-runs over the files the first one produced (the in-memory capture
/// serves them back through `read`), and returns the second capture.
///
/// This is how the D25 "running twice changes nothing" contract is exercised
/// without touching disk: the second run sees exactly what the first wrote.
Future<({Map<String, String> first, _Capture second})> _emitTwice(
  Map<String, Object?> document,
) async {
  final _Capture first = await _emit(document);
  final Map<String, String> written = Map<String, String>.of(first.written);
  final _Capture second = _Capture()
    ..files['catalogs/wire.json'] = _json(document)
    ..files.addAll(written);
  second.exitCode = await _run(<String>[
    '--catalog',
    'catalogs/wire.json',
    '--out',
    'out',
  ], second);
  return (first: written, second: second);
}

/// The D25 coverage report line for [total] / [shipped] / [exact] / [raw].
String _coverageLine({
  required int total,
  required int shipped,
  required int exact,
  required int raw,
}) =>
    'Coverage: $total properties (shipped codec: $shipped, exact codec with '
    'typed inner: $exact, left as Object?: $raw)';

/// Encodes [value] as the JSON text the CLI reads. [_plain] first so the
/// result is plain `Map<String, Object?>`/`List<Object?>` JSON — the static
/// shape `jsonDecode` hands the loader — rather than the typed collection
/// literals the fixtures are written with.
String _json(Object? value) => jsonEncode(_plain(value));

Object? _plain(Object? value) {
  if (value is Map) {
    return <String, Object?>{
      for (final MapEntry<Object?, Object?> entry in value.entries)
        '${entry.key}': _plain(entry.value),
    };
  }
  if (value is List) return value.map(_plain).toList();
  return value;
}

/// Parses [source] as a JSON object (mutating a fixture before a case reads it).
Map<String, Object?> _decode(String source) {
  final Object? decoded = jsonDecode(source);
  if (decoded is! Map) {
    throw ArgumentError.value(source, 'source', 'not a JSON object');
  }
  return _plain(decoded) as Map<String, Object?>;
}

/// A deep copy of [document] through JSON.
Map<String, Object?> _copy(Map<String, Object?> document) =>
    _decode(_json(document));

/// The `properties` map of [component] inside [document] (the `allOf` branch
/// that declares them, for composed components).
Map<String, Object?> propertiesOf(
  Map<String, Object?> document,
  String component,
) {
  final Map<String, Object?> schema =
      (document['components']! as Map<String, Object?>)[component]!
          as Map<String, Object?>;
  if (schema['properties'] case final Map<String, Object?> own) return own;
  final List<Object?> allOf = schema['allOf']! as List<Object?>;
  for (final Object? member in allOf.reversed) {
    final Map<String, Object?> map = member! as Map<String, Object?>;
    if (map['properties'] case final Map<String, Object?> own) return own;
  }
  throw StateError('$component declares no properties');
}

/// The file the CLI wrote at `out/<name>`, with a readable failure when the
/// naming rule changed.
String _fileOf(_Capture capture, String name) {
  final String key = 'out/$name';
  final String? content = capture.written[key];
  if (content == null) {
    throw StateError(
      'the CLI wrote no "$key"; it wrote ${capture.written.keys}',
    );
  }
  return content;
}

/// The expected snake_case file stem for a published component/function name.
///
/// Written out here (rather than derived) so the naming rule is pinned from the
/// outside: an emitter-side rename has to change this table too.
String _expectSnake(String name) {
  const Map<String, String> known = <String, String>{
    'Text': 'text',
    'Image': 'image',
    'Icon': 'icon',
    'Video': 'video',
    'AudioPlayer': 'audio_player',
    'Row': 'row',
    'Column': 'column',
    'List': 'list',
    'Card': 'card',
    'Tabs': 'tabs',
    'Modal': 'modal',
    'Divider': 'divider',
    'Button': 'button',
    'TextField': 'text_field',
    'CheckBox': 'check_box',
    'ChoicePicker': 'choice_picker',
    'Slider': 'slider',
    'DateTimeInput': 'date_time_input',
    'required': 'required',
    'regex': 'regex',
    'length': 'length',
    'numeric': 'numeric',
    'email': 'email',
    'formatString': 'format_string',
    'formatNumber': 'format_number',
    'formatCurrency': 'format_currency',
    'formatDate': 'format_date',
    'pluralize': 'pluralize',
    'openUrl': 'open_url',
    'and': 'and',
    'or': 'or',
    'not': 'not',
  };
  if (known.containsKey(name)) return known[name]!;
  throw StateError(
    'no pinned snake_case for "$name": the published catalog '
    'gained a name this table has not been updated for',
  );
}

/// The first `abstract class …(` name a file declares.
String _firstClassName(String source) {
  final RegExpMatch? match = RegExp(r'abstract class (\w+)\(')
      .firstMatch(source);
  if (match == null) throw StateError('no props class in:\n$source');
  return match.group(1)!;
}

void main() {
  // ---------------------------------------------------------------------------
  // (1) Premise: the fixtures are the builder-emitted wire route
  // ---------------------------------------------------------------------------

  group('the fixtures are builder-emitted wire', () {
    test(
      'the document carries raw JSON-Schema keys, not annotation markers',
      () {
        final Map<String, Object?> text = propertiesOf(wireDocument(), 'Text');

        expect(
          text['component'],
          <String, Object?>{'const': 'Text'},
          reason:
              'a builder writes the discriminator as a raw `const`; the '
              'annotation route spells it `@const`',
        );
        expect(
          (text['text']! as Map<String, Object?>).containsKey('oneOf'),
          isTrue,
          reason: 'a builder spells DynamicString as an inline `oneOf` union',
        );
        expect(
          (text['variant']! as Map<String, Object?>).containsKey('enum'),
          isTrue,
          reason: 'the enum and its `default` are inline in the wire',
        );
        expect(text['weight'], <String, Object?>{
          r'$ref': r'#/$defs/Weight',
        }, reason: r'a document-local pointer is a bare `$ref`');
        expect(
          _json(wireDocument()),
          isNot(contains(r'"@const"')),
          reason: 'the builder route never emits an `@const` marker',
        );
        expect(
          _json(wireDocument()),
          isNot(contains(r'"@ref"')),
          reason: 'nor an `@ref` marker',
        );
      },
    );

    test('the document loads through the CLI with no lint findings', () async {
      final _Capture capture = await _emit(wireDocument());
      expect(
        capture.exitCode,
        0,
        reason: 'the fixture must be loadable: stderr=${capture.err}',
      );
      expect(
        capture.written.keys.toList(),
        kWireOutFiles.map((String name) => 'out/$name').toList(),
        reason: 'stderr was: ${capture.err}',
      );
    });

    test('the published basic catalog is the same wire vocabulary', () {
      final Map<String, Object?>? catalog = readPublishedBasicCatalog();
      if (catalog == null) return;
      final Map<String, Object?> text = propertiesOf(catalog, 'Text');
      expect(
        text['component'],
        <String, Object?>{'const': 'Text'},
        reason:
            'the published document carries the raw `const` discriminator '
            'the fixtures model',
      );
      expect(text['weight'], <String, Object?>{
        r'$ref': r'#/$defs/Weight',
      }, reason: r'and the bare `#/$defs/…` pointer');
    });
  });

  // ---------------------------------------------------------------------------
  // (2) Acceptance (a): exit 0, one props file per component, one args file
  //     per function, one catalog definition, and the scaffolds (D24)
  // ---------------------------------------------------------------------------

  group('propsFromSchema writes the D24 file set', () {
    test('a builder-emitted document exits 0 and writes the full D24 set in '
        'document order', () async {
      final _Capture capture = await _emit(wireDocument());
      expect(capture.exitCode, 0, reason: 'stderr was: ${capture.err}');
      expect(
        capture.written.keys.toList(),
        <String>[for (final String name in kWireOutFiles) 'out/$name'],
        reason:
            'each component props file followed by its scaffold, each '
            'function args file followed by its scaffold, then the catalog '
            'definition file',
      );
    });

    test('the published v1 basic catalog exits 0 and writes one props file '
        'per component and one args file per function', () async {
      final Map<String, Object?>? catalog = readPublishedBasicCatalog();
      if (catalog == null) return;
      final _Capture capture = _Capture()
        ..files['catalogs/basic.json'] = jsonEncode(catalog);
      int code = await _run(<String>[
        '--catalog',
        'catalogs/basic.json',
        '--out',
        'out',
      ], capture);
      expect(code, 0, reason: 'stderr was: ${capture.err}');
      expect(
        // D25: every run prints a coverage report, and with no `stdout` sink
        // supplied it falls back to stderr. The report is the only thing the
        // run may put there — a lint finding would mean the fixture is not
        // lint-clean.
        capture.err.toString().trim(),
        _coverageLine(total: 86, shipped: 2, exact: 68, raw: 16),
        reason:
            'the published catalog is lint-clean, so stderr carries only '
            'the D25 coverage report',
      );

      final Map<String, Object?> components =
          catalog['components']! as Map<String, Object?>;
      final Map<String, Object?> functions =
          catalog['functions']! as Map<String, Object?>;
      final List<String> expected = <String>[
        for (final String name in components.keys) ...<String>[
          'out/${_expectSnake(name)}_props.dart',
          'out/${_expectSnake(name)}_component.dart',
        ],
        for (final String name in functions.keys) ...<String>[
          'out/${_expectSnake(name)}_args.dart',
          'out/${_expectSnake(name)}_function.dart',
        ],
        'out/v1_0_basic_catalog_definition.dart',
      ];
      expect(
        capture.written.keys.toList(),
        expected,
        reason:
            'one <snake_case(name)>_props.dart + scaffold per component, '
            'then args + scaffold per function, then the single catalog '
            'definition file, nothing else',
      );
      for (final String name in components.keys) {
        expect(
          _fileOf(capture, '${_expectSnake(name)}_props.dart'),
          contains('@A2uiGenProps('),
          reason: '$name: every props file carries the props marker',
        );
      }
      for (final String name in functions.keys) {
        expect(
          _fileOf(capture, '${_expectSnake(name)}_args.dart'),
          contains('@A2uiGenProps('),
          reason: '$name: every args file carries the props marker',
        );
      }
    });

    test('every props/args file carries the generated header and declares its '
        'class', () async {
      final _Capture capture = await _emit(wireDocument());
      const Map<String, String> byFile = <String, String>{
        'text_props.dart': 'TextProps',
        'table_props.dart': 'TableProps',
        'check_box_props.dart': 'CheckBoxProps',
        'card_props.dart': 'CardProps',
        'date_time_input_props.dart': 'DateTimeInputProps',
        'open_url_args.dart': 'OpenUrlArgs',
        'format_string_args.dart': 'FormatStringArgs',
      };
      byFile.forEach((String name, String className) {
        final String source = _fileOf(capture, name);
        expect(
          source,
          startsWith('// GENERATED CODE - DO NOT MODIFY BY HAND'),
          reason: '$name must carry the do-not-edit provenance header',
        );
        expect(
          source,
          contains('// ignore_for_file: type=lint'),
          reason: 'generated props files opt out of lint noise wholesale',
        );
        expect(
          _firstClassName(source),
          className,
          reason: '$name declares $className',
        );
        expect(
          source,
          contains('}) with _\$$className;'),
          reason: 'and the matching generated-mixin clause',
        );
      });
    });

    test(
      'the component description travels as a doc comment above the marker',
      () async {
        final _Capture capture = await _emit(wireDocument());
        expect(
          _fileOf(capture, 'text_props.dart'),
          contains('/// Displays text to the user.'),
          reason: 'D18: the wire description rides the doc comment',
        );
      },
    );

    test(
      'two runs over the same document produce byte-identical output',
      () async {
        final _Capture first = await _emit(wireDocument());
        final _Capture second = await _emit(wireDocument());
        expect(
          first.written.keys.toList(),
          orderedEquals(second.written.keys.toList()),
        );
        for (final String key in first.written.keys) {
          expect(
            first.written[key],
            second.written[key],
            reason: '$key is not stable across runs',
          );
        }
      },
    );

    test('a second run over the files the first one wrote changes nothing '
        '(D25)', () async {
      final ({Map<String, String> first, _Capture second}) runs =
          await _emitTwice(wireDocument());
      expect(runs.second.exitCode, 0, reason: 'stderr was: ${runs.second.err}');
      // D24 protects a scaffold that already exists, so the second run writes
      // the generated files only; those are the ones D25 pins byte-for-byte.
      final List<String> generated = runs.first.keys
          .where((String path) => !path.endsWith('_component.dart'))
          .where((String path) => !path.endsWith('_function.dart'))
          .toList();
      expect(
        runs.second.written.keys.toList(),
        generated,
        reason:
            'the same generated files, in the same order, on the second run',
      );
      for (final String key in generated) {
        expect(
          runs.second.written[key],
          runs.first[key],
          reason:
              'D25: $key changed on the second run, so the output is not a '
              'function of the input document and the options alone',
        );
      }
    });
  });

  // ---------------------------------------------------------------------------
  // (3) D24: scaffolds are created only when absent; the rest always rewrite
  // ---------------------------------------------------------------------------

  group('propsFromSchema protects existing scaffolds', () {
    test('a scaffold file already on disk is not overwritten', () async {
      const String handWritten = '''
// Mine.
@A2uiGenComponent('Text')
class TextComponent extends _\$TextComponent {
  @override
  Widget build(...) => const SizedBox();
}
''';
      final _Capture capture = _Capture()
        ..files['catalogs/wire.json'] = _json(wireDocument())
        ..files['out/text_component.dart'] = handWritten;
      int code = await _run(<String>[
        '--catalog',
        'catalogs/wire.json',
        '--out',
        'out',
      ], capture);
      expect(code, 0, reason: 'stderr was: ${capture.err}');
      expect(
        capture.written.containsKey('out/text_component.dart'),
        isFalse,
        reason: 'D24: an existing scaffold is never rewritten',
      );
      expect(
        capture.written.containsKey('out/text_props.dart'),
        isTrue,
        reason: 'the props file IS always rewritten',
      );
      expect(
        capture.written.containsKey('out/check_box_component.dart'),
        isTrue,
        reason: 'the other scaffolds, absent from disk, are created',
      );
    });

    test('the catalog definition file is not scaffold-protected', () async {
      final _Capture capture = _Capture()
        ..files['catalogs/wire.json'] = _json(wireDocument())
        ..files['out/wire_catalog_definition.dart'] = 'stale';
      int code = await _run(<String>[
        '--catalog',
        'catalogs/wire.json',
        '--out',
        'out',
      ], capture);
      expect(code, 0, reason: 'stderr was: ${capture.err}');
      expect(
        _fileOf(capture, 'wire_catalog_definition.dart'),
        isNot('stale'),
        reason: 'the definition file is generated, not hand-edited',
      );
    });

    test('the emitted scaffold shape is the hand-extendable class', () async {
      final _Capture capture = await _emit(wireDocument());
      String scaffold = _fileOf(capture, 'text_component.dart');
      expect(scaffold, contains("@A2uiGenComponent('Text')"));
      expect(
        scaffold,
        contains('class TextComponent extends _\$TextComponent'),
      );
      expect(scaffold, contains("part 'text_component.a2ui.g.dart';"));
      final String fnScaffold = _fileOf(capture, 'open_url_function.dart');
      expect(fnScaffold, contains("@A2uiGenFunction('openUrl')"));
      expect(
        fnScaffold,
        contains('class OpenUrlFunction extends _\$OpenUrlFunction'),
      );
    });
  });

  // ---------------------------------------------------------------------------
  // (4) The run puts real fields in the files (CLI-level spot checks; the
  //     full D23 matrix is pinned in props_class_emitter_test.dart)
  // ---------------------------------------------------------------------------

  group('propsFromSchema emits the fields the wire describes', () {
    late final _Capture capture;
    late final String text;
    late final String table;
    late final String card;
    late final String args;

    setUpAll(() async {
      capture = await _emit(wireDocument());
      text = _fileOf(capture, 'text_props.dart');
      table = _fileOf(capture, 'table_props.dart');
      card = _fileOf(capture, 'card_props.dart');
      args = _fileOf(capture, 'open_url_args.dart');
    });

    test('an inline oneOf Dynamic* property is delivered as raw Object? with '
        'its wire kept verbatim', () {
      expect(
        text,
        contains('required final Object? text'),
        reason:
            'the builder route spells the union INLINE (no `\$ref`), a '
            'shape CatalogAnalyzer does not recognize, so D23 keeps the field '
            'Object? — it is never dropped',
      );
      expect(text, contains('A2uiRawCodec('));
      expect(
        text,
        contains(
          r"'commonTypesRef': 'common_types.json#/\$defs/DynamicString'",
        ),
        reason:
            'the authored schema, commonTypesRef marker included, rides '
            'the raw codec verbatim',
      );
      expect(
        text,
        isNot(contains('skipped')),
        reason: 'D23 has no skip route: nothing is recorded as omitted',
      );
    });

    test(
      'an inline enum property becomes an enum field plus its enum class',
      () {
        expect(
          text,
          contains('TextVariant variant = '),
          reason:
              'D18: the schema default is the Dart default, and the field '
              'is typed with the generated enum class',
        );
        expect(text, contains('enum TextVariant {'));
        expect(
          RegExp(r'enum \w+ \{').allMatches(text).length,
          1,
          reason: 'one enum class for the one enum property',
        );
      },
    );

    test('a defs reference resolves against the document, and the target is '
        'emitted as a nested model', () {
      expect(
        table,
        contains('required final List<TableRow> rows'),
        reason:
            r'`#/$defs/TableRows` is an array of objects: the analyzer '
            'names the model by its singular element, and the field is typed',
      );
      expect(
        table,
        contains('abstract class TableRow({'),
        reason: 'and the nested class is declared in the same file',
      );
      expect(
        table,
        contains(r"'catalogDefRef': '#/\$defs/TableRows'"),
        reason:
            'the a2ui_core inline keeps a pointer to the def, and the '
            'exact codec carries the resolved schema verbatim',
      );
    });

    test('the child union becomes a raw Object? field, never a skip', () {
      expect(
        card,
        contains('required final Object? child'),
        reason:
            'the Child union is a shape no shipped codec reproduces: D23 '
            'keeps the wire verbatim in an A2uiRawCodec',
      );
      expect(card, contains('A2uiRawCodec('));
    });

    test('the allOf-composed component keeps the mixin in traits', () {
      final String checkBox = _fileOf(capture, 'check_box_props.dart');
      expect(
        checkBox,
        contains(r"'\$ref': 'common_types.json#/\$defs/Checkable'"),
        reason:
            'D17: the Checkable member (no properties of its own) is kept '
            'verbatim in the traits allOf',
      );
      final String marker = checkBox
          .split('\n')
          .firstWhere((String line) => line.startsWith('@A2uiGenProps('));
      expect(
        marker,
        isNot(contains("'properties'")),
        reason: 'the fields member does not ride along into traits',
      );
      expect(checkBox, contains('required final Object? label'));
      expect(
        checkBox,
        contains('required final Object? value'),
        reason:
            'both Dynamic* properties are inline unions on this route: '
            'raw Object?, never dropped',
      );
    });

    test(
      'a function file emits the argument fields from `properties.args`',
      () {
        expect(
          args,
          contains('required final Object? url'),
          reason:
              '`url` is required final in the args object; its inline oneOf union '
              'is an unrecognized shape, so D23 routes it raw',
        );
        expect(args, contains('A2uiRawCodec('));
        expect(
          args,
          contains('String? target'),
          reason:
              '`target` is a plain string the shipped codec reproduces, and '
              'it is absent from the args object\'s `required` list',
        );
        expect(
          RegExp(r'@A2uiGenProps\(').allMatches(args).length,
          1,
          reason: 'one args class per function file',
        );
      },
    );
  });

  // ---------------------------------------------------------------------------
  // (5) --catalog is repeatable
  // ---------------------------------------------------------------------------

  group('propsFromSchema --catalog is repeatable', () {
    test(
      'two documents in one invocation both contribute their files',
      () async {
        final _Capture capture = _Capture()
          ..files['catalogs/wire.json'] = _json(wireDocument())
          ..files['catalogs/badge.json'] = _json(otherWireDocument());
        int code = await _run(<String>[
          '--catalog',
          'catalogs/wire.json',
          '--catalog',
          'catalogs/badge.json',
          '--out',
          'out',
        ], capture);
        expect(code, 0, reason: 'stderr was: ${capture.err}');
        expect(
          capture.written.keys.toList(),
          <String>[
            for (final String name in kWireOutFiles) 'out/$name',
            for (final String name in kBadgeOutFiles) 'out/$name',
          ],
          reason:
              'the second document emits into the same --out directory, '
              'after the first, including its own definition file',
        );
        expect(
          _fileOf(capture, 'badge_catalog_definition.dart'),
          contains("@A2uiGenCatalog("),
        );
        expect(
          _fileOf(capture, 'badge_props.dart'),
          contains('abstract class BadgeProps({'),
        );
      },
    );

    test('the same document twice contributes nothing new', () async {
      final _Capture capture = _Capture()
        ..files['catalogs/wire.json'] = _json(wireDocument());
      int code = await _run(<String>[
        '--catalog',
        'catalogs/wire.json',
        '--catalog',
        'catalogs/wire.json',
        '--out',
        'out',
      ], capture);
      expect(code, 0, reason: 'stderr was: ${capture.err}');
      expect(
        capture.written.keys.toList(),
        kWireOutFiles.map((String n) => 'out/$n').toList(),
      );
    });
  });

  // ---------------------------------------------------------------------------
  // (6) --writable is accepted and ignored
  // ---------------------------------------------------------------------------

  group('propsFromSchema --writable', () {
    test('the option is accepted and changes nothing in the output', () async {
      final _Capture plain = await _emit(wireDocument());
      final _Capture promoted = await _emit(
        wireDocument(),
        extra: <String>['--writable', 'text,url'],
      );
      expect(plain.exitCode, 0, reason: 'stderr was: ${plain.err}');
      expect(promoted.exitCode, 0, reason: 'stderr was: ${promoted.err}');
      expect(
        promoted.written.keys.toList(),
        plain.written.keys.toList(),
        reason: 'the same files, in the same order',
      );
      for (final String key in plain.written.keys) {
        expect(
          promoted.written[key],
          plain.written[key],
          reason:
              '$key changed because of --writable: the 0.4.0 surface has '
              'no writable marker, the option must be inert',
        );
      }
    });

    test('an empty --writable value is likewise inert', () async {
      final _Capture capture = await _emit(
        wireDocument(),
        extra: <String>['--writable', ''],
      );
      expect(capture.exitCode, 0, reason: 'stderr was: ${capture.err}');
      expect(capture.written.length, kWireOutFiles.length);
    });

    test('an option-shaped --writable with no value exits 64', () async {
      final _Capture capture = _Capture();
      int code = await _run(<String>[
        '--catalog',
        'x.json',
        '--out',
        'out',
        '--writable',
      ], capture);
      expect(code, 64);
      expect(
        capture.err.toString(),
        contains('Missing value for "--writable"'),
      );
    });
  });

  // ---------------------------------------------------------------------------
  // (7) Acceptance (b): a document with a lint error exits 66 and prints the
  //     finding with its JSON pointer
  // ---------------------------------------------------------------------------

  group('propsFromSchema stops on a catalog lint error', () {
    test('a discriminator naming another component exits 66 and prints the '
        'finding with its JSON pointer', () async {
      final Map<String, Object?> document = _copy(wireDocument());
      propertiesOf(document, 'Text')['component'] = <String, Object?>{
        'const': 'Label',
      };
      final _Capture capture = await _emit(document);
      expect(capture.exitCode, 66, reason: 'stderr was: ${capture.err}');
      expect(
        capture.written,
        isEmpty,
        reason: 'a rejected document emits nothing',
      );
    });

    test(
      'the lint diagnostic names the document, the pointer, and the value',
      () async {
        final Map<String, Object?> document = _copy(wireDocument());
        propertiesOf(document, 'Text')['component'] = <String, Object?>{
          'const': 'Label',
        };
        final _Capture capture = _Capture()
          ..files['catalogs/wire.json'] = _json(document);
        int code = await _run(<String>[
          '--catalog',
          'catalogs/wire.json',
          '--out',
          'out',
        ], capture);
        expect(code, 66, reason: 'EX_DATAERR: stderr was ${capture.err}');
        String message = capture.err.toString();
        expect(
          message,
          contains('/components/Text/properties/component'),
          reason: 'the finding must carry its JSON pointer',
        );
        expect(
          message,
          allOf(contains('Text'), contains('Label')),
          reason: 'the finding must name the offending component and the value',
        );
        expect(
          message,
          contains('catalogs/wire.json'),
          reason: 'the finding must name the document it came from',
        );
        expect(capture.written, isEmpty);
      },
    );

    test(
      'a document with no catalogId exits 66 pointing at /catalogId',
      () async {
        final Map<String, Object?> document = _copy(wireDocument())
          ..remove('catalogId');
        final _Capture capture = await _emit(document);
        expect(capture.exitCode, 66, reason: 'stderr was: ${capture.err}');
        expect(capture.err.toString(), contains('/catalogId'));
        expect(capture.written, isEmpty);
      },
    );

    test(
      'a reserved component name exits 66 pointing at the component',
      () async {
        final Map<String, Object?> document = _copy(wireDocument());
        (document['components']!
            as Map<String, Object?>)['Surface'] = <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'component': <String, Object?>{'const': 'Surface'},
          },
          'required': <Object?>['component'],
        };
        final _Capture capture = await _emit(document);
        expect(capture.exitCode, 66, reason: 'stderr was: ${capture.err}');
        expect(capture.err.toString(), contains('/components/Surface'));
        expect(capture.written, isEmpty);
      },
    );

    test(
      'an unsupported protocolVersion exits 66 pointing at /protocolVersion',
      () async {
        final Map<String, Object?> document = _copy(wireDocument())
          ..['protocolVersion'] = '9.9';
        final _Capture capture = _Capture()
          ..files['catalogs/wire.json'] = _json(document);
        int code = await _run(<String>[
          '--catalog',
          'catalogs/wire.json',
          '--out',
          'out',
        ], capture);
        expect(code, 66);
        expect(capture.err.toString(), contains('/protocolVersion'));
        expect(capture.written, isEmpty);
      },
    );

    test('a lint error in the second document stops the run with 66 and emits '
        'nothing from it', () async {
      final Map<String, Object?> broken = _copy(otherWireDocument());
      propertiesOf(broken, 'Badge')['component'] = <String, Object?>{
        'const': 'Text',
      };
      final _Capture capture = _Capture()
        ..files['catalogs/wire.json'] = _json(wireDocument())
        ..files['catalogs/badge.json'] = _json(broken);
      int code = await _run(<String>[
        '--catalog',
        'catalogs/wire.json',
        '--catalog',
        'catalogs/badge.json',
        '--out',
        'out',
      ], capture);
      expect(code, 66, reason: 'stderr was: ${capture.err}');
      expect(
        capture.err.toString(),
        contains('/components/Badge/properties/component'),
      );
      expect(
        capture.written.keys,
        isNot(contains('out/badge_props.dart')),
        reason: 'the rejected document emits nothing',
      );
    });

    test('a lint error in the published catalog stops the whole run', () async {
      final Map<String, Object?>? catalog = readPublishedBasicCatalog();
      if (catalog == null) return;
      propertiesOf(catalog, 'Text')['component'] = <String, Object?>{
        'const': 'Label',
      };
      final _Capture capture = _Capture()
        ..files['catalogs/basic.json'] = jsonEncode(catalog);
      int code = await _run(<String>[
        '--catalog',
        'catalogs/basic.json',
        '--out',
        'out',
      ], capture);
      expect(code, 66, reason: 'stderr was: ${capture.err}');
      expect(
        capture.err.toString(),
        contains('/components/Text/properties/component'),
      );
      expect(
        capture.written,
        isEmpty,
        reason:
            'the run stops before emitting, so a 18-component catalog '
            'writes no partial output',
      );
    });
  });

  // ---------------------------------------------------------------------------
  // (8) Input errors: unreadable / not JSON / not an object → 66
  // ---------------------------------------------------------------------------

  group('propsFromSchema rejects an unusable document', () {
    test('an unreadable catalog file exits 66 and names the path', () async {
      final _Capture capture = _Capture();
      int code = await _run(<String>[
        '--catalog',
        'catalogs/missing.json',
        '--out',
        'out',
      ], capture);
      expect(code, 66, reason: 'EX_DATAERR: the input cannot be read');
      expect(capture.err.toString(), contains('catalogs/missing.json'));
      expect(capture.written, isEmpty);
    });

    test('a document that is not JSON exits 66 and names the path', () async {
      final _Capture capture = _Capture()
        ..files['catalogs/broken.json'] = '{ "catalogId": ';
      int code = await _run(<String>[
        '--catalog',
        'catalogs/broken.json',
        '--out',
        'out',
      ], capture);
      expect(code, 66);
      expect(
        capture.err.toString(),
        contains('catalogs/broken.json'),
        reason: 'the diagnostic must name the offending document',
      );
      expect(capture.written, isEmpty);
    });

    test(
      'a JSON document that is not an object exits 66 and names the path',
      () async {
        final _Capture capture = _Capture()
          ..files['catalogs/list.json'] = '[1, 2]';
        int code = await _run(<String>[
          '--catalog',
          'catalogs/list.json',
          '--out',
          'out',
        ], capture);
        expect(code, 66);
        expect(capture.err.toString(), contains('catalogs/list.json'));
        expect(capture.written, isEmpty);
      },
    );

    test('a catalog with no components and no functions writes only its '
        'catalog definition file', () async {
      final _Capture capture = await _emit(
        wireDocument(
          components: const <String, Object?>{},
          functions: const <String, Object?>{},
        ),
      );
      expect(capture.exitCode, 0, reason: 'stderr was: ${capture.err}');
      expect(
        capture.written.keys.toList(),
        <String>['out/wire_catalog_definition.dart'],
        reason:
            'D24 is one definition file per catalog even for an empty one; '
            'with no components/functions there are no props files and no '
            'scaffolds',
      );
      final String definition = _fileOf(
        capture,
        'wire_catalog_definition.dart',
      );
      expect(definition, contains('components: <ComponentSpec>['));
      expect(definition, isNot(contains('Component.spec,')));
    });
  });

  // ---------------------------------------------------------------------------
  // (9) Argument handling: --help, required options, unknown options
  // ---------------------------------------------------------------------------

  group('propsFromSchema argument handling', () {
    test(
      '--help prints the catalog usage through stderr and exits 0',
      () async {
        final _Capture capture = _Capture();
        int code = await _run(<String>['--help'], capture);
        expect(code, 0, reason: '--help is not an error');
        final String usage = capture.err.toString();
        expect(usage, contains('--catalog'));
        expect(usage, contains('--out'));
        expect(usage, contains('Usage:'));
        expect(
          usage,
          isNot(contains('--schema')),
          reason: 'D21 drops --schema from the CLI',
        );
        expect(
          usage,
          isNot(contains('--name')),
          reason: 'D21 drops --name from the CLI',
        );
        expect(capture.written, isEmpty);
      },
    );

    test('-h is the short form of --help', () async {
      final _Capture capture = _Capture();
      int code = await _run(<String>['-h'], capture);
      expect(code, 0);
      expect(capture.err.toString(), contains('--catalog'));
      expect(capture.written, isEmpty);
    });

    test('--help wins even beside other options and reads no files', () async {
      final _Capture capture = _Capture();
      int code = await _run(<String>[
        '--catalog',
        'catalogs/missing.json',
        '--help',
      ], capture);
      expect(code, 0, reason: 'stderr was: ${capture.err}');
      expect(capture.err.toString(), contains('Usage:'));
      expect(capture.written, isEmpty);
    });

    test('missing --catalog exits 64 and names the option', () async {
      final _Capture capture = _Capture();
      int code = await _run(<String>['--out', 'out'], capture);
      expect(code, 64, reason: 'EX_USAGE: the option is required');
      expect(
        capture.err.toString(),
        contains('Missing required option "--catalog"'),
      );
      expect(capture.err.toString(), contains('Usage:'));
      expect(capture.written, isEmpty);
    });

    test('missing --out exits 64 and names the option', () async {
      final _Capture capture = _Capture()
        ..files['catalogs/wire.json'] = _json(wireDocument());
      int code = await _run(<String>[
        '--catalog',
        'catalogs/wire.json',
      ], capture);
      expect(code, 64);
      expect(
        capture.err.toString(),
        contains('Missing required option "--out"'),
      );
      expect(capture.written, isEmpty);
    });

    test('an option with no value exits 64 and names the option', () async {
      final _Capture capture = _Capture();
      int code = await _run(<String>['--catalog'], capture);
      expect(code, 64);
      expect(capture.err.toString(), contains('Missing value for "--catalog"'));
      expect(capture.written, isEmpty);
    });

    test('--schema is gone: it exits 64 as an unknown argument', () async {
      final _Capture capture = _Capture()
        ..files['catalogs/wire.json'] = _json(wireDocument());
      int code = await _run(<String>[
        '--schema',
        'catalogs/wire.json',
        '--out',
        'out',
      ], capture);
      expect(code, 64);
      expect(
        capture.err.toString(),
        contains('Unknown argument "--schema"'),
        reason: 'D21 replaces the one-schema route with the catalog route',
      );
      expect(capture.written, isEmpty);
    });

    test('--name is gone: it exits 64 as an unknown argument', () async {
      final _Capture capture = _Capture()
        ..files['catalogs/wire.json'] = _json(wireDocument());
      int code = await _run(<String>[
        '--catalog',
        'catalogs/wire.json',
        '--out',
        'out',
        '--name',
        'Text',
      ], capture);
      expect(code, 64);
      expect(capture.err.toString(), contains('Unknown argument "--name"'));
      expect(capture.written, isEmpty);
    });

    test('any other option exits 64 and names it', () async {
      final _Capture capture = _Capture()
        ..files['catalogs/wire.json'] = _json(wireDocument());
      int code = await _run(<String>[
        '--catalog',
        'catalogs/wire.json',
        '--out',
        'out',
        '--turbo',
      ], capture);
      expect(code, 64);
      expect(capture.err.toString(), contains('Unknown argument "--turbo"'));
      expect(capture.written, isEmpty);
    });

    test('a positional argument exits 64 rather than being ignored', () async {
      final _Capture capture = _Capture()
        ..files['catalogs/wire.json'] = _json(wireDocument());
      int code = await _run(<String>[
        'catalogs/wire.json',
        '--out',
        'out',
      ], capture);
      expect(code, 64);
      expect(
        capture.err.toString(),
        contains('Unknown argument "catalogs/wire.json"'),
      );
      expect(capture.written, isEmpty);
    });

    test('no arguments at all exits 64', () async {
      final _Capture capture = _Capture();
      int code = await _run(<String>[], capture);
      expect(code, 64);
      expect(
        capture.err.toString(),
        contains('Missing required option "--catalog"'),
      );
      expect(capture.written, isEmpty);
    });
  });

  // ---------------------------------------------------------------------------
  // (10) Real file I/O (what bin/props_from_schema.dart wires up)
  // ---------------------------------------------------------------------------

  group('propsFromSchema against the real file system', () {
    test(
      'a document on disk is read and every file lands under --out',
      () async {
        final io.Directory temp = io.Directory.systemTemp.createTempSync(
          'a2ui_props_cli_',
        );
        addTearDown(() => temp.deleteSync(recursive: true));
        final io.File document = io.File('${temp.path}/wire_catalog_v1.json')
          ..writeAsStringSync(_json(wireDocument()));
        String out = '${temp.path}/lib/ui';
        final StringBuffer err = StringBuffer();

        int code = await propsFromSchema(
          <String>['--catalog', document.path, '--out', out],
          read: (String path) => io.File(path).readAsStringSync(),
          write: (String path, String content) {
            final io.File file = io.File(path);
            file.parent.createSync(recursive: true);
            file.writeAsStringSync(content);
          },
          stderr: (String message) => err.writeln(message),
        );
        expect(code, 0, reason: 'stderr was: $err');

        for (final String name in kWireOutFiles) {
          final io.File written = io.File('$out/$name');
          expect(
            written.existsSync(),
            isTrue,
            reason: 'the CLI must create $name under --out',
          );
          expect(
            written.readAsStringSync(),
            startsWith('// GENERATED CODE - DO NOT MODIFY BY HAND'),
          );
        }
        expect(io.Directory(out).listSync().length, kWireOutFiles.length);
      },
    );

    test('a second run keeps a hand-edited scaffold and rewrites the props '
        'file', () async {
      final io.Directory temp = io.Directory.systemTemp.createTempSync(
        'a2ui_props_cli_',
      );
      addTearDown(() => temp.deleteSync(recursive: true));
      final io.File document = io.File('${temp.path}/wire.json')
        ..writeAsStringSync(_json(wireDocument()));
      String out = '${temp.path}/out';
      String run() => io.File('$out/text_props.dart').readAsStringSync();

      Future<int> invoke() => propsFromSchema(
        <String>['--catalog', document.path, '--out', out],
        read: (String path) => io.File(path).readAsStringSync(),
        write: (String path, String content) {
          final io.File file = io.File(path);
          file.parent.createSync(recursive: true);
          file.writeAsStringSync(content);
        },
        stderr: (String message) {},
      );

      expect(await invoke(), 0);
      final String generatedProps = run();

      final io.File scaffold = io.File('$out/text_component.dart')
        ..writeAsStringSync('// hand edited\n');
      expect(await invoke(), 0);
      expect(
        scaffold.readAsStringSync(),
        '// hand edited\n',
        reason: 'D24: the existing scaffold survives a second run',
      );
      expect(
        run(),
        generatedProps,
        reason: 'the props file regenerates byte-identically (D25 groundwork)',
      );
    });

    test('--out is created several levels deep and every path is joined onto '
        'it', () async {
      final io.Directory temp = io.Directory.systemTemp.createTempSync(
        'a2ui_props_cli_',
      );
      addTearDown(() => temp.deleteSync(recursive: true));
      final io.File document = io.File('${temp.path}/wire.json')
        ..writeAsStringSync(_json(wireDocument()));
      String out = '${temp.path}/nested/deep/out';
      final List<String> paths = <String>[];

      int code = await propsFromSchema(
        <String>['--catalog', document.path, '--out', out],
        read: (String path) => io.File(path).readAsStringSync(),
        write: (String path, String content) {
          paths.add(path);
          final io.File file = io.File(path);
          file.parent.createSync(recursive: true);
          file.writeAsStringSync(content);
        },
        stderr: (String message) {},
      );
      expect(code, 0);
      expect(paths, hasLength(kWireOutFiles.length));
      expect(
        paths.every((String path) => path.startsWith('$out/')),
        isTrue,
        reason: 'every path is joined onto --out, not written to the cwd',
      );
      expect(io.File('$out/text_props.dart').existsSync(), isTrue);
    });

    test('--out with a trailing slash does not double the separator', () async {
      final _Capture capture = _Capture()
        ..files['catalogs/wire.json'] = _json(wireDocument());
      int code = await _run(<String>[
        '--catalog',
        'catalogs/wire.json',
        '--out',
        'out/',
      ], capture);
      expect(code, 0, reason: 'stderr was: ${capture.err}');
      expect(
        capture.written.keys,
        contains('out/text_props.dart'),
        reason: 'the join rule keeps a single separator',
      );
      expect(
        capture.written.keys.any((String path) => path.contains('out//')),
        isFalse,
      );
    });

    test('a missing file on disk exits 66 through the real reader', () async {
      final io.Directory temp = io.Directory.systemTemp.createTempSync(
        'a2ui_props_cli_',
      );
      addTearDown(() => temp.deleteSync(recursive: true));
      final StringBuffer err = StringBuffer();
      int code = await propsFromSchema(
        <String>['--catalog', '${temp.path}/nope.json', '--out', temp.path],
        read: (String path) => io.File(path).readAsStringSync(),
        write: (String path, String content) {},
        stderr: (String message) => err.writeln(message),
      );
      expect(code, 66);
      expect(err.toString(), contains('nope.json'));
    });
  });

  // ---------------------------------------------------------------------------
  // (11) S3.3 / D25: `--check` verifies the files on disk against the source
  // ---------------------------------------------------------------------------

  group('propsFromSchema --check', () {
    /// A temp directory holding [document] and an `out` directory written by a
    /// first, ordinary run.
    Future<({io.Directory temp, String out, StringBuffer err})> written(
      Map<String, Object?> document,
    ) async {
      final io.Directory temp = io.Directory.systemTemp.createTempSync(
        'a2ui_props_check_',
      );
      addTearDown(() => temp.deleteSync(recursive: true));
      io.File('${temp.path}/wire.json').writeAsStringSync(_json(document));
      String out = '${temp.path}/out';
      final StringBuffer err = StringBuffer();
      int code = await propsFromSchema(
        <String>['--catalog', '${temp.path}/wire.json', '--out', out],
        read: (String path) => io.File(path).readAsStringSync(),
        write: (String path, String content) {
          final io.File file = io.File(path);
          file.parent.createSync(recursive: true);
          file.writeAsStringSync(content);
        },
        stderr: (String message) => err.writeln(message),
      );
      expect(code, 0, reason: 'the first run must succeed: $err');
      return (temp: temp, out: out, err: err);
    }

    /// Runs `--check` over the [out] directory of [temp] and returns the exit
    /// code, appending everything the run printed to [err].
    Future<int> check(io.Directory temp, String out, StringBuffer err) =>
        propsFromSchema(
          <String>[
            '--catalog',
            '${temp.path}/wire.json',
            '--out',
            out,
            '--check',
          ],
          read: (String path) => io.File(path).readAsStringSync(),
          write: (String path, String content) =>
              throw StateError('check mode must not write "$path"'),
          stderr: (String message) => err.writeln(message),
        );

    test('--check exits 0 on files that match the source', () async {
      final ({io.Directory temp, String out, StringBuffer err}) run =
          await written(wireDocument());
      expect(
        await check(run.temp, run.out, run.err),
        0,
        reason: 'freshly generated files must pass: ${run.err}',
      );
    });

    test('--check exits 1 after a deliberate edit, names the file, and does '
        'not overwrite it', () async {
      final ({io.Directory temp, String out, StringBuffer err}) run =
          await written(wireDocument());
      final io.File props = io.File('${run.out}/text_props.dart');
      String edited = props.readAsStringSync().replaceFirst(
        '/// Displays text to the user.',
        '/// Hand edited.',
      );
      props.writeAsStringSync(edited);

      int code = await check(run.temp, run.out, run.err);
      expect(code, 1, reason: 'an edited generated file must exit 1');
      expect(
        run.err.toString(),
        contains('${run.out}/text_props.dart'),
        reason: 'the diagnostic must name the offending file: ${run.err}',
      );
      expect(
        props.readAsStringSync(),
        edited,
        reason:
            'D25: --check regenerates in memory and compares; it never '
            'overwrites the file it is checking',
      );
    });

    test(
      '--check exits 1 when a generated file is missing, and creates it',
      () async {
        final ({io.Directory temp, String out, StringBuffer err}) run =
            await written(wireDocument());
        io.File('${run.out}/table_props.dart').deleteSync();

        int code = await check(run.temp, run.out, run.err);
        expect(code, 1, reason: 'a missing generated file must exit 1');
        expect(
          run.err.toString(),
          allOf(contains('Missing file'), contains('table_props.dart')),
          reason: 'the diagnostic must name the missing file: ${run.err}',
        );
        expect(
          io.File('${run.out}/table_props.dart').existsSync(),
          isFalse,
          reason:
              'a check run writes nothing, not even the file it found missing',
        );
      },
    );

    test('--check reports every differing file and the count', () async {
      final ({io.Directory temp, String out, StringBuffer err}) run =
          await written(wireDocument());
      for (final String name in <String>[
        'text_props.dart',
        'card_props.dart',
      ]) {
        final io.File file = io.File('${run.out}/$name');
        file.writeAsStringSync('${file.readAsStringSync()}\n// edited\n');
      }
      expect(await check(run.temp, run.out, run.err), 1);
      final String message = run.err.toString();
      expect(message, contains('text_props.dart'));
      expect(message, contains('card_props.dart'));
      expect(
        message,
        isNot(contains('check_box_props.dart')),
        reason: 'only the files that differ are reported: $message',
      );
      expect(
        message,
        contains('2 file(s) differ.'),
        reason: 'the run summarizes the count: $message',
      );
    });

    test(
      '--check writes nothing at all (the write sink is never reached)',
      () async {
        final ({io.Directory temp, String out, StringBuffer err}) run =
            await written(wireDocument());
        // Every generated file is stale, so a run that wrote would hit the
        // throwing sink; the run must finish with exit 1 instead.
        for (final io.File file in io.Directory(
          run.out,
        ).listSync().whereType<io.File>()) {
          file.writeAsStringSync('${file.readAsStringSync()}\n// stale\n');
        }
        expect(await check(run.temp, run.out, run.err), 1);
      },
    );

    test(
      'a scaffold the developer edited is not a --check difference (D24)',
      () async {
        final ({io.Directory temp, String out, StringBuffer err}) run =
            await written(wireDocument());
        io.File('${run.out}/text_component.dart').writeAsStringSync('''
// Mine.
@A2uiGenComponent('Text')
class TextComponent extends _\$TextComponent {
  @override
  Widget build(...) => const SizedBox();
}
''');
        expect(
          await check(run.temp, run.out, run.err),
          0,
          reason:
              'a scaffold is developer-owned: an ordinary run never rewrites '
              'it either, so --check must not report it (D24/D25 agree)',
        );
      },
    );

    test('--check over two catalogs reports the differences of both', () async {
      final io.Directory temp = io.Directory.systemTemp.createTempSync(
        'a2ui_props_check_',
      );
      addTearDown(() => temp.deleteSync(recursive: true));
      io.File('${temp.path}/wire.json')
          .writeAsStringSync(_json(wireDocument()));
      io.File('${temp.path}/badge.json')
          .writeAsStringSync(_json(otherWireDocument()));
      String out = '${temp.path}/out';
      final StringBuffer err = StringBuffer();
      Future<int> invoke({required bool check}) => propsFromSchema(
        <String>[
          '--catalog',
          '${temp.path}/wire.json',
          '--catalog',
          '${temp.path}/badge.json',
          '--out',
          out,
          if (check) '--check',
        ],
        read: (String path) => io.File(path).readAsStringSync(),
        write: (String path, String content) {
          final io.File file = io.File(path);
          file.parent.createSync(recursive: true);
          file.writeAsStringSync(content);
        },
        stderr: (String message) => err.writeln(message),
      );

      expect(await invoke(check: false), 0, reason: 'stderr was: $err');
      expect(await invoke(check: true), 0, reason: 'stderr was: $err');

      final io.File badge = io.File('$out/badge_props.dart');
      badge.writeAsStringSync('${badge.readAsStringSync()}\n// edited\n');
      expect(await invoke(check: true), 1, reason: 'stderr was: $err');
      expect(err.toString(), contains('badge_props.dart'));
    });

    test('--check is documented in the usage', () async {
      final _Capture capture = _Capture();
      int code = await _run(<String>['--help'], capture);
      expect(code, 0);
      expect(
        capture.err.toString(),
        allOf(contains('--check'), contains('exit 1')),
        reason: 'the usage must explain what --check does',
      );
    });
  });

  // ---------------------------------------------------------------------------
  // (11b) The same contract through the real process: what `dart run
  //       a2uigen:props_from_schema --check` returns and prints
  // ---------------------------------------------------------------------------

  group('bin/props_from_schema --check on real disk', () {
    late io.Directory temp;
    late String document;
    late String out;

    /// Runs the CLI executable with [args] and returns the process result.
    Future<io.ProcessResult> spawn(List<String> args) => io.Process.run(
      dartExecutable(),
      <String>[
        'run',
        '${io.Directory.current.absolute.path}/bin/props_from_schema.dart',
        ...args,
      ],
      workingDirectory: temp.path,
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );

    setUpAll(() async {
      temp = io.Directory.systemTemp.createTempSync('a2ui_props_check_cli_');
      addTearDown(() => temp.deleteSync(recursive: true));
      document = '${temp.path}/wire.json';
      io.File(document).writeAsStringSync(_json(wireDocument()));
      out = '${temp.path}/out';
      final io.ProcessResult write = await spawn(<String>[
        '--catalog',
        document,
        '--out',
        out,
      ]);
      expect(
        write.exitCode,
        0,
        reason: 'the ordinary run must succeed: ${write.stderr}',
      );
    });

    test('the process exits 0 on files that match its source', () async {
      final io.ProcessResult run = await spawn(<String>[
        '--catalog',
        document,
        '--out',
        out,
        '--check',
      ]);
      expect(run.exitCode, 0, reason: 'stderr was: ${run.stderr}');
      expect(
        run.stdout,
        contains('Coverage:'),
        reason:
            'D25: the coverage report is printed on every run, and it '
            'belongs on stdout',
      );
    });

    test('the process exits 1 after a deliberate edit, names the file, and '
        'leaves the edit in place', () async {
      final io.File props = io.File('$out/card_props.dart');
      final String edited =
          '${props.readAsStringSync()}\n// a deliberate edit\n';
      props.writeAsStringSync(edited);

      final io.ProcessResult run = await spawn(<String>[
        '--catalog',
        document,
        '--out',
        out,
        '--check',
      ]);
      expect(run.exitCode, 1, reason: 'an edited file must exit 1: $run');
      expect(
        run.stderr,
        contains('card_props.dart'),
        reason: 'the diagnostic must name the offending file: ${run.stderr}',
      );
      expect(
        props.readAsStringSync(),
        edited,
        reason: 'D25: --check never overwrites the file it is checking',
      );
    });

    test('the process writes nothing in check mode', () async {
      // Delete one generated file: a run that wrote would recreate it.
      io.File('$out/text_props.dart').deleteSync();
      final io.ProcessResult run = await spawn(<String>[
        '--catalog',
        document,
        '--out',
        out,
        '--check',
      ]);
      expect(run.exitCode, 1, reason: 'a missing file must exit 1: $run');
      expect(
        io.File('$out/text_props.dart').existsSync(),
        isFalse,
        reason: 'check mode does not write the file back: $run',
      );
    });
  });

  // ---------------------------------------------------------------------------
  // (12) S3.3 / D25: every run prints the coverage report
  // ---------------------------------------------------------------------------

  group('propsFromSchema prints the D25 coverage report', () {
    test('the report goes to the stdout sink and nothing goes to stderr', () async {
      final _Capture capture = _Capture()
        ..files['catalogs/wire.json'] = _json(wireDocument());
      int code = await _runOut(<String>[
        '--catalog',
        'catalogs/wire.json',
        '--out',
        'out',
      ], capture);
      expect(code, 0, reason: 'stderr was: ${capture.err}');
      expect(
        capture.out.toString().trim(),
        _coverageLine(total: 12, shipped: 0, exact: 6, raw: 6),
        reason:
            'the builder-emitted wire fixture has 12 emitted properties '
            '(the `component` discriminator and `weight` are not counted): the '
            'six inline `oneOf`/`anyOf` unions are unrecognized shapes that '
            'stay Object?, and the remaining six — the inline enum, the '
            'nested-array '
            r'`$ref`'
            ' target, and the four plain strings (each authored schema carries '
            'a `description` its shipped codec schema lacks, so none is equal '
            'to it) — are exact codecs with a typed inner',
      );
      expect(
        capture.err.toString(),
        isEmpty,
        reason:
            'with a stdout sink supplied, a clean run prints nothing on '
            'stderr: ${capture.err}',
      );
    });

    test(
      'the report falls back to stderr when no stdout sink is supplied',
      () async {
        final _Capture capture = await _emit(wireDocument());
        expect(capture.exitCode, 0, reason: 'stderr was: ${capture.err}');
        expect(
          capture.err.toString().trim(),
          _coverageLine(total: 12, shipped: 0, exact: 6, raw: 6),
        );
      },
    );

    test('the pinned total is the authored field count plus the nested model\'s '
        'own fields', () async {
      // Derivation of `total: 12`, so the number above is not magic: the
      // fixture's five components and two functions declare 10 emitted
      // properties once `component` and `weight` are excluded, and the nested
      // `TableRow` model (`rows`) adds `label` and `value`.
      const List<String> components = <String>[
        'Text',
        'Table',
        'CheckBox',
        'Card',
        'DateTimeInput',
      ];
      int authored = 0;
      for (final String component in components) {
        authored += propertiesOf(wireDocument(), component).keys
            .where((String name) => name != 'component' && name != 'weight')
            .length;
      }
      for (final String function in <String>['openUrl', 'formatString']) {
        final Map<String, Object?> schema =
            (wireDocument()['functions']! as Map<String, Object?>)[function]!
                as Map<String, Object?>;
        final Map<String, Object?> args =
            (schema['properties']! as Map<String, Object?>)['args']!
                as Map<String, Object?>;
        authored += (args['properties']! as Map<String, Object?>).length;
      }
      expect(authored, 10, reason: 'the fixture declares 10 property fields');

      final _Capture capture = _Capture()
        ..files['catalogs/wire.json'] = _json(wireDocument());
      await _runOut(<String>[
        '--catalog',
        'catalogs/wire.json',
        '--out',
        'out',
      ], capture);
      expect(
        capture.out.toString().trim(),
        _coverageLine(total: authored + 2, shipped: 0, exact: 6, raw: 6),
        reason:
            'D25 counts the properties of a nested model too (the two '
            'TableRow fields), so the total is above the authored field count',
      );
    });

    test('the three buckets sum to the total', () async {
      final _Capture capture = _Capture()
        ..files['catalogs/wire.json'] = _json(wireDocument());
      await _runOut(<String>[
        '--catalog',
        'catalogs/wire.json',
        '--out',
        'out',
      ], capture);
      final RegExpMatch? match = RegExp(
        r'Coverage: (\d+) properties '
        r'\(shipped codec: (\d+), '
        r'exact codec with typed inner: (\d+), '
        r'left as Object\?: (\d+)\)',
      ).firstMatch(capture.out.toString());
      expect(
        match,
        isNotNull,
        reason:
            'the report must use the D25 format, exactly: '
            '"Coverage: <total> properties (shipped codec: <n>, exact codec '
            'with typed inner: <n>, left as Object?: <n>)". '
            'Got: ${capture.out}',
      );
      final List<int> numbers = <int>[
        for (int group = 1; group <= 4; group++)
          int.parse(match!.group(group)!),
      ];
      expect(
        numbers[1] + numbers[2] + numbers[3],
        numbers[0],
        reason: 'every counted property lands in exactly one bucket',
      );
    });

    test('the report is stable across runs and accumulates over --catalog '
        'repetitions', () async {
      final _Capture single = _Capture()
        ..files['catalogs/wire.json'] = _json(wireDocument());
      await _runOut(<String>[
        '--catalog',
        'catalogs/wire.json',
        '--out',
        'out',
      ], single);
      final _Capture twice = _Capture()
        ..files['catalogs/wire.json'] = _json(wireDocument());
      await _runOut(<String>[
        '--catalog',
        'catalogs/wire.json',
        '--catalog',
        'catalogs/wire.json',
        '--out',
        'out',
      ], twice);
      expect(
        twice.out.toString().trim(),
        _coverageLine(total: 24, shipped: 0, exact: 12, raw: 12),
        reason:
            'the report is one line per run, over the union of the '
            'catalogs it emitted',
      );
      expect(
        twice.out.toString().trim(),
        isNot(single.out.toString().trim()),
        reason:
            'the second document contributed its properties, so the '
            'report is not a constant',
      );
    });

    test('a check run prints the report too (D25: every run does)', () async {
      final _Capture capture = _Capture()
        ..files['catalogs/wire.json'] = _json(wireDocument());
      capture.exitCode = await _runOut(<String>[
        '--catalog',
        'catalogs/wire.json',
        '--out',
        'out',
      ], capture);
      expect(capture.exitCode, 0);

      final _Capture checked = _Capture()
        ..files['catalogs/wire.json'] = _json(wireDocument())
        ..files.addAll(capture.written);
      int code = await _runOut(<String>[
        '--catalog',
        'catalogs/wire.json',
        '--out',
        'out',
        '--check',
      ], checked);
      expect(code, 0, reason: 'stderr was: ${checked.err}');
      expect(
        checked.out.toString().trim(),
        capture.out.toString().trim(),
        reason: 'the same source and options produce the same report',
      );
    });

    test('a rejected document prints no report', () async {
      final Map<String, Object?> document = _copy(wireDocument());
      propertiesOf(document, 'Text')['component'] = <String, Object?>{
        'const': 'Label',
      };
      final _Capture capture = _Capture()
        ..files['catalogs/wire.json'] = _json(document);
      final int code = await _runOut(<String>[
        '--catalog',
        'catalogs/wire.json',
        '--out',
        'out',
      ], capture);
      expect(code, 66, reason: 'stderr was: ${capture.err}');
      expect(
        capture.out.toString(),
        isEmpty,
        reason:
            'a run that stops on a lint error emits nothing at all, '
            'coverage report included',
      );
    });
  });
}
