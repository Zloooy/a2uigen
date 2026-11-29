/// Classifies one schema property into a prop kind: unwraps `oneOf`/`anyOf` to
/// find the concrete member alongside the `dataBinding`/`functionCall` members,
/// then discriminates on the `commonTypesRef` marker. Mirrors `a2ui_core`'s
/// `reference_schema.dart:_marks`.
library;

import 'package:collection/collection.dart';

import 'schema_eval.dart';

/// The shape a schema property decodes to. Each member's doc records the Dart
/// spelling it maps to and the read recipe that produces it.
enum PropKind {
  /// `String?` / `double?` / `bool?` (or non-nullable with a default).
  scalar,

  /// A generated `enum` + `fromString`, read with `props.string(k)`.
  enumerated,

  /// `List<String>` from `props.list(k).whereType<String>()`.
  stringList,

  /// `List<ComponentNode<ComponentImplementation>>` from `props.children(k)`.
  childList,

  /// `ComponentNode<ComponentImplementation>?` from `props.child(k)`.
  singleChild,

  /// `NodeAction?` from `props.action(k)`.
  action,

  /// `void Function(Object?)?` from the generated `writerFor`-style helper.
  writable,

  /// `List<TableTab>`-style nested record list with a sub-decoder.
  objectList,

  /// `Object?` from `props.value(k)`.
  unknown,
}

/// The scalar type of a [PropKind.scalar] property.
enum ScalarType {
  /// Read with `props.string(k)`.
  string,

  /// Read with `props.number(k)`.
  number,

  /// Read with `props.boolean(k)`.
  boolean,
}

/// One classified property of a component schema.
class PropSpec {
  /// Creates a classified property.
  PropSpec({
    required this.name,
    required this.kind,
    required this.required,
    this.scalar,
    this.enumValues = const [],
    this.defaultValue,
    this.objectFields = const [],
    this.bindable = false,
  });

  /// The schema property key, e.g. `columns`.
  final String name;

  /// How the property decodes.
  final PropKind kind;

  /// Whether the key is in the schema's `required` list.
  final bool required;

  /// The scalar type, for [PropKind.scalar].
  final ScalarType? scalar;

  /// The allowed values, for [PropKind.enumerated].
  final List<String> enumValues;

  /// The schema `default`, used as the record's default when [required].
  final Object? defaultValue;

  /// The item properties, for [PropKind.objectList].
  final List<PropSpec> objectFields;

  /// Whether the schema declares a whole-value DataBinding/FunctionCall union
  /// for a nested/object-list field (A2UIGEN_ISSUE #2, opt-in). The CLI emits
  /// `@A2uiGenProp(bindable: true)` so the shape round-trips.
  final bool bindable;
}

/// Classifies the top-level properties of a component schema map.
class SchemaIntrospector {
  /// Creates an introspector. [writable] is the annotation's `writable` set:
  /// a `Dynamic*` property whose key is in it decodes to a writer closure.
  const SchemaIntrospector({this.writable = const <String>{}});

  /// The property keys that write back through a generated writer.
  final Set<String> writable;

  /// Classifies every property of the component [schema], skipping the
  /// `component` discriminator. Throws [FormatException] when a property's
  /// shape cannot be classified.
  List<PropSpec> classify(Map<String, Object?> schema) =>
      _classifyProperties(schema, topLevel: true);

  List<PropSpec> _classifyProperties(
    Map<String, Object?> schema, {
    required bool topLevel,
  }) {
    final Map<String, Object?> properties = _stringKeyed(schema['properties']);
    final Set<String> required = _requiredOf(schema);
    return [
      for (final MapEntry<String, Object?> entry in properties.entries)
        if (!topLevel || entry.key != 'component')
          _classifyOne(entry.key, entry.value, required.contains(entry.key)),
    ];
  }

