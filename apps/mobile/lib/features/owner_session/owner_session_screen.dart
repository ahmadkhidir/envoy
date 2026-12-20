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
  final Set<String> _addDismissed = {};
  String? _addOpenFor;
  String? _addThreadId;
  String? _addAccountId;
  bool _addBusy = false;
  String? _addError;
  Future<List<FriendThread>>? _threadsFuture;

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
      context.replace(AppRoutes.sessionDetail(created.id));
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
                    Text(
                      AppStrings.joinSheetHeading,
                      style: textTheme.headlineMedium,
                    ),
                    const SizedBox(height: EnvoySpacing.space2),
                    Text(AppStrings.joinSheetBody, style: textTheme.bodySmall),
                    const SizedBox(height: EnvoySpacing.space2),
                    Text(
                      AppStrings.yourAgentJoinsLine,
                      style: textTheme.bodySmall,
                    ),
                    const SizedBox(height: EnvoySpacing.space4),
                    TextField(
                      key: const ValueKey('join-purpose'),
                      controller: _purpose,
                      enabled: !_joinBusy && !_offline,
                      autocorrect: false,
                      decoration: InputDecoration(
                        labelText: AppStrings.threadPurposeLabel,
                        hintText: AppStrings.threadPurposeHint,
                        errorText: _joinPurposeError,
                      ),
                    ),
                    const SizedBox(height: EnvoySpacing.space3),
                    Text(
                      AppStrings.threadParticipantsLegend,
                      style: textTheme.bodySmall,
                    ),
                    if (_joinParticipantsError != null)
                      Padding(
                        padding: const EdgeInsets.only(
                          top: EnvoySpacing.space1,
                        ),
                        child: Text(
                          _joinParticipantsError!,
                          style: textTheme.bodySmall?.copyWith(
                            color: colors.danger900,
                          ),
                        ),
                      ),
                    const SizedBox(height: EnvoySpacing.space2),
                    if (friends.isEmpty)
                      Text(
                        AppStrings.noActiveFriendsForThread,
                        style: textTheme.bodyMedium?.copyWith(
                          color: colors.textSecondary,
                        ),
                      )
                    else
                      for (final f in friends)
                        CheckboxListTile(
                          value: _joinParticipants.contains(
                            _friendAccountId(f),
                          ),
                          enabled: !_joinBusy && !_offline,
                          controlAffinity: ListTileControlAffinity.leading,
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          title: Text(
                            '${f.counterpartDisplayName}\'s personal agent',
                            style: textTheme.labelLarge,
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
                    const SizedBox(height: EnvoySpacing.space3),
                    if (_joinError != null) ...[
                      InlineFeedback(
                        kind: InlineFeedbackKind.error,
                        message: _joinError!,
                        onRetry: _joinBusy
                            ? null
                            : () => _sendJoining(sheetContext, refresh),
                      ),
                      const SizedBox(height: EnvoySpacing.space4),
                    ],
                    FilledButton(
                      onPressed: (_joinBusy || _offline)
                          ? null
                          : () => _sendJoining(sheetContext, refresh),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (_joinBusy) ...[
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
                              _joinBusy
                                  ? AppStrings.joiningSending
                                  : AppStrings.confirmJoiningAction,
                              overflow: TextOverflow.ellipsis,
                              softWrap: false,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: EnvoySpacing.space2),
                    TextButton(
                      onPressed: _joinBusy
                          ? null
                          : () => Navigator.of(sheetContext).pop(),
                      child: const Text(AppStrings.cancelJoiningAction),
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

  @override
  Widget build(BuildContext context) {
    if (_isNew) {
      return Scaffold(
        appBar: AppBar(title: const Text(AppStrings.newSessionTitle)),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(EnvoySpacing.space4),
            child: _newFailed
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_offline)
                        const InlineFeedback(
                          kind: InlineFeedbackKind.warning,
                          message: AppStrings.sessionOfflineBanner,
                        ),
                      const SizedBox(height: EnvoySpacing.space3),
                      InlineFeedback(
                        kind: InlineFeedbackKind.error,
                        message: AppStrings.sessionCreateOnOpenError,
                        onRetry: _isNewPending ? null : _createFromNew,
                      ),
                      const SizedBox(height: EnvoySpacing.space3),
                      FilledButton(
                        onPressed: _isNewPending ? null : _createFromNew,
                        child: const Text(AppStrings.retryCreateSession),
                      ),
                    ],
                  )
                : Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(
                          strokeWidth: EnvoyFocus.ringWidth,
                          color: context.envoyColors.lagoon700,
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

    final colors = context.envoyColors;
    final textTheme = Theme.of(context).textTheme;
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

    return Scaffold(
      appBar: AppBar(
        title: Text(
          data?.session == null
              ? AppStrings.sessionTitle
              : AppStrings.sessionTitle,
        ),
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_screenMessage != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  EnvoySpacing.space4,
                  EnvoySpacing.space3,
                  EnvoySpacing.space4,
                  0,
                ),
                child: InlineFeedback(
                  kind: InlineFeedbackKind.success,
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
                child: InlineFeedback(
                  kind: InlineFeedbackKind.warning,
                  message: AppStrings.sessionOfflineBanner,
                  onRetry: () => ref
                      .read(ownerSessionProvider(widget.sessionId).notifier)
                      .reload(),
                ),
              ),
            if (sessionExpired)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(EnvoySpacing.space4),
                  child: Column(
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
                  ),
                ),
              )
            else if (async.isLoading && data == null)
              Expanded(
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(
                        strokeWidth: EnvoyFocus.ringWidth,
                        color: colors.lagoon700,
                      ),
                      const SizedBox(height: EnvoySpacing.space3),
                      Text(
                        AppStrings.sessionLoading,
                        style: textTheme.bodyMedium,
                      ),
                    ],
                  ),
                ),
              )
            else if (offlineInitialLoad)
              const Expanded(child: SizedBox.shrink())
            else if (loadFailed)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(EnvoySpacing.space4),
                  child: InlineFeedback(
                    kind: InlineFeedbackKind.error,
                    message: AppStrings.sessionLoadError,
                    onRetry: () =>
                        ref.invalidate(ownerSessionProvider(widget.sessionId)),
                  ),
                ),
              )
            else if (data != null) ...[
              Expanded(child: _messageRegion(data, colors)),
              if (data.working) _workingPanel(colors),
              _searchBar(colors),
              _composerBar(colors),
            ],
          ],
        ),
      ),
    );
  }

  Widget _messageRegion(SessionDetailData data, EnvoyColors colors) {
    final textTheme = Theme.of(context).textTheme;
    final showingSearch = data.searchResults != null;
    final messages = showingSearch ? data.searchResults! : data.messages;

    Widget bubble(SessionMessage message) => _bubble(message, colors);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showingSearch) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              EnvoySpacing.space4,
              EnvoySpacing.space3,
              EnvoySpacing.space4,
              0,
            ),
            child: Text(
              AppStrings.searchResultsHeading,
              style: textTheme.headlineSmall,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              EnvoySpacing.space4,
              EnvoySpacing.space1,
              EnvoySpacing.space4,
              0,
            ),
            child: Text(AppStrings.searchScopeNote, style: textTheme.bodySmall),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              EnvoySpacing.space4,
              0,
              EnvoySpacing.space4,
              EnvoySpacing.space2,
            ),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: _clearSearch,
                child: const Text(AppStrings.clearSearchAction),
              ),
            ),
          ),
        ],
        Expanded(
          child: messages.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(EnvoySpacing.space4),
                  child: EnvoyCard(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          showingSearch
                              ? AppStrings.searchResultsHeading
                              : AppStrings.sessionEmptyHeading,
                          style: textTheme.headlineSmall,
                        ),
                        const SizedBox(height: EnvoySpacing.space2),
                        Text(
                          showingSearch
                              ? AppStrings.searchNoMatches
                              : AppStrings.sessionEmptyBody,
                          style: textTheme.bodyMedium?.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(EnvoySpacing.space4),
                  itemCount: messages.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: EnvoySpacing.space3),
                  itemBuilder: (context, index) {
                    final message = messages[index];
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        bubble(message),
                        if (!showingSearch) ...[
                          _proposalAffordances(message, data.messages),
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

  Widget _bubble(SessionMessage message, EnvoyColors colors) {
    final textTheme = Theme.of(context).textTheme;
    final isAgent =
        message.senderKind == SessionMessageSenderKind.personalAgent;
    final localizations = MaterialLocalizations.of(context);
    final time = localizations.formatTimeOfDay(
      TimeOfDay.fromDateTime(message.createdAt.toLocal()),
    );
    final semanticsLabel = isAgent
        ? '${AppStrings.yourPersonalAgent}: ${message.body}'
        : '${AppStrings.youLabel}: ${message.body}';
    final bubble = DecoratedBox(
      decoration: BoxDecoration(
        color: isAgent ? colors.surfaceSecondary : colors.lagoon700,
        borderRadius: BorderRadius.circular(EnvoyRadii.md),
        border: Border.all(color: colors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(EnvoySpacing.space3),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (isAgent) ...[
              Row(
                children: [
                  Icon(
                    Icons.smart_toy_outlined,
                    size: EnvoySpacing.iconSm,
                    color: colors.lagoon700,
                  ),
                  const SizedBox(width: EnvoySpacing.space1),
                  Flexible(
                    child: Text(
                      AppStrings.yourPersonalAgent,
                      style: textTheme.labelSmall?.copyWith(
                        color: colors.lagoon900,
                      ),
                      overflow: TextOverflow.ellipsis,
                      softWrap: false,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: EnvoySpacing.space1),
            ],
            Text(
              message.body,
              style: textTheme.bodyMedium?.copyWith(
                color: isAgent ? colors.textPrimary : colors.lagoon100,
              ),
            ),
            const SizedBox(height: EnvoySpacing.space1),
            Text(
              time,
              style: textTheme.bodySmall?.copyWith(
                color: isAgent ? colors.textSecondary : colors.lagoon100,
              ),
            ),
          ],
        ),
      ),
    );
    return Semantics(
      label: semanticsLabel,
      child: Align(
        alignment: isAgent ? Alignment.centerLeft : Alignment.centerRight,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: EnvoySizes.contentMaxWidth * 3 / 4,
          ),
          child: bubble,
        ),
      ),
    );
  }

  Widget _proposalAffordances(
    SessionMessage message,
    List<SessionMessage> allMessages,
  ) {
    if (message.senderKind != SessionMessageSenderKind.personalAgent) {
      return const SizedBox.shrink();
    }
    final memoryDetail = _memoryProposalFor(message.body);
    final isLatestAgent =
        message.id ==
        allMessages
            .where(
              (m) => m.senderKind == SessionMessageSenderKind.personalAgent,
            )
            .lastOrNull
            ?.id;
    final buttons = <Widget>[];
    if (!_memoryDismissed.contains(message.id) &&
        !_memoryConfirmed.contains(message.id)) {
      buttons.add(
        TextButton(
          onPressed: () => _openMemoryCard(message, detail: memoryDetail),
          child: const Text(AppStrings.rememberThisAction),
        ),
      );
    }
    if (isLatestAgent && _threadProposalFor(message.body)) {
      buttons.add(
        TextButton(
          onPressed: () => _openJoinSheet(allMessages, message),
          child: const Text(AppStrings.reviewProposalAction),
        ),
      );
    }
    if (isLatestAgent && _addParticipantProposalFor(message.body)) {
      buttons.add(
        TextButton(
          onPressed: () => _openAddCard(message),
          child: const Text(AppStrings.addParticipantAction),
        ),
      );
    }
    if (buttons.isEmpty) return const SizedBox.shrink();
    return Wrap(
      alignment: WrapAlignment.start,
      spacing: EnvoySpacing.space1,
      children: buttons,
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
    final textTheme = Theme.of(context).textTheme;
    final busy = _memoryBusy;
    return Padding(
      padding: const EdgeInsets.only(top: EnvoySpacing.space2),
      child: EnvoyCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(AppStrings.memoryPromptHeading, style: textTheme.titleSmall),
            const SizedBox(height: EnvoySpacing.space1),
            Text(AppStrings.memoryPromptBody, style: textTheme.bodySmall),
            const SizedBox(height: EnvoySpacing.space3),
            TextField(
              key: const ValueKey('memory-prompt-label'),
              controller: _memoryLabel,
              enabled: !busy && !_offline,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: AppStrings.memoryLabelField,
              ),
            ),
            const SizedBox(height: EnvoySpacing.space2),
            TextField(
              key: const ValueKey('memory-prompt-detail'),
              controller: _memoryDetail,
              enabled: !busy && !_offline,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: AppStrings.memoryDetailField,
              ),
            ),
            const SizedBox(height: EnvoySpacing.space3),
            FilledButton(
              onPressed: (busy || _offline)
                  ? null
                  : () => _confirmMemory(message),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (busy) ...[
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
                      busy
                          ? AppStrings.memoryConfirming
                          : AppStrings.confirmMemoryAction,
                      overflow: TextOverflow.ellipsis,
                      softWrap: false,
                    ),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: busy
                  ? null
                  : () => setState(() {
                      _memoryDismissed.add(message.id);
                      _memoryOpenFor = null;
                      _memoryError = null;
                    }),
              child: const Text(AppStrings.dismissMemoryAction),
            ),
            if (_memoryError != null) ...[
              const SizedBox(height: EnvoySpacing.space2),
              InlineFeedback(
                kind: InlineFeedbackKind.error,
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
    final show =
        _addOpenFor == message.id && !_addDismissed.contains(message.id);
    if (!show || message.senderKind != SessionMessageSenderKind.personalAgent) {
      return const SizedBox.shrink();
    }
    final textTheme = Theme.of(context).textTheme;
    final friends = _activeFriends();
    return Padding(
      padding: const EdgeInsets.only(top: EnvoySpacing.space2),
      child: EnvoyCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(AppStrings.addParticipantHeading, style: textTheme.titleSmall),
            const SizedBox(height: EnvoySpacing.space1),
            Text(AppStrings.addParticipantBody, style: textTheme.bodySmall),
            const SizedBox(height: EnvoySpacing.space3),
            FutureBuilder<List<FriendThread>>(
              future: _threadsFuture,
              builder: (context, snapshot) {
                final threads = snapshot.data ?? const <FriendThread>[];
                return DropdownButtonFormField<String>(
                  key: const ValueKey('add-participant-thread'),
                  initialValue: _addThreadId,
                  decoration: const InputDecoration(
                    labelText: AppStrings.threadPickerLabel,
                  ),
                  items: [
                    for (final t in threads)
                      DropdownMenuItem(value: t.id, child: Text(t.purpose)),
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
              decoration: const InputDecoration(
                labelText: AppStrings.addParticipantPickerLabel,
              ),
              items: [
                for (final f in friends)
                  DropdownMenuItem(
                    value: _friendAccountId(f),
                    child: Text(
                      '${f.counterpartDisplayName}\'s personal agent',
                    ),
                  ),
              ],
              onChanged: (_addBusy || _offline)
                  ? null
                  : (value) => setState(() => _addAccountId = value),
            ),
            const SizedBox(height: EnvoySpacing.space3),
            FilledButton(
              onPressed: (_addBusy || _offline) ? null : _confirmAdd,
              child: Text(
                _addBusy
                    ? AppStrings.addingParticipant
                    : AppStrings.confirmAddParticipantAction,
              ),
            ),
            TextButton(
              onPressed: _addBusy
                  ? null
                  : () => setState(() {
                      _addDismissed.add(message.id);
                      _addOpenFor = null;
                      _addError = null;
                    }),
              child: const Text(AppStrings.dismissAddParticipantAction),
            ),
            if (_addError != null) ...[
              const SizedBox(height: EnvoySpacing.space2),
              InlineFeedback(
                kind: InlineFeedbackKind.error,
                message: _addError!,
                onRetry: _addBusy ? null : _confirmAdd,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _workingPanel(EnvoyColors colors) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        EnvoySpacing.space4,
        0,
        EnvoySpacing.space4,
        EnvoySpacing.space3,
      ),
      child: EnvoyCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AgentActivityMotion(
              semanticLabel: AppStrings.agentWorkingSemantics,
            ),
            const SizedBox(height: EnvoySpacing.space2),
            Semantics(
              liveRegion: true,
              child: Text(
                '${AppStrings.yourPersonalAgent} — ${AppStrings.agentWorkingStatus}',
                style: textTheme.bodySmall?.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _searchBar(EnvoyColors colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        EnvoySpacing.space4,
        0,
        EnvoySpacing.space4,
        EnvoySpacing.space3,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('session-search'),
                  controller: _search,
                  enabled: !_searching && !_offline,
                  autocorrect: false,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _runSearch(),
                  decoration: const InputDecoration(
                    labelText: AppStrings.searchThisSessionLabel,
                    hintText: AppStrings.searchThisSessionHint,
                    prefixIcon: Icon(Icons.search, size: EnvoySpacing.iconSm),
                  ),
                ),
              ),
              const SizedBox(width: EnvoySpacing.space2),
              OutlinedButton(
                onPressed: (_searching || _offline) ? null : _runSearch,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(
                    EnvoySpacing.controlTouchMin,
                    EnvoySpacing.controlPrimary,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(EnvoyRadii.md),
                  ),
                ),
                child: Text(
                  _searching
                      ? AppStrings.sendingAction
                      : AppStrings.searchAction,
                ),
              ),
            ],
          ),
          if (_searchError != null) ...[
            const SizedBox(height: EnvoySpacing.space2),
            InlineFeedback(
              kind: InlineFeedbackKind.error,
              message: _searchError!,
              onRetry: _searching ? null : _runSearch,
            ),
          ],
        ],
      ),
    );
  }

  Widget _composerBar(EnvoyColors colors) {
    final canSend = !_sending && !_offline && _composer.text.trim().isNotEmpty;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceSecondary,
        border: Border(top: BorderSide(color: colors.border)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(EnvoySpacing.space3),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('session-composer'),
                    controller: _composer,
                    enabled: !_sending,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _send(),
                    decoration: const InputDecoration(
                      labelText: AppStrings.composerLabel,
                      hintText: AppStrings.composerHint,
                    ),
                  ),
                ),
                const SizedBox(width: EnvoySpacing.space2),
                FilledButton(
                  onPressed: canSend ? _send : null,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_sending) ...[
                        SizedBox(
                          width: EnvoySpacing.iconSm,
                          height: EnvoySpacing.iconSm,
                          child: CircularProgressIndicator(
                            strokeWidth: EnvoyFocus.ringWidth,
                            color: colors.lagoon100,
                          ),
                        ),
                        const SizedBox(width: EnvoySpacing.space1),
                      ],
                      Text(
                        _sending
                            ? AppStrings.sendingAction
                            : AppStrings.sendAction,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (_sendError != null) ...[
              const SizedBox(height: EnvoySpacing.space2),
              InlineFeedback(
                kind: InlineFeedbackKind.error,
                message: _sendError!,
                onRetry: _sending ? null : _send,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
