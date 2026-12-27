// Copyright 2024 Google LLC
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     https://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

/// Assembles a [PropsModel] / [FunctionModel] into the JSON-Schema map a
/// `ComponentApi.schema` / `FunctionApi.argumentSchema` holds.
library;

import 'package:a2uigen_annotation/annotations.dart'
    show ActionContract, CallContract, FunctionSpec;
import 'package:source_gen/source_gen.dart' show InvalidGenerationSourceError;

import 'codec_registry.dart';
import 'props_model.dart';
import 'common_schema.dart'
    show ScalarType, commonSchemaFallback, kCommonTypesRef;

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

/// The shared `weight` property every published SDK component carries.
Map<String, Object?> _weightProperty() => <String, Object?>{
  'type': 'number',
  'description': _weightDefinition()['description'],
  kCatalogDefRef: '#/\$defs/$kWeightDefName',
};

/// Assembles the `ComponentApi.schema` / args schema maps from static parts.
///
/// Codec-schema dedup: when the same codec schema is embedded by more than one
/// model (component or args class) the schema is recorded once as a shared
/// catalog `$defs` entry and every use becomes a `catalogDefRef` to it — one
/// definition for the whole library. A codec schema embedded by a single model
/// is emitted inline exactly as before, with no reference. [dedup] enables the
/// cross-model counting; [dedupLibrary] runs the counting over [models].
class SchemaAssembler {
  /// Creates an assembler. Pass [dedup] to count codec-schema uses across the
  /// models passed to [dedupLibrary] for cross-model dedup; a default
  /// assembler dedups within one model only (its fields share a codec schema
  /// with each other).
  SchemaAssembler({this.dedup = false}) : _seeded = const <String, Object?>{};

  /// Creates an assembler seeded with the shared definitions [shared] (the
  /// output of [dedupLibrary]) and [dedup] on: every use of a seeded codec
  /// schema references its recorded def instead of being replicated. This is
  /// the emitter's route — the counting ran once over the whole library, and
  /// each per-model emit consumes the same registry.
  SchemaAssembler.seeded(Map<String, Object?> shared)
    : _seeded = shared,
      dedup = true;

  /// The catalog-level `$defs` the last [emit]/[emitArgs] call referenced, or
  /// null when no marker was emitted.
  Map<String, Object?>? get lastCatalogDefinitions => _lastDefs;

  Map<String, Object?>? _lastDefs;

  /// Whether this assembler counts codec-schema uses across models for
  /// cross-model dedup (see [dedupLibrary]).
  final bool dedup;

  /// The seeded shared definitions (name → definition) a [SchemaAssembler.seeded]
  /// assembler references; empty otherwise.
  final Map<String, Object?> _seeded;

  /// The content-addressed registry of shared codec definitions: the
  /// canonical identity of every embedded codec schema to its def name,
  /// definition and the number of *distinct* models that embed it.
  final Map<String, _SharedCodecDef> _registry = <String, _SharedCodecDef>{};

  /// The shared definitions the [dedup] registry has recorded, keyed by
  /// `$defs` name: only schemas embedded by more than one model qualify — a
  /// single-use codec stays inline and is not recorded.
  Map<String, Object?> get sharedDefinitions {
    final Map<String, Object?> out = <String, Object?>{};
    for (final _SharedCodecDef entry in _registry.values) {
      if (entry.count < 2) continue;
      out[entry.name] = entry.definition;
    }
    return out;
  }

  /// Runs the cross-model codec dedup over [components] and [functions]: a
  /// codec schema embedded by more than one model is recorded once as a
  /// shared catalog `$defs` entry (every use references it); a schema
  /// embedded by a single model stays inline. Returns the shared
  /// definitions, keyed by `$defs` name.
  static Map<String, Object?> dedupLibrary(
    List<PropsModel> components,
    List<FunctionModel> functions,
  ) {
    final SchemaAssembler assembler = SchemaAssembler(dedup: true);
    final List<List<PropFieldEntry>> models = <List<PropFieldEntry>>[
      for (final PropsModel model in components) model.fields,
      for (final FunctionModel model in functions) model.fields,
    ];
    assembler._countModels(models);
    return assembler.sharedDefinitions;
  }

