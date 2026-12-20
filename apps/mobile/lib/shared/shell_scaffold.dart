// Shared shell composition for the Phase 0 route shells: one-column
// token-based layout on the mobile target (branding.md Responsive &
// Device Targets), a focus card for the screen's Visual Focus, and
// destination links following the navigation map in screens.md.
// All values come from lib/theme/ tokens (NFR-027).

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../l10n/app_strings.dart';
import '../theme/envoy_tokens.dart';

/// Scaffold with token padding and a single scrolling column, so the
/// narrowest target never overflows and the focus owns the first view.
class ShellScaffold extends StatelessWidget {
  const ShellScaffold({
    super.key,
    required this.title,
    required this.body,
    this.titleWidget,
  });

  final String title;
  final Widget body;

  /// Optional brandmark-led AppBar title (Stitch 04 header); falls
  /// back to [title] as plain text.
  final Widget? titleWidget;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: titleWidget ?? Text(title)),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(EnvoySpacing.space4),
          child: body,
        ),
      ),
    );
  }
}

/// Screen heading and optional lead copy in the display/body-lg
/// type roles. Screens whose focus card already carries the lead
/// copy pass only a heading, so no text repeats on one screen.
class ScreenIntro extends StatelessWidget {
  const ScreenIntro({super.key, required this.heading, this.body});

  final String heading;
  final String? body;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(heading, style: textTheme.headlineLarge),
        if (body != null) ...[
          const SizedBox(height: EnvoySpacing.space3),
          Text(body!, style: textTheme.bodyLarge),
        ],
      ],
    );
  }
}

/// The screen's Visual Focus region as a resting card: tinted surface
/// (`surface-secondary`), `radius-md`, and `shadow-1` from the tokens.
class FocusCard extends StatelessWidget {
  const FocusCard({
    super.key,
    required this.heading,
    required this.body,
    this.action,
  });

  final String heading;
  final String body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    final shadows = context.envoyShadows;
    final textTheme = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceSecondary,
        borderRadius: BorderRadius.circular(EnvoyRadii.md),
        border: Border.all(color: colors.border),
        boxShadow: shadows.shadow1.boxShadows,
      ),
      child: Padding(
        padding: const EdgeInsets.all(EnvoySpacing.space4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(heading, style: textTheme.headlineSmall),
            const SizedBox(height: EnvoySpacing.space2),
            Text(body, style: textTheme.bodyMedium),
            if (action != null) ...[
              const SizedBox(height: EnvoySpacing.space4),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}

/// Primary navigation action (filled, `control-primary` height).
class PrimaryDestinationButton extends StatelessWidget {
  const PrimaryDestinationButton({
    super.key,
    required this.label,
    required this.route,
  });

  final String label;
  final String route;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      onPressed: () => context.push(route),
      child: Text(label),
    );
  }
}

/// One exit-point link in a destination list: a full-width row of at
/// least `control-touch-min` height with a leading label and a
/// chevron that carries meaning beyond colour (NFR-027).
class DestinationLink extends StatelessWidget {
  const DestinationLink({super.key, required this.label, required this.route});

  final String label;
  final String route;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(
        horizontal: EnvoySpacing.space4,
        vertical: EnvoySpacing.space1,
      ),
      title: Text(label),
      trailing: const Icon(Icons.chevron_right, size: EnvoySpacing.iconSm),
      onTap: () => context.push(route),
    );
  }
}

/// A bordered destination list following the navigation map in
/// `docs/Envoy/screens.md`. Links are real routes; nothing here is
/// a dead control.
class DestinationList extends StatelessWidget {
  const DestinationList({super.key, required this.links});

  final List<({String label, String route})> links;

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    return Material(
      color: colors.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(EnvoyRadii.md),
        side: BorderSide(color: colors.border),
      ),
      child: Column(
        children: [
          for (var i = 0; i < links.length; i++) ...[
            if (i > 0) const Divider(height: EnvoySpacing.space1),
            DestinationLink(label: links[i].label, route: links[i].route),
          ],
        ],
      ),
    );
  }
}

/// Vertical token spacing between shell sections.
const SizedBox shellSectionGap = SizedBox(height: EnvoySpacing.space5);

