// Phase 4 gate rendered-state matrix (issue #114): screens 06, 08, and
// 09 in every declared state at the 390px and 320px targets in light
// and dark, with the real embedded fonts loaded and layout exceptions
// treated as failures. Like the Phase 1-3 gate matrices, these assert
// state presence, absence of layout exceptions, and the acceptance
// drill behavior; appearance was verified by rendering and viewing the
// look-screen captures of these states, never by golden assertions here
// (apps/mobile/AGENTS.md test scope).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app.dart';
import 'package:mobile/data/client/envoy_api.dart';
import 'package:mobile/data/envoy_models.dart';
import 'package:mobile/l10n/app_strings.dart';
import 'package:mobile/routing/app_routes.dart';
import 'package:mobile/shared/envoy_button.dart';

import '../support/fake_envoy_api.dart';

const _combos = <(double, Brightness)>[
  (390.0, Brightness.light),
  (390.0, Brightness.dark),
  (320.0, Brightness.light),
  (320.0, Brightness.dark),
];

const _serverError = EnvoyApiException(
  statusCode: 500,
  code: 'internal',
  message: 'boom',
);

String _at(double width, Brightness brightness) =>
    '${width.toInt()}px ${brightness.name}';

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
  try {
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  } catch (_) {
    // MaterialIcons ships with the engine in widget tests.
  }
}

void _setSurface(WidgetTester tester, double width, Brightness brightness) {
  tester.view.physicalSize = Size(width, 1800);
  tester.view.devicePixelRatio = 1.0;
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(
        disableAnimations: true,
        deterministicCursor: true,
      );
  addTearDown(() {
    tester.view.reset();
    tester.platformDispatcher.clearPlatformBrightnessTestValue();
    tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
  });
}

Widget _app(FakeEnvoyApi api, String route) => EnvoyApp(
  api: api,
  connectivity: const FakeConnectivity(true),
  tokenProvider: FakeProviderAccessTokenProvider(),
  initialRoute: route,
  sessionStore: memorySessionStore(),
);

void _expectNoException(WidgetTester tester, String label) {
  expect(tester.takeException(), isNull, reason: label);
}

FakeEnvoyApi _controlsPopulated() {
  return FakeEnvoyApi()
    ..friendships = [
      FakeEnvoyApi.friendship(
        id: 'fs-maya',
        otherId: 'acct-maya',
        counterpartDisplayName: 'Maya Lin',
        myWire: 'consented',
        otherWire: 'consented',
        status: 'active',
      ),
    ]
    ..policyRules = [
      FakeEnvoyApi.policyRule(
        id: 'rule-1',
        category: 'messaging',
        effect: 'allow',
      ),
      FakeEnvoyApi.policyRule(
        id: 'rule-2',
        category: 'scheduling',
        effect: 'allow',
      ),
    ]
    ..responseDesignText = 'Warm and brief, plain about dates.'
    ..spendLimitMinor = 2500
    ..spendCurrency = 'USD'
    ..connectedAccounts = [
      FakeEnvoyApi.connectedAccount(
        id: 'acct-1',
        provider: 'google',
        label: 'elena@vance.studio',
      ),
    ];
}

FakeEnvoyApi _approvalsPopulated() {
  return FakeEnvoyApi()
    ..connectedAccounts = [
      FakeEnvoyApi.connectedAccount(
        id: 'acct-1',
        provider: 'google',
        label: 'elena@gmail.com',
      ),
    ]
    ..connectedActions = [
      FakeEnvoyApi.connectedAction(
        id: 'ca-1',
        connectedAccountId: 'acct-1',
        approvalRequestId: 'appr-1',
        actionType: 'purchase',
        targetSummary: '3 seats at Flour + Water, Friday 7:30 PM',
        amountMinor: 4000,
        amountCurrency: 'USD',
      ),
    ]
    ..approvals = [
      FakeEnvoyApi.approval(
        id: 'appr-1',
        actionSummary: 'Pay reservation deposit for Friday dinner',
        counterpartyLabel: 'Flour + Water via Resy',
        actionCategory: 'purchases',
        actionType: 'purchase',
        amountMinor: 4000,
        amountCurrency: 'USD',
        approvalReason: 'overSpendLimit',
        requesterDisplayName: 'Elena Vance',
      ),
      FakeEnvoyApi.approval(
        id: 'appr-2',
        actionSummary: 'Share phone number with Jordan Kim',
        counterpartyLabel: "Jordan Kim's Personal Agent",
        actionCategory: 'dataSharing',
        actionType: 'other',
        approvalReason: 'highRisk',
        requesterDisplayName: 'Elena Vance',
      ),
    ];
}

