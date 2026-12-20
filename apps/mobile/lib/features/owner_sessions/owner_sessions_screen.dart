// Screen 02: Owner Sessions — route `/sessions`
// (docs/Envoy/screens/02-owner-sessions.md). Visual Focus: Owner
// session list owns the screen. Composition translates Stitch screen
// 02 (project 2559229289860396007) on the #66/#61 shared shell and DS
// primitives: app-shell header, intro line with the Memory quick
// link, surface-variant session cards with heading/caption/body/pill
// and chevron, inline status notice, pill New session FAB, and the
// fixed five-tab bottom navigation with Sessions active (no invented
// link-list navigation). Wired to C-017/C-018 (FEAT-003): rows open
// the session detail, the FAB creates a fresh session and navigates
// to it. Server state lives in `ownerSessionsProvider` (ADR-004);
// offline keeps cached rows readable with open/create paused.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/client/envoy_api.dart';
import '../../data/client/providers.dart';
import '../../data/envoy_models.dart';
import '../../l10n/app_strings.dart';
import '../../routing/app_routes.dart';
import '../../shared/shell_scaffold.dart';
import '../../theme/envoy_tokens.dart';

class OwnerSessionsScreen extends ConsumerStatefulWidget {
  const OwnerSessionsScreen({super.key});

  @override
  ConsumerState<OwnerSessionsScreen> createState() =>
      _OwnerSessionsScreenState();
}

class _OwnerSessionsScreenState extends ConsumerState<OwnerSessionsScreen> {
  bool _creating = false;
  String? _createError;
  bool _offlineOverride = false;

  bool get _offline =>
      _offlineOverride ||
      ref.read(ownerSessionsProvider).error is EnvoyOfflineException;

  Future<void> _reload() async {
    await ref.read(ownerSessionsProvider.notifier).reload();
    if (!mounted) return;
    final error = ref.read(ownerSessionsProvider.notifier).lastReloadError;
    setState(() => _offlineOverride = error is EnvoyOfflineException);
  }

  Future<void> _createAndOpen() async {
    if (_creating || _offline) return;
    setState(() {
      _creating = true;
      _createError = null;
    });
    try {
      final created = await ref
          .read(ownerSessionsProvider.notifier)
          .createSession();
      if (!mounted) return;
      setState(() {
        _creating = false;
        _offlineOverride = false;
      });
      context.push(AppRoutes.sessionDetail(created.id));
    } on EnvoyOfflineException {
      if (!mounted) return;
      setState(() {
        _creating = false;
        _offlineOverride = true;
        _createError = AppStrings.sessionCreateError;
      });
    } on EnvoyApiException {
      if (!mounted) return;
      setState(() {
        _creating = false;
        _createError = AppStrings.sessionCreateError;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    final sessionsAsync = ref.watch(ownerSessionsProvider);
    final sessions = sessionsAsync.value;
    final sessionExpired =
        sessionsAsync.error is EnvoyApiException &&
        (sessionsAsync.error as EnvoyApiException).isUnauthorized;
    final loadFailed = sessionsAsync.hasError && sessions == null;
    final offlineInitialLoad = loadFailed && _offline;
    final fabEnabled =
        !_creating &&
        !_offline &&
        !sessionExpired &&
        sessionsAsync.value != null;

    return EnvoyAppShell(
      title: AppStrings.sessionsTitle,
      activeTab: EnvoyShellTab.sessions,
      fabLabel: _creating
          ? AppStrings.sessionsCreating
          : AppStrings.newSessionAction,
      fabIcon: Icons.add,
      fabEnabled: fabEnabled,
      onFabPressed: _createAndOpen,
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          EnvoySpacing.space4,
          EnvoySpacing.space5,
          EnvoySpacing.space4,
          EnvoySpacing.space8 + EnvoySpacing.space6,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _introRow(colors),
            const SizedBox(height: EnvoySpacing.space5),
            if (_offline) ...[
              EnvoyFeedbackStrip(
                kind: EnvoyFeedbackKind.warning,
                message: AppStrings.sessionsOfflineBanner,
                onRetry: sessionsAsync.isLoading ? null : _reload,
              ),
              const SizedBox(height: EnvoySpacing.space4),
            ],
            if (_createError != null) ...[
              EnvoyFeedbackStrip(
                kind: EnvoyFeedbackKind.error,
                message: _createError!,
                onRetry: _creating ? null : _createAndOpen,
              ),
              const SizedBox(height: EnvoySpacing.space4),
            ],
            if (sessionExpired)
              _sessionExpired(colors)
            else if (sessionsAsync.isLoading && sessions == null)
              _loading(colors)
            else if (offlineInitialLoad)
              const SizedBox.shrink()
            else if (loadFailed)
              EnvoyFeedbackStrip(
                kind: EnvoyFeedbackKind.error,
                message: AppStrings.sessionsLoadError,
                onRetry: _reload,
              )
            else if (sessions != null && sessions.isEmpty)
              _emptyCard(colors)
            else if (sessions != null)
              _sessionList(sessions),
            if (!offlineInitialLoad) ...[
              const SizedBox(height: EnvoySpacing.space5),
              _inlineNotice(colors),
            ],
          ],
        ),
      ),
    );
  }

