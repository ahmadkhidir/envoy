// Light and dark Flutter themes built exclusively from the tokens in
// envoy_tokens.dart, generated from docs/Envoy/branding.md and the
// Stitch design system "Envoy - Design System" component sheets
// (NFR-027). The component shapes, fills, borders, radii, heights,
// and type styles below translate those sheets 1:1; the only intended
// difference is the embedded Clash Display / Satoshi type families.

import 'package:flutter/material.dart';

import 'envoy_tokens.dart';

abstract final class EnvoyTheme {
  static ThemeData light() =>
      _build(Brightness.light, EnvoyColors.light, EnvoyShadows.light);

  static ThemeData dark() =>
      _build(Brightness.dark, EnvoyColors.dark, EnvoyShadows.dark);

  static ThemeData _build(
    Brightness brightness,
    EnvoyColors colors,
    EnvoyShadows shadows,
  ) {
    final shadow1Color = shadows.shadow1.boxShadows.first.color;
    final shadow3Color = shadows.shadow3.boxShadows.first.color;

    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: colors.primary,
      onPrimary: colors.onPrimary,
      primaryContainer: colors.primaryContainer,
      onPrimaryContainer: colors.onPrimaryContainer,
      secondary: colors.lagoon500,
      onSecondary: colors.onPrimary,
      secondaryContainer: colors.surfaceSecondary,
      onSecondaryContainer: colors.onSurfaceSecondary,
      tertiary: colors.success,
      onTertiary: colors.onSuccess,
      tertiaryContainer: colors.success100,
      onTertiaryContainer: colors.success900,
      error: colors.danger,
      onError: colors.onDanger,
      errorContainer: colors.danger100,
      onErrorContainer: colors.danger900,
      surface: colors.surface,
      onSurface: colors.onSurface,
      onSurfaceVariant: colors.onSurfaceVariant,
      outline: colors.outline,
      outlineVariant: colors.outline,
      shadow: colors.lagoon900,
      scrim: colors.lagoon900,
    );

    final textTheme = TextTheme(
      // hero / display / title / heading / body-lg / body / label /
      // caption from branding.md, coloured by the text roles.
      displayLarge: EnvoyTypography.hero.copyWith(color: colors.onSurface),
      headlineLarge: EnvoyTypography.display.copyWith(color: colors.onSurface),
      headlineMedium: EnvoyTypography.title.copyWith(color: colors.onSurface),
      headlineSmall: EnvoyTypography.heading.copyWith(color: colors.onSurface),
      titleLarge: EnvoyTypography.heading.copyWith(color: colors.onSurface),
      bodyLarge: EnvoyTypography.bodyLg.copyWith(color: colors.onSurface),
      bodyMedium: EnvoyTypography.body.copyWith(color: colors.onSurface),
      bodySmall: EnvoyTypography.caption.copyWith(
        color: colors.onSurfaceVariant,
      ),
      labelLarge: EnvoyTypography.label.copyWith(color: colors.onSurface),
      labelMedium: EnvoyTypography.label.copyWith(color: colors.onSurface),
      labelSmall: EnvoyTypography.caption.copyWith(
        color: colors.onSurfaceVariant,
      ),
    );

    final inputRadius = BorderRadius.circular(EnvoyRadii.sm);
    final inputBorder = OutlineInputBorder(
      borderRadius: inputRadius,
      borderSide: BorderSide(
        color: colors.outline,
        width: EnvoyStroke.hairline,
      ),
    );
    final focusedInputBorder = OutlineInputBorder(
      borderRadius: inputRadius,
      borderSide: BorderSide(
        color: colors.lagoon500,
        width: EnvoyFocus.ringWidth,
      ),
    );
    final errorInputBorder = OutlineInputBorder(
      borderRadius: inputRadius,
      borderSide: BorderSide(color: colors.danger, width: EnvoyStroke.hairline),
    );
    final disabledInputBorder = OutlineInputBorder(
      borderRadius: inputRadius,
      borderSide: BorderSide(
        color: colors.outline.withValues(alpha: EnvoyOpacity.disabled),
        width: EnvoyStroke.hairline,
      ),
    );

