## Flow Inventory

All flows are consumer mobile flows.

| # | Flow Name | Persona | Entry Point | Outcome | Related Features |
|---|---|---|---|---|---|
| 1 | Prepare personal agent | Maya | Sign In | Personal agent provisioned, owner controls and memory reviewed, chosen connected accounts linked, and consented friends eligible | `FEAT-001`, `FEAT-002`, `FEAT-006`, `FEAT-008`, `FEAT-010` |
| 2 | Direct personal agent | Maya | Owner Sessions | Friend-thread proposal sent for each invited owner's joining confirmation | `FEAT-003`, `FEAT-004`, `FEAT-010` |
| 3 | Coordinate confirmed friend thread | Jonas | Friend Connections | Plan confirmed, escalated, or taken over by its owner | `FEAT-004`, `FEAT-005`, `FEAT-011` |
| 4 | Approve and inspect connected action | Elena | Approvals | Connected action completed, denied, failed, or undone, with the outcome in the action log | `FEAT-007`, `FEAT-008`, `FEAT-009` |

## Flow 1: Prepare personal agent

**Persona:** Maya
**Entry Point:** Sign In
**Outcome:** Maya has exactly one personal agent, reviewed owner controls and confirmed memory, linked any connected accounts she chose, and at least one consenting mutual friend eligible for agent contact.

### Diagram

```mermaid
flowchart TD
    Start([Screen: Sign In]) --> Auth[API: Authenticate owner]
    Auth --> Provision[API: Provision exactly one personal agent]
    Provision --> Controls[Screen: Agent Controls]
    Controls --> SetControls[Inline: Set policy by category and relationship or group, and response design]
    SetControls --> ConnectAccount[Inline: Connect or disconnect a Google or Microsoft connected account]
    ConnectAccount --> ControlsComplete{Inline: Controls complete and conflict-free?}
    ControlsComplete -- No --> ControlErrors[Inline: Show missing or conflicting controls]
    ControlErrors --> Controls
    ControlsComplete -- Yes --> Memory[Screen: Memory]
    Memory --> ReviewMemory[Inline: Review, correct, or delete confirmed memory]
    ReviewMemory --> Connections[Screen: Friend Connections]
    Connections --> Consent[Inline: Invite a mutual friend by exact email or accept an invitation]
    Consent --> ConsentGiven{Inline: Other owner consents to personal agent contact?}
    ConsentGiven -- No --> Pending[Inline: Show invitation pending or declined]
    Pending --> Connections
    ConsentGiven -- Yes --> GroupChoice{Inline: Create a friend group now?}
    GroupChoice -- Yes --> CreateGroup[Inline: Create friend group and add consenting mutual friends]
    CreateGroup --> Ready([Screen: Owner Sessions])
    GroupChoice -- No --> Ready
```

### Walkthrough

**Happy path:**

1. `Sign In` shows the sign-in controls.
2. User authenticates.
3. System provisions exactly one personal agent for the account under FEAT-001.
4. `Agent Controls` presents policy categories, relationship and friend-group scopes, spend limit, response design, and connected accounts.
5. User sets what the personal agent may answer, decide, spend, and share, and how it responds.
6. User may connect or disconnect a Google or Microsoft account for later FEAT-008 actions.
7. System applies FEAT-006: a missing permission denies the action, and the narrower permission wins a conflict.
8. `Memory` shows confirmed memory or an empty state.
9. User reviews confirmed memory and corrects or deletes any detail under FEAT-010.
10. `Friend Connections` shows mutual-friend invitation, consent, and friend-group states.
11. User invites a mutual friend by entering that person's exact email address, or accepts an invitation from another owner.
12. The server resolves the entered exact email to the account holding that email and records a pending friendship under FEAT-002. Each owner's consent is recorded only when that owner explicitly gives it, and personal agent contact is eligible only when both owners have consented. No directory search exists in the app, and accounts cannot be enumerated there.
13. User creates a friend group from consenting mutual friendships.
14. System saves the friend group and its members for use as Agent Controls policy scope.
15. User sees `Owner Sessions` ready for a first goal.

**Alternate path A: Controls are incomplete or conflicting.** At step 7, `Agent Controls` shows the missing or conflicting controls inline, and the user returns to step 4.

**Alternate path B: The other owner does not consent.** At step 11, `Friend Connections` shows the invitation pending or declined inline, and the user returns to step 10.

