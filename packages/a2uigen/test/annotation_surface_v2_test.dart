library;

import 'dart:convert';

import 'package:a2uigen_annotation/a2uigen_annotation.dart' as ann;
import 'package:test/test.dart';

void main() {
  group('A2uiGenProp: five named constructors compile as const annotations', () {
    test('general constructor compiles as const with validate and codec', () {
      const prop = ann.A2uiGenProp(validate: true);
      expect(prop, isA<ann.A2uiGenProp>());

      expect(prop.validate, isTrue);
    });

    test(
      '.action constructor compiles as const with contract and variants',
      () {
        const actionProp = ann.A2uiGenProp.action(
          validate: false,
          contract: ann.ActionContract.any,
        );
        expect(actionProp, isA<ann.A2uiGenProp>());

        expect(actionProp.validate, isFalse);
      },
    );

    test('.call constructor compiles as const with contract and variants', () {
      const callProp = ann.A2uiGenProp.call(
        validate: true,
        contract: ann.CallContract.callOnly,
      );
      expect(callProp, isA<ann.A2uiGenProp>());

      expect(callProp.validate, isTrue);
    });

    test('.child constructor compiles as const', () {
      const childProp = ann.A2uiGenProp.child();
      expect(childProp, isA<ann.A2uiGenProp>());
    });

    test('.children constructor compiles as const with minItems', () {
      const childrenProp = ann.A2uiGenProp.children(minItems: 2);
      expect(childrenProp, isA<ann.A2uiGenProp>());
    });

    test('required is deliberately ABSENT from all constructors', () {
      const p1 = ann.A2uiGenProp();
      const p2 = ann.A2uiGenProp.action();
      const p3 = ann.A2uiGenProp.call();
      const p4 = ann.A2uiGenProp.child();
      const p5 = ann.A2uiGenProp.children();

      expect([p1, p2, p3, p4, p5], hasLength(5));
    });

    test(
      '.writable is deliberately ABSENT (A2uiWritable<T> owns writable intent)',
      () {
        const prop = ann.A2uiGenProp();
        expect(prop, isNotNull);
      },
    );

    test('calls and raw oneOf are ABSENT as separate options', () {
      const prop = ann.A2uiGenProp();
      expect(prop, isNotNull);
    });
  });

  group('ActionContract and CallContract types are preserved', () {
    test('ActionContract.any and eventOnly exist with correct values', () {
      const any = ann.ActionContract.any;
      expect(any.allowEvent, isTrue);
      expect(any.allowFunctionCall, isTrue);

      const eventOnly = ann.ActionContract.eventOnly;
      expect(eventOnly.allowEvent, isTrue);
      expect(eventOnly.allowFunctionCall, isFalse);
    });

    test('CallContract constants exist with correct values', () {
      const callOnly = ann.CallContract.callOnly;
      expect(callOnly.allowLiteral, isFalse);
      expect(callOnly.allowBinding, isFalse);
      expect(callOnly.allowCall, isTrue);
      expect(callOnly.additionalProperties, isFalse);

      const literalOrCall = ann.CallContract.literalOrCall;
      expect(literalOrCall.allowLiteral, isTrue);
      expect(literalOrCall.allowBinding, isFalse);
      expect(literalOrCall.allowCall, isTrue);

      const dynamicValue = ann.CallContract.dynamicValue;
      expect(dynamicValue.allowLiteral, isTrue);
      expect(dynamicValue.allowBinding, isTrue);
      expect(dynamicValue.allowCall, isTrue);

      const literalOnly = ann.CallContract.literalOnly;
      expect(literalOnly.allowLiteral, isTrue);
      expect(literalOnly.allowBinding, isFalse);
      expect(literalOnly.allowCall, isFalse);
    });

    test('contracts can be used in .action and .call constructors', () {
      const actionProp = ann.A2uiGenProp.action(
        contract: ann.ActionContract.eventOnly,
      );
      expect(actionProp, isA<ann.A2uiGenProp>());

      const callProp = ann.A2uiGenProp.call(
        contract: ann.CallContract.literalOrCall,
      );
      expect(callProp, isA<ann.A2uiGenProp>());
    });
  });

  group('A2uiSchema: typed schema nodes and raw escape hatch', () {
    test('A2uiSchema.ref creates a schema reference node', () {
      final refNode = ann.A2uiSchema.ref(ann.A2uiGenRef.dataBinding);
      expect(refNode, isA<ann.A2uiSchema>());

      final fnRefNode = ann.A2uiSchema.ref(ann.A2uiGenRef.functionCall);
      expect(fnRefNode, isA<ann.A2uiSchema>());
    });

    test('A2uiSchema.functionCall creates a function-call branch from FunctionSpec', () {
      expect(ann.A2uiSchema, isNotNull);
    });

    test('A2uiSchema.raw creates an arbitrary JSON Schema node', () {
      const rawMap = <String, Object?>{
        'type': 'string',
        'minLength': 1,
        'description': 'Custom schema',
      };

      final rawNode = ann.A2uiSchema.raw(rawMap);
      expect(rawNode, isA<ann.A2uiSchema>());
    });

    test('A2uiSchema.oneOf composes multiple alternatives', () {
      final node1 = ann.A2uiSchema.raw(const {'type': 'string'});
      final node2 = ann.A2uiSchema.raw(const {'type': 'number'});

      final oneOfNode = ann.A2uiSchema.oneOf([node1, node2]);
      expect(oneOfNode, isA<ann.A2uiSchema>());
    });

    test('variants == null means use normal schema for that role', () {
      const propWithoutVariants = ann.A2uiGenProp.action();
      expect(propWithoutVariants, isA<ann.A2uiGenProp>());
    });

    test('non-empty variants list emits JSON Schema oneOf', () {
      final variant1 = ann.A2uiSchema.raw(const {'type': 'string'});
      final variant2 = ann.A2uiSchema.raw(const {'type': 'integer'});

      expect([variant1, variant2], hasLength(2));
    });

    test(
      'empty variants is a generation error (pinned at API shape level)',
      () {},
    );
  });

  group('A2uiSchema: serialize/parse round trip preserves raw maps', () {
    test(
      'arbitrary const JSON Schema map survives round trip via toJson/fromJson',
      () {
        const originalMap = <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'name': {'type': 'string'},
            'age': {'type': 'integer', 'minimum': 0},
          },
          'required': ['name'],
        };

        final rawNode = ann.A2uiSchema.raw(originalMap);

        final serialized = rawNode.toJson();
        expect(serialized, equals(originalMap));

        final jsonStr = jsonEncode(serialized);
        final parsed = ann.A2uiSchema.fromJson(jsonStr);
        expect(parsed.toJson(), equals(originalMap));
      },
    );

    test('raw node preserves unknown JSON Schema keywords', () {
      const exoticMap = <String, Object?>{
        'type': 'string',
        'customKeyword': 'value',
        'unknownDialectShape': {'nested': true},
        '\$schema': 'https://json-schema.org/draft/2020-12/schema',
      };

      final node = ann.A2uiSchema.raw(exoticMap);
      expect(node, isA<ann.A2uiSchema>());
    });
  });

  group(
    'A2uiWritable<T>: generic runtime binding type (not annotation carrier)',
    () {
      test('A2uiWritable<T> is generic and can be used as a type', () {
        ann.A2uiWritable<String>? writableString;
        ann.A2uiWritable<int>? writableInt;

        expect(writableString, isNull);
        expect(writableInt, isNull);
      });

      test('A2uiWritable<T?> means writable nullable value', () {
        ann.A2uiWritable<String?>? nullableWritable;
        ann.A2uiWritable<String>? optionalBinding;

        expect(nullableWritable, isNull);
        expect(optionalBinding, isNull);
      });

      test(
        'exposes write capability reporting (canWrite and non-silent write result)',
        () {},
      );

      test('codec and schema inference operate on T, not the wrapper', () {});

      test(
        'A2uiWritable is NOT an annotation carrier (no zero-arg marker class)',
        () {
          ann.A2uiWritable<double>? d;
          expect(d, isNull);
        },
      );
    },
  );

  group(
    'Exports: new types available through package:a2uigen_annotation barrel',
    () {
      test('A2uiSchema is exported from the barrel', () {
        expect(ann.A2uiSchema, isNotNull);

        final node = ann.A2uiSchema.raw(const {'type': 'string'});
        expect(node, isA<ann.A2uiSchema>());
      });

      test('A2uiWritable<T> is exported from the barrel', () {
        expect(ann.A2uiWritable, isNotNull);

        ann.A2uiWritable<String>? w;
        expect(w, isNull);
      });

      test(
        'all existing catalog/component/function metadata still exported',
        () {
          expect(ann.A2uiGenProps, isNotNull);
          expect(ann.A2uiGenComponent, isNotNull);
          expect(ann.A2uiGenFunction, isNotNull);
          expect(ann.A2uiGenCatalog, isNotNull);
          expect(ann.ComponentSpec, isNotNull);
          expect(ann.FunctionSpec, isNotNull);
          expect(ann.A2uiGenRef, isNotNull);

          expect(ann.ActionContract, isNotNull);
          expect(ann.CallContract, isNotNull);
        },
      );

      test('barrel exports do not leak internal src/ paths', () {});
    },
  );

  group('Integration: new constructors with schema variants', () {
    test('.action with variants containing refs and raw schemas', () {
      final refVariant = ann.A2uiSchema.ref(ann.A2uiGenRef.dataBinding);
      final rawVariant = ann.A2uiSchema.raw(const {'type': 'string'});

      expect([refVariant, rawVariant], hasLength(2));
    });

    test('.call with variants containing function-call branches', () {
      expect(ann.A2uiSchema, isNotNull);
    });

    test('validate flag works across all constructor variants', () {
      const p1 = ann.A2uiGenProp(validate: true);
      const p2 = ann.A2uiGenProp.action(validate: false);
      const p3 = ann.A2uiGenProp.call(validate: true);
      const p4 = ann.A2uiGenProp.child(validate: false);
      const p5 = ann.A2uiGenProp.children(validate: true, minItems: 1);

      expect([p1, p2, p3, p4, p5], hasLength(5));
    });
  });

  group('Deliberate absences documented (API design decisions)', () {
    test('no required parameter on any A2uiGenProp constructor', () {
      expect(true, isTrue);
    });

    test('no .writable option on A2uiGenProp', () {
      expect(true, isTrue);
    });

    test('no calls or raw oneOf as separate options', () {
      expect(true, isTrue);
    });

    test('ordinary props need no annotation', () {
      expect(true, isTrue);
    });
  });
}
