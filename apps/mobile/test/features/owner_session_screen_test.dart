// Screen 03 state tests (issue #46, FEAT-003/FEAT-004/FEAT-010):
// agent messages always name the acting personal agent; a send
// appends the owner turn and the working panel until the reply
// lands; offline keeps the draft and pauses sending and, on an
// initial load, shows only the offline banner (issue #60: the
// offline and error states are distinct — no generic load-error
// card stacked or substituted); session
// search is scoped to this session; the remembered-detail card
// confirms via C-038 (errors keep it unconfirmed); the join sheet
// sends C-023 then C-028 and keeps its draft on cancel.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app.dart';
import 'package:mobile/data/client/envoy_api.dart';
import 'package:mobile/data/envoy_models.dart';
import 'package:mobile/l10n/app_strings.dart';
import 'package:mobile/routing/app_routes.dart';
import 'package:mobile/shared/agent_activity_motion.dart';

import '../support/fake_envoy_api.dart';

Widget _app(FakeEnvoyApi api) => EnvoyApp(
  api: api,
  connectivity: const FakeConnectivity(true),
  tokenProvider: FakeProviderAccessTokenProvider(),
  initialRoute: AppRoutes.sessionDetail('session-a'),
  sessionStore: memorySessionStore(),
);

Future<void> _pump(WidgetTester tester, FakeEnvoyApi api) async {
  tester.view.physicalSize = const Size(390, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_app(api));
  await tester.pumpAndSettle();
}

FakeEnvoyApi _seeded() {
  final api = FakeEnvoyApi(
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
  )..ownerSessions = [FakeEnvoyApi.ownerSession(id: 'session-a')];
  api.sessionMessages['session-a'] = [
    FakeEnvoyApi.sessionMessage(
      id: 'm-owner-1',
      sessionId: 'session-a',
      senderKind: 'owner',
      body: 'Plan a picnic with Maya Lin on Sunday.',
      createdAt: DateTime.utc(2026, 12, 20, 10),
    ),
    FakeEnvoyApi.sessionMessage(
      id: 'm-agent-1',
      sessionId: 'session-a',
      senderKind: 'personalAgent',
      body: 'I can help with the picnic. What time works?',
      createdAt: DateTime.utc(2026, 12, 20, 10, 1),
    ),
  ];
  return api;
}

