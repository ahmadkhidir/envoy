// Screen 05: Friend Thread — route `/threads/:id`
// (docs/Envoy/screens/05-friend-thread.md). Visual Focus: the thread
// message stream with the acting personal agent named on every agent
// message. Translated from Stitch screen 05 on the shared primitives:
// contextual header (back, purpose, agent count, takeover toggle,
// report/block), participant strip (joined agents + takeover state +
// add participant shortcut), message stream, escalation/status strip,
// Agent Activity Motion working panel naming the negotiating agent,
// and the sticky composer (draft while the agent is active; send after
// owner takeover). Wired to C-025..C-031 (FEAT-004/FEAT-005) and
// C-052/C-012 (FEAT-011). Server state lives in friendThreadProvider;
// this widget owns the composer draft and sheet phase only.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/client/envoy_api.dart';
import '../../data/client/providers.dart';
import '../../data/envoy_models.dart';
import '../../l10n/app_strings.dart';
import '../../routing/app_routes.dart';
import '../../shared/agent_activity_motion.dart';
import '../../shared/shell_scaffold.dart';
import '../../theme/envoy_tokens.dart';
import 'thread_providers.dart';

const _bubbleMaxWidthFactor = 0.9;

/// Server-stamped personal-agent header prefix (C-027, FEAT-005,
/// NFR-025): `<Owner display name>'s personal agent (AI): `.
/// The message header pill renders the disclosure, so the body shows
/// the payload after this one header without repeating the name.
final _stampedAgentHeader = RegExp(r"^.+?'s personal agent \(AI\): ");

/// Narrowest-target header control cap: keeps the takeover control
/// compact so the thread title and agent count stay fully legible;
/// longer labels such as "Return control" wrap inside the button.
const _compactControlMaxWidth = EnvoySpacing.space8 + EnvoySpacing.space5;

class FriendThreadScreen extends ConsumerStatefulWidget {
  const FriendThreadScreen({super.key, required this.threadId});

  final String threadId;

  @override
  ConsumerState<FriendThreadScreen> createState() => _FriendThreadScreenState();
}

class _FriendThreadScreenState extends ConsumerState<FriendThreadScreen> {
  final TextEditingController _composer = TextEditingController();

  bool _offlineOverride = false;
  bool _autoJoinOffered = false;
  bool _joinSheetOpen = false;

  bool _sending = false;
  String? _sendError;
  String? _screenMessage;

  bool _controlBusy = false;
  String? _mutationError;
  ThreadParticipantControlMode? _failedControlMode;

  bool get _isNew => widget.threadId == AppRoutes.newSegment;

  @override
  void dispose() {
    _composer.dispose();
    super.dispose();
  }

  void _markOffline() {
    if (mounted) setState(() => _offlineOverride = true);
  }

  Future<void> _reload() async {
    if (mounted) {
      setState(() {
        _mutationError = null;
        _failedControlMode = null;
      });
    }
    try {
      await ref.read(friendThreadProvider(widget.threadId).notifier).reload();
      if (!mounted) return;
      setState(() => _offlineOverride = false);
    } on EnvoyOfflineException {
      _markOffline();
    } on EnvoyApiException {
      if (!mounted) return;
      setState(() => _mutationError = AppStrings.threadLoadError);
    }
  }

