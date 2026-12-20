// Screen 08: Approvals — route `/approvals`
// (docs/Envoy/screens/08-approvals.md). Visual Focus: Pending
// approval request list owns the screen; the decision sheet blocks
// only while one request is open. Wired to C-041..C-043
// (FEAT-007): list, open one exact request, approve/deny with the
// error inside the sheet (request stays pending, no action
// proceeds without a saved decision). The execution-result notice
// reads C-047. Empty state renders the regenerated
// no-approval-requests-route illustration. Server state in
// `approvalsProvider` (ADR-004).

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

class ApprovalsScreen extends ConsumerStatefulWidget {
  const ApprovalsScreen({super.key});

  @override
  ConsumerState<ApprovalsScreen> createState() => _ApprovalsScreenState();
}

class _ApprovalsScreenState extends ConsumerState<ApprovalsScreen> {
  bool _offlineOverride = false;
  String? _screenMessage;

  bool get _offline =>
      _offlineOverride ||
      ref.read(approvalsProvider).error is EnvoyOfflineException;

  Future<void> _reload() async {
    await ref.read(approvalsProvider.notifier).reload();
    if (!mounted) return;
    final error = ref.read(approvalsProvider.notifier).lastReloadError;
    setState(() => _offlineOverride = error is EnvoyOfflineException);
  }

  String _actionTypeLabel(ApprovalRequestActionType type) => switch (type) {
    ApprovalRequestActionType.email => AppStrings.actionEmail,
    ApprovalRequestActionType.calendar => AppStrings.actionCalendar,
    ApprovalRequestActionType.purchase => AppStrings.actionPurchase,
    ApprovalRequestActionType.contract => AppStrings.actionContract,
    ApprovalRequestActionType.other => AppStrings.actionOther,
  };

  String _categoryLabel(
    ApprovalRequestActionCategory category,
  ) => switch (category) {
    ApprovalRequestActionCategory.messaging => AppStrings.categoryMessaging,
    ApprovalRequestActionCategory.scheduling => AppStrings.categoryScheduling,
    ApprovalRequestActionCategory.dataSharing => AppStrings.categoryDataSharing,
    ApprovalRequestActionCategory.purchases => AppStrings.categoryPurchases,
  };

