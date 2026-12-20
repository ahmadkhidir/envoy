## FEAT-002: Mutual friendship consent

**Priority:** P0
**Driver:** Maya
**Effort:** M
**Depends On:** FEAT-001

**User Story:**
As Maya, I want personal agent contact only with friends who consent to it so that agent-to-agent threads never start without both owners agreeing.

**Description:**
Two owners become eligible for personal agent contact only when their friendship is mutual and both have explicitly consented to personal agent contact. Consent is recorded per friendship and can be withdrawn by the owner who granted it. An owner invites a mutual friend by entering that person's exact email address; the server resolves the entered email to the account holding that email and records a pending friendship for that account pair, with the inviting owner's consent recorded and the invited owner's consent left pending until that owner explicitly consents. There is no in-app directory search, and the app cannot enumerate accounts.

**Acceptance Criteria:**
- **Given** an owner enters the exact email address held by another account, **When** the invitation is sent, **Then** a pending friendship exists for that account pair and no personal agent contact is eligible until the invited owner explicitly consents.
- **Given** two owners have a mutual friendship and both consented to personal agent contact, **When** either personal agent proposes a friend thread, **Then** the other owner is eligible to confirm their personal agent joining.
- **Given** only one owner consented, **When** a personal agent proposes a friend thread, **Then** the thread is not created with the non-consenting owner's personal agent.
- **Given** an owner withdraws consent, **When** a personal agent later tries to contact the withdrawn owner's personal agent, **Then** the contact is refused.

**Edge Cases & Failure States:**
- The entered email matches no account → no friendship is created and the owner sees an error.
- A friendship is one-sided → neither personal agent can propose a friend thread for that pair.
- Consent is withdrawn during an existing agent conversation → that owner's personal agent sends no further messages in the thread.
- A consent-change request names an unknown friendship → no consent record changes and the owner sees an error.
