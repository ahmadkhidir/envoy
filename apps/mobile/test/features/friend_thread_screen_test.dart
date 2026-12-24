// Screen 05 state tests (issue #91, FEAT-004/FEAT-005/FEAT-011):
// the thread renders purpose, joined participants, and every agent
// message named with its acting personal agent (owner takeover
// messages stay distinct); working motion names the negotiating
// agent; takeover/return control (C-030) and takeover sends (C-029)
// keep drafts and errors; join confirmation (C-028) confirms or
// declines only the acting owner; report and block (C-052/C-012)
// save or retry inside the sheet; offline keeps cached messages
// readable while pausing sends, takeover, joining, and safety;
// Add participant opens the Owner Session proposal without sending
// an invitation.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app.dart';
import 'package:mobile/data/client/envoy_api.dart';
import 'package:mobile/data/envoy_models.dart';
import 'package:mobile/l10n/app_strings.dart';
import 'package:mobile/routing/app_routes.dart';
import 'package:mobile/shared/agent_activity_motion.dart';

import '../support/fake_envoy_api.dart';

const _serverError = EnvoyApiException(
  statusCode: 500,
  code: 'internal',
  message: 'boom',
);

Widget _app(FakeEnvoyApi api) => EnvoyApp(
  api: api,
  connectivity: const FakeConnectivity(true),
  tokenProvider: FakeProviderAccessTokenProvider(),
  initialRoute: AppRoutes.threadDetail('thread-1'),
  sessionStore: memorySessionStore(),
);

Future<void> _pump(
  WidgetTester tester,
  FakeEnvoyApi api, {
  Size size = const Size(390, 1400),
  bool settle = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(
        disableAnimations: true,
        deterministicCursor: true,
      );
  addTearDown(() {
    tester.view.reset();
    tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
  });
  await tester.pumpWidget(_app(api));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump();
  }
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

FakeEnvoyApi _seed({
  bool invitedSelf = false,
  bool includeMessages = true,
  bool takenOver = false,
  String negotiation = 'confirmed',
  String threadStatus = 'active',
  List<ThreadParticipant>? participants,
  List<ThreadMessage>? messages,
}) {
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
      FakeEnvoyApi.friendship(
        id: 'fs-samira',
        otherId: 'acct-samira',
        counterpartDisplayName: 'Samira Patel',
        myWire: 'consented',
        otherWire: 'consented',
        status: 'active',
      ),
    ],
  );
  api.friendThreads = [
    FakeEnvoyApi.friendThread(
      id: 'thread-1',
      purpose: 'Friday dinner',
      status: threadStatus,
      negotiationStatus: negotiation,
    ),
  ];
  api.threadParticipants['thread-1'] =
      participants ??
      [
        FakeEnvoyApi.threadParticipant(
          threadId: 'thread-1',
          accountId: 'me-1',
          joiningStatus: invitedSelf ? 'invited' : 'confirmed',
          controlMode: takenOver ? 'ownerTakeover' : 'agentActive',
        ),
        FakeEnvoyApi.threadParticipant(
          threadId: 'thread-1',
          accountId: 'acct-maya',
          personalAgentId: 'agent-maya',
        ),
        FakeEnvoyApi.threadParticipant(
          threadId: 'thread-1',
          accountId: 'acct-samira',
          personalAgentId: 'agent-samira',
        ),
      ];
  api.threadMessages['thread-1'] =
      messages ??
      (includeMessages
          ? [
              FakeEnvoyApi.threadMessage(
                id: 'tm-1',
                threadId: 'thread-1',
                senderAccountId: 'acct-maya',
                senderPersonalAgentId: 'agent-maya',
                body:
                    "Maya Lin's personal agent (AI): Maya is free at "
                    '7:30 PM.',
                createdAt: DateTime(2026, 12, 20, 10, 20),
              ),
              FakeEnvoyApi.threadMessage(
                id: 'tm-2',
                threadId: 'thread-1',
                senderAccountId: 'me-1',
                senderPersonalAgentId: 'agent-1',
                body:
                    "Me's personal agent (AI): Flour + Water works for me.",
                createdAt: DateTime(2026, 12, 20, 10, 21),
              ),
            ]
          : []);
  return api;
}

