// Screen 04: Friend Connections — route `/friends`
// (docs/Envoy/screens/04-friend-connections.md). Visual Focus:
// Friendship and consent list; consent state owns each row and
// safety actions stay inside the row overflow sheet. Composition
// translates Stitch screen 04 on the #66 DS primitives: the fixed
// app-shell header ("Friends") + 5-tab bottom nav (Friends active),
// one "Invite friend" action (in the intro row once a friendship
// exists, inside the empty card otherwise), the consent action card
// with accept/decline/withdraw pills and primary response, the
// awaiting-consent warning notice, connected-friend rows with the
// overflow "..." control, friend-thread rows, and friend groups as
// secondary list sections. Each list section is one bordered surface
// with hairline row dividers; the create/edit group form stays
// collapsed behind a "New group" entry, and the invite/safety/join
// sheets each use a single header close pattern. Wired to
// C-008..C-016, C-024, C-028 and C-052 (FEAT-002 mutual consent,
// FEAT-004 joining confirmation, FEAT-011 safety). Server state lives
// in `friendshipsProvider` / `friendGroupsProvider` (ADR-004); this
// widget owns drafts, selections, and sheet phase only.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/client/envoy_api.dart';
import '../../data/client/providers.dart';
import '../../data/envoy_models.dart';
import '../../features/friend_thread/thread_providers.dart';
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

  List<FriendThread> _threads = const [];
  Map<String, List<ThreadParticipant>> _threadParticipants = const {};
  bool _threadsLoading = true;
  Object? _threadsLastError;
  final Set<String> _joinedThreadIds = {};
  final Set<String> _declinedThreadIds = {};

  bool get _offline =>
      _offlineOverride ||
      ref.read(friendshipsProvider).error is EnvoyOfflineException ||
      ref.read(friendGroupsProvider).error is EnvoyOfflineException ||
      _threadsLastError is EnvoyOfflineException;

  Future<void> _fetchThreads() async {
    try {
      await ref.read(sessionRestoredProvider.future);
      final api = ref.read(friendThreadApiProvider);
      final threads = await api.listFriendThreads();
      final participantLists = await Future.wait([
        for (final thread in threads) api.listThreadParticipants(thread.id),
      ]);
      if (!mounted) return;
      setState(() {
        _threads = threads;
        _threadParticipants = {
          for (var i = 0; i < threads.length; i++)
            threads[i].id: participantLists[i],
        };
        _threadsLoading = false;
        _threadsLastError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _threadsLoading = false;
        _threadsLastError = error;
      });
    }
  }

  Future<void> _reloadThreads() async {
    if (mounted) {
      setState(() {
        _threadsLoading = true;
        _threadsLastError = null;
      });
    }
    await _fetchThreads();
  }

  Future<void> _reloadAll() async {
    final friendships = ref.read(friendshipsProvider.notifier);
    final groups = ref.read(friendGroupsProvider.notifier);
    await Future.wait([
      friendships.reload(),
      groups.reload(),
      _reloadThreads(),
    ]);
    if (!mounted) return;
    // A landed reload is the recovery signal (#40): clearing the
    // mutation-offline override re-enables invite/consent
    // actions without a restart. An offline reload failure keeps
    // the override (and the cached rows the notifiers preserved
    // in their prior AsyncData) with actions paused; a non-offline
    // failure means the server answered, so no offline pause.
    final offline =
        friendships.lastReloadError is EnvoyOfflineException ||
        groups.lastReloadError is EnvoyOfflineException ||
        _threadsLastError is EnvoyOfflineException;
    setState(() => _offlineOverride = offline);
  }

  final TextEditingController _inviteController = TextEditingController();
  bool _inviting = false;
  String? _inviteError;
  String? _inviteFieldError;

  final Map<String, _ConsentSide> _consentChoices = {};
  final Set<String> _responding = {};
  final Map<String, String> _consentErrors = {};

  final TextEditingController _groupNameController = TextEditingController();
  final Set<String> _selectedMembers = {};
  bool _groupFormOpen = false;
  String? _editingGroupId;
  bool _savingGroup = false;
  String? _groupError;
  String? _groupFieldError;
  String? _groupMessage;

  static final RegExp _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  @override
  void initState() {
    super.initState();
    _fetchThreads();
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

  Future<void> _openInviteSheet() async {
    if (_offline) return;
    _inviteError = null;
    _inviteFieldError = null;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, refresh) {
            Future<void> submit() async {
              if (_inviting || _offline) return;
              final email = _inviteController.text.trim();
              if (!_emailPattern.hasMatch(email)) {
                setState(() => _inviteFieldError = AppStrings.invalidEmail);
                refresh(() {});
                return;
              }
              setState(() {
                _inviting = true;
                _inviteError = null;
                _inviteFieldError = null;
                _screenMessage = null;
              });
              refresh(() {});
              try {
                await ref.read(friendshipsProvider.notifier).invite(email);
                if (!mounted) return;
                setState(() {
                  // A landed mutation proves connectivity (#40).
                  _offlineOverride = false;
                  _screenMessage = AppStrings.inviteSent;
                  _inviting = false;
                });
                _inviteController.clear();
                if (sheetContext.mounted) Navigator.of(sheetContext).pop();
              } on EnvoyOfflineException {
                _markOffline();
                if (!mounted) return;
                setState(() {
                  _inviting = false;
                  _inviteError = AppStrings.inviteGenericError;
                });
                refresh(() {});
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
                refresh(() {});
              }
            }

            return SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.of(context).viewInsets.bottom,
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(EnvoySpacing.space5),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const _SheetHandle(),
                      const SizedBox(height: EnvoySpacing.space4),
                      _SheetHeader(
                        title: AppStrings.inviteHeading,
                        closeLabel: AppStrings.closeAction,
                        onClose: _inviting
                            ? null
                            : () => Navigator.of(sheetContext).pop(),
                      ),
                      const SizedBox(height: EnvoySpacing.space4),
                      EnvoyInputField(
                        fieldKey: const ValueKey('invite-email'),
                        label: AppStrings.inviteEmailLabel,
                        controller: _inviteController,
                        hintText: AppStrings.emailPlaceholder,
                        supportingText: AppStrings.inviteEmailHint,
                        errorText: _inviteFieldError,
                        leadingIcon: Icons.mail_outline,
                        enabled: !_inviting && !_offline,
                        autocorrect: false,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => submit(),
                      ),
                      if (_inviteError != null) ...[
                        const SizedBox(height: EnvoySpacing.space4),
                        EnvoyFeedbackStrip(
                          kind: EnvoyFeedbackKind.error,
                          message: _inviteError!,
                          onRetry: (_inviting || _offline) ? null : submit,
                        ),
                      ],
                      const SizedBox(height: EnvoySpacing.space4),
                      EnvoyButton(
                        key: const ValueKey('invite-submit'),
                        label: _inviting
                            ? AppStrings.inviteSending
                            : AppStrings.inviteAction,
                        icon: Icons.person_add_alt_1,
                        expand: true,
                        loading: _inviting,
                        onPressed: (_inviting || _offline) ? null : submit,
                      ),
                      if (_offline) ...[
                        const SizedBox(height: EnvoySpacing.space3),
                        EnvoyFeedbackStrip(
                          kind: EnvoyFeedbackKind.warning,
                          message: AppStrings.friendsOfflineBanner,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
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

  void _openCreateGroup() {
    if (_offline) return;
    setState(() {
      _groupFormOpen = true;
      _editingGroupId = null;
      _groupNameController.clear();
      _selectedMembers.clear();
      _groupError = null;
      _groupFieldError = null;
      _groupMessage = null;
    });
  }

  void _startEditingGroup(ListFriendGroupsResponseItem group) {
    setState(() {
      _groupFormOpen = true;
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
      _groupFormOpen = false;
      _editingGroupId = null;
      _groupNameController.clear();
      _selectedMembers.clear();
      _groupFieldError = null;
      _groupError = null;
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
        _groupFormOpen = false;
        _editingGroupId = null;
        _groupNameController.clear();
        _selectedMembers.clear();
        _groupFieldError = null;
        _groupError = null;
      });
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

            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(EnvoySpacing.space5),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _SheetHandle(),
                    const SizedBox(height: EnvoySpacing.space4),
                    _SheetHeader(
                      title: AppStrings.sheetTitle,
                      caption: blockedByFriend
                          ? AppStrings.blockedByFriendBody(label)
                          : blockedByMe
                          ? AppStrings.alreadyBlockedByYou(label)
                          : phase == 'confirmWithdraw'
                          ? AppStrings.withdrawConfirmBody(label)
                          : phase == 'confirmBlock'
                          ? AppStrings.blockConfirmBody(label)
                          : AppStrings.sheetBody(label),
                      closeLabel: AppStrings.closeAction,
                      onClose: busy
                          ? null
                          : () => Navigator.of(sheetContext).pop(),
                    ),
                    const SizedBox(height: EnvoySpacing.space4),
                    if (sheetError != null) ...[
                      EnvoyFeedbackStrip(
                        kind: EnvoyFeedbackKind.error,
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
                              color: colors.primary,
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
                      EnvoyButton(
                        variant: EnvoyButtonVariant.destructive,
                        label: AppStrings.confirmWithdraw,
                        expand: true,
                        onPressed: _offline ? null : doWithdraw,
                      ),
                      const SizedBox(height: EnvoySpacing.space2),
                      EnvoyButton(
                        variant: EnvoyButtonVariant.tertiary,
                        label: AppStrings.backAction,
                        expand: true,
                        onPressed: () => refresh(() => phase = 'choose'),
                      ),
                    ] else if (phase == 'confirmBlock') ...[
                      EnvoyButton(
                        variant: EnvoyButtonVariant.destructive,
                        label: AppStrings.confirmBlock,
                        expand: true,
                        onPressed: _offline ? null : doBlock,
                      ),
                      const SizedBox(height: EnvoySpacing.space2),
                      EnvoyButton(
                        variant: EnvoyButtonVariant.tertiary,
                        label: AppStrings.backAction,
                        expand: true,
                        onPressed: () => refresh(() => phase = 'choose'),
                      ),
                    ] else ...[
                      if (blockedByMe) ...[
                        const Align(
                          alignment: Alignment.centerLeft,
                          child: EnvoyPill(
                            label: AppStrings.pillBlocked,
                            tone: EnvoyPillTone.danger,
                            icon: Icons.block,
                          ),
                        ),
                        const SizedBox(height: EnvoySpacing.space3),
                      ],
                      if (canWithdraw) ...[
                        EnvoyButton(
                          variant: EnvoyButtonVariant.secondary,
                          label: AppStrings.withdrawAgentConsent,
                          expand: true,
                          onPressed: _offline
                              ? null
                              : () => refresh(() => phase = 'confirmWithdraw'),
                        ),
                        const SizedBox(height: EnvoySpacing.space3),
                      ],
                      if (!blockedByMe && !blockedByFriend) ...[
                        EnvoyButton(
                          variant: EnvoyButtonVariant.destructive,
                          label: AppStrings.blockFriend,
                          expand: true,
                          onPressed: _offline
                              ? null
                              : () => refresh(() => phase = 'confirmBlock'),
                        ),
                        const SizedBox(height: EnvoySpacing.space3),
                      ],
                      EnvoyButton(
                        variant: EnvoyButtonVariant.secondary,
                        label: AppStrings.reportFriendAgent,
                        expand: true,
                        onPressed: _offline ? null : doReport,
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

  // ---- friend threads (C-024/C-026/C-028; FEAT-004) -----------------

  ThreadParticipant? _myThreadParticipant(String threadId) {
    final list = _threadParticipants[threadId];
    if (list == null) return null;
    for (final participant in list) {
      if (participant.accountId == _myAccountId) return participant;
    }
    return null;
  }

  String _threadParticipantAgentLabel(ThreadParticipant participant) {
    if (participant.accountId == _myAccountId) {
      return AppStrings.threadJoinSelfAgent;
    }
    for (final friendship in _friendships) {
      final other = _isMineA(friendship)
          ? friendship.accountBId
          : friendship.accountAId;
      if (other == participant.accountId) {
        return AppStrings.friendAgentName(friendship.counterpartDisplayName);
      }
    }
    return AppStrings.personalAgentFallbackLabel(participant.personalAgentId);
  }

  Map<String, List<ThreadParticipant>> _withParticipant(
    Map<String, List<ThreadParticipant>> current,
    String threadId,
    ThreadParticipant updated,
  ) {
    final list = List<ThreadParticipant>.of(current[threadId] ?? const []);
    final index = list.indexWhere(
      (p) => p.id == updated.id || p.accountId == updated.accountId,
    );
    if (index >= 0) {
      list[index] = updated;
    } else {
      list.add(updated);
    }
    return {...current, threadId: list};
  }

  Future<void> _openJoinSheet(FriendThread thread) async {
    var participants = List<ThreadParticipant>.of(
      _threadParticipants[thread.id] ?? const [],
    );
    try {
      final fresh = await ref
          .read(friendThreadApiProvider)
          .listThreadParticipants(thread.id);
      participants = fresh;
      if (mounted) {
        setState(() {
          _threadParticipants = {..._threadParticipants, thread.id: fresh};
        });
      }
    } catch (_) {
      // Use the participants already loaded with the thread card.
    }
    if (!mounted) return;
    bool busy = false;
    String? sheetError;
    ThreadParticipantJoiningStatus? lastStatus;
    ThreadParticipantJoiningStatus? lastSubmitted;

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
              if (busy || _offline) return;
              lastStatus = status;
              refresh(() {
                busy = true;
                lastSubmitted = status;
                sheetError = null;
              });
              try {
                final updated = await ref
                    .read(friendThreadApiProvider)
                    .recordJoiningDecision(thread.id, status);
                if (!mounted) return;
                setState(() {
                  _offlineOverride = false;
                  _threadParticipants = _withParticipant(
                    _threadParticipants,
                    thread.id,
                    updated,
                  );
                  if (status == ThreadParticipantJoiningStatus.confirmed) {
                    _joinedThreadIds.add(thread.id);
                    _declinedThreadIds.remove(thread.id);
                    _screenMessage = AppStrings.threadJoined;
                  } else {
                    _declinedThreadIds.add(thread.id);
                    _joinedThreadIds.remove(thread.id);
                    _screenMessage = AppStrings.threadDeclined;
                  }
                });
                if (sheetContext.mounted) Navigator.of(sheetContext).pop();
              } on EnvoyOfflineException {
                _markOffline();
                refresh(() {
                  busy = false;
                  sheetError = AppStrings.threadJoinOffline;
                });
              } on EnvoyApiException {
                refresh(() {
                  busy = false;
                  sheetError = AppStrings.threadJoinError;
                });
              }
            }

            final disabled = busy || _offline;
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
                                label: participants.length > 2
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
                                style: textTheme.bodySmall,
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
                            style: textTheme.bodySmall,
                          ),
                          const SizedBox(height: EnvoySpacing.space1),
                          Text(
                            thread.purpose,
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
                            AppStrings.threadJoinAgentsCount(
                              participants.length,
                            ),
                            style: textTheme.bodySmall,
                          ),
                          const SizedBox(height: EnvoySpacing.space2),
                          Wrap(
                            spacing: EnvoySpacing.space2,
                            runSpacing: EnvoySpacing.space2,
                            children: [
                              for (final participant in participants)
                                EnvoyPill(
                                  label: _threadParticipantAgentLabel(
                                    participant,
                                  ),
                                  tone: participant.accountId == _myAccountId
                                      ? EnvoyPillTone.primarySolid
                                      : EnvoyPillTone.primary,
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (_offline || sheetError != null) ...[
                      const SizedBox(height: EnvoySpacing.space4),
                      EnvoyFeedbackStrip(
                        kind: _offline
                            ? EnvoyFeedbackKind.warning
                            : EnvoyFeedbackKind.error,
                        message: _offline
                            ? AppStrings.threadJoinOffline
                            : sheetError!,
                        onRetry: (_offline || busy || lastStatus == null)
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
                        // Side by side where both labels fit
                        // (Stitch sheet footer); stack on the
                        // narrowest target so neither action
                        // truncates.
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

    return EnvoyAppShell(
      title: AppStrings.friendsTitle,
      activeTab: EnvoyShellTab.friends,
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
                message: AppStrings.friendsOfflineBanner,
                onRetry: friendshipsAsync.isLoading ? null : _reloadAll,
              ),
              const SizedBox(height: EnvoySpacing.space4),
            ],
            if (sessionExpired)
              _sessionExpiredCard()
            else if (friendshipsAsync.isLoading && data == null)
              _initialLoading(colors)
            else if (offlineInitialLoad)
              const SizedBox.shrink()
            else if (loadFailed)
              EnvoyFeedbackStrip(
                kind: EnvoyFeedbackKind.error,
                message: AppStrings.friendsLoadError,
                onRetry: _reloadAll,
              )
            else ...[
              if (_friendships.isEmpty) ...[
                _emptyCard(colors),
                const SizedBox(height: EnvoySpacing.space5),
              ] else ...[
                _inviteRow(colors),
                const SizedBox(height: EnvoySpacing.space5),
                if (reloading) _reloadRow(colors),
                _friendshipSections(colors),
              ],
              _threadsSection(colors),
              const SizedBox(height: EnvoySpacing.space5),
              _groupsSection(colors),
            ],
          ],
        ),
      ),
    );
  }

  Widget _sessionExpiredCard() {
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

  Widget _initialLoading(EnvoyColors colors) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: EnvoySpacing.space8),
      child: Column(
        children: [
          CircularProgressIndicator(
            strokeWidth: EnvoyFocus.ringWidth,
            color: colors.primary,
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
              color: colors.primary,
            ),
          ),
          const SizedBox(width: EnvoySpacing.space2),
          Text(AppStrings.friendsLoading, style: textTheme.bodySmall),
        ],
      ),
    );
  }

  Widget _inviteRow(EnvoyColors colors) {
    return Row(
      children: [
        Expanded(
          child: Text(
            AppStrings.friendsLead,
            style: EnvoyTypography.body.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(width: EnvoySpacing.space3),
        EnvoyButton(
          key: const ValueKey('invite-friend'),
          variant: EnvoyButtonVariant.secondary,
          label: AppStrings.inviteAction,
          icon: Icons.person_add_alt_1,
          onPressed: _offline ? null : _openInviteSheet,
        ),
      ],
    );
  }

  Widget _emptyCard(EnvoyColors colors) {
    final textTheme = Theme.of(context).textTheme;
    return EnvoyCard(
      borderColor: colors.outline,
      borderOpacity: EnvoyOpacity.borderStrong,
      padding: const EdgeInsets.all(EnvoySpacing.space5),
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
            style: EnvoyTypography.body.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: EnvoySpacing.space4),
          EnvoyButton(
            key: const ValueKey('invite-friend'),
            label: AppStrings.inviteAction,
            icon: Icons.person_add_alt_1,
            expand: true,
            onPressed: _offline ? null : _openInviteSheet,
          ),
        ],
      ),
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
          for (var i = 0; i < needs.length; i++) ...[
            _consentCard(needs[i], colors),
            if (i < needs.length - 1)
              const SizedBox(height: EnvoySpacing.space3),
          ],
          const SizedBox(height: EnvoySpacing.space4),
        ],
        if (awaiting.isNotEmpty) ...[
          _sectionHeading(AppStrings.awaitingHeading),
          for (var i = 0; i < awaiting.length; i++) ...[
            _pendingNotice(awaiting[i], colors),
            if (i < awaiting.length - 1)
              const SizedBox(height: EnvoySpacing.space3),
          ],
          const SizedBox(height: EnvoySpacing.space4),
        ],
        if (active.isNotEmpty) ...[
          _sectionHeading(AppStrings.connectedHeading(active.length)),
          _listSurface(colors, [
            for (var i = 0; i < active.length; i++)
              _friendRow(active[i], colors, filled: i.isEven),
          ]),
          const SizedBox(height: EnvoySpacing.space4),
        ],
        if (others.isNotEmpty) ...[
          _sectionHeading(AppStrings.otherConnectionsHeading),
          _listSurface(colors, [
            for (final f in others) _friendRow(f, colors, filled: false),
          ]),
          const SizedBox(height: EnvoySpacing.space4),
        ],
      ],
    );
  }

  /// One bordered surface for a section's rows, with hairline dividers
  /// between them so the page stays a list rather than a stack of
  /// separate cards.
  Widget _listSurface(EnvoyColors colors, List<Widget> rows) {
    return EnvoyCard(
      padding: EdgeInsets.zero,
      borderColor: colors.outline,
      borderOpacity: EnvoyOpacity.borderStrong,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0)
              Divider(
                height: EnvoyStroke.hairline,
                thickness: EnvoyStroke.hairline,
                color: colors.outline.withValues(
                  alpha: EnvoyOpacity.borderSubtle,
                ),
              ),
            rows[i],
          ],
        ],
      ),
    );
  }

  Widget _emptyPrompt(
    EnvoyColors colors, {
    required String title,
    required String body,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: EnvoyTypography.label.copyWith(color: colors.onSurface),
        ),
        const SizedBox(height: EnvoySpacing.space1),
        Text(
          body,
          style: EnvoyTypography.caption.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _sectionHeading(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: EnvoySpacing.space3),
      child: Text(text, style: Theme.of(context).textTheme.headlineSmall),
    );
  }

  Widget _avatar(
    String displayName,
    EnvoyColors colors, {
    required bool filled,
  }) {
    final textTheme = Theme.of(context).textTheme;
    return ExcludeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: filled ? colors.primary : colors.primaryContainer,
          shape: BoxShape.circle,
        ),
        child: SizedBox(
          width: EnvoySizes.avatar,
          height: EnvoySizes.avatar,
          child: Center(
            child: Text(
              AppStrings.initialsFor(displayName),
              style: textTheme.labelLarge?.copyWith(
                color: filled ? colors.onPrimary : colors.onPrimaryContainer,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _consentCard(ListFriendshipsResponseItem f, EnvoyColors colors) {
    final label = _friendLabel(f);
    final selected = _consentChoices[f.id] ?? _ConsentSide.consented;
    final responding = _responding.contains(f.id);
    final disabled = responding || _offline;
    final date = MaterialLocalizations.of(context)
        .formatMediumDate(f.createdAt);

    void choose(_ConsentSide value) {
      if (disabled) return;
      setState(() => _consentChoices[f.id] = value);
    }

    return EnvoyCard(
      borderColor: colors.lagoon500,
      borderOpacity: EnvoyOpacity.borderSubtle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _avatar(label, colors, filled: false),
              const SizedBox(width: EnvoySpacing.space3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: EnvoyTypography.label.copyWith(
                        color: colors.onSurface,
                      ),
                    ),
                    Text(
                      AppStrings.invitedYouCaption(label, date),
                      style: EnvoyTypography.caption.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: EnvoySpacing.space2),
              _OverflowButton(
                tooltip: '${AppStrings.manageFriendSemantics} $label',
                onPressed: _offline ? null : () => _openSafetySheet(f),
              ),
            ],
          ),
          const SizedBox(height: EnvoySpacing.space3),
          Semantics(
            label: 'Consent decision for $label',
            child: RadioGroup<_ConsentSide>(
              groupValue: selected,
              onChanged: (value) {
                if (value != null) choose(value);
              },
              child: LayoutBuilder(
                builder: (context, constraints) {
                  // Stitch uses a two-column option grid; the third
                  // declared option (Withdraw) takes the next row's
                  // first column at the same width.
                  final halfWidth =
                      (constraints.maxWidth - EnvoySpacing.space2) / 2;
                  return Wrap(
                    spacing: EnvoySpacing.space2,
                    runSpacing: EnvoySpacing.space2,
                    children: [
                      for (final option in [
                        _ConsentSide.consented,
                        _ConsentSide.declined,
                        _ConsentSide.withdrawn,
                      ])
                        SizedBox(
                          width: halfWidth,
                          child: _ConsentOptionPill(
                            option: option,
                            label: switch (option) {
                              _ConsentSide.consented =>
                                AppStrings.acceptConsent,
                              _ConsentSide.declined =>
                                AppStrings.declineConsent,
                              _ConsentSide.withdrawn =>
                                AppStrings.withdrawConsentOption,
                              _ConsentSide.pending => '',
                            },
                            selected: selected == option,
                            enabled: !disabled,
                            onTap: () => choose(option),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: EnvoySpacing.space3),
          EnvoyButton(
            label: responding
                ? AppStrings.consentResponding
                : AppStrings.respondAction,
            expand: true,
            loading: responding,
            onPressed: disabled ? null : () => _respond(f),
          ),
          if (_consentErrors[f.id] != null) ...[
            const SizedBox(height: EnvoySpacing.space3),
            EnvoyFeedbackStrip(
              kind: EnvoyFeedbackKind.error,
              message: _consentErrors[f.id]!,
              onRetry: (_offline || responding) ? null : () => _respond(f),
            ),
          ],
        ],
      ),
    );
  }

  Widget _pendingNotice(ListFriendshipsResponseItem f, EnvoyColors colors) {
    final label = _friendLabel(f);
    final shadows = context.envoyShadows;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.warning100,
        borderRadius: BorderRadius.circular(EnvoyRadii.md),
        border: Border.all(
          color: colors.warning300,
          width: EnvoyStroke.hairline,
        ),
        boxShadow: shadows.shadow1.boxShadows,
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
                    style: EnvoyTypography.label.copyWith(
                      color: colors.warning900,
                    ),
                  ),
                  const SizedBox(height: EnvoySpacing.space1),
                  Text(
                    AppStrings.awaitingBody(label),
                    style: EnvoyTypography.caption.copyWith(
                      color: colors.warning900,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: EnvoySpacing.space2),
            const EnvoyPill(
              label: AppStrings.pendingPill,
              tone: EnvoyPillTone.warningOnSurface,
            ),
          ],
        ),
      ),
    );
  }

  (String, IconData, EnvoyPillTone) _statePill(ListFriendshipsResponseItem f) {
    if (_isBlocked(f)) {
      return (AppStrings.pillBlocked, Icons.block, EnvoyPillTone.danger);
    }
    if (_isActive(f)) {
      return (
        AppStrings.pillMutualConsent,
        Icons.check_circle_outline,
        EnvoyPillTone.primary,
      );
    }
    final mine = _myConsent(f);
    final theirs = _otherConsent(f);
    if (mine == _ConsentSide.withdrawn ||
        theirs == _ConsentSide.withdrawn ||
        f.status == FriendshipStatus.withdrawn) {
      return (AppStrings.pillWithdrawn, Icons.undo, EnvoyPillTone.neutral);
    }
    if (mine == _ConsentSide.declined || theirs == _ConsentSide.declined) {
      return (
        AppStrings.pillDeclined,
        Icons.cancel_outlined,
        EnvoyPillTone.neutral,
      );
    }
    return (AppStrings.pendingPill, Icons.hourglass_top, EnvoyPillTone.warning);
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

  Widget _friendRow(
    ListFriendshipsResponseItem f,
    EnvoyColors colors, {
    required bool filled,
  }) {
    final label = _friendLabel(f);
    final active = _isActive(f);
    final pill = _statePill(f);
    return Padding(
      padding: const EdgeInsets.all(EnvoySpacing.space4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _avatar(label, colors, filled: filled),
              const SizedBox(width: EnvoySpacing.space3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: EnvoyTypography.label.copyWith(
                        color: colors.onSurface,
                      ),
                    ),
                    Text(
                      _stateCaption(f),
                      style: EnvoyTypography.caption.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: EnvoySpacing.space2),
              _OverflowButton(
                tooltip: '${AppStrings.manageFriendSemantics} $label',
                onPressed: _offline ? null : () => _openSafetySheet(f),
              ),
            ],
          ),
          if (!active) ...[
            const SizedBox(height: EnvoySpacing.space3),
            Align(
              alignment: Alignment.centerLeft,
              child: EnvoyPill(label: pill.$1, tone: pill.$3, icon: pill.$2),
            ),
          ],
        ],
      ),
    );
  }

  Widget _threadsSection(EnvoyColors colors) {
    final textTheme = Theme.of(context).textTheme;
    final showCachedError = _threadsLastError != null && _threads.isNotEmpty;
    final showLoadError = _threadsLastError != null && _threads.isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionHeading(AppStrings.friendThreadsHeading),
        if (showCachedError) ...[
          EnvoyFeedbackStrip(
            kind: _offline
                ? EnvoyFeedbackKind.warning
                : EnvoyFeedbackKind.error,
            message: _offline
                ? AppStrings.friendsOfflineBanner
                : AppStrings.friendThreadsLoadError,
            onRetry: _threadsLoading ? null : _reloadThreads,
          ),
          const SizedBox(height: EnvoySpacing.space3),
        ],
        if (_threadsLoading && _threads.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: EnvoySpacing.space5),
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
                Text(
                  AppStrings.friendThreadsLoading,
                  style: textTheme.bodySmall,
                ),
              ],
            ),
          )
        else if (showLoadError)
          EnvoyFeedbackStrip(
            kind: _offline
                ? EnvoyFeedbackKind.warning
                : EnvoyFeedbackKind.error,
            message: _offline
                ? AppStrings.friendsOfflineBanner
                : AppStrings.friendThreadsLoadError,
            onRetry: _reloadThreads,
          )
        else if (_threads.isEmpty)
          _emptyPrompt(
            colors,
            title: AppStrings.friendThreadsEmptyHeading,
            body: AppStrings.friendThreadsEmptyBody,
          )
        else
          _listSurface(colors, [
            for (final thread in _threads) _threadRow(thread, colors),
          ]),
      ],
    );
  }

  Widget _threadRow(FriendThread thread, EnvoyColors colors) {
    final myPart = _myThreadParticipant(thread.id);
    final serverDeclined =
        myPart?.joiningStatus == ThreadParticipantJoiningStatus.declined;
    final serverJoined =
        myPart?.joiningStatus == ThreadParticipantJoiningStatus.confirmed;
    final declined =
        serverDeclined ||
        (!serverJoined && _declinedThreadIds.contains(thread.id));
    final joined =
        !declined &&
        (serverJoined ||
            _joinedThreadIds.contains(thread.id) ||
            (myPart == null && thread.status == FriendThreadStatus.active));
    final closed = thread.status == FriendThreadStatus.closed;
    final invited = !declined && !joined && !closed;

    final (String joiningLabel, EnvoyPillTone joiningTone) = declined
        ? (AppStrings.threadDeclinedPill, EnvoyPillTone.danger)
        : joined
        ? (AppStrings.threadJoinedPill, EnvoyPillTone.primary)
        : closed
        ? (AppStrings.threadClosedPill, EnvoyPillTone.neutral)
        : (AppStrings.threadInvitedPill, EnvoyPillTone.warning);

    final (
      String negotiationLabel,
      EnvoyPillTone negotiationTone,
    ) = switch (thread.negotiationStatus) {
      FriendThreadNegotiationStatus.proposed => (
        AppStrings.threadProposedLabel,
        EnvoyPillTone.neutral,
      ),
      FriendThreadNegotiationStatus.confirmed => (
        AppStrings.threadConfirmedLabel,
        EnvoyPillTone.success,
      ),
      FriendThreadNegotiationStatus.needsApproval => (
        AppStrings.threadNeedsApprovalLabel,
        EnvoyPillTone.warning,
      ),
      FriendThreadNegotiationStatus.blocked => (
        AppStrings.threadBlockedLabel,
        EnvoyPillTone.danger,
      ),
    };

    return Padding(
      padding: const EdgeInsets.all(EnvoySpacing.space4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            thread.purpose,
            style: EnvoyTypography.label.copyWith(color: colors.onSurface),
          ),
          const SizedBox(height: EnvoySpacing.space3),
          Wrap(
            spacing: EnvoySpacing.space2,
            runSpacing: EnvoySpacing.space2,
            children: [
              EnvoyPill(label: joiningLabel, tone: joiningTone),
              EnvoyPill(label: negotiationLabel, tone: negotiationTone),
            ],
          ),
          if (invited || joined) ...[
            const SizedBox(height: EnvoySpacing.space3),
            _SurfaceActionButton(
              label: joined
                  ? AppStrings.openFriendThreadAction
                  : AppStrings.reviewJoiningAction,
              onPressed: joined
                  ? () => context.push(AppRoutes.threadDetail(thread.id))
                  : () => _openJoinSheet(thread),
            ),
          ],
        ],
      ),
    );
  }

  Widget _groupsSection(EnvoyColors colors) {
    final textTheme = Theme.of(context).textTheme;
    final eligible = _eligibleMembers;
    final canCreate = eligible.isNotEmpty && !_groupFormOpen;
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
            if (canCreate) ...[
              const SizedBox(width: EnvoySpacing.space2),
              EnvoyButton(
                key: const ValueKey('create-group'),
                variant: EnvoyButtonVariant.tertiary,
                label: AppStrings.createGroupAction,
                icon: Icons.add,
                onPressed: _offline ? null : _openCreateGroup,
              ),
            ],
          ],
        ),
        const SizedBox(height: EnvoySpacing.space3),
        if (_groups.isEmpty) ...[
          if (!_groupFormOpen)
            _emptyPrompt(
              colors,
              title: AppStrings.groupsEmptyHeading,
              body: eligible.isEmpty
                  ? AppStrings.noEligibleMembers
                  : AppStrings.groupsEmptyBody,
            ),
        ] else
          _listSurface(colors, [
            for (final group in _groups) _groupRow(group, colors),
          ]),
        if (_groupMessage != null) ...[
          const SizedBox(height: EnvoySpacing.space3),
          EnvoyFeedbackStrip(
            kind: EnvoyFeedbackKind.success,
            message: _groupMessage!,
          ),
        ],
        if (_groupFormOpen) ...[
          const SizedBox(height: EnvoySpacing.space3),
          _groupForm(colors, eligible),
        ],
      ],
    );
  }

  Widget _groupRow(ListFriendGroupsResponseItem group, EnvoyColors colors) {
    return InkWell(
      key: ValueKey('group-${group.id}'),
      onTap: _offline ? null : () => _startEditingGroup(group),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: EnvoySpacing.space4,
          vertical: EnvoySpacing.space3,
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    group.name,
                    style: EnvoyTypography.label.copyWith(
                      color: colors.onSurface,
                    ),
                  ),
                  const SizedBox(height: EnvoySpacing.space1),
                  Text(
                    _memberLabels(group),
                    style: EnvoyTypography.caption.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: EnvoySpacing.space3),
            EnvoyPill(
              label: AppStrings.membersCount(group.memberAccountIds.length),
              tone: EnvoyPillTone.primary,
            ),
          ],
        ),
      ),
    );
  }

  Widget _groupForm(
    EnvoyColors colors,
    List<ListFriendshipsResponseItem> eligible,
  ) {
    return EnvoyCard(
      key: const ValueKey('group-form'),
      borderColor: colors.outline,
      borderOpacity: EnvoyOpacity.borderStrong,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _editingGroupId == null
                ? AppStrings.createGroupHeading
                : AppStrings.editGroupHeading,
            style: EnvoyTypography.label.copyWith(color: colors.onSurface),
          ),
          const SizedBox(height: EnvoySpacing.space3),
          EnvoyInputField(
            fieldKey: const ValueKey('group-name'),
            label: AppStrings.groupNameLabel,
            controller: _groupNameController,
            hintText: AppStrings.groupNamePlaceholder,
            errorText: _groupFieldError,
            enabled: !_savingGroup && !_offline,
            autocorrect: false,
          ),
          const SizedBox(height: EnvoySpacing.space3),
          Text(
            AppStrings.groupMembersLegend,
            style: EnvoyTypography.caption.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: EnvoySpacing.space1),
          if (eligible.isEmpty)
            Text(
              AppStrings.noEligibleMembers,
              style: EnvoyTypography.caption.copyWith(
                color: colors.onSurfaceVariant,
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
                title: Text(
                  _friendLabel(f),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: EnvoyTypography.label.copyWith(
                    color: colors.onSurface,
                  ),
                ),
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
          _SurfaceActionButton(
            label: _savingGroup
                ? AppStrings.savingGroup
                : AppStrings.saveGroupAction,
            loading: _savingGroup,
            minHeight: EnvoySpacing.controlPrimary,
            onPressed: (_savingGroup || _offline) ? null : _saveGroup,
          ),
          const SizedBox(height: EnvoySpacing.space2),
          EnvoyButton(
            variant: EnvoyButtonVariant.tertiary,
            label: AppStrings.cancelAction,
            expand: true,
            onPressed: _savingGroup ? null : _cancelEditingGroup,
          ),
          if (_groupError != null) ...[
            const SizedBox(height: EnvoySpacing.space3),
            EnvoyFeedbackStrip(
              kind: EnvoyFeedbackKind.error,
              message: _groupError!,
              onRetry: _savingGroup ? null : _saveGroup,
            ),
          ],
        ],
      ),
    );
  }
}

