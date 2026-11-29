/// Contract tests for the old schema→props CLI (`PropsClassEmitter` +
/// `propsFromSchema`).
///
/// `PropsClassEmitter.emitComponent` returns the complete, import-free Dart
/// source of one generated file: the `@A2uiGenProps()` class in the
/// primary-constructor shape, one nested class per object / array-of-object
/// property, and one enum class per enumerated property (component-prefixed
/// `<Pascal(base)><Pascal(field)>Choice`, no arity limit, member names
/// sanitized: reserved words / leading digits / collisions get `_`). The
/// annotations and ref types are expected to be visible in the host library,
/// so the source resolves against the stand-ins below and `PropsReader` reads
/// it back unchanged.
///
/// `propsFromSchema(args, {read, write, stderr})` is the CLI's pure run
/// function (never touches `dart:io`); it returns 0 on success and non-zero on
/// any usage or input error, writing the message to `stderr`.
///
/// Emission rules pinned here: `component` is skipped as a field (the schema
/// emitter re-emits the discriminator); `weight` is skipped with an omission
/// comment; writable recovery comes from the `--writable` option or the
/// `value` + `Checkable`-ref heuristic (never from a bare `Dynamic*`); an
/// unclassifiable property is skipped with a comment; a bare object property
/// emits a single nested class, an array of objects a `List<Nested>`.
///
/// CLI args: `--schema <path>` (.json or .dart, folded with
/// `SchemaEvaluator`), `--out <dir>` (writes
/// `p.join(out, '<snake_case(component)>_props.dart')`), `--writable` and
/// `--name` (optional). Missing/unknown args and unreadable files exit
/// non-zero with usage or the path on stderr.
library;

import 'dart:io' as io;

import 'package:a2uigen/src/element_reader.dart';
import 'package:a2uigen/src/props_class_emitter.dart';
import 'package:a2uigen/src/props_model.dart';
import 'package:a2uigen/src/props_reader.dart';
import 'package:a2uigen/src/schema_eval.dart';
import 'package:a2uigen/src/schema_introspect.dart';
import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/file_system/physical_file_system.dart';
import 'package:collection/collection.dart';
import 'package:flutter_test/flutter_test.dart';

import 'synthetic_library.dart';

// -----------------------------------------------------------------------------
// Golden fixtures copied verbatim from the SDK
// (a2ui_core-0.7.0/lib/src/basic_catalog/v1_0/catalog.g.dart)
// -----------------------------------------------------------------------------

/// The published `Text` schema in the `$ref` form
/// (`catalog.g.dart` lines 31–61).
///
/// The published wire spells `text` as a bare `{'$ref': ...}`; the shared
/// classifier reads a bare `$ref` with no inline union as
/// `PropKind.unknown`, so the fixture carries the `DynamicString` union inline
/// (the `schema_eval.dart` spelling) beside the property-level `$ref` marker.
/// The wire-form-equivalence test pins this against the `commonTypesRef`
/// spelling.
const Map<String, Object?> kTextSchemaRefForm = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'component': <String, Object?>{'const': 'Text'},
    'text': <String, Object?>{
      ...kDynamicString,
      r'$ref': r'common_types.json#/$defs/DynamicString',
      'description': 'The text content to display. While simple Markdown formatting is supported (i.e. without HTML, images, or links), utilizing dedicated UI components is generally preferred for a richer and more structured presentation.',
    },
    'variant': <String, Object?>{
      'type': 'string',
      'description': 'A hint for the base text style.',
      'enum': <Object?>['caption', 'body'],
      'default': 'body',
    },
    'weight': <String, Object?>{
      'type': 'number',
      'description': "The relative weight of this component within a Row or Column. This is similar to the CSS 'flex-grow' property. Note: this may ONLY be set when the component is a direct descendant of a Row or Column.",
      'catalogDefRef': r'#/$defs/Weight',
    },
  },
  'required': <Object?>['component', 'text'],
};

/// [kTextSchemaRefForm] with the `text` property in the **marker form**
/// (`commonTypesRef` instead of `$ref`) — the identical union, only the
/// reference spelling differs, so the wire-form-equivalence test pins that
/// the CLI does not distinguish the two.
Map<String, Object?> kTextSchemaMarkerForm() {
  final Map<String, Object?> props = Map<String, Object?>.from(
    kTextSchemaRefForm['properties']! as Map<String, Object?>,
  );
  props['text'] = <String, Object?>{
    ...dynamicString(),
    'commonTypesRef': 'common_types.json#/\$defs/DynamicString',
    'description': 'The text content to display. While simple Markdown formatting is supported (i.e. without HTML, images, or links), utilizing dedicated UI components is generally preferred for a richer and more structured presentation.',
  };
  return <String, Object?>{...kTextSchemaRefForm, 'properties': props};
}

/// The published `CheckBox` own branch (`catalog.g.dart` lines 683–710);
/// the `Checkable` mixin contributes only `checks`, which the props class does
/// not model. Like [kTextSchemaRefForm], the bare-`$ref` properties carry the
/// inline `Dynamic*` union so the classifier sees a concrete member (see the
/// note on [kTextSchemaRefForm]).
const Map<String, Object?> kCheckBoxOwnBranch = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'component': <String, Object?>{'const': 'CheckBox'},
    'label': <String, Object?>{
      ...kDynamicString,
      r'$ref': r'common_types.json#/$defs/DynamicString',
      'description': 'The text to display next to the checkbox.',
    },
    'value': <String, Object?>{
      ...kDynamicBoolean,
      r'$ref': r'common_types.json#/$defs/DynamicBoolean',
      'description': 'The current state of the checkbox (true for checked, false for unchecked).',
    },
    'weight': <String, Object?>{
      'type': 'number',
      'description': "The relative weight of this component within a Row or Column. This is similar to the CSS 'flex-grow' property. Note: this may ONLY be set when the component is a direct descendant of a Row or Column.",
      'catalogDefRef': r'#/$defs/Weight',
    },
  },
  'required': <Object?>['component', 'label', 'value'],
};

/// The published CheckBox schema: the `Checkable` `$ref` plus the own branch.
Map<String, Object?> kCheckBoxSchema() => <String, Object?>{
  'type': 'object',
  'allOf': <Object?>[
    <String, Object?>{r'$ref': r'common_types.json#/$defs/Checkable'},
    kCheckBoxOwnBranch,
  ],
};

/// The published `TextField` own branch (`catalog.g.dart` lines 624–673) —
/// the second Checkable input component. Like [kTextSchemaRefForm], the
/// bare-`$ref` properties carry the inline `Dynamic*` union (see the note on
/// [kCheckBoxOwnBranch]).
const Map<String, Object?> kTextFieldOwnBranch = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'component': <String, Object?>{'const': 'TextField'},
    'label': <String, Object?>{
      ...kDynamicString,
      r'$ref': r'common_types.json#/$defs/DynamicString',
      'description': 'The text label for the input field.',
    },
    'value': <String, Object?>{
      ...kDynamicString,
      r'$ref': r'common_types.json#/$defs/DynamicString',
      'description': 'The value of the text field.',
    },
    'placeholder': <String, Object?>{
      ...kDynamicString,
      r'$ref': r'common_types.json#/$defs/DynamicString',
      'description': 'The placeholder text for the input field.',
    },
    'variant': <String, Object?>{
      'type': 'string',
      'description': 'The type of input field to display.',
      'enum': <Object?>['longText', 'number', 'shortText', 'obscured'],
      'default': 'shortText',
    },
    'weight': <String, Object?>{
      'type': 'number',
      'description': "The relative weight of this component within a Row or Column. This is similar to the CSS 'flex-grow' property. Note: this may ONLY be set when the component is a direct descendant of a Row or Column.",
      'catalogDefRef': r'#/$defs/Weight',
    },
  },
  'required': <Object?>['component', 'label', 'value'],
};

/// The published TextField schema: the `Checkable` `$ref` plus the own branch.
Map<String, Object?> kTextFieldSchema() => <String, Object?>{
  'type': 'object',
  'allOf': <Object?>[
    <String, Object?>{r'$ref': r'common_types.json#/$defs/Checkable'},
    kTextFieldOwnBranch,
  ],
};

/// The published `Tabs` schema (`catalog.g.dart` lines 469–510) — the
/// array-of-object fixture. Like [kTextSchemaRefForm], the nested item's
/// bare-`$ref` properties carry the inline union (see the note on
/// [kCheckBoxOwnBranch]).
const Map<String, Object?> kTabsSchema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'component': <String, Object?>{'const': 'Tabs'},
    'tabs': <String, Object?>{
      'type': 'array',
      'description': 'An array of objects, where each object defines a tab with a title and a child component.',
      'minItems': 1,
      'items': <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'title': <String, Object?>{
            'description': 'The tab title.',
            ...kDynamicString,
            r'$ref': r'common_types.json#/$defs/DynamicString',
          },
          'child': <String, Object?>{
            ...kChildUnion,
            r'$ref': r'common_types.json#/$defs/Child',
            'description': 'The ID of the child component.',
          },
        },
        'required': <Object?>['title', 'child'],
        'additionalProperties': false,
      },
    },
    'weight': <String, Object?>{
      'type': 'number',
      'description': "The relative weight of this component within a Row or Column. This is similar to the CSS 'flex-grow' property. Note: this may ONLY be set when the component is a direct descendant of a Row or Column.",
      'catalogDefRef': r'#/$defs/Weight',
    },
  },
  'required': <Object?>['component', 'tabs'],
};

// -----------------------------------------------------------------------------
// Marker-form building blocks (mirrors schema_eval_test.dart /
// schema_emitter_test.dart's helpers, copied in-file per the test convention).
// Function-based where needed so the const fixtures can spread them.
// -----------------------------------------------------------------------------

/// The `commonTypesRef` marker as `a2ui_core`'s `_withRef` writes it
/// (a function: const call sites inline the marker map literally).
Map<String, Object?> ref(String name) => <String, Object?>{
  'commonTypesRef': 'common_types.json#/\$defs/$name',
};

/// The `DataBinding` member of a Dynamic* union.
const Map<String, Object?> kBinding = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    '@path': <String, Object?>{'type': 'string'},
  },
  'required': <Object?>['@path'],
  'commonTypesRef': 'common_types.json#/\$defs/DataBinding',
};

/// The `FunctionCall` member of a Dynamic* union.
const Map<String, Object?> kCall = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    '@call': <String, Object?>{'type': 'string'},
  },
  'required': <Object?>['@call'],
  'commonTypesRef': 'common_types.json#/\$defs/FunctionCall',
};

/// The `CommonSchemasV1.dynamicString` shape.
const Map<String, Object?> kDynamicString = <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{'type': 'string'},
    kBinding,
    kCall,
  ],
  'commonTypesRef': 'common_types.json#/\$defs/DynamicString',
};

/// The `CommonSchemasV1.dynamicBoolean` shape.
const Map<String, Object?> kDynamicBoolean = <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{'type': 'boolean'},
    kBinding,
    kCall,
  ],
  'commonTypesRef': 'common_types.json#/\$defs/DynamicBoolean',
};

/// The `CommonSchemasV1.dynamicStringList` shape.
const Map<String, Object?> kDynamicStringList = <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{
      'type': 'array',
      'items': <String, Object?>{'type': 'string'},
    },
    kBinding,
    kCall,
  ],
  'commonTypesRef': 'common_types.json#/\$defs/DynamicStringList',
};

/// The `ChildList` union as `schema_eval.dart`'s fallback spells it.
const Map<String, Object?> kChildList = <String, Object?>{
  'anyOf': <Object?>[
    <String, Object?>{
      'type': 'array',
      'items': <String, Object?>{
        'commonTypesRef': 'common_types.json#/\$defs/ComponentId',
      },
    },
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
  'commonTypesRef': 'common_types.json#/\$defs/ChildList',
};

/// The `Action` union as `schema_eval.dart`'s fallback spells it.
const Map<String, Object?> kAction = <String, Object?>{
  'anyOf': <Object?>[
    <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'event': <String, Object?>{'type': 'object'},
      },
      'required': <Object?>['event'],
    },
    <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{'functionCall': kCall},
      'required': <Object?>['functionCall'],
    },
  ],
  'commonTypesRef': 'common_types.json#/\$defs/Action',
};

