// Launch smoke test for the Envoy shell (issue #5): the app opens
// on the sign-in gate and Continue enters Owner Sessions, following
// the navigation map in docs/Envoy/screens.md.

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app.dart';
import 'package:mobile/l10n/app_strings.dart';

void main() {
  testWidgets('launches on sign-in and Continue opens sessions', (
    tester,
  ) async {
    await tester.pumpWidget(const EnvoyApp());
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.signInHeading), findsOneWidget);
    expect(find.text(AppStrings.emailLabel), findsOneWidget);

    await tester.tap(find.text(AppStrings.continueAction));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.sessionsTitle), findsWidgets);
    expect(find.text(AppStrings.newSessionAction), findsOneWidget);
  });
}
