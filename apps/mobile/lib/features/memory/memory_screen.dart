// Screen 07: Memory — route `/memory`
// (docs/Envoy/screens/07-memory.md). Visual Focus: Confirmed
// memory list owns the screen; editing happens in place on the
// selected detail. Wired to C-037..C-040 (FEAT-010): list,
// correct (C-039, empty correction refused), delete (C-040,
// confirmed destructive action). Empty state renders the
// no-confirmed-memory-route illustration. Server state in
// `confirmedMemoryProvider` (ADR-004); failed corrections and
// deletions leave the existing detail unchanged.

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

class MemoryScreen extends ConsumerStatefulWidget {
  const MemoryScreen({super.key});

  @override
  ConsumerState<MemoryScreen> createState() => _MemoryScreenState();
}

class _MemoryScreenState extends ConsumerState<MemoryScreen> {
  bool _offlineOverride = false;
  String? _selectedId;
  bool _saving = false;
  bool _deleting = false;
  String? _editorError;
  String? _screenMessage;
  String? _fieldError;

  final TextEditingController _label = TextEditingController();
  final TextEditingController _detail = TextEditingController();

  bool get _offline =>
      _offlineOverride ||
      ref.read(confirmedMemoryProvider).error is EnvoyOfflineException;

  @override
  void dispose() {
    _label.dispose();
    _detail.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    await ref.read(confirmedMemoryProvider.notifier).reload();
    if (!mounted) return;
    final error = ref.read(confirmedMemoryProvider.notifier).lastReloadError;
    setState(() => _offlineOverride = error is EnvoyOfflineException);
  }

  void _select(ConfirmedMemory memory) {
    setState(() {
      _selectedId = memory.id;
      _label.text = memory.label;
      _detail.text = memory.detailText;
      _editorError = null;
      _fieldError = null;
      _screenMessage = null;
    });
  }