/// The `DynamicNumber` shape (the sibling of [kDynamicString]/[kDynamicBoolean]/
/// [kDynamicStringList], for fixtures that need it).
const Map<String, Object?> kDynamicNumber = <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{'type': 'number'},
    kBinding,
    kCall,
  ],
  'commonTypesRef': 'common_types.json#/\$defs/DynamicNumber',
};

/// The `Child` union as `schema_eval.dart`'s fallback spells it: the inline
/// expansion the fixtures must carry so the classifier sees a concrete member
/// instead of `PropKind.unknown`. [kChild] is the bare-marker shorthand the
/// published wire carries.
const Map<String, Object?> kChildUnion = <String, Object?>{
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
};

/// The `child` member: a bare marker map.
const Map<String, Object?> kChild = <String, Object?>{
  'commonTypesRef': 'common_types.json#/\$defs/Child',
};

/// The `DataBinding` member of a Dynamic* union (function spelling).
Map<String, Object?> binding() => kBinding;

/// The `FunctionCall` member of a Dynamic* union (function spelling).
Map<String, Object?> call() => kCall;

/// The `CommonSchemasV1.dynamicString` shape (function spelling).
Map<String, Object?> dynamicString() => kDynamicString;

/// The `CommonSchemasV1.dynamicBoolean` shape (function spelling).
Map<String, Object?> dynamicBoolean() => kDynamicBoolean;

/// The `CommonSchemasV1.dynamicStringList` shape (function spelling).
Map<String, Object?> dynamicStringList() => kDynamicStringList;

/// The `ChildList` union as `schema_eval.dart`'s fallback spells it
/// (function spelling).
Map<String, Object?> childList() => kChildList;

/// The `Action` union as `schema_eval.dart`'s fallback spells it
/// (function spelling).
Map<String, Object?> action() => kAction;

/// The `child` member: a bare marker map (function spelling).
Map<String, Object?> child() => kChild;

/// The `Child` union with an inline concrete member (function spelling of
/// [kChildUnion]).
Map<String, Object?> childUnion() => kChildUnion;

/// A synthetic component schema exercising every classification route in one
/// props class, including an unclassifiable property (`opaque`) the CLI must
/// skip with a comment.
Map<String, Object?> kKitchenSinkSchema() => <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'component': <String, Object?>{'const': 'KitchenSink'},
    'title': <String, Object?>{
      ...dynamicString(),
      'description': 'The heading.',
    },
    'align': <String, Object?>{
      'type': 'string',
      'description': 'Horizontal alignment.',
      'enum': <Object?>['left', 'center', 'right'],
      'default': 'left',
    },
    'tags': <String, Object?>{...dynamicStringList()},
    'query': <String, Object?>{
      ...dynamicString(),
      'description': 'The search query (writes back).',
    },
    'header': <String, Object?>{...childUnion()},
    'children': <String, Object?>{...childList()},
    'onTap': <String, Object?>{...action()},
    'meta': <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'key': <String, Object?>{'type': 'string'},
        'size': <String, Object?>{'type': 'number'},
      },
      'required': <Object?>['key'],
    },
    'rows': <String, Object?>{
      'type': 'array',
      'items': <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'label': <String, Object?>{'type': 'string'},
          'enabled': <String, Object?>{'type': 'boolean'},
        },
      },
    },
    'opaque': <String, Object?>{
      'oneOf': <Object?>[binding(), call()],
    },
  },
  'required': <Object?>['component', 'title', 'children'],
};

/// The published `Column.justify` wire values (seven — the list that forced
/// the now-deleted wide-`A2uiEnum` workaround).
const List<String> kColumnJustifyValues = <String>[
  'start',
  'center',
  'end',
  'spaceBetween',
  'spaceAround',
  'spaceEvenly',
  'stretch',
];

/// A component schema carrying the seven-value `justify` enum (no `default`):
/// the >5-values case the deleted arity workaround existed for.
Map<String, Object?> kColumnSchema() => <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'component': <String, Object?>{'const': 'Column'},
    'justify': <String, Object?>{
      'type': 'string',
      'description': 'Arranges the children along the main axis.',
      'enum': <Object?>[...kColumnJustifyValues],
    },
  },
  'required': <Object?>['component'],
};

/// The wire values of the sanitizing fixture: a reserved word, a leading
/// digit, and two values that sanitize to the same identifier.
const List<String> kWeirdEnumValues = <String>['class', '2fa', 'a-b', 'a_b'];

/// A component schema whose `mode` enum exercises the member-name sanitizing
/// rules: `class` → `class_`, `2fa` → `_2fa`, and `a-b`/`a_b` collide at
/// `a_b` so the second takes the `_` suffix.
Map<String, Object?> kWeirdEnumSchema() => <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'component': <String, Object?>{'const': 'Weird'},
    'mode': <String, Object?>{
      'type': 'string',
      'description': 'A name-hostile enum.',
      'enum': <Object?>[...kWeirdEnumValues],
    },
  },
  'required': <Object?>['component'],
};

/// A component schema with a `choice` enum, used by the component-prefixing
/// fixture: emitting it under two component names must produce two
/// component-prefixed enum classes that never collide.
Map<String, Object?> kChoiceSchema() => <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'component': <String, Object?>{'const': 'Placeholder'},
    'choice': <String, Object?>{
      'type': 'string',
      'enum': <Object?>['x', 'y'],
    },
  },
  'required': <Object?>['component'],
};

/// A component schema with two enum properties (`left`, `right`): each gets
/// its own component-prefixed enum class declaration in the same file.
Map<String, Object?> kTwoEnumSchema() => <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'component': <String, Object?>{'const': 'TwoEnums'},
    'left': <String, Object?>{
      'type': 'string',
      'enum': <Object?>['a1', 'a2'],
    },
    'right': <String, Object?>{
      'type': 'string',
      'enum': <Object?>['b1', 'b2', 'b3'],
    },
  },
  'required': <Object?>['component'],
};

/// A component schema whose nested object property (`panel`, a bare object)
/// carries an enum (`side`): the enum class is named from the component base
/// plus the nested class's Pascal-case (`Outer` + `panel` + `side` →
/// `OuterPanelSideChoice`) and declared in the same file.
Map<String, Object?> kNestedEnumSchema() => <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'component': <String, Object?>{'const': 'Outer'},
    'panel': <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'side': <String, Object?>{
          'type': 'string',
          'description': 'Which edge the panel docks to.',
          'enum': <Object?>['top', 'bottom'],
        },
      },
      'required': <Object?>['side'],
    },
  },
  'required': <Object?>['component'],
};

// -----------------------------------------------------------------------------
// Stand-ins for the generated source to resolve against
// -----------------------------------------------------------------------------

/// The SDK shells the `build` method signature mentions (empty shells: the
/// reader matches names, not members) plus the shared `$`-base parent shells.
/// The `ComponentImplementation` shell comes from the shared
/// `a2uiBaseStandIns` — it
/// must NOT be shadowed here (a bare shell shadowed the shared one and left
/// the concrete companion unresolvable).
const String _kBuildStandIns =
    '''
class BuildContext {}

class Widget {}

class ChildWidgetBuilder {}

$a2uiBaseStandIns
''';

/// The trusted-URI shells the round-trip host reads its refs from. Under the
/// canonical-URI harness the host is a real `package:` library, so a
/// host-declared same-named ref is a resolved impostor the classifier rejects
/// (`prop_classifier.dart`'s `_libraryIsTrusted`) — these declarations belong
/// under [kA2uiCoreUri] and the host imports them.
const String _kCoreRefStandIns =
    '''
$kA2uiCoreRefStandIns

class ComponentNode<T> {}

class NodeAction {}
''';

/// Resolves a round-trip host library beside the canonical-URI annotation
/// stand-ins and the trusted core file.
Future<LibraryElement> resolveEmitterHost(String hostSource) {
  return resolveSyntheticLibraryWith(
    <SyntheticFile>[
      const SyntheticFile(
        kA2uiAnnotationCanonicalUri,
        kCanonicalAnnotationStandIns,
      ),
      const SyntheticFile(
        kA2uiGenNodeCanonicalUri,
        kCanonicalA2uiGenNodeStandIn,
      ),
      const SyntheticFile(
        'package:a2uigen_annotation/a2uigen_annotation.dart',
        kCanonicalAnnotationBarrel,
      ),
      const SyntheticFile(
        kA2uiCoreUri,
        '$_kCoreRefStandIns\n$a2uiBaseStandIns',
      ),
      SyntheticFile(
        'package:my_app/lib/synthetic.dart',
        hostSource,
        importsCanonicalAnnotations: true,
      ),
    ],
    entryUri: 'package:my_app/lib/synthetic.dart',
    fullyResolveAllFiles: true,
  );
}

/// Resolves a round-trip host library beside the TYPED canonical-URI
/// stand-ins. `A2uiGenRef` must live in the canonical file: the ref fold is
/// checker-gated (`const_eval.dart`'s `a2uiRefChecker`), so a host-declared
/// `A2uiGenRef` never folds.
Future<LibraryElement> resolveTypedEmitterHost(String hostSource) {
  return resolveSyntheticLibraryWith(
    <SyntheticFile>[
      SyntheticFile(kA2uiAnnotationCanonicalUri, _kTypedCanonicalStandIns),
      const SyntheticFile(
        kA2uiGenNodeCanonicalUri,
        kCanonicalA2uiGenNodeStandIn,
      ),
      const SyntheticFile(
        'package:a2uigen_annotation/a2uigen_annotation.dart',
        _kTypedCanonicalBarrel,
      ),
      const SyntheticFile(
        kA2uiCoreUri,
        '$_kCoreRefStandIns\n$a2uiBaseStandIns',
      ),
      SyntheticFile(
        'package:my_app/lib/synthetic.dart',
        hostSource,
        importsCanonicalAnnotations: true,
      ),
    ],
    entryUri: 'package:my_app/lib/synthetic.dart',
    fullyResolveAllFiles: true,
  );
}

/// The canonical-URI file for the typed round-trip group: the typed
/// `A2uiGenProp` beside the other markers, plus the `A2uiGenScalar`/`A2uiGenFormat`
/// vocabularies and the canonical `A2uiGenRef`.
const String _kTypedCanonicalStandIns = '''
/// The JSON scalar vocabulary that replaces `A2uiGenProp(type: 'string')`.
enum A2uiGenScalar {
  string,
  number,
  integer,
  boolean,
}

/// The JSON Schema `format` vocabulary that replaces
/// `A2uiGenProp(format: 'date-time')` — spellings exactly as JSON Schema spells
/// them (camelCase where the keyword is).
enum A2uiGenFormat {
  dateTime,
  email,
  uri,
}

class A2uiGenProps {
  const A2uiGenProps();
}

class A2uiGenProp {
  final String? description;
  final Object? defaultValue;
  final bool? required;
  final num? minimum;
  final int? minItems;
  final A2uiGenFormat? format;
  final List<A2uiGenRef>? oneOf;
  final List<A2uiGenRef>? anyOf;
  final A2uiGenScalar? type;
  const A2uiGenProp({
    this.description,
    this.defaultValue,
    this.required,
    this.minimum,
    this.minItems,
    this.format,
    this.oneOf,
    this.anyOf,
    this.type,
  });
}

class A2uiGenComponent {
  final String name;
  final String? description;
  final List<String>? allowedParents;
  final List<String>? allowedChildren;
  const A2uiGenComponent(
    this.name, {
    this.description,
    this.allowedParents,
    this.allowedChildren,
  });
}

class A2uiGenWritable {
  const A2uiGenWritable();
}

class A2uiGenChild {
  const A2uiGenChild();
}

class A2uiGenChildList {
  const A2uiGenChildList();
}

class A2uiGenAction {
  const A2uiGenAction();
}

/// The `\$ref` carrier the published `A2uiGenProp` types `oneOf`/`anyOf`
/// with. A `const class`, not an enum: the ref set is open-ended, so
/// `A2uiGenRef.def('Weight')` stays honest while the two common refs get named
/// constants.
class A2uiGenRef {
  /// The `\$ref` string this ref encodes — the only field, and the name the
  /// reader folds off the DartObject.
  final String _ref;

  const A2uiGenRef.def(this._ref);

  /// The published `DataBinding` def ref.
  static const A2uiGenRef dataBinding = A2uiGenRef.def(
    'common_types.json#/\$defs/DataBinding',
  );

  /// The published `FunctionCall` def ref.
  static const A2uiGenRef functionCall = A2uiGenRef.def(
    'common_types.json#/\$defs/FunctionCall',
  );
}
''';

