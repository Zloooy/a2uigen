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

const String kFixtureCatalogs = 'test/fixtures/catalogs';

const String kA2uiCheckout = '../../a2ui';

class VendoredCatalog {
  const VendoredCatalog({
    required this.name,
    required this.gapKey,
    required this.fixture,
    required this.upstream,
  });

  final String name;

  final String gapKey;

  final String fixture;

  final String upstream;

  String get copyCommand =>
      'cp ${p.relative(upstream, from: kFixtureCatalogs)} '
      '${p.basename(fixture)}';
}

const String kBasicV1Label = 'basic v1';

const String kBasicV09Label = 'basic v0.9';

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

String vendoredPath(VendoredCatalog entry) {
  final io.File fixture = io.File(entry.fixture);
  if (fixture.existsSync()) return fixture.path;
  throw StateError(
    'the vendored fixture "${entry.fixture}" is missing; the published-catalog '
    'round trips need the committed fixtures in $kFixtureCatalogs '
    '(see $kFixtureCatalogs/NOTICE and test/fixtures/catalogs/vendor.dart)',
  );
}

String syntheticId(String base) =>
    'https://example.com/catalogs/$base/catalog.json';

String baseOf(Map<String, Object?> document) {
  final List<String> segments = Uri.parse(document['catalogId']! as String)
      .pathSegments
      .where((String s) => s.isNotEmpty)
      .toList();
  if (segments.length >= 2) return segments[segments.length - 2];
  return segments.isEmpty ? 'catalog' : segments.first;
}

const String kSchemaDialect = 'https://json-schema.org/draft/2020-12/schema';

const Map<String, Object?> kWeightDef = <String, Object?>{
  'type': 'number',
  'description':
      "The relative weight of this component within a Row or Column. This is "
      "similar to the CSS 'flex-grow' property. Note: this may ONLY be set "
      "when the component is a direct descendant of a Row or Column.",
};

const Map<String, Object?> kWeightProperty = <String, Object?>{
  r'$ref': r'#/$defs/Weight',
};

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

Map<String, Object?> commonTypeProp(String commonType, String description) {
  return <String, Object?>{
    r'$ref': 'common_types.json#/\$defs/$commonType',
    'description': description,
  };
}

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

const Map<String, Object?> kComponentCommonMember = <String, Object?>{
  r'$ref': r'common_types.json#/$defs/ComponentCommon',
};

const Map<String, Object?> kCheckableMember = <String, Object?>{
  r'$ref': r'common_types.json#/$defs/Checkable',
};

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
        'properties': <String, Object?>{...argProperties, ...?optionalArgs},
        'required': <Object?>[...requiredArgs],
        'unevaluatedProperties': false,
        'anyOf': ?argsAnyOf,
      },
    },
    'required': <Object?>['@call', 'args'],
  };
}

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

const String kUnknownKey = 'x-a2uigen-round-trip';

const Map<String, Object?> kUnknownValue = <String, Object?>{
  'provenance': 's3.4',
};

Map<String, Object?> unknownTopLevelKeyDocument() => syntheticDocument(
  base: 'unknown_key',
  components: _tagComponents(),
  extra: const <String, Object?>{kUnknownKey: kUnknownValue},
);

Map<String, Object?> traitsRouteDocument() =>
    syntheticDocument(base: 'traits_route', components: _tagComponents());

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

const String kLocalDefName = 'LedgerRows';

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

const String kExactInstructions = 'Emit exactly one Panel and call greet once.';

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

const Map<String, String> kExoticFields = <String, String>{
  'metadata': 'map with additionalProperties',
  'pair': 'tuple with prefixItems',
  'choice': 'oneOf of two concrete types',
};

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

final Map<String, Map<String, Object?> Function()> kDocuments =
    <String, Map<String, Object?> Function()>{
      'all_of_order': allOfOrderDocument,
      'unevaluated': unevaluatedPropertiesDocument,
      'traits_route': traitsRouteDocument,
      'local_defs': localDefsDocument,
      'function_instructions': functionWithInstructionsDocument,
      'exotic': exoticDocument,
    };

final Map<String, String> kDocumentsBlockedAtLoading = <String, String>{
  'unknown_key':
      'lintCatalog (a2ui_cli catalog_lint.dart::_v1AllowedRootKeys) refuses any '
      'root key outside its allow list, so an unknown top-level key cannot '
      'enter the loop from a document',
};

class ExpectedGap {
  const ExpectedGap({
    required this.id,
    required this.pointer,
    required this.reason,
  });

  final String id;

  final RegExp pointer;

  final String reason;
}

final List<ExpectedGap> kGlobalGaps = <ExpectedGap>[kGapInstructionsAssembled];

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

