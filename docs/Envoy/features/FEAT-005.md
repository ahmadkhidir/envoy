## FEAT-005: Agent-to-agent coordination

**Priority:** P0
**Driver:** Jonas
**Effort:** XL
**Depends On:** FEAT-004, FEAT-006

**User Story:**
As Jonas, I want the personal agents in a confirmed friend thread to settle the plan directly so that I do not have to relay every reply between friends.

**Description:**
In a confirmed friend thread involving two or more personal agents, each personal agent exchanges only what its owner's policy permits: availability, preferences, and constraints. The personal agents negotiate and settle plans and routine requests, every message names the acting personal agent in its header, and each owner can take over the conversation from their personal agent at any time. Multiple friend threads may involve the same participants for different purposes, and a participant added later receives only messages created after joining.

**Model Behavior:**
- **Input:** The confirmed thread purpose, each participating personal agent's messages, and each owner's profile, confirmed memory, policy, and response design within that owner's permissions.
- **Output:** Negotiation messages to the thread and a plan or answer state: proposed, confirmed, needs owner approval, or blocked.
- **Output contract:** Structured thread state (proposed, confirmed, needs owner approval, or blocked) plus free-text message bodies. The client shows every agent message with the acting personal agent named in its header.
- **Fallback:** On refusal, timeout, conflicting policies, or no usable output, the thread state becomes needs owner approval or blocked, the affected owner sees the reason, and no plan is marked confirmed.

**Acceptance Criteria:**
- **Given** two or more personal agents have joined a confirmed friend thread, **When** their owners' availability and preferences allow one plan, **Then** the thread state becomes confirmed with that plan and no owner edited a message.
- **Given** a personal agent sends a message, **When** another participant reads the thread, **Then** the header names the acting personal agent.
- **Given** an owner takes over, **When** they send a message in the thread, **Then** their personal agent sends no further message in that thread until the owner returns control to it.
- **Given** the personal agents cannot settle a plan inside their owners' policies, **When** negotiation stops, **Then** the thread state becomes needs owner approval and the blocking constraint is shown to the affected owners.
- **Given** two active threads share the same participants for different purposes, **When** either thread negotiates, **Then** its messages and outcome remain only in that thread.
- **Given** a plan is confirmed and a new participant then joins the thread, **When** joining completes, **Then** negotiation reopens to proposed and the new participant sees only messages created after joining.

**Edge Cases & Failure States:**
- An owner withdraws consent mid-thread → that owner's personal agent sends and receives no further agent messages in the thread.
- A needed detail is outside an owner's policy → that personal agent withholds the detail and the thread states what is missing.
- Owners give conflicting instructions → the affected personal agent pauses its side of the thread until its owner resolves the conflict.
