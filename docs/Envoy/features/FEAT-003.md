## FEAT-003: Owner sessions

**Priority:** P0
**Driver:** Maya
**Effort:** L
**Depends On:** FEAT-001

**User Story:**
As Maya, I want to state goals to my own personal agent in a session so that I can get an answer, search what I said, or propose a friend thread without managing the friend thread myself.

**Description:**
Each new chat with the owner's personal agent starts a fresh session. In a session, the personal agent answers the owner, searches only that session's messages, proposes a friend thread for confirmation under FEAT-004, or proposes adding a participant to an existing friend thread. Only confirmed memory, profile, policy, and response design carry across sessions.

**Model Behavior:**
- **Input:** The owner's messages in the current session, confirmed memory, profile, policy, and response design, and the current session's messages when the owner asks to search them.
- **Output:** An answer to the owner, a session-scoped search result, a proposed friend thread with its participants and purpose, or a proposed participant addition to an existing thread.
- **Output contract:** Free text for the answer or search result. A friend-thread proposal is structured (participants, purpose) and is shown to the owner for confirmation without sending any message.
- **Fallback:** On refusal, timeout, or no usable output, the owner sees a plain-language explanation and a prompt to rephrase or clarify, and no friend thread is proposed or messaged.

**Acceptance Criteria:**
- **Given** an owner opens a new session, **When** they state a goal their personal agent can answer from confirmed memory, profile, and policy, **Then** the personal agent answers in that session.
- **Given** an owner asks what they said earlier in the same session, **When** the personal agent searches the session, **Then** matching messages from that session only are returned.
- **Given** an owner asks about another session's messages, **When** the personal agent searches, **Then** no message from the other session is returned and the owner is told the search covers the current session only.
- **Given** a stated goal needs a friend, **When** the personal agent proposes a friend thread, **Then** the proposal is shown to the owner and no message is sent before FEAT-004 confirmation.

**Edge Cases & Failure States:**
- The session is empty → the personal agent asks what the owner wants done.
- The owner's request conflicts with their policy → the personal agent declines that part and explains the conflict.
- Confirmed memory is absent for a topic → the personal agent answers without inventing a memory and says the detail is not confirmed.
