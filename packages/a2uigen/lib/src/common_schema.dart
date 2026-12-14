/// Shared schema constants/helpers used by schema assembly and (legacy)
/// schema introspection.
///
/// This holds the common-type ref marker and the hardcoded CommonSchemas
/// fallback shapes mirrored from `a2ui_core`.
library;

// no imports needed

/// The `commonTypesRef` marker key `_withRef` adds to a common-type schema.
const String kCommonTypesRef = 'commonTypesRef';

/// The `commonTypesRef` marker map for the common type [name], as
/// `a2ui_core`'s `_withRef` writes it.
Map<String, Object?> commonTypesRef(String name) => <String, Object?>{
  kCommonTypesRef: 'common_types.json#/\$defs/$name',
};

/// The scalar type of a schema property.
enum ScalarType {
  /// Read with `props.string(k)`.
  string,

  /// Read with `props.number(k)`.
  number,

  /// Read with `props.boolean(k)`.
  boolean,
}

/// The hardcoded shapes of the `CommonSchemas`/`CommonSchemasV1` members, keyed
/// by member name. Used only when the `a2ui_core` source cannot be parsed
/// through the element model. Mirrors `a2ui_core` 0.7.0 `common_schemas.dart`.
Map<String, Object?>? commonSchemaFallback(String memberName, {Object? site}) {
  Map<String, Object?> ref(String name) => commonTypesRef(name);
  Map<String, Object?> binding() => <String, Object?>{
    'type': 'object',
    'properties': <String, Object?>{
      '@path': <String, Object?>{'type': 'string'},
    },
    'required': <Object?>['@path'],
    ...ref('DataBinding'),
  };
  Map<String, Object?> call() => <String, Object?>{
    'type': 'object',
    'properties': <String, Object?>{
      '@call': <String, Object?>{'type': 'string'},
    },
    'required': <Object?>['@call'],
    ...ref('FunctionCall'),
  };
  Map<String, Object?> dynamicRef(String type, String name) =>
      <String, Object?>{
        'oneOf': <Object?>[
          <String, Object?>{'type': type},
          binding(),
          call(),
        ],
        ...ref(name),
      };

  return switch (memberName) {
    'dataBinding' => binding(),
    'functionCall' => call(),
    'dynamicString' => dynamicRef('string', 'DynamicString'),
    'dynamicNumber' => dynamicRef('number', 'DynamicNumber'),
    'dynamicBoolean' => dynamicRef('boolean', 'DynamicBoolean'),
    'dynamicStringList' => <String, Object?>{
      'oneOf': <Object?>[
        <String, Object?>{
          'type': 'array',
          'items': <String, Object?>{'type': 'string'},
        },
        binding(),
        call(),
      ],
      ...ref('DynamicStringList'),
    },
    'dynamicValue' => <String, Object?>{
      'oneOf': <Object?>[
        <String, Object?>{'type': 'string'},
        <String, Object?>{'type': 'number'},
        <String, Object?>{'type': 'boolean'},
        <String, Object?>{'type': 'array'},
        binding(),
        call(),
      ],
      ...ref('DynamicValue'),
    },
    'childList' => <String, Object?>{
      'anyOf': <Object?>[
        <String, Object?>{'type': 'array', 'items': ref('ComponentId')},
        <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'componentId': ref('ComponentId'),
            'path': <String, Object?>{'type': 'string'},
          },
          'required': <Object?>['componentId', 'path'],
        },
      ],
      ...ref('ChildList'),
    },
    'child' => ref('Child'),
    'componentId' => ref('ComponentId'),
    'action' => <String, Object?>{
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
          'properties': <String, Object?>{'functionCall': call()},
          'required': <Object?>['functionCall'],
        },
      ],
      ...ref('Action'),
    },
    _ => null,
  };
}

/// Deep string-keyed copy of a JSON-like map.
Map<String, Object?> stringKeyedMap(Object? value) {
  if (value is Map) {
    return <String, Object?>{
      for (final MapEntry<Object?, Object?> entry in value.entries)
        if (entry.key is String) entry.key! as String: entry.value,
    };
  }
  return const <String, Object?>{};
}