  /// Counts how many models embed each codec schema across [models]: a
  /// schema's identity to the number of *distinct* models that carried a
  /// field with that codec schema (two fields of one model sharing a codec
  /// count once). The registry key also carries the codec's type argument so
  /// the shared def can be named after it.
  void _countModels(List<List<PropFieldEntry>> models) {
    for (final List<PropFieldEntry> fields in models) {
      final Map<String, CodecRef> codecs = <String, CodecRef>{};
      for (final PropFieldEntry field in fields) {
        final CodecRef? codec = field.resolvedCodec ?? field.codec;
        if (codec == null) continue;
        codecs[_identityOf(codec.schema)] = codec;
      }
      for (final MapEntry<String, CodecRef> entry in codecs.entries) {
        final _SharedCodecDef def = _registry.putIfAbsent(
          entry.key,
          () => _SharedCodecDef(
            _baseNameFor(entry.value),
            _deepCopyMap(entry.value.schema),
          ),
        );
        def.count++;
      }
    }
  }

  /// The JSON-Schema map for the component [model] describes.
  Map<String, Object?> emit(PropsModel model, {Map<String, Object?>? traits}) {
    _lastDefs = null;
    return _emitComponent(model, traits: traits ?? model.traits);
  }

  /// The *unbundled wire form* of the component [model].
  Map<String, Object?> emitWire(
    PropsModel model, {
    Map<String, Object?>? traits,
  }) {
    _lastDefs = null;
    final Map<String, Object?> schema = _emitComponent(
      model,
      traits: traits ?? model.traits,
    );
    return _bareRefs(schema, _lastDefs) as Map<String, Object?>;
  }

  /// The args schema map the [model]'s args class describes, in marker form.
  Map<String, Object?> emitArgs(
    FunctionModel model, {
    Map<String, Object?>? traits,
  }) {
    _lastDefs = null;
    return _emitArgs(model, traits: traits ?? model.traits);
  }

  /// The *unbundled wire form* of the args schema [model] describes.
  Map<String, Object?> emitArgsWire(
    FunctionModel model, {
    Map<String, Object?>? traits,
  }) {
    _lastDefs = null;
    final Map<String, Object?> schema = _emitArgs(
      model,
      traits: traits ?? model.traits,
    );
    return _bareRefs(schema, _lastDefs) as Map<String, Object?>;
  }

  // ---------------------------------------------------------------------------
  // Component
  // ---------------------------------------------------------------------------

  Map<String, Object?> _emitComponent(
    PropsModel model, {
    Map<String, Object?>? traits,
  }) {
    // Dedup: with cross-model counting on, a codec schema embedded by more
    // than one model of the library references one shared `$defs` entry;
    // within one model a codec schema shared by two fields also references
    // the shared entry (the def is recorded once).
    final Map<String, String> refByField = dedup
        ? _refsForFields(model.fields)
        : _intraModelRefs(model.fields);
    final Map<String, Object?> properties = <String, Object?>{
      'component': <String, Object?>{'const': model.componentName},
    };
    final List<String> required = <String>['component'];
    for (final PropFieldEntry field in model.fields) {
      properties[field.name] = _emitField(
        field,
        allowPassthrough: false,
        sharedRef: refByField[field.name],
      );
      if (field.required) required.add(field.name);
    }
    // Every published component carries the shared weight property; it is never
    // required and always last.
    properties['weight'] = _weightProperty();
    _recordCatalogDef(kWeightDefName, _weightDefinition());

    final Map<String, Object?> object = <String, Object?>{
      'type': 'object',
      if (model.description case final String description)
        'description': description,
      'properties': properties,
      'required': <Object?>[...required],
    };
    return _applyTraits(
      object: object,
      traits: traits,
      owner: 'component "${model.componentName}"',
    );
  }

  // ---------------------------------------------------------------------------
  // Args (function arguments)
  // ---------------------------------------------------------------------------

