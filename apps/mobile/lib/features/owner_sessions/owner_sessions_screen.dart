// Screen 02: Owner Sessions — route `/sessions`
// (docs/Envoy/screens/02-owner-sessions.md). Visual Focus: Owner
// session list owns the screen. Wired to C-017/C-018 (FEAT-003):
// rows open the session detail, the new-session FAB creates a
// fresh session and navigates to it. Server state lives in
// `ownerSessionsProvider` (ADR-004); offline keeps cached rows
// readable with open/create paused.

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
    final textTheme = Theme.of(context).textTheme;
    final sessionsAsync = ref.watch(ownerSessionsProvider);
    final sessions = sessionsAsync.value;
    final sessionExpired =
        sessionsAsync.error is EnvoyApiException &&
        (sessionsAsync.error as EnvoyApiException).isUnauthorized;
    final loadFailed = sessionsAsync.hasError && sessions == null;
    final offlineInitialLoad = loadFailed && _offline;

    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Brandmark(size: EnvoySpacing.iconMd),
            SizedBox(width: EnvoySpacing.space2),
            Text(AppStrings.sessionsTitle),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: (_creating || _offline || sessionExpired)
            ? null
            : _createAndOpen,
        icon: _creating
            ? SizedBox(
                width: EnvoySpacing.iconSm,
                height: EnvoySpacing.iconSm,
                child: CircularProgressIndicator(
                  strokeWidth: EnvoyFocus.ringWidth,
                  color: colors.lagoon100,
                ),
              )
            : const Icon(Icons.add, size: EnvoySpacing.iconSm),
        label: Text(
          _creating ? AppStrings.sessionsCreating : AppStrings.newSessionAction,
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(EnvoySpacing.space4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_offline) ...[
                InlineFeedback(
                  kind: InlineFeedbackKind.warning,
                  message: AppStrings.sessionsOfflineBanner,
                  onRetry: sessionsAsync.isLoading ? null : _reload,
                ),
                shellSectionGap,
              ],
              if (_createError != null) ...[
                InlineFeedback(
                  kind: InlineFeedbackKind.error,
                  message: _createError!,
                  onRetry: _creating ? null : _createAndOpen,
                ),
                shellSectionGap,
              ],
              if (sessionExpired)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    InlineFeedback(
                      kind: InlineFeedbackKind.error,
                      message: AppStrings.sessionExpired,
                    ),
                    const SizedBox(height: EnvoySpacing.space3),
                    FilledButton(
                      onPressed: () => context.go(AppRoutes.signIn),
                      child: const Text(AppStrings.goToSignIn),
                    ),
                  ],
                )
              else if (sessionsAsync.isLoading && sessions == null)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: EnvoySpacing.space8,
                  ),
                  child: Column(
                    children: [
                      CircularProgressIndicator(
                        strokeWidth: EnvoyFocus.ringWidth,
                        color: colors.lagoon700,
                      ),
                      const SizedBox(height: EnvoySpacing.space3),
                      Text(
                        AppStrings.sessionsLoading,
                        style: textTheme.bodyMedium,
                      ),
                    ],
                  ),
                )
              else if (offlineInitialLoad)
                const SizedBox.shrink()
              else if (loadFailed)
                InlineFeedback(
                  kind: InlineFeedbackKind.error,
                  message: AppStrings.sessionsLoadError,
                  onRetry: _reload,
                )
              else if (sessions != null && sessions.isEmpty)
                _emptyCard(colors)
              else if (sessions != null)
                for (final session in sessions) ...[
                  _sessionRow(session, colors),
                  const SizedBox(height: EnvoySpacing.space3),
                ],
              shellSectionGap,
              DestinationList(
                links: const [
                  (label: AppStrings.friendsTitle, route: AppRoutes.friends),
                  (
                    label: AppStrings.approvalsTitle,
                    route: AppRoutes.approvals,
                  ),
                  (
                    label: AppStrings.actionLogTitle,
                    route: AppRoutes.actionLog,
                  ),
                  (
                    label: AppStrings.agentControlsTitle,
                    route: AppRoutes.agentControls,
                  ),
                  (label: AppStrings.memoryTitle, route: AppRoutes.memory),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _emptyCard(EnvoyColors colors) {
    final textTheme = Theme.of(context).textTheme;
    // Screen 02 empty state (docs/Envoy/screens/02-owner-sessions.md):
    // the declared no-owner-sessions-route illustration with the
    // new-session action.
    return EnvoyCard(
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
            style: textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: EnvoySpacing.space4),
          FilledButton(
            onPressed: (_creating || _offline) ? null : _createAndOpen,
            child: Text(
              _creating
                  ? AppStrings.sessionsCreating
                  : AppStrings.newSessionAction,
            ),
          ),
        ],
      ),
    );
  }

  Widget _sessionRow(OwnerSession session, EnvoyColors colors) {
    final textTheme = Theme.of(context).textTheme;
    final localizations = MaterialLocalizations.of(context);
    final startedDate = localizations.formatMediumDate(session.createdAt);
    final active = session.status == OwnerSessionStatus.active;
    final enabled = !_offline && active;
    return Material(
      color: colors.surfaceSecondary,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(EnvoyRadii.md),
        side: BorderSide(color: colors.border),
      ),
      child: InkWell(
        onTap: enabled
            ? () => context.push(AppRoutes.sessionDetail(session.id))
            : null,
        child: Padding(
          padding: const EdgeInsets.all(EnvoySpacing.space4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      AppStrings.sessionTitle,
                      style: textTheme.labelLarge,
                    ),
                  ),
                  StatusPill(
                    label: active
                        ? AppStrings.sessionActive
                        : AppStrings.sessionClosed,
                    icon: active
                        ? Icons.chat_bubble_outline
                        : Icons.lock_outline,
                    background: active ? colors.lagoon100 : colors.neutral100,
                    foreground: active ? colors.lagoon900 : colors.neutral900,
                  ),
                ],
              ),
              const SizedBox(height: EnvoySpacing.space1),
              Text(
                AppStrings.sessionStarted(startedDate),
                style: textTheme.bodySmall,
              ),
              Text(
                AppStrings.sessionLastActivity(
                  localizations.formatMediumDate(session.updatedAt),
                ),
                style: textTheme.bodySmall,
              ),
              if (_offline)
                Padding(
                  padding: const EdgeInsets.only(top: EnvoySpacing.space2),
                  child: Text(
                    AppStrings.sessionsOfflineBanner,
                    style: textTheme.bodySmall?.copyWith(
                      color: colors.warning900,
                    ),
                  ),
                )
              else if (!active)
                Padding(
                  padding: const EdgeInsets.only(top: EnvoySpacing.space2),
                  child: Text(
                    AppStrings.sessionClosed,
                    style: textTheme.bodySmall?.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