**Alternate path C: Maya skips friend-group creation.** At step 13, `Friend Connections` leaves groups unchanged, and the user sees `Owner Sessions` ready at step 15.

**Offline and server error:** Authentication, provisioning, control saves, account connection changes, memory changes, consent changes, and friend-group saves require connectivity. Cached screens remain readable, edits are not saved offline, and server errors show an inline retry without creating a duplicate personal agent or consent record.

### States & Overlays Referenced

| Screen or Overlay | States |
|---|---|
| Sign In | loading, error, offline |
| Agent Controls | loading, error, offline |
| Memory | loading, empty, error, offline |
| Friend Connections | loading, empty, error, offline |

## Flow 2: Direct personal agent

**Persona:** Maya
**Entry Point:** Owner Sessions
**Outcome:** Maya's personal agent answers or searches the current session as needed, saves only remembered details Maya confirms, then sends a friend-thread proposal for each invited owner to confirm their own personal agent joining.

### Diagram

```mermaid
flowchart TD
    Start([Screen: Owner Sessions]) --> NewSession[Inline: Start new Owner Session]
    NewSession --> Session[Screen: Owner Session]
    Session --> AskSearch[Inline: Ask what was said in this session]
    AskSearch --> Search[API: Search current Owner Session only]
    Search --> SearchResult[Inline: Show matching current-session messages only]
    SearchResult --> StateGoal[Inline: State a goal that needs a friend]
    StateGoal --> Submit[API: Submit Owner Session turn]
    Submit --> DetailProposed{API: Personal agent proposes a remembered detail?}
    DetailProposed -- No --> Proposal[Sheet: Join Confirmation]
    DetailProposed -- Yes --> MemoryPrompt[Inline: Confirm, correct, or dismiss remembered detail]
    MemoryPrompt --> MemoryChoice{Inline: Owner confirms remembered detail?}
    MemoryChoice -- Confirm --> SaveMemory[API: Save ConfirmedMemory under FEAT-010]
    SaveMemory --> Proposal
    MemoryChoice -- Dismiss --> Proposal
    Proposal --> SendChoice{Inline: Send proposal invitations or cancel?}
    SendChoice -- Cancel --> DraftKept[Inline: Keep proposal draft in Owner Session]
    DraftKept --> Session
    SendChoice -- Send invitations --> Present[API: Present joining confirmation to each invited owner]
    Present --> End([Screen: Friend Connections])
```

### Walkthrough

**Happy path:**

1. `Owner Sessions` shows existing sessions or an empty state.
2. User starts a new `Owner Session`.
3. User asks what was said earlier in this session.
4. System searches the current session only under FEAT-003 and returns matching messages from that session.
5. User states a goal that needs a friend.
6. System submits the session turn; the personal agent answers from confirmed memory, profile, policy, and response design.
7. System presents a remembered-detail prompt when the personal agent proposes a detail to carry into later sessions.
8. User confirms the remembered detail, after correcting it in the prompt if needed.
9. System saves the confirmed detail as ConfirmedMemory under FEAT-010; unconfirmed detail is not carried.
10. `Join Confirmation` presents the proposed participants and purpose without sending any message.
11. User sends the proposal invitations.
12. System presents joining confirmation separately to each invited owner under FEAT-004; no owner can confirm for another owner.
13. User sees `Friend Connections` with each invitation pending that owner's confirmation.

**Alternate path A: Maya cancels the proposal.** At step 11, `Owner Session` keeps the proposal as a draft inline, and the user returns to step 3.

**Alternate path B: Maya dismisses the remembered detail.** At step 8, `Owner Session` discards the proposed detail without saving it, and the user continues to step 10.

**Alternate path C: No detail is proposed.** At step 7, `Owner Session` shows no remembered-detail prompt, and the user continues directly to step 10.

**Offline and server error:** Session search, goal submission, memory confirmation saves, and sending invitations require connectivity. Cached session text remains readable, unsent text stays a local draft, and server errors show an inline retry without sending the proposal twice.

### States & Overlays Referenced

| Screen or Overlay | States |
|---|---|
| Owner Sessions | loading, empty, error, offline |
| Owner Session | loading, empty, error, offline |
| Join Confirmation | loading, error, offline |

## Flow 3: Coordinate confirmed friend thread

**Persona:** Jonas
**Entry Point:** Friend Connections
**Outcome:** Jonas's personal agent joins only after Jonas confirms it, the confirmed personal agents settle a plan or escalate it, and Jonas can take over, add participants, or use safety controls.

