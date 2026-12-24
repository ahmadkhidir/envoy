// Riverpod state for Screen 04 and Screen 05 friend-thread flows
// (C-024..C-031, FEAT-004/FEAT-005). Screens read AsyncData and call
// the notifier actions; drafts and sheet phase stay in widgets.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/client/dio_envoy_api.dart';
import '../../data/client/providers.dart';
import '../../data/envoy_models.dart';
import 'thread_api.dart';

/// Thread operations over the authenticated Core Service client.
/// Test fakes implement [FriendThreadApi] directly; production adapts
/// the active [DioEnvoyApi]'s authenticated Dio instance.
final friendThreadApiProvider = Provider<FriendThreadApi>((ref) {
  final api = ref.watch(apiProvider);
  if (api is FriendThreadApi) return api as FriendThreadApi;
  if (api is DioEnvoyApi) return DioFriendThreadApi(api);
  throw StateError('The active Core Service client does not support threads.');
});

/// Thread purpose, participants, and visible messages (C-025..C-027).
class FriendThreadData {
  const FriendThreadData({
    required this.thread,
    required this.participants,
    required this.messages,
    required this.myAccountId,
  });

  final FriendThread thread;
  final List<ThreadParticipant> participants;
  final List<ThreadMessage> messages;
  final String myAccountId;

  ThreadParticipant? get myParticipant {
    for (final participant in participants) {
      if (participant.accountId == myAccountId) return participant;
    }
    return null;
  }

  bool get joined =>
      myParticipant?.joiningStatus == ThreadParticipantJoiningStatus.confirmed;

  bool get takenOver =>
      myParticipant?.controlMode == ThreadParticipantControlMode.ownerTakeover;

  /// A personal agent is negotiating while the thread is active and
  /// still proposed, with at least one joined agent in control.
  bool get isWorking =>
      thread.status == FriendThreadStatus.active &&
      thread.negotiationStatus == FriendThreadNegotiationStatus.proposed &&
      participants.any(
        (p) =>
            p.joiningStatus == ThreadParticipantJoiningStatus.confirmed &&
            p.controlMode == ThreadParticipantControlMode.agentActive,
      );

  List<ThreadParticipant> get confirmedParticipants => participants
      .where((p) => p.joiningStatus == ThreadParticipantJoiningStatus.confirmed)
      .toList();

  FriendThreadData copyWith({
    FriendThread? thread,
    List<ThreadParticipant>? participants,
    List<ThreadMessage>? messages,
    String? myAccountId,
  }) {
    return FriendThreadData(
      thread: thread ?? this.thread,
      participants: participants ?? this.participants,
      messages: messages ?? this.messages,
      myAccountId: myAccountId ?? this.myAccountId,
    );
  }
}

List<ThreadParticipant> _replaceParticipant(
  List<ThreadParticipant> current,
  ThreadParticipant updated,
) {
  var found = false;
  final next = <ThreadParticipant>[];
  for (final participant in current) {
    if (participant.id == updated.id ||
        participant.accountId == updated.accountId) {
      next.add(updated);
      found = true;
    } else {
      next.add(participant);
    }
  }
  if (!found) next.add(updated);
  return next;
}

class FriendThreadNotifier extends AsyncNotifier<FriendThreadData> {
  FriendThreadNotifier(this.threadId);

  final String threadId;

  bool _disposed = false;

  @override
  Future<FriendThreadData> build() async {
    ref.onDispose(() {
      _disposed = true;
    });
    await ref.watch(sessionRestoredProvider.future);
    return _fetch();
  }

  Future<FriendThreadData> _fetch() async {
    final api = ref.read(friendThreadApiProvider);
    final thread = await api.getFriendThread(threadId);
    final participants = await api.listThreadParticipants(threadId);
    final messages = await api.listThreadMessages(threadId);
    final account = ref.read(apiProvider);
    final myAccountId = account.currentAccountId ?? (await account.getMe()).id;
    return FriendThreadData(
      thread: thread,
      participants: participants,
      messages: messages,
      myAccountId: myAccountId,
    );
  }

  /// Re-read the thread after a reconnect or retry, keeping the prior
  /// snapshot when the refresh fails (cached messages stay readable).
  Future<void> reload() async {
    final next = await _fetch();
    if (_disposed) return;
    state = AsyncData(next);
  }

  /// C-028 for this screen's join confirmation sheet. A failed save
  /// leaves the participant unjoined; the error propagates to the sheet.
  Future<ThreadParticipant> decideJoining(
    ThreadParticipantJoiningStatus status,
  ) async {
    final api = ref.read(friendThreadApiProvider);
    final updated = await api.recordJoiningDecision(threadId, status);
    final current = state.value;
    if (current != null && !_disposed) {
      var next = current.copyWith(
        participants: _replaceParticipant(current.participants, updated),
      );
      if (status == ThreadParticipantJoiningStatus.confirmed) {
        try {
          final thread = await api.getFriendThread(threadId);
          final messages = await api.listThreadMessages(threadId);
          if (!_disposed) {
            next = next.copyWith(thread: thread, messages: messages);
          }
        } catch (_) {
          // The joining decision landed; a follow-up read failure
          // leaves the decision recorded and the screen can retry.
        }
      }
      if (!_disposed) state = AsyncData(next);
    }
    return updated;
  }

  /// C-030 takeover / return control.
  Future<ThreadParticipant> setControlMode(
    ThreadParticipantControlMode controlMode,
  ) async {
    final updated = await ref
        .read(friendThreadApiProvider)
        .setThreadControlMode(threadId, controlMode);
    final current = state.value;
    if (current != null && !_disposed) {
      state = AsyncData(
        current.copyWith(
          participants: _replaceParticipant(current.participants, updated),
        ),
      );
    }
    return updated;
  }

  /// C-029 owner takeover message. Errors propagate; the screen keeps
  /// the draft until the server confirms.
  Future<ThreadMessage> sendMessage(String body) async {
    final sent = await ref
        .read(friendThreadApiProvider)
        .sendThreadMessage(threadId, body);
    final current = state.value;
    if (current != null && !_disposed) {
      final already = current.messages.any((m) => m.id == sent.id);
      state = AsyncData(
        current.copyWith(
          messages: already ? current.messages : [...current.messages, sent],
        ),
      );
    }
    return sent;
  }

  /// C-052 safety report for this thread (FEAT-011).
  Future<SafetyReport> reportThread(CreateSafetyReportRequest request) async {
    return ref.read(apiProvider).createSafetyReport(request);
  }
}

final friendThreadProvider =
    AsyncNotifierProvider.family<
      FriendThreadNotifier,
      FriendThreadData,
      String
    >((id) => FriendThreadNotifier(id));