  void _goBack() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.friends);
    }
  }

  // ---- names from participants + consented friendships --------------

  Map<String, String> _counterpartNames(FriendshipsData? data, String myId) {
    final names = <String, String>{};
    if (data == null) return names;
    for (final friendship in data.friendships) {
      final other = friendship.accountAId == myId
          ? friendship.accountBId
          : friendship.accountAId;
      if (other == myId) continue;
      names[other] = friendship.counterpartDisplayName;
    }
    return names;
  }

  ThreadParticipant? _participantForMessage(
    ThreadMessage message,
    FriendThreadData data,
  ) {
    if (message.senderKind == ThreadMessageSenderKind.personalAgent) {
      for (final participant in data.participants) {
        if (participant.personalAgentId == message.senderPersonalAgentId) {
          return participant;
        }
      }
    }
    for (final participant in data.participants) {
      if (participant.accountId == message.senderAccountId) return participant;
    }
    return null;
  }

  String _agentLabelFor(
    ThreadParticipant? participant,
    FriendThreadData data,
    Map<String, String> names, {
    String? fallbackAgentId,
  }) {
    if (participant != null) {
      if (participant.accountId == data.myAccountId) {
        return AppStrings.threadOwnAgentLabel;
      }
      final name = names[participant.accountId];
      if (name != null) return AppStrings.friendAgentName(name);
      return AppStrings.personalAgentFallbackLabel(participant.personalAgentId);
    }
    return AppStrings.personalAgentFallbackLabel(fallbackAgentId ?? '');
  }

  String _agentLabelForParticipant(
    ThreadParticipant participant,
    FriendThreadData data,
    Map<String, String> names,
  ) {
    return _agentLabelFor(participant, data, names);
  }

  String _ownerLabelFor(
    String accountId,
    FriendThreadData data,
    Map<String, String> names,
  ) {
    if (accountId == data.myAccountId) return AppStrings.threadOwnerSelfPill;
    final name = names[accountId];
    if (name != null) return AppStrings.threadOwnerPill(name);
    return AppStrings.threadOwnerPill(accountId);
  }

  String _ownerNameFor(
    String accountId,
    FriendThreadData data,
    Map<String, String> names,
  ) {
    if (accountId == data.myAccountId) return AppStrings.youLabel;
    final name = names[accountId];
    if (name != null) return AppStrings.firstName(name);
    return accountId;
  }

  String _participantStripLabel(
    ThreadParticipant participant,
    FriendThreadData data,
    Map<String, String> names,
  ) {
    final takenOver =
        participant.controlMode == ThreadParticipantControlMode.ownerTakeover;
    if (participant.accountId == data.myAccountId) {
      return takenOver
          ? AppStrings.threadOwnAgentPausedState
          : AppStrings.threadOwnAgentActiveState;
    }
    final name = names[participant.accountId];
    if (name == null) {
      return takenOver
          ? AppStrings.threadAgentPausedFallback
          : AppStrings.threadAgentActiveFallback;
    }
    return takenOver
        ? AppStrings.friendAgentTakeoverState(name)
        : AppStrings.friendAgentActiveState(name);
  }

  String _negotiatingAgentLabel(
    FriendThreadData data,
    Map<String, String> names,
  ) {
    final active = data.participants.where(
      (p) =>
          p.joiningStatus == ThreadParticipantJoiningStatus.confirmed &&
          p.controlMode == ThreadParticipantControlMode.agentActive,
    );
    if (active.isEmpty) return '';
    final nonOwn = active.where((p) => p.accountId != data.myAccountId);
    final chosen = nonOwn.isNotEmpty ? nonOwn.first : active.first;
    return _agentLabelForParticipant(chosen, data, names);
  }

  // ---- takeover / return control (C-030) ---------------------------

  Future<void> _setControlMode(ThreadParticipantControlMode mode) async {
    if (_controlBusy || _offlineOverride) return;
    setState(() {
      _controlBusy = true;
      _mutationError = null;
      _failedControlMode = null;
      _screenMessage = null;
    });
    try {
      await ref
          .read(friendThreadProvider(widget.threadId).notifier)
          .setControlMode(mode);
      if (!mounted) return;
      setState(() {
        _controlBusy = false;
        _offlineOverride = false;
      });
    } on EnvoyOfflineException {
      if (!mounted) return;
      setState(() {
        _controlBusy = false;
        _offlineOverride = true;
        _mutationError = AppStrings.threadMutationError;
        _failedControlMode = mode;
      });
    } on EnvoyApiException {
      if (!mounted) return;
      setState(() {
        _controlBusy = false;
        _mutationError = AppStrings.threadMutationError;
        _failedControlMode = mode;
      });
    }
  }

  // ---- send owner takeover message (C-029) -------------------------

  Future<void> _send() async {
    final data = ref.read(friendThreadProvider(widget.threadId)).value;
    final body = _composer.text.trim();
    if (_sending || _offlineOverride || body.isEmpty) return;
    if (data == null ||
        data.myParticipant?.controlMode !=
            ThreadParticipantControlMode.ownerTakeover) {
      return;
    }
    setState(() {
      _sending = true;
      _sendError = null;
      _screenMessage = null;
    });
    try {
      await ref
          .read(friendThreadProvider(widget.threadId).notifier)
          .sendMessage(body);
      if (!mounted) return;
      setState(() {
        _sending = false;
        _offlineOverride = false;
      });
      _composer.clear();
    } on EnvoyOfflineException {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _offlineOverride = true;
        _sendError = AppStrings.threadSendError;
      });
    } on EnvoyApiException {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _sendError = AppStrings.threadSendError;
      });
    }
  }

  // ---- join confirmation sheet (C-028) -----------------------------

  Future<void> _openJoinSheet(FriendThreadData data) async {
    if (_joinSheetOpen) return;
    _joinSheetOpen = true;
    if (mounted) setState(() {});
    final names = _counterpartNames(
      ref.read(friendshipsProvider).value,
      data.myAccountId,
    );
    var offline = _offlineOverride;
    var busy = false;
    ThreadParticipantJoiningStatus? lastStatus;
    ThreadParticipantJoiningStatus? lastSubmitted;
    String? sheetError;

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

            Future<void> decide(ThreadParticipantJoiningStatus status) async {
              if (busy || offline) return;
              lastStatus = status;
              refresh(() {
                busy = true;
                lastSubmitted = status;
                sheetError = null;
              });
              try {
                await ref
                    .read(friendThreadProvider(widget.threadId).notifier)
                    .decideJoining(status);
                if (!mounted) return;
                setState(() {
                  _offlineOverride = false;
                  _screenMessage =
                      status == ThreadParticipantJoiningStatus.confirmed
                      ? AppStrings.threadJoined
                      : AppStrings.threadDeclined;
                });
                if (sheetContext.mounted) Navigator.of(sheetContext).pop();
              } on EnvoyOfflineException {
                _markOffline();
                refresh(() {
                  busy = false;
                  offline = true;
                  sheetError = AppStrings.threadJoinOffline;
                });
              } on EnvoyApiException {
                refresh(() {
                  busy = false;
                  sheetError = AppStrings.threadJoinError;
                });
              }
            }

            final invited = data.participants
                .where(
                  (p) =>
                      p.joiningStatus !=
                      ThreadParticipantJoiningStatus.declined,
                )
                .toList();
            final disabled = busy || offline;

            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(EnvoySpacing.space5),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _SheetHandle(),
                    const SizedBox(height: EnvoySpacing.space4),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              EnvoyPill(
                                label: invited.length > 2
                                    ? AppStrings.threadJoinGroupPill
                                    : AppStrings.threadJoinPill,
                                tone: EnvoyPillTone.primary,
                                icon: Icons.group_outlined,
                              ),
                              const SizedBox(height: EnvoySpacing.space2),
                              Text(
                                AppStrings.threadJoinHeading,
                                style: textTheme.headlineMedium,
                              ),
                              const SizedBox(height: EnvoySpacing.space2),
                              Text(
                                AppStrings.threadJoinBody,
                                style: EnvoyTypography.caption.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: EnvoySpacing.space3),
                        EnvoyIconButton(
                          icon: Icons.close,
                          semanticLabel: AppStrings.cancelJoiningAction,
                          onPressed: busy
                              ? null
                              : () => Navigator.of(sheetContext).pop(),
                        ),
                      ],
                    ),
                    const SizedBox(height: EnvoySpacing.space4),
                    _SheetSurfaceBox(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            AppStrings.threadJoinPurposeLabel,
                            style: EnvoyTypography.caption.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: EnvoySpacing.space1),
                          Text(
                            data.thread.purpose,
                            style: EnvoyTypography.body.copyWith(
                              color: colors.onSurface,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: EnvoySpacing.space3),
                    _SheetSurfaceBox(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            AppStrings.threadJoinAgentsCount(invited.length),
                            style: EnvoyTypography.caption.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: EnvoySpacing.space2),
                          Wrap(
                            spacing: EnvoySpacing.space2,
                            runSpacing: EnvoySpacing.space2,
                            children: [
                              for (final participant in invited)
                                EnvoyPill(
                                  label: _agentLabelForParticipant(
                                    participant,
                                    data,
                                    names,
                                  ),
                                  tone:
                                      participant.accountId == data.myAccountId
                                      ? EnvoyPillTone.primarySolid
                                      : EnvoyPillTone.primary,
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (offline || sheetError != null) ...[
                      const SizedBox(height: EnvoySpacing.space4),
                      EnvoyFeedbackStrip(
                        kind: offline
                            ? EnvoyFeedbackKind.warning
                            : EnvoyFeedbackKind.error,
                        message: offline
                            ? AppStrings.threadJoinOffline
                            : sheetError!,
                        onRetry: (offline || busy || lastStatus == null)
                            ? null
                            : () => decide(lastStatus!),
                      ),
                    ],
                    const SizedBox(height: EnvoySpacing.space4),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final decline = EnvoyButton(
                          variant: EnvoyButtonVariant.secondary,
                          label: AppStrings.declineThreadJoinAction,
                          expand: true,
                          loading:
                              busy &&
                              lastSubmitted ==
                                  ThreadParticipantJoiningStatus.declined,
                          onPressed: disabled
                              ? null
                              : () => decide(
                                  ThreadParticipantJoiningStatus.declined,
                                ),
                        );
                        final confirm = EnvoyButton(
                          label: busy
                              ? AppStrings.threadJoinBusy
                              : AppStrings.confirmThreadJoinAction,
                          expand: true,
                          loading:
                              busy &&
                              lastSubmitted ==
                                  ThreadParticipantJoiningStatus.confirmed,
                          onPressed: disabled
                              ? null
                              : () => decide(
                                  ThreadParticipantJoiningStatus.confirmed,
                                ),
                        );
                        if (constraints.maxWidth <
                            EnvoySizes.modalMaxWidth - EnvoySpacing.space8) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              confirm,
                              const SizedBox(height: EnvoySpacing.space2),
                              decline,
                            ],
                          );
                        }
                        return Row(
                          children: [
                            Expanded(child: decline),
                            const SizedBox(width: EnvoySpacing.space3),
                            Expanded(child: confirm),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    _joinSheetOpen = false;
    if (mounted) setState(() {});
  }

  // ---- report and block sheet (C-052 + C-012) ----------------------

  Future<void> _openReportSheet(FriendThreadData data) async {
    var friendships = ref.read(friendshipsProvider).value;
    if (friendships == null) {
      try {
        friendships = await ref.read(friendshipsProvider.future);
      } catch (_) {
        friendships = null;
      }
    }
    if (!mounted) return;
    var targetFriendshipId = '';
    var targetFriendName = '';
    if (friendships != null) {
      for (final participant in data.participants) {
        if (participant.accountId == data.myAccountId) continue;
        for (final friendship in friendships.friendships) {
          final other = friendship.accountAId == data.myAccountId
              ? friendship.accountBId
              : friendship.accountAId;
          if (other == participant.accountId &&
              friendship.blockedByAccountId == null &&
              friendship.status != FriendshipStatus.blocked) {
            targetFriendshipId = friendship.id;
            targetFriendName = friendship.counterpartDisplayName;
            break;
          }
        }
        if (targetFriendshipId.isNotEmpty) break;
      }
    }

    var offline = _offlineOverride;
    var busy = false;
    String? lastAction;
    String? sheetError;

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

            Future<void> submitReport() async {
              if (busy || offline) return;
              refresh(() {
                busy = true;
                lastAction = 'report';
                sheetError = null;
              });
              try {
                await ref
                    .read(friendThreadProvider(widget.threadId).notifier)
                    .reportThread(
                      CreateSafetyReportRequest(
                        reportedFriendThreadId: data.thread.id,
                      ),
                    );
                if (!mounted) return;
                setState(() {
                  _offlineOverride = false;
                  _screenMessage = AppStrings.threadReportFiled;
                });
                if (sheetContext.mounted) Navigator.of(sheetContext).pop();
              } on EnvoyOfflineException {
                _markOffline();
                refresh(() {
                  busy = false;
                  offline = true;
                  sheetError = AppStrings.reportSheetError;
                });
              } on EnvoyApiException {
                refresh(() {
                  busy = false;
                  sheetError = AppStrings.reportSheetError;
                });
              }
            }

            Future<void> submitBlock() async {
              if (busy || offline || targetFriendshipId.isEmpty) return;
              refresh(() {
                busy = true;
                lastAction = 'block';
                sheetError = null;
              });
              try {
                await ref
                    .read(friendshipsProvider.notifier)
                    .block(targetFriendshipId);
                if (!mounted) return;
                setState(() {
                  _offlineOverride = false;
                  _screenMessage = targetFriendName.isEmpty
                      ? AppStrings.threadReportFiled
                      : AppStrings.blockDone(targetFriendName);
                });
                if (sheetContext.mounted) Navigator.of(sheetContext).pop();
              } on EnvoyOfflineException {
                _markOffline();
                refresh(() {
                  busy = false;
                  offline = true;
                  sheetError = AppStrings.reportSheetError;
                });
              } on EnvoyApiException {
                refresh(() {
                  busy = false;
                  sheetError = AppStrings.reportSheetError;
                });
              }
            }

            final disabled = busy || offline;
            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(EnvoySpacing.space5),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _SheetHandle(),
                    const SizedBox(height: EnvoySpacing.space4),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                AppStrings.reportSheetTitle,
                                style: textTheme.headlineMedium,
                              ),
                              const SizedBox(height: EnvoySpacing.space1),
                              Text(
                                AppStrings.reportSheetSubtitle,
                                style: EnvoyTypography.caption.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: EnvoySpacing.space3),
                        EnvoyIconButton(
                          icon: Icons.close,
                          semanticLabel: AppStrings.cancelAction,
                          onPressed: busy
                              ? null
                              : () => Navigator.of(sheetContext).pop(),
                        ),
                      ],
                    ),
                    const SizedBox(height: EnvoySpacing.space4),
                    EnvoyButton(
                      variant: EnvoyButtonVariant.secondary,
                      label: AppStrings.reportSheetSubmit,
                      expand: true,
                      loading: busy && lastAction == 'report',
                      onPressed: disabled ? null : submitReport,
                    ),
                    const SizedBox(height: EnvoySpacing.space3),
                    EnvoyButton(
                      variant: EnvoyButtonVariant.destructive,
                      label: AppStrings.reportSheetBlock,
                      expand: true,
                      loading: busy && lastAction == 'block',
                      onPressed: (disabled || targetFriendshipId.isEmpty)
                          ? null
                          : submitBlock,
                    ),
                    if (targetFriendshipId.isEmpty) ...[
                      const SizedBox(height: EnvoySpacing.space2),
                      Text(
                        AppStrings.reportSheetNoFriendToBlock,
                        style: EnvoyTypography.caption.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                    if (offline || sheetError != null) ...[
                      const SizedBox(height: EnvoySpacing.space4),
                      EnvoyFeedbackStrip(
                        kind: offline
                            ? EnvoyFeedbackKind.warning
                            : EnvoyFeedbackKind.error,
                        message: offline
                            ? AppStrings.reportSheetOffline
                            : sheetError ?? AppStrings.reportSheetError,
                        onRetry: (offline || busy || lastAction == null)
                            ? null
                            : () {
                                if (lastAction == 'block') {
                                  submitBlock();
                                } else {
                                  submitReport();
                                }
                              },
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  // ---- build --------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    if (_isNew) {
      return Scaffold(
        backgroundColor: colors.surface,
        appBar: AppBar(title: const Text(AppStrings.newThreadTitle)),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(EnvoySpacing.space4),
            child: Text(
              AppStrings.threadEmptyBody,
              style: EnvoyTypography.body.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        ),
      );
    }

    final async = ref.watch(friendThreadProvider(widget.threadId));
    final friendshipsAsync = ref.watch(friendshipsProvider);
    final data = async.value;
    final offline = _offlineOverride || async.error is EnvoyOfflineException;
    final loadFailed = async.hasError && data == null;

    if (data != null &&
        !_autoJoinOffered &&
        data.myParticipant?.joiningStatus ==
            ThreadParticipantJoiningStatus.invited) {
      _autoJoinOffered = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openJoinSheet(data);
      });
    }

    final names = data == null
        ? const <String, String>{}
        : _counterpartNames(friendshipsAsync.value, data.myAccountId);

    return Scaffold(
      backgroundColor: colors.surface,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: EnvoySizes.contentMaxWidth,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SafeArea(
                bottom: false,
                child: _ContextualHeader(
                  data: data,
                  offline: offline,
                  controlBusy: _controlBusy,
                  onBack: _goBack,
                  onTakeOver: data == null
                      ? null
                      : () => _setControlMode(
                          data.takenOver
                              ? ThreadParticipantControlMode.agentActive
                              : ThreadParticipantControlMode.ownerTakeover,
                        ),
                  onReport: data == null ? null : () => _openReportSheet(data),
                ),
              ),
              if (_screenMessage != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    EnvoySpacing.space4,
                    EnvoySpacing.space3,
                    EnvoySpacing.space4,
                    0,
                  ),
                  child: EnvoyFeedbackStrip(
                    kind: EnvoyFeedbackKind.success,
                    message: _screenMessage!,
                  ),
                ),
              if (offline)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    EnvoySpacing.space4,
                    EnvoySpacing.space3,
                    EnvoySpacing.space4,
                    0,
                  ),
                  child: EnvoyFeedbackStrip(
                    kind: EnvoyFeedbackKind.warning,
                    message: AppStrings.threadOfflineBanner,
                    onRetry: loadFailed
                        ? () {
                            setState(() => _offlineOverride = false);
                            ref.invalidate(
                              friendThreadProvider(widget.threadId),
                            );
                          }
                        : _reload,
                  ),
                ),
              if (_mutationError != null && !loadFailed)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    EnvoySpacing.space4,
                    EnvoySpacing.space3,
                    EnvoySpacing.space4,
                    0,
                  ),
                  child: EnvoyFeedbackStrip(
                    kind: EnvoyFeedbackKind.error,
                    message: _mutationError!,
                    onRetry: (_controlBusy || _failedControlMode == null)
                        ? _reload
                        : () => _setControlMode(_failedControlMode!),
                  ),
                ),
              if (data != null)
                _ParticipantStrip(
                  data: data,
                  offline: offline,
                  labelFor: (participant) =>
                      _participantStripLabel(participant, data, names),
                  onAddParticipant: offline
                      ? null
                      : () {
                          final query = Uri(
                            queryParameters: {
                              'addParticipantThreadId': data.thread.id,
                            },
                          ).query;
                          context.push('${AppRoutes.newSession}?$query');
                        },
                ),
              Expanded(
                child: loadFailed
                    ? (offline
                          ? const SizedBox.shrink()
                          : SingleChildScrollView(
                              padding: const EdgeInsets.all(
                                EnvoySpacing.space4,
                              ),
                              child: EnvoyFeedbackStrip(
                                kind: EnvoyFeedbackKind.error,
                                message: AppStrings.threadLoadError,
                                onRetry: () {
                                  setState(() => _offlineOverride = false);
                                  ref.invalidate(
                                    friendThreadProvider(widget.threadId),
                                  );
                                },
                              ),
                            ))
                    : async.isLoading && data == null
                    ? _loading(colors)
                    : data != null
                    ? _messageRegion(data, names, colors, offline)
                    : const SizedBox.shrink(),
              ),
              if (data != null) _composerBar(data, colors, offline),
            ],
          ),
        ),
      ),
    );
  }

  Widget _loading(EnvoyColors colors) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(
            strokeWidth: EnvoyFocus.ringWidth,
            color: colors.primary,
          ),
          const SizedBox(height: EnvoySpacing.space3),
          Text(
            AppStrings.threadLoading,
            style: EnvoyTypography.body.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _messageRegion(
    FriendThreadData data,
    Map<String, String> names,
    EnvoyColors colors,
    bool offline,
  ) {
    final myParticipant = data.myParticipant;
    final declined =
        myParticipant?.joiningStatus == ThreadParticipantJoiningStatus.declined;
    final invited =
        myParticipant?.joiningStatus == ThreadParticipantJoiningStatus.invited;
    final children = <Widget>[];

    if (declined) {
      children.add(
        const EnvoyFeedbackStrip(
          kind: EnvoyFeedbackKind.info,
          message: AppStrings.threadDeclinedBanner,
        ),
      );
    }
    if (invited && !_joinSheetOpen) {
      children.add(
        EnvoyCard(
          borderColor: colors.outline,
          borderOpacity: EnvoyOpacity.borderStrong,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                AppStrings.threadJoinWaiting,
                style: EnvoyTypography.body.copyWith(color: colors.onSurface),
              ),
              const SizedBox(height: EnvoySpacing.space3),
              EnvoyButton(
                label: AppStrings.confirmThreadJoinAction,
                expand: true,
                onPressed: offline ? null : () => _openJoinSheet(data),
              ),
            ],
          ),
        ),
      );
    }

    if (data.messages.isEmpty) {
      final namesOfAgents = data.confirmedParticipants
          .map((p) => _agentLabelForParticipant(p, data, names))
          .toList();
      children.add(
        EnvoyCard(
          borderColor: colors.outline,
          borderOpacity: EnvoyOpacity.borderStrong,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                AppStrings.threadEmptyHeading,
                style: EnvoyTypography.heading.copyWith(
                  color: colors.onSurface,
                ),
              ),
              const SizedBox(height: EnvoySpacing.space2),
              Text(
                AppStrings.threadEmptyPrompt(namesOfAgents),
                style: EnvoyTypography.body.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
    } else {
      for (final message in data.messages) {
        children.add(_messageBubble(message, data, names, colors));
      }
    }

    final statusStrip = _statusStrip(data, colors);
    if (statusStrip != null) children.add(statusStrip);

    if (data.isWorking) {
      final negotiating = _negotiatingAgentLabel(data, names);
      if (negotiating.isNotEmpty) {
        children.add(_workingPanel(negotiating, colors));
      }
    }

    return ListView(
      padding: const EdgeInsets.all(EnvoySpacing.space4),
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(height: EnvoySpacing.space4),
          children[i],
        ],
      ],
    );
  }

  Widget? _statusStrip(FriendThreadData data, EnvoyColors colors) {
    switch (data.thread.negotiationStatus) {
      case FriendThreadNegotiationStatus.needsApproval:
        return _StatusBanner(
          background: colors.warning100,
          foreground: colors.warning900,
          border: colors.warning300,
          icon: Icons.gpp_maybe_outlined,
          label: AppStrings.threadStatusNeedsApproval,
          trailing: AppStrings.threadReviewApprovalsAction,
          onTap: () => context.push(AppRoutes.approvals),
        );
      case FriendThreadNegotiationStatus.blocked:
        return _StatusBanner(
          background: colors.danger100,
          foreground: colors.danger900,
          border: colors.danger300,
          icon: Icons.error_outline,
          label: AppStrings.threadStatusBlocked,
        );
      case FriendThreadNegotiationStatus.confirmed:
        return _StatusBanner(
          background: colors.success100,
          foreground: colors.success900,
          border: colors.success300,
          icon: Icons.check_circle_outline,
          label: AppStrings.threadStatusConfirmed,
        );
      case FriendThreadNegotiationStatus.proposed:
        return null;
    }
  }

  String _messageBody(ThreadMessage message, bool isAgent) {
    if (!isAgent) return message.body;
    final match = _stampedAgentHeader.firstMatch(message.body);
    if (match == null) return message.body;
    return message.body.substring(match.end);
  }

  Widget _messageBubble(
    ThreadMessage message,
    FriendThreadData data,
    Map<String, String> names,
    EnvoyColors colors,
  ) {
    final isAgent = message.senderKind == ThreadMessageSenderKind.personalAgent;
    final isOwn = message.senderAccountId == data.myAccountId;
    final participant = _participantForMessage(message, data);
    final agentLabel = _agentLabelFor(
      participant,
      data,
      names,
      fallbackAgentId: message.senderPersonalAgentId,
    );
    // NFR-025: one header naming the acting personal agent and AI.
    final agentHeaderLabel = AppStrings.agentHeaderLabel(agentLabel);
    final body = _messageBody(message, isAgent);
    final ownerLabel = _ownerLabelFor(message.senderAccountId, data, names);
    final ownerName = _ownerNameFor(message.senderAccountId, data, names);
    final localizations = MaterialLocalizations.of(context);
    final time = localizations.formatTimeOfDay(
      TimeOfDay.fromDateTime(message.createdAt.toLocal()),
    );
    final semanticsLabel = isAgent
        ? '$agentHeaderLabel: $body'
        : '$ownerName (${AppStrings.threadOwnerRole}): $body';

    final Color background;
    final Color foreground;
    final Color? border;
    if (isAgent) {
      if (isOwn) {
        background = colors.primaryContainer;
        foreground = colors.onPrimaryContainer;
        border = colors.lagoon300;
      } else {
        background = colors.surfaceVariant;
        foreground = colors.onSurface;
        border = colors.outline.withValues(alpha: EnvoyOpacity.borderStrong);
      }
    } else if (isOwn) {
      background = colors.primary;
      foreground = colors.onPrimary;
      border = null;
    } else {
      background = colors.surfaceVariant;
      foreground = colors.onSurface;
      border = colors.outline;
    }

    final radius = BorderRadius.only(
      topLeft: Radius.circular(isOwn ? EnvoyRadii.md : EnvoyRadii.sm),
      topRight: Radius.circular(isOwn ? EnvoyRadii.sm : EnvoyRadii.md),
      bottomLeft: Radius.circular(EnvoyRadii.md),
      bottomRight: Radius.circular(EnvoyRadii.md),
    );
    final headerPill = isAgent
        ? EnvoyPill(
            label: agentHeaderLabel,
            tone: isOwn ? EnvoyPillTone.primarySolid : EnvoyPillTone.neutral,
          )
        : EnvoyPill(
            label: isOwn ? AppStrings.threadOwnerSelfPill : ownerLabel,
            tone: isOwn ? EnvoyPillTone.primarySolid : EnvoyPillTone.warning,
            icon: Icons.person_outline,
          );
    final timeText = Text(
      time,
      style: EnvoyTypography.caption.copyWith(color: colors.onSurfaceVariant),
    );
    final header = Wrap(
      spacing: EnvoySpacing.space2,
      runSpacing: EnvoySpacing.space1,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: isOwn ? [timeText, headerPill] : [headerPill, timeText],
    );

    return Semantics(
      label: semanticsLabel,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final maxWidth = constraints.maxWidth * _bubbleMaxWidthFactor;
          return Align(
            alignment: isOwn ? Alignment.centerRight : Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: Column(
                crossAxisAlignment: isOwn
                    ? CrossAxisAlignment.end
                    : CrossAxisAlignment.start,
                children: [
                  header,
                  const SizedBox(height: EnvoySpacing.space1),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: background,
                      borderRadius: radius,
                      border: border == null
                          ? null
                          : Border.all(
                              color: border,
                              width: EnvoyStroke.hairline,
                            ),
                      boxShadow: context.envoyShadows.shadow1.boxShadows,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: EnvoySpacing.space4,
                        vertical: EnvoySpacing.space3,
                      ),
                      child: Text(
                        body,
                        style: EnvoyTypography.body.copyWith(color: foreground),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _workingPanel(String agentLabel, EnvoyColors colors) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: EnvoySpacing.space2),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AgentActivityMotion(
            semanticLabel: AppStrings.threadWorkingSemantics(agentLabel),
          ),
          const SizedBox(height: EnvoySpacing.space1),
          Semantics(
            liveRegion: true,
            child: Text(
              AppStrings.threadWorkingStatus(agentLabel),
              textAlign: TextAlign.center,
              style: EnvoyTypography.caption.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _composerBar(FriendThreadData data, EnvoyColors colors, bool offline) {
    final myParticipant = data.myParticipant;
    if (myParticipant == null ||
        myParticipant.joiningStatus ==
            ThreadParticipantJoiningStatus.declined) {
      return const SizedBox.shrink();
    }
    final joined =
        myParticipant.joiningStatus == ThreadParticipantJoiningStatus.confirmed;
    final takenOver =
        myParticipant.controlMode == ThreadParticipantControlMode.ownerTakeover;
    final canSend =
        joined &&
        takenOver &&
        !_sending &&
        !offline &&
        _composer.text.trim().isNotEmpty;
    final inputRadius = BorderRadius.circular(EnvoyRadii.md);
    final inputBorder = OutlineInputBorder(
      borderRadius: inputRadius,
      borderSide: BorderSide(
        color: colors.outline,
        width: EnvoyStroke.hairline,
      ),
    );
    final focusedBorder = OutlineInputBorder(
      borderRadius: inputRadius,
      borderSide: BorderSide(
        color: colors.lagoon500,
        width: EnvoyFocus.ringWidth,
      ),
    );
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
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: EnvoySpacing.space4,
            vertical: EnvoySpacing.space3,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Semantics(
                      label: AppStrings.threadComposerLabel,
                      child: TextField(
                        key: const ValueKey('thread-composer'),
                        controller: _composer,
                        enabled: joined && !_sending,
                        minLines: 1,
                        maxLines: 4,
                        textInputAction: TextInputAction.send,
                        onChanged: (_) => setState(() {}),
                        onSubmitted: (_) => _send(),
                        style: EnvoyTypography.body.copyWith(
                          color: colors.onSurface,
                        ),
                        decoration: InputDecoration(
                          hintText: takenOver
                              ? AppStrings.threadComposerSendHint
                              : AppStrings.threadComposerDraftHint,
                          hintStyle: EnvoyTypography.body.copyWith(
                            color: colors.neutral500,
                          ),
                          filled: true,
                          fillColor: colors.surface,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: EnvoySpacing.space4,
                            vertical: EnvoySpacing.space3,
                          ),
                          constraints: const BoxConstraints(
                            minHeight: EnvoySpacing.controlPrimary,
                          ),
                          border: inputBorder,
                          enabledBorder: inputBorder,
                          focusedBorder: focusedBorder,
                          disabledBorder: OutlineInputBorder(
                            borderRadius: inputRadius,
                            borderSide: BorderSide(
                              color: colors.outline.withValues(
                                alpha: EnvoyOpacity.disabled,
                              ),
                              width: EnvoyStroke.hairline,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: EnvoySpacing.space2),
                  _SendButton(
                    key: const ValueKey('thread-send-button'),
                    enabled: canSend,
                    loading: _sending,
                    onPressed: canSend ? _send : null,
                  ),
                ],
              ),
              if (_sendError != null) ...[
                const SizedBox(height: EnvoySpacing.space2),
                EnvoyFeedbackStrip(
                  kind: EnvoyFeedbackKind.error,
                  message: _sendError!,
                  onRetry: _sending ? null : _send,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ContextualHeader extends StatelessWidget {
  const _ContextualHeader({
    required this.data,
    required this.offline,
    required this.controlBusy,
    required this.onBack,
    required this.onTakeOver,
    required this.onReport,
  });

  final FriendThreadData? data;
  final bool offline;
  final bool controlBusy;
  final VoidCallback onBack;
  final VoidCallback? onTakeOver;
  final VoidCallback? onReport;

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    final myParticipant = data?.myParticipant;
    final canControl =
        data != null &&
        myParticipant?.joiningStatus ==
            ThreadParticipantJoiningStatus.confirmed;
    final takenOver =
        myParticipant?.controlMode ==
        ThreadParticipantControlMode.ownerTakeover;
    final controlLabel = controlBusy
        ? (takenOver
              ? AppStrings.threadReturningControlBusy
              : AppStrings.threadTakeOverBusy)
        : (takenOver
              ? AppStrings.threadReturnControlAction
              : AppStrings.threadTakeOverAction);
    final agents =
        data?.participants
            .where(
              (p) => p.joiningStatus != ThreadParticipantJoiningStatus.declined,
            )
            .length ??
        0;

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
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact =
              constraints.maxWidth <
              EnvoySizes.modalMaxWidth - EnvoySpacing.space8;
          final horizontalPadding = compact
              ? EnvoySpacing.space1
              : EnvoySpacing.space3;
          final gap = compact ? EnvoySpacing.space1 : EnvoySpacing.space2;
          final controlGap = compact
              ? EnvoySpacing.space1
              : EnvoySpacing.space2;
          final controlPadding = compact
              ? EnvoySpacing.space1
              : EnvoySpacing.space3;
          return Padding(
            padding: EdgeInsets.symmetric(
              horizontal: horizontalPadding,
              vertical: EnvoySpacing.space3,
            ),
            child: Row(
              children: [
                SizedBox.square(
                  dimension: compact ? EnvoySpacing.controlTouchMin : null,
                  child: EnvoyIconButton(
                    icon: Icons.arrow_back,
                    semanticLabel: AppStrings.threadBackLabel,
                    onPressed: onBack,
                  ),
                ),
                SizedBox(width: gap),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        data?.thread.purpose ?? AppStrings.threadTitle,
                        style: EnvoyTypography.heading.copyWith(
                          color: colors.onSurface,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (data != null) ...[
                        const SizedBox(height: EnvoySpacing.space1),
                        Text(
                          AppStrings.threadAgentCount(agents),
                          style: EnvoyTypography.caption.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
                if (data != null) ...[
                  SizedBox(width: gap),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: EnvoySpacing.controlTouchMin,
                      maxWidth: compact
                          ? _compactControlMaxWidth
                          : double.infinity,
                    ),
                    child: OutlinedButton(
                      key: const ValueKey('thread-takeover'),
                      onPressed: (offline || controlBusy || !canControl)
                          ? null
                          : onTakeOver,
                      style: OutlinedButton.styleFrom(
                        backgroundColor: colors.surfaceVariant,
                        foregroundColor: colors.onSurface,
                        disabledForegroundColor: colors.neutral500,
                        side: BorderSide(
                          color: colors.outline,
                          width: EnvoyStroke.hairline,
                        ),
                        padding: EdgeInsets.symmetric(
                          horizontal: controlPadding,
                          vertical: compact
                              ? EnvoySpacing.space1
                              : EnvoySpacing.space2,
                        ),
                        minimumSize: const Size(
                          EnvoySpacing.controlTouchMin,
                          EnvoySpacing.controlTouchMin,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(EnvoyRadii.md),
                        ),
                        textStyle: EnvoyTypography.caption,
                      ),
                      child: Text(
                        controlLabel,
                        softWrap: compact,
                        overflow: compact
                            ? TextOverflow.visible
                            : TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: EnvoyTypography.caption.copyWith(
                          color: (offline || controlBusy || !canControl)
                              ? colors.neutral500
                              : colors.onSurface,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(width: controlGap),
                  SizedBox.square(
                    dimension: compact ? EnvoySpacing.controlTouchMin : null,
                    child: EnvoyIconButton(
                      key: const ValueKey('thread-report'),
                      icon: Icons.flag_outlined,
                      semanticLabel: AppStrings.threadReportBlockLabel,
                      onPressed: onReport,
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _ParticipantStrip extends StatelessWidget {
  const _ParticipantStrip({
    required this.data,
    required this.offline,
    required this.labelFor,
    required this.onAddParticipant,
  });

  final FriendThreadData data;
  final bool offline;
  final String Function(ThreadParticipant) labelFor;
  final VoidCallback? onAddParticipant;

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    final joined = data.participants
        .where(
          (p) => p.joiningStatus == ThreadParticipantJoiningStatus.confirmed,
        )
        .toList();
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceVariant,
        border: Border(
          bottom: BorderSide(
            color: colors.outline.withValues(alpha: EnvoyOpacity.borderSubtle),
            width: EnvoyStroke.hairline,
          ),
        ),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(
          horizontal: EnvoySpacing.space4,
          vertical: EnvoySpacing.space2,
        ),
        child: Row(
          children: [
            for (final participant in joined) ...[
              EnvoyPill(
                label: labelFor(participant),
                tone: participant.accountId == data.myAccountId
                    ? EnvoyPillTone.primarySolid
                    : EnvoyPillTone.primary,
              ),
              const SizedBox(width: EnvoySpacing.space2),
            ],
            _AddParticipantChip(enabled: !offline, onPressed: onAddParticipant),
          ],
        ),
      ),
    );
  }
}

class _AddParticipantChip extends StatelessWidget {
  const _AddParticipantChip({required this.enabled, required this.onPressed});

  final bool enabled;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    final radius = BorderRadius.circular(EnvoyRadii.full);
    final foreground = enabled ? colors.onSurface : colors.neutral500;
    return Semantics(
      button: true,
      enabled: enabled,
      label: AppStrings.threadAddParticipantAction,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minHeight: EnvoySpacing.controlTouchMin,
          minWidth: EnvoySpacing.controlTouchMin,
        ),
        child: Material(
          color: colors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: BorderSide(
              color: colors.outline,
              width: EnvoyStroke.hairline,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: enabled ? onPressed : null,
            borderRadius: radius,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: EnvoySpacing.space3,
                vertical: EnvoySpacing.space2,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.group_add_outlined,
                    size: EnvoySizes.pillIcon,
                    color: foreground,
                  ),
                  const SizedBox(width: EnvoySpacing.space1),
                  Text(
                    AppStrings.threadAddParticipantAction,
                    style: EnvoyTypography.caption.copyWith(color: foreground),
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

class _SendButton extends StatelessWidget {
  const _SendButton({
    super.key,
    required this.enabled,
    required this.loading,
    required this.onPressed,
  });

  final bool enabled;
  final bool loading;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    final background = enabled ? colors.primary : colors.neutral300;
    final foreground = enabled
        ? colors.onPrimary
        : colors.neutral700.withValues(alpha: EnvoyOpacity.disabled);
    final radius = BorderRadius.circular(EnvoyRadii.md);
    return Semantics(
      button: true,
      enabled: enabled,
      label: AppStrings.threadSendAction,
      child: SizedBox(
        width: EnvoySpacing.controlPrimary,
        height: EnvoySpacing.controlPrimary,
        child: Material(
          color: background,
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: enabled ? onPressed : null,
            borderRadius: radius,
            child: Center(
              child: loading
                  ? SizedBox(
                      width: EnvoySpacing.iconSm,
                      height: EnvoySpacing.iconSm,
                      child: CircularProgressIndicator(
                        strokeWidth: EnvoyFocus.ringWidth,
                        color: foreground,
                      ),
                    )
                  : Icon(
                      Icons.send_outlined,
                      key: const ValueKey('thread-send'),
                      size: EnvoySpacing.iconSm,
                      color: foreground,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({
    required this.background,
    required this.foreground,
    required this.border,
    required this.icon,
    required this.label,
    this.trailing,
    this.onTap,
  });

  final Color background;
  final Color foreground;
  final Color border;
  final IconData icon;
  final String label;
  final String? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(EnvoyRadii.md);
    final content = Padding(
      padding: const EdgeInsets.all(EnvoySpacing.space3),
      child: Row(
        children: [
          Icon(icon, size: EnvoySizes.pillIcon, color: foreground),
          const SizedBox(width: EnvoySpacing.space2),
          Expanded(
            child: Text(
              label,
              style: EnvoyTypography.label.copyWith(color: foreground),
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: EnvoySpacing.space3),
            Text(
              trailing!,
              style: EnvoyTypography.label.copyWith(
                color: foreground,
                decoration: TextDecoration.underline,
                decorationColor: foreground,
              ),
            ),
          ],
        ],
      ),
    );
    final decorated = DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: radius,
        border: Border.all(color: border, width: EnvoyStroke.hairline),
      ),
      child: onTap == null
          ? content
          : Material(
              color: EnvoyColors.transparent,
              borderRadius: radius,
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onTap,
                borderRadius: radius,
                child: content,
              ),
            ),
    );
    return Semantics(button: onTap != null, label: label, child: decorated);
  }
}

class _SheetHandle extends StatelessWidget {
  const _SheetHandle();

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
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
}

class _SheetSurfaceBox extends StatelessWidget {
  const _SheetSurfaceBox({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    return Material(
      color: colors.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(EnvoyRadii.md),
        side: BorderSide(
          color: colors.outline.withValues(alpha: EnvoyOpacity.borderSubtle),
          width: EnvoyStroke.hairline,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(EnvoySpacing.space4),
        child: child,
      ),
    );
  }
}
