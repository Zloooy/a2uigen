import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:example/table_catalog.dart';

void main() {
  // The three arguments are REQUIRED: `Schema.fromMap` is non-const, so the
  // generated registries cannot be defaults.
  test(
    'the generated catalog registry composes into a CatalogImplementation',
    () {
      final CatalogImplementation catalog = tableCatalogFrom(
        tableCatalogDefinition,
        a2uiTableCatalogComponents,
        a2uiTableCatalogFunctions,
      );

      expect(catalog.id, tableCatalogId);
      expect(catalog.instructions, isNotEmpty);
      expect(catalog.components, hasLength(9));
      expect(catalog.components.keys.toSet(), <String>{
        'Table',
        'Button',
        'Column',
        'Row',
        'Card',
        'Text',
        'CheckBox',
        'TextField',
        'DurationPicker',
      });
      expect(catalog.functions, hasLength(5));
      expect(catalog.functions.keys.toSet(), <String>{
        'alert',
        'setData',
        'startTimer',
        'stopTimer',
        'formatTime',
      });
    },
  );
}
