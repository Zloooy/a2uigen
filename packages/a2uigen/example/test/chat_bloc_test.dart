import 'dart:async';

import 'package:example/agent.dart';
import 'package:example/agent_service.dart';
import 'package:example/bloc/chat_bloc.dart';
import 'package:example/model/chat_event.dart';
import 'package:example/model/chat_state.dart';
import 'package:example/model/turn_event.dart';
import 'package:example/openai_client.dart';
import 'package:bloc_signals/bloc_signals.dart';
import 'package:bloc_signals_test/bloc_signals_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _FakeOpenAiClient extends Mock implements OpenAiClient {}

/// No-op [Agent]: reports no surfaces, never [run].
class _NoopAgent extends Mock implements Agent {}

/// Fake agent that emits chunks lazily and reacts to subscription cancel.
class _FakeAgent extends Mock implements Agent {
  @override
  Stream<TurnEvent> run({required String prompt}) async* {
    // Delay gives a real async boundary at which to cancel.
    yield const TurnText('first ');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    yield const TurnText('second ');
  }
}

/// Fake agent that emits chunks forever until its subscription is cancelled.
class _StallingAgent extends Mock implements Agent {
  @override
  Stream<TurnEvent> run({required String prompt}) async* {
    await for (final _ in _ticks) {
      yield const TurnText('chunk ');
    }
  }

  // Broadcast tick source: cancelling one turn's subscription stops only it.
  final Stream<void> _ticks = (() {
    final controller = StreamController<void>.broadcast();
    Timer.periodic(const Duration(milliseconds: 10), (_) {
      if (controller.hasListener) controller.add(null);
    });
    return controller.stream;
  })();
}

/// Minimal A2UI v1.0 payload: one `<a2ui-json>` block, one surface, one Table.
const String _tablePayload = '''
<a2ui-json>
{
  "version": "1.0",
  "createSurface": {
    "surfaceId": "roster",
    "catalogId": "https://example.com/catalogs/table/v1/catalog.json",
    "components": [
      {"id": "root", "component": "Table", "columns": ["Name", "Role"]}
    ]
  }
}
</a2ui-json>
''';

