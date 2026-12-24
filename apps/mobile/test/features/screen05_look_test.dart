// Stitch-look render evidence for Screen 05 (issue #91) and the
// changed Screen 03/04 thread states (apps/mobile/AGENTS.md Design
// authority): every declared state is rendered at 390px and 320px in
// light and dark for the side-by-side montage against Stitch HTML.
// These captures are the PR evidence set; behavior is asserted by
// friend_thread_screen_test.dart, not by these files.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app.dart';
import 'package:mobile/data/client/envoy_api.dart';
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

void _setSurface(WidgetTester tester, double width, Brightness brightness) {
  tester.view.physicalSize = Size(width, 900);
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

const _targets = <(double, Brightness, String)>[
  (390.0, Brightness.light, '390-light'),
  (390.0, Brightness.dark, '390-dark'),
  (320.0, Brightness.light, '320-light'),
  (320.0, Brightness.dark, '320-dark'),
];

void main() {
  setUpAll(_loadRealFonts);

  for (final (width, brightness, label) in _targets) {
    testWidgets('05 populated $label', (tester) async {
      _setSurface(tester, width, brightness);
      await tester.pumpWidget(
        _app(_threadApi(), AppRoutes.threadDetail('thread-1')),
      );
      await tester.pumpAndSettle();
      await _capture(tester, '05-thread-populated-$label');
    });

    testWidgets('05 takeover $label', (tester) async {
      _setSurface(tester, width, brightness);
      await tester.pumpWidget(
        _app(
          _threadApi(takenOver: true, negotiation: 'confirmed'),
          AppRoutes.threadDetail('thread-1'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('thread-composer')),
        'Holding the 7:30 table for three.',
      );
      await tester.pump();
      await _capture(tester, '05-thread-takeover-$label');
    });

    testWidgets('05 working $label', (tester) async {
      _setSurface(tester, width, brightness);
      await tester.pumpWidget(
        _app(
          _threadApi(negotiation: 'proposed'),
          AppRoutes.threadDetail('thread-1'),
        ),
      );
      await tester.pumpAndSettle();
      await _capture(tester, '05-thread-working-$label');
    });

    testWidgets('05 empty $label', (tester) async {
      _setSurface(tester, width, brightness);
      await tester.pumpWidget(
        _app(
          _threadApi(includeMessages: false, negotiation: 'confirmed'),
          AppRoutes.threadDetail('thread-1'),
        ),
      );
      await tester.pumpAndSettle();
      await _capture(tester, '05-thread-empty-$label');
    });

    testWidgets('05 loading $label', (tester) async {
      _setSurface(tester, width, brightness);
      final gate = Completer<void>();
      final api = _threadApi()..threadDetailGate = gate;
      await tester.pumpWidget(_app(api, AppRoutes.threadDetail('thread-1')));
      await tester.pump();
      await tester.pump();
      await _capture(tester, '05-thread-loading-$label');
      gate.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('05 error $label', (tester) async {
      _setSurface(tester, width, brightness);
      final api = _threadApi()..threadDetailPersistentError = _serverError;
      await tester.pumpWidget(_app(api, AppRoutes.threadDetail('thread-1')));
      await tester.pumpAndSettle();
      await _capture(tester, '05-thread-error-$label');
    });

    testWidgets('05 offline cached $label', (tester) async {
      _setSurface(tester, width, brightness);
      final api = _threadApi(takenOver: true, negotiation: 'confirmed')
        ..sendThreadFailures.add(const EnvoyOfflineException());
      await tester.pumpWidget(_app(api, AppRoutes.threadDetail('thread-1')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('thread-composer')),
        'Holding the 7:30 table.',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('thread-send-button')));
      await tester.pumpAndSettle();
      await _capture(tester, '05-thread-offline-cached-$label');
    });

    testWidgets('05 join sheet $label', (tester) async {
      _setSurface(tester, width, brightness);
      await tester.pumpWidget(
        _app(
          _threadApi(
            invitedSelf: true,
            threadStatus: 'pending',
            negotiation: 'proposed',
          ),
          AppRoutes.threadDetail('thread-1'),
        ),
      );
      await tester.pumpAndSettle();
      await _capture(tester, '05-thread-join-sheet-$label');
    });

    testWidgets('05 join sheet error $label', (tester) async {
      _setSurface(tester, width, brightness);
      final api = _threadApi(
        invitedSelf: true,
        threadStatus: 'pending',
        negotiation: 'proposed',
      )..threadFailures.add(_serverError);
      await tester.pumpWidget(_app(api, AppRoutes.threadDetail('thread-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(AppStrings.confirmThreadJoinAction));
      await tester.pumpAndSettle();
      await _capture(tester, '05-thread-join-sheet-error-$label');
    });

    testWidgets('05 report sheet $label', (tester) async {
      _setSurface(tester, width, brightness);
      await tester.pumpWidget(
        _app(_threadApi(), AppRoutes.threadDetail('thread-1')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('thread-report')));
      await tester.pumpAndSettle();
      await _capture(tester, '05-thread-report-sheet-$label');
    });

    testWidgets('05 report sheet error $label', (tester) async {
      _setSurface(tester, width, brightness);
      final api = _threadApi()..safetyReportFailures.add(_serverError);
      await tester.pumpWidget(_app(api, AppRoutes.threadDetail('thread-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('thread-report')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(AppStrings.reportSheetSubmit));
      await tester.pumpAndSettle();
      await _capture(tester, '05-thread-report-sheet-error-$label');
    });

    testWidgets('03 add participant shortcut $label', (tester) async {
      _setSurface(tester, width, brightness);
      final api = _threadApi()
        ..ownerSessions = [FakeEnvoyApi.ownerSession(id: 'session-a')];
      await tester.pumpWidget(
        _app(
          api,
          '${AppRoutes.sessionDetail('session-a')}'
          '?addParticipantThreadId=thread-1',
        ),
      );
      await tester.pumpAndSettle();
      await _capture(tester, '03-session-add-participant-shortcut-$label');
    });
  }
}