/// The barrel for [_kTypedCanonicalStandIns] — the re-export list the host
/// imports through.
const String _kTypedCanonicalBarrel = '''
export 'src/a2ui_node.dart' show A2uiGenNode;
export 'src/annotations.dart'
    show
        A2uiGenAction,
        A2uiGenChild,
        A2uiGenChildList,
        A2uiGenComponent,
        A2uiGenFormat,
        A2uiGenProp,
        A2uiGenProps,
        A2uiGenRef,
        A2uiGenScalar,
        A2uiGenWritable;
''';

/// Wraps emitter output with the host-side stand-ins so it resolves beside
/// the canonical-URI annotations, and synthesizes the companion annotated
/// implementation class the class-anchor reader needs (the CLI's output
/// carries only the props class).
String _sourceWithStandIns(String generated) =>
    '$kA2uiCoreImport\n$_kBuildStandIns\n$generated\n'
    '${_companionClasses(generated)}';

/// The annotated implementation classes (and their `$`-base shells) that pair
/// with the top-level `@A2uiGenProps()` classes [generated] declares — the
/// round-trip harness synthesizes the companion the class-anchor reader
/// needs. Nested props classes are skipped (they have no component of their
/// own).
String _companionClasses(String generated) {
  final RegExp topProps = RegExp(
    r'@A2uiGenProps\(\)[\s\r\n]*abstract class (\w+)\(',
  );
  final StringBuffer out = StringBuffer();
  for (final RegExpMatch match in topProps.allMatches(generated)) {
    final String name = match.group(1)!;
    // A nested class carries the component prefix; only the file's own props
    // class ends in `Props` and gets a companion.
    if (!name.endsWith('Props')) continue;
    final String base = name.substring(0, name.length - 'Props'.length);
    // The `$`-base name is spelled with [_kDollar]: in a Dart raw string a
    // `$` before a letter is an escape, which ate the leading `$` and made
    // the companion class unresolvable.
    out.writeln(
      'abstract class $_kDollar$base'
      'Component '
      'extends ComponentImplementation {}',
    );
    // The child-vs-empty-allowedChildren check rejects a child/childList
    // field beside `allowedChildren: []`, so a child-bearing companion omits
    // `allowedChildren` (null leaves children unconstrained); a leaf keeps
    // `allowedChildren: []`. The annotation goes on the companion only. The
    // scan is line-scoped to the top-level props class body (a nested class
    // may carry child fields without making the component child-bearing).
    final List<String> lines = generated.split('\n');
    bool childBearing = false;
    for (int i = 0; i < lines.length; i++) {
      if (lines[i].trimLeft().startsWith('abstract class $name({')) {
        final String terminator = '}) with $_kDollar$name;';
        for (int j = i + 1; j < lines.length; j++) {
          final String line = lines[j].trimLeft();
          if (line.startsWith(terminator)) break;
          if (line.contains('@A2uiGenChild()') ||
              line.contains('@A2uiGenChildList()')) {
            childBearing = true;
            break;
          }
        }
        break;
      }
    }
    out.writeln(
      childBearing
          ? "@A2uiGenComponent('$base')"
          : "@A2uiGenComponent('$base', allowedChildren: [])",
    );
    out.writeln(
      'class $base'
      'Component extends $_kDollar$base'
      'Component {',
    );
    out.writeln(
      '  const $_kDollar$base'
      'Component();',
    );
    out.writeln();
    // `PropsValidator.validateBuilderSignature` requires three positional
    // parameters for a leaf and four for a child-bearing component.
    out.writeln('  static Widget build(');
    out.writeln('    BuildContext context,');
    out.writeln('    A2uiGenNode node,');
    out.writeln('    $name props,');
    if (childBearing) {
      out.writeln('    ChildWidgetBuilder buildChild,');
    }
    out.writeln('  ) => throw UnimplementedError();');
    out.writeln('}');
  }
  return out.toString();
}

// -----------------------------------------------------------------------------
// Typed-annotation stand-ins (the typed-spelling group)
// -----------------------------------------------------------------------------

/// The dollar sign, spelled with a unicode escape so the fragments below
/// carry no raw `$` that a triple-quoted interpolation would re-interpret.
const String _kDollar = '\u0024';

/// The `'$ref'` key as it appears in the folded plain maps the tests assert.
const String _kRefKey = r'$ref';

/// The published `DataBinding` / `FunctionCall` ref targets, composed outside
/// any triple-quoted literal so the dollar survives.
const String _kDataBindingTarget =
    'common_types.json#/${_kDollar}defs/DataBinding';
const String _kFunctionCallTarget =
    'common_types.json#/${_kDollar}defs/FunctionCall';

/// Wraps emitter output with the host-side stand-ins so it resolves beside
/// the TYPED canonical-URI annotations — the read-back half of the
/// typed-spelling round-trip.
String _typedSourceWithStandIns(String generated) =>
    '$kA2uiCoreImport\n$_kBuildStandIns\n$generated\n'
    '${_companionClasses(generated)}';

/// The schema the typed-spelling group emits from: a `DynamicString` property
/// carrying the `format` and the two published refs, plus a `minimum`-carrying
/// integer property — the contract data the CLI must emit as typed spellings
/// (`format: A2uiGenFormat.uri`, `type: A2uiGenScalar.integer`,
/// `oneOf: [A2uiGenRef.dataBinding, A2uiGenRef.functionCall]`).
Map<String, Object?> kTypedSpellingsSchema() => <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'component': <String, Object?>{'const': 'Typed'},
    'url': <String, Object?>{
      'description': 'The URL to open.',
      'format': 'uri',
      r'$ref': r'common_types.json#/$defs/DynamicString',
      'oneOf': <Object?>[
        <String, Object?>{'type': 'string', 'format': 'uri'},
        <String, Object?>{_kRefKey: _kDataBindingTarget},
        <String, Object?>{_kRefKey: _kFunctionCallTarget},
      ],
    },
    'count': <String, Object?>{
      'type': 'integer',
      'description': 'How many.',
      'minimum': 0,
    },
  },
  'required': <Object?>['component'],
};

/// The Dart SDK root the analyzer reads (same walk as
/// `synthetic_library.dart:dartSdkPath`).
String _dartSdkPath() {
  io.Directory dir = io.File(io.Platform.resolvedExecutable).parent;
  for (int i = 0; i < 8; i++) {
    final String candidate = '${dir.path}/bin/cache/dart-sdk';
    if (io.File('$candidate/version').existsSync()) return candidate;
    dir = dir.parent;
  }
  throw StateError(
    'cannot locate a Dart SDK from ${io.Platform.resolvedExecutable}',
  );
}

/// Resolves [source] and returns the resolved unit's top-level variable
/// initializers by name (read from the [ResolvedUnitResult] AST, not through
/// `LibraryElement`, whose result is gated by the fine-grained-dependency
/// tracker).
Future<Map<String, Expression>> _resolveInitializers(String source) async {
  final io.Directory temp = io.Directory.systemTemp.createTempSync(
    'a2ui_props_cli_',
  );
  addTearDown(() => temp.deleteSync(recursive: true));
  final io.File file = io.File('${temp.path}/synthetic.dart');
  file.writeAsStringSync(source);
  final String diskPath = file.path;

  final AnalysisContextCollection collection = AnalysisContextCollection(
    includedPaths: <String>[diskPath],
    resourceProvider: PhysicalResourceProvider.INSTANCE,
    sdkPath: _dartSdkPath(),
  );
  final SomeResolvedLibraryResult result = await collection
      .contexts
      .single
      .currentSession
      .getResolvedLibrary(diskPath);
  final ResolvedLibraryResult resolved = result as ResolvedLibraryResult;
  return <String, Expression>{
    for (final ResolvedUnitResult unit in resolved.units)
      for (final Declaration declaration in unit.unit.declarations)
        if (declaration is TopLevelVariableDeclaration)
          for (final VariableDeclaration variable
              in declaration.variables.variables)
            if (variable.initializer case final Expression initializer)
              variable.name.lexeme: initializer,
  };
}

/// The [PropFieldKind] `SchemaIntrospector`'s [PropKind] maps to on the
/// props-class side (the round-trip table; the CLI's own bare-object →
/// nestedProps decision is checked separately, not through this table).
PropFieldKind? expectedFieldKind(PropSpec spec) => switch (spec.kind) {
  PropKind.scalar => switch (spec.scalar) {
    ScalarType.string => PropFieldKind.string,
    ScalarType.number => PropFieldKind.number,
    ScalarType.boolean => PropFieldKind.boolean,
    _ => null,
  },
  PropKind.enumerated => PropFieldKind.enumerated,
  PropKind.stringList => PropFieldKind.stringList,
  PropKind.writable => PropFieldKind.writable,
  PropKind.singleChild => PropFieldKind.child,
  PropKind.childList => PropFieldKind.childList,
  PropKind.action => PropFieldKind.action,
  PropKind.objectList => PropFieldKind.arrayOfNestedProps,
  PropKind.unknown => null,
};

/// The names of [specs], for order comparisons.
List<String> specNames(List<PropSpec> specs) =>
    specs.map((PropSpec s) => s.name).toList();

// -----------------------------------------------------------------------------
// The emitted enum-class declaration: parse-out helpers
// -----------------------------------------------------------------------------