  PropSpec _classifyOne(String name, Object? raw, bool required) {
    final Map<String, Object?> property = _stringKeyed(raw);
    final String? ref = _commonTypeRef(property);
    if (ref != null) return _classifyByRef(name, property, ref, required);

    // Unwrap oneOf/anyOf: the concrete member alongside dataBinding/functionCall.
    final List<Map<String, Object?>> members = _combinationMembers(property);
    if (members.isNotEmpty) {
      // A two-way property (A2UIGEN_ISSUE #4): the `--writable` set decides,
      // like the Dynamic* marker route's `_classifyDynamic` does. The enum
      // wire values ride the spec so the CLI declares the enum class beside
      // the writable field.
      if (writable.contains(name)) {
        return PropSpec(
          name: name,
          kind: PropKind.writable,
          required: required,
          enumValues: _enumValuesOf(_firstConcrete(members)),
        );
      }
      final Map<String, Object?>? concrete = members.firstWhereOrNull(
        (Map<String, Object?> m) => _commonTypeRef(m) == null,
      );
      if (concrete != null) {
        final bool bindable = members.any((Map<String, Object?> m) {
          final String? ref = _commonTypeRef(m);
          return ref == 'DataBinding' || ref == 'FunctionCall';
        });
        return _classifyConcrete(
          name,
          concrete,
          required,
          dynamic: true,
          bindable: bindable,
        );
      }
      // A combination with no concrete member (e.g. binding-or-call only) is
      // an opaque dynamic value.
      return PropSpec(name: name, kind: PropKind.unknown, required: required);
    }

    return _classifyConcrete(name, property, required, dynamic: false);
  }

  PropSpec _classifyByRef(
    String name,
    Map<String, Object?> property,
    String ref,
    bool required,
  ) {
    return switch (ref) {
      'ChildList' => PropSpec(
        name: name,
        kind: PropKind.childList,
        required: required,
      ),
      'Child' => PropSpec(
        name: name,
        kind: PropKind.singleChild,
        required: required,
      ),
      'Action' => PropSpec(
        name: name,
        kind: PropKind.action,
        required: required,
      ),
      'DynamicString' ||
      'DynamicNumber' ||
      'DynamicBoolean' ||
      'DynamicStringList' ||
      'DynamicValue' => _classifyDynamic(name, property, required),
      _ => throw FormatException(
        'Property "$name" references unknown common type "$ref".',
      ),
    };
  }

  PropSpec _classifyDynamic(
    String name,
    Map<String, Object?> property,
    bool required,
  ) {
    if (writable.contains(name)) {
      return PropSpec(name: name, kind: PropKind.writable, required: required);
    }
    // Not writable: unwrap oneOf/anyOf first — the concrete member sits inside
    // the Dynamic* union, and the union map itself has no `type` to read.
    final List<Map<String, Object?>> members = _combinationMembers(property);
    final Map<String, Object?>? concrete = members.firstWhereOrNull(
      (Map<String, Object?> m) => _commonTypeRef(m) == null,
    );
    return _classifyConcrete(
      name,
      concrete ?? property,
      required,
      dynamic: true,
    );
  }

  PropSpec _classifyConcrete(
    String name,
    Map<String, Object?> property,
    bool required, {
    required bool dynamic,
    bool bindable = false,
  }) {
    final List<String> enumValues = _enumValuesOf(property);
    if (enumValues.isNotEmpty) {
      return PropSpec(
        name: name,
        kind: PropKind.enumerated,
        required: required,
        enumValues: enumValues,
        defaultValue: property['default'],
      );
    }
    final Object? constValue = property['const'];
    if (constValue is String) {
      return PropSpec(
        name: name,
        kind: PropKind.enumerated,
        required: required,
        enumValues: <String>[constValue],
        defaultValue: property['default'],
      );
    }

    switch (property['type']) {
      case 'string':
        return PropSpec(
          name: name,
          kind: PropKind.scalar,
          required: required,
          scalar: ScalarType.string,
          defaultValue: property['default'],
        );
      case 'number':
      case 'integer':
        return PropSpec(
          name: name,
          kind: PropKind.scalar,
          required: required,
          scalar: ScalarType.number,
          defaultValue: property['default'],
        );
      case 'boolean':
        return PropSpec(
          name: name,
          kind: PropKind.scalar,
          required: required,
          scalar: ScalarType.boolean,
          defaultValue: property['default'],
        );
      case 'array':
        return _classifyArray(name, property, required, bindable: bindable);
      case 'object':
        if (dynamic && _stringKeyed(property['properties']).isEmpty) {
          // A literal object in a Dynamic* union is an opaque value — but a
          // bindable nested-props union (A2UIGEN_ISSUE #2) carries the nested
          // object schema as its concrete member, and that member has real
          // `properties`, so it classifies as structured data.
          return PropSpec(
            name: name,
            kind: PropKind.unknown,
            required: required,
          );
        }
        return _classifyObject(name, property, required, bindable: bindable);
      default:
        return PropSpec(name: name, kind: PropKind.unknown, required: required);
    }
  }

