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
  static const String previewAgentControls = 'Preview Agent Controls';
  static const String signInFooterDisclosure =
      'US & EU launch · Every agent message is always disclosed as '
      'an agent.';

  // 02 Owner Sessions (/sessions) — Visual Focus: Owner session list
  static const String sessionsTitle = 'Owner sessions';
  static const String sessionsHeading = 'Your sessions';
  static const String sessionsIntro =
      'Resume a private session with your personal agent or start a '
      'fresh goal.';
  static const String sessionsInlineNotice =
      'Only confirmed memory, profile, and policy cross sessions.';
  static const String sessionCardBodyActive =
      'Continue this private session with your personal agent.';
  static const String sessionCardBodyClosed =
      'This session is closed. Start a new session to continue.';
  static const String sessionsEmptyHeading = 'No sessions yet';
  static const String sessionsEmptyBody =
      'Start a fresh session by stating a goal to your personal agent. '
      'Your personal agent acts only inside the rules you set.';
  static const String newSessionAction = 'New session';

  // 03 Owner Session (/sessions/:id) — Visual Focus: Message
  // conversation with the personal agent
  static const String sessionTitle = 'Owner session';
  static const String sessionHeaderSubtitle =
      'Session-only search · Your personal agent';
  static const String newSessionTitle = 'New session';
  static const String sessionEmptyHeading = 'State a goal';
  static const String sessionScopeNotice =
      'Private to this session. Agents only join a friend thread '
      'after you confirm.';
  static const String sessionComposerPlaceholder =
      'State a goal or search this session…';
  static const String sessionEmptyBody =
      'State a goal to your personal agent to begin this session. '
      'Search stays inside this session only.';

  // 04 Friend Connections (/friends) — Visual Focus: Friendship and
  // consent list (FEAT-002, FEAT-011; copy follows Stitch screen 04).
  // `{friend}` placeholders take the counterpart owner's display
  // name (counterpartDisplayName, C-008..C-012 frozen-revision-1),
  // never a concatenated sentence fragment.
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
  static const String inviteSheetCaption =
      'Send an invitation to a mutual friend by their exact email '
      'address.';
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

  // Friend threads list on Screen 04 (C-024/C-028; FEAT-004). The
  // list shows every thread where the owner's personal agent is
  // invited or joined, with purpose, joining state, and negotiation
  // state.
  static const String friendThreadsHeading = 'Friend threads';
  static const String friendThreadsLoading = 'Loading your friend threads…';
  static const String friendThreadsLoadError =
      'Your friend threads couldn\'t load. Your friends are unchanged.';
  static const String friendThreadsEmptyHeading = 'No friend threads yet';
  static const String friendThreadsEmptyBody =
      'State a goal in an Owner Session to propose a first friend '
      'thread.';
  static const String threadInvitedPill = 'Invited';
  static const String threadJoinedPill = 'Joined';
  static const String threadClosedPill = 'Closed';
  static const String threadDeclinedPill = 'Declined';
  static const String threadProposedLabel = 'Waiting to join';
  static const String threadConfirmedLabel = 'Confirmed';
  static const String threadNeedsApprovalLabel = 'Approval needed';
  static const String threadBlockedLabel = 'Blocked';
  static const String reviewJoiningAction = 'Review joining';
  static const String openFriendThreadAction = 'Open friend thread';
  static const String threadJoinPill = 'Friend thread consent';
  static const String threadJoinHeading = 'Confirm your agent joining';
  static const String threadJoinBody =
      'Only your personal agent joins this thread. Each friend '
      'confirms their own personal agent separately.';
  static const String threadJoinPurposeLabel = 'Thread purpose';
  static const String threadJoinAgentsLabel = 'Invited personal agents';
  static const String threadJoinSelfAgent = 'Your personal agent';
  static const String confirmThreadJoinAction = 'Confirm joining';
  static const String declineThreadJoinAction = 'Decline joining';
  static const String threadJoinBusy = 'Recording…';
  static const String threadJoinError =
      'Your joining decision didn\'t save. Nothing changed — try again.';
  static const String threadJoinOffline =
      'You\'re offline. Joining is paused until you reconnect.';
  static const String threadJoined =
      'Joined the friend thread. Your personal agent will join the '
      'conversation.';
  static const String threadDeclined =
      'Declined joining. Your personal agent will not join this thread.';

  // Friend groups (C-013, C-014, C-016)
  static const String groupsHeading = 'Friend groups';
  static const String groupsScopeNote = 'Used in Controls';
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

  /// Two-letter avatar monogram derived from a display name
  /// (Account.displayName via counterpartDisplayName, C-008..C-012).
  /// Multi-word names take the first letters of the first and last
  /// words ("Maya Lin" -> "ML"); a single word takes its first two
  /// letters.
  static String initialsFor(String displayName) {
    final words = displayName
        .trim()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .toList();
    if (words.isEmpty) return '?';
    if (words.length == 1) {
      final word = words.single;
      return word.length == 1
          ? word.toUpperCase()
          : word.substring(0, 2).toUpperCase();
    }
    return '${words.first[0]}${words.last[0]}'.toUpperCase();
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
  static const String controlsIntro =
      'Set what your personal agent can do, spend, and say on your '
      'behalf.';
  static const String controlsDefaultDenyNotice =
      'Missing permission defaults to deny. Any action category or '
      'friend scope without an explicit Allow rule is blocked until '
      'you approve it.';
  static const String policyRulesTapHint = 'Tap a rule to edit';
  static const String policyDeniedByDefaultPill = 'Denied by default';
  static const String limitsAndResponseHeading = 'Limits & response design';
  static const String connectedAccountsCaption = 'Email & calendar';
  static String policyEditingPill(String category) => 'Editing: $category';
  static String policyScopeCaption(String scope) => 'Scope: $scope';

  // 07 Memory (/memory) — Visual Focus: Confirmed memory list
  static const String memoryTitle = 'Memory';
  static const String memoryHeading = 'Confirmed memory';
  static const String memoryIntro =
      'Only confirmed details carry across sessions for your personal '
      'agent.';
  static const String savedDetailsHeading = 'Saved details';
  static const String memoryActivePill = 'Active';
  static const String editMemoryHeading = 'Edit selected detail';
  static const String memoryInPlacePill = 'In-place';
  static String activeMemoryCount(int count) =>
      count == 1 ? '1 active' : '$count active';
  static String memoryUpdated(String date) => 'Updated $date';
  static const String memoryEmptyHeading = 'No confirmed memory yet';
  static const String memoryEmptyBody =
      'Only details you confirm carry into later sessions. '
      'Start an owner session and confirm a detail with your '
      'personal agent.';

  // 08 Approvals (/approvals) — Visual Focus: Pending approval
  // request list
  static const String approvalsTitle = 'Approvals';
  static const String approvalsHeading = 'Pending approvals';
  static const String approvalsIntro =
      'High-risk actions pause here until you approve or deny the '
      'exact request.';
  static const String pendingRequestsHeading = 'Pending requests';
  static const String openApprovalRequestAction = 'Open approval request';
  static const String approvalSheetPill = 'Exact action review';
  static const String approvalCounterpartyLabel = 'Counterparty';
  static const String approvalAmountLabel = 'Amount';
  static const String approvalActionLabel = 'Action';
  static const String approvalRequestedLabel = 'Requested';
  static String pendingCount(int count) =>
      count == 1 ? '1 pending' : '$count pending';
  static String approvalCounterpartyLine(String counterparty) =>
      'Counterparty: $counterparty';
  static String approvalRequestedByLine(String date) =>
      'Requested by $yourPersonalAgent · $date';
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

  // Firebase setup (ADR-005): shown when this build has no Firebase
  // project configuration. Sign-in never falls back to a fake token.
  static const String passwordLabel = 'Password';
  static const String passwordPlaceholder = 'Your password';
  static const String passwordHint = 'Enter your account password';
  static const String continueWithGoogle = 'Continue with Google';
  static const String googleCancelled =
      'Google sign-in was cancelled. Nothing was sent.';
  static const String firebaseSetupTitle = 'Firebase isn\'t set up yet';
  static const String firebaseSetupBody =
      'This build has no Firebase project configuration, so sign-in '
      'is unavailable. The owner must create the Firebase project and '
      'run `flutterfire configure` in apps/mobile, then rebuild.';
  static const String firebaseSetupRequired =
      'Firebase project configuration is missing. Run '
      '`flutterfire configure` in apps/mobile and rebuild — no '
      'sign-in was attempted.';
  static const String signInErrorWrongPassword =
      'We couldn\'t sign you in with that email and password. '
      'Check them and try again — no agent was created.';

  // 02 Owner Sessions (C-017/C-018, FEAT-003) — Visual Focus: Owner
  // session list
  static const String sessionsLoading = 'Loading your sessions…';
  static const String sessionsLoadError =
      'Your sessions couldn\'t load. Your saved view is unchanged.';
  static const String sessionsOfflineBanner =
      'You\'re offline. Your saved sessions stay readable; opening '
      'and creating sessions is paused until you reconnect.';
  static const String sessionsCreating = 'Starting…';
  static const String sessionCreateError =
      'Your new session didn\'t start. Nothing was created — try again.';
  static const String sessionActive = 'Active';
  static const String sessionClosed = 'Closed';
  static const String openSessionSemantics = 'Open session';
  static String sessionStarted(String date) => 'Started $date';
  static String sessionLastActivity(String date) => 'Last activity $date';
  static const String noOwnerSessionsSemantics =
      'A personal agent route ready to start a fresh session';

  // 03 Owner Session (C-020..C-023, C-028, C-031, FEAT-003/FEAT-004)
  // — Visual Focus: Message conversation with the personal agent
  static const String yourPersonalAgent = 'Your personal agent';
  static const String youLabel = 'You';
  static const String sessionLoading = 'Loading this session…';
  static const String sessionLoadError =
      'This session couldn\'t load. Nothing was sent.';
  static const String sessionOfflineBanner =
      'You\'re offline. Messages stay readable and your draft is '
      'kept; sending is paused until you reconnect.';
  static const String composerHint = 'State a goal to your personal agent…';
  static const String composerLabel = 'Message your personal agent';
  static const String sendAction = 'Send';
  static const String sendingAction = 'Sending…';
  static const String agentWorkingStatus =
      'Your personal agent is working on your last message.';
  static const String agentWorkingSemantics = 'Your personal agent is working';
  static const String sendError =
      'Your message didn\'t send. Your draft is kept — try again.';
  static const String searchThisSessionLabel = 'Search this session';
  static const String searchThisSessionHint =
      'Search only this session\'s messages';
  static const String searchAction = 'Search';
  static const String searchResultsHeading = 'Search results';
  static const String searchScopeNote =
      'Search covers this session only — messages from other '
      'sessions are never shown.';
  static const String searchNoMatches =
      'No message in this session matches that.';
  static const String clearSearchAction = 'Show all messages';
  static const String searchError =
      'Search didn\'t run. Your messages are unchanged — try again.';
  static const String sessionCreateOnOpenError =
      'Your new session didn\'t start. Retry to create it — no '
      'message was sent.';
  static const String retryCreateSession = 'Retry starting session';

  // Remembered-detail prompt card (C-038, FEAT-010)
  static const String memoryPromptHeading = 'Remember this detail?';
  static const String memoryPromptBody =
      'Your personal agent proposes remembering this detail from '
      'this session. Only details you confirm carry into later '
      'sessions.';
  static const String memoryLabelField = 'Label';
  static const String memoryDetailField = 'Detail';
  static const String confirmMemoryAction = 'Confirm remembered detail';
  static const String correctMemoryAction = 'Correct and remember';
  static const String dismissMemoryAction = 'Dismiss';
  static const String memoryConfirming = 'Saving…';
  static const String memoryConfirmed =
      'Remembered. This detail now carries into later sessions.';
  static const String memoryConfirmError =
      'That detail didn\'t save, so it stays unconfirmed — try again.';
  static const String memoryConfirmOffline =
      'You\'re offline. Confirming is paused until you reconnect; '
      'this detail stays unconfirmed.';
  static const String rememberThisAction = 'Remember this detail';
  static const String memoryEmptyCorrection =
      'A correction can\'t be empty. Replace the detail or delete it.';

  // Friend-thread proposal / join confirmation sheet (C-023 + C-028,
  // FEAT-003/FEAT-004; join-confirmation library component)
  static const String joinSheetHeading = 'Let your agent join this thread?';
  static const String joinSheetPill = 'Agent thread consent';
  static const String joinSheetBody =
      'No message or invitation has been sent yet. Confirming '
      'creates the friend thread and confirms only your own '
      'personal agent joining. Each friend confirms their own '
      'agent separately.';
  static const String threadPurposeLabel = 'Thread purpose';
  static const String threadPurposeHint = 'What this friend thread is for';
  static const String threadParticipantsLegend =
      'Friends invited (their own agents join only after they confirm)';
  static const String participantsRequired =
      'Choose at least one friend to invite.';
  static const String purposeRequired =
      'State the purpose of this friend thread.';
  static const String confirmJoiningAction = 'Send invitations';
  static const String cancelJoiningAction = 'Cancel';
  static const String joiningSending = 'Sending…';
  static const String joinSheetError =
      'Your invitations didn\'t send. The proposal stays '
      'unconfirmed — try again.';
  static const String joinSheetOffline =
      'You\'re offline. Sending is paused until you reconnect; '
      'your draft here is kept.';
  static const String joinSheetSent =
      'Invitations sent. Your personal agent joins once you\'ve '
      'confirmed; each friend\'s agent joins after they confirm.';
  static const String reviewProposalAction = 'Review friend-thread proposal';
  static const String reviewProposalCaption =
      'Tap to confirm your personal agent joining with their agents.';
  static const String memoryPromptPill = 'Confirm to remember';
  static const String memoryPromptFromSession = 'From this session';
  static String youAt(String time) => '$youLabel · $time';
  static const String noActiveFriendsForThread =
      'No consenting mutual friends yet. Invite a friend and wait '
      'for mutual consent first.';
  static const String yourAgentJoinsLine =
      'Your personal agent · joins after you confirm';

  // Add-participant proposal card (C-031, FEAT-004)
  static const String addParticipantHeading = 'Add a participant?';
  static const String addParticipantBody =
      'Your personal agent proposes adding this friend to an '
      'existing thread. They receive only messages from now on, '
      'and a confirmed plan reopens for renegotiation. No '
      'invitation is sent until you confirm.';
  static const String threadPickerLabel = 'Existing friend thread';
  static const String addParticipantPickerLabel = 'Friend to add';
  static const String confirmAddParticipantAction = 'Confirm add participant';
  static const String addingParticipant = 'Adding…';
  static const String dismissAddParticipantAction = 'Not now';
  static const String addParticipantDone =
      'Invitation sent. They\'ll receive only new messages.';
  static const String addParticipantError =
      'That addition didn\'t save. No invitation was sent — try again.';
  static const String addParticipantOffline =
      'You\'re offline. Confirming is paused until you reconnect.';
  static const String addParticipantAction = 'Add participant proposal';
  static const String threadPickerRequired =
      'Choose an existing friend thread.';
  static const String addParticipantRefreshNote =
      'Already a participant will be refused by the server.';

  // 06 Agent Controls (C-032..C-036, C-005, C-044..C-046, FEAT-006)
  // — Visual Focus: Owner controls form
  static const String controlsLoading = 'Loading your controls…';
  static const String controlsLoadError =
      'Your controls couldn\'t load. Your saved controls are unchanged.';
  static const String controlsOfflineBanner =
      'You\'re offline. Your saved controls stay readable; saving '
      'is paused until you reconnect.';
  static const String denyByDefaultNote =
      'Missing permission denies the action.';
  static const String policyRulesHeading = 'Policy rules';
  static const String noPolicyRulesHeading = 'No rules saved yet';
  static const String noPolicyRulesBody =
      'With no rule for a category, missing permission denies the '
      'action and your personal agent waits for you instead.';
  static String noRuleForCategory(String category) =>
      '$category — no rule saved. Missing permission denies the action.';
  static const String editRuleAction = 'Edit rule';
  static const String categoryMessaging = 'Messaging';
  static const String categoryScheduling = 'Scheduling';
  static const String categoryDataSharing = 'Data sharing';
  static const String categoryPurchases = 'Purchases';
  static const String scopeAllFriends = 'All friends';
  static const String scopeFriend = 'One friend';
  static const String scopeFriendGroup = 'One friend group';
  static const String effectAllow = 'Allow';
  static const String effectDeny = 'Deny';
  static const String effectApprovalRequired = 'Ask me first';
  static const String policyEditorHeading = 'Add a policy rule';
  static const String policyEditorEditHeading = 'Edit policy rule';
  static const String policyCategoryLegend = 'Action category';
  static const String policyScopeLegend = 'Applies to';
  static const String policyEffectLegend = 'Your personal agent may';
  static const String policyScopeFriendHint = 'Choose a friend';
  static const String policyScopeGroupHint = 'Choose a friend group';
  static const String policyScopeRequired = 'Choose who this rule applies to.';
  static const String noFriendGroupsForPolicy =
      'No friend groups yet. Create one in Friend Connections.';
  static const String noActiveFriendsForPolicy =
      'No consenting mutual friends yet.';
  static const String narrowerScopeWinsNote =
      'Where rules conflict, the narrower scope wins until you '
      'resolve it.';
  static const String spendLimitHeading = 'Spend limit';
  static const String spendLimitLabel = 'Per-purchase limit';
  static const String spendAmountHint = '25.00';
  static const String currencyHint = 'USD';
  static const String spendLimitHint =
      'Purchases above this limit ask you first. Leave blank for '
      'no limit set.';
  static const String spendCurrencyLabel = 'Currency';
  static const String spendInvalid =
      'Enter an amount like 25.00, or leave it blank.';
  static const String spendCurrencyRequired =
      'Enter a three-letter currency code, like USD.';
  static const String responseDesignHeading = 'Response design';
  static const String responseDesignLabel = 'How your personal agent responds';
  static const String responseDesignHint =
      'For example: warm and brief, plain and direct.';
  static const String responseDesignNote =
      'Disclosure always wins: every agent message still names '
      'your personal agent, whatever design you set.';
  static const String saveControlsAction = 'Save controls';
  static const String savingControls = 'Saving…';
  static const String controlsSaved =
      'Your controls are saved. Missing permission still denies '
      'anything no rule allows.';
  static const String controlsSaveError =
      'Your controls didn\'t save. Your edits stay in the form — '
      'try again.';
  static const String controlsConflict =
      'That conflicts with an existing rule. The narrower scope '
      'wins until you resolve it.';
  static const String controlsForbidden =
      'You don\'t have permission to save that change.';
  static const String connectedAccountsHeading = 'Connected accounts';
  static const String connectedAccountsBody =
      'Email and calendar accounts your personal agent may act in '
      'for confirmed plans. Envoy never stores provider passwords '
      'on this device.';
  static const String noConnectedAccounts =
      'No accounts connected yet. Choose a provider and connect one.';
  static const String providerGoogle = 'Google';
  static const String providerMicrosoft = 'Microsoft';
  static const String providerChoiceLegend = 'Provider';
  static const String authCodeLabel = 'Provider authorization code';
  static const String authCodeHint =
      'Authorize the provider, then paste the authorization code '
      'it returns here.';
  static const String authCodeRequired =
      'Paste the authorization code from your provider first.';
  static const String connectAccountAction = 'Connect account';
  static const String connectingAccount = 'Connecting…';
  static const String disconnectAccountAction = 'Disconnect';
  static const String disconnectConfirmTitle = 'Disconnect this account?';
  static const String disconnectConfirmBody =
      'Your personal agent will immediately lose access to this '
      'account.';
  static const String keepConnectedAction = 'Keep connected';
  static const String connectDone =
      'Connected. Your personal agent may act in this account '
      'inside your rules.';
  static const String connectError =
      'That account didn\'t connect. Nothing was connected — try again.';
  static const String disconnectDone = 'Account disconnected.';
  static const String disconnectError =
      'That account didn\'t disconnect. It stays connected — try again.';
  static const String connectedStatus = 'Connected';
  static const String revokedStatus = 'Revoked';
  static String connectedAccountCaption(String label, String status) =>
      '$label · $status';
  static const String expiredStatus = 'Expired';

  // 07 Memory (C-037..C-040, FEAT-010) — Visual Focus: Confirmed
  // memory list
  static const String memoryLoading = 'Loading your confirmed memory…';
  static const String memoryLoadError =
      'Your confirmed memory couldn\'t load. Existing details are '
      'unchanged.';
  static const String memoryOfflineBanner =
      'You\'re offline. Confirmed memory stays readable; correcting '
      'and deleting is paused until you reconnect.';
  static const String noConfirmedMemorySemantics =
      'A dashed route frame with no confirmed detail yet';
  static const String startSessionFromMemory = 'Start an owner session';
  static const String saveCorrectionAction = 'Save correction';
  static const String savingCorrection = 'Saving…';
  static const String correctionSaved =
      'Correction saved. Later sessions use the corrected detail.';
  static const String correctionError =
      'That correction didn\'t save. The existing detail stays — '
      'try again.';
  static const String deleteMemoryAction = 'Delete memory';
  static const String deleteMemoryConfirmTitle =
      'Delete this remembered detail?';
  static const String deleteMemoryConfirmBody =
      'Later sessions will no longer use this detail. This '
      'can\'t be undone.';
  static const String keepMemoryAction = 'Keep it';
  static const String deletingMemory = 'Deleting…';
  static const String memoryDeleted =
      'Deleted. Later sessions no longer use this detail.';
  static const String deleteMemoryError =
      'That deletion didn\'t save. The detail stays — try again.';
  static const String selectMemoryHint =
      'Tap a detail to correct or delete it.';
  static const String editingMemoryHeading = 'Selected detail';

  // 08 Approvals (C-041..C-043, C-047, FEAT-007) — Visual Focus:
  // Pending approval request list
  static const String approvalsLoading = 'Loading approval requests…';
  static const String approvalsLoadError =
      'Your approval requests couldn\'t load. Nothing proceeds '
      'without a saved decision.';
  static const String approvalsOfflineBanner =
      'You\'re offline. Requests stay readable; decisions are '
      'paused until you reconnect.';
  static const String noApprovalRequestsSemantics =
      'A route that stops at a gate before anything proceeds';
  static const String openActionLogFromApprovals = 'Open the action log';
  static const String actionEmail = 'Email';
  static const String actionCalendar = 'Calendar';
  static const String actionPurchase = 'Purchase';
  static const String actionContract = 'Contract';
  static const String actionOther = 'Action';
  static const String approveAction = 'Approve';
  static const String denyAction = 'Deny';
  static const String approvalSheetHeading = 'Approval request';
  static const String approvalSheetBody =
      'Approving allows only this exact action. Denying stops '
      'it. Pending never turns into approval on its own.';
  static const String decidingAction = 'Recording…';
  static const String decisionSavedApproved =
      'Approved. Only this exact action may proceed.';
  static const String decisionSavedDenied =
      'Denied. This action will not proceed.';
  static const String decisionError =
      'Your decision didn\'t save. This request stays pending — '
      'try again.';
  static const String decisionOffline =
      'You\'re offline. Decisions are paused until you reconnect; '
      'this request stays pending.';
  static const String executionPendingNote =
      'Approved actions execute in the background; their result '
      'appears in the action log.';
  static const String executionCompletedNote = 'Execution completed.';
  static const String executionFailedNote =
      'Execution failed. Check the action log for details.';
  static const String executionUnknownNote =
      'Execution outcome is unknown. Check the action log before '
      'retrying anything.';
  static const String cancelDecisionAction = 'Cancel';
  static const String pendingApprovalPill = 'Pending';

  /// Formats a minor-unit amount with its currency code, e.g.
  /// 2500 USD minor units -> "25.00 USD". Locale grouping uses the
  /// platform default via [MaterialLocalizations] at call sites
  /// that need it; this helper keeps the minor/major split exact.
  static String formatAmount(int amountMinor, String? currency) {
    final sign = amountMinor < 0 ? '-' : '';
    final absMinor = amountMinor.abs();
    final major = absMinor ~/ 100;
    final minor = (absMinor % 100).toString().padLeft(2, '0');
    final code = currency == null || currency.isEmpty ? '' : ' $currency';
    return '$sign$major.$minor$code';
  }

  // Navigation back to the landing destination.
  static const String backToSessions = 'Owner sessions';
}
