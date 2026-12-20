## FEAT-001: Personal agent provisioning

**Priority:** P0
**Driver:** System
**Effort:** M
**Depends On:** None

**User Story:**
As the system, I want each account to have exactly one personal agent so that every later action is taken for an identified owner.

**Description:**
When an account is created, Envoy creates one personal agent for that owner. The personal agent is the persistent AI agent that later holds the owner's profile, relationships, preferences, availability, boundaries, confirmed memory, policy, and response design.

**Acceptance Criteria:**
- **Given** a new account has no personal agent, **When** the account is created, **Then** exactly one personal agent exists for that owner.
- **Given** an account already has a personal agent, **When** provisioning runs again, **Then** no second personal agent is created and the existing personal agent is returned.
- **Given** an account is deactivated, **When** any feature asks its personal agent to act, **Then** the request is refused and no agent action is taken.

**Edge Cases & Failure States:**
- Provisioning fails midway → the account has no usable personal agent until provisioning succeeds on retry.
- Two provisioning requests race for one account → one personal agent is kept and the duplicate request returns that same personal agent.
- Provisioning input is missing the owner → no personal agent is created.
