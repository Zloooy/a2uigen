import 'dart:convert';

import 'package:a2ui_agent/a2ui_agent.dart';
import 'package:a2ui_core/a2ui_core.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:example/surface_renderer.dart';
import 'package:example/table_catalog.dart';

/// The exact turn path the app runs: the `A2uiRequestProcessor` from
/// `TurnRunner` reads a payload through `openContinuingStream` against the
/// renderer's `RendererState`, and a rejected block surfaces as an
/// [ErrorPart] instead of throwing. Feeding the payloads straight to
/// `MessageProcessor.processMessages` would not reproduce the failure: the
/// stream path validates the payload against the catalog's v1.0 common types,
/// where a data binding is the `@path` key.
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

/// Runs [components] as one `createSurface` payload through the stream and
/// returns the [ErrorPart] the block drew, or null when it was accepted.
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
    // The pin for the countdown-timer bug: protocol 1.0 spells a data
    // binding {"@path": ...}, and the bare "path" object matches none of the
    // DynamicString oneOf branches. The catalog instructions teach the
    // @path spelling; this pins the rejection the old wording produced.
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

  test('the catalog instructions teach the @path binding spelling', () {
    // The instructions are the model's only guide beyond the schema: they
    // must never show a bare {"path": ...} as a binding example.
    final String instructions = tableCatalogDefinition.instructions;
    expect(instructions, contains('{"@path": "/a/b"}'));
    expect(instructions, contains('{"value": {"@path": "/form/agreed"}}'));
    expect(instructions, contains('{"@path": "/timers/stopwatch-clock"}'));
    // The only bare "path" left is setData's plain string argument, which is
    // not a binding.
    expect(instructions, contains('"args": {"path": "/form/name"'));
  });
}
