import 'package:flutter/foundation.dart';

/// One slice of a streamed A2UI turn, as [TurnRunner] and [AgentService]
/// report it to the [ChatBloc].
///
/// Consumed as a `Stream<TurnEvent>`: the bloc aborts a turn by cancelling its
/// subscription.
@immutable
sealed class TurnEvent {
  const TurnEvent();
}

/// Conversational text from the model, for display to the user.
final class TurnText extends TurnEvent {
  const TurnText(this.text);

  final String text;
}

/// A recoverable failure the bloc should surface to the user: the bloc records
/// [message] as its error, and the turn still ends normally.
final class TurnError extends TurnEvent {
  const TurnError(this.message);

  final String message;
}
