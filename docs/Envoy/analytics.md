## Analytics Overview

> This document defines the events the product must emit and the decisions each informs. How events are
> collected and stored is the implementer's decision.

Tracking thread outcomes and owner overrides decides whether personal agent autonomy and policy defaults stay
as set or tighten toward the overview targets. Tracking weekly agent-to-agent contact and activation cohorts
decides whether invited-group launch expands and whether first-thread guidance changes. Tracking confirmed
disclosure failures against agent-message volume decides whether a release proceeds when the count is not zero.

## Event Taxonomy

Event names follow `object_action` in snake_case, in past tense for a completed fact.

**Common properties on every event:** `event_id`, `occurred_at` (UTC, ISO-8601), `user_id`
(pseudonymous), `anonymous_id`, `session_id`, `platform`, `app_version`, `locale`.

| ID | Event | Trigger | Key properties | Feature |
|---|---|---|---|---|
| `EVT-001` | `account_created` | Account created and its personal agent provisioned | `accountId` | `FEAT-001` |
| `EVT-002` | `friendship_invited` | Owner invites a mutual friend by exact email and the server resolves that email to an account | `friendshipId` | `FEAT-002` |
| `EVT-003` | `friendship_activated` | The second owner's explicit consent makes the friendship active | `friendshipId` | `FEAT-002` |
| `EVT-004` | `owner_session_started` | Owner starts a new OwnerSession | `ownerSessionId` | `FEAT-003` |
| `EVT-005` | `owner_session_message_sent` | Owner submits a turn in an OwnerSession | `ownerSessionId` | `FEAT-003` |
| `EVT-006` | `friend_thread_proposed` | Personal agent presents a friend-thread proposal to its owner | `friendThreadId`, `ownerSessionId` | `FEAT-003` |
| `EVT-007` | `agent_joining_confirmed` | An owner confirms their own personal agent joining a friend thread, including the initiating owner at proposal confirmation | `friendThreadId`, `personalAgentId` | `FEAT-004` |
| `EVT-008` | `agent_message_sent` | Personal agent sends a message in a friend thread | `friendThreadId`, `threadMessageId`, `personalAgentId` | `FEAT-005` |
| `EVT-009` | `friend_thread_confirmed` | Thread reaches a confirmed plan or an answered request | `friendThreadId` | `FEAT-005` |
| `EVT-010` | `friend_thread_escalated` | Thread becomes needs owner approval or blocked | `friendThreadId` | `FEAT-005` |
| `EVT-011` | `agent_action_overridden` | Owner edits, reverses, or blocks a recorded personal agent action | `actionLogEntryId`, `overrideKind` | `FEAT-009` |
| `EVT-012` | `approval_decided` | Owner records an approval or denial | `approvalRequestId`, `decision` | `FEAT-007` |
| `EVT-013` | `connected_action_completed` | Connected action step finishes with an executed or failed outcome | `connectedActionId`, `status` | `FEAT-008` |
| `EVT-014` | `disclosure_failure_confirmed` | A case is confirmed where a personal agent message did not identify the acting personal agent | `friendThreadId`, `threadMessageId` | `FEAT-005` |
| `EVT-015` | `model_step_completed` | A model step for an owner-session, negotiation, or connected-action feature completes | `featureId`, `modelUsageRecordId`, `correlation_id`, `latency_ms` | `FEAT-003`, `FEAT-005`, `FEAT-008` |

- No personal data in properties. Reference `user_id`, never an email, name, or free text. Message bodies,
  thread purposes, memory text, and report descriptions never appear in an event.
- Do not track a value that already lives on an entity. Join it at reporting time.
- When an event's meaning shifts, add a property or a new event; never redefine an existing one.
- `overrideKind` is `edited` when the owner changes the action outcome in the thread, `reversed` when the
  owner undoes the logged action, and `blocked` when the owner blocks the action or the contact.

## Funnels & Conversion

| Funnel | Steps (event IDs) | Success event | Flow |
|---|---|---|---|
| Invitation to mutual consent | `EVT-002` -> `EVT-003` | `EVT-003` | [user-flow](user-flow.md) Flow 1 |
| Proposal to joining | `EVT-006` -> `EVT-007` | `EVT-007` | [user-flow](user-flow.md) Flow 2, Flow 3 |
| Negotiation to confirmed | `EVT-008` -> `EVT-009` | `EVT-009` | [user-flow](user-flow.md) Flow 3 |
| Approval to connected action | `EVT-012` -> `EVT-013` | `EVT-013` with status executed | [user-flow](user-flow.md) Flow 4 |

Conversion and drop-off are counted with these windows:

- Invitation: a friendship converts when `EVT-003` occurs within 28 days of `EVT-002`. Counted once per friendship.
- Proposal to joining: counted once per participant, including the initiating owner. A participant converts
  when `EVT-007` occurs within 7 days of `EVT-006`.
- Negotiation: a thread converts when `EVT-009` occurs within 28 days of the first `EVT-008` in that thread.
  A thread that emits `EVT-010`, or no `EVT-009` in the window, is drop-off.
