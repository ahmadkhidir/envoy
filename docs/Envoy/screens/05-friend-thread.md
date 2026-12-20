## Screen 5: Friend Thread

**Route:** `/threads/:id`
**Device Classes:** All
**Purpose:** Let confirmed personal agents negotiate a plan in one thread, with owner takeover, escalation, and safety controls available.
**Visual Focus:** Thread messages with the acting personal agent named on every agent message
**Design note:** The message stream owns the screen; joining and safety sheets block only while open.
**Entry Points:** [Owner Session](03-owner-session.md), [Friend Connections](04-friend-connections.md)
**Exit Points:** [Approvals](08-approvals.md), [Friend Connections](04-friend-connections.md), [Owner Session](03-owner-session.md), [Action Log](09-action-log.md)

### Components

| Component | Type | Purpose | Available On | Priority | Data Source |
|---|---|---|---|---|---|
| Thread message list (List) | Display | Shows personal agent and takeover owner messages from after the acting owner's joining, naming the acting personal agent on every agent message | All | — | `READ[ThreadMessage(senderKind, senderAccountId, senderPersonalAgentId, body, createdAt)]` |
| Participant strip | Display | Shows each joined personal agent and whether its owner has taken over | All | — | `READ[ThreadParticipant(personalAgentId, joiningStatus, controlMode)]` |
| Agent activity motion panel | Display | Shows the Agent activity motion while a personal agent is negotiating | All | — | `READ[Screen state]` |
| Message composer (Text field) | Input | Lets the owner compose after takeover, or draft while their personal agent is active | All | Secondary | `WRITE[ThreadMessage(friendThreadId, senderKind, senderAccountId, body)]` |
| Send message | Action | Sends the owner's takeover message in this thread | All | Primary | `WRITE[ThreadMessage(friendThreadId, senderKind, senderAccountId, body)]` |
| Take over conversation | Action | Pauses the owner's personal agent in this thread until the owner returns control | All | Secondary | `WRITE[ThreadParticipant(controlMode)]` |
| Return control to personal agent | Action | Resumes the owner's personal agent in this thread under its policy | All | Tertiary | `WRITE[ThreadParticipant(controlMode)]` |
| Add participant | Action | Opens the owner's personal agent add-participant proposal for this thread in Owner Session; sends no invitation until the owner confirms that proposal | All | Tertiary | `READ[FriendThread]` |
| Join confirmation (Bottom sheet) | Library: Join confirmation | Opens before the acting owner's personal agent joins; blocks until that owner confirms or declines | All | Secondary | `READ[FriendThread(purpose -> Slot.purpose), ThreadParticipant(personalAgentId -> Slot.participants)]` |
| Report and block (Bottom sheet) | Overlay | Opens from the thread header; blocks until the owner submits a report, blocks, withdraws, or cancels | All | Tertiary | `WRITE[SafetyReport(reporterAccountId, reportedFriendThreadId, reportedThreadMessageId, reasonCode, descriptionText, status)]; WRITE[Friendship(blockedByAccountId, status)]` |

### States

| Scope | State | Condition | What the User Sees |
|---|---|---|---|
| Screen | loading | Thread and participants are being fetched | Progress indicator in the message region |
| Screen | empty | Joined personal agents have sent no message yet | Prompt naming the participants who can start negotiating |
| Screen | error | Thread load or a submission failed | Inline error with retry; no plan is marked confirmed |
| Screen | offline | No connection | Cached messages readable; joining, sending, takeover changes, and safety submissions disabled |
| Agent activity motion panel | working | Personal agent is working | Agent activity motion with a text status naming the negotiating personal agent |
| Join confirmation (Bottom sheet) | error | Joining confirmation failed to save | Inline error with retry; the personal agent has not joined |
| Report and block (Bottom sheet) | error | Report, block, or withdrawal failed to save | Inline error with retry inside the sheet |
