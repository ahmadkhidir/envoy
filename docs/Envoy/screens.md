## Screens Overview

> This document specifies the product's screens as requirements, not as a build. A screen is a
> navigation destination with one route: it states the components that must be present and the states
> those components must handle. The implementer owns composition, hierarchy, spacing, type, and colour,
> derived from `branding.md`'s Design Character and the screen's `Visual Focus`.

## Screen Inventory

| # | Screen Name | File | Route | Interfaces | Related Features |
|---|---|---|---|---|---|
| 1 | Sign In | [01-sign-in](screens/01-sign-in.md) | `/sign-in` | Mobile (iOS/Android) | `FEAT-001` |
| 2 | Owner Sessions | [02-owner-sessions](screens/02-owner-sessions.md) | `/sessions` | Mobile (iOS/Android) | `FEAT-003` |
| 3 | Owner Session | [03-owner-session](screens/03-owner-session.md) | `/sessions/:id` | Mobile (iOS/Android) | `FEAT-003`, `FEAT-004` |
| 4 | Friend Connections | [04-friend-connections](screens/04-friend-connections.md) | `/friends` | Mobile (iOS/Android) | `FEAT-002`, `FEAT-011` |
| 5 | Friend Thread | [05-friend-thread](screens/05-friend-thread.md) | `/threads/:id` | Mobile (iOS/Android) | `FEAT-004`, `FEAT-005`, `FEAT-011` |
| 6 | Agent Controls | [06-agent-controls](screens/06-agent-controls.md) | `/agent-controls` | Mobile (iOS/Android) | `FEAT-006` |
| 7 | Memory | [07-memory](screens/07-memory.md) | `/memory` | Mobile (iOS/Android) | `FEAT-010` |
| 8 | Approvals | [08-approvals](screens/08-approvals.md) | `/approvals` | Mobile (iOS/Android) | `FEAT-007`, `FEAT-008` |
| 9 | Action Log | [09-action-log](screens/09-action-log.md) | `/action-log` | Mobile (iOS/Android) | `FEAT-008`, `FEAT-009` |

## Navigation Map

```mermaid
flowchart TD
    S01[Sign In] --> S02[Owner Sessions]
    S01 --> S06[Agent Controls]
    S02 --> S03[Owner Session]
    S02 --> S04[Friend Connections]
    S02 --> S08[Approvals]
    S02 --> S09[Action Log]
    S02 --> S06
    S02 --> S07[Memory]
    S03 --> S04
    S03 --> S05[Friend Thread]
    S03 --> S06
    S04 --> S05[Friend Thread]
    S04 --> S06
    S05 --> S08
    S05 --> S04
    S05 --> S09
    S06 --> S07
    S06 --> S04
    S07 --> S03
    S08 --> S09
    S08 --> S05
    S09 --> S07
    S09 --> S05
```

## Shared Assets

| Asset | Purpose | Block |
|---|---|---|
| Agent activity motion | Show owners in an Owner Session or Friend Thread that a personal agent is working, and point to the message area carrying its next message. | [Motion Direction](branding.md#motion-direction) |

## Component Library

### Join confirmation (Bottom sheet)

| Component | Type | Purpose | Available On | Priority | Data Source |
|---|---|---|---|---|---|
| Confirmation heading | Display | Names the joining decision in this sheet | All | — | Static |
| Thread purpose | Display | Shows the FriendThread purpose each owner is confirming | All | — | Slot.purpose |
| Participants | Display | Summarizes the personal agents invited to this thread | All | — | Slot.participants |
| Confirm joining | Action | Confirms only the acting owner's own personal agent joining | All | Primary | Static |
| Cancel joining | Action | Closes without the acting owner's personal agent joining | All | Secondary | Static |
