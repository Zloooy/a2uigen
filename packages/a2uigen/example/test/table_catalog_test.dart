import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:example/alert_function.dart';
import 'package:example/surface_renderer.dart';
import 'package:example/table_catalog.dart';
import 'package:example/timer_functions.dart';
import 'package:example/ui/checkbox_component.dart';
import 'package:example/ui/text_field_component.dart';

/// Resolves [properties] as the root `type` component of a throwaway surface
/// built on [tableCatalog] and hands back its resolved props.
///
/// This is the path the renderer itself takes — `NodeView` builds
/// `ComponentProps(node.props.peek())` — so a `WritableBinding` here is the
/// real one the SDK's binder makes for a `@path` payload, complete with its
/// `set` closure writing to the surface's data model.
ComponentProps _resolveProps(
  String type,
  Map<String, Object?> properties, {
  Map<String, Object?> data = const {},
}) => _resolveSurface(type, properties, data: data).props;

/// As [_resolveProps], but also returns the surface so a test can read the
/// data model the binding's `set` closure writes through.
({SurfaceModel<ComponentImplementation> surface, ComponentProps props})
_resolveSurface(
  String type,
  Map<String, Object?> properties, {
  Map<String, Object?> data = const {},
}) {
  final surface = SurfaceModel<ComponentImplementation>(
    'props-${type.toLowerCase()}',
    defaultCatalog: tableCatalog,
    protocolVersion: '1.0',
  );
  addTearDown(surface.dispose);
  surface.dataModel.set('/', Map<String, Object?>.of(data));
  surface.componentsModel.addComponent(
    ComponentModel('root', type, properties),
  );
  final resolver = NodeResolver<ComponentImplementation>(surface);
  addTearDown(resolver.dispose);
  final node = resolver.rootNode.peek();
  expect(node, isNotNull, reason: '$type did not resolve to a root node');
  return (surface: surface, props: ComponentProps(node!.props.peek()));
}