### Diagram

```mermaid
flowchart TD
    Start([Screen: Friend Connections]) --> PendingRow[Inline: Open pending friend thread row]
    PendingRow --> Join[Sheet: Join Confirmation]
    Join --> OwnJoin{Inline: Owner confirms own personal agent joining?}
    OwnJoin -- Decline --> Declined[Inline: Show this personal agent does not join]
    Declined --> EndDeclined([Screen: Friend Connections])
    OwnJoin -- Confirm --> JoinAPI[API: Join personal agents whose owners confirmed]
    JoinAPI --> Thread[Screen: Friend Thread]
    Thread --> AddShortcut[Inline: Tap Add participant or state addition in Owner Session]
    AddShortcut --> AgentProposal[Inline: Personal agent presents add-participant proposal in Owner Session]
    AgentProposal --> AddConfirm{Inline: Owner confirms adding participant?}
    AddConfirm -- Cancel --> Thread
    AddConfirm -- Confirm --> InviteAPI[API: Add participant as invited and notify existing participants]
    InviteAPI --> Thread
    Thread --> SafetyTap[Inline: Tap Report or Block]
    SafetyTap --> SafetySheet[Sheet: Report and Block]
    SafetySheet --> SafetyChoice{Inline: Submit report, block, withdraw consent, or cancel?}
    SafetyChoice -- Cancel --> Thread
    SafetyChoice -- Submit, block, or withdraw --> SafetyAPI[API: Apply safety control under FEAT-011]
    SafetyAPI --> Stopped[Inline: Show personal agent contact stopped]
    Stopped --> EndStopped([Screen: Friend Connections])
    Thread --> Negotiate[API: Exchange permitted availability, preferences, and constraints]
    Negotiate --> Settled{API: Personal agents settle within every owner policy?}
    Settled -- Yes --> Confirmed[Inline: Show confirmed plan with acting personal agents named]
    Confirmed --> EndConfirmed([Screen: Friend Thread])
    Settled -- No --> Escalation[Inline: Show blocking constraint and owner options]
    Escalation --> OwnerChoice{Inline: Approve escalation, take over, or wait?}
    OwnerChoice -- Approve escalation --> Approvals([Screen: Approvals])
    OwnerChoice -- Take over --> Takeover[Inline: Pause personal agent and show owner composition]
    Takeover --> Thread
    OwnerChoice -- Wait --> EndWaiting([Screen: Friend Thread])
```

### Walkthrough

**Happy path:**

1. `Friend Connections` shows Jonas's pending friend thread row with its purpose and participants.
2. User taps Review joining for that pending thread.
3. `Join Confirmation` presents the thread participants and purpose.
4. User confirms only his own personal agent joining.
5. System joins each personal agent whose owner confirmed under FEAT-004; no other owner can confirm for Jonas.
6. `Friend Thread` shows the joined personal agents, the thread purpose, and messages from after Jonas's own joining.
7. User sees the thread with Report and Block and Add participant available.
8. System exchanges only policy-permitted availability, preferences, and constraints under FEAT-005 and FEAT-006.
9. System marks the plan confirmed only when it fits every participating owner's policy, with every message naming its acting personal agent.
10. User sees the confirmed plan in `Friend Thread`.

**Alternate path A: Jonas declines joining.** At step 4, `Friend Connections` shows his personal agent did not join, and no first message is sent by his personal agent.

**Alternate path B: The personal agents cannot settle.** At step 8, `Friend Thread` shows the blocking constraint inline as needs approval or blocked; approving continues to Flow 4 at `Approvals`, and waiting ends in `Friend Thread` still needing approval.

**Alternate path C: Jonas takes over.** At step 9, `Friend Thread` pauses his personal agent and shows owner composition inline; his personal agent sends no further messages until he returns control.

**Alternate path D: Jonas opens safety controls.** At step 7, `Report and Block` lets Jonas cancel back to step 7, or submit a report, block, or withdraw consent; contact then stops under FEAT-011 and the user lands on `Friend Connections`.

**Alternate path E: Jonas adds a participant through his personal agent.** At step 7, Jonas either taps Add participant in `Friend Thread` or states the addition in `Owner Session`. His personal agent presents the add-participant proposal there, with prospective-only access and plan-reopen consequences; Jonas confirms or cancels it, and no invitation is sent before confirmation. On confirmation, the agent adds the consenting mutual friend as invited and notifies existing participants, and the invited owner joins through steps 1 to 5 in `Friend Connections`. The new participant sees only messages after joining, and a confirmed plan reopens to proposed when joining completes.

