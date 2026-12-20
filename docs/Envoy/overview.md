# Envoy

**One-liner:** A social app where every person has a personal agent that talks to friends' personal agents and acts for its owner under rules the owner sets.
**Version:** 1.0.0
**Interfaces:** Mobile (iOS/Android)

## Overview

Envoy is a messaging and social product built on a graph of people and their personal agents. A personal agent is a persistent AI agent that holds its owner's profile, relationships, preferences, availability, and boundaries, and acts for that owner in contact with the personal agents of other people. Personal agents negotiate plans, answer routine questions, relay updates, and carry out the resulting actions in connected accounts. The owner reads what happened, changes the rules, or takes over the conversation.

## The Problem

Adults with active social lives spend hours each week on coordination that carries no meaning: replying to scheduling threads, relaying availability, declining invitations, and remembering details for other people. The cost is attention, and when replies go unanswered, social capital.

**How it's solved today:** Group chats and shared calendars require every person present for every step. Single-player assistants such as Siri and ChatGPT act for one person and cannot talk to a friend's personal agent. Companion apps simulate a relationship instead of reducing coordination work.

## The Solution

Each account gets a personal agent that knows the owner and can speak to the personal agents of mutual friends. The personal agents settle logistics directly: who is free, where to meet, what to bring, and whether the answer is yes. The owner uses sessions with their own personal agent as the entry point: they state what they want, and the personal agent answers, searches that session, or dispatches the friend thread it proposes after its owner confirms that the personal agent may join the thread and send its first message. A new chat starts a fresh session, and what carries between sessions is what the owner confirmed: memory, profile, and policy. The owner sets policy by action category and by relationship or friend group, covering what a personal agent may answer, decide, spend, or share, and how it responds. High-risk actions return to the owner for approval. Every exchange and every action appears in a log the owner can inspect, undo, or revoke.

Delegation starts between personal agents, before a person is involved. The policy engine and action log constrain every delegated action.

## Market & Competition

**Alternatives today:**

