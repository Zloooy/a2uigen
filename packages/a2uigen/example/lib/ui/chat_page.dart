import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:bloc_signals_flutter/bloc_signals_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../agent.dart';
import '../bloc/chat_bloc.dart';
import '../model/chat_event.dart';
import '../model/chat_state.dart';
import 'chat_bloc_provider.dart';

/// The chat screen: the agent-generated surface area, the chat log, and the
/// prompt field. Wraps itself in a [ChatBlocProvider] so it can be mounted as
/// the app's home.
class ChatPage extends StatelessWidget {
  const ChatPage({super.key, required this.agent});

  final Agent agent;

  @override
  Widget build(BuildContext context) {
    return ChatBlocProvider(
      agent: agent,
      child: Scaffold(
        appBar: AppBar(title: const Text('A2UI Table Demo')),
        body: BlocSignalBuilder<ChatBlocSignal, ChatState>(
          builder: (context, state) => Column(
            children: [
              const Expanded(child: _SurfaceArea()),
              _ChatLog(entries: state.entries),
              if (state.busy) const LinearProgressIndicator(),
              if (state.error case final String error)
                Material(
                  color: Theme.of(context).colorScheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: Text(
                      error,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onErrorContainer,
                      ),
                    ),
                  ),
                ),
              _PromptField(busy: state.busy),
            ],
          ),
        ),
      ),
    );
  }
}

class _SurfaceArea extends StatelessWidget {
  const _SurfaceArea();

  @override
  Widget build(BuildContext context) {
    // Observe the renderer's surface list directly, not through ChatState: the
    // surfaces are live objects that mutate as the model streams.
    final surfaces = context.read<ChatBlocSignal>().agent.surfaces;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLowest,
      ),
      child:
          ValueListenableBuilder<List<SurfaceModel<ComponentImplementation>>>(
            valueListenable: surfaces,
            builder: (context, surfaces, _) {
              if (surfaces.isEmpty) {
                return const Center(
                  child: Text(
                    'Generated UI appears here.',
                    style: TextStyle(color: Colors.grey),
                  ),
                );
              }
              return SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final surface in surfaces)
                      Card.outlined(
                        key: ObjectKey(surface),
                        margin: const EdgeInsets.symmetric(vertical: 6),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: A2uiSurface(surface: surface),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
    );
  }
}

class _ChatLog extends StatelessWidget {
  const _ChatLog({required this.entries});

  final List<ChatEntry> entries;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) return const SizedBox.shrink();
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 220),
      child: ListView.builder(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: entries.length,
        itemBuilder: (context, index) {
          final ChatEntry entry = entries[index];
          return Align(
            alignment: entry.fromUser
                ? Alignment.centerRight
                : Alignment.centerLeft,
            child: Container(
              margin: const EdgeInsets.symmetric(vertical: 4),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: entry.fromUser
                    ? Theme.of(context).colorScheme.primaryContainer
                    : Theme.of(context).colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(entry.text),
            ),
          );
        },
      ),
    );
  }
}

class _PromptField extends StatefulWidget {
  const _PromptField({required this.busy});

  final bool busy;

  @override
  State<_PromptField> createState() => _PromptFieldState();
}

class _PromptFieldState extends State<_PromptField> {
  final TextEditingController _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _send() {
    final String prompt = _input.text;
    if (prompt.trim().isEmpty) return;
    _input.clear();
    context.read<ChatBlocSignal>().add(PromptSubmitted(prompt));
  }

  void _stop() => context.read<ChatBlocSignal>().add(const ChatCancelled());

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _input,
              enabled: !widget.busy,
              decoration: const InputDecoration(
                hintText: 'Ask for a table, e.g. "a staff roster"',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onSubmitted: (_) => _send(),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filled(
            tooltip: widget.busy ? 'Stop' : 'Send',
            icon: Icon(widget.busy ? Icons.stop : Icons.send),
            onPressed: widget.busy ? _stop : _send,
          ),
        ],
      ),
    );
  }
}
