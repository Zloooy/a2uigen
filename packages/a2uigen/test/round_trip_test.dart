/// Round-trip guarantee (0.4.0, S3.4): prove D1 by pushing catalog JSON
/// documents through the REVERSE pipeline and back out through the forward one.
///
/// The loop every document here goes through is the pair of commands a host
/// runs, wired as library calls:
///
/// ```text
///   catalog JSON document
///     -> propsFromSchema          (schema_to_props/props_from_schema.dart:
///        loadCatalogDocument + PropsClassEmitter; the props/args/definition
///        surface it writes is the host's starting point)
///     -> host completion          (_completeProject: the three things the
///        emitted surface cannot compile without — see "What completion does")
///     -> <file>.a2ui.g.dart       (PropsGenerator.generateLibrary, the exact
///        string the build_runner PartBuilder wraps, written beside each host
///        file — the substitution part_golden_test.dart makes for the example)
///     -> generateCatalogJson      (catalog_json_export.dart)
///     -> catalog JSON document
/// ```
///
/// and the two documents must be equal under **D2 canonical equality**
/// ([catalogJsonEquals]: object keys sorted recursively, `allOf` compared as an
/// unordered set of canonical members, numbers compared by value).
///
/// ## The corpus
///
/// * the two published basic catalogs, vendored byte-exact under
///   `test/fixtures/catalogs/` (Apache-2.0, see the `NOTICE` beside them);
/// * the shapes the step names: `allOf` mixins in both member orders,
///   `unevaluatedProperties`, an unknown top-level key carried in catalog
///   `traits`, a local `$defs` entry, and a function beside an exact
///   `instructions` text;
/// * one exotic-shape document whose every property has a shape no shipped
///   codec covers — map with `additionalProperties`, tuple with `prefixItems`,
///   `oneOf` of two concrete types — which must round trip with those fields
///   kept as `Object?` and their authored wire verbatim (D23).
///
/// The synthetic documents are authored in the pipeline's OWN forward dialect —
/// the shape `test/goldens/catalogs/table_catalog.json` shows the export writes:
/// every component carries the shared `weight` property as the assembler writes
/// it and the document carries the matching `Weight` definition, every document
/// carries the `anyComponent` / `anyFunction` unions in the exact spelling
/// `a2ui_core`'s `Catalog._buildDocument` produces, and no document declares an
/// `$id` the export would have to invent. A difference can therefore only ever
/// be a shape the loop loses, never an authoring mistake.
///
/// ## What completion does, and why it is not cheating
///
/// `PropsClassEmitter` writes three files per unit that do not compile on their
/// own, and the step's own finding is *how much* a host has to add. Completion
/// is deliberately limited to the minimum, and every piece of it is pinned by a
/// test in the "the emitted surface needs host completion" group:
///
///  1. the emitted `*_props.dart` / `*_args.dart` files carry no `import` and no
///     `part` directive, so `@A2uiGenProps` / `A2uiRawCodec` / `_$TextProps` are
///     unresolved. Completion merges each props/args file into its scaffold
///     library and prepends the imports and the `part`.
///  2. **Step 3 update**: The emitter now writes complete scaffolds with correct
///     base class names (`extends \$TextComponent`, not `extends _$TextComponent`)
///     and real build/call method signatures with named parameters instead of
///     TODO placeholders. Host completion still merges files and adds imports,
///     but no longer needs to write the build/call bodies or rename bases.
///  3. `package:a2ui_flutter` cannot be analyzed by this harness (its
///     `package:flutter/widgets.dart` reaches `dart:ui`, which the bundled
///     standalone Dart SDK does not contribute — recorded in
///     `support/analyzer_harness.dart`), so the generated decoders'
///     `ComponentProps` / `BuildContext` / `Widget` names get plain shells,
///     exactly as `catalog_export_fixture.dart`'s `kExportSdkShells` does.
///
/// The emitted TEXT used to need two more repairs — `_escape` did not escape
/// `$`, and `_emitField` wrote props parameters without `final` — but both
/// emitter defects are fixed: `_escape` now emits `\$` and `_emitField` writes
/// the `final` keyword `prop_classifier.dart::isPlainPropertyParameter`
/// requires. The completion therefore changes no emitted text at all: it only
/// merges, imports, and completes the scaffold bodies. The two fixed defects
/// are pinned as FIXED properties in the "the emitted surface compiles as
/// written" group (the emission is valid, readable Dart as it stands), and the
/// harness carries no repair functions for them.
///
/// ## Expected failures are named, never hidden
///
/// A shape the loop does not carry through is an explicit gap
/// ([ExpectedGap], [kGapsByDocument]) with the reason it cannot.
/// [expectCleanRoundTrip] fails on ANY difference no declared gap covers, and
/// also fails when a declared gap does not reproduce — so closing a gap turns
/// into a test failure that says to delete the entry. Nothing here is skipped
/// and no assertion is loosened to let a gap pass.
///
/// Run:
/// ```
/// cd packages/a2uigen && fvm dart test test/round_trip_test.dart
/// ```
@Timeout(Duration(minutes: 12))
library;

import 'dart:convert';
import 'dart:io' as io;

import 'package:a2uigen/src/catalog_json_export.dart';
import 'package:a2uigen/src/props_generator.dart';
import 'package:a2uigen/src/schema_to_props/catalog_loader.dart';
import 'package:a2uigen/src/schema_to_props/props_class_emitter.dart';
import 'package:a2uigen/src/schema_to_props/props_from_schema.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:test/test.dart';
import 'package:path/path.dart' as p;

import 'support/analyzer_harness.dart';

// =============================================================================
// The vendored published catalogs
// =============================================================================

/// The directory the two published catalogs are vendored in, relative to the
/// package root (the `dart test` cwd).
const String kFixtureCatalogs = 'test/fixtures/catalogs';

/// The upstream checkout the vendored copies were CREATED from, relative to
/// the package root. Only the optional byte-exact verification reads it; the
/// committed fixtures in [kFixtureCatalogs] are what every suite consumes, so
/// the suite is self-contained without the checkout.
const String kA2uiCheckout = '../../a2ui';

/// One vendored catalog: the fixture file and the upstream file it must be a
/// byte-exact copy of.
class VendoredCatalog {
  /// Creates a vendored-catalog entry.
  const VendoredCatalog({
    required this.name,
    required this.gapKey,
    required this.fixture,
    required this.upstream,
  });

  /// Human-readable name, used in test names.
  final String name;

  /// The [kGapsByDocument] key listing this document's gaps.
  final String gapKey;

  /// The vendored file, relative to the package root.
  final String fixture;

  /// The upstream file, relative to the package root.
  final String upstream;

  /// The command that (re)creates [fixture] from [upstream].
  String get copyCommand =>
      'cp ${p.relative(upstream, from: kFixtureCatalogs)} '
      '${p.basename(fixture)}';
}

/// The label of the published v1.0 basic catalog.
const String kBasicV1Label = 'basic v1';

/// The label of the published v0.9 basic catalog.
const String kBasicV09Label = 'basic v0.9';

/// The two published basic catalogs the round trip must hold for.
const List<VendoredCatalog> kVendoredCatalogs = <VendoredCatalog>[
  VendoredCatalog(
    name: kBasicV1Label,
    gapKey: 'basic_v1',
    fixture: '$kFixtureCatalogs/basic_v1_catalog.json',
    upstream: '$kA2uiCheckout/catalogs/basic/v1/catalog.json',
  ),
  VendoredCatalog(
    name: kBasicV09Label,
    gapKey: 'basic_v0_9',
    fixture: '$kFixtureCatalogs/basic_v0_9_catalog.json',
    upstream: '$kA2uiCheckout/catalogs/basic/v0_9/catalog.json',
  ),
];

/// The path of [entry]'s vendored copy, which is the committed fixture itself.
///
/// The fixtures in [kFixtureCatalogs] are byte-exact copies of the published
/// documents (verified against the upstream checkout when it is present, and
/// recreated by `test/fixtures/catalogs/vendor.dart`); they are committed with
/// the package, so the suite is self-contained without the `a2ui/` checkout.
///
/// Throws a [StateError] when the committed fixture is missing: the published
/// documents cannot be invented by this suite, and the checkout is not
/// required to supply them.
String vendoredPath(VendoredCatalog entry) {
  final io.File fixture = io.File(entry.fixture);
  if (fixture.existsSync()) return fixture.path;
  throw StateError(
    'the vendored fixture "${entry.fixture}" is missing; the published-catalog '
    'round trips need the committed fixtures in $kFixtureCatalogs '
    '(see $kFixtureCatalogs/NOTICE and test/fixtures/catalogs/vendor.dart)',
  );
}

// =============================================================================
// Authoring documents in the pipeline's forward dialect
// =============================================================================

/// The catalog id of a synthetic document; the segment before `catalog.json` is
/// the base name the emitted definition file derives from (D24).
String syntheticId(String base) =>
    'https://example.com/catalogs/$base/catalog.json';

/// The document's round-trip label: the catalog-id segment before
/// `catalog.json`, which is also the key [kGapsByDocument] lists gaps under.
String baseOf(Map<String, Object?> document) {
  final List<String> segments = Uri.parse(document['catalogId']! as String)
      .pathSegments
      .where((String s) => s.isNotEmpty)
      .toList();
  if (segments.length >= 2) return segments[segments.length - 2];
  return segments.isEmpty ? 'catalog' : segments.first;
}

/// The JSON-Schema dialect the export writes as `$schema`.
const String kSchemaDialect = 'https://json-schema.org/draft/2020-12/schema';

/// The published `Weight` catalog definition, spelled exactly as
/// `schema_assembler.dart`'s `_weightDefinition` writes it.
const Map<String, Object?> kWeightDef = <String, Object?>{
  'type': 'number',
  'description':
      "The relative weight of this component within a Row or Column. This is "
      "similar to the CSS 'flex-grow' property. Note: this may ONLY be set "
      "when the component is a direct descendant of a Row or Column.",
};

/// The shared `weight` property, spelled the way `a2ui_core`'s
/// `Catalog._unbundleMarkers` writes it back out: the assembler emits the
/// `catalogDefRef` marker with a `description` equal to the `Weight`
/// definition's, and unbundling keeps only the `$ref` (the annotation keyword
/// is dropped because it matches the target definition).
const Map<String, Object?> kWeightProperty = <String, Object?>{
  r'$ref': r'#/$defs/Weight',
};

/// The `$defs` a synthetic document must carry: the `Weight` definition plus
/// the `anyComponent` / `anyFunction` unions `Catalog.toJson` computes from the
/// catalog's components and functions, in their exact spelling (`anyComponent`
/// carries the `component` discriminator, an empty union is `{"not": {}}`).
Map<String, Object?> syntheticDefs({
  Map<String, Object?> extra = const <String, Object?>{},
  List<String> components = const <String>[],
  List<String> functions = const <String>[],
}) {
  return <String, Object?>{
    'Weight': kWeightDef,
    ...extra,
    'anyComponent': components.isEmpty
        ? <String, Object?>{'not': <String, Object?>{}}
        : <String, Object?>{
            'oneOf': <Object?>[
              for (final String name in components)
                <String, Object?>{r'$ref': '#/components/$name'},
            ],
            'discriminator': <String, Object?>{'propertyName': 'component'},
          },
    'anyFunction': functions.isEmpty
        ? <String, Object?>{'not': <String, Object?>{}}
        : <String, Object?>{
            'oneOf': <Object?>[
              for (final String name in functions)
                <String, Object?>{r'$ref': '#/functions/$name'},
            ],
          },
  };
}

/// The document skeleton, in the key set and spelling `generateCatalogJson`
/// writes (no `$id`: a catalog built in code declares no `$id`).
Map<String, Object?> syntheticDocument({
  required String base,
  required Map<String, Object?> components,
  Map<String, Object?> functions = const <String, Object?>{},
  Map<String, Object?> extraDefs = const <String, Object?>{},
  String instructions = 'Use the components as documented.',
  Map<String, Object?> extra = const <String, Object?>{},
}) {
  return <String, Object?>{
    r'$schema': kSchemaDialect,
    'protocolVersion': '1.0',
    'catalogId': syntheticId(base),
    'title': 'Round-trip: $base',
    'description': 'Synthetic document for the S3.4 round-trip guarantee.',
    'instructions': instructions,
    'components': components,
    'functions': functions,
    r'$defs': syntheticDefs(
      extra: extraDefs,
      components: components.keys.toList(),
      functions: functions.keys.toList(),
    ),
    ...extra,
  };
}

/// A property schema spelled as the published catalogs spell a common type: a
/// `common_types.json` reference beside its `description`. That map is never
/// equal to one of the emitter's shipped-codec schemas, so the field takes the
/// D23 `A2uiExactCodec` route and its authored wire is kept verbatim.
Map<String, Object?> commonTypeProp(String commonType, String description) {
  return <String, Object?>{
    r'$ref': 'common_types.json#/\$defs/$commonType',
    'description': description,
  };
}

/// The `properties` map of a component in the forward dialect: `component`
/// first, the authored [properties], `weight` last.
Map<String, Object?> componentProperties(
  String name,
  Map<String, Object?> properties,
) {
  return <String, Object?>{
    'component': <String, Object?>{'const': name},
    ...properties,
    'weight': kWeightProperty,
  };
}

/// A component schema with its fields inline (no `allOf`).
Map<String, Object?> plainComponent({
  required String name,
  required String description,
  required Map<String, Object?> properties,
  required List<String> required,
  Map<String, Object?> extra = const <String, Object?>{},
}) {
  return <String, Object?>{
    'type': 'object',
    'description': description,
    'properties': componentProperties(name, properties),
    'required': <Object?>['component', ...required],
    ...extra,
  };
}

/// The `allOf` member that carries the fields (the D17 "member with
/// properties") that `PropsClassEmitter._splitAllOf` looks for.
Map<String, Object?> fieldsMember(
  String name,
  Map<String, Object?> properties,
  List<String> required,
) {
  return <String, Object?>{
    'type': 'object',
    'properties': componentProperties(name, properties),
    'required': <Object?>['component', ...required],
  };
}

/// A component schema in the D17 mixin form: `description` beside `allOf`,
/// the mixins and then the fields member.
Map<String, Object?> allOfComponent({
  required String name,
  required String description,
  required List<Object?> members,
  required Map<String, Object?> properties,
  required List<String> required,
  Map<String, Object?> extra = const <String, Object?>{},
}) {
  return <String, Object?>{
    'description': description,
    'allOf': <Object?>[...members, fieldsMember(name, properties, required)],
    ...extra,
  };
}

/// The `ComponentCommon` mixin ref, the shape the published catalogs use.
const Map<String, Object?> kComponentCommonMember = <String, Object?>{
  r'$ref': r'common_types.json#/$defs/ComponentCommon',
};

/// The `Checkable` mixin ref.
const Map<String, Object?> kCheckableMember = <String, Object?>{
  r'$ref': r'common_types.json#/$defs/Checkable',
};

/// A function definition in the v1.0 shape `Catalog._functionDocument` writes:
/// `type`, optional `description`, `returnType`, then `properties` holding the
/// `@call` discriminator and the args object (which the assembler always
/// closes with `unevaluatedProperties: false`).
Map<String, Object?> functionDefinition({
  required String name,
  required String returnType,
  String? description,
  required Map<String, Object?> argProperties,
  required List<String> requiredArgs,
  bool requiresUserActivation = false,
  List<Object?>? argsAnyOf,
  Map<String, Object?>? optionalArgs,
}) {
  return <String, Object?>{
    'type': 'object',
    'description': ?description,
    'returnType': returnType,
    if (requiresUserActivation) 'requiresUserActivation': true,
    'properties': <String, Object?>{
      '@call': <String, Object?>{'const': name},
      'args': <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          ...argProperties,
          // An optional argument declared LAST: the emitter walks `properties`
          // for its parameter order, so this is what makes the authored
          // `required` order come back permuted (gap args-required-order).
          ...?optionalArgs,
        },
        'required': <Object?>[...requiredArgs],
        'unevaluatedProperties': false,
        'anyOf': ?argsAnyOf,
      },
    },
    'required': <Object?>['@call', 'args'],
  };
}

// -----------------------------------------------------------------------------
// The five shapes the step names, plus the exotic document
// -----------------------------------------------------------------------------

/// (1) `allOf` mixins in **both member orders**: `Gauge` lists `ComponentCommon`
/// first, `Meter` lists it last. D2 compares `allOf` as an unordered set, so the
/// authored order must not change the round trip.
Map<String, Object?> allOfOrderDocument() => syntheticDocument(
  base: 'all_of_order',
  components: <String, Object?>{
    'Gauge': allOfComponent(
      name: 'Gauge',
      description: 'Shows a value on a scale.',
      members: <Object?>[kComponentCommonMember, kCheckableMember],
      properties: <String, Object?>{
        'value': commonTypeProp('DynamicNumber', 'The value to show.'),
      },
      required: <String>['value'],
    ),
    'Meter': allOfComponent(
      name: 'Meter',
      description: 'Shows a fill level.',
      members: <Object?>[kCheckableMember, kComponentCommonMember],
      properties: <String, Object?>{
        'level': commonTypeProp('DynamicNumber', 'The fill level, 0 to 1.'),
      },
      required: <String>['level'],
    ),
  },
);

/// (2) `unevaluatedProperties` on the component schema, in both placements:
/// `Strict` composes mixins through `allOf`, `Loose` has no `allOf`. The emitter
/// writes the keyword into `@A2uiGenProps(traits:)` either way, and nothing reads
/// that argument back, so BOTH placements lose it — declared gap
/// [kGapPropsTraitsNotRead]. The two placements are kept because they fail for
/// different reasons inside the split (see the group "unevaluatedProperties").
Map<String, Object?> unevaluatedPropertiesDocument() => syntheticDocument(
  base: 'unevaluated',
  components: <String, Object?>{
    'Strict': allOfComponent(
      name: 'Strict',
      description: 'Accepts no unlisted properties.',
      members: <Object?>[kComponentCommonMember],
      properties: <String, Object?>{
        'label': commonTypeProp('DynamicString', 'The label to show.'),
      },
      required: <String>['label'],
      extra: const <String, Object?>{'unevaluatedProperties': false},
    ),
    'Loose': plainComponent(
      name: 'Loose',
      description: 'Accepts no unlisted properties, without mixins.',
      properties: <String, Object?>{
        'caption': commonTypeProp('DynamicString', 'The caption to show.'),
      },
      required: <String>['caption'],
      extra: const <String, Object?>{'unevaluatedProperties': false},
    ),
  },
);

