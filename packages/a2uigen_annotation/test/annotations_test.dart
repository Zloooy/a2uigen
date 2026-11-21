/// Pins the published annotation surface: types exist, are const-constructible,
/// and carry the field names the reader hard-wires.
library;

import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2uigen_annotation/a2uigen_annotation.dart';
import 'package:test/test.dart';

void main() {
  group('marker annotations are const-constructible', () {
    test('markers take no data', () {
      expect(const A2uiGenProps(), isA<A2uiGenProps>());
      expect(const A2uiGenWritable(), isA<A2uiGenWritable>());
      expect(const A2uiGenChild(), isA<A2uiGenChild>());
      expect(const A2uiGenChildList(), isA<A2uiGenChildList>());
      expect(const A2uiGenAction(), isA<A2uiGenAction>());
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

    test('@A2uiGenProp carries the typed spellings', () {
      const annotation = A2uiGenProp(
        description: 'The page size.',
        defaultValue: 10,
        required: true,
        minimum: 1,
        minItems: 1,
        format: A2uiGenFormat.dateTime,
        oneOf: [A2uiGenRef.dataBinding, A2uiGenRef.functionCall],
        type: A2uiGenScalar.integer,
        validate: false,
      );
      expect(annotation.description, 'The page size.');
      expect(annotation.defaultValue, 10);
      expect(annotation.required, isTrue);
      expect(annotation.minimum, 1);
      expect(annotation.minItems, 1);
      expect(annotation.format, A2uiGenFormat.dateTime);
      expect(annotation.oneOf, hasLength(2));
      expect(annotation.type, A2uiGenScalar.integer);
      expect(annotation.validate, isFalse);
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

    test('A2uiGenScalar carries the JSON scalar vocabulary', () {
      expect(A2uiGenScalar.values.map((A2uiGenScalar v) => v.name), <String>[
        'string',
        'number',
        'integer',
        'boolean',
      ]);
    });

    test('A2uiGenFormat carries the camelCase format vocabulary', () {
      expect(A2uiGenFormat.values.map((A2uiGenFormat v) => v.name), <String>[
        'dateTime',
        'email',
        'uri',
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
}
