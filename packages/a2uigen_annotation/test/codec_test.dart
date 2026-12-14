/// Pins the S1.1 codec surface: the [A2uiCodec] interface, the sealed
/// [A2uiCodecContext] and its two subclasses, `A2uiCodec.unwrapDeep`, every
/// shipped codec constant in `codecs.dart`, and the three const wrappers.
///
/// The expected schema maps are literals copied from the S0.2 goldens under
/// `packages/a2uigen/test/goldens/parts/` — the marker form `SchemaEmitter`
/// emits (the `commonTypesRef` / `catalogDefRef` markers, union members
/// spelled as in `commonSchemaFallback`). Each shipped constant's `schema`
/// must stay byte-identical to the wire shape the emitter produces today for
/// the matching kind; a diff here means the codec drifted from the golden.
library;

import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:a2uigen_annotation/a2uigen_annotation.dart';
import 'package:test/test.dart';

// ---------------------------------------------------------------------------
// Golden literals (copied from packages/a2uigen/test/goldens/parts/)
// ---------------------------------------------------------------------------

/// The DataBinding member every `Dynamic*` union carries, as the goldens
/// spell it (for example `lib__ui__text_component.a2ui.g.part`).
const Map<String, Object?> kDataBinding = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    '@path': <String, Object?>{'type': 'string'},
  },
  'required': <Object?>['@path'],
  'commonTypesRef': 'common_types.json#/\$defs/DataBinding',
};

/// The FunctionCall member every `Dynamic*` union carries, as the goldens
/// spell it.
const Map<String, Object?> kFunctionCall = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    '@call': <String, Object?>{'type': 'string'},
  },
  'required': <Object?>['@call'],
  'commonTypesRef': 'common_types.json#/\$defs/FunctionCall',
};

/// The `DynamicString` union — the golden's `Text.text` / `Alert.text`
/// property map (`lib__ui__text_component.a2ui.g.part`).
const Map<String, Object?> kDynamicString = <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{'type': 'string'},
    kDataBinding,
    kFunctionCall,
  ],
  'commonTypesRef': 'common_types.json#/\$defs/DynamicString',
};

/// The `DynamicNumber` union — the golden's `StartTimer.seconds` args map
/// (`lib__timer_functions.a2ui.g.part`). Also the shape the emitter picks for
/// an `int` field without a `minimum` passthrough (`ScalarType` has no
/// integer member, so `integer` rides the DynamicNumber union).
const Map<String, Object?> kDynamicNumber = <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{'type': 'number'},
    kDataBinding,
    kFunctionCall,
  ],
  'commonTypesRef': 'common_types.json#/\$defs/DynamicNumber',
};

/// The `DynamicBoolean` union — the golden's `CheckBox.value` property map
/// (`lib__ui__checkbox_component.a2ui.g.part`).
const Map<String, Object?> kDynamicBoolean = <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{'type': 'boolean'},
    kDataBinding,
    kFunctionCall,
  ],
  'commonTypesRef': 'common_types.json#/\$defs/DynamicBoolean',
};

/// The `DynamicStringList` union — the golden's `Table.columns` /
/// `Badge.tags` property map (`lib__ui__table_component.a2ui.g.part`).
const Map<String, Object?> kDynamicStringList = <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{
      'type': 'array',
      'items': <String, Object?>{'type': 'string'},
    },
    kDataBinding,
    kFunctionCall,
  ],
  'commonTypesRef': 'common_types.json#/\$defs/DynamicStringList',
};

/// The `DynamicValue` union — the shape `commonSchemaFallback('dynamicValue')`
/// and the emitter's `PropFieldKind.dynamicValue` branch spell (the
/// `formatDate.value` precedent).
const Map<String, Object?> kDynamicValue = <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{'type': 'string'},
    <String, Object?>{'type': 'number'},
    <String, Object?>{'type': 'boolean'},
    <String, Object?>{'type': 'array'},
    kDataBinding,
    kFunctionCall,
  ],
  'commonTypesRef': 'common_types.json#/\$defs/DynamicValue',
};

/// The `booleanList` shape — the emitter's `PropFieldKind.booleanList` branch
/// (published `and`/`or` `values`): an array whose items are the BARE
/// `DynamicBoolean` marker (FINDING 2), with no union members inside items
/// and no top-level marker.
const Map<String, Object?> kBooleanList = <String, Object?>{
  'type': 'array',
  'items': <String, Object?>{
    'commonTypesRef': 'common_types.json#/\$defs/DynamicBoolean',
  },
};

