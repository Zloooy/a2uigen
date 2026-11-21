import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:flutter/foundation.dart';

import 'agent.dart';
import 'model/turn_event.dart';
import 'openai_client.dart';
import 'surface_renderer.dart';
import 'turn_runner.dart';

/// The A2UI agent for one session: [SurfaceRenderer] owns the renderer and its
/// surfaces, [TurnRunner] drives one streamed turn.
///
/// A plain repository, free of presentation state; [ChatBloc] owns the chat log.
/// This class builds and owns its collaborators — call [dispose] once. Each
/// [run] starts from an empty renderer.
class AgentService implements Agent {
  AgentService({required OpenAiClient client}) : renderer = SurfaceRenderer() {
    _runner = TurnRunner(client: client, renderer: renderer);
  }

  /// The renderer and the surfaces it holds.
  final SurfaceRenderer renderer;
  late final TurnRunner _runner;

  /// The surfaces the renderer currently holds, in creation order.
  @override
  ValueNotifier<List<SurfaceModel<ComponentImplementation>>> get surfaces =>
      renderer.surfaces;

  /// Runs one turn; delegates to [TurnRunner.run].
  @override
  Stream<TurnEvent> run({required String prompt}) =>
      _runner.run(prompt: prompt);

  /// Releases the collaborators this service built. Only the composition root
  /// that built this service may call it; the [ChatBloc] must not.
  void dispose() {
    renderer.dispose();
    _runner.dispose();
  }
}
