import 'package:flutter/foundation.dart';

/// Events the [ChatBloc] reacts to.
@immutable
sealed class ChatEvent {
  const ChatEvent();
}

/// The user submitted [prompt].
final class PromptSubmitted extends ChatEvent {
  const PromptSubmitted(this.prompt);

  final String prompt;
}

/// The user asked to abort the request currently in flight.
final class ChatCancelled extends ChatEvent {
  const ChatCancelled();
}