FakeEnvoyApi _actionLogPopulated() {
  final api = FakeEnvoyApi();
  api.actionLogEntries = [
    FakeEnvoyApi.actionLogEntry(
      id: 'log-1',
      actorDisplayName: 'Elena Vance',
      summary: 'Paused 40.00 USD Flour + Water deposit for owner approval.',
      outcome: 'approvalRequired',
      undoStatus: 'notApplicable',
      approvalRequestId: 'appr-1',
      createdAt: DateTime(2026, 12, 20, 10, 0),
    ),
    FakeEnvoyApi.actionLogEntry(
      id: 'log-2',
      actorDisplayName: 'Elena Vance',
      summary:
          "Sent Friday 7:30 PM dinner proposal to Maya's & Samira's "
          'Personal Agents.',
      outcome: 'completed',
      undoStatus: 'available',
      friendThreadId: 'thread-1',
      createdAt: DateTime(2026, 12, 20, 9, 52),
    ),
    FakeEnvoyApi.actionLogEntry(
      id: 'log-3',
      actorDisplayName: 'Elena Vance',
      summary: 'Confirmed Friday 7:30 PM availability in Mission Dolores.',
      outcome: 'recorded',
      undoStatus: 'notApplicable',
      friendThreadId: 'thread-1',
      createdAt: DateTime(2026, 12, 20, 9, 45),
    ),
    FakeEnvoyApi.actionLogEntry(
      id: 'log-4',
      actorDisplayName: 'Elena Vance',
      summary:
          "Saved 'Prefers quiet boutique hotels near transit' to "
          'confirmed memory.',
      outcome: 'completed',
      undoStatus: 'unavailable',
      createdAt: DateTime(2026, 12, 19, 16, 0),
    ),
  ];
  return api;
}

