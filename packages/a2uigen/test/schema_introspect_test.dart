/// Unit tests for `SchemaIntrospector` (lib/src/schema_introspect.dart): pure
/// map-in / [PropSpec]-out, so schema maps are built by hand mirroring
/// `a2ui_core` 0.7.0's `CommonSchemasV1` shapes.
library;

import 'package:a2uigen/src/schema_introspect.dart';
import 'package:flutter_test/flutter_test.dart';

/// The `commonTypesRef` marker as `a2ui_core`'s `_withRef` writes it.
Map<String, Object?> ref(String name) => <String, Object?>{
  'commonTypesRef': 'common_types.json#/\$defs/$name',
};

/// The `DataBinding` member of a Dynamic* union.
Map<String, Object?> binding() => <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    '@path': <String, Object?>{'type': 'string'},
  },
  'required': <Object?>['@path'],
  ...ref('DataBinding'),
};

/// The `FunctionCall` member of a Dynamic* union.
Map<String, Object?> call() => <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    '@call': <String, Object?>{'type': 'string'},
  },
  'required': <Object?>['@call'],
  ...ref('FunctionCall'),
};

/// A `DynamicString`-shaped property (oneOf literal-or-binding-or-call).
Map<String, Object?> dynamicString() => <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{'type': 'string'},
    binding(),
    call(),
  ],
  ...ref('DynamicString'),
};

/// The `CommonSchemasV1.dynamicStringList` shape (the Table's `columns`).
Map<String, Object?> dynamicStringList() => <String, Object?>{
  'oneOf': <Object?>[
    <String, Object?>{
      'type': 'array',
      'items': <String, Object?>{'type': 'string'},
    },
    binding(),
    call(),
  ],
  ...ref('DynamicStringList'),
};

/// The `CommonSchemasV1.childList` shape.
Map<String, Object?> childList() => <String, Object?>{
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
};

/// The `CommonSchemasV1.action` shape.
Map<String, Object?> action() => <String, Object?>{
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
};

/// Wraps [properties] into a component schema with the `component`
/// discriminator and [required] keys.
Map<String, Object?> componentSchema(
  Map<String, Object?> properties, {
  List<String> required = const [],
}) => <String, Object?>{
  'type': 'object',
  'properties': properties,
  'required': <Object?>['component', ...required],
};

/// Classifies [properties] and returns the spec named [name]; throws when
/// [name] is absent.
PropSpec classifyOne(
  String name,
  Map<String, Object?> properties, {
  List<String> required = const [],
  Set<String> writable = const <String>{},
}) {
  final List<PropSpec> specs = SchemaIntrospector(writable: writable)
      .classify(componentSchema(properties, required: required));
  return specs.singleWhere(
    (PropSpec spec) => spec.name == name,
    orElse: () => throw StateError(
      'no PropSpec named "$name"; got ${specs.map((PropSpec s) => s.name)}',
    ),
  );
}

