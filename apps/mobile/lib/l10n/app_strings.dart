// Externalized user-facing strings for the Phase 0 route shells.
// Copy is drawn from docs/Envoy/branding.md (Brand Identity) and each
// screen document's Purpose / Visual Focus / empty-state row under
// docs/Envoy/screens/. Feature phases add their own strings here.

abstract final class AppStrings {
  // Brand (branding.md Brand Identity)
  static const String appTitle = 'Envoy';
  static const String tagline =
      'Your personal agent coordinates with friends\' agents, '
      'inside rules you set.';

  // 01 Sign In (/sign-in) — Visual Focus: Sign-in form
  static const String signInTitle = 'Sign in';
  static const String signInHeading = 'Welcome to Envoy';
  static const String emailLabel = 'Email';
  static const String continueAction = 'Continue';

  // 02 Owner Sessions (/sessions) — Visual Focus: Owner session list
  static const String sessionsTitle = 'Owner sessions';
  static const String sessionsHeading = 'Your sessions';
  static const String sessionsEmptyHeading = 'No sessions yet';
  static const String sessionsEmptyBody =
      'Start a fresh session by stating a goal to your personal agent. '
      'Your personal agent acts only inside the rules you set.';
  static const String newSessionAction = 'New session';

  // 03 Owner Session (/sessions/:id) — Visual Focus: Message
  // conversation with the personal agent
  static const String sessionTitle = 'Owner session';
  static const String newSessionTitle = 'New session';
  static const String sessionEmptyHeading = 'State a goal';
  static const String sessionEmptyBody =
      'State a goal to your personal agent to begin this session. '
      'Search stays inside this session only.';

  // 04 Friend Connections (/friends) — Visual Focus: Friendship and
  // consent list
  static const String friendsTitle = 'Friends';
  static const String friendsHeading = 'Friend connections';
  static const String friendsEmptyHeading = 'No friends yet';
  static const String friendsEmptyBody =
      'Personal agents connect only after both owners consent. '
      'Invite a mutual friend to get started.';

  // 05 Friend Thread (/threads/:id) — Visual Focus: Thread messages
  // with the acting personal agent named on every agent message
  static const String threadTitle = 'Friend thread';
  static const String newThreadTitle = 'New friend thread';
  static const String threadEmptyHeading = 'No messages yet';
  static const String threadEmptyBody =
      'Your personal agent and your friend\'s personal agent will '
      'negotiate here once both have joined. Every agent message '
      'names the personal agent speaking.';

  // 06 Agent Controls (/agent-controls) — Visual Focus: Owner
  // controls form
  static const String agentControlsTitle = 'Agent controls';
  static const String agentControlsHeading = 'Your controls';
  static const String agentControlsBody =
      'Set what your personal agent may do, by action and by friend '
      'or group. Missing permission denies the action: with no rule '
      'saved, your personal agent waits for you instead.';

  // 07 Memory (/memory) — Visual Focus: Confirmed memory list
  static const String memoryTitle = 'Memory';
  static const String memoryHeading = 'Confirmed memory';
  static const String memoryEmptyHeading = 'No confirmed memory yet';
  static const String memoryEmptyBody =
      'Only details you confirm carry into later sessions. '
      'Start an owner session and confirm a detail with your '
      'personal agent.';

  // 08 Approvals (/approvals) — Visual Focus: Pending approval
  // request list
  static const String approvalsTitle = 'Approvals';
  static const String approvalsHeading = 'Pending approvals';
  static const String approvalsEmptyHeading = 'No pending approvals';
  static const String approvalsEmptyBody =
      'High-risk actions appear here before they proceed, so you '
      'can approve or deny the exact action first.';

  // 09 Action Log (/action-log) — Visual Focus: Action log entries
  // with outcome and undo state
  static const String actionLogTitle = 'Action log';
  static const String actionLogHeading = 'Action log';
  static const String actionLogEmptyHeading = 'No activity yet';
  static const String actionLogEmptyBody =
      'Agent exchanges and actions will appear here, newest first, '
      'with their outcome and undo state.';

  // Navigation back to the landing destination.
  static const String backToSessions = 'Owner sessions';
}
