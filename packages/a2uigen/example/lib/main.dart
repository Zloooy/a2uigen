import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:material_ui/material_ui.dart';

import 'alert_function.dart';
import 'dependency_injector.dart';
import 'ui/chat_page.dart';
import 'ui/missing_config.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await dotenv.load(fileName: '.env');

  runApp(A2uiDemoApp(config: AppConfig.fromEnvironment()));
}

/// The app shell: mounts the [AppConfig] in a [DependencyInjector] and picks
/// the screen based on whether the app is configured. Owns and disposes the
/// composition root.
class A2uiDemoApp extends StatefulWidget {
  const A2uiDemoApp({super.key, required this.config});

  final AppConfig config;

  @override
  State<A2uiDemoApp> createState() => _A2uiDemoAppState();
}

class _A2uiDemoAppState extends State<A2uiDemoApp> {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    // The alert function's body has no BuildContext, so the app hands it the
    // root Navigator here. The dialog is shown on the next frame: a function
    // body must not pop a modal inside a build.
    alertDialogHandler = (String text) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final navigator = _navigatorKey.currentState;
        if (navigator == null) return;
        showDialog<void>(
          context: navigator.context,
          builder: (context) => AlertDialog(
            content: Text(text),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('OK'),
              ),
            ],
          ),
        );
      });
    };
  }

  @override
  void dispose() {
    alertDialogHandler = null;
    // The composition root owns releasing the agent it built.
    final AppConfig config = widget.config;
    if (config case Configured(:final agent)) agent.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DependencyInjector(
      config: widget.config,
      child: MaterialApp(
        navigatorKey: _navigatorKey,
        title: 'A2UI Table Demo',
        theme: ThemeData(colorSchemeSeed: Colors.deepPurple),
        home: Builder(
          builder: (context) {
            // The sealed type decides the screen; only Configured reaches
            // ChatPage, so nothing downstream null-checks.
            return switch (DependencyInjector.of(context)) {
              Configured(:final agent) => ChatPage(agent: agent),
              Unconfigured() => const MissingConfig(),
            };
          },
        ),
      ),
    );
  }
}
