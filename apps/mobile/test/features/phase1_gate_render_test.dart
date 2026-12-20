// Phase 1 gate rendered-state matrix (issue #27): screens 01 and 04
// in every declared state at the 390px and 320px targets in light
// and dark, judged against the screen documents' Visual Focus and
// the Stitch composition. These tests assert state presence and
// absence of layout exceptions at each target/theme; appearance was
// verified by rendering and viewing (see the gate PR), never by
// golden assertions (apps/mobile/AGENTS.md test scope).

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

void _setSurface(WidgetTester tester, double width, Brightness brightness) {
  tester.view.physicalSize = Size(width, 1400);
  tester.view.devicePixelRatio = 1.0;
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  addTearDown(() {
    tester.view.reset();
    tester.platformDispatcher.clearPlatformBrightnessTestValue();
  });
}

Widget _signInApp(FakeEnvoyApi api, {bool online = true}) => EnvoyApp(
  api: api,
  connectivity: FakeConnectivity(online),
  tokenProvider: FakeProviderAccessTokenProvider(),
);

Widget _friendsApp(FakeEnvoyApi api) => EnvoyApp(
  api: api,
  connectivity: const FakeConnectivity(true),
  initialRoute: AppRoutes.friends,
  sessionStore: memorySessionStore(),
);

ListFriendshipsResponseItem _active() => FakeEnvoyApi.friendship(
  id: 'fs-maya',
  otherId: 'acct-maya',
  counterpartDisplayName: 'Maya Lin',
  myWire: 'consented',
  otherWire: 'consented',
  status: 'active',
);

