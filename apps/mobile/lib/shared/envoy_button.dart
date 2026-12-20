// Stitch DS Button component (components/button.html): primary,
// secondary, tertiary, destructive, with-icon, icon-only, and disabled
// states. Filled and destructive controls are 48px minimum height;
// tertiary is 44px. All styling comes from lib/theme/ tokens (NFR-027).

import 'package:flutter/material.dart';

import '../theme/envoy_tokens.dart';

enum EnvoyButtonVariant { primary, secondary, tertiary, destructive }

class EnvoyButton extends StatelessWidget {
  const EnvoyButton({
    super.key,
    required this.label,
    this.onPressed,
    this.variant = EnvoyButtonVariant.primary,
    this.icon,
    this.trailingIcon,
    this.loading = false,
    this.expand = false,
    this.semanticLabel,
  });

  final String label;
  final VoidCallback? onPressed;
  final EnvoyButtonVariant variant;
  final IconData? icon;

  /// Trailing icon after the label (Stitch screen 01 primary arrow).
  final IconData? trailingIcon;

  /// Shows a progress indicator in the leading slot while working.
  final bool loading;

  /// Stretch to the available width (card footer actions, sheets).
  final bool expand;
  final String? semanticLabel;

  bool get _enabled => onPressed != null;

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    final shadows = context.envoyShadows;
    final radius = BorderRadius.circular(EnvoyRadii.md);
    final disabledBg = colors.neutral300.withValues(
      alpha: EnvoyOpacity.disabled,
    );
    final disabledFg = colors.neutral700.withValues(
      alpha: EnvoyOpacity.disabled,
    );

    final Color background;
    final Color foreground;
    final Color? border;
    final double minHeight;
    final EdgeInsets padding;
    final bool raised;

    switch (variant) {
      case EnvoyButtonVariant.primary:
        background = _enabled ? colors.primary : disabledBg;
        foreground = _enabled ? colors.onPrimary : disabledFg;
        border = null;
        minHeight = EnvoySpacing.controlPrimary;
        padding = const EdgeInsets.symmetric(
          horizontal: EnvoySpacing.space5,
          vertical: EnvoySpacing.space3,
        );
        raised = _enabled;
      case EnvoyButtonVariant.secondary:
        background = _enabled
            ? colors.surfaceVariant
            : colors.surfaceVariant.withValues(alpha: EnvoyOpacity.disabled);
        foreground = _enabled ? colors.onSurface : colors.neutral500;
        border = colors.outline.withValues(
          alpha: _enabled ? 1 : EnvoyOpacity.disabled,
        );
        minHeight = EnvoySpacing.controlPrimary;
        padding = const EdgeInsets.symmetric(
          horizontal: EnvoySpacing.space5,
          vertical: EnvoySpacing.space3,
        );
        raised = false;
      case EnvoyButtonVariant.tertiary:
        background = EnvoyColors.transparent;
        foreground = _enabled ? colors.primary : colors.neutral500;
        border = null;
        minHeight = EnvoySpacing.controlTouchMin;
        padding = const EdgeInsets.symmetric(
          horizontal: EnvoySpacing.space4,
          vertical: EnvoySpacing.space2,
        );
        raised = false;
      case EnvoyButtonVariant.destructive:
        background = _enabled ? colors.danger : disabledBg;
        foreground = _enabled ? colors.onDanger : disabledFg;
        border = null;
        minHeight = EnvoySpacing.controlPrimary;
        padding = const EdgeInsets.symmetric(
          horizontal: EnvoySpacing.space5,
          vertical: EnvoySpacing.space3,
        );
        raised = _enabled;
    }

    final child = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (loading) ...[
          SizedBox(
            width: EnvoySpacing.iconSm,
            height: EnvoySpacing.iconSm,
            child: CircularProgressIndicator(
              strokeWidth: EnvoyFocus.ringWidth,
              color: foreground,
            ),
          ),
          const SizedBox(width: EnvoySpacing.space2),
        ] else if (icon != null) ...[
          Icon(icon, size: EnvoySpacing.iconSm, color: foreground),
          const SizedBox(width: EnvoySpacing.space2),
        ],
        Flexible(
          child: Text(
            label,
            style: EnvoyTypography.label.copyWith(color: foreground),
            softWrap: false,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (trailingIcon != null && !loading) ...[
          const SizedBox(width: EnvoySpacing.space2),
          Icon(trailingIcon, size: EnvoySpacing.iconSm, color: foreground),
        ],
      ],
    );

