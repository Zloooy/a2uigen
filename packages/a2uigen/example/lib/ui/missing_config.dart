import 'package:material_ui/material_ui.dart';

/// Shown when the app is missing its OpenAI-compatible configuration.
class MissingConfig extends StatelessWidget {
  const MissingConfig({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Copy .env.example to .env and fill in OPENAI_BASE_URL, '
            'OPENAI_MODEL and OPENAI_API_KEY, then restart the app.',
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}