/// The `numberList` shape — the emitter's `PropFieldKind.numberList` branch
/// (A2UIGEN_ISSUE #3): a bindable union of the literal array of bare
/// `DynamicNumber` items and the whole-list DataBinding / FunctionCall. There
/// is no published common type, so the union carries no `commonTypesRef`.
const Map<String, Object?> kNumberList = <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{
      'type': 'array',
      'items': <String, Object?>{
        'commonTypesRef': 'common_types.json#/\$defs/DynamicNumber',
      },
    },
    kDataBinding,
    kFunctionCall,
  ],
};

/// The `any` shape — the emitter's `_bareAny`: the empty map, no `type`,
/// no marker.
const Map<String, Object?> kAnySchema = <String, Object?>{};

/// The plain string scalar — the `{'type': 'string'}` carrier shape.
const Map<String, Object?> kPlainString = <String, Object?>{'type': 'string'};

/// The plain number scalar — the `{'type': 'number'}` carrier shape.
const Map<String, Object?> kPlainNumber = <String, Object?>{'type': 'number'};

/// The plain boolean scalar — the `{'type': 'boolean'}` carrier shape.
const Map<String, Object?> kPlainBoolean = <String, Object?>{'type': 'boolean'};

// ---------------------------------------------------------------------------
// Test helpers
// ---------------------------------------------------------------------------

/// A component-property context over [props] for the property [key].
A2uiComponentCodecContext componentCtx(
  String key, {
  Map<String, Object?> props = const <String, Object?>{},
}) => A2uiComponentCodecContext(key: key, props: ComponentProps(props));

/// A function-argument context over [args] for the argument [key].
A2uiFunctionCodecContext functionCtx(
  String key, {
  Map<String, Object?> args = const <String, Object?>{},
}) => A2uiFunctionCodecContext(
  key: key,
  args: args,
  dataContext: DataContext(
    DataModel(),
    (String name, Map<String, dynamic> args, DataContext context) => null,
    '/',
  ),
);

/// A codec whose decode/encode record their calls, used to prove the wrappers
/// delegate to `inner`.
///
/// Not `const`-constructible (it carries mutable counters); the wrapper tests
/// that need a const `inner` use [_ConstCodec] instead.
final class _RecordingCodec extends A2uiCodec<String> {
  _RecordingCodec();

  Object? lastRaw;
  String? lastEncoded;
  int decodeCalls = 0;
  int encodeCalls = 0;

  @override
  Map<String, Object?> get schema => const <String, Object?>{
    'type': 'string',
    'x-marker': 'inner',
  };

  @override
  String? decode(Object? raw, A2uiCodecContext ctx) {
    decodeCalls++;
    lastRaw = raw;
    return raw is String ? 'decoded:$raw' : null;
  }

  @override
  Object? encode(String value, A2uiCodecContext ctx) {
    encodeCalls++;
    lastEncoded = value;
    return 'encoded:$value';
  }
}

/// A const-constructible codec used where a wrapper must be built in a const
/// context (proving the wrappers' const-ability and field reads).
final class _ConstCodec extends A2uiCodec<String> {
  /// Creates a const codec with an optional [fallbackValue].
  const _ConstCodec({this.fallbackValue});

  final String? fallbackValue;

  @override
  Map<String, Object?> get schema => const <String, Object?>{
    'type': 'string',
    'x-marker': 'inner',
  };

  @override
  String? decode(Object? raw, A2uiCodecContext ctx) =>
      raw is String ? 'decoded:$raw' : null;

  @override
  Object? encode(String value, A2uiCodecContext ctx) => 'encoded:$value';

  @override
  String? get fallback => fallbackValue;
}

