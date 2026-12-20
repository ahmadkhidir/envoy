## FEAT-006: Owner controls

**Priority:** P0
**Driver:** Maya
**Effort:** M
**Depends On:** FEAT-001

**User Story:**
As Maya, I want to set what my personal agent may do for each friend or group, and how it responds, so that its autonomy stays inside rules I chose.

**Description:**
Each owner sets policy by action category (messaging, scheduling, data sharing, purchases) and by relationship or friend group, covering what the personal agent may answer, decide, spend, or share. The owner also designs how the personal agent responds, within Envoy disclosure rules. Where no policy permits an action, the personal agent does not take it.

**Acceptance Criteria:**
- **Given** an owner permits scheduling for a friend group and not for a wider group, **When** the personal agent handles a scheduling request from each group, **Then** it acts for the permitted group and requests approval for the wider group.
- **Given** an owner sets a response design, **When** the personal agent answers in an owner session or a friend thread, **Then** the answer follows that design and still names the acting personal agent.
- **Given** no policy permits an action category for a relationship, **When** the personal agent is asked to take that action, **Then** it does not take the action and tells the owner that no permission covers it.

**Edge Cases & Failure States:**
- Two policies conflict for the same friend → the narrower permission wins until the owner resolves the conflict.
- A policy change lands mid-thread → the new policy governs the next personal agent action and past messages are not rewritten.
- Response design conflicts with disclosure rules → disclosure wins and the personal agent stays named as an agent in every message header.
