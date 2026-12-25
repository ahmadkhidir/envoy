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

  /// Gate reason labels (ApprovalRequest.approvalReason, C-041 rev1;
  /// FEAT-007): the server provides the reason, the client only maps
  /// the enum to copy.
  String _reasonLabel(ApprovalRequestApprovalReason reason) => switch (reason) {
    ApprovalRequestApprovalReason.highRisk => AppStrings.approvalReasonHighRisk,
    ApprovalRequestApprovalReason.overSpendLimit =>
      AppStrings.approvalReasonOverSpendLimit,
    ApprovalRequestApprovalReason.contract => AppStrings.approvalReasonContract,
  };

  Widget _sheetHandle(EnvoyColors colors) {
    return Center(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.neutral300,
          borderRadius: BorderRadius.circular(EnvoyRadii.full),
        ),
        child: const SizedBox(
          width: EnvoySizes.sheetHandleWidth,
          height: EnvoySpacing.space1,
        ),
      ),
    );
  }

  Widget _sheetSurfaceBox(EnvoyColors colors, {required Widget child}) {
    return Material(
      color: colors.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(EnvoyRadii.md),
        side: BorderSide(
          color: colors.outline.withValues(alpha: EnvoyOpacity.borderStrong),
          width: EnvoyStroke.hairline,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(EnvoySpacing.space4),
        child: child,
      ),
    );
  }

  Widget _sheetDetailRow(BuildContext context, String label, String value) {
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
              style: EnvoyTypography.label.copyWith(color: colors.onSurface),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openRequest(ListApprovalRequestsResponseItem request) async {
    ListApprovalRequestsResponseItem current = request;
    bool busy = false;
    bool loading = true;
    String? sheetError;
    String? executionNote;
    String? targetAccount;
    String? actionDetails;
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

            /// Resolve the linked connected action (C-047) and its
            /// target account (C-044) for the decision sheet. This is
            /// supporting detail: a failure leaves the exact request
            /// and its decision path intact.
            Future<void> loadLinkedAction() async {
              try {
                final api = ref.read(apiProvider);
                final actions = await api.listConnectedActions();
                ListConnectedActionsResponseItem? linked;
                for (final action in actions) {
                  if (action.approvalRequestId == request.id) {
                    linked = action;
                    break;
                  }
                }
                if (linked == null) return;
                String? accountLabel;
                try {
                  final accounts = await api.listConnectedAccounts();
                  for (final account in accounts) {
                    if (account.id == linked.connectedAccountId) {
                      final provider =
                          account.provider == ConnectedAccountProvider.google
                          ? AppStrings.providerGoogle
                          : AppStrings.providerMicrosoft;
                      accountLabel =
                          '${account.providerAccountLabel} · $provider';
                      break;
                    }
                  }
                } catch (_) {
                  // Account label is optional when the read fails.
                }
                refresh(() {
                  targetAccount = accountLabel;
                  actionDetails = linked!.targetSummary;
                });
              } catch (_) {
                // Supporting detail only; keep the exact request visible.
              }
            }

            Future<void> loadFresh() async {
              try {
                final fresh = await ref
                    .read(approvalsProvider.notifier)
                    .getRequest(request.id);
                refresh(() {
                  current = fresh;
                  loading = false;
                  sheetError = null;
                });
                await loadLinkedAction();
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

            final denyButton = OutlinedButton(
              onPressed: (busy || _offline || loading)
                  ? null
                  : () => decide(ApprovalRequestStatus.denied),
              style: OutlinedButton.styleFrom(
                backgroundColor: colors.surface,
                foregroundColor: colors.danger,
                side: BorderSide(
                  color: colors.danger.withValues(
                    alpha: EnvoyOpacity.borderSubtle,
                  ),
                  width: EnvoyStroke.hairline,
                ),
                minimumSize: const Size(
                  EnvoySpacing.controlTouchMin,
                  EnvoySpacing.controlPrimary,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: EnvoySpacing.space4,
                  vertical: EnvoySpacing.space2,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(EnvoyRadii.md),
                ),
                textStyle: EnvoyTypography.label.copyWith(color: colors.danger),
              ),
              child: const Text(AppStrings.denyAction),
            );

            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(EnvoySpacing.space5),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _sheetHandle(colors),
                    const SizedBox(height: EnvoySpacing.space4),
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: EnvoyPill(
                        label: AppStrings.approvalSheetPill,
                        tone: EnvoyPillTone.primary,
                        icon: Icons.fact_check_outlined,
                      ),
                    ),
                    const SizedBox(height: EnvoySpacing.space2),
                    Text(
                      AppStrings.approvalSheetHeading,
                      style: textTheme.headlineMedium,
                    ),
                    const SizedBox(height: EnvoySpacing.space2),
                    Text(
                      AppStrings.approvalSheetBody,
                      style: EnvoyTypography.caption.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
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
                              color: colors.primary,
                            ),
                          ),
                          const SizedBox(width: EnvoySpacing.space2),
                          Text(
                            AppStrings.approvalsLoading,
                            style: EnvoyTypography.caption.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      )
                    else ...[
                      _sheetSurfaceBox(
                        colors,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              current.actionSummary,
                              style: EnvoyTypography.bodyLg.copyWith(
                                color: colors.onSurface,
                              ),
                            ),
                            const SizedBox(height: EnvoySpacing.space2),
                            Text(
                              AppStrings.approvalRequestedBy(
                                current.requesterDisplayName,
                              ),
                              style: EnvoyTypography.caption.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: EnvoySpacing.space3),
                            Divider(
                              height: EnvoySpacing.space1,
                              color: colors.outline.withValues(
                                alpha: EnvoyOpacity.borderSubtle,
                              ),
                            ),
                            const SizedBox(height: EnvoySpacing.space3),
                            _sheetDetailRow(
                              context,
                              AppStrings.approvalCounterpartyLabel,
                              current.counterpartyLabel,
                            ),
                            if (targetAccount != null)
                              _sheetDetailRow(
                                context,
                                AppStrings.approvalTargetAccountLabel,
                                targetAccount!,
                              ),
                            _sheetDetailRow(
                              context,
                              AppStrings.approvalActionLabel,
                              _requestKind(current),
                            ),
                            if (actionDetails != null &&
                                actionDetails!.trim().isNotEmpty &&
                                actionDetails != current.actionSummary)
                              _sheetDetailRow(
                                context,
                                AppStrings.approvalDetailsLabel,
                                actionDetails!,
                              ),
                            if (amount != null)
                              _sheetDetailRow(
                                context,
                                AppStrings.approvalAmountLabel,
                                amount,
                              ),
                            if (current.approvalReason != null)
                              _sheetDetailRow(
                                context,
                                AppStrings.approvalGateReasonLabel,
                                _reasonLabel(current.approvalReason!),
                              ),
                            _sheetDetailRow(
                              context,
                              AppStrings.approvalRequestedLabel,
                              date,
                            ),
                            const SizedBox(height: EnvoySpacing.space1),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: decidedStatus == null
                                  ? const EnvoyPill(
                                      label: AppStrings.pendingApprovalPill,
                                      tone: EnvoyPillTone.warning,
                                      icon: Icons.hourglass_top,
                                    )
                                  : EnvoyPill(
                                      label:
                                          decidedStatus ==
                                              ApprovalRequestStatus.approved
                                          ? AppStrings.approveAction
                                          : AppStrings.denyAction,
                                      tone:
                                          decidedStatus ==
                                              ApprovalRequestStatus.approved
                                          ? EnvoyPillTone.success
                                          : EnvoyPillTone.danger,
                                      icon:
                                          decidedStatus ==
                                              ApprovalRequestStatus.approved
                                          ? Icons.check_circle_outline
                                          : Icons.block,
                                    ),
                            ),
                          ],
                        ),
                      ),
                      if (current.approvalReason ==
                          ApprovalRequestApprovalReason.overSpendLimit) ...[
                        const SizedBox(height: EnvoySpacing.space3),
                        const EnvoyFeedbackStrip(
                          kind: EnvoyFeedbackKind.warning,
                          message: AppStrings.approvalSpendLimitWarning,
                        ),
                      ],
                      if (executionNote != null) ...[
                        const SizedBox(height: EnvoySpacing.space3),
                        EnvoyFeedbackStrip(
                          kind: EnvoyFeedbackKind.info,
                          message: executionNote!,
                        ),
                      ],
                    ],
                    if (_offline && sheetError == null) ...[
                      const SizedBox(height: EnvoySpacing.space4),
                      const EnvoyFeedbackStrip(
                        kind: EnvoyFeedbackKind.warning,
                        message: AppStrings.approvalsOfflineBanner,
                      ),
                    ],
                    if (sheetError != null) ...[
                      const SizedBox(height: EnvoySpacing.space4),
                      EnvoyFeedbackStrip(
                        kind: _offline
                            ? EnvoyFeedbackKind.warning
                            : EnvoyFeedbackKind.error,
                        message: sheetError!,
                        onRetry: busy ? null : loadFresh,
                      ),
                    ],
                    const SizedBox(height: EnvoySpacing.space4),
                    if (decidedStatus == null && !loading) ...[
                      EnvoyButton(
                        label: busy
                            ? AppStrings.decidingAction
                            : AppStrings.approveAction,
                        expand: true,
                        loading: busy,
                        onPressed: (busy || _offline)
                            ? null
                            : () => decide(ApprovalRequestStatus.approved),
                      ),
                      const SizedBox(height: EnvoySpacing.space2),
                      Row(
                        children: [
                          Expanded(child: denyButton),
                          const SizedBox(width: EnvoySpacing.space2),
                          Expanded(
                            child: EnvoyButton(
                              variant: EnvoyButtonVariant.secondary,
                              label: AppStrings.cancelDecisionAction,
                              expand: true,
                              onPressed: busy
                                  ? null
                                  : () => Navigator.of(sheetContext).pop(),
                            ),
                          ),
                        ],
                      ),
                    ] else if (decidedStatus != null)
                      EnvoyButton(
                        label: AppStrings.closeAction,
                        expand: true,
                        onPressed: () => Navigator.of(sheetContext).pop(),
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

  /// Composed loading holding state over the approval-request list
  /// region (screens/08-approvals.md loading row; issues #114/#127):
  /// real list header and request-shaped skeleton cards with the
  /// progress status attached to the region.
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
                AppStrings.pendingRequestsHeading,
                style: textTheme.headlineSmall,
              ),
            ),
          ],
        ),
        const SizedBox(height: EnvoySpacing.space3),
        Semantics(
          liveRegion: true,
          label: AppStrings.approvalsLoading,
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
                  AppStrings.approvalsLoading,
                  style: EnvoyTypography.caption.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: EnvoySpacing.space3),
        for (var i = 0; i < 2; i++) ...[
          EnvoyCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _skeletonBar(
                  colors,
                  widthFactor: 0.45,
                  height: EnvoySpacing.space4,
                ),
                const SizedBox(height: EnvoySpacing.space2),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _skeletonBar(
                            colors,
                            widthFactor: 0.9,
                            height: EnvoySpacing.space3,
                          ),
                          const SizedBox(height: EnvoySpacing.space2),
                          _skeletonBar(
                            colors,
                            widthFactor: 0.6,
                            height: EnvoySpacing.space3,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: EnvoySpacing.space3),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.outline.withValues(
                          alpha: EnvoyOpacity.focusRing,
                        ),
                        borderRadius: BorderRadius.circular(EnvoyRadii.full),
                      ),
                      child: const SizedBox(
                        width: EnvoySpacing.space8,
                        height: EnvoySpacing.space4,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: EnvoySpacing.space3),
                _skeletonBar(
                  colors,
                  widthFactor: 0.8,
                  height: EnvoySpacing.space2,
                ),
                const SizedBox(height: EnvoySpacing.space2),
                _skeletonBar(
                  colors,
                  widthFactor: 0.65,
                  height: EnvoySpacing.space2,
                ),
              ],
            ),
          ),
          if (i < 1) const SizedBox(height: EnvoySpacing.space3),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    final async = ref.watch(approvalsProvider);
    final all = async.value;
    final pending =
        all?.where((r) => r.status == ApprovalRequestStatus.pending).toList() ??
        const <ListApprovalRequestsResponseItem>[];
    final sessionExpired =
        async.error is EnvoyApiException &&
        (async.error as EnvoyApiException).isUnauthorized;
    final loadFailed = async.hasError && all == null;
    final offlineInitialLoad = loadFailed && _offline;

    return EnvoyAppShell(
      title: AppStrings.approvalsTitle,
      activeTab: EnvoyShellTab.approvals,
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
              AppStrings.approvalsIntro,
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
                message: AppStrings.approvalsOfflineBanner,
                onRetry: async.isLoading ? null : _reload,
              ),
              const SizedBox(height: EnvoySpacing.space4),
            ],
            if (sessionExpired)
              _sessionExpired()
            else if (async.isLoading && all == null)
              _loading(colors)
            else if (offlineInitialLoad)
              const SizedBox.shrink()
            else if (loadFailed)
              EnvoyFeedbackStrip(
                kind: EnvoyFeedbackKind.error,
                message: AppStrings.approvalsLoadError,
                onRetry: _reload,
              )
            else if (pending.isEmpty)
              _emptyCard(colors)
            else ...[
              _listHeader(pending.length, colors),
              const SizedBox(height: EnvoySpacing.space3),
              for (var i = 0; i < pending.length; i++) ...[
                _requestRow(pending[i], colors),
                if (i < pending.length - 1)
                  const SizedBox(height: EnvoySpacing.space3),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _listHeader(int count, EnvoyColors colors) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Text(
            AppStrings.pendingRequestsHeading,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
        ),
        const SizedBox(width: EnvoySpacing.space2),
        Text(
          AppStrings.pendingCount(count),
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
            style: EnvoyTypography.body.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: EnvoySpacing.space4),
          EnvoyButton(
            label: AppStrings.openActionLogFromApprovals,
            expand: true,
            onPressed: () => context.push(AppRoutes.actionLog),
          ),
        ],
      ),
    );
  }

  String _requestKind(ListApprovalRequestsResponseItem request) {
    final type = _actionTypeLabel(request.actionType);
    final category = _categoryLabel(request.actionCategory);
    if (type.toLowerCase() == category.toLowerCase() ||
        request.actionType == ApprovalRequestActionType.purchase ||
        request.actionCategory == ApprovalRequestActionCategory.purchases) {
      return type;
    }
    return '$type · $category';
  }

  Widget _requestRow(
    ListApprovalRequestsResponseItem request,
    EnvoyColors colors,
  ) {
    final amount = request.amountMinor == null
        ? null
        : AppStrings.formatAmount(request.amountMinor!, request.amountCurrency);
    final kind = _requestKind(request);
    final reason = request.approvalReason == null
        ? null
        : _reasonLabel(request.approvalReason!);
    final badgeLabel = reason == null
        ? kind
        : AppStrings.approvalKindWithReason(kind, reason);
    // One affordance per card: the whole card opens the request, with a
    // trailing chevron as the indicator (no duplicate action button).
    // Stitch screen 08: category/gate-reason pill, heading with the
    // amount prominent beside it, counterparty, and requester line.
    return EnvoyCard(
      variant: EnvoyCardVariant.interactive,
      onTap: _offline ? null : () => _openRequest(request),
      semanticLabel: AppStrings.openApprovalRequestAction,
      borderColor: colors.outline,
      borderOpacity: EnvoyOpacity.borderStrong,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                EnvoyPill(
                  label: badgeLabel,
                  tone: reason == null
                      ? EnvoyPillTone.primary
                      : EnvoyPillTone.warning,
                ),
                const SizedBox(height: EnvoySpacing.space2),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final summary = Text(
                      request.actionSummary,
                      style: EnvoyTypography.heading.copyWith(
                        color: colors.onSurface,
                      ),
                    );
                    final amountText = amount == null
                        ? null
                        : Text(
                            amount,
                            textAlign:
                                constraints.maxWidth <
                                    EnvoySizes.motionPanelMaxWidth
                                ? TextAlign.start
                                : TextAlign.end,
                            style: EnvoyTypography.heading.copyWith(
                              color: colors.onSurface,
                            ),
                          );
                    if (constraints.maxWidth < EnvoySizes.motionPanelMaxWidth) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          summary,
                          if (amountText != null) ...[
                            const SizedBox(height: EnvoySpacing.space1),
                            amountText,
                          ],
                        ],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: summary),
                        if (amountText != null) ...[
                          const SizedBox(width: EnvoySpacing.space2),
                          amountText,
                        ],
                      ],
                    );
                  },
                ),
                const SizedBox(height: EnvoySpacing.space2),
                Text(
                  request.counterpartyLabel,
                  style: EnvoyTypography.body.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: EnvoySpacing.space1),
                Text(
                  AppStrings.approvalRequestedBy(request.requesterDisplayName),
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
    );
  }
}
