library;

import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:json_schema_builder/json_schema_builder.dart';

import 'package:a2uigen_annotation/a2uigen_annotation.dart';

import 'decoder_validation_fixture.dart';

const String _fixtureCatalogId =
    'https://example.com/catalogs/decoder-validation-fixture/v1/catalog.json';

class _Payloads {
  static Map<String, Object?> emptyTags() => <String, Object?>{
    'tags': <Object?>[],
    'tone': 'info',
    'label': 'hello',
  };

  static Map<String, Object?> unknownTone() => <String, Object?>{
    'tags': <Object?>['a'],
    'tone': 'purple',
    'label': 'hello',
  };

  static Map<String, Object?> missingLabel() => <String, Object?>{
    'tags': <Object?>['a'],
    'tone': 'info',
  };

  static Map<String, Object?> wellFormed() => <String, Object?>{
    'tags': <Object?>['a', 'b'],
    'tone': 'warn',
    'label': 'hello',
  };
}

final ComponentImplementation _lenientQuietBadgeComponent =
    ComponentImplementation(
      name: QuietBadgeComponent().name,
      schema: Schema.fromMap(<String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'component': <String, Object?>{'const': 'QuietBadge'},
        },
        'required': <Object?>['component'],
      }),
      allowedChildren: <String>[],
      builder: QuietBadgeComponent().builder,
    );

final CatalogImplementation _fixtureCatalog = CatalogImplementation(
  id: _fixtureCatalogId,
  components: <ComponentImplementation>[_lenientQuietBadgeComponent],
  protocolVersion: A2uiProtocolVersion.v1_0,
);

Future<void> _pumpQuietBadge(
  WidgetTester tester,
  Map<String, Object?> props,
) async {
  final MessageProcessor<ComponentImplementation> processor =
      MessageProcessor<ComponentImplementation>(
        catalogs: <CatalogImplementation>[_fixtureCatalog],
        defaultVersion: A2uiProtocolVersion.v1_0,
      );
  addTearDown(processor.dispose);

  processor.processMessages(<String, Object?>{
    'version': '1.0',
    'createSurface': <String, Object?>{
      'surfaceId': 'badge',
      'catalogId': _fixtureCatalogId,
      'components': <Object?>[
        <String, Object?>{'id': 'root', 'component': 'QuietBadge', ...props},
      ],
    },
  });

  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: A2uiSurface(surface: processor.model.getSurface('badge')!),
      ),
    ),
  );
}

void main() {
  group('the opted-out QuietBadge renders the fallback for a malformed '
      'payload', () {
    testWidgets('empty tags renders the no-tags fallback', (
      WidgetTester tester,
    ) async {
      await _pumpQuietBadge(tester, _Payloads.emptyTags());
      expect(find.text('Badge has no tags.'), findsOneWidget);
      expect(find.text('Badge: hello'), findsOneWidget);
    });

    testWidgets('an unknown tone renders no tone line', (
      WidgetTester tester,
    ) async {
      await _pumpQuietBadge(tester, _Payloads.unknownTone());
      expect(find.textContaining('tone:'), findsNothing);
      expect(find.text('tag: a'), findsOneWidget);
      expect(find.text('Badge: hello'), findsOneWidget);
    });

    testWidgets('a missing label renders the (none) fallback', (
      WidgetTester tester,
    ) async {
      await _pumpQuietBadge(tester, _Payloads.missingLabel());
      expect(find.text('Badge: (none)'), findsOneWidget);
      expect(find.text('tag: a'), findsOneWidget);
      expect(find.text('tone: info'), findsOneWidget);
    });

    testWidgets('the well-formed payload renders normally', (
      WidgetTester tester,
    ) async {
      await _pumpQuietBadge(tester, _Payloads.wellFormed());
      expect(find.text('tag: a'), findsOneWidget);
      expect(find.text('tag: b'), findsOneWidget);
      expect(find.text('tone: warn'), findsOneWidget);
      expect(find.text('Badge: hello'), findsOneWidget);
    });
  });

  group('the annotation mirror exposes validate', () {
    test('A2uiGenComponent.validate is a nullable bool tri-state', () {
      const A2uiGenComponent validating = A2uiGenComponent('X');
      const A2uiGenComponent quiet = A2uiGenComponent('X', validate: false);
      expect(validating.validate, isNull, reason: 'null means enabled');
      expect(quiet.validate, isFalse);
    });

    test('A2uiGenProp.validate is a nullable bool tri-state', () {
      const A2uiGenProp validating = A2uiGenProp();
      const A2uiGenProp quiet = A2uiGenProp(validate: false);
      expect(
        validating.validate,
        isNull,
        reason: 'null inherits the component',
      );
      expect(quiet.validate, isFalse);
    });

    test('validate never reaches the generated schema maps', () {
      for (final ComponentApi api in <ComponentApi>[
        badgeComponentApi,
        quietBadgeComponentApi,
        loudBadgeComponentApi,
      ]) {
        expect(
          api.schema.value.toString(),
          isNot(contains('validate')),
          reason:
              '${api.name}: the Dart-only switch stays out of the '
              'agent-facing contract',
        );
      }
    });
  });
}
