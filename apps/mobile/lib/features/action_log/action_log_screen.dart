// Screen 09: Action Log — route `/action-log`
// (docs/Envoy/screens/09-action-log.md). Visual Focus: action log
// entries with outcome and undo state. Composition translates Stitch
// screen 09 on the shared shell and DS primitives: concise intro,
// newest-first entry cards, inline entry detail below the list, and
// an undo action that appends the server-returned undo entry while
// leaving the original entry visible. Wired to C-049..C-051
// (FEAT-009); the empty state renders the no-action-log-route
// illustration from `.assets`.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/client/envoy_api.dart';
import '../../data/envoy_models.dart';
import '../../l10n/app_strings.dart';
import '../../routing/app_routes.dart';
import '../../shared/shell_scaffold.dart';
import '../../theme/envoy_tokens.dart';
import 'action_log_providers.dart';

enum _UndoDisplay { notApplicable, available, undone, unavailable, failed }

class ActionLogScreen extends ConsumerStatefulWidget {
  const ActionLogScreen({super.key});

  @override
  ConsumerState<ActionLogScreen> createState() => _ActionLogScreenState();
}

class _ActionLogScreenState extends ConsumerState<ActionLogScreen> {
  bool _offlineOverride = false;
  String? _selectedId;
  String? _screenMessage;
  String? _loadError;
  String? _undoError;
  String? _detailError;
  bool _undoing = false;

  bool get _offline =>
      _offlineOverride ||
      ref.read(actionLogProvider).error is EnvoyOfflineException;

  Future<void> _reload() async {
    if (_loadError != null) setState(() => _loadError = null);
    await ref.read(actionLogProvider.notifier).reload();
    if (!mounted) return;
    final error = ref.read(actionLogProvider.notifier).lastReloadError;
    setState(() {
      _offlineOverride = error is EnvoyOfflineException;
      _loadError = error != null && error is! EnvoyOfflineException
          ? AppStrings.actionLogLoadError
          : null;
    });
  }

  void _select(ListActionLogResponseItem entry) {
    setState(() {
      _selectedId = entry.id;
      _undoError = null;
      _detailError = null;
    });
    _refreshDetail(entry.id);
  }

  /// C-050 read the exact selected entry; the cached list entry stays
  /// visible while this runs and if it fails.
  Future<void> _refreshDetail(String entryId) async {
    try {
      await ref.read(actionLogProvider.notifier).refreshEntry(entryId);
      if (!mounted || _selectedId != entryId) return;
      setState(() {
        _detailError = null;
        _offlineOverride = false;
      });
    } on EnvoyOfflineException {
      if (!mounted) return;
      setState(() => _offlineOverride = true);
    } on EnvoyApiException {
      if (!mounted) return;
      setState(() => _detailError = AppStrings.actionLogLoadError);
    }
  }

  Future<void> _undo(ListActionLogResponseItem entry) async {
    if (_undoing || _offline) return;
    setState(() {
      _undoing = true;
      _undoError = null;
      _screenMessage = null;
      _detailError = null;
    });
    try {
      final appended = await ref
          .read(actionLogProvider.notifier)
          .undo(entry.id);
      if (!mounted) return;
      final failed = appended.outcome == ActionLogEntryOutcome.failed;
      setState(() {
        _undoing = false;
        _offlineOverride = false;
        _selectedId = entry.id;
        if (failed) {
          _undoError = AppStrings.actionLogUndoError;
        } else {
          _screenMessage = AppStrings.actionLogUndoDone;
        }
      });
    } on EnvoyOfflineException {
      if (!mounted) return;
      setState(() {
        _undoing = false;
        _offlineOverride = true;
        _undoError = null;
      });
    } on EnvoyApiException {
      if (!mounted) return;
      setState(() {
        _undoing = false;
        _undoError = AppStrings.actionLogUndoError;
      });
    }
  }

