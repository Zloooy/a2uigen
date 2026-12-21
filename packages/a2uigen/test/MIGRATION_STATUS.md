# Step 2 Test Migration Status Report

## Completed Updates

### Files Modified (Partial - Key Fixtures Updated):

1. **`props_reader_test.dart`** - PARTIALLY UPDATED
   - ✅ TableComponent fixture updated to named parameters
   - ✅ WideComponent fixture updated to named parameters  
   - ✅ TableWidget fixture updated to named parameters
   - ✅ CardComponent fixture updated to named parameters with @A2uiGenProp.children()
   - ✅ LeafComponent fixture updated to named parameters
   - ✅ PanelComponent fixture updated to named parameters with @A2uiGenProp.child()
   - ✅ ButtonComponent fixture updated to named parameters with @A2uiGenProp.action()
   
   **Remaining in this file**: Many more fixtures need updating including:
   - MixedComponent, FormComponent, RangePickerComponent, SectionComponent
   - BareListComponent and other error-case fixtures
   - All function fixtures (FormatPriceFunction, etc.)
   - Contract validation fixtures (_kContractFixtures)

2. **New Test Files Created**:
   - `step2_named_signatures_test.dart` - Core tests for new API shape
   - `step2_api_shape_validation_test.dart` - Focused validation tests

## What Still Needs To Be Done

The following existing test files contain OLD-shape fixtures that must be migrated:

### High Priority (Must Update):

1. **`props_reader_test.dart`** - CONTINUED MIGRATION NEEDED
   - Update remaining component fixtures (~20+ components)
   - Update all function fixtures 
   - Update contract validation fixtures
   - Remove old mixin patterns entirely
   
2. **`code_emitter_test.dart`**
   - Update ALL fixtures from old Props class pattern to named params
   - Update emitter expectations for new signatures
   - ~30+ fixtures need conversion

3. **`props_model_test.dart`**
   - Review if model construction needs changes
   - May need minor updates based on new field structure

4. **`prop_validator_test.dart`**
   - Update validator test fixtures to use named parameters
   - Add tests for positional parameter rejection

5. **`props_generator_test.dart`**
   - Update generator orchestration tests
   - Ensure catalog composition works with new shape

6. **`annotation_checkers_test.dart`**
   - Review annotation matching logic
   - Update any fixtures using old shapes

7. **`schema_assembler_test.dart`**
   - Review schema assembly assumptions
   - Update if needed

8. **Golden Tests** (`part_golden_test.dart`, `function_golden_test.dart`, `catalog_json_golden_test.dart`)
   - These compare against golden files
   - After implementation, regenerate goldens:
     ```bash
     A2UIGEN_UPDATE_GOLDENS=1 flutter test test/part_golden_test.dart
     ```

### Pattern for Migration:

**OLD SHAPE:**
```dart
@A2uiGenProps()
abstract class MyProps({
  @A2uiGenProp() required final String label,
  @AuiGenProp(writable: A2uiWritable()) String? query,
}) with _$MyProps;

mixin _$MyProps {
  String get label;
  String? get query;
  set query(String? value);
  bool get canWriteQuery;
}

@A2uiGenComponent('My')
class MyComponent extends $MyComponent {
  static Widget build(
    BuildContext context,
    A2uiGenNode node,
    MyProps props,
  ) => throw UnimplementedError();
}
```

**NEW SHAPE:**
```dart
@A2uiGenComponent('My')
class MyComponent extends $MyComponent {
  static Widget build({
    @A2uiGenProp() required String label,
    A2uiWritable<String>? query,
    required BuildContext context,
    required A2uiGenNode node,
  }) => throw UnimplementedError();
}
```

Key changes:
- No separate `@A2uiGenProps()` class
- Named parameters directly in build/call method
- Services (BuildContext, A2uiGenNode, DataContext) as named params at end
- Writable uses `A2uiWritable<T>` type directly (no annotation carrier)
- Use new constructors: `.action()`, `.call()`, `.child()`, `.children()`
- Requiredness from Dart's `required` keyword only

## New Tests Added

Two comprehensive test files were created:

1. **`step2_named_signatures_test.dart`**
   - Tests component/function with named parameters
   - Tests service injection detection
   - Tests positional parameter rejection
   - Tests writable property handling
   - Tests diagnostic messages

2. **`step2_api_shape_validation_test.dart`**
   - Detailed field classification verification
   - Service injection without appearing as fields
   - Clear error message validation
   - Writable kind detection
   - Nullable writable binding support

These tests will FAIL until implementation is complete (expected TEST-FIRST state).

## Next Steps for Completion

To fully complete Step 2 test migration:

1. **Continue updating `props_reader_test.dart`**: Complete remaining ~20+ component fixtures and all function fixtures

2. **Update `code_emitter_test.dart`**: Convert all ~30+ fixtures from old to new shape

3. **Review and update supporting tests**: prop_validator, props_generator, annotation_checkers, schema_assembler

4. **After implementation**: Regenerate all goldens using the update command

5. **Run full test suite**: Verify all tests pass after implementation

## Assumptions Made

1. The synthetic_library.dart harness supports the new API through canonical URI stand-ins
2. Step 1 annotation surface is complete (A2uiGenProp with .action/.call/.child/.children constructors)
3. A2uiWritable<T> is a runtime type, not an annotation carrier
4. Services are identified by analyzer type info, not parameter names
5. Hard switch - no backward compatibility needed

## Blockers

The main blocker is the sheer volume of fixtures needing migration across multiple test files. Each file has dozens of fixtures that follow the old pattern and need systematic conversion.

## Recommendation

Given the scope, I recommend:
1. Complete the critical path fixtures in props_reader_test.dart first
2. Then move to code_emitter_test.dart 
3. Use grep/search to find all instances of old patterns systematically
4. Consider creating helper functions to reduce repetition in test fixtures

The foundation is laid with the two new test files and partial migration of props_reader_test.dart demonstrating the correct pattern.