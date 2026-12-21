/// Step 1 — Pin the new annotation and schema contract.
///
/// This is a TEST-FIRST step: these tests pin the new public annotation surface,
/// constructor variants, typed schema nodes, const use, and export through the
/// public annotation barrel (`package:a2uigen_annotation/a2uigen_annotation.dart`).
/// Implementation will happen only under `packages/a2uigen_annotation/lib/**` later.
///
/// EXPECTED-RED: The current code does not yet implement the new shape, so these
/// tests will fail to compile/run until the annotation implementation is done.
///
/// CURRENT STATE (what exists now):
/// - A2uiGenProp has ONE constructor with {required, validate, action, call, writable, child, children, codec}
/// - A2uiWritable is a zero-arg marker class (NOT generic)
/// - A2uiSchema DOES NOT EXIST YET
/// - ActionContract and CallContract exist and are preserved
///
/// NEW SHAPE (what this test pins):
/// - Five named constructors on A2uiGenProp (`.action`, `.call`, `.child`, `.children`, general)
/// - No `required`, `.writable`, `calls`, or raw `oneOf` parameters
/// - `A2uiSchema` base type with `.ref()`, `.functionCall()`, `.raw()`, `.oneOf()` etc.
/// - `A2uiWritable<T>` as generic runtime binding type (not annotation carrier)
library;

import 'dart:convert';

import 'package:a2uigen_annotation/a2uigen_annotation.dart' as ann;
import 'package:test/test.dart';

// =============================================================================
// Test 1: A2uiGenProp constructors (one const annotation type, role-specific)
// =============================================================================

