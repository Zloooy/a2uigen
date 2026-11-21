import 'dart:async';

import 'package:bloc_signals/bloc_signals.dart';

import '../agent.dart';
import '../model/chat_event.dart';
import '../model/chat_state.dart';
import '../model/turn_event.dart';

/// Drives one A2UI chat session: owns the chat log and the busy/error flags,
/// delegating the model and renderer work to [Agent].
///
/// Agent-generated surfaces are *not* part of [ChatState]: they mutate in place
/// as the model streams. The UI observes [Agent.surfaces] directly.
class ChatBlocSignal extends BlocSignal<ChatEvent, ChatState> {
  ChatBlocSignal({required this.agent})
    : super(initialState: const ChatState()) {
    // A prompt runs to completion; a second prompt drops the in-flight turn
    // (restartable abandons the prior handler, so its post-await settle is a
    // no-op). ChatCancelled stays concurrent, so a cancel is never queued.
    on<PromptSubmitted>(_onPrompt, transformer: restartable());
    on<ChatCancelled>(_onCancel);
  }

  /// The agent this bloc drives; the surface area reads [Agent.surfaces]
  /// through it, so live surfaces never pass through [ChatState].
  final Agent agent;

  /// The subscription to the turn in flight, or null. Cancelling it is the one
  /// way [ChatCancelled], a restarted prompt, and [close] all abort a turn.
  StreamSubscription<TurnEvent>? _turn;

  Future<void> _onPrompt(
    PromptSubmitted event,
    void Function(ChatState) emit,
  ) async {
    // A restarted handler gets stale state, so every emit below is a no-op
    // once a newer prompt has taken over.
    if (isClosed) return;

    // No busy guard: the transformer serialises prompts, and a prompt arriving
    // mid-turn is a restart that drops the in-flight turn.
    final String prompt = event.prompt.trim();
    if (prompt.isEmpty) return;

    emit(
      state.value.copyWith(
        busy: true,
        clearError: true,
        entries: [...state.value.entries, (fromUser: true, text: prompt)],
      ),
    );

    // The bloc owns the turn's subscription: disposing it tears the model
    // stream down, so a dropped or cancelled turn never writes to the log again.
    final completer = Completer<void>();
    // A failed stream normally reports a [TurnError] and closes (only onDone
    // fires); a stream that errors outright fires both — hence the guard.
    void settle() {
      if (!completer.isCompleted) completer.complete();
    }

    final subscription = agent
        .run(prompt: prompt)
        .listen(
          (TurnEvent event) {
            if (isClosed) return;
            switch (event) {
              case TurnText(:final String text):
                emit(_appendAssistantText(state.value.entries, text));
              case TurnError(:final String message):
                emit(state.value.copyWith(error: message));
            }
          },
          onDone: settle,
          onError: (Object _) => settle(),
        );
    _turn = subscription;

    await completer.future;

    // Only the turn this handler still owns settles busy.
    if (_turn != subscription) return;
    _turn = null;
    emit(state.value.copyWith(busy: false));
  }

  Future<void> _onCancel(
    ChatCancelled event,
    void Function(ChatState) emit,
  ) async {
    await _tearDownTurn();
    emit(state.value.copyWith(busy: false));
  }

  /// Tears the in-flight turn down, if any, and detaches the bloc from it.
  /// Shared by [ChatCancelled] and [close].
  Future<void> _tearDownTurn() async {
    final subscription = _turn;
    _turn = null;
    await subscription?.cancel();
  }

  /// Appends [text] to the trailing assistant entry, or starts one.
  ChatState _appendAssistantText(List<ChatEntry> entries, String text) {
    final List<ChatEntry> next = List<ChatEntry>.of(entries);
    if (next.isNotEmpty && !next.last.fromUser) {
      final ChatEntry last = next.removeLast();
      next.add((fromUser: false, text: last.text + text));
    } else {
      next.add((fromUser: false, text: text));
    }
    return state.value.copyWith(entries: next);
  }

  @override
  Future<void> close() async {
    // Tear the turn down before detaching; the restartable transformer makes the
    // dropped handler's post-await settle a no-op. The AgentService is a
    // dependency this bloc was handed, so its owner disposes it.
    await _tearDownTurn();
    await super.close();
  }
}
