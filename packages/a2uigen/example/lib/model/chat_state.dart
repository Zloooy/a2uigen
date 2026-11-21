import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';

/// One entry of the chat: what the user asked, or what the model answered.
typedef ChatEntry = ({bool fromUser, String text});

/// Immutable view of the screen: the chat log and whether a request is in
/// flight.
///
/// Agent-generated surfaces are deliberately *not* part of this state — they
/// mutate in place. They reach the UI through the renderer's own
/// [ValueListenable]; see [_SurfaceArea] in `ui/chat_page.dart`.
@immutable
class ChatState extends Equatable {
  const ChatState({
    this.entries = const <ChatEntry>[],
    this.busy = false,
    this.error,
  });

  final List<ChatEntry> entries;
  final bool busy;
  final String? error;

  ChatState copyWith({
    List<ChatEntry>? entries,
    bool? busy,
    String? error,
    bool clearError = false,
  }) {
    return ChatState(
      entries: entries ?? this.entries,
      busy: busy ?? this.busy,
      error: clearError ? null : (error ?? this.error),
    );
  }

  @override
  List<Object?> get props => [entries, busy, error];
}
