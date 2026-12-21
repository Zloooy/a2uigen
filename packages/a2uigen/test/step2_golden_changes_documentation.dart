/// Documentation of golden files expected to change in Step 2.
///
/// This file is NOT a test — it's documentation for the code writer and evaluator
/// about which generated outputs will need regeneration when Step 2 is implemented.
///
/// ## Why goldens will change
///
/// Step 2 changes the generator to emit code with named parameters instead of
/// positional parameters in build/call methods. The emitted decoder signatures,
/// adapter patterns, and spec references will all differ from the current output.
///
/// ## Expected changed outputs
///
/// Based on analysis of the current test fixtures and emitter behavior, the following
/// golden files are expected to change:
///
/// ### Part goldens (test/goldens/parts/)
/// All 14 part goldens under `test/goldens/parts/` will need regeneration because:
/// - The `$<Pascal>Component` base class constructor signature changes from positional
///   to named parameters
/// - The `<camel>PropsFrom(ComponentProps raw, ComponentNode<...> node)` decoder signature
///   may change if the model shape changes
/// - Function args decoders may change signature
///
/// Specific files:
/// - lib__alert_function.a2ui.g.part
/// - lib__set_data_function.a2ui.g.part
/// - lib__table_catalog.a2ui.g.part
/// - lib__timer_functions.a2ui.g.part
/// - lib__ui__button_component.a2ui.g.part
/// - lib__ui__card_component.a2ui.g.part
/// - lib__ui__checkbox_component.a2ui.g.part
/// - lib__ui__column_component.a2ui.g.part
/// - lib__ui__duration_picker_component.a2ui.g.part
/// - lib__ui__row_component.a2ui.g.part
/// - lib__ui__table_component.a2ui.g.part
/// - lib__ui__text_component.a2ui.g.part
/// - lib__ui__text_field_component.a2ui.g.part
/// - test__decoder_validation_fixture.a2ui.g.part
///
/// ### Catalog JSON goldens (test/goldens/catalog_json/)
/// These may not change if the catalog composition logic remains the same, but should be
/// verified after implementation.
///
/// ### Function goldens (test/goldens/functions/)
/// These will likely change as function emission patterns update for named parameters.
///
/// ## Update command
///
/// After implementing Step 2, regenerate goldens with:
/// ```bash
/// A2UIGEN_UPDATE_GOLDENS=1 dart test test/part_golden_test.dart
/// ```
///
/// ## Verification checklist
///
/// Before accepting any golden diff:
/// 1. Verify the diff matches expected changes from named parameter migration
/// 2. Ensure no unintended behavioral changes leaked into emitted code
/// 3. Confirm all tests pass with new goldens
/// 4. Check that example app still compiles and runs correctly
library;

void main() {
  // This is documentation only — no tests here.
}
