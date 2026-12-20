// Launch smoke test for the Envoy shell (issue #5, updated #26):
// the app opens on the sign-in gate, a valid sign-in provisions
// exactly one personal agent (C-001 + C-006, FEAT-001), and the
// success action enters Agent Controls following Flow 1.

import 'package:flutter/widgets.dart' show Size, ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app.dart';
import 'package:mobile/l10n/app_strings.dart';

import 'support/fake_envoy_api.dart';

void main() {
  testWidgets('launches on sign-in; provisioning success continues on', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final api = FakeEnvoyApi();
    await tester.pumpWidget(
      EnvoyApp(
        api: api,
        connectivity: const FakeConnectivity(true),
        tokenProvider: FakeProviderAccessTokenProvider(),
        sessionStore: memorySessionStore(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.signInHeading), findsOneWidget);
    expect(find.text(AppStrings.emailLabel), findsOneWidget);
    expect(find.text(AppStrings.provisioningReady), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('sign-in-email')),
      'elena@vance.studio',
    );
    await tester.enterText(
      find.byKey(const ValueKey('sign-in-password')),
      'correct horse battery',
    );
    await tester.tap(find.text(AppStrings.continueAction));
    await tester.pumpAndSettle();

    expect(api.calls, contains('provision'));
    expect(find.text(AppStrings.provisioned), findsOneWidget);
    expect(find.text(AppStrings.continueToAgentControls), findsOneWidget);

    await tester.tap(find.text(AppStrings.continueToAgentControls));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.agentControlsTitle), findsWidgets);
  });
}
