// Screen 06 state tests (issue #46, FEAT-006): deny-by-default
// beside rule-less categories; Save controls persists a scoped
// rule (C-033/C-034), spend limit (C-005), and response design
// (C-036); conflict errors surface and keep the edits; connected
// accounts connect via C-045 with contract errors surfaced (never
// fake success) and disconnect behind a confirmation.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app.dart';
import 'package:mobile/data/client/envoy_api.dart';
import 'package:mobile/data/envoy_models.dart';
import 'package:mobile/l10n/app_strings.dart';
import 'package:mobile/features/agent_controls/oauth_authorizer.dart';
import 'package:mobile/routing/app_routes.dart';
import 'package:mobile/shared/envoy_button.dart';

import '../support/fake_envoy_api.dart';

Widget _app(FakeEnvoyApi api) => EnvoyApp(
  api: api,
  connectivity: const FakeConnectivity(true),
  tokenProvider: FakeProviderAccessTokenProvider(),
  initialRoute: AppRoutes.agentControls,
  sessionStore: memorySessionStore(),
);

Future<void> _pump(WidgetTester tester, FakeEnvoyApi api) async {
  tester.view.physicalSize = const Size(390, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_app(api));
  await tester.pumpAndSettle();
}

FakeEnvoyApi _seeded() => FakeEnvoyApi(
  friendships: [
    FakeEnvoyApi.friendship(
      id: 'fs-maya',
      otherId: 'acct-maya',
      counterpartDisplayName: 'Maya Lin',
      myWire: 'consented',
      otherWire: 'consented',
      status: 'active',
    ),
  ],
);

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

  testWidgets('deny-by-default stated once, short labels beside rule-less', (
    tester,
  ) async {
    await _pump(tester, _seeded());

    expect(find.text(AppStrings.controlsDefaultDenyNotice), findsOneWidget);
    for (final category in [
      AppStrings.categoryMessaging,
      AppStrings.categoryScheduling,
      AppStrings.categoryDataSharing,
      AppStrings.categoryPurchases,
    ]) {
      expect(find.text(AppStrings.noRuleForCategory(category)), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('saved rules show Add rule; editor opens only on demand', (
    tester,
  ) async {
    await _pump(tester, _seeded());

    expect(find.text(AppStrings.addRuleAction), findsOneWidget);
    expect(find.text(AppStrings.policyEditorHeading), findsNothing);
    expect(find.text(AppStrings.policyCategoryLegend), findsNothing);

    await tester.tap(find.text(AppStrings.addRuleAction));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.policyEditorHeading), findsOneWidget);
    expect(find.text(AppStrings.addRuleAction), findsNothing);
    expect(find.text(AppStrings.policyCategoryLegend), findsOneWidget);
    expect(find.textContaining('Editing:'), findsNothing);

    await tester.tap(find.text(AppStrings.cancelRuleEditAction));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.policyEditorHeading), findsNothing);
    expect(find.text(AppStrings.addRuleAction), findsOneWidget);
  });

  testWidgets('editing a saved rule opens the editor in place and updates it', (
    tester,
  ) async {
    final api = _seeded()
      ..policyRules = [
        FakeEnvoyApi.policyRule(
          id: 'rule-1',
          category: 'scheduling',
          effect: 'allow',
        ),
      ];
    await _pump(tester, api);

    await tester.tap(find.text(AppStrings.categoryScheduling));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.policyEditorEditHeading), findsOneWidget);
    expect(find.text(AppStrings.addRuleAction), findsNothing);
    expect(find.textContaining('Editing:'), findsNothing);

    await tester.tap(find.text(AppStrings.effectDeny));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.saveControlsAction));
    await tester.pumpAndSettle();

    expect(api.updatedRules, hasLength(1));
    expect(api.updatedRules.single.$1, 'rule-1');
    expect(api.updatedRules.single.$2.effect, PolicyRuleEffect.deny);
    expect(find.text(AppStrings.policyEditorEditHeading), findsNothing);
  });

  testWidgets('per-purchase limit hint is an amount, not the currency code', (
    tester,
  ) async {
    await _pump(tester, _seeded());

    final amount = tester.widget<TextField>(
      find.byKey(const ValueKey('spend-limit-amount')),
    );
    final currency = tester.widget<TextField>(
      find.byKey(const ValueKey('spend-limit-currency')),
    );
    expect(amount.decoration?.hintText, AppStrings.spendAmountHint);
    expect(amount.decoration?.hintText, isNot(AppStrings.currencyHint));
    expect(currency.decoration?.hintText, AppStrings.currencyHint);
  });

  testWidgets('save persists spend limit and response design', (tester) async {
    final api = _seeded();
    await _pump(tester, api);

    await tester.enterText(
      find.byKey(const ValueKey('spend-limit-amount')),
      '25.50',
    );
    await tester.enterText(
      find.byKey(const ValueKey('spend-limit-currency')),
      'USD',
    );
    await tester.enterText(
      find.byKey(const ValueKey('response-design')),
      'Warm and brief',
    );
    await tester.tap(find.text(AppStrings.saveControlsAction));
    await tester.pumpAndSettle();

    expect(api.spendLimitMinor, 2550);
    expect(api.spendCurrency, 'USD');
    expect(api.responseDesignText, 'Warm and brief');
    expect(find.text(AppStrings.controlsSaved), findsOneWidget);
  });

  testWidgets('scoped rule saves with friend scope and effect', (tester) async {
    final api = _seeded();
    await _pump(tester, api);

    await tester.tap(find.text(AppStrings.addRuleAction));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.scopeFriend));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('policy-scope-friend')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Maya Lin').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.effectDeny));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.saveControlsAction));
    await tester.pumpAndSettle();

    expect(api.createdRules.length, 1);
    expect(api.createdRules.single.scopeType, PolicyRuleScopeType.friend);
    expect(api.createdRules.single.scopeAccountId, 'acct-maya');
    expect(api.createdRules.single.effect, PolicyRuleEffect.deny);
    expect(api.createdRules.single.scopeFriendGroupId, isNull);
  });

  testWidgets('conflict error surfaces and keeps the edits', (tester) async {
    final api = _seeded()
      ..policyFailures.add(
        const EnvoyApiException(
          statusCode: 409,
          code: 'conflict',
          message: 'Rule overlaps.',
        ),
      );
    await _pump(tester, api);

    await tester.enterText(
      find.byKey(const ValueKey('response-design')),
      'Plain and direct',
    );
    await tester.tap(find.text(AppStrings.addRuleAction));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.effectAllow));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.saveControlsAction));
    await tester.pumpAndSettle();

    expect(find.textContaining(AppStrings.controlsConflict), findsOneWidget);
    final design = tester.widget<TextField>(
      find.byKey(const ValueKey('response-design')),
    );
    expect(design.controller!.text, 'Plain and direct');
    expect(find.text(AppStrings.policyEditorHeading), findsOneWidget);
    expect(api.policyRules, isEmpty);
  });

  testWidgets('connect runs system-browser OAuth then C-045', (tester) async {
    final api = _seeded();
    await _pump(tester, api);

    await tester.tap(find.text(AppStrings.connectAccountAction));
    await tester.pumpAndSettle();

    expect(api.oauthAttempts, 1);
    expect(api.oauthProviders.single, ConnectedAccountProvider.google);
    expect(api.connectAttempts.length, 1);
    expect(
      api.connectAttempts.single.provider,
      ConnectedAccountProvider.google,
    );
    expect(api.connectAttempts.single.authorizationCode, 'auth-code-123');
    expect(api.connectAttempts.single.codeVerifier, 'code-verifier-123');
    expect(
      api.connectAttempts.single.redirectUri,
      'com.example.mobile:/oauthredirect',
    );
    expect(api.connectedAccounts.length, 1);
    expect(find.textContaining('me@gmail.com'), findsOneWidget);
    expect(find.text(AppStrings.connectDone), findsOneWidget);
  });

  testWidgets('Microsoft provider choice reaches C-045', (tester) async {
    final api = _seeded();
    await _pump(tester, api);

    await tester.tap(find.text(AppStrings.providerMicrosoft));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.connectAccountAction));
    await tester.pumpAndSettle();

    expect(api.oauthProviders.single, ConnectedAccountProvider.microsoft);
    expect(
      api.connectAttempts.single.provider,
      ConnectedAccountProvider.microsoft,
    );
    expect(api.connectAttempts.single.codeVerifier, 'code-verifier-123');
    expect(
      api.connectAttempts.single.redirectUri,
      'com.example.mobile:/oauthredirect',
    );
    expect(find.textContaining('me@outlook.com'), findsOneWidget);
  });

  testWidgets('connect failure surfaces the contract error', (tester) async {
    final api = _seeded()
      ..connectFailures.add(
        const EnvoyApiException(
          statusCode: 404,
          code: 'not_found',
          message: 'Connected accounts are not available yet.',
        ),
      );
    await _pump(tester, api);

    await tester.tap(find.text(AppStrings.connectAccountAction));
    await tester.pumpAndSettle();

    expect(api.oauthAttempts, 1);
    expect(api.connectAttempts.length, 1);
    expect(
      api.connectAttempts.single.provider,
      ConnectedAccountProvider.google,
    );
    expect(
      find.textContaining('Connected accounts are not available yet.'),
      findsOneWidget,
    );
    expect(api.connectedAccounts, isEmpty);
  });

  testWidgets(
    'unconfigured provider shows explicit setup error, no wire call',
    (tester) async {
      final api = _seeded()..oauthConfigured = false;
      await _pump(tester, api);

      await tester.tap(find.text(AppStrings.connectAccountAction));
      await tester.pumpAndSettle();

      expect(api.oauthAttempts, 1);
      expect(api.connectAttempts, isEmpty);
      expect(api.connectedAccounts, isEmpty);
      expect(
        find.text(
          AppStrings.oauthSetupError(
            AppStrings.providerGoogle,
            'ENVOY_GOOGLE_OAUTH_CLIENT_ID, ENVOY_OAUTH_REDIRECT_URI',
          ),
        ),
        findsOneWidget,
      );
      expect(find.text(AppStrings.connectDone), findsNothing);
    },
  );

  testWidgets('server provider-setup failure renders setup error', (
    tester,
  ) async {
    final api = _seeded()
      ..connectFailures.add(
        const EnvoyApiException(
          statusCode: 500,
          code: 'provider_not_configured',
          message: 'Google OAuth is not configured on the Core Service.',
        ),
      );
    await _pump(tester, api);

    await tester.tap(find.text(AppStrings.connectAccountAction));
    await tester.pumpAndSettle();

    expect(api.connectedAccounts, isEmpty);
    expect(
      find.textContaining('Google setup couldn\'t complete'),
      findsOneWidget,
    );
    expect(find.textContaining('not configured'), findsOneWidget);
  });

  testWidgets('cancelled browser returns to idle, nothing connected', (
    tester,
  ) async {
    final api = _seeded()..oauthCancelled = true;
    await _pump(tester, api);

    await tester.tap(find.text(AppStrings.connectAccountAction));
    await tester.pumpAndSettle();

    expect(api.oauthAttempts, 1);
    expect(api.connectAttempts, isEmpty);
    expect(find.text(AppStrings.oauthCancelled), findsOneWidget);
    expect(api.connectedAccounts, isEmpty);
  });

  testWidgets('authorization failure makes no C-045 call', (tester) async {
    final api = _seeded()
      ..oauthFailure = const OAuthAuthorizationException('denied');
    await _pump(tester, api);

    await tester.tap(find.text(AppStrings.connectAccountAction));
    await tester.pumpAndSettle();

    expect(api.oauthAttempts, 1);
    expect(api.connectAttempts, isEmpty);
    expect(find.text(AppStrings.oauthLaunchError), findsOneWidget);
  });

  testWidgets('connect success lists the account; disconnect confirms', (
    tester,
  ) async {
    final api = _seeded();
    await _pump(tester, api);

    await tester.tap(find.text(AppStrings.connectAccountAction));
    await tester.pumpAndSettle();

    expect(api.connectedAccounts.length, 1);
    expect(find.textContaining('me@gmail.com'), findsOneWidget);

    await tester.tap(find.text(AppStrings.disconnectAccountAction));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.disconnectConfirmTitle), findsOneWidget);

    await tester.tap(find.text(AppStrings.disconnectAccountAction).last);
    await tester.pumpAndSettle();

    expect(api.disconnectAttempts.length, 1);
    expect(api.connectedAccounts.single.status, ConnectedAccountStatus.revoked);
    expect(find.text(AppStrings.disconnectDone), findsOneWidget);
  });

  testWidgets('offline cached controls stay readable; saves disabled', (
    tester,
  ) async {
    final api = _seeded()
      ..connectedAccounts = [
        FakeEnvoyApi.connectedAccount(id: 'acct-1', label: 'me@gmail.com'),
      ]
      ..controlsFailures.add(const EnvoyOfflineException());
    await _pump(tester, api);

    expect(find.textContaining('me@gmail.com'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('response-design')),
      'Plain and direct',
    );
    await tester.tap(find.text(AppStrings.saveControlsAction));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.controlsOfflineBanner), findsOneWidget);
    expect(find.textContaining('me@gmail.com'), findsOneWidget);
    final design = tester.widget<TextField>(
      find.byKey(const ValueKey('response-design')),
    );
    expect(design.controller!.text, 'Plain and direct');
    expect(design.enabled, isFalse);
    final save = tester.widget<EnvoyButton>(
      find.widgetWithText(EnvoyButton, AppStrings.saveControlsAction),
    );
    expect(save.onPressed, isNull);
  });

  testWidgets('offline initial load shows only the offline banner', (
    tester,
  ) async {
    final api = _seeded()
      ..controlsPersistentError = const EnvoyOfflineException();
    await _pump(tester, api);

    expect(find.text(AppStrings.controlsOfflineBanner), findsOneWidget);
    expect(find.text(AppStrings.controlsLoadError), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fits the narrowest target (320px)', (tester) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(_seeded()));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.policyRulesHeading), findsOneWidget);
    expect(find.text(AppStrings.addRuleAction), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