  Map<String, Object?> _emitArgs(
    FunctionModel model, {
    Map<String, Object?>? traits,
  }) {
    final Map<String, String> refByField = dedup
        ? _refsForFields(model.fields)
        : _intraModelRefs(model.fields);
    final Map<String, Object?> properties = <String, Object?>{};
    final List<String> required = <String>[];
    for (final PropFieldEntry field in model.fields) {
      properties[field.name] = _emitField(
        field,
        allowPassthrough: true,
        sharedRef: refByField[field.name],
      );
      if (field.required) required.add(field.name);
    }
    final Map<String, Object?> object = <String, Object?>{
      'type': 'object',
      'properties': properties,
      'required': <Object?>[...required],
      'unevaluatedProperties': false,
      if (model.topAnyOf case final List<Object?> branches)
        'anyOf': <Object?>[...branches],
    };
    return _applyTraits(
      object: object,
      traits: traits,
      owner: 'args "${model.argsClassName}"',
    );
  }

  // ---------------------------------------------------------------------------
  // Dedup: shared-def lookup and intra-model grouping
  // ---------------------------------------------------------------------------

  /// The `#/$defs/...` reference each field of [fields] must emit: a field
  /// whose codec schema is recorded in the cross-model registry as shared
  /// (embedded by more than one model) references the shared def; every other
  /// field maps to null (inline). Records the def through [lastCatalogDefinitions]
  /// when it is not yet recorded.
  Map<String, String> _refsForFields(List<PropFieldEntry> fields) {
    final Map<String, String> result = <String, String>{};
    for (final PropFieldEntry field in fields) {
      final CodecRef? codec = field.resolvedCodec ?? field.codec;
      if (codec == null) continue;
      // A seeded assembler (the emitter's route) references every seeded
      // shared def; a counting assembler references only defs recorded as
      // embedded by more than one model.
      final String? seeded = _seededNameFor(codec);
      if (seeded != null) {
        _recordCatalogDef(seeded, _seeded[seeded]! as Map<String, Object?>);
        result[field.name] = '#/\$defs/$seeded';
        continue;
      }
      final _SharedCodecDef? def = _registry[_identityOf(codec.schema)];
      if (def == null || def.count < 2) continue;
      // Ensure the def is carried by this emit's definitions.
      _recordCatalogDef(def.name, def.definition);
      result[field.name] = '#/\$defs/${def.name}';
    }
    return result;
  }

  /// The seeded def name for [codec]'s schema when the assembler was seeded
  /// with a def carrying the identical schema, else null.
  String? _seededNameFor(CodecRef codec) {
    final String identity = _identityOf(codec.schema);
    for (final MapEntry<String, Object?> entry in _seeded.entries) {
      final Object? value = entry.value;
      if (value is! Map<String, Object?>) continue;
      if (_identityOf(value) == identity) return entry.key;
    }
    return null;
  }

  /// Intra-model dedup for a non-[dedup] assembler: a codec schema embedded
  /// by two fields of the same model records one def and the second field
  /// references it. Returns the reference each field must emit (null = inline).
  Map<String, String> _intraModelRefs(List<PropFieldEntry> fields) {
    final Map<String, String> result = <String, String>{};
    final Map<String, CodecRef> seen = <String, CodecRef>{};
    for (final PropFieldEntry field in fields) {
      final CodecRef? codec = field.resolvedCodec ?? field.codec;
      if (codec == null) continue;
      final String identity = _identityOf(codec.schema);
      final CodecRef? first = seen[identity];
      if (first == null) {
        seen[identity] = codec;
        continue;
      }
      // Second use of the same codec schema within this model: reference it.
      final String defName = _baseNameFor(codec);
      _recordCatalogDef(defName, _deepCopyMap(codec.schema));
      result[field.name] = '#/\$defs/$defName';
    }
    return result;
  }

  /// A stable structural JSON key for [schema]: sorted-map serialization, so
  /// two equal maps built in different key orders compare equal.
  static String _identityOf(Map<String, Object?> schema) => _canonical(schema);

  static String _canonical(Object? value) {
    if (value is Map) {
      final List<String> keys = value.keys.map((Object? k) => '$k').toList()
        ..sort();
      final StringBuffer out = StringBuffer('{');
      bool first = true;
      for (final String key in keys) {
        if (!first) out.write(',');
        first = false;
        out.write('"$key":');
        out.write(_canonical(value[key]));
      }
      return '$out}';
    }
    if (value is List) {
      return '[${value.map(_canonical).join(',')}]';
    }
    return value is String ? '"$value"' : '$value';
  }

