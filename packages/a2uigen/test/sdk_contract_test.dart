import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2uigen/src/sdk_contract.dart';
import 'package:test/test.dart';

void main() {
  group('kSdkTypes names exist in the SDK', () {
    test('DataContext exists in a2ui_core', () {
      expect(null, isA<DataContext?>());
    });

    test('ComponentApi exists in a2ui_core', () {
      expect(null, isA<ComponentApi?>());
    });

    test('FunctionImplementation exists in a2ui_core', () {
      expect(null, isA<FunctionImplementation?>());
    });

    test('ValidationResult exists in a2ui_core', () {
      expect(null, isA<ValidationResult?>());
    });

    test('kSdkTypes keys are exactly the six pinned names (ComponentApi, not ComponentImplementation)', () {
      expect(
        kSdkTypes.keys.toSet(),
        equals(<String>{
          'DataContext',
          'A2uiGenNodeRef',
          'A2uiGenActionRef',
          'ComponentApi',
          'FunctionImplementation',
          'ValidationResult',
        }),
      );
    });
  });

  group('A2uiReturnType pinned', () {
    test('enum members are exactly the pinned names in order', () {
      expect(A2uiReturnType.values.map((v) => v.name).toList(), <String>[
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
  });

  group('AllowedCallers pinned', () {
    test('enum members are exactly the pinned names in order', () {
      expect(AllowedCallers.values.map((v) => v.name).toList(), <String>[
        'rendererOnly',
        'agentOnly',
        'rendererOrAgent',
      ]);
    });
  });

  group('URI agreement', () {
    test('all kSdkTypes values point at the a2ui_core barrel', () {
      expect(kSdkTypes.values.toSet(), {'package:a2ui_core/a2ui_core.dart'});
    });
  });
}
