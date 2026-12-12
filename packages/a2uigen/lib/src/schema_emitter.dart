/// Turns a [PropsModel] — the *Dart-type-classified* view of an `@A2uiGenProps()`
/// class that `props_reader.dart` produces — into the JSON-Schema map a
/// `ComponentApi.schema` holds.
///
/// The shapes mirror `a2ui_core` 0.7.0's `CommonSchemasV1`: the
/// `DynamicString/Number/Boolean/StringList` unions, the bare `Child` marker,
/// the `ChildList` and `Action` unions, and the `component` discriminator with
/// `const`. Instead of `$ref` strings the emitted maps carry the generator's
/// markers — `commonTypesRef:` and `catalogDefRef:` — which `a2ui_core`'s
/// `Catalog._unbundleMarkers` turns back into `$ref`s at catalog construction.
/// Only annotation keywords (`description`, `title`, `default`, `deprecated`,
/// `readOnly`, `writeOnly`, `examples`) may sit beside a marker.
///
/// The `childList`/`action`/`child`/`Dynamic*` unions are not re-spelled here:
/// they come from `schema_eval.dart`'s `commonSchemaFallback` table verbatim.
library;

import 'package:a2uigen_annotation/annotations.dart'
    show ActionContract, CallContract, FunctionSpec;

import 'props_model.dart';
import 'schema_eval.dart';
import 'schema_introspect.dart' show ScalarType;

/// The marker key `a2ui_core`'s `Catalog._unbundleMarkers` unwraps into a local
/// `#/$defs/...` `$ref`.
const String kCatalogDefRef = 'catalogDefRef';

/// The catalog definition name the shared `weight` property points at through
/// [kCatalogDefRef].
const String kWeightDefName = 'Weight';

/// The published `Weight` catalog definition (`basicCatalogV1_0`'s `definitions:`).
Map<String, Object?> _weightDefinition() => <String, Object?>{
  'type': 'number',
  'description': "The relative weight of this component within a Row or Column. This is similar to the CSS 'flex-grow' property. Note: this may ONLY be set when the component is a direct descendant of a Row or Column.",
};

/// The shared `weight` property every published SDK component carries: `type`,
/// the `Weight` definition's `description`, then the `catalogDefRef` marker. The
/// `description` duplicates the definition's own so the property stays readable
/// before unbundling; `_unbundleMarkers` drops it again.
Map<String, Object?> _weightProperty() => <String, Object?>{
  'type': 'number',
  'description': _weightDefinition()['description'],
  kCatalogDefRef: '#/\$defs/$kWeightDefName',
};

/// Emits the `ComponentApi.schema` map for an `@A2uiGenProps()` class.
///
/// Emission rules (the contract `test/a2uigen/schema_emitter_test.dart`
/// pins down): top level is `{'type': 'object', 'properties', 'required'}`; the
/// `component` discriminator is the first property and leads `required`;
/// `weight` is appended as the *last* property of every component map (never in
/// `required`); after any emit that carried a `catalogDefRef` marker,
/// [lastCatalogDefinitions] reports the catalog-level `$defs` the markers resolve
/// against.
class SchemaEmitter {
  /// Creates an emitter.
  SchemaEmitter();

  /// The catalog-level `$defs` the last [emit]'s markers referenced, or null when
  /// no marker was emitted. Because `weight` is emitted by default, this reports
  /// `{'Weight': <the published Weight definition>}` after every component emit.
  /// The generated catalog composition passes this map into
  /// `Catalog(definitions: ...)` so the `catalogDefRef` markers resolve.
  Map<String, Object?>? get lastCatalogDefinitions => _lastDefs;

  Map<String, Object?>? _lastDefs;

  /// The JSON-Schema map for the component [model] describes. [model] is a
  /// `PropsReader.readProps` result or one built by hand; nothing here touches the
  /// analyzer. The map carries the generator's `commonTypesRef`/`catalogDefRef`
  /// markers (not `$ref`s). The component route never consults the function-only
  /// schema shapes: [PropFieldEntry.plainType] is ignored here and array `items`
  /// keep the expanded unions the component goldens pin. The model's
  /// [PropsModel.description] is emitted as the top-level `description` key
  /// between `type` and `properties`; the key is omitted when null.
  Map<String, Object?> emit(PropsModel model) {
    _lastDefs = null;
    return _emitComponent(model);
  }