  Widget _introRow(EnvoyColors colors) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Text(
            AppStrings.sessionsIntro,
            style: EnvoyTypography.body.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(width: EnvoySpacing.space2),
        EnvoyButton(
          variant: EnvoyButtonVariant.secondary,
          label: AppStrings.memoryTitle,
          icon: Icons.psychology_outlined,
          onPressed: _offline ? null : () => context.push(AppRoutes.memory),
        ),
      ],
    );
  }

  Widget _loading(EnvoyColors colors) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: EnvoySpacing.space8),
      child: Column(
        children: [
          CircularProgressIndicator(
            strokeWidth: EnvoyFocus.ringWidth,
            color: colors.primary,
          ),
          const SizedBox(height: EnvoySpacing.space3),
          Text(AppStrings.sessionsLoading, style: textTheme.bodyMedium),
        ],
      ),
    );
  }

  Widget _sessionExpired(EnvoyColors colors) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const EnvoyFeedbackStrip(
          kind: EnvoyFeedbackKind.error,
          message: AppStrings.sessionExpired,
        ),
        const SizedBox(height: EnvoySpacing.space3),
        EnvoyButton(
          label: AppStrings.goToSignIn,
          expand: true,
          onPressed: () => context.go(AppRoutes.signIn),
        ),
      ],
    );
  }

  Widget _emptyCard(EnvoyColors colors) {
    final textTheme = Theme.of(context).textTheme;
    // Screen 02 empty state (docs/Envoy/screens/02-owner-sessions.md):
    // the declared no-owner-sessions-route illustration from .assets
    // with the new-session action, preserved inside the Stitch card.
    return EnvoyCard(
      padding: const EdgeInsets.all(EnvoySpacing.space6),
      borderColor: colors.outline,
      borderOpacity: EnvoyOpacity.borderStrong,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: EnvoyAssetImage(
              lightAsset:
                  'assets/no-owner-sessions-route/'
                  'no_owner_sessions_route_light.png',
              darkAsset:
                  'assets/no-owner-sessions-route/'
                  'no_owner_sessions_route_dark.png',
              semanticLabel: AppStrings.noOwnerSessionsSemantics,
              maxWidth: EnvoySizes.emptyIllustrationMaxWidth,
            ),
          ),
          const SizedBox(height: EnvoySpacing.space4),
          Text(
            AppStrings.sessionsEmptyHeading,
            textAlign: TextAlign.center,
            style: textTheme.headlineSmall,
          ),
          const SizedBox(height: EnvoySpacing.space2),
          Text(
            AppStrings.sessionsEmptyBody,
            textAlign: TextAlign.center,
            style: EnvoyTypography.body.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: EnvoySpacing.space4),
          EnvoyButton(
            label: _creating
                ? AppStrings.sessionsCreating
                : AppStrings.newSessionAction,
            expand: true,
            loading: _creating,
            onPressed: (_creating || _offline) ? null : _createAndOpen,
          ),
        ],
      ),
    );
  }

  Widget _sessionList(List<OwnerSession> sessions) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < sessions.length; i++) ...[
          _sessionCard(sessions[i]),
          if (i < sessions.length - 1)
            const SizedBox(height: EnvoySpacing.space3),
        ],
      ],
    );
  }

  Widget _sessionCard(OwnerSession session) {
    final colors = context.envoyColors;
    final localizations = MaterialLocalizations.of(context);
    final startedDate = localizations.formatMediumDate(session.createdAt);
    final activeDate = localizations.formatMediumDate(session.updatedAt);
    final active = session.status == OwnerSessionStatus.active;
    final enabled = !_offline && active;
    final body = active
        ? AppStrings.sessionCardBodyActive
        : AppStrings.sessionCardBodyClosed;

    return EnvoyCard(
      variant: EnvoyCardVariant.interactive,
      onTap: enabled
          ? () => context.push(AppRoutes.sessionDetail(session.id))
          : null,
      semanticLabel: enabled ? AppStrings.openSessionSemantics : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppStrings.sessionTitle,
                      style: EnvoyTypography.heading.copyWith(
                        color: colors.onSurface,
                      ),
                    ),
                    const SizedBox(height: EnvoySpacing.space1),
                    Text(
                      AppStrings.sessionStarted(startedDate),
                      style: EnvoyTypography.caption.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: EnvoySpacing.space1),
                    Text(
                      AppStrings.sessionLastActivity(activeDate),
                      style: EnvoyTypography.caption.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: EnvoySpacing.space2),
              Icon(
                Icons.chevron_right,
                size: EnvoySpacing.iconSm,
                color: colors.onSurfaceVariant,
              ),
            ],
          ),
          const SizedBox(height: EnvoySpacing.space2),
          Text(
            body,
            style: EnvoyTypography.body.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: EnvoySpacing.space2),
          EnvoyPill(
            label: active ? AppStrings.sessionActive : AppStrings.sessionClosed,
            tone: active ? EnvoyPillTone.success : EnvoyPillTone.neutral,
          ),
        ],
      ),
    );
  }

  Widget _inlineNotice(EnvoyColors colors) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceVariant,
        borderRadius: BorderRadius.circular(EnvoyRadii.sm),
        border: Border.all(
          color: colors.outline.withValues(alpha: EnvoyOpacity.borderSubtle),
          width: EnvoyStroke.hairline,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: EnvoySpacing.space3,
          vertical: EnvoySpacing.space2,
        ),
        child: Text(
          AppStrings.sessionsInlineNotice,
          style: EnvoyTypography.caption.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