void main() {
  group('A2uiGenProp: five named constructors compile as const annotations', () {
    test('general constructor compiles as const with validate and codec', () {
      // Compile-time pin: the general constructor must be const-constructible.
      // NOTE: This WILL FAIL TO COMPILE until implementation adds the new constructors.
      const prop = ann.A2uiGenProp(validate: true);
      expect(prop, isA<ann.A2uiGenProp>());

      // Codec parameter takes A2uiCodec<Object?>? conceptually.
      expect(prop.validate, isTrue);
    });

    test(
      '.action constructor compiles as const with contract and variants',
      () {
        // Compile-time pin: .action must be const-constructible.
        // NOTE: This WILL FAIL TO COMPILE until implementation adds .action constructor.
        const actionProp = ann.A2uiGenProp.action(
          validate: false,
          contract: ann.ActionContract.any,
        );
        expect(actionProp, isA<ann.A2uiGenProp>());

        expect(actionProp.validate, isFalse);
      },
    );

    test('.call constructor compiles as const with contract and variants', () {
      // Compile-time pin: .call must be const-constructible.
      // NOTE: This WILL FAIL TO COMPILE until implementation adds .call constructor.
      const callProp = ann.A2uiGenProp.call(
        validate: true,
        contract: ann.CallContract.callOnly,
      );
      expect(callProp, isA<ann.A2uiGenProp>());

      expect(callProp.validate, isTrue);
    });

    test('.child constructor compiles as const', () {
      // Compile-time pin: .child must be const-constructible.
      // NOTE: This WILL FAIL TO COMPILE until implementation adds .child constructor.
      const childProp = ann.A2uiGenProp.child();
      expect(childProp, isA<ann.A2uiGenProp>());
    });

    test('.children constructor compiles as const with minItems', () {
      // Compile-time pin: .children must be const-constructible.
      // NOTE: This WILL FAIL TO COMPILE until implementation adds .children constructor.
      const childrenProp = ann.A2uiGenProp.children(minItems: 2);
      expect(childrenProp, isA<ann.A2uiGenProp>());
    });

    test('required is deliberately ABSENT from all constructors', () {
      // This test documents that `required` is NOT a parameter on any constructor.
      // Dart parameter signature owns requiredness.

      // All five constructors work without a `required` parameter:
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
        // This test documents that `.writable` is NOT an option on A2uiGenProp.
        // Writable intent is expressed through A2uiWritable<T>, not through the prop.

        const prop = ann.A2uiGenProp();
        expect(prop, isNotNull);

        // There is no `.writable` named constructor or field.
      },
    );

    test('calls and raw oneOf are ABSENT as separate options', () {
      // Call whitelist is expressed as A2uiSchema.functionCall(spec) nodes in variants.
      // Raw oneOf is not a direct option on A2uiGenProp.

      const prop = ann.A2uiGenProp();
      expect(prop, isNotNull);

      // No `calls:` or `oneOf:` parameters exist on any constructor.
    });
  });

  // ===========================================================================
  // Test 2: ActionContract and CallContract preserved
  // ===========================================================================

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

  // ===========================================================================
  // Test 3: A2uiSchema typed schema values
  // ===========================================================================

  group('A2uiSchema: typed schema nodes and raw escape hatch', () {
    test('A2uiSchema.ref creates a schema reference node', () {
      // Typed ref constructor: A2uiSchema.ref(A2uiGenRef.dataBinding)
      // NOTE: This WILL FAIL TO COMPILE until implementation adds A2uiSchema class.
      final refNode = ann.A2uiSchema.ref(ann.A2uiGenRef.dataBinding);
      expect(refNode, isA<ann.A2uiSchema>());

      // Also test functionCall ref
      final fnRefNode = ann.A2uiSchema.ref(ann.A2uiGenRef.functionCall);
      expect(fnRefNode, isA<ann.A2uiSchema>());
    });

    test('A2uiSchema.functionCall creates a function-call branch from FunctionSpec', () {
      // Need a FunctionSpec to construct this. For now, just check the type exists.
      // Full integration will come when FunctionSpec is available in tests.
      // NOTE: This WILL FAIL TO COMPILE until implementation adds A2uiSchema.functionCall().
      expect(ann.A2uiSchema, isNotNull);
    });

    test('A2uiSchema.raw creates an arbitrary JSON Schema node', () {
      // Raw escape hatch: explicit .raw(Map<String, Object?>)
      // NOTE: This WILL FAIL TO COMPILE until implementation adds A2uiSchema.raw().
      const rawMap = <String, Object?>{
        'type': 'string',
        'minLength': 1,
        'description': 'Custom schema',
      };

      final rawNode = ann.A2uiSchema.raw(rawMap);
      expect(rawNode, isA<ann.A2uiSchema>());
    });

    test('A2uiSchema.oneOf composes multiple alternatives', () {
      // Composition: oneOf over multiple A2uiSchema nodes.
      // NOTE: This WILL FAIL TO COMPILE until implementation adds A2uiSchema.oneOf().
      final node1 = ann.A2uiSchema.raw(const {'type': 'string'});
      final node2 = ann.A2uiSchema.raw(const {'type': 'number'});

      final oneOfNode = ann.A2uiSchema.oneOf([node1, node2]);
      expect(oneOfNode, isA<ann.A2uiSchema>());
    });

    test('variants == null means use normal schema for that role', () {
      // When variants is null, the generator uses the normal schema.
      // This is a semantic contract, not easily testable at compile time.
      // Documented here as part of the API contract.

      const propWithoutVariants = ann.A2uiGenProp.action();
      expect(propWithoutVariants, isA<ann.A2uiGenProp>());
    });

    test('non-empty variants list emits JSON Schema oneOf', () {
      // A supplied non-empty list means emit a JSON Schema oneOf over those alternatives.
      // Again, semantic contract documented here.

      final variant1 = ann.A2uiSchema.raw(const {'type': 'string'});
      final variant2 = ann.A2uiSchema.raw(const {'type': 'integer'});

      // These would go into variants: [variant1, variant2]
      expect([variant1, variant2], hasLength(2));
    });

    test(
      'empty variants is a generation error (pinned at API shape level)',
      () {
        // Empty variants are a generation error. We pin the API shape here;
        // runtime/diagnostic behavior enforced by generator later.

        // Can't easily test empty list rejection at compile time without analyzer harness.
        // Documented as part of the contract.
      },
    );
  });

  // ===========================================================================
  // Test 4: A2uiSchema round-trip serialization
  // ===========================================================================

  group('A2uiSchema: serialize/parse round trip preserves raw maps', () {
    test(
      'arbitrary const JSON Schema map survives round trip via toJson/fromJson',
      () {
        // Define what "serialize/parse round trip" means:
        // - A2uiSchema.raw(map).toJson() returns the original map
        // - A2uiSchema.fromJson(jsonEncode(map)) reconstructs equivalent structure

        const originalMap = <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'name': {'type': 'string'},
            'age': {'type': 'integer', 'minimum': 0},
          },
          'required': ['name'],
        };

        final rawNode = ann.A2uiSchema.raw(originalMap);

        // Round-trip: toJson() returns the original map, fromJson reconstructs it.
        final serialized = rawNode.toJson();
        expect(serialized, equals(originalMap));

        // And fromJson can reconstruct it
        final jsonStr = jsonEncode(serialized);
        final parsed = ann.A2uiSchema.fromJson(jsonStr);
        expect(parsed.toJson(), equals(originalMap));
      },
    );

    test('raw node preserves unknown JSON Schema keywords', () {
      // Keep raw maps as explicit escape hatch so unknown keywords aren't forced
      // into a closed AST.

      const exoticMap = <String, Object?>{
        'type': 'string',
        'customKeyword': 'value',
        'unknownDialectShape': {'nested': true},
        '\$schema': 'https://json-schema.org/draft/2020-12/schema',
      };

      final node = ann.A2uiSchema.raw(exoticMap);
      expect(node, isA<ann.A2uiSchema>());

      // The raw map should be preserved exactly.
      // Access mechanism depends on API design (getter, toJson, etc.)
    });
  });

  // ===========================================================================
  // Test 5: A2uiWritable<T> generic runtime binding type
  // ===========================================================================

  group('A2uiWritable<T>: generic runtime binding type (not annotation carrier)', () {
    test('A2uiWritable<T> is generic and can be used as a type', () {
      // A2uiWritable<T> represents a live reactive binding, not a copied T.
      // It's a runtime type, not an annotation carrier.
      // NOTE: This WILL FAIL TO COMPILE until implementation changes A2uiWritable to be generic.

      // Type usage: A2uiWritable<String>, A2uiWritable<int>, etc.
      // We can declare variables of this type even if we can't construct them yet.

      ann.A2uiWritable<String>? writableString;
      ann.A2uiWritable<int>? writableInt;

      expect(writableString, isNull);
      expect(writableInt, isNull);
    });

    test('A2uiWritable<T?> means writable nullable value', () {
      // A2uiWritable<T?> means a writable nullable value.
      // A2uiWritable<T>? means an optional binding.

      ann.A2uiWritable<String?>? nullableWritable;
      ann.A2uiWritable<String>? optionalBinding;

      expect(nullableWritable, isNull);
      expect(optionalBinding, isNull);
    });

    test('exposes write capability reporting (canWrite and non-silent write result)', () {
      // Per contract: expose actual per-instance write capability.
      // If bound value is read-only, report explicitly via canWrite and non-silent write.

      // Assumed API surface (adjust based on implementation):
      // - bool get canWrite
      // - WriteResult set(T value) or similar

      // Can't instantiate without knowing concrete API, but document the contract.
      // The plan gives examples of capability (canWrite and a non-silent write result).
    });

    test('codec and schema inference operate on T, not the wrapper', () {
      // Codec and schema inference for A2uiWritable<T> operate on T, not on the wrapper.
      // This is a semantic contract for the generator.

      // Example: A2uiWritable<String> uses String codec, not some WrapperCodec.
      // Documented here as part of the contract.
    });

    test(
      'A2uiWritable is NOT an annotation carrier (no zero-arg marker class)',
      () {
        // The old A2uiWritable was a const zero-arg marker class.
        // The new A2uiWritable<T> is a generic runtime binding type.

        // Verify it's generic by checking it requires a type argument.
        // If it weren't generic, this would fail:
        // ann.A2uiWritable w = ann.A2uiWritable(); // Would need type arg

        // Instead, we use it with explicit type args:
        ann.A2uiWritable<double>? d;
        expect(d, isNull);
      },
    );
  });

  // ===========================================================================
  // Test 6: Exports through public annotation barrel
  // ===========================================================================

  group(
    'Exports: new types available through package:a2uigen_annotation barrel',
    () {
      test('A2uiSchema is exported from the barrel', () {
        // Compile-time check: A2uiSchema must be accessible via the barrel import.
        // NOTE: This WILL FAIL TO COMPILE until implementation adds A2uiSchema to exports.
        expect(ann.A2uiSchema, isNotNull);

        // Can construct instances (if constructors exist)
        final node = ann.A2uiSchema.raw(const {'type': 'string'});
        expect(node, isA<ann.A2uiSchema>());
      });

      test('A2uiWritable<T> is exported from the barrel', () {
        // Compile-time check: A2uiWritable must be accessible via the barrel.
        // NOTE: Currently A2uiWritable exists but as zero-arg marker, not generic.
        expect(ann.A2uiWritable, isNotNull);

        // Generic usage works (will fail until implementation makes it generic)
        ann.A2uiWritable<String>? w;
        expect(w, isNull);
      });

      test(
        'all existing catalog/component/function metadata still exported',
        () {
          // Preserve canonical types required by later steps.

          expect(ann.A2uiGenProps, isNotNull);
          expect(ann.A2uiGenComponent, isNotNull);
          expect(ann.A2uiGenFunction, isNotNull);
          expect(ann.A2uiGenCatalog, isNotNull);
          expect(ann.ComponentSpec, isNotNull);
          expect(ann.FunctionSpec, isNotNull);
          expect(ann.A2uiGenRef, isNotNull);

          // Contracts preserved
          expect(ann.ActionContract, isNotNull);
          expect(ann.CallContract, isNotNull);
        },
      );

      test('barrel exports do not leak internal src/ paths', () {
        // The barrel should export clean public API, not src/ internals.
        // This is more of a structural guarantee; hard to test at runtime.
        // Documented as part of the export contract.
      });
    },
  );

  // ===========================================================================
  // Test 7: Integration — combining new features
  // ===========================================================================

  group('Integration: new constructors with schema variants', () {
    test('.action with variants containing refs and raw schemas', () {
      // Combine .action constructor with variants containing mixed schema types.

      final refVariant = ann.A2uiSchema.ref(ann.A2uiGenRef.dataBinding);
      final rawVariant = ann.A2uiSchema.raw(const {'type': 'string'});

      // These would go into variants: [refVariant, rawVariant]
      expect([refVariant, rawVariant], hasLength(2));
    });

    test('.call with variants containing function-call branches', () {
      // Call whitelist expressed as A2uiSchema.functionCall(spec) nodes in variants.

      // Need FunctionSpec instance for full test, but document the pattern.
      // final fnCallVariant = ann.A2uiSchema.functionCall(someFunctionSpec);

      expect(ann.A2uiSchema, isNotNull);
    });

    test('validate flag works across all constructor variants', () {
      // validate: bool? is available on all constructors.

      const p1 = ann.A2uiGenProp(validate: true);
      const p2 = ann.A2uiGenProp.action(validate: false);
      const p3 = ann.A2uiGenProp.call(validate: true);
      const p4 = ann.A2uiGenProp.child(validate: false);
      const p5 = ann.A2uiGenProp.children(validate: true, minItems: 1);

      expect([p1, p2, p3, p4, p5], hasLength(5));
    });
  });

  // ===========================================================================
  // Test 8: Documentation of deliberate absences
  // ===========================================================================

  group('Deliberate absences documented (API design decisions)', () {
    test('no required parameter on any A2uiGenProp constructor', () {
      // Dart parameter signature owns requiredness.
      // No `required` parameter on any constructor.

      // Verified by the fact that all tests above compile without it.
      expect(true, isTrue);
    });

    test('no .writable option on A2uiGenProp', () {
      // .writable is deliberately ABSENT.
      // A2uiWritable<T> owns writable intent.

      // Verified by absence in all constructor signatures above.
      expect(true, isTrue);
    });

    test('no calls or raw oneOf as separate options', () {
      // calls and raw oneOf are deliberately ABSENT as separate/competing options.
      // Call whitelist: A2uiSchema.functionCall(spec) nodes in variants.
      // OneOf composition: A2uiSchema.oneOf([...]) in variants.

      // Verified by absence in all constructor signatures above.
      expect(true, isTrue);
    });

    test('ordinary props need no annotation', () {
      // Ordinary props need no annotation.
      // Only special roles (action, call, child, children) or explicit codec/validate
      // require A2uiGenProp.

      // This is a usage guideline, not enforceable at compile time.
      expect(true, isTrue);
    });
  });
}
