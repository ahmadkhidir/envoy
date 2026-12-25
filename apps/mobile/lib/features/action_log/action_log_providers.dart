// Riverpod state for Screen 09 Action Log (C-048..C-051, FEAT-009).
// Keeps the cached list readable on reload failures and appends the
// server-returned undo entry so the original entry stays visible.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/client/dio_envoy_api.dart';
import '../../data/client/providers.dart';
import '../../data/envoy_models.dart';
import 'action_log_api.dart';

/// Action-log operations over the authenticated Core Service client.
/// Test fakes implement [ActionLogApi] directly; production adapts the
/// active [DioEnvoyApi]'s authenticated Dio instance.
final actionLogApiProvider = Provider<ActionLogApi>((ref) {
  final api = ref.watch(apiProvider);
  if (api is ActionLogApi) return api as ActionLogApi;
  if (api is DioEnvoyApi) return DioActionLogApi(api);
  throw StateError(
    'The active Core Service client does not support action log.',
  );
});

/// Order entries newest first by createdAt. Ties keep the server's
/// relative order so stable timestamps never reshuffle rows.
List<ActionLogEntry> _newestFirst(List<ActionLogEntry> entries) {
  final indexed = entries.indexed.toList();
  indexed.sort((a, b) {
    final byTime = b.$2.createdAt.compareTo(a.$2.createdAt);
    if (byTime != 0) return byTime;
    return a.$1.compareTo(b.$1);
  });
  return [for (final item in indexed) item.$2];
}

class ActionLogNotifier extends AsyncNotifier<List<ActionLogEntry>> {
  Object? _lastReloadError;

  /// Failure of the most recent [reload], or null when it landed
  /// fresh data; used to distinguish offline-cached state.
  Object? get lastReloadError => _lastReloadError;

  @override
  Future<List<ActionLogEntry>> build() async {
    await ref.watch(sessionRestoredProvider.future);
    return _fetch();
  }

  Future<List<ActionLogEntry>> _fetch() async {
    final entries = await ref.read(actionLogApiProvider).listActionLog();
    return _newestFirst(entries);
  }

  Future<void> reload() async {
    if (state.value == null) {
      state = const AsyncLoading<List<ActionLogEntry>>();
      state = await AsyncValue.guard(_fetch);
      _lastReloadError = state.error;
      return;
    }
    // Refresh failure after a successful load keeps the cached entries
    // readable (screen 09 offline state) and records the error.
    try {
      state = AsyncData(await _fetch());
      _lastReloadError = null;
    } catch (error) {
      _lastReloadError = error;
    }
  }

  /// C-050 read one entry fresh for the inline detail and update the
  /// cached row; the caller keeps the prior row visible on failure.
  Future<ActionLogEntry> refreshEntry(String actionLogEntryId) async {
    final fresh = await ref
        .read(actionLogApiProvider)
        .getActionLogEntry(actionLogEntryId);
    final current = state.value;
    if (current != null) {
      state = AsyncData([
        for (final entry in current)
          if (entry.id == fresh.id) fresh else entry,
      ]);
    }
    return fresh;
  }

  /// C-051 append an undo entry. The returned entry is prepended and
  /// the original entry remains in the list unchanged; errors propagate
  /// so the detail keeps its error state and original entry.
  Future<ActionLogEntry> undo(String actionLogEntryId) async {
    final appended = await ref
        .read(actionLogApiProvider)
        .undoActionLogEntry(actionLogEntryId);
    final current = state.value;
    if (current != null) {
      final withoutDuplicate = current
          .where((entry) => entry.id != appended.id)
          .toList();
      state = AsyncData(_newestFirst([appended, ...withoutDuplicate]));
    }
    return appended;
  }
}

final actionLogProvider =
    AsyncNotifierProvider<ActionLogNotifier, List<ActionLogEntry>>(
      ActionLogNotifier.new,
    );