  /// The *unbundled wire form* of the component [model]: every
  /// `commonTypesRef`/`catalogDefRef` marker rewritten into the bare
  /// `{'$ref': ...}` map `a2ui_core`'s `Catalog._unbundleMarkers` produces, with
  /// the union keys and the marker keys dropped. This is what the published
  /// `catalog.g.dart` maps hold — the golden fixtures diff against it.
  Map<String, Object?> emitWire(PropsModel model) {
    _lastDefs = null;
    final Map<String, Object?> schema = _emitComponent(model);
    return _bareRefs(schema, _lastDefs) as Map<String, Object?>;
  }

  /// The args schema map the [model]'s args class describes, in marker form — the
  /// same property emission [emit] produces for a component, minus the component
  /// half and plus the function-schema keys: no `component` discriminator, no
  /// `weight`, and no `Weight` recorded in [lastCatalogDefinitions];
  /// `unevaluatedProperties: false` closes the args object; `required` lists the
  /// args fields in declaration order; and [FunctionModel.topAnyOf] (the
  /// class-level `@A2uiGenProp(anyOf:)` escape hatch) is emitted after `required`.
  Map<String, Object?> emitArgs(FunctionModel model) {
    _lastDefs = null;
    return _emitArgs(model);
  }

  /// The *unbundled wire form* of the args schema [model] describes — the same
  /// rewrite [emitWire] performs, so the function goldens can deep-equal the
  /// published `catalog.g.dart` maps with this form.
  Map<String, Object?> emitArgsWire(FunctionModel model) {
    _lastDefs = null;
    final Map<String, Object?> schema = _emitArgs(model);
    return _bareRefs(schema, _lastDefs) as Map<String, Object?>;
  }

  // ---------------------------------------------------------------------------
  // Component
  // ---------------------------------------------------------------------------

  Map<String, Object?> _emitComponent(PropsModel model) {
    final Map<String, Object?> properties = <String, Object?>{
      'component': <String, Object?>{'const': model.componentName},
    };
    final List<String> required = <String>['component'];
    for (final PropFieldEntry field in model.fields) {
      properties[field.name] = _emitField(field, allowPassthrough: false);
      if (field.required) required.add(field.name);
    }
    // Every published component carries the shared weight property; it is never
    // required and always last.
    properties['weight'] = _weightProperty();
    _recordCatalogDef(kWeightDefName, _weightDefinition());

    return <String, Object?>{
      'type': 'object',
      if (model.description case final String description)
        'description': description,
      'properties': properties,
      'required': <Object?>[...required],
    };
  }

  // ---------------------------------------------------------------------------
  // Args (function arguments)
  // ---------------------------------------------------------------------------

  /// The args-form schema map: [emit]'s property emission consumed through
  /// [FunctionModel.fields] — the SAME classifier, no forked shape — minus the
  /// component half, plus `unevaluatedProperties: false` and the top-level `anyOf`.
  Map<String, Object?> _emitArgs(FunctionModel model) {
    final Map<String, Object?> properties = <String, Object?>{};
    final List<String> required = <String>[];
    for (final PropFieldEntry field in model.fields) {
      properties[field.name] = _emitField(field, allowPassthrough: true);
      if (field.required) required.add(field.name);
    }
    // An args schema carries no weight: nothing to record, and _lastDefs stays
    // null, so the catalog composition never gains the Weight def through a
    // function.
    return <String, Object?>{
      'type': 'object',
      'properties': properties,
      'required': <Object?>[...required],
      'unevaluatedProperties': false,
      if (model.topAnyOf case final List<Object?> branches)
        'anyOf': <Object?>[...branches],
    };
  }

  // ---------------------------------------------------------------------------
  // Fields
  // ---------------------------------------------------------------------------