  /// Acting personal agent is named from C-049/C-050 actorDisplayName
  /// (FEAT-009, NFR-025); system/support entries without an agent keep
  /// their plain actor kind and no agent name.
  String _actorLabel(ListActionLogResponseItem entry) {
    switch (entry.actorKind) {
      case ActionLogEntryActorKind.personalAgent:
        final name = entry.actorDisplayName?.trim();
        if (name == null || name.isEmpty) {
          return AppStrings.actionLogActorPersonalAgent;
        }
        return AppStrings.actionLogAgentLabel(name);
      case ActionLogEntryActorKind.owner:
        return AppStrings.actionLogActorOwner;
      case ActionLogEntryActorKind.system:
        return AppStrings.actionLogActorSystem;
      case ActionLogEntryActorKind.support:
        return AppStrings.actionLogActorSupport;
    }
  }

  String _outcomeLabel(ActionLogEntryOutcome outcome) => switch (outcome) {
    ActionLogEntryOutcome.completed => AppStrings.actionLogOutcomeCompleted,
    ActionLogEntryOutcome.denied => AppStrings.actionLogOutcomeDenied,
    ActionLogEntryOutcome.failed => AppStrings.actionLogOutcomeFailed,
    ActionLogEntryOutcome.approvalRequired =>
      AppStrings.actionLogOutcomeApprovalRequired,
    ActionLogEntryOutcome.undone => AppStrings.actionLogOutcomeUndone,
    ActionLogEntryOutcome.undoUnavailable =>
      AppStrings.actionLogOutcomeUndoUnavailable,
    ActionLogEntryOutcome.recorded => AppStrings.actionLogOutcomeRecorded,
  };

  EnvoyPillTone _outcomeTone(ActionLogEntryOutcome outcome) =>
      switch (outcome) {
        ActionLogEntryOutcome.completed => EnvoyPillTone.success,
        ActionLogEntryOutcome.denied => EnvoyPillTone.danger,
        ActionLogEntryOutcome.failed => EnvoyPillTone.danger,
        ActionLogEntryOutcome.approvalRequired => EnvoyPillTone.warning,
        ActionLogEntryOutcome.undone => EnvoyPillTone.neutral,
        ActionLogEntryOutcome.undoUnavailable => EnvoyPillTone.neutral,
        ActionLogEntryOutcome.recorded => EnvoyPillTone.neutral,
      };

  /// A later appended undo entry with relatedEntryId points back at
  /// the original entry; derive display state from it without mutating
  /// the append-only original record.
  ListActionLogResponseItem? _undoMarker(
    List<ListActionLogResponseItem> entries,
    ListActionLogResponseItem entry,
  ) {
    for (final candidate in entries) {
      if (candidate.id == entry.id) continue;
      if (candidate.relatedEntryId != entry.id) continue;
      if (candidate.outcome == ActionLogEntryOutcome.undone ||
          candidate.outcome == ActionLogEntryOutcome.undoUnavailable ||
          candidate.outcome == ActionLogEntryOutcome.failed) {
        return candidate;
      }
    }
    return null;
  }

  _UndoDisplay _undoDisplay(
    List<ListActionLogResponseItem> entries,
    ListActionLogResponseItem entry,
  ) {
    final marker = _undoMarker(entries, entry);
    if (marker != null) {
      switch (marker.outcome) {
        case ActionLogEntryOutcome.undone:
          return _UndoDisplay.undone;
        case ActionLogEntryOutcome.undoUnavailable:
          return _UndoDisplay.unavailable;
        case ActionLogEntryOutcome.failed:
          return _UndoDisplay.failed;
        default:
          break;
      }
    }
    return switch (entry.undoStatus) {
      ActionLogEntryUndoStatus.notApplicable => _UndoDisplay.notApplicable,
      ActionLogEntryUndoStatus.available => _UndoDisplay.available,
      ActionLogEntryUndoStatus.undone => _UndoDisplay.undone,
      ActionLogEntryUndoStatus.unavailable => _UndoDisplay.unavailable,
      ActionLogEntryUndoStatus.failed => _UndoDisplay.failed,
    };
  }

