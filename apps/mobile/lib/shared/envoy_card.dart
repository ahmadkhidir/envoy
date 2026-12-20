// Stitch DS Card component (project 2559229289860396007,
// components/card.html): elevated, interactive, and action variants.
// Elevated: surface-variant fill, outline/60 border, radius 16,
// shadow-sm. Interactive: surface-variant fill (primary-container when
// highlighted), outline/80 border, radius 16, shadow-sm. Action:
// surface-variant fill, outline border, radius 16, shadow-sm.
// All values come from lib/theme/ tokens (NFR-027).

import 'package:flutter/material.dart';

import '../theme/envoy_tokens.dart';

enum EnvoyCardVariant { elevated, interactive, action }

class EnvoyCard extends StatefulWidget {
  const EnvoyCard({
    super.key,
    required this.child,
    this.variant = EnvoyCardVariant.elevated,
    this.padding,
    this.onTap,
    this.highlighted = false,
    this.borderColor,
    this.borderOpacity,
    this.semanticLabel,
  });

  final Widget child;
  final EnvoyCardVariant variant;
  final EdgeInsetsGeometry? padding;
  final VoidCallback? onTap;

  /// Overrides the variant's border colour for screens whose Stitch
  /// composition declares a specific accent (for example the
  /// lagoon-500/60 action-card border on screen 04).
  final Color? borderColor;
  final double? borderOpacity;

  /// Interactive cards can use the selected state from the DS sheet
  /// (primary-container fill, lagoon-300 border).
  final bool highlighted;
  final String? semanticLabel;

  @override
  State<EnvoyCard> createState() => _EnvoyCardState();
}

class _EnvoyCardState extends State<EnvoyCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    final shadows = context.envoyShadows;
    final radius = BorderRadius.circular(EnvoyRadii.md);

    final interactive = widget.variant == EnvoyCardVariant.interactive;
    final Color background = interactive && widget.highlighted
        ? colors.primaryContainer
        : colors.surfaceVariant;

    final Color borderColor;
    if (widget.borderColor != null) {
      borderColor = widget.borderOpacity == null
          ? widget.borderColor!
          : widget.borderColor!.withValues(alpha: widget.borderOpacity!);
    } else if (interactive) {
      if (_hovered) {
        borderColor = colors.lagoon500;
      } else if (widget.highlighted) {
        borderColor = colors.lagoon300;
      } else {
        borderColor = colors.outline.withValues(
          alpha: EnvoyOpacity.borderStrong,
        );
      }
    } else if (widget.variant == EnvoyCardVariant.action) {
      borderColor = colors.outline;
    } else {
      borderColor = colors.outline.withValues(alpha: EnvoyOpacity.borderSubtle);
    }

    final shadow = interactive && _hovered
        ? shadows.shadow2.boxShadows
        : shadows.shadow1.boxShadows;

    Widget content = Padding(
      padding: widget.padding ?? const EdgeInsets.all(EnvoySpacing.space4),
      child: widget.child,
    );
    if (widget.onTap != null) {
      content = InkWell(
        onTap: widget.onTap,
        borderRadius: radius,
        child: content,
      );
    }

    Widget card = DecoratedBox(
      decoration: BoxDecoration(borderRadius: radius, boxShadow: shadow),
      child: Material(
        color: background,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: borderColor, width: EnvoyStroke.hairline),
        ),
        child: content,
      ),
    );

    if (interactive) {
      card = MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: card,
      );
    }

    return Semantics(
      button: widget.onTap != null,
      label: widget.semanticLabel,
      child: card,
    );
  }
}
