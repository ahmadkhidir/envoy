// Phase 2 screenshot set (issue #46): every screen/state of
// 02/03/06/07/08 rendered at 390px and 320px in light and dark,
// captured for visual judging against the Stitch composition
// (Stitch project 2559229289860396007, screens 02/03/06/07/08).
// These goldens are the screenshot evidence attached to the PR;
// each was also viewed and judged at capture time. Behavior is
// asserted by the screen tests, not by these files.
//
// Determinism (issue #54, screen 03 `/sessions/:id`): captures run
// with animations disabled, so the agent activity motion panel
// holds its opening frame via the reduced-motion path
// (branding.md Motion Direction) instead of a mid-flight frame,
// and the text cursor renders deterministically. Fixture message
// times are local wall-clock values: screen 03 renders bubble
// times from `createdAt.toLocal()`, so a UTC fixture instant
// rendered "11:00 AM" on the authoring host (UTC+1) and "10:00 AM"
// in CI (UTC) — the seven PR #52 golden failures.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app.dart';
import 'package:mobile/data/client/envoy_api.dart';
import 'package:mobile/data/envoy_models.dart';
import 'package:mobile/l10n/app_strings.dart';
import 'package:mobile/routing/app_routes.dart';

import '../support/fake_envoy_api.dart';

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
  // MaterialIcons ships with the engine, not the asset bundle; load
  // it from the test bundle copy so captures render real icons
  // instead of missing-glyph boxes (device renders them natively).
  try {
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  } catch (_) {
    // Fall through: captures still show labels beside icon slots.
  }
}

FakeEnvoyApi _populatedApi() {
  final api =
      FakeEnvoyApi(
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
        )
        ..ownerSessions = [FakeEnvoyApi.ownerSession(id: 'session-a')]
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
            approvalReason: 'overSpendLimit',
            requesterDisplayName: 'Elena',
          ),
        ];
  api.sessionMessages['session-a'] = [
    FakeEnvoyApi.sessionMessage(
      id: 'm-owner-1',
      sessionId: 'session-a',
      senderKind: 'owner',
      body: 'Plan a picnic with Maya Lin on Sunday.',
      // Local wall-clock (not .utc): screen 03 formats the bubble
      // time from toLocal(), so this renders 10:00 AM in any host
      // timezone (issue #54).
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

void _setSurface(WidgetTester tester, double width, Brightness brightness) {
  tester.view.physicalSize = Size(width, width == 390 ? 1200 : 1000);
  tester.view.devicePixelRatio = 1.0;
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  // Freeze animation for every capture (issue #54): the agent
  // activity motion panel holds its opening frame under
  // disableAnimations (branding.md reduced motion), and the text
  // cursor renders solid instead of blinking on a wall-clock phase.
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

void main() {
  setUpAll(_loadRealFonts);

  // (name, route, populated)
  const screens = <(String, String, bool)>[
    ('02-sessions-empty', AppRoutes.sessions, false),
    ('02-sessions-populated', AppRoutes.sessions, true),
    ('03-session-populated', '/sessions/session-a', true),
    ('06-controls-form', AppRoutes.agentControls, true),
    ('07-memory-empty', AppRoutes.memory, false),
    ('07-memory-populated', AppRoutes.memory, true),
    ('08-approvals-empty', AppRoutes.approvals, false),
    ('08-approvals-populated', AppRoutes.approvals, true),
  ];

  for (final (name, route, populated) in screens) {
    for (final combo in [
      (390.0, Brightness.light, '390-light'),
      (390.0, Brightness.dark, '390-dark'),
      (320.0, Brightness.light, '320-light'),
      (320.0, Brightness.dark, '320-dark'),
    ]) {
      final (width, brightness, suffix) = combo;
      testWidgets('$name $suffix', (tester) async {
        _setSurface(tester, width, brightness);
        await tester.pumpWidget(
          _app(populated ? _populatedApi() : FakeEnvoyApi(), route),
        );
        await tester.pumpAndSettle();
        // Let raster assets finish decoding (golden frames render
        // before async image IO settles otherwise).
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 300)),
        );
        await tester.pump();
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../goldens/phase2/$name-$suffix.png'),
        );
      });
    }
  }

  // Working state (agent activity motion panel) at 390 light/dark
  // and 320 light: send a turn with the reply held and capture the
  // panel, then release so no timer leaks past the test. With
  // animations disabled (see _setSurface) the panel holds its
  // opening frame; the sent turn's timestamp is pinned to local
  // midnight so the bubble renders 12:00 AM in any host timezone.
  for (final combo in [
    (390.0, Brightness.light, '390-light'),
    (390.0, Brightness.dark, '390-dark'),
    (320.0, Brightness.light, '320-light'),
  ]) {
    final (width, brightness, suffix) = combo;
    testWidgets('03-session-working $suffix', (tester) async {
      _setSurface(tester, width, brightness);
      final api = _populatedApi()
        ..holdAgentReply = true
        ..sentMessageCreatedAt = DateTime(2026, 12, 20);
      await tester.pumpWidget(_app(api, '/sessions/session-a'));
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pump();

      await tester.enterText(
        find.byKey(const ValueKey('session-composer')),
        'Sunday at noon works',
      );
      await tester.pump();
      await tester.tap(find.text(AppStrings.sendAction));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      // Let the working panel mount; its motion frame is frozen
      // by disableAnimations, not by this pump's duration.
      await tester.pump(const Duration(milliseconds: 1200));

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/phase2/03-session-working-$suffix.png'),
      );

      api.releaseAgentReply('session-a', 'Noon works for the picnic.');
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
    });
  }

  // Screen 03 offline-initial (issue #60, gate #48): the offline
  // banner is the sole recovery affordance — a single Retry and no
  // generic load-error card stacked under or substituted for it.
  for (final combo in [
    (390.0, Brightness.light, '390-light'),
    (390.0, Brightness.dark, '390-dark'),
  ]) {
    final (width, brightness, suffix) = combo;
    testWidgets('03-session-offline-initial $suffix', (tester) async {
      _setSurface(tester, width, brightness);
      final api = _populatedApi()
        ..sessionMessagesPersistentError = const EnvoyOfflineException();
      await tester.pumpWidget(_app(api, '/sessions/session-a'));
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pump();

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile(
          '../goldens/phase2/03-session-offline-initial-$suffix.png',
        ),
      );
    });
  }

  // Screen 03 join-confirmation sheet (issue #60, gate #48): the
  // joins line reads without its duplicated opening segment;
  // judged at 390px and the narrowest 320px target.
  for (final combo in [
    (390.0, Brightness.light, '390-light'),
    (320.0, Brightness.light, '320-light'),
  ]) {
    final (width, brightness, suffix) = combo;
    testWidgets('03-session-join-sheet $suffix', (tester) async {
      _setSurface(tester, width, brightness);
      final api = _populatedApi();
      api.sessionMessages['session-a']!.add(
        FakeEnvoyApi.sessionMessage(
          id: 'm-agent-2',
          sessionId: 'session-a',
          senderKind: 'personalAgent',
          body:
              'I propose a friend thread so Maya Lin\'s personal agent '
              'can join the picnic planning. Please confirm before I '
              'send any invitations.',
          createdAt: DateTime(2026, 12, 20, 10, 2),
        ),
      );
      await tester.pumpWidget(_app(api, '/sessions/session-a'));
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pump();

      await tester.tap(find.text(AppStrings.reviewProposalAction));
      await tester.pumpAndSettle();

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile(
          '../goldens/phase2/03-session-join-sheet-$suffix.png',
        ),
      );
    });
  }
}