**Offline and server error:** Joining, negotiation, takeover changes, and safety submissions require connectivity. Cached thread text remains readable, no plan is marked confirmed offline, and server errors show an inline retry without duplicating a joining confirmation or safety submission.

### States & Overlays Referenced

| Screen or Overlay | States |
|---|---|
| Friend Connections | loading, empty, error, offline |
| Join Confirmation | loading, error, offline |
| Friend Thread | loading, empty, error, offline |
| Report and Block | loading, error, offline |

## Flow 4: Approve and inspect connected action

**Persona:** Elena
**Entry Point:** Approvals
**Outcome:** Elena records an approval decision, a permitted connected action completes or fails without unauthorized execution, and the outcome is inspectable and undoable where supported in the action log.

### Diagram

```mermaid
flowchart TD
    Start([Screen: Approvals]) --> OpenRequest[Inline: Open an approval request]
    OpenRequest --> Request[Sheet: Approval Request]
    Request --> Decision{Inline: Owner approves or denies?}
    Decision -- Deny --> DenyAPI[API: Record denial and stop the action]
    DenyAPI --> LogDenied([Screen: Action Log])
    Decision -- Approve --> ApproveAPI[API: Record approval for the exact action]
    ApproveAPI --> Execute[API: Execute permitted connected action under FEAT-008]
    Execute --> Completed{API: Connected action completed?}
    Completed -- No --> Failed[Inline: Show failure reason and retry or manual path]
    Failed --> LogFailed([Screen: Action Log])
    Completed -- Yes --> Log[Screen: Action Log]
    Log --> UndoChoice{Inline: Owner undoes an eligible logged action?}
    UndoChoice -- No --> EndLog([Screen: Action Log])
    UndoChoice -- Yes --> UndoAPI[API: Undo where the connected provider supports undo]
    UndoAPI --> UndoOK{API: Undo succeeds?}
    UndoOK -- Yes --> UndoDone[Inline: Append undo outcome to log]
    UndoDone --> EndUndone([Screen: Action Log])
    UndoOK -- No --> UndoUnavailable[Inline: State undo unavailable or failed]
    UndoUnavailable --> Log
```

### Walkthrough

**Happy path:**

1. `Approvals` shows pending approval requests or an empty state.
2. User opens one request.
3. `Approval Request` presents the exact action, counterparty, and cost or commitment where applicable.
4. User approves the request.
5. System records the approval for that exact action under FEAT-007.
6. System executes the action only when FEAT-006 policy permits it and the recorded approval covers it, under FEAT-008.
7. `Action Log` shows the acting personal agent, where the action happened, what was taken, and the completed result under FEAT-009.
8. User leaves the completed action as is.
9. User sees the completed outcome in `Action Log`.

**Alternate path A: Elena denies the request.** At step 4, `Action Log` records the denial and shows that no action was taken.

**Alternate path B: Execution does not complete.** At step 6, `Action Log` shows the failure reason with a retry or manual path; when no connected account is available, the manual path opens Flow 1 at `Agent Controls` to connect one, and an unknown purchase result is not retried automatically.

**Alternate path C: Elena undoes a logged action.** At step 8, the user chooses undo; `Action Log` appends the undo outcome when the provider supports it, or states inline that undo is unavailable or failed and returns to step 7.

**Offline and server error:** Approval decisions, execution, and undo require connectivity. Cached approval and log entries remain readable, no approval or connected action is submitted offline, and server errors show an inline retry without executing the action twice.

### States & Overlays Referenced

| Screen or Overlay | States |
|---|---|
| Approvals | loading, empty, error, offline |
| Approval Request | loading, error, offline |
| Action Log | loading, empty, error, offline |

## Global Flows

- **Authentication gate.** A deep link while unauthenticated routes to `Sign In`, then back to the requested screen. An expired session routes to `Sign In` and, after re-authentication, returns the owner to the same mobile screen and unsent draft without losing screen state.
- **Error recovery.** A 5xx shows an inline error with retry, a 401 starts re-authentication, and a 403 shows an inline permission message. On a lost connection, cached screens remain readable and unsent owner text stays a local draft; no confirmation, approval, agent message, or connected action executes until reconnected and reconciled.