/// The unknown top-level key's name and value.
///
/// The key deliberately starts with `x-`: `a2ui_cli`'s `lintCatalog` (run by
/// `loadCatalogDocument`) refuses a document whose root carries any other
/// unknown key — "Unexpected top-level property" — so an `x-`-prefixed key is
/// the only unknown key that can enter the loop from a document at all. The
/// lint rule itself is pinned by "an unknown root key the lint refuses never
/// enters the loop".
const String kUnknownKey = 'x-a2uigen-round-trip';

/// The unknown top-level key's value.
const Map<String, Object?> kUnknownValue = <String, Object?>{
  'provenance': 's3.4',
};

/// (3) An **unknown top-level key** carried in catalog `traits`.
///
/// Two findings, both pinned by the group "an unknown top-level catalog key":
/// `loadCatalogDocument`'s lint gate refuses ANY root key outside its allow
/// list (`a2ui_cli`'s `catalog_lint.dart::_v1AllowedRootKeys`, no `x-`
/// exemption), so the shape cannot enter the loop from a document at all; and
/// the EMITTED definition file declares no `traits:` for it, so even once a host
/// completes the definition by hand the reverse pipeline has no route that
/// carries one ([traitsRouteDocument] is that case).
Map<String, Object?> unknownTopLevelKeyDocument() => syntheticDocument(
  base: 'unknown_key',
  components: _tagComponents(),
  extra: const <String, Object?>{kUnknownKey: kUnknownValue},
);

/// The same document WITHOUT the unknown root key, so it loads: its only route
/// for the key is a catalog trait the host declares on the definition.
Map<String, Object?> traitsRouteDocument() =>
    syntheticDocument(base: 'traits_route', components: _tagComponents());

/// The single `Tag` component the unknown-key cases are built around.
Map<String, Object?> _tagComponents() => <String, Object?>{
  'Tag': plainComponent(
    name: 'Tag',
    description: 'A small label.',
    properties: <String, Object?>{
      'text': commonTypeProp('DynamicString', 'The text of the tag.'),
    },
    required: <String>['text'],
  ),
};

/// The name of case (4)'s local definition.
const String kLocalDefName = 'LedgerRows';

/// (4) A **local `$defs` entry**: `rows` is a bare `$ref` into the document's
/// own `$defs`, so the definition must survive the loop in place and keep its
/// pointer.
Map<String, Object?> localDefsDocument() => syntheticDocument(
  base: 'local_defs',
  extraDefs: <String, Object?>{
    kLocalDefName: <String, Object?>{
      'type': 'array',
      'description': 'The rows of the ledger.',
      'items': <String, Object?>{
        'type': 'object',
        'description': 'One row of the ledger.',
        'properties': <String, Object?>{
          'label': commonTypeProp('DynamicString', 'The row label.'),
          'amount': commonTypeProp('DynamicNumber', 'The row amount.'),
        },
        'required': <Object?>['label'],
      },
    },
  },
  components: <String, Object?>{
    'Ledger': allOfComponent(
      name: 'Ledger',
      description: 'A list of label/amount rows.',
      members: <Object?>[kComponentCommonMember],
      properties: <String, Object?>{
        'rows': <String, Object?>{
          r'$ref': '#/\$defs/$kLocalDefName',
          'description': 'The rows of the ledger.',
        },
      },
      required: <String>['rows'],
    ),
  },
);

/// The exact instructions text of case (5).
const String kExactInstructions = 'Emit exactly one Panel and call greet once.';

/// (5) A **function next to an exact `instructions` text**.
///
/// The function is authored with the shapes the published documents use too — a
/// `required` list that is not in property order, and an args-level `anyOf` — so
/// the document exercises the same argument-schema losses the vendored catalogs
/// do, on a shape small enough to name in a test.
Map<String, Object?> functionWithInstructionsDocument() => syntheticDocument(
  base: 'function_instructions',
  instructions: kExactInstructions,
  components: <String, Object?>{
    'Panel': plainComponent(
      name: 'Panel',
      description: 'A titled panel.',
      properties: <String, Object?>{
        'title': commonTypeProp('DynamicString', 'The heading.'),
      },
      required: <String>['title'],
    ),
  },
  functions: <String, Object?>{
    'greet': functionDefinition(
      name: 'greet',
      returnType: 'string',
      description: 'Greets someone.',
      requiresUserActivation: true,
      argProperties: const <String, Object?>{
        'salutation': <String, Object?>{
          r'$ref': r'common_types.json#/$defs/DynamicString',
          'description': 'How to greet them.',
        },
        'name': <String, Object?>{
          r'$ref': r'common_types.json#/$defs/DynamicString',
          'description': 'Who to greet.',
        },
      },
      // Authored last in `properties` but first in `required`.
      requiredArgs: const <String>['name', 'salutation'],
      optionalArgs: const <String, Object?>{
        'exclaim': <String, Object?>{
          'type': 'boolean',
          'description': 'Whether to end with an exclamation mark.',
        },
      },
      argsAnyOf: const <Object?>[
        <String, Object?>{
          'required': <Object?>['name'],
        },
        <String, Object?>{
          'required': <Object?>['salutation'],
        },
      ],
    ),
  },
);

/// The exotic document's fields, and the shape each one is. Every one of these
/// is outside what a shipped codec covers, so D23 must keep the field as
/// `Object?` with its authored wire verbatim.
const Map<String, String> kExoticFields = <String, String>{
  'metadata': 'map with additionalProperties',
  'pair': 'tuple with prefixItems',
  'choice': 'oneOf of two concrete types',
};

/// The exotic-shape document.
Map<String, Object?> exoticDocument() => syntheticDocument(
  base: 'exotic',
  components: <String, Object?>{
    'Exotic': plainComponent(
      name: 'Exotic',
      description: 'Carries only shapes no shipped codec covers.',
      properties: const <String, Object?>{
        'metadata': <String, Object?>{
          'description': 'Free-form keyed values.',
          'type': 'object',
          'additionalProperties': <String, Object?>{'type': 'string'},
        },
        'pair': <String, Object?>{
          'description': 'A fixed two-element tuple.',
          'type': 'array',
          'prefixItems': <Object?>[
            <String, Object?>{'type': 'string'},
            <String, Object?>{'type': 'number'},
          ],
          'minItems': 2,
          'maxItems': 2,
        },
        'choice': <String, Object?>{
          'description': 'Either a count or a label.',
          'oneOf': <Object?>[
            <String, Object?>{'type': 'integer'},
            <String, Object?>{'type': 'string'},
          ],
        },
      },
      required: <String>['metadata'],
    ),
  },
);

/// Every synthetic document, keyed by its label, in the order the step lists the
/// shapes.
final Map<String, Map<String, Object?> Function()> kDocuments =
    <String, Map<String, Object?> Function()>{
      'all_of_order': allOfOrderDocument,
      'unevaluated': unevaluatedPropertiesDocument,
      'traits_route': traitsRouteDocument,
      'local_defs': localDefsDocument,
      'function_instructions': functionWithInstructionsDocument,
      'exotic': exoticDocument,
    };

/// The corpus documents that cannot reach the export at all, each with the
/// reason. A document that stops belonging here must have its entry deleted, so
/// its D2 comparison runs.
///
/// `unknown_key` is the one case: `loadCatalogDocument`'s lint gate refuses an
/// unknown root key, so the loop never starts (pinned by the group "an unknown
/// top-level catalog key").
final Map<String, String> kDocumentsBlockedAtLoading = <String, String>{
  'unknown_key':
      'lintCatalog (a2ui_cli catalog_lint.dart::_v1AllowedRootKeys) refuses any '
      'root key outside its allow list, so an unknown top-level key cannot '
      'enter the loop from a document',
};

// =============================================================================
// The expected-failure registry (this step's finding)
// =============================================================================

/// One shape the reverse → forward loop does **not** carry through unchanged,
/// with the reason it cannot, matched against the concrete difference line
/// [documentDifferences] reports.
class ExpectedGap {
  /// Creates a named gap. [pointer] matches a [documentDifferences] line.
  const ExpectedGap({
    required this.id,
    required this.pointer,
    required this.reason,
  });

  /// Stable identifier, named in the test report.
  final String id;

  /// The pattern a difference line must match for this gap to cover it.
  final RegExp pointer;

  /// Why the loop loses the shape, naming the file and function at fault.
  final String reason;
}

/// Gaps every document in the corpus hits, because no emitted file carries the
/// shape at all.
///
/// [kGapComponentDescriptionDropped] is deliberately NOT here: the published
/// v0.9 document nests each component's `description` inside its `allOf` member,
/// so that whole subtree collapses into one `props-traits-not-read` line and the
/// description never gets a difference line of its own. Declaring it there would
/// be a gap that cannot fire.
final List<ExpectedGap> kGlobalGaps = <ExpectedGap>[kGapInstructionsAssembled];

/// The export never writes the input document's `instructions` text: it writes
/// what `assembleCatalogInstructions` built from the registered contracts, and
/// the emitted definition declares no `preamble:` for it to start from.
final ExpectedGap kGapInstructionsAssembled = ExpectedGap(
  id: 'instructions-assembled',
  pointer: RegExp(r'^/instructions:'),
  reason:
      'catalog_resolver.dart:274 always replaces @A2uiGenCatalog.instructions '
      'with assembleCatalogInstructions\'s text (preamble, the "Protocol:" '
      'fragment, then the Component:/Function: blocks), and '
      'props_class_emitter.dart::_catalogDefinitionFile emits no '
      'instructions:/preamble: at all, so the authored text is not even the '
      'preamble of the exported string.',
);

/// A component's `description` is lost: the props file keeps it as a Dart doc
/// comment, which no reader reads, and the scaffold carries no `description:`.
final ExpectedGap kGapComponentDescriptionDropped = ExpectedGap(
  id: 'component-description-dropped',
  pointer: RegExp(r'^/components/[^/]+/(allOf/\d+/)?description:'),
  reason:
      'props_class_emitter.dart::_componentScaffold emits '
      '@A2uiGenComponent(\'<Name>\') and nothing else — no description:, '
      'allowedChildren:, allowedParents: or allowAnyChild:. The authored '
      'description survives only as the props class\'s Dart doc comment '
      '(_emitComponentFile line 211), which PropsReader does not read, so '
      'SchemaAssembler._emitComponent writes no description key.',
);

/// A function's `description` is lost for the same reason.
final ExpectedGap kGapFunctionDescriptionDropped = ExpectedGap(
  id: 'function-description-dropped',
  pointer: RegExp(r'^/functions/[^/]+/description:'),
  reason:
      'props_class_emitter.dart::_functionScaffold emits '
      '@A2uiGenFunction(\'<name>\') with no description: (and no '
      'allowedCallers: or requiresUserActivation:), so the authored function '
      'description has no route back out.',
);

/// The function's `returnType` survives only because completion spells `call`
/// from the input document: the scaffold declares no `returnType:`, so the
/// reader infers it from the Dart signature.
///
/// The pointer covers both dialects: a v1.0 document loses
/// `/functions/X/returnType` and the published v0.9 one loses
/// `/functions/X/properties/returnType/const` (its return type lives there).
final ExpectedGap kGapFunctionReturnTypeInferred = ExpectedGap(
  id: 'function-return-type-inferred',
  pointer: RegExp(
    r'^/functions/[^/]+/(returnType|properties/returnType(/const)?|'
    r'properties/args/returnType):',
  ),
  reason:
      'props_class_emitter.dart::_functionScaffold emits no returnType:, so '
      'PropsReader._readFunction takes the annotation\'s null declared value and '
      'infers the kind from the `call` method\'s Dart return type. The host '
      'completion has to supply that type from the input document, which means '
      'the loop does not carry the return type itself. A v0.9 document is worse '
      'off still: its return type is at properties.returnType.const, which the '
      'v1.0 reader does not look at, so a host that reads only the v1.0 key '
      'writes a `void` call and every function of the published v0.9 catalog '
      'comes back as properties.returnType.const: void.',
);

/// The unknown top-level catalog key is lost: the emitted definition declares no
/// `traits:` for it.
///
/// The gap is observed on `traits_route`, the same document without the key: a
/// document that CARRIES it cannot load at all (the lint gate refuses an unknown
/// root key, pinned by "the lint refuses the unknown root key"), so the emitted
/// definition is inspected on a document that does load and the key is injected
/// through the definition's `traits:` instead.
final ExpectedGap kGapCatalogTraitsNotEmitted = ExpectedGap(
  id: 'catalog-traits-not-emitted',
  pointer: RegExp('^/${RegExp.escape(kUnknownKey)}:'),
  reason:
      'props_class_emitter.dart::_catalogDefinitionFile emits id / title / '
      'description / protocolVersion / components / functions and no traits:. '
      'The export side is ready — catalog_json_export.dart::_readCatalogTraits '
      '+ _mergeTraits fold every trait key into the assembled document, and '
      'a2ui_core writes _otherFields back at the top level — so the gap is '
      'only that the generated definition never declares them. (Pinned as '
      'working by "the catalog traits route carries an unknown top-level key", '
      'which adds traits: to the emitted definition by hand.)',
);

/// A component-level keyword (e.g. unevaluatedProperties) is lost when there is
/// no allOf split to carry traits.
final ExpectedGap kGapComponentKeywordDropped = ExpectedGap(
  id: 'component-keyword-dropped',
  pointer: RegExp(
    r'^/components/[^/]+/(unevaluatedProperties|additionalProperties):',
  ),
  reason:
      'props_class_emitter.dart: _traitsForSplit only emits traits for an allOf '
      'split, so a non-allOf component keyword is not carried into the annotation.',
);

/// D17: weight lands inside the emitted allOf member rather than at top level.
final ExpectedGap kGapAllOfMemberWeightAdded = ExpectedGap(
  id: 'allof-member-weight-added',
  pointer: RegExp(r'^/components/[^/]+/allOf/\d+/properties/weight:'),
  reason:
      'schema_assembler.dart: when emitting D17 allOf form the component weight '
      'property is placed inside the field-bearing allOf member.',
);

/// D17: when traits carry allOf, the assembler omits top-level `type`.
final ExpectedGap kGapComponentTypeDropped = ExpectedGap(
  id: 'component-type-dropped',
  pointer: RegExp(r'^/components/[^/]+/type:'),
  reason:
      'schema_assembler.dart: _applyTraits emits the D17 allOf form (no top-level '
      'type/properties/required) when traits contain allOf. The authored '
      'component had type:object at top level, which is now omitted.',
);

/// Required order inside an allOf member differs (D2 treats required as ordered).
final ExpectedGap kGapAllOfMemberRequiredOrder = ExpectedGap(
  id: 'allof-member-required-order',
  pointer: RegExp(r'^/components/[^/]+/allOf/\d+/required/\d+:'),
  reason:
      'schema_assembler.dart: the field-bearing allOf member keeps the same '
      'required entries but in declaration/field order, not the authored order.',
);

/// The component-level schema shape `props_class_emitter.dart` writes into
/// `@A2uiGenProps(traits:)` never comes back: nothing reads that argument.
///
/// The observed loss is the whole D17 mixin split (`allOf`), the component
/// keywords (`unevaluatedProperties`, `additionalProperties`), and the structural
/// keys that get flattened in place of the split.
final ExpectedGap kGapPropsTraitsNotRead = ExpectedGap(
  id: 'props-traits-not-read',
  pointer: RegExp(
    r'^/components/[^/]+/(allOf|properties|required|type|'
    r'unevaluatedProperties|additionalProperties|anyOf|oneOf):',
  ),
  reason:
      'props_class_emitter.dart::_emitComponentFile DOES write the kept allOf '
      'members and the component keywords into '
      '@A2uiGenProps(traits: {...}) (_traitsForSplit, line 215), but the forward '
      'pipeline never reads it: props_model.dart::PropsModel declares no traits '
      'field (its members end at `codecs`, line ~360), annotation_reader.dart '
      'reads a `traits` constant only for the CODEC wrappers (lines 1264 and '
      '1293, for A2uiExactCodec / A2uiConstrainedCodec), and the only '
      '@A2uiGenProps class argument prop_classifier.dart::readClassAnyOf reads '
      'is anyOf. So catalog_json_export.dart:414 calls '
      'SchemaAssembler().emit(component) with traits: null and '
      'schema_assembler.dart::_applyTraits never runs its D17 allOf branch: '
      'every authored allOf comes back flattened into '
      'type/properties/required, and a component keyword such as '
      'unevaluatedProperties: false is dropped whether or not the component is '
      'allOf-composed (both the Strict and the Loose case). The assembler side '
      'is ready: hand it the traits and the same shape round-trips, which is '
      'what the emitted source shows it was given.',
);

/// A function's authored `required` ORDER is not the order the export writes.
final ExpectedGap kGapArgsRequiredOrder = ExpectedGap(
  id: 'args-required-order',
  pointer: RegExp(r'^/functions/[^/]+/properties/args/required/\d+:'),
  reason:
      'props_class_emitter.dart::_emitArgsFile walks the authored '
      '`properties` map for its parameter order and drops the authored '
      '`required` array order, and schema_assembler.dart writes `required` from '
      'the props model field order (the Dart parameter order it read back), so '
      'a document whose required list is not in property order comes back with '
      'the same members in a different order — which D2 does NOT treat as '
      'equal, because required is an ordered list, not an allOf set.',
);

/// The args-level `anyOf` constraint a published document authors is dropped.
final ExpectedGap kGapArgsAnyOfDropped = ExpectedGap(
  id: 'args-any-of-dropped',
  pointer: RegExp(r'^/functions/[^/]+/properties/args/anyOf:'),
  reason:
      'props_class_emitter.dart::_emitArgsFile emits '
      '@A2uiGenProps(<members>) with no anyOf:, although the forward pipeline '
      'can read one (prop_classifier.dart::readClassAnyOf, and '
      'annotation_reader.dart:500 rejects anyOf on a FIELD precisely because it '
      '"belongs on the args class @A2uiGenProps(anyOf: ...)"). The authored '
      'args anyOf therefore has no carrier and SchemaAssembler writes none.',
);

/// A function's `requiresUserActivation` (and `allowedCallers`) is dropped.
final ExpectedGap kGapFunctionActivationDropped = ExpectedGap(
  id: 'function-activation-dropped',
  pointer: RegExp(
    r'^/functions/[^/]+/(requiresUserActivation|allowedCallers):',
  ),
  reason:
      'props_class_emitter.dart::_functionScaffold emits '
      '@A2uiGenFunction(\'<name>\') with no requiresUserActivation: and no '
      'allowedCallers:, so a function the document declares as needing user '
      'activation comes back without the key.',
);

