// Light and dark Flutter themes built exclusively from the tokens in
// envoy_tokens.dart, generated from docs/Envoy/branding.md (NFR-027).

import 'package:flutter/material.dart';

import 'envoy_tokens.dart';

abstract final class EnvoyTheme {
  static ThemeData light() => _build(Brightness.light, EnvoyColors.light);

  static ThemeData dark() => _build(Brightness.dark, EnvoyColors.dark);

  static ThemeData _build(Brightness brightness, EnvoyColors colors) {
    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: colors.lagoon700,
      onPrimary: colors.lagoon100,
      secondary: colors.lagoon500,
      onSecondary: colors.lagoon100,
      tertiary: colors.success700,
      onTertiary: colors.success100,
      error: colors.danger700,
      onError: colors.danger100,
      surface: colors.surface,
      onSurface: colors.textPrimary,
      onSurfaceVariant: colors.textSecondary,
      outline: colors.border,
      outlineVariant: colors.border,
      shadow: colors.lagoon900,
      scrim: colors.lagoon900,
    );

    final textTheme = TextTheme(
      // hero / display / title / heading / body-lg / body / label /
      // caption from branding.md, coloured by the text roles.
      displayLarge: EnvoyTypography.hero.copyWith(color: colors.textPrimary),
      headlineLarge: EnvoyTypography.display.copyWith(
        color: colors.textPrimary,
      ),
      headlineMedium: EnvoyTypography.title.copyWith(color: colors.textPrimary),
      headlineSmall: EnvoyTypography.heading.copyWith(
        color: colors.textPrimary,
      ),
      titleLarge: EnvoyTypography.heading.copyWith(color: colors.textPrimary),
      bodyLarge: EnvoyTypography.bodyLg.copyWith(color: colors.textPrimary),
      bodyMedium: EnvoyTypography.body.copyWith(color: colors.textPrimary),
      bodySmall: EnvoyTypography.caption.copyWith(color: colors.textSecondary),
      labelLarge: EnvoyTypography.label.copyWith(color: colors.textPrimary),
      labelMedium: EnvoyTypography.label.copyWith(color: colors.textPrimary),
      labelSmall: EnvoyTypography.caption.copyWith(color: colors.textSecondary),
    );

    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(EnvoyRadii.sm),
      borderSide: BorderSide(color: colors.border),
    );
    final focusedBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(EnvoyRadii.sm),
      borderSide: BorderSide(
        color: colors.lagoon500,
        width: EnvoyFocus.ringWidth,
      ),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      textTheme: textTheme,
      fontFamily: EnvoyTypography.bodyFamily,
      scaffoldBackgroundColor: colors.surface,
      extensions: [colors],
      appBarTheme: AppBarTheme(
        backgroundColor: colors.surface,
        foregroundColor: colors.textPrimary,
        surfaceTintColor: colors.surface,
        elevation: 0,
        titleTextStyle: EnvoyTypography.title.copyWith(
          color: colors.textPrimary,
        ),
      ),
      cardTheme: CardThemeData(
        color: colors.surfaceSecondary,
        surfaceTintColor: colors.surfaceSecondary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(EnvoyRadii.md),
          side: BorderSide(color: colors.border),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: colors.lagoon700,
          foregroundColor: colors.lagoon100,
          minimumSize: const Size(
            EnvoySpacing.controlTouchMin,
            EnvoySpacing.controlPrimary,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(EnvoyRadii.md),
          ),
          textStyle: EnvoyTypography.label.copyWith(color: colors.lagoon100),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: colors.lagoon700,
          minimumSize: const Size(
            EnvoySpacing.controlTouchMin,
            EnvoySpacing.controlPrimary,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(EnvoyRadii.md),
          ),
          textStyle: EnvoyTypography.label.copyWith(color: colors.lagoon700),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.surface,
        labelStyle: EnvoyTypography.caption.copyWith(
          color: colors.textSecondary,
        ),
        hintStyle: EnvoyTypography.body.copyWith(color: colors.neutral500),
        contentPadding: const EdgeInsets.all(EnvoySpacing.space4),
        border: inputBorder,
        enabledBorder: inputBorder,
        focusedBorder: focusedBorder,
      ),
      iconTheme: IconThemeData(
        size: EnvoySpacing.iconMd,
        color: colors.textSecondary,
      ),
      dividerTheme: DividerThemeData(color: colors.border),
      listTileTheme: ListTileThemeData(
        textColor: colors.textPrimary,
        iconColor: colors.textSecondary,
        titleTextStyle: EnvoyTypography.label.copyWith(
          color: colors.textPrimary,
        ),
        minTileHeight: EnvoySpacing.controlTouchMin,
      ),
    );
  }
}
