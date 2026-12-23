import 'dart:convert';

import 'package:a2ui_agent/a2ui_agent.dart';
import 'package:a2ui_core/a2ui_core.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:example/surface_renderer.dart';
import 'package:example/table_catalog.dart';

(SurfaceRenderer, A2uiRequestProcessor) _agent() {
  final renderer = SurfaceRenderer();
  addTearDown(renderer.dispose);
  final agent =
      A2uiGenerator(
        catalogs: [CatalogConfig(tableCatalog)],
        inferenceFormatFactory: const DirectJsonFormatFactory(),
      ).createProcessor(
        A2uiRendererCapabilities.forCatalogIds([
          tableCatalogId,
        ], version: A2uiProtocolVersion.v1_0),
      );
  return (renderer, agent);
}

A2uiError? _runTurn(
  A2uiRequestProcessor agent,
  SurfaceRenderer renderer,
  String surfaceId,
  List<Map<String, Object?>> components,
) {
  final state = RendererState.of(renderer.processor);
  final stream = agent.openContinuingStream(wrapped: false, state: state);
  final payload = jsonEncode([
    {
      'version': '1.0',
      'createSurface': {
        'surfaceId': surfaceId,
        'catalogId': tableCatalogId,
        'components': components,
      },
    },
  ]);
  for (final part in <StreamPart>[...stream.feed(payload), ...stream.close()]) {
    if (part case ErrorPart(:final A2uiError error)) return error;
  }
  return null;
}

void main() {
  test('a Text bound with @path renders through the agent turn path', () {
    final (renderer, agent) = _agent();
    final error = _runTurn(agent, renderer, 'clock', [
      {
        'id': 'root',
        'component': 'Text',
        'text': {'@path': '/timers/quiz'},
      },
    ]);
    expect(error, isNull);
  });

  test('a Text bound with the bare "path" key is rejected', () {
    final (renderer, agent) = _agent();
    final error = _runTurn(agent, renderer, 'clock', [
      {
        'id': 'root',
        'component': 'Text',
        'text': {'path': '/timers/quiz'},
      },
    ]);
    expect(error, isNotNull);
    expect(error!.message, contains("does not match the 'Text' schema"));
  });

  test(
    'the catalog definition carries no hand-written instructions getter',
    () {
      expect(
        () => (tableCatalogDefinition as dynamic).instructions,
        throwsA(isA<NoSuchMethodError>()),
        reason:
            'TableCatalogDefinition must not declare an instructions getter',
      );
    },
  );

  test('the generated catalog assembles instructions from the registered '
      'contracts', () {
    final String instructions = tableCatalogFrom(
      tableCatalogDefinition,
      a2uiTableCatalogComponents,
      a2uiTableCatalogFunctions,
    ).instructions!;

    expect(
      instructions,
      startsWith(
        'Build mobile-app screens from Text, Table, Button, CheckBox, '
        'TextField, and DurationPicker, laid out with Column, Row, and Card, '
        'and made reactive with the setData, startTimer, stopTimer, and '
        'formatTime functions.',
      ),
    );

    expect(
      instructions,
      contains(
        'Protocol:\n'
        '- A data binding uses the `@path` key (not `path`).\n'
        '- A function call uses the `@call` form.\n'
        '- A bound prop re-renders the component when the path changes.',
      ),
    );
    expect(instructions, isNot(contains('{"path":')));

    final List<String> headers = RegExp(
      r'^(Component|Function): \S+$',
      multiLine: true,
    ).allMatches(instructions).map((Match m) => m.group(0)!).toList();
    expect(headers, <String>[
      'Component: Table',
      'Component: Button',
      'Component: Column',
      'Component: Row',
      'Component: Card',
      'Component: Text',
      'Component: CheckBox',
      'Component: TextField',
      'Component: DurationPicker',
      'Function: alert',
      'Function: setData',
      'Function: startTimer',
      'Function: stopTimer',
      'Function: formatTime',
    ]);

    expect(
      instructions,
      contains(
        'Component: Text\n'
        'Properties:\n'
        '- text (required, string): The text to show',
      ),
    );
    expect(
      instructions,
      contains(
        '- value (required, boolean, writable): '
        'The data path the box reads and writes',
      ),
    );
    expect(
      instructions,
      contains(
        'Function: setData\n'
        'Description: Writes a value to a path in the surface data model. '
        'Every component bound to that path updates. Use it from a '
        'component action such as a Button\'s onPress to change what the '
        'surface shows. This function has no return value.\n'
        'Return type: void\n'
        'Arguments:\n'
        '- path (required, string): The data path to write, e.g. '
        '"/form/name"',
      ),
    );
    expect(
      instructions,
      contains(
        '- name (required, string): The timer name; its ticks write '
        '`/timers/<name>`',
      ),
    );
    expect(instructions, contains('Function: formatTime'));
    expect(
      instructions,
      contains(
        '- seconds (required, integer): The whole seconds to format, '
        'e.g. the data path a timer ticks into',
      ),
    );
  });

  test(
    'the renderer catalog and a fresh composition agree on instructions',
    () {
      final composed = tableCatalogFrom(
        tableCatalogDefinition,
        a2uiTableCatalogComponents,
        a2uiTableCatalogFunctions,
      );
      expect(composed.instructions, tableCatalog.instructions);
      expect(tableCatalog.instructions, isNotNull);
      expect(tableCatalog.instructions, contains('Component: Table'));
      expect(tableCatalog.instructions, contains('Function: alert'));
    },
  );
}
