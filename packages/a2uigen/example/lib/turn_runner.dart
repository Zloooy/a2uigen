import 'dart:async';

import 'package:a2ui_agent/a2ui_agent.dart';
import 'package:a2ui_core/a2ui_core.dart';

import 'model/turn_event.dart';
import 'openai_client.dart';
import 'surface_renderer.dart';
import 'table_catalog.dart';

/// Runs one A2UI turn: prompts the model with `a2ui_agent`, streams its reply,
/// and applies the A2UI messages it emits to a [SurfaceRenderer]'s processor.
///
/// Owns the [A2uiRequestProcessor] and the system prompt; [ChatBloc] drives
/// [run] and consumes the `Stream<TurnEvent>` it returns.
class TurnRunner {
  TurnRunner({required this._client, required this._renderer}) {
    _agent =
        A2uiGenerator(
          catalogs: [CatalogConfig(tableCatalog)],
          inferenceFormatFactory: const DirectJsonFormatFactory(),
        ).createProcessor(
          A2uiRendererCapabilities.forCatalogIds([
            tableCatalogId,
          ], version: A2uiProtocolVersion.v1_0),
        );
  }

  /// App-level persona only: catalog rules belong to `tableCatalog.instructions`
  /// so the prompt can't go stale when the catalog changes.
  static const String _appInstructions = '''
You are the assistant of an app that renders A2UI.

- From the user's request, choose sensible column names and answer with a 
  single A2UI payload.
''';

  final OpenAiClient _client;
  final SurfaceRenderer _renderer;
  late final A2uiRequestProcessor _agent;

  /// The system prompt: the app instructions around the SDK's format snippet.
  String get systemPrompt => '$_appInstructions\n${_agent.promptSnippet}';

  /// Releases the HTTP client this runner was given. The renderer is owned by
  /// [SurfaceRenderer] and disposed by [AgentService], not here.
  void dispose() => _client.close();

  /// Runs one turn: sends [prompt] to the model and draws the UI it generates.
  ///
  /// A single-subscription `Stream<TurnEvent>` of [TurnText] and [TurnError];
  /// surfaces reach the UI through [SurfaceRenderer.surfaces]. Each turn
  /// replaces the previously generated UI when the stream is listened to. The
  /// turn is lazy, and cancelling the subscription stops it.
  Stream<TurnEvent> run({required String prompt}) {
    // Each turn gets a fresh renderer state bound to the processor: every
    // accepted message is applied exactly once.
    final RendererState state = RendererState.of(_renderer.processor);
    final controller = StreamController<TurnEvent>();

    // Cancelling the controller's stream disposes it, tearing the model stream
    // down; onError and onDone then settle without touching a closed controller.
    StreamSubscription<String>? sub;

    // The continuing stream reads past a rejected block, returning an ErrorPart
    // in its place, so a bad block is reported and the turn keeps going.
    final ContinuingResponseStream parser = _agent.openContinuingStream(
      state: state,
    );

    // Maps each StreamPart to a TurnEvent. An A2uiPart's messages are already
    // applied to the renderer by RendererState, so it needs no handling.
    void emit(List<StreamPart> parts) {
      for (final StreamPart part in parts) {
        switch (part) {
          case TextPart(:final String text):
            controller.add(TurnText(text));
          case A2uiPart(:final List<AgentToRendererMessage> a2ui):
            assert(a2ui.isNotEmpty);
          case ErrorPart(:final A2uiError error):
            controller.add(TurnError(error.message));
        }
      }
    }

    // Ends the turn with a TurnError, after surfacing any parts the failing
    // read made ready before it threw.
    void fail(Object error, [List<StreamPart> ready = const []]) {
      emit(ready);
      controller
        ..add(TurnError('$error'))
        ..close();
    }

    void start() {
      // Clearing here (not in the bloc) keeps the invariant that a turn starts
      // from an empty renderer: the clear runs before the model is prompted.
      _renderer.clearSurfaces();
      sub = _client
          .generate(systemPrompt: systemPrompt, userPrompt: prompt)
          .listen(
            (chunk) {
              if (controller.isClosed) return;
              try {
                emit(parser.feed(chunk));
              } on Object catch (error) {
                fail(
                  error,
                  error is A2uiError ? error.partialResults : const [],
                );
              }
            },
            onError: (Object error) => fail(error),
            onDone: () {
              if (controller.isClosed) return;
              try {
                emit(parser.close());
              } on Object catch (error) {
                fail(
                  error,
                  error is A2uiError ? error.partialResults : const [],
                );
                return;
              }
              controller.close();
            },
            cancelOnError: false,
          );
    }

    if (controller.onListen == null) {
      controller.onListen = start;
    } else {
      // Listening twice is a programming error: fail loudly rather than
      // silently prompting twice.
      controller.onListen = () => throw StateError(
        'TurnRunner.run returns a single-subscription stream; listen once.',
      );
    }

    // Cancelling the subscription the bloc holds disposes this, stopping the
    // turn.
    controller.onCancel = () => sub?.cancel();

    return controller.stream;
  }
}
