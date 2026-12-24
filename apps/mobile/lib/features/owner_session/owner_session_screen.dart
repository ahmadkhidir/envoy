// Screen 03: Owner Session — route `/sessions/:id`
// (docs/Envoy/screens/03-owner-session.md). Visual Focus: Message
// conversation with the personal agent owns the screen. Wired to
// C-019..C-022 (load, turn, session-scoped search), C-023+C-028
// (friend-thread proposal join sheet), C-031 (add-participant
// confirmation), and C-038 (remembered-detail confirmation)
// (FEAT-003, FEAT-004, FEAT-010). Every agent message names the
// acting personal agent visibly and to screen readers. The agent
// activity motion panel implements the Motion Direction natively
// (4.2s loop, reduced motion honored). Proposals arrive as free
// agent text (FEAT-003 output contract): this screen recognizes a
// proposed remembered detail and a friend-thread proposal in the
// latest agent reply and presents the confirm/correct cards; the
// owner can also open the memory card from any agent message.
// Nothing is saved or invited until the owner confirms.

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

const _ownerBubbleMaxWidthFactor = 0.85;
const _agentBubbleMaxWidthFactor = 0.9;

class OwnerSessionScreen extends ConsumerStatefulWidget {
  const OwnerSessionScreen({super.key, required this.sessionId});

  final String sessionId;

  @override
  ConsumerState<OwnerSessionScreen> createState() => _OwnerSessionScreenState();
}

class _OwnerSessionScreenState extends ConsumerState<OwnerSessionScreen> {
  final TextEditingController _composer = TextEditingController();
  final TextEditingController _search = TextEditingController();
  final TextEditingController _purpose = TextEditingController();

  bool _isNewPending = false;
  bool _newFailed = false;
  bool _offlineOverride = false;
  bool _sending = false;
  String? _sendError;
  bool _searching = false;
  String? _searchError;
  String? _screenMessage;

  // Remembered-detail card state, keyed by proposing message id.
  final Set<String> _memoryDismissed = {};
  final Set<String> _memoryConfirmed = {};
  String? _memoryOpenFor;
  bool _memoryBusy = false;
  String? _memoryError;
  final TextEditingController _memoryLabel = TextEditingController();
  final TextEditingController _memoryDetail = TextEditingController();

  // Join-confirmation sheet draft (kept across cancel, screen 03).
  String? _joinSeededFor;
  final Set<String> _joinParticipants = {};
  bool _joinBusy = false;
  String? _joinError;
  String? _joinPurposeError;
  String? _joinParticipantsError;

  // Add-participant card state.
  static const String _shortcutProposalId = '__shortcut__';
  final Set<String> _addDismissed = {};
  String? _addOpenFor;
  String? _addThreadId;
  String? _addAccountId;
  bool _addBusy = false;
  String? _addError;
  Future<List<FriendThread>>? _threadsFuture;

  // Screen 05 "Add participant" shortcut into the add-participant
  // proposal path in a fresh owner session (FEAT-004). The shortcut
  // pre-selects the thread and sends no invitation until confirmation.
  String? _shortcutThreadId;
  bool _shortcutQueryRead = false;
  bool _shortcutOffered = false;

  bool get _isNew => widget.sessionId == AppRoutes.newSegment;

  bool get _offline =>
      _offlineOverride ||
      (!_isNew &&
          ref.read(ownerSessionProvider(widget.sessionId)).error
              is EnvoyOfflineException);

