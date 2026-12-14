/// Shipped [A2uiCodec] constants and schema wrappers.
library;

import 'codec.dart';

// ---------------------------------------------------------------------------
// Common schema fragments (marker form, matching schema_emitter.dart /
// commonSchemaFallback in schema_eval.dart).
// ---------------------------------------------------------------------------

const Map<String, Object?> _dataBinding = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    '@path': <String, Object?>{'type': 'string'},
  },
  'required': <Object?>['@path'],
  'commonTypesRef': 'common_types.json#/\$defs/DataBinding',
};

const Map<String, Object?> _functionCall = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    '@call': <String, Object?>{'type': 'string'},
  },
  'required': <Object?>['@call'],
  'commonTypesRef': 'common_types.json#/\$defs/FunctionCall',
};

const Map<String, Object?> _dynamicStringSchema = <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{'type': 'string'},
    _dataBinding,
    _functionCall,
  ],
  'commonTypesRef': 'common_types.json#/\$defs/DynamicString',
};

const Map<String, Object?> _dynamicNumberSchema = <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{'type': 'number'},
    _dataBinding,
    _functionCall,
  ],
  'commonTypesRef': 'common_types.json#/\$defs/DynamicNumber',
};

const Map<String, Object?> _dynamicBooleanSchema = <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{'type': 'boolean'},
    _dataBinding,
    _functionCall,
  ],
  'commonTypesRef': 'common_types.json#/\$defs/DynamicBoolean',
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
  'commonTypesRef': 'common_types.json#/\$defs/DynamicStringList',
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
  'commonTypesRef': 'common_types.json#/\$defs/DynamicValue',
};

const Map<String, Object?> _booleanListSchema = <String, Object?>{
  'type': 'array',
  'items': <String, Object?>{
    'commonTypesRef': 'common_types.json#/\$defs/DynamicBoolean',
  },
};

const Map<String, Object?> _numberListSchema = <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{
      'type': 'array',
      'items': <String, Object?>{
        'commonTypesRef': 'common_types.json#/\$defs/DynamicNumber',
      },
    },
    _dataBinding,
    _functionCall,
  ],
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

// ---------------------------------------------------------------------------
// Shipped codecs
// ---------------------------------------------------------------------------

/// A dynamic string (literal string, data binding, or function call).
const A2uiCodec<String> string = _StringCodec();

/// A dynamic boolean (literal boolean, data binding, or function call).
const A2uiCodec<bool> boolean = _BooleanCodec();

/// A dynamic integer (literal number rounded to int, data binding, or function
/// call).
const A2uiCodec<int> integer = _IntegerCodec();

/// A dynamic number (literal number, data binding, or function call).
const A2uiCodec<num> number = _NumberCodec();

/// A dynamic string list.
const A2uiCodec<List<String>> stringList = _StringListCodec();

/// A dynamic number list (literal array of numbers, data binding, or function
/// call).
const A2uiCodec<List<num>> numberList = _NumberListCodec();

/// A boolean list whose items are dynamic booleans.
const A2uiCodec<List<bool>> booleanList = _BooleanListCodec();

/// An untyped value with no schema constraint.
const A2uiCodec<Object?> any = _AnyCodec();

/// A dynamic value (string, number, boolean, array, data binding, or function
/// call).
const A2uiCodec<Object?> dynamicValue = _DynamicValueCodec();

/// A plain string scalar (the `type: 'string'` carrier).
const A2uiCodec<String> plainString = _PlainStringCodec();

/// A plain number scalar (the `type: 'number'` carrier).
const A2uiCodec<num> plainNumber = _PlainNumberCodec();

/// A plain boolean scalar (the `type: 'boolean'` carrier).
const A2uiCodec<bool> plainBoolean = _PlainBooleanCodec();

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
    return <String>[
      for (final Object? item in raw)
        if (item is String) item,
    ];
  }

  @override
  Object? encode(List<String> value, A2uiCodecContext ctx) => <Object?>[
    ...value,
  ];
}

final class _NumberListCodec extends A2uiCodec<List<num>> {
  const _NumberListCodec();

  @override
  Map<String, Object?> get schema => _numberListSchema;

  @override
  List<num>? decode(Object? raw, A2uiCodecContext ctx) {
    if (raw is! List) return null;
    return <num>[
      for (final Object? item in raw)
        if (item is num) item,
    ];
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
    return <bool>[
      for (final Object? item in raw)
        if (item is bool) item,
    ];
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

// ---------------------------------------------------------------------------
// Wrappers (D12)
// ---------------------------------------------------------------------------

/// A codec that uses [schema] verbatim and delegates decoding and encoding to
/// [inner].
///
/// The generator reads [schema] and [inner] as public final fields.
final class A2uiExactCodec<T> extends A2uiCodec<T> {
  /// Creates an exact-schema wrapper over [inner].
  const A2uiExactCodec(this.schema, this.inner);

  /// The complete schema this codec owns, used verbatim.
  @override
  final Map<String, Object?> schema;

  /// The codec this wrapper delegates decoding and encoding to.
  final A2uiCodec<T> inner;

  @override
  T? decode(Object? raw, A2uiCodecContext ctx) => inner.decode(raw, ctx);

  @override
  Object? encode(T value, A2uiCodecContext ctx) => inner.encode(value, ctx);

  @override
  T? get fallback => inner.fallback;
}

/// A codec that merges [traits] into the schema of [inner] and delegates
/// decoding and encoding to [inner].
///
/// The merge is shallow at the top level: every entry in [traits] overrides or
/// adds to the inner schema. The generator performs the same merge when it reads
/// [inner] and [traits] as public final fields.
final class A2uiConstrainedCodec<T> extends A2uiCodec<T> {
  /// Creates a constrained wrapper over [inner].
  const A2uiConstrainedCodec(this.inner, this.traits);

  /// The codec this wrapper delegates decoding and encoding to.
  final A2uiCodec<T> inner;

  /// The schema traits merged on top of [inner]'s schema.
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

/// A leaf codec for `Object?` whose [decode] returns the unwrapped value
/// unchanged.
///
/// The generator reads [schema] as a public final field.
final class A2uiRawCodec extends A2uiCodec<Object?> {
  /// Creates a raw codec with the given [schema].
  const A2uiRawCodec(this.schema);

  /// The complete schema this codec owns, used verbatim.
  @override
  final Map<String, Object?> schema;

  @override
  Object? decode(Object? raw, A2uiCodecContext ctx) => raw;

  @override
  Object? encode(Object? value, A2uiCodecContext ctx) => value;
}
