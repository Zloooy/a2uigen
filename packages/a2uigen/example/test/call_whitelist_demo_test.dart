// Tests for the call-whitelist demo (A2UIGEN_IMPROVEMENT Step 3).
//
// Step 3 adds an optional `command` prop to `ButtonProps` in
// `lib/ui/button_component.dart`, annotated with
//
//     @A2uiGenProp(
//       description: 'An optional whitelisted command call',
//       calls: <FunctionSpec>[AlertFunction.spec],
//       contract: CallContract.callOnly,
//     )
//
// and regenerates the parts. These tests pin the shape that must come out of
// regeneration: the prop is published as a `catalogDefRef` pointer into the
// catalog's `$defs` (never an inline literal/binding/call union), and the
// definition it points at whitelists exactly the `alert` call.
//
// They are tests-before-code: they fail until the demo prop lands and
// `button_component.a2ui.g.dart` / `table_catalog.a2ui.g.dart` are regenerated.
//
// Watch the plumbing: `CodeEmitter.emitCatalog` builds the generated
// `definitions:` map from the FIRST component of the catalog (here
// `TableComponent`), so a def only the Button records will not reach
// `tableCatalogFrom` unless the emitter merges definitions across components.
// The fourth test below is that guard; the catalog JSON exporter
// (`catalog_json_export.dart`) already merges per-component, so only the
// generated Dart composition is at risk.
//
// Run: fvm flutter test test/call_whitelist_demo_test.dart

import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:example/alert_function.dart';
import 'package:example/table_catalog.dart';
import 'package:example/ui/button_component.dart';

/// The generator's catalog-local definition marker: the in-memory schema maps
/// the part files publish keep this key beside the annotation keywords.
const String kCatalogDefRef = 'catalogDefRef';

/// The pointer prefix a catalog-local `$defs` entry is referenced by.
const String kDefsPrefix = r'#/$defs/';

/// The keys that spell the un-whitelisted wire shape: the `Dynamic*` union of a
/// literal, a `@path` binding branch and an unrestricted `@call` branch. A
/// whitelisted prop must carry none of them, anywhere in its schema subtree.
const Set<String> kInlineUnionKeys = <String>{
  'oneOf',
  'anyOf',
  'commonTypesRef',
};

/// [value] as the JSON object it must be, with [what] naming it on failure.
Map<String, Object?> _asMap(Object? value, String what) {
  expect(value, isMap, reason: '$what must be a JSON object, was $value');
  return (value! as Map).cast<String, Object?>();
}

/// The keys of [kInlineUnionKeys] that appear anywhere in the subtree [node].
List<String> _inlineUnionKeysIn(Object? node) {
  if (node is Map) {
    return <String>[
      for (final Object? key in node.keys)
        if (key is String && kInlineUnionKeys.contains(key)) key,
      for (final Object? value in node.values) ..._inlineUnionKeysIn(value),
    ];
  }
  if (node is List) {
    return <String>[
      for (final Object? item in node) ..._inlineUnionKeysIn(item),
    ];
  }
  return const <String>[];
}

/// Every catalog-local `#/$defs/...` pointer that appears as a `catalogDefRef`
/// marker anywhere in the schema subtree [node].
List<String> _catalogDefRefsIn(Object? node) {
  if (node is Map) {
    return <String>[
      if (node[kCatalogDefRef] is String) node[kCatalogDefRef]! as String,
      for (final Object? value in node.values) ..._catalogDefRefsIn(value),
    ];
  }
  if (node is List) {
    return <String>[
      for (final Object? item in node) ..._catalogDefRefsIn(item),
    ];
  }
  return const <String>[];
}

/// The `properties` map of the generated `Button` component spec.
Map<String, Object?> _buttonProperties() =>
    _asMap(ButtonComponent.spec.schemaMap['properties'], 'the Button schema');

/// The `command` prop's schema, which Step 3 must publish.
Map<String, Object?> _commandSchema() {
  final Map<String, Object?> properties = _buttonProperties();
  expect(
    properties,
    contains('command'),
    reason:
        'ButtonProps must declare the whitelisted `command` demo prop and the '
        'regenerated spec must publish it',
  );
  return _asMap(properties['command'], 'the command prop schema');
}

/// The `$defs` name the `command` prop's `catalogDefRef` points at.
String _commandDefName() {
  final Object? marker = _commandSchema()[kCatalogDefRef];
  expect(
    marker,
    isA<String>(),
    reason:
        'the command prop must be published as a `$kCatalogDefRef` marker, '
        'was ${_commandSchema()}',
  );
  final String ref = marker! as String;
  expect(
    ref,
    startsWith(kDefsPrefix),
    reason: 'the command prop must point into the catalog \$defs, was "$ref"',
  );
  final String defName = ref.substring(kDefsPrefix.length);
  expect(defName, isNotEmpty, reason: '"$ref" names no definition');
  expect(
    defName,
    isNot(contains('/')),
    reason: '"$ref" is not a single top-level \$defs name',
  );
  return defName;
}

/// The composed table catalog, through the generated composition entry point.
CatalogImplementation _tableCatalog() => tableCatalogFrom(
  tableCatalogDefinition,
  a2uiTableCatalogComponents,
  a2uiTableCatalogFunctions,
);

