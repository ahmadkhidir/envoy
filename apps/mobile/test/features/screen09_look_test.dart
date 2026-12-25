// Stitch-look render evidence for Screen 09 Action Log (issue #113,
// apps/mobile/AGENTS.md Design authority): every declared state at the
// 390px and 320px targets in light and dark for the side-by-side
// montage against Stitch HTML at 390px. Behavior is asserted by
// action_log_screen_test.dart; these captures are the PR evidence set.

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

void _setSurface(
  WidgetTester tester,
  double width,
  Brightness brightness, {
  double height = 1200,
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

Widget _app(FakeEnvoyApi api) => EnvoyApp(
  api: api,
  connectivity: const FakeConnectivity(true),
  tokenProvider: FakeProviderAccessTokenProvider(),
  initialRoute: AppRoutes.actionLog,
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

// Fixture timestamps are local wall-clock (not .utc) so the screen's
// toLocal() formatting renders identical times in every host timezone
// (issue #54 determinism rule).
FakeEnvoyApi _actionLogPopulated() {
  final api = FakeEnvoyApi();
  api.actionLogEntries = [
    FakeEnvoyApi.actionLogEntry(
      id: 'log-1',
      actorDisplayName: 'Elena',
      summary: 'Paused 40.00 USD Flour + Water deposit for owner approval.',
      outcome: 'approvalRequired',
      undoStatus: 'notApplicable',
      approvalRequestId: 'appr-1',
      createdAt: DateTime(2026, 12, 20, 10, 0),
    ),
    FakeEnvoyApi.actionLogEntry(
      id: 'log-2',
      actorDisplayName: 'Elena',
      summary:
          'Sent Friday 7:30 PM dinner proposal to Maya\'s & Samira\'s '
          'Personal Agents.',
      outcome: 'completed',
      undoStatus: 'available',
      friendThreadId: 'thread-1',
      createdAt: DateTime(2026, 12, 20, 9, 52),
    ),
    FakeEnvoyApi.actionLogEntry(
      id: 'log-3',
      actorDisplayName: 'Elena',
      summary: 'Confirmed Friday 7:30 PM availability in Mission Dolores.',
      outcome: 'recorded',
      undoStatus: 'notApplicable',
      friendThreadId: 'thread-1',
      createdAt: DateTime(2026, 12, 20, 9, 45),
    ),
    FakeEnvoyApi.actionLogEntry(
      id: 'log-4',
      actorDisplayName: 'Elena',
      summary:
          'Saved \'Prefers quiet boutique hotels near transit\' to '
          'confirmed memory.',
      outcome: 'completed',
      undoStatus: 'unavailable',
      createdAt: DateTime(2026, 12, 19, 16, 0),
    ),
  ];
  return api;
}

void main() {
  setUpAll(_loadRealFonts);

  for (final (width, brightness, label) in _targets) {
    testWidgets('09 populated $label', (tester) async {
      _setSurface(tester, width, brightness, height: 1300);
      await tester.pumpWidget(_app(_actionLogPopulated()));
      await tester.pumpAndSettle();
      await tester.tap(
        find.textContaining('Sent Friday 7:30 PM dinner proposal').first,
      );
      await tester.pumpAndSettle();
      await _fitHeight(tester, width);
      await _capture(tester, '09-action-log-populated-$label');
    });

    testWidgets('09 empty $label', (tester) async {
      _setSurface(tester, width, brightness);
      await tester.pumpWidget(_app(FakeEnvoyApi()));
      await tester.pumpAndSettle();
      await _fitHeight(tester, width);
      await _capture(tester, '09-action-log-empty-$label');
    });

    testWidgets('09 loading $label', (tester) async {
      _setSurface(tester, width, brightness);
      final gate = Completer<void>();
      final api = _actionLogPopulated()..listActionLogGate = gate;
      await tester.pumpWidget(_app(api));
      await tester.pump();
      await tester.pump();
      await _fitHeight(tester, width);
      await _capture(tester, '09-action-log-loading-$label');
      gate.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('09 error $label', (tester) async {
      _setSurface(tester, width, brightness);
      final api = FakeEnvoyApi()..actionLogPersistentError = _serverError;
      await tester.pumpWidget(_app(api));
      await tester.pumpAndSettle();
      await _fitHeight(tester, width);
      await _capture(tester, '09-action-log-error-$label');
    });

    testWidgets('09 offline $label', (tester) async {
      _setSurface(tester, width, brightness);
      final api = FakeEnvoyApi()
        ..actionLogPersistentError = const EnvoyOfflineException();
      await tester.pumpWidget(_app(api));
      await tester.pumpAndSettle();
      await _fitHeight(tester, width);
      await _capture(tester, '09-action-log-offline-$label');
    });

    testWidgets('09 offline cached $label', (tester) async {
      _setSurface(tester, width, brightness, height: 1300);
      final api = _actionLogPopulated()
        ..undoFailures.add(const EnvoyOfflineException());
      await tester.pumpWidget(_app(api));
      await tester.pumpAndSettle();
      await tester.tap(
        find.textContaining('Sent Friday 7:30 PM dinner proposal').first,
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(AppStrings.actionLogUndoAction));
      await tester.pumpAndSettle();
      await tester.tap(find.text(AppStrings.actionLogUndoAction));
      await tester.pumpAndSettle();
      await _fitHeight(tester, width);
      await _capture(tester, '09-action-log-offline-cached-$label');
    });

    testWidgets('09 undo failure $label', (tester) async {
      _setSurface(tester, width, brightness, height: 1300);
      final api = _actionLogPopulated()..undoFailures.add(_serverError);
      await tester.pumpWidget(_app(api));
      await tester.pumpAndSettle();
      await tester.tap(
        find.textContaining('Sent Friday 7:30 PM dinner proposal').first,
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(AppStrings.actionLogUndoAction));
      await tester.pumpAndSettle();
      await tester.tap(find.text(AppStrings.actionLogUndoAction));
      await tester.pumpAndSettle();
      await _fitHeight(tester, width);
      await _capture(tester, '09-action-log-undo-failure-$label');
    });

    testWidgets('09 undo unavailable $label', (tester) async {
      _setSurface(tester, width, brightness, height: 1300);
      await tester.pumpWidget(_app(_actionLogPopulated()));
      await tester.pumpAndSettle();
      await tester.tap(
        find.textContaining('Saved \'Prefers quiet boutique hotels').first,
      );
      await tester.pumpAndSettle();
      await _fitHeight(tester, width);
      await _capture(tester, '09-action-log-undo-unavailable-$label');
    });

    testWidgets('09 undone $label', (tester) async {
      _setSurface(tester, width, brightness, height: 1300);
      await tester.pumpWidget(_app(_actionLogPopulated()));
      await tester.pumpAndSettle();
      await tester.tap(
        find.textContaining('Sent Friday 7:30 PM dinner proposal').first,
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(AppStrings.actionLogUndoAction));
      await tester.pumpAndSettle();
      await tester.tap(find.text(AppStrings.actionLogUndoAction));
      await tester.pumpAndSettle();
      await _fitHeight(tester, width);
      await _capture(tester, '09-action-log-undone-$label');
    });
  }
}
