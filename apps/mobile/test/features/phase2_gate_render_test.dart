// Phase 2 gate rendered-state matrix (issue #48): screens
// 02/03/06/07/08 in EVERY declared state (screen scope plus the
// component-scope states of screen 03's proposal/memory/add-
// participant cards and screen 08's decision sheet) at the 390px
// and 320px targets in light and dark, judged against each screen
// document's Visual Focus and the Stitch composition. Like the
// Phase 1 gate (#27), these assert state presence and absence of
// layout exceptions at each target/theme with the real embedded
// fonts loaded; appearance was verified by rendering and viewing
// captures of these states, never by golden assertions here
// (apps/mobile/AGENTS.md test scope). Screen 06's form region
// must read as a form: the empty state asserts the policy editor
// radios/text fields are present under the deny-by-default note.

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

import '../support/fake_envoy_api.dart';

const _combos = <(double, Brightness)>[
  (390.0, Brightness.light),
  (390.0, Brightness.dark),
  (320.0, Brightness.light),
  (320.0, Brightness.dark),
];

void _setSurface(WidgetTester tester, double width, Brightness brightness) {
  tester.view.physicalSize = Size(width, 1600);
  tester.view.devicePixelRatio = 1.0;
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  addTearDown(() {
    tester.view.reset();
    tester.platformDispatcher.clearPlatformBrightnessTestValue();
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
}

FakeEnvoyApi _seededSession({bool withFriendship = true}) {
  final api = FakeEnvoyApi(
    friendships: withFriendship
        ? [
            FakeEnvoyApi.friendship(
              id: 'fs-maya',
              otherId: 'acct-maya',
              counterpartDisplayName: 'Maya Lin',
              myWire: 'consented',
              otherWire: 'consented',
              status: 'active',
            ),
          ]
        : const [],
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
  ];
  return api;
}

FakeEnvoyApi _populated() {
  final api = _seededSession()
    ..policyRules = [
      FakeEnvoyApi.policyRule(
        id: 'rule-1',
        category: 'scheduling',
        effect: 'allow',
      ),
    ]
    ..responseDesignText = 'Warm and brief, plain about dates.'
    ..spendLimitMinor = 2500
    ..spendCurrency = 'USD'
    ..memories = [
      FakeEnvoyApi.memory(
        id: 'mem-1',
        label: 'Picnic day',
        detailText: 'Sunday picnics in the park',
      ),
    ]
    ..approvals = [
      FakeEnvoyApi.approval(
        id: 'appr-1',
        actionSummary: 'Book Riverside Hall for Saturday',
        counterpartyLabel: 'Riverside Hall',
        amountMinor: 12000,
        amountCurrency: 'USD',
      ),
    ];
  return api;
}

const _serverError = EnvoyApiException(
  statusCode: 500,
  code: 'internal',
  message: 'boom',
);

void _expectNoException(WidgetTester tester, String label) {
  expect(tester.takeException(), isNull, reason: label);
}

void main() {
  setUpAll(_loadRealFonts);

  // ---- Screen 02 (Visual Focus: owner session list) ----------------
  group('screen 02 sessions', () {
    for (final (width, brightness) in _combos) {
      final at = '${width.toInt()}px ${brightness.name}';
      testWidgets('loading $at', (tester) async {
        _setSurface(tester, width, brightness);
        final gate = Completer<void>();
        final api = _populated()..listOwnerSessionsGate = gate;
        await tester.pumpWidget(_app(api, AppRoutes.sessions));
        await tester.pump();
        await tester.pump();
        expect(find.text(AppStrings.sessionsLoading), findsWidgets);
        _expectNoException(tester, at);
        gate.complete();
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.sessionActive), findsWidgets);
      });

      testWidgets('empty $at', (tester) async {
        _setSurface(tester, width, brightness);
        await tester.pumpWidget(_app(FakeEnvoyApi(), AppRoutes.sessions));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.sessionsEmptyHeading), findsOneWidget);
        _expectNoException(tester, at);
      });

      testWidgets('error $at', (tester) async {
        _setSurface(tester, width, brightness);
        final api = _populated()..ownerSessionsPersistentError = _serverError;
        await tester.pumpWidget(_app(api, AppRoutes.sessions));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.sessionsLoadError), findsOneWidget);
        expect(find.text(AppStrings.retryAction), findsWidgets);
        _expectNoException(tester, at);
      });

      testWidgets('offline $at', (tester) async {
        _setSurface(tester, width, brightness);
        final api = _populated()
          ..ownerSessionsPersistentError = const EnvoyOfflineException();
        await tester.pumpWidget(_app(api, AppRoutes.sessions));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.sessionsOfflineBanner), findsOneWidget);
        expect(find.text(AppStrings.sessionsLoadError), findsNothing);
        _expectNoException(tester, at);
      });

      testWidgets('populated $at', (tester) async {
        _setSurface(tester, width, brightness);
        await tester.pumpWidget(_app(_populated(), AppRoutes.sessions));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.sessionActive), findsWidgets);
        _expectNoException(tester, at);
      });
    }
  });

  // ---- Screen 03 (Visual Focus: message conversation) --------------
  group('screen 03 session', () {
    final route = AppRoutes.sessionDetail('session-a');
    for (final (width, brightness) in _combos) {
      final at = '${width.toInt()}px ${brightness.name}';
      testWidgets('loading $at', (tester) async {
        _setSurface(tester, width, brightness);
        final gate = Completer<void>();
        final api = _seededSession()..listSessionMessagesGate = gate;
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
        _expectNoException(tester, at);
      });

      testWidgets('error $at', (tester) async {
        _setSurface(tester, width, brightness);
        final api = _seededSession()
          ..sessionMessagesPersistentError = _serverError;
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.sessionLoadError), findsOneWidget);
        _expectNoException(tester, at);
      });

      testWidgets('offline after load keeps cached messages readable $at', (
        tester,
      ) async {
        // Declared offline state: cached messages readable, draft
        // kept, sending paused. Reached via an offline send failure
        // after a successful load (the screen's offline derivation).
        _setSurface(tester, width, brightness);
        final api = _seededSession()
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
        expect(find.text(AppStrings.sessionLoadError), findsNothing);
        expect(find.textContaining('Noon in the park'), findsWidgets);
        final field = tester.widget<TextField>(
          find.byKey(const ValueKey('session-composer')),
        );
        expect(field.controller!.text, 'Sunday at noon works');
        _expectNoException(tester, at);
      });

      testWidgets('populated names the acting agent $at', (tester) async {
        _setSurface(tester, width, brightness);
        await tester.pumpWidget(_app(_seededSession(), route));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.yourPersonalAgent), findsWidgets);
        expect(find.textContaining('Noon in the park'), findsWidgets);
        _expectNoException(tester, at);
      });

      testWidgets('working panel $at', (tester) async {
        _setSurface(tester, width, brightness);
        final api = _seededSession()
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
        _expectNoException(tester, at);
        api.releaseAgentReply('session-a', 'Noon works.');
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();
      });
    }

    // Component-scope states (screen 03 States table).
    testWidgets('remembered-detail error keeps detail unconfirmed (all targets)', (
      tester,
    ) async {
      for (final (width, brightness) in _combos) {
        _setSurface(tester, width, brightness);
        final api = _seededSession()..memoryFailures.add(_serverError);
        api.sessionMessages['session-a']!.add(
          FakeEnvoyApi.sessionMessage(
            id: 'm-agent-2',
            sessionId: 'session-a',
            senderKind: 'personalAgent',
            body: 'Remember: the picnic moves to Saturday.',
            createdAt: DateTime(2026, 12, 20, 10, 2),
          ),
        );
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.memoryPromptHeading), findsOneWidget);
        await tester.tap(find.text(AppStrings.confirmMemoryAction));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.memoryConfirmError), findsOneWidget);
        expect(api.memories, isEmpty);
        _expectNoException(tester, '${width.toInt()}px ${brightness.name}');
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }
    });

    testWidgets('remembered-detail offline pauses confirmation (all targets)', (
      tester,
    ) async {
      for (final (width, brightness) in _combos) {
        _setSurface(tester, width, brightness);
        final api = _seededSession()
          ..memoryFailures.add(const EnvoyOfflineException());
        api.sessionMessages['session-a']!.add(
          FakeEnvoyApi.sessionMessage(
            id: 'm-agent-2',
            sessionId: 'session-a',
            senderKind: 'personalAgent',
            body: 'Remember: the picnic moves to Saturday.',
            createdAt: DateTime(2026, 12, 20, 10, 2),
          ),
        );
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
        await tester.tap(find.text(AppStrings.confirmMemoryAction));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.memoryConfirmOffline), findsOneWidget);
        expect(api.memories, isEmpty);
        _expectNoException(tester, '${width.toInt()}px ${brightness.name}');
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }
    });

    Future<FakeEnvoyApi> proposalApi(Object failure) async {
      final api = _seededSession()..threadFailures.add(failure);
      api.sessionMessages['session-a']!.add(
        FakeEnvoyApi.sessionMessage(
          id: 'm-agent-3',
          sessionId: 'session-a',
          senderKind: 'personalAgent',
          body:
              'Please confirm before I send invitations for a friend '
              'thread with Maya Lin.',
          createdAt: DateTime(2026, 12, 20, 10, 2),
        ),
      );
      return api;
    }

    testWidgets('join sheet error keeps proposal unconfirmed (all targets)', (
      tester,
    ) async {
      for (final (width, brightness) in _combos) {
        _setSurface(tester, width, brightness);
        final api = await proposalApi(_serverError);
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
        await tester.tap(find.text(AppStrings.reviewProposalAction));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.joinSheetHeading), findsOneWidget);
        await tester.tap(find.text(AppStrings.confirmJoiningAction));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.joinSheetError), findsOneWidget);
        expect(api.threadRequests, hasLength(1)); // attempted, refused
        expect(api.joiningDecisions, isEmpty);
        _expectNoException(tester, '${width.toInt()}px ${brightness.name}');
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }
    });

    testWidgets('join sheet offline disables sending (all targets)', (
      tester,
    ) async {
      for (final (width, brightness) in _combos) {
        _setSurface(tester, width, brightness);
        final api = await proposalApi(const EnvoyOfflineException());
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
        await tester.tap(find.text(AppStrings.reviewProposalAction));
        await tester.pumpAndSettle();
        await tester.tap(find.text(AppStrings.confirmJoiningAction));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.joinSheetOffline), findsOneWidget);
        expect(api.joiningDecisions, isEmpty);
        _expectNoException(tester, '${width.toInt()}px ${brightness.name}');
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }
    });

    Future<FakeEnvoyApi> addParticipantApi(Object failure) async {
      final api = _seededSession()
        ..threadFailures.add(failure)
        ..friendThreads = [
          FriendThread(
            id: 'thread-1',
            purpose: 'Picnic planning thread',
            status: FriendThreadStatus.active,
            negotiationStatus: FriendThreadNegotiationStatus.confirmed,
            createdAt: DateTime(2026, 12, 20),
            updatedAt: DateTime(2026, 12, 20),
          ),
        ];
      api.sessionMessages['session-a']!.add(
        FakeEnvoyApi.sessionMessage(
          id: 'm-agent-4',
          sessionId: 'session-a',
          senderKind: 'personalAgent',
          body:
              'I propose we add a participant to the thread: Maya Lin '
              'could join the existing thread.',
          createdAt: DateTime(2026, 12, 20, 10, 2),
        ),
      );
      return api;
    }

    Future<void> openAddCard(WidgetTester tester) async {
      await tester.tap(find.text(AppStrings.addParticipantAction));
      await tester.pumpAndSettle();
      expect(find.text(AppStrings.addParticipantHeading), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('add-participant-thread')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Picnic planning thread').last);
      await tester.pumpAndSettle();
    }

    testWidgets('add-participant error sends no invitation (all targets)', (
      tester,
    ) async {
      for (final (width, brightness) in _combos) {
        _setSurface(tester, width, brightness);
        final api = await addParticipantApi(_serverError);
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
        await openAddCard(tester);
        await tester.tap(find.text(AppStrings.confirmAddParticipantAction));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.addParticipantError), findsOneWidget);
        // The fake records the attempt before injecting the failure;
        // the inline error above is the refusal the owner sees.
        expect(api.addedParticipants, hasLength(1));
        _expectNoException(tester, '${width.toInt()}px ${brightness.name}');
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }
    });

    testWidgets('add-participant offline pauses confirmation (all targets)', (
      tester,
    ) async {
      for (final (width, brightness) in _combos) {
        _setSurface(tester, width, brightness);
        final api = await addParticipantApi(const EnvoyOfflineException());
        await tester.pumpWidget(_app(api, route));
        await tester.pumpAndSettle();
        await openAddCard(tester);
        await tester.tap(find.text(AppStrings.confirmAddParticipantAction));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.addParticipantOffline), findsOneWidget);
        expect(api.addedParticipants, hasLength(1));
        _expectNoException(tester, '${width.toInt()}px ${brightness.name}');
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }
    });
  });

  // ---- Screen 06 (Visual Focus: owner controls form) ---------------
  group('screen 06 agent controls', () {
    for (final (width, brightness) in _combos) {
      final at = '${width.toInt()}px ${brightness.name}';
      testWidgets('loading $at', (tester) async {
        _setSurface(tester, width, brightness);
        final gate = Completer<void>();
        final api = _populated()..listPolicyRulesGate = gate;
        await tester.pumpWidget(_app(api, AppRoutes.agentControls));
        await tester.pump();
        await tester.pump();
        expect(find.text(AppStrings.controlsLoading), findsWidgets);
        _expectNoException(tester, at);
        gate.complete();
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.policyRulesHeading), findsWidgets);
      });

      testWidgets('empty form reads as a form $at', (tester) async {
        _setSurface(tester, width, brightness);
        await tester.pumpWidget(_app(FakeEnvoyApi(), AppRoutes.agentControls));
        await tester.pumpAndSettle();
        // Blank form stating missing permission denies the action,
        // with the rule editor presented as a form (radio groups,
        // spend-limit and response-design text fields, save action).
        expect(find.text(AppStrings.noPolicyRulesHeading), findsWidgets);
        expect(find.text(AppStrings.addRuleAction), findsOneWidget);
        expect(find.text(AppStrings.policyEditorHeading), findsNothing);
        expect(find.text(AppStrings.spendLimitHeading), findsWidgets);
        expect(find.text(AppStrings.responseDesignLabel), findsWidgets);
        expect(find.text(AppStrings.noConnectedAccounts), findsWidgets);
        _expectNoException(tester, at);

        await tester.tap(find.text(AppStrings.addRuleAction));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.policyEditorHeading), findsOneWidget);
        expect(find.text(AppStrings.policyCategoryLegend), findsWidgets);
        _expectNoException(tester, at);
      });

      testWidgets('error $at', (tester) async {
        _setSurface(tester, width, brightness);
        final api = _populated()..controlsPersistentError = _serverError;
        await tester.pumpWidget(_app(api, AppRoutes.agentControls));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.controlsLoadError), findsOneWidget);
        _expectNoException(tester, at);
      });

      testWidgets('offline $at', (tester) async {
        _setSurface(tester, width, brightness);
        final api = _populated()
          ..controlsPersistentError = const EnvoyOfflineException();
        await tester.pumpWidget(_app(api, AppRoutes.agentControls));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.controlsOfflineBanner), findsOneWidget);
        expect(find.text(AppStrings.controlsLoadError), findsNothing);
        _expectNoException(tester, at);
      });

      testWidgets('populated form $at', (tester) async {
        _setSurface(tester, width, brightness);
        await tester.pumpWidget(_app(_populated(), AppRoutes.agentControls));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.policyRulesHeading), findsWidgets);
        expect(find.text(AppStrings.categoryScheduling), findsWidgets);
        expect(find.text(AppStrings.saveControlsAction), findsWidgets);
        _expectNoException(tester, at);
      });
    }
  });

  // ---- Screen 07 (Visual Focus: confirmed memory list) -------------
  group('screen 07 memory', () {
    for (final (width, brightness) in _combos) {
      final at = '${width.toInt()}px ${brightness.name}';
      testWidgets('loading $at', (tester) async {
        _setSurface(tester, width, brightness);
        final gate = Completer<void>();
        final api = _populated()..listMemoriesGate = gate;
        await tester.pumpWidget(_app(api, AppRoutes.memory));
        await tester.pump();
        await tester.pump();
        expect(find.text(AppStrings.memoryLoading), findsWidgets);
        _expectNoException(tester, at);
        gate.complete();
        await tester.pumpAndSettle();
        expect(find.text('Picnic day'), findsWidgets);
      });

      testWidgets('empty $at', (tester) async {
        _setSurface(tester, width, brightness);
        await tester.pumpWidget(_app(FakeEnvoyApi(), AppRoutes.memory));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.memoryEmptyHeading), findsOneWidget);
        _expectNoException(tester, at);
      });

      testWidgets('error $at', (tester) async {
        _setSurface(tester, width, brightness);
        final api = _populated()..memoriesPersistentError = _serverError;
        await tester.pumpWidget(_app(api, AppRoutes.memory));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.memoryLoadError), findsOneWidget);
        _expectNoException(tester, at);
      });

      testWidgets('offline $at', (tester) async {
        _setSurface(tester, width, brightness);
        final api = _populated()
          ..memoriesPersistentError = const EnvoyOfflineException();
        await tester.pumpWidget(_app(api, AppRoutes.memory));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.memoryOfflineBanner), findsOneWidget);
        expect(find.text(AppStrings.memoryLoadError), findsNothing);
        _expectNoException(tester, at);
      });

      testWidgets('populated $at', (tester) async {
        _setSurface(tester, width, brightness);
        await tester.pumpWidget(_app(_populated(), AppRoutes.memory));
        await tester.pumpAndSettle();
        expect(find.text('Picnic day'), findsWidgets);
        _expectNoException(tester, at);
      });
    }
  });

  // ---- Screen 08 (Visual Focus: pending approval list) -------------
  group('screen 08 approvals', () {
    for (final (width, brightness) in _combos) {
      final at = '${width.toInt()}px ${brightness.name}';
      testWidgets('loading $at', (tester) async {
        _setSurface(tester, width, brightness);
        final gate = Completer<void>();
        final api = _populated()..listApprovalsGate = gate;
        await tester.pumpWidget(_app(api, AppRoutes.approvals));
        await tester.pump();
        await tester.pump();
        expect(find.text(AppStrings.approvalsLoading), findsWidgets);
        _expectNoException(tester, at);
        gate.complete();
        await tester.pumpAndSettle();
        expect(find.text('Book Riverside Hall for Saturday'), findsWidgets);
      });

      testWidgets('empty $at', (tester) async {
        _setSurface(tester, width, brightness);
        await tester.pumpWidget(_app(FakeEnvoyApi(), AppRoutes.approvals));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.approvalsEmptyHeading), findsOneWidget);
        _expectNoException(tester, at);
      });

      testWidgets('error $at', (tester) async {
        _setSurface(tester, width, brightness);
        final api = _populated()..approvalsPersistentError = _serverError;
        await tester.pumpWidget(_app(api, AppRoutes.approvals));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.approvalsLoadError), findsOneWidget);
        _expectNoException(tester, at);
      });

      testWidgets('offline $at', (tester) async {
        _setSurface(tester, width, brightness);
        final api = _populated()
          ..approvalsPersistentError = const EnvoyOfflineException();
        await tester.pumpWidget(_app(api, AppRoutes.approvals));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.approvalsOfflineBanner), findsOneWidget);
        expect(find.text(AppStrings.approvalsLoadError), findsNothing);
        _expectNoException(tester, at);
      });

      testWidgets('populated $at', (tester) async {
        _setSurface(tester, width, brightness);
        await tester.pumpWidget(_app(_populated(), AppRoutes.approvals));
        await tester.pumpAndSettle();
        expect(
          find.text('Book Riverside Hall for Saturday'),
          findsWidgets,
        );
        expect(find.text(AppStrings.pendingApprovalPill), findsNothing);
        _expectNoException(tester, at);
      });
    }

    testWidgets('decision sheet error stays pending (all targets)', (
      tester,
    ) async {
      for (final (width, brightness) in _combos) {
        _setSurface(tester, width, brightness);
        final api = _populated()
          ..approvalFailures.add(
            const EnvoyApiException(
              statusCode: 409,
              code: 'conflict',
              message: 'Already decided.',
            ),
          );
        await tester.pumpWidget(_app(api, AppRoutes.approvals));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Book Riverside Hall for Saturday'));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.approvalSheetHeading), findsOneWidget);
        await tester.tap(find.text(AppStrings.approveAction).first);
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.decisionError), findsOneWidget);
        expect(api.approvals.single.status, ApprovalRequestStatus.pending);
        _expectNoException(tester, '${width.toInt()}px ${brightness.name}');
        await tester.tap(find.text(AppStrings.cancelDecisionAction));
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }
    });
  });
}