  /// The wire shape for one property: the `Dynamic*` unions, the enum list, the
  /// child/action refs, the nested objects, and the function-route kinds.
  /// [allowPassthrough] (default true — the args route) merges the verbatim
  /// `@A2uiGenProp` passthrough options onto the kind's shape and honours the
  /// function-only schema shapes; [emit]'s component route passes false so a
  /// component's property maps stay exactly as the component goldens pin them.
  Map<String, Object?> _emitField(
    PropFieldEntry field, {
    bool allowPassthrough = true,
  }) {
    // A call-whitelisted prop: emit a catalogDefRef to a def containing a oneOf
    // over the whitelisted @call shapes. The def carries no per-prop annotation
    // keywords; description/default stay on the prop.
    if (field.calls case final List<FunctionSpec> calls
        when calls.isNotEmpty && field.contract != null) {
      final String defName = _callDefName(calls, field.contract!);
      _recordCatalogDef(defName, _callDefinition(calls, field.contract!));
      return <String, Object?>{
        kCatalogDefRef: '#/\$defs/$defName',
        if (field.description case final String description)
          'description': description,
        if (field.defaultValue != null) 'default': field.defaultValue,
      };
    }
    // The wire shape is chosen by the classified kind; the annotation keywords
    // (`description`, `default`) are the only keys allowed to sit beside a marker,
    // so they are merged last and only when present.
    //
    // The plain-scalar carrier: a scalar field whose published shape is the plain
    // JSON scalar rather than the Dynamic* union (`regex.pattern`,
    // `numeric.min`/`max`) emits `{'type': <plainType>}` instead of the union.
    // Exactly TWO explicit spellings carry it — nullability alone never selects
    // the plain shape: `@A2uiGenProp(type: ...)` (threaded to
    // [PropFieldEntry.plainType]), and `@A2uiGenProp(format: <json-scalar-type>)` (a
    // `format` outside the JSON-scalar vocabulary stays the verbatim passthrough).
    // The component route never honours either (allowPassthrough false).
    final String? plain = allowPassthrough
        ? (field.type ?? field.plainType ?? _plainScalarFormat(field.format))
        : null;
    final Map<String, Object?> schema = switch (field.kind) {
      PropFieldKind.string when plain != null => _plainScalar(plain, field),
      PropFieldKind.string => _dynamicUnion(field.scalar ?? ScalarType.string),
      // An `int`-declared number with the `minimum` passthrough is the published
      // `length.min`/`max` shape — a plain `integer`, NOT the DynamicNumber union
      // (ScalarType has no integer member, so int-ness rides
      // PropFieldEntry.isInteger). Without `minimum` the field keeps the union.
      PropFieldKind.number when field.minimum != null && field.isInteger =>
        <String, Object?>{'type': 'integer', 'minimum': field.minimum},
      PropFieldKind.number when plain != null => _plainScalar(plain, field),
      PropFieldKind.number => _dynamicUnion(field.scalar ?? ScalarType.number),
      PropFieldKind.boolean when plain != null => _plainScalar(plain, field),
      PropFieldKind.boolean => _dynamicUnion(
        field.scalar ?? ScalarType.boolean,
      ),
      PropFieldKind.stringList when plain != null => _plainScalar(plain, field),
      PropFieldKind.stringList => _common('dynamicStringList'),
      // A two-way prop is a plain Dynamic* union on the wire (the SDK spells
      // CheckBox/TextField/Slider/ChoicePicker values that way): the write-back is
      // a decoder concern (raw.writable(k)), not a schema one. A writable over
      // a structural enum class is the enum list plus the binding members
      // (A2UIGEN_ISSUE #4): the agent may send the wire string, a
      // {"@path": ...} binding, or a {"@call": ...} call.
      PropFieldKind.writable when field.enumTypeName != null =>
        <String, Object?>{
          'oneOf': <Object?>[
            _enumerated(field),
            _common('dataBinding'),
            _common('functionCall'),
          ],
        },
      PropFieldKind.writable when plain != null => _plainScalar(plain, field),
      PropFieldKind.writable => _dynamicUnion(
        field.scalar ?? ScalarType.string,
      ),
      PropFieldKind.enumerated => _enumerated(field),
      PropFieldKind.child => _common('child'),
      PropFieldKind.childList => _common('childList'),
      PropFieldKind.action => _actionSchema(field),
      // The function-route kinds: the bare map is the `any` shape, the
      // DynamicValue union comes from the common table, and a `List<bool>` arg is
      // the published and/or `array` of DynamicBoolean items.
      PropFieldKind.any => _bareAny(field),
      PropFieldKind.dynamicValue => _common('dynamicValue'),
      // The published and/or `values` items map is the BARE DynamicBoolean marker
      // (FINDING 2) — the union members do not belong inside array items.
      PropFieldKind.booleanList => <String, Object?>{
        'type': 'array',
        'items': _dynamicRef(ScalarType.boolean),
      },
      // A number list (A2UIGEN_ISSUE #3): a bindable union — the literal array
      // of bare DynamicNumber items, or a whole-list DataBinding / FunctionCall.
      // There is no published common type for a number list, so the union
      // carries no `commonTypesRef` marker; int-ness never reaches the schema
      // (JSON numbers carry both, and the decoder rounds).
      PropFieldKind.numberList => <String, Object?>{
        'oneOf': <Object?>[
          <String, Object?>{
            'type': 'array',
            'items': _dynamicRef(ScalarType.number),
          },
          _common('dataBinding'),
          _common('functionCall'),
        ],
      },
      PropFieldKind.nestedProps => _emitNestedObject(
        field,
        allowPassthrough: allowPassthrough,
      ),
      PropFieldKind.arrayOfNestedProps => _emitArrayOfNested(
        field,
        allowPassthrough: allowPassthrough,
      ),
    };
    return <String, Object?>{
      ...(allowPassthrough ? _withPassthrough(schema, field) : schema),
      if (field.description case final String description)
        'description': description,
      // `PropFieldEntry.defaultValue` is null both for "no default" and for an
      // explicit `defaultValue: null`, so test the presence, not the value.
      if (field.defaultValue != null) 'default': field.defaultValue,
    };
  }