void main() {
  test(
    'the Button command prop is published as a catalog \$defs reference, not '
    'an inline union',
    () {
      final Map<String, Object?> command = _commandSchema();

      // The marker: a pointer into this catalog's own $defs.
      expect(
        command[kCatalogDefRef],
        isA<String>(),
        reason: 'a @call-whitelisted prop publishes a $kCatalogDefRef marker: '
            '$command',
      );
      expect(
        command[kCatalogDefRef]! as String,
        startsWith(kDefsPrefix),
      );

      // And NOT the un-whitelisted shape: no literal/binding/call union, no
      // common_types.json DynamicValue reference, not even nested.
      expect(
        _inlineUnionKeysIn(command),
        isEmpty,
        reason: 'the command prop must not carry the inline Dynamic* union '
            '(${kInlineUnionKeys.join(', ')}): $command',
      );

      // The demo prop is optional: it stays out of the required list.
      final Object? requiredValue = ButtonComponent.spec.schemaMap['required'];
      expect(
        requiredValue,
        isA<List<Object?>>(),
        reason: 'the Button schema must carry its required list',
      );
      expect(
        requiredValue! as List<Object?>,
        isNot(contains('command')),
        reason: 'command is an optional prop',
      );
    },
  );

  test(
    'the catalog defines the command ref as an alert-only @call whitelist',
    () {
      final String defName = _commandDefName();
      final CatalogImplementation catalog = _tableCatalog();

      expect(
        catalog.definitions,
        contains(defName),
        reason: 'the command prop points at "$kDefsPrefix$defName" but the '
            'composed catalog carries no such definition: '
            '${catalog.definitions.keys.toList()}',
      );
      final Map<String, Object?> definition = _asMap(
        catalog.definitions[defName],
        'the $defName definition',
      );

      // The whitelist is a oneOf over the allowed @call shapes, and here only
      // one call is whitelisted.
      final Object? oneOfValue = definition['oneOf'];
      expect(
        oneOfValue,
        isA<List<Object?>>(),
        reason: 'the whitelist definition must be a oneOf: $definition',
      );
      final List<Object?> oneOf = oneOfValue! as List<Object?>;
      expect(
        oneOf,
        hasLength(1),
        reason: 'exactly the alert call is whitelisted',
      );

      final Map<String, Object?> entry = _asMap(oneOf.first, 'the oneOf entry');
      expect(entry['type'], 'object', reason: 'a @call value is an object');

      final Map<String, Object?> entryProperties = _asMap(
        entry['properties'],
        'the whitelist entry\'s properties',
      );

      // The entry pins the function name as a const, and it is the catalog's
      // own `alert` function the annotation named.
      final Map<String, Object?> callSchema = _asMap(
        entryProperties['@call'],
        'the whitelist entry\'s @call schema',
      );
      expect(callSchema['const'], AlertFunction.spec.name);
      expect(callSchema['const'], 'alert');

      // `CallContract.callOnly`: the @call name is required and the shape is
      // closed — no literal, no binding, no extra keys.
      expect(
        entry['required']! as List<Object?>,
        contains('@call'),
        reason: 'a whitelisted call must name its function',
      );
      expect(
        entry['additionalProperties'],
        isFalse,
        reason: 'CallContract.callOnly closes the call shape',
      );

      // The entry carries the alert function's own argument contract, so the
      // whitelist says which function AND what it takes.
      expect(
        entryProperties,
        contains('args'),
        reason: 'the whitelisted call must carry alert\'s args schema',
      );
      final Map<String, Object?> args = _asMap(
        entryProperties['args'],
        'the whitelisted call\'s args schema',
      );
      expect(
        _asMap(args['properties'], 'the alert args properties'),
        contains('text'),
        reason: 'alert\'s single argument is `text`',
      );
    },
  );

  test(
    'every catalog \$defs pointer the Button spec publishes resolves in the '
    'catalog',
    () {
      // The generic plumbing guard: `Weight` resolves today, and the command
      // whitelist def must resolve the same way once it is recorded. A
      // `catalogDefRef` a component emits but the composed catalog never
      // defines is a dangling pointer in the agent-facing document.
      final CatalogImplementation catalog = _tableCatalog();
      final List<String> refs = _catalogDefRefsIn(
        ButtonComponent.spec.schemaMap,
      );

      expect(
        refs,
        isNotEmpty,
        reason: 'the Button spec always references at least the Weight def',
      );
      for (final String ref in refs) {
        expect(
          ref,
          startsWith(kDefsPrefix),
          reason: '"$ref" is not a catalog-local pointer',
        );
        expect(
          catalog.definitions,
          contains(ref.substring(kDefsPrefix.length)),
          reason:
              'the Button spec publishes "$ref" but the composed catalog '
              'defines none: ${catalog.definitions.keys.toList()}. A \$defs '
              'entry a component records must reach the generated '
              'tableCatalogFrom definitions map.',
        );
      }
    },
  );

  test(
    'the Button contract still requires label and keeps its onPress action',
    () {
      // The `command` prop is additive: everything the Button published before
      // Step 3 is still there, unchanged.
      final Map<String, Object?> properties = _buttonProperties();
      expect(properties, contains('component'));
      expect(properties, contains('label'));
      expect(properties, contains('onPress'));
      expect(properties, contains('weight'));

      expect(
        ButtonComponent.spec.schemaMap['required']! as List<Object?>,
        containsAll(<String>['component', 'label']),
      );

      final Map<String, Object?> label = _asMap(
        properties['label'],
        'the label prop schema',
      );
      expect(
        label['commonTypesRef'],
        r'common_types.json#/$defs/DynamicString',
        reason: 'label stays the published DynamicString union',
      );

      final Map<String, Object?> onPress = _asMap(
        properties['onPress'],
        'the onPress prop schema',
      );
      expect(
        onPress['commonTypesRef'],
        r'common_types.json#/$defs/Action',
        reason: 'onPress stays the published Action union',
      );

      expect(
        _asMap(properties['weight'], 'the weight prop schema'),
        containsPair(kCatalogDefRef, r'#/$defs/Weight'),
      );
    },
  );
}
