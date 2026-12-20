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
    final textTheme = Theme.of(context).textTheme;
    final async = ref.watch(confirmedMemoryProvider);
    final memories = async.value;
    final sessionExpired =
        async.error is EnvoyApiException &&
        (async.error as EnvoyApiException).isUnauthorized;
    final loadFailed = async.hasError && memories == null;
    final offlineInitialLoad = loadFailed && _offline;
    final selected = memories?.where((m) => m.id == _selectedId).firstOrNull;

    return ShellScaffold(
      title: AppStrings.memoryTitle,
      titleWidget: const Row(
        children: [
          Brandmark(size: EnvoySpacing.iconMd),
          SizedBox(width: EnvoySpacing.space2),
          Text(AppStrings.memoryTitle),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_screenMessage != null) ...[
            InlineFeedback(
              kind: InlineFeedbackKind.success,
              message: _screenMessage!,
            ),
            shellSectionGap,
          ],
          if (_offline) ...[
            InlineFeedback(
              kind: InlineFeedbackKind.warning,
              message: AppStrings.memoryOfflineBanner,
              onRetry: async.isLoading ? null : _reload,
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
          else if (async.isLoading && memories == null)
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
                  Text(AppStrings.memoryLoading, style: textTheme.bodyMedium),
                ],
              ),
            )
          else if (offlineInitialLoad)
            const SizedBox.shrink()
          else if (loadFailed)
            InlineFeedback(
              kind: InlineFeedbackKind.error,
              message: AppStrings.memoryLoadError,
              onRetry: _reload,
            )
          else if (memories != null && memories.isEmpty)
            _emptyCard(colors)
          else if (memories != null) ...[
            Text(
              AppStrings.selectMemoryHint,
              style: textTheme.bodyMedium?.copyWith(
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(height: EnvoySpacing.space3),
            for (final memory in memories) ...[
              _memoryRow(memory, colors, selected: selected?.id == memory.id),
              const SizedBox(height: EnvoySpacing.space3),
            ],
            if (selected != null) _editorCard(selected, colors),
          ],
          shellSectionGap,
          DestinationList(
            links: const [
              (
                label: AppStrings.agentControlsTitle,
                route: AppRoutes.agentControls,
              ),
              (label: AppStrings.newSessionTitle, route: AppRoutes.newSession),
            ],
          ),
        ],
      ),
    );
  }

  Widget _emptyCard(EnvoyColors colors) {
    final textTheme = Theme.of(context).textTheme;
    return EnvoyCard(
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
            style: textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: EnvoySpacing.space4),
          FilledButton(
            onPressed: () => context.push(AppRoutes.newSession),
            child: const Text(AppStrings.startSessionFromMemory),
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
    final textTheme = Theme.of(context).textTheme;
    final date = MaterialLocalizations.of(context)
        .formatMediumDate(memory.updatedAt);
    return InkWell(
      onTap: _offline ? null : () => _select(memory),
      borderRadius: BorderRadius.circular(EnvoyRadii.md),
      child: EnvoyCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(memory.label, style: textTheme.labelLarge),
                ),
                if (selected)
                  StatusPill(
                    label: AppStrings.editingMemoryHeading,
                    icon: Icons.edit_outlined,
                    background: colors.lagoon100,
                    foreground: colors.lagoon900,
                  ),
              ],
            ),
            const SizedBox(height: EnvoySpacing.space1),
            Text(memory.detailText, style: textTheme.bodyMedium),
            const SizedBox(height: EnvoySpacing.space1),
            Text(
              '${AppStrings.yourPersonalAgent} · $date',
              style: textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Widget _editorCard(ConfirmedMemory memory, EnvoyColors colors) {
    final textTheme = Theme.of(context).textTheme;
    final busy = _saving || _deleting;
    return EnvoyCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(AppStrings.editingMemoryHeading, style: textTheme.titleSmall),
          const SizedBox(height: EnvoySpacing.space3),
          TextField(
            key: const ValueKey('memory-label'),
            controller: _label,
            enabled: !busy && !_offline,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: AppStrings.memoryLabelField,
              errorText: _fieldError,
            ),
          ),
          const SizedBox(height: EnvoySpacing.space3),
          TextField(
            key: const ValueKey('memory-detail'),
            controller: _detail,
            enabled: !busy && !_offline,
            minLines: 2,
            maxLines: 5,
            decoration: const InputDecoration(
              labelText: AppStrings.memoryDetailField,
            ),
          ),
          const SizedBox(height: EnvoySpacing.space3),
          FilledButton(
            onPressed: (busy || _offline) ? null : _saveCorrection,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (_saving) ...[
                  SizedBox(
                    width: EnvoySpacing.iconSm,
                    height: EnvoySpacing.iconSm,
                    child: CircularProgressIndicator(
                      strokeWidth: EnvoyFocus.ringWidth,
                      color: colors.lagoon100,
                    ),
                  ),
                  const SizedBox(width: EnvoySpacing.space2),
                ],
                Flexible(
                  child: Text(
                    _saving
                        ? AppStrings.savingCorrection
                        : AppStrings.saveCorrectionAction,
                    overflow: TextOverflow.ellipsis,
                    softWrap: false,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: EnvoySpacing.space2),
          OutlinedButton(
            onPressed: (busy || _offline) ? null : () => _delete(memory),
            style: OutlinedButton.styleFrom(
              foregroundColor: colors.danger900,
              minimumSize: const Size(
                EnvoySpacing.controlTouchMin,
                EnvoySpacing.controlPrimary,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(EnvoyRadii.md),
              ),
            ),
            child: Text(
              _deleting
                  ? AppStrings.deletingMemory
                  : AppStrings.deleteMemoryAction,
            ),
          ),
          if (_editorError != null) ...[
            const SizedBox(height: EnvoySpacing.space3),
            InlineFeedback(
              kind: InlineFeedbackKind.error,
              message: _editorError!,
              onRetry: busy ? null : _saveCorrection,
            ),
          ],
        ],
      ),
    );
  }
}