void main() {
  group('scalar props', () {
    test('string/number/boolean classify as scalars with required flags', () {
      final List<PropSpec> specs = SchemaIntrospector().classify(
        <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'title': <String, Object?>{'type': 'string'},
            'count': <String, Object?>{'type': 'number'},
            'visible': <String, Object?>{'type': 'boolean'},
          },
          'required': <Object?>['title'],
        },
      );

      expect(specs, hasLength(3));

      final PropSpec title = specs.firstWhere(
        (PropSpec s) => s.name == 'title',
      );
      expect(title.kind, PropKind.scalar);
      expect(title.scalar, ScalarType.string);
      expect(title.required, isTrue);

      final PropSpec count = specs.firstWhere(
        (PropSpec s) => s.name == 'count',
      );
      expect(count.kind, PropKind.scalar);
      expect(count.scalar, ScalarType.number);
      expect(count.required, isFalse);

      final PropSpec visible = specs.firstWhere(
        (PropSpec s) => s.name == 'visible',
      );
      expect(visible.kind, PropKind.scalar);
      expect(visible.scalar, ScalarType.boolean);
      expect(visible.required, isFalse);
    });

    test('integer maps to ScalarType.number and default is carried', () {
      final PropSpec size = classifyOne('size', <String, Object?>{
        'size': <String, Object?>{'type': 'integer', 'default': 3},
      });
      expect(size.kind, PropKind.scalar);
      expect(size.scalar, ScalarType.number);
      expect(size.defaultValue, 3);
    });
  });

  group('enum props', () {
    test('a string enum classifies as enumerated with its values', () {
      final PropSpec align = classifyOne('align', <String, Object?>{
        'align': <String, Object?>{
          'type': 'string',
          'enum': <Object?>['a', 'b'],
        },
      });
      expect(align.kind, PropKind.enumerated);
      expect(align.enumValues, <String>['a', 'b']);
    });

    test('a const-tagged string classifies as enumerated with one value', () {
      final PropSpec variant = classifyOne('variant', <String, Object?>{
        'variant': <String, Object?>{'type': 'string', 'const': 'filled'},
      });
      expect(variant.kind, PropKind.enumerated);
      expect(variant.enumValues, <String>['filled']);
    });
  });

  group('dynamic unions unwrapped via commonTypesRef', () {
    test('DynamicStringList (Table columns) classifies as stringList', () {
      final PropSpec columns = classifyOne(
        'columns',
        <String, Object?>{'columns': dynamicStringList()},
        required: const ['columns'],
      );
      expect(columns.kind, PropKind.stringList);
      expect(columns.required, isTrue);
    });

    test('ChildList classifies as childList', () {
      final PropSpec rows = classifyOne('rows', <String, Object?>{
        'rows': childList(),
      });
      expect(rows.kind, PropKind.childList);
      expect(rows.required, isFalse);
    });

    test('Action classifies as action', () {
      final PropSpec onTap = classifyOne('onTap', <String, Object?>{
        'onTap': action(),
      });
      expect(onTap.kind, PropKind.action);
    });

    test('Child classifies as singleChild', () {
      final PropSpec header = classifyOne('header', <String, Object?>{
        'header': ref('Child'),
      });
      expect(header.kind, PropKind.singleChild);
    });

    test(r'a raw $ref ending in /$defs/<Name> is accepted like the marker', () {
      final PropSpec rows = classifyOne('rows', <String, Object?>{
        'rows': <String, Object?>{
          r'$ref': r'common_types.json#/$defs/ChildList',
        },
      });
      expect(rows.kind, PropKind.childList);
    });

    test('a union with no concrete member classifies as unknown', () {
      // every member carries a commonTypesRef, so there is no literal to unwrap.
      final PropSpec value = classifyOne('value', <String, Object?>{
        'value': <String, Object?>{
          'oneOf': <Object?>[binding(), call()],
        },
      });
      expect(value.kind, PropKind.unknown);
    });
  });

  group('writable Dynamic* props', () {
    test('a writable DynamicString gets PropKind.writable', () {
      final PropSpec query = classifyOne(
        'query',
        <String, Object?>{'query': dynamicString()},
        writable: const <String>{'query'},
      );
      expect(query.kind, PropKind.writable);
    });

    test('a non-writable DynamicString stays a read-only scalar', () {
      final PropSpec label = classifyOne(
        'label',
        <String, Object?>{'label': dynamicString()},
        writable: const <String>{'query'},
      );
      expect(label.kind, PropKind.scalar);
      expect(label.scalar, ScalarType.string);
    });

    test('a writable enum union gets PropKind.writable (A2UIGEN_ISSUE #4)', () {
      // The union the SchemaEmitter now emits for a writable enum field:
      // the enum list plus the binding members.
      final PropSpec range = classifyOne(
        'range',
        <String, Object?>{
          'range': <String, Object?>{
            'oneOf': <Object?>[
              <String, Object?>{
                'type': 'string',
                'enum': <Object?>['week', 'month', 'year'],
              },
              binding(),
              call(),
            ],
          },
        },
        writable: const <String>{'range'},
      );
      expect(range.kind, PropKind.writable);
      expect(
        range.enumValues,
        <String>['week', 'month', 'year'],
        reason:
            'the enum wire values ride the spec so the CLI can declare '
            'the enum class beside the writable field',
      );
    });

    test('a non-writable enum union stays a read-only enum', () {
      final PropSpec range = classifyOne('range', <String, Object?>{
        'range': <String, Object?>{
          'oneOf': <Object?>[
            <String, Object?>{
              'type': 'string',
              'enum': <Object?>['week', 'month'],
            },
            binding(),
            call(),
          ],
        },
      });
      expect(range.kind, PropKind.enumerated);
      expect(range.enumValues, <String>['week', 'month']);
    });
  });

  group('bindable nested unions (A2UIGEN_ISSUE #2)', () {
    /// The bindable array-of-nested-props union the SchemaEmitter now emits:
    /// the literal array member plus DataBinding and FunctionCall.
    Map<String, Object?> bindableArray() => <String, Object?>{
      'oneOf': <Object?>[
        <String, Object?>{
          'type': 'array',
          'items': <String, Object?>{
            'type': 'object',
            'properties': <String, Object?>{
              'price': <String, Object?>{'type': 'number'},
            },
            'required': <Object?>['price'],
          },
        },
        binding(),
        call(),
      ],
    };

    /// The bindable nested-props object union.
    Map<String, Object?> bindableObject() => <String, Object?>{
      'oneOf': <Object?>[
        <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'title': <String, Object?>{'type': 'string'},
          },
          'required': <Object?>['title'],
        },
        binding(),
        call(),
      ],
    };

    test('a bindable array union still classifies as objectList', () {
      final PropSpec bids = classifyOne('bids', <String, Object?>{
        'bids': bindableArray(),
      });
      expect(
        bids.kind,
        PropKind.objectList,
        reason:
            'the literal array member is the concrete member the '
            'introspector unwraps; the binding members must not hide it',
      );
      expect(bids.objectFields.map((PropSpec f) => f.name), <String>['price']);
      expect(
        bids.bindable,
        isTrue,
        reason:
            'the union carries DataBinding/FunctionCall members so the CLI '
            'can round-trip bindable: true (A2UIGEN_ISSUE #2 opt-in)',
      );
    });

    test('a bindable object union still classifies as objectList', () {
      final PropSpec header = classifyOne('header', <String, Object?>{
        'header': bindableObject(),
      });
      expect(header.kind, PropKind.objectList);
      expect(header.objectFields.map((PropSpec f) => f.name), <String>[
        'title',
      ]);
      expect(header.bindable, isTrue);
    });

    test('a plain object classifies as objectList with bindable false', () {
      final PropSpec header = classifyOne('header', <String, Object?>{
        'header': <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'title': <String, Object?>{'type': 'string'},
          },
          'required': <Object?>['title'],
        },
      });
      expect(header.kind, PropKind.objectList);
      expect(header.bindable, isFalse);
    });
  });

  group('component discriminator', () {
    test('the const-tagged component property is skipped', () {
      final List<PropSpec> specs = SchemaIntrospector().classify(
        componentSchema(
          <String, Object?>{
            'component': <String, Object?>{'type': 'string', 'const': 'Table'},
            'title': <String, Object?>{'type': 'string'},
          },
          required: const ['component'],
        ),
      );
      expect(specs.map((PropSpec s) => s.name), <String>['title']);
    });
  });

  group('unsupported shapes', () {
    test('a property with no type and no marker classifies as unknown', () {
      // _classifyConcrete falls through to PropKind.unknown, not throws.
      final PropSpec odd = classifyOne('odd', <String, Object?>{
        'odd': <String, Object?>{},
      });
      expect(odd.kind, PropKind.unknown);
    });

    test('an array with no items schema classifies as unknown', () {
      final PropSpec items = classifyOne('items', <String, Object?>{
        'items': <String, Object?>{'type': 'array'},
      });
      expect(items.kind, PropKind.unknown);
    });

    test('an unknown commonTypesRef throws FormatException', () {
      expect(
        () =>
            classifyOne('weird', <String, Object?>{'weird': ref('NoSuchType')}),
        throwsFormatException,
      );
    });
  });
}
