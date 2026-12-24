// Stitch-look render evidence for Screens 01 and 04 (issue #61,
// apps/mobile/AGENTS.md Design authority): every declared state is
// rendered at the 390px and 320px targets in light and dark for the
// side-by-side montage against Stitch HTML at 390px. These captures
// are the PR evidence set; behavior is asserted by the screen tests
// (sign_in_screen_test.dart, friend_connections_screen_test.dart,
// phase1_gate_render_test.dart), not by these files.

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

Widget _app(FakeEnvoyApi api, {String? route, bool online = true}) => EnvoyApp(
  api: api,
  connectivity: FakeConnectivity(online),
  tokenProvider: FakeProviderAccessTokenProvider(),
  initialRoute: route,
  sessionStore: memorySessionStore(),
);

/// Expands the surface to the full scrollable content height so the
/// whole composed screen is captured, not just the first viewport.
Future<void> _fitHeight(WidgetTester tester, double width) async {
  // Decode raster assets first: the sign-in illustration and empty
  // states change layout height once their images finish loading.
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 80)),
  );
  await tester.pump();
  var height = tester.view.physicalSize.height / tester.view.devicePixelRatio;
  for (var attempt = 0; attempt < 4; attempt++) {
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

Future<void> _enterCredentials(WidgetTester tester) async {
  await tester.enterText(
    find.byKey(const ValueKey('sign-in-email')),
    'elena@vance.studio',
  );
  await tester.enterText(
    find.byKey(const ValueKey('sign-in-password')),
    'correct horse battery',
  );
}

FakeEnvoyApi _stitchPopulated() {
  final api =
      FakeEnvoyApi(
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
          groups: [
            ListFriendGroupsResponseItem(
              id: 'group-1',
              ownerAccountId: 'me-1',
              name: 'Close Friends',
              createdAt: DateTime.utc(2026, 12, 20),
              updatedAt: DateTime.utc(2026, 12, 20),
              memberAccountIds: const ['acct-maya', 'acct-samira'],
            ),
          ],
        )
        ..friendThreads = [
          FriendThread(
            id: 'thread-invited',
            purpose:
                'Coordinate Saturday trailhead time and carpool pickup spots.',
            status: FriendThreadStatus.pending,
            negotiationStatus: FriendThreadNegotiationStatus.proposed,
            createdAt: DateTime.utc(2026, 12, 20),
            updatedAt: DateTime.utc(2026, 12, 20),
          ),
          FriendThread(
            id: 'thread-joined',
            purpose: 'Settle a time and spot for Friday dinner near Mission Dolores.',
            status: FriendThreadStatus.active,
            negotiationStatus: FriendThreadNegotiationStatus.needsApproval,
            createdAt: DateTime.utc(2026, 12, 20),
            updatedAt: DateTime.utc(2026, 12, 20),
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

ListFriendshipsResponseItem _pendingMine() => FakeEnvoyApi.friendship(
  id: 'fs-jordan',
  otherId: 'acct-jordan',
  counterpartDisplayName: 'Jordan Kim',
  myWire: 'pending',
  otherWire: 'consented',
);

ListFriendshipsResponseItem _active() => FakeEnvoyApi.friendship(
  id: 'fs-maya',
  otherId: 'acct-maya',
  counterpartDisplayName: 'Maya Lin',
  myWire: 'consented',
  otherWire: 'consented',
  status: 'active',
);

Future<void> _openJoinSheet(WidgetTester tester) async {
  await tester.ensureVisible(find.text(AppStrings.reviewJoiningAction));
  await tester.pumpAndSettle();
  await tester.tap(find.text(AppStrings.reviewJoiningAction));
  await tester.pumpAndSettle();
}

const _targets = <(double, Brightness, String)>[
  (390.0, Brightness.light, '390-light'),
  (390.0, Brightness.dark, '390-dark'),
  (320.0, Brightness.light, '320-light'),
  (320.0, Brightness.dark, '320-dark'),
];

void main() {
  setUpAll(_loadRealFonts);

  group('screen 01 look', () {
    for (final (width, brightness, label) in _targets) {
      testWidgets('01 default $label', (tester) async {
        _setSurface(tester, width, brightness);
        await tester.pumpWidget(_app(FakeEnvoyApi()));
        await tester.pumpAndSettle();
        await _fitHeight(tester, width);
        await _capture(tester, '01-default-$label');
      });

      testWidgets('01 loading $label', (tester) async {
        _setSurface(tester, width, brightness);
        final api = FakeEnvoyApi()..signInGate = Completer<void>();
        await tester.pumpWidget(_app(api));
        await tester.pumpAndSettle();
        await _enterCredentials(tester);
        await tester.tap(find.text(AppStrings.continueAction));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        await _fitHeight(tester, width);
        await _capture(tester, '01-loading-$label');
        api.signInGate!.complete();
        await tester.pumpAndSettle();
      });

      testWidgets('01 error $label', (tester) async {
        _setSurface(tester, width, brightness);
        final api = FakeEnvoyApi()
          ..signInFailures.add(
            const EnvoyApiException(
              statusCode: 401,
              code: 'unauthorized',
              message: 'Authentication required.',
            ),
          );
        await tester.pumpWidget(_app(api));
        await tester.pumpAndSettle();
        await _enterCredentials(tester);
        await tester.tap(find.text(AppStrings.continueAction));
        await tester.pumpAndSettle();
        await _fitHeight(tester, width);
        await _capture(tester, '01-error-$label');
      });

      testWidgets('01 offline $label', (tester) async {
        _setSurface(tester, width, brightness);
        await tester.pumpWidget(_app(FakeEnvoyApi(), online: false));
        await tester.pumpAndSettle();
        await _fitHeight(tester, width);
        await _capture(tester, '01-offline-$label');
      });

      testWidgets('01 success $label', (tester) async {
        _setSurface(tester, width, brightness);
        await tester.pumpWidget(_app(FakeEnvoyApi()));
        await tester.pumpAndSettle();
        await _enterCredentials(tester);
        await tester.tap(find.text(AppStrings.continueAction));
        await tester.pumpAndSettle();
        await _fitHeight(tester, width);
        await _capture(tester, '01-success-$label');
      });
    }
  });

  group('screen 04 look', () {
    for (final (width, brightness, label) in _targets) {
      testWidgets('04 populated $label', (tester) async {
        _setSurface(tester, width, brightness);
        await tester.pumpWidget(
          _app(_stitchPopulated(), route: AppRoutes.friends),
        );
        await tester.pumpAndSettle();
        await _fitHeight(tester, width);
        await _capture(tester, '04-populated-$label');
      });

      testWidgets('04 empty $label', (tester) async {
        _setSurface(tester, width, brightness);
        await tester.pumpWidget(_app(FakeEnvoyApi(), route: AppRoutes.friends));
        await tester.pumpAndSettle();
        await _fitHeight(tester, width);
        await _capture(tester, '04-empty-$label');
      });

      testWidgets('04 group form $label', (tester) async {
        _setSurface(tester, width, brightness);
        await tester.pumpWidget(
          _app(_stitchPopulated(), route: AppRoutes.friends),
        );
        await tester.pumpAndSettle();
        final create = find.byKey(const ValueKey('create-group'));
        await tester.ensureVisible(create);
        await tester.pumpAndSettle();
        await tester.tap(create);
        await tester.pumpAndSettle();
        await _fitHeight(tester, width);
        await _capture(tester, '04-group-form-$label');
      });

      testWidgets('04 loading $label', (tester) async {
        _setSurface(tester, width, brightness);
        final api = FakeEnvoyApi()..listFriendshipsGate = Completer<void>();
        await tester.pumpWidget(_app(api, route: AppRoutes.friends));
        await tester.pump();
        await tester.pump();
        await _capture(tester, '04-loading-$label');
        api.listFriendshipsGate!.complete();
        await tester.pumpAndSettle();
      });

      testWidgets('04 error $label', (tester) async {
        _setSurface(tester, width, brightness);
        final api = FakeEnvoyApi(friendships: [_active()])
          ..listFriendshipsPersistentError = const EnvoyApiException(
            statusCode: 500,
            code: 'internal',
            message: 'boom',
          );
        await tester.pumpWidget(_app(api, route: AppRoutes.friends));
        await tester.pumpAndSettle();
        await _capture(tester, '04-error-$label');
      });

      testWidgets('04 offline initial $label', (tester) async {
        _setSurface(tester, width, brightness);
        final api = FakeEnvoyApi(friendships: [_active()])
          ..listFriendshipsPersistentError = const EnvoyOfflineException();
        await tester.pumpWidget(_app(api, route: AppRoutes.friends));
        await tester.pumpAndSettle();
        await _capture(tester, '04-offline-initial-$label');
      });

      testWidgets('04 offline cached $label', (tester) async {
        _setSurface(tester, width, brightness);
        final api = FakeEnvoyApi(friendships: [_pendingMine(), _active()])
          ..inviteFailures.add(const EnvoyOfflineException());
        await tester.pumpWidget(_app(api, route: AppRoutes.friends));
        await tester.pumpAndSettle();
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
        await _fitHeight(tester, width);
        await _capture(tester, '04-offline-cached-$label');
      });
    }

    for (final (width, brightness, label) in _targets) {
      final sheetHeight = width == 390 ? 844.0 : 760.0;

      testWidgets('04 invite sheet $label', (tester) async {
        _setSurface(tester, width, brightness, height: sheetHeight);
        await tester.pumpWidget(
          _app(_stitchPopulated(), route: AppRoutes.friends),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('invite-friend')));
        await tester.pumpAndSettle();
        await _capture(tester, '04-invite-sheet-$label');
      });

      testWidgets('04 invite sheet error $label', (tester) async {
        _setSurface(tester, width, brightness, height: sheetHeight);
        final api = _stitchPopulated()
          ..inviteFailures.add(
            const EnvoyApiException(
              statusCode: 404,
              code: 'not_found',
              message: 'No account for that email.',
            ),
          );
        await tester.pumpWidget(_app(api, route: AppRoutes.friends));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('invite-friend')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('invite-email')),
          'nobody@example.com',
        );
        await tester.tap(find.byKey(const ValueKey('invite-submit')));
        await tester.pumpAndSettle();
        await _capture(tester, '04-invite-sheet-error-$label');
      });

      testWidgets('04 join sheet $label', (tester) async {
        _setSurface(tester, width, brightness, height: sheetHeight);
        await tester.pumpWidget(
          _app(_stitchPopulated(), route: AppRoutes.friends),
        );
        await tester.pumpAndSettle();
        await _openJoinSheet(tester);
        await _capture(tester, '04-join-sheet-$label');
      });

      testWidgets('04 join sheet error $label', (tester) async {
        _setSurface(tester, width, brightness, height: sheetHeight);
        final api = _stitchPopulated()
          ..threadFailures.add(
            const EnvoyApiException(
              statusCode: 500,
              code: 'internal',
              message: 'boom',
            ),
          );
        await tester.pumpWidget(_app(api, route: AppRoutes.friends));
        await tester.pumpAndSettle();
        await _openJoinSheet(tester);
        await tester.tap(find.text(AppStrings.confirmThreadJoinAction));
        await tester.pumpAndSettle();
        await _capture(tester, '04-join-sheet-error-$label');
      });

      testWidgets('04 join sheet offline $label', (tester) async {
        _setSurface(tester, width, brightness, height: sheetHeight);
        final api = _stitchPopulated()
          ..threadFailures.add(const EnvoyOfflineException());
        await tester.pumpWidget(_app(api, route: AppRoutes.friends));
        await tester.pumpAndSettle();
        await _openJoinSheet(tester);
        await tester.tap(find.text(AppStrings.confirmThreadJoinAction));
        await tester.pumpAndSettle();
        await _capture(tester, '04-join-sheet-offline-$label');
      });

      testWidgets('04 safety sheet $label', (tester) async {
        _setSurface(tester, width, brightness, height: sheetHeight);
        await tester.pumpWidget(
          _app(_stitchPopulated(), route: AppRoutes.friends),
        );
        await tester.pumpAndSettle();
        final overflow = find.byTooltip(
          '${AppStrings.manageFriendSemantics} Maya Lin',
        );
        await tester.ensureVisible(overflow);
        await tester.pumpAndSettle();
        await tester.tap(overflow);
        await tester.pumpAndSettle();
        await _capture(tester, '04-safety-sheet-$label');
      });

      testWidgets('04 safety sheet error $label', (tester) async {
        _setSurface(tester, width, brightness, height: sheetHeight);
        final api = _stitchPopulated()
          ..blockFailures.add(
            const EnvoyApiException(
              statusCode: 500,
              code: 'internal',
              message: 'boom',
            ),
          );
        await tester.pumpWidget(_app(api, route: AppRoutes.friends));
        await tester.pumpAndSettle();
        final overflow = find.byTooltip(
          '${AppStrings.manageFriendSemantics} Maya Lin',
        );
        await tester.ensureVisible(overflow);
        await tester.pumpAndSettle();
        await tester.tap(overflow);
        await tester.pumpAndSettle();
        await tester.tap(find.text(AppStrings.blockFriend));
        await tester.pumpAndSettle();
        await tester.tap(find.text(AppStrings.confirmBlock));
        await tester.pumpAndSettle();
        await _capture(tester, '04-safety-sheet-error-$label');
      });
    }
  });
}
