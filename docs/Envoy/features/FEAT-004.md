## FEAT-004: Agent joining confirmation

**Priority:** P0
**Driver:** Jonas
**Effort:** M
**Depends On:** FEAT-002, FEAT-003

**User Story:**
As Jonas, I want to confirm only my own personal agent joining a friend thread so that no personal agent messages my friends before I approve its entry.

**Description:**
Each owner confirms their own personal agent joining a friend thread before that personal agent sends its first message in the thread. An owner cannot confirm another owner's personal agent. A proposal from FEAT-003 names the participants and purpose each owner is confirming. For a thread proposed from an owner session, the initiating owner's confirmation of that proposal in the session is that owner's joining confirmation. Each other invited owner confirms joining through the join-confirmation sheet. An existing active thread may also invite another consenting mutual friend through the inviting owner's personal agent, after the inviting owner confirms the agent's add-participant proposal in an owner session. The Friend Thread Add participant button is a shortcut into that same proposal and sends no invitation by itself.

**Acceptance Criteria:**
- **Given** a proposed friend thread with three owners, **When** one owner confirms, **Then** only that owner's personal agent may send its first message in the thread.
- **Given** a proposed friend thread, **When** an owner declines, **Then** that owner's personal agent does not join and sends no message in the thread.
- **Given** an owner confirms twice, **When** the second confirmation arrives, **Then** the personal agent joins once and no duplicate entry is created.
- **Given** an existing active friend thread invites a consenting mutual friend, **When** that friend's owner confirms, **Then** that personal agent is added as a participant and receives only messages created after its joining confirmation.
- **Given** an owner taps Add participant or states an addition in an owner session, **When** the personal agent presents the add-participant proposal, **Then** no invitation is sent until the owner confirms that proposal.

**Edge Cases & Failure States:**
- No owner confirms → no personal agent sends a first message and the proposal does not become a conversation.
- An owner is asked to confirm another owner's personal agent → the confirmation is refused.
- A participant's consent was withdrawn after the proposal → that personal agent does not join even if its owner previously confirmed.