/// A `$defs` entry the document authors (other than the pipeline's own unions)
/// has no route back out.
final ExpectedGap kGapCatalogDefsNotCarried = ExpectedGap(
  id: 'catalog-defs-not-carried',
  pointer: RegExp('^/\\\$defs/(?!any(Component|Function)\\b)'),
  reason:
      'the only catalog definitions the forward pipeline records are the ones '
      'schema_assembler.dart writes itself (the Weight def, and the '
      'FunctionCall_* unions); a definition the document authored is not a '
      'props class, so nothing carries it, and '
      'catalog_json_export.dart::_mergeTraits folds only what a @A2uiGenCatalog '
      '(traits: \x24defs: ...) declares — which '
      'props_class_emitter.dart::_catalogDefinitionFile never writes (gap '
      'catalog-traits-not-emitted). The published v0.9 document\x27s \x24defs '
      'entries (CatalogComponentCommon, theme) are dropped and the export adds '
      'its own Weight definition in their place.',
);

/// A local `$defs` entry a component property points at is dropped, leaving the
/// pointer dangling.
final ExpectedGap kGapLocalDefInlined = ExpectedGap(
  id: 'local-def-inlined',
  pointer: RegExp('^/\\\$defs/$kLocalDefName:'),
  reason:
      'the property KEEPS its authored pointer (the emitted codec carries the '
      'authored schema verbatim, so the export writes '
      '\x24ref: #/\x24defs/$kLocalDefName again), but the definition it '
      'points at has no route back: SchemaAssembler records a catalog '
      'definition only for the shapes it emits itself (kWeightDefName and the '
      'FunctionCall_* unions), and a property authored as a bare pointer into '
      'the document\x27s own \x24defs is classified by CatalogAnalyzer as an '
      'object model, which PropsClassEmitter turns into a nested @A2uiGenProps '
      'class whose schema schema_assembler.dart re-emits INLINE. The exported '
      'document therefore contains a dangling \x24ref.',
);

/// The published documents declare an `$id` the export does not write.
final ExpectedGap kGapIdNotWritten = ExpectedGap(
  id: 'dollar-id-not-written',
  pointer: RegExp(r'^/\$id:'),
  reason:
      'catalog_json_export.dart::_buildDocument constructs a core.Catalog in '
      'code, which declares no schema \x24id (only Catalog.fromJson records '
      'one), so a published catalog\x27s \x24id — which equals its catalogId — '
      'is dropped on export.',
);

/// A catalog with no functions loses the `functions` key entirely.
final ExpectedGap kGapEmptyFunctionsDropped = ExpectedGap(
  id: 'empty-functions-dropped',
  pointer: RegExp(r'^/functions:'),
  reason:
      'catalog_json_export.dart::_buildDocument hands core.Catalog an empty '
      'functions map, and a2ui_core\'s Catalog.toJson omits the key when there '
      'are none (it is only written for a catalog that has functions or targets '
      'v1.0 or later with functions), so a document that declares "functions": '
      '{} comes back without it. The empty union \x24defs.anyFunction is '
      'unaffected.',
);

/// A v0.9 document declares no `protocolVersion` and the export answers with one.
///
/// The emitter hard-codes the fallback
/// `protocolVersion: '${catalog.protocolVersion?.name ?? 'v0_9'}'`
/// (`props_class_emitter.dart::_catalogDefinitionFile`), and the `name` of the
/// `core.A2uiProtocolVersion` enum member is the dotted wire form, so the
/// generated definition declares `protocolVersion: '0.9'` — which
/// `catalog_json_export.dart::_buildDocument` then treats as a declared version
/// and writes into the document the input never carried.
final ExpectedGap kGapProtocolVersionInvented = ExpectedGap(
  id: 'protocol-version-invented',
  pointer: RegExp(r'^/protocolVersion:'),
  reason:
      'props_class_emitter.dart::_catalogDefinitionFile line 1035 emits '
      'protocolVersion: \'v0_9\' (the enum name is the wire string "0.9") for a '
      'document that declares no protocolVersion at all, so the export writes a '
      'key the input does not have.',
);

/// The args-level `additionalProperties` / `unevaluatedProperties` keyword is
/// moved, not lost.
///
/// The published v0.9 documents author `additionalProperties: false` on the args
/// schema; the assembler always writes `unevaluatedProperties: false` instead
/// (`schema_assembler.dart:143`), so the keyword changes identity.
final ExpectedGap kGapArgsKeywordSubstituted = ExpectedGap(
  id: 'args-keyword-substituted',
  pointer: RegExp(
    r'^/functions/[^/]+/properties/args/(additionalProperties|'
    r'unevaluatedProperties):',
  ),
  reason:
      'schema_assembler.dart:143 always writes unevaluatedProperties: false on '
      'the args schema and never carries the authored additionalProperties: '
      'false, so the document loses one keyword and gains the other. (The '
      'synthetic documents author unevaluatedProperties, which is why they do '
      'not hit it.)',
);

/// The gaps each document is expected to lose, on top of [kGlobalGaps]. An entry
/// the run does NOT reproduce fails the test (the gap closed, or the document
/// stopped exercising it); a difference no entry covers fails it too.
final Map<String, List<ExpectedGap>> kGapsByDocument =
    <String, List<ExpectedGap>>{
      'all_of_order': <ExpectedGap>[
        kGapComponentDescriptionDropped,
        kGapEmptyFunctionsDropped,
      ],
      'unevaluated': <ExpectedGap>[
        kGapComponentDescriptionDropped,
        kGapComponentKeywordDropped,
        kGapEmptyFunctionsDropped,
      ],
      'traits_route': <ExpectedGap>[
        kGapComponentDescriptionDropped,
        kGapEmptyFunctionsDropped,
      ],
      'local_defs': <ExpectedGap>[
        kGapComponentDescriptionDropped,
        kGapLocalDefInlined,
        kGapEmptyFunctionsDropped,
      ],
      'function_instructions': <ExpectedGap>[
        kGapComponentDescriptionDropped,
        kGapFunctionDescriptionDropped,
        kGapFunctionActivationDropped,
        kGapArgsRequiredOrder,
        kGapArgsAnyOfDropped,
      ],
      'exotic': <ExpectedGap>[
        kGapComponentDescriptionDropped,
        kGapEmptyFunctionsDropped,
      ],
      // Ordered narrowest-first: [expectCleanRoundTrip] credits the FIRST gap
      // whose pointer matches a difference line, and a declared gap that never
      // fires is itself a failure.
      'basic_v1': <ExpectedGap>[
        kGapIdNotWritten,
        kGapFunctionActivationDropped,
        kGapArgsRequiredOrder,
        kGapArgsAnyOfDropped,
        kGapFunctionDescriptionDropped,
        kGapComponentDescriptionDropped,
        kGapComponentTypeDropped,
        kGapAllOfMemberRequiredOrder,
        kGapFunctionReturnTypeInferred,
      ],
      // Observed inventory: no top-level returnType key and no
      // requiresUserActivation key anywhere in the published v0.9 document, so
      // those two gaps are not declared for it even though they are real.
      'basic_v0_9': <ExpectedGap>[
        kGapIdNotWritten,
        kGapProtocolVersionInvented,
        kGapArgsKeywordSubstituted,
        kGapArgsRequiredOrder,
        kGapArgsAnyOfDropped,
        kGapFunctionDescriptionDropped,
        kGapComponentDescriptionDropped,
        kGapComponentTypeDropped,
        kGapAllOfMemberWeightAdded,
        kGapAllOfMemberRequiredOrder,
        kGapCatalogDefsNotCarried,
      ],
    };

/// Gaps the D2 registry cannot carry, because the shape they are about never
/// reaches a difference line: they are pinned directly by a group instead.
final List<ExpectedGap> kGapsPinnedOutsideD2 = <ExpectedGap>[
  kGapCatalogTraitsNotEmitted,
];

/// Every gap the registry names, including the ones pinned outside D2.
List<ExpectedGap> get kAllNamedGaps => <ExpectedGap>[
  ...kGlobalGaps,
  ...kGapsPinnedOutsideD2,
  for (final List<ExpectedGap> list in kGapsByDocument.values) ...list,
];

/// Representative difference lines, one per shape the registry is about.
///
/// [documentDifferences] writes `pointer: input=<..> exported=<..>`, so a gap's
/// pattern has to match a line of exactly this shape for the gap to ever be
/// credited. These stand in for the real lines so the registry itself is
/// testable without running a round trip.
///
/// Authored as RAW strings: the pointers contain `$` (`$id`, `$defs`), which an
/// interpolated literal would try to evaluate.
const Map<String, String> kSamplePointers = <String, String>{
  'a component allOf': r'/components/Text/allOf: input=[{…}] exported=null',
  'a component type': r'/components/Text/type: input=object exported=object',
  'a component properties':
      r'/components/Text/properties: input=null exported={…}',
  'a component required': r'/components/Text/required: input=null exported=[…]',
  'a component keyword':
      r'/components/Text/unevaluatedProperties: '
      r'input=false exported=null',
  'a component description':
      r'/components/Text/description: input=A text. exported=null',
  'a component unknown keyword':
      r'/components/Text/deprecated: input=true exported=null',
  'a function description':
      r'/functions/openUrl/description: input=Opens a URL. exported=null',
  'a function return type':
      r'/functions/openUrl/returnType: input=null exported=void',
  'a v0.9 return type':
      r'/functions/and/properties/returnType/const: '
      r'input=boolean exported=void',
  'an args required entry':
      r''
      '/functions/formatDate/properties/args/required/0: input=format exported=value',
  'an allOf member required entry':
      r'/components/Slider/allOf/1/required/0: input=min exported=value',
  'an allOf member weight property': r'/components/Slider/allOf/1/properties/weight: input=null exported={"$ref":"#/$defs/Weight"}',
  'an args anyOf':
      r'/functions/numeric/properties/args/anyOf: input=[{…}] exported=null',
  'an args keyword':
      r'/functions/openUrl/properties/args/'
      r'additionalProperties: input=false exported=null',
  'a function activation':
      r''
      '/functions/openUrl/requiresUserActivation: input=true exported=null',
  'a local definition': r'/$defs/LedgerRows: input={…} exported=null',
  'a catalog definition': r'/$defs/theme: input={…} exported=null',
  'the unknown root key': r'/x-a2uigen-round-trip: input={…} exported=null',
  'the whole functions map': r'/functions: input={} exported=null',
  'the schema id': r'/$id: input=https://a2ui.org/… exported=null',
  'the protocol version': r'/protocolVersion: input=null exported=0.9',
  'the instructions':
      r'/instructions: input=Emit exactly one… exported=Protocol: …',
};

/// Every gap [label] declares: [kGlobalGaps] plus the document-specific list.
List<ExpectedGap> gapsFor(String label) => <ExpectedGap>[
  ...kGlobalGaps,
  ...?kGapsByDocument[label],
];

// =============================================================================
// The loop
// =============================================================================

/// The result of one round trip.
class RoundTrip {
  /// Creates a result.
  RoundTrip({
    required this.label,
    required this.input,
    required this.emission,
    required this.hostSources,
    required this.exported,
    required this.warnings,
    required this.coverage,
    required this.counters,
    this.blocked,
  });

  /// The round-trip label (the [kGapsByDocument] key).
  final String label;

  /// The input document, as the loop received it.
  final Map<String, Object?> input;

  /// What `propsFromSchema` emitted for this document.
  final CatalogEmission emission;

  /// The completed host sources written into the project, keyed by
  /// `lib/<name>.dart`.
  final Map<String, String> hostSources;

  /// What `generateCatalogJson` exported.
  final Map<String, Object?> exported;

  /// The exporter's warnings.
  final List<String> warnings;

  /// The D25 coverage lines the CLI printed.
  final List<String> coverage;

  /// The D25 counters parsed from [coverage] (`shipped codec: N, exact codec
  /// with typed inner: M, left as Object?: K`).
  final PropsCoverageReport counters;

  /// The recorded reason the export never ran for this document, or `null`.
  ///
  /// A [DocumentBlocked] is a PIPELINE finding (the emitted surface cannot be
  /// read back by a real host) or a loader rule (the document is rejected before
  /// the loop starts) — never a harness limitation. The stages that DID run are
  /// still recorded, so the reverse pipeline's own output stays judgeable.
  final DocumentBlocked? blocked;

  /// The completed host source of the file whose name ends with [suffix], or
  /// the [emission]'s source when completion did not run for it.
  ///
  /// Reads the pre-analyzer output only, so it works for a [blocked] run too.
  String hostFileEndingWith(String suffix) {
    for (final MapEntry<String, String> entry in hostSources.entries) {
      if (entry.key.endsWith(suffix)) return entry.value;
    }
    for (final MapEntry<String, String> entry in emission.files.entries) {
      if (entry.key.endsWith(suffix)) return entry.value;
    }
    throw StateError(
      'no host source ends with "$suffix"; the completion wrote '
      '${hostSources.keys.toList()}',
    );
  }

  /// Whether the export ran (so the D2 comparison and the gap registry apply).
  bool get isComplete => blocked == null;

  /// Fails the current test with the blocker's diagnosis when the document
  /// never reached the export. Every test that reads [exported] calls this
  /// first: a blocked document must fail loudly, never vacuously.
  void requireComplete() {
    final DocumentBlocked? blocker = blocked;
    if (blocker != null) {
      fail(blocker.toString());
    }
  }

  /// The [exported] document, or a failure that says so.
  ///
  /// A test that asserts on the export calls this instead of reading [exported]
  /// directly: reading it on a blocked run returns an empty map, and an empty
  /// map makes "the key is absent" assertions pass for the wrong reason.
  Map<String, Object?> get mustExport {
    requireComplete();
    return exported;
  }

  /// The emitted props/args file that declares component [name].
  String propsFileForComponent(String name) =>
      propsFile('${_snake(name)}_props.dart');

  /// The emitted source of file [name].
  String propsFile(String name) {
    final String? source = emission.files[name];
    if (source == null) {
      throw StateError(
        'the emission has no "$name"; it has '
        '${emission.files.keys.toList()}',
      );
    }
    return source;
  }

  /// The catalog definition source the loop wrote into the project.
  String get definitionSource {
    for (final MapEntry<String, String> entry in hostSources.entries) {
      if (entry.key.endsWith('_catalog_definition.dart')) return entry.value;
    }
    throw StateError(
      'the project has no catalog definition file; it has '
      '${hostSources.keys.toList()}',
    );
  }
}

final Map<String, Future<RoundTrip>> _runs = <String, Future<RoundTrip>>{};

/// The input document the corpus runs under [label]: one of the vendored
/// published catalogs, one of the synthetic [kDocuments], or one of the shapes
/// in [kDocumentsBlockedAtLoading].
Map<String, Object?> _corpusDocument(String label) {
  for (final VendoredCatalog entry in kVendoredCatalogs) {
    if (entry.gapKey == label) return _readJsonDocument(vendoredPath(entry));
  }
  final Map<String, Object?> Function()? build =
      kDocuments[label] ?? kBlockedLoadingDocuments[label];
  if (build == null) {
    throw StateError('"$label" is not in the corpus (${kDocuments.keys})');
  }
  return build();
}

/// The builders behind [kDocumentsBlockedAtLoading], kept out of [kDocuments] so
/// no test mistakes them for a shape the loop is expected to carry.
final Map<String, Map<String, Object?> Function()> kBlockedLoadingDocuments =
    <String, Map<String, Object?> Function()>{
      'unknown_key': unknownTopLevelKeyDocument,
    };

/// Runs [document] through the loop once, cached under [label], so a shape
/// asserted from several tests analyzes its project once.
Future<RoundTrip> roundTripFor(String label, Map<String, Object?> document) {
  return _runs.putIfAbsent(label, () => _runRoundTrip(label, document));
}

/// The two ways a document can be blocked, both of them findings about the
/// PIPELINE (never about the harness): the loader refuses the document, or the
/// props surface the reverse pipeline emits cannot be read back by a real host.
enum BlockedStage {
  /// `loadCatalogDocument` refused the document, so the loop never started.
  loading,
}

/// Recorded by [_runRoundTrip] when a document cannot reach the export.
///
/// A blocked run still records everything that DID happen (the emission, the
/// completed host sources, the D25 counters), so the reverse pipeline's output
/// stays judgeable and the D2 comparison fails loudly rather than vacuously.
class DocumentBlocked implements Exception {
  /// Creates the blocker.
  DocumentBlocked({
    required this.label,
    required this.stage,
    required this.diagnostic,
    required this.cause,
    required this.pointer,
  });

  /// The round-trip label.
  final String label;

  /// Which stage refused the document.
  final BlockedStage stage;

  /// The loader or generator diagnostic, verbatim.
  final String diagnostic;

  /// One-line name of the defect, used as the test report label.
  final String cause;

  /// The document pointer or emitted file the defect is about.
  final String pointer;

  @override
  String toString() =>
      '"$label" is blocked at ${stage.name}: $cause\n'
      'at $pointer\n$diagnostic';
}

