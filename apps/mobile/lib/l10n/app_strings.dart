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

  // 01 Sign In (/sign-in) — Visual Focus: Sign-in form (FEAT-001;
  // copy follows Stitch screen 01, the composition authority)
  static const String signInTitle = 'Sign in';
  static const String signInHeading =
      'Your personal agent, inside rules you set';
  static const String signInLead =
      'Sign in to provision one persistent personal agent that '
      'coordinates with mutual friends under your explicit boundaries.';
  static const String signInCardTitle = 'Sign in to Envoy';
  static const String emailLabel = 'Email address';
  static const String emailPlaceholder = 'you@example.com';
  static const String emailHint =
      'Provisioning creates exactly one personal agent for your account.';
  static const String continueAction = 'Continue';
  static const String provisioningAction = 'Provisioning…';
  static const String provisioningReady = 'Ready to provision';
  static const String provisioningWorking = 'Provisioning agent…';
  static const String provisioned = 'Agent provisioned';
  static const String notProvisioned = 'Not provisioned';
  static const String oneAgentPerOwner = '1 agent per owner';
  static const String signInIllustrationSemantics =
      'One personal agent route inside owner-set rules pointing to sign-in';
  static const String brandmarkSemantics = 'Envoy brandmark';
  static const String invalidEmail =
      'Enter a valid email address, like you@example.com.';
  static const String signInErrorAuth =
      'Authentication failed. No duplicate agent was created.';
  static const String signInErrorServer =
      'Something went wrong on our side. No duplicate agent was '
      'created — try again.';
  static const String signInErrorOffline =
      'You\'re offline. Sign-in is paused until you reconnect — '
      'no agent was created.';
  static const String signInOfflineBanner =
      'You\'re offline. Reconnect to sign in.';
  static const String retryAction = 'Retry';
  static const String signInSuccess =
      'Your personal agent is ready. Exactly one personal agent was '
      'provisioned for your account.';
  static const String continueToAgentControls = 'Continue to Agent Controls';
  static const String enterOwnerSessions = 'Enter Owner Sessions';
  static const String signInFooterDisclosure =
      'US & EU launch · Every agent message is always disclosed as '
      'an agent.';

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
  // consent list (FEAT-002, FEAT-011; copy follows Stitch screen 04).
  // `{friend}` placeholders take the acting-friend label built by
  // `friendLabel`, never a concatenated sentence fragment.
  static const String friendsTitle = 'Friends';
  static const String friendsHeading = 'Friend connections';
  static const String friendsEmptyHeading = 'No friends yet';
  static const String friendsEmptyBody =
      'Personal agents connect only after both owners consent. '
      'Invite a mutual friend to get started.';
  static const String friendsLead =
      'Agents connect only after both owners consent.';
  static const String friendsLoading = 'Loading your friends…';
  static const String friendsLoadError =
      'Your friends couldn\'t load. Your saved view is unchanged.';
  static const String friendsOfflineBanner =
      'You\'re offline. Your saved friends stay readable; invites '
      'and consent changes are paused until you reconnect.';
  static const String sessionExpired =
      'Your session has expired. Sign in again to see your friends.';
  static const String goToSignIn = 'Go to sign in';
  static const String noFriendConnectionsSemantics =
      'Two personal agents whose route stops at a consent boundary';

  // Invite (C-009)
  static const String inviteHeading = 'Invite a friend';
  static const String inviteEmailLabel = 'Friend\'s email address';
  static const String inviteEmailHint =
      'Enter your mutual friend\'s exact email address. '
      'They consent before any personal agent contact.';
  static const String inviteAction = 'Invite friend';
  static const String inviteSending = 'Sending…';
  static const String inviteSent =
      'Invitation sent. Personal agents connect only after your '
      'friend also consents.';
  static const String inviteNoAccount =
      'No account uses that exact email address. No invitation was '
      'sent — check the address and try again.';
  static const String inviteConflict =
      'You already have a connection with that friend. '
      'Check your list below.';
  static const String inviteGenericError =
      'Your invitation didn\'t send. Nothing changed — try again.';

  // Consent response (C-011) and pending notice
  static const String needsConsentHeading = 'Needs your consent';
  static const String acceptConsent = 'Accept';
  static const String declineConsent = 'Decline';
  static const String withdrawConsentOption = 'Withdraw';
  static const String respondAction = 'Respond to invitation';
  static const String consentResponding = 'Recording…';
  static const String consentRecorded =
      'Consent recorded. Your personal agent and your friend\'s '
      'personal agent connect once your friend has also consented.';
  static const String consentDeclined =
      'Invitation declined. Your personal agent will not contact '
      'your friend\'s personal agent.';
  static const String consentWithdrawn =
      'Consent withdrawn. Your personal agent will send no further '
      'messages to your friend\'s personal agent.';
  static const String consentSaveError =
      'Your consent didn\'t save. Nothing changed — try again.';
  static const String awaitingHeading = 'Awaiting friend\'s consent';
  static const String pendingPill = 'Pending';

  static String awaitingBody(String friend) =>
      'You consented · Awaiting $friend\'s consent before your '
      'agents connect.';
  static String invitedYouCaption(String friend, String date) =>
      '$friend\'s personal agent · Invited $date';
  static String mutualConsentCaption(String friend) =>
      '$friend\'s personal agent · Mutual consent';
  static String connectedHeading(int count) => 'Connected friends ($count)';

  // Per-owner consent / block states (always icon + text, NFR-027)
  static const String pillConnected = 'Connected';
  static const String pillMutualConsent = 'Mutual consent';
  static const String pillBlocked = 'Blocked';
  static const String pillWithdrawn = 'Withdrawn';
  static const String pillDeclined = 'Declined';
  static const String otherConnectionsHeading = 'Other connections';
  static const String youConsented = 'You consented';
  static const String friendConsented = 'Your friend consented';
  static const String youAwaiting = 'Awaiting your consent';
  static const String friendAwaiting = 'Awaiting your friend\'s consent';
  static const String youDeclined = 'You declined';
  static const String friendDeclined = 'Your friend declined';
  static const String youWithdrawn = 'You withdrew consent';
  static const String friendWithdrawn = 'Your friend withdrew consent';
  static const String blockedByYou = 'You blocked this friend';
  static const String blockedByFriend = 'Your friend blocked you';
  static const String manageFriendSemantics = 'Manage consent or block';

  // Block or withdraw sheet (C-011, C-012, C-052; FEAT-011)
  static const String sheetTitle = 'Manage connection';
  static const String withdrawAgentConsent = 'Withdraw agent consent';
  static const String blockFriend = 'Block friend';
  static const String reportFriendAgent = 'Report friend\'s personal agent';
  static const String cancelAction = 'Cancel';
  static const String closeAction = 'Close';
  static String sheetBody(String friend) =>
      'Manage personal agent consent or block $friend.';
  static String withdrawConfirmBody(String friend) =>
      'Withdraw your consent? $friend\'s personal agent will receive '
      'no further messages from your personal agent.';
  static String blockConfirmBody(String friend) =>
      'Block $friend? Your personal agent and $friend\'s personal '
      'agent will stop contacting each other.';
  static const String confirmWithdraw = 'Confirm withdrawal';
  static const String confirmBlock = 'Confirm block';
  static const String backAction = 'Back';
  static const String sheetBusy = 'Saving…';
  static const String sheetError =
      'That didn\'t save. Your connection is unchanged — try again.';
  static const String sheetOffline =
      'You\'re offline. This change is paused until you reconnect.';
  static const String reportSent =
      'Report filed. Thank you — we\'ll review the reported '
      'personal agent.';
  static String blockDone(String friend) =>
      'Friend blocked. Personal agents will not contact '
      '$friend\'s personal agent.';
  static String alreadyBlockedByYou(String friend) =>
      'You blocked $friend. Personal agent contact is stopped.';
  static String blockedByFriendBody(String friend) =>
      '$friend blocked this connection. Personal agent contact '
      'is stopped.';

  // Friend groups (C-013, C-014, C-016)
  static const String groupsHeading = 'Friend groups';
  static const String groupsScopeNote = 'Used in Agent Controls';
  static const String groupsEmptyHeading = 'No friend groups yet';
  static const String groupsEmptyBody =
      'Create your first friend group from consenting mutual friends.';
  static const String createGroupHeading = 'Create friend group';
  static const String editGroupHeading = 'Edit friend group';
  static const String groupNameLabel = 'Group name';
  static const String groupNamePlaceholder = 'e.g. Weekend Crew';
  static const String groupMembersLegend = 'Consenting mutual friends';
  static const String noEligibleMembers =
      'No consenting mutual friends yet. Invite a friend and wait '
      'for mutual consent first.';
  static const String saveGroupAction = 'Save friend group';
  static const String savingGroup = 'Saving…';
  static const String cancelEditGroup = 'Cancel editing';
  static const String noMembersSelected = 'No members selected';
  static const String groupSaved =
      'Friend group saved for Agent Controls policy scope.';
  static const String groupSaveError =
      'Your friend group didn\'t save. Nothing changed — try again.';
  static const String groupNameRequired = 'Give your friend group a name.';
  static String membersCount(int count) =>
      count == 1 ? '1 member' : '$count members';
  static String editingGroupBody(String name) =>
      'Editing "$name". Saving replaces its members.';

  /// Friend label from the wire: Friendship carries account ids only
  /// (no display name on C-008), so the other owner is named by the
  /// short tail of their account id — "Friend a1b2".
  static String friendLabel(String accountId) {
    final tail = accountId.length <= 4
        ? accountId
        : accountId.substring(accountId.length - 4);
    return 'Friend $tail';
  }

  /// Two-letter avatar monogram derived from an account id.
  static String initialsFor(String accountId) {
    // Monogram from the letters in the id's identifying tail (the
    // same tail `friendLabel` shows), so avatars differ per friend.
    final tail = accountId.length <= 4
        ? accountId
        : accountId.substring(accountId.length - 4);
    final letters = tail.replaceAll(RegExp(r'[^A-Za-z]'), '').toUpperCase();
    if (letters.length >= 2) return letters.substring(0, 2);
    final alnum = tail.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();
    if (alnum.length >= 2) return alnum.substring(0, 2);
    if (alnum.isNotEmpty) return alnum;
    return '?';
  }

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