final ExpectedGap kGapFunctionDescriptionDropped = ExpectedGap(
  id: 'function-description-dropped',
  pointer: RegExp(r'^/functions/[^/]+/description:'),
  reason:
      'props_class_emitter.dart::_functionScaffold emits '
      '@A2uiGenFunction(\'<name>\') with no description: (and no '
      'allowedCallers: or requiresUserActivation:), so the authored function '
      'description has no route back out.',
);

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

final ExpectedGap kGapComponentKeywordDropped = ExpectedGap(
  id: 'component-keyword-dropped',
  pointer: RegExp(
    r'^/components/[^/]+/(unevaluatedProperties|additionalProperties):',
  ),
  reason:
      'props_class_emitter.dart: _traitsForSplit only emits traits for an allOf '
      'split, so a non-allOf component keyword is not carried into the annotation.',
);

final ExpectedGap kGapAllOfMemberWeightAdded = ExpectedGap(
  id: 'allof-member-weight-added',
  pointer: RegExp(r'^/components/[^/]+/allOf/\d+/properties/weight:'),
  reason:
      'schema_assembler.dart: when emitting D17 allOf form the component weight '
      'property is placed inside the field-bearing allOf member.',
);

final ExpectedGap kGapComponentTypeDropped = ExpectedGap(
  id: 'component-type-dropped',
  pointer: RegExp(r'^/components/[^/]+/type:'),
  reason:
      'schema_assembler.dart: _applyTraits emits the D17 allOf form (no top-level '
      'type/properties/required) when traits contain allOf. The authored '
      'component had type:object at top level, which is now omitted.',
);

final ExpectedGap kGapAllOfMemberRequiredOrder = ExpectedGap(
  id: 'allof-member-required-order',
  pointer: RegExp(r'^/components/[^/]+/allOf/\d+/required/\d+:'),
  reason:
      'schema_assembler.dart: the field-bearing allOf member keeps the same '
      'required entries but in declaration/field order, not the authored order.',
);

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

final ExpectedGap kGapIdNotWritten = ExpectedGap(
  id: 'dollar-id-not-written',
  pointer: RegExp(r'^/\$id:'),
  reason:
      'catalog_json_export.dart::_buildDocument constructs a core.Catalog in '
      'code, which declares no schema \x24id (only Catalog.fromJson records '
      'one), so a published catalog\x27s \x24id — which equals its catalogId — '
      'is dropped on export.',
);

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

final ExpectedGap kGapProtocolVersionInvented = ExpectedGap(
  id: 'protocol-version-invented',
  pointer: RegExp(r'^/protocolVersion:'),
  reason:
      'props_class_emitter.dart::_catalogDefinitionFile line 1035 emits '
      'protocolVersion: \'v0_9\' (the enum name is the wire string "0.9") for a '
      'document that declares no protocolVersion at all, so the export writes a '
      'key the input does not have.',
);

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

final List<ExpectedGap> kGapsPinnedOutsideD2 = <ExpectedGap>[
  kGapCatalogTraitsNotEmitted,
];

List<ExpectedGap> get kAllNamedGaps => <ExpectedGap>[
  ...kGlobalGaps,
  ...kGapsPinnedOutsideD2,
  for (final List<ExpectedGap> list in kGapsByDocument.values) ...list,
];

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

List<ExpectedGap> gapsFor(String label) => <ExpectedGap>[
  ...kGlobalGaps,
  ...?kGapsByDocument[label],
];

class RoundTrip {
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

  final String label;

  final Map<String, Object?> input;

  final CatalogEmission emission;

  final Map<String, String> hostSources;

  final Map<String, Object?> exported;

  final List<String> warnings;

  final List<String> coverage;

  final PropsCoverageReport counters;

  final DocumentBlocked? blocked;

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

  bool get isComplete => blocked == null;

  void requireComplete() {
    final DocumentBlocked? blocker = blocked;
    if (blocker != null) {
      fail(blocker.toString());
    }
  }

  Map<String, Object?> get mustExport {
    requireComplete();
    return exported;
  }

  String propsFileForComponent(String name) =>
      propsFile('${_snake(name)}_props.dart');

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

final Map<String, Map<String, Object?> Function()> kBlockedLoadingDocuments =
    <String, Map<String, Object?> Function()>{
      'unknown_key': unknownTopLevelKeyDocument,
    };

Future<RoundTrip> roundTripFor(String label, Map<String, Object?> document) {
  return _runs.putIfAbsent(label, () => _runRoundTrip(label, document));
}

enum BlockedStage { loading }

class DocumentBlocked implements Exception {
  DocumentBlocked({
    required this.label,
    required this.stage,
    required this.diagnostic,
    required this.cause,
    required this.pointer,
  });

  final String label;

  final BlockedStage stage;

