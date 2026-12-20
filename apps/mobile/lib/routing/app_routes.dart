// Declarative route table: exactly the nine routes the inventory in
// docs/Envoy/screens.md declares, never an invented destination.
// Sign-in is the entry gate (unauthenticated routes go there).

import 'package:flutter/material.dart';

import '../features/action_log/action_log_screen.dart';
import '../features/agent_controls/agent_controls_screen.dart';
import '../features/approvals/approvals_screen.dart';
import '../features/friend_connections/friend_connections_screen.dart';
import '../features/friend_thread/friend_thread_screen.dart';
import '../features/memory/memory_screen.dart';
import '../features/owner_session/owner_session_screen.dart';
import '../features/owner_sessions/owner_sessions_screen.dart';
import '../features/sign_in/sign_in_screen.dart';

abstract final class AppRoutes {
  static const String signIn = '/sign-in';
  static const String sessions = '/sessions';
  static const String friends = '/friends';
  static const String agentControls = '/agent-controls';
  static const String memory = '/memory';
  static const String approvals = '/approvals';
  static const String actionLog = '/action-log';

  /// Segment used when a shell link enters a detail route that in
  /// the feature phases is reached with a real session/thread id.
  static const String newSegment = 'new';

  static const String newSession = '/sessions/$newSegment';
  static const String newThread = '/threads/$newSegment';

  static String sessionDetail(String id) => '/sessions/$id';
  static String threadDetail(String id) => '/threads/$id';

  static Route<dynamic> onGenerateRoute(RouteSettings settings) {
    final segments = Uri.parse(settings.name ?? signIn).pathSegments;
    Widget screen;

    if (segments.length == 1) {
      screen = switch (segments.single) {
        'sign-in' => const SignInScreen(),
        'sessions' => const OwnerSessionsScreen(),
        'friends' => const FriendConnectionsScreen(),
        'agent-controls' => const AgentControlsScreen(),
        'memory' => const MemoryScreen(),
        'approvals' => const ApprovalsScreen(),
        'action-log' => const ActionLogScreen(),
        _ => const SignInScreen(),
      };
    } else if (segments.length == 2 && segments.first == 'sessions') {
      screen = OwnerSessionScreen(sessionId: segments[1]);
    } else if (segments.length == 2 && segments.first == 'threads') {
      screen = FriendThreadScreen(threadId: segments[1]);
    } else {
      // Unknown destinations fall back to the entry gate.
      screen = const SignInScreen();
    }

    return MaterialPageRoute<dynamic>(
      builder: (_) => screen,
      settings: settings,
    );
  }
}
