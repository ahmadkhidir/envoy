// Design tokens generated from docs/Envoy/branding.md (Color Palette,
// Typography, Spacing & Sizing, Shadows & Elevation, Accessibility) and
// the Stitch design system "Envoy - Design System"
// (project 2559229289860396007: designMd role tokens, motion tokens).
// This file is the sole source of raw colour, spacing, type, radius,
// shadow, and motion values for UI code (NFR-027).

import 'package:flutter/material.dart';

/// Every colour family and shade in `branding.md`, in light and dark,
/// plus the structural role mappings declared under the palette table
/// and in the Stitch DS `designMd` (primary/on-primary, containers,
/// surface roles, outline, and semantic pairs).
@immutable
class EnvoyColors extends ThemeExtension<EnvoyColors> {
  const EnvoyColors({
    required this.lagoon900,
    required this.lagoon700,
    required this.lagoon500,
    required this.lagoon300,
    required this.lagoon100,
    required this.neutral900,
    required this.neutral700,
    required this.neutral500,
    required this.neutral300,
    required this.neutral100,
    required this.success900,
    required this.success700,
    required this.success500,
    required this.success300,
    required this.success100,
    required this.warning900,
    required this.warning700,
    required this.warning500,
    required this.warning300,
    required this.warning100,
    required this.danger900,
    required this.danger700,
    required this.danger500,
    required this.danger300,
    required this.danger100,
    required this.surface,
    required this.surfaceVariant,
    required this.surfaceSecondary,
    required this.onSurface,
    required this.onSurfaceVariant,
    required this.onSurfaceSecondary,
    required this.primary,
    required this.onPrimary,
    required this.primaryContainer,
    required this.onPrimaryContainer,
    required this.outline,
    required this.success,
    required this.onSuccess,
    required this.warning,
    required this.onWarning,
    required this.danger,
    required this.onDanger,
    required this.textPrimary,
    required this.textSecondary,
    required this.border,
    required this.statusBar,
    required this.systemNavBar,
  });

  // lagoon
  final Color lagoon900;
  final Color lagoon700;
  final Color lagoon500;
  final Color lagoon300;
  final Color lagoon100;

  // neutral
  final Color neutral900;
  final Color neutral700;
  final Color neutral500;
  final Color neutral300;
  final Color neutral100;

  // success
  final Color success900;
  final Color success700;
  final Color success500;
  final Color success300;
  final Color success100;

  // warning
  final Color warning900;
  final Color warning700;
  final Color warning500;
  final Color warning300;
  final Color warning100;

  // danger
  final Color danger900;
  final Color danger700;
  final Color danger500;
  final Color danger300;
  final Color danger100;

  // Stitch DS role tokens resolved to branding.md palette values only
  // (apps/mobile/AGENTS.md Design authority; branding tokens are the
  // only colour source): surface=neutral-100, surface-variant=neutral-100,
  // surface-secondary=lagoon-100, on-surface=neutral-900,
  // on-surface-variant=neutral-700, on-surface-secondary=lagoon-900,
  // primary=lagoon-700, on-primary=lagoon-100,
  // primary-container=lagoon-100/lagoon-300,
  // on-primary-container=lagoon-900, outline=neutral-300,
  // success=success-700/on-success=success-100,
  // warning=warning-700/on-warning=warning-100,
  // danger=danger-700/on-danger=danger-100.
  final Color surface;
  final Color surfaceVariant;
  final Color surfaceSecondary;
  final Color onSurface;
  final Color onSurfaceVariant;
  final Color onSurfaceSecondary;
  final Color primary;
  final Color onPrimary;
  final Color primaryContainer;
  final Color onPrimaryContainer;
  final Color outline;
  final Color success;
  final Color onSuccess;
  final Color warning;
  final Color onWarning;
  final Color danger;
  final Color onDanger;

  // Legacy structural aliases kept for screens built before the role
  // token rename: text-primary=on-surface, text-secondary=on-surface-variant,
  // border=outline, status-bar/system-nav-bar=neutral-100.
  final Color textPrimary;
  final Color textSecondary;
  final Color border;
  final Color statusBar;
  final Color systemNavBar;

  static const Color transparent = Color(0x00000000);