/// The body of the top-level `enum <name> { ... }` declaration in [source]
/// (brace-balanced scan), failing the test when [source] declares no such
/// enum.
String enumDeclaration(String source, String name) {
  final int start = source.indexOf('enum $name {');
  expect(
    start,
    isNonNegative,
    reason:
        'the generated source declares no "enum $name" declaration:\n'
        '$source',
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
  fail('unbalanced braces in the "enum $name" declaration:\n$source');
}

/// The `(member, wire)` pairs of the enum declaration [decl], in declaration
/// order. Only the leading constant list is scanned (before the `;` that ends
/// it), so the `fromJson` switch arms cannot be mistaken for members.
List<(String, String)> enumMembers(String decl) {
  final int open = decl.indexOf('{');
  final int semicolon = decl.indexOf(';', open);
  expect(
    semicolon,
    isNonNegative,
    reason: 'the enum declaration has no constant-list terminator ";\n$decl',
  );
  final String list = decl.substring(open + 1, semicolon);
  return <(String, String)>[
    for (final RegExpMatch m in RegExp(
      r"([A-Za-z_$][A-Za-z0-9_$]*)\('([^']*)'\)",
    ).allMatches(list))
      (m.group(1)!, m.group(2)!),
  ];
}

/// The wire values of [enumMembers(decl)] in order.
List<String> enumWireValuesOf(String decl) =>
    enumMembers(decl).map(((String, String) m) => m.$2).toList();

/// The member names of [enumMembers(decl)] in order.
List<String> enumMemberNamesOf(String decl) =>
    enumMembers(decl).map(((String, String) m) => m.$1).toList();

/// Whether [decl] carries the encode: a `String toJson()` that
/// returns the wire field.
bool hasToJsonReturningWire(String decl) =>
    RegExp(r'String\s+toJson\(\)\s*=>\s*wire\s*;').hasMatch(decl);

/// The `switch` arms of [decl]'s `static <Name>? fromJson(String? value)`
/// (the `'<wire>' => <Name>.<member>` pairs, in order), failing the test when
/// the declaration carries no such method.
List<(String, String)> fromJsonArms(String decl, String name) {
  final int start = decl.indexOf('static $name? fromJson(String? value)');
  expect(
    start,
    isNonNegative,
    reason:
        'the "enum $name" declaration has no '
        '"static $name? fromJson(String? value)" method:\n$decl',
  );
  return <(String, String)>[
    for (final RegExpMatch m in RegExp(
      "'([^']*)'\\s*=>\\s*$name\\.([A-Za-z_\$][A-Za-z0-9_\$]*)",
    ).allMatches(decl.substring(start)))
      (m.group(1)!, m.group(2)!),
  ];
}

/// Asserts [decl] is the enum-class shape for [name] over
/// [expected] wire values: member/wire pairs in order, the const constructor
/// with the single `String wire` field, `String toJson() => wire;`, and a
/// `fromJson` switch with one member-matched arm per wire value plus a
/// trailing `_ => null`.
void expectEnumDeclaration(
  String decl,
  String name,
  List<String> expected, {
  List<String>? members,
}) {
  expect(
    enumWireValuesOf(decl),
    expected,
    reason:
        'the "enum $name" members\' wire values must be the schema enum '
        'list in order',
  );
  if (members != null) {
    expect(
      enumMemberNamesOf(decl),
      members,
      reason:
          'the "enum $name" member names must follow the sanitizing '
          'rules (reserved words / leading digits / collisions get "_")',
    );
  }
  expect(
    decl,
    contains('const $name(this.wire);'),
    reason:
        'the reader folds the wire values from the const constructor '
        'plus the single String field',
  );
  expect(
    decl,
    contains('final String wire;'),
    reason: 'the single String field is conventionally named wire',
  );
  expect(
    hasToJsonReturningWire(decl),
    isTrue,
    reason: 'the encode half is `String toJson() => wire;`',
  );
  final List<(String, String)> arms = fromJsonArms(decl, name);
  expect(
    arms.map(((String, String) a) => a.$1).toList(),
    expected,
    reason: 'fromJson must carry one switch arm per wire value, in order',
  );
  expect(
    arms.map(((String, String) a) => a.$2).toList(),
    enumMemberNamesOf(decl),
    reason:
        'each fromJson arm must select the member its wire value '
        'declares',
  );
  expect(
    RegExp(r'_\s*=>\s*null').hasMatch(decl),
    isTrue,
    reason: 'fromJson must end with the `_ => null` default arm',
  );
}

void main() {
  late final PropsClassEmitter emitter;
  late final PropsReader reader;

  setUpAll(() {
    emitter = PropsClassEmitter();
    reader = PropsReader();
  });

  /// Emits [componentName] from [schema] and reads the generated props class
  /// back through `PropsReader` (the round-trip harness: emitter output →
  /// stand-in-wrapped synthetic library → element model). The anchor is the
  /// companion annotated implementation class the wrapper synthesizes.
  /// [typed] selects the typed stand-in set.
  Future<PropsModel> emitAndRead(
    String componentName,
    Map<String, Object?> schema, {
    Set<String> writable = const <String>{},
    String? propsClassName,
    bool typed = false,
  }) async {
    final String source = emitter.emitComponent(
      componentName: componentName,
      schema: schema,
      writable: writable,
    );
    final LibraryElement library = await (typed
        ? resolveTypedEmitterHost(_typedSourceWithStandIns(source))
        : resolveEmitterHost(_sourceWithStandIns(source)));
    final String propsClass = propsClassName ?? '${componentName}Props';
    final String companion =
        '${propsClass.substring(0, propsClass.length - 'Props'.length)}'
        'Component';
    return reader.readProps(classNamed(library, companion));
  }

  /// The [PropFieldEntry] named [name] on [model], failing when absent.
  PropFieldEntry field(PropsModel model, String name) {
    final PropFieldEntry? entry = model.fields
        .where((PropFieldEntry f) => f.name == name)
        .firstOrNull;
    expect(
      entry,
      isNotNull,
      reason:
          'model for "${model.propsClassName}" has no field "$name" '
          '(fields: ${model.fields.map((PropFieldEntry f) => f.name)})',
    );
    return entry!;
  }

  // ---------------------------------------------------------------------------
  // (1) schema → props classification round-trip, published Text map verbatim
  // ---------------------------------------------------------------------------

  group('Text: the published schema classifies into the props class', () {
    test('emits a @A2uiGenProps() class with the required text and enumerated '
        'variant fields', () async {
      final PropsModel model = await emitAndRead('Text', kTextSchemaRefForm);
      expect(model.propsClassName, 'TextProps');
      expect(model.componentName, 'Text');
      expect(
        model.fields.map((PropFieldEntry f) => f.name),
        <String>['text', 'variant'],
        reason:
            'the component discriminator is skipped as a field and '
            'weight is skipped with a comment (see the file-level contract)',
      );

      final PropFieldEntry text = field(model, 'text');
      expect(text.kind, PropFieldKind.string);
      expect(
        text.required,
        isTrue,
        reason:
            '"text" is in the schema required '
            'list — emitted as `required String? text`',
      );
      expect(text.nullable, isTrue);
      expect(
        text.description,
        ((kTextSchemaRefForm['properties']! as Map<String, Object?>)['text']!
            as Map<String, Object?>)['description'],
        reason:
            'the schema description is recovered as @A2uiGenProp(description:)',
      );

      final PropFieldEntry variant = field(model, 'variant');
      expect(variant.kind, PropFieldKind.enumerated);
      expect(variant.enumWireValues, <String>['caption', 'body']);
      expect(
        variant.enumTypeName,
        'TextPropsVariant',
        reason:
            'the CLI names the enum class it declares '
            '<Pascal(base)><Pascal(field)>Choice',
      );
      expect(
        variant.defaultValue,
        'body',
        reason:
            'the schema default is recovered as '
            '@A2uiGenProp(defaultValue: \'body\')',
      );
      expect(variant.required, isFalse);
    });

    test('the generated source spells the expected annotations', () {
      final String source = emitter.emitComponent(
        componentName: 'Text',
        schema: kTextSchemaRefForm,
      );
      expect(source, contains('@A2uiGenProps()'));
      expect(source, contains('abstract class TextProps'));
      expect(source, contains('abstract class TextProps({'));
      expect(source, contains(r'}) with _$TextProps;'));
      expect(source, isNot(contains('const factory')));
      expect(source, isNot(contains('class _TextProps')));
      expect(source, contains('required final String? text'));
      expect(source, contains('final TextPropsVariant? variant'));
      // Drift protection for the `annotate_overrides` fix: `@override` is
      // emitted AFTER the marker/@A2uiGenProp annotations and BEFORE
      // `required`/`final`. Pin the full emitted line text.
      expect(
        source,
        contains('@override required final String? text,'),
        reason:
            'the required prop carries @override between the annotations '
            'and required/final',
      );
      expect(
        source,
        contains('@override final TextPropsVariant? variant,'),
        reason: 'the optional prop carries @override before final',
      );
      expect(
        source,
        contains(
          '@A2uiGenProp(description: \'The text content to display. While '
          'simple Markdown formatting is supported (i.e. without HTML, '
          'images, or links), utilizing dedicated UI components is generally '
          'preferred for a richer and more structured presentation.\') '
          '@override required final String? text,',
        ),
        reason: '@override sits after @A2uiGenProp and before required',
      );
      expect(
        source,
        contains(
          '@A2uiGenProp(description: \'A hint for the base text style.\', '
          'defaultValue: \'body\') @override final TextPropsVariant? '
          'variant,',
        ),
        reason: '@override sits after @A2uiGenProp and before final',
      );
      expectEnumDeclaration(
        enumDeclaration(source, 'TextPropsVariant'),
        'TextPropsVariant',
        <String>['caption', 'body'],
        members: <String>['caption', 'body'],
      );
      expect(source, contains("defaultValue: 'body'"));
      // The must-not-be-a-field assertions run on the code with comment lines
      // and string-literal contents stripped: the contract also requires the
      // schema descriptions to be recovered VERBATIM, and those descriptions
      // carry the prose words "component(s)"/"weight". The intent pinned here
      // is that neither appears as a FIELD NAME.
      String stripStrings(String line) =>
          line.replaceAll(RegExp(r"'(?:\\.|[^'\\])*'"), "''");
      final String codeOnly = source
          .split('\n')
          .where((String line) => !line.trimLeft().startsWith('//'))
          .map(stripStrings)
          .join('\n');
      expect(
        codeOnly,
        isNot(contains('component')),
        reason:
            'the component discriminator must not become a field — '
            'SchemaEmitter re-emits it from componentName',
      );
      expect(
        source,
        contains('weight'),
        reason:
            'weight is skipped WITH a comment so the generated file '
            'explains where the catalog-level property went',
      );
      expect(
        RegExp(r'//.*weight').hasMatch(source),
        isTrue,
        reason: 'the weight omission must be a comment line',
      );
      expect(
        codeOnly,
        isNot(contains('weight')),
        reason:
            'weight must not become a field (it only appears in the '
            'omission comment)',
      );
      expect(
        source,
        isNot(contains('import ')),
        reason:
            'the generated file is import-free; the host library provides '
            'the annotations and ref types (host-mirror contract)',
      );
      expect(
        source,
        isNot(contains('A2uiEnum')),
        reason:
            'the @A2uiEnum spelling is deleted everywhere (hard '
            'switch): the header comment, the field annotation, and the '
            'stand-in are all gone',
      );
    });
  });

  // ---------------------------------------------------------------------------
  // (2) $ref form and commonTypesRef marker form classify IDENTICALLY
  // ---------------------------------------------------------------------------

  group('wire-form equivalence', () {
    test('the $ref form and the marker form of the Text schema emit the '
        'identical props class', () {
      final String refForm = emitter.emitComponent(
        componentName: 'Text',
        schema: kTextSchemaRefForm,
      );
      final String markerForm = emitter.emitComponent(
        componentName: 'Text',
        schema: kTextSchemaMarkerForm(),
      );
      expect(
        markerForm,
        refForm,
        reason:
            'SchemaIntrospector._commonTypeRef accepts both spellings '
            '(mirrors reference_schema.dart:_marks); the CLI must not '
            'distinguish them either',
      );
    });
  });

  group('bindable nested unions (A2UIGEN_ISSUE #2)', () {
    /// The bindable nested-props object union the SchemaEmitter emits.
    final Map<String, Object?> bindableObjectSchema = <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'component': <String, Object?>{'const': 'Chart'},
        'header': <String, Object?>{
          'description': 'The chart header',
          'oneOf': <Object?>[
            <String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                'title': <String, Object?>{
                  'description': 'The title',
                  'oneOf': <Object?>[
                    <String, Object?>{'type': 'string'},
                    <String, Object?>{
                      'commonTypesRef': r'common_types.json#/$defs/DataBinding',
                    },
                  ],
                },
              },
              'required': <Object?>['title'],
            },
            <String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                '@path': <String, Object?>{'type': 'string'},
              },
              'required': <Object?>['@path'],
              'commonTypesRef': r'common_types.json#/$defs/DataBinding',
            },
            <String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                '@call': <String, Object?>{'type': 'string'},
              },
              'required': <Object?>['@call'],
              'commonTypesRef': r'common_types.json#/$defs/FunctionCall',
            },
          ],
        },
        'bids': <String, Object?>{
          'description': 'The bid levels',
          'oneOf': <Object?>[
            <String, Object?>{
              'type': 'array',
              'items': <String, Object?>{
                'type': 'object',
                'properties': <String, Object?>{
                  'price': <String, Object?>{
                    'oneOf': <Object?>[
                      <String, Object?>{'type': 'number'},
                      <String, Object?>{
                        'commonTypesRef':
                            r'common_types.json#/$defs/DataBinding',
                      },
                    ],
                  },
                },
                'required': <Object?>['price'],
              },
            },
            <String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                '@path': <String, Object?>{'type': 'string'},
              },
              'required': <Object?>['@path'],
              'commonTypesRef': r'common_types.json#/$defs/DataBinding',
            },
            <String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                '@call': <String, Object?>{'type': 'string'},
              },
              'required': <Object?>['@call'],
              'commonTypesRef': r'common_types.json#/$defs/FunctionCall',
            },
          ],
        },
      },
      'required': <Object?>['component', 'bids'],
    };

    test('a bindable object union round-trips as nestedProps', () async {
      final PropsModel model = await emitAndRead('Chart', bindableObjectSchema);
      final PropFieldEntry header = field(model, 'header');
      expect(
        header.kind,
        PropFieldKind.nestedProps,
        reason:
            'the concrete object member of the union is the bare object '
            'shape; the CLI must unwrap the union like SchemaIntrospector',
      );
      expect(header.nested, isNotNull);
      expect(
        header.bindable,
        isTrue,
        reason:
            'bindable union must round-trip as @A2uiGenProp(bindable: true) '
            'so schema emission stays opt-in (A2UIGEN_ISSUE #2)',
      );
    });

    test('a bindable array union round-trips as arrayOfNestedProps', () async {
      final PropsModel model = await emitAndRead('Chart', bindableObjectSchema);
      final PropFieldEntry bids = field(model, 'bids');
      expect(
        bids.kind,
        PropFieldKind.arrayOfNestedProps,
        reason:
            'the concrete array member of the union carries the typed '
            'items object schema',
      );
      expect(bids.nested, isNotNull);
      expect(bids.bindable, isTrue);
    });

    test('a writable enum union round-trips as a writable enum field '
        '(A2UIGEN_ISSUE #4)', () async {
      final Map<String, Object?> schema = <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'component': <String, Object?>{'const': 'RangeBar'},
          'range': <String, Object?>{
            'description': 'The selected range',
            'oneOf': <Object?>[
              <String, Object?>{
                'type': 'string',
                'enum': <Object?>['week', 'month', 'year'],
              },
              <String, Object?>{
                'type': 'object',
                'properties': <String, Object?>{
                  '@path': <String, Object?>{'type': 'string'},
                },
                'required': <Object?>['@path'],
                'commonTypesRef': r'common_types.json#/$defs/DataBinding',
              },
              <String, Object?>{
                'type': 'object',
                'properties': <String, Object?>{
                  '@call': <String, Object?>{'type': 'string'},
                },
                'required': <Object?>['@call'],
                'commonTypesRef': r'common_types.json#/$defs/FunctionCall',
              },
            ],
          },
        },
        'required': <Object?>['component'],
      };
      final PropsModel model = await emitAndRead(
        'RangeBar',
        schema,
        writable: const <String>{'range'},
      );
      final PropFieldEntry range = field(model, 'range');
      expect(range.kind, PropFieldKind.writable);
      expect(range.scalar, isNull, reason: 'an enum is not a scalar');
      expect(range.enumTypeName, isNotNull);
      expect(range.enumWireValues, <String>['week', 'month', 'year']);
    });
  });

  // ---------------------------------------------------------------------------
  // (3) Child/ChildList/Action/DataBinding/FunctionCall refs map to the
  //     PropsReader kinds SchemaIntrospector classifies
  // ---------------------------------------------------------------------------

  group('common-type refs map to the reader kinds', () {
    test('kitchen sink: every classifiable property round-trips through the '
        'PropKind → PropFieldKind table', () async {
      final Map<String, Object?> schema = kKitchenSinkSchema();
      final PropsModel model = await emitAndRead(
        'KitchenSink',
        schema,
        writable: <String>{'query'},
      );

      // The classification baseline: what SchemaIntrospector says about the
      // same schema (with the same writable set the CLI was given).
      final List<PropSpec> specs = SchemaIntrospector(
        writable: <String>{'query'},
      ).classify(schema);

      // The CLI skips weight, `opaque` (skip-with-comment), and `component`.
      final List<PropSpec> classifiable = specs
          .where((PropSpec s) => s.kind != PropKind.unknown)
          .where((PropSpec s) => s.name != 'component' && s.name != 'weight')
          .toList();
      expect(
        model.fields.map((PropFieldEntry f) => f.name),
        specNames(classifiable),
        reason:
            'the generated field list must be the classifiable schema '
            'properties in declaration order',
      );
      for (final PropSpec spec in classifiable) {
        final PropFieldEntry entry = field(model, spec.name);
        // The CLI's own bare-object decision: a bare `type: object` property
        // emits nestedProps; only an array of objects maps to
        // arrayOfNestedProps.
        final PropFieldKind? expected = spec.kind == PropKind.objectList
            ? (_isBareObjectProperty(schema, spec.name)
                  ? PropFieldKind.nestedProps
                  : PropFieldKind.arrayOfNestedProps)
            : expectedFieldKind(spec);
        expect(
          entry.kind,
          expected,
          reason:
              'property "${spec.name}" (${spec.kind}) must classify as '
              'the mapped PropFieldKind',
        );
        expect(entry.required, spec.required);
      }

      // Explicit per-route assertions (independent of the table).
      expect(
        field(model, 'title').kind,
        PropFieldKind.string,
        reason: 'DynamicString → scalar-with-binding String',
      );
      expect(field(model, 'align').kind, PropFieldKind.enumerated);
      expect(field(model, 'align').enumWireValues, <String>[
        'left',
        'center',
        'right',
      ]);
      expect(field(model, 'align').defaultValue, 'left');
      expect(field(model, 'tags').kind, PropFieldKind.stringList);
      expect(
        field(model, 'query').kind,
        PropFieldKind.writable,
        reason: 'the --writable option recovers @A2uiGenWritable()',
      );
      expect(field(model, 'query').scalar, ScalarType.string);
      expect(field(model, 'header').kind, PropFieldKind.child);
      expect(field(model, 'children').kind, PropFieldKind.childList);
      expect(field(model, 'onTap').kind, PropFieldKind.action);
    });

    test('the unclassifiable property is skipped with a comment', () {
      final String source = emitter.emitComponent(
        componentName: 'KitchenSink',
        schema: kKitchenSinkSchema(),
        writable: <String>{'query'},
      );
      // The skip COMMENT must explain why the property was dropped (the
      // comment carries the reason, not the property name; the name is pinned
      // absent from code below).
      expect(
        RegExp(r'//.*skipped property').hasMatch(source),
        isTrue,
        reason:
            'the skipped property must be reported in a comment line '
            '(skip-with-comment, not silent drop)',
      );
      expect(
        RegExp(r'//.*(cannot classify|opaque union)').hasMatch(source),
        isTrue,
        reason:
            'the skip comment must carry the reason the CLI could not '
            'classify the property',
      );
      // ...but it must NOT become a field: assert on the code with comment
      // lines stripped.
      final String codeOnly = source
          .split('\n')
          .where((String line) => !line.trimLeft().startsWith('//'))
          .join('\n');
      expect(
        codeOnly,
        isNot(contains('opaque')),
        reason:
            'PropKind.unknown must not become a field: the property name '
            'may only appear in the skip comment, never in code',
      );
    });
  });

  // ---------------------------------------------------------------------------
  // (4) nested objects
  // ---------------------------------------------------------------------------

  group('nested props classes', () {
    test('a bare object property emits a single nested @A2uiGenProps class in '
        'the same file', () async {
      final PropsModel model = await emitAndRead(
        'KitchenSink',
        kKitchenSinkSchema(),
        writable: <String>{'query'},
      );
      final PropFieldEntry meta = field(model, 'meta');
      expect(
        meta.kind,
        PropFieldKind.nestedProps,
        reason:
            'a bare `type: object` property is a single nested object, '
            'not the introspector\'s decoder-wrapped objectList',
      );
      expect(meta.nested, isNotNull);
      expect(meta.nested!.propsClassName, 'KitchenSinkMeta');
      expect(meta.nested!.fields.map((PropFieldEntry f) => f.name), <String>[
        'key',
        'size',
      ]);
      expect(field(meta.nested!, 'key').kind, PropFieldKind.string);
      expect(field(meta.nested!, 'key').required, isTrue);
      expect(field(meta.nested!, 'size').kind, PropFieldKind.number);
    });

    test('an array-of-object property emits List<Nested> with the nested '
        'class in the same file', () async {
      final PropsModel model = await emitAndRead(
        'KitchenSink',
        kKitchenSinkSchema(),
        writable: <String>{'query'},
      );
      final PropFieldEntry rows = field(model, 'rows');
      expect(rows.kind, PropFieldKind.arrayOfNestedProps);
      expect(rows.nested, isNotNull);
      expect(rows.nested!.propsClassName, 'KitchenSinkRows');
      expect(field(rows.nested!, 'label').kind, PropFieldKind.string);
      expect(field(rows.nested!, 'enabled').kind, PropFieldKind.boolean);
    });

    test('the published Tabs schema emits TabsProps with a List<TabsTab> '
        'whose child classifies as a child field', () async {
      final PropsModel model = await emitAndRead('Tabs', kTabsSchema);
      final PropFieldEntry tabs = field(model, 'tabs');
      expect(tabs.kind, PropFieldKind.arrayOfNestedProps);
      expect(tabs.required, isTrue);
      expect(tabs.nested!.propsClassName, 'TabsTab');
      expect(field(tabs.nested!, 'title').kind, PropFieldKind.string);
      expect(field(tabs.nested!, 'title').required, isTrue);
      expect(
        field(tabs.nested!, 'child').kind,
        PropFieldKind.child,
        reason:
            'the nested item\'s Child ref classifies as a child field '
            '(@A2uiGenChild() A2uiGenNodeRef?)',
      );
    });

    test('the generated file declares every nested class', () {
      final String source = emitter.emitComponent(
        componentName: 'KitchenSink',
        schema: kKitchenSinkSchema(),
        writable: <String>{'query'},
      );
      expect(source, contains('@A2uiGenProps()'));
      expect(source, contains('abstract class KitchenSinkProps'));
      expect(source, contains('abstract class KitchenSinkMeta'));
      expect(source, contains('abstract class KitchenSinkRows'));
      // Every props class — the component's and each nested one — is emitted
      // in the primary-constructor shape with its own generated mixin.
      expect(source, contains('}) with _\$KitchenSinkProps;'));
      expect(source, contains('}) with _\$KitchenSinkMeta;'));
      expect(source, contains('}) with _\$KitchenSinkRows;'));
      expect(source, isNot(contains('const factory')));
      expect(source, isNot(contains('class _KitchenSinkProps implements')));
      expect(source, contains('final List<KitchenSinkRows>? rows'));
      expect(source, contains('final KitchenSinkMeta? meta'));
    });
  });

  // ---------------------------------------------------------------------------
  // (5) writable recovery: commonTypesRef + heuristics
  // ---------------------------------------------------------------------------

  group('writable recovery', () {
    test('CheckBox.value (DynamicBoolean on a Checkable component) recovers '
        'as @A2uiGenWritable() bool?', () async {
      final PropsModel model = await emitAndRead('CheckBox', kCheckBoxSchema());
      final PropFieldEntry value = field(model, 'value');
      expect(
        value.kind,
        PropFieldKind.writable,
        reason:
            'the heuristic: a `value` Dynamic* property on a schema '
            'that references the Checkable common type is two-way',
      );
      expect(value.scalar, ScalarType.boolean);
      expect(value.required, isTrue);
      expect(
        field(model, 'label').kind,
        PropFieldKind.string,
        reason:
            'label is a read-only DynamicString — the heuristic must '
            'not mark every Dynamic* writable',
      );
      expect(model.hasWritable, isTrue);
    });

    test('TextField.value recovers writable while label and placeholder stay '
        'read-only strings', () async {
      final PropsModel model = await emitAndRead(
        'TextField',
        kTextFieldSchema(),
      );
      expect(field(model, 'value').kind, PropFieldKind.writable);
      expect(field(model, 'value').scalar, ScalarType.string);
      expect(field(model, 'label').kind, PropFieldKind.string);
      expect(field(model, 'placeholder').kind, PropFieldKind.string);
      expect(field(model, 'variant').kind, PropFieldKind.enumerated);
      expect(field(model, 'variant').defaultValue, 'shortText');
    });

    test('the --writable option forces writability by name', () async {
      final PropsModel model = await emitAndRead(
        'Text',
        kTextSchemaRefForm,
        writable: <String>{'text'},
      );
      expect(
        field(model, 'text').kind,
        PropFieldKind.writable,
        reason:
            'the old annotation\'s writable: {names} set is now the '
            '--writable CLI option, forwarded to the emitter',
      );
    });

    test('without the option and without Checkable, Dynamic* properties stay '
        'read-only', () async {
      final PropsModel model = await emitAndRead('Text', kTextSchemaRefForm);
      expect(
        field(model, 'text').kind,
        PropFieldKind.string,
        reason:
            'the Text schema carries no Checkable ref, so `text` is '
            'NOT writable — the heuristic is name+Checkable, not '
            '"any Dynamic*"',
      );
      expect(model.hasWritable, isFalse);
    });

    test('the Checkable ref also counts when spelled as a marker', () async {
      final Map<String, Object?> markerCheckable = <String, Object?>{
        'type': 'object',
        'allOf': <Object?>[
          <String, Object?>{...ref('Checkable')},
          kCheckBoxOwnBranch,
        ],
      };
      final PropsModel model = await emitAndRead('CheckBox', markerCheckable);
      expect(
        field(model, 'value').kind,
        PropFieldKind.writable,
        reason:
            'the heuristic reads the Checkable ref through both '
            'spellings, like SchemaIntrospector._commonTypeRef',
      );
    });

    test('a writable parameter is emitted WITHOUT final and WITHOUT @override', () {
      // A `@A2uiGenWritable()` primary-constructor parameter is a PLAIN parameter
      // (not a declaring field parameter): it induces no getter on the abstract
      // class, which inherits the getter/setter/canWrite trio from
      // `with _$<Props>`. So the CLI must not write `final` or `@override` on
      // it — either would make it a field formal and clash with the mixin.
      final String source = emitter.emitComponent(
        componentName: 'CheckBox',
        schema: kCheckBoxSchema(),
      );
      expect(source, contains('@A2uiGenWritable()'));
      // The `@A2uiGenProp` half of the annotation surface SURVIVES the writable
      // rewrite: it sits after `@A2uiGenWritable()` and before the parameter, so
      // the CLI's own round-trip (and the agent-facing description) is not
      // silently dropped.
      expect(
        source,
        contains(
          "@A2uiGenWritable() @A2uiGenProp(description: 'The current state of the "
          "checkbox (true for checked, false for unchecked).') "
          'required bool? value,',
        ),
        reason:
            'the writable declaration is @A2uiGenWritable() then @A2uiGenProp '
            'then the plain (non-final, non-override) parameter',
      );
      expect(source, contains('required bool? value,'));
      expect(source, isNot(contains('final bool? value')));
      expect(source, isNot(contains('@override required bool? value')));
      expect(source, isNot(contains('@override bool? value')));
      // The non-writable properties in the same class keep the old spelling.
      expect(source, contains('@override required final String? label,'));
    });

    test('the --writable option emits the plain (non-final, non-override) '
        'parameter', () {
      final String source = emitter.emitComponent(
        componentName: 'KitchenSink',
        schema: kKitchenSinkSchema(),
        writable: <String>{'query'},
      );
      expect(
        source,
        contains(
          "@A2uiGenWritable() @A2uiGenProp(description: 'The search query (writes "
          "back).') String? query,",
        ),
        reason:
            'the --writable route keeps @A2uiGenProp and drops final/'
            '@override',
      );
      expect(source, contains('String? query,'));
      expect(source, isNot(contains('final String? query')));
      expect(source, isNot(contains('@override String? query')));
      expect(source, isNot(contains('@override required String? query')));
      // The read-only DynamicString beside it is untouched.
      expect(source, contains('@override required final String? title,'));
    });

    test('the TextField writable value keeps the plain shape while the '
        'read-only props stay final with @override', () {
      final String source = emitter.emitComponent(
        componentName: 'TextField',
        schema: kTextFieldSchema(),
      );
      expect(
        source,
        contains(
          "@A2uiGenWritable() @A2uiGenProp(description: 'The value of the text "
          "field.') required String? value,",
        ),
        reason:
            '@A2uiGenProp is preserved between @A2uiGenWritable() and the '
            'parameter',
      );
      expect(source, contains('required String? value,'));
      expect(source, isNot(contains('final String? value')));
      expect(source, isNot(contains('@override required String? value')));
      expect(source, contains('@override required final String? label,'));
      expect(source, contains('@override final String? placeholder,'));
    });
  });

  // ---------------------------------------------------------------------------
  // (6) ROUND-TRIP PROOF (the acceptance gate): the emitted source,
  //     re-read by PropsReader, re-emits the original classification
  // ---------------------------------------------------------------------------

  group('round-trip proof', () {
    test('PropsReader(PropsClassEmitter(published Text)) classifies exactly '
        'as SchemaIntrospector(published Text)', () async {
      await expectRoundTrip('Text', kTextSchemaRefForm);
    });

    test('round-trips for the CheckBox allOf schema', () async {
      await expectRoundTrip('CheckBox', kCheckBoxSchema());
    });

    test('round-trips for the TextField allOf schema', () async {
      await expectRoundTrip('TextField', kTextFieldSchema());
    });

    test('round-trips for the published Tabs array-of-object schema', () async {
      await expectRoundTrip('Tabs', kTabsSchema);
    });

    test(
      'round-trips for the kitchen-sink schema with the writable option',
      () async {
        await expectRoundTrip(
          'KitchenSink',
          kKitchenSinkSchema(),
          writable: <String>{'query'},
        );
      },
    );
  });

  // ---------------------------------------------------------------------------
  // (7) emitted enum-class declarations
  // ---------------------------------------------------------------------------

  group('emitted enum classes', () {
    test('the seven-value Column.justify schema emits a seven-member enum '
        'class with no note comment and no A2uiEnum token', () async {
      final PropsModel model = await emitAndRead('Column', kColumnSchema());
      expect(field(model, 'justify').kind, PropFieldKind.enumerated);
      expect(field(model, 'justify').enumTypeName, 'ColumnPropsJustify');
      expect(
        field(model, 'justify').enumWireValues,
        kColumnJustifyValues,
        reason:
            'the old five-slot arity limit is gone — all seven wire '
            'values reach the reader',
      );

      final String source = emitter.emitComponent(
        componentName: 'Column',
        schema: kColumnSchema(),
      );
      expectEnumDeclaration(
        enumDeclaration(source, 'ColumnPropsJustify'),
        'ColumnPropsJustify',
        kColumnJustifyValues,
        members: kColumnJustifyValues,
      );
      expect(source, contains('final String wire;'));
      expect(
        source,
        isNot(contains("default: 'start'")),
        reason:
            'the CLI emits no default annotation unless the schema '
            'carries one (this fixture deliberately does not)',
      );
      expect(
        source,
        isNot(contains('note:')),
        reason:
            'the wide-stand-in note comment is deleted with the arity '
            'workaround',
      );
      expect(
        source,
        isNot(contains('wide')),
        reason:
            'no wide-A2uiEnum stand-in prose survives in the generated '
            'file (header comment included)',
      );
      expect(
        source,
        isNot(contains('five slots')),
        reason: 'the five-slots note is gone',
      );
      expect(
        source,
        isNot(contains('A2uiEnum')),
        reason: 'the A2uiEnum header-comment entry is deleted (hard switch)',
      );
    });

    test('member names follow the sanitizing rules: reserved word, leading '
        'digit, and collision all get "_" suffixes', () async {
      final String source = emitter.emitComponent(
        componentName: 'Weird',
        schema: kWeirdEnumSchema(),
      );
      // `class` is a reserved word → `class_`; `2fa` starts with a digit →
      // `_2fa`; `a-b`/`a_b` collide, so the second takes `a_b_`.
      expectEnumDeclaration(
        enumDeclaration(source, 'WeirdPropsModeChoice'),
        'WeirdPropsModeChoice',
        kWeirdEnumValues,
        members: <String>['class_', '_2fa', 'a_b', 'a_b_'],
      );
      // The reader folds the same wire list back, so the enum round-trips.
      final PropsModel model = await emitAndRead('Weird', kWeirdEnumSchema());
      expect(field(model, 'mode').kind, PropFieldKind.enumerated);
      expect(field(model, 'mode').enumTypeName, 'WeirdPropsModeChoice');
      expect(field(model, 'mode').enumWireValues, kWeirdEnumValues);
      expect(
        field(model, 'mode').enumMemberNames,
        <String>['class_', '_2fa', 'a_b', 'a_b_'],
        reason:
            'the reader reports the declared member names (needed for '
            'the required-field fallback)',
      );
    });

    test('two components naming the same field each get their own '
        'component-prefixed enum class', () {
      final String alpha = emitter.emitComponent(
        componentName: 'Alpha',
        schema: kChoiceSchema(),
      );
      final String beta = emitter.emitComponent(
        componentName: 'Beta',
        schema: kChoiceSchema(),
      );
      // Same schema, same field name — the class names differ by component.
      expectEnumDeclaration(
        enumDeclaration(alpha, 'AlphaPropsChoice'),
        'AlphaPropsChoice',
        <String>['x', 'y'],
      );
      expectEnumDeclaration(
        enumDeclaration(beta, 'BetaPropsChoice'),
        'BetaPropsChoice',
        <String>['x', 'y'],
      );
      expect(alpha, isNot(contains('BetaPropsChoice')));
      expect(beta, isNot(contains('AlphaPropsChoice')));
    });

    test('two enum fields of one component declare one class each', () async {
      final String source = emitter.emitComponent(
        componentName: 'TwoEnums',
        schema: kTwoEnumSchema(),
      );
      expectEnumDeclaration(
        enumDeclaration(source, 'TwoEnumsPropsLeft'),
        'TwoEnumsPropsLeft',
        <String>['a1', 'a2'],
      );
      expectEnumDeclaration(
        enumDeclaration(source, 'TwoEnumsPropsRight'),
        'TwoEnumsPropsRight',
        <String>['b1', 'b2', 'b3'],
      );
      final PropsModel model = await emitAndRead('TwoEnums', kTwoEnumSchema());
      expect(field(model, 'left').enumTypeName, 'TwoEnumsPropsLeft');
      expect(field(model, 'right').enumTypeName, 'TwoEnumsPropsRight');
      expect(field(model, 'left').enumWireValues, <String>['a1', 'a2']);
      expect(field(model, 'right').enumWireValues, <String>['b1', 'b2', 'b3']);
    });

    test('a nested object property\'s enum emits a class named from the '
        'component base', () async {
      final String source = emitter.emitComponent(
        componentName: 'Outer',
        schema: kNestedEnumSchema(),
      );
      // The nested class is `OuterPanel`, so its enum is `OuterPanelSideChoice`.
      expect(source, contains('abstract class OuterPanel'));
      expectEnumDeclaration(
        enumDeclaration(source, 'OuterPanelSideChoice'),
        'OuterPanelSideChoice',
        <String>['top', 'bottom'],
      );
      expect(source, contains('OuterPanelSideChoice? side'));

      final PropsModel model = await emitAndRead('Outer', kNestedEnumSchema());
      final PropFieldEntry panel = field(model, 'panel');
      expect(panel.kind, PropFieldKind.nestedProps);
      expect(panel.nested, isNotNull);
      final PropFieldEntry side = field(panel.nested!, 'side');
      expect(side.kind, PropFieldKind.enumerated);
      expect(side.enumTypeName, 'OuterPanelSideChoice');
      expect(side.enumWireValues, <String>['top', 'bottom']);
    });

    test('the emitted enum class satisfies the reader contract (resolves in '
        'a stand-in library with no enum stand-ins)', () async {
      // The emitted file resolving AND reading back as `enumerated` proves
      // the CLI's enum class declares the structural contract's members.
      final PropsModel model = await emitAndRead('Text', kTextSchemaRefForm);
      expect(field(model, 'variant').kind, PropFieldKind.enumerated);
      expect(field(model, 'variant').enumMemberNames, <String>[
        'caption',
        'body',
      ]);
    });

    test('a schema default outside the enum list is tolerated — the enum '
        'class is emitted from the declared values', () async {
      // PM ruling: the CLI does NOT validate an input schema's default
      // against the declared value list; a drift default is simply not
      // decodable through the enum's fromJson and surfaces at runtime. The
      // build must succeed, not throw.
      final Map<String, Object?> schema = <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'component': <String, Object?>{'const': 'Drift'},
          'align': <String, Object?>{
            'type': 'string',
            'enum': <Object?>['left', 'right'],
            'default': 'middle',
          },
        },
        'required': <Object?>['component'],
      };
      final String source = emitter.emitComponent(
        componentName: 'Drift',
        schema: schema,
      );
      // The enum class is emitted from the DECLARED values only — the
      // out-of-list 'middle' default never becomes a member.
      final String decl = enumDeclaration(source, 'DriftPropsAlign');
      expectEnumDeclaration(decl, 'DriftPropsAlign', <String>['left', 'right']);
      // The fromJson switch covers exactly the declared wire values plus the
      // `_ => null` default arm: 'middle' decodes to null at runtime — a wire
      // bug, not a build error.
      expect(
        fromJsonArms(
          decl,
          'DriftPropsAlign',
        ).map(((String, String) a) => a.$1).toList(),
        <String>['left', 'right'],
      );
      expect(
        RegExp(r'_\s*=>\s*null').hasMatch(decl),
        isTrue,
        reason:
            'fromJson must end with the `_ => null` default arm so an '
            'out-of-list default is not decodable',
      );
      expect(source, contains('DriftPropsAlign? align'));
      // And the reader reads the emitted file back cleanly.
      final LibraryElement library = await resolveEmitterHost(
        _sourceWithStandIns(source),
      );
      final PropsModel model = reader.readProps(
        classNamed(library, 'DriftComponent'),
      );
      expect(field(model, 'align').kind, PropFieldKind.enumerated);
      expect(field(model, 'align').enumTypeName, 'DriftPropsAlign');
      expect(field(model, 'align').enumWireValues, <String>['left', 'right']);
    });
  });

  // ---------------------------------------------------------------------------
  // (8) CLI argument handling through the pure run function
  // ---------------------------------------------------------------------------

  group('propsFromSchema argument handling', () {
    test(
      'missing --schema exits non-zero and prints usage to stderr',
      () async {
        final _Capture capture = _Capture();
        final int code = await propsFromSchema(
          <String>['--out', 'lib/ui'],
          read: capture.read,
          write: capture.write,
          stderr: capture.writeErr,
        );
        expect(code, isNonZero);
        expect(capture.err.toString(), contains('--schema'));
        expect(capture.written, isEmpty);
      },
    );

    test('missing --out exits non-zero and prints usage to stderr', () async {
      final _Capture capture = _Capture();
      final int code = await propsFromSchema(
        <String>['--schema', 'schemas/text.json'],
        read: capture.read,
        write: capture.write,
        stderr: capture.writeErr,
      );
      expect(code, isNonZero);
      expect(capture.err.toString(), contains('--out'));
      expect(capture.written, isEmpty);
    });

    test(
      'an unreadable schema file exits non-zero and names the path',
      () async {
        final _Capture capture = _Capture();
        final int code = await propsFromSchema(
          <String>['--schema', 'schemas/missing.json', '--out', 'lib/ui'],
          read: capture.read,
          write: capture.write,
          stderr: capture.writeErr,
        );
        expect(code, isNonZero);
        expect(capture.err.toString(), contains('schemas/missing.json'));
        expect(capture.written, isEmpty);
      },
    );

    test(
      'an unknown argument exits non-zero and prints usage to stderr',
      () async {
        final _Capture capture = _Capture();
        final int code = await propsFromSchema(
          <String>[
            '--schema',
            'schemas/text.json',
            '--out',
            'lib/ui',
            '--turbo',
          ],
          read: capture.read,
          write: capture.write,
          stderr: capture.writeErr,
        );
        expect(code, isNonZero);
        expect(capture.err.toString(), contains('--turbo'));
        expect(capture.written, isEmpty);
      },
    );

    test('a JSON schema file writes <out>/<snake_case>_props.dart with the '
        'generated class', () async {
      final _Capture capture = _Capture()
        ..files['schemas/text.json'] = _jsonEncode(kTextSchemaRefForm);
      final int code = await propsFromSchema(
        <String>['--schema', 'schemas/text.json', '--out', 'lib/ui'],
        read: capture.read,
        write: capture.write,
        stderr: capture.writeErr,
      );
      expect(code, 0, reason: 'stderr was: ${capture.err}');
      expect(
        capture.written.keys,
        contains('lib/ui/text_props.dart'),
        reason: 'the out path is joined with the snake_case component name',
      );
      final String content = capture.written['lib/ui/text_props.dart']!;
      expect(content, contains('abstract class TextProps'));
      expect(content, contains(r'}) with _$TextProps;'));
      expect(content, contains("defaultValue: 'body'"));
    });

    test('--writable forwards the name set to the emitter', () async {
      final _Capture capture = _Capture()
        ..files['schemas/text.json'] = _jsonEncode(kTextSchemaRefForm);
      final int code = await propsFromSchema(
        <String>[
          '--schema',
          'schemas/text.json',
          '--out',
          'lib/ui',
          '--writable',
          'text',
        ],
        read: capture.read,
        write: capture.write,
        stderr: capture.writeErr,
      );
      expect(code, 0, reason: 'stderr was: ${capture.err}');
      expect(
        capture.written['lib/ui/text_props.dart'],
        contains('@A2uiGenWritable()'),
      );
    });

    test('a Dart source file folds a top-level const map through '
        'SchemaEvaluator and writes the same class as the JSON form', () async {
      final _Capture capture = _Capture()
        ..files['schemas/table.dart'] = _dartVarSource(
          'textMap',
          kTextSchemaRefForm,
        );
      final int code = await propsFromSchema(
        <String>[
          '--schema',
          'schemas/table.dart',
          '--out',
          'lib/ui',
          '--name',
          'Text',
        ],
        read: capture.read,
        write: capture.write,
        stderr: capture.writeErr,
      );
      expect(code, 0, reason: 'stderr was: ${capture.err}');
      expect(capture.written.keys, contains('lib/ui/text_props.dart'));
      // The dart-var fold must produce the same classification as the JSON
      // file.
      expect(
        capture.written['lib/ui/text_props.dart'],
        contains('required final String? text'),
      );
      expect(
        capture.written['lib/ui/text_props.dart'],
        contains('final TextPropsVariant? variant'),
        reason:
            'the dart-var fold feeds the emitter the same schema, so the '
            'enum field carries the component-prefixed enum class type',
      );
      expect(
        capture.written['lib/ui/text_props.dart'],
        contains('enum TextPropsVariant {'),
        reason: 'the CLI declares the enum class beside the props classes',
      );
    });

    test(
      'a Dart source file whose variable cannot be folded exits non-zero',
      () async {
        final _Capture capture = _Capture()
          ..files['schemas/bad.dart'] = 'const int notAMap = 3;\n';
        final int code = await propsFromSchema(
          <String>[
            '--schema',
            'schemas/bad.dart',
            '--out',
            'lib/ui',
            '--name',
            'Whatever',
          ],
          read: capture.read,
          write: capture.write,
          stderr: capture.writeErr,
        );
        expect(code, isNonZero);
        expect(capture.written, isEmpty);
      },
    );
  });

  // ---------------------------------------------------------------------------
  // (9) dart-var folding equivalence: the SchemaEvaluator route and the JSON
  //     route produce the same map (and therefore the same class)
  // ---------------------------------------------------------------------------

  group('dart-var folding equivalence', () {
    test('a const Map<String, Object?> tableMap in Dart source folds to the '
        'same map as the JSON file', () async {
      final Map<String, Expression> initializers = await _resolveInitializers(
        _dartVarSource('tableMap', kTextSchemaRefForm),
      );
      expect(initializers.containsKey('tableMap'), isTrue);
      final LibraryElement library = await resolveSyntheticLibrary(
        _dartVarSource('tableMap', kTextSchemaRefForm),
      );
      final Map<String, Object?>? folded = SchemaEvaluator(
        ElementReader(),
        library,
      ).tryEvaluate(initializers['tableMap']!);
      expect(
        folded,
        isNotNull,
        reason:
            'SchemaEvaluator must fold a const '
            'map literal the same way the old mode folded ComponentApi schemas',
      );
      expect(
        folded,
        kTextSchemaRefForm,
        reason:
            'the folded map must deep-equal the JSON-file map — both CLI '
            'input routes feed PropsClassEmitter the identical schema',
      );
    });
  });
  // ---------------------------------------------------------------------------
  // (10) Typed spellings: the CLI emits the typed annotation values
  //      (PropsClassEmitter / props_class_emitter_test)
  // ---------------------------------------------------------------------------

  group('the CLI emits the typed annotation spellings', () {
    /// Emits [componentName] from [schema] and reads it back through the
    /// TYPED stand-ins: the emitted source must resolve AND classify against
    /// the published `A2uiGenProp` shape, anchored on the props-class companion
    /// the same way the untyped [emitAndRead] is.
    Future<PropsModel> emitAndReadTyped(
      String componentName,
      Map<String, Object?> schema,
    ) => emitAndRead(componentName, schema, typed: true);

    test('the emitted source spells format/type/oneOf with the typed values', () {
      final String source = emitter.emitComponent(
        componentName: 'Typed',
        schema: kTypedSpellingsSchema(),
      );
      // The CLI emits the typed spellings — the enum members and the A2uiGenRef
      // constants, not the String / hand-authored-map literals.
      expect(source, contains('format: A2uiGenFormat.uri'));
      expect(source, contains('type: A2uiGenScalar.integer'));
      expect(source, contains('minimum: 0'));
      expect(
        source,
        contains(
          'oneOf: <A2uiGenRef>[A2uiGenRef.dataBinding, A2uiGenRef.functionCall]',
        ),
        reason:
            'the two published refs come back as the named constants, '
            r"not as {'$ref': ...} map literals",
      );
      // The old String spellings are gone (hard switch).
      expect(source, isNot(contains("format: 'uri'")));
      expect(source, isNot(contains("type: 'integer'")));
      expect(
        source,
        isNot(contains("{'\$kRefKey'")),
        reason:
            r'no hand-authored $ref map literal may remain in the '
            'generated annotation',
      );
    });

    test(
      'the typed source resolves and classifies through the typed stand-ins',
      () async {
        final PropsModel model = await emitAndReadTyped(
          'Typed',
          kTypedSpellingsSchema(),
        );
        expect(model.propsClassName, 'TypedProps');
        final PropFieldEntry url = field(model, 'url');
        expect(url.kind, PropFieldKind.string);
        expect(url.description, 'The URL to open.');
        // The wire form is unchanged: the typed values fold to the same strings
        // the String spellings produced.
        expect(url.format, 'uri');
        expect(url.oneOf, <Object?>[
          <String, Object?>{_kRefKey: _kDataBindingTarget},
          <String, Object?>{_kRefKey: _kFunctionCallTarget},
        ]);
        final PropFieldEntry count = field(model, 'count');
        expect(count.kind, PropFieldKind.number);
        expect(count.plainType, 'integer');
        expect(count.minimum, 0);
      },
    );

    test('the typed round-trip is stable — re-emitting reproduces the input '
        'schema', () async {
      // The acceptance gate re-verified on the typed shape.
      await expectRoundTrip('Typed', kTypedSpellingsSchema());
      final PropsModel model = await emitAndReadTyped(
        'Typed',
        kTypedSpellingsSchema(),
      );
      expect(field(model, 'url').format, 'uri');
      expect(field(model, 'count').plainType, 'integer');
    });
  });

  // ---------------------------------------------------------------------------
  // (11) Primary-constructor shape: the CLI emits the props class the
  //      freezed-style way (PropsClassEmitter)
  // ---------------------------------------------------------------------------

  group('the CLI emits the primary-constructor shape', () {
    test('the component class carries a plain-final parameter list and the '
        'generated mixin, with no factory and no private impl class', () {
      final String source = emitter.emitComponent(
        componentName: 'Text',
        schema: kTextSchemaRefForm,
      );
      // The published shape: `abstract class Foo({final params}) with
      // _$Foo;` — plain `final` named parameters (required props `required
      // final`), the mixin on the `with` clause, and nothing else.
      expect(source, contains('abstract class TextProps({'));
      expect(source, contains(r'}) with _$TextProps;'));
      expect(source, contains('required final String? text'));
      expect(source, contains('final TextPropsVariant? variant'));
      // Drift protection for the `annotate_overrides` fix: `@override` after
      // the annotations and before `required`/`final`.
      expect(
        source,
        contains('@override required final String? text,'),
        reason:
            'the required prop carries @override between the annotations '
            'and required/final',
      );
      expect(
        source,
        contains('@override final TextPropsVariant? variant,'),
        reason: 'the optional prop carries @override before final',
      );
      // A non-writable prop is always spelled `final`: the only parameter
      // allowed to drop the keyword is a `@A2uiGenWritable()` one.
      expect(
        RegExp(r'@override (required )?(var |const )?\w[\w<>, ?]* \w+,')
            .hasMatch(source),
        isTrue,
        reason:
            'every non-writable parameter carries final (no bare, var, or '
            'const spelling)',
      );
      // The hard switch: the redirecting factory and the hand-written private
      // impl class are deleted outright, everywhere in the output.
      expect(source, isNot(contains('const factory')));
      expect(source, isNot(contains('= _TextProps;')));
      expect(source, isNot(contains('class _TextProps')));
      // Field-formals are the narrowest form this project rejects (Non-goals).
      // The pin runs on the props-class parameter lists only: the generated
      // enum's `const <Name>(this.wire);` constructor legitimately uses a
      // field formal.
      final RegExp propsParams = RegExp(
        r'abstract class \w+\(\{(?:[^{}]|\{[^{}]*\})*\}\)',
        multiLine: true,
      );
      final String parameterLists = propsParams
          .allMatches(source)
          .map((RegExpMatch m) => m.group(0)!)
          .join('\n');
      expect(parameterLists, isNotEmpty);
      expect(parameterLists, isNot(contains('this.')));
      expect(source, isNot(contains('super.')));
    });

    test('every nested class gets its own mixin in the same shape', () {
      final String source = emitter.emitComponent(
        componentName: 'KitchenSink',
        schema: kKitchenSinkSchema(),
        writable: <String>{'query'},
      );
      for (final String name in <String>[
        'KitchenSinkProps',
        'KitchenSinkMeta',
        'KitchenSinkRows',
      ]) {
        expect(
          source,
          contains('abstract class $name({'),
          reason: '$name is emitted with a primary constructor',
        );
        expect(
          source,
          contains('}) with _\$$name;'),
          reason: '$name declares its own generated mixin',
        );
      }
      expect(source, isNot(contains('const factory')));
    });

    test('the primary-constructor round-trip reproduces the input schema '
        'classification', () async {
      // The round-trip gate re-verified on the new shape, for the component
      // AND the nested-bearing kitchen sink.
      await expectRoundTrip('Text', kTextSchemaRefForm);
      await expectRoundTrip(
        'KitchenSink',
        kKitchenSinkSchema(),
        writable: <String>{'query'},
      );
    });
  });
}

