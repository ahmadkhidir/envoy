// Screen 04: Friend Connections — route `/friends`
// (docs/Envoy/screens/04-friend-connections.md). Visual Focus:
// Friendship and consent list; consent state owns each row and
// safety actions stay inside the row overflow sheet. Composition
// follows Stitch screen 04. Wired to C-008..C-016 and C-052
// (FEAT-002 mutual consent, FEAT-011 safety). Friend-thread rows
// and join confirmation are the FEAT-004 slice and are not part of
// this screen's contract list. Server state lives in
// `friendshipsProvider` / `friendGroupsProvider` (ADR-004);
// this widget owns drafts, selections, and sheet phase only.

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

/// Consent state of one side of a [ListFriendshipsResponseItem], normalized across
/// the A/B wire enums.
enum _ConsentSide { pending, consented, declined, withdrawn }

extension on _ConsentSide {
  FriendshipAccountAConsentStatus get wireValue =>
      FriendshipAccountAConsentStatus.fromWire(switch (this) {
        _ConsentSide.pending => 'pending',
        _ConsentSide.consented => 'consented',
        _ConsentSide.declined => 'declined',
        _ConsentSide.withdrawn => 'withdrawn',
      });
}

_ConsentSide _sideOf(String wire) => switch (wire) {
  'consented' => _ConsentSide.consented,
  'declined' => _ConsentSide.declined,
  'withdrawn' => _ConsentSide.withdrawn,
  _ => _ConsentSide.pending,
};

class FriendConnectionsScreen extends ConsumerStatefulWidget {
  const FriendConnectionsScreen({super.key});

  @override
  ConsumerState<FriendConnectionsScreen> createState() =>
      _FriendConnectionsScreenState();
}

