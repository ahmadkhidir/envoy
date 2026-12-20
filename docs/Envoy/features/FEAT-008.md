## FEAT-008: Connected account actions

**Priority:** P0
**Driver:** Elena
**Effort:** L
**Depends On:** FEAT-006, FEAT-007

**User Story:**
As Elena, I want my personal agent to carry out confirmed plans in my connected email and calendar accounts, and to buy within my spend limit, so that settled plans become real commitments without me re-entering them.

**Description:**
For actions the owner's policy permits, the personal agent acts in connected email and calendar accounts and makes purchases within the owner-set spend limit. High-risk actions, purchases above the limit, and contracts pass through FEAT-007 first. Completed, refused, and failed actions are reported back to the owner session and thread where the action belongs. Connecting a provider account uses an authorization-code flow: the owner authorizes the provider (Google or Microsoft) in a system browser session, the app returns the authorization code to the Core Service, and the Core Service exchanges that code and stores the resulting provider tokens in the Secrets Store. The mobile app never holds provider tokens or secret references.

**Model Behavior:**
- **Input:** The confirmed plan or owner instruction, the owner's policy and spend limit, recorded approval state where required, and the connected account data the owner authorized for the action.
- **Output:** A structured action proposal or execution result for each requested action.
- **Output contract:** Structured (action type, target account, action parameters, and result status). The client permits execution only when policy allows the action and any required FEAT-007 approval is recorded.
- **Fallback:** On refusal, provider failure, revoked account access, or no usable output, no action is executed for that step and the owner sees the reason with a retry or manual path.

**Acceptance Criteria:**
- **Given** a confirmed plan requires a calendar action the owner's policy permits, **When** the personal agent acts, **Then** the calendar action is taken and its result is reported to the owner.
- **Given** a purchase is within the owner-set spend limit and policy permits purchases for that relationship, **When** the personal agent acts, **Then** the purchase is completed once and reported with its cost.
- **Given** an action needs FEAT-007 approval, **When** no recorded approval exists, **Then** the action is not executed and the pending approval request is shown to the owner.

**Edge Cases & Failure States:**
- Connected account access is revoked mid-task → remaining steps are not executed and the owner is told which account to reconnect.
- An action is unsupported by the connected provider → that step fails without blocking unrelated completed steps, and each step's outcome is reported separately.
- A purchase result is unknown after a provider failure → the purchase is not retried automatically and the owner is asked how to proceed.