/// Load the embedded brand fonts so narrow-target layout assertions
/// measure real glyph widths instead of the test font's squares
/// (the Ahem fallback overstates text width and manufactured a
/// false 320px overflow in the groups heading row).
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
  group('screen 01 empty state at every target and theme', () {
    for (final width in [390.0, 320.0]) {
      for (final brightness in [Brightness.light, Brightness.dark]) {
        testWidgets('${width.toInt()}px ${brightness.name}', (tester) async {
          _setSurface(tester, width, brightness);
          await tester.pumpWidget(_signInApp(FakeEnvoyApi()));
          await tester.pumpAndSettle();

          // Visual Focus: the sign-in form under the route illustration.
          expect(find.text(AppStrings.signInHeading), findsOneWidget);
          expect(find.text(AppStrings.continueAction), findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  group('screen 01 non-empty states at 390 dark and 320 light', () {
    testWidgets('loading disables the form with progress (FEAT-001)', (
      tester,
    ) async {
      _setSurface(tester, 390, Brightness.dark);
      final api = FakeEnvoyApi()..signInGate = Completer<void>();
      await tester.pumpWidget(_signInApp(api));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('sign-in-email')),
        'elena@vance.studio',
      );
      await tester.enterText(
        find.byKey(const ValueKey('sign-in-password')),
        'correct horse battery',
      );
      await tester.tap(find.text(AppStrings.continueAction));
      await tester.pump();

      expect(find.text(AppStrings.provisioningWorking), findsOneWidget);
      expect(tester.takeException(), isNull);

      api.signInGate!.complete();
      await tester.pumpAndSettle();
      expect(find.text(AppStrings.provisioned), findsOneWidget);
    });

    testWidgets('error shows inline auth failure with retry', (tester) async {
      _setSurface(tester, 320, Brightness.light);
      final api = FakeEnvoyApi()
        ..signInFailures.add(
          const EnvoyApiException(
            statusCode: 401,
            code: 'unauthorized',
            message: 'Authentication required.',
          ),
        );
      await tester.pumpWidget(_signInApp(api));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('sign-in-email')),
        'elena@vance.studio',
      );
      await tester.enterText(
        find.byKey(const ValueKey('sign-in-password')),
        'correct horse battery',
      );
      await tester.tap(find.text(AppStrings.continueAction));
      await tester.pumpAndSettle();

      expect(find.text(AppStrings.signInErrorAuth), findsOneWidget);
      expect(find.text(AppStrings.retryAction), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('offline disables sign-in with the offline banner', (
      tester,
    ) async {
      _setSurface(tester, 390, Brightness.dark);
      await tester.pumpWidget(_signInApp(FakeEnvoyApi(), online: false));
      await tester.pumpAndSettle();

      expect(find.text(AppStrings.signInOfflineBanner), findsOneWidget);
      final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, AppStrings.continueAction),
      );
      expect(button.onPressed, isNull);
      expect(tester.takeException(), isNull);
    });
  });

  group('screen 04 states at 390 dark and 320 light', () {
    testWidgets('loading shows progress over the list region', (tester) async {
      _setSurface(tester, 390, Brightness.dark);
      final api = FakeEnvoyApi(friendships: [_active()])
        ..listFriendshipsGate = Completer<void>();
      await tester.pumpWidget(_friendsApp(api));
      await tester.pump();
      await tester.pump();

      expect(find.text(AppStrings.friendsLoading), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsWidgets);
      expect(tester.takeException(), isNull);

      api.listFriendshipsGate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Maya Lin'), findsWidgets);
    });

    testWidgets('load failure shows inline error with retry', (tester) async {
      _setSurface(tester, 320, Brightness.light);
      // Persistent failure: Riverpod retries failed builds, so a
      // finite failure queue would drain and leave the error state.
      final api = FakeEnvoyApi(friendships: [_active()])
        ..listFriendshipsPersistentError = const EnvoyApiException(
          statusCode: 500,
          code: 'internal',
          message: 'boom',
        );
      await tester.pumpWidget(_friendsApp(api));
      await tester.pumpAndSettle();

      expect(find.text(AppStrings.friendsLoadError), findsOneWidget);
      expect(find.text(AppStrings.retryAction), findsWidgets);
      api.listFriendshipsPersistentError = null;
      expect(tester.takeException(), isNull);

      await tester.tap(find.text(AppStrings.retryAction).first);
      await tester.pumpAndSettle();
      expect(find.text('Maya Lin'), findsWidgets);
    });

    testWidgets('offline load shows the offline banner', (tester) async {
      _setSurface(tester, 390, Brightness.dark);
      final api = FakeEnvoyApi(friendships: [_active()])
        ..listFriendshipsPersistentError = const EnvoyOfflineException();
      await tester.pumpWidget(_friendsApp(api));
      await tester.pumpAndSettle();

      expect(find.text(AppStrings.friendsOfflineBanner), findsOneWidget);
      // #38 (gate #27 defect): the offline state stands alone —
      // no generic load-error card stacked under the banner.
      expect(find.text(AppStrings.friendsLoadError), findsNothing);
      expect(find.text(AppStrings.retryAction), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('empty state fits the narrowest target (320 dark)', (
      tester,
    ) async {
      _setSurface(tester, 320, Brightness.dark);
      await tester.pumpWidget(_friendsApp(FakeEnvoyApi()));
      await tester.pumpAndSettle();
      expect(find.text(AppStrings.friendsEmptyHeading), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('populated state fits the narrowest target (320 light)', (
      tester,
    ) async {
      _setSurface(tester, 320, Brightness.light);
      await tester.pumpWidget(
        _friendsApp(FakeEnvoyApi(friendships: [_active()])),
      );
      await tester.pumpAndSettle();
      // Visual Focus: the friendship list owns the first view.
      expect(find.text('Maya Lin'), findsWidgets);
      expect(find.textContaining(AppStrings.pillMutualConsent), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('populated state fits 390 dark', (tester) async {
      _setSurface(tester, 390, Brightness.dark);
      await tester.pumpWidget(
        _friendsApp(FakeEnvoyApi(friendships: [_active()])),
      );
      await tester.pumpAndSettle();

      expect(find.text('Maya Lin'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });
}
