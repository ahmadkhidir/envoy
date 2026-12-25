// Stitch-look render evidence for Screens 02, 03, 06, 07, 08
// (issue #62, apps/mobile/AGENTS.md Design authority): every declared
// state is rendered at the 390px and 320px targets in light and dark
// for the side-by-side montage against Stitch HTML at 390px. These
// captures are the PR evidence set; behavior is asserted by the
// screen tests and phase2_gate_render_test.dart, not by these files.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app.dart';
import 'package:mobile/data/client/envoy_api.dart';
import 'package:mobile/data/envoy_models.dart';
import 'package:mobile/l10n/app_strings.dart';
import 'package:mobile/routing/app_routes.dart';

import '../support/fake_envoy_api.dart';

const _serverError = EnvoyApiException(
  statusCode: 500,
  code: 'internal',
  message: 'boom',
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
    // MaterialIcons ships with the engine; labels remain readable.
  }
}

void _setSurface(
  WidgetTester tester,
  double width,
  Brightness brightness, {
  double height = 900,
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

Future<void> _fitHeight(WidgetTester tester, double width) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 80)),
  );
  await tester.pump();
  var height = tester.view.physicalSize.height / tester.view.devicePixelRatio;
  for (var attempt = 0; attempt < 5; attempt++) {
    final scrollView = find.byType(SingleChildScrollView);
    if (scrollView.evaluate().isEmpty) return;
    final finder = find.descendant(
      of: scrollView.first,
      matching: find.byType(Scrollable),
    );
    if (finder.evaluate().isEmpty) return;
    final state = tester.state<ScrollableState>(finder.first);
    final remaining = state.position.maxScrollExtent;
    if (remaining <= 0) return;
    height += remaining;
    tester.view.physicalSize = Size(width, height.ceilToDouble());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<void> _capture(WidgetTester tester, String name) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 80)),
  );
  await tester.pump();
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('../goldens/look_screens/$name.png'),
  );
}

const _targets = <(double, Brightness, String)>[
  (390.0, Brightness.light, '390-light'),
  (390.0, Brightness.dark, '390-dark'),
  (320.0, Brightness.light, '320-light'),
  (320.0, Brightness.dark, '320-dark'),
];

FakeEnvoyApi _friendApi() {
  return FakeEnvoyApi(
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
    groups: [
      ListFriendGroupsResponseItem(
        id: 'group-1',
        ownerAccountId: 'me-1',
        name: 'Weekend Crew',
        createdAt: DateTime.utc(2026, 12, 20),
        updatedAt: DateTime.utc(2026, 12, 20),
        memberAccountIds: const ['acct-maya'],
      ),
    ],
  );
}

