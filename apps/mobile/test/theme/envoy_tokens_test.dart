// Token fidelity audit for issue #5: every value below is copied
// from docs/Envoy/branding.md (Color Palette, Typography, Spacing
// & Sizing, Shadows & Elevation). If a token drifts from branding,
// this test fails.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/theme/envoy_tokens.dart';

String hex(Color color) =>
    '#${color.toARGB32().toRadixString(16).padLeft(8, '0').toUpperCase()}';

void main() {
  group('colour tokens match branding.md', () {
    // [field, light, dark] for every family/shade in the palette.
    final expected = <(Color Function(EnvoyColors), String, String)>[
      ((c) => c.lagoon900, '#FF083344', '#FFA5F3FC'),
      ((c) => c.lagoon700, '#FF0E7490', '#FF22D3EE'),
      ((c) => c.lagoon500, '#FF0891B2', '#FF06B6D4'),
      ((c) => c.lagoon300, '#FF67E8F9', '#FF155E75'),
      ((c) => c.lagoon100, '#FFCFFAFE', '#FF083344'),
      ((c) => c.neutral900, '#FF14201F', '#FFDDE7E4'),
      ((c) => c.neutral700, '#FF3F4A48', '#FFA8B8B3'),
      ((c) => c.neutral500, '#FF68766F', '#FF8FA39B'),
      ((c) => c.neutral300, '#FFB9C4BF', '#FF2C3A37'),
      ((c) => c.neutral100, '#FFEEF3F1', '#FF12201E'),
      ((c) => c.success900, '#FF064E3B', '#FFA7F3D0'),
      ((c) => c.success700, '#FF047857', '#FF34D399'),
      ((c) => c.success500, '#FF059669', '#FF10B981'),
      ((c) => c.success300, '#FF6EE7B7', '#FF065F46'),
      ((c) => c.success100, '#FFD1FAE5', '#FF022C22'),
      ((c) => c.warning900, '#FF78350F', '#FFFDE68A'),
      ((c) => c.warning700, '#FFB45309', '#FFFBBF24'),
      ((c) => c.warning500, '#FFD97706', '#FFF59E0B'),
      ((c) => c.warning300, '#FFFCD34D', '#FF92400E'),
      ((c) => c.warning100, '#FFFEF3C7', '#FF451A03'),
      ((c) => c.danger900, '#FF7F1D1D', '#FFFECACA'),
      ((c) => c.danger700, '#FFB91C1C', '#FFF87171'),
      ((c) => c.danger500, '#FFDC2626', '#FFEF4444'),
      ((c) => c.danger300, '#FFFCA5A5', '#FF991B1B'),
      ((c) => c.danger100, '#FFFEE2E2', '#FF450A0A'),
    ];

    test('all 25 shades in both modes', () {
      for (final (pick, light, dark) in expected) {
        expect(hex(pick(EnvoyColors.light)), light);
        expect(hex(pick(EnvoyColors.dark)), dark);
      }
    });

    test('structural roles resolve to their mapped shades', () {
      expect(EnvoyColors.light.surface, EnvoyColors.light.neutral100);
      expect(EnvoyColors.dark.surface, EnvoyColors.dark.neutral100);
      expect(EnvoyColors.light.surfaceSecondary, EnvoyColors.light.lagoon100);
      expect(EnvoyColors.dark.surfaceSecondary, EnvoyColors.dark.lagoon100);
      expect(EnvoyColors.light.textPrimary, EnvoyColors.light.neutral900);
      expect(EnvoyColors.dark.textPrimary, EnvoyColors.dark.neutral900);
      expect(EnvoyColors.light.textSecondary, EnvoyColors.light.neutral700);
      expect(EnvoyColors.dark.textSecondary, EnvoyColors.dark.neutral700);
      expect(EnvoyColors.light.border, EnvoyColors.light.neutral300);
      expect(EnvoyColors.dark.border, EnvoyColors.dark.neutral300);
      expect(EnvoyColors.light.statusBar, EnvoyColors.light.neutral100);
      expect(EnvoyColors.dark.systemNavBar, EnvoyColors.dark.neutral100);
    });

    test('Stitch DS role tokens match branding.md in both modes', () {
      final expected = <(Color Function(EnvoyColors), String, String)>[
        ((c) => c.surface, '#FFEEF3F1', '#FF12201E'),
        ((c) => c.surfaceVariant, '#FFEEF3F1', '#FF12201E'),
        ((c) => c.surfaceSecondary, '#FFCFFAFE', '#FF083344'),
        ((c) => c.onSurface, '#FF14201F', '#FFDDE7E4'),
        ((c) => c.onSurfaceVariant, '#FF3F4A48', '#FFA8B8B3'),
        ((c) => c.onSurfaceSecondary, '#FF083344', '#FFA5F3FC'),
        ((c) => c.primary, '#FF0E7490', '#FF22D3EE'),
        ((c) => c.onPrimary, '#FFCFFAFE', '#FF083344'),
        ((c) => c.primaryContainer, '#FFCFFAFE', '#FF155E75'),
        ((c) => c.onPrimaryContainer, '#FF083344', '#FFA5F3FC'),
        ((c) => c.outline, '#FFB9C4BF', '#FF2C3A37'),
        ((c) => c.success, '#FF047857', '#FF34D399'),
        ((c) => c.onSuccess, '#FFD1FAE5', '#FF022C22'),
        ((c) => c.warning, '#FFB45309', '#FFFBBF24'),
        ((c) => c.onWarning, '#FFFEF3C7', '#FF451A03'),
        ((c) => c.danger, '#FFB91C1C', '#FFF87171'),
        ((c) => c.onDanger, '#FFFEE2E2', '#FF450A0A'),
      ];
      for (final (pick, light, dark) in expected) {
        expect(hex(pick(EnvoyColors.light)), light);
        expect(hex(pick(EnvoyColors.dark)), dark);
      }
      expect(EnvoyColors.light.textPrimary, EnvoyColors.light.onSurface);
      expect(EnvoyColors.dark.textPrimary, EnvoyColors.dark.onSurface);
      expect(
        EnvoyColors.light.textSecondary,
        EnvoyColors.light.onSurfaceVariant,
      );
      expect(EnvoyColors.dark.textSecondary, EnvoyColors.dark.onSurfaceVariant);
      expect(EnvoyColors.light.border, EnvoyColors.light.outline);
      expect(EnvoyColors.dark.border, EnvoyColors.dark.outline);
    });

    test('every Stitch DS role resolves to its branding palette token', () {
      // Light and dark columns of the same branding token.
      for (final colors in [EnvoyColors.light, EnvoyColors.dark]) {
        expect(colors.surface, colors.neutral100);
        expect(colors.surfaceVariant, colors.neutral100);
        expect(colors.surfaceSecondary, colors.lagoon100);
        expect(colors.onSurface, colors.neutral900);
        expect(colors.onSurfaceVariant, colors.neutral700);
        expect(colors.onSurfaceSecondary, colors.lagoon900);
        expect(colors.primary, colors.lagoon700);
        expect(colors.onPrimary, colors.lagoon100);
        expect(colors.onPrimaryContainer, colors.lagoon900);
        expect(colors.outline, colors.neutral300);
        expect(colors.success, colors.success700);
        expect(colors.onSuccess, colors.success100);
        expect(colors.warning, colors.warning700);
        expect(colors.onWarning, colors.warning100);
        expect(colors.danger, colors.danger700);
        expect(colors.onDanger, colors.danger100);
      }
      expect(EnvoyColors.light.primaryContainer, EnvoyColors.light.lagoon100);
      expect(EnvoyColors.dark.primaryContainer, EnvoyColors.dark.lagoon300);
    });
  });

  group('spacing, sizing, radii match branding.md', () {
    test('spacing scale', () {
      expect(EnvoySpacing.space1, 4);
      expect(EnvoySpacing.space2, 8);
      expect(EnvoySpacing.space3, 12);
      expect(EnvoySpacing.space4, 16);
      expect(EnvoySpacing.space5, 24);
      expect(EnvoySpacing.space6, 32);
      expect(EnvoySpacing.space8, 48);
    });

    test('control and icon sizing', () {
      expect(EnvoySpacing.controlTouchMin, 44);
      expect(EnvoySpacing.controlPrimary, 48);
      expect(EnvoySpacing.iconSm, 20);
      expect(EnvoySpacing.iconMd, 28);
      expect(EnvoySpacing.iconLg, 36);
    });

    test('radii', () {
      expect(EnvoyRadii.sm, 8);
      expect(EnvoyRadii.md, 16);
      expect(EnvoyRadii.lg, 24);
      expect(EnvoyRadii.full, 999);
    });

    test('focus ring geometry (2px lagoon-500 at 2px offset)', () {
      expect(EnvoyFocus.ringWidth, 2);
      expect(EnvoyFocus.ringOffset, 2);
      expect(EnvoyColors.light.lagoon500, const Color(0xFF0891B2));
      expect(EnvoyColors.dark.lagoon500, const Color(0xFF06B6D4));
    });
  });

  group('type scale matches branding.md', () {
    void check(
      TextStyle style, {
      required String family,
      required double size,
      required FontWeight weight,
      required double height,
    }) {
      expect(style.fontFamily, family);
      expect(style.fontSize, size);
      expect(style.fontWeight, weight);
      expect(style.height, height);
    }

    test('all eight roles with families, sizes, weights, line heights', () {
      check(
        EnvoyTypography.hero,
        family: 'Clash Display',
        size: 40,
        weight: FontWeight.w700,
        height: 1.1,
      );
      check(
        EnvoyTypography.display,
        family: 'Clash Display',
        size: 32,
        weight: FontWeight.w700,
        height: 1.15,
      );
      check(
        EnvoyTypography.title,
        family: 'Clash Display',
        size: 24,
        weight: FontWeight.w600,
        height: 1.2,
      );
      check(
        EnvoyTypography.heading,
        family: 'Clash Display',
        size: 20,
        weight: FontWeight.w600,
        height: 1.25,
      );
      check(
        EnvoyTypography.bodyLg,
        family: 'Satoshi',
        size: 18,
        weight: FontWeight.w400,
        height: 1.5,
      );
      check(
        EnvoyTypography.body,
        family: 'Satoshi',
        size: 16,
        weight: FontWeight.w400,
        height: 1.5,
      );
      check(
        EnvoyTypography.label,
        family: 'Satoshi',
        size: 14,
        weight: FontWeight.w600,
        height: 1.35,
      );
      check(
        EnvoyTypography.caption,
        family: 'Satoshi',
        size: 13,
        weight: FontWeight.w400,
        height: 1.4,
      );
    });
  });

  group('shadows match branding.md', () {
    void checkShadow(
      EnvoyShadow shadow, {
      required Color color,
      required double dy,
      required double blur,
    }) {
      final box = shadow.boxShadows.single;
      expect(box.color, color);
      expect(box.offset, Offset(0, dy));
      expect(box.blurRadius, blur);
    }

    test('light shadows use lagoon-900 at the declared opacities', () {
      checkShadow(
        EnvoyShadows.light.shadow1,
        color: const Color(0x14083344),
        dy: 1,
        blur: 2,
      );
      checkShadow(
        EnvoyShadows.light.shadow2,
        color: const Color(0x1F083344),
        dy: 4,
        blur: 16,
      );
      checkShadow(
        EnvoyShadows.light.shadow3,
        color: const Color(0x29083344),
        dy: 12,
        blur: 32,
      );
      checkShadow(
        EnvoyShadows.light.shadow4,
        color: const Color(0x33083344),
        dy: 24,
        blur: 64,
      );
    });

    test('dark shadows use black and the declared inset hairlines', () {
      checkShadow(
        EnvoyShadows.dark.shadow1,
        color: const Color(0x59000000),
        dy: 1,
        blur: 2,
      );
      expect(EnvoyShadows.dark.shadow1.insetColor, const Color(0x0FFFFFFF));
      expect(EnvoyShadows.dark.shadow1.insetWidth, 1);
      checkShadow(
        EnvoyShadows.dark.shadow2,
        color: const Color(0x73000000),
        dy: 4,
        blur: 16,
      );
      expect(EnvoyShadows.dark.shadow2.insetColor, const Color(0x14FFFFFF));
      checkShadow(
        EnvoyShadows.dark.shadow3,
        color: const Color(0x8C000000),
        dy: 12,
        blur: 32,
      );
      expect(EnvoyShadows.dark.shadow3.insetColor, const Color(0x1AFFFFFF));
      checkShadow(
        EnvoyShadows.dark.shadow4,
        color: const Color(0xA6000000),
        dy: 24,
        blur: 64,
      );
      expect(EnvoyShadows.dark.shadow4.insetColor, const Color(0x1FFFFFFF));
    });
  });
}