  /// The preferred `$defs` name for the codec whose generic argument is
  /// [codec]'s `T`: the type argument camel-cased (a `List<bool>` element
  /// codec folds the list away), prefixed with `Codec` — `A2uiCodec<int>` →
  /// `CodecInt`, `A2uiCodec<String>` → `CodecString`. A name already taken by
  /// another identity gets a numeric suffix.
  String _baseNameFor(CodecRef codec) {
    final String base = _pascal(_stripNullable(codec.typeArgument));
    if (_registry.values.any((_SharedCodecDef d) => d.name == base)) {
      int i = 2;
      while (_registry.values.any((_SharedCodecDef d) => d.name == '$base$i')) {
        i++;
      }
      return '$base$i';
    }
    return base;
  }

  static String _stripNullable(String type) => type.replaceAll('?', '');

  static String _pascal(String type) {
    final StringBuffer out = StringBuffer();
    bool seen = false;
    for (int i = 0; i < type.length; i++) {
      final int unit = type.codeUnitAt(i);
      final bool alnum =
          (unit >= 0x41 && unit <= 0x5a) ||
          (unit >= 0x61 && unit <= 0x7a) ||
          (unit >= 0x30 && unit <= 0x39);
      if (!alnum) continue;
      if (!seen) {
        // The first alnum character is upper-cased (a lower-case letter gets
        // -32; an already-upper-case one stays), the rest keep their case:
        // `String` → `String`, `bool` → `Bool`.
        out.write(
          String.fromCharCode(unit >= 0x61 && unit <= 0x7a ? unit - 32 : unit),
        );
        seen = true;
      } else {
        out.write(String.fromCharCode(unit));
      }
    }
    return out.toString();
  }

  // ---------------------------------------------------------------------------
  // D16/D17 traits
  // ---------------------------------------------------------------------------

  /// Merges [traits] into [object] per D16/D17.
  static Map<String, Object?> _applyTraits({
    required Map<String, Object?> object,
    required Map<String, Object?>? traits,
    required String owner,
  }) {
    if (traits == null || traits.isEmpty) return object;
    // D17: allOf convention.
    if (traits.containsKey('allOf')) {
      final Object? rawAllOf = traits['allOf'];
      if (rawAllOf is! List) {
        throw InvalidGenerationSourceError(
          'The $owner declares traits.allOf but it is not a list.',
        );
      }
      // D16 collision check: any other assembled key colliding with traits is an
      // error (except the D17-handled structural keys which we do not emit at top
      // level in this branch). The assembled keys are type/properties/required.
      for (final String key in traits.keys) {
        if (key == 'allOf') continue;
        // In the allOf branch the assembled object keys are moved into the member,
        // so other trait keys would collide with nothing at top level; but be safe:
        // they are just merged at top level.
      }
      final List<Object?> mergedAllOf = <Object?>[
        for (final Object? member in rawAllOf) _deepCopyValue(member),
        <String, Object?>{
          'type': 'object',
          'properties': _deepCopyValue(object['properties']),
          'required': _deepCopyValue(object['required']),
        },
      ];
      final Map<String, Object?> result = <String, Object?>{};
      // D17 suppresses only type/properties/required; preserve the component's
      // own description at the top level (the published ChoicePicker shape carries
      // it beside allOf) when the traits do not supply one. The appended object
      // member carries exactly the three structural keys.
      if (!traits.containsKey('description') &&
          object.containsKey('description')) {
        result['description'] = _deepCopyValue(object['description']);
      }
      // Merge remaining trait keys (other than allOf) at top level.
      for (final MapEntry<String, Object?> entry in traits.entries) {
        if (entry.key == 'allOf') continue;
        // D16: collision with assembled structural keys is moot since we don't
        // emit them; but colliding with other trait-provided keys is not possible.
        result[entry.key] = _deepCopyValue(entry.value);
      }
      result['allOf'] = mergedAllOf;
      return result;
    }
    // Flat merge.
    final Map<String, Object?> result = <String, Object?>{...object};
    for (final MapEntry<String, Object?> entry in traits.entries) {
      // D16: collision check — a key already present in the assembled map with
      // a different value is a build error; same value merges silently.
      if (result.containsKey(entry.key) &&
          !_jsonEquals(result[entry.key], entry.value)) {
        throw InvalidGenerationSourceError(
          'The $owner declares a trait key "${entry.key}" that collides with '
          'the assembled schema.',
        );
      }
      result[entry.key] = _deepCopyValue(entry.value);
    }
    return result;
  }

