## Screen 3: Owner Session

**Route:** `/sessions/:id`
**Device Classes:** All
**Purpose:** Let the owner direct their personal agent, search only this session, and send a friend-thread proposal for joining confirmation.
**Visual Focus:** Message conversation with the personal agent
**Design note:** The conversation owns the screen; the proposal sheet appears only when a stated goal needs a friend.
**Entry Points:** [Owner Sessions](02-owner-sessions.md)
**Exit Points:** [Owner Sessions](02-owner-sessions.md), [Friend Connections](04-friend-connections.md), [Friend Thread](05-friend-thread.md), [Agent Controls](06-agent-controls.md)

### Components

| Component | Type | Purpose | Available On | Priority | Data Source |
|---|---|---|---|---|---|
| Message list (List) | Display | Shows owner and personal agent messages in this session only | All | — | `READ[SessionMessage(senderKind, senderAccountId, senderPersonalAgentId, body, createdAt)]` |
| Agent activity motion panel | Display | Shows the Agent activity motion while the personal agent is working on the owner's turn | All | — | `READ[Screen state]` |
| Message composer (Text field) | Input | Lets the owner state a goal or ask to search this session | All | Secondary | `WRITE[SessionMessage(ownerSessionId, senderKind, senderAccountId, body)]` |
| Send message | Action | Sends the owner turn and receives an answer, search result, or friend-thread proposal | All | Primary | `WRITE[SessionMessage(ownerSessionId, senderKind, senderAccountId, body)]` |
| Remembered detail prompt (Card) | Display | Presents a detail the personal agent proposes to remember from this session for owner confirmation | All | Tertiary | `READ[SessionMessage(body)]` |
| Confirm remembered detail | Action | Saves the prompted detail as ConfirmedMemory only after the owner confirms or corrects it | All | Secondary | `WRITE[ConfirmedMemory(accountId, personalAgentId, label, detailText, status, confirmedAt)]` |
| Add participant proposal (Card) | Display | Presents the personal agent's proposal to add a consenting mutual friend to an existing thread, with prospective-only access and plan-reopen consequences | All | Tertiary | `READ[FriendThread(purpose)]; READ[Friendship(accountAId, accountBId, status)]` |
| Confirm add participant | Action | Sends the invited participant after the owner confirms the personal agent's add-participant proposal | All | Secondary | `WRITE[ThreadParticipant(friendThreadId, accountId, personalAgentId, joiningStatus)]` |
| Friend thread proposal (Bottom sheet) | Library: Join confirmation | Opens when the goal needs a friend; blocks until the owner sends invitations or cancels, keeping any draft here | All | Secondary | `READ[FriendThread(purpose -> Slot.purpose), ThreadParticipant(personalAgentId -> Slot.participants)]` |
| Session feedback (Snackbar) | Feedback | Shows search scope, offline, and server-error outcomes inline | All | — | `READ[Screen state]` |

### States

| Scope | State | Condition | What the User Sees |
|---|---|---|---|
| Screen | loading | Session messages are being fetched | Progress indicator in the message region |
| Screen | empty | No message exists in this session yet | Prompt to state a goal to the personal agent |
| Screen | error | Session load or turn submission failed | Inline error with retry; no proposal is sent |
| Screen | offline | No connection | Cached messages readable; composer submission disabled and text kept as a local draft |
| Agent activity motion panel | working | Personal agent is working | Agent activity motion with a text status naming the personal agent |
| Friend thread proposal (Bottom sheet) | error | Proposal invitations failed to send | Inline error with retry; the proposal remains unconfirmed |
| Friend thread proposal (Bottom sheet) | offline | No connection when sending invitations | Send action disabled until reconnected |
| Remembered detail prompt (Card) | error | Memory confirmation save failed | Inline error with retry; the proposed detail stays unconfirmed |
| Remembered detail prompt (Card) | offline | No connection when confirming a remembered detail | Prompt readable; confirm action disabled until reconnected |
| Add participant proposal (Card) | error | Add-participant confirmation failed to save | Inline error with retry; no invitation is sent |
| Add participant proposal (Card) | offline | No connection when confirming an added participant | Proposal readable; confirm action disabled until reconnected |