class _FriendConnectionsScreenState
    extends ConsumerState<FriendConnectionsScreen> {
  bool _offlineOverride = false;
  String? _screenMessage;

  // Read-through mirrors of the provider values, refreshed at the
  // top of build so the derived-state helpers below stay pure
  // functions of the current server snapshot.
  List<ListFriendshipsResponseItem> _friendships = const [];
  List<ListFriendGroupsResponseItem> _groups = const [];
  String? _myAccountId;

  bool get _offline =>
      _offlineOverride ||
      ref.read(friendshipsProvider).error is EnvoyOfflineException ||
      ref.read(friendGroupsProvider).error is EnvoyOfflineException;

  Future<void> _reloadAll() async {
    final friendships = ref.read(friendshipsProvider.notifier);
    final groups = ref.read(friendGroupsProvider.notifier);
    await Future.wait([friendships.reload(), groups.reload()]);
    if (!mounted) return;
    // A landed reload is the recovery signal (#40): clearing the
    // mutation-offline override re-enables invite/consent
    // actions without a restart. An offline reload failure keeps
    // the override (and the cached rows the notifiers preserved
    // in their prior AsyncData) with actions paused; a non-offline
    // failure means the server answered, so no offline pause.
    final offline =
        friendships.lastReloadError is EnvoyOfflineException ||
        groups.lastReloadError is EnvoyOfflineException;
    setState(() => _offlineOverride = offline);
  }

  final TextEditingController _inviteController = TextEditingController();
  bool _inviting = false;
  String? _inviteError;
  String? _inviteMessage;
  String? _inviteFieldError;

  final Map<String, _ConsentSide> _consentChoices = {};
  final Set<String> _responding = {};
  final Map<String, String> _consentErrors = {};

  final TextEditingController _groupNameController = TextEditingController();
  final Set<String> _selectedMembers = {};
  String? _editingGroupId;
  bool _savingGroup = false;
  String? _groupError;
  String? _groupFieldError;
  String? _groupMessage;

  static final RegExp _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  @override
  void initState() {
    super.initState();
  }

  @override
  void dispose() {
    _inviteController.dispose();
    _groupNameController.dispose();
    super.dispose();
  }

  // ---- derived friendship facts ------------------------------------

  bool _isMineA(ListFriendshipsResponseItem f) =>
      _myAccountId != null && f.accountAId == _myAccountId;

  String _otherAccountId(ListFriendshipsResponseItem f) =>
      _isMineA(f) ? f.accountBId : f.accountAId;

  _ConsentSide _myConsent(ListFriendshipsResponseItem f) => _sideOf(
    (_isMineA(f)
        ? f.accountAConsentStatus.wireValue
        : f.accountBConsentStatus.wireValue),
  );

  _ConsentSide _otherConsent(ListFriendshipsResponseItem f) => _sideOf(
    (_isMineA(f)
        ? f.accountBConsentStatus.wireValue
        : f.accountAConsentStatus.wireValue),
  );

  // Counterpart owner's display name from the wire
  // (counterpartDisplayName, C-008..C-012 frozen-revision-1, #34);
  // required in schema, so no id-tail fallback remains.
  String _friendLabel(ListFriendshipsResponseItem f) =>
      f.counterpartDisplayName;

  bool _isBlocked(ListFriendshipsResponseItem f) =>
      f.status == FriendshipStatus.blocked || f.blockedByAccountId != null;

  bool _needsMyConsent(ListFriendshipsResponseItem f) =>
      !_isBlocked(f) &&
      f.status == FriendshipStatus.pending &&
      _myConsent(f) == _ConsentSide.pending;

  bool _awaitingOther(ListFriendshipsResponseItem f) =>
      !_isBlocked(f) &&
      f.status == FriendshipStatus.pending &&
      _myConsent(f) == _ConsentSide.consented &&
      _otherConsent(f) == _ConsentSide.pending;

  bool _isActive(ListFriendshipsResponseItem f) =>
      !_isBlocked(f) && f.status == FriendshipStatus.active;

  bool _isOtherState(ListFriendshipsResponseItem f) =>
      !_needsMyConsent(f) && !_awaitingOther(f) && !_isActive(f);

  List<ListFriendshipsResponseItem> get _eligibleMembers =>
      _friendships.where(_isActive).toList();

  void _markOffline() {
    if (mounted) setState(() => _offlineOverride = true);
  }

  // ---- invite (C-009) ----------------------------------------------

  Future<void> _sendInvite() async {
    if (_inviting || _offline) return;
    final email = _inviteController.text.trim();
    if (!_emailPattern.hasMatch(email)) {
      setState(() => _inviteFieldError = AppStrings.invalidEmail);
      return;
    }
    setState(() {
      _inviting = true;
      _inviteError = null;
      _inviteMessage = null;
      _inviteFieldError = null;
      _screenMessage = null;
    });
    try {
      await ref.read(friendshipsProvider.notifier).invite(email);
      if (!mounted) return;
      setState(() {
        // A landed mutation proves connectivity (#40).
        _offlineOverride = false;
        _inviteMessage = AppStrings.inviteSent;
        _inviting = false;
      });
      _inviteController.clear();
    } on EnvoyOfflineException {
      _markOffline();
      if (!mounted) return;
      setState(() {
        _inviting = false;
        _inviteError = AppStrings.inviteGenericError;
      });
    } on EnvoyApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _inviting = false;
        // FEAT-002: an email matching no account creates no
        // friendship; the list is left exactly as it was.
        _inviteError = switch (error.statusCode) {
          404 => AppStrings.inviteNoAccount,
          409 => AppStrings.inviteConflict,
          _ => AppStrings.inviteGenericError,
        };
      });
    }
  }

  // ---- consent response (C-011) -------------------------------------

  Future<void> _respond(ListFriendshipsResponseItem friendship) async {
    if (_responding.contains(friendship.id) || _offline) return;
    final choice = _consentChoices[friendship.id] ?? _ConsentSide.consented;
    setState(() {
      _responding.add(friendship.id);
      _consentErrors.remove(friendship.id);
      _screenMessage = null;
    });
    try {
      await ref
          .read(friendshipsProvider.notifier)
          .respond(friendship.id, choice.wireValue);
      if (!mounted) return;
      setState(() {
        _offlineOverride = false;
        _responding.remove(friendship.id);
        _screenMessage = switch (choice) {
          _ConsentSide.consented => AppStrings.consentRecorded,
          _ConsentSide.declined => AppStrings.consentDeclined,
          _ConsentSide.withdrawn => AppStrings.consentWithdrawn,
          _ConsentSide.pending => AppStrings.consentRecorded,
        };
      });
    } on EnvoyOfflineException {
      _markOffline();
      if (!mounted) return;
      setState(() {
        _responding.remove(friendship.id);
        _consentErrors[friendship.id] = AppStrings.consentSaveError;
      });
    } on EnvoyApiException {
      if (!mounted) return;
      setState(() {
        _responding.remove(friendship.id);
        _consentErrors[friendship.id] = AppStrings.consentSaveError;
      });
    }
  }

  // ---- friend groups (C-013/C-014/C-016) ----------------------------

  void _startEditingGroup(ListFriendGroupsResponseItem group) {
    setState(() {
      _editingGroupId = group.id;
      _groupNameController.text = group.name;
      _selectedMembers
        ..clear()
        ..addAll(group.memberAccountIds);
      _groupError = null;
      _groupFieldError = null;
      _groupMessage = null;
    });
  }

  void _cancelEditingGroup() {
    setState(() {
      _editingGroupId = null;
      _groupNameController.clear();
      _selectedMembers.clear();
      _groupFieldError = null;
    });
  }

  Future<void> _saveGroup() async {
    if (_savingGroup || _offline) return;
    final name = _groupNameController.text.trim();
    if (name.isEmpty) {
      setState(() => _groupFieldError = AppStrings.groupNameRequired);
      return;
    }
    setState(() {
      _savingGroup = true;
      _groupError = null;
      _groupMessage = null;
      _groupFieldError = null;
    });
    try {
      final members = _selectedMembers.toList();
      final groups = ref.read(friendGroupsProvider.notifier);
      if (_editingGroupId == null) {
        await groups.createGroup(
          CreateFriendGroupRequest(name: name, memberAccountIds: members),
        );
      } else {
        await groups.updateGroup(
          _editingGroupId!,
          UpdateFriendGroupRequest(name: name, memberAccountIds: members),
        );
      }
      if (!mounted) return;
      setState(() {
        _offlineOverride = false;
        _savingGroup = false;
        _groupMessage = AppStrings.groupSaved;
      });
      _cancelEditingGroup();
    } on EnvoyOfflineException {
      _markOffline();
      if (!mounted) return;
      setState(() {
        _savingGroup = false;
        _groupError = AppStrings.groupSaveError;
      });
    } on EnvoyApiException {
      if (!mounted) return;
      setState(() {
        _savingGroup = false;
        _groupError = AppStrings.groupSaveError;
      });
    }
  }

  String _memberLabel(String accountId) {
    for (final f in _friendships) {
      if (_otherAccountId(f) == accountId) return _friendLabel(f);
    }
    // Group members are consenting friendships (FEAT-002), so a
    // member with no loaded friendship has no display name to show;
    // the label list filters this out rather than inventing one.
    return '';
  }

  String _memberLabels(ListFriendGroupsResponseItem group) {
    final labels = group.memberAccountIds
        .map(_memberLabel)
        .where((label) => label.isNotEmpty)
        .toList();
    return labels.isEmpty ? AppStrings.noMembersSelected : labels.join(', ');
  }

  // ---- block / withdraw / report sheet (C-011, C-012, C-052) --------

  Future<void> _openSafetySheet(ListFriendshipsResponseItem friendship) async {
    final label = _friendLabel(friendship);
    final blockedByMe =
        _myAccountId != null && friendship.blockedByAccountId == _myAccountId;
    final blockedByFriend = _isBlocked(friendship) && !blockedByMe;
    final canWithdraw =
        !blockedByFriend && _myConsent(friendship) == _ConsentSide.consented;

    String phase = 'choose'; // choose | confirmWithdraw | confirmBlock
    bool busy = false;
    String? sheetError;
    Future<void> Function()? retryAction;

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

            Future<void> run(Future<void> Function() action) async {
              refresh(() {
                busy = true;
                sheetError = null;
              });
              retryAction = () => run(action);
              try {
                await action();
              } on EnvoyOfflineException {
                _markOffline();
                refresh(() {
                  busy = false;
                  sheetError = AppStrings.sheetOffline;
                });
              } on EnvoyApiException {
                refresh(() {
                  busy = false;
                  sheetError = AppStrings.sheetError;
                });
              }
            }

            Future<void> doWithdraw() => run(() async {
              await ref
                  .read(friendshipsProvider.notifier)
                  .respond(friendship.id, _ConsentSide.withdrawn.wireValue);
              if (!mounted) return;
              setState(() {
                _offlineOverride = false;
                _screenMessage = AppStrings.consentWithdrawn;
              });
              if (sheetContext.mounted) Navigator.of(sheetContext).pop();
            });

            Future<void> doBlock() => run(() async {
              await ref.read(friendshipsProvider.notifier).block(friendship.id);
              if (!mounted) return;
              setState(() {
                _offlineOverride = false;
                _screenMessage = AppStrings.blockDone(label);
              });
              if (sheetContext.mounted) Navigator.of(sheetContext).pop();
            });

            Future<void> doReport() => run(() async {
              await ref
                  .read(friendshipsProvider.notifier)
                  .report(_otherAccountId(friendship));
              if (!mounted) return;
              setState(() {
                _offlineOverride = false;
                _screenMessage = AppStrings.reportSent;
              });
              if (sheetContext.mounted) Navigator.of(sheetContext).pop();
            });

            Widget dangerButton({
              required String label,
              required VoidCallback? onPressed,
            }) {
              return FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: colors.danger700,
                  foregroundColor: colors.danger100,
                  minimumSize: const Size(
                    EnvoySpacing.controlTouchMin,
                    EnvoySpacing.controlPrimary,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(EnvoyRadii.md),
                  ),
                ),
                onPressed: onPressed,
                child: Text(label),
              );
            }

            return SafeArea(
              child: Padding(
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
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                AppStrings.sheetTitle,
                                style: textTheme.headlineMedium,
                              ),
                              const SizedBox(height: EnvoySpacing.space2),
                              Text(
                                blockedByFriend
                                    ? AppStrings.blockedByFriendBody(label)
                                    : blockedByMe
                                    ? AppStrings.alreadyBlockedByYou(label)
                                    : phase == 'confirmWithdraw'
                                    ? AppStrings.withdrawConfirmBody(label)
                                    : phase == 'confirmBlock'
                                    ? AppStrings.blockConfirmBody(label)
                                    : AppStrings.sheetBody(label),
                                style: textTheme.bodySmall,
                              ),
                            ],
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
                    const SizedBox(height: EnvoySpacing.space4),
                    if (sheetError != null) ...[
                      InlineFeedback(
                        kind: InlineFeedbackKind.error,
                        message: sheetError!,
                        onRetry: busy ? null : retryAction,
                      ),
                      const SizedBox(height: EnvoySpacing.space4),
                    ],
                    if (busy)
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
                            AppStrings.sheetBusy,
                            style: textTheme.bodySmall,
                          ),
                        ],
                      )
                    else if (phase == 'confirmWithdraw') ...[
                      dangerButton(
                        label: AppStrings.confirmWithdraw,
                        onPressed: _offline ? null : doWithdraw,
                      ),
                      const SizedBox(height: EnvoySpacing.space2),
                      TextButton(
                        onPressed: () => refresh(() => phase = 'choose'),
                        child: const Text(AppStrings.backAction),
                      ),
                    ] else if (phase == 'confirmBlock') ...[
                      dangerButton(
                        label: AppStrings.confirmBlock,
                        onPressed: _offline ? null : doBlock,
                      ),
                      const SizedBox(height: EnvoySpacing.space2),
                      TextButton(
                        onPressed: () => refresh(() => phase = 'choose'),
                        child: const Text(AppStrings.backAction),
                      ),
                    ] else ...[
                      if (blockedByMe)
                        StatusPill(
                          label: AppStrings.pillBlocked,
                          icon: Icons.block,
                          background: colors.danger100,
                          foreground: colors.danger900,
                        ),
                      if (canWithdraw) ...[
                        OutlinedButton(
                          onPressed: _offline
                              ? null
                              : () => refresh(() => phase = 'confirmWithdraw'),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(
                              EnvoySpacing.controlTouchMin,
                              EnvoySpacing.controlPrimary,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                EnvoyRadii.md,
                              ),
                            ),
                          ),
                          child: const Text(AppStrings.withdrawAgentConsent),
                        ),
                        const SizedBox(height: EnvoySpacing.space3),
                      ],
                      if (!blockedByMe && !blockedByFriend) ...[
                        dangerButton(
                          label: AppStrings.blockFriend,
                          onPressed: _offline
                              ? null
                              : () => refresh(() => phase = 'confirmBlock'),
                        ),
                        const SizedBox(height: EnvoySpacing.space3),
                      ],
                      OutlinedButton(
                        onPressed: _offline ? null : doReport,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(
                            EnvoySpacing.controlTouchMin,
                            EnvoySpacing.controlPrimary,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(EnvoyRadii.md),
                          ),
                        ),
                        child: const Text(AppStrings.reportFriendAgent),
                      ),
                      const SizedBox(height: EnvoySpacing.space2),
                      TextButton(
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        child: const Text(AppStrings.cancelAction),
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
    final friendshipsAsync = ref.watch(friendshipsProvider);
    final groupsAsync = ref.watch(friendGroupsProvider);
    final data = friendshipsAsync.value;
    // Refresh the read-through mirrors for the derived helpers.
    _myAccountId = data?.myAccountId;
    _friendships = data?.friendships ?? const [];
    _groups = groupsAsync.value ?? const [];
    final reloading = friendshipsAsync.isLoading && data != null;
    final sessionExpired =
        friendshipsAsync.error is EnvoyApiException &&
        (friendshipsAsync.error as EnvoyApiException).isUnauthorized;
    final loadFailed = friendshipsAsync.hasError && data == null;
    // Screen 04 states are distinct (offline vs error must not
    // stack, gate #27/#38): when the initial load fails offline,
    // the banner above is the sole recovery affordance — no
    // generic load-error card, and no empty-list claim while the
    // friendships are unknown. Offline after a successful load
    // has data != null and keeps its cached rows below.
    final offlineInitialLoad = loadFailed && _offline;

    return ShellScaffold(
      title: AppStrings.friendsTitle,
      titleWidget: const Row(
        children: [
          Brandmark(size: EnvoySpacing.iconMd),
          SizedBox(width: EnvoySpacing.space2),
          Text(AppStrings.friendsTitle),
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
              message: AppStrings.friendsOfflineBanner,
              onRetry: friendshipsAsync.isLoading ? null : _reloadAll,
            ),
            shellSectionGap,
          ],
          if (sessionExpired)
            _sessionExpiredCard(colors)
          else if (friendshipsAsync.isLoading && data == null)
            _initialLoading(colors)
          else if (offlineInitialLoad)
            const SizedBox.shrink()
          else if (loadFailed)
            InlineFeedback(
              kind: InlineFeedbackKind.error,
              message: AppStrings.friendsLoadError,
              onRetry: _reloadAll,
            )
          else ...[
            if (reloading) _reloadRow(colors),
            if (_friendships.isEmpty) ...[
              _emptyCard(colors),
              shellSectionGap,
            ] else ...[
              Text(
                AppStrings.friendsLead,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: colors.textSecondary),
              ),
              const SizedBox(height: EnvoySpacing.space3),
              EnvoyCard(child: _inviteForm()),
              shellSectionGap,
              _friendshipSections(colors),
            ],
            _groupsSection(colors),
          ],
        ],
      ),
    );
  }

  Widget _sessionExpiredCard(EnvoyColors colors) {
    return Column(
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
    );
  }

  Widget _initialLoading(EnvoyColors colors) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: EnvoySpacing.space8),
      child: Column(
        children: [
          CircularProgressIndicator(
            strokeWidth: EnvoyFocus.ringWidth,
            color: colors.lagoon700,
          ),
          const SizedBox(height: EnvoySpacing.space3),
          Text(AppStrings.friendsLoading, style: textTheme.bodyMedium),
        ],
      ),
    );
  }

  Widget _reloadRow(EnvoyColors colors) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: EnvoySpacing.space3),
      child: Row(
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
          Text(AppStrings.friendsLoading, style: textTheme.bodySmall),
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
                  'assets/no-friend-connections-route/'
                  'no_friend_connections_route_light.png',
              darkAsset:
                  'assets/no-friend-connections-route/'
                  'no_friend_connections_route_dark.png',
              semanticLabel: AppStrings.noFriendConnectionsSemantics,
              maxWidth: EnvoySizes.emptyIllustrationMaxWidth,
            ),
          ),
          const SizedBox(height: EnvoySpacing.space4),
          Text(
            AppStrings.friendsEmptyHeading,
            textAlign: TextAlign.center,
            style: textTheme.headlineSmall,
          ),
          const SizedBox(height: EnvoySpacing.space2),
          Text(
            AppStrings.friendsEmptyBody,
            textAlign: TextAlign.center,
            style: textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: EnvoySpacing.space4),
          _inviteForm(),
        ],
      ),
    );
  }

  Widget _inviteForm() {
    final textTheme = Theme.of(context).textTheme;
    final colors = context.envoyColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(AppStrings.inviteHeading, style: textTheme.titleSmall),
        const SizedBox(height: EnvoySpacing.space3),
        TextField(
          key: const ValueKey('invite-email'),
          controller: _inviteController,
          enabled: !_inviting && !_offline,
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
          textInputAction: TextInputAction.send,
          onSubmitted: (_) => _sendInvite(),
          decoration: InputDecoration(
            labelText: AppStrings.inviteEmailLabel,
            hintText: AppStrings.emailPlaceholder,
            errorText: _inviteFieldError,
            prefixIcon: const Icon(
              Icons.mail_outline,
              size: EnvoySpacing.iconSm,
            ),
          ),
        ),
        const SizedBox(height: EnvoySpacing.space2),
        Text(AppStrings.inviteEmailHint, style: textTheme.bodySmall),
        const SizedBox(height: EnvoySpacing.space3),
        FilledButton(
          onPressed: (_inviting || _offline) ? null : _sendInvite,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (_inviting) ...[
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
                  _inviting
                      ? AppStrings.inviteSending
                      : AppStrings.inviteAction,
                  overflow: TextOverflow.ellipsis,
                  softWrap: false,
                ),
              ),
            ],
          ),
        ),
        if (_inviteMessage != null) ...[
          const SizedBox(height: EnvoySpacing.space3),
          InlineFeedback(
            kind: InlineFeedbackKind.success,
            message: _inviteMessage!,
          ),
        ],
        if (_inviteError != null) ...[
          const SizedBox(height: EnvoySpacing.space3),
          InlineFeedback(
            kind: InlineFeedbackKind.error,
            message: _inviteError!,
            onRetry: _inviting ? null : _sendInvite,
          ),
        ],
      ],
    );
  }

  Widget _friendshipSections(EnvoyColors colors) {
    final needs = _friendships.where(_needsMyConsent).toList();
    final awaiting = _friendships.where(_awaitingOther).toList();
    final active = _friendships.where(_isActive).toList();
    final others = _friendships.where(_isOtherState).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (needs.isNotEmpty) ...[
          _sectionHeading(AppStrings.needsConsentHeading),
          for (final f in needs) ...[
            _consentCard(f, colors),
            const SizedBox(height: EnvoySpacing.space3),
          ],
          shellSectionGap,
        ],
        if (awaiting.isNotEmpty) ...[
          _sectionHeading(AppStrings.awaitingHeading),
          for (final f in awaiting) ...[
            _pendingNotice(f, colors),
            const SizedBox(height: EnvoySpacing.space3),
          ],
          shellSectionGap,
        ],
        if (active.isNotEmpty) ...[
          _sectionHeading(AppStrings.connectedHeading(active.length)),
          for (final f in active) ...[
            _friendRow(f, colors),
            const SizedBox(height: EnvoySpacing.space3),
          ],
          shellSectionGap,
        ],
        if (others.isNotEmpty) ...[
          _sectionHeading(AppStrings.otherConnectionsHeading),
          for (final f in others) ...[
            _friendRow(f, colors),
            const SizedBox(height: EnvoySpacing.space3),
          ],
          shellSectionGap,
        ],
      ],
    );
  }

  Widget _sectionHeading(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: EnvoySpacing.space3),
      child: Text(text, style: Theme.of(context).textTheme.headlineSmall),
    );
  }

  Widget _avatar(String displayName, EnvoyColors colors) {
    final textTheme = Theme.of(context).textTheme;
    final filled = displayName.codeUnits.fold<int>(0, (a, b) => a + b).isEven;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: filled ? colors.lagoon700 : colors.lagoon100,
        shape: BoxShape.circle,
      ),
      child: SizedBox(
        width: EnvoySizes.avatar,
        height: EnvoySizes.avatar,
        child: Center(
          child: Text(
            AppStrings.initialsFor(displayName),
            style: textTheme.labelMedium?.copyWith(
              color: filled ? colors.lagoon100 : colors.lagoon900,
            ),
          ),
        ),
      ),
    );
  }

  Widget _consentCard(ListFriendshipsResponseItem f, EnvoyColors colors) {
    final textTheme = Theme.of(context).textTheme;
    final label = _friendLabel(f);
    final selected = _consentChoices[f.id] ?? _ConsentSide.consented;
    final responding = _responding.contains(f.id);
    final date = MaterialLocalizations.of(context)
        .formatMediumDate(f.createdAt);
    return EnvoyCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _avatar(label, colors),
              const SizedBox(width: EnvoySpacing.space3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: textTheme.labelLarge),
                    Text(
                      AppStrings.invitedYouCaption(label, date),
                      style: textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '${AppStrings.manageFriendSemantics} $label',
                onPressed: _offline ? null : () => _openSafetySheet(f),
                icon: const Icon(Icons.more_horiz, size: EnvoySpacing.iconSm),
              ),
            ],
          ),
          const SizedBox(height: EnvoySpacing.space3),
          RadioGroup<_ConsentSide>(
            groupValue: selected,
            onChanged: (value) {
              if (value == null || responding || _offline) return;
              setState(() => _consentChoices[f.id] = value);
            },
            child: Column(
              children: [
                for (final option in [
                  _ConsentSide.consented,
                  _ConsentSide.declined,
                  _ConsentSide.withdrawn,
                ])
                  RadioListTile<_ConsentSide>(
                    value: option,
                    enabled: !_offline && !responding,
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(switch (option) {
                      _ConsentSide.consented => AppStrings.acceptConsent,
                      _ConsentSide.declined => AppStrings.declineConsent,
                      _ConsentSide.withdrawn =>
                        AppStrings.withdrawConsentOption,
                      _ConsentSide.pending => '',
                    }, style: textTheme.labelLarge),
                  ),
              ],
            ),
          ),
          const SizedBox(height: EnvoySpacing.space2),
          FilledButton(
            onPressed: (responding || _offline) ? null : () => _respond(f),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (responding) ...[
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
                    responding
                        ? AppStrings.consentResponding
                        : AppStrings.respondAction,
                    overflow: TextOverflow.ellipsis,
                    softWrap: false,
                  ),
                ),
              ],
            ),
          ),
          if (_consentErrors[f.id] != null) ...[
            const SizedBox(height: EnvoySpacing.space3),
            InlineFeedback(
              kind: InlineFeedbackKind.error,
              message: _consentErrors[f.id]!,
              onRetry: responding ? null : () => _respond(f),
            ),
          ],
        ],
      ),
    );
  }

  Widget _pendingNotice(ListFriendshipsResponseItem f, EnvoyColors colors) {
    final textTheme = Theme.of(context).textTheme;
    final label = _friendLabel(f);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.warning100,
        borderRadius: BorderRadius.circular(EnvoyRadii.md),
        border: Border.all(color: colors.warning700),
      ),
      child: Padding(
        padding: const EdgeInsets.all(EnvoySpacing.space4),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: textTheme.labelLarge?.copyWith(
                      color: colors.warning900,
                    ),
                  ),
                  const SizedBox(height: EnvoySpacing.space1),
                  Text(
                    AppStrings.awaitingBody(label),
                    style: textTheme.bodySmall?.copyWith(
                      color: colors.warning900,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: EnvoySpacing.space2),
            StatusPill(
              label: AppStrings.pendingPill,
              icon: Icons.hourglass_top,
              background: colors.surface,
              foreground: colors.warning900,
            ),
          ],
        ),
      ),
    );
  }

  (String, IconData, Color, Color) _statePill(
    ListFriendshipsResponseItem f,
    EnvoyColors colors,
  ) {
    if (_isBlocked(f)) {
      return (
        AppStrings.pillBlocked,
        Icons.block,
        colors.danger100,
        colors.danger900,
      );
    }
    if (_isActive(f)) {
      return (
        AppStrings.pillMutualConsent,
        Icons.check_circle_outline,
        colors.lagoon100,
        colors.lagoon900,
      );
    }
    final mine = _myConsent(f);
    final theirs = _otherConsent(f);
    if (mine == _ConsentSide.withdrawn ||
        theirs == _ConsentSide.withdrawn ||
        f.status == FriendshipStatus.withdrawn) {
      return (
        AppStrings.pillWithdrawn,
        Icons.undo,
        colors.neutral100,
        colors.neutral900,
      );
    }
    if (mine == _ConsentSide.declined || theirs == _ConsentSide.declined) {
      return (
        AppStrings.pillDeclined,
        Icons.cancel_outlined,
        colors.neutral100,
        colors.neutral900,
      );
    }
    return (
      AppStrings.pendingPill,
      Icons.hourglass_top,
      colors.warning100,
      colors.warning900,
    );
  }

  String _stateCaption(ListFriendshipsResponseItem f) {
    final label = _friendLabel(f);
    if (_isBlocked(f)) {
      final blockedByMe =
          _myAccountId != null && f.blockedByAccountId == _myAccountId;
      return blockedByMe
          ? '${AppStrings.blockedByYou} · $label\'s personal agent'
          : '${AppStrings.blockedByFriend} · $label\'s personal agent';
    }
    if (_isActive(f)) return AppStrings.mutualConsentCaption(label);
    final mine = _myConsent(f);
    final theirs = _otherConsent(f);
    final parts = <String>[
      switch (mine) {
        _ConsentSide.consented => AppStrings.youConsented,
        _ConsentSide.declined => AppStrings.youDeclined,
        _ConsentSide.withdrawn => AppStrings.youWithdrawn,
        _ConsentSide.pending => AppStrings.youAwaiting,
      },
      switch (theirs) {
        _ConsentSide.consented => AppStrings.friendConsented,
        _ConsentSide.declined => AppStrings.friendDeclined,
        _ConsentSide.withdrawn => AppStrings.friendWithdrawn,
        _ConsentSide.pending => AppStrings.friendAwaiting,
      },
    ];
    return '$label\'s personal agent · ${parts.join(' · ')}';
  }

  Widget _friendRow(ListFriendshipsResponseItem f, EnvoyColors colors) {
    final textTheme = Theme.of(context).textTheme;
    final label = _friendLabel(f);
    final pill = _statePill(f, colors);
    return EnvoyCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _avatar(label, colors),
              const SizedBox(width: EnvoySpacing.space3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: textTheme.labelLarge),
                    Text(_stateCaption(f), style: textTheme.bodySmall),
                  ],
                ),
              ),
              IconButton(
                tooltip: '${AppStrings.manageFriendSemantics} $label',
                onPressed: _offline ? null : () => _openSafetySheet(f),
                icon: const Icon(Icons.more_horiz, size: EnvoySpacing.iconSm),
              ),
            ],
          ),
          const SizedBox(height: EnvoySpacing.space2),
          Align(
            alignment: Alignment.centerLeft,
            child: StatusPill(
              label: pill.$1,
              icon: pill.$2,
              background: pill.$3,
              foreground: pill.$4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _groupsSection(EnvoyColors colors) {
    final textTheme = Theme.of(context).textTheme;
    final eligible = _eligibleMembers;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                AppStrings.groupsHeading,
                style: textTheme.headlineSmall,
              ),
            ),
            Text(AppStrings.groupsScopeNote, style: textTheme.bodySmall),
          ],
        ),
        const SizedBox(height: EnvoySpacing.space3),
        if (_groups.isEmpty)
          EnvoyCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AppStrings.groupsEmptyHeading,
                  style: textTheme.titleSmall,
                ),
                const SizedBox(height: EnvoySpacing.space2),
                Text(
                  AppStrings.groupsEmptyBody,
                  style: textTheme.bodyMedium?.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
          )
        else
          for (final group in _groups) ...[
            InkWell(
              onTap: _offline ? null : () => _startEditingGroup(group),
              borderRadius: BorderRadius.circular(EnvoyRadii.md),
              child: EnvoyCard(
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(group.name, style: textTheme.labelLarge),
                          const SizedBox(height: EnvoySpacing.space1),
                          Text(
                            _memberLabels(group),
                            style: textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: EnvoySpacing.space2),
                    StatusPill(
                      label: AppStrings.membersCount(
                        group.memberAccountIds.length,
                      ),
                      icon: Icons.group_outlined,
                      background: colors.lagoon100,
                      foreground: colors.lagoon900,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: EnvoySpacing.space3),
          ],
        EnvoyCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _editingGroupId == null
                    ? AppStrings.createGroupHeading
                    : AppStrings.editGroupHeading,
                style: textTheme.titleSmall,
              ),
              if (_editingGroupId != null) ...[
                const SizedBox(height: EnvoySpacing.space2),
                Text(
                  AppStrings.editingGroupBody(_groupNameController.text),
                  style: textTheme.bodySmall,
                ),
              ],
              const SizedBox(height: EnvoySpacing.space3),
              TextField(
                key: const ValueKey('group-name'),
                controller: _groupNameController,
                enabled: !_savingGroup && !_offline,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: AppStrings.groupNameLabel,
                  hintText: AppStrings.groupNamePlaceholder,
                  errorText: _groupFieldError,
                ),
              ),
              const SizedBox(height: EnvoySpacing.space3),
              Text(AppStrings.groupMembersLegend, style: textTheme.bodySmall),
              const SizedBox(height: EnvoySpacing.space2),
              if (eligible.isEmpty)
                Text(
                  AppStrings.noEligibleMembers,
                  style: textTheme.bodyMedium?.copyWith(
                    color: colors.textSecondary,
                  ),
                )
              else
                for (final f in eligible)
                  CheckboxListTile(
                    value: _selectedMembers.contains(_otherAccountId(f)),
                    enabled: !_savingGroup && !_offline,
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(_friendLabel(f), style: textTheme.labelLarge),
                    onChanged: (checked) {
                      setState(() {
                        final id = _otherAccountId(f);
                        if (checked == true) {
                          _selectedMembers.add(id);
                        } else {
                          _selectedMembers.remove(id);
                        }
                      });
                    },
                  ),
              const SizedBox(height: EnvoySpacing.space3),
              FilledButton(
                onPressed: (_savingGroup || _offline) ? null : _saveGroup,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (_savingGroup) ...[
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
                        _savingGroup
                            ? AppStrings.savingGroup
                            : AppStrings.saveGroupAction,
                        overflow: TextOverflow.ellipsis,
                        softWrap: false,
                      ),
                    ),
                  ],
                ),
              ),
              if (_editingGroupId != null)
                TextButton(
                  onPressed: _savingGroup ? null : _cancelEditingGroup,
                  child: const Text(AppStrings.cancelEditGroup),
                ),
              if (_groupMessage != null) ...[
                const SizedBox(height: EnvoySpacing.space3),
                InlineFeedback(
                  kind: InlineFeedbackKind.success,
                  message: _groupMessage!,
                ),
              ],
              if (_groupError != null) ...[
                const SizedBox(height: EnvoySpacing.space3),
                InlineFeedback(
                  kind: InlineFeedbackKind.error,
                  message: _groupError!,
                  onRetry: _savingGroup ? null : _saveGroup,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