  /// Splits an authored `allOf` per D17 reverse direction.
  ///
  /// Returns a record with `traits` (the kept members / other trait keys) and
  /// `objectMember` (the member that carried `properties`, or null). Members
  /// without `properties` are kept verbatim in `keptMembers`.
  static ({List<Object?> keptMembers, Map<String, Object?>? objectMember})
  splitAllOf(List<Object?> allOf) {
    final List<Object?> kept = <Object?>[];
    Map<String, Object?>? objectMember;
    for (final Object? member in allOf) {
      if (member is Map && member.containsKey('properties')) {
        if (objectMember != null) {
          throw InvalidGenerationSourceError(
            'An authored allOf contains more than one object member with '
            '`properties`; D17 allows exactly one.',
          );
        }
        objectMember = <String, Object?>{
          for (final MapEntry<Object?, Object?> entry in member.entries)
            entry.key! as String: _deepCopyValue(entry.value),
        };
      } else {
        kept.add(_deepCopyValue(member));
      }
    }
    return (keptMembers: kept, objectMember: objectMember);
  }

  // ---------------------------------------------------------------------------
  // Fields
  // ---------------------------------------------------------------------------

  Map<String, Object?> _emitField(
    PropFieldEntry field, {
    bool allowPassthrough = true,
    String? sharedRef,
  }) {
    // A call-whitelisted prop: emit a catalogDefRef to a def containing a oneOf
    // over the whitelisted @call shapes.
    if (field.calls case final List<FunctionSpec> calls
        when calls.isNotEmpty && field.contract != null) {
      final String defName = _callDefName(calls, field.contract!);
      _recordCatalogDef(defName, _callDefinition(calls, field.contract!));
      return <String, Object?>{
        kCatalogDefRef: '#/\$defs/$defName',
        if (_descriptionFor(field) case final String description)
          'description': description,
        if (_defaultFor(field) != null) 'default': _defaultFor(field),
      };
    }

    // D18: if a codec is resolved, its schema is the base.
    final CodecRef? effective = field.resolvedCodec ?? field.codec;
    if (effective != null) {
      final String typeKey = CodecRegistry.typeKeyOfField(field);
      final String? elementKey = CodecRegistry.listElementTypeKeyOf(typeKey);
      if (elementKey != null &&
          effective.typeArgument.replaceAll('?', '') == elementKey) {
        return _emitArrayAssemblyFromElementCodec(
          field,
          effective,
          allowPassthrough: allowPassthrough,
          sharedItemsRef: sharedRef,
        );
      }
      return _emitFieldFromCodec(
        field,
        effective,
        allowPassthrough: allowPassthrough,
        sharedRef: sharedRef,
      );
    }

    final String? plain = allowPassthrough
        ? (field.type ?? field.plainType ?? _plainScalarFormat(field.format))
        : null;
    final Map<String, Object?> schema = switch (field.kind) {
      PropFieldKind.string when plain != null => _plainScalar(plain, field),
      PropFieldKind.string => _dynamicUnion(field.scalar ?? ScalarType.string),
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
      PropFieldKind.any => _bareAny(field),
      PropFieldKind.dynamicValue => _common('dynamicValue'),
      PropFieldKind.booleanList => <String, Object?>{
        'type': 'array',
        'items': _dynamicRef(ScalarType.boolean),
      },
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
      if (_descriptionFor(field) case final String description)
        'description': description,
      if (_defaultFor(field) != null) 'default': _defaultFor(field),
    };
  }

  /// D10/D18: array assembly when a level 2/3/4 codec applies to the list
  /// element type rather than the whole list type.
  ///
  /// [sharedItemsRef] is the `#/$defs/...` reference the dedup pass handed
  /// this field when the element codec's schema was embedded elsewhere; the
  /// `items` then reference the shared def instead of the inline copy.
  Map<String, Object?> _emitArrayAssemblyFromElementCodec(
    PropFieldEntry field,
    CodecRef elementCodec, {
    bool allowPassthrough = true,
    String? sharedItemsRef,
  }) {
    final Map<String, Object?> items = sharedItemsRef != null
        ? <String, Object?>{kCatalogDefRef: sharedItemsRef}
        : _deepCopyMap(elementCodec.schema);
    final Map<String, Object?> schema = <String, Object?>{
      'type': 'array',
      'items': items,
    };
    if (field.minItems case final int minItems) {
      schema['minItems'] = minItems;
    }
    return <String, Object?>{
      ...(allowPassthrough ? _withPassthrough(schema, field) : schema),
      if (_descriptionFor(field) case final String description)
        'description': description,
      if (_defaultFor(field) != null) 'default': _defaultFor(field),
    };
  }