  /// The plain-scalar shape an explicit carrier selects: `{'type': <plain>}` plus
  /// `minimum` for the `integer` spelling. The `minimum`/`minItems`/`format`
  /// passthroughs still merge beside it in [_withPassthrough] — the shape's own
  /// `minimum` wins there. The `description`/`default` merge is **not** this map's
  /// job: every shape goes through the single annotation-keyword merge at the end
  /// of [_emitField]. A plain branch must never return early from there.
  Map<String, Object?> _plainScalar(String plain, PropFieldEntry field) {
    return <String, Object?>{
      'type': plain,
      if (plain == 'integer' && field.minimum != null) 'minimum': field.minimum,
    };
  }

  /// The JSON-scalar vocabulary the `format` passthrough doubles as a plain-scalar
  /// carrier for (the golden's FINDING 1 placeholder spelling): `format: 'number'`
  /// on a `num` field means the published bare `{'type': 'number'}` shape. Any
  /// other `format` (`'uri'`, …) stays the verbatim `format` key.
  static String? _plainScalarFormat(String? format) => switch (format) {
    'string' || 'number' || 'boolean' || 'integer' => format,
    _ => null,
  };

  /// The verbatim `@A2uiGenProp` passthrough options: `oneOf` REPLACES the kind's
  /// shape; `minimum`/`minItems`/`format` merge beside it in the published key
  /// order. A component's fields carry none of them, so the component emit is
  /// unchanged. A `minimum` already carried by the shape itself is not re-merged.
  Map<String, Object?> _withPassthrough(
    Map<String, Object?> schema,
    PropFieldEntry field,
  ) {
    if (field.oneOf case final List<Object?> members) {
      // An *explicit* `@A2uiGenProp(type:)` pins the field's own wire type, so it sits
      // beside the declared branches (the published `alert.text` shape). Without it
      // the declared member list replaces the kind's shape, as it always has.
      if (field.type case final String type) {
        return <String, Object?>{
          'type': type,
          'oneOf': <Object?>[...members],
        };
      }
      return <String, Object?>{
        'oneOf': <Object?>[...members],
      };
    }
    return <String, Object?>{
      ...schema,
      if (field.minimum case final num minimum)
        if (!schema.containsKey('minimum')) 'minimum': minimum,
      if (field.minItems case final int minItems) 'minItems': minItems,
      // A `format` inside the JSON-scalar vocabulary is the plain-scalar carrier
      // (see [_plainScalarFormat]) — consumed by the shape, not re-emitted. Any
      // other `format` ('uri', …) merges verbatim beside the shape.
      if (field.format case final String format)
        if (_plainScalarFormat(format) == null) 'format': format,
    };
  }

