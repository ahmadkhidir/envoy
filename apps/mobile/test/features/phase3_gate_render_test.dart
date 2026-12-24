// Phase 3 gate rendered-state matrix (issue #93): screens 03, 04,
// and 05 in every declared state (screen scope plus component-scope
// sheets/cards and the Screen 05 add-participant shortcut) at the
// 390px and 320px targets in light and dark, with the real embedded
// fonts loaded and layout exceptions treated as failures. Like the
// Phase 1/2 gates, these assert state presence, absence of layout
// exceptions, and the acceptance drill behavior; appearance was
// verified by rendering and viewing captures of these states, never
// by golden assertions here (apps/mobile/AGENTS.md test scope).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app.dart';
import 'package:mobile/data/client/envoy_api.dart';
import 'package:mobile/data/envoy_models.dart';
import 'package:mobile/l10n/app_strings.dart';
import 'package:mobile/routing/app_routes.dart';
import 'package:mobile/shared/agent_activity_motion.dart';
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

void _setSurface(
  WidgetTester tester,
  double width,
  Brightness brightness, {
  double height = 1800,
}) {
  tester.view.physicalSize = Size(width, height);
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

void _expectNoException(WidgetTester tester, String label) {
  expect(tester.takeException(), isNull, reason: label);
}

String _at(double width, Brightness brightness) =>
    '${width.toInt()}px ${brightness.name}';

FakeEnvoyApi _friendApi({bool withThreadsAndGroups = true}) {
  final api = FakeEnvoyApi(
    friendships: [
      FakeEnvoyApi.friendship(
        id: 'fs-jordan',
        otherId: 'acct-jordan',
        counterpartDisplayName: 'Jordan Kim',
        myWire: 'pending',
        otherWire: 'consented',
      ),
      FakeEnvoyApi.friendship(
        id: 'fs-alex',
        otherId: 'acct-alex',
        counterpartDisplayName: 'Alex Rivera',
        myWire: 'consented',
        otherWire: 'pending',
      ),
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
  if (!withThreadsAndGroups) return api;
  api.groups = [
    ListFriendGroupsResponseItem(
      id: 'group-1',
      ownerAccountId: 'me-1',
      name: 'Close Friends',
      createdAt: DateTime.utc(2026, 12, 20),
      updatedAt: DateTime.utc(2026, 12, 20),
      memberAccountIds: const ['acct-maya', 'acct-samira'],
    ),
  ];
  api.friendThreads = [
    FakeEnvoyApi.friendThread(
      id: 'thread-invited',
      purpose: 'Coordinate Saturday trailhead time and carpool pickup spots.',
      status: 'pending',
      negotiationStatus: 'proposed',
    ),
    FakeEnvoyApi.friendThread(
      id: 'thread-joined',
      purpose: 'Settle a time and spot for Friday dinner near Mission Dolores.',
      status: 'active',
      negotiationStatus: 'needsApproval',
    ),
  ];
  api.threadParticipants['thread-invited'] = [
    FakeEnvoyApi.threadParticipant(
      threadId: 'thread-invited',
      accountId: 'me-1',
      joiningStatus: 'invited',
    ),
    FakeEnvoyApi.threadParticipant(
      threadId: 'thread-invited',
      accountId: 'acct-maya',
      personalAgentId: 'agent-maya',
      joiningStatus: 'invited',
    ),
    FakeEnvoyApi.threadParticipant(
      threadId: 'thread-invited',
      accountId: 'acct-samira',
      personalAgentId: 'agent-samira',
      joiningStatus: 'invited',
    ),
  ];
  return api;
}

FakeEnvoyApi _sessionApi({List<String> extraAgentBodies = const []}) {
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
  )..ownerSessions = [FakeEnvoyApi.ownerSession(id: 'session-a')];
  api.sessionMessages['session-a'] = [
    FakeEnvoyApi.sessionMessage(
      id: 'm-owner-1',
      sessionId: 'session-a',
      senderKind: 'owner',
      body: 'Plan a picnic with Maya Lin on Sunday.',
      createdAt: DateTime(2026, 12, 20, 10),
    ),
    FakeEnvoyApi.sessionMessage(
      id: 'm-agent-1',
      sessionId: 'session-a',
      senderKind: 'personalAgent',
      body: 'I can help with the picnic. Noon in the park works.',
      createdAt: DateTime(2026, 12, 20, 10, 1),
    ),
    for (var i = 0; i < extraAgentBodies.length; i++)
      FakeEnvoyApi.sessionMessage(
        id: 'm-extra-$i',
        sessionId: 'session-a',
        senderKind: 'personalAgent',
        body: extraAgentBodies[i],
        createdAt: DateTime(2026, 12, 20, 10, 2 + i),
      ),
  ];
  return api;
}

FakeEnvoyApi _threadApi({
  bool invitedSelf = false,
  bool includeMessages = true,
  bool takenOver = false,
  String negotiation = 'needsApproval',
  String threadStatus = 'active',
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
  api.threadParticipants['thread-1'] = [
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
  api.threadMessages['thread-1'] = includeMessages
      ? [
          FakeEnvoyApi.threadMessage(
            id: 'tm-1',
            threadId: 'thread-1',
            senderAccountId: 'me-1',
            senderPersonalAgentId: 'agent-1',
            body:
                "Me's personal agent (AI): Elena is free Friday after "
                '7:00 PM near Mission Dolores and prefers '
                'vegetarian-friendly spots. What works for Maya and '
                'Samira?',
            createdAt: DateTime(2026, 12, 20, 10, 19),
          ),
          FakeEnvoyApi.threadMessage(
            id: 'tm-2',
            threadId: 'thread-1',
            senderAccountId: 'acct-maya',
            senderPersonalAgentId: 'agent-maya',
            body:
                "Maya Lin's personal agent (AI): Maya is free at "
                '7:30 PM. Flour + Water has a 7:30 PM patio table with '
                'vegetarian pasta options.',
            createdAt: DateTime(2026, 12, 20, 10, 20),
          ),
          FakeEnvoyApi.threadMessage(
            id: 'tm-3',
            threadId: 'thread-1',
            senderAccountId: 'acct-samira',
            senderPersonalAgentId: 'agent-samira',
            body:
                "Samira Patel's personal agent (AI): 7:30 PM at "
                'Flour + Water works for Samira. Ready to hold the '
                'table if Elena approves the \$40 deposit.',
            createdAt: DateTime(2026, 12, 20, 10, 21),
          ),
        ]
      : [];
  return api;
}

Future<void> _openJoinSheet04(WidgetTester tester) async {
  await tester.ensureVisible(find.text(AppStrings.reviewJoiningAction));
  await tester.pumpAndSettle();
  await tester.tap(find.text(AppStrings.reviewJoiningAction));
  await tester.pumpAndSettle();
}

Future<FakeEnvoyApi> _addParticipantProposalApi(Object failure) async {
  final api = _sessionApi(
    extraAgentBodies: const [
      'I propose we add a participant to the thread: Maya Lin could '
          'join the existing thread.',
    ],
  )
    ..threadFailures.add(failure)
    ..friendThreads = [
      FakeEnvoyApi.friendThread(
        id: 'thread-1',
        purpose: 'Picnic planning thread',
        status: 'active',
        negotiationStatus: 'confirmed',
      ),
    ];
  return api;
}

Future<void> _openAddProposalCard(WidgetTester tester) async {
  await tester.tap(find.text(AppStrings.addParticipantAction));
  await tester.pumpAndSettle();
  expect(find.text(AppStrings.addParticipantHeading), findsOneWidget);
  await tester.tap(find.byKey(const ValueKey('add-participant-thread')));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Picnic planning thread').last);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(_loadRealFonts);

  // ---- Screen 03 Owner Session -------------------------------------
  group('screen 03 owner session', () {
    final route = AppRoutes.sessionDetail('session-a');
    for (final (width, brightness) in _combos) {
      final at = _at(width, brightness);

      testWidgets('loading $at', (tester) async {
        _setSurface(tester, width, brightness);
        final gate = Completer<void>();
        final api = _sessionApi()..listSessionMessagesGate = gate;
        await tester.pumpWidget(_app(api, route));
        await tester.pump();
        await tester.pump();
        expect(find.text(AppStrings.sessionLoading), findsWidgets);
        _expectNoException(tester, at);
        gate.complete();
        await tester.pumpAndSettle();
        expect(find.textContaining('Noon in the park'), findsWidgets);
      });

      testWidgets('empty $at', (tester) async {
        _setSurface(tester, width, brightness);
        final api = FakeEnvoyApi()
          ..ownerSessions = [FakeEnvoyApi.ownerSession(id: 'session-a')];
        api.sessionMessages['session-a'] = [];
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.sessionEmptyHeading), findsOneWidget);
        expect(find.text(AppStrings.sessionEmptyBody), findsWidgets);
        _expectNoException(tester, at);
      });

      testWidgets('load error $at', (tester) async {
        _setSurface(tester, width, brightness);
        final api = _sessionApi()..sessionMessagesPersistentError = _serverError;
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.sessionLoadError), findsOneWidget);
        expect(find.text(AppStrings.retryAction), findsWidgets);
        _expectNoException(tester, at);
      });

      testWidgets('turn submission error keeps draft and prior messages $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = _sessionApi()..sendMessageFailures.add(_serverError);
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('session-composer')),
          'Sunday at noon works',
        );
        await tester.pump();
        await tester.tap(find.text(AppStrings.sendAction));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.sendError), findsOneWidget);
        expect(find.textContaining('Noon in the park'), findsWidgets);
        final field = tester.widget<TextField>(
          find.byKey(const ValueKey('session-composer')),
        );
        expect(field.controller!.text, 'Sunday at noon works');
        _expectNoException(tester, at);
      });

      testWidgets('offline initial shows only the offline banner $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = _sessionApi()
          ..sessionMessagesPersistentError = const EnvoyOfflineException();
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.sessionOfflineBanner), findsOneWidget);
        expect(find.text(AppStrings.sessionLoadError), findsNothing);
        _expectNoException(tester, at);
      });

      testWidgets('offline cached keeps draft and pauses sending $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = _sessionApi()
          ..sendMessageFailures.add(const EnvoyOfflineException());
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('session-composer')),
          'Sunday at noon works',
        );
        await tester.pump();
        await tester.tap(find.text(AppStrings.sendAction));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.sessionOfflineBanner), findsWidgets);
        expect(find.textContaining('Noon in the park'), findsWidgets);
        final field = tester.widget<TextField>(
          find.byKey(const ValueKey('session-composer')),
        );
        expect(field.controller!.text, 'Sunday at noon works');
        final attempts = api.sentBodies.length;
        await tester.tap(find.text(AppStrings.sendAction));
        await tester.pumpAndSettle();
        expect(api.sentBodies.length, attempts);
        _expectNoException(tester, at);
      });

      testWidgets('working motion names the personal agent $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = _sessionApi()
          ..holdAgentReply = true
          ..sentMessageCreatedAt = DateTime(2026, 12, 20);
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('session-composer')),
          'Sunday at noon works',
        );
        await tester.pump();
        await tester.tap(find.text(AppStrings.sendAction));
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byType(AgentActivityMotion), findsOneWidget);
        expect(
          find.text(AppStrings.agentWorkingStatus),
          findsOneWidget,
        );
        _expectNoException(tester, at);
        api.releaseAgentReply('session-a', 'Noon works.');
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();
      });

      testWidgets('populated names the acting personal agent $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        await tester.pumpWidget(_app(_sessionApi(), route));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.yourPersonalAgent), findsWidgets);
        expect(find.textContaining('Noon in the park'), findsWidgets);
        _expectNoException(tester, at);
      });
    }

    for (final (width, brightness) in _combos) {
      final at = _at(width, brightness);

      testWidgets('remembered detail error keeps it unconfirmed $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = _sessionApi(
          extraAgentBodies: const ['Remember: the picnic moves to Saturday.'],
        )..memoryFailures.add(_serverError);
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
        await tester.tap(find.text(AppStrings.confirmMemoryAction));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.memoryConfirmError), findsOneWidget);
        expect(api.memories, isEmpty);
        _expectNoException(tester, at);
      });

      testWidgets('remembered detail offline pauses confirmation $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = _sessionApi(
          extraAgentBodies: const ['Remember: the picnic moves to Saturday.'],
        )..memoryFailures.add(const EnvoyOfflineException());
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
        await tester.tap(find.text(AppStrings.confirmMemoryAction));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.memoryConfirmOffline), findsOneWidget);
        expect(api.memories, isEmpty);
        final confirm = tester.widget<EnvoyButton>(
          find.widgetWithText(
            EnvoyButton,
            AppStrings.confirmMemoryAction,
          ),
        );
        expect(confirm.onPressed, isNull);
        _expectNoException(tester, at);
      });

      testWidgets('friend-thread proposal join sheet $at', (tester) async {
        _setSurface(tester, width, brightness);
        final api = _sessionApi(
          extraAgentBodies: const [
            'Please confirm before I send invitations for a friend '
                'thread with Maya Lin.',
          ],
        );
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
        await tester.tap(find.text(AppStrings.reviewProposalAction));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.joinSheetHeading), findsOneWidget);
        expect(find.text(AppStrings.threadPurposeLabel), findsOneWidget);
        expect(find.text(AppStrings.joinSheetBody), findsOneWidget);
        expect(find.textContaining('joins after you confirm'), findsNothing);
        expect(api.threadRequests, isEmpty);
        expect(api.joiningDecisions, isEmpty);
        _expectNoException(tester, at);
      });

      testWidgets('friend-thread proposal join sheet error $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = _sessionApi(
          extraAgentBodies: const [
            'Please confirm before I send invitations for a friend '
                'thread with Maya Lin.',
          ],
        )..threadFailures.add(_serverError);
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
        await tester.tap(find.text(AppStrings.reviewProposalAction));
        await tester.pumpAndSettle();
        await tester.tap(find.text(AppStrings.confirmJoiningAction));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.joinSheetHeading), findsOneWidget);
        expect(find.text(AppStrings.joinSheetError), findsOneWidget);
        expect(api.threadRequests, hasLength(1));
        expect(api.joiningDecisions, isEmpty);
        _expectNoException(tester, at);
      });

      testWidgets('friend-thread proposal join sheet offline $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = _sessionApi(
          extraAgentBodies: const [
            'Please confirm before I send invitations for a friend '
                'thread with Maya Lin.',
          ],
        )..threadFailures.add(const EnvoyOfflineException());
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
        await tester.tap(find.text(AppStrings.reviewProposalAction));
        await tester.pumpAndSettle();
        await tester.tap(find.text(AppStrings.confirmJoiningAction));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.joinSheetOffline), findsOneWidget);
        expect(api.threadRequests, hasLength(1));
        expect(api.joiningDecisions, isEmpty);
        final send = tester.widget<EnvoyButton>(
          find.widgetWithText(EnvoyButton, AppStrings.confirmJoiningAction),
        );
        expect(send.onPressed, isNull);
        _expectNoException(tester, at);
      });

      testWidgets('add-participant proposal error sends no invitation $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = await _addParticipantProposalApi(_serverError);
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
        await _openAddProposalCard(tester);
        expect(api.addedParticipants, isEmpty);
        await tester.tap(find.text(AppStrings.confirmAddParticipantAction));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.addParticipantError), findsOneWidget);
        expect(api.addedParticipants, hasLength(1));
        expect(api.threadRequests, isEmpty);
        _expectNoException(tester, at);
      });

      testWidgets('add-participant proposal offline pauses confirmation $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = await _addParticipantProposalApi(
          const EnvoyOfflineException(),
        );
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
        await _openAddProposalCard(tester);
        await tester.tap(find.text(AppStrings.confirmAddParticipantAction));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.addParticipantOffline), findsOneWidget);
        expect(api.addedParticipants, hasLength(1));
        final confirm = tester.widget<EnvoyButton>(
          find.widgetWithText(
            EnvoyButton,
            AppStrings.confirmAddParticipantAction,
          ),
        );
        expect(confirm.onPressed, isNull);
        _expectNoException(tester, at);
      });
    }
  });

  // ---- Screen 04 Friend Connections --------------------------------
  group('screen 04 friend connections', () {
    const route = AppRoutes.friends;
    for (final (width, brightness) in _combos) {
      final at = _at(width, brightness);

      testWidgets('loading $at', (tester) async {
        _setSurface(tester, width, brightness);
        final gate = Completer<void>();
        final api = _friendApi()..listFriendshipsGate = gate;
        await tester.pumpWidget(_app(api, route));
        await tester.pump();
        await tester.pump();
        expect(find.text(AppStrings.friendsLoading), findsWidgets);
        _expectNoException(tester, at);
        gate.complete();
        await tester.pumpAndSettle();
        expect(find.text('Maya Lin'), findsWidgets);
      });

      testWidgets('empty $at', (tester) async {
        _setSurface(tester, width, brightness);
        await tester.pumpWidget(_app(FakeEnvoyApi(), route));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.friendsEmptyHeading), findsOneWidget);
        expect(find.text(AppStrings.inviteAction), findsOneWidget);
        expect(find.text(AppStrings.friendThreadsEmptyHeading), findsOneWidget);
        expect(find.text(AppStrings.groupsEmptyHeading), findsOneWidget);
        _expectNoException(tester, at);
      });

      testWidgets('error $at', (tester) async {
        _setSurface(tester, width, brightness);
        final api = _friendApi()..listFriendshipsPersistentError = _serverError;
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.friendsLoadError), findsOneWidget);
        expect(find.text(AppStrings.retryAction), findsWidgets);
        _expectNoException(tester, at);
      });

      testWidgets('offline initial shows only the offline notice $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = _friendApi()
          ..listFriendshipsPersistentError = const EnvoyOfflineException();
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.friendsOfflineBanner), findsOneWidget);
        expect(find.text(AppStrings.friendsLoadError), findsNothing);
        _expectNoException(tester, at);
      });

      testWidgets('offline after load keeps cached friends and pauses actions $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = _friendApi(withThreadsAndGroups: false)
          ..inviteFailures.add(const EnvoyOfflineException());
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
        expect(find.text('Maya Lin'), findsWidgets);
        await tester.tap(find.byKey(const ValueKey('invite-friend')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('invite-email')),
          'alex@example.com',
        );
        await tester.tap(find.byKey(const ValueKey('invite-submit')));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip(AppStrings.closeAction));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.friendsOfflineBanner), findsOneWidget);
        expect(find.text(AppStrings.friendsLoadError), findsNothing);
        expect(find.text('Maya Lin'), findsWidgets);
        final invite = tester.widget<EnvoyButton>(
          find.byKey(const ValueKey('invite-friend')),
        );
        expect(invite.onPressed, isNull);
        final respond = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, AppStrings.respondAction),
        );
        expect(respond.onPressed, isNull);
        _expectNoException(tester, at);
      });

      testWidgets('populated lists threads and groups $at', (tester) async {
        _setSurface(tester, width, brightness);
        await tester.pumpWidget(_app(_friendApi(), route));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.needsConsentHeading), findsOneWidget);
        expect(find.text(AppStrings.connectedHeading(2)), findsOneWidget);
        expect(find.text('Jordan Kim'), findsOneWidget);
        expect(find.text('Maya Lin'), findsWidgets);
        expect(find.text(AppStrings.reviewJoiningAction), findsOneWidget);
        expect(find.text(AppStrings.openFriendThreadAction), findsOneWidget);
        expect(find.text('Close Friends'), findsOneWidget);
        _expectNoException(tester, at);
      });

      testWidgets('empty friend threads and group list prompts $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = _friendApi(withThreadsAndGroups: false);
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.friendThreadsEmptyHeading), findsOneWidget);
        expect(find.text(AppStrings.groupsEmptyHeading), findsOneWidget);
        _expectNoException(tester, at);
      });
    }

    for (final (width, brightness) in _combos) {
      final at = _at(width, brightness);

      testWidgets('invite sheet error keeps the sheet and invites nobody $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = _friendApi()
          ..inviteFailures.add(
            const EnvoyApiException(
              statusCode: 404,
              code: 'not_found',
              message: 'No account for that email.',
            ),
          );
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('invite-friend')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('invite-email')),
          'nobody@example.com',
        );
        await tester.tap(find.byKey(const ValueKey('invite-submit')));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.inviteHeading), findsOneWidget);
        expect(find.text(AppStrings.inviteNoAccount), findsOneWidget);
        expect(api.invitedEmails, ['nobody@example.com']);
        _expectNoException(tester, at);
      });

      testWidgets('join confirmation sheet error stays unjoined $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = _friendApi()..threadFailures.add(_serverError);
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
        await _openJoinSheet04(tester);
        expect(find.text(AppStrings.threadJoinHeading), findsOneWidget);
        await tester.tap(find.text(AppStrings.confirmThreadJoinAction));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.threadJoinError), findsOneWidget);
        expect(find.text(AppStrings.threadJoinHeading), findsOneWidget);
        expect(find.text(AppStrings.threadJoined), findsNothing);
        _expectNoException(tester, at);
      });

      testWidgets('join confirmation sheet offline disables confirm $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = _friendApi()
          ..threadFailures.add(const EnvoyOfflineException());
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
        await _openJoinSheet04(tester);
        await tester.tap(find.text(AppStrings.confirmThreadJoinAction));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.threadJoinOffline), findsWidgets);
        expect(find.text(AppStrings.threadJoined), findsNothing);
        final confirm = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, AppStrings.confirmThreadJoinAction),
        );
        expect(confirm.onPressed, isNull);
        _expectNoException(tester, at);
      });

      testWidgets('safety sheet error stays inside the sheet $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = _friendApi()..blockFailures.add(_serverError);
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
        final overflow = find.byTooltip(
          '${AppStrings.manageFriendSemantics} Maya Lin',
        );
        await tester.ensureVisible(overflow);
        await tester.pumpAndSettle();
        await tester.tap(overflow);
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.sheetTitle), findsOneWidget);
        await tester.tap(find.text(AppStrings.blockFriend));
        await tester.pumpAndSettle();
        await tester.tap(find.text(AppStrings.confirmBlock));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.sheetError), findsOneWidget);
        expect(find.text(AppStrings.sheetTitle), findsOneWidget);
        expect(find.text(AppStrings.confirmBlock), findsOneWidget);
        _expectNoException(tester, at);
      });
    }
  });

  // ---- Screen 05 Friend Thread -------------------------------------
  group('screen 05 friend thread', () {
    final route = AppRoutes.threadDetail('thread-1');
    for (final (width, brightness) in _combos) {
      final at = _at(width, brightness);

      testWidgets('loading $at', (tester) async {
        _setSurface(tester, width, brightness);
        final gate = Completer<void>();
        final api = _threadApi()..threadDetailGate = gate;
        await tester.pumpWidget(_app(api, route));
        await tester.pump();
        await tester.pump();
        expect(find.text(AppStrings.threadLoading), findsOneWidget);
        _expectNoException(tester, at);
        gate.complete();
        await tester.pumpAndSettle();
        expect(find.textContaining('Maya is free at 7:30 PM'), findsOneWidget);
      });

      testWidgets('empty prompt names joined participants $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = _threadApi(
          includeMessages: false,
          negotiation: 'proposed',
        );
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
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
        _expectNoException(tester, at);
      });

      testWidgets('load error shows inline retry $at', (tester) async {
        _setSurface(tester, width, brightness);
        final api = _threadApi()..threadDetailPersistentError = _serverError;
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.threadLoadError), findsOneWidget);
        expect(find.text(AppStrings.retryAction), findsOneWidget);
        _expectNoException(tester, at);
      });

      testWidgets('offline initial shows only the offline banner $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = _threadApi()
          ..threadDetailPersistentError = const EnvoyOfflineException();
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.threadOfflineBanner), findsOneWidget);
        expect(find.text(AppStrings.threadLoadError), findsNothing);
        expect(find.text(AppStrings.retryAction), findsOneWidget);
        _expectNoException(tester, at);
      });

      testWidgets('offline after load keeps cached messages and pauses actions $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = _threadApi(takenOver: true, negotiation: 'confirmed')
          ..sendThreadFailures.add(const EnvoyOfflineException());
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('thread-composer')),
          'Holding the table',
        );
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('thread-send-button')));
        await tester.pumpAndSettle();
        expect(find.textContaining('Maya is free at 7:30 PM'), findsOneWidget);
        expect(find.text(AppStrings.threadOfflineBanner), findsOneWidget);
        final field = tester.widget<TextField>(
          find.byKey(const ValueKey('thread-composer')),
        );
        expect(field.controller!.text, 'Holding the table');
        final takeover = tester.widget<OutlinedButton>(
          find.byKey(const ValueKey('thread-takeover')),
        );
        expect(takeover.onPressed, isNull);
        await tester.tap(find.byKey(const ValueKey('thread-report')));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.reportSheetOffline), findsOneWidget);
        final submit = tester.widget<OutlinedButton>(
          find.widgetWithText(OutlinedButton, AppStrings.reportSheetSubmit),
        );
        expect(submit.onPressed, isNull);
        _expectNoException(tester, at);
      });

      testWidgets('working motion names the negotiating agent $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = _threadApi(negotiation: 'proposed');
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
        expect(find.byType(AgentActivityMotion), findsOneWidget);
        expect(
          find.text(
            AppStrings.threadWorkingStatus(
              AppStrings.friendAgentName('Maya Lin'),
            ),
          ),
          findsOneWidget,
        );
        _expectNoException(tester, at);
      });

      testWidgets('populated names every acting personal agent $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = _threadApi();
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
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
        expect(find.text('Friday dinner'), findsOneWidget);
        expect(find.text(AppStrings.threadAgentCount(3)), findsOneWidget);
        expect(find.text(AppStrings.threadOwnAgentActiveState), findsOneWidget);
        expect(
          find.text(AppStrings.friendAgentActiveState('Maya Lin')),
          findsOneWidget,
        );
        expect(
          find.text(
            AppStrings.agentHeaderLabel(AppStrings.threadOwnAgentLabel),
          ),
          findsOneWidget,
        );
        expect(
          find.text(
            AppStrings.agentHeaderLabel(AppStrings.friendAgentName('Maya Lin')),
          ),
          findsOneWidget,
        );
        expect(find.textContaining('personal agent (AI):'), findsNothing);
        expect(find.text(AppStrings.threadOwnerPill('Maya Lin')), findsOneWidget);
        expect(find.text('I will call the restaurant.'), findsOneWidget);
        expect(find.text(AppStrings.threadStatusNeedsApproval), findsOneWidget);
        _expectNoException(tester, at);
      });

      testWidgets('takeover sends only after takeover and drafts while active $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = _threadApi();
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('thread-composer')),
          'See you at 7:30',
        );
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('thread-send-button')));
        await tester.pumpAndSettle();
        expect(api.sentThreadBodies, isEmpty);
        await tester.tap(find.byKey(const ValueKey('thread-takeover')));
        await tester.pumpAndSettle();
        expect(api.controlModeChanges, [
          ('thread-1', ThreadParticipantControlMode.ownerTakeover),
        ]);
        expect(find.text(AppStrings.threadOwnAgentPausedState), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('thread-send-button')));
        await tester.pumpAndSettle();
        expect(api.sentThreadBodies, [('thread-1', 'See you at 7:30')]);
        await tester.tap(find.byKey(const ValueKey('thread-takeover')));
        await tester.pumpAndSettle();
        expect(api.controlModeChanges.last, (
          'thread-1',
          ThreadParticipantControlMode.agentActive,
        ));
        _expectNoException(tester, at);
      });

      testWidgets('join confirmation sheet only joins own agent $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = _threadApi(
          invitedSelf: true,
          threadStatus: 'pending',
          negotiation: 'proposed',
        );
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.threadJoinHeading), findsOneWidget);
        expect(find.text(AppStrings.threadJoinSelfAgent), findsWidgets);
        expect(api.joiningDecisions, isEmpty);
        await tester.tap(find.text(AppStrings.confirmThreadJoinAction));
        await tester.pumpAndSettle();
        expect(api.joiningDecisions, [
          ('thread-1', ThreadParticipantJoiningStatus.confirmed),
        ]);
        expect(find.text(AppStrings.threadJoinHeading), findsNothing);
        expect(find.text(AppStrings.threadJoined), findsOneWidget);
        _expectNoException(tester, at);
      });
    }

    for (final (width, brightness) in _combos) {
      final at = _at(width, brightness);

      testWidgets('join sheet error stays unjoined and retries inside $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = _threadApi(
          invitedSelf: true,
          threadStatus: 'pending',
          negotiation: 'proposed',
        )..threadFailures.add(_serverError);
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
        await tester.tap(find.text(AppStrings.confirmThreadJoinAction));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.threadJoinError), findsOneWidget);
        expect(find.text(AppStrings.threadJoinHeading), findsOneWidget);
        expect(find.text(AppStrings.threadJoined), findsNothing);
        await tester.tap(find.text(AppStrings.retryAction));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.threadJoinHeading), findsNothing);
        expect(find.text(AppStrings.threadJoined), findsOneWidget);
        _expectNoException(tester, at);
      });

      testWidgets('join sheet offline pauses confirm $at', (tester) async {
        _setSurface(tester, width, brightness);
        final api = _threadApi(
          invitedSelf: true,
          threadStatus: 'pending',
          negotiation: 'proposed',
        )..threadFailures.add(const EnvoyOfflineException());
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
        await tester.tap(find.text(AppStrings.confirmThreadJoinAction));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.threadJoinOffline), findsWidgets);
        final confirm = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, AppStrings.confirmThreadJoinAction),
        );
        expect(confirm.onPressed, isNull);
        expect(find.text(AppStrings.threadJoined), findsNothing);
        _expectNoException(tester, at);
      });

      testWidgets('report and block sheet error stays inside the sheet $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = _threadApi()..safetyReportFailures.add(_serverError);
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('thread-report')));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.reportSheetTitle), findsOneWidget);
        await tester.tap(find.text(AppStrings.reportSheetSubmit));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.reportSheetError), findsOneWidget);
        expect(find.text(AppStrings.reportSheetTitle), findsOneWidget);
        _expectNoException(tester, at);
      });

      testWidgets('add participant shortcut opens proposal and invites nobody $at', (
        tester,
      ) async {
        _setSurface(tester, width, brightness);
        final api = _threadApi(negotiation: 'confirmed');
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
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
        _expectNoException(tester, at);
      });
    }
  });
}