void main() {
  setUpAll(_loadRealFonts);

  testWidgets('renders purpose, participants, and named agent messages', (
    tester,
  ) async {
    final api = _seed();
    api.threadMessages['thread-1']!.add(
      FakeEnvoyApi.threadMessage(
        id: 'tm-owner',
        threadId: 'thread-1',
        senderKind: 'owner',
        senderAccountId: 'acct-maya',
        body: 'I will call the restaurant.',
        createdAt: DateTime(2026, 12, 20, 10, 22),
      ),
    );
    await _pump(tester, api);

    expect(find.text('Friday dinner'), findsOneWidget);
    expect(find.text(AppStrings.threadAgentCount(3)), findsOneWidget);
    // Participant strip names joined agents and takeover state.
    expect(find.text(AppStrings.threadOwnAgentActiveState), findsOneWidget);
    expect(
      find.text(AppStrings.friendAgentActiveState('Maya Lin')),
      findsOneWidget,
    );
    expect(
      find.text(AppStrings.friendAgentActiveState('Samira Patel')),
      findsOneWidget,
    );
    // Every agent message header names its acting personal agent and
    // discloses that it is an AI; the server-stamped prefix renders
    // once as that header, not again inside the body.
    expect(
      find.text(
        AppStrings.agentHeaderLabel(AppStrings.friendAgentName('Maya Lin')),
      ),
      findsOneWidget,
    );
    expect(
      find.text(AppStrings.agentHeaderLabel(AppStrings.threadOwnAgentLabel)),
      findsOneWidget,
    );
    expect(find.textContaining('personal agent (AI):'), findsNothing);
    expect(find.text(AppStrings.friendAgentName('Maya Lin')), findsNothing);
    expect(find.text(AppStrings.threadOwnAgentLabel), findsNothing);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.label ==
                '${AppStrings.agentHeaderLabel(AppStrings.friendAgentName('Maya Lin'))}: '
                'Maya is free at 7:30 PM.',
      ),
      findsOneWidget,
    );
    // Owner takeover message is distinct from agent messages.
    expect(find.text(AppStrings.threadOwnerPill('Maya Lin')), findsOneWidget);
    expect(find.text('I will call the restaurant.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('working panel shows motion naming the negotiating agent', (
    tester,
  ) async {
    final api = _seed(negotiation: 'proposed');
    await _pump(tester, api);

    expect(find.byType(AgentActivityMotion), findsOneWidget);
    final label = AppStrings.friendAgentName('Maya Lin');
    expect(find.text(AppStrings.threadWorkingStatus(label)), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('escalated plan links to Approvals', (tester) async {
    final escalated = _seed(negotiation: 'needsApproval');
    await _pump(tester, escalated);
    expect(find.text(AppStrings.threadStatusNeedsApproval), findsOneWidget);
    await tester.tap(find.text(AppStrings.threadReviewApprovalsAction));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.approvalsEmptyHeading), findsOneWidget);
  });

  testWidgets('blocked plan shows its inline reason', (tester) async {
    final blocked = _seed(negotiation: 'blocked');
    await _pump(tester, blocked);
    expect(find.text(AppStrings.threadStatusBlocked), findsOneWidget);
  });

  testWidgets('empty state prompts the joined participants who can start', (
    tester,
  ) async {
    final api = _seed(includeMessages: false);
    await _pump(tester, api);

    expect(find.text(AppStrings.threadEmptyHeading), findsOneWidget);
    expect(
      find.text(
        AppStrings.threadEmptyPrompt([
          AppStrings.threadOwnAgentLabel,
          AppStrings.friendAgentName('Maya Lin'),
          AppStrings.friendAgentName('Samira Patel'),
        ]),
      ),
      findsOneWidget,
    );
  });

  testWidgets('takeover toggles C-030 and sends only after takeover C-029', (
    tester,
  ) async {
    final api = _seed();
    await _pump(tester, api);

    // Draft while active is allowed; sending is not.
    await tester.enterText(
      find.byKey(const ValueKey('thread-composer')),
      'See you at 7:30',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('thread-send-button')));
    await tester.pumpAndSettle();
    expect(api.sentThreadBodies, isEmpty);
    expect(find.text('See you at 7:30'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('thread-takeover')));
    await tester.pumpAndSettle();
    expect(api.controlModeChanges, [
      ('thread-1', ThreadParticipantControlMode.ownerTakeover),
    ]);
    expect(find.text(AppStrings.threadReturnControlAction), findsOneWidget);
    expect(find.text(AppStrings.threadOwnAgentPausedState), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('thread-send-button')));
    await tester.pumpAndSettle();
    expect(api.sentThreadBodies, [('thread-1', 'See you at 7:30')]);
    expect(find.text('See you at 7:30'), findsOneWidget);
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('thread-composer')),
    );
    expect(field.controller!.text, isEmpty);

    await tester.tap(find.byKey(const ValueKey('thread-takeover')));
    await tester.pumpAndSettle();
    expect(api.controlModeChanges.last, (
      'thread-1',
      ThreadParticipantControlMode.agentActive,
    ));
    expect(find.text(AppStrings.threadTakeOverAction), findsOneWidget);
  });

  testWidgets('send failure keeps the draft and retries', (tester) async {
    final api = _seed(takenOver: true)..sendThreadFailures.add(_serverError);
    await _pump(tester, api);

    await tester.enterText(
      find.byKey(const ValueKey('thread-composer')),
      'Table for three',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('thread-send-button')));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.threadSendError), findsOneWidget);
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('thread-composer')),
    );
    expect(field.controller!.text, 'Table for three');
    expect(api.sentThreadBodies.length, 1);

    await tester.tap(find.text(AppStrings.retryAction));
    await tester.pumpAndSettle();
    expect(api.sentThreadBodies.length, 2);
    expect(find.text(AppStrings.threadSendError), findsNothing);
  });

  testWidgets('loading state shows progress in the message region', (
    tester,
  ) async {
    final api = _seed();
    final gate = Completer<void>();
    api.threadDetailGate = gate;
    await _pump(tester, api, settle: false);
    expect(find.text(AppStrings.threadLoading), findsOneWidget);
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Maya is free at 7:30 PM.'), findsOneWidget);
  });

  testWidgets('load error shows inline retry and recovers', (tester) async {
    final api = _seed()..threadDetailPersistentError = _serverError;
    await _pump(tester, api);

    expect(find.text(AppStrings.threadLoadError), findsOneWidget);
    api.threadDetailPersistentError = null;
    await tester.tap(find.text(AppStrings.retryAction));
    await tester.pumpAndSettle();
    expect(find.text('Maya is free at 7:30 PM.'), findsOneWidget);
  });

  testWidgets('offline initial load shows offline banner with retry only', (
    tester,
  ) async {
    final api = _seed()
      ..threadDetailPersistentError = const EnvoyOfflineException();
    await _pump(tester, api);

    expect(find.text(AppStrings.threadOfflineBanner), findsOneWidget);
    expect(find.text(AppStrings.threadLoadError), findsNothing);
    expect(find.text(AppStrings.retryAction), findsOneWidget);

    api.threadDetailPersistentError = null;
    await tester.tap(find.text(AppStrings.retryAction));
    await tester.pumpAndSettle();
    expect(find.text('Maya is free at 7:30 PM.'), findsOneWidget);
  });

  testWidgets('offline after load keeps cached messages and pauses actions', (
    tester,
  ) async {
    final api = _seed(takenOver: true)
      ..sendThreadFailures.add(const EnvoyOfflineException());
    await _pump(tester, api);

    await tester.enterText(
      find.byKey(const ValueKey('thread-composer')),
      'Holding the table',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('thread-send-button')));
    await tester.pumpAndSettle();

    expect(find.text('Maya is free at 7:30 PM.'), findsOneWidget);
    expect(find.text(AppStrings.threadOfflineBanner), findsOneWidget);
    expect(find.text(AppStrings.threadSendError), findsOneWidget);
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('thread-composer')),
    );
    expect(field.controller!.text, 'Holding the table');
    // Sending is paused offline; tapping the disabled action sends nothing.
    await tester.tap(find.byKey(const ValueKey('thread-send-button')));
    await tester.pumpAndSettle();
    expect(api.sentThreadBodies.length, 1);
    // Takeover is disabled while offline.
    final takeover = tester.widget<OutlinedButton>(
      find.byKey(const ValueKey('thread-takeover')),
    );
    expect(takeover.onPressed, isNull);
    // Safety actions open in the sheet disabled with the offline notice.
    await tester.tap(find.byKey(const ValueKey('thread-report')));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.reportSheetOffline), findsOneWidget);
    final reportButton = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, AppStrings.reportSheetSubmit),
    );
    expect(reportButton.onPressed, isNull);
    await tester.tap(find.byTooltip(AppStrings.cancelAction));
    await tester.pumpAndSettle();
  });

  testWidgets('join sheet confirms C-028 only own agent joining', (
    tester,
  ) async {
    final api = _seed(invitedSelf: true, threadStatus: 'pending');
    await _pump(tester, api);

    expect(find.text(AppStrings.threadJoinHeading), findsOneWidget);
    expect(find.text('Friday dinner'), findsWidgets);
    expect(find.text(AppStrings.threadOwnAgentLabel), findsWidgets);
    // Presenting the sheet sends no decision yet.
    expect(api.joiningDecisions, isEmpty);

    await tester.tap(find.text(AppStrings.confirmThreadJoinAction));
    await tester.pumpAndSettle();

    expect(api.joiningDecisions, [
      ('thread-1', ThreadParticipantJoiningStatus.confirmed),
    ]);
    expect(find.text(AppStrings.threadJoinHeading), findsNothing);
    expect(find.text(AppStrings.threadJoined), findsOneWidget);
    expect(find.text(AppStrings.threadOwnAgentActiveState), findsOneWidget);
  });

  testWidgets('join sheet decline records C-028 declined', (tester) async {
    final api = _seed(invitedSelf: true, threadStatus: 'pending');
    await _pump(tester, api);

    await tester.tap(find.text(AppStrings.declineThreadJoinAction));
    await tester.pumpAndSettle();

    expect(api.joiningDecisions, [
      ('thread-1', ThreadParticipantJoiningStatus.declined),
    ]);
    expect(find.text(AppStrings.threadDeclined), findsOneWidget);
    expect(find.text(AppStrings.threadDeclinedBanner), findsOneWidget);
  });

  testWidgets('join sheet error stays unjoined and retries inside sheet', (
    tester,
  ) async {
    final api = _seed(invitedSelf: true, threadStatus: 'pending')
      ..threadFailures.add(_serverError);
    await _pump(tester, api);

    await tester.tap(find.text(AppStrings.confirmThreadJoinAction));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.threadJoinError), findsOneWidget);
    expect(find.text(AppStrings.threadJoinHeading), findsOneWidget);
    expect(find.text(AppStrings.threadJoined), findsNothing);

    await tester.tap(find.text(AppStrings.retryAction));
    await tester.pumpAndSettle();
    expect(api.joiningDecisions.length, 2);
    expect(find.text(AppStrings.threadJoinHeading), findsNothing);
    expect(find.text(AppStrings.threadJoined), findsOneWidget);
  });

  testWidgets('join sheet offline pauses confirm until reconnect', (
    tester,
  ) async {
    final api = _seed(invitedSelf: true, threadStatus: 'pending')
      ..threadFailures.add(const EnvoyOfflineException());
    await _pump(tester, api);

    await tester.tap(find.text(AppStrings.confirmThreadJoinAction));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.threadJoinOffline), findsWidgets);
    final confirm = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, AppStrings.confirmThreadJoinAction),
    );
    expect(confirm.onPressed, isNull);
    expect(find.text(AppStrings.threadJoined), findsNothing);
  });

  testWidgets('report sheet submits C-052 safety report', (tester) async {
    final api = _seed();
    await _pump(tester, api);

    await tester.tap(find.byKey(const ValueKey('thread-report')));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.reportSheetTitle), findsOneWidget);

    await tester.tap(find.text(AppStrings.reportSheetSubmit));
    await tester.pumpAndSettle();
    expect(api.safetyReports.length, 1);
    expect(api.safetyReports.single.reportedFriendThreadId, 'thread-1');
    expect(find.text(AppStrings.threadReportFiled), findsOneWidget);
    expect(find.text(AppStrings.reportSheetTitle), findsNothing);
  });

  testWidgets('report sheet block submits C-012 for the thread friend', (
    tester,
  ) async {
    final api = _seed();
    await _pump(tester, api);

    await tester.tap(find.byKey(const ValueKey('thread-report')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.reportSheetBlock));
    await tester.pumpAndSettle();

    expect(api.blockedIds, contains('fs-maya'));
    expect(find.text(AppStrings.reportSheetTitle), findsNothing);
    expect(find.textContaining('Friend blocked'), findsOneWidget);
  });

  testWidgets('report sheet error stays inside sheet and retries', (
    tester,
  ) async {
    final api = _seed()..safetyReportFailures.add(_serverError);
    await _pump(tester, api);

    await tester.tap(find.byKey(const ValueKey('thread-report')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.reportSheetSubmit));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.reportSheetError), findsOneWidget);
    expect(find.text(AppStrings.reportSheetTitle), findsOneWidget);

    await tester.tap(find.text(AppStrings.retryAction));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.reportSheetTitle), findsNothing);
    expect(find.text(AppStrings.threadReportFiled), findsOneWidget);
  });

  testWidgets('Add participant opens the proposal path and invites nobody', (
    tester,
  ) async {
    final api = _seed();
    await _pump(tester, api, size: const Size(390, 1800));

    await tester.ensureVisible(
      find.text(AppStrings.threadAddParticipantAction),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.threadAddParticipantAction));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.addParticipantHeading), findsOneWidget);
    expect(api.addedParticipants, isEmpty);
    expect(api.threadRequests, isEmpty);

    await tester.tap(find.byKey(const ValueKey('add-participant-friend')));
    await tester.pumpAndSettle();
    await tester.tap(find.text("Maya Lin's personal agent").last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.confirmAddParticipantAction));
    await tester.pumpAndSettle();

    expect(api.addedParticipants, [('thread-1', 'acct-maya')]);
    expect(api.threadRequests, isEmpty);
  });

  for (final width in [390.0, 320.0]) {
    testWidgets(
      'takeover header keeps title and subtitle full at ${width.toInt()}px',
      (tester) async {
        final api = _seed(takenOver: true, negotiation: 'confirmed');
        await _pump(tester, api, size: Size(width, 1400));
        expect(find.text('Friday dinner'), findsOneWidget);
        expect(find.text(AppStrings.threadReturnControlAction), findsOneWidget);
        expect(
          tester
              .renderObject<RenderParagraph>(find.text('Friday dinner'))
              .didExceedMaxLines,
          isFalse,
        );
        expect(
          tester
              .renderObject<RenderParagraph>(
                find.text(AppStrings.threadAgentCount(3)),
              )
              .didExceedMaxLines,
          isFalse,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final width in [390.0, 320.0]) {
    for (final brightness in [Brightness.light, Brightness.dark]) {
      testWidgets(
        'renders populated state at ${width.toInt()}px ${brightness.name}',
        (tester) async {
          tester.platformDispatcher.platformBrightnessTestValue = brightness;
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          final api = _seed(negotiation: 'needsApproval');
          await _pump(tester, api, size: Size(width, 1400));
          expect(find.text('Friday dinner'), findsOneWidget);
          expect(find.text('Maya is free at 7:30 PM.'), findsOneWidget);
          expect(
            find.text(AppStrings.threadStatusNeedsApproval),
            findsOneWidget,
          );
          // The contextual header keeps its title and agent count on
          // one fully rendered line at both targets.
          final title = tester.renderObject<RenderParagraph>(
            find.text('Friday dinner'),
          );
          expect(title.didExceedMaxLines, isFalse);
          final subtitle = tester.renderObject<RenderParagraph>(
            find.text(AppStrings.threadAgentCount(3)),
          );
          expect(subtitle.didExceedMaxLines, isFalse);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
