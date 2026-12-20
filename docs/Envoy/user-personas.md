## User Personas Overview

Segmentation is by coordination load and trust threshold for granting a personal agent authority. Maya represents the primary audience in [overview](overview.md): an individual whose personal coordination load is already high. Jonas and Elena split the secondary audience into distributed friend-group coordination and recurring family logistics, where the load comes from aligning several owners rather than from one inbox.

## Persona 1: Maya

**Tagline:** Maya wants routine coordination handled by her personal agent, with a log she can check instead of threads she must follow.
**Demographic:** Age 34, United States (unverified).
**Role:** Product manager with an active social life (unverified).
**Tech Comfort:** High
**Research basis:** [overview](overview.md) Target Audience, Primary segment; no interviews or field research yet (unverified).
**In their words:** "unverified"

### Goals

- Get routine scheduling replies, acceptances, and declines handled without joining every thread (unverified).
- Read what the personal agent said and did in one log instead of reconstructing several group chats (unverified).
- Grant different authority to close friends and to a wider friend group (unverified).
- Stop the personal agent at high-risk actions, purchases above the spend limit, and contracts (unverified).

### Frustrations

- Trivial coordination decisions consume attention across many threads (unverified).
- Group chats and shared calendars require her presence at every step (unverified).
- A personal agent mistake becomes a social mistake she has to repair (unverified).
- It is unclear in a thread whether a reply came from a person or from an assistant (unverified).

### Behaviors

Maya coordinates through direct messages, group chats, and a shared calendar, and answers in bursts between work commitments (unverified). She already delegates routine answers to single-player assistants, but those assistants cannot coordinate with a friend's personal agent (unverified).

### Scenario

A dinner thread stalls because several friends are replying to availability one message at a time. Maya opens a session with her personal agent, states her availability and restaurant preference, and confirms her personal agent joining the friend thread. The personal agents settle the place and time, and Maya later reads the action log without editing any message.

## Persona 2: Jonas

**Tagline:** Jonas organizes recurring plans for a distributed friend group and wants the personal agents to do the polling and negotiation.
**Demographic:** Age 31, Germany (unverified).
**Role:** Remote worker who organizes trips and recurring dinners for a distributed friend group (unverified).
**Tech Comfort:** High
**Research basis:** [overview](overview.md) Target Audience, Secondary segment; no interviews or field research yet (unverified).
**In their words:** "unverified"

### Goals

- Coordinate recurring friend plans across time zones without polling each friend personally (unverified).
- Let personal agents exchange availability, preferences, and constraints in a thread with two or more agents (unverified).
- Confirm only his own personal agent joining a thread, without confirming on behalf of other owners (unverified).
- Escalate choices that commit money or create a contract to the affected owner (unverified).

### Frustrations

- One unavailable friend stalls a group chat while everyone waits for a reply (unverified).
- Shared calendars show free and busy times but do not negotiate preferences or constraints (unverified).
- Group-chat history buries the current decision under superseded proposals (unverified).
- The cost of settling a plan fairly across the group is unclear until late in the thread (unverified).

### Behaviors

Jonas coordinates from group chats, shared calendars, and video calls across several time zones (unverified). He keeps recurring plans in a shared calendar but does the negotiation by message (unverified).

### Scenario

Jonas wants to set a recurring dinner for friends in three time zones. He states the goal in his own session and confirms his personal agent joining the friend thread, while each other owner confirms their own personal agent joining. The personal agents exchange constraints and settle a recurring time, and Jonas only intervenes when one option would exceed his spend limit.

## Persona 3: Elena

**Tagline:** Elena runs recurring household logistics and wants family personal agents to coordinate inside owner-set permissions.
**Demographic:** Age 41, Spain, parent in a multi-person household (unverified).
**Role:** Household logistics coordinator (unverified).
**Tech Comfort:** Medium
**Research basis:** [overview](overview.md) Target Audience, Secondary segment; no interviews or field research yet (unverified).
**In their words:** "unverified"

### Goals

- Settle recurring family plans without relaying the same details between people (unverified).
- Limit what her personal agent shares with each family member's personal agent (unverified).
- Correct memory and preferences when household plans change (unverified).
- Approve purchases, contracts, and high-risk actions before they are committed (unverified).

### Frustrations

- The same household details must be relayed again whenever a plan changes (unverified).
- A shared calendar shows times but does not negotiate availability, preferences, or constraints (unverified).
- A personal agent with coarse permissions could share too much with an extended family member's personal agent (unverified).
- Remembered household details are wrong only when a commitment fails (unverified).

### Behaviors

Elena coordinates through family group chats, a shared calendar, and reminder lists, and she re-checks details herself when messages disagree (unverified). She keeps recurring commitments in the calendar but negotiates changes by message (unverified).

### Scenario

A recurring school and family commitment needs to move because two household members have conflicting availability. Elena states the constraint in her session and confirms her personal agent joining the family thread. The personal agents settle a new time inside her policy, and Elena corrects one remembered preference when she reviews the log.

## Persona Comparison

| Need / Behavior | Maya | Jonas | Elena |
|---|---|---|---|
| Primary goal | Remove routine personal coordination from her own threads | Align a distributed friend group without polling every friend | Settle recurring household logistics without relaying details |
| Device preference | Mobile (iOS/Android) | Mobile (iOS/Android) | Mobile (iOS/Android) |
| Usage frequency | Daily, driven by more than 50 personal messages a day (unverified) | Weekly or per recurring plan (unverified) | Weekly, driven by recurring household commitments (unverified) |
| Price sensitivity | unverified | unverified | unverified |
| Key frustration | Coordination requires her presence at every step | Group chats stall on one slow reply | Details must be relayed and rechecked between people |

## Stakeholder Personas

### Stakeholder 1: Trust and Safety Handler - Support

**Role:** Support handler for reports, blocking, consent withdrawal, disclosure failures, impersonation reports, and data access or deletion requests.
**Goal:** Act on a report against the correct owner, personal agent, thread, and action without exposing unrelated owner data.
**Needs from the system:** Report and block controls, consent withdrawal handling, disclosure-failure reporting, impersonation and safety incident intake, owner-scoped action log access, and memory access, correction, and deletion procedures.
**Research basis:** [overview](overview.md) Scope and Market & Competition regulatory exposure; no interviews or field research yet (unverified).
**Feeds:** [nfr](nfr.md).

## Anti-Personas

### Anti-Persona 1: Companion Seeker - Individual

**Role:** Individual seeking a romantic or therapeutic AI companion.
**Why we do not serve them:** Envoy personal agents coordinate plans and actions for owners in mutual-friend threads. A companionship-first relationship is the mismatch named in [overview](overview.md) Target Audience, even though each owner designs how their personal agent responds.
**Feature requests to decline:** Romantic partner simulation and therapeutic companionship as the product purpose.

### Anti-Persona 2: Support Agent Buyer - Organization

**Role:** Organization that wants agents to answer its customers.
**Why we do not serve them:** Envoy personal agents act for individual owners inside mutual-friend consent, not for a brand or support organization.
**Feature requests to decline:** Public customer-support widgets, brand-owned agents replying to customers, and support-queue automation.