/// Runs one document through the whole loop.
///
/// [rewriteDefinition] completes the emitted catalog definition file the way a
/// host would; only the catalog-`traits` case uses it (see
/// [kGapCatalogTraitsNotEmitted]).
///
/// A document the loader refuses never enters the loop: that is recorded as a
/// [DocumentBlocked] (see [BlockedStage.loading]) so the corpus can still carry
/// a shape the lint gate rejects, and [RoundTrip.requireComplete] makes any test
/// that needs the export fail with the loader's diagnostic instead of a vacuous
/// pass. Anything else that goes wrong — a props surface that does not read
/// back, an export that throws — is an implementation bug and throws a
/// [StateError]; those must not be absorbed into the gap registry.
Future<RoundTrip> _runRoundTrip(
  String label,
  Map<String, Object?> document, {
  String Function(String source)? rewriteDefinition,
}) async {
  final String inputJson = jsonEncode(document);

  // Stage 1 — propsFromSchema writes the props surface (the real CLI entry,
  // file effects injected).
  final Map<String, String> written = <String, String>{};
  final List<String> stderr = <String>[];
  final List<String> coverage = <String>[];
  final LoadedCatalog? loaded = loadCatalogDocument(
    inputJson,
    path: 'in/$label.json',
    stderr: stderr.add,
  );
  if (loaded == null) {
    // The loader refuses the document before the loop starts. The pointer the
    // lint reports names the offending location.
    final String diagnostic = stderr.join('\n');
    final DocumentBlocked blocker = DocumentBlocked(
      label: label,
      stage: BlockedStage.loading,
      diagnostic: diagnostic,
      cause: 'loadCatalogDocument rejects the document',
      pointer:
          RegExp(r'at (\S+):').firstMatch(diagnostic)?.group(1) ??
          'the document root',
    );
    _dumpFailure(label, 'load', diagnostic);
    return RoundTrip(
      label: label,
      input: document,
      emission: CatalogEmission(
        files: const <String, String>{},
        scaffoldFiles: const <String>{},
        coverage: PropsCoverageReport(),
      ),
      hostSources: const <String, String>{},
      exported: const <String, Object?>{},
      warnings: const <String>[],
      coverage: coverage,
      counters: parseCoverage(coverage),
      blocked: blocker,
    );
  }
  final CatalogEmission emission = PropsClassEmitter().emitCatalog(loaded);
  final int code = await propsFromSchema(
    <String>['--catalog', 'in/$label.json', '--out', 'lib'],
    read: (String path) {
      if (path == 'in/$label.json') return inputJson;
      throw io.FileSystemException('no such file', path);
    },
    write: (String path, String contents) => written[path] = contents,
    stderr: stderr.add,
    stdout: coverage.add,
  );
  if (code != 0) {
    throw StateError(
      'propsFromSchema exited $code for "$label":\n${stderr.join('\n')}',
    );
  }

  // Stage 2 — the emitted surface, completed into a host project that compiles.
  final Map<String, String> host = _completeProject(
    written,
    document,
    rewriteDefinition: rewriteDefinition,
  );
  _dump(label, host);
  final io.Directory project = writeRealPackageProject(
    host,
    name: 'rt_${label.replaceAll('-', '_').replaceAll('.', '_')}',
  );

  // Stage 3 — the part files build_runner would write. A surface that does not
  // read back here is an implementation bug, not a gap: it throws, naming the
  // generator's own diagnostic, and the dump under build/rt-dump keeps it.
  try {
    await _writePartFiles(project.path, host);
  } on Object catch (error) {
    _dumpFailure(label, 'parts', '$error');
    throw StateError('generating the part files of "$label" failed: $error');
  }

  // Stage 4 — the export.
  final List<String> warnings = <String>[];
  final CatalogJsonExportResult result;
  try {
    result = await generateCatalogJson(
      projectDirectory: project.path,
      outputDirectory: p.join(project.path, 'build', 'catalogs'),
      onWarning: warnings.add,
    );
  } on Object catch (error, stack) {
    _dumpFailure(label, 'export', '$error');
    throw StateError('generateCatalogJson failed for "$label": $error\n$stack');
  }
  if (result.exports.length != 1) {
    throw StateError(
      '"$label" exported ${result.exports.length} catalogs, expected exactly 1',
    );
  }
  final Map<String, Object?> exported = _readJsonDocument(
    result.exports.single.outputPath,
  );

  return RoundTrip(
    label: label,
    input: document,
    emission: emission,
    hostSources: host,
    exported: exported,
    warnings: warnings,
    coverage: coverage,
    counters: parseCoverage(coverage),
    blocked: null,
  );
}

/// The D25 counters of the coverage lines [lines] (what `propsFromSchema`
/// printed through its `stdout` hook).
///
/// The three numbers are the pipeline's own account of how much of the authored
/// wire it kept: [PropsCoverageReport.shippedCodec] means the field's schema
/// came from a shipped codec (so the export re-emits the codec's schema, not the
/// document's), [PropsCoverageReport.exactCodecTypedInner] means the authored
/// schema is carried verbatim by an `A2uiExactCodec`, and
/// [PropsCoverageReport.leftAsObject] means it is carried verbatim by an
/// `A2uiRawCodec`. A gap that blames the codec route is only credible when the
/// counters say the route was taken — [expectGapCoverage] checks that.
PropsCoverageReport parseCoverage(List<String> lines) {
  final PropsCoverageReport report = PropsCoverageReport();
  for (final String line in lines) {
    final RegExpMatch? match = RegExp(
      r'shipped codec: (\d+), exact codec with typed inner: (\d+), '
      r'left as Object\?: (\d+)',
    ).firstMatch(line);
    if (match == null) continue;
    report.shippedCodec += int.parse(match.group(1)!);
    report.exactCodecTypedInner += int.parse(match.group(2)!);
    report.leftAsObject += int.parse(match.group(3)!);
  }
  return report;
}

/// The root the completed host sources of a round trip are mirrored under, for
/// inspection when a stage fails.
const String kDumpRoot = 'build/rt-dump';

/// Writes the completed host sources of [label] under [kDumpRoot] so a failure
/// can be inspected: the project lives in a temp directory that is removed with
/// the test process, and every file here is the pipeline's own output (the
/// emitter's declarations with the completion of [_completeProject]), never a
/// hand-written fixture.
void _dump(String label, Map<String, String> sources) {
  sources.forEach((String relative, String contents) {
    final io.File file = io.File(p.join(kDumpRoot, label, relative));
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(contents);
  });
}

/// Records the stage and message of a round trip that could not run at all.
void _dumpFailure(String label, String stage, String message) {
  final io.File file = io.File(p.join(kDumpRoot, '$label.failure.txt'));
  file.parent.createSync(recursive: true);
  file.writeAsStringSync('[$stage]\n$message\n');
}

/// The D25 coverage lines of [lines] plus the difference inventory, for the case
/// where a gap has to be read rather than guessed.
///
/// Not called by any test: it is the diagnostic a future failure is debugged
/// with, alongside [_dumpFailure].
// ignore: unused_element
void _dumpReport(String label, List<String> lines, List<String> diff) {
  final io.File file = io.File(p.join(kDumpRoot, '$label.report.txt'));
  file.parent.createSync(recursive: true);
  file.writeAsStringSync('${lines.join('\n')}\n\n$diff');
}

// -----------------------------------------------------------------------------
// Host completion (see the file's "What completion does" section)
// -----------------------------------------------------------------------------

/// The plain shells `package:a2ui_flutter` would provide for the generated
/// decoders: the harness cannot analyze that package (its `package:flutter`
/// import reaches `dart:ui`, which the bundled standalone Dart SDK does not
/// contribute — recorded in `support/analyzer_harness.dart`), so the host
/// declares its own.
///
/// A name may appear in this file ONLY if neither `package:a2ui_core` nor
/// `package:a2uigen_annotation` declares it: every host library imports both of
/// those plus this file, and a name provided by two imports is an ambiguous
/// import whose type resolves to `InvalidType`. That is why there is no
/// `DataContext` shell — `a2ui_core` exports the real one (`prop_validator.dart`
/// recognises the parameter by declared name, so the real class satisfies the
/// check) — and why `ComponentSpec` / `FunctionSpec` are not re-declared either.
/// `A2uiGenNode` is declared here: it lives in the example app, not in
/// `package:a2uigen_annotation`, so no imported package provides it.
///
/// `ComponentProps` is the read surface the generated decoder calls; a
/// writable field would also need `writable(k)`, and the reverse pipeline never
/// emits one (no `writable:` carrier is produced from catalog JSON).
const String kHostShells = '''
class Widget {}

class BuildContext {}

class A2uiGenNode {}

class ChildWidgetBuilder {}

class ComponentProps {
  const ComponentProps(this.map);

  final Map<String, Object?> map;

  String? string(String key) => map[key] is String ? map[key]! as String : null;

  num? number(String key) => map[key] is num ? map[key]! as num : null;

  bool? boolean(String key) =>
      map[key] is bool ? map[key]! as bool : null;

  Object? value(String key) => map[key];

  List<Object?> list(String key) =>
      map[key] is List ? map[key]! as List<Object?> : const <Object?>[];

  Object? child(String key) => map[key];

  List<Object?> children(String key) => list(key);

  Object? action(String key) => map[key];

  static String? asString(Object? value) =>
      value is String ? value : value?.toString();

  static num? asNumber(Object? value) => value is num ? value : null;

  static bool? asBoolean(Object? value) => value is bool ? value : null;

  static Object? unwrap(Object? value) => value;
}
''';

// -----------------------------------------------------------------------------
// PARKED: the codec-shadowing experiment (inert, kept for the next attempt)
// -----------------------------------------------------------------------------
//
// The reverse pipeline writes `codec: A2uiRawCodec(<map>)` / `const
// A2uiExactCodec(<map>, <inner>)` into the props surface it emits, and the
// forward pipeline has to fold those constants. In this harness it cannot:
// `package:a2uigen_annotation`'s `codec.dart` imports `package:a2ui_flutter`
// (it needs `ComponentProps` and `ResolvedBinding`), `package:a2ui_flutter`
// needs `dart:ui`, and the analysis contexts `support/analyzer_harness.dart`
// builds use the Flutter SDK's BUNDLED STANDALONE Dart root, which does not
// contribute `dart:ui`. `A2uiCodecContext` — a parameter type of every codec
// member — resolves to an error type, the constant stops folding, and every
// document dies in stage 3 with "the codec is not a const value the generator
// can evaluate".
//
// The text below is the workaround that was tried: declaring the codec classes
// and the shipped codec constants in the host's own shells file so their
// `A2uiCodecContext` resolves. It does not work and is NOT injected anywhere —
// `A2uiGenProp.codec` is declared as the annotation package's
// `A2uiCodec<Object?>?`, so a host-declared codec that extends a
// host-declared `A2uiCodec` is not assignable to that field, and the whole
// annotation stops folding (worse than before). A host cannot re-declare the
// annotation package's codecs against the annotation package's own `A2uiCodec`
// either: `package:a2uigen_annotation` is a normal `dependency:` of
// `package:a2uigen`, so a second declaration of the same name in the host is a
// duplicate-definition conflict with the import.
//
// The round trip therefore needs the real host's `dart:ui`, i.e. a Flutter
// analysis context (`dart analyze`/`dart test` inside a Flutter package, or
// `sdkPath` pointed at the SDK's `sky_engine`). That is a change to
// `test/support/analyzer_harness.dart` — outside this step's file scope — so
// the codec-carrying half of S3.4 is reported to the dispatcher as blocked
// rather than passed. "the host surface is blocked on dart:ui" pins the
// failure; the shapes that do NOT need a codec round-trip for real.
/*
abstract base class A2uiCodec<T> {
  /// Creates a codec.
  const A2uiCodec();

  /// The complete JSON Schema map for this property.
  Map<String, Object?> get schema;

  /// Decodes the unwrapped wire value.
  T? decode(Object? raw, A2uiCodecContext ctx);

  /// Encodes [value] into its wire representation.
  Object? encode(T value, A2uiCodecContext ctx);

  /// The fallback value used when decoding yields no value.
  T? get fallback => null;
}

/// The host's own decode context (the shipped one's file reaches `dart:ui`).
sealed class A2uiCodecContext {
  /// Reads [value] as a string.
  static String? asString(Object? value) => value is String ? value : null;

  /// Reads [value] as a number.
  static double? asNumber(Object? value) => value is num ? value.toDouble() : null;

  /// Reads [value] as a boolean.
  static bool? asBoolean(Object? value) => value is bool ? value : null;
}

/// NOT USED — kept as the record of a dead end. Shadowing the codec classes
/// cannot work: `A2uiGenProp.codec` is declared as the annotation package's
/// `A2uiCodec<Object?>?`, so a host-declared `A2uiRawCodec` extending a
/// host-declared `A2uiCodec` is not assignable and the whole annotation stops
/// folding. See [_codecShellsFor].
final class _UnusedExactCodec<T> extends A2uiCodec<T> {
  const A2uiExactCodec(this.schema, this.inner);

  @override
  final Map<String, Object?> schema;

  final A2uiCodec<T> inner;

  @override
  T? decode(Object? raw, A2uiCodecContext ctx) => inner.decode(raw, ctx);

  @override
  Object? encode(T value, A2uiCodecContext ctx) => inner.encode(value, ctx);

  @override
  T? get fallback => inner.fallback;
}

/// Host stand-in for `package:a2uigen_annotation`'s `A2uiConstrainedCodec`.
final class A2uiConstrainedCodec<T> extends A2uiCodec<T> {
  const A2uiConstrainedCodec(this.inner, this.traits);

  final A2uiCodec<T> inner;

  final Map<String, Object?> traits;

  @override
  Map<String, Object?> get schema => <String, Object?>{
    ...inner.schema,
    ...traits,
  };

  @override
  T? decode(Object? raw, A2uiCodecContext ctx) => inner.decode(raw, ctx);

  @override
  Object? encode(T value, A2uiCodecContext ctx) => inner.encode(value, ctx);

  @override
  T? get fallback => inner.fallback;
}

/// Host stand-in for `package:a2uigen_annotation`'s `A2uiRawCodec`.
final class A2uiRawCodec extends A2uiCodec<Object?> {
  const A2uiRawCodec(this.schema);

  @override
  final Map<String, Object?> schema;

  @override
  Object? decode(Object? raw, A2uiCodecContext ctx) => raw;

  @override
  Object? encode(Object? value, A2uiCodecContext ctx) => value;
}

/// Local stand-ins for the shipped codec constants the emitter names as the
/// inner codec of an `A2uiExactCodec` (`props_class_emitter.dart`'s
/// `_CodecInfo.codecExpression`). Each `schema` is the shipped constant's,
/// copied from `package:a2uigen_annotation/lib/src/codecs.dart`.
const A2uiCodec<String> string = _StringCodec();
const A2uiCodec<bool> boolean = _BooleanCodec();
const A2uiCodec<int> integer = _IntegerCodec();
const A2uiCodec<num> number = _NumberCodec();
const A2uiCodec<List<String>> stringList = _StringListCodec();
const A2uiCodec<List<num>> numberList = _NumberListCodec();
const A2uiCodec<List<bool>> booleanList = _BooleanListCodec();
const A2uiCodec<Object?> any = _AnyCodec();
const A2uiCodec<Object?> dynamicValue = _DynamicValueCodec();
const A2uiCodec<String> plainString = _PlainStringCodec();
const A2uiCodec<num> plainNumber = _PlainNumberCodec();
const A2uiCodec<bool> plainBoolean = _PlainBooleanCodec();

const Map<String, Object?> _dataBinding = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{'@path': <String, Object?>{'type': 'string'}},
  'required': <Object?>['@path'],
  'commonTypesRef': 'common_types.json#/\\\$defs/DataBinding',
};

const Map<String, Object?> _functionCall = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{'@call': <String, Object?>{'type': 'string'}},
  'required': <Object?>['@call'],
  'commonTypesRef': 'common_types.json#/\\\$defs/FunctionCall',
};

const Map<String, Object?> _dynamicStringSchema = <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{'type': 'string'},
    _dataBinding,
    _functionCall,
  ],
  'commonTypesRef': 'common_types.json#/\\\$defs/DynamicString',
};

const Map<String, Object?> _dynamicNumberSchema = <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{'type': 'number'},
    _dataBinding,
    _functionCall,
  ],
  'commonTypesRef': 'common_types.json#/\\\$defs/DynamicNumber',
};

const Map<String, Object?> _dynamicBooleanSchema = <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{'type': 'boolean'},
    _dataBinding,
    _functionCall,
  ],
  'commonTypesRef': 'common_types.json#/\\\$defs/DynamicBoolean',
};

const Map<String, Object?> _dynamicStringListSchema = <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{
      'type': 'array',
      'items': <String, Object?>{'type': 'string'},
    },
    _dataBinding,
    _functionCall,
  ],
  'commonTypesRef': 'common_types.json#/\\\$defs/DynamicStringList',
};

const Map<String, Object?> _dynamicValueSchema = <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{'type': 'string'},
    <String, Object?>{'type': 'number'},
    <String, Object?>{'type': 'boolean'},
    <String, Object?>{'type': 'array'},
    _dataBinding,
    _functionCall,
  ],
  'commonTypesRef': 'common_types.json#/\\\$defs/DynamicValue',
};

const Map<String, Object?> _booleanListSchema = <String, Object?>{
  'type': 'array',
  'items': <String, Object?>{'type': 'boolean'},
};

const Map<String, Object?> _numberListSchema = <String, Object?>{
  'type': 'array',
  'items': <String, Object?>{'type': 'number'},
};

const Map<String, Object?> _anySchema = <String, Object?>{};

const Map<String, Object?> _plainStringSchema = <String, Object?>{
  'type': 'string',
};

const Map<String, Object?> _plainNumberSchema = <String, Object?>{
  'type': 'number',
};

const Map<String, Object?> _plainBooleanSchema = <String, Object?>{
  'type': 'boolean',
};

final class _StringCodec extends A2uiCodec<String> {
  const _StringCodec();

  @override
  Map<String, Object?> get schema => _dynamicStringSchema;

  @override
  String? decode(Object? raw, A2uiCodecContext ctx) =>
      A2uiCodecContext.asString(raw);

  @override
  Object? encode(String value, A2uiCodecContext ctx) => value;
}

final class _BooleanCodec extends A2uiCodec<bool> {
  const _BooleanCodec();

  @override
  Map<String, Object?> get schema => _dynamicBooleanSchema;

  @override
  bool? decode(Object? raw, A2uiCodecContext ctx) =>
      A2uiCodecContext.asBoolean(raw);

  @override
  Object? encode(bool value, A2uiCodecContext ctx) => value;
}

final class _IntegerCodec extends A2uiCodec<int> {
  const _IntegerCodec();

  @override
  Map<String, Object?> get schema => _dynamicNumberSchema;

  @override
  int? decode(Object? raw, A2uiCodecContext ctx) =>
      A2uiCodecContext.asNumber(raw)?.round();

  @override
  Object? encode(int value, A2uiCodecContext ctx) => value;
}

final class _NumberCodec extends A2uiCodec<num> {
  const _NumberCodec();

  @override
  Map<String, Object?> get schema => _dynamicNumberSchema;

  @override
  num? decode(Object? raw, A2uiCodecContext ctx) =>
      A2uiCodecContext.asNumber(raw);

  @override
  Object? encode(num value, A2uiCodecContext ctx) => value;
}

final class _StringListCodec extends A2uiCodec<List<String>> {
  const _StringListCodec();

  @override
  Map<String, Object?> get schema => _dynamicStringListSchema;

  @override
  List<String>? decode(Object? raw, A2uiCodecContext ctx) {
    if (raw is! List) return null;
    return <String>[for (final Object? item in raw) if (item is String) item];
  }

  @override
  Object? encode(List<String> value, A2uiCodecContext ctx) =>
      <Object?>[...value];
}

final class _NumberListCodec extends A2uiCodec<List<num>> {
  const _NumberListCodec();

  @override
  Map<String, Object?> get schema => _numberListSchema;

  @override
  List<num>? decode(Object? raw, A2uiCodecContext ctx) {
    if (raw is! List) return null;
    return <num>[for (final Object? item in raw) if (item is num) item];
  }

  @override
  Object? encode(List<num> value, A2uiCodecContext ctx) => <Object?>[...value];
}

final class _BooleanListCodec extends A2uiCodec<List<bool>> {
  const _BooleanListCodec();

  @override
  Map<String, Object?> get schema => _booleanListSchema;

  @override
  List<bool>? decode(Object? raw, A2uiCodecContext ctx) {
    if (raw is! List) return null;
    return <bool>[for (final Object? item in raw) if (item is bool) item];
  }

  @override
  Object? encode(List<bool> value, A2uiCodecContext ctx) => <Object?>[...value];
}

final class _AnyCodec extends A2uiCodec<Object?> {
  const _AnyCodec();

  @override
  Map<String, Object?> get schema => _anySchema;

  @override
  Object? decode(Object? raw, A2uiCodecContext ctx) => raw;

  @override
  Object? encode(Object? value, A2uiCodecContext ctx) => value;
}

final class _DynamicValueCodec extends A2uiCodec<Object?> {
  const _DynamicValueCodec();

  @override
  Map<String, Object?> get schema => _dynamicValueSchema;

  @override
  Object? decode(Object? raw, A2uiCodecContext ctx) => raw;

  @override
  Object? encode(Object? value, A2uiCodecContext ctx) => value;
}

final class _PlainStringCodec extends A2uiCodec<String> {
  const _PlainStringCodec();

  @override
  Map<String, Object?> get schema => _plainStringSchema;

  @override
  String? decode(Object? raw, A2uiCodecContext ctx) =>
      A2uiCodecContext.asString(raw);

  @override
  Object? encode(String value, A2uiCodecContext ctx) => value;
}

final class _PlainNumberCodec extends A2uiCodec<num> {
  const _PlainNumberCodec();

  @override
  Map<String, Object?> get schema => _plainNumberSchema;

  @override
  num? decode(Object? raw, A2uiCodecContext ctx) =>
      A2uiCodecContext.asNumber(raw);

  @override
  Object? encode(num value, A2uiCodecContext ctx) => value;
}

final class _PlainBooleanCodec extends A2uiCodec<bool> {
  const _PlainBooleanCodec();

  @override
  Map<String, Object?> get schema => _plainBooleanSchema;

  @override
  bool? decode(Object? raw, A2uiCodecContext ctx) =>
      A2uiCodecContext.asBoolean(raw);

  @override
  Object? encode(bool value, A2uiCodecContext ctx) => value;
}
*/

