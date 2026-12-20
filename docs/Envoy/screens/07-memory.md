## Screen 7: Memory

**Route:** `/memory`
**Device Classes:** All
**Purpose:** Let the owner view, correct, and delete the confirmed memory a personal agent carries across sessions.
**Visual Focus:** Confirmed memory list
**Design note:** The memory list owns the screen; editing happens in place on the selected detail.
**Entry Points:** [Agent Controls](06-agent-controls.md), [Owner Sessions](02-owner-sessions.md), [Action Log](09-action-log.md)
**Exit Points:** [Agent Controls](06-agent-controls.md), [Owner Session](03-owner-session.md)

### Declared Assets

| Asset | Purpose | Block |
|---|---|---|
| No confirmed memory route | Show an owner with no confirmed memory yet that only confirmed details carry into later sessions, and point to starting an owner session. | [Illustration Direction](../branding.md#illustration-direction) |

### Components

| Component | Type | Purpose | Available On | Priority | Data Source |
|---|---|---|---|---|---|
| Confirmed memory list (List) | Data | Shows active confirmed details the personal agent carries across sessions | All | — | `READ[ConfirmedMemory(label, detailText, status, updatedAt)]` |
| Memory editor (Card) | Input | Edits the selected confirmed detail label and text | All | Secondary | `WRITE[ConfirmedMemory(label, detailText)]` |
| Save correction | Action | Saves the corrected detail for later sessions | All | Primary | `WRITE[ConfirmedMemory(label, detailText)]` |
| Delete memory | Action | Deletes the selected confirmed detail from later sessions | All | Secondary | `WRITE[ConfirmedMemory(status, deletedAt)]` |

### States

| Scope | State | Condition | What the User Sees |
|---|---|---|---|
| Screen | loading | Confirmed memory is being fetched | Progress indicator over the list region |
| Screen | empty | No active confirmed memory exists yet | No confirmed memory route illustration with the action to start an owner session |
| Screen | error | Memory load, correction, or deletion failed | Inline error with retry; the existing detail stays unchanged |
| Screen | offline | No connection | Cached memory readable; correction and deletion disabled |
