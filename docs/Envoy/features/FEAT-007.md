## FEAT-007: Approval requests

**Priority:** P0
**Driver:** Maya
**Effort:** M
**Depends On:** FEAT-006

**User Story:**
As Maya, I want high-risk actions to return to me for a recorded decision so that my personal agent never commits money, a contract, or a high-risk action on its own.

**Description:**
Before a high-risk action, a purchase above the owner-set spend limit, or a contract, the personal agent creates an approval request that describes the exact action, its counterparty, and its cost or commitment where applicable. The action proceeds only after the owner records an approval for that request. A denial stops the action.

**Acceptance Criteria:**
- **Given** a personal agent is about to take a high-risk action, **When** no recorded approval covers that exact action, **Then** an approval request is created and the action does not proceed.
- **Given** an owner approves a request, **When** the personal agent acts, **Then** only the approved action is taken and the approval is recorded against it.
- **Given** an owner denies a request, **When** the personal agent continues the task, **Then** the denied action is not taken and the counterparty is not told a commitment was made.

**Edge Cases & Failure States:**
- One approval is granted → it covers only the exact action presented, not later similar actions.
- The owner does not respond → the action stays pending and is not taken by timeout.
- Two approval requests describe the same action → both must be resolved before the action proceeds, and approving one does not approve the other.