void main() {
  group('A2uiCodec interface (D7)', () {
    test('a custom codec can override schema/decode/encode and inherits a '
        'null fallback', () {
      final _RecordingCodec codec = _RecordingCodec();
      expect(codec.fallback, isNull);
      expect(codec.schema, const <String, Object?>{
        'type': 'string',
        'x-marker': 'inner',
      });
      expect(codec.decode('x', componentCtx('p')), 'decoded:x');
      expect(codec.encode('x', componentCtx('p')), 'encoded:x');
    });

    test('a wrapper forwards a non-null fallback from inner', () {
      const _ConstCodec inner = _ConstCodec(fallbackValue: 'd');
      // const declarations prove both wrappers are const-constructible.
      const A2uiExactCodec<String> exact = A2uiExactCodec<String>(
        kPlainString,
        inner,
      );
      const A2uiConstrainedCodec<String> constrained =
          A2uiConstrainedCodec<String>(inner, <String, Object?>{});
      expect(exact.fallback, 'd');
      expect(constrained.fallback, 'd');
    });
  });

  group('unwrapDeep', () {
    test('strips a single ResolvedBinding wrapper', () {
      expect(A2uiCodec.unwrapDeep(const ResolvedBinding<Object?>('hi')), 'hi');
    });

    test('strips nested ResolvedBinding wrappers', () {
      expect(
        A2uiCodec.unwrapDeep(
          const ResolvedBinding<Object?>(
            ResolvedBinding<Object?>(ResolvedBinding<Object?>(7)),
          ),
        ),
        7,
      );
    });

    test('strips WritableBinding (a ResolvedBinding subclass)', () {
      final WritableBinding<Object?> binding = WritableBinding<Object?>(
        'w',
        (Object? _) {},
        '/p',
      );
      expect(A2uiCodec.unwrapDeep(binding), 'w');
    });

    test('walks lists and maps deeply, unwrapping every member', () {
      final Object? result = A2uiCodec.unwrapDeep(<String, Object?>{
        'a': const ResolvedBinding<Object?>('a'),
        'list': <Object?>[
          const ResolvedBinding<Object?>(1),
          <String, Object?>{'nested': ResolvedBinding<Object?>(true)},
        ],
      });
      expect(result, <String, Object?>{
        'a': 'a',
        'list': <Object?>[
          1,
          <String, Object?>{'nested': true},
        ],
      });
    });

    test('plain scalars pass through unchanged', () {
      expect(A2uiCodec.unwrapDeep(null), isNull);
      expect(A2uiCodec.unwrapDeep(3.5), 3.5);
      expect(A2uiCodec.unwrapDeep(false), isFalse);
      expect(A2uiCodec.unwrapDeep('s'), 's');
    });
  });

  group('A2uiCodecContext (D8)', () {
    test('the component context exposes the key and unwrapped sibling '
        'lookup', () {
      final A2uiComponentCodecContext ctx = componentCtx(
        'label',
        props: {
          'label': const ResolvedBinding<Object?>('hello'),
          'sibling': ResolvedBinding<Object?>(<Object?>[
            ResolvedBinding<Object?>('x'),
          ]),
        },
      );
      expect(ctx.key, 'label');
      expect(ctx.props['label'], isA<ResolvedBinding<Object?>>());
      expect(ctx.sibling('label'), 'hello');
      // Sibling values are recursively unwrapped, never a ResolvedBinding.
      expect(ctx.sibling('sibling'), <Object?>['x']);
      expect(ctx.sibling('absent'), isNull);
    });

    test('the function context exposes the key, args, dataContext, and '
        'unwrapped sibling lookup', () {
      final DataModel model = DataModel();
      addTearDown(model.dispose);
      final DataContext data = DataContext(
        model,
        (String name, Map<String, dynamic> args, DataContext context) => null,
        '/',
      );
      final A2uiFunctionCodecContext ctx = A2uiFunctionCodecContext(
        key: 'seconds',
        args: <String, Object?>{
          'seconds': const ResolvedBinding<Object?>(3),
          'name': 'timer',
        },
        dataContext: data,
      );
      expect(ctx.key, 'seconds');
      expect(ctx.args['seconds'], isA<ResolvedBinding<Object?>>());
      expect(ctx.dataContext, same(data));
      expect(ctx.sibling('seconds'), 3);
      expect(ctx.sibling('name'), 'timer');
      expect(ctx.sibling('absent'), isNull);
    });

    test('the scalar helpers mirror ComponentProps reads', () {
      expect(A2uiCodecContext.unwrap(const ResolvedBinding<Object?>(9)), 9);
      expect(A2uiCodecContext.unwrap(9), 9);
      expect(A2uiCodecContext.asString(42), '42');
      expect(A2uiCodecContext.asString(42.5), '42.5');
      expect(A2uiCodecContext.asString(true), 'true');
      expect(
        A2uiCodecContext.asString(const ResolvedBinding<Object?>('s')),
        's',
      );
      expect(A2uiCodecContext.asString(null), isNull);
      expect(A2uiCodecContext.asNumber('x'), isNull);
      expect(A2uiCodecContext.asNumber(1), 1.0);
      expect(A2uiCodecContext.asBoolean('x'), isNull);
      expect(A2uiCodecContext.asBoolean(false), isFalse);
      // A validation result reads as its validity (ComponentProps rule).
      expect(
        A2uiCodecContext.asBoolean(<String, Object?>{
          'valid': true,
          'message': 'ok',
        }),
        isTrue,
      );
    });
  });

  // -------------------------------------------------------------------------
  // Shipped constants: schema pinned to the golden wire shape + decode/encode
  // -------------------------------------------------------------------------

  group('string', () {
    test('schema matches the golden DynamicString union', () {
      expect(string.schema, kDynamicString);
    });

    test(
      'decode reads strings, coerces numbers and booleans, rejects maps',
      () {
        expect(string.decode('hi', componentCtx('k')), 'hi');
        expect(string.decode(42, componentCtx('k')), '42');
        expect(string.decode(42.5, componentCtx('k')), '42.5');
        expect(string.decode(true, componentCtx('k')), 'true');
        expect(string.decode(null, componentCtx('k')), isNull);
        expect(string.decode(<String, Object?>{}, componentCtx('k')), isNull);
      },
    );

    test('encode returns the string and fallback is null', () {
      expect(string.encode('hi', componentCtx('k')), 'hi');
      expect(string.fallback, isNull);
    });
  });

  group('boolean', () {
    test('schema matches the golden DynamicBoolean union', () {
      expect(boolean.schema, kDynamicBoolean);
    });

    test('decode reads booleans and validation results, rejects others', () {
      expect(boolean.decode(true, componentCtx('k')), isTrue);
      expect(boolean.decode(false, componentCtx('k')), isFalse);
      expect(
        boolean.decode(<String, Object?>{'valid': false}, componentCtx('k')),
        isFalse,
      );
      expect(boolean.decode('true', componentCtx('k')), isNull);
      expect(boolean.decode(null, componentCtx('k')), isNull);
    });

    test('encode returns the bool and fallback is null', () {
      expect(boolean.encode(true, componentCtx('k')), isTrue);
      expect(boolean.fallback, isNull);
    });
  });

  group('integer', () {
    test('schema matches the golden DynamicNumber union (int-ness never '
        'reaches the component wire shape)', () {
      expect(integer.schema, kDynamicNumber);
    });

    test('decode rounds numbers to int and rejects non-numbers', () {
      expect(integer.decode(3, componentCtx('k')), 3);
      expect(integer.decode(3.4, componentCtx('k')), 3);
      expect(integer.decode(3.6, componentCtx('k')), 4);
      expect(integer.decode('3', componentCtx('k')), isNull);
      expect(integer.decode(null, componentCtx('k')), isNull);
    });

    test('encode returns the int and fallback is null', () {
      expect(integer.encode(7, componentCtx('k')), 7);
      expect(integer.fallback, isNull);
    });
  });

  group('number', () {
    test('schema matches the golden DynamicNumber union', () {
      expect(number.schema, kDynamicNumber);
    });

    test('decode reads numbers as doubles and rejects non-numbers', () {
      expect(number.decode(3, componentCtx('k')), 3.0);
      expect(number.decode(2.5, componentCtx('k')), 2.5);
      expect(number.decode('3', componentCtx('k')), isNull);
      expect(number.decode(null, componentCtx('k')), isNull);
    });

    test('encode returns the number and fallback is null', () {
      expect(number.encode(2.5, componentCtx('k')), 2.5);
      expect(number.fallback, isNull);
    });
  });

  group('stringList', () {
    test('schema matches the golden DynamicStringList union', () {
      expect(stringList.schema, kDynamicStringList);
    });

    test('decode keeps string items, drops others, rejects non-lists', () {
      expect(
        stringList.decode(<Object?>['a', 1, 'b', null], componentCtx('k')),
        <String>['a', 'b'],
      );
      expect(stringList.decode(<Object?>[], componentCtx('k')), <String>[]);
      expect(stringList.decode('nope', componentCtx('k')), isNull);
      expect(stringList.decode(null, componentCtx('k')), isNull);
    });

    test('encode returns a wire list and fallback is null', () {
      expect(
        stringList.encode(<String>['a', 'b'], componentCtx('k')),
        <Object?>['a', 'b'],
      );
      expect(stringList.fallback, isNull);
    });
  });

  group('numberList', () {
    test(
      'schema matches the emitter numberList union (no top-level marker)',
      () {
        expect(numberList.schema, kNumberList);
      },
    );

    test('decode keeps num items, drops others, rejects non-lists', () {
      expect(
        numberList.decode(<Object?>[1, 2.5, 'x', true], componentCtx('k')),
        <num>[1, 2.5],
      );
      expect(numberList.decode(<Object?>[], componentCtx('k')), <num>[]);
      expect(numberList.decode(3, componentCtx('k')), isNull);
      expect(numberList.decode(null, componentCtx('k')), isNull);
    });

    test('encode returns a wire list and fallback is null', () {
      expect(numberList.encode(<num>[1, 2.5], componentCtx('k')), <Object?>[
        1,
        2.5,
      ]);
      expect(numberList.fallback, isNull);
    });
  });

  group('booleanList', () {
    test('schema matches the emitter booleanList shape (bare DynamicBoolean '
        'items, no union inside items)', () {
      expect(booleanList.schema, kBooleanList);
    });

    test('decode keeps bool items, drops others, rejects non-lists', () {
      expect(
        booleanList.decode(<Object?>[true, 'x', false, 1], componentCtx('k')),
        <bool>[true, false],
      );
      expect(booleanList.decode(<Object?>[], componentCtx('k')), <bool>[]);
      expect(booleanList.decode('nope', componentCtx('k')), isNull);
      expect(booleanList.decode(null, componentCtx('k')), isNull);
    });

    test('encode returns a wire list and fallback is null', () {
      expect(booleanList.encode(<bool>[true], componentCtx('k')), <Object?>[
        true,
      ]);
      expect(booleanList.fallback, isNull);
    });
  });

  group('any', () {
    test('schema is the bare empty map the emitter spells for any', () {
      expect(any.schema, kAnySchema);
      expect(any.schema, isEmpty);
    });

    test('decode and encode pass values through unchanged', () {
      final Map<String, Object?> sentinel = <String, Object?>{'a': 1};
      expect(any.decode(sentinel, functionCtx('k')), same(sentinel));
      expect(any.decode(null, functionCtx('k')), isNull);
      expect(any.encode(sentinel, functionCtx('k')), same(sentinel));
      expect(any.fallback, isNull);
    });
  });

  group('dynamicValue', () {
    test('schema matches the golden DynamicValue union', () {
      expect(dynamicValue.schema, kDynamicValue);
    });

    test('decode and encode pass values through unchanged', () {
      final List<Object?> sentinel = <Object?>[1, 'two'];
      expect(dynamicValue.decode(sentinel, functionCtx('k')), same(sentinel));
      expect(dynamicValue.decode(null, functionCtx('k')), isNull);
      expect(dynamicValue.encode(sentinel, functionCtx('k')), same(sentinel));
      expect(dynamicValue.fallback, isNull);
    });
  });

  group('plainString', () {
    test('schema is the plain string scalar', () {
      expect(plainString.schema, kPlainString);
    });

    test('decode coerces like a string read, rejects maps and null', () {
      expect(plainString.decode('hi', componentCtx('k')), 'hi');
      expect(plainString.decode(7, componentCtx('k')), '7');
      expect(plainString.decode(null, componentCtx('k')), isNull);
      expect(plainString.decode(<Object?>[], componentCtx('k')), isNull);
    });

    test('encode returns the string and fallback is null', () {
      expect(plainString.encode('hi', componentCtx('k')), 'hi');
      expect(plainString.fallback, isNull);
    });
  });

  group('plainNumber', () {
    test('schema is the plain number scalar', () {
      expect(plainNumber.schema, kPlainNumber);
    });

    test('decode reads numbers as doubles, rejects non-numbers', () {
      expect(plainNumber.decode(2, componentCtx('k')), 2.0);
      expect(plainNumber.decode(2.5, componentCtx('k')), 2.5);
      expect(plainNumber.decode('2', componentCtx('k')), isNull);
      expect(plainNumber.decode(null, componentCtx('k')), isNull);
    });

    test('encode returns the number and fallback is null', () {
      expect(plainNumber.encode(2.5, componentCtx('k')), 2.5);
      expect(plainNumber.fallback, isNull);
    });
  });

  group('plainBoolean', () {
    test('schema is the plain boolean scalar', () {
      expect(plainBoolean.schema, kPlainBoolean);
    });

    test('decode reads booleans, rejects others', () {
      expect(plainBoolean.decode(true, componentCtx('k')), isTrue);
      expect(plainBoolean.decode('true', componentCtx('k')), isNull);
      expect(plainBoolean.decode(null, componentCtx('k')), isNull);
    });

    test('encode returns the bool and fallback is null', () {
      expect(plainBoolean.encode(false, componentCtx('k')), isFalse);
      expect(plainBoolean.fallback, isNull);
    });
  });

  // -------------------------------------------------------------------------
  // Wrappers (D12)
  // -------------------------------------------------------------------------

  group('A2uiExactCodec', () {
    test('is const-constructible and exposes schema and inner as public '
        'final fields', () {
      const _ConstCodec inner = _ConstCodec();
      const A2uiExactCodec<String> codec = A2uiExactCodec<String>(
        <String, Object?>{
          'type': 'string',
          'enum': <Object?>['a'],
        },
        inner,
      );
      expect(codec.schema, <String, Object?>{
        'type': 'string',
        'enum': <Object?>['a'],
      });
      expect(codec.inner, same(inner));
    });

    test('uses its own schema verbatim, not inner schema', () {
      const _ConstCodec inner = _ConstCodec();
      const A2uiExactCodec<String> codec = A2uiExactCodec<String>(
        kDynamicString,
        inner,
      );
      expect(codec.schema, kDynamicString);
      expect(codec.schema, isNot(inner.schema));
    });

    test('delegates decode and encode to inner', () {
      final _RecordingCodec inner = _RecordingCodec();
      final A2uiExactCodec<String> codec = A2uiExactCodec<String>(
        kPlainString,
        inner,
      );
      expect(codec.decode('x', componentCtx('k')), 'decoded:x');
      expect(inner.lastRaw, 'x');
      expect(inner.decodeCalls, 1);
      expect(codec.encode('x', componentCtx('k')), 'encoded:x');
      expect(inner.lastEncoded, 'x');
      expect(inner.encodeCalls, 1);
    });
  });

  group('A2uiConstrainedCodec', () {
    test('is const-constructible and exposes inner and traits as public '
        'final fields', () {
      const _ConstCodec inner = _ConstCodec();
      const Map<String, Object?> traits = <String, Object?>{'minLength': 1};
      const A2uiConstrainedCodec<String> codec = A2uiConstrainedCodec<String>(
        inner,
        traits,
      );
      expect(codec.inner, same(inner));
      expect(codec.traits, same(traits));
    });

    test('schema merges traits over inner schema (override and add)', () {
      const _ConstCodec inner = _ConstCodec();
      const A2uiConstrainedCodec<String> codec = A2uiConstrainedCodec<String>(
        inner,
        <String, Object?>{'x-marker': 'overridden', 'minLength': 3},
      );
      expect(codec.schema, <String, Object?>{
        'type': 'string',
        'x-marker': 'overridden',
        'minLength': 3,
      });
      // The merge does not mutate inner's schema.
      expect(inner.schema, <String, Object?>{
        'type': 'string',
        'x-marker': 'inner',
      });
    });

    test('delegates decode and encode to inner', () {
      final _RecordingCodec inner = _RecordingCodec();
      final A2uiConstrainedCodec<String> codec = A2uiConstrainedCodec<String>(
        inner,
        const <String, Object?>{'minLength': 1},
      );
      expect(codec.decode('y', componentCtx('k')), 'decoded:y');
      expect(inner.decodeCalls, 1);
      expect(codec.encode('y', componentCtx('k')), 'encoded:y');
      expect(inner.encodeCalls, 1);
    });
  });

  group('A2uiRawCodec', () {
    test(
      'is const-constructible and exposes schema as a public final field',
      () {
        const A2uiRawCodec codec = A2uiRawCodec(<String, Object?>{
          'type': 'object',
        });
        expect(codec.schema, <String, Object?>{'type': 'object'});
      },
    );

    test('decode returns the value unchanged and encode is the identity', () {
      const A2uiRawCodec codec = A2uiRawCodec(<String, Object?>{});
      final Map<String, Object?> sentinel = <String, Object?>{'a': 1};
      expect(codec.decode(sentinel, componentCtx('k')), same(sentinel));
      expect(codec.decode(null, componentCtx('k')), isNull);
      expect(codec.encode(sentinel, componentCtx('k')), same(sentinel));
      expect(codec.fallback, isNull);
    });
  });
}