// -----------------------------------------------------------------------------
// Round-trip helper
// -----------------------------------------------------------------------------

/// Asserts the acceptance gate for one component: emitting [schema]
/// to a props class, resolving it, and reading it back with `PropsReader`
/// yields exactly the classification `SchemaIntrospector` reports for the
/// same schema (modulo the CLI's documented skips: `component`, `weight`,
/// `PropKind.unknown`, and the bare-object→nestedProps decision).
Future<void> expectRoundTrip(
  String componentName,
  Map<String, Object?> schema, {
  Set<String> writable = const <String>{},
}) async {
  final PropsClassEmitter emitter = PropsClassEmitter();
  final PropsReader reader = PropsReader();

  final String source = emitter.emitComponent(
    componentName: componentName,
    schema: schema,
    writable: writable,
  );
  final LibraryElement library = await resolveEmitterHost(
    _sourceWithStandIns(source),
  );
  final PropsModel model = reader.readProps(
    classNamed(library, '${componentName}Component'),
  );

  // Baseline: the schema the emitter classifies from. `classify` reads only
  // `properties` and never unwraps a top-level `allOf`, so for the published
  // input components classify the own branch — mirror
  // `PropsClassEmitter._ownBranch`.
  Map<String, Object?> ownBranch = schema;
  if (schema['properties'] is! Map) {
    if (schema['allOf'] case final List<Object?> members) {
      for (final Object? member in members) {
        if (member is Map) {
          final Map<String, Object?> keyed = <String, Object?>{
            for (final MapEntry<Object?, Object?> e in member.entries)
              if (e.key is String) e.key! as String: e.value,
          };
          if (keyed['properties'] is Map) {
            ownBranch = keyed;
            break;
          }
        }
      }
    }
  }
  // The CLI's EFFECTIVE writable set: the emitter additionally applies the
  // Checkable heuristic (a `value` Dynamic* property on a schema whose allOf
  // references Checkable is emitted as @A2uiGenWritable()). Mirror it here.
  bool checkable = false;
  if (schema['allOf'] case final List<Object?> allOfMembers) {
    for (final Object? member in allOfMembers) {
      if (member is! Map) continue;
      final Object? ref = member['commonTypesRef'] ?? member[r'$ref'];
      if (ref is String && ref.split('/\$defs/').last == 'Checkable') {
        checkable = true;
        break;
      }
    }
  }
  final Set<String> effectiveWritable = writable.union(
    checkable ? <String>{'value'} : const <String>{},
  );
  final List<PropSpec> specs = SchemaIntrospector(writable: effectiveWritable)
      .classify(ownBranch);
  final List<PropSpec> expected = specs
      .where((PropSpec s) => s.kind != PropKind.unknown)
      // The CLI's documented skips: `component` and `weight`.
      .where((PropSpec s) => s.name != 'component' && s.name != 'weight')
      .toList();

  expect(
    model.fields.map((PropFieldEntry f) => f.name).toList(),
    specNames(expected),
    reason:
        '[$componentName] the generated fields must be the classifiable '
        'schema properties in declaration order',
  );
  for (final PropSpec spec in expected) {
    if (spec.name == 'weight' || spec.name == 'component') continue;
    final PropFieldEntry entry = model.fields.firstWhere(
      (PropFieldEntry f) => f.name == spec.name,
    );
    if (spec.kind == PropKind.objectList) {
      // The CLI's own decision: a bare object property is nestedProps, an
      // array-of-object is arrayOfNestedProps; both carry the nested model.
      // Read the property node from the branch it actually lives on (the allOf
      // own branch for a published input component).
      final bool bareObject = _isBareObjectProperty(ownBranch, spec.name);
      expect(
        entry.kind,
        bareObject
            ? PropFieldKind.nestedProps
            : PropFieldKind.arrayOfNestedProps,
        reason:
            '[$componentName.${spec.name}] bare object → nestedProps, '
            'array of object → arrayOfNestedProps',
      );
      expect(entry.nested, isNotNull);
      continue;
    }
    expect(
      entry.kind,
      expectedFieldKind(spec),
      reason:
          '[$componentName.${spec.name}] ${spec.kind} must map to the '
          'documented PropFieldKind',
    );
    expect(
      entry.required,
      spec.required,
      reason:
          '[$componentName.${spec.name}] requiredness must survive '
          'the round-trip',
    );
    expect(
      entry.defaultValue,
      spec.defaultValue,
      reason:
          '[$componentName.${spec.name}] the schema default must '
          'survive the round-trip',
    );
    if (spec.kind == PropKind.enumerated) {
      expect(
        entry.enumWireValues,
        spec.enumValues,
        reason:
            '[$componentName.${spec.name}] the enum wire values must '
            'survive the round-trip in order',
      );
      expect(
        entry.enumTypeName,
        isNotNull,
        reason:
            '[$componentName.${spec.name}] an enumerated field must '
            'carry the enum class name the CLI declared',
      );
    }
  }
}

