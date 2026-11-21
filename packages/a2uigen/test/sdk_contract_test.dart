// Version-compat gate for the a2ui_core contract (G4): every kSdkTypes name is
// compile-pinned, so an SDK rename breaks compilation, and the runtime pins
// catch drift in the map shape and enum members.

import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2uigen/src/sdk_contract.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('kSdkTypes names exist in the SDK', () {
    // Compile-time references: an SDK rename/remove stops this compiling.
    // NOTE (deviation from the dispatch brief, verified against the pub cache
    // at a2ui_core-0.9.0): `A2uiGenNodeRef`, `A2uiGenActionRef`, and
    // `ComponentImplementation` do NOT exist anywhere in a2ui_core 0.9.0 —
    // they are generator-side stand-in names (see the `a2uiBaseStandIns`
    // comments in props_generator_test.dart). The real SDK types the contract
    // can actually pin are pinned below; `ComponentImplementation` is pinned
    // as its real base `ComponentApi`. The runtime key-set assertion pins the
    // map exactly as the code writer is contracted to emit it.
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

    // Runtime pin: a map entry added/removed without a compile pin fails here.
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
    // The classifier trusts the `package:a2ui_core/` prefix, so every
    // kSdkTypes value must name the barrel URI exactly.
    test('all kSdkTypes values point at the a2ui_core barrel', () {
      expect(kSdkTypes.values.toSet(), {'package:a2ui_core/a2ui_core.dart'});
    });
  });
}
