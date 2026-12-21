/// Pins the published annotation surface: types exist, are const-constructible,
/// and carry the field names the reader hard-wires.
///
/// Step 2 hard switch: a property's role is no longer a marker annotation on the
/// field. It is a nested const carrier held by `@A2uiGenProp` -- `action`,
/// `call`, `writable`, `child`, `children`. The removed markers
/// (`A2uiGenAction`, `A2uiGenWritable`, `A2uiGenChild`, `A2uiGenChildList`)
/// and the removed flat `@A2uiGenProp` keys (`bindable`, `oneOf`, `anyOf`,
/// `calls`, `contract`) are gone from the surface; nothing here names them.
library;

import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2uigen_annotation/a2uigen_annotation.dart';
import 'package:test/test.dart';

/// A const args spec usable as an `A2uiCall.calls` entry.
const FunctionSpec alertSpec = FunctionSpec('alert', <String, Object?>{
  'type': 'object',
});

/// A const codec usable in the S1.2 registration positions:
/// `A2uiGenProps.codecs`, `A2uiGenCatalog.codecs` (D9 level 2), and
/// `A2uiGenProp.codec` (D9 level 4).
const A2uiCodec<Object?> stringCodec = _ConstStringCodec();

/// A const traits map usable in the S1.2 traits positions (D16, D19).
const Map<String, Object?> exampleTraits = <String, Object?>{
  'examples': <Object?>['value'],
};

/// Minimal const-constructible [A2uiCodec] stand-in: the annotation surface only
/// stores codecs, so the decode/encode bodies are never exercised here.
final class _ConstStringCodec extends A2uiCodec<Object?> {
  const _ConstStringCodec();

  @override
  Map<String, Object?> get schema => const <String, Object?>{'type': 'string'};

  @override
  Object? decode(Object? raw, A2uiCodecContext ctx) => raw;

  @override
  Object? encode(Object? value, A2uiCodecContext ctx) => value;
}

