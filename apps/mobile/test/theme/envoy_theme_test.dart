// Theme fidelity for the Stitch DS roles and component themes
// (docs/Envoy/branding.md; Stitch Envoy - Design System component
// sheets). A theme mapping regression fails one of these checks.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/theme/envoy_theme.dart';
import 'package:mobile/theme/envoy_tokens.dart';

Color _hex(Color color) =>
    Color.fromARGB(255, color.red, color.green, color.blue);

void main() {
  test('colorScheme maps the Stitch DS roles in light and dark', () {
    for (final (theme, colors) in [
      (EnvoyTheme.light(), EnvoyColors.light),
      (EnvoyTheme.dark(), EnvoyColors.dark),
    ]) {
      final scheme = theme.colorScheme;
      expect(scheme.primary, colors.primary);
      expect(scheme.onPrimary, colors.onPrimary);
      expect(scheme.primaryContainer, colors.primaryContainer);
      expect(scheme.onPrimaryContainer, colors.onPrimaryContainer);
      expect(scheme.surface, colors.surface);
      expect(scheme.onSurface, colors.onSurface);
      expect(scheme.onSurfaceVariant, colors.onSurfaceVariant);
      expect(scheme.outline, colors.outline);
      expect(scheme.error, colors.danger);
      expect(scheme.onError, colors.onDanger);
    }
    expect(
      _hex(EnvoyTheme.light().colorScheme.onPrimary),
      const Color(0xFFCFFAFE),
    );
    expect(
      _hex(EnvoyTheme.dark().colorScheme.onPrimary),
      const Color(0xFF083344),
    );
  });

  test('cardTheme is surface-variant, outline/80, radius 16, shadow-sm', () {
    for (final (theme, colors) in [
      (EnvoyTheme.light(), EnvoyColors.light),
      (EnvoyTheme.dark(), EnvoyColors.dark),
    ]) {
      final card = theme.cardTheme;
      expect(card.color, colors.surfaceVariant);
      expect(card.elevation, EnvoyElevation.card);
      final shape = card.shape! as RoundedRectangleBorder;
      expect(shape.borderRadius, BorderRadius.circular(EnvoyRadii.md));
      final side = shape.side;
      expect(side.width, EnvoyStroke.hairline);
      expect(side.color.a, closeTo(EnvoyOpacity.borderStrong, 0.01));
      expect(side.color.r, closeTo(colors.outline.r, 0.01));
      expect(side.color.g, closeTo(colors.outline.g, 0.01));
      expect(side.color.b, closeTo(colors.outline.b, 0.01));
    }
  });

  test(
    'filled button theme: primary, on-primary, radius 16, 48 min, 14/600',
    () {
      final theme = EnvoyTheme.light();
      final style = theme.filledButtonTheme.style!;
      final colors = EnvoyColors.light;
      expect(style.backgroundColor!.resolve({}), colors.primary);
      expect(style.foregroundColor!.resolve({}), colors.onPrimary);
      expect(
        style.minimumSize!.resolve({}),
        const Size(EnvoySpacing.controlTouchMin, EnvoySpacing.controlPrimary),
      );
      final shape = style.shape!.resolve({})! as RoundedRectangleBorder;
      expect(shape.borderRadius, BorderRadius.circular(EnvoyRadii.md));
      final text = style.textStyle!.resolve({})!;
      expect(text.fontSize, 14);
      expect(text.fontWeight, FontWeight.w600);
    },
  );

  test('secondary/tertiary button themes match the DS component sheet', () {
    final theme = EnvoyTheme.light();
    final colors = EnvoyColors.light;
    final secondary = theme.outlinedButtonTheme.style!;
    expect(secondary.backgroundColor!.resolve({}), colors.surfaceVariant);
    expect(secondary.foregroundColor!.resolve({}), colors.onSurface);
    expect(secondary.side!.resolve({})!.color, colors.outline);
    expect(
      secondary.minimumSize!.resolve({}),
      const Size(EnvoySpacing.controlTouchMin, EnvoySpacing.controlPrimary),
    );
    final tertiary = theme.textButtonTheme.style!;
    expect(tertiary.foregroundColor!.resolve({}), colors.primary);
    expect(
      tertiary.minimumSize!.resolve({})!.height,
      EnvoySpacing.controlTouchMin,
    );
  });

  test('input decoration is surface fill, outline, radius 8, min 48', () {
    final theme = EnvoyTheme.light();
    final colors = EnvoyColors.light;
    final input = theme.inputDecorationTheme;
    expect(input.filled, isTrue);
    expect(input.fillColor, colors.surface);
    final border = input.enabledBorder! as OutlineInputBorder;
    expect(border.borderRadius, BorderRadius.circular(EnvoyRadii.sm));
    expect(border.borderSide.color, colors.outline);
    expect(input.constraints!.minHeight, EnvoySpacing.controlPrimary);
    expect(input.prefixIconConstraints!.minWidth, EnvoySpacing.controlTouchMin);
    expect(theme.colorScheme.onPrimary, colors.onPrimary);
  });

  test('bottom sheet theme is radius 24 top on surface-variant', () {
    for (final (theme, colors) in [
      (EnvoyTheme.light(), EnvoyColors.light),
      (EnvoyTheme.dark(), EnvoyColors.dark),
    ]) {
      final sheet = theme.bottomSheetTheme;
      expect(sheet.backgroundColor, colors.surfaceVariant);
      expect(sheet.modalBackgroundColor, colors.surfaceVariant);
      final shape = sheet.shape! as RoundedRectangleBorder;
      final radius = shape.borderRadius as BorderRadius;
      expect(radius.topLeft, const Radius.circular(EnvoyRadii.lg));
      expect(radius.topRight, const Radius.circular(EnvoyRadii.lg));
      expect(radius.bottomLeft, Radius.zero);
      expect(radius.bottomRight, Radius.zero);
    }
  });
}
