/// Emission contract for the 0.4.0 schema→props emitter (`PropsClassEmitter`).
///
/// `PropsClassEmitter.emitCatalog(LoadedCatalog)` turns one loaded catalog
/// document (from `catalog_loader.dart`) into a `CatalogEmission`:
///
/// * `files` — the generated Dart sources, keyed by file name relative to the
///   output directory: one `<snake(component)>_props.dart` per component, one
///   `<snake(function)>_args.dart` per function, one scaffold
///   `<snake(...)>_component.dart` / `<snake(...)>_function.dart` per unit, and
///   one `<catalog base>_catalog_definition.dart` per document (D24);
/// * `scaffoldFiles` — the names in `files` that are hand-editable scaffolds,
///   i.e. the ones `propsFromSchema` may create only when absent (D24);
/// * `coverage` — the D25 bucket counts (`shippedCodec` / `exactCodecTypedInner`
///   / `leftAsObject`, with `total` their sum).
///
/// The per-property rules pinned here:
///
/// * **D23** — a property whose authored schema equals the shipped codec's schema
///   emits a plain typed field with NO `@A2uiGenProp` at all. Any other authored
///   schema keeps the wire verbatim inside
///   `const A2uiExactCodec(<authored>, <shipped inner>)`; a shape no shipped
///   codec recognises keeps it inside `A2uiRawCodec(<authored>)` on an `Object?`
///   field. No property is ever dropped.
/// * **D17** — an `allOf` is split: the member carrying `properties` becomes the
///   class's fields, and the remaining members ride verbatim into
///   `@A2uiGenProps(traits: {'allOf': [...]})`.
/// * **D18** — a description becomes a doc comment and a `default` becomes a Dart
///   default; neither rides as an annotation key.
/// * **D22** — the Dart type and the inner codec come from `CatalogAnalyzer`.
///
/// Ownership boundaries: the CLI-level consequences (argument handling, exit
/// codes, what lands on disk, the report line the run prints) belong to
/// `props_from_schema_cli_test.dart`; the enum-class shape belongs to
/// `enum_round_trip_test.dart`; the reverse/forward fidelity loop belongs to
/// `round_trip_test.dart`. This file asserts only on what `emitCatalog` returns.
///
/// The last group pins five behaviours the step's rules require that the emitter
/// does not yet implement (the two `allOf` collision cases, the un-composed
/// closure keyword, the nested-model comparison, and the enum default). Each is
/// labelled `[gap]`/`[defect]` and states in its `reason` what the correct
/// emission is, so fixing the emitter turns the pin red instead of letting it
/// pass unnoticed.
///
/// Run:
/// ```
/// cd packages/a2uigen && fvm flutter test test/props_class_emitter_test.dart
/// ```
library;

import 'dart:convert';
import 'dart:io' as io;

import 'package:a2uigen/src/schema_to_props/catalog_loader.dart';
import 'package:a2uigen/src/schema_to_props/props_class_emitter.dart';
import 'package:flutter_test/flutter_test.dart';

// =============================================================================
// Fixtures
// =============================================================================

/// The catalog id of the matrix document. The two path segments before
/// `catalog.json` become the catalog base name (`emitter_v1`), which D24 derives
/// the definition file's name from.
const String kEmitterCatalogId =
    'https://example.com/catalogs/emitter/v1/catalog.json';

/// The published `ComponentCommon` mixin ref: a member with no `properties`, so
/// D17 keeps it as a trait.
const Map<String, Object?> kComponentCommon = <String, Object?>{
  r'$ref': r'common_types.json#/$defs/ComponentCommon',
};

/// The published `Checkable` mixin ref.
const Map<String, Object?> kCheckable = <String, Object?>{
  r'$ref': r'common_types.json#/$defs/Checkable',
};

/// The `DataBinding` member of a `Dynamic*` union, spelled the way the published
/// wire spells it (inline shape beside its `commonTypesRef` marker).
const Map<String, Object?> kBindingMember = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    '@path': <String, Object?>{'type': 'string'},
  },
  'required': <Object?>['@path'],
  'commonTypesRef': r'common_types.json#/$defs/DataBinding',
};

/// The `FunctionCall` member of the same union.
const Map<String, Object?> kCallMember = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    '@call': <String, Object?>{'type': 'string'},
  },
  'required': <Object?>['@call'],
  'commonTypesRef': r'common_types.json#/$defs/FunctionCall',
};

/// `Badge`: the D23 matrix in one props class.
///
/// | field      | authored shape                           | route |
/// |------------|------------------------------------------|-------|
/// | `title`    | `{'type':'string'}`                       | shipped → plain, no annotation |
/// | `variant`  | `{'type':'string','enum':[…]}`            | shipped enum → plain, no annotation |
/// | `caption`  | `{'type':'string','description':…}`       | exact, inner `plainString` |
/// | `ratio`    | `{'type':'number','default':0.5}`         | exact, inner `number` + Dart default |
/// | `quantity` | `{'type':'integer','minimum':0}`          | exact, inner `number` |
/// | `tags`     | array of strings with `minItems`          | exact, inner `stringList` |
/// | `size`     | enum + `description` + `default`          | exact, inner `badgeSizeCodec` |
/// | `tone`     | inline `oneOf` union                      | unrecognised → `Object?` + raw |
/// | `meta`     | object with `additionalProperties`        | unrecognised → `Object?` + raw |
const Map<String, Object?> kBadgeComponent = <String, Object?>{
  'type': 'object',
  'description': 'A small status pill.',
  'required': <Object?>['component', 'title'],
  'properties': <String, Object?>{
    'component': <String, Object?>{'const': 'Badge'},
    'title': <String, Object?>{'type': 'string'},
    'caption': <String, Object?>{
      'type': 'string',
      'description': 'The caption beneath the pill.',
    },
    'ratio': <String, Object?>{'type': 'number', 'default': 0.5},
    'quantity': <String, Object?>{'type': 'integer', 'minimum': 0},
    'tags': <String, Object?>{
      'type': 'array',
      'items': <String, Object?>{'type': 'string'},
      'minItems': 1,
    },
    'tone': <String, Object?>{
      'description': 'The tone of the pill.',
      'oneOf': <Object?>[
        <String, Object?>{'type': 'string'},
        kBindingMember,
        kCallMember,
      ],
      'commonTypesRef': r'common_types.json#/$defs/DynamicString',
    },
    'meta': <String, Object?>{
      'description': 'Free-form keyed values.',
      'type': 'object',
      'additionalProperties': <String, Object?>{'type': 'string'},
    },
    'variant': <String, Object?>{
      'type': 'string',
      'enum': <Object?>['primary', 'secondary'],
    },
    'size': <String, Object?>{
      'type': 'string',
      'description': 'How large the pill renders.',
      'enum': <Object?>['sm', 'lg'],
      'default': 'sm',
    },
    'weight': <String, Object?>{r'$ref': r'#/$defs/Weight'},
  },
};