  PropSpec _classifyArray(
    String name,
    Map<String, Object?> property,
    bool required, {
    bool bindable = false,
  }) {
    final Map<String, Object?> items = _stringKeyed(property['items']);
    if (items.isEmpty) {
      return PropSpec(name: name, kind: PropKind.unknown, required: required);
    }
    if (items['type'] == 'object' || _combinationMembers(items).isNotEmpty) {
      final Map<String, Object?> concrete =
          _combinationMembers(items).firstWhereOrNull(
            (Map<String, Object?> m) => _commonTypeRef(m) == null,
          ) ??
          items;
      // A bare object member (no `properties`, e.g. a Child ref) is opaque.
      if (_stringKeyed(concrete['properties']).isEmpty &&
          concrete['type'] == 'object') {
        return PropSpec(name: name, kind: PropKind.unknown, required: required);
      }
      return PropSpec(
        name: name,
        kind: PropKind.objectList,
        required: required,
        objectFields: _classifyProperties(concrete, topLevel: false),
        bindable: bindable,
      );
    }
    if (items['type'] == 'string' || _enumValuesOf(items).isNotEmpty) {
      return PropSpec(
        name: name,
        kind: PropKind.stringList,
        required: required,
      );
    }
    return PropSpec(name: name, kind: PropKind.unknown, required: required);
  }

  PropSpec _classifyObject(
    String name,
    Map<String, Object?> property,
    bool required, {
    bool bindable = false,
  }) {
    final Map<String, Object?> properties = _stringKeyed(
      property['properties'],
    );
    if (properties.isEmpty) {
      return PropSpec(name: name, kind: PropKind.unknown, required: required);
    }
    // A single object is a one-item object list: reuse the objectList decoder.
    return PropSpec(
      name: name,
      kind: PropKind.objectList,
      required: required,
      objectFields: _classifyProperties(property, topLevel: false),
      bindable: bindable,
    );
  }

  Set<String> _requiredOf(Map<String, Object?> schema) {
    if (schema['required'] case final List<Object?> required) {
      return required.whereType<String>().toSet();
    }
    return const <String>{};
  }

  List<Map<String, Object?>> _combinationMembers(Map<String, Object?> schema) {
    for (final String keyword in const ['oneOf', 'anyOf', 'allOf']) {
      if (schema[keyword] case final List<Object?> members) {
        final List<Map<String, Object?>> maps = [
          for (final Object? member in members) _stringKeyed(member),
        ];
        if (maps.isNotEmpty) return maps;
      }
    }
    return const <Map<String, Object?>>[];
  }

  /// The concrete (non-marker) member of [members], or the first member when
  /// every member carries a marker.
  Map<String, Object?> _firstConcrete(List<Map<String, Object?>> members) =>
      members.firstWhereOrNull(
        (Map<String, Object?> m) => _commonTypeRef(m) == null,
      ) ??
      members.first;

  List<String> _enumValuesOf(Map<String, Object?> schema) {
    if (schema['enum'] case final List<Object?> values) {
      return values.whereType<String>().toList();
    }
    return const <String>[];
  }

  /// The common-type name a property references, or `null`. Accepts both the
  /// `commonTypesRef` marker and a raw `$ref` ending in `/$defs/<Name>`.
  String? _commonTypeRef(Map<String, Object?> schema) {
    final Object? marker = schema[kCommonTypesRef] ?? schema[r'$ref'];
    if (marker is! String) return null;
    final int index = marker.lastIndexOf(r'/$defs/');
    if (index < 0) {
      // `commonTypesRef` without a pointer is not a reference we know.
      return schema.containsKey(kCommonTypesRef) ? marker : null;
    }
    return marker.substring(index + r'/$defs/'.length);
  }
}

Map<String, Object?> _stringKeyed(Object? value) {
  if (value is Map) {
    return <String, Object?>{
      for (final MapEntry<Object?, Object?> entry in value.entries)
        if (entry.key is String) entry.key! as String: entry.value,
    };
  }
  return const <String, Object?>{};
}
