// Component gallery render proof for the Stitch DS look foundation
// (issue #66): renders every DS component sheet and the shared app
// shell in light and dark at the mobile target and captures the
// golden montage input referenced by the PR evidence.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/shared/envoy_component_gallery.dart';
import 'package:mobile/theme/envoy_theme.dart';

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
    // MaterialIcons ships with the engine; labels remain readable if
    // the test bundle copy is unavailable.
  }
}

void main() {
  setUpAll(_loadRealFonts);

  for (final width in [390.0, 320.0]) {
    for (final (name, mode) in [
      ('light', ThemeMode.light),
      ('dark', ThemeMode.dark),
    ]) {
      testWidgets(
        'component gallery renders at ${width.toInt()} $name without overflow',
        (tester) async {
          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = Size(width, 1000);
          addTearDown(tester.view.reset);

          await tester.pumpWidget(
            MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: EnvoyTheme.light(),
              darkTheme: EnvoyTheme.dark(),
              themeMode: mode,
              home: const EnvoyComponentGallery(),
            ),
          );
          await tester.pumpAndSettle();

          final scrollable = tester.state<ScrollableState>(
            find
                .descendant(
                  of: find.byKey(
                    const ValueKey('envoy-component-gallery-scroll'),
                  ),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          final contentHeight =
              scrollable.position.maxScrollExtent +
              scrollable.position.viewportDimension;
          tester.view.physicalSize = Size(width, contentHeight.ceilToDouble());
          await tester.pumpAndSettle();
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 100)),
          );
          await tester.pump();

          expect(tester.takeException(), isNull);
          expect(find.text('Envoy design system'), findsOneWidget);
          expect(find.text('Join confirmation sheet'), findsOneWidget);
          expect(find.text('App shell'), findsOneWidget);

          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile(
              '../goldens/design_system/gallery-${width.toInt()}-$name.png',
            ),
          );
        },
      );
    }
  }
}
