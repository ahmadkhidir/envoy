## FEAT-009: Action log

**Priority:** P0
**Driver:** Maya
**Effort:** M
**Depends On:** FEAT-005, FEAT-008

**User Story:**
As Maya, I want a complete log of my personal agent's exchanges and actions so that I can inspect what happened and undo eligible actions.

**Description:**
Every personal agent exchange and action is recorded in the owner's action log with the acting personal agent, the thread or session, the action taken, and its result. The owner can inspect the log and undo an eligible action where the connected provider supports undo. Denied approvals, refused actions, and failed actions are logged with their outcomes.

**Acceptance Criteria:**
- **Given** a personal agent sends a message or takes an action, **When** the owner opens the action log, **Then** an entry shows the acting personal agent, where it happened, what was taken, and the result.
- **Given** a logged action is eligible for undo and the connected provider supports undo, **When** the owner undoes it, **Then** the action is reversed and the undo is appended to the log.
- **Given** a logged action cannot be undone, **When** the owner opens its log entry, **Then** the entry states that undo is unavailable for that action.

**Edge Cases & Failure States:**
- Undo fails at the provider → the original entry stays unchanged and the failed undo is appended with its outcome.
- An action was denied or refused → the denial is logged and no successful action entry is created for it.
- The owner has no entries yet → the log shows an empty state naming the actions that will appear there.