  static const EnvoyColors light = EnvoyColors(
    lagoon900: Color(0xFF083344),
    lagoon700: Color(0xFF0E7490),
    lagoon500: Color(0xFF0891B2),
    lagoon300: Color(0xFF67E8F9),
    lagoon100: Color(0xFFCFFAFE),
    neutral900: Color(0xFF14201F),
    neutral700: Color(0xFF3F4A48),
    neutral500: Color(0xFF68766F),
    neutral300: Color(0xFFB9C4BF),
    neutral100: Color(0xFFEEF3F1),
    success900: Color(0xFF064E3B),
    success700: Color(0xFF047857),
    success500: Color(0xFF059669),
    success300: Color(0xFF6EE7B7),
    success100: Color(0xFFD1FAE5),
    warning900: Color(0xFF78350F),
    warning700: Color(0xFFB45309),
    warning500: Color(0xFFD97706),
    warning300: Color(0xFFFCD34D),
    warning100: Color(0xFFFEF3C7),
    danger900: Color(0xFF7F1D1D),
    danger700: Color(0xFFB91C1C),
    danger500: Color(0xFFDC2626),
    danger300: Color(0xFFFCA5A5),
    danger100: Color(0xFFFEE2E2),
    surface: Color(0xFFEEF3F1),
    surfaceVariant: Color(0xFFEEF3F1),
    surfaceSecondary: Color(0xFFCFFAFE),
    onSurface: Color(0xFF14201F),
    onSurfaceVariant: Color(0xFF3F4A48),
    onSurfaceSecondary: Color(0xFF083344),
    primary: Color(0xFF0E7490),
    onPrimary: Color(0xFFCFFAFE),
    primaryContainer: Color(0xFFCFFAFE),
    onPrimaryContainer: Color(0xFF083344),
    outline: Color(0xFFB9C4BF),
    success: Color(0xFF047857),
    onSuccess: Color(0xFFD1FAE5),
    warning: Color(0xFFB45309),
    onWarning: Color(0xFFFEF3C7),
    danger: Color(0xFFB91C1C),
    onDanger: Color(0xFFFEE2E2),
    textPrimary: Color(0xFF14201F),
    textSecondary: Color(0xFF3F4A48),
    border: Color(0xFFB9C4BF),
    statusBar: Color(0xFFEEF3F1),
    systemNavBar: Color(0xFFEEF3F1),
  );

  static const EnvoyColors dark = EnvoyColors(
    lagoon900: Color(0xFFA5F3FC),
    lagoon700: Color(0xFF22D3EE),
    lagoon500: Color(0xFF06B6D4),
    lagoon300: Color(0xFF155E75),
    lagoon100: Color(0xFF083344),
    neutral900: Color(0xFFDDE7E4),
    neutral700: Color(0xFFA8B8B3),
    neutral500: Color(0xFF8FA39B),
    neutral300: Color(0xFF2C3A37),
    neutral100: Color(0xFF12201E),
    success900: Color(0xFFA7F3D0),
    success700: Color(0xFF34D399),
    success500: Color(0xFF10B981),
    success300: Color(0xFF065F46),
    success100: Color(0xFF022C22),
    warning900: Color(0xFFFDE68A),
    warning700: Color(0xFFFBBF24),
    warning500: Color(0xFFF59E0B),
    warning300: Color(0xFF92400E),
    warning100: Color(0xFF451A03),
    danger900: Color(0xFFFECACA),
    danger700: Color(0xFFF87171),
    danger500: Color(0xFFEF4444),
    danger300: Color(0xFF991B1B),
    danger100: Color(0xFF450A0A),
    surface: Color(0xFF12201E),
    surfaceVariant: Color(0xFF12201E),
    surfaceSecondary: Color(0xFF083344),
    onSurface: Color(0xFFDDE7E4),
    onSurfaceVariant: Color(0xFFA8B8B3),
    onSurfaceSecondary: Color(0xFFA5F3FC),
    primary: Color(0xFF22D3EE),
    onPrimary: Color(0xFF083344),
    primaryContainer: Color(0xFF155E75),
    onPrimaryContainer: Color(0xFFA5F3FC),
    outline: Color(0xFF2C3A37),
    success: Color(0xFF34D399),
    onSuccess: Color(0xFF022C22),
    warning: Color(0xFFFBBF24),
    onWarning: Color(0xFF451A03),
    danger: Color(0xFFF87171),
    onDanger: Color(0xFF450A0A),
    textPrimary: Color(0xFFDDE7E4),
    textSecondary: Color(0xFFA8B8B3),
    border: Color(0xFF2C3A37),
    statusBar: Color(0xFF12201E),
    systemNavBar: Color(0xFF12201E),
  );

