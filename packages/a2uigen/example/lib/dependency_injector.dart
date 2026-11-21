import 'package:flutter/widgets.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

import 'agent_service.dart';
import 'openai_client.dart';

/// The app's configuration, resolved once at startup from the loaded `.env`.
///
/// A sealed type so the compiler decides which screen the app shows:
/// [Configured] carries the [AgentService], [Unconfigured] carries why not.
@immutable
sealed class AppConfig {
  const AppConfig();

  /// Resolves the configuration from the loaded `.env`, wiring the composition
  /// root. Call after `dotenv.load`; returns [Unconfigured] when any setting is
  /// missing.
  factory AppConfig.fromEnvironment() {
    final String baseUrl = dotenv.env['OPENAI_BASE_URL'] ?? '';
    final String model = dotenv.env['OPENAI_MODEL'] ?? '';
    final String apiKey = dotenv.env['OPENAI_API_KEY'] ?? '';

    final bool configured =
        baseUrl.isNotEmpty && model.isNotEmpty && apiKey.isNotEmpty;
    if (!configured) return const Unconfigured();

    return Configured(
      AgentService(
        client: OpenAiClient(
          baseUrl: baseUrl.replaceAll(RegExp(r'/+$'), ''),
          model: model,
          apiKey: apiKey,
        ),
      ),
    );
  }
}

/// The app has everything it needs to run: an [AgentService] is available.
@immutable
final class Configured extends AppConfig {
  const Configured(this.agent);

  /// The agent the chat screen drives. Non-null by construction.
  final AgentService agent;
}

/// The app is missing configuration, so no agent could be built.
@immutable
final class Unconfigured extends AppConfig {
  const Unconfigured();
}

/// Provides an [AppConfig] to the widget subtree beneath it.
class DependencyInjector extends InheritedWidget {
  const DependencyInjector({
    super.key,
    required this.config,
    required super.child,
  });

  final AppConfig config;

  /// The [AppConfig] from the nearest enclosing [DependencyInjector].
  /// Throws a [FlutterError] if none is mounted above the [child].
  static AppConfig of(BuildContext context) {
    final DependencyInjector? injector = context
        .dependOnInheritedWidgetOfExactType<DependencyInjector>();
    if (injector == null) {
      throw FlutterError(
        'No DependencyInjector found in context. '
        'Wrap the app in a DependencyInjector above the widgets that call '
        'DependencyInjector.of.',
      );
    }
    return injector.config;
  }

  @override
  bool updateShouldNotify(DependencyInjector oldWidget) => false;
}