    final style = ButtonStyle(
      backgroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) return background;
        if (variant == EnvoyButtonVariant.secondary &&
            (states.contains(WidgetState.pressed) ||
                states.contains(WidgetState.hovered))) {
          return colors.primaryContainer;
        }
        if (variant == EnvoyButtonVariant.tertiary &&
            (states.contains(WidgetState.pressed) ||
                states.contains(WidgetState.hovered))) {
          return colors.primaryContainer.withValues(
            alpha: EnvoyOpacity.borderSubtle,
          );
        }
        return background;
      }),
      foregroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) return foreground;
        if (variant == EnvoyButtonVariant.secondary &&
            (states.contains(WidgetState.pressed) ||
                states.contains(WidgetState.hovered))) {
          return colors.onPrimaryContainer;
        }
        return foreground;
      }),
      overlayColor: WidgetStatePropertyAll(
        foreground.withValues(alpha: EnvoyOpacity.hover),
      ),
      side: WidgetStatePropertyAll(
        border == null
            ? BorderSide.none
            : BorderSide(color: border, width: EnvoyStroke.hairline),
      ),
      minimumSize: WidgetStatePropertyAll(
        Size(EnvoySpacing.controlTouchMin, minHeight),
      ),
      padding: WidgetStatePropertyAll(padding),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: radius),
      ),
      textStyle: WidgetStatePropertyAll(
        EnvoyTypography.label.copyWith(color: foreground),
      ),
      shadowColor: WidgetStatePropertyAll(
        shadows.shadow1.boxShadows.first.color,
      ),
      elevation: WidgetStatePropertyAll(
        raised ? EnvoyElevation.card : EnvoyElevation.flat,
      ),
      animationDuration: EnvoyMotion.stateChange,
    );

    Widget button;
    switch (variant) {
      case EnvoyButtonVariant.primary:
      case EnvoyButtonVariant.destructive:
        button = FilledButton(onPressed: onPressed, style: style, child: child);
      case EnvoyButtonVariant.secondary:
        button = OutlinedButton(
          onPressed: onPressed,
          style: style,
          child: child,
        );
      case EnvoyButtonVariant.tertiary:
        button = TextButton(onPressed: onPressed, style: style, child: child);
    }

    if (expand) {
      button = SizedBox(width: double.infinity, child: button);
    }
    return Semantics(
      button: true,
      enabled: _enabled,
      label: semanticLabel,
      child: button,
    );
  }
}

/// Stitch DS button-icon: 44x44 circular surface-variant control with an
/// outline border, used for sheet/dialog close actions.
class EnvoyIconButton extends StatelessWidget {
  const EnvoyIconButton({
    super.key,
    required this.icon,
    required this.semanticLabel,
    this.onPressed,
  });

  final IconData icon;
  final String semanticLabel;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    return IconButton(
      onPressed: onPressed,
      tooltip: semanticLabel,
      icon: Icon(icon, size: EnvoySpacing.iconSm),
      style: ButtonStyle(
        backgroundColor: WidgetStatePropertyAll(colors.surfaceVariant),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return colors.neutral500;
          return colors.onSurfaceVariant;
        }),
        side: WidgetStatePropertyAll(
          BorderSide(color: colors.outline, width: EnvoyStroke.hairline),
        ),
        shape: const WidgetStatePropertyAll(CircleBorder()),
        minimumSize: const WidgetStatePropertyAll(
          Size(EnvoySpacing.controlTouchMin, EnvoySpacing.controlTouchMin),
        ),
        fixedSize: const WidgetStatePropertyAll(
          Size(EnvoySpacing.controlTouchMin, EnvoySpacing.controlTouchMin),
        ),
        padding: const WidgetStatePropertyAll(EdgeInsets.zero),
        animationDuration: EnvoyMotion.stateChange,
      ),
    );
  }
}