  @override
  EnvoyColors copyWith({
    Color? lagoon900,
    Color? lagoon700,
    Color? lagoon500,
    Color? lagoon300,
    Color? lagoon100,
    Color? neutral900,
    Color? neutral700,
    Color? neutral500,
    Color? neutral300,
    Color? neutral100,
    Color? success900,
    Color? success700,
    Color? success500,
    Color? success300,
    Color? success100,
    Color? warning900,
    Color? warning700,
    Color? warning500,
    Color? warning300,
    Color? warning100,
    Color? danger900,
    Color? danger700,
    Color? danger500,
    Color? danger300,
    Color? danger100,
    Color? surface,
    Color? surfaceVariant,
    Color? surfaceSecondary,
    Color? onSurface,
    Color? onSurfaceVariant,
    Color? onSurfaceSecondary,
    Color? primary,
    Color? onPrimary,
    Color? primaryContainer,
    Color? onPrimaryContainer,
    Color? outline,
    Color? success,
    Color? onSuccess,
    Color? warning,
    Color? onWarning,
    Color? danger,
    Color? onDanger,
    Color? textPrimary,
    Color? textSecondary,
    Color? border,
    Color? statusBar,
    Color? systemNavBar,
  }) {
    return EnvoyColors(
      lagoon900: lagoon900 ?? this.lagoon900,
      lagoon700: lagoon700 ?? this.lagoon700,
      lagoon500: lagoon500 ?? this.lagoon500,
      lagoon300: lagoon300 ?? this.lagoon300,
      lagoon100: lagoon100 ?? this.lagoon100,
      neutral900: neutral900 ?? this.neutral900,
      neutral700: neutral700 ?? this.neutral700,
      neutral500: neutral500 ?? this.neutral500,
      neutral300: neutral300 ?? this.neutral300,
      neutral100: neutral100 ?? this.neutral100,
      success900: success900 ?? this.success900,
      success700: success700 ?? this.success700,
      success500: success500 ?? this.success500,
      success300: success300 ?? this.success300,
      success100: success100 ?? this.success100,
      warning900: warning900 ?? this.warning900,
      warning700: warning700 ?? this.warning700,
      warning500: warning500 ?? this.warning500,
      warning300: warning300 ?? this.warning300,
      warning100: warning100 ?? this.warning100,
      danger900: danger900 ?? this.danger900,
      danger700: danger700 ?? this.danger700,
      danger500: danger500 ?? this.danger500,
      danger300: danger300 ?? this.danger300,
      danger100: danger100 ?? this.danger100,
      surface: surface ?? this.surface,
      surfaceVariant: surfaceVariant ?? this.surfaceVariant,
      surfaceSecondary: surfaceSecondary ?? this.surfaceSecondary,
      onSurface: onSurface ?? this.onSurface,
      onSurfaceVariant: onSurfaceVariant ?? this.onSurfaceVariant,
      onSurfaceSecondary: onSurfaceSecondary ?? this.onSurfaceSecondary,
      primary: primary ?? this.primary,
      onPrimary: onPrimary ?? this.onPrimary,
      primaryContainer: primaryContainer ?? this.primaryContainer,
      onPrimaryContainer: onPrimaryContainer ?? this.onPrimaryContainer,
      outline: outline ?? this.outline,
      success: success ?? this.success,
      onSuccess: onSuccess ?? this.onSuccess,
      warning: warning ?? this.warning,
      onWarning: onWarning ?? this.onWarning,
      danger: danger ?? this.danger,
      onDanger: onDanger ?? this.onDanger,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      border: border ?? this.border,
      statusBar: statusBar ?? this.statusBar,
      systemNavBar: systemNavBar ?? this.systemNavBar,
    );
  }