const _composerKey = ValueKey('session-composer');
const _searchKey = ValueKey('session-search');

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

  testWidgets('agent messages name the acting personal agent', (tester) async {
    await _pump(tester, _seeded());

    expect(find.text(AppStrings.yourPersonalAgent), findsWidgets);
    expect(find.text('Plan a picnic with Maya Lin on Sunday.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('send appends owner turn and shows the agent reply', (
    tester,
  ) async {
    final api = _seeded();
    await _pump(tester, api);

    await tester.enterText(find.byKey(_composerKey), 'Sunday at noon');
    await tester.pump();
    await tester.tap(find.text(AppStrings.sendAction));
    await tester.pumpAndSettle();

    expect(api.sentBodies, contains('Sunday at noon'));
    expect(
      find.textContaining('Your personal agent received: Sunday at noon'),
      findsOneWidget,
    );
    final field = tester.widget<TextField>(find.byKey(_composerKey));
    expect(field.controller!.text, isEmpty);
  });

  testWidgets('working panel shows until the reply lands', (tester) async {
    final api = _seeded()..holdAgentReply = true;
    await _pump(tester, api);

    await tester.enterText(find.byKey(_composerKey), 'Sunday at noon');
    await tester.pump();
    await tester.tap(find.text(AppStrings.sendAction));
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(find.byType(AgentActivityMotion), findsOneWidget);
    expect(find.text(AppStrings.agentWorkingStatus), findsOneWidget);
    expect(
      find.textContaining('— ${AppStrings.agentWorkingStatus}'),
      findsNothing,
    );

    api.releaseAgentReply('session-a', 'Noon works for the picnic.');
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();

    expect(find.byType(AgentActivityMotion), findsNothing);
    expect(find.text('Noon works for the picnic.'), findsOneWidget);
  });

  testWidgets('offline send keeps the draft and shows the error', (
    tester,
  ) async {
    final api = _seeded()
      ..sendMessageFailures.add(const EnvoyOfflineException());
    await _pump(tester, api);

    await tester.enterText(find.byKey(_composerKey), 'Sunday at noon');
    await tester.pump();
    await tester.tap(find.text(AppStrings.sendAction));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.sendError), findsOneWidget);
    final field = tester.widget<TextField>(find.byKey(_composerKey));
    expect(field.controller!.text, 'Sunday at noon');
  });

  testWidgets('session search shows scoped matches only', (tester) async {
    final api = _seeded();
    await _pump(tester, api);

    await tester.enterText(find.byKey(_searchKey), 'picnic');
    await tester.tap(find.text(AppStrings.searchAction));
    await tester.pumpAndSettle();

    expect(api.lastSearchQuery, 'picnic');
    expect(find.text(AppStrings.sessionHeaderSubtitle), findsOneWidget);
    expect(find.textContaining('Search this session'), findsNothing);
    expect(find.text(AppStrings.searchResultsHeading), findsOneWidget);
    // The matching owner goal stays; clear restores the conversation.
    expect(find.text('Plan a picnic with Maya Lin on Sunday.'), findsOneWidget);
    await tester.tap(find.text(AppStrings.clearSearchAction));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.searchResultsHeading), findsNothing);
  });

  testWidgets('remembered-detail card confirms via C-038', (tester) async {
    final api = _seeded();
    api.sessionMessages['session-a']!.add(
      FakeEnvoyApi.sessionMessage(
        id: 'm-agent-2',
        sessionId: 'session-a',
        senderKind: 'personalAgent',
        body: 'Noted. Remember: the picnic moves to Saturday.',
        createdAt: DateTime.utc(2026, 12, 20, 10, 2),
      ),
    );
    await _pump(tester, api);

    expect(find.text(AppStrings.memoryPromptHeading), findsOneWidget);
    await tester.tap(find.text(AppStrings.confirmMemoryAction));
    await tester.pumpAndSettle();

    expect(api.createdMemories.length, 1);
    expect(api.createdMemories.single.detailText, contains('Saturday'));
    expect(api.createdMemories.single.sourceOwnerSessionId, 'session-a');
    expect(find.text(AppStrings.memoryConfirmed), findsOneWidget);
  });

  testWidgets('memory confirm failure keeps the detail unconfirmed', (
    tester,
  ) async {
    final api = _seeded()
      ..memoryFailures.add(
        const EnvoyApiException(
          statusCode: 500,
          code: 'internal',
          message: 'boom',
        ),
      );
    api.sessionMessages['session-a']!.add(
      FakeEnvoyApi.sessionMessage(
        id: 'm-agent-2',
        sessionId: 'session-a',
        senderKind: 'personalAgent',
        body: 'Remember: the picnic moves to Saturday.',
        createdAt: DateTime.utc(2026, 12, 20, 10, 2),
      ),
    );
    await _pump(tester, api);

    await tester.tap(find.text(AppStrings.confirmMemoryAction));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.memoryConfirmError), findsOneWidget);
    expect(api.memories, isEmpty);
  });

  testWidgets('join sheet sends C-023 then confirms own joining C-028', (
    tester,
  ) async {
    final api = _seeded();
    api.sessionMessages['session-a']!.add(
      FakeEnvoyApi.sessionMessage(
        id: 'm-agent-2',
        sessionId: 'session-a',
        senderKind: 'personalAgent',
        body:
            'I propose a friend thread so Maya Lin\'s personal agent '
            'can join the picnic planning. Please confirm before I '
            'send any invitations.',
        createdAt: DateTime.utc(2026, 12, 20, 10, 2),
      ),
    );
    await _pump(tester, api);

    await tester.tap(find.text(AppStrings.reviewProposalAction));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.joinSheetHeading), findsOneWidget);
    expect(find.text(AppStrings.joinSheetBody), findsOneWidget);
    // Issue #106 (gate #93): the sheet states its fact once — no
    // restated joins line duplicating the body copy.
    expect(find.textContaining('joins after you confirm'), findsNothing);
    expect(
      find.textContaining('Your personal agent · Your personal agent'),
      findsNothing,
    );
    // Purpose prefilled from the owner's goal; Maya pre-checked.
    final purpose = tester.widget<TextField>(
      find.byKey(const ValueKey('join-purpose')),
    );
    expect(purpose.controller!.text, contains('picnic'));

    await tester.tap(find.text(AppStrings.confirmJoiningAction));
    await tester.pumpAndSettle();

    expect(api.threadRequests.length, 1);
    expect(
      api.threadRequests.single.participantAccountIds,
      contains('acct-maya'),
    );
    expect(api.threadRequests.single.ownerSessionId, 'session-a');
    expect(api.joiningDecisions.length, 1);
    expect(
      api.joiningDecisions.single.$2,
      ThreadParticipantJoiningStatus.confirmed,
    );
    expect(find.text(AppStrings.joinSheetSent), findsOneWidget);
  });

  testWidgets('join sheet cancel keeps the draft for reopening', (
    tester,
  ) async {
    final api = _seeded();
    api.sessionMessages['session-a']!.add(
      FakeEnvoyApi.sessionMessage(
        id: 'm-agent-2',
        sessionId: 'session-a',
        senderKind: 'personalAgent',
        body:
            'Please confirm before I send invitations for a friend '
            'thread with Maya Lin.',
        createdAt: DateTime.utc(2026, 12, 20, 10, 2),
      ),
    );
    await _pump(tester, api);

    await tester.tap(find.text(AppStrings.reviewProposalAction));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('join-purpose')),
      'Edited picnic purpose',
    );
    await tester.tap(find.text(AppStrings.cancelJoiningAction));
    await tester.pumpAndSettle();

    expect(api.threadRequests, isEmpty);
    await tester.tap(find.text(AppStrings.reviewProposalAction));
    await tester.pumpAndSettle();
    final purpose = tester.widget<TextField>(
      find.byKey(const ValueKey('join-purpose')),
    );
    expect(purpose.controller!.text, 'Edited picnic purpose');
  });

  testWidgets('offline initial load shows only the offline banner', (
    tester,
  ) async {
    // Issue #60 (gate #48): an initial load that fails offline must
    // show the offline banner as the sole recovery affordance —
    // one Retry, no generic load-error card (screens/03 states:
    // offline and error are distinct). Sibling screens 02/06/07/08
    // already suppress the error card in this state.
    final api = _seeded()
      ..sessionMessagesPersistentError = const EnvoyOfflineException();
    await _pump(tester, api);

    expect(find.text(AppStrings.sessionOfflineBanner), findsOneWidget);
    expect(find.text(AppStrings.sessionLoadError), findsNothing);
    expect(find.text(AppStrings.retryAction), findsOneWidget);
    expect(tester.takeException(), isNull);

    // The sole Retry reloads once reconnected.
    api.sessionMessagesPersistentError = null;
    await tester.tap(find.text(AppStrings.retryAction));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.sessionOfflineBanner), findsNothing);
    expect(find.text('Plan a picnic with Maya Lin on Sunday.'), findsOneWidget);
  });

  testWidgets('online load failure shows only the error card', (tester) async {
    // Issue #60 regression pair for the offline-initial test above:
    // a non-offline load failure keeps the single error + retry.
    final api = _seeded()
      ..sessionMessagesPersistentError = const EnvoyApiException(
        statusCode: 500,
        code: 'internal',
        message: 'boom',
      );
    await _pump(tester, api);

    expect(find.text(AppStrings.sessionLoadError), findsOneWidget);
    expect(find.text(AppStrings.sessionOfflineBanner), findsNothing);
    expect(find.text(AppStrings.retryAction), findsOneWidget);
    expect(tester.takeException(), isNull);

    api.sessionMessagesPersistentError = null;
    await tester.tap(find.text(AppStrings.retryAction));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.sessionLoadError), findsNothing);
    expect(find.text('Plan a picnic with Maya Lin on Sunday.'), findsOneWidget);
  });

  testWidgets('empty session prompts to state a goal', (tester) async {
    final api = FakeEnvoyApi()
      ..ownerSessions = [FakeEnvoyApi.ownerSession(id: 'session-a')];
    api.sessionMessages['session-a'] = [];
    await _pump(tester, api);

    expect(find.text(AppStrings.sessionEmptyHeading), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fits the narrowest target (320px) with motion panel', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final api = _seeded()..holdAgentReply = true;
    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(_composerKey), 'Sunday at noon');
    await tester.pump();
    await tester.tap(find.text(AppStrings.sendAction));
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(find.byType(AgentActivityMotion), findsOneWidget);
    expect(tester.takeException(), isNull);

    api.releaseAgentReply('session-a', 'Noon works.');
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.byType(AgentActivityMotion), findsNothing);
  });
}
