import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:flutter/foundation.dart';

import 'model/turn_event.dart';

/// The contract the chat bloc and UI drive: run a turn and observe the surfaces
/// it draws, keeping presentation off the concrete [AgentService].
///
/// Whoever constructs an [Agent] owns disposing it; consumers must not.
abstract interface class Agent {
  /// The surfaces the renderer currently holds, in creation order.
  ValueNotifier<List<SurfaceModel<ComponentImplementation>>> get surfaces;

  /// Runs one turn: sends [prompt] to the model and draws the UI it generates.
  ///
  /// A single-subscription `Stream<TurnEvent>` of [TurnText] and [TurnError];
  /// surfaces reach the UI through [surfaces]. Cancelling aborts the turn.
  Stream<TurnEvent> run({required String prompt});
}