    final cardShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(EnvoyRadii.md),
      side: BorderSide(
        color: colors.outline.withValues(alpha: EnvoyOpacity.borderStrong),
        width: EnvoyStroke.hairline,
      ),
    );
    final sheetShape = RoundedRectangleBorder(
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(EnvoyRadii.lg),
      ),
      side: BorderSide(color: colors.outline, width: EnvoyStroke.hairline),
    );
    final dialogShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(EnvoyRadii.lg),
      side: BorderSide(color: colors.outline, width: EnvoyStroke.hairline),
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
        foregroundColor: colors.onSurface,
        surfaceTintColor: colors.surface,
        elevation: EnvoyElevation.flat,
        scrolledUnderElevation: EnvoyElevation.flat,
        titleTextStyle: EnvoyTypography.title.copyWith(color: colors.onSurface),
      ),
      // Stitch DS Card: surface-variant fill, outline/80 border,
      // radius 16, shadow-1.
      cardTheme: CardThemeData(
        color: colors.surfaceVariant,
        surfaceTintColor: colors.surfaceVariant,
        elevation: EnvoyElevation.card,
        shadowColor: shadow1Color,
        shape: cardShape,
        clipBehavior: Clip.antiAlias,
      ),
      // Stitch DS Button primary/destructive/with-icon: primary or
      // danger fill, on-primary label, radius 16, min height 48,
      // 14/600 label.
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return colors.neutral300.withValues(alpha: EnvoyOpacity.disabled);
            }
            return colors.primary;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return colors.neutral700.withValues(alpha: EnvoyOpacity.disabled);
            }
            return colors.onPrimary;
          }),
          overlayColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.pressed)) {
              return colors.onPrimary.withValues(alpha: EnvoyOpacity.hover);
            }
            return EnvoyColors.transparent;
          }),
          shadowColor: WidgetStatePropertyAll(shadow1Color),
          elevation: const WidgetStatePropertyAll(EnvoyElevation.card),
          minimumSize: const WidgetStatePropertyAll(
            Size(EnvoySpacing.controlTouchMin, EnvoySpacing.controlPrimary),
          ),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(
              horizontal: EnvoySpacing.space5,
              vertical: EnvoySpacing.space3,
            ),
          ),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(EnvoyRadii.md),
            ),
          ),
          textStyle: const WidgetStatePropertyAll(EnvoyTypography.label),
          animationDuration: EnvoyMotion.stateChange,
        ),
      ),
      // Stitch DS Button secondary: surface-variant fill, on-surface
      // label, outline border, radius 16, min height 48.
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return colors.surfaceVariant.withValues(
                alpha: EnvoyOpacity.disabled,
              );
            }
            if (states.contains(WidgetState.pressed) ||
                states.contains(WidgetState.hovered)) {
              return colors.primaryContainer;
            }
            return colors.surfaceVariant;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return colors.neutral500;
            }
            if (states.contains(WidgetState.pressed) ||
                states.contains(WidgetState.hovered)) {
              return colors.onPrimaryContainer;
            }
            return colors.onSurface;
          }),
          side: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return BorderSide(
                color: colors.outline.withValues(alpha: EnvoyOpacity.disabled),
                width: EnvoyStroke.hairline,
              );
            }
            return BorderSide(
              color: colors.outline,
              width: EnvoyStroke.hairline,
            );
          }),
          minimumSize: const WidgetStatePropertyAll(
            Size(EnvoySpacing.controlTouchMin, EnvoySpacing.controlPrimary),
          ),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(
              horizontal: EnvoySpacing.space5,
              vertical: EnvoySpacing.space3,
            ),
          ),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(EnvoyRadii.md),
            ),
          ),
          textStyle: const WidgetStatePropertyAll(EnvoyTypography.label),
          animationDuration: EnvoyMotion.stateChange,
        ),
      ),
      // Stitch DS Button tertiary: text only in the primary colour,
      // radius 16, min height 44.
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.pressed) ||
                states.contains(WidgetState.hovered)) {
              return colors.primaryContainer.withValues(
                alpha: EnvoyOpacity.borderSubtle,
              );
            }
            return EnvoyColors.transparent;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return colors.neutral500;
            }
            return colors.primary;
          }),
          minimumSize: const WidgetStatePropertyAll(
            Size(EnvoySpacing.controlTouchMin, EnvoySpacing.controlTouchMin),
          ),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(
              horizontal: EnvoySpacing.space4,
              vertical: EnvoySpacing.space2,
            ),
          ),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(EnvoyRadii.md),
            ),
          ),
          textStyle: const WidgetStatePropertyAll(EnvoyTypography.label),
          animationDuration: EnvoyMotion.stateChange,
        ),
      ),
      // Stitch DS Input Field: fill, outline border, radius 8,
      // min height 48, leading icon support.
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: colors.surface,
        labelStyle: EnvoyTypography.label.copyWith(
          color: colors.onSurfaceVariant,
        ),
        floatingLabelStyle: EnvoyTypography.label.copyWith(
          color: colors.primary,
        ),
        hintStyle: EnvoyTypography.body.copyWith(color: colors.neutral500),
        helperStyle: EnvoyTypography.caption.copyWith(
          color: colors.onSurfaceVariant,
        ),
        errorStyle: EnvoyTypography.caption.copyWith(color: colors.danger),
        errorMaxLines: 2,
        helperMaxLines: 2,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: EnvoySpacing.space4,
          vertical: EnvoySpacing.space3,
        ),
        constraints: const BoxConstraints(
          minHeight: EnvoySpacing.controlPrimary,
        ),
        prefixIconColor: colors.onSurfaceVariant,
        prefixIconConstraints: const BoxConstraints(
          minWidth: EnvoySpacing.controlTouchMin,
          minHeight: EnvoySpacing.controlTouchMin,
        ),
        suffixIconColor: colors.onSurfaceVariant,
        suffixIconConstraints: const BoxConstraints(
          minWidth: EnvoySpacing.controlTouchMin,
          minHeight: EnvoySpacing.controlTouchMin,
        ),
        border: inputBorder,
        enabledBorder: inputBorder,
        focusedBorder: focusedInputBorder,
        errorBorder: errorInputBorder,
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: inputRadius,
          borderSide: BorderSide(
            color: colors.danger,
            width: EnvoyFocus.ringWidth,
          ),
        ),
        disabledBorder: disabledInputBorder,
      ),
      // Stitch DS Modal / Join Confirmation: bottom sheet radius 24
      // on the top corners, surface-variant background, shadow-3.
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colors.surfaceVariant,
        modalBackgroundColor: colors.surfaceVariant,
        surfaceTintColor: colors.surfaceVariant,
        shadowColor: shadow3Color,
        elevation: EnvoyElevation.flat,
        modalElevation: EnvoyElevation.sheet,
        shape: sheetShape,
        clipBehavior: Clip.antiAlias,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.surfaceVariant,
        surfaceTintColor: colors.surfaceVariant,
        shadowColor: shadow3Color,
        elevation: EnvoyElevation.sheet,
        shape: dialogShape,
        titleTextStyle: EnvoyTypography.title.copyWith(color: colors.onSurface),
        contentTextStyle: EnvoyTypography.body.copyWith(
          color: colors.onSurfaceVariant,
        ),
      ),
      // Stitch DS Button with icon in the screens' floating pill: full
      // radius, primary fill, shadow-2 floating elevation.
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: colors.primary,
        foregroundColor: colors.onPrimary,
        hoverColor: colors.onPrimary.withValues(alpha: EnvoyOpacity.hover),
        shape: const StadiumBorder(),
        elevation: EnvoyElevation.floating,
        highlightElevation: EnvoyElevation.floating,
        extendedTextStyle: EnvoyTypography.label,
        extendedIconLabelSpacing: EnvoySpacing.space2,
        extendedPadding: const EdgeInsets.symmetric(
          horizontal: EnvoySpacing.space5,
          vertical: EnvoySpacing.space3,
        ),
        extendedSizeConstraints: const BoxConstraints(
          minHeight: EnvoySpacing.controlPrimary,
          minWidth: EnvoySpacing.controlPrimary,
        ),
      ),
      iconTheme: IconThemeData(
        size: EnvoySpacing.iconMd,
        color: colors.onSurfaceVariant,
      ),
      dividerTheme: DividerThemeData(color: colors.outline),
      listTileTheme: ListTileThemeData(
        textColor: colors.onSurface,
        iconColor: colors.onSurfaceVariant,
        titleTextStyle: EnvoyTypography.label.copyWith(color: colors.onSurface),
        minTileHeight: EnvoySpacing.controlTouchMin,
      ),
    );
  }
}