/// Whether the top-level property [name] of [schema] is a bare
/// `'type': 'object'` node (as opposed to an array of objects).
bool _isBareObjectProperty(Map<String, Object?> schema, String name) {
  final Object? properties = schema['properties'];
  if (properties is! Map) return false;
  final Object? property = properties[name];
  if (property is! Map) return false;
  return property['type'] == 'object';
}

// -----------------------------------------------------------------------------
// CLI test scaffolding
// -----------------------------------------------------------------------------

/// An in-memory file system + captured stdout/stderr for the pure
/// [propsFromSchema] run function.
class _Capture {
  /// Fake file system: path → contents.
  final Map<String, String> files = <String, String>{};

  /// Files the CLI wrote: path → contents.
  final Map<String, String> written = <String, String>{};

  final StringBuffer err = StringBuffer();

  String read(String path) {
    final String? content = files[path];
    if (content == null) {
      throw io.FileSystemException('no such file', path);
    }
    return content;
  }

  void write(String path, String content) => written[path] = content;

  void writeErr(String message) => err.write(message);
}

/// [schema] as JSON text (the CLI's `--schema *.json` input). A tiny
/// hand-rolled encoder: the fixtures are plain JSON maps.
String _jsonEncode(Object? value) {
  if (value == null) return 'null';
  if (value is bool || value is num) return '$value';
  if (value is String) {
    return '"${value.replaceAll(r'\', r'\\').replaceAll('"', r'\"').replaceAll('\n', r'\n')}"';
  }
  if (value is List) {
    return '[${value.map(_jsonEncode).join(',')}]';
  }
  if (value is Map) {
    return '{${value.entries.map((MapEntry<Object?, Object?> e) => '${_jsonEncode(e.key)}:${_jsonEncode(e.value)}').join(',')}}';
  }
  throw ArgumentError.value(value, 'value', 'not JSON-representable');
}