/// Always `''`: the codec-shadowing experiment is parked (see the block comment
/// above the commented-out `kCodecShells`), so the host shells file never
/// carries codec declarations.
String _codecShellsFor(Map<String, String> written) => '';

/// The import block of a completed props/args/component/function library: the
/// annotation classes from `package:a2uigen_annotation`, `a2ui_core` for the
/// types the generated decoder names, and the host's own codec declarations.
const String importCodecHost =
    "import 'package:a2uigen_annotation/a2uigen_annotation.dart';\n"
    "import 'package:a2ui_core/a2ui_core.dart';\n"
    "import 'a2ui_host_shells.dart';";

/// Completes the emitted files in [written] into a project that resolves:
/// `lib/a2ui_host_shells.dart`, one merged library per component and function,
/// and the catalog definition file.
///
/// The emitted declarations are copied **verbatim**: the emitter escapes `$` and
/// writes `final` on every props parameter, so the completion rewrites no
/// emitted text (it used to repair both defects, which made the round trip
/// partly a harness artifact). What completion still adds is only what the
/// emitted files cannot compile without — imports, the `part` directive, the
/// merged library, the generated-base rename, and the `build`/`call` bodies.
///
/// Throws a [StateError] naming the file when an emitted file does not have the
/// shape completion expects — that means the emitter changed and this harness
/// has to follow, not that the round trip lost a shape.
Map<String, String> _completeProject(
  Map<String, String> written,
  Map<String, Object?> document, {
  String Function(String source)? rewriteDefinition,
}) {
  final Map<String, String> sources = <String, String>{
    // The shells file is harness-authored, not emitted, so it never goes through
    // the literal scan the two emitter pins run on the emission.
    'lib/a2ui_host_shells.dart': _hostFile(
      '$kHostShells\n${_codecShellsFor(written)}'
      '\n${_hostReturnTypeShells(document)}',
    ),
  };

  final Map<String, Object?> documentFunctions = (document['functions']! as Map)
      .cast<String, Object?>();

  for (final MapEntry<String, String> entry in written.entries) {
    final String name = p.basename(entry.key);
    if (name.endsWith('_catalog_definition.dart')) {
      final String source = rewriteDefinition == null
          ? entry.value
          : rewriteDefinition(entry.value);
      sources['lib/$name'] = _hostFile(
        "$importAnnotation\n$importCore\n$importShells\n\n"
        '${_relativeImportsOf(source)}'
        "part '${_stem(name)}.a2ui.g.dart';\n\n"
        '${_declarationsOf(source)}',
      );
      continue;
    }
    if (name.endsWith('_props.dart') || name.endsWith('_args.dart')) {
      continue; // merged into the scaffold below
    }
    if (name.endsWith('_component.dart')) {
      final String api = _firstMatch(
        entry.value,
        RegExp(r"@A2uiGenComponent\('([^']*)'"),
        name,
      );
      final String propsName = _firstMatch(
        entry.value,
        RegExp(r'extends \$(\w+Component)\b'),
        name,
      );
      final String propsSource = _siblingFile(written, name, '_props.dart');
      if (propsSource.isEmpty) {
        throw StateError(
          'the emission wrote no props file for scaffold "$name" '
          '(it wrote ${written.keys.toList()})',
        );
      }
      sources['lib/$name'] = _hostFile(
        '$importCodecHost\n\n'
        "part '${_stem(name)}.a2ui.g.dart';\n\n"
        '${_declarationsOf(propsSource)}\n\n'
        '${_completedComponent(scaffold: entry.value, propsClassName: '${api}Props', componentClassName: propsName, propsSource: propsSource)}',
      );
      continue;
    }
    if (name.endsWith('_function.dart')) {
      final String api = _firstMatch(
        entry.value,
        RegExp(r"@A2uiGenFunction\('([^']*)'"),
        name,
      );
      final String className = _firstMatch(
        entry.value,
        RegExp(r'extends \$(\w+Function)\b'),
        name,
      );
      final String argsSource = _siblingFile(written, name, '_args.dart');
      if (argsSource.isEmpty) {
        throw StateError(
          'the emission wrote no args file for scaffold "$name" '
          '(it wrote ${written.keys.toList()})',
        );
      }
      final Object? definition = documentFunctions[api];
      if (definition is! Map) {
        throw StateError(
          'the input document declares no function "$api" to type '
          '"$name"\'s call method with',
        );
      }
      final String returnType = _dartReturnType(
        _declaredReturnType(definition.cast<String, Object?>()),
      );
      sources['lib/$name'] = _hostFile(
        '$importCodecHost\n\n'
        "part '${_stem(name)}.a2ui.g.dart';\n\n"
        '${_declarationsOf(argsSource)}\n\n'
        '${_completedFunction(scaffold: entry.value, argsClassName: '${_pascal(api)}Args', functionClassName: className, dartReturnType: returnType, argsSource: argsSource)}',
      );
      continue;
    }
    throw StateError('completion does not know what to do with "$name"');
  }
  return sources;
}

const String importAnnotation =
    "import 'package:a2uigen_annotation/a2uigen_annotation.dart';";
const String importCore = "import 'package:a2ui_core/a2ui_core.dart';";
const String importShells = "import 'a2ui_host_shells.dart';";

/// The relative `import`s of the emitted catalog definition (one per component
/// and function file, `props_class_emitter.dart::_catalogDefinitionFile`).
///
/// They must survive the merge: `catalog_resolver.dart` resolves a named entry
/// through the definition library's imports, so dropping them makes the export
/// fail with "names the component entry X, which the library declares no
/// @A2uiGenComponent class for".
String _relativeImportsOf(String source) {
  final List<String> imports = <String>[
    for (final String line in source.split('\n'))
      if (line.trimLeft().startsWith("import '") && !line.contains('package:'))
        line,
  ];
  return imports.isEmpty ? '' : '${imports.join('\n')}\n';
}

/// The file header every completed host source carries.
String _hostFile(String body) =>
    '// Round-trip host surface: the emitted props/args declarations, with the\n'
    '// completion the emitted files cannot compile without (see '
    '_completeProject).\n'
    '// ignore_for_file: type=lint, unused_import\n\n'
    '$body';

/// The emitted source with its generated-code header, `import` and `part`
/// directives removed: the declarations themselves, verbatim.
String _declarationsOf(String source) {
  final List<String> kept = <String>[];
  for (final String line in source.split('\n')) {
    final String trimmed = line.trimLeft();
    if (trimmed.startsWith('// GENERATED CODE')) continue;
    if (trimmed.startsWith('// ignore_for_file:')) continue;
    if (trimmed.startsWith('import ')) continue;
    if (trimmed.startsWith("import '")) continue;
    if (trimmed.startsWith('part ')) continue;
    kept.add(line);
  }
  return kept.join('\n').trim();
}

// -----------------------------------------------------------------------------
// Pin helpers for the two formerly-defective emitter behaviours
// -----------------------------------------------------------------------------

/// A Dart single-quoted (non-raw) string literal, group 1 its contents, group 0
/// the literal including its quotes.
///
/// `props_class_emitter.dart::_dartLiteral` is the only thing that quotes
/// authored text in an emitted file, and it always uses this spelling, so the
/// pair scans an emission line by line. Escaped characters (`\'`, `\\`, `\$`)
/// are consumed by the `\\.` alternative, which is what keeps an apostrophe
/// inside an authored description from ending the literal early.
final RegExp kSingleQuotedLiteral = RegExp(r"'((?:[^'\\]|\\.)*)'");

/// A `$` Dart would read as the start of an interpolation, i.e. one not preceded
/// by a backslash.
///
/// The emitter's own escape (`props_class_emitter.dart::_escape`) is a single
/// backslash, and `_escape` escapes a literal backslash to `\\` BEFORE it
/// escapes `$`, so every `$` this corpus writes is the two-character `\$`
/// spelling. A `\$` followed by another `$` (`\$${'$'}x`) is still an escape of a
/// dollar, not an interpolation, so the second `$` is preceded by a `$`, not a
/// backslash, and this pattern flags it — which is correct.
final RegExp kLiveDollar = RegExp(r'(?<!\\)\$');

/// The single-quoted literals of [source] that carry an unescaped `$`.
///
/// These are the literals that would not compile as emitted: an authored
/// `$ref` reaching the host as `'$ref'` is an interpolation of the identifier
/// `ref`, which nothing declares, so the file fails to analyze and the generator
/// reports the field's codec as unreadable ("could not be read as a const map").
/// Pinned gone by "the emitter escapes every dollar inside a literal".
///
/// Comment lines are skipped: a doc comment is not a literal, and an apostrophe
/// in authored prose (`The value's schema.`) would otherwise read as the start of
/// one and mispair every literal boundary on the line.
///
/// The scan is a pairing, so it can only be trusted on text the emitter itself
/// wrote (`_dartLiteral` always quotes with `'`, and `_escape` escapes every
/// `'` it emits); a hand-authored fixture with an unbalanced quote would
/// mispair, which is why both callers feed it [RoundTrip.propsFile] output.
List<String> liveDollarLiterals(String source) {
  final List<String> out = <String>[];
  for (final String line in source.split('\n')) {
    final String trimmed = line.trimLeft();
    if (trimmed.startsWith('//')) continue;
    for (final RegExpMatch literal in kSingleQuotedLiteral.allMatches(line)) {
      if (kLiveDollar.hasMatch(literal.group(1)!)) out.add(literal.group(0)!);
    }
  }
  return out;
}

/// The constructor parameters of every props declaration in [source] that are
/// missing the `final` keyword.
///
/// `prop_classifier.dart::isPlainPropertyParameter` reads the keyword from the
/// declaration AST (`node.finalKeyword != null`) and the reader rejects a
/// parameter without it, so a props surface written without `final` is not a
/// props surface at all. Pinned gone by "the emitter writes final props
/// parameters".
///
/// Only the `abstract class X({ ... }) with _$X;` declarations the emitter's
/// `_emitComponentFile` / `_emitFunctionArgsFile` / `_ensureNestedObjectClass`
/// write are scanned (that closing spelling is what bounds the parameter list);
/// an enum's `const T(this.wire);` is not a props declaration and is skipped.
/// Every caller feeds [RoundTrip.propsFile] output, i.e. emitter text.
List<String> propsParametersWithoutFinal(String source) {
  final List<String> out = <String>[];
  bool insideProps = false;
  for (final String line in source.split('\n')) {
    final String trimmed = line.trimLeft();
    if (!insideProps) {
      insideProps =
          trimmed.startsWith('abstract class ') && trimmed.contains('({');
      continue;
    }
    // `}) with _$XProps;` closes the parameter list. A nested class is emitted
    // AFTER the closing line, never inside the list, so nothing else reopens it.
    if (trimmed.startsWith('})')) {
      insideProps = false;
      continue;
    }
    if (trimmed.isEmpty ||
        trimmed.startsWith('//') ||
        trimmed.startsWith('@A2uiGenProps(')) {
      continue;
    }
    if (!trimmed.endsWith(',')) continue;
    final String parameter = _parameterAfterAnnotation(trimmed);
    if (!RegExp(r'^(?:required\s+)?final\s').hasMatch(parameter)) {
      out.add(line);
    }
  }
  return out;
}

/// An emitted props parameter line with its `@A2uiGenProp(...)` annotation
/// removed: `_emitField` writes the annotation and the parameter on one line, so
/// the keyword check has to start after the annotation's closing parenthesis.
///
/// The scan is string-aware (a `)` inside an authored description cannot end the
/// annotation) and parenthesis-aware (a `@A2uiGenProp(codec:
/// A2uiRawCodec({…}))` parameter is nested), unlike the `lastIndexOf(') ')`
/// heuristic the removed repair used.
String _parameterAfterAnnotation(String line) {
  String rest = line;
  while (rest.startsWith('@')) {
    final int open = rest.indexOf('(');
    if (open == -1) return rest.trimLeft();
    int depth = 0;
    bool inString = false;
    int end = -1;
    for (int i = open; i < rest.length; i++) {
      final String char = rest[i];
      if (inString) {
        if (char == '\\') {
          i++; // The escaped character is never a quote or a bracket.
        } else if (char == "'") {
          inString = false;
        }
        continue;
      }
      if (char == "'") {
        inString = true;
      } else if (char == '(') {
        depth++;
      } else if (char == ')') {
        depth--;
        if (depth == 0) {
          end = i;
          break;
        }
      }
    }
    if (end == -1) return rest.trimLeft();
    rest = rest.substring(end + 1).trimLeft();
  }
  return rest;
}

/// The scaffold's annotated class, completed: the base name the reader expects,
/// a constructor, the `spec` re-export the catalog definition lists, and a
/// `build` whose body is a placeholder (the exporter reads the signature).
///
/// Step 3 adaptation: the emitter now writes `extends $Name` (correct base) and
/// a real build method with named parameters. Completion still merges files and
/// adds imports, but the base-rename and TODO-fill are no-ops on the new shape.
String _completedComponent({
  required String scaffold,
  required String propsClassName,
  required String componentClassName,
  required String propsSource,
}) {
  // Extract prop field names from the props source to write as named params.
  final List<String> propFields = _extractPropFieldNames(propsSource);

  // The Step 3 emitter writes `extends $Name` directly; the old shape was
  // `extends _$Name`. Handle both: rename if old, pass through if new.
  String body = scaffold.replaceAll(
    'extends _\$$componentClassName',
    'extends \$$componentClassName',
  );

  // If the scaffold still has a TODO body (old shape), fill it in.
  // The new shape already has a real build method, so this is a no-op.
  if (body.contains('  // TODO: implement build')) {
    body = body.replaceAll(
      '  // TODO: implement build',
      '  $componentClassName();\n\n'
          '  static const ComponentSpec spec = \$$componentClassName.spec;\n\n'
          '  static Widget build({\n'
          '${propFields.map((f) => '    required $f,\n').join()}'
          '    required BuildContext context,\n'
          '    required A2uiGenNode node,\n'
          '  }) => throw UnimplementedError();',
    );
  }

  if (!body.contains('static Widget build(')) {
    throw StateError(
      'the emitted scaffold for $componentClassName does not carry a build '
      'method after completion:\n$scaffold',
    );
  }
  return _declarationsOf(body);
}

/// The function scaffold's twin: a `call` method typed from the input
/// document's `returnType` (the scaffold declares none — gap
/// [kGapFunctionReturnTypeInferred]).
///
/// Step 3 adaptation: the emitter now writes `extends $Name` (correct base) and
/// a real call method with named parameters. Completion still merges files and
/// adds imports, but the base-rename and TODO-fill are no-ops on the new shape.
String _completedFunction({
  required String scaffold,
  required String argsClassName,
  required String functionClassName,
  required String dartReturnType,
  required String argsSource,
}) {
  final bool isVoid = dartReturnType == 'void';

  // Extract arg field names from the args source to write as named params.
  final List<String> argFields = _extractArgFieldNames(argsSource);

  // The Step 3 emitter writes `extends $Name` directly; the old shape was
  // `extends _$Name`. Handle both: rename if old, pass through if new.
  String body = scaffold.replaceAll(
    'extends _\$$functionClassName',
    'extends \$$functionClassName',
  );

  // If the scaffold still has a TODO body (old shape), fill it in.
  // The new shape already has a real call method, so this is a no-op.
  if (body.contains('  // TODO: implement call')) {
    body = body.replaceAll(
      '  // TODO: implement call',
      '  $functionClassName();\n\n'
          '  static const FunctionSpec spec = \$$functionClassName.spec;\n\n'
          '  static $dartReturnType call({\n'
          '${argFields.map((f) => '    required $f,\n').join()}'
          '    required DataContext context,\n'
          '  }) ${isVoid ? '{}' : '=> throw UnimplementedError();'}',
    );
  }

  if (!body.contains(RegExp(r'static\s+\S[\s\S]*?\s+call\s*\(')) &&
      !body.contains('static $dartReturnType call(')) {
    throw StateError(
      'the emitted scaffold for $functionClassName does not carry a call '
      'method after completion (expected return type "$dartReturnType"):\n$scaffold',
    );
  }
  return _declarationsOf(body);
}