- Approval: a request converts when `EVT-013` with status executed occurs within 7 days of an `EVT-012` with
  decision approved for the same approval request.

## Error & Performance Monitoring

| Signal | Source | Captured fields | Purpose |
|---|---|---|---|
| Unhandled client error | Mobile App | `release`, `route`, `stack`, `correlation_id` | Catch regressions by release |
| Crash | Mobile App | `release`, `device_class`, `os_version` | Stability per device tier |
| Server 5xx | Core Service | `endpoint`, `status`, `latency_ms`, `correlation_id` | Attribute failures to a component |
| Client performance | Mobile App | `screen`, `tti_ms`, `fps` | Watch the budgets in [nfr](nfr.md) |

Every request between the Mobile App and the Core Service carries a `correlation_id` that ties a client error
to the matching service record that produced it.

Model-backed steps emit `EVT-015` carrying `correlation_id`, `featureId`, and `latency_ms`. Token counts,
model version, and cost are joined from ModelUsageRecord, recorded under NFR-020, NFR-021, and NFR-022. Owner
corrections, overrides, and safety reports link back through record IDs and `correlation_id`. Feedback and
usage events never carry message or output text.

## Business Reporting

An owner is active in a period when that owner emits at least one owner-initiated event in the period:
`EVT-002`, `EVT-005`, `EVT-007`, `EVT-011`, or `EVT-012`. Weeks and days are UTC. A thread enters the
coordination cohort when its second personal agent joining is confirmed.

| Report or dashboard | Audience | Metrics and KPI mapping | Refresh |
|---|---|---|---|
| Agent-resolved coordination | Product Owner | Agent-resolved coordination rate (maps to [overview](overview.md) Agent-resolved coordination rate; target 40% six months after public launch). A cohort thread counts in the numerator when it emits `EVT-009` within 28 days of cohort entry and no `EVT-011` for an action in that thread precedes the confirmation. The denominator is cohort threads. Reported by cohort month. | Monthly |
| Weekly friend-pair contact | Product Owner | Weekly friend pairs in contact (maps to [overview](overview.md) Weekly friend pairs in contact; target 25% six months after public launch). The denominator is weekly active owners. The numerator is weekly active owners with at least one friend thread in that week where both their personal agent and a friend's personal agent sent `EVT-008`. | Weekly |
| Owner override | Product Owner | Owner override rate (maps to [overview](overview.md) Owner override rate; target below 5% six months after public launch). The denominator is personal agent actions recorded in the period. The numerator is distinct denominator actions referenced by `EVT-011` in the period. Approval denials recorded before execution are not counted. | Weekly |
| Activation cohort retention | Product Owner | Four-week retention (maps to [overview](overview.md) Four-week retention; target 35% six months after public launch). Activation is `EVT-001`. An owner is retained when active on days 21 to 27 after the activation day, with the activation day as day 0. A cohort is reported when day 27 is reached. | Weekly |
| Disclosure failures | Trust and Safety Handler | Disclosure failures (maps to [overview](overview.md) Disclosure failures; target 0 per 10,000 messages, continuous). The numerator is `EVT-014` confirmations in the period. The denominator is `EVT-008` events in the period. Every agent message is checked for acting-agent identification when sent, and confirmed owner reports add to the numerator. Rate is numerator divided by denominator, multiplied by 10,000. | Continuous |

Every Success Metric in [overview](overview.md) is measurable through at least one report here. A metric with
no owner and no viewer is not worth tracking.

## Analytics Data Governance

- **Content exclusion:** Event properties carry record IDs and categorical states only. No message content
  enters any analytics payload, consistent with the purpose limitation and transparency duties in NFR-023
  and NFR-024.
- **Consent gating:** No event is emitted before account creation ties activity to a pseudonymous `user_id`.
  Events never carry an identified person.
- **Retention:** Raw events are kept 12 months, then aggregated or deleted. Aggregated cohort counts needed
  for the overview metrics carry no owner-level rows. Deleted events are purged from backups within 30 days.
- **Deletion propagation:** A verified access or deletion request under NFR-023 or NFR-024 removes or
  anonymizes the owner's events in every analytics store, not only the primary database.
- **Sampling:** No sampling is applied to metric events. Disclosure identification is checked on every agent
  message, so disclosure counts are complete rather than sampled, consistent with NFR-025.
- **Access:** Raw events are queryable only by the audiences named in Business Reporting, for the decisions
  stated in this document. No owner can query another owner's events.

## Measurement & Verification

| Check | Method | When |
|---|---|---|
| Event schema conformance | Validation of emitted events against this taxonomy before release | Every release |
| No personal data in payloads | Scan of event properties against the content exclusion in Analytics Data Governance | Every release |
| Funnel integrity | Reconcile funnel counts against source entities: Friendship, FriendThread, ThreadParticipant, ApprovalRequest, ConnectedAction, and ActionLogEntry | Weekly |
| Disclosure count | Reconcile `EVT-014` against the agent-header disclosure audit in NFR-025 | Every release |
| Consent gating | Confirm no owner-tied event exists before account creation or after deletion propagation | Pre-launch |
