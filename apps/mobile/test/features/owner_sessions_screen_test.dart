// Screen 02 state tests (issue #46, FEAT-003): empty state, list
// rows open the session, FAB creates via C-018 and navigates,
// offline keeps rows readable with open/create paused, load
// failure shows inline error with retry.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app.dart';
import 'package:mobile/data/client/envoy_api.dart';
import 'package:mobile/l10n/app_strings.dart';
import 'package:mobile/routing/app_routes.dart';

import '../support/fake_envoy_api.dart';

Widget _app(FakeEnvoyApi api) => EnvoyApp(
  api: api,
  connectivity: const FakeConnectivity(true),
  tokenProvider: FakeProviderAccessTokenProvider(),
  initialRoute: AppRoutes.sessions,
  sessionStore: memorySessionStore(),
);

Future<void> _pump(WidgetTester tester, FakeEnvoyApi api) async {
  tester.view.physicalSize = const Size(390, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_app(api));
  await tester.pumpAndSettle();
}

Future<void> _loadRealFonts() async {
  for (final entry in const {
    'assets/fonts/ClashDisplay-SemiBold.ttf': 'Clash Display',
    'assets/fonts/ClashDisplay-Bold.ttf': 'Clash Display',
    'assets/fonts/Satoshi-Regular.ttf': 'Satoshi',
    'assets/fonts/Satoshi-Medium.ttf': 'Satoshi',
    'assets/fonts/Satoshi-Bold.ttf': 'Satoshi',
  }.entries) {
    final loader = FontLoader(entry.value)..addFont(rootBundle.load(entry.key));
    await loader.load();
  }
}

void main() {
  setUpAll(_loadRealFonts);

  testWidgets('empty state offers the new-session action', (tester) async {
    final api = FakeEnvoyApi();
    await _pump(tester, api);

    expect(find.text(AppStrings.sessionsEmptyHeading), findsOneWidget);
    expect(find.text(AppStrings.newSessionAction), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('rows render status and open the session detail', (tester) async {
    final api = FakeEnvoyApi()
      ..ownerSessions = [
        FakeEnvoyApi.ownerSession(id: 'session-a'),
        FakeEnvoyApi.ownerSession(id: 'session-b', status: 'closed'),
      ];
    api.sessionMessages['session-a'] = [
      FakeEnvoyApi.sessionMessage(
        id: 'm1',
        sessionId: 'session-a',
        senderKind: 'owner',
        body: 'Plan the picnic',
      ),
    ];
    await _pump(tester, api);

    expect(find.text(AppStrings.sessionActive), findsOneWidget);
    expect(find.text(AppStrings.sessionClosed), findsWidgets);

    await tester.tap(find.textContaining('Last activity').first);
    await tester.pumpAndSettle();
    expect(find.text('Plan the picnic'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('FAB creates a session via C-018 and opens it', (tester) async {
    final api = FakeEnvoyApi();
    await _pump(tester, api);

    await tester.tap(find.text(AppStrings.newSessionAction).last);
    await tester.pumpAndSettle();

    expect(api.calls, contains('createOwnerSession'));
    // Detail route for the created session, empty conversation.
    expect(find.text(AppStrings.sessionEmptyHeading), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('create failure surfaces error and creates nothing new', (
    tester,
  ) async {
    final api = FakeEnvoyApi()
      ..createSessionFailures.add(
        const EnvoyApiException(
          statusCode: 403,
          code: 'forbidden',
          message: 'Agent unavailable.',
        ),
      );
    await _pump(tester, api);
    final before = api.ownerSessions.length;

    await tester.tap(find.text(AppStrings.newSessionAction).last);
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.sessionCreateError), findsOneWidget);
    expect(api.ownerSessions.length, before);
  });

  testWidgets('offline initial load shows only the offline banner', (
    tester,
  ) async {
    final api = FakeEnvoyApi()
      ..ownerSessionsPersistentError = const EnvoyOfflineException();
    await _pump(tester, api);

    expect(find.text(AppStrings.sessionsOfflineBanner), findsOneWidget);
    expect(find.text(AppStrings.sessionsLoadError), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('load failure shows inline error with retry', (tester) async {
    final api = FakeEnvoyApi()
      ..ownerSessionsPersistentError = const EnvoyApiException(
        statusCode: 500,
        code: 'internal',
        message: 'boom',
      );
    await _pump(tester, api);

    expect(find.text(AppStrings.sessionsLoadError), findsOneWidget);
    api.ownerSessionsPersistentError = null;
    await tester.tap(find.text(AppStrings.retryAction));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.sessionsEmptyHeading), findsOneWidget);
  });

  testWidgets('fits the narrowest target (320px)', (tester) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final api = FakeEnvoyApi()
      ..ownerSessions = [FakeEnvoyApi.ownerSession(id: 'session-a')];
    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.sessionActive), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