/// The shells for the document's non-wire function return types, appended to
/// [kHostShells].
String _hostReturnTypeShells(Map<String, Object?> document) {
  final Map<String, String> shells = hostReturnTypeShells(document);
  return shells.values.join('\n');
}

// -----------------------------------------------------------------------------
// Step 3: Extract prop/arg field names from emitted source for named params
// -----------------------------------------------------------------------------

/// Extracts prop field declarations from a props source file.
/// Returns list of "type name" strings like "String label", "Object? metadata".
List<String> _extractPropFieldNames(String propsSource) {
  final List<String> fields = <String>[];

  // Parse lines looking for parameter declarations in abstract class constructor.
  bool insideProps = false;
  for (final String line in propsSource.split('\n')) {
    final String trimmed = line.trimLeft();

    if (!insideProps) {
      // Look for "abstract class X({" which starts the props declaration.
      if (trimmed.startsWith('abstract class ') && trimmed.contains('({')) {
        insideProps = true;
      }
      continue;
    }

    // End of props declaration when we see "}) with _$X;"
    if (trimmed.startsWith('})')) {
      break;
    }

    // Skip comments and annotations.
    if (trimmed.isEmpty ||
        trimmed.startsWith('//') ||
        trimmed.startsWith('@A2uiGenProp(')) {
      continue;
    }

    // This should be a field declaration like "required final String label," or
    // "@A2uiGenProp(...) required final Object? metadata,"
    // We want just the type and name part after any annotation.
    String paramLine = trimmed;

    // Remove leading annotation if present.
    while (paramLine.startsWith('@')) {
      final int open = paramLine.indexOf('(');
      if (open == -1) break;
      int depth = 0;
      bool inString = false;
      int end = -1;
      for (int i = open; i < paramLine.length; i++) {
        final String char = paramLine[i];
        if (inString) {
          if (char == '\\') {
            i++;
          } else if (char == "'") {
            inString = false;
          }
          continue;
        }
        if (char == "'") {
          inString = true;
        } else if (char == '(') {
          depth++;
        } else if (char == ')') {
          depth--;
          if (depth == 0) {
            end = i;
            break;
          }
        }
      }
      if (end == -1) break;
      paramLine = paramLine.substring(end + 1).trimLeft();
    }

    // Now we have something like "required final String label," or "final Object? metadata,"
    // Strip 'required' and 'final' keywords, trailing comma, and default value.
    paramLine = paramLine.replaceAll(RegExp(r'^required\s+'), '');
    paramLine = paramLine.replaceAll(RegExp(r'^final\s+'), '');
    paramLine = paramLine.replaceAll(RegExp(r',\s*$'), '');
    paramLine = paramLine.replaceAll(
      RegExp(r'\s*=.*$'),
      '',
    ); // Remove default value

    if (paramLine.isNotEmpty) {
      fields.add(paramLine);
    }
  }

  return fields;
}

/// Extracts arg field declarations from an args source file.
/// Same logic as [_extractPropFieldNames] but for function args.
List<String> _extractArgFieldNames(String argsSource) {
  return _extractPropFieldNames(argsSource); // Same parsing logic applies.
}

/// The wire return type a function definition declares, in either dialect.
///
/// A v1.0 document declares it at the top level (`returnType: "string"`); the
/// published v0.9 dialect declares it as an args-sibling schema node,
/// `properties.returnType: {"const": "string"}`. Both mean the same thing, and
/// the host completion has to read whichever the document uses — the scaffold
/// carries no return type of its own (gap [kGapFunctionReturnTypeInferred]).
Object? _declaredReturnType(Map<String, Object?> definition) {
  final Object? top = definition['returnType'];
  if (top != null) return top;
  final Object? properties = definition['properties'];
  if (properties is! Map) return null;
  final Object? node = properties['returnType'];
  if (node is Map) return node['const'];
  return node;
}

/// The Dart spelling a `call` method must return for the document's
/// [returnType] value, per `A2uiReturnType`'s wire names.
String _dartReturnType(Object? returnType) {
  return switch (returnType) {
    'string' => 'String',
    'number' => 'num',
    'integer' => 'int',
    'boolean' => 'bool',
    'array' => 'List<Object?>',
    'object' => 'Map<String, Object?>',
    'any' => 'Object?',
    'void' => 'void',
    null => 'void',
    final Object? other => _dartReturnTypeOf(other),
  };
}

/// The Dart spelling of a `returnType` the pipeline's own type table does not
/// cover — a catalog-specific result type such as the basic catalog's
/// `validationResult`.
///
/// The reverse pipeline types a function's `call` from its Dart signature (the
/// scaffold emits no `returnType:` — gap [kGapFunctionReturnTypeInferred]), so
/// the host has to name a Dart type for whatever the document declares. A name
/// that is not one of the eight wire kinds is a host-declared class, and the
/// export writes the wire name back from the annotation the generator reads, so
/// the round trip still holds. Completion declares the class as a shell.
String _dartReturnTypeOf(Object? returnType) {
  final String name = '$returnType';
  if (!RegExp(r'^[a-z][A-Za-z0-9]*$').hasMatch(name)) {
    throw StateError(
      'the document declares returnType "$name", which is neither one of the '
      'wire kinds nor a host-declared class name',
    );
  }
  return '${name[0].toUpperCase()}${name.substring(1)}';
}

/// The extra Dart classes the completion needs because a document's function
/// `returnType` is not one of the wire kinds (see [_dartReturnTypeOf]).
Map<String, String> hostReturnTypeShells(Map<String, Object?> document) {
  final Map<String, String> shells = <String, String>{};
  final Object? functions = document['functions'];
  if (functions is! Map) return shells;
  for (final Object? definition in functions.values) {
    if (definition is! Map) continue;
    final Object? declared = _declaredReturnType(
      definition.cast<String, Object?>(),
    );
    if (declared is! String) continue;
    if (<String>[
      'string',
      'number',
      'integer',
      'boolean',
      'array',
      'object',
      'any',
      'void',
    ].contains(declared)) {
      continue;
    }
    final String className = _dartReturnTypeOf(declared);
    // A shell the generated decoder can hand back for a declared return type:
    // the exporter only reads the signature, never calls the body.
    shells[className] =
        '/// Shell for the document-declared return type "$declared".\n'
        'class $className {\n'
        '  const $className();\n'
        '}\n';
  }
  return shells;
}

// -----------------------------------------------------------------------------
// Part files
// -----------------------------------------------------------------------------

/// Writes `<file>.a2ui.g.dart` for every host file of [projectPath] that
/// declares one, through [PropsGenerator.generateLibrary] — the exact string
/// the `source_gen` `PartBuilder` wraps (`part_golden_test.dart` pins that this
/// is the whole builder output, envelope aside).
///
/// Every part is first stubbed with the empty envelope so each host library
/// resolves (a `part` naming a missing file degrades the whole library); then
/// the real part is written, one library at a time, in source order — which
/// puts the catalog definition last, because its registration code reads the
/// `Component.spec` / `FunctionSpec` statics of the component and function
/// libraries, whose parts must already be on disk.
Future<void> _writePartFiles(
  String projectPath,
  Map<String, String> sources,
) async {
  for (final String relative in sources.keys) {
    io.File(_partPathOf(projectPath, relative))
      ..createSync(recursive: true)
      ..writeAsStringSync(_partEnvelope(_stem(p.basename(relative)), ''));
  }
  final List<String> ordered = sources.keys.toList()
    ..sort((String a, String b) => _stage(a).compareTo(_stage(b)));
  for (final String relative in ordered) {
    final LibraryElement library = await resolveProjectLibrary(
      projectPath,
      relative,
    );
    final String body = PropsGenerator().generateLibrary(library);
    io.File(_partPathOf(projectPath, relative))
        .writeAsStringSync(_partEnvelope(_stem(p.basename(relative)), body));
  }
}

/// The order the part files must be written in: props/args first, then the
/// component and function scaffolds, then the catalog definition.
int _stage(String relative) {
  if (relative.endsWith('_props.dart') || relative.endsWith('_args.dart')) {
    return 0;
  }
  if (relative.endsWith('_catalog_definition.dart')) return 2;
  return 1;
}

/// The part file the host at [relative] declares.
String _partPathOf(String projectPath, String relative) {
  final String hostPath = p.join(projectPath, relative);
  return '${hostPath.substring(0, hostPath.length - '.dart'.length)}'
      '.a2ui.g.dart';
}

/// The `source_gen` `PartBuilder` envelope around [body].
String _partEnvelope(String hostStem, String body) =>
    '// GENERATED CODE - DO NOT MODIFY BY HAND\n'
    '// dart format width=80\n\n'
    "part of '$hostStem.dart';\n\n"
    '$body\n';

// =============================================================================
// Comparison / reporting
// =============================================================================

/// The D2-canonical difference between two documents: sorted
/// `pointer: input=<..> exported=<..>` lines, empty when they are equal.
///
/// Equal subtrees are not descended into, so an `allOf` whose members are
/// merely reordered produces no line at all.
List<String> documentDifferences(
  Map<String, Object?> input,
  Map<String, Object?> exported,
) {
  final List<String> out = <String>[];
  _diff(input, exported, '', out);
  return out..sort();
}

void _diff(Object? a, Object? b, String pointer, List<String> out) {
  if (catalogJsonEquals(a, b)) return;
  if (a is Map || b is Map) {
    if (a is! Map || b is! Map) {
      out.add('$pointer: input=${_brief(a)} exported=${_brief(b)}');
      return;
    }
    final Map<String, Object?> left = a.cast<String, Object?>();
    final Map<String, Object?> right = b.cast<String, Object?>();
    final List<String> keys = <String>{...left.keys, ...right.keys}.toList()
      ..sort();
    for (final String key in keys) {
      _diff(left[key], right[key], '$pointer/$key', out);
    }
    return;
  }
  if (a is List || b is List) {
    if (a is! List || b is! List) {
      out.add('$pointer: input=${_brief(a)} exported=${_brief(b)}');
      return;
    }
    final List<Object?> left = a;
    final List<Object?> right = b;
    final int n = left.length > right.length ? left.length : right.length;
    for (int i = 0; i < n; i++) {
      _diff(
        i < left.length ? left[i] : kAbsent,
        i < right.length ? right[i] : kAbsent,
        '$pointer/$i',
        out,
      );
    }
    return;
  }
  out.add('$pointer: input=${_brief(a)} exported=${_brief(b)}');
}

/// The sentinel [atPointer] and [_diff] use for a node that is not there.
const String kAbsent = '<absent>';

String _brief(Object? value) {
  final String text = value is String ? value : jsonEncode(value);
  return text.length <= 120 ? text : '${text.substring(0, 117)}...';
}

/// [component] with everything that legitimately differs between two components
/// Asserts the loop's output differs from its input only where [gaps] says it
/// must, and that every declared gap actually reproduces.
void expectCleanRoundTrip(RoundTrip trip, List<ExpectedGap> gaps) {
  trip.requireComplete();
  final List<String> diff = documentDifferences(trip.input, trip.mustExport);
  final List<String> unlisted = <String>[];
  final Set<String> fired = <String>{};
  for (final String line in diff) {
    ExpectedGap? match;
    for (final ExpectedGap gap in gaps) {
      if (gap.pointer.hasMatch(line)) {
        match = gap;
        break;
      }
    }
    if (match == null) {
      unlisted.add(line);
    } else {
      fired.add(match.id);
    }
  }
  expect(
    unlisted,
    isEmpty,
    reason:
        '"${trip.label}" came back different in ways S3.4 has not named. Each '
        'line is a shape the loop loses (this is D2 canonical form, so it is '
        'not a key-order or number-format artifact):\n'
        '${unlisted.join('\n')}\n\n'
        'Declared gaps: ${gaps.map((ExpectedGap g) => g.id).join(', ')}\n'
        'Full difference inventory:\n${diff.join('\n')}',
  );
  expect(
    gaps.map((ExpectedGap g) => g.id).toList()..sort(),
    equals(fired.toList()..sort()),
    reason:
        'a declared gap did not reproduce for "${trip.label}": it has closed '
        '(delete the entry from kGapsByDocument) or the document no longer '
        'exercises it. Declared: '
        '${gaps.map((ExpectedGap g) => g.id).join(', ')}; observed: '
        '${fired.join(', ')}',
  );
}

/// The value at RFC-6901 JSON pointer [pointer] in [document], or [absent].
Object? atPointer(Object? node, String pointer, {Object? absent}) {
  for (final String raw in pointer.split('/').skip(1)) {
    final String segment = raw.replaceAll('~1', '/').replaceAll('~0', '~');
    if (node is Map) {
      if (!node.containsKey(segment)) return absent;
      node = node[segment];
    } else if (node is List) {
      final int? index = int.tryParse(segment);
      if (index == null || index >= node.length) return absent;
      node = node[index];
    } else {
      return absent;
    }
  }
  return node;
}

/// The decoded JSON object at [path].
Map<String, Object?> _readJsonDocument(String path) {
  final io.File file = io.File(path);
  expect(
    file.existsSync(),
    isTrue,
    reason: 'the exported catalog document must exist at "$path"',
  );
  final Object? decoded = jsonDecode(file.readAsStringSync());
  expect(
    decoded,
    isA<Map<String, Object?>>(),
    reason: 'the exported document at "$path" must be a JSON object',
  );
  return (decoded! as Map).cast<String, Object?>();
}

// -----------------------------------------------------------------------------
// Small names / matching helpers
// -----------------------------------------------------------------------------

String _firstMatch(String source, RegExp pattern, String file) {
  final RegExpMatch? match = pattern.firstMatch(source);
  if (match == null) {
    throw StateError('"$file" does not declare ${pattern.pattern}:\n$source');
  }
  return match.group(1)!;
}

/// The file name without its `.dart` suffix.
String _stem(String fileName) =>
    fileName.substring(0, fileName.length - '.dart'.length);

/// The emitted source of the file whose scaffold shares [name]'s stem: the
/// emitter writes `exotic_props.dart` beside `exotic_component.dart`, so the
/// lookup strips [name]'s suffix and tries each spelling of the stem.
String _siblingFile(Map<String, String> files, String name, String suffix) {
  final String stem = _stem(name)
      .replaceAll(RegExp(r'_(component|function)$'), '');
  for (final String candidate in <String>['$stem$suffix', 'lib/$stem$suffix']) {
    final String? source = files[candidate];
    if (source != null) return source;
  }
  return '';
}

/// `props_class_emitter.dart`'s private snake_case, enough of it for file names.
String _snake(String value) {
  return value
      .replaceAllMapped(
        RegExp(r'([a-z0-9])([A-Z])'),
        (Match m) => '${m[1]}_${m[2]!}',
      )
      .toLowerCase();
}

/// `props_class_emitter.dart`'s private pascal case (snake or camel in).
String _pascal(String value) {
  if (value.isEmpty) return value;
  if (value.contains('_')) {
    return value
        .split('_')
        .where((String part) => part.isNotEmpty)
        .map((String part) => part[0].toUpperCase() + part.substring(1))
        .join();
  }
  return value[0].toUpperCase() + value.substring(1);
}

/// The `$ref` targets of the members of an `allOf` list.
List<String> allOfRefs(List<Object?> members) {
  final List<String> out = <String>[];
  for (final Object? member in members) {
    if (member is Map) {
      final Object? ref = member[r'$ref'];
      if (ref is String) out.add(ref);
    }
  }
  return out;
}

/// The hand-completion [kGapCatalogTraitsNotEmitted] says the generator is
/// missing: declares the unknown top-level key as a catalog trait.
String addCatalogTraits(String source) {
  const String marker = '  components: <ComponentSpec>[';
  if (!source.contains(marker)) {
    throw StateError('the emitted definition has no "$marker" line:\n$source');
  }
  final String traits =
      "  traits: <String, Object?>{'$kUnknownKey': "
      '<String, Object?>${dartMapLiteral(kUnknownValue)}},\n';
  return source.replaceFirst(marker, '$traits$marker');
}

/// [value] as a Dart literal (JSON's literals are Dart's, modulo `$`).
String dartMapLiteral(Map<String, Object?> value) =>
    jsonEncode(value).replaceAll(r'$', r'\$');

// =============================================================================
// main
// =============================================================================