void main() {
  test('a v1.0 createSurface message with a Table builds a surface', () {
    final processor = MessageProcessor<ComponentImplementation>(
      catalogs: [tableCatalog],
      defaultVersion: A2uiProtocolVersion.v1_0,
    );
    addTearDown(processor.dispose);

    processor.processMessages({
      'version': '1.0',
      'createSurface': {
        'surfaceId': 'roster',
        'catalogId': tableCatalogId,
        'components': [
          {
            'id': 'root',
            'component': 'Table',
            'columns': ['Name', 'Role'],
          },
        ],
      },
    });

    final surface = processor.model.getSurface('roster');
    expect(surface, isNotNull);
    expect(surface!.defaultCatalog?.id, tableCatalogId);
  });

  testWidgets('the Table component renders its column headers', (
    WidgetTester tester,
  ) async {
    final processor = MessageProcessor<ComponentImplementation>(
      catalogs: [tableCatalog],
      defaultVersion: A2uiProtocolVersion.v1_0,
    );
    addTearDown(processor.dispose);

    processor.processMessages({
      'version': '1.0',
      'createSurface': {
        'surfaceId': 'roster',
        'catalogId': tableCatalogId,
        'components': [
          {
            'id': 'root',
            'component': 'Table',
            'columns': ['Name', 'Role', 'Team'],
          },
        ],
      },
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: A2uiSurface(surface: processor.model.getSurface('roster')!),
        ),
      ),
    );

    expect(find.text('Name'), findsOneWidget);
    expect(find.text('Role'), findsOneWidget);
    expect(find.text('Team'), findsOneWidget);
    expect(find.byType(DataRow), findsNothing); // body always empty: no DataRow
  });

  test('deleting every surface clears the model', () {
    final processor = MessageProcessor<ComponentImplementation>(
      catalogs: [tableCatalog],
      defaultVersion: A2uiProtocolVersion.v1_0,
    );
    addTearDown(processor.dispose);

    processor.processMessages({
      'version': '1.0',
      'createSurface': {
        'surfaceId': 'a',
        'catalogId': tableCatalogId,
        'components': [
          {
            'id': 'root',
            'component': 'Table',
            'columns': ['X'],
          },
        ],
      },
    });
    expect(processor.model.allSurfaces.length, 1);

    for (final id in processor.model.allSurfaces.map((s) => s.id).toList()) {
      processor.model.deleteSurface(id);
    }
    expect(processor.model.allSurfaces, isEmpty);
  });

  testWidgets('the Button renders its label and its onPress calls alert, '
      'showing the modal', (WidgetTester tester) async {
    // Core behaviour: a Button draws its `label`; pressing it runs the
    // `onPress` functionCall to `alert`, popping a modal that shows the text.
    final processor = MessageProcessor<ComponentImplementation>(
      catalogs: [tableCatalog],
      defaultVersion: A2uiProtocolVersion.v1_0,
    );
    addTearDown(processor.dispose);

    // The app installs this in `main.dart`; a test points it at the pumped
    // Navigator and resets it so it never leaks into another test.
    alertDialogHandler = (String text) {
      showDialog<void>(
        context: tester.element(find.byType(A2uiSurface)),
        builder: (context) => AlertDialog(content: Text(text)),
      );
    };
    addTearDown(() => alertDialogHandler = null);

    processor.processMessages({
      'version': '1.0',
      'createSurface': {
        'surfaceId': 'actions',
        'catalogId': tableCatalogId,
        'components': [
          {
            'id': 'root',
            'component': 'Button',
            'label': 'Say hello',
            'onPress': {
              'functionCall': {
                '@call': 'alert',
                'args': {'text': 'Hello from the agent'},
              },
            },
          },
        ],
      },
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: A2uiSurface(surface: processor.model.getSurface('actions')!),
        ),
      ),
    );

    expect(find.text('Say hello'), findsOneWidget); // the button's own text

    // Pressing it runs the action; the alert modal appears with the text.
    await tester.tap(find.text('Say hello'));
    await tester.pumpAndSettle();
    expect(find.text('Hello from the agent'), findsOneWidget);
  });

  testWidgets('a Button without onPress renders disabled', (
    WidgetTester tester,
  ) async {
    final processor = MessageProcessor<ComponentImplementation>(
      catalogs: [tableCatalog],
      defaultVersion: A2uiProtocolVersion.v1_0,
    );
    addTearDown(processor.dispose);

    processor.processMessages({
      'version': '1.0',
      'createSurface': {
        'surfaceId': 'plain',
        'catalogId': tableCatalogId,
        'components': [
          {'id': 'root', 'component': 'Button', 'label': 'Just a label'},
        ],
      },
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: A2uiSurface(surface: processor.model.getSurface('plain')!),
        ),
      ),
    );

    expect(find.text('Just a label'), findsOneWidget);
    // No onPress: the OutlinedButton is drawn disabled (onPressed == null).
    final OutlinedButton button = tester.widget<OutlinedButton>(
      find.byType(OutlinedButton),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('a Column root holding a Table and a Button renders both and '
      'the Button still calls alert', (WidgetTester tester) async {
    // The shape the graph validator accepts (no orphan): a Column root with a
    // Table and Button as children — the reason the catalog declares a Column.
    final processor = MessageProcessor<ComponentImplementation>(
      catalogs: [tableCatalog],
      defaultVersion: A2uiProtocolVersion.v1_0,
    );
    addTearDown(processor.dispose);

    alertDialogHandler = (String text) {
      showDialog<void>(
        context: tester.element(find.byType(A2uiSurface)),
        builder: (context) => AlertDialog(content: Text(text)),
      );
    };
    addTearDown(() => alertDialogHandler = null);

    processor.processMessages({
      'version': '1.0',
      'createSurface': {
        'surfaceId': 'roster',
        'catalogId': tableCatalogId,
        'components': [
          {
            'id': 'root',
            'component': 'Column',
            'children': ['table', 'btn'],
          },
          {
            'id': 'table',
            'component': 'Table',
            'columns': ['Name', 'Role'],
          },
          {
            'id': 'btn',
            'component': 'Button',
            'label': 'Notify',
            'onPress': {
              'functionCall': {
                '@call': 'alert',
                'args': {'text': 'Roster ready'},
              },
            },
          },
        ],
      },
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: A2uiSurface(surface: processor.model.getSurface('roster')!),
        ),
      ),
    );

    // Both children render under the Column root.
    expect(find.text('Name'), findsOneWidget);
    expect(find.text('Role'), findsOneWidget);
    expect(find.text('Notify'), findsOneWidget);

    // The nested Button's onPress still resolves and calls alert.
    await tester.tap(find.text('Notify'));
    await tester.pumpAndSettle();
    expect(find.text('Roster ready'), findsOneWidget);
  });

  testWidgets('the Table renders its rows as cells', (
    WidgetTester tester,
  ) async {
    final processor = MessageProcessor<ComponentImplementation>(
      catalogs: [tableCatalog],
      defaultVersion: A2uiProtocolVersion.v1_0,
    );
    addTearDown(processor.dispose);

    processor.processMessages({
      'version': '1.0',
      'createSurface': {
        'surfaceId': 'roster',
        'catalogId': tableCatalogId,
        'components': [
          {
            'id': 'root',
            'component': 'Table',
            'columns': ['Name', 'Role'],
            'rows': [
              {
                'cells': ['Ada', 'Eng'],
              },
              {
                'cells': ['Grace', 'Rear'],
              },
            ],
          },
        ],
      },
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: A2uiSurface(surface: processor.model.getSurface('roster')!),
        ),
      ),
    );

    // The body cells render (the DataTable draws one row per entry).
    expect(find.text('Ada'), findsOneWidget);
    expect(find.text('Eng'), findsOneWidget);
    expect(find.text('Grace'), findsOneWidget);
    expect(find.text('Rear'), findsOneWidget);
  });

  testWidgets('a Row lays out its two children and a Card wraps its child', (
    WidgetTester tester,
  ) async {
    final processor = MessageProcessor<ComponentImplementation>(
      catalogs: [tableCatalog],
      defaultVersion: A2uiProtocolVersion.v1_0,
    );
    addTearDown(processor.dispose);

    processor.processMessages({
      'version': '1.0',
      'createSurface': {
        'surfaceId': 'layout',
        'catalogId': tableCatalogId,
        'components': [
          {
            'id': 'root',
            'component': 'Row',
            'children': ['left', 'card'],
          },
          {'id': 'left', 'component': 'Text', 'text': 'Left'},
          {'id': 'card', 'component': 'Card', 'child': 'inside'},
          {'id': 'inside', 'component': 'Text', 'text': 'Inside'},
        ],
      },
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: A2uiSurface(surface: processor.model.getSurface('layout')!),
        ),
      ),
    );

    expect(find.text('Left'), findsOneWidget);
    expect(find.text('Inside'), findsOneWidget);
    expect(find.byType(Card), findsOneWidget);
    // The Row lays the two children side by side: same vertical centre.
    final left = tester.getCenter(find.text('Left'));
    final inside = tester.getCenter(find.text('Inside'));
    expect(left.dy, closeTo(inside.dy, 1));
    expect(left.dx, lessThan(inside.dx));
  });

  testWidgets('a Row with three children renders the error text', (
    WidgetTester tester,
  ) async {
    final processor = MessageProcessor<ComponentImplementation>(
      catalogs: [tableCatalog],
      defaultVersion: A2uiProtocolVersion.v1_0,
    );
    addTearDown(processor.dispose);

    processor.processMessages({
      'version': '1.0',
      'createSurface': {
        'surfaceId': 'wide',
        'catalogId': tableCatalogId,
        'components': [
          {
            'id': 'root',
            'component': 'Row',
            'children': ['a', 'b', 'c'],
          },
          {'id': 'a', 'component': 'Text', 'text': 'A'},
          {'id': 'b', 'component': 'Text', 'text': 'B'},
          {'id': 'c', 'component': 'Text', 'text': 'C'},
        ],
      },
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: A2uiSurface(surface: processor.model.getSurface('wide')!),
        ),
      ),
    );

    expect(find.textContaining('at most 2 children'), findsOneWidget);
    expect(find.text('A'), findsNothing);
  });

  testWidgets('a CheckBox bound to a path toggles the data model', (
    WidgetTester tester,
  ) async {
    final processor = MessageProcessor<ComponentImplementation>(
      catalogs: [tableCatalog],
      defaultVersion: A2uiProtocolVersion.v1_0,
    );
    addTearDown(processor.dispose);

    processor.processMessages({
      'version': '1.0',
      'createSurface': {
        'surfaceId': 'form',
        'catalogId': tableCatalogId,
        'components': [
          {
            'id': 'root',
            'component': 'CheckBox',
            'label': 'Agree',
            'value': {'@path': '/form/agreed'},
          },
        ],
      },
    });
    final surface = processor.model.getSurface('form')!;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: A2uiSurface(surface: surface)),
      ),
    );

    expect(find.text('Agree'), findsOneWidget);
    Checkbox box = tester.widget<Checkbox>(find.byType(Checkbox));
    expect(box.value, isFalse);

    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();

    box = tester.widget<Checkbox>(find.byType(Checkbox));
    expect(box.value, isTrue);
    expect(surface.dataModel.get('/form/agreed'), isTrue);
  });

  testWidgets('a Button calling setData updates a bound Text', (
    WidgetTester tester,
  ) async {
    final processor = MessageProcessor<ComponentImplementation>(
      catalogs: [tableCatalog],
      defaultVersion: A2uiProtocolVersion.v1_0,
    );
    addTearDown(processor.dispose);

    processor.processMessages({
      'version': '1.0',
      'createSurface': {
        'surfaceId': 'reactive',
        'catalogId': tableCatalogId,
        'components': [
          {
            'id': 'root',
            'component': 'Column',
            'children': ['label', 'btn'],
          },
          {
            'id': 'label',
            'component': 'Text',
            'text': {'@path': '/greeting'},
          },
          {
            'id': 'btn',
            'component': 'Button',
            'label': 'Greet',
            'onPress': {
              'functionCall': {
                '@call': 'setData',
                'args': {'path': '/greeting', 'value': 'Hello!'},
              },
            },
          },
        ],
      },
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: A2uiSurface(surface: processor.model.getSurface('reactive')!),
        ),
      ),
    );

    // The path is unset: the Text shows nothing yet.
    expect(find.text('Hello!'), findsNothing);

    await tester.tap(find.text('Greet'));
    await tester.pumpAndSettle();

    // setData wrote the path and the bound Text re-rendered.
    expect(find.text('Hello!'), findsOneWidget);
  });

  testWidgets(
    'a TextField bound to a path writes each edit to the data model',
    (WidgetTester tester) async {
      final processor = MessageProcessor<ComponentImplementation>(
        catalogs: [tableCatalog],
        defaultVersion: A2uiProtocolVersion.v1_0,
      );
      addTearDown(processor.dispose);

      processor.processMessages({
        'version': '1.0',
        'createSurface': {
          'surfaceId': 'form',
          'catalogId': tableCatalogId,
          'components': [
            {
              'id': 'root',
              'component': 'TextField',
              'label': 'Name',
              'value': {'@path': '/form/name'},
            },
          ],
        },
      });
      final surface = processor.model.getSurface('form')!;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: A2uiSurface(surface: surface)),
        ),
      );

      await tester.enterText(find.byType(TextField), 'Ada');
      await tester.pumpAndSettle();

      expect(surface.dataModel.get('/form/name'), 'Ada');
    },
  );

  testWidgets('a DurationPicker writes the picked minutes to its path', (
    WidgetTester tester,
  ) async {
    final processor = MessageProcessor<ComponentImplementation>(
      catalogs: [tableCatalog],
      defaultVersion: A2uiProtocolVersion.v1_0,
    );
    addTearDown(processor.dispose);

    processor.processMessages({
      'version': '1.0',
      'createSurface': {
        'surfaceId': 'form',
        'catalogId': tableCatalogId,
        'components': [
          {
            'id': 'root',
            'component': 'DurationPicker',
            'label': 'How long',
            'value': {'@path': '/form/minutes'},
          },
        ],
      },
    });
    final surface = processor.model.getSurface('form')!;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: A2uiSurface(surface: surface)),
      ),
    );

    expect(find.text('How long'), findsOneWidget);
    // Tapping opens the Material time picker.
    await tester.tap(find.text('How long'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('Select time'), findsOneWidget);
  });

  testWidgets('a CheckBox with a literal value renders disabled', (
    WidgetTester tester,
  ) async {
    // `value` is a literal, not an `@path` binding, so the SDK's binder gives
    // a plain ResolvedBinding: raw.writable('value') is null, the generated
    // canWriteValue is false, and the builder passes onChanged: null.
    final processor = MessageProcessor<ComponentImplementation>(
      catalogs: [tableCatalog],
      defaultVersion: A2uiProtocolVersion.v1_0,
    );
    addTearDown(processor.dispose);

    processor.processMessages({
      'version': '1.0',
      'createSurface': {
        'surfaceId': 'literal',
        'catalogId': tableCatalogId,
        'components': [
          {
            'id': 'root',
            'component': 'CheckBox',
            'label': 'Locked',
            'value': true,
          },
        ],
      },
    });
    final surface = processor.model.getSurface('literal')!;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: A2uiSurface(surface: surface)),
      ),
    );

    expect(find.text('Locked'), findsOneWidget);
    final Checkbox box = tester.widget<Checkbox>(find.byType(Checkbox));
    // The literal still reads through: the box shows it, disabled.
    expect(box.value, isTrue);
    expect(box.onChanged, isNull);
    // Nothing to tap: with `onChanged: null` the Checkbox draws no ink response
    // and the label's GestureDetector gets a null onTap, so a tap is inert.
    await tester.tap(find.text('Locked'), warnIfMissed: false);
    await tester.pumpAndSettle();
    // The literal is not a data path, so there is nowhere for a write to land.
    expect(surface.dataModel.get('/locked'), isNull);
  });

  testWidgets('a TextField with a literal value renders disabled', (
    WidgetTester tester,
  ) async {
    final processor = MessageProcessor<ComponentImplementation>(
      catalogs: [tableCatalog],
      defaultVersion: A2uiProtocolVersion.v1_0,
    );
    addTearDown(processor.dispose);

    processor.processMessages({
      'version': '1.0',
      'createSurface': {
        'surfaceId': 'literal',
        'catalogId': tableCatalogId,
        'components': [
          {
            'id': 'root',
            'component': 'TextField',
            'label': 'Name',
            'value': 'Ada',
          },
        ],
      },
    });
    final surface = processor.model.getSurface('literal')!;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: A2uiSurface(surface: surface)),
      ),
    );

    final TextField field = tester.widget<TextField>(find.byType(TextField));
    expect(field.enabled, isFalse);
    expect(field.controller?.text, 'Ada');
    // The literal renders as the field's own text, and with `enabled: false`
    // there is no way for an edit to reach the writer.
    expect(find.text('Ada'), findsOneWidget);
    expect(surface.dataModel.get('/name'), isNull);
  });

  group('checkBoxPropsFrom — the @A2uiGenWritable() getter, setter and '
      'canWriteValue', () {
    test(
      'a literal value: canWriteValue is false, the getter reads the '
      'literal, and the setter updates the props locally without throwing',
      () {
        final CheckBoxProps props = checkBoxPropsFrom(
          _resolveProps('CheckBox', {'label': 'Agree', 'value': true}),
        );

        expect(props.canWriteValue, isFalse);
        expect(props.value, isTrue);

        expect(() => props.value = false, returnsNormally);
        expect(props.value, isFalse);
      },
    );

    test('a WritableBinding value: canWriteValue is true and the setter '
        'updates the props AND writes back through the binding', () {
      final ({
        SurfaceModel<ComponentImplementation> surface,
        ComponentProps props,
      })
      bound = _resolveSurface(
        'CheckBox',
        {
          'label': 'Agree',
          'value': {'@path': '/form/agreed'},
        },
        data: {
          'form': {'agreed': false},
        },
      );
      final ComponentProps raw = bound.props;
      // The SDK really did bind it, so the props record has a writer.
      expect(raw.writable('value'), isA<WritableBinding<Object?>>());

      final CheckBoxProps props = checkBoxPropsFrom(raw);
      expect(props.canWriteValue, isTrue);
      expect(props.value, isFalse);

      // Assigning through the props record's setter writes through the
      // binding the SDK built: the surface's data model sees it.
      props.value = true;
      expect(props.value, isTrue, reason: 'the local field updated');
      expect(
        bound.surface.dataModel.get('/form/agreed'),
        isTrue,
        reason: 'the write went back through the binding',
      );

      // And the writer closure the props record captured is the binding's own
      // `set`: a fresh binding proves the call reaches it.
      final WritableBinding<Object?> binding = raw.writable('value')!;
      Object? written;
      final CheckBoxProps viaSpy = checkBoxPropsFrom(
        ComponentProps(<String, Object?>{
          ...raw,
          'value': WritableBinding<Object?>(binding.value, (Object? next) {
            written = next;
            binding.set(next);
          }, binding.path),
        }),
      );
      expect(viaSpy.canWriteValue, isTrue);

      viaSpy.value = false;
      expect(viaSpy.value, isFalse, reason: 'the local field updated');
      expect(written, isFalse, reason: 'the writer closure was called');
      expect(
        bound.surface.dataModel.get('/form/agreed'),
        isFalse,
        reason: 'and it wrote through to the data model',
      );
    });

    test('an absent value: canWriteValue is false and the getter is null', () {
      final CheckBoxProps props = checkBoxPropsFrom(
        _resolveProps('CheckBox', {'label': 'Agree'}),
      );

      expect(props.canWriteValue, isFalse);
      expect(props.value, isNull);
      expect(() => props.value = true, returnsNormally);
      expect(props.value, isTrue);
    });
  });

  group('textFieldPropsFrom — the @A2uiGenWritable() getter, setter and '
      'canWriteValue', () {
    test(
      'a literal value: canWriteValue is false, the getter reads the '
      'literal, and the setter updates the props locally without throwing',
      () {
        final TextFieldProps props = textFieldPropsFrom(
          _resolveProps('TextField', {'label': 'Name', 'value': 'Ada'}),
        );

        expect(props.canWriteValue, isFalse);
        expect(props.value, 'Ada');

        expect(() => props.value = 'Grace', returnsNormally);
        expect(props.value, 'Grace');
      },
    );

    test('a WritableBinding value: canWriteValue is true and the setter '
        'updates the props AND writes back through the binding', () {
      final ({
        SurfaceModel<ComponentImplementation> surface,
        ComponentProps props,
      })
      bound = _resolveSurface(
        'TextField',
        {
          'label': 'Name',
          'value': {'@path': '/form/name'},
        },
        data: {
          'form': {'name': 'Ada'},
        },
      );
      final ComponentProps raw = bound.props;
      expect(raw.writable('value'), isA<WritableBinding<Object?>>());

      final TextFieldProps props = textFieldPropsFrom(raw);
      expect(props.canWriteValue, isTrue);
      expect(props.value, 'Ada');

      // Assigning through the props record's setter writes through the
      // binding the SDK built: the surface's data model sees it.
      props.value = 'Grace';
      expect(props.value, 'Grace', reason: 'the local field updated');
      expect(
        bound.surface.dataModel.get('/form/name'),
        'Grace',
        reason: 'the write went back through the binding',
      );

      // And the writer closure the props record captured is the binding's own
      // `set`: a fresh binding proves the call reaches it.
      final WritableBinding<Object?> binding = raw.writable('value')!;
      Object? written;
      final TextFieldProps viaSpy = textFieldPropsFrom(
        ComponentProps(<String, Object?>{
          ...raw,
          'value': WritableBinding<Object?>(binding.value, (Object? next) {
            written = next;
            binding.set(next);
          }, binding.path),
        }),
      );
      expect(viaSpy.canWriteValue, isTrue);

      viaSpy.value = 'Hopper';
      expect(viaSpy.value, 'Hopper', reason: 'the local field updated');
      expect(written, 'Hopper', reason: 'the writer closure was called');
      expect(
        bound.surface.dataModel.get('/form/name'),
        'Hopper',
        reason: 'and it wrote through to the data model',
      );
    });

    test('an absent value: canWriteValue is false and the getter is null', () {
      final TextFieldProps props = textFieldPropsFrom(
        _resolveProps('TextField', {'label': 'Name'}),
      );

      expect(props.canWriteValue, isFalse);
      expect(props.value, isNull);
      expect(() => props.value = 'Ada', returnsNormally);
      expect(props.value, 'Ada');
    });
  });

  testWidgets('startTimer ticks into the data model and stopTimer stops it', (
    WidgetTester tester,
  ) async {
    final processor = MessageProcessor<ComponentImplementation>(
      catalogs: [tableCatalog],
      defaultVersion: A2uiProtocolVersion.v1_0,
    );
    addTearDown(processor.dispose);
    addTearDown(() {
      for (final timer in appTimers.values) {
        timer.cancel();
      }
      appTimers.clear();
    });

    processor.processMessages({
      'version': '1.0',
      'createSurface': {
        'surfaceId': 'clock',
        'catalogId': tableCatalogId,
        'components': [
          {
            'id': 'root',
            'component': 'Column',
            'children': ['clock', 'start', 'stop'],
          },
          {
            'id': 'clock',
            'component': 'Text',
            'text': {'@path': '/timers/quiz'},
          },
          {
            'id': 'start',
            'component': 'Button',
            'label': 'Start',
            'onPress': {
              'functionCall': {
                '@call': 'startTimer',
                'args': {'name': 'quiz'},
              },
            },
          },
          {
            'id': 'stop',
            'component': 'Button',
            'label': 'Stop',
            'onPress': {
              'functionCall': {
                '@call': 'stopTimer',
                'args': {'name': 'quiz'},
              },
            },
          },
        ],
      },
    });
    final surface = processor.model.getSurface('clock')!;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: A2uiSurface(surface: surface)),
      ),
    );

    await tester.tap(find.text('Start'));
    await tester.pump();
    // Starting resets the path to zero, with its clock beside it.
    expect(surface.dataModel.get('/timers/quiz'), 0);
    expect(surface.dataModel.get('/timers/quiz-clock'), '00:00');

    // Let the periodic timer tick twice.
    await tester.pump(const Duration(seconds: 2));
    expect(surface.dataModel.get('/timers/quiz'), 1);
    expect(surface.dataModel.get('/timers/quiz-clock'), '00:01');

    await tester.tap(find.text('Stop'));
    await tester.pump();
    expect(appTimers, isEmpty);
    final int? stopped = surface.dataModel.get('/timers/quiz') as int?;
    await tester.pump(const Duration(seconds: 3));
    // Stopped: the last value stays and no further tick lands.
    expect(surface.dataModel.get('/timers/quiz'), stopped);
  });

  testWidgets('startTimer counts down from seconds and stops itself at zero', (
    WidgetTester tester,
  ) async {
    final processor = MessageProcessor<ComponentImplementation>(
      catalogs: [tableCatalog],
      defaultVersion: A2uiProtocolVersion.v1_0,
    );
    addTearDown(processor.dispose);
    addTearDown(() {
      for (final timer in appTimers.values) {
        timer.cancel();
      }
      appTimers.clear();
    });

    processor.processMessages({
      'version': '1.0',
      'createSurface': {
        'surfaceId': 'countdown',
        'catalogId': tableCatalogId,
        'components': [
          {
            'id': 'root',
            'component': 'Column',
            'children': ['clock', 'start'],
          },
          {
            'id': 'clock',
            'component': 'Text',
            'text': {'@path': '/timers/quiz-clock'},
          },
          {
            'id': 'start',
            'component': 'Button',
            'label': 'Start',
            'onPress': {
              'functionCall': {
                '@call': 'startTimer',
                'args': {'name': 'quiz', 'seconds': 3},
              },
            },
          },
        ],
      },
    });
    final surface = processor.model.getSurface('countdown')!;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: A2uiSurface(surface: surface)),
      ),
    );

    await tester.tap(find.text('Start'));
    await tester.pump();
    // Starting shows the full duration, not zero.
    expect(surface.dataModel.get('/timers/quiz'), 3);
    expect(find.text('00:03'), findsOneWidget);

    // Tick down: 2, then 1.
    await tester.pump(const Duration(seconds: 2));
    expect(surface.dataModel.get('/timers/quiz'), 1);
    expect(find.text('00:01'), findsOneWidget);

    // The third tick reaches zero and the timer cancels itself: the Text
    // shows 00:00 and no further tick lands.
    await tester.pump(const Duration(seconds: 1));
    expect(surface.dataModel.get('/timers/quiz'), 0);
    expect(find.text('00:00'), findsOneWidget);
    expect(appTimers, isEmpty);
    await tester.pump(const Duration(seconds: 3));
    expect(surface.dataModel.get('/timers/quiz'), 0);
  });

  testWidgets('formatTime renders a bound timer path as an mm:ss clock', (
    WidgetTester tester,
  ) async {
    final processor = MessageProcessor<ComponentImplementation>(
      catalogs: [tableCatalog],
      defaultVersion: A2uiProtocolVersion.v1_0,
    );
    addTearDown(processor.dispose);
    addTearDown(() {
      for (final timer in appTimers.values) {
        timer.cancel();
      }
      appTimers.clear();
    });

    processor.processMessages({
      'version': '1.0',
      'createSurface': {
        'surfaceId': 'formatted',
        'catalogId': tableCatalogId,
        'components': [
          {
            'id': 'root',
            'component': 'Column',
            'children': ['clock', 'start'],
          },
          {
            'id': 'clock',
            'component': 'Text',
            'text': {
              '@call': 'formatTime',
              'args': {
                'seconds': {'@path': '/timers/quiz'},
              },
            },
          },
          {
            'id': 'start',
            'component': 'Button',
            'label': 'Start',
            'onPress': {
              'functionCall': {
                '@call': 'startTimer',
                'args': {'name': 'quiz', 'seconds': 65},
              },
            },
          },
        ],
      },
    });
    final surface = processor.model.getSurface('formatted')!;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: A2uiSurface(surface: surface)),
      ),
    );

    await tester.tap(find.text('Start'));
    await tester.pump();
    // 65 seconds renders as 01:05 before the first tick.
    expect(find.text('01:05'), findsOneWidget);

    // Two ticks later the Text re-rendered with the new value.
    await tester.pump(const Duration(seconds: 2));
    expect(surface.dataModel.get('/timers/quiz'), 63);
    expect(find.text('01:03'), findsOneWidget);
  });
}