void main() {
  group('ChatBlocSignal', () {
    late _FakeOpenAiClient client;
    late _NoopAgent agent;

    setUp(() {
      client = _FakeOpenAiClient();
    });

    ChatBlocSignal build() =>
        ChatBlocSignal(agent: AgentService(client: client));

    blocSignalTest<ChatBlocSignal, ChatState>(
      'emits busy then appends the assistant reply and clears busy',
      build: build,
      setUp: () => when(
        () => client.generate(
          systemPrompt: any(named: 'systemPrompt'),
          userPrompt: any(named: 'userPrompt'),
        ),
      ).thenAnswer((_) => Stream.value('Here is your table.')),
      act: (bloc) => bloc.add(const PromptSubmitted('a staff roster')),
      expect: () => <ChatState>[
        ChatState(
          busy: true,
          entries: const [(fromUser: true, text: 'a staff roster')],
        ),
        ChatState(
          busy: true,
          entries: const [
            (fromUser: true, text: 'a staff roster'),
            (fromUser: false, text: 'Here is your table.'),
          ],
        ),
        ChatState(
          busy: false,
          entries: const [
            (fromUser: true, text: 'a staff roster'),
            (fromUser: false, text: 'Here is your table.'),
          ],
        ),
      ],
      verify: (bloc) {
        verify(
          () => client.generate(
            systemPrompt: any(named: 'systemPrompt'),
            userPrompt: 'a staff roster',
          ),
        ).called(1);
      },
    );

    blocSignalTest<ChatBlocSignal, ChatState>(
      'ignores a blank prompt',
      build: () => ChatBlocSignal(agent: _NoopAgent()),
      act: (bloc) => bloc.add(const PromptSubmitted('   ')),
      expect: () => const <ChatState>[],
      verify: (bloc) {
        verifyNever(
          () => client.generate(
            systemPrompt: any(named: 'systemPrompt'),
            userPrompt: any(named: 'userPrompt'),
          ),
        );
      },
    );

    blocSignalTest<ChatBlocSignal, ChatState>(
      'surfaces stream in when the model emits a valid payload',
      build: build,
      setUp: () => when(
        () => client.generate(
          systemPrompt: any(named: 'systemPrompt'),
          userPrompt: any(named: 'userPrompt'),
        ),
      ).thenAnswer((_) => Stream.value(_tablePayload)),
      act: (bloc) => bloc.add(const PromptSubmitted('a staff roster')),
      // Surface reaches the renderer via the agent's notifier, not chat state.
      wait: const Duration(milliseconds: 100),
      verify: (bloc) {
        expect(bloc.agent.surfaces.value, hasLength(1));
      },
    );

    blocSignalTest<ChatBlocSignal, ChatState>(
      'records a TurnError as the state error',
      setUp: () {
        agent = _NoopAgent();
        when(() => agent.run(prompt: any(named: 'prompt'))).thenAnswer(
          (_) => Stream<TurnEvent>.value(const TurnError('bad payload')),
        );
      },
      build: () => ChatBlocSignal(agent: agent),
      act: (bloc) => bloc.add(const PromptSubmitted('a staff roster')),
      verify: (bloc) {
        expect(bloc.state.value.error, 'bad payload');
        expect(bloc.state.value.busy, isFalse);
      },
    );

    blocSignalTest<ChatBlocSignal, ChatState>(
      'settles busy when the turn stream errors outright',
      setUp: () {
        agent = _NoopAgent();
        when(() => agent.run(prompt: any(named: 'prompt')))
            .thenAnswer((_) => Stream<TurnEvent>.error(StateError('boom')));
      },
      build: () => ChatBlocSignal(agent: agent),
      act: (bloc) => bloc.add(const PromptSubmitted('a staff roster')),
      // A thrown stream is settled by onError; turning it into a message is
      // the [TurnRunner]'s job, so state.error stays untouched here.
      verify: (bloc) {
        expect(bloc.state.value.busy, isFalse);
      },
    );

    blocSignalTest<ChatBlocSignal, ChatState>(
      'a cancelled turn stops writing to the log and clears busy',
      // Cancelling the subscription — not a polling flag — drives cancellation.
      build: () => ChatBlocSignal(agent: _FakeAgent()),
      act: (bloc) async {
        bloc.add(const PromptSubmitted('a staff roster'));
        await bloc.stream.firstWhere(
          (s) => s.entries.any((e) => e.text.contains('first')),
        );
        bloc.add(const ChatCancelled());
        // Wait for the turn to settle: close() does not drain the in-flight
        // handler, so the busy:false emit would otherwise race teardown.
        await bloc.stream.firstWhere((s) => !s.busy);
      },
      verify: (bloc) {
        // The second chunk never reached the log: cancelling stopped run.
        expect(
          bloc.state.value.entries.map((e) => e.text),
          containsAllInOrder(['a staff roster', 'first ']),
        );
        expect(
          bloc.state.value.entries.any((e) => e.text.contains('second')),
          isFalse,
        );
        expect(bloc.state.value.busy, isFalse);
      },
    );

    blocSignalTest<ChatBlocSignal, ChatState>(
      'closing the bloc while the turn handler is parked mid-stream writes '
      'nothing after teardown',
      // close() runs while the handler awaits the turn; the restartable
      // transformer makes the post-await settle a no-op and tears the
      // subscription down. If the dropped handler wrote again, the log or busy
      // would change after close.
      build: () => ChatBlocSignal(agent: _StallingAgent()),
      act: (bloc) async {
        bloc.add(const PromptSubmitted('a staff roster'));
        // Park the handler mid-stream: a chunk is written, turn still in flight.
        await bloc.stream.firstWhere((s) => s.entries.length > 1);
        expect(bloc.state.value.busy, isTrue);
        await bloc.close();
      },
      verify: (bloc) {
        final List<ChatEntry> entriesAtClose = List.of(
          bloc.state.value.entries,
        );
        return Future<void>.delayed(const Duration(milliseconds: 50), () {
          expect(bloc.state.value.entries, equals(entriesAtClose));
          expect(bloc.state.value.busy, isTrue); // close never settles busy.
        });
      },
    );

    blocSignalTest<ChatBlocSignal, ChatState>(
      'a second prompt drops the in-flight turn instead of overlapping it',
      // Adding a prompt mid-turn tears the first subscription down, so only
      // the second turn writes to the log.
      build: () => ChatBlocSignal(agent: _StallingAgent()),
      act: (bloc) async {
        bloc.add(const PromptSubmitted('first prompt'));
        await bloc.stream.firstWhere((s) => s.entries.length > 1);
        bloc.add(const PromptSubmitted('second prompt'));
        // Wait until the second turn is the one writing.
        await bloc.stream.firstWhere(
          (s) =>
              s.entries.any((e) => e.text == 'second prompt') &&
              s.entries.any((e) => e.text.startsWith('chunk ')) &&
              s.busy,
        );
      },
      verify: (bloc) {
        final List<String> texts = bloc.state.value.entries
            .map((e) => e.text)
            .toList();
        expect(texts, containsAllInOrder(['first prompt', 'second prompt']));
        // The dropped turn contributed at most its pre-restart chunks.
        final int secondPromptAt = texts.indexOf('second prompt');
        expect(
          texts.skip(secondPromptAt + 1).every((t) => t.startsWith('chunk ')),
          isTrue,
        );
        // The dropped turn's settle never cleared busy: the second turn owns it.
        expect(bloc.state.value.busy, isTrue);
      },
    );
  });
}