/// Unselected/selected consent option pill from Stitch screen 04: a
/// 44px minimum radio option with a surface fill, outline border,
/// and a lagoon-500 border with the primary-container tint when
/// selected.
class _ConsentOptionPill extends StatelessWidget {
  const _ConsentOptionPill({
    required this.option,
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final _ConsentSide option;
  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    final radius = BorderRadius.circular(EnvoyRadii.sm);
    final borderColor = !enabled
        ? colors.outline.withValues(alpha: EnvoyOpacity.disabled)
        : selected
        ? colors.lagoon500
        : colors.outline;
    final background = selected
        ? colors.primaryContainer.withValues(alpha: EnvoyOpacity.borderSubtle)
        : colors.surface;
    return Material(
      color: background,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: borderColor, width: EnvoyStroke.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: radius,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: EnvoySpacing.controlTouchMin,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: EnvoySpacing.space2,
              vertical: EnvoySpacing.space2,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Radio<_ConsentSide>(
                  value: option,
                  enabled: enabled,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                ),
                const SizedBox(width: EnvoySpacing.space1),
                Text(
                  label,
                  style: EnvoyTypography.label.copyWith(
                    color: enabled ? colors.onSurface : colors.neutral500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Stitch 44x44 circular overflow control ("...") on friendship rows.
class _OverflowButton extends StatelessWidget {
  const _OverflowButton({required this.tooltip, required this.onPressed});

  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(Icons.more_horiz, size: EnvoySpacing.iconSm),
      style: ButtonStyle(
        backgroundColor: WidgetStatePropertyAll(colors.surface),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return colors.neutral500;
          return colors.onSurfaceVariant;
        }),
        overlayColor: WidgetStatePropertyAll(
          colors.primaryContainer.withValues(alpha: EnvoyOpacity.hover),
        ),
        shape: const WidgetStatePropertyAll(CircleBorder()),
        minimumSize: const WidgetStatePropertyAll(
          Size(EnvoySpacing.controlTouchMin, EnvoySpacing.controlTouchMin),
        ),
        fixedSize: const WidgetStatePropertyAll(
          Size(EnvoySpacing.controlTouchMin, EnvoySpacing.controlTouchMin),
        ),
        padding: const WidgetStatePropertyAll(EdgeInsets.zero),
        animationDuration: EnvoyMotion.stateChange,
      ),
    );
  }
}

/// Stitch screen 04 list action (Review joining, Open friend thread,
/// Save friend group): surface fill, outline border, radius-sm,
/// label type, 44/48 minimum height.
class _SurfaceActionButton extends StatelessWidget {
  const _SurfaceActionButton({
    required this.label,
    required this.onPressed,
    this.minHeight = EnvoySpacing.controlTouchMin,
    this.loading = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final double minHeight;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    final foreground = onPressed == null ? colors.neutral500 : colors.onSurface;
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        backgroundColor: colors.surface,
        foregroundColor: foreground,
        side: BorderSide(
          color: onPressed == null
              ? colors.outline.withValues(alpha: EnvoyOpacity.disabled)
              : colors.outline,
          width: EnvoyStroke.hairline,
        ),
        minimumSize: Size(EnvoySpacing.controlTouchMin, minHeight),
        padding: const EdgeInsets.symmetric(
          horizontal: EnvoySpacing.space4,
          vertical: EnvoySpacing.space2,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(EnvoyRadii.sm),
        ),
        textStyle: EnvoyTypography.label.copyWith(color: foreground),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (loading) ...[
            SizedBox(
              width: EnvoySpacing.iconSm,
              height: EnvoySpacing.iconSm,
              child: CircularProgressIndicator(
                strokeWidth: EnvoyFocus.ringWidth,
                color: foreground,
              ),
            ),
            const SizedBox(width: EnvoySpacing.space2),
          ],
          Flexible(
            child: Text(
              label,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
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

class _SheetHeader extends StatelessWidget {
  const _SheetHeader({
    required this.title,
    this.caption,
    required this.closeLabel,
    required this.onClose,
  });

  final String title;
  final String? caption;
  final String closeLabel;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.headlineMedium),
              if (caption != null) ...[
                const SizedBox(height: EnvoySpacing.space1),
                Text(
                  caption!,
                  style: EnvoyTypography.caption.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: EnvoySpacing.space3),
        EnvoyIconButton(
          icon: Icons.close,
          semanticLabel: closeLabel,
          onPressed: onClose,
        ),
      ],
    );
  }
}

class _SheetSurfaceBox extends StatelessWidget {
  const _SheetSurfaceBox({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(EnvoyRadii.md),
        border: Border.all(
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
