// Screen 08 state tests (issue #46, FEAT-007): empty state
// renders the regenerated no-approval-requests art; opening a
// request shows the exact action; denying records C-043 and the
// request leaves the pending list; a failed decision stays
// inside the sheet with the request still pending.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app.dart';
import 'package:mobile/data/client/envoy_api.dart';
import 'package:mobile/data/envoy_models.dart';
import 'package:mobile/l10n/app_strings.dart';
import 'package:mobile/routing/app_routes.dart';
import 'package:mobile/shared/shell_scaffold.dart';
import 'package:mobile/theme/envoy_tokens.dart';

import '../support/fake_envoy_api.dart';

Widget _app(FakeEnvoyApi api) => EnvoyApp(
  api: api,
  connectivity: const FakeConnectivity(true),
  tokenProvider: FakeProviderAccessTokenProvider(),
  initialRoute: AppRoutes.approvals,
  sessionStore: memorySessionStore(),
);

Future<void> _pump(WidgetTester tester, FakeEnvoyApi api) async {
  tester.view.physicalSize = const Size(390, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_app(api));
  await tester.pumpAndSettle();
}

FakeEnvoyApi _seeded() => FakeEnvoyApi()
  ..approvals = [
    FakeEnvoyApi.approval(
      id: 'appr-1',
      actionSummary: 'Book Riverside Hall for Saturday',
      counterpartyLabel: 'Riverside Hall',
      amountMinor: 12000,
      amountCurrency: 'USD',
      approvalReason: 'overSpendLimit',
      requesterDisplayName: 'Elena Vance',
    ),
  ];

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

  testWidgets('empty state renders the no-approvals art', (tester) async {
    await _pump(tester, FakeEnvoyApi());

    expect(find.byType(EnvoyAssetImage), findsOneWidget);
    expect(find.text(AppStrings.approvalsEmptyHeading), findsOneWidget);
    expect(find.text(AppStrings.openActionLogFromApprovals), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('each request card has one open affordance', (tester) async {
    final api = _seeded();
    await _pump(tester, api);

    // The list already states pending at header level, so cards do not
    // repeat a status pill and do not add a second open button beside the
    // tappable card.
    expect(find.text(AppStrings.pendingApprovalPill), findsNothing);
    expect(
      find.widgetWithText(EnvoyButton, AppStrings.openApprovalRequestAction),
      findsNothing,
    );
    expect(find.text('Counterparty: Riverside Hall'), findsNothing);
    expect(
      find.text(AppStrings.approvalRequestedBy('Elena Vance')),
      findsOneWidget,
    );

    await tester.tap(find.text('Book Riverside Hall for Saturday'));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.approvalSheetHeading), findsOneWidget);
    expect(find.text(AppStrings.approvalSheetBody), findsOneWidget);
  });

  testWidgets('card shows amount prominently and gate reason with kind', (
    tester,
  ) async {
    await _pump(tester, _seeded());

    final amount = tester.widget<Text>(find.text('120.00 USD'));
    expect(amount.style?.fontSize, EnvoyTypography.heading.fontSize);
    expect(
      find.text(
        AppStrings.approvalKindWithReason(
          AppStrings.actionPurchase,
          AppStrings.approvalReasonOverSpendLimit,
        ),
      ),
      findsOneWidget,
    );
  });

  testWidgets('sheet shows requester, gate reason, and spend-limit warning', (
    tester,
  ) async {
    await _pump(tester, _seeded());

    await tester.tap(find.text('Book Riverside Hall for Saturday'));
    await tester.pumpAndSettle();

    // Requester line appears on both the list card and inside the sheet.
    expect(
      find.text(AppStrings.approvalRequestedBy('Elena Vance')),
      findsNWidgets(2),
    );
    expect(find.text(AppStrings.approvalGateReasonLabel), findsOneWidget);
    expect(find.text(AppStrings.approvalReasonOverSpendLimit), findsOneWidget);
    expect(find.text(AppStrings.approvalSpendLimitWarning), findsOneWidget);
  });

  testWidgets(
    'high-risk and contract reasons render; spend warning only for limit',
    (tester) async {
      final api = FakeEnvoyApi()
        ..approvals = [
          FakeEnvoyApi.approval(
            id: 'appr-high',
            actionSummary: 'Share phone number with Jordan Kim',
            counterpartyLabel: "Jordan Kim's personal agent",
            actionCategory: 'dataSharing',
            actionType: 'other',
            approvalReason: 'highRisk',
            requesterDisplayName: 'Elena Vance',
          ),
          FakeEnvoyApi.approval(
            id: 'appr-contract',
            actionSummary: 'Sign venue rental contract',
            counterpartyLabel: 'Riverside Hall',
            actionCategory: 'dataSharing',
            actionType: 'contract',
            approvalReason: 'contract',
            requesterDisplayName: 'Elena Vance',
          ),
        ];
      await _pump(tester, api);

      expect(
        find.textContaining(AppStrings.approvalReasonHighRisk),
        findsOneWidget,
      );
      expect(
        find.textContaining(AppStrings.approvalReasonContract),
        findsOneWidget,
      );
      expect(find.text(AppStrings.approvalSpendLimitWarning), findsNothing);

      await tester.tap(find.text('Share phone number with Jordan Kim'));
      await tester.pumpAndSettle();
      expect(find.text(AppStrings.approvalReasonHighRisk), findsOneWidget);
      expect(find.text(AppStrings.approvalSpendLimitWarning), findsNothing);
    },
  );

  testWidgets('absent approvalReason renders kind with no gate reason', (
    tester,
  ) async {
    final api = FakeEnvoyApi()
      ..approvals = [
        FakeEnvoyApi.approval(
          id: 'appr-plain',
          actionSummary: 'Share phone number with Jordan Kim',
          counterpartyLabel: "Jordan Kim's personal agent",
          actionCategory: 'dataSharing',
          actionType: 'other',
          requesterDisplayName: 'Elena Vance',
        ),
      ];
    await _pump(tester, api);

    expect(find.text('Action · Data sharing'), findsOneWidget);
    expect(find.text(AppStrings.approvalSpendLimitWarning), findsNothing);

    await tester.tap(find.text('Share phone number with Jordan Kim'));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.approvalGateReasonLabel), findsNothing);
    expect(find.text(AppStrings.approvalSpendLimitWarning), findsNothing);
  });

  testWidgets('sheet shows the exact action; deny records C-043', (
    tester,
  ) async {
    final api = _seeded();
    await _pump(tester, api);

    expect(find.text('Book Riverside Hall for Saturday'), findsOneWidget);
    expect(find.textContaining('120.00 USD'), findsOneWidget);

    await tester.tap(find.text('Book Riverside Hall for Saturday'));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.approvalSheetHeading), findsOneWidget);
    await tester.tap(find.text(AppStrings.denyAction).first);
    await tester.pumpAndSettle();

    expect(api.approvalDecisions, [('appr-1', ApprovalRequestStatus.denied)]);
    expect(find.text(AppStrings.decisionSavedDenied), findsOneWidget);
    expect(api.approvals.single.status, ApprovalRequestStatus.denied);

    await tester.tap(find.text(AppStrings.closeAction));
    await tester.pumpAndSettle();
    // No pending request remains in the list.
    expect(find.text(AppStrings.approvalsEmptyHeading), findsOneWidget);
  });

  testWidgets('failed decision stays in sheet; request stays pending', (
    tester,
  ) async {
    final api = _seeded()
      ..approvalFailures.add(
        const EnvoyApiException(
          statusCode: 409,
          code: 'conflict',
          message: 'Already decided.',
        ),
      );
    await _pump(tester, api);

    await tester.tap(find.text('Book Riverside Hall for Saturday'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.approveAction).first);
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.decisionError), findsOneWidget);
    expect(api.approvals.single.status, ApprovalRequestStatus.pending);

    // Dismissing the sheet leaves the pending row untouched.
    await tester.tap(find.text(AppStrings.cancelDecisionAction));
    await tester.pumpAndSettle();
    expect(find.text('Book Riverside Hall for Saturday'), findsOneWidget);
  });

  testWidgets(
    'sheet shows connected action type, target account, cost and details',
    (tester) async {
      final api = FakeEnvoyApi()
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
            actionSummary: 'Pay 40.00 USD reservation deposit',
            counterpartyLabel: 'Flour + Water via Resy',
            actionCategory: 'purchases',
            actionType: 'purchase',
            amountMinor: 4000,
            amountCurrency: 'USD',
          ),
        ];
      await _pump(tester, api);

      await tester.tap(find.text('Pay 40.00 USD reservation deposit'));
      await tester.pumpAndSettle();

      expect(find.text(AppStrings.approvalActionLabel), findsOneWidget);
      expect(find.text(AppStrings.approvalTargetAccountLabel), findsOneWidget);
      expect(find.text('elena@gmail.com · Google'), findsOneWidget);
      expect(find.text(AppStrings.approvalDetailsLabel), findsOneWidget);
      expect(
        find.text('3 seats at Flour + Water, Friday 7:30 PM'),
        findsOneWidget,
      );
      expect(find.textContaining('40.00 USD'), findsWidgets);
    },
  );

  testWidgets('approval records decision and shows execution result', (
    tester,
  ) async {
    final api = _seeded()
      ..connectedActions = [
        FakeEnvoyApi.connectedAction(
          id: 'ca-2',
          approvalRequestId: 'appr-1',
          status: 'executed',
          resultSummary: 'Booking confirmed',
        ),
      ];
    await _pump(tester, api);

    await tester.tap(find.text('Book Riverside Hall for Saturday'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.approveAction).first);
    await tester.pumpAndSettle();

    expect(api.approvalDecisions, [('appr-1', ApprovalRequestStatus.approved)]);
    expect(find.text(AppStrings.executionCompletedNote), findsOneWidget);
  });

  testWidgets('offline cached requests stay readable; decisions disabled', (
    tester,
  ) async {
    final api = _seeded()..approvalFailures.add(const EnvoyOfflineException());
    await _pump(tester, api);

    await tester.tap(find.text('Book Riverside Hall for Saturday'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.approveAction).first);
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.decisionOffline), findsOneWidget);
    expect(api.approvals.single.status, ApprovalRequestStatus.pending);

    await tester.tap(find.text(AppStrings.cancelDecisionAction));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.approvalsOfflineBanner), findsOneWidget);
    expect(find.text('Book Riverside Hall for Saturday'), findsOneWidget);
    await tester.tap(find.text('Book Riverside Hall for Saturday'));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.approvalSheetHeading), findsNothing);
  });

  testWidgets('offline initial load shows only the offline banner', (
    tester,
  ) async {
    final api = FakeEnvoyApi()
      ..approvalsPersistentError = const EnvoyOfflineException();
    await _pump(tester, api);

    expect(find.text(AppStrings.approvalsOfflineBanner), findsOneWidget);
    expect(find.text(AppStrings.approvalsLoadError), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fits the narrowest target (320px)', (tester) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(_seeded()));
    await tester.pumpAndSettle();

    expect(find.text('Book Riverside Hall for Saturday'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
