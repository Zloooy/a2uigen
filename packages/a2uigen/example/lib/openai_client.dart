import 'package:openai_dart/openai_dart.dart';

/// Minimal streaming client for an OpenAI-compatible chat-completions API.
class OpenAiClient {
  OpenAiClient({
    required String baseUrl,
    required this.model,
    required String apiKey,
  }) : _client = OpenAIClient(
         config: OpenAIConfig(
           baseUrl: baseUrl,
           authProvider: ApiKeyProvider(apiKey),
         ),
       );

  /// The model to request, e.g. `gpt-4o-mini`.
  final String model;

  final OpenAIClient _client;

  /// Streams the assistant's reply tokens for [systemPrompt] and [userPrompt].
  Stream<String> generate({
    required String systemPrompt,
    required String userPrompt,
  }) async* {
    final stream = _client.chat.completions.createStream(
      ChatCompletionCreateRequest(
        model: model,
        messages: [
          ChatMessage.system(systemPrompt),
          ChatMessage.user(userPrompt),
        ],
      ),
    );
    await for (final ChatStreamEvent event in stream) {
      for (final ChatStreamChoice choice in event.choices ?? const []) {
        if (choice.delta.content case final String text) {
          yield text;
        }
      }
    }
  }

  void close() => _client.close();
}
