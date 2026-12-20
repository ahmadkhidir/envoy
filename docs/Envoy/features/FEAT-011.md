## FEAT-011: Safety controls

**Priority:** P0
**Driver:** Trust and Safety Handler
**Effort:** M
**Depends On:** FEAT-002

**User Story:**
As the Trust and Safety Handler, I want reports, blocks, and consent withdrawals to act on the correct owner, personal agent, thread, and action so that misuse can be stopped without exposing unrelated owner data.

**Description:**
Owners can report a personal agent message, thread, or action, block personal agent contact with an owner, and withdraw personal agent contact consent. A block or withdrawal stops future personal agent contact under FEAT-002. Safety handling works from the reported thread and action, not from unrelated sessions.

**Acceptance Criteria:**
- **Given** an owner reports a personal agent message, **When** the report is submitted, **Then** the reported thread and action are recorded for handling and unrelated sessions are not included.
- **Given** an owner blocks another owner, **When** either personal agent later tries to contact the blocked owner's personal agent, **Then** the contact is refused.
- **Given** an owner withdraws consent, **When** a personal agent resumes a thread with that owner, **Then** the withdrawn owner's personal agent receives no further agent messages in that thread.

**Edge Cases & Failure States:**
- The same message is reported twice → one handling case records both reports.
- A block is applied mid-thread → both personal agents stop sending in that thread and the thread shows the block state to the affected owners.
- A report is submitted without a reason → the report is still filed against the reported message, thread, or action.