  Future<void> _saveCorrection() async {
    if (_saving || _offline || _selectedId == null) return;
    final label = _label.text.trim();
    final detail = _detail.text.trim();
    if (label.isEmpty || detail.isEmpty) {
      setState(() => _fieldError = AppStrings.memoryEmptyCorrection);
      return;
    }
    setState(() {
      _saving = true;
      _editorError = null;
      _fieldError = null;
    });
    try {
      await ref
          .read(confirmedMemoryProvider.notifier)
          .updateMemory(
            _selectedId!,
            UpdateConfirmedMemoryRequest(label: label, detailText: detail),
          );
      if (!mounted) return;
      setState(() {
        _saving = false;
        _offlineOverride = false;
        _screenMessage = AppStrings.correctionSaved;
      });
    } on EnvoyOfflineException {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _offlineOverride = true;
        _editorError = AppStrings.correctionError;
      });
    } on EnvoyApiException {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _editorError = AppStrings.correctionError;
      });
    }
  }

  Future<void> _delete(ConfirmedMemory memory) async {
    if (_deleting || _offline) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text(AppStrings.deleteMemoryConfirmTitle),
        content: Text(AppStrings.deleteMemoryConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text(AppStrings.keepMemoryAction),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text(AppStrings.deleteMemoryAction),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _deleting = true;
      _editorError = null;
    });
    try {
      await ref.read(confirmedMemoryProvider.notifier).deleteMemory(memory.id);
      if (!mounted) return;
      setState(() {
        _deleting = false;
        _offlineOverride = false;
        _selectedId = null;
        _label.clear();
        _detail.clear();
        _screenMessage = AppStrings.memoryDeleted;
      });
    } on EnvoyOfflineException {
      if (!mounted) return;
      setState(() {
        _deleting = false;
        _offlineOverride = true;
        _editorError = AppStrings.deleteMemoryError;
      });
    } on EnvoyApiException {
      if (!mounted) return;
      setState(() {
        _deleting = false;
        _editorError = AppStrings.deleteMemoryError;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    final async = ref.watch(confirmedMemoryProvider);
    final memories = async.value;
    final sessionExpired =
        async.error is EnvoyApiException &&
        (async.error as EnvoyApiException).isUnauthorized;
    final loadFailed = async.hasError && memories == null;
    final offlineInitialLoad = loadFailed && _offline;
    final selected = memories?.where((m) => m.id == _selectedId).firstOrNull;

    return EnvoyAppShell(
      title: AppStrings.memoryTitle,
      activeTab: EnvoyShellTab.controls,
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
              AppStrings.memoryIntro,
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
                message: AppStrings.memoryOfflineBanner,
                onRetry: async.isLoading ? null : _reload,
              ),
              const SizedBox(height: EnvoySpacing.space4),
            ],
            if (sessionExpired)
              _sessionExpired()
            else if (async.isLoading && memories == null)
              _loading(colors)
            else if (offlineInitialLoad)
              const SizedBox.shrink()
            else if (loadFailed)
              EnvoyFeedbackStrip(
                kind: EnvoyFeedbackKind.error,
                message: AppStrings.memoryLoadError,
                onRetry: _reload,
              )
            else if (memories != null && memories.isEmpty)
              _emptyCard(colors)
            else if (memories != null) ...[
              _listHeader(memories.length, colors),
              const SizedBox(height: EnvoySpacing.space3),
              for (var i = 0; i < memories.length; i++) ...[
                _memoryRow(
                  memories[i],
                  colors,
                  selected: selected?.id == memories[i].id,
                ),
                if (i < memories.length - 1 || selected != null)
                  const SizedBox(height: EnvoySpacing.space3),
              ],
              if (selected != null) _editorCard(selected, colors),
            ],
          ],
        ),
      ),
    );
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

  Widget _loading(EnvoyColors colors) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: EnvoySpacing.space8),
      child: Column(
        children: [
          CircularProgressIndicator(
            strokeWidth: EnvoyFocus.ringWidth,
            color: colors.primary,
          ),
          const SizedBox(height: EnvoySpacing.space3),
          Text(
            AppStrings.memoryLoading,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ],
      ),
    );
  }

  Widget _listHeader(int count, EnvoyColors colors) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Text(
            AppStrings.savedDetailsHeading,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
        ),
        const SizedBox(width: EnvoySpacing.space2),
        Text(
          AppStrings.activeMemoryCount(count),
          style: EnvoyTypography.caption.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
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
                  'assets/no-confirmed-memory-route/'
                  'no_confirmed_memory_route_light.png',
              darkAsset:
                  'assets/no-confirmed-memory-route/'
                  'no_confirmed_memory_route_dark.png',
              semanticLabel: AppStrings.noConfirmedMemorySemantics,
              maxWidth: EnvoySizes.emptyIllustrationMaxWidth,
            ),
          ),
          const SizedBox(height: EnvoySpacing.space4),
          Text(
            AppStrings.memoryEmptyHeading,
            textAlign: TextAlign.center,
            style: textTheme.headlineSmall,
          ),
          const SizedBox(height: EnvoySpacing.space2),
          Text(
            AppStrings.memoryEmptyBody,
            textAlign: TextAlign.center,
            style: EnvoyTypography.body.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: EnvoySpacing.space4),
          EnvoyButton(
            label: AppStrings.startSessionFromMemory,
            expand: true,
            onPressed: () => context.push(AppRoutes.newSession),
          ),
        ],
      ),
    );
  }

  Widget _memoryRow(
    ConfirmedMemory memory,
    EnvoyColors colors, {
    required bool selected,
  }) {
    final date = MaterialLocalizations.of(context)
        .formatMediumDate(memory.updatedAt);
    return EnvoyCard(
      variant: EnvoyCardVariant.interactive,
      onTap: _offline ? null : () => _select(memory),
      borderColor: selected ? colors.lagoon500 : colors.outline,
      borderOpacity: selected ? 1 : EnvoyOpacity.borderStrong,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  memory.label,
                  style: EnvoyTypography.label.copyWith(
                    color: colors.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: EnvoySpacing.space2),
              const EnvoyPill(
                label: AppStrings.memoryActivePill,
                tone: EnvoyPillTone.success,
              ),
            ],
          ),
          const SizedBox(height: EnvoySpacing.space2),
          Text(
            memory.detailText,
            style: EnvoyTypography.body.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: EnvoySpacing.space2),
          Text(
            AppStrings.memoryUpdated(date),
            style: EnvoyTypography.caption.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _editorCard(ConfirmedMemory memory, EnvoyColors colors) {
    final busy = _saving || _deleting;
    final saveButton = EnvoyButton(
      label: _saving
          ? AppStrings.savingCorrection
          : AppStrings.saveCorrectionAction,
      expand: true,
      loading: _saving,
      onPressed: (busy || _offline) ? null : _saveCorrection,
    );
    final deleteEnabled = !busy && !_offline;
    final deleteForeground = deleteEnabled ? colors.danger : colors.neutral500;
    // Destructive outlined action: enabled keeps the danger outline and
    // label; disabled drops to the shared outlined-control treatment so no
    // danger-red border reads as actionable while offline (#78).
    Color deleteLabelColor(Set<WidgetState> states) =>
        states.contains(WidgetState.disabled)
        ? colors.neutral500
        : colors.danger;
    BorderSide deleteSide(Set<WidgetState> states) {
      if (states.contains(WidgetState.disabled)) {
        return BorderSide(
          color: colors.outline.withValues(alpha: EnvoyOpacity.disabled),
          width: EnvoyStroke.hairline,
        );
      }
      return BorderSide(
        color: colors.danger.withValues(alpha: EnvoyOpacity.borderSubtle),
        width: EnvoyStroke.hairline,
      );
    }

    final deleteButton = OutlinedButton(
      onPressed: deleteEnabled ? () => _delete(memory) : null,
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return colors.surfaceVariant.withValues(
              alpha: EnvoyOpacity.disabled,
            );
          }
          return colors.surface;
        }),
        foregroundColor: WidgetStateProperty.resolveWith(deleteLabelColor),
        side: WidgetStateProperty.resolveWith(deleteSide),
        minimumSize: const WidgetStatePropertyAll(
          Size(EnvoySpacing.controlTouchMin, EnvoySpacing.controlPrimary),
        ),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(
            horizontal: EnvoySpacing.space4,
            vertical: EnvoySpacing.space2,
          ),
        ),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(EnvoyRadii.md),
          ),
        ),
        textStyle: WidgetStateProperty.resolveWith(
          (states) =>
              EnvoyTypography.label.copyWith(color: deleteLabelColor(states)),
        ),
        animationDuration: EnvoyMotion.stateChange,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (_deleting) ...[
            SizedBox(
              width: EnvoySpacing.iconSm,
              height: EnvoySpacing.iconSm,
              child: CircularProgressIndicator(
                strokeWidth: EnvoyFocus.ringWidth,
                color: deleteForeground,
              ),
            ),
            const SizedBox(width: EnvoySpacing.space2),
          ],
          Flexible(
            child: Text(
              _deleting
                  ? AppStrings.deletingMemory
                  : AppStrings.deleteMemoryAction,
              overflow: TextOverflow.ellipsis,
              softWrap: false,
            ),
          ),
        ],
      ),
    );

    return EnvoyCard(
      borderColor: colors.outline,
      borderOpacity: EnvoyOpacity.borderStrong,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  AppStrings.editMemoryHeading,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
              ),
              const SizedBox(width: EnvoySpacing.space2),
              const EnvoyPill(
                label: AppStrings.memoryInPlacePill,
                tone: EnvoyPillTone.primary,
              ),
            ],
          ),
          const SizedBox(height: EnvoySpacing.space4),
          EnvoyInputField(
            label: AppStrings.memoryLabelField,
            fieldKey: const ValueKey('memory-label'),
            controller: _label,
            enabled: !busy && !_offline,
            autocorrect: false,
            errorText: _fieldError,
          ),
          const SizedBox(height: EnvoySpacing.space3),
          EnvoyInputField(
            label: AppStrings.memoryDetailField,
            fieldKey: const ValueKey('memory-detail'),
            controller: _detail,
            enabled: !busy && !_offline,
            maxLines: 4,
          ),
          const SizedBox(height: EnvoySpacing.space4),
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < EnvoySizes.motionPanelMaxWidth) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    saveButton,
                    const SizedBox(height: EnvoySpacing.space2),
                    deleteButton,
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: saveButton),
                  const SizedBox(width: EnvoySpacing.space3),
                  Expanded(child: deleteButton),
                ],
              );
            },
          ),
          if (_editorError != null) ...[
            const SizedBox(height: EnvoySpacing.space3),
            EnvoyFeedbackStrip(
              kind: EnvoyFeedbackKind.error,
              message: _editorError!,
              onRetry: busy ? null : _saveCorrection,
            ),
          ],
        ],
      ),
    );
  }
}
