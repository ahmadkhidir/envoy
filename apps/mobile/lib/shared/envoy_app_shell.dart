// Shared app shell translated from the Stitch screens' Shared App Shell
// markup (project 2559229289860396007, screens 02-09): sticky header
// with brandmark 28px and title 24/600, outline/60 bottom border;
// scrolling body; fixed 5-tab bottom navigation (Sessions, Friends,
// Approvals, Log, Controls) on surface-variant with outline/80 top
// border and an active primary-container rounded-sm pill; optional
// pill FAB with shadow-2 (the Stitch shadow-lg floating layer).
// All values come from lib/theme/ tokens (NFR-027).

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../routing/app_routes.dart';
import '../theme/envoy_tokens.dart';
import 'envoy_brandmark.dart';

enum EnvoyShellTab {
  sessions('Sessions', Icons.chat_bubble_outline, AppRoutes.sessions),
  friends('Friends', Icons.people_outline, AppRoutes.friends),
  approvals('Approvals', Icons.verified_user_outlined, AppRoutes.approvals),
  log('Log', Icons.history, AppRoutes.actionLog),
  controls('Controls', Icons.settings_outlined, AppRoutes.agentControls);

  const EnvoyShellTab(this.label, this.icon, this.route);

  final String label;
  final IconData icon;
  final String route;
}

class EnvoyAppShell extends StatelessWidget {
  const EnvoyAppShell({
    super.key,
    required this.title,
    required this.body,
    required this.activeTab,
    this.onTabSelected,
    this.titleTrailing,
    this.fabLabel,
    this.fabIcon,
    this.onFabPressed,
    this.fabEnabled = true,
  });

  final String title;
  final Widget body;
  final EnvoyShellTab activeTab;

  /// Overrides the default go_router navigation between shell tabs
  /// (used by the component gallery and previews).
  final ValueChanged<EnvoyShellTab>? onTabSelected;
  final Widget? titleTrailing;

  /// Optional pill FAB above the bottom navigation (Stitch screen 02
  /// "New session" FAB).
  final String? fabLabel;
  final IconData? fabIcon;
  final VoidCallback? onFabPressed;
  final bool fabEnabled;

  void _selectTab(BuildContext context, EnvoyShellTab tab) {
    final callback = onTabSelected;
    if (callback != null) {
      callback(tab);
      return;
    }
    if (tab != activeTab) {
      context.go(tab.route);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;

    return Scaffold(
      backgroundColor: colors.surface,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: EnvoySizes.contentMaxWidth,
          ),
          child: Column(
            children: [
              SafeArea(
                bottom: false,
                child: _ShellHeader(title: title, trailing: titleTrailing),
              ),
              Expanded(
                child: SafeArea(
                  top: false,
                  bottom: false,
                  child: Stack(
                    children: [
                      Positioned.fill(child: body),
                      if (fabLabel != null)
                        Positioned(
                          right: EnvoySpacing.space4,
                          bottom: EnvoySpacing.space5,
                          child: _ShellFab(
                            label: fabLabel!,
                            icon: fabIcon,
                            onPressed: fabEnabled ? onFabPressed : null,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              SafeArea(
                top: false,
                child: _ShellNav(
                  activeTab: activeTab,
                  onSelected: (tab) => _selectTab(context, tab),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ShellHeader extends StatelessWidget {
  const _ShellHeader({required this.title, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(
          bottom: BorderSide(
            color: colors.outline.withValues(alpha: EnvoyOpacity.borderSubtle),
            width: EnvoyStroke.hairline,
          ),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: EnvoySpacing.space4,
          vertical: EnvoySpacing.space3,
        ),
        child: Row(
          children: [
            const Brandmark(size: EnvoySpacing.iconMd),
            const SizedBox(width: EnvoySpacing.space2),
            Expanded(
              child: Text(
                title,
                style: EnvoyTypography.title.copyWith(color: colors.onSurface),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: EnvoySpacing.space3),
              trailing!,
            ],
          ],
        ),
      ),
    );
  }
}

class _ShellNav extends StatelessWidget {
  const _ShellNav({required this.activeTab, required this.onSelected});

  final EnvoyShellTab activeTab;
  final ValueChanged<EnvoyShellTab> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceVariant,
        border: Border(
          top: BorderSide(
            color: colors.outline.withValues(alpha: EnvoyOpacity.borderStrong),
            width: EnvoyStroke.hairline,
          ),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: EnvoySpacing.space2,
          vertical: EnvoySpacing.space1,
        ),
        child: Row(
          children: [
            for (final tab in EnvoyShellTab.values)
              Expanded(
                child: _ShellNavItem(
                  tab: tab,
                  active: tab == activeTab,
                  onTap: () => onSelected(tab),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ShellNavItem extends StatelessWidget {
  const _ShellNavItem({
    required this.tab,
    required this.active,
    required this.onTap,
  });

  final EnvoyShellTab tab;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    final radius = BorderRadius.circular(EnvoyRadii.sm);
    final background = active
        ? colors.primaryContainer
        : EnvoyColors.transparent;
    final foreground = active
        ? colors.onPrimaryContainer
        : colors.onSurfaceVariant;

    return Semantics(
      button: true,
      selected: active,
      label: tab.label,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: EnvoySpacing.space1),
        child: Material(
          color: background,
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            borderRadius: radius,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: EnvoySpacing.controlPrimary,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: EnvoySpacing.space1,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      tab.icon,
                      size: EnvoySpacing.iconSm,
                      color: foreground,
                    ),
                    const SizedBox(height: EnvoySpacing.space1),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        tab.label,
                        style: EnvoyTypography.caption.copyWith(
                          color: foreground,
                        ),
                        maxLines: 1,
                        softWrap: false,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ShellFab extends StatelessWidget {
  const _ShellFab({required this.label, this.icon, this.onPressed});

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    final shadows = context.envoyShadows;
    final enabled = onPressed != null;
    final background = enabled
        ? colors.primary
        : colors.neutral300.withValues(alpha: EnvoyOpacity.disabled);
    final foreground = enabled
        ? colors.onPrimary
        : colors.neutral700.withValues(alpha: EnvoyOpacity.disabled);

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(EnvoyRadii.full),
        boxShadow: enabled ? shadows.shadow2.boxShadows : null,
      ),
      child: Material(
        color: background,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          customBorder: const StadiumBorder(),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: EnvoySpacing.controlPrimary,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: EnvoySpacing.space5,
                vertical: EnvoySpacing.space3,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: EnvoySpacing.iconSm, color: foreground),
                    const SizedBox(width: EnvoySpacing.space2),
                  ],
                  Text(
                    label,
                    style: EnvoyTypography.label.copyWith(color: foreground),
                    softWrap: false,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
