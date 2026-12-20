## Screen 2: Owner Sessions

**Route:** `/sessions`
**Device Classes:** All
**Purpose:** Let the owner resume an existing owner session or start a fresh session with their personal agent.
**Visual Focus:** Owner session list
**Design note:** The session list owns the screen; navigation to friends, approvals, and log remains open composition.
**Entry Points:** [Sign In](01-sign-in.md)
**Exit Points:** [Owner Session](03-owner-session.md), [Friend Connections](04-friend-connections.md), [Approvals](08-approvals.md), [Action Log](09-action-log.md), [Agent Controls](06-agent-controls.md), [Memory](07-memory.md)

### Declared Assets

| Asset | Purpose | Block |
|---|---|---|
| No owner sessions route | Show an owner with no owner session yet that a fresh session starts with a stated goal, and point to the new-session action. | [Illustration Direction](../branding.md#illustration-direction) |

### Components

| Component | Type | Purpose | Available On | Priority | Data Source |
|---|---|---|---|---|---|
| Owner session list (List) | Data | Shows resumable owner sessions with latest activity | All | — | `READ[OwnerSession(status, updatedAt)]` |
| Open session | Action | Opens the selected Owner Session | All | Secondary | `READ[OwnerSession]` |
| New session (Floating action button) | Action | Starts a fresh Owner Session with the owner's personal agent | All | Primary | `WRITE[OwnerSession(accountId, personalAgentId, status)]` |
| Sessions feedback (Snackbar) | Feedback | Shows load, save, offline, and server-error outcomes inline | All | — | `READ[Screen state]` |

### States

| Scope | State | Condition | What the User Sees |
|---|---|---|---|
| Screen | loading | Owner sessions are being fetched | Progress indicator over the list region |
| Screen | empty | The owner has no owner session yet | No owner sessions route illustration with the new-session action |
| Screen | error | Owner sessions failed to load | Inline error with retry |
| Screen | offline | No connection | Cached session list marked unavailable for opening or creating sessions |