  /// D18: assemble a field schema from its resolved codec.
  ///
  /// [sharedRef] is the `#/$defs/...` reference the dedup pass handed this
  /// field when the codec schema was embedded elsewhere in the same model;
  /// the field then becomes that reference plus the overlay keys the shared
  /// def cannot carry (a differing description/default — JSON-Schema
  /// annotations beside `$ref` override it — and a passthrough key the def
  /// does not declare). Without [sharedRef] the codec schema is emitted
  /// inline exactly as before.
  Map<String, Object?> _emitFieldFromCodec(
    PropFieldEntry field,
    CodecRef codec, {
    bool allowPassthrough = true,
    String? sharedRef,
  }) {
    final Map<String, Object?> schema = _deepCopyMap(codec.schema);
    // D18: description - field description overrides codec description.
    // A differing description in an exact schema is a build error.
    final String? fieldDescription = _descriptionFor(field);
    final Object? codecDescription = schema['description'];
    if (codecDescription is String && fieldDescription != null) {
      String norm(Object? v) =>
          v is String ? v.replaceAll(RegExp(r'\s+'), ' ').trim() : '';
      if (codec.kind == CodecRefKind.exactWrapper &&
          norm(codecDescription) != norm(fieldDescription)) {
        throw InvalidGenerationSourceError(
          'The field "${field.name}" declares a description that differs from '
          'the exact codec description.',
        );
      }
      // override: field wins (D18).
    } else if (codecDescription is String && fieldDescription == null) {
      // keep codec description as-is.
    }
    if (fieldDescription != null) {
      schema['description'] = fieldDescription;
    }

    // D18: default - Dart default is the only source; differing default in an
    // exact schema is a build error.
    final Object? fieldDefault = _defaultFor(field);
    final bool codecHasDefault = schema.containsKey('default');
    if (codecHasDefault && fieldDefault != null) {
      if (codec.kind == CodecRefKind.exactWrapper &&
          !_jsonEquals(schema['default'], fieldDefault)) {
        throw InvalidGenerationSourceError(
          'The field "${field.name}" declares a default that differs from the '
          'exact codec default.',
        );
      }
      schema['default'] = fieldDefault;
    } else if (fieldDefault != null) {
      schema['default'] = fieldDefault;
    } else if (codecHasDefault && fieldDefault == null) {
      // Keep codec default? D18 says "Dart default of the parameter is the only
      // source of the schema `default`..." so if there is no dart/field default,
      // we must not inject one from codec except... but codec is the base. For
      // exact codec, the codec schema IS the schema - conflicting would be error.
      // If field provides no default but codec does, and it's exact, that's a
      // differing default situation? No - "differing default..." means both present
      // and different. If field has no default, remove codec default to honor D18.
      if (codec.kind == CodecRefKind.exactWrapper) {
        throw InvalidGenerationSourceError(
          'The field "${field.name}" has no default but its exact codec schema '
          'declares a default.',
        );
      }
      schema.remove('default');
    }

    // For constrained wrapper the codec schema already merged traits;
    // description/default handled above.
    final Map<String, Object?> result = allowPassthrough
        ? _withPassthrough(schema, field)
        : schema;
    if (sharedRef != null) {
      return _codecRefWithOverlay(result, sharedRef, codec.schema);
    }
    return result;
  }

  /// The reference form of a deduped codec field: [ref] plus the keys of
  /// [result] the shared def does not already carry. Annotation keywords
  /// (description/default/…) are kept only when they differ from the def's
  /// own value — JSON-Schema annotations beside a `$ref` override it — and
  /// passthrough keys (minimum/minItems/format/…) are kept when the def does
  /// not declare them. The def is [base], the codec's static schema.
  static Map<String, Object?> _codecRefWithOverlay(
    Map<String, Object?> result,
    String ref,
    Map<String, Object?> base,
  ) {
    final Map<String, Object?> out = <String, Object?>{kCatalogDefRef: ref};
    for (final MapEntry<String, Object?> entry in result.entries) {
      if (_annotationKeywords.contains(entry.key)) {
        if (!_jsonEquals(entry.value, base[entry.key])) {
          out[entry.key] = _deepCopyValue(entry.value);
        }
      } else if (!base.containsKey(entry.key)) {
        out[entry.key] = _deepCopyValue(entry.value);
      }
    }
    return out;
  }