/// `Panel`: the D17 split — two trait members, then the fields member — plus the
/// schema-level `unevaluatedProperties` the traits bag must preserve.
const Map<String, Object?> kPanelComponent = <String, Object?>{
  'type': 'object',
  'description': 'Frames content with a title.',
  'unevaluatedProperties': false,
  'allOf': <Object?>[
    kComponentCommon,
    kCheckable,
    <String, Object?>{
      'type': 'object',
      'required': <Object?>['component', 'heading'],
      'properties': <String, Object?>{
        'component': <String, Object?>{'const': 'Panel'},
        'heading': <String, Object?>{'type': 'string'},
        'collapsed': <String, Object?>{'type': 'boolean'},
      },
    },
  ],
};

/// The document-local `BadgeRows` definition: an array of objects, so the
/// analyzer names its model `LedgerRow` and the emitter declares it nested.
const Map<String, Object?> kBadgeRowsDef = <String, Object?>{
  'type': 'array',
  'description': 'The rows of the badge.',
  'items': <String, Object?>{
    'type': 'object',
    'description': 'One row of the badge.',
    'required': <Object?>['label'],
    'properties': <String, Object?>{
      'label': <String, Object?>{'type': 'string'},
      'count': <String, Object?>{'type': 'integer'},
    },
  },
};

/// `Ledger`: a document-local `$ref` into an array-of-objects definition — the
/// typed nested-model route.
const Map<String, Object?> kLedgerComponent = <String, Object?>{
  'type': 'object',
  'description': 'A list of label/count rows.',
  'required': <Object?>['component', 'rows'],
  'properties': <String, Object?>{
    'component': <String, Object?>{'const': 'Ledger'},
    'rows': <String, Object?>{r'$ref': r'#/$defs/BadgeRows'},
  },
};

/// `openUrl`: a function whose args object carries one `$ref`-shaped
/// `DynamicString` argument (recognised → exact codec) and one plain string
/// argument (shipped → plain).
const Map<String, Object?> kOpenUrlFunction = <String, Object?>{
  'type': 'object',
  'description': 'Opens a URL.',
  'returnType': 'void',
  'required': <Object?>['@call', 'args'],
  'properties': <String, Object?>{
    '@call': <String, Object?>{'const': 'openUrl'},
    'args': <String, Object?>{
      'type': 'object',
      'description': 'Arguments for the openUrl call.',
      'required': <Object?>['url'],
      'properties': <String, Object?>{
        'url': <String, Object?>{
          r'$ref': r'common_types.json#/$defs/DynamicString',
          'description': 'The URL to open.',
        },
        'target': <String, Object?>{'type': 'string'},
      },
    },
  },
};

/// The matrix catalog document.
Map<String, Object?> emitterDocument({
  Map<String, Object?> components = const <String, Object?>{
    'Badge': kBadgeComponent,
    'Panel': kPanelComponent,
    'Ledger': kLedgerComponent,
  },
  Map<String, Object?> functions = const <String, Object?>{
    'openUrl': kOpenUrlFunction,
  },
  String catalogId = kEmitterCatalogId,
}) => <String, Object?>{
  r'$schema': 'https://json-schema.org/draft/2020-12/schema',
  r'$id': catalogId,
  'protocolVersion': '1.0',
  'catalogId': catalogId,
  'title': 'Emitter contract catalog',
  'description': 'D17/D18/D22/D23/D24 shapes for the props emitter tests.',
  'instructions': 'Use the components as documented.',
  r'$defs': <String, Object?>{
    'Weight': <String, Object?>{
      'type': 'number',
      'description': 'The relative flex weight.',
    },
    'BadgeRows': kBadgeRowsDef,
  },
  'components': components,
  'functions': functions,
};

/// The D24 file set [emitterDocument] must produce, in emission order: each
/// component's props file followed by its scaffold, each function's args file
/// followed by its scaffold, then the catalog definition file.
const List<String> kEmitterFiles = <String>[
  'badge_props.dart',
  'badge_component.dart',
  'panel_props.dart',
  'panel_component.dart',
  'ledger_props.dart',
  'ledger_component.dart',
  'open_url_args.dart',
  'open_url_function.dart',
  'emitter_v1_catalog_definition.dart',
];

/// The scaffolds within [kEmitterFiles] — exactly the names that must appear in
/// `CatalogEmission.scaffoldFiles`.
const Set<String> kEmitterScaffolds = <String>{
  'badge_component.dart',
  'panel_component.dart',
  'ledger_component.dart',
  'open_url_function.dart',
};

/// `Odds`: one property per role-carrying `$ref` shape, so the D23 route each
/// one takes is visible by name. `ColorSwatch`: the D17 split with the fields
/// member FIRST, and the multi-word name the snake_case file rule pins.
Map<String, Object?> shapesDocument() => emitterDocument(
  catalogId: 'https://example.com/catalogs/shapes/v1/catalog.json',
  components: <String, Object?>{
    'ColorSwatch': <String, Object?>{
      'type': 'object',
      'description': 'A colour swatch, fields member first.',
      'allOf': <Object?>[
        <String, Object?>{
          'type': 'object',
          'required': <Object?>['component', 'hex'],
          'properties': <String, Object?>{
            'component': <String, Object?>{'const': 'ColorSwatch'},
            'hex': <String, Object?>{'type': 'string'},
          },
        },
        kComponentCommon,
        kCheckable,
      ],
    },
    'Odds': <String, Object?>{
      'type': 'object',
      'description': 'Only role-carrying references.',
      'required': <Object?>['component'],
      'properties': <String, Object?>{
        'component': <String, Object?>{'const': 'Odds'},
        'payload': <String, Object?>{
          r'$ref': r'common_types.json#/$defs/DynamicValue',
          'description': 'Any value.',
        },
        'children': <String, Object?>{
          r'$ref': r'common_types.json#/$defs/ChildList',
          'description': 'The children.',
        },
        'onTap': <String, Object?>{
          r'$ref': r'common_types.json#/$defs/Action',
          'description': 'What tapping does.',
        },
        'accessibility': <String, Object?>{
          r'$ref': r'common_types.json#/$defs/AccessibilityAttributes',
          'description': 'The accessibility bag.',
        },
      },
    },
  },
  functions: const <String, Object?>{},
);

/// `Duo`: the D17 collision case — two `allOf` members BOTH carry `properties`.
/// `Sealed`: the closure keyword on a component with no `allOf` at all.
Map<String, Object?> collisionDocument() => emitterDocument(
  catalogId: 'https://example.com/catalogs/collision/v1/catalog.json',
  components: <String, Object?>{
    'Duo': <String, Object?>{
      'type': 'object',
      'description': 'Two fields-bearing allOf members.',
      'allOf': <Object?>[
        <String, Object?>{
          'type': 'object',
          'required': <Object?>['alpha'],
          'properties': <String, Object?>{
            'alpha': <String, Object?>{'type': 'string'},
          },
        },
        <String, Object?>{
          'type': 'object',
          'required': <Object?>['component', 'beta'],
          'properties': <String, Object?>{
            'component': <String, Object?>{'const': 'Duo'},
            'beta': <String, Object?>{'type': 'string'},
          },
        },
      ],
    },
    'Sealed': <String, Object?>{
      'type': 'object',
      'description': 'A closure keyword with no allOf.',
      'unevaluatedProperties': false,
      'required': <Object?>['component'],
      'properties': <String, Object?>{
        'component': <String, Object?>{'const': 'Sealed'},
        'name': <String, Object?>{'type': 'string'},
      },
    },
  },
  functions: const <String, Object?>{},
);

