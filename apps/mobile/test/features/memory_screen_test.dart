// Screen 07 state tests (issue #46, FEAT-010): empty state
// renders the no-confirmed-memory-route art; selecting a detail
// edits in place; empty correction refused with no wire call;
// correction saves via C-039; delete needs confirmation (C-040)
// and a failed delete keeps the detail.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app.dart';
import 'package:mobile/data/client/envoy_api.dart';
import 'package:mobile/l10n/app_strings.dart';
import 'package:mobile/routing/app_routes.dart';
import 'package:mobile/shared/shell_scaffold.dart';

import '../support/fake_envoy_api.dart';

Widget _app(FakeEnvoyApi api) => EnvoyApp(
  api: api,
  connectivity: const FakeConnectivity(true),
  tokenProvider: FakeProviderAccessTokenProvider(),
  initialRoute: AppRoutes.memory,
  sessionStore: memorySessionStore(),
);

Future<void> _pump(WidgetTester tester, FakeEnvoyApi api) async {
  tester.view.physicalSize = const Size(390, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_app(api));
  await tester.pumpAndSettle();
}

FakeEnvoyApi _seeded() => FakeEnvoyApi()
  ..memories = [
    FakeEnvoyApi.memory(
      id: 'mem-1',
      label: 'Picnic day',
      detailText: 'Sunday picnics in the park',
    ),
  ];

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

  testWidgets('empty state renders the no-confirmed-memory art', (
    tester,
  ) async {
    await _pump(tester, FakeEnvoyApi());

    expect(find.byType(EnvoyAssetImage), findsOneWidget);
    expect(find.text(AppStrings.memoryEmptyHeading), findsOneWidget);
    expect(find.text(AppStrings.startSessionFromMemory), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('correction saves via C-039 in place', (tester) async {
    final api = _seeded();
    await _pump(tester, api);

    await tester.tap(find.text('Picnic day'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('memory-detail')),
      'Saturday picnics in the park',
    );
    await tester.tap(find.text(AppStrings.saveCorrectionAction));
    await tester.pumpAndSettle();

    expect(api.updatedMemories.length, 1);
    expect(
      api.updatedMemories.single.$2.detailText,
      'Saturday picnics in the park',
    );
    expect(find.text('Saturday picnics in the park'), findsWidgets);
    expect(find.text(AppStrings.correctionSaved), findsOneWidget);
  });

  testWidgets('empty correction is refused with no wire call', (tester) async {
    final api = _seeded();
    await _pump(tester, api);

    await tester.tap(find.text('Picnic day'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('memory-detail')), '  ');
    await tester.tap(find.text(AppStrings.saveCorrectionAction));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.memoryEmptyCorrection), findsOneWidget);
    expect(api.updatedMemories, isEmpty);
    expect(api.memories.single.detailText, 'Sunday picnics in the park');
  });

  testWidgets('delete asks first, then removes via C-040', (tester) async {
    final api = _seeded();
    await _pump(tester, api);

    await tester.tap(find.text('Picnic day'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.deleteMemoryAction));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.deleteMemoryConfirmTitle), findsOneWidget);

    await tester.tap(find.text(AppStrings.deleteMemoryAction).last);
    await tester.pumpAndSettle();

    expect(api.deletedMemories, ['mem-1']);
    expect(api.memories, isEmpty);
    expect(find.text(AppStrings.memoryEmptyHeading), findsOneWidget);
  });

  testWidgets('failed delete keeps the detail and shows the error', (
    tester,
  ) async {
    final api = _seeded()
      ..memoryFailures.add(
        const EnvoyApiException(
          statusCode: 500,
          code: 'internal',
          message: 'boom',
        ),
      );
    await _pump(tester, api);

    await tester.tap(find.text('Picnic day'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.deleteMemoryAction));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.deleteMemoryAction).last);
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.deleteMemoryError), findsOneWidget);
    expect(api.memories.length, 1);
  });

  testWidgets('offline initial load shows only the offline banner', (
    tester,
  ) async {
    final api = FakeEnvoyApi()
      ..memoriesPersistentError = const EnvoyOfflineException();
    await _pump(tester, api);

    expect(find.text(AppStrings.memoryOfflineBanner), findsOneWidget);
    expect(find.text(AppStrings.memoryLoadError), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
