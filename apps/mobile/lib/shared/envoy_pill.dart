// Stitch DS Button component (components/button.html): primary,
// secondary, tertiary, destructive, with-icon, icon-only, and disabled
// states; plus the Stitch DS pill/chip pattern (rounded-full,
// primary-container / success-100 / surface tints).

import 'package:flutter/material.dart';

import '../theme/envoy_tokens.dart';

enum EnvoyPillTone {
  primary,
  primarySolid,
  success,
  warning,
  danger,
  neutral,
  warningOnSurface,
}

class EnvoyPill extends StatelessWidget {
  const EnvoyPill({
    super.key,
    required this.label,
    this.tone = EnvoyPillTone.primary,
    this.icon,
  });

  final String label;
  final EnvoyPillTone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    final (Color background, Color foreground, Color? border) = switch (tone) {
      EnvoyPillTone.primary => (
        colors.primaryContainer,
        colors.onPrimaryContainer,
        null,
      ),
      EnvoyPillTone.primarySolid => (colors.primary, colors.onPrimary, null),
      EnvoyPillTone.success => (colors.success100, colors.success900, null),
      EnvoyPillTone.warning => (colors.warning100, colors.warning900, null),
      EnvoyPillTone.danger => (colors.danger100, colors.danger900, null),
      EnvoyPillTone.neutral => (
        colors.surface,
        colors.onSurfaceVariant,
        colors.outline.withValues(alpha: EnvoyOpacity.borderSubtle),
      ),
      EnvoyPillTone.warningOnSurface => (
        colors.surface,
        colors.warning900,
        null,
      ),
    };

    final labelStyle = EnvoyTypography.caption.copyWith(color: foreground);

    return LayoutBuilder(
      builder: (context, constraints) {
        final text = Text(
          label,
          style: labelStyle,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
        );
        return DecoratedBox(
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(EnvoyRadii.full),
            border: border == null
                ? null
                : Border.all(color: border, width: EnvoyStroke.hairline),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: EnvoySpacing.space2,
              vertical: EnvoySpacing.space1,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: EnvoySizes.pillIcon, color: foreground),
                  const SizedBox(width: EnvoySpacing.space1),
                ],
                if (constraints.hasBoundedWidth)
                  Flexible(fit: FlexFit.loose, child: text)
                else
                  text,
              ],
            ),
          ),
        );
      },
    );
  }
}