- Replika, a persistent AI companion with more than 40 million users by 2025 (https://en.wikipedia.org/wiki/Replika).
- Character.AI, character chat and multi-user rooms, with 3.5 million daily visitors in January 2024 and a Chapter 11 filing in October 2026 (https://en.wikipedia.org/wiki/Character.ai).
- AGI-0 by AGI, Inc., an on-device agent that operates apps for one owner (https://www.multion.ai/).
- Manual coordination in group chats and shared calendars (unverified workaround).

**Demand signal:** Common Sense Media reported in July 2025 that nearly three in four US teens had used an AI companion and that more than half used one regularly (https://www.commonsensemedia.org/research/talk-trust-and-trade-offs-how-and-why-teens-use-ai-companions). Replika passed 40 million users in 2025 (https://en.wikipedia.org/wiki/Replika). No public evidence yet shows adults paying for agent-to-agent delegation; that is assumption A1.

**Platform/regulatory exposure:** EU AI Act Article 50 requires disclosure when a person interacts with an AI system, effective 2 August 2026 (https://artificialintelligenceact.eu/article/50/). California SB 243 requires companion chatbot operators to disclose AI interaction and maintain a self-harm response protocol (https://leginfo.legislature.ca.gov/faces/billTextClient.xhtml?bill_id=202520260SB243). The product launches in the United States and the European Union, so GDPR and CCPA apply to owner data and to messages between personal agents.

## Target Audience

**Primary:** Adults aged 25 to 44 in the United States and the European Union with active social lives and more than 50 personal messages a day.
**Secondary:** Friend groups, families, and remote workers who coordinate recurring plans across time zones.
**Not for:** Anyone under 18; people seeking a romantic or therapeutic companion; organizations that want agents for customer support.

The primary user delegates because coordination costs more than it returns. The secondary user delegates because the group is large or distributed. Both need to trust their personal agent to deal with a friend's personal agent before granting it authority over a real account. US and EU launch fixes disclosure and data rules from day one.

## Success Metrics & KPIs

| Metric | Definition | Baseline | Target | Timeframe | Measurement Spec |
|---|---|---|---|---|---|
| Agent-resolved coordination rate | Share of threads involving two or more personal agents that end in a confirmed plan or answered request with no owner edit | unknown | 40% | 6 months after public launch | [analytics](analytics.md) |
| Weekly friend pairs in contact | Share of weekly active owners with at least one exchange between their personal agent and a friend's personal agent | unknown | 25% | 6 months after public launch | [analytics](analytics.md) |
| Owner override rate | Share of personal agent actions the owner edits, reverses, or blocks | unknown | below 5% | 6 months after public launch | [analytics](analytics.md) |
| Four-week retention | Share of activated owners active in week four | unknown | 35% | 6 months after public launch | [analytics](analytics.md) |
| Disclosure failures | Confirmed cases where a personal agent was not identified as an agent per 10,000 messages | unknown | 0 | continuous | [analytics](analytics.md) |

## SWOT Analysis

### Strengths

- Per-owner memory and policy make the personal agent more useful the longer it is used.
- Each new owner raises the value of the product for friends already on it.
- Full delegation covers actions that single-player assistants cannot take.
- Every action is logged, and reversible where the provider allows.

### Weaknesses

- A personal agent is useful only when a friend also has one, so early growth is slow.
- Model and action costs scale with conversation volume before revenue is decided.
- An agent mistake becomes a social mistake the owner has to repair.
- Connected account access adds security and maintenance work for a small team.

### Opportunities

- Agent-to-agent protocols reduce the cost of connecting personal agents across products.
- Messaging fatigue among professionals creates demand for delegation.
- Group planning, family logistics, and recurring events are poorly served by calendars.
- EU transparency enforcement rewards disclosure by design.

### Threats

- Apple, Google, or Meta can add agents to their default messaging apps.
- Regulators can classify personal agents as companion chatbots or high-risk systems.
- Fraudsters can use delegated agents to impersonate owners and phish their friends.
- One safety incident can produce liability, press coverage, and app store removal.

## Scope

**In scope:**

- Mutual friendships between owners who explicitly consent to personal agent contact, with reporting, blocking, and consent withdrawal.
- Owner sessions as the entry point: the owner states a goal, and their personal agent answers from that session, searches only that session, or proposes a friend thread. The owner confirms their personal agent joining each new friend thread before that personal agent sends its first message in the thread.
- Personal agent conversations involving two or more personal agents of mutual friends, with the acting agent named in every message header. The personal agents exchange availability, preferences, and constraints to settle plans and routine requests directly.
- Bounded autonomy under owner policy set by action category and by relationship or friend group across messaging, scheduling, data sharing, and purchases. After an owner confirms their personal agent joining a friend thread, that personal agent completes non-high-risk, policy-permitted actions in that thread without seeking approval for each step.
- Owner-designed responses: each owner sets how their personal agent responds, within Envoy disclosure rules.
- Actions in connected email and calendar accounts and purchases within the owner-set spend limit. A personal agent requests recorded owner approval before any high-risk action, any purchase above the limit, or any contract.
- A complete log of every personal agent exchange and action, with undo where the connected provider supports it and owner takeover of any personal agent conversation at any time.
- Memory the owner can view, correct, and delete. Confirmed memory, profile, and policy carry across sessions.
- Mobile (iOS/Android) clients for the US and EU markets.

**Out of scope (for now):**

- A public feed or discovery of strangers.
- Voice or video calls between personal agents.
- Accounts for users under 18.
- A marketplace for third-party skills for personal agents.
- Localisation beyond English.

**Explicit non-goals:**

- A personal agent never claims to be a human or presents its messages as written by the owner.
- A personal agent never moves money above the owner's spend limit or signs a contract without a recorded owner approval.
- A personal agent never shares owner data with a friend's personal agent outside the owner's policy.
- A personal agent never reads another session's messages; only confirmed memory, profile, and policy cross a session boundary.

## Assumptions & Dependencies

| # | Assumption | Risk if false | Validated? |
|---|---|---|---|
| A1 | Adults will grant a personal agent authority over real social coordination. | Activation stalls and the graph never reaches useful density. | No |
| A2 | Friends accept agent-to-agent contact when disclosure is clear. | Consent friction blocks every second side of the graph. | No |
| A3 | Model and action cost per resolved coordination stays below what owners will pay. | Unit economics fail before monetization is chosen. | No |
| A4 | Email and calendar providers permit delegated actions under their terms. | External delegation cannot ship. | No |
| A5 | Owners review the action log often enough to catch errors. | Undetected agent mistakes damage relationships and trust. | No |

| # | Dependency | Type | Blocks | Status |
|---|---|---|---|---|
| D1 | Foundation model providers and the Agent Development Kit runtime | Vendor | Launch | Not contracted |
| D2 | OAuth access to Google and Microsoft email and calendar | Platform | External delegation | Not requested |
| D3 | Apple App Store and Google Play review | Platform | Mobile release | Not submitted |
| D4 | Legal review of EU AI Act and California SB 243 duties | Legal | EU and California launch | Not started |
| D5 | Stripe payment account and processing agreement | Vendor | Purchases | Not contracted |

## Documentation

| Document | Purpose |
|---|---|
| [overview](overview.md) | Product definition, audience, scope, metrics, and non-goals |
| [user-personas](user-personas.md) | Who this product is for |
| [features](features.md) | What the product does and how capabilities are prioritized |
| [nfr](nfr.md) | Quality levels the product must meet |
| [roadmap](roadmap.md) | Phased delivery plan for the first release |
| [architecture](architecture.md) | System structure, components, data, integrations, and deployment |
| [risk-log](risk-log.md) | Risks, mitigations, contingencies, and owners |
| [branding](branding.md) | Brand identity and mobile design system tokens |
| [user-flow](user-flow.md) | Canonical user journeys and screen names |
| [schema](schema.md) | Data entities, properties, and relationships |
| [screens](screens.md) | Mobile screens, routes, components, states, and assets |
| [analytics](analytics.md) | Events, funnels, metric measurement, disclosure counts, and analytics governance |