  @override
  EnvoyColors lerp(EnvoyColors? other, double t) {
    if (other == null) return this;
    Color lerpColor(Color a, Color b) => Color.lerp(a, b, t)!;
    return EnvoyColors(
      lagoon900: lerpColor(lagoon900, other.lagoon900),
      lagoon700: lerpColor(lagoon700, other.lagoon700),
      lagoon500: lerpColor(lagoon500, other.lagoon500),
      lagoon300: lerpColor(lagoon300, other.lagoon300),
      lagoon100: lerpColor(lagoon100, other.lagoon100),
      neutral900: lerpColor(neutral900, other.neutral900),
      neutral700: lerpColor(neutral700, other.neutral700),
      neutral500: lerpColor(neutral500, other.neutral500),
      neutral300: lerpColor(neutral300, other.neutral300),
      neutral100: lerpColor(neutral100, other.neutral100),
      success900: lerpColor(success900, other.success900),
      success700: lerpColor(success700, other.success700),
      success500: lerpColor(success500, other.success500),
      success300: lerpColor(success300, other.success300),
      success100: lerpColor(success100, other.success100),
      warning900: lerpColor(warning900, other.warning900),
      warning700: lerpColor(warning700, other.warning700),
      warning500: lerpColor(warning500, other.warning500),
      warning300: lerpColor(warning300, other.warning300),
      warning100: lerpColor(warning100, other.warning100),
      danger900: lerpColor(danger900, other.danger900),
      danger700: lerpColor(danger700, other.danger700),
      danger500: lerpColor(danger500, other.danger500),
      danger300: lerpColor(danger300, other.danger300),
      danger100: lerpColor(danger100, other.danger100),
      surface: lerpColor(surface, other.surface),
      surfaceVariant: lerpColor(surfaceVariant, other.surfaceVariant),
      surfaceSecondary: lerpColor(surfaceSecondary, other.surfaceSecondary),
      onSurface: lerpColor(onSurface, other.onSurface),
      onSurfaceVariant: lerpColor(onSurfaceVariant, other.onSurfaceVariant),
      onSurfaceSecondary: lerpColor(
        onSurfaceSecondary,
        other.onSurfaceSecondary,
      ),
      primary: lerpColor(primary, other.primary),
      onPrimary: lerpColor(onPrimary, other.onPrimary),
      primaryContainer: lerpColor(primaryContainer, other.primaryContainer),
      onPrimaryContainer: lerpColor(
        onPrimaryContainer,
        other.onPrimaryContainer,
      ),
      outline: lerpColor(outline, other.outline),
      success: lerpColor(success, other.success),
      onSuccess: lerpColor(onSuccess, other.onSuccess),
      warning: lerpColor(warning, other.warning),
      onWarning: lerpColor(onWarning, other.onWarning),
      danger: lerpColor(danger, other.danger),
      onDanger: lerpColor(onDanger, other.onDanger),
      textPrimary: lerpColor(textPrimary, other.textPrimary),
      textSecondary: lerpColor(textSecondary, other.textSecondary),
      border: lerpColor(border, other.border),
      statusBar: lerpColor(statusBar, other.statusBar),
      systemNavBar: lerpColor(systemNavBar, other.systemNavBar),
    );
  }
}

/// Spacing, sizing, and icon tokens from `branding.md` (Spacing & Sizing).
abstract final class EnvoySpacing {
  static const double space1 = 4;
  static const double space2 = 8;
  static const double space3 = 12;
  static const double space4 = 16;
  static const double space5 = 24;
  static const double space6 = 32;
  static const double space8 = 48;

  static const double controlTouchMin = 44;
  static const double controlPrimary = 48;
  static const double iconSm = 20;
  static const double iconMd = 28;
  static const double iconLg = 36;
}

/// Fixed element sizes the Stitch screens declare (01/04 composition)
/// and the Stitch DS component sheets that have no spacing-scale entry
/// in `branding.md`: avatar discs, brandmark at header size, pill icons,
/// modal width, illustration frames at their declared asset sizes, and
/// the one-column content cap (`max-w-md` in Stitch).
abstract final class EnvoySizes {
  static const double avatar = 40;
  static const double avatarSm = 28;
  static const double sheetHandleWidth = 40;
  static const double signInIllustrationMaxWidth = 280;
  static const double emptyIllustrationMaxWidth = 180;
  static const double contentMaxWidth = 448;
  static const double modalMaxWidth = 384;
  static const double pillIcon = 14;

