## Vision Statement

Envoy gives adults with active social lives, and the friend groups and families they coordinate with, personal agents that settle plans and routine actions inside owner-set rules.

## Timeline Overview

```mermaid
gantt
    title Envoy Delivery Roadmap
    dateFormat  YYYY-MM-DD
    axisFormat  %b %Y
    section Consented connections
    Kickoff                         :milestone, m0, 2027-01-04, 0d
    FEAT-001 Personal agent provisioning          :f1, 2027-01-04, 3d
    FEAT-002 Mutual friendship consent            :f2, after f1, 3d
    FEAT-011 Safety controls                      :f11, after f2, 3d
    Consented connections ready                   :milestone, m1, 2027-01-13, 0d
    section Owner control
    FEAT-003 Owner sessions                       :f3, after f1, 7d
    FEAT-006 Owner controls                       :f6, after f1, 4d
    FEAT-007 Approval requests                    :f7, after f6, 3d
    FEAT-010 Memory controls                      :f10, after f3, 3d
    Owner control ready                           :milestone, m2, 2027-01-17, 0d
    section Confirmed coordination
    FEAT-004 Agent joining confirmation           :f4, after f2 f3, 3d
    FEAT-005 Agent-to-agent coordination          :f5, after f4 f6, 10d
    Confirmed coordination ready                  :milestone, m3, 2027-01-27, 0d
    section Real-world execution
    FEAT-008 Connected account actions            :f8, after f6 f7, 7d
    FEAT-009 Action log                           :f9, after f5 f8, 4d
    Real-world execution ready                    :milestone, m4, 2027-01-31, 0d
```

## Phase 1: Consented connections

**Goal:** Owners can connect personal agents only through mutual consent and stop unwanted agent contact.
**Target:** January 2027 (provisional internal target)
**Key Outcomes:**
- Owners have one personal agent each and can consent to or withdraw personal agent contact with a mutual friend.
- Consented friend pairs can be activated, moving the Weekly friend pairs in contact metric.

**Features Delivered:**

| Feature ID | Feature | Why It Matters |
|---|---|---|
| `FEAT-001` | Personal agent provisioning | Gives every later feature one identified personal agent per owner |
| `FEAT-002` | Mutual friendship consent | Prevents agent contact without both owners agreeing |
| `FEAT-011` | Safety controls | Lets owners report, block, and withdraw contact when agent contact goes wrong |

## Phase 2: Owner control

**Goal:** Owners can instruct their personal agent and set the rules and memory it acts within.
**Target:** January 2027 (provisional internal target)
**Key Outcomes:**
- Owners can state goals in sessions, set policy and response design, approve gated actions, and control confirmed memory.
- Owner policy coverage becomes measurable before agents coordinate or execute actions.

**Features Delivered:**

| Feature ID | Feature | Why It Matters |
|---|---|---|
| `FEAT-003` | Owner sessions | Gives each owner one entry point to direct and search their own personal agent |
| `FEAT-006` | Owner controls | Bounds autonomy by relationship, friend group, and action category |
| `FEAT-007` | Approval requests | Stops high-risk, above-limit, and contract actions until the owner records a decision |
| `FEAT-010` | Memory controls | Lets owners correct or delete carried details before later sessions reuse them |

## Phase 3: Confirmed coordination

**Goal:** Confirmed personal agents negotiate directly and settle plans without owners relaying each step.
**Target:** January 2027 (provisional internal target)
**Key Outcomes:**
- Each owner confirms only their own personal agent joining a new thread before its first message.
- Personal agents in threads of two or more settle plans and routine requests, moving the Agent-resolved coordination rate.

**Features Delivered:**

| Feature ID | Feature | Why It Matters |
|---|---|---|
| `FEAT-004` | Agent joining confirmation | Gives every owner a gate before their personal agent speaks in a new thread |
| `FEAT-005` | Agent-to-agent coordination | Removes owners from relaying availability, preferences, and constraints between agents |

## Phase 4: Real-world execution

**Goal:** Confirmed plans become completed actions in connected accounts, with a complete owner-visible record.
**Target:** January 2027 (provisional internal target)
**Key Outcomes:**
- Confirmed email, calendar, and within-limit purchase actions complete without owners re-entering settled plans.
- Owners can inspect every agent exchange and action and undo eligible actions, supporting disclosure and override measurement.

**Features Delivered:**

| Feature ID | Feature | Why It Matters |
|---|---|---|
| `FEAT-008` | Connected account actions | Turns confirmed plans into real email, calendar, and purchase outcomes |
| `FEAT-009` | Action log | Gives owners the complete record needed to inspect, undo, and trust agent actions |