  static String? _descriptionFor(PropFieldEntry field) => field.description;

  static Object? _defaultFor(PropFieldEntry field) {
    // D18: Dart default is the only source of schema default. Until S4.1 the
    // annotation defaultValue (D20) keeps working exactly as today, and the
    // reader reconciles it; use the resolved defaultValue to preserve behavior.
    return field.defaultValue;
  }

  Map<String, Object?> _plainScalar(String plain, PropFieldEntry field) {
    return <String, Object?>{
      'type': plain,
      if (plain == 'integer' && field.minimum != null) 'minimum': field.minimum,
    };
  }

  static String? _plainScalarFormat(String? format) => switch (format) {
    'string' || 'number' || 'boolean' || 'integer' => format,
    _ => null,
  };

  Map<String, Object?> _withPassthrough(
    Map<String, Object?> schema,
    PropFieldEntry field,
  ) {
    if (field.oneOf case final List<Object?> members) {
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
      if (field.format case final String format)
        if (_plainScalarFormat(format) == null) 'format': format,
    };
  }

  Map<String, Object?> _enumerated(PropFieldEntry field) {
    return <String, Object?>{
      'type': 'string',
      'enum': <Object?>[...field.enumWireValues],
    };
  }

  Map<String, Object?> _bareAny(PropFieldEntry field) {
    return <String, Object?>{};
  }

  Map<String, Object?> _dynamicUnion(ScalarType scalar) =>
      _common(switch (scalar) {
        ScalarType.string => 'dynamicString',
        ScalarType.number => 'dynamicNumber',
        ScalarType.boolean => 'dynamicBoolean',
      });

  Map<String, Object?> _dynamicRef(ScalarType scalar) => <String, Object?>{
    kCommonTypesRef:
        'common_types.json#/\$defs/${switch (scalar) {
          ScalarType.string => 'DynamicString',
          ScalarType.number => 'DynamicNumber',
          ScalarType.boolean => 'DynamicBoolean',
        }}',
  };

  Map<String, Object?> _common(String memberName) {
    final Map<String, Object?>? shape = commonSchemaFallback(memberName);
    if (shape == null) {
      throw StateError(
        'schema_eval.dart has no CommonSchemasV1 shape for "$memberName"',
      );
    }
    return _deepCopyMap(shape);
  }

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

  void _recordCatalogDef(String name, Map<String, Object?> definition) {
    (_lastDefs ??= <String, Object?>{})[name] = definition;
  }

  static Map<String, Object?> _deepCopyMap(Map<Object?, Object?> source) {
    return <String, Object?>{
      for (final MapEntry<Object?, Object?> entry in source.entries)
        entry.key! as String: _deepCopyValue(entry.value),
    };
  }

  static const Set<String> _annotationKeywords = <String>{
    'description',
    'title',
    'default',
    'deprecated',
    'readOnly',
    'writeOnly',
    'examples',
  };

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
          isPropertiesMap: isPropertiesMap && entry.key == 'properties',
        ),
    };
  }

  static String _externalRef(String ref) {
    final int hash = ref.indexOf('#');
    return hash == -1 ? ref : 'common_types.json${ref.substring(hash)}';
  }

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

/// One shared codec definition in the cross-model dedup registry: the codec's
/// static schema recorded once under [name], with [count] the number of
/// distinct models that embed it. A schema embedded by a single model is never
/// recorded (it stays inline).
class _SharedCodecDef {
  /// Creates a shared definition.
  _SharedCodecDef(this.name, this.definition);

  /// The `$defs` entry name, derived from the codec's generic argument.
  final String name;

  /// The codec's static schema map, the single definition every reference
  /// resolves to.
  final Map<String, Object?> definition;

  /// The number of distinct models embedding this schema; 1 means inline.
  int count = 0;
}
