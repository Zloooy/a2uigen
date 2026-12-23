import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:example/alert_function.dart';
import 'package:example/table_catalog.dart';
import 'package:example/ui/button_component.dart';

const String kCatalogDefRef = 'catalogDefRef';

const String kDefsPrefix = r'#/$defs/';

const Set<String> kInlineUnionKeys = <String>{
  'oneOf',
  'anyOf',
  'commonTypesRef',
};

Map<String, Object?> _asMap(Object? value, String what) {
  expect(value, isMap, reason: '$what must be a JSON object, was $value');
  return (value! as Map).cast<String, Object?>();
}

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

Map<String, Object?> _buttonProperties() =>
    _asMap(ButtonComponent.spec.schemaMap['properties'], 'the Button schema');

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

      expect(
        command[kCatalogDefRef],
        isA<String>(),
        reason:
            'a @call-whitelisted prop publishes a $kCatalogDefRef marker: '
            '$command',
      );
      expect(command[kCatalogDefRef]! as String, startsWith(kDefsPrefix));

      expect(
        _inlineUnionKeysIn(command),
        isEmpty,
        reason:
            'the command prop must not carry the inline Dynamic* union '
            '(${kInlineUnionKeys.join(', ')}): $command',
      );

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
        reason:
            'the command prop points at "$kDefsPrefix$defName" but the '
            'composed catalog carries no such definition: '
            '${catalog.definitions.keys.toList()}',
      );
      final Map<String, Object?> definition = _asMap(
        catalog.definitions[defName],
        'the $defName definition',
      );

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

      final Map<String, Object?> callSchema = _asMap(
        entryProperties['@call'],
        'the whitelist entry\'s @call schema',
      );
      expect(callSchema['const'], AlertFunction.spec.name);
      expect(callSchema['const'], 'alert');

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

  test('every catalog \$defs pointer the Button spec publishes resolves in the '
      'catalog', () {
    final CatalogImplementation catalog = _tableCatalog();
    final List<String> refs = _catalogDefRefsIn(ButtonComponent.spec.schemaMap);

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
  });

  test(
    'the Button contract still requires label and keeps its onPress action',
    () {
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
