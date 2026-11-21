import 'package:example/dependency_injector.dart';
import 'package:example/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('With no agent configured, shows the missing-config screen', (
    WidgetTester tester,
  ) async {
    // An Unconfigured app is the missing-config state.
    await tester.pumpWidget(const A2uiDemoApp(config: Unconfigured()));
    expect(find.textContaining('OPENAI_BASE_URL'), findsOneWidget);
  });
}
