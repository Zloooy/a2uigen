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

    test('A2uiWritable and A2uiChild are dataless carriers', () {
      expect(const A2uiWritable(), isA<A2uiWritable>());
      expect(const A2uiChild(), isA<A2uiChild>());
    });

    test('A2uiChildList carries the child-list minItems', () {
      expect(const A2uiChildList().minItems, isNull);
      expect(const A2uiChildList(minItems: 2).minItems, 2);
    });

    test('each carrier is const-evaluable in an @A2uiGenProp position', () {
      const A2uiGenProp fromAction = A2uiGenProp(action: A2uiAction());
      const A2uiGenProp fromCall = A2uiGenProp(call: A2uiCall());
      const A2uiGenProp fromWritable = A2uiGenProp(writable: A2uiWritable());
      const A2uiGenProp fromChild = A2uiGenProp(child: A2uiChild());
      const A2uiGenProp fromChildren = A2uiGenProp(children: A2uiChildList());
      expect(fromAction.action, isA<A2uiAction>());
      expect(fromCall.call, isA<A2uiCall>());
      expect(fromWritable.writable, isA<A2uiWritable>());
      expect(fromChild.child, isA<A2uiChild>());
      expect(fromChildren.children, isA<A2uiChildList>());
    });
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

  group('@A2uiGenProp keeps flat metadata beside one nested carrier', () {
    test('an empty prop leaves every field null', () {
      const A2uiGenProp annotation = A2uiGenProp();
      expect(annotation.required, isNull);
      expect(annotation.validate, isNull);
      expect(annotation.action, isNull);
      expect(annotation.call, isNull);
      expect(annotation.writable, isNull);
      expect(annotation.child, isNull);
      expect(annotation.children, isNull);
      expect(annotation.codec, isNull);
    });

    test('a prop carries required/validate and no role carrier', () {
      const annotation = A2uiGenProp(required: true, validate: false);
      expect(annotation.required, isTrue);
      expect(annotation.validate, isFalse);
      expect(annotation.action, isNull);
      expect(annotation.call, isNull);
      expect(annotation.writable, isNull);
      expect(annotation.child, isNull);
      expect(annotation.children, isNull);
      expect(annotation.codec, isNull);
    });

    test('an action prop keeps its role carrier', () {
      const A2uiAction carrier = A2uiAction(
        contract: ActionContract.any,
        oneOf: [A2uiGenRef.dataBinding, A2uiGenRef.functionCall],
      );
      const annotation = A2uiGenProp(required: true, action: carrier);
      expect(annotation.action, same(carrier));
      expect(annotation.action!.oneOf, hasLength(2));
      expect(annotation.call, isNull);
      expect(annotation.writable, isNull);
      expect(annotation.child, isNull);
      expect(annotation.children, isNull);
    });

    test('a call prop keeps its role carrier', () {
      const A2uiCall carrier = A2uiCall(
        calls: [alertSpec],
        contract: CallContract.dynamicValue,
      );
      const annotation = A2uiGenProp(call: carrier);
      expect(annotation.call, same(carrier));
      expect(annotation.call!.calls!.single, same(alertSpec));
      expect(annotation.action, isNull);
      expect(annotation.writable, isNull);
      expect(annotation.child, isNull);
      expect(annotation.children, isNull);
    });

    test('a writable prop keeps its role carrier', () {
      const A2uiWritable carrier = A2uiWritable();
      const annotation = A2uiGenProp(writable: carrier);
      expect(annotation.writable, same(carrier));
      expect(annotation.action, isNull);
      expect(annotation.call, isNull);
      expect(annotation.child, isNull);
      expect(annotation.children, isNull);
    });

    test('a child prop keeps its role carrier', () {
      const A2uiChild carrier = A2uiChild();
      const annotation = A2uiGenProp(required: true, child: carrier);
      expect(annotation.child, same(carrier));
      expect(annotation.action, isNull);
      expect(annotation.call, isNull);
      expect(annotation.writable, isNull);
      expect(annotation.children, isNull);
    });

    test('a children prop keeps its carrier', () {
      const A2uiChildList carrier = A2uiChildList(minItems: 2);
      const annotation = A2uiGenProp(children: carrier);
      expect(annotation.children, same(carrier));
      expect(annotation.children!.minItems, 2);
      expect(annotation.action, isNull);
      expect(annotation.call, isNull);
      expect(annotation.writable, isNull);
      expect(annotation.child, isNull);
    });

    test('a prop carries its codec const-ly beside metadata (S1.2, D9)', () {
      const A2uiGenProp annotation = A2uiGenProp(codec: stringCodec);
      expect(annotation.codec, same(stringCodec));
      expect(annotation.action, isNull);
      expect(annotation.call, isNull);
      expect(annotation.writable, isNull);
      expect(annotation.child, isNull);
      expect(annotation.children, isNull);
    });

    test(
      'a prop carries its codec beside a role carrier (S1.2, D9 level 4)',
      () {
        const A2uiWritable carrier = A2uiWritable();
        const A2uiGenProp annotation = A2uiGenProp(
          writable: carrier,
          codec: stringCodec,
        );
        expect(annotation.writable, same(carrier));
        expect(annotation.codec, same(stringCodec));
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