Future<void> _openApproval(WidgetTester tester) async {
  await tester.tap(find.text('Pay reservation deposit for Friday dinner'));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(_loadRealFonts);

  // ---- Screen 06: Agent Controls (Visual Focus: owner controls form) ----
  group('screen 06 gate matrix', () {
    for (final (width, brightness) in _combos) {
      final at = _at(width, brightness);

      testWidgets('loading shows the form-region progress state $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final gate = Completer<void>();
        final api = _controlsPopulated()..listPolicyRulesGate = gate;
        await tester.pumpWidget(_app(api, AppRoutes.agentControls));
        await tester.pump();
        await tester.pump();
        expect(find.text(AppStrings.controlsLoading), findsOneWidget);
        expect(find.text(AppStrings.controlsDefaultDenyNotice), findsOneWidget);
        _expectNoException(tester, '06 loading $at');
        gate.complete();
        await tester.pumpAndSettle();
      });

      testWidgets('empty shows blank controls form and deny-by-default $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        await tester.pumpWidget(
          _app(FakeEnvoyApi(), AppRoutes.agentControls),
        );
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.controlsDefaultDenyNotice), findsOneWidget);
        expect(find.text(AppStrings.noPolicyRulesHeading), findsOneWidget);
        expect(
          find.text(AppStrings.noRuleForCategory(AppStrings.categoryMessaging)),
          findsOneWidget,
        );
        expect(find.text(AppStrings.spendLimitLabel), findsOneWidget);
        expect(find.text(AppStrings.responseDesignLabel), findsOneWidget);
        expect(find.text(AppStrings.noConnectedAccounts), findsOneWidget);
        expect(find.text(AppStrings.connectAccountAction), findsOneWidget);
        expect(find.text(AppStrings.saveControlsAction), findsOneWidget);
        _expectNoException(tester, '06 empty $at');
      });

      testWidgets('populated shows saved rules, limits, design and account $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        await tester.pumpWidget(
          _app(_controlsPopulated(), AppRoutes.agentControls),
        );
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.policyRulesHeading), findsOneWidget);
        expect(find.text(AppStrings.effectAllow), findsNWidgets(2));
        expect(find.text(AppStrings.spendLimitLabel), findsOneWidget);
        expect(
          find.text('Warm and brief, plain about dates.'),
          findsOneWidget,
        );
        expect(find.text('elena@vance.studio · Connected'), findsOneWidget);
        expect(find.text(AppStrings.connectAccountAction), findsOneWidget);
        expect(find.text(AppStrings.saveControlsAction), findsOneWidget);
        _expectNoException(tester, '06 populated $at');
      });

      testWidgets('error keeps the inline error with retry $at', (tester) async {
        _setSurface(tester, width, brightness);
        final api = _controlsPopulated()
          ..controlsPersistentError = _serverError;
        await tester.pumpWidget(_app(api, AppRoutes.agentControls));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.controlsLoadError), findsOneWidget);
        expect(find.text(AppStrings.retryAction), findsOneWidget);
        _expectNoException(tester, '06 error $at');
      });

      testWidgets('offline shows the offline banner without load error $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = _controlsPopulated()
          ..controlsPersistentError = const EnvoyOfflineException();
        await tester.pumpWidget(_app(api, AppRoutes.agentControls));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.controlsOfflineBanner), findsOneWidget);
        expect(find.text(AppStrings.controlsLoadError), findsNothing);
        _expectNoException(tester, '06 offline $at');
      });

      testWidgets('offline cached keeps edits readable and saving paused $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = _controlsPopulated()
          ..controlsFailures.add(const EnvoyOfflineException());
        await tester.pumpWidget(_app(api, AppRoutes.agentControls));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('response-design')),
          'Plain and direct',
        );
        await tester.pump();
        await tester.ensureVisible(find.text(AppStrings.saveControlsAction));
        await tester.pumpAndSettle();
        await tester.tap(find.text(AppStrings.saveControlsAction));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.controlsOfflineBanner), findsOneWidget);
        expect(find.text('Plain and direct'), findsOneWidget);
        final save = tester.widget<EnvoyButton>(
          find.widgetWithText(EnvoyButton, AppStrings.saveControlsAction),
        );
        expect(save.onPressed, isNull);
        _expectNoException(tester, '06 offline cached $at');
      });

      testWidgets('conflict surfaces inline and keeps unsaved edits $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = _controlsPopulated()
          ..controlsFailures.add(
            const EnvoyApiException(
              statusCode: 409,
              code: 'conflict',
              message: 'Rule overlaps.',
            ),
          );
        await tester.pumpWidget(_app(api, AppRoutes.agentControls));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('response-design')),
          'Plain and direct',
        );
        await tester.pump();
        await tester.ensureVisible(find.text(AppStrings.saveControlsAction));
        await tester.pumpAndSettle();
        await tester.tap(find.text(AppStrings.saveControlsAction));
        await tester.pumpAndSettle();
        expect(
          find.textContaining(AppStrings.controlsConflict),
          findsOneWidget,
        );
        expect(find.text('Plain and direct'), findsOneWidget);
        _expectNoException(tester, '06 conflict $at');
      });

      testWidgets('provider setup error names setup and connects nothing $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = _controlsPopulated()..oauthConfigured = false;
        await tester.pumpWidget(_app(api, AppRoutes.agentControls));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text(AppStrings.connectAccountAction));
        await tester.pumpAndSettle();
        await tester.tap(find.text(AppStrings.connectAccountAction));
        await tester.pumpAndSettle();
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
        expect(api.connectedAccounts, hasLength(1));
        _expectNoException(tester, '06 oauth setup $at');
      });
    }
  });

  // ---- Screen 08: Approvals (Visual Focus: pending request list) ----
  group('screen 08 gate matrix', () {
    for (final (width, brightness) in _combos) {
      final at = _at(width, brightness);

      testWidgets('loading shows the list-region progress state $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final gate = Completer<void>();
        final api = _approvalsPopulated()..listApprovalsGate = gate;
        await tester.pumpWidget(_app(api, AppRoutes.approvals));
        await tester.pump();
        await tester.pump();
        expect(find.text(AppStrings.approvalsLoading), findsOneWidget);
        _expectNoException(tester, '08 loading $at');
        gate.complete();
        await tester.pumpAndSettle();
      });

      testWidgets('empty shows illustration and action log action $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        await tester.pumpWidget(_app(FakeEnvoyApi(), AppRoutes.approvals));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.approvalsEmptyHeading), findsOneWidget);
        expect(find.text(AppStrings.approvalsEmptyBody), findsOneWidget);
        expect(
          find.text(AppStrings.openActionLogFromApprovals),
          findsOneWidget,
        );
        _expectNoException(tester, '08 empty $at');
      });

      testWidgets('populated lists pending requests with count $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        await tester.pumpWidget(
          _app(_approvalsPopulated(), AppRoutes.approvals),
        );
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.pendingRequestsHeading), findsOneWidget);
        expect(find.text(AppStrings.pendingCount(2)), findsOneWidget);
        expect(
          find.text('Pay reservation deposit for Friday dinner'),
          findsOneWidget,
        );
        expect(
          find.text('Share phone number with Jordan Kim'),
          findsOneWidget,
        );
        _expectNoException(tester, '08 populated $at');
      });

      testWidgets('error shows inline error with retry $at', (tester) async {
        _setSurface(tester, width, brightness);
        final api = _approvalsPopulated()
          ..approvalsPersistentError = _serverError;
        await tester.pumpWidget(_app(api, AppRoutes.approvals));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.approvalsLoadError), findsOneWidget);
        expect(find.text(AppStrings.retryAction), findsOneWidget);
        _expectNoException(tester, '08 error $at');
      });

      testWidgets('offline shows the offline banner without load error $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = _approvalsPopulated()
          ..approvalsPersistentError = const EnvoyOfflineException();
        await tester.pumpWidget(_app(api, AppRoutes.approvals));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.approvalsOfflineBanner), findsOneWidget);
        expect(find.text(AppStrings.approvalsLoadError), findsNothing);
        _expectNoException(tester, '08 offline $at');
      });

      testWidgets('offline cached keeps requests readable and decisions paused $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = _approvalsPopulated()
          ..approvalFailures.add(const EnvoyOfflineException());
        await tester.pumpWidget(_app(api, AppRoutes.approvals));
        await tester.pumpAndSettle();
        await _openApproval(tester);
        await tester.tap(find.text(AppStrings.approveAction).first);
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.decisionOffline), findsOneWidget);
        await tester.tap(find.text(AppStrings.cancelDecisionAction));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.approvalsOfflineBanner), findsOneWidget);
        expect(
          find.text('Pay reservation deposit for Friday dinner'),
          findsOneWidget,
        );
        _expectNoException(tester, '08 offline cached $at');
      });

      testWidgets('decision sheet opens and blocks until decided or cancelled $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        await tester.pumpWidget(
          _app(_approvalsPopulated(), AppRoutes.approvals),
        );
        await tester.pumpAndSettle();
        await _openApproval(tester);
        expect(find.text(AppStrings.approvalSheetPill), findsOneWidget);
        expect(find.text(AppStrings.approvalSheetHeading), findsOneWidget);
        expect(find.text(AppStrings.approveAction), findsOneWidget);
        expect(find.text(AppStrings.denyAction), findsOneWidget);
        expect(find.text(AppStrings.cancelDecisionAction), findsOneWidget);
        expect(find.text(AppStrings.approvalActionLabel), findsOneWidget);
        expect(find.text(AppStrings.approvalTargetAccountLabel), findsOneWidget);
        _expectNoException(tester, '08 sheet $at');
      });

      testWidgets('sheet error stays pending and keeps the error inside $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = _approvalsPopulated()
          ..approvalFailures.add(
            const EnvoyApiException(
              statusCode: 409,
              code: 'conflict',
              message: 'Already decided.',
            ),
          );
        await tester.pumpWidget(_app(api, AppRoutes.approvals));
        await tester.pumpAndSettle();
        await _openApproval(tester);
        await tester.tap(find.text(AppStrings.approveAction).first);
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.decisionError), findsOneWidget);
        expect(api.approvals.first.status, ApprovalRequestStatus.pending);
        expect(find.text(AppStrings.approvalSheetHeading), findsOneWidget);
        _expectNoException(tester, '08 sheet error $at');
      });

      testWidgets('decision shows recorded outcome and closes the sheet $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        await tester.pumpWidget(
          _app(_approvalsPopulated(), AppRoutes.approvals),
        );
        await tester.pumpAndSettle();
        await _openApproval(tester);
        await tester.tap(find.text(AppStrings.denyAction).first);
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.decisionSavedDenied), findsOneWidget);
        _expectNoException(tester, '08 decided $at');
      });

      testWidgets('approved action shows its execution result notice $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = _approvalsPopulated()
          ..connectedActions = [
            FakeEnvoyApi.connectedAction(
              id: 'ca-2',
              approvalRequestId: 'appr-1',
              status: 'executed',
              resultSummary: 'Booking confirmed',
            ),
          ];
        await tester.pumpWidget(_app(api, AppRoutes.approvals));
        await tester.pumpAndSettle();
        await _openApproval(tester);
        await tester.tap(find.text(AppStrings.approveAction).first);
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.executionCompletedNote), findsOneWidget);
        _expectNoException(tester, '08 execution notice $at');
      });
    }
  });

  // ---- Screen 09: Action Log (Visual Focus: entries/outcome/undo) ----
  group('screen 09 gate matrix', () {
    for (final (width, brightness) in _combos) {
      final at = _at(width, brightness);

      testWidgets('loading shows the list-region progress state $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final gate = Completer<void>();
        final api = _actionLogPopulated()..listActionLogGate = gate;
        await tester.pumpWidget(_app(api, AppRoutes.actionLog));
        await tester.pump();
        await tester.pump();
        expect(find.text(AppStrings.actionLogLoading), findsOneWidget);
        _expectNoException(tester, '09 loading $at');
        gate.complete();
        await tester.pumpAndSettle();
      });

      testWidgets('empty shows the no-action-log route and start session $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        await tester.pumpWidget(_app(FakeEnvoyApi(), AppRoutes.actionLog));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.actionLogEmptyHeading), findsOneWidget);
        expect(find.text(AppStrings.actionLogEmptyBody), findsOneWidget);
        expect(
          find.text(AppStrings.startSessionFromActionLog),
          findsOneWidget,
        );
        _expectNoException(tester, '09 empty $at');
      });

      testWidgets('populated lists newest first with inline detail and pill states $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        await tester.pumpWidget(
          _app(_actionLogPopulated(), AppRoutes.actionLog),
        );
        await tester.pumpAndSettle();
        final newest = tester.getTopLeft(
          find
              .textContaining('Paused 40.00 USD Flour + Water deposit')
              .first,
        );
        final older = tester.getTopLeft(
          find
              .textContaining(
                'Sent Friday 7:30 PM dinner proposal',
              )
              .first,
        );
        expect(newest.dy, lessThan(older.dy));
        expect(find.text(AppStrings.actionLogDetailHeading), findsOneWidget);
        await tester.tap(
          find
              .textContaining('Sent Friday 7:30 PM dinner proposal')
              .first,
        );
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.actionLogUndoAction), findsOneWidget);
        expect(
          find.text(AppStrings.actionLogUndoAvailablePill),
          findsWidgets,
        );
        expect(find.text(AppStrings.actionLogOutcomeCompleted), findsWidgets);
        _expectNoException(tester, '09 populated $at');
      });

      testWidgets('error shows inline retry and keeps the original view $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = FakeEnvoyApi()
          ..actionLogPersistentError = _serverError;
        await tester.pumpWidget(_app(api, AppRoutes.actionLog));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.actionLogLoadError), findsOneWidget);
        expect(find.text(AppStrings.retryAction), findsOneWidget);
        _expectNoException(tester, '09 error $at');
      });

      testWidgets('offline shows the offline banner without load error $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = FakeEnvoyApi()
          ..actionLogPersistentError = const EnvoyOfflineException();
        await tester.pumpWidget(_app(api, AppRoutes.actionLog));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.actionLogOfflineBanner), findsOneWidget);
        expect(find.text(AppStrings.actionLogLoadError), findsNothing);
        _expectNoException(tester, '09 offline $at');
      });

      testWidgets('offline cached keeps entries readable and disables undo $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = _actionLogPopulated()
          ..undoFailures.add(const EnvoyOfflineException());
        await tester.pumpWidget(_app(api, AppRoutes.actionLog));
        await tester.pumpAndSettle();
        await tester.tap(
          find
              .textContaining('Sent Friday 7:30 PM dinner proposal')
              .first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(AppStrings.actionLogUndoAction));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.actionLogOfflineBanner), findsOneWidget);
        expect(
          find.textContaining('Sent Friday 7:30 PM dinner proposal'),
          findsWidgets,
        );
        final undo = tester.widget<EnvoyButton>(
          find.widgetWithText(EnvoyButton, AppStrings.actionLogUndoAction),
        );
        expect(undo.onPressed, isNull);
        _expectNoException(tester, '09 offline cached $at');
      });

      testWidgets('undo appends entry and leaves original visible $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = _actionLogPopulated();
        await tester.pumpWidget(_app(api, AppRoutes.actionLog));
        await tester.pumpAndSettle();
        await tester.tap(
          find
              .textContaining('Sent Friday 7:30 PM dinner proposal')
              .first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(AppStrings.actionLogUndoAction));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.actionLogUndoDone), findsOneWidget);
        expect(
          find.textContaining('Sent Friday 7:30 PM dinner proposal'),
          findsWidgets,
        );
        expect(
          find.textContaining('Undid:'),
          findsOneWidget,
        );
        expect(find.text(AppStrings.actionLogUndonePill), findsWidgets);
        _expectNoException(tester, '09 undone $at');
      });

      testWidgets('failed undo appends failure and keeps original unchanged $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = _actionLogPopulated()..undoFailures.add(_serverError);
        await tester.pumpWidget(_app(api, AppRoutes.actionLog));
        await tester.pumpAndSettle();
        await tester.tap(
          find
              .textContaining('Sent Friday 7:30 PM dinner proposal')
              .first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(AppStrings.actionLogUndoAction));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.actionLogUndoError), findsOneWidget);
        expect(
          find.textContaining('Sent Friday 7:30 PM dinner proposal'),
          findsWidgets,
        );
        _expectNoException(tester, '09 undo failure $at');
      });

      testWidgets('unavailable undo states it and disables the action $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        await tester.pumpWidget(
          _app(_actionLogPopulated(), AppRoutes.actionLog),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find
              .textContaining(
                "Saved 'Prefers quiet boutique hotels",
              )
              .first,
        );
        await tester.pumpAndSettle();
        expect(
          find.text(AppStrings.actionLogUndoUnavailable),
          findsOneWidget,
        );
        final undo = tester.widget<EnvoyButton>(
          find.widgetWithText(EnvoyButton, AppStrings.actionLogUndoAction),
        );
        expect(undo.onPressed, isNull);
        _expectNoException(tester, '09 undo unavailable $at');
      });
    }
  });
}