void main() {
  group('property-role carriers are const value classes', () {
    test('A2uiAction carries the action-kind axis and its oneOf refs', () {
      const A2uiAction bare = A2uiAction();
      expect(bare.contract, isNull);
      expect(bare.oneOf, isNull);

      const A2uiAction carried = A2uiAction(
        contract: ActionContract.eventOnly,
        oneOf: [A2uiGenRef.dataBinding],
      );
      expect(carried.contract, same(ActionContract.eventOnly));
      expect(carried.contract!.allowEvent, isTrue);
      expect(carried.contract!.allowFunctionCall, isFalse);
      expect(carried.oneOf, hasLength(1));
      expect(carried.oneOf!.single, same(A2uiGenRef.dataBinding));
    });

    test('A2uiCall carries the whitelist, the value form, and refs', () {
      const A2uiCall bare = A2uiCall();
      expect(bare.calls, isNull);
      expect(bare.contract, isNull);
      expect(bare.oneOf, isNull);

      const A2uiCall carried = A2uiCall(
        calls: [alertSpec],
        contract: CallContract.callOnly,
        oneOf: [A2uiGenRef.functionCall],
      );
      expect(carried.calls, hasLength(1));
      expect(carried.calls!.single, same(alertSpec));
      expect(carried.contract, same(CallContract.callOnly));
      expect(carried.contract!.allowLiteral, isFalse);
      expect(carried.contract!.allowBinding, isFalse);
      expect(carried.contract!.allowCall, isTrue);
      expect(carried.contract!.additionalProperties, isFalse);
      expect(carried.oneOf, hasLength(1));
      expect(carried.oneOf!.single, same(A2uiGenRef.functionCall));
    });

    test('A2uiWritable and A2uiChild are const carriers', () {
      expect(const A2uiWritable<int>(value: 1), isA<A2uiWritable<int>>());
      expect(const A2uiChild(), isA<A2uiChild>());
    });

    test('A2uiChildList carries the child-list minItems', () {
      expect(const A2uiChildList().minItems, isNull);
      expect(const A2uiChildList(minItems: 2).minItems, 2);
    });

    test(
      'each role is const-evaluable through its @A2uiGenProp constructor',
      () {
        const A2uiGenProp fromAction = A2uiGenProp.action(
          contract: ActionContract.any,
        );
        const A2uiGenProp fromCall = A2uiGenProp.call(
          contract: CallContract.dynamicValue,
        );
        const A2uiGenProp fromChild = A2uiGenProp.child();
        const A2uiGenProp fromChildren = A2uiGenProp.children(minItems: 2);
        expect(fromAction.actionContract, same(ActionContract.any));
        expect(fromCall.callContract, same(CallContract.dynamicValue));
        expect(fromChild.minItems, isNull);
        expect(fromChildren.minItems, 2);
      },
    );
  });

  group('carrier contracts are the axes the reader folds', () {
    test('ActionContract names its two members', () {
      expect(ActionContract.any.allowEvent, isTrue);
      expect(ActionContract.any.allowFunctionCall, isTrue);
      expect(ActionContract.eventOnly.allowEvent, isTrue);
      expect(ActionContract.eventOnly.allowFunctionCall, isFalse);
    });

    test('CallContract names its three axes plus additionalProperties', () {
      expect(CallContract.literalOnly.allowLiteral, isTrue);
      expect(CallContract.literalOnly.allowBinding, isFalse);
      expect(CallContract.literalOnly.allowCall, isFalse);
      expect(CallContract.literalOnly.additionalProperties, isTrue);
      expect(CallContract.literalOrCall.allowBinding, isFalse);
      expect(CallContract.literalOrCall.allowCall, isTrue);
      expect(CallContract.dynamicValue.additionalProperties, isTrue);
      expect(CallContract.callOnly.additionalProperties, isFalse);
    });
  });

  group('markers are const-constructible', () {
    test('@A2uiGenProps defaults traits to null and codecs to empty', () {
      const A2uiGenProps annotation = A2uiGenProps();
      expect(annotation.traits, isNull);
      expect(annotation.codecs, isEmpty);
      expect(annotation.codecs, const <A2uiCodec<Object?>>[]);
    });

    test('@A2uiGenProps carries class traits and codecs const-ly (S1.2)', () {
      const A2uiGenProps annotation = A2uiGenProps(
        traits: exampleTraits,
        codecs: <A2uiCodec<Object?>>[stringCodec],
      );
      expect(annotation.traits, same(exampleTraits));
      expect(annotation.traits!['examples'], <Object?>['value']);
      expect(annotation.codecs, hasLength(1));
      expect(annotation.codecs.single, same(stringCodec));
    });

    test('@A2uiGenComponent carries its contract', () {
      const annotation = A2uiGenComponent(
        'Table',
        description: 'Rows and columns.',
        allowedParents: ['Column'],
        allowedChildren: [],
        validate: false,
      );
      expect(annotation.name, 'Table');
      expect(annotation.description, 'Rows and columns.');
      expect(annotation.allowedParents, ['Column']);
      expect(annotation.allowedChildren, isEmpty);
      expect(annotation.validate, isFalse);
    });

    test('@A2uiGenFunction carries its contract', () {
      const annotation = A2uiGenFunction(
        'alert',
        returnType: A2uiReturnType.void_,
        description: 'Shows a modal alert.',
        allowedCallers: AllowedCallers.rendererOnly,
        requiresUserActivation: true,
      );
      expect(annotation.name, 'alert');
      expect(annotation.returnType, A2uiReturnType.void_);
      expect(annotation.description, 'Shows a modal alert.');
      expect(annotation.allowedCallers, AllowedCallers.rendererOnly);
      expect(annotation.requiresUserActivation, isTrue);
    });

    test('@A2uiGenFunction defaults traits to null (S1.2, D19)', () {
      expect(const A2uiGenFunction('alert').traits, isNull);
    });

    test('@A2uiGenFunction carries traits const-ly (S1.2, D19)', () {
      const A2uiGenFunction annotation = A2uiGenFunction(
        'alert',
        returnType: A2uiReturnType.void_,
        traits: exampleTraits,
      );
      expect(annotation.name, 'alert');
      expect(annotation.returnType, A2uiReturnType.void_);
      expect(annotation.traits, same(exampleTraits));
      expect(annotation.traits!['examples'], <Object?>['value']);
    });

    test('@A2uiGenCatalog lists the const spec carriers', () {
      const carrier = ComponentSpec('Table', <String, Object?>{
        'type': 'object',
      });
      const annotation = A2uiGenCatalog(
        id: 'table-catalog',
        instructions: 'Emit Table components.',
        components: [carrier],
      );
      expect(annotation.id, 'table-catalog');
      expect(annotation.instructions, 'Emit Table components.');
      expect(annotation.components, [same(carrier)]);
      expect(annotation.functions, isEmpty);
    });

    test(
      '@A2uiGenCatalog defaults traits to null and codecs to empty (S1.2)',
      () {
        const A2uiGenCatalog annotation = A2uiGenCatalog(
          id: 'table-catalog',
          components: <ComponentSpec>[],
        );
        expect(annotation.traits, isNull);
        expect(annotation.codecs, isEmpty);
        expect(annotation.codecs, const <A2uiCodec<Object?>>[]);
      },
    );

    test(
      '@A2uiGenCatalog carries traits and codecs const-ly (S1.2, D19/D9)',
      () {
        const A2uiGenCatalog annotation = A2uiGenCatalog(
          id: 'table-catalog',
          components: <ComponentSpec>[],
          traits: exampleTraits,
          codecs: <A2uiCodec<Object?>>[stringCodec],
        );
        expect(annotation.traits, same(exampleTraits));
        expect(annotation.traits!['examples'], <Object?>['value']);
        expect(annotation.codecs, hasLength(1));
        expect(annotation.codecs.single, same(stringCodec));
      },
    );
  });

  group('@A2uiGenProp keeps flat metadata beside one role constructor', () {
    test('an empty prop leaves every field null', () {
      const A2uiGenProp annotation = A2uiGenProp();
      expect(annotation.validate, isNull);
      expect(annotation.codec, isNull);
      expect(annotation.actionContract, isNull);
      expect(annotation.callContract, isNull);
      expect(annotation.variants, isNull);
      expect(annotation.minItems, isNull);
    });

    test('a prop carries validate and no role axis', () {
      const annotation = A2uiGenProp(validate: false);
      expect(annotation.validate, isFalse);
      expect(annotation.actionContract, isNull);
      expect(annotation.callContract, isNull);
      expect(annotation.variants, isNull);
      expect(annotation.minItems, isNull);
    });

    test('an action prop keeps its contract and variants', () {
      const variants = <A2uiSchema>[
        A2uiSchema.ref(A2uiGenRef.dataBinding),
        A2uiSchema.functionCall(alertSpec),
      ];
      const annotation = A2uiGenProp.action(
        contract: ActionContract.any,
        variants: variants,
      );
      expect(annotation.actionContract, same(ActionContract.any));
      expect(annotation.variants, hasLength(2));
      expect(annotation.variants, same(variants));
      expect(annotation.callContract, isNull);
      expect(annotation.minItems, isNull);
    });

    test('a call prop keeps its contract', () {
      const annotation = A2uiGenProp.call(contract: CallContract.dynamicValue);
      expect(annotation.callContract, same(CallContract.dynamicValue));
      expect(annotation.actionContract, isNull);
      expect(annotation.variants, isNull);
    });

    test('a child prop carries no role axis', () {
      const annotation = A2uiGenProp.child(validate: true);
      expect(annotation.validate, isTrue);
      expect(annotation.actionContract, isNull);
      expect(annotation.callContract, isNull);
      expect(annotation.minItems, isNull);
    });

    test('a children prop keeps its minItems', () {
      const annotation = A2uiGenProp.children(minItems: 2);
      expect(annotation.minItems, 2);
      expect(annotation.actionContract, isNull);
      expect(annotation.callContract, isNull);
    });

    test('a prop carries its codec const-ly beside metadata (S1.2, D9)', () {
      const A2uiGenProp annotation = A2uiGenProp(codec: stringCodec);
      expect(annotation.codec, same(stringCodec));
      expect(annotation.actionContract, isNull);
      expect(annotation.callContract, isNull);
    });

    test(
      'a prop carries its codec beside a role constructor (S1.2, D9 level 4)',
      () {
        const A2uiGenProp annotation = A2uiGenProp.child(codec: stringCodec);
        expect(annotation.codec, same(stringCodec));
        expect(annotation.validate, isNull);
      },
    );
  });

  group('enum members are pinned (the reader folds them by name)', () {
    test('A2uiReturnType mirrors a2ui_core, void_ included', () {
      expect(A2uiReturnType.values.map((A2uiReturnType v) => v.name), <String>[
        'string',
        'number',
        'boolean',
        'array',
        'object',
        'validationResult',
        'any',
        'void_',
      ]);
    });

    test('AllowedCallers mirrors a2ui_core', () {
      expect(AllowedCallers.values.map((AllowedCallers v) => v.name), <String>[
        'rendererOnly',
        'agentOnly',
        'rendererOrAgent',
      ]);
    });
  });

  group(r'A2uiGenRef is the $ref carrier', () {
    test('the two published refs are named constants', () {
      expect(
        A2uiGenRef.dataBinding,
        isA<A2uiGenRef>(),
        reason: 'common_types.json#/\$defs/DataBinding',
      );
      expect(A2uiGenRef.functionCall, isA<A2uiGenRef>());
    });

    test('an open-ended ref is a const A2uiGenRef.def', () {
      expect(
        const A2uiGenRef.def('common_types.json#/\$defs/Weight'),
        isA<A2uiGenRef>(),
      );
    });
  });

  group('const spec carriers hold const schema maps', () {
    test('ComponentSpec', () {
      const spec = ComponentSpec(
        'Table',
        <String, Object?>{'type': 'object'},
        allowedParents: ['Column'],
        allowedChildren: [],
      );
      expect(spec.name, 'Table');
      expect(spec.schemaMap, {'type': 'object'});
      expect(spec.allowedParents, ['Column']);
      expect(spec.allowedChildren, isEmpty);
    });

    test('FunctionSpec', () {
      const spec = FunctionSpec(
        'alert',
        <String, Object?>{'type': 'object'},
        returnType: A2uiReturnType.void_,
        description: 'Shows a modal alert.',
        allowedCallers: AllowedCallers.rendererOnly,
        requiresUserActivation: true,
      );
      expect(spec.name, 'alert');
      expect(spec.argumentSchemaMap, {'type': 'object'});
      expect(spec.returnType, A2uiReturnType.void_);
      expect(spec.description, 'Shows a modal alert.');
      expect(spec.allowedCallers, AllowedCallers.rendererOnly);
      expect(spec.requiresUserActivation, isTrue);
    });
  });

  group('codec registration levels hold const together (S1.2, D9)', () {
    test('catalog codecs, props codecs, and prop codec all hold const', () {
      const A2uiGenCatalog catalog = A2uiGenCatalog(
        id: 'table-catalog',
        components: <ComponentSpec>[],
        codecs: <A2uiCodec<Object?>>[stringCodec],
      );
      const A2uiGenProps props = A2uiGenProps(
        codecs: <A2uiCodec<Object?>>[stringCodec],
      );
      const A2uiGenProp prop = A2uiGenProp(codec: stringCodec);
      expect(catalog.codecs.single, same(stringCodec));
      expect(props.codecs.single, same(stringCodec));
      expect(prop.codec, same(stringCodec));
      // The prop-level codec is independent of the wider levels.
      expect(prop.codec, isNotNull);
    });
  });
}
