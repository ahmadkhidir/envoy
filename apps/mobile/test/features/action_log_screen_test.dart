// Screen 09 Action Log state tests (issue #113, FEAT-008/FEAT-009,
// C-049..C-051): newest-first list, inline detail, undo appending,
// unavailable-undo explanation, empty illustration with start action,
// loading/error/offline/undo-failure states, and exits from detail.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app.dart';
import 'package:mobile/data/client/envoy_api.dart';
import 'package:mobile/l10n/app_strings.dart';
import 'package:mobile/routing/app_routes.dart';
import 'package:mobile/shared/envoy_button.dart';
import 'package:mobile/shared/shell_scaffold.dart';

import '../support/fake_envoy_api.dart';

Widget _app(FakeEnvoyApi api) => EnvoyApp(
  api: api,
  connectivity: const FakeConnectivity(true),
  tokenProvider: FakeProviderAccessTokenProvider(),
  initialRoute: AppRoutes.actionLog,
  sessionStore: memorySessionStore(),
);

Future<void> _pump(WidgetTester tester, FakeEnvoyApi api) async {
  tester.view.physicalSize = const Size(390, 1800);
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

const _serverError = EnvoyApiException(
  statusCode: 500,
  code: 'internal',
  message: 'boom',
);

FakeEnvoyApi _seeded() {
  final api = FakeEnvoyApi();
  // Deliberately unsorted: the screen must show newest first.
  api.actionLogEntries = [
    FakeEnvoyApi.actionLogEntry(
      id: 'log-recorded',
      actorDisplayName: 'Elena Vance',
      summary: 'Confirmed Friday 7:30 PM availability in Mission Dolores.',
      outcome: 'recorded',
      undoStatus: 'notApplicable',
      friendThreadId: 'thread-1',
      createdAt: DateTime(2026, 12, 20, 9, 40),
    ),
    FakeEnvoyApi.actionLogEntry(
      id: 'log-undoable',
      actorDisplayName: 'Elena Vance',
      summary: 'Sent Friday 7:30 PM dinner proposal to Maya.',
      outcome: 'completed',
      undoStatus: 'available',
      friendThreadId: 'thread-1',
      createdAt: DateTime(2026, 12, 20, 9, 50),
    ),
    FakeEnvoyApi.actionLogEntry(
      id: 'log-approval',
      actorDisplayName: 'Elena Vance',
      summary: 'Paused 40.00 USD deposit for owner approval.',
      outcome: 'approvalRequired',
      undoStatus: 'notApplicable',
      approvalRequestId: 'appr-1',
      createdAt: DateTime(2026, 12, 20, 10, 0),
    ),
    FakeEnvoyApi.actionLogEntry(
      id: 'log-memory',
      actorDisplayName: 'Elena Vance',
      summary: 'Saved quiet boutique hotels to confirmed memory.',
      outcome: 'completed',
      undoStatus: 'unavailable',
      createdAt: DateTime(2026, 12, 20, 9, 30),
    ),
  ];
  return api;
}

void main() {
  setUpAll(_loadRealFonts);

  testWidgets('empty state renders illustration and start owner session', (
    tester,
  ) async {
    final api = FakeEnvoyApi();
    await _pump(tester, api);

    expect(find.byType(EnvoyAssetImage), findsOneWidget);
    expect(find.text(AppStrings.actionLogEmptyHeading), findsOneWidget);
    expect(find.text(AppStrings.startSessionFromActionLog), findsOneWidget);

    await tester.tap(find.text(AppStrings.startSessionFromActionLog));
    await tester.pumpAndSettle();

    expect(api.calls, contains('createOwnerSession'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('list is newest first; selecting opens inline detail', (
    tester,
  ) async {
    final api = _seeded();
    await _pump(tester, api);

    final newest = tester.getTopLeft(
      find.text('Paused 40.00 USD deposit for owner approval.').first,
    );
    final older = tester.getTopLeft(
      find.text('Sent Friday 7:30 PM dinner proposal to Maya.').first,
    );
    expect(newest.dy, lessThan(older.dy));
    expect(find.text(AppStrings.actionLogDetailHeading), findsOneWidget);

    await tester.tap(
      find.text('Sent Friday 7:30 PM dinner proposal to Maya.').first,
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Sent Friday 7:30 PM dinner proposal to Maya.'),
      findsWidgets,
    );
    expect(find.text(AppStrings.actionLogUndoAvailablePill), findsWidgets);
    expect(api.calls, contains('getActionLogEntry:log-undoable'));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'agent entries name the acting personal agent with AI disclosure',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final api = _seeded();
      await _pump(tester, api);

      final agentLabel = AppStrings.actionLogAgentLabel('Elena Vance');
      expect(find.text(agentLabel), findsWidgets);

      await tester.tap(
        find.text('Sent Friday 7:30 PM dinner proposal to Maya.').first,
      );
      await tester.pumpAndSettle();
      // List card plus the inline detail actor row name the same agent;
      // there is no generic "Personal agent" header left.
      expect(find.text(agentLabel), findsNWidgets(5));
      expect(find.text(AppStrings.actionLogActorPersonalAgent), findsNothing);
      expect(
        find.bySemanticsLabel(RegExp(RegExp.escape(agentLabel))),
        findsWidgets,
      );
      semantics.dispose();
    },
  );

  testWidgets(
    'system and support entries without an agent show no agent name',
    (tester) async {
      final api = FakeEnvoyApi();
      api.actionLogEntries = [
        FakeEnvoyApi.actionLogEntry(
          id: 'log-system',
          actorKind: 'system',
          summary: 'System cleaned up an expired session.',
          createdAt: DateTime(2026, 12, 20, 10, 0),
        ),
        FakeEnvoyApi.actionLogEntry(
          id: 'log-support',
          actorKind: 'support',
          summary: 'Support reviewed the consent report.',
          createdAt: DateTime(2026, 12, 20, 9, 0),
        ),
      ];
      await _pump(tester, api);

      expect(find.text(AppStrings.actionLogActorSystem), findsWidgets);
      expect(find.text(AppStrings.actionLogActorSupport), findsWidgets);
      expect(find.textContaining("'s personal agent"), findsNothing);
      expect(find.text(AppStrings.actionLogActorPersonalAgent), findsNothing);
    },
  );

  testWidgets(
    'personal agent entry without actorDisplayName keeps AI fallback',
    (tester) async {
      final api = FakeEnvoyApi();
      api.actionLogEntries = [
        FakeEnvoyApi.actionLogEntry(
          id: 'log-unnamed',
          actorDisplayName: null,
          summary: 'Sent a refreshed reminder.',
          createdAt: DateTime(2026, 12, 20, 10, 0),
        ),
      ];
      await _pump(tester, api);

      expect(find.text(AppStrings.actionLogActorPersonalAgent), findsWidgets);
      expect(find.textContaining("'s personal agent"), findsNothing);
    },
  );

  testWidgets('undo appends returned entry and keeps original visible', (
    tester,
  ) async {
    final api = _seeded();
    await _pump(tester, api);

    await tester.tap(
      find.text('Sent Friday 7:30 PM dinner proposal to Maya.').first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.actionLogUndoAction));
    await tester.pumpAndSettle();

    expect(api.undoAttempts, ['log-undoable']);
    expect(api.actionLogEntries.first.relatedEntryId, 'log-undoable');
    expect(
      find.text('Sent Friday 7:30 PM dinner proposal to Maya.'),
      findsWidgets,
    );
    expect(
      find.text('Undid: Sent Friday 7:30 PM dinner proposal to Maya.'),
      findsOneWidget,
    );
    expect(find.text(AppStrings.actionLogUndoDone), findsOneWidget);
    expect(find.text(AppStrings.actionLogUndonePill), findsWidgets);
  });

  testWidgets('undo failure keeps original visible and retry succeeds', (
    tester,
  ) async {
    final api = _seeded()..undoFailures.add(_serverError);
    await _pump(tester, api);

    await tester.tap(
      find.text('Sent Friday 7:30 PM dinner proposal to Maya.').first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.actionLogUndoAction));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.actionLogUndoError), findsOneWidget);
    expect(
      find.text('Sent Friday 7:30 PM dinner proposal to Maya.'),
      findsWidgets,
    );
    expect(api.undoAttempts, ['log-undoable']);

    await tester.tap(find.text(AppStrings.retryAction));
    await tester.pumpAndSettle();

    expect(api.undoAttempts, ['log-undoable', 'log-undoable']);
    expect(find.text(AppStrings.actionLogUndoDone), findsOneWidget);
    expect(
      find.text('Undid: Sent Friday 7:30 PM dinner proposal to Maya.'),
      findsOneWidget,
    );
  });

  testWidgets('failed undo outcome appends entry and surfaces error', (
    tester,
  ) async {
    final api = _seeded()..undoOutcome = 'failed';
    await _pump(tester, api);

    await tester.tap(
      find.text('Sent Friday 7:30 PM dinner proposal to Maya.').first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.actionLogUndoAction));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.actionLogUndoError), findsOneWidget);
    expect(
      find.text('Sent Friday 7:30 PM dinner proposal to Maya.'),
      findsWidgets,
    );
    expect(
      find.text('Undo: Sent Friday 7:30 PM dinner proposal to Maya.'),
      findsOneWidget,
    );
    expect(find.text(AppStrings.actionLogUndoFailedPill), findsWidgets);
  });

  testWidgets('detail read failure keeps the cached entry visible', (
    tester,
  ) async {
    final api = _seeded()..getActionLogEntryFailures.add(_serverError);
    await _pump(tester, api);

    await tester.tap(
      find.text('Sent Friday 7:30 PM dinner proposal to Maya.').first,
    );
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.actionLogLoadError), findsOneWidget);
    expect(
      find.text('Sent Friday 7:30 PM dinner proposal to Maya.'),
      findsWidgets,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('unavailable undo explains why and disables the action', (
    tester,
  ) async {
    final api = _seeded();
    await _pump(tester, api);

    await tester.tap(
      find.text('Saved quiet boutique hotels to confirmed memory.').first,
    );
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.actionLogUndoUnavailable), findsOneWidget);
    final undo = tester.widget<EnvoyButton>(
      find.widgetWithText(EnvoyButton, AppStrings.actionLogUndoAction),
    );
    expect(undo.onPressed, isNull);
  });

  testWidgets(
    'provider action unavailable copy names the provider limitation',
    (tester) async {
      final api = FakeEnvoyApi();
      api.actionLogEntries = [
        FakeEnvoyApi.actionLogEntry(
          id: 'log-provider',
          summary: 'Sent the calendar invite through Google.',
          outcome: 'completed',
          undoStatus: 'unavailable',
          connectedActionId: 'ca-1',
          createdAt: DateTime(2026, 12, 20, 10, 0),
        ),
      ];
      await _pump(tester, api);

      expect(
        find.text(AppStrings.actionLogUndoUnavailableProvider),
        findsOneWidget,
      );
      expect(find.text(AppStrings.actionLogUndoUnavailable), findsNothing);
    },
  );

  testWidgets('not-applicable undo explains that undo does not apply', (
    tester,
  ) async {
    final api = _seeded();
    await _pump(tester, api);

    expect(find.text(AppStrings.actionLogUndoNotApplicable), findsWidgets);
    final undo = tester.widget<EnvoyButton>(
      find.widgetWithText(EnvoyButton, AppStrings.actionLogUndoAction),
    );
    expect(undo.onPressed, isNull);
  });

  testWidgets('undo while offline keeps cached entries and disables undo', (
    tester,
  ) async {
    final api = _seeded()..undoFailures.add(const EnvoyOfflineException());
    await _pump(tester, api);

    await tester.tap(
      find.text('Sent Friday 7:30 PM dinner proposal to Maya.').first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.actionLogUndoAction));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.actionLogOfflineBanner), findsOneWidget);
    expect(
      find.text('Sent Friday 7:30 PM dinner proposal to Maya.'),
      findsWidgets,
    );
    final undo = tester.widget<EnvoyButton>(
      find.widgetWithText(EnvoyButton, AppStrings.actionLogUndoAction),
    );
    expect(undo.onPressed, isNull);
  });

  testWidgets('loading state shows progress over the list region', (
    tester,
  ) async {
    final gate = Completer<void>();
    final api = _seeded()..listActionLogGate = gate;
    tester.view.physicalSize = const Size(390, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_app(api));
    await tester.pump();
    await tester.pump();

    expect(find.text(AppStrings.actionLogLoading), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    // Loading composes over the list region instead of a bare empty
    // screen: the list header is already in place.
    expect(find.text(AppStrings.actionLogRecentHeading), findsOneWidget);
    expect(find.text(AppStrings.actionLogNewestFirst), findsOneWidget);

    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.actionLogLoading), findsNothing);
    expect(
      find.text('Paused 40.00 USD deposit for owner approval.'),
      findsWidgets,
    );
  });

  testWidgets('error state shows inline retry', (tester) async {
    final api = FakeEnvoyApi()..actionLogPersistentError = _serverError;
    await _pump(tester, api);

    expect(find.text(AppStrings.actionLogLoadError), findsOneWidget);
    expect(find.text(AppStrings.retryAction), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('offline initial load shows offline banner only', (tester) async {
    final api = FakeEnvoyApi()
      ..actionLogPersistentError = const EnvoyOfflineException();
    await _pump(tester, api);

    expect(find.text(AppStrings.actionLogOfflineBanner), findsOneWidget);
    expect(find.text(AppStrings.actionLogLoadError), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('approval-linked detail opens Approvals (09 -> 08)', (
    tester,
  ) async {
    final api = _seeded();
    await _pump(tester, api);

    await tester.tap(
      find.text('Paused 40.00 USD deposit for owner approval.').first,
    );
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.actionLogOpenApprovals), findsOneWidget);
    await tester.tap(find.text(AppStrings.actionLogOpenApprovals));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.approvalsTitle), findsWidgets);
  });

  testWidgets('memory detail opens Memory (09 -> 07)', (tester) async {
    final api = _seeded();
    await _pump(tester, api);

    await tester.tap(
      find.text('Saved quiet boutique hotels to confirmed memory.').first,
    );
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.actionLogOpenMemory), findsOneWidget);
    await tester.tap(find.text(AppStrings.actionLogOpenMemory));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.memoryTitle), findsWidgets);
  });

  testWidgets('thread-linked detail opens Friend Thread (09 -> 05)', (
    tester,
  ) async {
    final api = _seeded()
      ..friendThreads = [
        FakeEnvoyApi.friendThread(
          id: 'thread-1',
          negotiationStatus: 'confirmed',
        ),
      ];
    api.threadParticipants['thread-1'] = [
      FakeEnvoyApi.threadParticipant(threadId: 'thread-1', accountId: 'me-1'),
    ];
    api.threadMessages['thread-1'] = [];
    await _pump(tester, api);

    await tester.tap(
      find.text('Sent Friday 7:30 PM dinner proposal to Maya.').first,
    );
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.actionLogOpenFriendThread), findsOneWidget);
    await tester.tap(find.text(AppStrings.actionLogOpenFriendThread));
    await tester.pumpAndSettle();
    expect(find.text('Plan Friday dinner'), findsWidgets);
  });

  testWidgets('fits the narrowest target (320px)', (tester) async {
    tester.view.physicalSize = const Size(320, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(_seeded()));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.actionLogDetailHeading), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