  /// Agent-activity motion panel geometry (Stitch Agent Activity
  /// Motion canvas 360x140; screen 03 working panel).
  static const double motionPanelMaxWidth = 320;
  static const double motionCanvasWidth = 360;
  static const double motionAspect = 140 / 360;
  static const double motionGlideRange = 0.04;
  static const double motionGrowthShare = 0.45;
  static const double motionTravelShare = 0.85;
  static const double motionNodeScale = 1.5;
  static const double motionHaloAlphaStart = 0.25;
  static const double motionHaloAlphaEnd = 0.55;
}

/// Radius tokens from `branding.md` (Spacing & Sizing).
abstract final class EnvoyRadii {
  static const double sm = 8;
  static const double md = 16;
  static const double lg = 24;
  static const double full = 999;
}

/// Focus ring from `branding.md` (Accessibility): a visible 2px
/// `lagoon-500` ring at 2px offset. The ring colour is the
/// [EnvoyColors.lagoon500] token; only its geometry lives here.
abstract final class EnvoyFocus {
  static const double ringWidth = 2;
  static const double ringOffset = 2;
}

/// Hairline borders and the shared opacity steps the Stitch DS
/// component sheets express as Tailwind `/60`, `/80`, `opacity-70`,
/// and `ring/40` modifiers. Keeping them here keeps call sites free of
/// raw values (apps/mobile/AGENTS.md token fidelity).
abstract final class EnvoyOpacity {
  static const double borderSubtle = 0.6;
  static const double borderStrong = 0.8;
  static const double disabled = 0.7;
  static const double focusRing = 0.4;
  static const double hover = 0.4;
}

abstract final class EnvoyStroke {
  static const double hairline = 1;
}

/// Material elevation steps paired with the `shadow-1`..`shadow-4`
/// tokens for widgets, like Material cards and bottom sheets, that take
/// an elevation number instead of a [BoxShadow] list.
abstract final class EnvoyElevation {
  static const double flat = 0;
  static const double card = 1;
  static const double floating = 2;
  static const double sheet = 3;
}

/// Motion tokens from the Stitch DS `designMd` (Motion &
/// Micro-interaction) and `branding.md` Motion Direction.
abstract final class EnvoyMotion {
  static const Duration stateChange = Duration(milliseconds: 100);
  static const Duration surfaceEnter = Duration(milliseconds: 250);
  static const Duration surfaceExit = Duration(milliseconds: 150);
  static const Duration routeMorph = Duration(milliseconds: 320);

  static const Curve surfaceCurve = Cubic(0.2, 0, 0, 1);
  static const Curve exitCurve = Cubic(0.3, 0, 1, 1);
}

/// One shadow step. [boxShadows] carries the outer shadow; the dark
/// inset hairline from `branding.md` has no BoxShadow equivalent, so
/// it is exposed as [insetColor]/[insetWidth] for borders.
@immutable
class EnvoyShadow {
  const EnvoyShadow({
    required this.boxShadows,
    required this.insetColor,
    required this.insetWidth,
  });

  final List<BoxShadow> boxShadows;
  final Color insetColor;
  final double insetWidth;
}

/// Shadow tokens `shadow-1`..`shadow-4` from `branding.md`
/// (Shadows & Elevation), per mode.
@immutable
class EnvoyShadows {
  const EnvoyShadows({
    required this.shadow1,
    required this.shadow2,
    required this.shadow3,
    required this.shadow4,
  });

  final EnvoyShadow shadow1;
  final EnvoyShadow shadow2;
  final EnvoyShadow shadow3;
  final EnvoyShadow shadow4;

  static const EnvoyShadows light = EnvoyShadows(
    shadow1: EnvoyShadow(
      boxShadows: [
        BoxShadow(
          color: Color(0x14083344),
          offset: Offset(0, 1),
          blurRadius: 2,
        ),
      ],
      insetColor: Color(0x00000000),
      insetWidth: 0,
    ),
    shadow2: EnvoyShadow(
      boxShadows: [
        BoxShadow(
          color: Color(0x1F083344),
          offset: Offset(0, 4),
          blurRadius: 16,
        ),
      ],
      insetColor: Color(0x00000000),
      insetWidth: 0,
    ),
    shadow3: EnvoyShadow(
      boxShadows: [
        BoxShadow(
          color: Color(0x29083344),
          offset: Offset(0, 12),
          blurRadius: 32,
        ),
      ],
      insetColor: Color(0x00000000),
      insetWidth: 0,
    ),
    shadow4: EnvoyShadow(
      boxShadows: [
        BoxShadow(
          color: Color(0x33083344),
          offset: Offset(0, 24),
          blurRadius: 64,
        ),
      ],
      insetColor: Color(0x00000000),
      insetWidth: 0,
    ),
  );

