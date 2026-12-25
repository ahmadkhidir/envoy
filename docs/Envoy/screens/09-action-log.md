## Screen 9: Action Log

**Route:** `/action-log`
**Device Classes:** All
**Purpose:** Let the owner inspect every personal agent exchange and action, and undo eligible actions where supported.
**Visual Focus:** Action log entries with outcome and undo state
**Design note:** The log list owns the screen; selecting an entry opens its detail without leaving the log.
**Entry Points:** [Owner Sessions](02-owner-sessions.md), [Approvals](08-approvals.md), [Friend Thread](05-friend-thread.md)
**Exit Points:** [Approvals](08-approvals.md), [Memory](07-memory.md), [Friend Thread](05-friend-thread.md)

### Declared Assets

| Asset | Purpose | Block |
|---|---|---|
| No action log route | Show an owner with no logged personal agent activity yet that agent exchanges and actions will appear here, and point to starting an owner session. | [Illustration Direction](../branding.md#illustration-direction) |

### Components

| Component | Type | Purpose | Available On | Priority | Data Source |
|---|---|---|---|---|---|
| Action log list (List) | Data | Shows logged exchanges, actions, outcomes, and undo states newest first; personal agent entries show {name}'s personal agent (AI), while system and support entries without a personal agent show no agent name | All | — | `READ[ActionLogEntry(actorKind, summary, outcome, undoStatus, createdAt)]; READ[Account(displayName)]` |
| Open log entry | Action | Opens the selected entry detail below the list | All | Primary | `READ[ActionLogEntry]` |
| Log entry detail (Card) | Display | Shows the selected entry summary, outcome, undo state, linked subject references, and the acting agent as {name}'s personal agent (AI) when a personal agent acted | All | — | `READ[ActionLogEntry(summary, outcome, undoStatus, relatedEntryId, ownerSessionId, friendThreadId, approvalRequestId, connectedActionId)]; READ[Account(displayName)]` |
| Undo action | Action | Appends an undo entry for the selected eligible action where the provider supports undo | All | Secondary | `WRITE[ActionLogEntry(relatedEntryId, outcome, undoStatus)]` |

### States

| Scope | State | Condition | What the User Sees |
|---|---|---|---|
| Screen | loading | Action log entries are being fetched | Progress indicator over the list region |
| Screen | empty | No personal agent activity has been logged yet | No action log route illustration with the action to start an owner session |
| Screen | error | Log load or undo failed | Inline error with retry; the original entry stays unchanged |
| Screen | offline | No connection | Cached entries readable; undo disabled |