  String _undoStateLabel(_UndoDisplay display) => switch (display) {
    _UndoDisplay.notApplicable => AppStrings.actionLogUndoNotApplicable,
    _UndoDisplay.available => AppStrings.actionLogUndoAvailablePill,
    _UndoDisplay.undone => AppStrings.actionLogUndonePill,
    _UndoDisplay.unavailable => AppStrings.actionLogUndoUnavailablePill,
    _UndoDisplay.failed => AppStrings.actionLogUndoFailedPill,
  };

  /// Unavailable undo copy is provider-aware only for entries tied to a
  /// connected provider action; internal entries use neutral copy
  /// (issue #127, FEAT-009).
  String? _undoExplanation(
    _UndoDisplay display,
    ListActionLogResponseItem entry,
  ) => switch (display) {
    _UndoDisplay.notApplicable => AppStrings.actionLogUndoNotApplicable,
    _UndoDisplay.unavailable =>
      entry.connectedActionId != null
          ? AppStrings.actionLogUndoUnavailableProvider
          : AppStrings.actionLogUndoUnavailable,
    _UndoDisplay.undone => AppStrings.actionLogUndoAlready,
    _UndoDisplay.failed => AppStrings.actionLogUndoFailed,
    _UndoDisplay.available => null,
  };

  String _timeLabel(BuildContext context, DateTime timestamp) {
    final localizations = MaterialLocalizations.of(context);
    final local = timestamp.toLocal();
    final date = localizations.formatMediumDate(local);
    final time = localizations.formatTimeOfDay(
      TimeOfDay.fromDateTime(local),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return '$date · $time';
  }

  ({String label, String route}) _subjectLink(ListActionLogResponseItem entry) {
    if (entry.approvalRequestId != null) {
      return (
        label: AppStrings.actionLogOpenApprovals,
        route: AppRoutes.approvals,
      );
    }
    if (entry.friendThreadId != null) {
      return (
        label: AppStrings.actionLogOpenFriendThread,
        route: AppRoutes.threadDetail(entry.friendThreadId!),
      );
    }
    if (entry.ownerSessionId != null) {
      return (
        label: AppStrings.actionLogOpenOwnerSession,
        route: AppRoutes.sessionDetail(entry.ownerSessionId!),
      );
    }
    return (label: AppStrings.actionLogOpenMemory, route: AppRoutes.memory);
  }

  Widget _sessionExpired() {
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

  Widget _skeletonBar(
    EnvoyColors colors, {
    required double widthFactor,
    required double height,
  }) {
    return Align(
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: widthFactor,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.outline.withValues(alpha: EnvoyOpacity.focusRing),
            borderRadius: BorderRadius.circular(EnvoyRadii.full),
          ),
          child: SizedBox(height: height),
        ),
      ),
    );
  }

  /// Composed loading holding state over the action-log list region
  /// (screens/09-action-log.md loading row; issues #114/#127): a real
  /// list header and entry-shaped skeleton cards with the progress
  /// status attached to the region instead of a bare centered spinner.
  Widget _loading(EnvoyColors colors) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Text(
                AppStrings.actionLogRecentHeading,
                style: textTheme.headlineSmall,
              ),
            ),
            const SizedBox(width: EnvoySpacing.space2),
            Text(
              AppStrings.actionLogNewestFirst,
              style: EnvoyTypography.caption.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
        const SizedBox(height: EnvoySpacing.space3),
        Semantics(
          liveRegion: true,
          label: AppStrings.actionLogLoading,
          child: Row(
            children: [
              SizedBox(
                width: EnvoySpacing.iconSm,
                height: EnvoySpacing.iconSm,
                child: CircularProgressIndicator(
                  strokeWidth: EnvoyFocus.ringWidth,
                  color: colors.primary,
                ),
              ),
              const SizedBox(width: EnvoySpacing.space2),
              Expanded(
                child: Text(
                  AppStrings.actionLogLoading,
                  style: EnvoyTypography.caption.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: EnvoySpacing.space3),
        for (var i = 0; i < 3; i++) ...[
          EnvoyCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _skeletonBar(
                        colors,
                        widthFactor: 0.55,
                        height: EnvoySpacing.space2,
                      ),
                    ),
                    const SizedBox(width: EnvoySpacing.space5),
                    Expanded(
                      child: _skeletonBar(
                        colors,
                        widthFactor: 0.6,
                        height: EnvoySpacing.space2,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: EnvoySpacing.space3),
                _skeletonBar(
                  colors,
                  widthFactor: 0.95,
                  height: EnvoySpacing.space3,
                ),
                const SizedBox(height: EnvoySpacing.space2),
                _skeletonBar(
                  colors,
                  widthFactor: 0.7,
                  height: EnvoySpacing.space3,
                ),
                const SizedBox(height: EnvoySpacing.space3),
                _skeletonBar(
                  colors,
                  widthFactor: 0.35,
                  height: EnvoySpacing.space4,
                ),
              ],
            ),
          ),
          if (i < 2) const SizedBox(height: EnvoySpacing.space2),
        ],
      ],
    );
  }

  Widget _emptyCard(EnvoyColors colors) {
    final textTheme = Theme.of(context).textTheme;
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
                  'assets/no-action-log-route/'
                  'no_action_log_route_light.png',
              darkAsset:
                  'assets/no-action-log-route/'
                  'no_action_log_route_dark.png',
              semanticLabel: AppStrings.noActionLogRouteSemantics,
              maxWidth: EnvoySizes.emptyIllustrationMaxWidth,
            ),
          ),
          const SizedBox(height: EnvoySpacing.space4),
          Text(
            AppStrings.actionLogEmptyHeading,
            textAlign: TextAlign.center,
            style: textTheme.headlineSmall,
          ),
          const SizedBox(height: EnvoySpacing.space2),
          Text(
            AppStrings.actionLogEmptyBody,
            textAlign: TextAlign.center,
            style: EnvoyTypography.body.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: EnvoySpacing.space4),
          EnvoyButton(
            label: AppStrings.startSessionFromActionLog,
            expand: true,
            onPressed: () => context.push(AppRoutes.newSession),
          ),
        ],
      ),
    );
  }

  Widget _entryCard(
    ListActionLogResponseItem entry,
    List<ListActionLogResponseItem> entries,
    EnvoyColors colors, {
    required bool selected,
  }) {
    final display = _undoDisplay(entries, entry);
    final actorLabel = _actorLabel(entry);
    final actorColor = entry.actorKind == ActionLogEntryActorKind.personalAgent
        ? colors.primary
        : colors.onSurfaceVariant;
    return EnvoyCard(
      variant: EnvoyCardVariant.interactive,
      onTap: () => _select(entry),
      semanticLabel: '$actorLabel: ${entry.summary}',
      borderColor: selected ? colors.lagoon500 : colors.outline,
      borderOpacity: selected ? 1 : EnvoyOpacity.borderStrong,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final actor = Text(
                actorLabel,
                style: EnvoyTypography.caption.copyWith(
                  color: actorColor,
                  fontWeight: FontWeight.w600,
                ),
              );
              final time = Text(
                _timeLabel(context, entry.createdAt),
                style: EnvoyTypography.caption.copyWith(
                  color: colors.onSurfaceVariant,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              );
              if (constraints.maxWidth < EnvoySizes.motionPanelMaxWidth) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    actor,
                    const SizedBox(height: EnvoySpacing.space1),
                    time,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: actor),
                  const SizedBox(width: EnvoySpacing.space2),
                  time,
                ],
              );
            },
          ),
          const SizedBox(height: EnvoySpacing.space2),
          Text(
            entry.summary,
            style: EnvoyTypography.body.copyWith(color: colors.onSurface),
          ),
          const SizedBox(height: EnvoySpacing.space2),
          Wrap(
            spacing: EnvoySpacing.space2,
            runSpacing: EnvoySpacing.space2,
            children: [
              EnvoyPill(
                label: _outcomeLabel(entry.outcome),
                tone: _outcomeTone(entry.outcome),
              ),
              if (display != _UndoDisplay.notApplicable &&
                  entry.outcome != ActionLogEntryOutcome.undone &&
                  entry.outcome != ActionLogEntryOutcome.undoUnavailable)
                EnvoyPill(
                  label: _undoStateLabel(display),
                  tone: switch (display) {
                    _UndoDisplay.available => EnvoyPillTone.primary,
                    _UndoDisplay.failed => EnvoyPillTone.danger,
                    _ => EnvoyPillTone.neutral,
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _detailRow(
    BuildContext context,
    String label,
    String value, {
    Color? valueColor,
  }) {
    final colors = context.envoyColors;
    return Padding(
      padding: const EdgeInsets.only(bottom: EnvoySpacing.space2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: Text(
              label,
              style: EnvoyTypography.caption.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: EnvoySpacing.space2),
          Expanded(
            flex: 3,
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: EnvoyTypography.label.copyWith(
                color: valueColor ?? colors.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _detailCard(
    ListActionLogResponseItem entry,
    List<ListActionLogResponseItem> entries,
    EnvoyColors colors,
  ) {
    final display = _undoDisplay(entries, entry);
    final explanation = _undoExplanation(display, entry);
    final actorLabel = _actorLabel(entry);
    final canUndo =
        display == _UndoDisplay.available ||
        (display == _UndoDisplay.failed &&
            entry.undoStatus == ActionLogEntryUndoStatus.available);
    final undoEnabled = canUndo && !_undoing && !_offline;
    final link = _subjectLink(entry);
    return EnvoyCard(
      borderColor: colors.outline,
      borderOpacity: EnvoyOpacity.borderStrong,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final heading = Text(
                AppStrings.actionLogDetailHeading,
                style: Theme.of(context).textTheme.headlineSmall,
              );
              final time = Text(
                _timeLabel(context, entry.createdAt),
                style: EnvoyTypography.caption.copyWith(
                  color: colors.onSurfaceVariant,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              );
              if (constraints.maxWidth < EnvoySizes.motionPanelMaxWidth) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    heading,
                    const SizedBox(height: EnvoySpacing.space1),
                    time,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: heading),
                  const SizedBox(width: EnvoySpacing.space2),
                  time,
                ],
              );
            },
          ),
          const SizedBox(height: EnvoySpacing.space3),
          Text(
            entry.summary,
            style: EnvoyTypography.body.copyWith(color: colors.onSurface),
          ),
          const SizedBox(height: EnvoySpacing.space3),
          DecoratedBox(
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(EnvoyRadii.sm),
              border: Border.all(
                color: colors.outline.withValues(
                  alpha: EnvoyOpacity.borderSubtle,
                ),
                width: EnvoyStroke.hairline,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(EnvoySpacing.space3),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _detailRow(
                    context,
                    AppStrings.actionLogActorLabel,
                    actorLabel,
                  ),
                  _detailRow(
                    context,
                    AppStrings.actionLogOutcomeLabel,
                    _outcomeLabel(entry.outcome),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: EnvoySpacing.space1),
                    child: _detailRow(
                      context,
                      AppStrings.actionLogUndoStateLabel,
                      _undoStateLabel(display),
                      valueColor: display == _UndoDisplay.available
                          ? colors.primary
                          : colors.onSurface,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (explanation != null) ...[
            const SizedBox(height: EnvoySpacing.space2),
            Text(
              explanation,
              style: EnvoyTypography.caption.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: EnvoySpacing.space3),
          LayoutBuilder(
            builder: (context, constraints) {
              final linkButton = EnvoyButton(
                label: link.label,
                expand: true,
                onPressed: () => context.push(link.route),
              );
              final undoButton = EnvoyButton(
                variant: EnvoyButtonVariant.secondary,
                label: _undoing
                    ? AppStrings.actionLogUndoing
                    : AppStrings.actionLogUndoAction,
                expand: constraints.maxWidth < EnvoySizes.motionPanelMaxWidth,
                loading: _undoing,
                onPressed: undoEnabled ? () => _undo(entry) : null,
              );
              if (constraints.maxWidth < EnvoySizes.motionPanelMaxWidth) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    linkButton,
                    const SizedBox(height: EnvoySpacing.space2),
                    undoButton,
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: linkButton),
                  const SizedBox(width: EnvoySpacing.space2),
                  undoButton,
                ],
              );
            },
          ),
          if (_undoError != null) ...[
            const SizedBox(height: EnvoySpacing.space3),
            EnvoyFeedbackStrip(
              kind: _offline
                  ? EnvoyFeedbackKind.warning
                  : EnvoyFeedbackKind.error,
              message: _undoError!,
              onRetry: (_undoing || _offline || !canUndo)
                  ? null
                  : () => _undo(entry),
            ),
          ],
          if (_detailError != null) ...[
            const SizedBox(height: EnvoySpacing.space3),
            EnvoyFeedbackStrip(
              kind: EnvoyFeedbackKind.error,
              message: _detailError!,
              onRetry: () => _refreshDetail(entry.id),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    final async = ref.watch(actionLogProvider);
    final entries = async.value;
    final sessionExpired =
        async.error is EnvoyApiException &&
        (async.error as EnvoyApiException).isUnauthorized;
    final loadFailed = async.hasError && entries == null;
    final offlineInitialLoad = loadFailed && _offline;

    ListActionLogResponseItem? selected;
    if (entries != null && entries.isNotEmpty) {
      selected = entries.firstWhere(
        (entry) => entry.id == _selectedId,
        orElse: () => entries.first,
      );
    }

    return EnvoyAppShell(
      title: AppStrings.actionLogTitle,
      activeTab: EnvoyShellTab.log,
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          EnvoySpacing.space4,
          EnvoySpacing.space5,
          EnvoySpacing.space4,
          EnvoySpacing.space6,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              AppStrings.actionLogIntro,
              style: EnvoyTypography.body.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: EnvoySpacing.space5),
            if (_screenMessage != null) ...[
              EnvoyFeedbackStrip(
                kind: EnvoyFeedbackKind.success,
                message: _screenMessage!,
              ),
              const SizedBox(height: EnvoySpacing.space4),
            ],
            if (_offline) ...[
              EnvoyFeedbackStrip(
                kind: EnvoyFeedbackKind.warning,
                message: AppStrings.actionLogOfflineBanner,
                onRetry: async.isLoading ? null : _reload,
              ),
              const SizedBox(height: EnvoySpacing.space4),
            ],
            if (_loadError != null) ...[
              EnvoyFeedbackStrip(
                kind: EnvoyFeedbackKind.error,
                message: _loadError!,
                onRetry: _reload,
              ),
              const SizedBox(height: EnvoySpacing.space4),
            ],
            if (sessionExpired)
              _sessionExpired()
            else if (async.isLoading && entries == null)
              _loading(colors)
            else if (offlineInitialLoad)
              const SizedBox.shrink()
            else if (loadFailed)
              EnvoyFeedbackStrip(
                kind: EnvoyFeedbackKind.error,
                message: AppStrings.actionLogLoadError,
                onRetry: _reload,
              )
            else if (entries == null || entries.isEmpty)
              _emptyCard(colors)
            else ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Text(
                      AppStrings.actionLogRecentHeading,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ),
                  const SizedBox(width: EnvoySpacing.space2),
                  Text(
                    AppStrings.actionLogNewestFirst,
                    style: EnvoyTypography.caption.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: EnvoySpacing.space3),
              for (final entry in entries) ...[
                _entryCard(
                  entry,
                  entries,
                  colors,
                  selected: selected?.id == entry.id,
                ),
                const SizedBox(height: EnvoySpacing.space2),
              ],
              const SizedBox(height: EnvoySpacing.space3),
              if (selected != null) _detailCard(selected, entries, colors),
            ],
          ],
        ),
      ),
    );
  }
}