  Future<void> _openRequest(ApprovalRequest request) async {
    ApprovalRequest current = request;
    bool busy = false;
    bool loading = true;
    String? sheetError;
    String? executionNote;
    ApprovalRequestStatus? decidedStatus;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, refresh) {
            final colors = context.envoyColors;
            final textTheme = Theme.of(context).textTheme;

            Future<void> loadFresh() async {
              try {
                final fresh = await ref
                    .read(approvalsProvider.notifier)
                    .getRequest(request.id);
                refresh(() {
                  current = fresh;
                  loading = false;
                });
              } on EnvoyOfflineException {
                if (!mounted) return;
                setState(() => _offlineOverride = true);
                refresh(() {
                  loading = false;
                  sheetError = AppStrings.approvalsOfflineBanner;
                });
              } on EnvoyApiException {
                refresh(() {
                  loading = false;
                  sheetError = AppStrings.approvalsLoadError;
                });
              }
            }

            // First frame: fetch the exact request (C-042).
            if (loading && sheetError == null && !busy) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (sheetContext.mounted) loadFresh();
              });
            }

            Future<void> decide(ApprovalRequestStatus status) async {
              if (busy || _offline) return;
              refresh(() {
                busy = true;
                sheetError = null;
              });
              try {
                final decided = await ref
                    .read(approvalsProvider.notifier)
                    .decide(request.id, status);
                if (!mounted) return;
                setState(() {
                  _offlineOverride = false;
                  _screenMessage = status == ApprovalRequestStatus.approved
                      ? AppStrings.decisionSavedApproved
                      : AppStrings.decisionSavedDenied;
                });
                refresh(() {
                  busy = false;
                  current = decided;
                  decidedStatus = status;
                });
                if (status == ApprovalRequestStatus.approved) {
                  try {
                    final action = await ref
                        .read(approvalsProvider.notifier)
                        .executionFor(request.id);
                    refresh(() {
                      executionNote = switch (action?.status) {
                        ConnectedActionStatus.executed =>
                          AppStrings.executionCompletedNote,
                        ConnectedActionStatus.failed =>
                          AppStrings.executionFailedNote,
                        ConnectedActionStatus.unknown =>
                          AppStrings.executionUnknownNote,
                        _ => AppStrings.executionPendingNote,
                      };
                    });
                  } catch (_) {
                    refresh(
                      () => executionNote = AppStrings.executionPendingNote,
                    );
                  }
                }
              } on EnvoyOfflineException {
                if (!mounted) return;
                setState(() => _offlineOverride = true);
                refresh(() {
                  busy = false;
                  sheetError = AppStrings.decisionOffline;
                });
              } on EnvoyApiException {
                refresh(() {
                  busy = false;
                  sheetError = AppStrings.decisionError;
                });
              }
            }

            final amount = current.amountMinor == null
                ? null
                : AppStrings.formatAmount(
                    current.amountMinor!,
                    current.amountCurrency,
                  );
            final date = MaterialLocalizations.of(context)
                .formatMediumDate(current.createdAt);

            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(EnvoySpacing.space5),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.border,
                          borderRadius: BorderRadius.circular(EnvoyRadii.full),
                        ),
                        child: const SizedBox(
                          width: EnvoySizes.sheetHandleWidth,
                          height: EnvoySpacing.space1,
                        ),
                      ),
                    ),
                    const SizedBox(height: EnvoySpacing.space4),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            AppStrings.approvalSheetHeading,
                            style: textTheme.headlineMedium,
                          ),
                        ),
                        IconButton(
                          tooltip: AppStrings.closeAction,
                          onPressed: busy
                              ? null
                              : () => Navigator.of(sheetContext).pop(),
                          icon: const Icon(
                            Icons.close,
                            size: EnvoySpacing.iconSm,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: EnvoySpacing.space2),
                    Text(
                      AppStrings.approvalSheetBody,
                      style: textTheme.bodySmall,
                    ),
                    const SizedBox(height: EnvoySpacing.space4),
                    if (loading)
                      Row(
                        children: [
                          SizedBox(
                            width: EnvoySpacing.iconSm,
                            height: EnvoySpacing.iconSm,
                            child: CircularProgressIndicator(
                              strokeWidth: EnvoyFocus.ringWidth,
                              color: colors.lagoon700,
                            ),
                          ),
                          const SizedBox(width: EnvoySpacing.space2),
                          Text(
                            AppStrings.approvalsLoading,
                            style: textTheme.bodySmall,
                          ),
                        ],
                      )
                    else ...[
                      Text(current.actionSummary, style: textTheme.bodyLarge),
                      const SizedBox(height: EnvoySpacing.space3),
                      _detailRow(
                        context,
                        AppStrings.actionOther,
                        '${_actionTypeLabel(current.actionType)} · ${_categoryLabel(current.actionCategory)}',
                      ),
                      _detailRow(
                        context,
                        AppStrings.yourPersonalAgent,
                        current.counterpartyLabel,
                      ),
                      if (amount != null)
                        _detailRow(
                          context,
                          AppStrings.categoryPurchases,
                          amount,
                        ),
                      _detailRow(context, AppStrings.sessionStarted(''), date),
                      const SizedBox(height: EnvoySpacing.space3),
                      if (decidedStatus != null)
                        StatusPill(
                          label: decidedStatus == ApprovalRequestStatus.approved
                              ? AppStrings.approveAction
                              : AppStrings.denyAction,
                          icon: decidedStatus == ApprovalRequestStatus.approved
                              ? Icons.check_circle_outline
                              : Icons.block,
                          background:
                              decidedStatus == ApprovalRequestStatus.approved
                              ? colors.success100
                              : colors.danger100,
                          foreground:
                              decidedStatus == ApprovalRequestStatus.approved
                              ? colors.success900
                              : colors.danger900,
                        )
                      else
                        StatusPill(
                          label: AppStrings.pendingApprovalPill,
                          icon: Icons.hourglass_top,
                          background: colors.warning100,
                          foreground: colors.warning900,
                        ),
                      if (executionNote != null) ...[
                        const SizedBox(height: EnvoySpacing.space3),
                        InlineFeedback(
                          kind: InlineFeedbackKind.info,
                          message: executionNote!,
                        ),
                      ],
                    ],
                    if (sheetError != null) ...[
                      const SizedBox(height: EnvoySpacing.space4),
                      InlineFeedback(
                        kind: InlineFeedbackKind.error,
                        message: sheetError!,
                        onRetry: busy ? null : loadFresh,
                      ),
                    ],
                    const SizedBox(height: EnvoySpacing.space4),
                    if (decidedStatus == null && !loading) ...[
                      FilledButton(
                        onPressed: (busy || _offline)
                            ? null
                            : () => decide(ApprovalRequestStatus.approved),
                        child: Text(
                          busy
                              ? AppStrings.decidingAction
                              : AppStrings.approveAction,
                        ),
                      ),
                      const SizedBox(height: EnvoySpacing.space2),
                      OutlinedButton(
                        onPressed: (busy || _offline)
                            ? null
                            : () => decide(ApprovalRequestStatus.denied),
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
                        child: const Text(AppStrings.denyAction),
                      ),
                      const SizedBox(height: EnvoySpacing.space2),
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => Navigator.of(sheetContext).pop(),
                        child: const Text(AppStrings.cancelDecisionAction),
                      ),
                    ] else if (decidedStatus != null)
                      FilledButton(
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        child: const Text(AppStrings.closeAction),
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _detailRow(BuildContext context, String label, String value) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: EnvoySpacing.space2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: EnvoySizes.contentMaxWidth / 4,
            child: Text(label, style: textTheme.bodySmall),
          ),
          Expanded(child: Text(value, style: textTheme.bodyMedium)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    final textTheme = Theme.of(context).textTheme;
    final async = ref.watch(approvalsProvider);
    final all = async.value;
    final pending =
        all?.where((r) => r.status == ApprovalRequestStatus.pending).toList() ??
        const <ApprovalRequest>[];
    final sessionExpired =
        async.error is EnvoyApiException &&
        (async.error as EnvoyApiException).isUnauthorized;
    final loadFailed = async.hasError && all == null;
    final offlineInitialLoad = loadFailed && _offline;

    return ShellScaffold(
      title: AppStrings.approvalsTitle,
      titleWidget: const Row(
        children: [
          Brandmark(size: EnvoySpacing.iconMd),
          SizedBox(width: EnvoySpacing.space2),
          Text(AppStrings.approvalsTitle),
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
              message: AppStrings.approvalsOfflineBanner,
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
          else if (async.isLoading && all == null)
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
                    AppStrings.approvalsLoading,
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
              message: AppStrings.approvalsLoadError,
              onRetry: _reload,
            )
          else if (pending.isEmpty)
            _emptyCard(colors)
          else
            for (final request in pending) ...[
              _requestRow(request, colors),
              const SizedBox(height: EnvoySpacing.space3),
            ],
          shellSectionGap,
          DestinationList(
            links: const [
              (label: AppStrings.actionLogTitle, route: AppRoutes.actionLog),
              (label: AppStrings.newThreadTitle, route: AppRoutes.newThread),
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
                  'assets/no-approval-requests-route/'
                  'no_approval_requests_route_light.png',
              darkAsset:
                  'assets/no-approval-requests-route/'
                  'no_approval_requests_route_dark.png',
              semanticLabel: AppStrings.noApprovalRequestsSemantics,
              maxWidth: EnvoySizes.emptyIllustrationMaxWidth,
            ),
          ),
          const SizedBox(height: EnvoySpacing.space4),
          Text(
            AppStrings.approvalsEmptyHeading,
            textAlign: TextAlign.center,
            style: textTheme.headlineSmall,
          ),
          const SizedBox(height: EnvoySpacing.space2),
          Text(
            AppStrings.approvalsEmptyBody,
            textAlign: TextAlign.center,
            style: textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: EnvoySpacing.space4),
          FilledButton(
            onPressed: () => context.push(AppRoutes.actionLog),
            child: const Text(AppStrings.openActionLogFromApprovals),
          ),
        ],
      ),
    );
  }

  Widget _requestRow(ApprovalRequest request, EnvoyColors colors) {
    final textTheme = Theme.of(context).textTheme;
    final date = MaterialLocalizations.of(context)
        .formatMediumDate(request.createdAt);
    final amount = request.amountMinor == null
        ? null
        : AppStrings.formatAmount(request.amountMinor!, request.amountCurrency);
    return InkWell(
      onTap: _offline ? null : () => _openRequest(request),
      borderRadius: BorderRadius.circular(EnvoyRadii.md),
      child: EnvoyCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    request.actionSummary,
                    style: textTheme.labelLarge,
                  ),
                ),
                const SizedBox(width: EnvoySpacing.space2),
                StatusPill(
                  label: AppStrings.pendingApprovalPill,
                  icon: Icons.hourglass_top,
                  background: colors.warning100,
                  foreground: colors.warning900,
                ),
              ],
            ),
            const SizedBox(height: EnvoySpacing.space1),
            Text(
              '${_actionTypeLabel(request.actionType)} · ${request.counterpartyLabel}',
              style: textTheme.bodyMedium,
            ),
            if (amount != null) Text(amount, style: textTheme.bodyMedium),
            Text(
              '${AppStrings.yourPersonalAgent} · $date',
              style: textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