  @override
  void initState() {
    super.initState();
    if (_isNew) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _createFromNew());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_shortcutQueryRead) return;
    _shortcutQueryRead = true;
    final value = GoRouterState.of(context)
        .uri
        .queryParameters['addParticipantThreadId'];
    if (value != null && value.isNotEmpty) _shortcutThreadId = value;
  }

  @override
  void dispose() {
    _composer.dispose();
    _search.dispose();
    _purpose.dispose();
    _memoryLabel.dispose();
    _memoryDetail.dispose();
    super.dispose();
  }

  Future<void> _createFromNew() async {
    if (_isNewPending) return;
    setState(() {
      _isNewPending = true;
      _newFailed = false;
    });
    try {
      final created = await ref
          .read(ownerSessionsProvider.notifier)
          .createSession();
      if (!mounted) return;
      setState(() => _isNewPending = false);
      final shortcut = _shortcutThreadId;
      final target = shortcut == null
          ? AppRoutes.sessionDetail(created.id)
          : '${AppRoutes.sessionDetail(created.id)}'
                '?addParticipantThreadId=${Uri.encodeQueryComponent(shortcut)}';
      context.replace(target);
    } on EnvoyOfflineException {
      if (!mounted) return;
      setState(() {
        _isNewPending = false;
        _newFailed = true;
        _offlineOverride = true;
      });
    } on EnvoyApiException {
      if (!mounted) return;
      setState(() {
        _isNewPending = false;
        _newFailed = true;
      });
    }
  }

  // ---- proposal recognition in agent reply text (FEAT-003) --------

  /// A remembered-detail proposal line, e.g. "Remember: …".
  String? _memoryProposalFor(String body) {
    final match = RegExp(
      r'remember\s*(?:this\s*detail)?\s*:\s*(.+)',
      caseSensitive: false,
    ).firstMatch(body);
    return match?.group(1)?.trim();
  }

  bool _threadProposalFor(String body) {
    final lower = body.toLowerCase();
    return lower.contains('confirm') &&
        (lower.contains('thread') ||
            lower.contains('invite') ||
            lower.contains('invitation'));
  }

  bool _addParticipantProposalFor(String body) {
    final lower = body.toLowerCase();
    return lower.contains('add') &&
        lower.contains('participant') &&
        lower.contains('thread');
  }

  String _defaultMemoryLabel(String detail) {
    final trimmed = detail.trim();
    if (trimmed.length <= 48) return trimmed;
    return '${trimmed.substring(0, 48).trimRight()}…';
  }

  // ---- send turn (C-021) -------------------------------------------

  Future<void> _send() async {
    final body = _composer.text.trim();
    if (_sending || _offline || body.isEmpty || _isNew) return;
    setState(() {
      _sending = true;
      _sendError = null;
      _screenMessage = null;
    });
    try {
      await ref
          .read(ownerSessionProvider(widget.sessionId).notifier)
          .sendTurn(body);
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
        _sendError = AppStrings.sendError;
      });
    } on EnvoyApiException {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _sendError = AppStrings.sendError;
      });
    }
  }

  // ---- session search (C-022) ---------------------------------------

  Future<void> _runSearch() async {
    final query = _search.text.trim();
    if (_searching || _offline || query.isEmpty || _isNew) return;
    setState(() {
      _searching = true;
      _searchError = null;
    });
    try {
      await ref
          .read(ownerSessionProvider(widget.sessionId).notifier)
          .search(query);
      if (!mounted) return;
      setState(() {
        _searching = false;
        _offlineOverride = false;
      });
    } on EnvoyOfflineException {
      if (!mounted) return;
      setState(() {
        _searching = false;
        _offlineOverride = true;
        _searchError = AppStrings.searchError;
      });
    } on EnvoyApiException {
      if (!mounted) return;
      setState(() {
        _searching = false;
        _searchError = AppStrings.searchError;
      });
    }
  }

  void _clearSearch() {
    ref.read(ownerSessionProvider(widget.sessionId).notifier).clearSearch();
    _search.clear();
  }

  // ---- remembered-detail card (C-038) -------------------------------

  void _openMemoryCard(SessionMessage message, {String? detail}) {
    setState(() {
      _memoryOpenFor = message.id;
      _memoryError = null;
      final text = detail ?? message.body;
      _memoryDetail.text = text;
      _memoryLabel.text = _defaultMemoryLabel(text);
    });
  }

  Future<void> _confirmMemory(SessionMessage message) async {
    if (_memoryBusy || _offline) return;
    final label = _memoryLabel.text.trim();
    final detail = _memoryDetail.text.trim();
    if (label.isEmpty || detail.isEmpty) {
      setState(() => _memoryError = AppStrings.memoryEmptyCorrection);
      return;
    }
    setState(() {
      _memoryBusy = true;
      _memoryError = null;
    });
    try {
      await ref
          .read(ownerSessionProvider(widget.sessionId).notifier)
          .confirmMemory(label, detail);
      if (!mounted) return;
      setState(() {
        _memoryBusy = false;
        _offlineOverride = false;
        _memoryConfirmed.add(message.id);
        _memoryOpenFor = null;
        _screenMessage = AppStrings.memoryConfirmed;
      });
    } on EnvoyOfflineException {
      if (!mounted) return;
      setState(() {
        _memoryBusy = false;
        _offlineOverride = true;
        _memoryError = AppStrings.memoryConfirmOffline;
      });
    } on EnvoyApiException {
      if (!mounted) return;
      setState(() {
        _memoryBusy = false;
        _memoryError = AppStrings.memoryConfirmError;
      });
    }
  }

  // ---- join-confirmation sheet (C-023 + C-028) ----------------------

  List<ListFriendshipsResponseItem> _activeFriends() {
    final friendships = ref.read(friendshipsProvider).value;
    if (friendships == null) return const [];
    return friendships.friendships
        .where((f) => f.status == FriendshipStatus.active)
        .toList();
  }

  String _friendAccountId(ListFriendshipsResponseItem f) {
    final myId = ref.read(friendshipsProvider).value?.myAccountId;
    return f.accountAId == myId ? f.accountBId : f.accountAId;
  }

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

  Future<void> _openJoinSheet(
    List<SessionMessage> messages,
    SessionMessage proposal,
  ) async {
    try {
      await ref.read(friendshipsProvider.future);
    } catch (_) {
      // No consenting friends loaded: the sheet shows its own
      // no-friends state or the send fails with a contract error.
    }
    if (!mounted) return;
    final index = messages.indexOf(proposal);
    String purpose = '';
    for (var i = index - 1; i >= 0; i--) {
      if (messages[i].senderKind == SessionMessageSenderKind.owner) {
        purpose = messages[i].body;
        break;
      }
    }
    if (purpose.isEmpty) {
      purpose = proposal.body.split('\n').first.trim();
    }
    final lower = proposal.body.toLowerCase();
    // Seed once per proposal; reopening after cancel keeps the
    // owner's draft in this sheet (screen 03 sheet state).
    if (_joinSeededFor != proposal.id) {
      _purpose.text = purpose;
      _joinParticipants
        ..clear()
        ..addAll(
          _activeFriends()
              .where(
                (f) => lower.contains(f.counterpartDisplayName.toLowerCase()),
              )
              .map(_friendAccountId),
        );
      _joinSeededFor = proposal.id;
    }
    _joinError = null;
    _joinPurposeError = null;
    _joinParticipantsError = null;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, refresh) {
            final colors = context.envoyColors;
            final textTheme = Theme.of(context).textTheme;
            final friends = _activeFriends();
            final offlineMessage = _joinError == AppStrings.joinSheetOffline;
            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(EnvoySpacing.space5),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _sheetHandle(colors),
                    const SizedBox(height: EnvoySpacing.space4),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const EnvoyPill(
                                label: AppStrings.joinSheetPill,
                                tone: EnvoyPillTone.primary,
                                icon: Icons.group_outlined,
                              ),
                              const SizedBox(height: EnvoySpacing.space2),
                              Text(
                                AppStrings.joinSheetHeading,
                                style: textTheme.headlineMedium,
                              ),
                              const SizedBox(height: EnvoySpacing.space2),
                              Text(
                                AppStrings.joinSheetBody,
                                style: EnvoyTypography.caption.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: EnvoySpacing.space2),
                              Text(
                                AppStrings.yourAgentJoinsLine,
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
                          onPressed: _joinBusy
                              ? null
                              : () => Navigator.of(sheetContext).pop(),
                        ),
                      ],
                    ),
                    const SizedBox(height: EnvoySpacing.space4),
                    _sheetSurfaceBox(
                      colors,
                      child: EnvoyInputField(
                        label: AppStrings.threadPurposeLabel,
                        fieldKey: const ValueKey('join-purpose'),
                        controller: _purpose,
                        enabled: !_joinBusy && !_offline,
                        autocorrect: false,
                        hintText: AppStrings.threadPurposeHint,
                        errorText: _joinPurposeError,
                        maxLines: 2,
                      ),
                    ),
                    const SizedBox(height: EnvoySpacing.space3),
                    _sheetSurfaceBox(
                      colors,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            AppStrings.threadParticipantsLegend,
                            style: EnvoyTypography.caption.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          if (_joinParticipantsError != null)
                            Padding(
                              padding: const EdgeInsets.only(
                                top: EnvoySpacing.space1,
                              ),
                              child: Text(
                                _joinParticipantsError!,
                                style: EnvoyTypography.caption.copyWith(
                                  color: colors.danger900,
                                ),
                              ),
                            ),
                          const SizedBox(height: EnvoySpacing.space2),
                          if (friends.isEmpty)
                            Text(
                              AppStrings.noActiveFriendsForThread,
                              style: EnvoyTypography.body.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            )
                          else
                            for (final f in friends)
                              CheckboxListTile(
                                value: _joinParticipants.contains(
                                  _friendAccountId(f),
                                ),
                                enabled: !_joinBusy && !_offline,
                                controlAffinity:
                                    ListTileControlAffinity.leading,
                                contentPadding: EdgeInsets.zero,
                                dense: true,
                                title: Text(
                                  '${f.counterpartDisplayName}\'s personal agent',
                                  style: EnvoyTypography.label.copyWith(
                                    color: colors.onSurface,
                                  ),
                                ),
                                onChanged: (checked) {
                                  refresh(() {
                                    final id = _friendAccountId(f);
                                    if (checked == true) {
                                      _joinParticipants.add(id);
                                    } else {
                                      _joinParticipants.remove(id);
                                    }
                                    _joinParticipantsError = null;
                                  });
                                },
                              ),
                        ],
                      ),
                    ),
                    if (_offline) ...[
                      const SizedBox(height: EnvoySpacing.space4),
                      const EnvoyFeedbackStrip(
                        kind: EnvoyFeedbackKind.warning,
                        message: AppStrings.joinSheetOffline,
                      ),
                    ] else if (_joinError != null && !offlineMessage) ...[
                      const SizedBox(height: EnvoySpacing.space4),
                      EnvoyFeedbackStrip(
                        kind: EnvoyFeedbackKind.error,
                        message: _joinError!,
                        onRetry: _joinBusy
                            ? null
                            : () => _sendJoining(sheetContext, refresh),
                      ),
                    ],
                    const SizedBox(height: EnvoySpacing.space4),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final cancel = EnvoyButton(
                          variant: EnvoyButtonVariant.secondary,
                          label: AppStrings.cancelJoiningAction,
                          expand: true,
                          onPressed: _joinBusy
                              ? null
                              : () => Navigator.of(sheetContext).pop(),
                        );
                        final confirm = EnvoyButton(
                          label: _joinBusy
                              ? AppStrings.joiningSending
                              : AppStrings.confirmJoiningAction,
                          expand: true,
                          loading: _joinBusy,
                          onPressed: (_joinBusy || _offline)
                              ? null
                              : () => _sendJoining(sheetContext, refresh),
                        );
                        if (constraints.maxWidth <
                            EnvoySizes.modalMaxWidth - EnvoySpacing.space8) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              confirm,
                              const SizedBox(height: EnvoySpacing.space2),
                              cancel,
                            ],
                          );
                        }
                        return Row(
                          children: [
                            Expanded(child: cancel),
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
  }

  Future<void> _sendJoining(
    BuildContext sheetContext,
    void Function(void Function()) refresh,
  ) async {
    if (_joinBusy || _offline) return;
    final purpose = _purpose.text.trim();
    if (purpose.isEmpty) {
      refresh(() => _joinPurposeError = AppStrings.purposeRequired);
      return;
    }
    if (_joinParticipants.isEmpty) {
      refresh(() => _joinParticipantsError = AppStrings.participantsRequired);
      return;
    }
    refresh(() {
      _joinBusy = true;
      _joinError = null;
    });
    try {
      await ref
          .read(ownerSessionProvider(widget.sessionId).notifier)
          .confirmThreadProposal(
            CreateFriendThreadRequest(
              ownerSessionId: widget.sessionId,
              purpose: purpose,
              participantAccountIds: _joinParticipants.toList(),
            ),
          );
      if (!mounted) return;
      setState(() {
        _offlineOverride = false;
        _joinBusy = false;
        _joinSeededFor = null;
        _screenMessage = AppStrings.joinSheetSent;
      });
      if (sheetContext.mounted) Navigator.of(sheetContext).pop();
    } on EnvoyOfflineException {
      if (!mounted) return;
      setState(() => _offlineOverride = true);
      refresh(() {
        _joinBusy = false;
        _joinError = AppStrings.joinSheetOffline;
      });
    } on EnvoyApiException {
      refresh(() {
        _joinBusy = false;
        _joinError = AppStrings.joinSheetError;
      });
    }
  }

  // ---- add-participant card (C-031) ---------------------------------

  Future<void> _openAddCard(SessionMessage proposal) async {
    try {
      await ref.read(friendshipsProvider.future);
    } catch (_) {
      // See _openJoinSheet.
    }
    if (!mounted) return;
    final lower = proposal.body.toLowerCase();
    String? accountId;
    for (final f in _activeFriends()) {
      if (lower.contains(f.counterpartDisplayName.toLowerCase())) {
        accountId = _friendAccountId(f);
        break;
      }
    }
    setState(() {
      _addOpenFor = proposal.id;
      _addError = null;
      _addAccountId = accountId;
      _addThreadId = null;
      _threadsFuture = ref.read(apiProvider).listFriendThreads();
    });
  }

  /// Opens the add-participant proposal for the thread named by the
  /// Screen 05 shortcut. Only the proposal is shown; confirming it
  /// calls C-031, so nothing is invited before the owner confirms.
  Future<void> _openShortcutAddCard(String threadId) async {
    try {
      await ref.read(friendshipsProvider.future);
    } catch (_) {
      // The card still renders its picker and retry state.
    }
    if (!mounted) return;
    setState(() {
      _addOpenFor = _shortcutProposalId;
      _addError = null;
      _addAccountId = null;
      _addThreadId = threadId;
      _threadsFuture = ref.read(apiProvider).listFriendThreads();
    });
  }

  Future<void> _confirmAdd() async {
    if (_addBusy || _offline) return;
    final threadId = _addThreadId;
    final accountId = _addAccountId;
    if (threadId == null) {
      setState(() => _addError = AppStrings.threadPickerRequired);
      return;
    }
    if (accountId == null) {
      setState(() => _addError = AppStrings.participantsRequired);
      return;
    }
    setState(() {
      _addBusy = true;
      _addError = null;
    });
    try {
      await ref
          .read(ownerSessionProvider(widget.sessionId).notifier)
          .confirmAddParticipant(threadId, accountId);
      if (!mounted) return;
      setState(() {
        _addBusy = false;
        _offlineOverride = false;
        _screenMessage = AppStrings.addParticipantDone;
        if (_addOpenFor != null) _addDismissed.add(_addOpenFor!);
        _addOpenFor = null;
      });
    } on EnvoyOfflineException {
      if (!mounted) return;
      setState(() {
        _addBusy = false;
        _offlineOverride = true;
        _addError = AppStrings.addParticipantOffline;
      });
    } on EnvoyApiException {
      if (!mounted) return;
      setState(() {
        _addBusy = false;
        _addError = AppStrings.addParticipantError;
      });
    }
  }

  // ---- build --------------------------------------------------------

  void _goBack() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.sessions);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    if (_isNew) {
      return Scaffold(
        backgroundColor: colors.surface,
        appBar: AppBar(title: const Text(AppStrings.newSessionTitle)),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(EnvoySpacing.space4),
            child: _newFailed
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_offline)
                        const EnvoyFeedbackStrip(
                          kind: EnvoyFeedbackKind.warning,
                          message: AppStrings.sessionOfflineBanner,
                        ),
                      if (_offline) const SizedBox(height: EnvoySpacing.space3),
                      EnvoyFeedbackStrip(
                        kind: EnvoyFeedbackKind.error,
                        message: AppStrings.sessionCreateOnOpenError,
                        onRetry: _isNewPending ? null : _createFromNew,
                      ),
                      const SizedBox(height: EnvoySpacing.space3),
                      EnvoyButton(
                        label: AppStrings.retryCreateSession,
                        expand: true,
                        loading: _isNewPending,
                        onPressed: _isNewPending ? null : _createFromNew,
                      ),
                    ],
                  )
                : Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(
                          strokeWidth: EnvoyFocus.ringWidth,
                          color: colors.primary,
                        ),
                        const SizedBox(height: EnvoySpacing.space3),
                        Text(
                          AppStrings.sessionLoading,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ],
                    ),
                  ),
          ),
        ),
      );
    }

    final async = ref.watch(ownerSessionProvider(widget.sessionId));
    final data = async.value;
    final sessionExpired =
        async.error is EnvoyApiException &&
        (async.error as EnvoyApiException).isUnauthorized;
    final loadFailed = async.hasError && data == null;
    // Issue #60 (gate #48): an initial load that fails offline shows
    // only the offline banner — its Retry is the sole recovery
    // affordance. The generic load-error card is for online
    // failures; screen 03's offline and error states are distinct
    // and must not stack or substitute for each other. Cached
    // (data != null) offline keeps the banner over readable
    // messages, unchanged.
    final offlineInitialLoad = loadFailed && _offline;
    if (data != null && _shortcutThreadId != null && !_shortcutOffered) {
      _shortcutOffered = true;
      final threadId = _shortcutThreadId!;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openShortcutAddCard(threadId);
      });
    }

    return Scaffold(
      backgroundColor: colors.surface,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _contextualHeader(colors),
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
            if (_offline)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  EnvoySpacing.space4,
                  EnvoySpacing.space3,
                  EnvoySpacing.space4,
                  0,
                ),
                child: EnvoyFeedbackStrip(
                  kind: EnvoyFeedbackKind.warning,
                  message: AppStrings.sessionOfflineBanner,
                  onRetry: () => ref
                      .read(ownerSessionProvider(widget.sessionId).notifier)
                      .reload(),
                ),
              ),
            Expanded(
              child: sessionExpired
                  ? _sessionExpired(colors)
                  : async.isLoading && data == null
                  ? _loading(colors)
                  : offlineInitialLoad
                  ? const SizedBox.shrink()
                  : loadFailed
                  ? _loadError(colors)
                  : data != null
                  ? _messageRegion(data, colors)
                  : const SizedBox.shrink(),
            ),
            if (data != null && !sessionExpired) _composerBar(colors),
          ],
        ),
      ),
    );
  }

  Widget _contextualHeader(EnvoyColors colors) {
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
          horizontal: EnvoySpacing.space3,
          vertical: EnvoySpacing.space3,
        ),
        child: Row(
          children: [
            EnvoyIconButton(
              icon: Icons.arrow_back,
              semanticLabel: AppStrings.backToSessions,
              onPressed: _goBack,
            ),
            const SizedBox(width: EnvoySpacing.space2),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    AppStrings.sessionTitle,
                    style: EnvoyTypography.heading.copyWith(
                      color: colors.onSurface,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: EnvoySpacing.space1),
                  Text(
                    AppStrings.sessionHeaderSubtitle,
                    style: EnvoyTypography.caption.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: EnvoySpacing.space2),
            EnvoyIconButton(
              icon: Icons.settings_outlined,
              semanticLabel: AppStrings.agentControlsTitle,
              onPressed: () => context.push(AppRoutes.agentControls),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sessionExpired(EnvoyColors colors) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(EnvoySpacing.space4),
      child: Column(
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
            AppStrings.sessionLoading,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ],
      ),
    );
  }

  Widget _loadError(EnvoyColors colors) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(EnvoySpacing.space4),
      child: EnvoyFeedbackStrip(
        kind: EnvoyFeedbackKind.error,
        message: AppStrings.sessionLoadError,
        onRetry: () => ref.invalidate(ownerSessionProvider(widget.sessionId)),
      ),
    );
  }

  Widget _messageRegion(SessionDetailData data, EnvoyColors colors) {
    final textTheme = Theme.of(context).textTheme;
    final showingSearch = data.searchResults != null;
    final messages = showingSearch ? data.searchResults! : data.messages;
    final working = data.working;
    final itemCount = messages.length + (working ? 1 : 0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            EnvoySpacing.space4,
            EnvoySpacing.space4,
            EnvoySpacing.space4,
            0,
          ),
          child: _searchRow(colors),
        ),
        if (showingSearch)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              EnvoySpacing.space4,
              EnvoySpacing.space4,
              EnvoySpacing.space4,
              0,
            ),
            child: Wrap(
              spacing: EnvoySpacing.space2,
              runSpacing: EnvoySpacing.space1,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  AppStrings.searchResultsHeading,
                  style: textTheme.headlineSmall,
                ),
                EnvoyButton(
                  variant: EnvoyButtonVariant.tertiary,
                  label: AppStrings.clearSearchAction,
                  onPressed: _clearSearch,
                ),
              ],
            ),
          ),
        if (!showingSearch &&
            _addOpenFor == _shortcutProposalId &&
            !_addDismissed.contains(_shortcutProposalId))
          Padding(
            padding: const EdgeInsets.fromLTRB(
              EnvoySpacing.space4,
              EnvoySpacing.space4,
              EnvoySpacing.space4,
              0,
            ),
            child: _addProposalCard(_shortcutProposalId),
          ),
        Expanded(
          child: messages.isEmpty && !working
              ? SingleChildScrollView(
                  padding: const EdgeInsets.all(EnvoySpacing.space4),
                  child: _emptyConversationCard(showingSearch, colors),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(EnvoySpacing.space4),
                  itemCount: itemCount,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: EnvoySpacing.space4),
                  itemBuilder: (context, index) {
                    if (index >= messages.length) {
                      return _workingPanel(colors);
                    }
                    final message = messages[index];
                    final isAgent =
                        message.senderKind ==
                        SessionMessageSenderKind.personalAgent;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _bubble(
                          message,
                          colors,
                          allMessages: data.messages,
                          showingSearch: showingSearch,
                        ),
                        if (!showingSearch && isAgent) ...[
                          _belowAffordances(message, data.messages),
                          _memoryCardFor(message),
                          _addCardFor(message),
                        ],
                      ],
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _emptyConversationCard(bool showingSearch, EnvoyColors colors) {
    final textTheme = Theme.of(context).textTheme;
    if (showingSearch) {
      return Text(
        AppStrings.searchNoMatches,
        style: EnvoyTypography.body.copyWith(color: colors.onSurfaceVariant),
      );
    }
    return EnvoyCard(
      borderColor: colors.outline,
      borderOpacity: EnvoyOpacity.borderStrong,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(AppStrings.sessionEmptyHeading, style: textTheme.headlineSmall),
          const SizedBox(height: EnvoySpacing.space2),
          Text(
            AppStrings.sessionEmptyBody,
            style: EnvoyTypography.body.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  bool _isLatestAgentMessage(
    SessionMessage message,
    List<SessionMessage> allMessages,
  ) {
    return message.id ==
        allMessages
            .where(
              (m) => m.senderKind == SessionMessageSenderKind.personalAgent,
            )
            .lastOrNull
            ?.id;
  }

  Widget _bubble(
    SessionMessage message,
    EnvoyColors colors, {
    required List<SessionMessage> allMessages,
    required bool showingSearch,
  }) {
    final isAgent =
        message.senderKind == SessionMessageSenderKind.personalAgent;
    final localizations = MaterialLocalizations.of(context);
    final time = localizations.formatTimeOfDay(
      TimeOfDay.fromDateTime(message.createdAt.toLocal()),
    );
    final semanticsLabel = isAgent
        ? '${AppStrings.yourPersonalAgent}: ${message.body}'
        : '${AppStrings.youLabel}: ${message.body}';
    final showThreadProposal =
        isAgent &&
        !showingSearch &&
        _isLatestAgentMessage(message, allMessages) &&
        _threadProposalFor(message.body);
    final radius = BorderRadius.only(
      topLeft: Radius.circular(isAgent ? EnvoyRadii.sm : EnvoyRadii.md),
      topRight: Radius.circular(isAgent ? EnvoyRadii.md : EnvoyRadii.sm),
      bottomLeft: Radius.circular(EnvoyRadii.md),
      bottomRight: Radius.circular(EnvoyRadii.md),
    );
    final shadows = context.envoyShadows;

    final bubble = DecoratedBox(
      decoration: BoxDecoration(
        color: isAgent ? colors.surfaceVariant : colors.primary,
        borderRadius: radius,
        border: isAgent
            ? Border.all(
                color: colors.outline.withValues(
                  alpha: EnvoyOpacity.borderStrong,
                ),
                width: EnvoyStroke.hairline,
              )
            : null,
        boxShadow: shadows.shadow1.boxShadows,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: EnvoySpacing.space4,
          vertical: EnvoySpacing.space3,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              message.body,
              style: EnvoyTypography.body.copyWith(
                color: isAgent ? colors.onSurface : colors.onPrimary,
              ),
            ),
            if (showThreadProposal) ...[
              const SizedBox(height: EnvoySpacing.space3),
              _threadProposalCard(message, allMessages),
            ],
          ],
        ),
      ),
    );

    final turn = Column(
      crossAxisAlignment: isAgent
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.end,
      children: [
        if (isAgent)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const EnvoyPill(
                label: AppStrings.yourPersonalAgent,
                tone: EnvoyPillTone.primary,
              ),
              const SizedBox(width: EnvoySpacing.space2),
              Text(
                time,
                style: EnvoyTypography.caption.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          )
        else
          Text(
            AppStrings.youAt(time),
            style: EnvoyTypography.caption.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        const SizedBox(height: EnvoySpacing.space1),
        bubble,
      ],
    );

    return Semantics(
      label: semanticsLabel,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final maxWidth =
              constraints.maxWidth *
              (isAgent
                  ? _agentBubbleMaxWidthFactor
                  : _ownerBubbleMaxWidthFactor);
          return Align(
            alignment: isAgent ? Alignment.centerLeft : Alignment.centerRight,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: turn,
            ),
          );
        },
      ),
    );
  }

  Widget _threadProposalCard(
    SessionMessage message,
    List<SessionMessage> allMessages,
  ) {
    final colors = context.envoyColors;
    return EnvoyCard(
      variant: EnvoyCardVariant.interactive,
      highlighted: true,
      padding: const EdgeInsets.all(EnvoySpacing.space3),
      onTap: () => _openJoinSheet(allMessages, message),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  AppStrings.reviewProposalAction,
                  style: EnvoyTypography.label.copyWith(
                    color: colors.onPrimaryContainer,
                  ),
                ),
              ),
              const SizedBox(width: EnvoySpacing.space2),
              Icon(
                Icons.north_east,
                size: EnvoySizes.pillIcon,
                color: colors.onPrimaryContainer,
              ),
            ],
          ),
          const SizedBox(height: EnvoySpacing.space1),
          Text(
            AppStrings.reviewProposalCaption,
            style: EnvoyTypography.caption.copyWith(
              color: colors.onPrimaryContainer,
            ),
          ),
        ],
      ),
    );
  }

  Widget _belowAffordances(
    SessionMessage message,
    List<SessionMessage> allMessages,
  ) {
    if (message.senderKind != SessionMessageSenderKind.personalAgent) {
      return const SizedBox.shrink();
    }
    final memoryDetail = _memoryProposalFor(message.body);
    final isLatestAgent = _isLatestAgentMessage(message, allMessages);
    final buttons = <Widget>[];
    if (!_memoryDismissed.contains(message.id) &&
        !_memoryConfirmed.contains(message.id)) {
      buttons.add(
        EnvoyButton(
          variant: EnvoyButtonVariant.tertiary,
          label: AppStrings.rememberThisAction,
          icon: Icons.bookmark_add_outlined,
          onPressed: () => _openMemoryCard(message, detail: memoryDetail),
        ),
      );
    }
    if (isLatestAgent && _addParticipantProposalFor(message.body)) {
      buttons.add(
        EnvoyButton(
          variant: EnvoyButtonVariant.tertiary,
          label: AppStrings.addParticipantAction,
          icon: Icons.group_add_outlined,
          onPressed: () => _openAddCard(message),
        ),
      );
    }
    if (buttons.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: EnvoySpacing.space1),
      child: Wrap(
        alignment: WrapAlignment.start,
        spacing: EnvoySpacing.space1,
        children: buttons,
      ),
    );
  }

  Widget _memoryCardFor(SessionMessage message) {
    if (message.senderKind != SessionMessageSenderKind.personalAgent) {
      return const SizedBox.shrink();
    }
    final proposal = _memoryProposalFor(message.body);
    final autoShow =
        proposal != null &&
        !_memoryDismissed.contains(message.id) &&
        !_memoryConfirmed.contains(message.id);
    final manualShow = _memoryOpenFor == message.id;
    if (!autoShow && !manualShow) return const SizedBox.shrink();
    // Seed the editable fields from the proposal on first show.
    if (autoShow && _memoryOpenFor != message.id) {
      _memoryDetail.text = proposal;
      _memoryLabel.text = _defaultMemoryLabel(proposal);
      _memoryOpenFor = message.id;
    }
    final colors = context.envoyColors;
    final busy = _memoryBusy;
    return Padding(
      padding: const EdgeInsets.only(top: EnvoySpacing.space3),
      child: EnvoyCard(
        borderColor: colors.outline,
        borderOpacity: EnvoyOpacity.borderStrong,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: EnvoyPill(
                      label: AppStrings.memoryPromptPill,
                      tone: EnvoyPillTone.primary,
                    ),
                  ),
                ),
                const SizedBox(width: EnvoySpacing.space2),
                Text(
                  AppStrings.memoryPromptFromSession,
                  style: EnvoyTypography.caption.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: EnvoySpacing.space3),
            Text(
              AppStrings.memoryPromptHeading,
              style: EnvoyTypography.label.copyWith(color: colors.onSurface),
            ),
            const SizedBox(height: EnvoySpacing.space1),
            Text(
              AppStrings.memoryPromptBody,
              style: EnvoyTypography.caption.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: EnvoySpacing.space3),
            EnvoyInputField(
              label: AppStrings.memoryLabelField,
              fieldKey: const ValueKey('memory-prompt-label'),
              controller: _memoryLabel,
              enabled: !busy && !_offline,
              autocorrect: false,
            ),
            const SizedBox(height: EnvoySpacing.space3),
            EnvoyInputField(
              label: AppStrings.memoryDetailField,
              fieldKey: const ValueKey('memory-prompt-detail'),
              controller: _memoryDetail,
              enabled: !busy && !_offline,
              maxLines: 3,
            ),
            const SizedBox(height: EnvoySpacing.space3),
            EnvoyButton(
              label: busy
                  ? AppStrings.memoryConfirming
                  : AppStrings.confirmMemoryAction,
              expand: true,
              loading: busy,
              onPressed: (busy || _offline)
                  ? null
                  : () => _confirmMemory(message),
            ),
            const SizedBox(height: EnvoySpacing.space2),
            EnvoyButton(
              variant: EnvoyButtonVariant.secondary,
              label: AppStrings.dismissMemoryAction,
              expand: true,
              onPressed: busy
                  ? null
                  : () => setState(() {
                      _memoryDismissed.add(message.id);
                      _memoryOpenFor = null;
                      _memoryError = null;
                    }),
            ),
            if (_memoryError != null) ...[
              const SizedBox(height: EnvoySpacing.space3),
              EnvoyFeedbackStrip(
                kind: EnvoyFeedbackKind.error,
                message: _memoryError!,
                onRetry: busy ? null : () => _confirmMemory(message),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _addCardFor(SessionMessage message) {
    if (message.senderKind != SessionMessageSenderKind.personalAgent) {
      return const SizedBox.shrink();
    }
    final show =
        _addOpenFor == message.id && !_addDismissed.contains(message.id);
    if (!show) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: EnvoySpacing.space3),
      child: _addProposalCard(message.id),
    );
  }

  Widget _addProposalCard(String proposalId) {
    final colors = context.envoyColors;
    final friends = _activeFriends();
    return EnvoyCard(
      borderColor: colors.outline,
      borderOpacity: EnvoyOpacity.borderStrong,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Align(
            alignment: Alignment.centerLeft,
            child: EnvoyPill(
              label: AppStrings.addParticipantAction,
              tone: EnvoyPillTone.primary,
            ),
          ),
          const SizedBox(height: EnvoySpacing.space3),
          Text(
            AppStrings.addParticipantHeading,
            style: EnvoyTypography.label.copyWith(color: colors.onSurface),
          ),
          const SizedBox(height: EnvoySpacing.space1),
          Text(
            AppStrings.addParticipantBody,
            style: EnvoyTypography.caption.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: EnvoySpacing.space3),
          FutureBuilder<List<FriendThread>>(
            future: _threadsFuture,
            builder: (context, snapshot) {
              final threads = snapshot.data ?? const <FriendThread>[];
              final hasSelected =
                  _addThreadId != null &&
                  threads.any((t) => t.id == _addThreadId);
              return DropdownButtonFormField<String>(
                key: const ValueKey('add-participant-thread'),
                initialValue: hasSelected ? _addThreadId : null,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: AppStrings.threadPickerLabel,
                ),
                items: [
                  for (final t in threads)
                    DropdownMenuItem(
                      value: t.id,
                      child: Text(
                        t.purpose,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (_addBusy || _offline)
                    ? null
                    : (value) => setState(() => _addThreadId = value),
              );
            },
          ),
          const SizedBox(height: EnvoySpacing.space3),
          DropdownButtonFormField<String>(
            key: const ValueKey('add-participant-friend'),
            initialValue: _addAccountId,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: AppStrings.addParticipantPickerLabel,
            ),
            items: [
              for (final f in friends)
                DropdownMenuItem(
                  value: _friendAccountId(f),
                  child: Text(
                    '${f.counterpartDisplayName}\'s personal agent',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (_addBusy || _offline)
                ? null
                : (value) => setState(() => _addAccountId = value),
          ),
          const SizedBox(height: EnvoySpacing.space3),
          EnvoyButton(
            label: _addBusy
                ? AppStrings.addingParticipant
                : AppStrings.confirmAddParticipantAction,
            expand: true,
            loading: _addBusy,
            onPressed: (_addBusy || _offline) ? null : _confirmAdd,
          ),
          const SizedBox(height: EnvoySpacing.space2),
          EnvoyButton(
            variant: EnvoyButtonVariant.secondary,
            label: AppStrings.dismissAddParticipantAction,
            expand: true,
            onPressed: _addBusy
                ? null
                : () => setState(() {
                    _addDismissed.add(proposalId);
                    _addOpenFor = null;
                    _addError = null;
                  }),
          ),
          if (_addError != null) ...[
            const SizedBox(height: EnvoySpacing.space3),
            EnvoyFeedbackStrip(
              kind: EnvoyFeedbackKind.error,
              message: _addError!,
              onRetry: _addBusy ? null : _confirmAdd,
            ),
          ],
        ],
      ),
    );
  }

  Widget _workingPanel(EnvoyColors colors) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: EnvoySpacing.space2),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const AgentActivityMotion(
            semanticLabel: AppStrings.agentWorkingSemantics,
          ),
          const SizedBox(height: EnvoySpacing.space1),
          Semantics(
            liveRegion: true,
            child: Text(
              AppStrings.agentWorkingStatus,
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

  Widget _searchRow(EnvoyColors colors) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                label: AppStrings.searchThisSessionLabel,
                child: TextField(
                  key: const ValueKey('session-search'),
                  controller: _search,
                  enabled: !_searching && !_offline,
                  autocorrect: false,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _runSearch(),
                  style: EnvoyTypography.body.copyWith(color: colors.onSurface),
                  decoration: InputDecoration(
                    hintText: AppStrings.searchHint,
                    prefixIcon: const Icon(
                      Icons.search,
                      size: EnvoySpacing.iconSm,
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: EnvoySpacing.space4,
                      vertical: EnvoySpacing.space3,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: EnvoySpacing.space2),
            EnvoyButton(
              variant: EnvoyButtonVariant.secondary,
              label: _searching
                  ? AppStrings.searchingAction
                  : AppStrings.searchAction,
              loading: _searching,
              onPressed: (_searching || _offline) ? null : _runSearch,
            ),
          ],
        ),
        if (_searchError != null) ...[
          const SizedBox(height: EnvoySpacing.space2),
          EnvoyFeedbackStrip(
            kind: EnvoyFeedbackKind.error,
            message: _searchError!,
            onRetry: _searching ? null : _runSearch,
          ),
        ],
      ],
    );
  }

  Widget _composerBar(EnvoyColors colors) {
    final canSend = !_sending && !_offline && _composer.text.trim().isNotEmpty;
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
                      label: AppStrings.composerLabel,
                      child: TextField(
                        key: const ValueKey('session-composer'),
                        controller: _composer,
                        enabled: !_sending,
                        minLines: 1,
                        maxLines: 4,
                        textInputAction: TextInputAction.send,
                        onChanged: (_) => setState(() {}),
                        onSubmitted: (_) => _send(),
                        style: EnvoyTypography.body.copyWith(
                          color: colors.onSurface,
                        ),
                        decoration: InputDecoration(
                          hintText: AppStrings.sessionComposerPlaceholder,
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
                  EnvoyButton(
                    label: _sending
                        ? AppStrings.sendingAction
                        : AppStrings.sendAction,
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
