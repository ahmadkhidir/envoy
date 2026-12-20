// Shared shell composition for the Phase 0 route shells: one-column
// token-based layout on the mobile target (branding.md Responsive &
// Device Targets), a focus card for the screen's Visual Focus, and
// destination links following the navigation map in screens.md.
// All values come from lib/theme/ tokens (NFR-027).

import 'package:flutter/material.dart';

import '../theme/envoy_tokens.dart';

/// Scaffold with token padding and a single scrolling column, so the
/// narrowest target never overflows and the focus owns the first view.
class ShellScaffold extends StatelessWidget {
  const ShellScaffold({super.key, required this.title, required this.body});

  final String title;
  final Widget body;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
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
      onPressed: () => Navigator.of(context).pushNamed(route),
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
      onTap: () => Navigator.of(context).pushNamed(route),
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
