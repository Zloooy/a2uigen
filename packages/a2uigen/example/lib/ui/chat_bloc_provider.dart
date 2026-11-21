import 'package:bloc_signals_flutter/bloc_signals_flutter.dart';
import 'package:flutter/widgets.dart';

import '../agent.dart';
import '../bloc/chat_bloc.dart';

/// Builds the [ChatBlocSignal] for [agent] and provides it to [child].
///
/// The agent is passed in rather than read from the [AppConfig], so this
/// provider has no unconfigured state to handle.
class ChatBlocProvider extends StatelessWidget {
  const ChatBlocProvider({super.key, required this.agent, required this.child});

  final Agent agent;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return BlocSignalProvider<ChatBlocSignal>(
      create: (_) => ChatBlocSignal(agent: agent),
      child: child,
    );
  }
}
