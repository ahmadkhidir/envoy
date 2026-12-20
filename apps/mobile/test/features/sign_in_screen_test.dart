// Screen 01 state-transition tests (issue #26, FEAT-001): invalid
// email never reaches the wire; auth failure shows inline error
// with retry and creates no duplicate agent; offline disables
// sign-in; a pending sign-in disables the form with progress.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app.dart';
import 'package:mobile/data/client/envoy_api.dart';
import 'package:mobile/l10n/app_strings.dart';

import '../support/fake_envoy_api.dart';

Widget _app(FakeEnvoyApi api, {bool online = true}) {
  return EnvoyApp(api: api, connectivity: FakeConnectivity(online));
}

const _emailKey = ValueKey('sign-in-email');

/// Phone-sized surface (390px target) so the Continue action the
/// tests tap is inside the viewport without scrolling gymnastics.
Future<void> _pump(
  WidgetTester tester,
  FakeEnvoyApi api, {
  bool online = true,
}) async {
  tester.view.physicalSize = const Size(390, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_app(api, online: online));
  await tester.pumpAndSettle();
}

Future<void> _enterEmail(WidgetTester tester, String email) async {
  await tester.enterText(find.byKey(_emailKey), email);
}

void main() {
  testWidgets('invalid email shows validation and makes no call', (
    tester,
  ) async {
    final api = FakeEnvoyApi();
    await _pump(tester, api);

    await _enterEmail(tester, 'not-an-email');
    await tester.tap(find.text(AppStrings.continueAction));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.invalidEmail), findsOneWidget);
    expect(api.calls, isEmpty);
  });

  testWidgets('auth failure shows error; retry provisions once', (
    tester,
  ) async {
    final api = FakeEnvoyApi()
      ..signInFailures.add(
        const EnvoyApiException(
          statusCode: 401,
          code: 'unauthorized',
          message: 'Authentication required.',
        ),
      );
    await _pump(tester, api);

    await _enterEmail(tester, 'elena@vance.studio');
    await tester.tap(find.text(AppStrings.continueAction));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.signInErrorAuth), findsOneWidget);
    expect(find.text(AppStrings.notProvisioned), findsOneWidget);
    expect(api.calls, isNot(contains('provision')));

    await tester.tap(find.text(AppStrings.retryAction));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.provisioned), findsOneWidget);
    expect(
      api.calls.where((c) => c == 'provision').length,
      1,
      reason: 'exactly one provisioning call (FEAT-001)',
    );
  });

  testWidgets('pending sign-in disables form with progress', (tester) async {
    final api = FakeEnvoyApi()..signInGate = Completer<void>();
    await _pump(tester, api);

    await _enterEmail(tester, 'elena@vance.studio');
    await tester.tap(find.text(AppStrings.continueAction));
    await tester.pump();

    expect(find.text(AppStrings.provisioningAction), findsOneWidget);
    expect(find.text(AppStrings.provisioningWorking), findsOneWidget);
    final field = tester.widget<TextField>(find.byKey(_emailKey));
    expect(field.enabled, isFalse);
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, AppStrings.provisioningAction),
    );
    expect(button.onPressed, isNull);

    api.signInGate!.complete();
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.provisioned), findsOneWidget);
  });

  testWidgets('offline at launch disables Continue with banner', (
    tester,
  ) async {
    final api = FakeEnvoyApi();
    await _pump(tester, api, online: false);

    expect(find.text(AppStrings.signInOfflineBanner), findsOneWidget);
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, AppStrings.continueAction),
    );
    expect(button.onPressed, isNull);
    expect(api.calls, isEmpty);
  });

  testWidgets('socket failure on submit lands in offline state', (
    tester,
  ) async {
    final api = FakeEnvoyApi()
      ..signInFailures.add(const EnvoyOfflineException());
    await _pump(tester, api);

    await _enterEmail(tester, 'elena@vance.studio');
    await tester.tap(find.text(AppStrings.continueAction));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.signInErrorOffline), findsOneWidget);
    expect(api.calls, isNot(contains('provision')));
  });

  testWidgets('fits the narrowest target (320px) without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_app(FakeEnvoyApi()));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.signInHeading), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
