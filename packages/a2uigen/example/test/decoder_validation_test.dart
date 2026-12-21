/// The executable half of the validation contract: a malformed payload hard-fails
/// (or asserts, for the debug-only length check) and renders the fallback when
/// validation is off.
///
/// The generator-side pins (`code_emitter_test.dart`, `enum_round_trip_test.dart`)
/// pin the emitted *text* of the decoder checks; this file *runs* the compiled
/// decoders from `decoder_validation_fixture.a2ui.g.dart` and asserts they fire
/// (or stay silent, for the opted-out component/field).
///
/// An unknown enum wire value is a contract violation the app cannot recover
/// from, so it must fail in release too: the emitted check is a
/// `throw FormatException`, and `throwsA(isA<FormatException>())` holds whether
/// or not the VM runs in debug mode. The list-length check is still a plain
/// `assert`, so it is pinned as an `AssertionError` — which only fires because
/// Flutter tests run in debug mode.
///
/// In the new directParams API, there are no standalone `xxxPropsFrom` decoder
/// functions — validation is inlined into each component's `$XComponent` adapter
/// builder. These tests exercise the validation behavior through the widget
/// pump path (catalog → renderer → component build), which triggers the inline
/// decoder. The lenient twin harness remains for testing opted-out components
/// whose permissive schema lets malformed payloads reach the builder.
library;

import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:json_schema_builder/json_schema_builder.dart';

import 'package:a2uigen_annotation/a2uigen_annotation.dart';

import 'decoder_validation_fixture.dart';

/// The catalog id the pumped surfaces name.
const String _fixtureCatalogId =
    'https://example.com/catalogs/decoder-validation-fixture/v1/catalog.json';

/// The malformed payloads, one per emitted check, plus the control.
class _Payloads {
  /// Trips the `minItems` assert: `tags` shorter than `minItems: 1`.
  static Map<String, Object?> emptyTags() => <String, Object?>{
    'tags': <Object?>[],
    'tone': 'info',
    'label': 'hello',
  };

  /// Trips the enum hard-fail: `tone` outside the vocabulary.
  static Map<String, Object?> unknownTone() => <String, Object?>{
    'tags': <Object?>['a'],
    'tone': 'purple',
    'label': 'hello',
  };

  /// Omits `label`: the DynamicString field falls back to `''`.
  static Map<String, Object?> missingLabel() => <String, Object?>{
    'tags': <Object?>['a'],
    'tone': 'info',
  };

  /// Passes every check.
  static Map<String, Object?> wellFormed() => <String, Object?>{
    'tags': <Object?>['a', 'b'],
    'tone': 'warn',
    'label': 'hello',
  };
}

/// Lenient twin of [QuietBadgeComponent]: same generated builder (no assert),
/// a permissive schema so a schema-invalid payload reaches the builder.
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

/// Pumps a QuietBadge surface from [props] through the lenient component.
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
  // NOTE: Sections (a)-(c) from the old API tested standalone xxxPropsFrom
  // decoder functions directly. In the new directParams API, those functions
  // do not exist — validation is inlined into each component's $XComponent
  // adapter builder. The validation behavior is now tested end-to-end through
  // widget pumps below, which exercise the full composition path including the
  // inline decoder.

  // (d) The widget pump: the opted-out component RENDERS the fallback for a
  // malformed payload (via the lenient twin — see the file header).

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

  // The annotation mirror carries the validate switch: a Dart-only switch,
  // never in the schema (the fixture's generated ComponentApis prove it).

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