  static const EnvoyShadows dark = EnvoyShadows(
    shadow1: EnvoyShadow(
      boxShadows: [
        BoxShadow(
          color: Color(0x59000000),
          offset: Offset(0, 1),
          blurRadius: 2,
        ),
      ],
      insetColor: Color(0x0FFFFFFF),
      insetWidth: 1,
    ),
    shadow2: EnvoyShadow(
      boxShadows: [
        BoxShadow(
          color: Color(0x73000000),
          offset: Offset(0, 4),
          blurRadius: 16,
        ),
      ],
      insetColor: Color(0x14FFFFFF),
      insetWidth: 1,
    ),
    shadow3: EnvoyShadow(
      boxShadows: [
        BoxShadow(
          color: Color(0x8C000000),
          offset: Offset(0, 12),
          blurRadius: 32,
        ),
      ],
      insetColor: Color(0x1AFFFFFF),
      insetWidth: 1,
    ),
    shadow4: EnvoyShadow(
      boxShadows: [
        BoxShadow(
          color: Color(0xA6000000),
          offset: Offset(0, 24),
          blurRadius: 64,
        ),
      ],
      insetColor: Color(0x1FFFFFFF),
      insetWidth: 1,
    ),
  );
}

/// Type scale from `branding.md` (Typography). Display and headings
/// use Clash Display; body text uses Satoshi. Each falls back to the
/// platform system font, per the branding fallback column. Colour is
/// deliberately unset here: the theme applies `text-primary` /
/// `text-secondary` so a style never hardcodes a text colour.
abstract final class EnvoyTypography {
  static const String displayFamily = 'Clash Display';
  static const String bodyFamily = 'Satoshi';
  static const List<String> familiesFallback = ['system-ui', 'sans-serif'];

  static const TextStyle hero = TextStyle(
    fontFamily: displayFamily,
    fontFamilyFallback: familiesFallback,
    fontSize: 40,
    fontWeight: FontWeight.w700,
    height: 1.1,
  );
  static const TextStyle display = TextStyle(
    fontFamily: displayFamily,
    fontFamilyFallback: familiesFallback,
    fontSize: 32,
    fontWeight: FontWeight.w700,
    height: 1.15,
  );
  static const TextStyle title = TextStyle(
    fontFamily: displayFamily,
    fontFamilyFallback: familiesFallback,
    fontSize: 24,
    fontWeight: FontWeight.w600,
    height: 1.2,
  );
  static const TextStyle heading = TextStyle(
    fontFamily: displayFamily,
    fontFamilyFallback: familiesFallback,
    fontSize: 20,
    fontWeight: FontWeight.w600,
    height: 1.25,
  );
  static const TextStyle bodyLg = TextStyle(
    fontFamily: bodyFamily,
    fontFamilyFallback: familiesFallback,
    fontSize: 18,
    fontWeight: FontWeight.w400,
    height: 1.5,
  );
  static const TextStyle body = TextStyle(
    fontFamily: bodyFamily,
    fontFamilyFallback: familiesFallback,
    fontSize: 16,
    fontWeight: FontWeight.w400,
    height: 1.5,
  );
  static const TextStyle label = TextStyle(
    fontFamily: bodyFamily,
    fontFamilyFallback: familiesFallback,
    fontSize: 14,
    fontWeight: FontWeight.w600,
    height: 1.35,
  );
  static const TextStyle caption = TextStyle(
    fontFamily: bodyFamily,
    fontFamilyFallback: familiesFallback,
    fontSize: 13,
    fontWeight: FontWeight.w400,
    height: 1.4,
  );
}

/// Convenience accessors so screens read tokens, never raw values.
extension EnvoyContext on BuildContext {
  EnvoyColors get envoyColors =>
      Theme.of(this).extension<EnvoyColors>() ?? EnvoyColors.light;

  EnvoyShadows get envoyShadows => Theme.of(this).brightness == Brightness.dark
      ? EnvoyShadows.dark
      : EnvoyShadows.light;
}