  /// A hand-written enum class field (`PropFieldKind.enumerated`) →
  /// `{'type': 'string', 'enum': [...]}` with `field.enumWireValues` in
  /// declaration order. The emitted map is unchanged from the old `@A2uiEnum`
  /// spelling (wire fidelity: the goldens stay byte-identical).
  Map<String, Object?> _enumerated(PropFieldEntry field) {
    return <String, Object?>{
      'type': 'string',
      'enum': <Object?>[...field.enumWireValues],
    };
  }

  /// The untyped/`any` argument (`PropFieldKind.any`): the bare map — no `type`,
  /// no marker. The annotation keywords merge in the caller, so a described `any`
  /// is the `{description}`-only map the published schema spells.
  Map<String, Object?> _bareAny(PropFieldEntry field) {
    return <String, Object?>{};
  }

  Map<String, Object?> _dynamicUnion(ScalarType scalar) =>
      _common(switch (scalar) {
        ScalarType.string => 'dynamicString',
        ScalarType.number => 'dynamicNumber',
        ScalarType.boolean => 'dynamicBoolean',
      });

  /// The **bare** `Dynamic*` marker map — the shape a published array `items` uses
  /// (the `and`/`or` `values` items, FINDING 2): just the `commonTypesRef` marker,
  /// no union members.
  Map<String, Object?> _dynamicRef(ScalarType scalar) => <String, Object?>{
    kCommonTypesRef:
        'common_types.json#/\$defs/${switch (scalar) {
          ScalarType.string => 'DynamicString',
          ScalarType.number => 'DynamicNumber',
          ScalarType.boolean => 'DynamicBoolean',
        }}',
  };

  /// One `CommonSchemasV1` member shape from `schema_eval.dart`'s
  /// [commonSchemaFallback] table — deep-copied so callers may merge annotations
  /// into it.
  Map<String, Object?> _common(String memberName) {
    final Map<String, Object?>? shape = commonSchemaFallback(memberName);
    if (shape == null) {
      throw StateError(
        'schema_eval.dart has no CommonSchemasV1 shape for '
        '"$memberName"',
      );
    }
    return _deepCopyMap(shape);
  }

  // ---------------------------------------------------------------------------
  // Nested props classes
  // ---------------------------------------------------------------------------

  /// A nested props class is an object of its own fields: no `component`
  /// discriminator, no `component` in `required`, and no `weight`.
  /// [allowPassthrough] is threaded from [_emitField] so the route is consistent
  /// at every depth: a nested object inside a **component** keeps its inner fields
  /// exactly as the component goldens pin them, while one inside an **args** class
  /// honours the plain carrier and the passthrough options.
  ///
  /// When [PropFieldEntry.bindable] is `true` (A2UIGEN_ISSUE #2, opt-in), the
  /// object schema is wrapped in a `oneOf` union with the DataBinding and
  /// FunctionCall members, so the agent may send a literal object, a
  /// `{"@path": ...}` binding, or a `{"@call": ...}` function call. There is no
  /// published common type for a *typed* nested object, so the union carries no
  /// `commonTypesRef` marker.
  ///
  /// **CAUTION:** a2ui_core 0.9.0 GenericBinder does not shape-recurse such
  /// unions; inner literal bindings may be silently unresolved at runtime. The
  /// flag defaults to false until the core fix lands.
  Map<String, Object?> _emitNestedObject(
    PropFieldEntry field, {
    bool allowPassthrough = true,
  }) {
    final PropsModel? nested = field.nested;
    if (nested == null) {
      throw StateError(
        'Nested field "${field.name}" has no nested PropsModel; the props '
        'reader must resolve a nested @A2uiGenProps class before emission.',
      );
    }
    final Map<String, Object?> properties = <String, Object?>{};
    final List<String> required = <String>[];
    for (final PropFieldEntry inner in nested.fields) {
      properties[inner.name] = _emitField(
        inner,
        allowPassthrough: allowPassthrough,
      );
      if (inner.required) required.add(inner.name);
    }
    final Map<String, Object?> object = <String, Object?>{
      'type': 'object',
      'properties': properties,
      'required': <Object?>[...required],
    };
    if (!field.bindable) return object;
    return <String, Object?>{
      'oneOf': <Object?>[
        object,
        _common('dataBinding'),
        _common('functionCall'),
      ],
    };
  }

  /// An array-of-nested-props: the typed array, optionally wrapped in the same
  /// bindable union as [_emitNestedObject] when [PropFieldEntry.bindable] is
  /// `true` (A2UIGEN_ISSUE #2, opt-in). When bindable, the agent may bind the
  /// whole array from the DataModel (`{"@path": ...}`) or a function call
  /// instead of inlining N literal rows with per-index bindings.
  ///
  /// **CAUTION:** a2ui_core 0.9.0 GenericBinder does not shape-recurse such
  /// unions; keep `bindable` false until the core fix lands.
  Map<String, Object?> _emitArrayOfNested(
    PropFieldEntry field, {
    bool allowPassthrough = true,
  }) {
    final Map<String, Object?> array = <String, Object?>{
      'type': 'array',
      'items': _emitNestedObject(field, allowPassthrough: allowPassthrough),
    };
    if (!field.bindable) return array;
    return <String, Object?>{
      'oneOf': <Object?>[
        array,
        _common('dataBinding'),
        _common('functionCall'),
      ],
    };
  }

  // ---------------------------------------------------------------------------
  // Call whitelist
  // ---------------------------------------------------------------------------

  String _callDefName(List<FunctionSpec> calls, CallContract contract) {
    final String names = calls
        .map((FunctionSpec spec) => spec.name)
        .join('_Or_');
    final String suffix = switch (contract) {
      CallContract.callOnly => 'callOnly',
      CallContract.literalOrCall => 'literalOrCall',
      CallContract.dynamicValue => 'dynamicValue',
      CallContract.literalOnly => 'literalOnly',
      _ => 'custom',
    };
    return 'FunctionCall_${suffix}_$names';
  }

  Map<String, Object?> _callDefinition(
    List<FunctionSpec> calls,
    CallContract contract,
  ) {
    return <String, Object?>{
      'oneOf': <Object?>[
        for (final FunctionSpec spec in calls)
          <String, Object?>{
            'type': 'object',
            'properties': <String, Object?>{
              '@call': <String, Object?>{'const': spec.name},
              'args': _deepCopyValue(spec.argumentSchemaMap),
            },
            'required': <Object?>['@call', 'args'],
            'additionalProperties': contract.additionalProperties,
          },
      ],
    };
  }

  // ---------------------------------------------------------------------------
  // Action axis
  // ---------------------------------------------------------------------------

  Map<String, Object?> _actionSchema(PropFieldEntry field) {
    final ActionContract? contract = field.actionContract;
    if (contract == null ||
        (contract.allowEvent && contract.allowFunctionCall)) {
      return _common('action');
    }
    final String defName = _actionDefName(contract);
    _recordCatalogDef(defName, _actionDefinition(contract));
    return <String, Object?>{kCatalogDefRef: '#/\$defs/$defName'};
  }

  String _actionDefName(ActionContract contract) {
    if (contract.allowEvent && !contract.allowFunctionCall) {
      return 'Action_eventOnly';
    }
    if (!contract.allowEvent && contract.allowFunctionCall) {
      return 'Action_functionCallOnly';
    }
    return 'Action_custom_${contract.allowEvent}_${contract.allowFunctionCall}';
  }

  Map<String, Object?> _actionDefinition(ActionContract contract) {
    final List<Object?> branches = <Object?>[];
    if (contract.allowEvent) {
      branches.add(<String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'event': <String, Object?>{'type': 'object'},
        },
        'required': <Object?>['event'],
      });
    }
    if (contract.allowFunctionCall) {
      branches.add(<String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'functionCall': _common('functionCall'),
        },
        'required': <Object?>['functionCall'],
      });
    }
    return <String, Object?>{'anyOf': branches};
  }

  // ---------------------------------------------------------------------------
  // Catalog definitions
  // ---------------------------------------------------------------------------

  void _recordCatalogDef(String name, Map<String, Object?> definition) {
    (_lastDefs ??= <String, Object?>{})[name] = definition;
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  static Map<String, Object?> _deepCopyMap(Map<Object?, Object?> source) {
    return <String, Object?>{
      for (final MapEntry<Object?, Object?> entry in source.entries)
        entry.key! as String: _deepCopyValue(entry.value),
    };
  }

  // ---------------------------------------------------------------------------
  // Markers
  // ---------------------------------------------------------------------------

  /// The annotation keywords `a2ui_core`'s `Catalog._unbundleMarkers` keeps beside
  /// an unwrapped marker.
  static const Set<String> _annotationKeywords = <String>{
    'description',
    'title',
    'default',
    'deprecated',
    'readOnly',
    'writeOnly',
    'examples',
  };

  /// Rewrites every `commonTypesRef`/`catalogDefRef` marker in [node] into the bare
  /// `{'$ref': ...}` map `_unbundleMarkers` would produce — the `$ref` plus only the
  /// annotation keywords that survive unbundling. [isPropertiesMap] marks the
  /// position `_unbundleMarkers`' `isPropertiesMap` branch uses: the component's own
  /// `properties` map, whose *values* are property schemas — the recursion descends
  /// into them without unwrapping. Below a property map the flag resets.
  static Object? _bareRefs(
    Object? node,
    Map<String, Object?>? definitions, {
    bool isPropertiesMap = false,
  }) {
    if (node is List) {
      return <Object?>[
        for (final Object? item in node) _bareRefs(item, definitions),
      ];
    }
    if (node is! Map) return node;
    if (!isPropertiesMap) {
      if (node[kCommonTypesRef] case final String marker) {
        return <String, Object?>{
          r'$ref': _externalRef(marker),
          for (final MapEntry<Object?, Object?> entry in node.entries)
            if (_annotationKeywords.contains(entry.key))
              entry.key! as String: _deepCopyValue(entry.value),
        };
      }
      if (node[kCatalogDefRef] case final String marker) {
        final Map<String, Object?>? targetDef = _lookupDef(marker, definitions);
        return <String, Object?>{
          r'$ref': marker,
          for (final MapEntry<Object?, Object?> entry in node.entries)
            if (_annotationKeywords.contains(entry.key) &&
                (targetDef == null ||
                    !_jsonEquals(entry.value, targetDef[entry.key])))
              entry.key! as String: _deepCopyValue(entry.value),
        };
      }
    }
    return <String, Object?>{
      for (final MapEntry<Object?, Object?> entry in node.entries)
        entry.key! as String: _bareRefs(
          entry.value,
          definitions,
          // Only the component's own properties map is shielded; a `properties`
          // key deeper down holds schema values and is unwrapped normally.
          isPropertiesMap: isPropertiesMap && entry.key == 'properties',
        ),
    };
  }

  /// [ref], a reference into some spelling of `common_types.json`, as the relative
  /// `common_types.json#...` a catalog document uses.
  static String _externalRef(String ref) {
    final int hash = ref.indexOf('#');
    return hash == -1 ? ref : 'common_types.json${ref.substring(hash)}';
  }

  /// The definition [ref] (`#/$defs/<Name>`) names in [defs], or null.
  static Map<String, Object?>? _lookupDef(
    String ref,
    Map<String, Object?>? defs,
  ) {
    if (defs == null || !ref.startsWith(r'#/$defs/')) return null;
    final String tail = ref.substring(8);
    if (tail.contains('/')) return null;
    final String defName = tail.replaceAll('~1', '/').replaceAll('~0', '~');
    final Object? target = defs[defName];
    if (target is! Map) return null;
    return target.cast<String, Object?>();
  }

  /// Whether the JSON values [a] and [b] are equal.
  static bool _jsonEquals(Object? a, Object? b) {
    if (a is Map && b is Map) {
      if (a.length != b.length) return false;
      for (final MapEntry<Object?, Object?> entry in a.entries) {
        if (!b.containsKey(entry.key) ||
            !_jsonEquals(entry.value, b[entry.key])) {
          return false;
        }
      }
      return true;
    }
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (int i = 0; i < a.length; i++) {
        if (!_jsonEquals(a[i], b[i])) return false;
      }
      return true;
    }
    return a == b;
  }

  static Object? _deepCopyValue(Object? value) {
    if (value is Map) return _deepCopyMap(value);
    if (value is List) {
      return <Object?>[for (final Object? item in value) _deepCopyValue(item)];
    }
    return value;
  }
}