  final String diagnostic;

  final String cause;

  final String pointer;

  @override
  String toString() =>
      '"$label" is blocked at ${stage.name}: $cause\n'
      'at $pointer\n$diagnostic';
}

Future<RoundTrip> _runRoundTrip(
  String label,
  Map<String, Object?> document, {
  String Function(String source)? rewriteDefinition,
}) async {
  final String inputJson = jsonEncode(document);

  final Map<String, String> written = <String, String>{};
  final List<String> stderr = <String>[];
  final List<String> coverage = <String>[];
  final LoadedCatalog? loaded = loadCatalogDocument(
    inputJson,
    path: 'in/$label.json',
    stderr: stderr.add,
  );
  if (loaded == null) {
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

  try {
    await _writePartFiles(project.path, host);
  } on Object catch (error) {
    _dumpFailure(label, 'parts', '$error');
    throw StateError('generating the part files of "$label" failed: $error');
  }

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

const String kDumpRoot = 'build/rt-dump';

void _dump(String label, Map<String, String> sources) {
  sources.forEach((String relative, String contents) {
    final io.File file = io.File(p.join(kDumpRoot, label, relative));
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(contents);
  });
}

void _dumpFailure(String label, String stage, String message) {
  final io.File file = io.File(p.join(kDumpRoot, '$label.failure.txt'));
  file.parent.createSync(recursive: true);
  file.writeAsStringSync('[$stage]\n$message\n');
}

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

String _codecShellsFor(Map<String, String> written) => '';

const String importCodecHost =
    "import 'package:a2uigen_annotation/a2uigen_annotation.dart';\n"
    "import 'package:a2ui_core/a2ui_core.dart';\n"
    "import 'a2ui_host_shells.dart';";

Map<String, String> _completeProject(
  Map<String, String> written,
  Map<String, Object?> document, {
  String Function(String source)? rewriteDefinition,
}) {
  final Map<String, String> sources = <String, String>{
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
      continue;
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

String _relativeImportsOf(String source) {
  final List<String> imports = <String>[
    for (final String line in source.split('\n'))
      if (line.trimLeft().startsWith("import '") && !line.contains('package:'))
        line,
  ];
  return imports.isEmpty ? '' : '${imports.join('\n')}\n';
}

String _hostFile(String body) =>
    '// Round-trip host surface: the emitted props/args declarations, with the\n'
    '// completion the emitted files cannot compile without (see '
    '_completeProject).\n'
    '// ignore_for_file: type=lint, unused_import\n\n'
    '$body';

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

final RegExp kSingleQuotedLiteral = RegExp(r"'((?:[^'\\]|\\.)*)'");

final RegExp kLiveDollar = RegExp(r'(?<!\\)\$');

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
    if (end == -1) return rest.trimLeft();
    rest = rest.substring(end + 1).trimLeft();
  }
  return rest;
}

String _completedComponent({
  required String scaffold,
  required String propsClassName,
  required String componentClassName,
  required String propsSource,
}) {
  final List<String> propFields = _extractPropFieldNames(propsSource);

  String body = scaffold.replaceAll(
    'extends _\$$componentClassName',
    'extends \$$componentClassName',
  );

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

String _completedFunction({
  required String scaffold,
  required String argsClassName,
  required String functionClassName,
  required String dartReturnType,
  required String argsSource,
}) {
  final bool isVoid = dartReturnType == 'void';

  final List<String> argFields = _extractArgFieldNames(argsSource);

  String body = scaffold.replaceAll(
    'extends _\$$functionClassName',
    'extends \$$functionClassName',
  );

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

String _hostReturnTypeShells(Map<String, Object?> document) {
  final Map<String, String> shells = hostReturnTypeShells(document);
  return shells.values.join('\n');
}

List<String> _extractPropFieldNames(String propsSource) {
  final List<String> fields = <String>[];

  bool insideProps = false;
  for (final String line in propsSource.split('\n')) {
    final String trimmed = line.trimLeft();

    if (!insideProps) {
      if (trimmed.startsWith('abstract class ') && trimmed.contains('({')) {
        insideProps = true;
      }
      continue;
    }

    if (trimmed.startsWith('})')) {
      break;
    }

    if (trimmed.isEmpty ||
        trimmed.startsWith('//') ||
        trimmed.startsWith('@A2uiGenProp(')) {
      continue;
    }

    String paramLine = trimmed;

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

    paramLine = paramLine.replaceAll(RegExp(r'^required\s+'), '');
    paramLine = paramLine.replaceAll(RegExp(r'^final\s+'), '');
    paramLine = paramLine.replaceAll(RegExp(r',\s*$'), '');
    paramLine = paramLine.replaceAll(RegExp(r'\s*=.*$'), '');

    if (paramLine.isNotEmpty) {
      fields.add(paramLine);
    }
  }

  return fields;
}

List<String> _extractArgFieldNames(String argsSource) {
  return _extractPropFieldNames(argsSource);
}

Object? _declaredReturnType(Map<String, Object?> definition) {
  final Object? top = definition['returnType'];
  if (top != null) return top;
  final Object? properties = definition['properties'];
  if (properties is! Map) return null;
  final Object? node = properties['returnType'];
  if (node is Map) return node['const'];
  return node;
}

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

    shells[className] =
        '/// Shell for the document-declared return type "$declared".\n'
        'class $className {\n'
        '  const $className();\n'
        '}\n';
  }
  return shells;
}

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

int _stage(String relative) {
  if (relative.endsWith('_props.dart') || relative.endsWith('_args.dart')) {
    return 0;
  }
  if (relative.endsWith('_catalog_definition.dart')) return 2;
  return 1;
}

String _partPathOf(String projectPath, String relative) {
  final String hostPath = p.join(projectPath, relative);
  return '${hostPath.substring(0, hostPath.length - '.dart'.length)}'
      '.a2ui.g.dart';
}

String _partEnvelope(String hostStem, String body) =>
    '// GENERATED CODE - DO NOT MODIFY BY HAND\n'
    '// dart format width=80\n\n'
    "part of '$hostStem.dart';\n\n"
    '$body\n';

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

const String kAbsent = '<absent>';

String _brief(Object? value) {
  final String text = value is String ? value : jsonEncode(value);
  return text.length <= 120 ? text : '${text.substring(0, 117)}...';
}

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

String _firstMatch(String source, RegExp pattern, String file) {
  final RegExpMatch? match = pattern.firstMatch(source);
  if (match == null) {
    throw StateError('"$file" does not declare ${pattern.pattern}:\n$source');
  }
  return match.group(1)!;
}

String _stem(String fileName) =>
    fileName.substring(0, fileName.length - '.dart'.length);

String _siblingFile(Map<String, String> files, String name, String suffix) {
  final String stem = _stem(name)
      .replaceAll(RegExp(r'_(component|function)$'), '');
  for (final String candidate in <String>['$stem$suffix', 'lib/$stem$suffix']) {
    final String? source = files[candidate];
    if (source != null) return source;
  }
  return '';
}

String _snake(String value) {
  return value
      .replaceAllMapped(
        RegExp(r'([a-z0-9])([A-Z])'),
        (Match m) => '${m[1]}_${m[2]!}',
      )
      .toLowerCase();
}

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

String dartMapLiteral(Map<String, Object?> value) =>
    jsonEncode(value).replaceAll(r'$', r'\$');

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
    test('the emitter escapes every dollar inside a literal', () async {
      final RoundTrip trip = await roundTripFor(
        'all_of_order',
        allOfOrderDocument(),
      );
      final String emitted = trip.propsFileForComponent('Gauge');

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

      final String exported = const JsonEncoder().convert(trip.mustExport);
      expect(
        exported,
        contains(r'#/$defs/Weight'),
        reason:
            'the emitter carries the authored pointer, it does not invent it',
      );
    });

    test('the emitter writes final props parameters', () async {
      final RoundTrip trip = await roundTripFor('exotic', exoticDocument());
      final String emitted = trip.propsFileForComponent('Exotic');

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

  group(
    'the emitted surface needs host completion (why the loop is lossy)',
    () {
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

      test(
        'the emitted scaffold is directly readable for the new shape',
        () async {
          final RoundTrip trip = await roundTripFor('exotic', exoticDocument());
          final String scaffold =
              trip.emission.files['exotic_component.dart'] ?? '';

          expect(
            scaffold,
            contains('extends \$ExoticComponent'),
            reason:
                'props_class_emitter.dart::_componentScaffold writes '
                'extends \$<Name>Component, the generated base name PropsReader expects.',
          );

          expect(
            scaffold,
            contains('static Widget build({'),
            reason:
                'The emitter writes a complete build method with named parameters '
                'and service injections (BuildContext, A2uiGenNode), so host '
                'completion does not need to write the method body.',
          );

          expect(
            scaffold,
            isNot(contains('// TODO: implement build')),
            reason:
                'The scaffold contains a real build method signature; host '
                'completion only merges imports and part directives.',
          );
        },
      );
    },
  );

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
      for (final ExpectedGap gap in kAllNamedGaps) {
        final List<String> claimed = kSamplePointers.entries
            .where(
              (MapEntry<String, String> e) => gap.pointer.hasMatch(e.value),
            )
            .map((MapEntry<String, String> e) => e.key)
            .toList();
        if (gap.id == kGapPropsTraitsNotRead.id) {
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