// =============================================================================
// Harness
// =============================================================================

/// Loads [document] through the real loader and emits it.
///
/// Throws when the loader refuses the document: a fixture that cannot load is a
/// bug in this file, never a silent pass.
CatalogEmission emit(Map<String, Object?> document) {
  final List<String> errors = <String>[];
  final LoadedCatalog? loaded = loadCatalogDocument(
    jsonEncode(document),
    path: 'test/props_class_emitter.json',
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

/// The line declaring the parameter [name] in [source], or null.
///
/// The match is anchored on the parameter tail (`<name>,` / `<name> = …,`) so a
/// doc comment, a codec map key, or a nested class cannot be mistaken for it.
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

/// The `@A2uiGenProps(...)` marker line of [source] (the props class's own).
String propsMarker(String source) {
  final String? line = source
      .split('\n')
      .where((String l) => l.startsWith('@A2uiGenProps('))
      .firstOrNull;
  if (line == null) throw StateError('no @A2uiGenProps marker in:\n$source');
  return line;
}

/// The parameter names of every props class in [source], keyed by class name in
/// declaration order.
///
/// A parameter line is the emitter's own shape — optional `@A2uiGenProp(...)`,
/// optional `required`, `final <type> <name>` and an optional Dart default —
/// bounded by the `abstract class X({` opener and the `}) with _$X;` clause, so
/// an enum member or a doc comment can never be read as a field.
Map<String, List<String>> parametersByClass(String source) {
  final RegExp classOpen = RegExp(r'^abstract class (\w+)\(\{$');
  final RegExp fieldLine = RegExp(
    r'^(?:@A2uiGenProp\(.*\)\s*)?(?:required\s+)?final\s+.+?\s+'
    r'([A-Za-z_$][A-Za-z0-9_$]*)(?:\s*=.*)?,\s*$',
  );
  final Map<String, List<String>> out = <String, List<String>>{};
  String? current;
  for (final String raw in source.split('\n')) {
    final String line = raw.trim();
    final RegExpMatch? opened = classOpen.firstMatch(line);
    if (opened != null) {
      current = opened.group(1);
      out[current!] = <String>[];
      continue;
    }
    if (line.startsWith(r'}) with _$')) {
      current = null;
      continue;
    }
    if (current == null) continue;
    final RegExpMatch? field = fieldLine.firstMatch(line);
    if (field != null) out[current]!.add(field.group(1)!);
  }
  return out;
}

/// The parameter names of the file's own (first-declared) props class.
List<String> parameterNames(String source) {
  final Map<String, List<String>> byClass = parametersByClass(source);
  if (byClass.isEmpty) throw StateError('no props class in:\n$source');
  return byClass.values.first;
}

/// Every parameter name in [source], including a nested model class's own fields.
List<String> allParameterNames(String source) =>
    parametersByClass(source).values.expand((List<String> n) => n).toList();

/// [value] as a plain `Map<String, Object?>` (a JSON-decoded fixture map may be
/// a `Map<Object?, Object?>` at runtime).
Map<String, Object?> _plainMap(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map) {
    return <String, Object?>{
      for (final MapEntry<Object?, Object?> e in value.entries)
        if (e.key is String) e.key! as String: e.value,
    };
  }
  return const <String, Object?>{};
}

/// A deep copy of [schema] with every document-local `{'$ref': '#/$defs/X'}`
/// replaced by the definition's own map (plus a `catalogDefRef` marker, the way
/// a2ui_core's resolver writes it), so `authoredFields` sees the same member
/// shape the emitter's D17 split sees on the resolved schema.
///
/// Only the keys the split walks (`properties`, `allOf`) are followed; [depth]
/// bounds the walk.
Map<String, Object?> _resolveLocalRefs(
  Map<String, Object?> schema,
  Map<String, Object?> defs,
  int depth,
) {
  if (depth > 4) return schema;
  final Map<String, Object?> out = <String, Object?>{};
  for (final MapEntry<String, Object?> entry in schema.entries) {
    final Object? value = entry.value;
    if (value is Map) {
      final Map<String, Object?> map = _plainMap(value);
      final Object? ref = map[r'$ref'];
      if (ref is String && ref.startsWith('#/\$defs/')) {
        final Map<String, Object?> target = _plainMap(
          defs[ref.substring(ref.lastIndexOf('/') + 1)],
        );
        if (target.isEmpty) {
          out[entry.key] = map;
        } else {
          final Map<String, Object?> inlined = _resolveLocalRefs(
            target,
            defs,
            depth + 1,
          );
          inlined.remove(r'$ref');
          out[entry.key] = <String, Object?>{...inlined, ...map};
        }
      } else {
        out[entry.key] = _resolveLocalRefs(map, defs, depth + 1);
      }
    } else if (value is List) {
      out[entry.key] = <Object?>[
        for (final Object? item in value)
          item is Map
              ? _resolveLocalRefs(_plainMap(item), defs, depth + 1)
              : item,
      ];
    } else {
      out[entry.key] = value;
    }
  }
  return out;
}

/// The authored fields of [schema] — the `properties` keys minus the ones the
/// emitter never emits (`component`, `weight`), in document order. Reads the
/// `allOf` fields member when the schema is composed.
List<String> authoredFields(Map<String, Object?> schema) {
  Map<String, Object?>? holder = schema['properties'] as Map<String, Object?>?;
  if (holder == null && schema['allOf'] is List) {
    // Reversed, mirroring the emitter's split (the LAST properties-bearing
    // member wins), so a collision fixture reports the member the emitter used.
    for (final Object? member in (schema['allOf']! as List<Object?>).reversed) {
      final Map<String, Object?> map = member! as Map<String, Object?>;
      if (map['properties'] case final Map<String, Object?> own) {
        holder = own;
        break;
      }
    }
  }
  if (holder == null) return const <String>[];
  return holder.keys
      .where((String name) => name != 'component' && name != 'weight')
      .toList();
}

/// The published v1.0 basic catalog, or null when the specification checkout is
/// absent (it lives outside `packages/a2uigen/`, so a packaged checkout has no
/// `../../a2ui` sibling).
///
/// The path is relative to the package root — the process cwd `flutter test`
/// runs from — so this must be called from inside a test, not while the file is
/// being collected.
Map<String, Object?>? readPublishedBasicCatalog() {
  const String path = '../../a2ui/catalogs/basic/v1/catalog.json';
  final io.File file = io.File(path);
  if (!file.existsSync()) return null;
  return jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
}

// =============================================================================
// The D23 bucket each emitted line belongs to
// =============================================================================

/// Whether [line] is a plain typed field with no `@A2uiGenProp` at all (the
/// shipped-codec route).
bool isPlainField(String line) => !line.startsWith('@A2uiGenProp(');

/// Whether [line] keeps the authored wire in an `A2uiExactCodec` over a typed
/// inner codec expression.
bool isExactCodecField(String line) =>
    line.contains('const A2uiExactCodec(') && !isRawCodecField(line);

/// Whether [line] keeps the authored wire in an `A2uiRawCodec` (no shipped codec
/// covers the shape).
bool isRawCodecField(String line) => line.contains('codec: A2uiRawCodec(');

void main() {
  late final CatalogEmission emission;
  late final String badge;
  late final String panel;
  late final String ledger;
  late final String args;

  setUpAll(() {
    emission = emit(emitterDocument());
    badge = fileOf(emission, 'badge_props.dart');
    panel = fileOf(emission, 'panel_props.dart');
    ledger = fileOf(emission, 'ledger_props.dart');
    args = fileOf(emission, 'open_url_args.dart');
  });

  // ---------------------------------------------------------------------------
  // D24: the output set
  // ---------------------------------------------------------------------------

  group('D24 emits one file per unit', () {
    test('a catalog emits props + scaffold per component, args + scaffold per '
        'function, then one definition file, in document order', () {
      expect(
        emission.files.keys.toList(),
        kEmitterFiles,
        reason:
            'each component props file followed by its scaffold, each '
            'function args file followed by its scaffold, then the single '
            'catalog definition file, and nothing else',
      );
    });

    test('the props and args file names are the snake_case unit names', () {
      final CatalogEmission shapes = emit(shapesDocument());
      expect(
        shapes.files.containsKey('color_swatch_props.dart'),
        isTrue,
        reason: 'a multi-word component name snakes on the case boundary',
      );
      expect(shapes.files.containsKey('color_swatch_component.dart'), isTrue);
      expect(shapes.files.containsKey('odds_props.dart'), isTrue);
      expect(
        emission.files.containsKey('open_url_args.dart'),
        isTrue,
        reason:
            'a camelCase function name snakes too, and gets _args, not '
            '_props',
      );
    });

    test('the definition file name derives from the catalog id, distinct per '
        'version', () {
      expect(
        emission.files.containsKey('emitter_v1_catalog_definition.dart'),
        isTrue,
        reason: 'the two segments before catalog.json become the base name',
      );
      final CatalogEmission other = emit(
        emitterDocument(
          catalogId: 'https://example.com/catalogs/emitter/v2/catalog.json',
        ),
      );
      expect(
        other.files.containsKey('emitter_v2_catalog_definition.dart'),
        isTrue,
        reason:
            'a second version of the same catalog emits its own definition '
            'file rather than overwriting v1',
      );
    });

    test(
      'scaffoldFiles names exactly the component and function scaffolds',
      () {
        expect(emission.scaffoldFiles, kEmitterScaffolds);
        expect(
          emission.scaffoldFiles.every(emission.files.containsKey),
          isTrue,
          reason: 'every scaffold is also present in files',
        );
        for (final String generated in <String>[
          'badge_props.dart',
          'ledger_props.dart',
          'open_url_args.dart',
          'emitter_v1_catalog_definition.dart',
        ]) {
          expect(
            emission.scaffoldFiles.contains(generated),
            isFalse,
            reason:
                '$generated is regenerated on every run, so it must not be '
                'scaffold-protected',
          );
        }
      },
    );

    test('the component scaffold is the hand-extendable class', () {
      final String scaffold = fileOf(emission, 'badge_component.dart');
      expect(scaffold, contains("@A2uiGenComponent('Badge')"));
      expect(
        scaffold,
        contains('class BadgeComponent extends _\$BadgeComponent'),
      );
      expect(scaffold, contains("part 'badge_component.a2ui.g.dart';"));
      expect(scaffold, contains('// GENERATED CODE - DO NOT MODIFY BY HAND'));
    });

    test('the function scaffold is the hand-extendable class', () {
      final String scaffold = fileOf(emission, 'open_url_function.dart');
      expect(scaffold, contains("@A2uiGenFunction('openUrl')"));
      expect(
        scaffold,
        contains('class OpenUrlFunction extends _\$OpenUrlFunction'),
        reason: 'the class name is the Pascal-cased function name',
      );
      expect(scaffold, contains("part 'open_url_function.a2ui.g.dart';"));
    });

    test('the props and args files declare their class in the generated mixin '
        'shape', () {
      const Map<String, List<String>> byFile = <String, List<String>>{
        'badge_props.dart': <String>['BadgeProps'],
        'panel_props.dart': <String>['PanelProps'],
        'ledger_props.dart': <String>['LedgerProps', 'LedgerRow'],
        'open_url_args.dart': <String>['OpenUrlArgs'],
      };
      byFile.forEach((String name, List<String> classNames) {
        final String source = fileOf(emission, name);
        expect(
          source,
          startsWith('// GENERATED CODE - DO NOT MODIFY BY HAND'),
          reason: '$name carries the provenance header',
        );
        expect(source, contains('// ignore_for_file: type=lint'));
        expect(
          source,
          contains('abstract class ${classNames.first}({'),
          reason: '$name declares ${classNames.first}',
        );
        expect(
          source,
          contains('}) with _\$${classNames.first};'),
          reason: '$name declares the matching generated-mixin clause',
        );
        expect(
          parametersByClass(source).keys.toList(),
          classNames,
          reason:
              '$name declares exactly ${classNames.join(', ')} — one props '
              'class for the unit, plus one nested class per object model',
        );
        expect(
          RegExp(r'@A2uiGenProps\(').allMatches(source).length,
          classNames.length,
          reason: 'every declared props class carries the marker',
        );
      });
    });

    test('the definition file lists the component and function classes and '
        'imports their scaffolds', () {
      final String definition = fileOf(
        emission,
        'emitter_v1_catalog_definition.dart',
      );
      expect(definition, contains('@A2uiGenCatalog('));
      expect(definition, contains("id: '$kEmitterCatalogId'"));
      expect(definition, contains("title: 'Emitter contract catalog'"));
      expect(definition, contains("protocolVersion: 'v1_0'"));
      expect(definition, contains('components: <ComponentSpec>['));
      expect(definition, contains('BadgeComponent.spec,'));
      expect(definition, contains('PanelComponent.spec,'));
      expect(definition, contains('LedgerComponent.spec,'));
      expect(definition, contains('functions: <FunctionSpec>['));
      expect(definition, contains('OpenUrlFunction.spec,'));
      for (final String import in <String>[
        "import 'badge_component.dart';",
        "import 'panel_component.dart';",
        "import 'ledger_component.dart';",
        "import 'open_url_function.dart';",
      ]) {
        expect(
          definition,
          contains(import),
          reason:
              'the definition imports the scaffold, not the props file, so '
              'the spec constant is reachable',
        );
      }
      expect(
        definition,
        contains("part 'emitter_v1_catalog_definition.a2ui.g.dart';"),
      );
      expect(definition, contains('class EmitterV1CatalogDefinition'));
    });

    test('an empty catalog emits only its definition file', () {
      final CatalogEmission empty = emit(
        emitterDocument(
          components: const <String, Object?>{},
          functions: const <String, Object?>{},
        ),
      );
      expect(empty.files.keys.toList(), <String>[
        'emitter_v1_catalog_definition.dart',
      ]);
      expect(empty.scaffoldFiles, isEmpty);
      expect(empty.coverage.total, 0);
    });
  });

  // ---------------------------------------------------------------------------
  // D23 route 1: authored schema == shipped codec schema → plain field
  // ---------------------------------------------------------------------------

  group('D23 emits a plain typed field when the schema equals the shipped '
      'codec', () {
    test('a bare {"type": "string"} field is plain, required, and carries no '
        'annotation at all', () {
      expect(
        parameterLine(badge, 'title'),
        'required final String title,',
        reason:
            'D23: no `@A2uiGenProp` — the shipped `plainString` codec '
            'reproduces the authored schema exactly',
      );
      expect(
        parameterLine(badge, 'title'),
        isNot(contains('A2uiGenProp')),
        reason: 'the plain route adds no codec expression of its own',
      );
    });

    test('an optional plain field is the nullable Dart type', () {
      expect(
        parameterLine(fileOf(emission, 'panel_props.dart'), 'collapsed'),
        'final bool? collapsed,',
        reason:
            'not in `required`, so `bool` becomes `bool?` — still no '
            'annotation',
      );
    });

    test('an enum whose schema is exactly {"type","enum"} is plain too', () {
      expect(
        parameterLine(badge, 'variant'),
        'final BadgeVariant? variant,',
        reason:
            'the enum route compares against {"type":"string","enum":[…]}, '
            'so a vocabulary with no description and no default needs no codec',
      );
      expect(badge, isNot(contains('badgeVariantCodec')));
    });

    test(r'a $ref-shaped DynamicString argument is typed, not raw', () {
      expect(
        parameterLine(args, 'target'),
        'final String? target,',
        reason:
            'the args object\'s plain string argument is optional and plain',
      );
    });

    test('every plain field of the fixture is one the analyzer typed', () {
      final List<String> plain = <String>[
        for (final String name in <String>['title', 'variant', 'collapsed'])
          parameterLine(name == 'collapsed' ? panel : badge, name)!,
      ];
      expect(plain.every(isPlainField), isTrue, reason: '$plain');
    });
  });

  // ---------------------------------------------------------------------------
  // D23 route 2: authored schema differs → A2uiExactCodec over the shipped inner
  // ---------------------------------------------------------------------------

  group('D23 keeps a differing authored schema in an exact codec over the '
      'shipped inner', () {
    test('a differing description wraps the shipped plain codec', () {
      expect(
        parameterLine(badge, 'caption'),
        "@A2uiGenProp(codec: const A2uiExactCodec(<String, Object?>{'type': "
        "'string', 'description': 'The caption beneath the pill.'}, "
        'plainString)) final String? caption,',
        reason:
            'D23: the authored map rides verbatim and the inner stays the '
            'shipped `plainString`, so the field keeps its Dart type',
      );
    });

    test('a differing default wraps the shipped number codec and keeps the '
        'Dart default', () {
      expect(
        parameterLine(badge, 'ratio'),
        "@A2uiGenProp(codec: const A2uiExactCodec(<String, Object?>{'type': "
        "'number', 'default': 0.5}, number)) final num ratio = 0.5,",
        reason:
            'D18: the schema default is the Dart default, which also makes '
            'the field non-nullable',
      );
    });

    test('a differing minimum wraps the shipped numeric codec', () {
      expect(
        parameterLine(badge, 'quantity'),
        "@A2uiGenProp(codec: const A2uiExactCodec(<String, Object?>{'type': "
        "'integer', 'minimum': 0}, number)) final num? quantity,",
        reason:
            'the bound keeps the field off the plain route; the analyzer '
            'types an integer property with the shipped numeric codec, so the '
            'inner is `number` and the authored `integer` survives only in the '
            'verbatim wire',
      );
    });

    test('a differing minItems wraps the shipped string-list codec', () {
      expect(
        parameterLine(badge, 'tags'),
        "@A2uiGenProp(codec: const A2uiExactCodec(<String, Object?>{'type': "
        "'array', 'items': <String, Object?>{'type': 'string'}, "
        "'minItems': 1}, stringList)) final List<String>? tags,",
        reason:
            'the element type survives as List<String>; only the bound '
            'forces the exact codec',
      );
    });

    test('an enum with a description and a default wraps the generated enum '
        'codec', () {
      expect(
        parameterLine(badge, 'size'),
        contains(
          "@A2uiGenProp(codec: const A2uiExactCodec(<String, Object?>{'type': "
          "'string', 'description': 'How large the pill renders.', 'enum': "
          "<Object?>['sm', 'lg'], 'default': 'sm'}, badgeSizeCodec))",
        ),
        reason: 'the inner is the generated `<lowerCamel(type)>Codec` constant',
      );
    });

    test(r'a $ref-shaped DynamicString property is an exact codec over the '
        'shipped dynamic codec', () {
      expect(
        parameterLine(args, 'url'),
        "@A2uiGenProp(codec: const A2uiExactCodec(<String, Object?>{'\\\$ref': "
        r"'common_types.json#/\$defs/DynamicString', 'description': 'The "
        "URL to open.'}, string)) required final String url,",
        reason:
            'the analyzer resolves the reference to a typed String, and the '
            r'`$ref` form never equals the shipped union, so the authored wire '
            r'(the escaped `\$ref` key included) rides verbatim',
      );
    });

    test('an array of objects is a typed list over the generated model codec', () {
      expect(
        parameterLine(ledger, 'rows'),
        startsWith(
          "@A2uiGenProp(codec: const A2uiExactCodec(<String, Object?>{'type': "
          "'array',",
        ),
      );
      expect(
        parameterLine(ledger, 'rows'),
        endsWith(') required final List<LedgerRow> rows,'),
        reason:
            'the field stays typed as the nested model list; the exact '
            'codec carries the resolved definition',
      );
      expect(
        parameterLine(ledger, 'rows'),
        contains('ledgerRowCodec'),
        reason: 'the inner is the nested model\'s generated codec',
      );
      expect(
        parameterLine(ledger, 'rows'),
        contains(r"'catalogDefRef': '#/\$defs/BadgeRows'"),
        reason:
            'a2ui_core keeps a pointer to the local definition when it '
            'inlines the target, and the exact codec preserves it',
      );
    });

    test('the nested model class is declared in the same props file', () {
      expect(ledger, contains('abstract class LedgerRow({'));
      expect(ledger, contains('}) with _\$LedgerRow;'));
      expect(
        allParameterNames(ledger),
        containsAll(<String>['rows', 'label', 'count']),
        reason:
            'the parent field and the nested model\'s fields are all in '
            'the one file',
      );
    });

    test('a recognised DynamicValue keeps Object? but still takes the exact '
        'codec route', () {
      final CatalogEmission shapes = emit(shapesDocument());
      final String odds = fileOf(shapes, 'odds_props.dart');
      expect(
        parameterLine(odds, 'payload'),
        contains('const A2uiExactCodec('),
        reason:
            'the authored \$ref differs from the shipped DynamicValue union',
      );
      expect(parameterLine(odds, 'payload'), contains(', dynamicValue)'));
      expect(
        parameterLine(odds, 'payload'),
        endsWith('final Object? payload,'),
      );
    });
  });

  // ---------------------------------------------------------------------------
  // D23 route 3: unrecognised shape → Object? with A2uiRawCodec
  // ---------------------------------------------------------------------------

  group(
    'D23 keeps an unrecognised shape as Object? with its wire verbatim',
    () {
      test('an inline oneOf union is raw Object?, not a skip and not a typed '
          'dynamic', () {
        final String line = parameterLine(badge, 'tone')!;
        expect(line, contains('codec: A2uiRawCodec('));
        expect(line, endsWith('final Object? tone,'));
        expect(
          line,
          contains(
            r"'commonTypesRef': 'common_types.json#/\$defs/DynamicString'",
          ),
          reason: 'the whole authored map, marker included, rides verbatim',
        );
        expect(
          line,
          contains("'oneOf': <Object?>["),
          reason: 'the inline union is reproduced rather than resolved',
        );
      });

      test('an object with additionalProperties is raw Object?', () {
        final String line = parameterLine(badge, 'meta')!;
        expect(line, contains('codec: A2uiRawCodec('));
        expect(line, endsWith('final Object? meta,'));
        expect(
          line,
          contains(
            "'additionalProperties': <String, Object?>{'type': 'string'}",
          ),
        );
      });

      test(
        'the child-list, action and accessibility refs are all raw Object?',
        () {
          final CatalogEmission shapes = emit(shapesDocument());
          final String odds = fileOf(shapes, 'odds_props.dart');
          for (final String field in <String>[
            'children',
            'onTap',
            'accessibility',
          ]) {
            final String line = parameterLine(odds, field)!;
            expect(
              line,
              contains('codec: A2uiRawCodec('),
              reason: '$field has no shipped codec',
            );
            expect(line, endsWith('final Object? $field,'));
            expect(
              odds,
              isNot(contains('skip')),
              reason: 'D23 has no skip route: nothing is recorded as omitted',
            );
          }
        },
      );

      test(
        'no authored field is dropped: every emitted parameter is a parameter '
        'of the class',
        () {
          expect(authoredFields(kBadgeComponent), <String>[
            'title',
            'caption',
            'ratio',
            'quantity',
            'tags',
            'tone',
            'meta',
            'variant',
            'size',
          ]);
          expect(
            parameterNames(badge),
            authoredFields(kBadgeComponent),
            reason:
                'the props class carries one parameter per authored field, in '
                'document order',
          );
          expect(
            parameterNames(panel),
            authoredFields(kPanelComponent),
            reason: 'the same holds for the allOf-composed component',
          );
        },
      );
    },
  );

  // ---------------------------------------------------------------------------
  // D17: allOf split into fields and traits
  // ---------------------------------------------------------------------------

  group('D17 splits allOf into fields and traits', () {
    test('the properties-bearing member becomes the class fields', () {
      expect(
        parameterNames(panel),
        <String>['heading', 'collapsed'],
        reason:
            'the own branch contributes the parameters, and `component` / '
            '`weight` are never fields (the schema emitter re-writes the '
            'discriminator)',
      );
      expect(badge, isNot(contains('final String? weight')));
      expect(
        panel,
        isNot(contains('this may ONLY be set')),
        reason: 'no weight description leaks into the class either',
      );
    });

    test(
      'the members without properties ride verbatim into the traits allOf',
      () {
        final String marker = propsMarker(panel);
        expect(marker, startsWith('@A2uiGenProps(traits: '));
        expect(
          marker,
          contains(
            r"'allOf': <Object?>[<String, Object?>{'\$ref': "
            r"'common_types.json#/\$defs/ComponentCommon'}",
          ),
          reason: 'the ComponentCommon ref is reproduced exactly, in order',
        );
        expect(
          marker,
          contains(
            r"<String, Object?>{'\$ref': "
            r"'common_types.json#/\$defs/Checkable'}",
          ),
          reason: 'and so is the Checkable ref',
        );
      },
    );

    test('the fields member does not follow into traits', () {
      expect(
        propsMarker(panel),
        isNot(contains("'properties'")),
        reason: 'traits carries the mixins only, never the class fields twice',
      );
      expect(propsMarker(panel), isNot(contains('heading')));
    });

    test('the split is by member shape, not member position', () {
      final CatalogEmission shapes = emit(shapesDocument());
      final String swatch = fileOf(shapes, 'color_swatch_props.dart');
      expect(parameterNames(swatch), <String>[
        'hex',
      ], reason: 'the fields member comes FIRST here and is still the fields');
      expect(
        propsMarker(swatch),
        contains(r"{'\$ref': 'common_types.json#/\$defs/ComponentCommon'}"),
        reason: 'and the trailing refs are still kept as traits',
      );
    });

    test('a schema-level closure keyword survives in traits when the schema is '
        'composed', () {
      expect(
        propsMarker(panel),
        contains("'unevaluatedProperties': false"),
        reason:
            'D17 keeps non-structural keywords out of the fields and in the '
            'traits bag',
      );
    });

    test('a component with no allOf carries an empty traits marker', () {
      expect(propsMarker(badge), '@A2uiGenProps()');
      expect(propsMarker(ledger), '@A2uiGenProps()');
      expect(propsMarker(args), '@A2uiGenProps()');
    });

    test('the args schema of a function goes through the same split', () {
      expect(
        parameterNames(args),
        <String>['url', 'target'],
        reason:
            'the args object\'s properties become the args class fields, in '
            'document order',
      );
    });
  });

  // ---------------------------------------------------------------------------
  // D18: descriptions and defaults
  // ---------------------------------------------------------------------------

  group('D18 makes the doc comment the description source and the Dart default '
      'the default source', () {
    test('the component description is a doc comment above the marker', () {
      expect(badge, contains('/// A small status pill.\n@A2uiGenProps()'));
      expect(
        panel,
        contains('/// Frames content with a title.\n@A2uiGenProps(traits: '),
        reason:
            'for an allOf component the description sits beside the allOf '
            'and still becomes the class doc comment',
      );
    });

    test('the function description is the args class doc comment', () {
      expect(
        args,
        contains('/// Arguments for the openUrl call.'),
        reason: 'the args object\'s description travels to the args class',
      );
    });

    test('a property description is a doc comment above its field', () {
      final List<String> lines = badge.split('\n');
      final int at = lines.indexWhere(
        (String l) => l.contains('final String? caption,'),
      );
      expect(at, greaterThan(0));
      expect(
        lines[at - 1].trim(),
        '/// The caption beneath the pill.',
        reason: 'the doc comment is the line immediately above the field',
      );
      expect(badge, contains('/// The tone of the pill.'));
      expect(badge, contains('/// How large the pill renders.'));
    });

    test('a multi-line description becomes one doc line per source line', () {
      final CatalogEmission multi = emit(
        emitterDocument(
          catalogId: 'https://example.com/catalogs/multi/v1/catalog.json',
          components: <String, Object?>{
            'Note': <String, Object?>{
              'type': 'object',
              'description': 'A note.',
              'required': <Object?>['component'],
              'properties': <String, Object?>{
                'component': <String, Object?>{'const': 'Note'},
                'body': <String, Object?>{
                  'type': 'string',
                  'description': 'First line.\nSecond line.',
                },
              },
            },
          },
          functions: const <String, Object?>{},
        ),
      );
      final String source = fileOf(multi, 'note_props.dart');
      expect(source, contains('/// First line.'));
      expect(source, contains('/// Second line.'));
    });

    test(
      'the schema default becomes a Dart default, with no defaultValue key',
      () {
        expect(parameterLine(badge, 'ratio'), contains(' num ratio = 0.5,'));
        expect(
          badge,
          isNot(contains('defaultValue:')),
          reason:
              'D18: the Dart default is the single default source, so the '
              'annotation must not restate it',
        );
        expect(panel, isNot(contains('defaultValue:')));
        expect(args, isNot(contains('defaultValue:')));
      },
    );

    test('a description never rides as an annotation key', () {
      expect(
        badge,
        isNot(contains('@A2uiGenProp(description:')),
        reason:
            'the description is the doc comment; it reaches the exact codec '
            'only as part of the verbatim authored map',
      );
    });

    test('a plain required field carries no default and no annotation', () {
      final String line = parameterLine(args, 'url')!;
      expect(line, isNot(contains('=')), reason: 'no default was authored');
      expect(line, contains('required final String url'));
    });
  });

  // ---------------------------------------------------------------------------
  // D25: the coverage report
  // ---------------------------------------------------------------------------

  group('the coverage report counts every emitted property', () {
    test('an empty report totals zero and formats the D25 line', () {
      final PropsCoverageReport report = PropsCoverageReport();
      expect(report.total, 0);
      expect(
        report.format(),
        'Coverage: 0 properties (shipped codec: 0, exact codec with typed '
        'inner: 0, left as Object?: 0)',
      );
    });

    test('add() accumulates the three buckets', () {
      final PropsCoverageReport a = PropsCoverageReport()
        ..shippedCodec = 2
        ..exactCodecTypedInner = 3
        ..leftAsObject = 4;
      final PropsCoverageReport b = PropsCoverageReport()
        ..shippedCodec = 1
        ..exactCodecTypedInner = 1
        ..leftAsObject = 1;
      a.add(b);
      expect(a.shippedCodec, 3);
      expect(a.exactCodecTypedInner, 4);
      expect(a.leftAsObject, 5);
      expect(a.total, 12, reason: 'total is the sum of the three buckets');
    });

    test('the matrix document counts 7 shipped, 7 exact and 2 raw over 16 '
        'properties', () {
      final PropsCoverageReport coverage = emission.coverage;
      expect(coverage.shippedCodec, 7);
      expect(coverage.exactCodecTypedInner, 7);
      expect(coverage.leftAsObject, 2);
      expect(coverage.total, 16);
      expect(
        coverage.format(),
        'Coverage: 16 properties (shipped codec: 7, exact codec with typed '
        'inner: 7, left as Object?: 2)',
      );
    });

    test('the buckets are exactly what the emitted lines show', () {
      // Independent of the counters: bucket the emitted source itself and
      // compare, so the report cannot drift from what the emitter wrote.
      int shipped = 0;
      int exact = 0;
      int raw = 0;
      for (final String name in <String>[
        'badge_props.dart',
        'panel_props.dart',
        'ledger_props.dart',
        'open_url_args.dart',
      ]) {
        final String source = fileOf(emission, name);
        for (final String param in allParameterNames(source)) {
          final String line = parameterLine(source, param)!;
          if (isRawCodecField(line)) {
            raw++;
          } else if (isExactCodecField(line)) {
            exact++;
          } else if (isPlainField(line)) {
            shipped++;
          }
        }
      }
      expect(
        <String, int>{'shipped': shipped, 'exact': exact, 'raw': raw},
        <String, int>{
          'shipped': emission.coverage.shippedCodec,
          'exact': emission.coverage.exactCodecTypedInner,
          'raw': emission.coverage.leftAsObject,
        },
        reason:
            'every emitted parameter falls in exactly one bucket, and the '
            'report counts match the source',
      );
    });

    test('a nested model contributes its own fields', () {
      // Badge 9 + Panel 2 + Ledger 1 + LedgerRow 2 + OpenUrlArgs 2 = 16.
      expect(parameterNames(badge), hasLength(9));
      expect(parameterNames(panel), hasLength(2));
      expect(
        parameterNames(ledger),
        hasLength(1),
        reason: 'the file\'s own class declares only `rows`',
      );
      expect(
        allParameterNames(ledger),
        hasLength(3),
        reason: 'plus the two fields of the nested LedgerRow model',
      );
      expect(emission.coverage.total, 9 + 2 + 1 + 2 + 2);
    });

    test('the shapes document puts the role refs in the raw bucket', () {
      final CatalogEmission shapes = emit(shapesDocument());
      expect(
        shapes.coverage.leftAsObject,
        3,
        reason: 'children / onTap / accessibility have no shipped codec',
      );
      expect(
        shapes.coverage.exactCodecTypedInner,
        1,
        reason: 'payload is a recognised DynamicValue: exact, not raw',
      );
      expect(
        shapes.coverage.shippedCodec,
        1,
        reason:
            'only ColorSwatch.hex is a shipped-codec field — every Odds '
            'property is a reference, one exact and three raw',
      );
      expect(shapes.coverage.total, 5);
    });

    test('two emissions of the same document are byte-identical', () {
      final CatalogEmission again = emit(emitterDocument());
      expect(again.files.keys.toList(), emission.files.keys.toList());
      for (final String name in emission.files.keys) {
        expect(
          again.files[name],
          emission.files[name],
          reason: '$name is not stable across runs',
        );
      }
      expect(again.coverage.format(), emission.coverage.format());
    });
  });

  // ---------------------------------------------------------------------------
  // The published document
  // ---------------------------------------------------------------------------

  group('the published v1.0 basic catalog', () {
    // A `late final` local: the file is read on first use (inside a test), not
    // while the group is being collected.
    late final Map<String, Object?>? catalog = readPublishedBasicCatalog();
    late final CatalogEmission published;

    setUpAll(() {
      if (catalog == null) return;
      published = emit(catalog);
    });

    test('every component and function gets its files and scaffolds', () {
      if (catalog == null) return;
      final Map<String, Object?> components =
          catalog['components']! as Map<String, Object?>;
      final Map<String, Object?> functions =
          catalog['functions']! as Map<String, Object?>;
      for (final String name in components.keys) {
        final String snake = _expectedSnake(name);
        expect(
          published.files.containsKey('${snake}_props.dart'),
          isTrue,
          reason: 'the $name component needs ${snake}_props.dart',
        );
        expect(
          published.scaffoldFiles.contains('${snake}_component.dart'),
          isTrue,
          reason: 'and its scaffold must be write-once',
        );
      }
      for (final String name in functions.keys) {
        final String snake = _expectedSnake(name);
        expect(published.files.containsKey('${snake}_args.dart'), isTrue);
        expect(
          published.scaffoldFiles.contains('${snake}_function.dart'),
          isTrue,
        );
      }
      expect(
        published.files.containsKey('v1_0_basic_catalog_definition.dart'),
        isTrue,
        reason: 'the published catalog id ends .../basic/v1/catalog.json',
      );
    });

    test('the Checkable mixin is kept as a trait rather than a field', () {
      if (catalog == null) return;
      final String checkBox = fileOf(published, 'check_box_props.dart');
      expect(
        propsMarker(checkBox),
        contains(r"{'\$ref': 'common_types.json#/\$defs/Checkable'}"),
        reason:
            'D17: the mixin contributes no authored properties, so it stays '
            'in the traits allOf',
      );
      expect(parameterNames(checkBox), <String>[
        'label',
        'value',
      ], reason: 'and `checks` is not invented as a field');
    });

    test('no authored field of any published component is dropped', () {
      if (catalog == null) return;
      final Map<String, Object?> components =
          catalog['components']! as Map<String, Object?>;
      final Map<String, Object?> defs =
          (catalog[r'$defs'] ?? const <String, Object?>{})
              as Map<String, Object?>;
      final List<String> missing = <String>[];
      components.forEach((String name, Object? schema) {
        final Map<String, Object?> map = _resolveLocalRefs(
          _plainMap(schema),
          defs,
          0,
        );
        for (final String field in authoredFields(map)) {
          if (!allParameterNames(
            fileOf(published, '${_expectedSnake(name)}_props.dart'),
          ).contains(field)) {
            missing.add('$name.$field');
          }
        }
      });
      expect(
        missing,
        isEmpty,
        reason:
            'every authored property (minus `component` / `weight`) must '
            'reach the emitted class as a parameter',
      );
    });

    test('the report buckets cover every property the published document '
        'emits', () {
      if (catalog == null) return;
      expect(
        published.coverage.total,
        published.coverage.shippedCodec +
            published.coverage.exactCodecTypedInner +
            published.coverage.leftAsObject,
      );
      expect(published.coverage.total, greaterThan(0));
    });
  });

  // ---------------------------------------------------------------------------
  // Pins of behaviour the step's rules require but the emitter does not yet
  // satisfy. Each states the correct emission in its reason: fixing the emitter
  // turns these red, and the entry must then be replaced by the real pin.
  // ---------------------------------------------------------------------------

  group('gaps D17/D23 leave open (current-behaviour pins, not targets)', () {
    test('[gap] D17: an allOf with two fields-bearing members silently drops '
        'the earlier one', () {
      final CatalogEmission collision = emit(collisionDocument());
      final String duo = fileOf(collision, 'duo_props.dart');
      expect(
        parameterNames(duo),
        <String>['beta'],
        reason:
            'KNOWN GAP: D17 requires the fields of BOTH members, with the '
            '`required` lists unioned, and a colliding member to be an error '
            'naming the component and the two members. The current split keeps '
            'only the LAST properties-bearing member, so `alpha` (and its '
            '`required` entry) is dropped and no error is raised.',
      );
      expect(
        propsMarker(duo),
        '@A2uiGenProps()',
        reason:
            'KNOWN GAP: the dropped member does not even survive as a trait',
      );
    });

    test('[gap] D17: an allOf with no fields-bearing member emits an empty '
        'class and loses the mixins', () {
      // `loadCatalogDocument` cannot carry such a component (the lint requires
      // the discriminator), so this reaches the class emitter directly.
      final String source = PropsClassEmitter().emitComponent(
        componentName: 'MixinOnly',
        schema: const <String, Object?>{
          'type': 'object',
          'allOf': <Object?>[kComponentCommon, kCheckable],
        },
      );
      expect(source, contains('abstract class MixinOnlyProps({'));
      expect(
        parameterNames(source),
        isEmpty,
        reason: 'no authored properties to split out',
      );
      expect(
        propsMarker(source),
        '@A2uiGenProps()',
        reason:
            'KNOWN GAP: the kept members are dropped because there is no '
            'fields member — D17 must still carry the mixins into traits (or '
            'refuse the component with a diagnostic naming the class).',
      );
    });

    test('[gap] D17: a closure keyword on a component without allOf never '
        'reaches traits', () {
      final CatalogEmission collision = emit(collisionDocument());
      final String sealed = fileOf(collision, 'sealed_props.dart');
      expect(
        propsMarker(sealed),
        '@A2uiGenProps()',
        reason:
            'KNOWN GAP: `unevaluatedProperties: false` is authored on the '
            'component schema, and D17 says the traits bag carries it (as it '
            'does for the composed Panel). Without an allOf the split bails out '
            'and the keyword is lost.',
      );
      expect(sealed, isNot(contains('unevaluatedProperties')));
    });

    test('[gap] D23: a nested model field is compared against a reconstructed '
        'schema, so a constraint its descriptor does not carry is lost', () {
      expect(
        parameterLine(ledger, 'count'),
        'final num? count,',
        reason:
            r'KNOWN GAP: the document authors `count` as '
            r"`{'type': 'integer'}` and the emitted field is PLAIN, because the "
            'nested model has no authored map to compare against — the emitter '
            'reconstructs one from the descriptor. D23 must compare the real '
            'authored schema, which differs from the shipped number codec and '
            'would take an exact codec.',
      );
    });

    test('[defect] D18: an enum default is emitted as the raw wire string, not '
        'the enum member', () {
      final String line = parameterLine(badge, 'size')!;
      expect(
        line,
        endsWith("BadgeSize size = 'sm',"),
        reason:
            'KNOWN DEFECT: the Dart default must be the enum member '
            '(`BadgeSize.sm`); emitting the wire string does not compile. '
            'Fixing it turns this pin red — replace it with the member '
            'spelling.',
      );
    });
  });
}

/// The pinned snake_case form of the published names this group asserts on.
///
/// Written out rather than derived so the naming rule is pinned from the
/// outside: an emitter-side rename has to change this table too.
String _expectedSnake(String name) {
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
    'no pinned snake_case for "$name": the published catalog gained a name this '
    'table has not been updated for',
  );
}
