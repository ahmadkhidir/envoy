// Declarative go_router table (ADR-004): exactly the nine routes
// the inventory in docs/Envoy/screens.md declares, never an
// invented destination. Sign-in is the entry gate (unauthenticated
// routes start there); unknown paths render the gate as well.

import 'package:go_router/go_router.dart';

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

  /// Builds the app router once (call from the root widget's state).
  static GoRouter createRouter({String initialLocation = signIn}) {
    return GoRouter(
      initialLocation: initialLocation,
      routes: [
        GoRoute(
          path: signIn,
          builder: (context, state) => const SignInScreen(),
        ),
        GoRoute(
          path: sessions,
          builder: (context, state) => const OwnerSessionsScreen(),
        ),
        GoRoute(
          path: '/sessions/:id',
          builder: (context, state) => OwnerSessionScreen(
            sessionId: state.pathParameters['id'] ?? newSegment,
          ),
        ),
        GoRoute(
          path: friends,
          builder: (context, state) => const FriendConnectionsScreen(),
        ),
        GoRoute(
          path: '/threads/:id',
          builder: (context, state) => FriendThreadScreen(
            threadId: state.pathParameters['id'] ?? newSegment,
          ),
        ),
        GoRoute(
          path: agentControls,
          builder: (context, state) => const AgentControlsScreen(),
        ),
        GoRoute(
          path: memory,
          builder: (context, state) => const MemoryScreen(),
        ),
        GoRoute(
          path: approvals,
          builder: (context, state) => const ApprovalsScreen(),
        ),
        GoRoute(
          path: actionLog,
          builder: (context, state) => const ActionLogScreen(),
        ),
      ],
      // Unknown destinations fall back to the entry gate.
      errorBuilder: (context, state) => const SignInScreen(),
    );
  }
}