FakeEnvoyApi _sessionApi({List<String> extraAgentBodies = const []}) {
  final api = _friendApi()
    ..ownerSessions = [FakeEnvoyApi.ownerSession(id: 'session-a')];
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

FakeEnvoyApi _controlsPopulated() {
  return _friendApi()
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

FakeEnvoyApi _memoryPopulated() {
  return FakeEnvoyApi()
    ..memories = [
      FakeEnvoyApi.memory(
        id: 'mem-1',
        label: 'Dietary preference',
        detailText:
            'Vegetarian; prefers outdoor patio seating near Mission Dolores.',
      ),
      FakeEnvoyApi.memory(
        id: 'mem-2',
        label: 'Travel & lodging',
        detailText:
            'Quiet boutique hotels near transit; aisle seat on flights.',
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
        requesterDisplayName: 'Elena',
      ),
      FakeEnvoyApi.approval(
        id: 'appr-2',
        actionSummary: 'Share phone number with Jordan Kim',
        counterpartyLabel: "Jordan Kim's Personal Agent",
        actionCategory: 'dataSharing',
        actionType: 'other',
        approvalReason: 'highRisk',
        requesterDisplayName: 'Elena',
      ),
    ];
}

Future<void> _openApproval(WidgetTester tester) async {
  await tester.tap(find.text('Pay reservation deposit for Friday dinner'));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(_loadRealFonts);

  // ---- Screen 02 ---------------------------------------------------
  group('screen 02 look', () {
    for (final (width, brightness, label) in _targets) {
      testWidgets('02 populated $label', (tester) async {
        _setSurface(tester, width, brightness);
        final api = FakeEnvoyApi()
          ..ownerSessions = [
            FakeEnvoyApi.ownerSession(id: 'session-a'),
            FakeEnvoyApi.ownerSession(id: 'session-b', status: 'closed'),
          ];
        await tester.pumpWidget(_app(api, AppRoutes.sessions));
        await tester.pumpAndSettle();
        await _fitHeight(tester, width);
        await _capture(tester, '02-sessions-populated-$label');
      });

      testWidgets('02 empty $label', (tester) async {
        _setSurface(tester, width, brightness);
        await tester.pumpWidget(_app(FakeEnvoyApi(), AppRoutes.sessions));
        await tester.pumpAndSettle();
        await _fitHeight(tester, width);
        await _capture(tester, '02-sessions-empty-$label');
      });

      testWidgets('02 loading $label', (tester) async {
        _setSurface(tester, width, brightness);
        final gate = Completer<void>();
        final api = FakeEnvoyApi()..listOwnerSessionsGate = gate;
        await tester.pumpWidget(_app(api, AppRoutes.sessions));
        await tester.pump();
        await tester.pump();
        await _fitHeight(tester, width);
        await _capture(tester, '02-sessions-loading-$label');
        gate.complete();
        await tester.pumpAndSettle();
      });

      testWidgets('02 error $label', (tester) async {
        _setSurface(tester, width, brightness);
        final api = FakeEnvoyApi()..ownerSessionsPersistentError = _serverError;
        await tester.pumpWidget(_app(api, AppRoutes.sessions));
        await tester.pumpAndSettle();
        await _fitHeight(tester, width);
        await _capture(tester, '02-sessions-error-$label');
      });

      testWidgets('02 offline $label', (tester) async {
        _setSurface(tester, width, brightness);
        final api = FakeEnvoyApi()
          ..ownerSessionsPersistentError = const EnvoyOfflineException();
        await tester.pumpWidget(_app(api, AppRoutes.sessions));
        await tester.pumpAndSettle();
        await _fitHeight(tester, width);
        await _capture(tester, '02-sessions-offline-$label');
      });
    }
  });

  // ---- Screen 03 ---------------------------------------------------
  group('screen 03 look', () {
    for (final (width, brightness, label) in _targets) {
      testWidgets('03 populated $label', (tester) async {
        _setSurface(tester, width, brightness, height: 1247);
        await tester.pumpWidget(
          _app(_sessionApi(), AppRoutes.sessionDetail('session-a')),
        );
        await tester.pumpAndSettle();
        await _capture(tester, '03-session-populated-$label');
      });

      testWidgets('03 loading $label', (tester) async {
        _setSurface(tester, width, brightness, height: 1247);
        final gate = Completer<void>();
        final api = _sessionApi()..listSessionMessagesGate = gate;
        await tester.pumpWidget(
          _app(api, AppRoutes.sessionDetail('session-a')),
        );
        await tester.pump();
        await tester.pump();
        await _capture(tester, '03-session-loading-$label');
        gate.complete();
        await tester.pumpAndSettle();
      });

      testWidgets('03 empty $label', (tester) async {
        _setSurface(tester, width, brightness, height: 1247);
        final api = FakeEnvoyApi()
          ..ownerSessions = [FakeEnvoyApi.ownerSession(id: 'session-a')];
        api.sessionMessages['session-a'] = [];
        await tester.pumpWidget(
          _app(api, AppRoutes.sessionDetail('session-a')),
        );
        await tester.pumpAndSettle();
        await _capture(tester, '03-session-empty-$label');
      });

      testWidgets('03 error $label', (tester) async {
        _setSurface(tester, width, brightness, height: 1247);
        final api = _sessionApi()
          ..sessionMessagesPersistentError = _serverError;
        await tester.pumpWidget(
          _app(api, AppRoutes.sessionDetail('session-a')),
        );
        await tester.pumpAndSettle();
        await _capture(tester, '03-session-error-$label');
      });

      testWidgets('03 offline initial $label', (tester) async {
        _setSurface(tester, width, brightness, height: 1247);
        final api = _sessionApi()
          ..sessionMessagesPersistentError = const EnvoyOfflineException();
        await tester.pumpWidget(
          _app(api, AppRoutes.sessionDetail('session-a')),
        );
        await tester.pumpAndSettle();
        await _capture(tester, '03-session-offline-initial-$label');
      });

      testWidgets('03 offline cached $label', (tester) async {
        _setSurface(tester, width, brightness, height: 1247);
        final api = _sessionApi()
          ..sendMessageFailures.add(const EnvoyOfflineException());
        await tester.pumpWidget(
          _app(api, AppRoutes.sessionDetail('session-a')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('session-composer')),
          'Sunday at noon works',
        );
        await tester.pump();
        await tester.tap(find.text(AppStrings.sendAction));
        await tester.pumpAndSettle();
        await _capture(tester, '03-session-offline-cached-$label');
      });

      testWidgets('03 working $label', (tester) async {
        _setSurface(tester, width, brightness, height: 1247);
        final api = _sessionApi()
          ..holdAgentReply = true
          ..sentMessageCreatedAt = DateTime(2026, 12, 20);
        await tester.pumpWidget(
          _app(api, AppRoutes.sessionDetail('session-a')),
        );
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
        await _capture(tester, '03-session-working-$label');
        api.releaseAgentReply('session-a', 'Noon works.');
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();
      });

      testWidgets('03 join sheet $label', (tester) async {
        _setSurface(tester, width, brightness, height: 1247);
        final api = _sessionApi(
          extraAgentBodies: const [
            'Please confirm before I send invitations for a friend '
                'thread with Maya Lin.',
          ],
        );
        await tester.pumpWidget(
          _app(api, AppRoutes.sessionDetail('session-a')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(AppStrings.reviewProposalAction));
        await tester.pumpAndSettle();
        await _capture(tester, '03-session-join-sheet-$label');
      });

      testWidgets('03 join sheet error $label', (tester) async {
        _setSurface(tester, width, brightness, height: 1247);
        final api = _sessionApi(
          extraAgentBodies: const [
            'Please confirm before I send invitations for a friend '
                'thread with Maya Lin.',
          ],
        )..threadFailures.add(_serverError);
        await tester.pumpWidget(
          _app(api, AppRoutes.sessionDetail('session-a')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(AppStrings.reviewProposalAction));
        await tester.pumpAndSettle();
        await tester.tap(find.text(AppStrings.confirmJoiningAction));
        await tester.pumpAndSettle();
        await _capture(tester, '03-session-join-sheet-error-$label');
      });

      testWidgets('03 join sheet offline $label', (tester) async {
        _setSurface(tester, width, brightness, height: 1247);
        final api = _sessionApi(
          extraAgentBodies: const [
            'Please confirm before I send invitations for a friend '
                'thread with Maya Lin.',
          ],
        )..threadFailures.add(const EnvoyOfflineException());
        await tester.pumpWidget(
          _app(api, AppRoutes.sessionDetail('session-a')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(AppStrings.reviewProposalAction));
        await tester.pumpAndSettle();
        await tester.tap(find.text(AppStrings.confirmJoiningAction));
        await tester.pumpAndSettle();
        await _capture(tester, '03-session-join-sheet-offline-$label');
      });

      testWidgets('03 remembered card error $label', (tester) async {
        _setSurface(tester, width, brightness, height: 1247);
        final api = _sessionApi(
          extraAgentBodies: const ['Remember: the picnic moves to Saturday.'],
        )..memoryFailures.add(_serverError);
        await tester.pumpWidget(
          _app(api, AppRoutes.sessionDetail('session-a')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(AppStrings.confirmMemoryAction));
        await tester.pumpAndSettle();
        await _capture(tester, '03-session-remembered-error-$label');
      });

      testWidgets('03 add participant $label', (tester) async {
        _setSurface(tester, width, brightness, height: 1247);
        final api =
            _sessionApi(
                extraAgentBodies: const [
                  'I propose we add a participant to the thread: Maya Lin '
                      'could join the existing thread.',
                ],
              )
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
        await tester.pumpWidget(
          _app(api, AppRoutes.sessionDetail('session-a')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(AppStrings.addParticipantAction));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('add-participant-thread')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Picnic planning thread').last);
        await tester.pumpAndSettle();
        await _capture(tester, '03-session-add-participant-$label');
      });
    }
  });

  // ---- Screen 06 ---------------------------------------------------
  group('screen 06 look', () {
    for (final (width, brightness, label) in _targets) {
      testWidgets('06 populated $label', (tester) async {
        _setSurface(tester, width, brightness);
        await tester.pumpWidget(
          _app(_controlsPopulated(), AppRoutes.agentControls),
        );
        await tester.pumpAndSettle();
        await _fitHeight(tester, width);
        await _capture(tester, '06-controls-populated-$label');
      });

      testWidgets('06 empty $label', (tester) async {
        _setSurface(tester, width, brightness);
        await tester.pumpWidget(_app(FakeEnvoyApi(), AppRoutes.agentControls));
        await tester.pumpAndSettle();
        await _fitHeight(tester, width);
        await _capture(tester, '06-controls-empty-$label');
      });

      testWidgets('06 loading $label', (tester) async {
        _setSurface(tester, width, brightness);
        final gate = Completer<void>();
        final api = _controlsPopulated()..listPolicyRulesGate = gate;
        await tester.pumpWidget(_app(api, AppRoutes.agentControls));
        await tester.pump();
        await tester.pump();
        await _fitHeight(tester, width);
        await _capture(tester, '06-controls-loading-$label');
        gate.complete();
        await tester.pumpAndSettle();
      });

      testWidgets('06 error $label', (tester) async {
        _setSurface(tester, width, brightness);
        final api = _controlsPopulated()
          ..controlsPersistentError = _serverError;
        await tester.pumpWidget(_app(api, AppRoutes.agentControls));
        await tester.pumpAndSettle();
        await _fitHeight(tester, width);
        await _capture(tester, '06-controls-error-$label');
      });

      testWidgets('06 offline $label', (tester) async {
        _setSurface(tester, width, brightness);
        final api = _controlsPopulated()
          ..controlsPersistentError = const EnvoyOfflineException();
        await tester.pumpWidget(_app(api, AppRoutes.agentControls));
        await tester.pumpAndSettle();
        await _fitHeight(tester, width);
        await _capture(tester, '06-controls-offline-$label');
      });

      testWidgets('06 oauth setup error $label', (tester) async {
        _setSurface(tester, width, brightness);
        final api = _controlsPopulated()..oauthConfigured = false;
        await tester.pumpWidget(_app(api, AppRoutes.agentControls));
        await tester.pumpAndSettle();
        await _fitHeight(tester, width);
        await tester.ensureVisible(find.text(AppStrings.connectAccountAction));
        await tester.pumpAndSettle();
        await tester.tap(find.text(AppStrings.connectAccountAction));
        await tester.pumpAndSettle();
        await _fitHeight(tester, width);
        await _capture(tester, '06-controls-oauth-setup-$label');
      });

      testWidgets('06 offline cached $label', (tester) async {
        _setSurface(tester, width, brightness);
        final api = _controlsPopulated()
          ..controlsFailures.add(const EnvoyOfflineException());
        await tester.pumpWidget(_app(api, AppRoutes.agentControls));
        await tester.pumpAndSettle();
        await _fitHeight(tester, width);
        await tester.enterText(
          find.byKey(const ValueKey('response-design')),
          'Plain and direct',
        );
        await tester.pump();
        await tester.ensureVisible(find.text(AppStrings.saveControlsAction));
        await tester.pumpAndSettle();
        await tester.tap(find.text(AppStrings.saveControlsAction));
        await tester.pumpAndSettle();
        await _fitHeight(tester, width);
        await _capture(tester, '06-controls-offline-cached-$label');
      });

      testWidgets('06 conflict $label', (tester) async {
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
        await _fitHeight(tester, width);
        await tester.enterText(
          find.byKey(const ValueKey('response-design')),
          'Plain and direct',
        );
        await tester.pump();
        await tester.ensureVisible(find.text(AppStrings.saveControlsAction));
        await tester.pumpAndSettle();
        await tester.tap(find.text(AppStrings.saveControlsAction));
        await tester.pumpAndSettle();
        await _fitHeight(tester, width);
        await _capture(tester, '06-controls-conflict-$label');
      });
    }
  });

  // ---- Screen 07 ---------------------------------------------------
  group('screen 07 look', () {
    for (final (width, brightness, label) in _targets) {
      testWidgets('07 populated $label', (tester) async {
        _setSurface(tester, width, brightness);
        await tester.pumpWidget(_app(_memoryPopulated(), AppRoutes.memory));
        await tester.pumpAndSettle();
        await _fitHeight(tester, width);
        await _capture(tester, '07-memory-populated-$label');
      });

      testWidgets('07 selected $label', (tester) async {
        _setSurface(tester, width, brightness);
        await tester.pumpWidget(_app(_memoryPopulated(), AppRoutes.memory));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Dietary preference'));
        await tester.pumpAndSettle();
        await _fitHeight(tester, width);
        await _capture(tester, '07-memory-selected-$label');
      });

      testWidgets('07 empty $label', (tester) async {
        _setSurface(tester, width, brightness);
        await tester.pumpWidget(_app(FakeEnvoyApi(), AppRoutes.memory));
        await tester.pumpAndSettle();
        await _fitHeight(tester, width);
        await _capture(tester, '07-memory-empty-$label');
      });

      testWidgets('07 loading $label', (tester) async {
        _setSurface(tester, width, brightness);
        final gate = Completer<void>();
        final api = _memoryPopulated()..listMemoriesGate = gate;
        await tester.pumpWidget(_app(api, AppRoutes.memory));
        await tester.pump();
        await tester.pump();
        await _fitHeight(tester, width);
        await _capture(tester, '07-memory-loading-$label');
        gate.complete();
        await tester.pumpAndSettle();
      });

      testWidgets('07 error $label', (tester) async {
        _setSurface(tester, width, brightness);
        final api = _memoryPopulated()..memoriesPersistentError = _serverError;
        await tester.pumpWidget(_app(api, AppRoutes.memory));
        await tester.pumpAndSettle();
        await _fitHeight(tester, width);
        await _capture(tester, '07-memory-error-$label');
      });

      testWidgets('07 offline $label', (tester) async {
        _setSurface(tester, width, brightness);
        final api = _memoryPopulated()
          ..memoriesPersistentError = const EnvoyOfflineException();
        await tester.pumpWidget(_app(api, AppRoutes.memory));
        await tester.pumpAndSettle();
        await _fitHeight(tester, width);
        await _capture(tester, '07-memory-offline-$label');
      });

      testWidgets('07 offline cached $label', (tester) async {
        _setSurface(tester, width, brightness);
        final api = _memoryPopulated()
          ..memoryFailures.add(const EnvoyOfflineException());
        await tester.pumpWidget(_app(api, AppRoutes.memory));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Dietary preference'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text(AppStrings.saveCorrectionAction));
        await tester.pumpAndSettle();
        await tester.tap(find.text(AppStrings.saveCorrectionAction));
        await tester.pumpAndSettle();
        expect(find.text(AppStrings.memoryOfflineBanner), findsOneWidget);
        final scrollable = tester.state<ScrollableState>(
          find
              .descendant(
                of: find.byType(SingleChildScrollView).first,
                matching: find.byType(Scrollable),
              )
              .first,
        );
        scrollable.position.jumpTo(0);
        await tester.pumpAndSettle();
        await _fitHeight(tester, width);
        await _capture(tester, '07-memory-offline-cached-$label');
      });

      testWidgets('07 delete dialog $label', (tester) async {
        _setSurface(tester, width, brightness);
        await tester.pumpWidget(_app(_memoryPopulated(), AppRoutes.memory));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Dietary preference'));
        await tester.pumpAndSettle();
        await _fitHeight(tester, width);
        await tester.tap(find.text(AppStrings.deleteMemoryAction));
        await tester.pumpAndSettle();
        await _capture(tester, '07-memory-delete-dialog-$label');
      });
    }
  });

  // ---- Screen 08 ---------------------------------------------------
  group('screen 08 look', () {
    for (final (width, brightness, label) in _targets) {
      testWidgets('08 populated $label', (tester) async {
        _setSurface(tester, width, brightness);
        await tester.pumpWidget(
          _app(_approvalsPopulated(), AppRoutes.approvals),
        );
        await tester.pumpAndSettle();
        await _fitHeight(tester, width);
        await _capture(tester, '08-approvals-populated-$label');
      });

      testWidgets('08 empty $label', (tester) async {
        _setSurface(tester, width, brightness);
        await tester.pumpWidget(_app(FakeEnvoyApi(), AppRoutes.approvals));
        await tester.pumpAndSettle();
        await _fitHeight(tester, width);
        await _capture(tester, '08-approvals-empty-$label');
      });

      testWidgets('08 loading $label', (tester) async {
        _setSurface(tester, width, brightness);
        final gate = Completer<void>();
        final api = _approvalsPopulated()..listApprovalsGate = gate;
        await tester.pumpWidget(_app(api, AppRoutes.approvals));
        await tester.pump();
        await tester.pump();
        await _fitHeight(tester, width);
        await _capture(tester, '08-approvals-loading-$label');
        gate.complete();
        await tester.pumpAndSettle();
      });

      testWidgets('08 error $label', (tester) async {
        _setSurface(tester, width, brightness);
        final api = _approvalsPopulated()
          ..approvalsPersistentError = _serverError;
        await tester.pumpWidget(_app(api, AppRoutes.approvals));
        await tester.pumpAndSettle();
        await _fitHeight(tester, width);
        await _capture(tester, '08-approvals-error-$label');
      });

      testWidgets('08 offline $label', (tester) async {
        _setSurface(tester, width, brightness);
        final api = _approvalsPopulated()
          ..approvalsPersistentError = const EnvoyOfflineException();
        await tester.pumpWidget(_app(api, AppRoutes.approvals));
        await tester.pumpAndSettle();
        await _fitHeight(tester, width);
        await _capture(tester, '08-approvals-offline-$label');
      });

      testWidgets('08 approval sheet $label', (tester) async {
        _setSurface(tester, width, brightness);
        await tester.pumpWidget(
          _app(_approvalsPopulated(), AppRoutes.approvals),
        );
        await tester.pumpAndSettle();
        await _openApproval(tester);
        await _capture(tester, '08-approvals-sheet-$label');
      });

      testWidgets('08 approval sheet error $label', (tester) async {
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
        await _capture(tester, '08-approvals-sheet-error-$label');
      });

      testWidgets('08 offline cached $label', (tester) async {
        _setSurface(tester, width, brightness);
        final api = _approvalsPopulated()
          ..approvalFailures.add(const EnvoyOfflineException());
        await tester.pumpWidget(_app(api, AppRoutes.approvals));
        await tester.pumpAndSettle();
        await _openApproval(tester);
        await tester.tap(find.text(AppStrings.approveAction).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text(AppStrings.cancelDecisionAction));
        await tester.pumpAndSettle();
        await _fitHeight(tester, width);
        await _capture(tester, '08-approvals-offline-cached-$label');
      });

      testWidgets('08 approval decided $label', (tester) async {
        _setSurface(tester, width, brightness);
        await tester.pumpWidget(
          _app(_approvalsPopulated(), AppRoutes.approvals),
        );
        await tester.pumpAndSettle();
        await _openApproval(tester);
        await tester.tap(find.text(AppStrings.denyAction).first);
        await tester.pumpAndSettle();
        await _capture(tester, '08-approvals-decided-$label');
      });
    }
  });
}