/// A Dart source file declaring
/// `const Map<String, Object?> name = {...};` for a given variable name
/// (the CLI's `--schema *.dart` input, folded by `SchemaEvaluator`). The
/// source is import-free and error-free so it doubles as a synthetic library.
String _dartVarSource(String name, Map<String, Object?> schema) =>
    'const Map<String, Object?> $name = ${_dartLiteral(schema)};\n';

/// A JSON value as a Dart source literal.
String _dartLiteral(Object? value) {
  if (value == null) return 'null';
  if (value is bool || value is num) return '$value';
  if (value is String) {
    return "'${value.replaceAll(r'\', r'\\').replaceAll("'", r"\'").replaceAll(r'$', r'\$')}'";
  }
  if (value is List) {
    if (value.isEmpty) return '<Object?>[]';
    return '<Object?>[${value.map(_dartLiteral).join(', ')}]';
  }
  if (value is Map) {
    if (value.isEmpty) return '<String, Object?>{}';
    final String body = value.entries
        .map(
          (MapEntry<Object?, Object?> e) =>
              '${_dartLiteral(e.key)}: ${_dartLiteral(e.value)}',
        )
        .join(', ');
    return '<String, Object?>{$body}';
  }
  throw ArgumentError.value(value, 'value', 'not a JSON-representable');
}