/// Resting card surface shared by screens 01 and 04: tinted surface
/// (`surface-secondary`), `radius-md`, border, and `shadow-1`.
class EnvoyCard extends StatelessWidget {
  const EnvoyCard({super.key, required this.child, this.padding});

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    final shadows = context.envoyShadows;
    // Material surface (not a coloured DecoratedBox) so ListTiles
    // inside — radio/checkbox groups — paint their ink correctly;
    // the shadow-1 token rides on the outer decoration.
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(EnvoyRadii.md),
        boxShadow: shadows.shadow1.boxShadows,
      ),
      child: Material(
        color: colors.surfaceSecondary,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(EnvoyRadii.md),
          side: BorderSide(color: colors.border),
        ),
        child: Padding(
          padding: padding ?? const EdgeInsets.all(EnvoySpacing.space4),
          child: child,
        ),
      ),
    );
  }
}

/// Envoy brandmark from `.assets/brand` (copied/rasterized into
/// `assets/brand/`, never redrawn): the light master in light mode,
/// the ledger dark variant in dark mode.
class Brandmark extends StatelessWidget {
  const Brandmark({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Image.asset(
      dark
          ? 'assets/brand/brandmark_dark.png'
          : 'assets/brand/brandmark_light.png',
      width: size,
      height: size,
      semanticLabel: 'Envoy brandmark',
    );
  }
}

/// A declared illustration copied from `.assets/` (rasterized at
/// 3x); [lightAsset]/[darkAsset] pick by brightness so both variants
/// render correctly, with screen-reader text from [semanticLabel].
class EnvoyAssetImage extends StatelessWidget {
  const EnvoyAssetImage({
    super.key,
    required this.lightAsset,
    required this.darkAsset,
    required this.semanticLabel,
    required this.maxWidth,
  });

  final String lightAsset;
  final String darkAsset;
  final String semanticLabel;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Image.asset(
        dark ? darkAsset : lightAsset,
        fit: BoxFit.contain,
        semanticLabel: semanticLabel,
      ),
    );
  }
}

/// Small status pill: icon-plus-text so state never rides on colour
/// alone (NFR-027, `branding.md` Accessibility).
class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.label,
    required this.icon,
    required this.background,
    required this.foreground,
  });

  final String label;
  final IconData icon;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final labelStyle = textTheme.labelSmall?.copyWith(color: foreground);
    // Ellipsize the label instead of overflowing when a narrow
    // target bounds the pill; in unbounded rows the label keeps its
    // natural width. Loose fit keeps the pill content-sized.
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
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: EnvoySpacing.space2,
              vertical: EnvoySpacing.space1,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: EnvoySpacing.iconSm, color: foreground),
                const SizedBox(width: EnvoySpacing.space1),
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

/// Kinds of inline feedback region (screens 01/04 state rows).
enum InlineFeedbackKind { error, warning, success, info }

/// Inline feedback inside the region that owns the failure: tinted
/// card with a leading icon, message, and optional retry action.
/// Always a live region so screen readers announce outcomes
/// (NFR-027).
class InlineFeedback extends StatelessWidget {
  const InlineFeedback({
    super.key,
    required this.kind,
    required this.message,
    this.onRetry,
  });

  final InlineFeedbackKind kind;
  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    final textTheme = Theme.of(context).textTheme;
    final (Color bg, Color fg, IconData icon) = switch (kind) {
      InlineFeedbackKind.error => (
        colors.danger100,
        colors.danger900,
        Icons.error_outline,
      ),
      InlineFeedbackKind.warning => (
        colors.warning100,
        colors.warning900,
        Icons.cloud_off_outlined,
      ),
      InlineFeedbackKind.success => (
        colors.success100,
        colors.success900,
        Icons.check_circle_outline,
      ),
      InlineFeedbackKind.info => (
        colors.lagoon100,
        colors.lagoon900,
        Icons.info_outline,
      ),
    };
    return Semantics(
      liveRegion: true,
      container: true,
      label: message,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(EnvoyRadii.sm),
          border: Border.all(color: fg),
        ),
        child: Padding(
          padding: const EdgeInsets.all(EnvoySpacing.space3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: EnvoySpacing.iconSm, color: fg),
              const SizedBox(width: EnvoySpacing.space2),
              Expanded(
                child: Text(
                  message,
                  style: textTheme.bodySmall?.copyWith(color: fg),
                ),
              ),
              if (onRetry != null)
                TextButton(
                  onPressed: onRetry,
                  child: const Text(AppStrings.retryAction),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