void main() {
  group('the vendored fixtures are byte-exact copies', () {
    for (final VendoredCatalog entry in kVendoredCatalogs) {
      test('${entry.name}: the fixture is the published document shape', () {
        final String path = vendoredPath(entry);
        final io.File fixture = io.File(path);
        expect(
          fixture.existsSync(),
          isTrue,
          reason: 'the committed fixture must be present: $path',
        );
        final Map<String, Object?> document = _readJsonDocument(path);
        expect(document['catalogId'], isA<String>());
        expect(document['components'], isA<Map<String, Object?>>());
      });

      test('${entry.name}: the fixture equals the published document', () {
        // The byte-exact check runs only when the upstream checkout is
        // present (a workspace sibling); CI has no checkout, and the
        // committed fixture is the input the round trips run on.
        final io.File upstream = io.File(entry.upstream);
        if (!upstream.existsSync()) return;
        expect(
          io.File(entry.fixture).readAsBytesSync(),
          equals(upstream.readAsBytesSync()),
          reason:
              '${entry.fixture} must be an UNMODIFIED copy of '
              '${entry.upstream}. Refresh it with:\n'
              '  cd $kFixtureCatalogs && ${entry.copyCommand}',
        );
      });
    }

    test('the Apache-2.0 notice travels with the fixtures', () {
      final io.File notice = io.File('$kFixtureCatalogs/NOTICE');
      expect(
        notice.existsSync(),
        isTrue,
        reason: 'the vendored catalogs need the Apache-2.0 NOTICE sidecar',
      );
      final String text = notice.readAsStringSync();
      expect(text, contains('Apache License, Version 2.0'));
      expect(text, contains('a2ui/catalogs/basic/v1/catalog.json'));
      expect(text, contains('a2ui/catalogs/basic/v0_9/catalog.json'));
    });

    test('no provenance key was inserted into the vendored documents', () {
      for (final VendoredCatalog entry in kVendoredCatalogs) {
        final Map<String, Object?> document = _readJsonDocument(
          vendoredPath(entry),
        );
        expect(
          document.keys.where((String key) => key.startsWith('x-')),
          isEmpty,
          reason:
              'a provenance key inside a catalog document would change the '
              'document under D2; the notice belongs in the NOTICE sidecar',
        );
        expect(document['catalogId'], isA<String>());
        expect(document['components'], isA<Map<String, Object?>>());
      }
    });
  });

  group('the published basic catalogs round-trip under D2', () {
    for (final VendoredCatalog entry in kVendoredCatalogs) {
      test('${entry.name} differs only where the gap list says', () async {
        final Map<String, Object?> document = _readJsonDocument(
          vendoredPath(entry),
        );
        final RoundTrip trip = await roundTripFor(entry.gapKey, document);
        expectCleanRoundTrip(trip, gapsFor(entry.gapKey));
      });
    }
  });

  group('the synthetic shapes round-trip under D2', () {
    kDocuments.forEach((String label, Map<String, Object?> Function() build) {
      test('$label differs only where the gap list says', () async {
        final RoundTrip trip = await roundTripFor(label, build());
        expectCleanRoundTrip(trip, gapsFor(label));
      });
    });
  });

  group('allOf mixins', () {
    late final RoundTrip trip;

    setUpAll(() async {
      trip = await roundTripFor('all_of_order', allOfOrderDocument());
    });

    test('D2 compares an allOf as an unordered set of members', () {
      // The comparator property S3.4 relies on: Gauge and Meter are the same
      // component authored with its mixin members in opposite orders, so under
      // D2 the two documents are equal. (If this ever fails, the round-trip
      // comparisons below are comparing the wrong thing.)
      final Map<String, Object?> gauge = <String, Object?>{
        'components': <String, Object?>{
          'X': allOfComponent(
            name: 'X',
            description: 'One order.',
            members: <Object?>[
              <String, Object?>{r'$ref': 'common_types.json#/\$defs/Checkable'},
              <String, Object?>{
                r'$ref': 'common_types.json#/\$defs/ComponentCommon',
              },
            ],
            properties: <String, Object?>{
              'value': commonTypeProp('DynamicNumber', 'The value.'),
            },
            required: <String>['value'],
          ),
        },
      };
      final Map<String, Object?> meter = <String, Object?>{
        'components': <String, Object?>{
          'X': allOfComponent(
            name: 'X',
            description: 'One order.',
            members: <Object?>[
              <String, Object?>{
                r'$ref': 'common_types.json#/\$defs/ComponentCommon',
              },
              <String, Object?>{r'$ref': 'common_types.json#/\$defs/Checkable'},
            ],
            properties: <String, Object?>{
              'value': commonTypeProp('DynamicNumber', 'The value.'),
            },
            required: <String>['value'],
          ),
        },
      };
      expect(
        catalogJsonEquals(gauge, meter),
        isTrue,
        reason:
            'member order inside an allOf is not a difference under D2: '
            '${documentDifferences(gauge, meter).join('\n')}',
      );
      // And the same two orders are authored in the corpus document itself.
      final Map<String, Object?> input = allOfOrderDocument();
      final List<Object?> gaugeMembers =
          (atPointer(input, '/components/Gauge/allOf')! as List<Object?>);
      final List<Object?> meterMembers =
          (atPointer(input, '/components/Meter/allOf')! as List<Object?>);
      expect(
        allOfRefs(gaugeMembers),
        isNot(orderedEquals(allOfRefs(meterMembers))),
        reason:
            'the document must really differ in member order, or it proves '
            'nothing',
      );
      expect(
        allOfRefs(gaugeMembers).toSet(),
        allOfRefs(meterMembers).toSet(),
        reason: 'the same members, opposite orders',
      );
    });

    test('the emitter carries the authored allOf into the annotation', () {
      // Step 2/3 named-method API: traits move to the component annotation.
      final String emitted = trip.hostFileEndingWith('gauge_component.dart');
      expect(
        emitted,
        contains("traits:"),
        reason:
            'props_class_emitter.dart writes the kept allOf members into '
            '@A2uiGenComponent(traits: ...) in the named-method API.\n$emitted',
      );
      expect(
        emitted,
        contains(r'#/\$defs/ComponentCommon'),
        reason:
            'the authored pointer is written into the traits map as an '
            'escaped literal (props_class_emitter.dart::_escape escapes \$).\n$emitted',
      );
    });

    test('the authored allOf round-trips (traits now read)', () {
      for (final String name in <String>['Gauge', 'Meter']) {
        final Object? allOf = atPointer(
          trip.mustExport,
          '/components/$name/allOf',
          absent: kAbsent,
        );
        expect(
          allOf,
          isA<List<Object?>>(),
          reason:
              'D17: props traits are read and applied, so allOf is preserved',
        );
        // Properties/required are inside the D17 member, not at top level.
        expect(
          atPointer(
            trip.mustExport,
            '/components/$name/properties',
            absent: kAbsent,
          ),
          kAbsent,
          reason: 'D17: fields live inside the allOf member when traits.allOf is present',
        );
      }
    });

    test('both orders come back identically, which is the mixin point', () {
      // D17: traits are now read, so allOf is preserved. Compare shapes modulo field/name/description.
      final Map<String, Object?> gauge =
          (atPointer(trip.mustExport, '/components/Gauge')! as Map)
              .cast<String, Object?>();
      final Map<String, Object?> meter =
          (atPointer(trip.mustExport, '/components/Meter')! as Map)
              .cast<String, Object?>();
      Object? norm(Object? v) {
        if (v is List) {
          final list = v.map(norm).toList();
          list.sort(
            (a, b) => const JsonEncoder()
                .convert(a)
                .compareTo(const JsonEncoder().convert(b)),
          );
          return list;
        }
        if (v is Map) {
          return <String, Object?>{
            for (final e in (v.keys.toList()..sort()))
              (e as String)
                  .replaceAll('value', 'FIELD')
                  .replaceAll('level', 'FIELD'): norm(
                v[e],
              ),
          };
        }
        if (v is String) {
          final s = v
              .replaceAll('The value to show.', 'DESC')
              .replaceAll('The fill level, 0 to 1.', 'DESC')
              .replaceAll('Gauge', 'NAME')
              .replaceAll('Meter', 'NAME');
          if (s == 'value' || s == 'level') return 'FIELD';
          return s;
        }
        return v;
      }

      expect(
        const JsonEncoder().convert(norm(gauge)),
        equals(const JsonEncoder().convert(norm(meter))),
        reason: 'same members, same field shape, opposite authored orders',
      );
      final String gs = const JsonEncoder().convert(norm(gauge));
      expect(gs.contains('"checkable"'), isFalse);
    });

    test('every field survives, with its order', () {
      const Map<String, String> fieldOf = <String, String>{
        'Gauge': 'value',
        'Meter': 'level',
      };
      for (final MapEntry<String, String> entry in fieldOf.entries) {
        // D17: with traits read, properties/required live in the allOf member.
        final List<Object?> allOf =
            (atPointer(trip.mustExport, '/components/${entry.key}/allOf')!
                    as List)
                .cast<Object?>();
        final Map<String, Object?> member = allOf
            .whereType<Map>()
            .map((Map m) => m.cast<String, Object?>())
            .firstWhere(
              (Map<String, Object?> m) => m.containsKey('properties'),
            );
        final Map<String, Object?> properties = (member['properties']! as Map)
            .cast<String, Object?>();
        expect(
          properties.keys.toList(),
          orderedEquals(<String>['component', entry.value, 'weight']),
          reason: 'properties follow declaration order, component first and weight last (D16)',
        );
        expect(
          ((member['required']! as List<Object?>)).toList(),
          orderedEquals(<Object?>['component', entry.value]),
          reason: 'required follows declaration order too, and never lists the optional weight',
        );
        expect(
          properties[entry.value],
          contains(r'$ref'),
          reason:
              'the authored common-type pointer must survive verbatim: ${_brief(properties[entry.value])}',
        );
      }
    });
  });

  group('unevaluatedProperties', () {
    late final RoundTrip trip;

    setUpAll(() async {
      trip = await roundTripFor('unevaluated', unevaluatedPropertiesDocument());
    });

    test('allOf-composed component preserves keyword and split via traits', () {
      final String strict = trip.propsFileForComponent('Strict');
      expect(strict, contains("'unevaluatedProperties': false"));
      expect(strict, contains(r"'allOf': <Object?>["));
      // Traits are now read, so allOf and unevaluatedProperties round-trip.
      expect(
        atPointer(trip.mustExport, '/components/Strict/allOf', absent: kAbsent),
        isA<List<Object?>>(),
        reason: 'D17 allOf is preserved because traits are read',
      );
      expect(
        atPointer(
          trip.mustExport,
          '/components/Strict/unevaluatedProperties',
          absent: kAbsent,
        ),
        isFalse,
        reason: 'unevaluatedProperties carried in traits is preserved',
      );
    });

    test(
      'non-allOf component still loses unevaluatedProperties (write-side gap)',
      () {
        final String loose = trip.propsFileForComponent('Loose');
        expect(loose, isNot(contains('traits:')));
        expect(
          atPointer(
            trip.mustExport,
            '/components/Loose/unevaluatedProperties',
            absent: kAbsent,
          ),
          kAbsent,
          reason: 'props_class_emitter.dart _traitsForSplit only emits traits for allOf splits',
        );
      },
    );

    test('both components still come back with every field', () {
      // Strict: fields in D17 member.
      final List<Object?> strictAllOf =
          (atPointer(trip.mustExport, '/components/Strict/allOf')! as List)
              .cast<Object?>();
      final Map<String, Object?> strictMember = strictAllOf
          .whereType<Map>()
          .map((m) => m.cast<String, Object?>())
          .firstWhere((m) => m.containsKey('properties'));
      final Map<String, Object?> strictProps =
          (strictMember['properties']! as Map).cast<String, Object?>();
      expect(
        strictProps.keys.toList(),
        orderedEquals(<String>['component', 'label', 'weight']),
      );
      expect(
        (strictMember['required']! as List<Object?>).toList(),
        orderedEquals(<Object?>['component', 'label']),
      );

      // Loose: top-level properties (no allOf split).
      final Map<String, Object?> looseProps =
          (atPointer(trip.mustExport, '/components/Loose/properties')! as Map)
              .cast<String, Object?>();
      expect(
        looseProps.keys.toList(),
        orderedEquals(<String>['component', 'caption', 'weight']),
      );
      expect(
        (atPointer(trip.mustExport, '/components/Loose/required')!
                as List<Object?>)
            .toList(),
        orderedEquals(<Object?>['component', 'caption']),
      );
    });
  });

  group('an unknown top-level catalog key', () {
    /// The shape S3.4 asks for cannot enter the loop as a document, and the
    /// reason is a rule about the DOCUMENT, not the pipeline:
    /// `loadCatalogDocument` runs `lintCatalog`, whose v1.0 root-key rule
    /// (`a2ui_cli`'s `catalog_lint.dart::_v1AllowedRootKeys`, applied with no
    /// `x-` exemption) reports "Unexpected top-level property" as an error and
    /// the loader aborts. What the loop DOES carry is the catalog-`traits`
    /// route the key would travel on: pinned working below, and pinned missing
    /// from the emitted definition ([kGapCatalogTraitsNotEmitted]).
    test(
      'the lint refuses the unknown root key: the loop never starts',
      () async {
        final RoundTrip trip = await roundTripFor(
          'unknown_key',
          unknownTopLevelKeyDocument(),
        );
        final DocumentBlocked blocker = trip.blocked!;
        expect(
          blocker.stage,
          BlockedStage.loading,
          reason:
              'the unknown root key must be refused by the loader, not by the '
              'pipeline: ${blocker.diagnostic}',
        );
        expect(
          blocker.diagnostic,
          contains(kUnknownKey),
          reason: 'the lint must name the offending key: ${blocker.diagnostic}',
        );
        expect(
          blocker.diagnostic,
          contains('top-level'),
          reason: 'the lint must say which rule fired: ${blocker.diagnostic}',
        );
        expect(
          blocker.pointer,
          contains(kUnknownKey),
          reason:
              'the lint reports a document pointer for the key: '
              '${blocker.pointer}',
        );
        expect(
          trip.emission.files,
          isEmpty,
          reason:
              'a refused document must not emit anything at all: '
              '${trip.emission.files.keys.toList()}',
        );
      },
    );

    test(
      'the emitted definition declares no traits: for it (declared gap)',
      () async {
        final RoundTrip trip = await roundTripFor(
          'traits_route',
          traitsRouteDocument(),
        );
        expect(
          trip.definitionSource,
          isNot(contains('traits:')),
          reason:
              '${kGapCatalogTraitsNotEmitted.id}: '
              '${kGapCatalogTraitsNotEmitted.reason}',
        );
        expect(
          atPointer(trip.mustExport, '/$kUnknownKey', absent: kAbsent),
          kAbsent,
          reason:
              'with no traits: declaration the key has nowhere to come from',
        );
        expectCleanRoundTrip(trip, gapsFor('traits_route'));
      },
    );

    test('the catalog traits route carries an unknown top-level key', () async {
      // The other half of the same finding: the route EXISTS on the export side,
      // it is only the emitter that never writes it. Completing the definition
      // the way a host would makes the key come back verbatim.
      final RoundTrip trip = await _runRoundTrip(
        'traits_route_with_traits',
        traitsRouteDocument(),
        rewriteDefinition: addCatalogTraits,
      );
      final Object? survived = atPointer(
        trip.mustExport,
        '/$kUnknownKey',
        absent: kAbsent,
      );
      expect(
        survived,
        isNot(kAbsent),
        reason:
            'catalog_json_export.dart::_readCatalogTraits + _mergeTraits '
            'must write the trait key back at the top level',
      );
      expect(
        catalogJsonEquals(survived, kUnknownValue),
        isTrue,
        reason:
            'the unknown key must survive the loop verbatim once the '
            'definition declares it as a catalog trait: ${_brief(survived)}',
      );
    });
  });

  group('a local \$defs entry', () {
    late final RoundTrip trip;

    setUpAll(() async {
      trip = await roundTripFor('local_defs', localDefsDocument());
    });

    test('the property keeps its \$ref rather than an inlined copy', () {
      // The pointer is the part that DOES survive: the emitted codec carries the
      // authored schema verbatim, so the export writes the same bare $ref again.
      // (It used to be asserted inside the D17 member; the split itself is lost
      // — gap ${kGapPropsTraitsNotRead.id} — so the field is looked for at the
      // top level, where the flattening put it.)
      final Object? component = atPointer(
        trip.mustExport,
        '/components/Ledger',
      );
      Object? rows = atPointer(component, '/properties/rows', absent: kAbsent);
      if (rows == kAbsent) {
        final Object? allOf = atPointer(component, '/allOf', absent: kAbsent);
        if (allOf is List<Object?>) {
          for (final Object? member in allOf) {
            if (member is Map && member.containsKey('properties')) {
              rows = atPointer(member, '/properties/rows', absent: kAbsent);
            }
          }
        }
      }
      expect(
        rows,
        isNot(kAbsent),
        reason:
            'the rows field must come back whether the split survived or '
            'not: ${_brief(component)}',
      );
      expect(
        (rows! as Map).cast<String, Object?>()[r'$ref'],
        '#/\$defs/$kLocalDefName',
        reason: 'the authored pointer survives verbatim: ${_brief(rows)}',
      );
    });

    test('the definition it points at does not survive (declared gap)', () {
      // The exported document therefore contains a dangling pointer: the $ref
      // above is intact and nothing defines its target.
      expect(
        atPointer(trip.mustExport, '/\$defs/$kLocalDefName', absent: kAbsent),
        kAbsent,
        reason: '${kGapLocalDefInlined.id}: ${kGapLocalDefInlined.reason}',
      );
      final Object? defs = atPointer(
        trip.mustExport,
        '/\$defs',
        absent: kAbsent,
      );
      expect(
        defs,
        isA<Map<String, Object?>>(),
        reason:
            'the export does write a \$defs — only the ones it authors '
            'itself: ${_brief(defs)}',
      );
      expect(
        (defs! as Map<String, Object?>).keys,
        isNot(contains(kLocalDefName)),
      );
    });
  });

  group('a function beside an exact instructions text', () {
    late final RoundTrip trip;

    setUpAll(() async {
      trip = await roundTripFor(
        'function_instructions',
        functionWithInstructionsDocument(),
      );
    });

    test('the function comes back with its @call and return type', () {
      expect(
        atPointer(
          trip.mustExport,
          '/functions/greet/returnType',
          absent: kAbsent,
        ),
        'string',
        reason:
            'the return type survives only through the completed call '
            'signature: ${kGapFunctionReturnTypeInferred.reason}',
      );
      final Object? args = atPointer(
        trip.mustExport,
        '/functions/greet/properties/args',
      );
      expect(
        atPointer(args, '/type'),
        'object',
        reason: 'the args schema survives as an object schema: ${_brief(args)}',
      );
      expect(
        atPointer(args, r'/properties/name/$ref', absent: kAbsent),
        r'common_types.json#/$defs/DynamicString',
        reason: 'each argument keeps its authored common-type pointer',
      );
      expect(
        atPointer(args, '/unevaluatedProperties'),
        isFalse,
        reason: 'the closing keyword of the args object survives',
      );
    });

    test('the required order the document authored does not come back '
        '(declared gap)', () {
      final Object? args = atPointer(
        trip.mustExport,
        '/functions/greet/properties/args',
      );
      expect(
        (atPointer(args, '/required')! as List<Object?>).toList(),
        orderedEquals(<Object?>['salutation', 'name']),
        reason:
            'the export writes `required` in Dart field order, which is the '
            'authored `properties` order, not the authored `required` order: '
            '${_brief(atPointer(args, '/required'))}',
      );
      // The loss the document is built to show: an optional argument declared
      // LAST and required entries authored out of property order, so the export
      // has to re-derive the list from field order.
      final Object? inputArgs = atPointer(
        trip.input,
        '/functions/greet/properties/args',
      );
      expect(
        (atPointer(inputArgs, '/properties')! as Map<String, Object?>).keys
            .toList(),
        orderedEquals(<String>['salutation', 'name', 'exclaim']),
      );
      expect(
        (atPointer(inputArgs, '/required')! as List<Object?>).toList(),
        orderedEquals(<Object?>['name', 'salutation']),
        reason:
            'the authored list is not in property order, which is what the '
            'gap is about',
      );
      expect(
        catalogJsonEquals(
          atPointer(args, '/required'),
          atPointer(inputArgs, '/required'),
        ),
        isFalse,
        reason:
            'so the round trip must NOT return it unchanged: '
            '${kGapArgsRequiredOrder.reason}',
      );
    });

    test('the args-level anyOf and requiresUserActivation are dropped '
        '(declared gaps)', () {
      final Object? args = atPointer(
        trip.mustExport,
        '/functions/greet/properties/args',
      );
      expect(
        atPointer(args, '/anyOf', absent: kAbsent),
        kAbsent,
        reason: '${kGapArgsAnyOfDropped.id}: ${kGapArgsAnyOfDropped.reason}',
      );
      expect(
        atPointer(
          trip.mustExport,
          '/functions/greet/requiresUserActivation',
          absent: kAbsent,
        ),
        kAbsent,
        reason:
            '${kGapFunctionActivationDropped.id}: '
            '${kGapFunctionActivationDropped.reason}',
      );
      expect(
        atPointer(trip.input, '/functions/greet/requiresUserActivation'),
        isTrue,
        reason: 'the document really asks for it',
      );
    });

    test(
      'the exact instructions text is not the exported one (declared gap)',
      () {
        final Object? exported = atPointer(
          trip.mustExport,
          '/instructions',
          absent: kAbsent,
        );
        expect(exported, isA<String>());
        expect(
          exported,
          isNot(kExactInstructions),
          reason:
              '${kGapInstructionsAssembled.id}: '
              '${kGapInstructionsAssembled.reason}',
        );
        expect(
          exported! as String,
          contains('Function: greet'),
          reason: 'the assembled text describes the registered function',
        );
      },
    );
  });

  group('the exotic-shape document', () {
    late final RoundTrip trip;

    setUpAll(() async {
      trip = await roundTripFor('exotic', exoticDocument());
    });

    test('the reverse pipeline keeps every uncovered field as Object?', () {
      // The pre-analyzer half: `propsFromSchema` never touches the analyzer, so
      // the D23 contract is judgeable even though the export is blocked on
      // `dart:ui` (see "the host surface is blocked on dart:ui").
      final String props = trip.propsFileForComponent('Exotic');
      for (final MapEntry<String, String> entry in kExoticFields.entries) {
        expect(
          props,
          contains('Object? ${entry.key}'),
          reason:
              '${entry.key} is a ${entry.value}, a shape no shipped codec '
              'covers, so D23 keeps the field as Object? — it is never dropped',
        );
        expect(
          props,
          contains('A2uiRawCodec('),
          reason: 'an Object? field must carry its authored wire verbatim',
        );
      }
      // The D25 counters are the pipeline's own account of the same fact.
      expect(
        trip.counters.leftAsObject,
        kExoticFields.length,
        reason:
            'every exotic field must be counted as left as Object?: '
            '${trip.coverage.join('\n')}',
      );
    });

    test(
      'the completed host surface declares the exotic props and scaffold',
      () {
        // Completion (stage 2) also runs before the analyzer, so the shape the
        // host has to write by hand is pinned even while the export is blocked.
        final String host = trip.hostFileEndingWith('exotic_component.dart');
        expect(host, contains('class ExoticProps'));
        expect(host, contains('class ExoticComponent'));
        expect(
          host,
          contains(r'$ExoticComponent'),
          reason:
              'the completion renames the emitted _\$ExoticComponent base to '
              'the \$ExoticComponent the reader requires',
        );
      },
    );

    test('each uncovered property schema is unchanged in the export', () {
      trip.requireComplete();
      for (final MapEntry<String, String> entry in kExoticFields.entries) {
        final Object? before = atPointer(
          trip.input,
          '/components/Exotic/properties/${entry.key}',
        );
        final Object? after = atPointer(
          trip.mustExport,
          '/components/Exotic/properties/${entry.key}',
          absent: kAbsent,
        );
        expect(
          catalogJsonEquals(before, after),
          isTrue,
          reason:
              'the ${entry.value} ("${entry.key}") must round trip '
              'unchanged: ${_brief(before)} vs ${_brief(after)}',
        );
      }
    });

    test('the only differences are the declared gaps', () {
      expectCleanRoundTrip(trip, gapsFor('exotic'));
    });
  });

  group('the emitted surface compiles as written (the two emitter defects are fixed)', () {
    /// What used to be the two defects in the emitted TEXT, pinned as FIXED.
    ///
    /// The loop used to run for the whole corpus only because the completion
    /// repaired them: `props_class_emitter.dart::_escape` did not escape `$`, so
    /// an authored `$ref` reached the host as a live interpolation, and
    /// `_emitField` wrote props parameters without the `final` keyword
    /// `prop_classifier.dart::isPlainPropertyParameter` requires. Both are fixed,
    /// so the completion copies the emitted declarations verbatim and the raw
    /// emission is valid, readable host code on its own.
    ///
    /// These are the pins that keep it fixed: a regression reappears as a
    /// non-empty scan (and then as stage 3 of every round trip failing), never as
    /// a silently repaired emission.

    test('the emitter escapes every dollar inside a literal', () async {
      // The property is about the emitted source itself, before any analyzer:
      // `_dartLiteral` quotes authored strings with `_escape`, which now handles
      // backslash, quote, newline AND `$`.
      final RoundTrip trip = await roundTripFor(
        'all_of_order',
        allOfOrderDocument(),
      );
      final String emitted = trip.propsFileForComponent('Gauge');
      // The corpus really exercises the shape: an authored `$ref` / `$defs`
      // pointer is in there, so the assertion below is not vacuous.
      expect(
        emitted,
        contains(r'\$defs/ComponentCommon'),
        reason:
            'the authored pointer must be present in the traits map, '
            'escaped: the emission is not exercising the fix at all:\n$emitted',
      );
      expect(
        liveDollarLiterals(emitted),
        isEmpty,
        reason:
            r'props_class_emitter.dart::_escape left a bare `$` in a '
            'single-quoted literal, so the emitted file is not valid Dart: the '
            'authored pointer reaches the host as an interpolation of the '
            'top-level identifier `ref` and the generator reports the field\'s '
            'codec as unreadable. Offending literals: '
            '${liveDollarLiterals(emitted).join(', ')}\n$emitted',
      );
      // The same holds for the whole corpus: every emitted file, props, args,
      // scaffold and definition, is dollar-clean as written.
      for (final String label in <String>[
        for (final VendoredCatalog entry in kVendoredCatalogs) entry.gapKey,
        ...kDocuments.keys,
      ]) {
        final RoundTrip every = await roundTripFor(
          label,
          _corpusDocument(label),
        );
        for (final MapEntry<String, String> file
            in every.emission.files.entries) {
          expect(
            liveDollarLiterals(file.value),
            isEmpty,
            reason:
                '"$label": the emission of "${file.key}" carries a bare '
                r'`$` inside a literal: '
                '${liveDollarLiterals(file.value).join(', ')}',
          );
        }
      }
      // The host source the analyzer read is the emitted text verbatim, so the
      // escaped spelling is what the forward pipeline folded — the authored
      // pointer survives into the export on its own, with no repair.
      final String host = trip.hostFileEndingWith('gauge_component.dart');
      expect(
        host,
        contains(r"'\$ref'"),
        reason:
            'the completed host source must carry the escaped spelling the '
            'analyzer evaluated:\n$host',
      );
      expect(
        liveDollarLiterals(_declarationsOf(host)),
        isEmpty,
        reason:
            'completion no longer rewrites literals, so a bare \x24 here '
            'came from the emitter',
      );
      trip.requireComplete();
      // The fix is spelling only: the authored $ref pointer survives.
      final String exported = const JsonEncoder().convert(trip.mustExport);
      expect(
        exported,
        contains(r'#/$defs/Weight'),
        reason:
            'the emitter carries the authored pointer, it does not invent it',
      );
    });

    test('the emitter writes final props parameters', () async {
      // `prop_classifier.dart`'s `isPlainPropertyParameter` reads the keyword
      // from the AST (`node.finalKeyword != null`) and the reader rejects a
      // parameter without it, so an emitted declaration without `final` is not a
      // props surface the forward pipeline accepts at all.
      final RoundTrip trip = await roundTripFor('exotic', exoticDocument());
      final String emitted = trip.propsFileForComponent('Exotic');
      // Not vacuous: the exotic document is built entirely of `Object?` fields,
      // one of them required, so the keyword has to be written on both spellings.
      expect(
        emitted,
        contains('required final Object? metadata'),
        reason:
            'props_class_emitter.dart::_emitField must write the `final` '
            'keyword on a required parameter:\n$emitted',
      );
      expect(
        emitted,
        isNot(contains('required Object? metadata')),
        reason: 'the parameter must not be written without the keyword',
      );
      expect(
        propsParametersWithoutFinal(emitted),
        isEmpty,
        reason:
            'props_class_emitter.dart::_emitField left a props parameter '
            'without `final`; props_reader.dart::_read then fails the build '
            'with "The @A2uiGenProps class X declares the parameter y in an '
            'unsupported form: only plain `final` named parameters are props", '
            'so the surface cannot be read back at all. Offending lines: '
            '${propsParametersWithoutFinal(emitted).join('\n')}\n$emitted',
      );
      // The same holds for every props and args declaration the corpus emits.
      for (final String label in <String>[
        for (final VendoredCatalog entry in kVendoredCatalogs) entry.gapKey,
        ...kDocuments.keys,
      ]) {
        final RoundTrip every = await roundTripFor(
          label,
          _corpusDocument(label),
        );
        for (final MapEntry<String, String> file
            in every.emission.files.entries) {
          if (!file.key.endsWith('_props.dart') &&
              !file.key.endsWith('_args.dart')) {
            continue;
          }
          expect(
            propsParametersWithoutFinal(file.value),
            isEmpty,
            reason:
                '"$label": "${file.key}" declares a props parameter '
                'without `final`: '
                '${propsParametersWithoutFinal(file.value).join('\n')}',
          );
        }
      }
      final String host = trip.hostFileEndingWith('exotic_component.dart');
      expect(
        host,
        contains('required final Object? metadata'),
        reason:
            'the completed host source is the emitted text verbatim, so it '
            'carries the keyword the analyzer read',
      );
    });

    test('the corpus is exactly the round-tripping half plus the refused one', () async {
      // Every document that LOADS reaches the export — the emitted surface needs
      // no text repair for that any more — and the only corpus document that does
      // not is the one the lint gate refuses. A document moving between the two
      // lists has to be accounted for here, where the reason is stated, not
      // silently.
      final List<String> blocked = <String>[];
      for (final String label in <String>[
        for (final VendoredCatalog entry in kVendoredCatalogs) entry.gapKey,
        ...kDocuments.keys,
      ]) {
        final RoundTrip trip = await roundTripFor(
          label,
          _corpusDocument(label),
        );
        if (trip.blocked != null) blocked.add('$label: ${trip.blocked}');
      }
      expect(
        blocked,
        isEmpty,
        reason:
            'these documents never reached the export:\n${blocked.join('\n')}',
      );
      for (final MapEntry<String, String> entry
          in kDocumentsBlockedAtLoading.entries) {
        final RoundTrip trip = await roundTripFor(
          entry.key,
          kBlockedLoadingDocuments[entry.key]!(),
        );
        expect(
          trip.blocked?.stage,
          BlockedStage.loading,
          reason:
              '"${entry.key}" is listed as refused by the loader, but it '
              'loaded: ${trip.blocked ?? 'and reached the export'}',
        );
        expect(
          entry.value,
          contains('catalog_lint.dart'),
          reason: 'a refused document must name the rule that refuses it',
        );
      }
    });
  });

  group('the emitted surface needs host completion (why the loop is lossy)', () {
    test('the emitted props file is not a library on its own', () async {
      final RoundTrip trip = await roundTripFor('exotic', exoticDocument());
      final String props = trip.propsFileForComponent('Exotic');
      expect(
        props,
        isNot(contains('import ')),
        reason:
            'the emitted props file declares no imports, so '
            '@A2uiGenProps / A2uiRawCodec / the _\$ExoticProps mixin are '
            'unresolved until a host adds them (and a part file exists). '
            'When the emitter writes the imports and the part directive, '
            'delete this pin and simplify _completeProject.',
      );
      expect(
        props,
        isNot(contains('part ')),
        reason:
            'same as above: nothing declares the part file the props class '
            'needs for its _\$ExoticProps mixin',
      );
    });

    test('the emitted scaffold is directly readable for the new shape', () async {
      final RoundTrip trip = await roundTripFor('exotic', exoticDocument());
      final String scaffold =
          trip.emission.files['exotic_component.dart'] ?? '';

      // Step 3: The emitter now writes the correct base class name (\$ExoticComponent, not _\$ExoticComponent)
      // and includes a complete build method with named parameters instead of a TODO marker.
      expect(
        scaffold,
        contains('extends \$ExoticComponent'),
        reason:
            'props_class_emitter.dart::_componentScaffold now writes '
            'extends \$<Name>Component (the correct generated base name that '
            'PropsReader expects). The old shape wrote extends _\$<Name>Component '
            'which PropValidator rejected.',
      );

      // Verify the scaffold has a real build method, not a TODO placeholder.
      expect(
        scaffold,
        contains('static Widget build({'),
        reason:
            'Step 3: the emitter writes a complete build method with named '
            'parameters matching the props fields, plus service injections '
            '(BuildContext, A2uiGenNode). This makes the scaffold directly '
            'readable by PropsGenerator without host completion writing the '
            'method body.',
      );

      // Verify it's NOT using the old TODO pattern.
      expect(
        scaffold,
        isNot(contains('// TODO: implement build')),
        reason:
            'Step 3 replaced the old "// TODO: implement build" placeholder '
            'with a real build method signature. Host completion still merges '
            'imports and part directives but no longer needs to write the '
            'build/call bodies.',
      );
    });
  });

  group('the gap registry itself', () {
    test('every entry names a pattern and a reason that blames a file', () {
      expect(kGlobalGaps, isNotEmpty);
      for (final ExpectedGap gap in <ExpectedGap>[
        ...kGlobalGaps,
        for (final List<ExpectedGap> list in kGapsByDocument.values) ...list,
      ]) {
        expect(gap.id, isNotEmpty);
        expect(
          gap.reason.length,
          greaterThan(60),
          reason: 'gap ${gap.id} has no usable reason',
        );
        expect(
          gap.reason,
          matches(RegExp(r'\.dart|props_reader|_emitComponentFile')),
          reason: 'gap ${gap.id} must name the code at fault',
        );
        expect(
          gap.pointer.pattern,
          startsWith('^/'),
          reason: 'gap ${gap.id} must match a difference pointer',
        );
      }
    });

    test('no gap is declared twice for the same document', () {
      // [expectCleanRoundTrip] credits one gap per difference line and then
      // requires every declared id to have fired, so a duplicate id makes the
      // second copy unfireable and the test meaningless.
      kGapsByDocument.forEach((String label, List<ExpectedGap> gaps) {
        final List<String> ids = <ExpectedGap>[
          ...kGlobalGaps,
          ...gaps,
        ].map((ExpectedGap g) => g.id).toList();
        expect(
          ids.toSet().length,
          ids.length,
          reason: 'the entry for "$label" repeats a gap id: $ids',
        );
      });
    });

    test('a gap listed for a document is not hidden by an earlier entry', () {
      // [expectCleanRoundTrip] credits the FIRST matching entry, so a difference
      // line an earlier gap also matches is credited to it, and the later gap
      // fails to reproduce for a reason that has nothing to do with the pipeline.
      // Checked against the representative [kSamplePointers], not real diff
      // lines: what this pins is that the broad patterns do not swallow the
      // narrow ones.
      for (final ExpectedGap gap in kAllNamedGaps) {
        final List<String> claimed = kSamplePointers.entries
            .where(
              (MapEntry<String, String> e) => gap.pointer.hasMatch(e.value),
            )
            .map((MapEntry<String, String> e) => e.key)
            .toList();
        if (gap.id == kGapPropsTraitsNotRead.id) {
          // The umbrella gap must cover the component-level keys it names...
          expect(
            claimed,
            containsAll(<String>[
              'a component allOf',
              'a component type',
              'a component properties',
              'a component required',
              'a component keyword',
            ]),
            reason:
                'gap ${gap.id} is the umbrella for the flattened component '
                'schema; if it stops matching one of those the reason text is '
                'stale: $claimed',
          );
          continue;
        }
        expect(
          claimed,
          isNotEmpty,
          reason:
              'gap ${gap.id} matches none of the representative pointers, '
              'so its pattern names nothing the comparator can produce',
        );
      }
      // And within one document's list, no shape may be claimed by two gaps: the
      // second could never be credited. (`local-def-inlined` and
      // `catalog-defs-not-carried` do overlap as patterns, and that is fine —
      // they are never declared for the same document.)
      kGapsByDocument.forEach((String label, List<ExpectedGap> declared) {
        kSamplePointers.forEach((String shape, String line) {
          final Set<String> claimants =
              <ExpectedGap>[...kGlobalGaps, ...declared]
                  .where(
                    (ExpectedGap g) =>
                        g.pointer.hasMatch(line) &&
                        g.id != kGapPropsTraitsNotRead.id,
                  )
                  .map((ExpectedGap g) => g.id)
                  .toSet();
          expect(
            claimants.length,
            lessThan(2),
            reason:
                'for "$label", the pointer for "$shape" ($line) is claimed '
                'by ${claimants.join(', ')}: a document that loses both shapes '
                'credits only the first, so the second cannot reproduce and the '
                'registry fails for the wrong reason',
          );
        });
      });
    });

    test('no gap is declared for a document that is not in the corpus', () {
      final Set<String> corpus = <String>{
        ...kDocuments.keys,
        for (final VendoredCatalog entry in kVendoredCatalogs) entry.gapKey,
      };
      for (final String label in kGapsByDocument.keys) {
        expect(
          corpus,
          contains(label),
          reason:
              'kGapsByDocument names "$label", which no round-trip '
              'document produces',
        );
      }
    });

    test('every corpus document has a gap entry', () {
      final Set<String> declared = kGapsByDocument.keys.toSet();
      for (final String label in <String>[
        ...kDocuments.keys,
        for (final VendoredCatalog entry in kVendoredCatalogs) entry.gapKey,
      ]) {
        expect(
          declared,
          contains(label),
          reason:
              '"$label" has no kGapsByDocument entry: a clean round trip '
              'is allowed to list an empty gap list, but it must be stated',
        );
      }
    });
  });
}
