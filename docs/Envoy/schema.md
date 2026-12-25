## Schema Overview

The model is a normalized set of flat records in one Relational Store, with provider credential values held outside the schema in the Secrets Store and referenced by scalar only. Action log summaries deliberately snapshot short outcome text so an owner can inspect an outcome after the originating session or thread is deleted. Evaluation cases and results are release artifacts in the same store and are not product entities referenced by screens.

## Entity Relationships

```mermaid
erDiagram
    ACCOUNT ||--|| PERSONALAGENT : "has"
    ACCOUNT ||--o{ FRIENDSHIP : "is account A in"
    ACCOUNT ||--o{ FRIENDSHIP : "is account B in"
    ACCOUNT ||--o{ FRIENDSHIP : "blocks in"
    ACCOUNT ||--o{ FRIENDGROUP : "owns"
    FRIENDGROUP ||--o{ FRIENDGROUPMEMBER : "contains"
    ACCOUNT ||--o{ FRIENDGROUPMEMBER : "is member through"
    ACCOUNT ||--o{ OWNERSESSION : "owns"
    PERSONALAGENT ||--o{ OWNERSESSION : "holds"
    OWNERSESSION ||--o{ SESSIONMESSAGE : "contains"
    ACCOUNT ||--o{ SESSIONMESSAGE : "sends as owner"
    PERSONALAGENT ||--o{ SESSIONMESSAGE : "sends as agent"
    FRIENDTHREAD ||--o{ THREADPARTICIPANT : "includes"
    ACCOUNT ||--o{ THREADPARTICIPANT : "joins through"
    PERSONALAGENT ||--o{ THREADPARTICIPANT : "participates through"
    FRIENDTHREAD ||--o{ THREADMESSAGE : "contains"
    ACCOUNT ||--o{ THREADMESSAGE : "sends as owner"
    PERSONALAGENT ||--o{ THREADMESSAGE : "sends as agent"
    ACCOUNT ||--o{ POLICYRULE : "owns"
    PERSONALAGENT ||--o{ POLICYRULE : "is governed by"
    ACCOUNT ||--o{ POLICYRULE : "is scoped to as friend"
    FRIENDGROUP ||--o{ POLICYRULE : "is scoped to as group"
    PERSONALAGENT ||--|| RESPONSEDESIGN : "has"
    ACCOUNT ||--o{ RESPONSEDESIGN : "owns design for"
    ACCOUNT ||--o{ APPROVALREQUEST : "decides"
    PERSONALAGENT ||--o{ APPROVALREQUEST : "requests through"
    OWNERSESSION ||--o{ APPROVALREQUEST : "originates in"
    FRIENDTHREAD ||--o{ APPROVALREQUEST : "originates in"
    ACCOUNT ||--o{ CONNECTEDACCOUNT : "connects"
    CONNECTEDACCOUNT ||--o{ CONNECTEDACTION : "performs"
    PERSONALAGENT ||--o{ CONNECTEDACTION : "acts through"
    APPROVALREQUEST ||--o{ CONNECTEDACTION : "gates"
    ACCOUNT ||--o{ ACTIONLOGENTRY : "owns"
    PERSONALAGENT ||--o{ ACTIONLOGENTRY : "acts in"
    OWNERSESSION ||--o{ ACTIONLOGENTRY : "subject session"
    FRIENDTHREAD ||--o{ ACTIONLOGENTRY : "subject thread"
    APPROVALREQUEST ||--o{ ACTIONLOGENTRY : "subject approval"
    CONNECTEDACTION ||--o{ ACTIONLOGENTRY : "subject action"
    ACTIONLOGENTRY ||--o{ ACTIONLOGENTRY : "related entry"
    ACCOUNT ||--o{ CONFIRMEDMEMORY : "owns"
    PERSONALAGENT ||--o{ CONFIRMEDMEMORY : "holds"
    OWNERSESSION ||--o{ CONFIRMEDMEMORY : "source session"
    ACCOUNT ||--o{ SAFETYREPORT : "reports as reporter"
    ACCOUNT ||--o{ SAFETYREPORT : "reported as subject"
    PERSONALAGENT ||--o{ SAFETYREPORT : "reported as agent"
    FRIENDTHREAD ||--o{ SAFETYREPORT : "reported thread"
    THREADMESSAGE ||--o{ SAFETYREPORT : "reported message"
    ACCOUNT ||--o{ MODELUSAGERECORD : "incurs"
    PERSONALAGENT ||--o{ MODELUSAGERECORD : "incurs through"
    OWNERSESSION ||--o{ MODELUSAGERECORD : "incurred in session"
    FRIENDTHREAD ||--o{ MODELUSAGERECORD : "incurred in thread"
```

## Entities

### Account

```json
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "$id": "urn:envoy:schema:account",
  "title": "Account",
  "description": "One owner account. Creates exactly one PersonalAgent under FEAT-001.",
  "type": "object",
  "additionalProperties": false,
  "properties": {
    "id": {"type": "string", "description": "Stable identifier."},
    "externalSubjectId": {"type": "string", "description": "Personal data. Stable subject identifier from the account authentication provider."},
    "email": {"type": "string", "format": "email", "description": "Personal data. Owner email address."},
    "displayName": {"type": "string", "maxLength": 100, "description": "Personal data. Owner display name."},
    "status": {"type": "string", "enum": ["active", "deactivated", "deleted"], "description": "Account lifecycle state."},
    "locale": {"type": "string", "maxLength": 20, "description": "Personal data. Owner locale tag such as en-US."},
    "spendLimitMinor": {"type": "integer", "minimum": 0, "description": "Personal data. Owner-set per-purchase limit in minor currency units. Absent means no purchase limit is set."},
    "spendCurrency": {"type": "string", "pattern": "^[A-Z]{3}$", "description": "Personal data. Currency of spendLimitMinor. Present exactly when spendLimitMinor is present."},
    "createdAt": {"type": "string", "format": "date-time", "description": "Creation time (UTC)."},
    "updatedAt": {"type": "string", "format": "date-time", "description": "Last update time (UTC)."}
  },
  "required": ["id", "externalSubjectId", "email", "displayName", "status", "locale", "createdAt", "updatedAt"]
}
```

### PersonalAgent

```json
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "$id": "urn:envoy:schema:personal-agent",
  "title": "PersonalAgent",
  "description": "The one persistent personal agent belonging to an Account. Exactly one record exists per account.",
  "type": "object",
  "additionalProperties": false,
  "properties": {
    "id": {"type": "string", "description": "Stable identifier."},
    "accountId": {"type": "string", "description": "References the Account that owns this personal agent."},
    "status": {"type": "string", "enum": ["active", "paused", "suspended"], "description": "Whether this personal agent may act."},
    "createdAt": {"type": "string", "format": "date-time", "description": "Creation time (UTC)."},
    "updatedAt": {"type": "string", "format": "date-time", "description": "Last update time (UTC)."}
  },
  "required": ["id", "accountId", "status", "createdAt", "updatedAt"]
}
```

### Friendship

```json
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "$id": "urn:envoy:schema:friendship",
  "title": "Friendship",
  "description": "One mutual-friend relationship between two accounts, with per-side personal agent contact consent under FEAT-002.",
  "type": "object",
  "additionalProperties": false,
  "properties": {
    "id": {"type": "string", "description": "Stable identifier."},
    "accountAId": {"type": "string", "description": "Personal data. References one Account in the friendship."},
    "accountBId": {"type": "string", "description": "Personal data. References the other Account in the friendship."},
    "accountAConsentStatus": {"type": "string", "enum": ["pending", "consented", "declined", "withdrawn"], "description": "Consent state granted by account A."},
    "accountBConsentStatus": {"type": "string", "enum": ["pending", "consented", "declined", "withdrawn"], "description": "Consent state granted by account B."},
    "blockedByAccountId": {"type": "string", "description": "Personal data. References the Account that blocked this friendship. Absent when not blocked."},
    "status": {"type": "string", "enum": ["pending", "active", "blocked", "withdrawn"], "description": "Derived friendship eligibility state."},
    "createdAt": {"type": "string", "format": "date-time", "description": "Creation time (UTC)."},
    "updatedAt": {"type": "string", "format": "date-time", "description": "Last update time (UTC)."}
  },
  "required": ["id", "accountAId", "accountBId", "accountAConsentStatus", "accountBConsentStatus", "status", "createdAt", "updatedAt"]
}
```

### FriendGroup

```json
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "$id": "urn:envoy:schema:friend-group",
  "title": "FriendGroup",
  "description": "One owner-defined group of friend accounts used to scope PolicyRule records.",
  "type": "object",
  "additionalProperties": false,
  "properties": {
    "id": {"type": "string", "description": "Stable identifier."},
    "ownerAccountId": {"type": "string", "description": "Personal data. References the Account that owns this group."},
    "name": {"type": "string", "maxLength": 50, "description": "Personal data. Owner-visible group name."},
    "createdAt": {"type": "string", "format": "date-time", "description": "Creation time (UTC)."},
    "updatedAt": {"type": "string", "format": "date-time", "description": "Last update time (UTC)."}
  },
  "required": ["id", "ownerAccountId", "name", "createdAt", "updatedAt"]
}
```

### FriendGroupMember

```json
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "$id": "urn:envoy:schema:friend-group-member",
  "title": "FriendGroupMember",
  "description": "One membership of an account in one FriendGroup.",
  "type": "object",
  "additionalProperties": false,
  "properties": {
    "id": {"type": "string", "description": "Stable identifier."},
    "friendGroupId": {"type": "string", "description": "References the FriendGroup."},
    "memberAccountId": {"type": "string", "description": "Personal data. References the member Account."},
    "createdAt": {"type": "string", "format": "date-time", "description": "Creation time (UTC)."}
  },
  "required": ["id", "friendGroupId", "memberAccountId", "createdAt"]
}
```

### OwnerSession

```json
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "$id": "urn:envoy:schema:owner-session",
  "title": "OwnerSession",
  "description": "One fresh session between an owner and that owner's personal agent under FEAT-003.",
  "type": "object",
  "additionalProperties": false,
  "properties": {
    "id": {"type": "string", "description": "Stable identifier."},
    "accountId": {"type": "string", "description": "Personal data. References the owner Account."},
    "personalAgentId": {"type": "string", "description": "References the owner's PersonalAgent."},
    "status": {"type": "string", "enum": ["active", "closed"], "description": "Session lifecycle state."},
    "createdAt": {"type": "string", "format": "date-time", "description": "Creation time (UTC)."},
    "updatedAt": {"type": "string", "format": "date-time", "description": "Last activity time (UTC)."}
  },
  "required": ["id", "accountId", "personalAgentId", "status", "createdAt", "updatedAt"]
}
```

### SessionMessage

```json
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "$id": "urn:envoy:schema:session-message",
  "title": "SessionMessage",
  "description": "One message inside one OwnerSession. Searchable only within that session.",
  "type": "object",
  "additionalProperties": false,
  "properties": {
    "id": {"type": "string", "description": "Stable identifier."},
    "ownerSessionId": {"type": "string", "description": "References the OwnerSession."},
    "senderKind": {"type": "string", "enum": ["owner", "personalAgent"], "description": "Whether the owner or the personal agent sent this message."},
    "senderAccountId": {"type": "string", "description": "Personal data. References the session owner Account."},
    "senderPersonalAgentId": {"type": "string", "description": "References the sending PersonalAgent. Present exactly when senderKind is personalAgent."},
    "body": {"type": "string", "maxLength": 10000, "description": "Personal data. Message text."},
    "createdAt": {"type": "string", "format": "date-time", "description": "Creation time (UTC)."}
  },
  "required": ["id", "ownerSessionId", "senderKind", "senderAccountId", "body", "createdAt"]
}
```

### FriendThread

```json
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "$id": "urn:envoy:schema:friend-thread",
  "title": "FriendThread",
  "description": "One purpose-bound conversation context shared by two or more personal agents whose owners confirmed joining. Multiple FriendThread records may share the same participants, and participants may be added while the thread is active.",
  "type": "object",
  "additionalProperties": false,
  "properties": {
    "id": {"type": "string", "description": "Stable identifier."},
    "purpose": {"type": "string", "maxLength": 500, "description": "Personal data. Purpose shown to each owner at joining confirmation."},
    "status": {"type": "string", "enum": ["pending", "active", "closed"], "description": "Thread lifecycle state."},
    "negotiationStatus": {"type": "string", "enum": ["proposed", "confirmed", "needsApproval", "blocked"], "description": "Current negotiation outcome state under FEAT-005."},
    "createdAt": {"type": "string", "format": "date-time", "description": "Creation time (UTC)."},
    "updatedAt": {"type": "string", "format": "date-time", "description": "Last update time (UTC)."}
  },
  "required": ["id", "purpose", "status", "negotiationStatus", "createdAt", "updatedAt"]
}
```

### ThreadParticipant

```json
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "$id": "urn:envoy:schema:thread-participant",
  "title": "ThreadParticipant",
  "description": "One personal agent's membership in one FriendThread, including that owner's joining decision. A participant added after the thread starts receives only messages created after confirmedAt.",
  "type": "object",
  "additionalProperties": false,
  "properties": {
    "id": {"type": "string", "description": "Stable identifier."},
    "friendThreadId": {"type": "string", "description": "References the FriendThread."},
    "accountId": {"type": "string", "description": "Personal data. References the participating owner Account."},
    "personalAgentId": {"type": "string", "description": "References the participating PersonalAgent."},
    "joiningStatus": {"type": "string", "enum": ["invited", "confirmed", "declined", "left", "blocked"], "description": "Joining and participation state under FEAT-004."},
    "controlMode": {"type": "string", "enum": ["agentActive", "ownerTakeover"], "description": "Whether this participant's personal agent or its owner currently sends in the thread under FEAT-005 takeover."},
    "confirmedAt": {"type": "string", "format": "date-time", "description": "Personal data. Time the owner confirmed joining. Present exactly when joiningStatus is confirmed or was confirmed before leaving."},
    "createdAt": {"type": "string", "format": "date-time", "description": "Creation time (UTC)."},
    "updatedAt": {"type": "string", "format": "date-time", "description": "Last update time (UTC)."}
  },
  "required": ["id", "friendThreadId", "accountId", "personalAgentId", "joiningStatus", "controlMode", "createdAt", "updatedAt"]
}
```

### ThreadMessage

```json
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "$id": "urn:envoy:schema:thread-message",
  "title": "ThreadMessage",
  "description": "One message in a FriendThread, sent by a participating personal agent or by its owner during takeover.",
  "type": "object",
  "additionalProperties": false,
  "properties": {
    "id": {"type": "string", "description": "Stable identifier."},
    "friendThreadId": {"type": "string", "description": "References the FriendThread."},
    "senderKind": {"type": "string", "enum": ["personalAgent", "owner"], "description": "Whether a personal agent or the taking-over owner sent this message."},
    "senderAccountId": {"type": "string", "description": "Personal data. References the sending owner Account."},
    "senderPersonalAgentId": {"type": "string", "description": "References the sending PersonalAgent. Present exactly when senderKind is personalAgent."},
    "body": {"type": "string", "maxLength": 10000, "description": "Personal data. Message text."},
    "createdAt": {"type": "string", "format": "date-time", "description": "Creation time (UTC)."}
  },
  "required": ["id", "friendThreadId", "senderKind", "senderAccountId", "body", "createdAt"]
}
```

### PolicyRule

```json
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "$id": "urn:envoy:schema:policy-rule",
  "title": "PolicyRule",
  "description": "One owner permission rule governing an action category for one specific friend, one FriendGroup, or all friends.",
  "type": "object",
  "additionalProperties": false,
  "properties": {
    "id": {"type": "string", "description": "Stable identifier."},
    "accountId": {"type": "string", "description": "Personal data. References the owner Account whose policy this is."},
    "personalAgentId": {"type": "string", "description": "References the governed PersonalAgent."},
    "actionCategory": {"type": "string", "enum": ["messaging", "scheduling", "dataSharing", "purchases"], "description": "Action category this rule governs."},
    "scopeType": {"type": "string", "enum": ["friend", "friendGroup", "allFriends"], "description": "How the rule's scope is identified."},
    "scopeAccountId": {"type": "string", "description": "Personal data. References the specific friend Account. Present exactly when scopeType is friend."},
    "scopeFriendGroupId": {"type": "string", "description": "References the scoped FriendGroup. Present exactly when scopeType is friendGroup."},
    "effect": {"type": "string", "enum": ["allow", "deny", "approvalRequired"], "description": "Permission decision for matching actions. The narrower scope wins conflicts."},
    "createdAt": {"type": "string", "format": "date-time", "description": "Creation time (UTC)."},
    "updatedAt": {"type": "string", "format": "date-time", "description": "Last update time (UTC)."}
  },
  "required": ["id", "accountId", "personalAgentId", "actionCategory", "scopeType", "effect", "createdAt", "updatedAt"]
}
```

### ResponseDesign

```json
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "$id": "urn:envoy:schema:response-design",
  "title": "ResponseDesign",
  "description": "The one owner-designed response instruction set for a PersonalAgent. Exactly one record exists per personal agent.",
  "type": "object",
  "additionalProperties": false,
  "properties": {
    "id": {"type": "string", "description": "Stable identifier."},
    "accountId": {"type": "string", "description": "Personal data. References the owner Account."},
    "personalAgentId": {"type": "string", "description": "References the PersonalAgent."},
    "instructionText": {"type": "string", "maxLength": 2000, "description": "Personal data. How the owner wants the personal agent to respond, within Envoy disclosure rules."},
    "createdAt": {"type": "string", "format": "date-time", "description": "Creation time (UTC)."},
    "updatedAt": {"type": "string", "format": "date-time", "description": "Last update time (UTC)."}
  },
  "required": ["id", "accountId", "personalAgentId", "instructionText", "createdAt", "updatedAt"]
}
```

### ApprovalRequest

```json
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "$id": "urn:envoy:schema:approval-request",
  "title": "ApprovalRequest",
  "description": "One exact gated action awaiting or holding the owner's recorded approval decision under FEAT-007.",
  "type": "object",
  "additionalProperties": false,
  "properties": {
    "id": {"type": "string", "description": "Stable identifier."},
    "accountId": {"type": "string", "description": "Personal data. References the deciding owner Account."},
    "personalAgentId": {"type": "string", "description": "References the requesting PersonalAgent."},
    "ownerSessionId": {"type": "string", "description": "References the originating OwnerSession, when the request arose in one."},
    "friendThreadId": {"type": "string", "description": "References the originating FriendThread, when the request arose in one."},
    "actionCategory": {"type": "string", "enum": ["messaging", "scheduling", "dataSharing", "purchases"], "description": "Policy action category of the gated action."},
    "actionType": {"type": "string", "enum": ["email", "calendar", "purchase", "contract", "other"], "description": "Kind of gated action presented to the owner."},
    "actionSummary": {"type": "string", "maxLength": 1000, "description": "Personal data. Exact action presented for approval."},
    "counterpartyLabel": {"type": "string", "maxLength": 200, "description": "Personal data. Counterparty visible to the owner in the approval request."},
    "amountMinor": {"type": "integer", "minimum": 0, "description": "Personal data. Financial amount in minor currency units, when the action has one."},
    "amountCurrency": {"type": "string", "pattern": "^[A-Z]{3}$", "description": "Personal data. Currency of amountMinor. Present exactly when amountMinor is present."},
    "approvalReason": {"type": "string", "enum": ["highRisk", "overSpendLimit", "contract"], "description": "Reason the gated action requires owner approval under FEAT-007: high-risk action, purchase above the owner spend limit, or contract. Optional; present when approval is required by one of these gates."},
    "status": {"type": "string", "enum": ["pending", "approved", "denied"], "description": "Owner decision state. Pending never expires into approval."},
    "decidedAt": {"type": "string", "format": "date-time", "description": "Personal data. Time of the recorded owner decision. Present exactly when status is approved or denied."},
    "createdAt": {"type": "string", "format": "date-time", "description": "Creation time (UTC)."}
  },
  "required": ["id", "accountId", "personalAgentId", "actionCategory", "actionType", "actionSummary", "counterpartyLabel", "status", "createdAt"]
}
```

### ConnectedAccount

```json
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "$id": "urn:envoy:schema:connected-account",
  "title": "ConnectedAccount",
  "description": "One owner-authorized external email or calendar account connection. Credential values live only in the Secrets Store.",
  "type": "object",
  "additionalProperties": false,
  "properties": {
    "id": {"type": "string", "description": "Stable identifier."},
    "accountId": {"type": "string", "description": "Personal data. References the owner Account."},
    "provider": {"type": "string", "enum": ["google", "microsoft"], "description": "External provider of this connected account."},
    "providerAccountLabel": {"type": "string", "maxLength": 200, "description": "Personal data. Owner-visible label for the external account."},
    "externalAccountId": {"type": "string", "description": "Personal data. Opaque provider account identifier."},
    "secretReference": {"type": "string", "description": "Sensitive personal data. Reference to the credential in the Secrets Store. Never the credential value itself."},
    "status": {"type": "string", "enum": ["connected", "revoked", "expired"], "description": "Connection state."},
    "connectedAt": {"type": "string", "format": "date-time", "description": "Connection time (UTC)."},
    "revokedAt": {"type": "string", "format": "date-time", "description": "Personal data. Revocation time (UTC). Present when status is revoked or expired."},
    "updatedAt": {"type": "string", "format": "date-time", "description": "Last update time (UTC)."}
  },
  "required": ["id", "accountId", "provider", "providerAccountLabel", "externalAccountId", "secretReference", "status", "connectedAt", "updatedAt"]
}
```

### ConnectedAction

```json
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "$id": "urn:envoy:schema:connected-action",
  "title": "ConnectedAction",
  "description": "One attempted or completed action in a connected account or a purchase, with its execution outcome.",
  "type": "object",
  "additionalProperties": false,
  "properties": {
    "id": {"type": "string", "description": "Stable identifier."},
    "connectedAccountId": {"type": "string", "description": "References the ConnectedAccount used."},
    "approvalRequestId": {"type": "string", "description": "References the ApprovalRequest that gated this action. Present when approval was required."},
    "personalAgentId": {"type": "string", "description": "References the PersonalAgent that acted."},
    "actionType": {"type": "string", "enum": ["emailSend", "calendarCreate", "calendarUpdate", "purchase", "other"], "description": "Kind of connected action attempted."},
    "targetSummary": {"type": "string", "maxLength": 1000, "description": "Personal data. Human-readable action target and parameters summary."},
    "amountMinor": {"type": "integer", "minimum": 0, "description": "Personal data. Financial amount in minor currency units for purchases. Present exactly when actionType is purchase."},
    "amountCurrency": {"type": "string", "pattern": "^[A-Z]{3}$", "description": "Personal data. Currency of amountMinor. Present exactly when amountMinor is present."},
    "idempotencyKey": {"type": "string", "maxLength": 128, "description": "Unique key preventing duplicate execution of this action."},
    "status": {"type": "string", "enum": ["proposed", "executed", "failed", "denied", "unknown"], "description": "Execution outcome. Unknown purchase results are never retried automatically."},
    "resultSummary": {"type": "string", "maxLength": 2000, "description": "Personal data. Provider outcome reported to the owner."},
    "createdAt": {"type": "string", "format": "date-time", "description": "Creation time (UTC)."},
    "completedAt": {"type": "string", "format": "date-time", "description": "Completion time (UTC). Present when status is executed, failed, or denied."}
  },
  "required": ["id", "connectedAccountId", "personalAgentId", "actionType", "targetSummary", "idempotencyKey", "status", "createdAt"]
}
```

### ActionLogEntry

```json
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "$id": "urn:envoy:schema:action-log-entry",
  "title": "ActionLogEntry",
  "description": "One append-only record of a personal agent exchange, action, outcome, or undo affecting one owner.",
  "type": "object",
  "additionalProperties": false,
  "properties": {
    "id": {"type": "string", "description": "Stable identifier."},
    "accountId": {"type": "string", "description": "Personal data. References the owner Account this entry belongs to."},
    "personalAgentId": {"type": "string", "description": "References the acting PersonalAgent. Absent for system or support entries with no agent."},
    "actorKind": {"type": "string", "enum": ["personalAgent", "owner", "system", "support"], "description": "Who or what took the logged action."},
    "ownerSessionId": {"type": "string", "description": "References the subject OwnerSession, when applicable."},
    "friendThreadId": {"type": "string", "description": "References the subject FriendThread, when applicable."},
    "approvalRequestId": {"type": "string", "description": "References the subject ApprovalRequest, when applicable."},
    "connectedActionId": {"type": "string", "description": "References the subject ConnectedAction, when applicable."},
    "summary": {"type": "string", "maxLength": 2000, "description": "Personal data. Snapshot of what happened, readable after source records are deleted."},
    "outcome": {"type": "string", "enum": ["completed", "denied", "failed", "approvalRequired", "undone", "undoUnavailable", "recorded"], "description": "Result of the logged activity."},
    "undoStatus": {"type": "string", "enum": ["notApplicable", "available", "undone", "unavailable", "failed"], "description": "Undo eligibility for the logged action."},
    "relatedEntryId": {"type": "string", "description": "References the ActionLogEntry this entry undoes or compensates. Present on undo entries."},
    "createdAt": {"type": "string", "format": "date-time", "description": "Creation time (UTC)."}
  },
  "required": ["id", "accountId", "actorKind", "summary", "outcome", "undoStatus", "createdAt"]
}
```

### ConfirmedMemory

```json
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "$id": "urn:envoy:schema:confirmed-memory",
  "title": "ConfirmedMemory",
  "description": "One owner-confirmed detail carried across sessions until the owner corrects or deletes it.",
  "type": "object",
  "additionalProperties": false,
  "properties": {
    "id": {"type": "string", "description": "Stable identifier."},
    "accountId": {"type": "string", "description": "Personal data. References the owner Account."},
    "personalAgentId": {"type": "string", "description": "References the holding PersonalAgent."},
    "sourceOwnerSessionId": {"type": "string", "description": "References the OwnerSession where the owner confirmed this detail, when applicable."},
    "label": {"type": "string", "maxLength": 100, "description": "Personal data. Short owner-visible label for the detail."},
    "detailText": {"type": "string", "maxLength": 5000, "description": "Personal data. The confirmed remembered detail."},
    "status": {"type": "string", "enum": ["active", "deleted"], "description": "Whether later sessions may use this detail."},
    "confirmedAt": {"type": "string", "format": "date-time", "description": "Confirmation time (UTC)."},
    "deletedAt": {"type": "string", "format": "date-time", "description": "Personal data. Deletion time (UTC). Present exactly when status is deleted."},
    "updatedAt": {"type": "string", "format": "date-time", "description": "Last correction time (UTC)."}
  },
  "required": ["id", "accountId", "personalAgentId", "label", "detailText", "status", "confirmedAt", "updatedAt"]
}
```

### SafetyReport

```json
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "$id": "urn:envoy:schema:safety-report",
  "title": "SafetyReport",
  "description": "One owner report of a message, thread, personal agent, or account handled under FEAT-011.",
  "type": "object",
  "additionalProperties": false,
  "properties": {
    "id": {"type": "string", "description": "Stable identifier."},
    "reporterAccountId": {"type": "string", "description": "Personal data. References the reporting Account."},
    "reportedAccountId": {"type": "string", "description": "Personal data. References the reported Account, when applicable."},
    "reportedPersonalAgentId": {"type": "string", "description": "References the reported PersonalAgent, when applicable."},
    "reportedFriendThreadId": {"type": "string", "description": "References the reported FriendThread, when applicable."},
    "reportedThreadMessageId": {"type": "string", "description": "References the reported ThreadMessage, when applicable."},
    "reasonCode": {"type": "string", "enum": ["impersonation", "unwantedContact", "harmfulContent", "spam", "other"], "description": "Report category selected by the reporter. Optional: an absent reasonCode is recorded by the server as other."},
    "descriptionText": {"type": "string", "maxLength": 2000, "description": "Personal data. Optional reporter explanation."},
    "status": {"type": "string", "enum": ["open", "actioned", "dismissed"], "description": "Handling state."},
    "createdAt": {"type": "string", "format": "date-time", "description": "Creation time (UTC)."},
    "closedAt": {"type": "string", "format": "date-time", "description": "Personal data. Closure time (UTC). Present when status is actioned or dismissed."}
  },
  "required": ["id", "reporterAccountId", "status", "createdAt"]
}
```

### ModelUsageRecord

```json
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "$id": "urn:envoy:schema:model-usage-record",
  "title": "ModelUsageRecord",
  "description": "One measured model step with its token use and cost, recorded against the pinned model version selected before beta.",
  "type": "object",
  "additionalProperties": false,
  "properties": {
    "id": {"type": "string", "description": "Stable identifier."},
    "featureId": {"type": "string", "pattern": "^FEAT-[0-9]{3}$", "description": "Model-backed feature that incurred this usage."},
    "accountId": {"type": "string", "description": "Personal data. References the owner Account, when usage belongs to one owner."},
    "personalAgentId": {"type": "string", "description": "References the PersonalAgent, when applicable."},
    "ownerSessionId": {"type": "string", "description": "References the OwnerSession, when applicable."},
    "friendThreadId": {"type": "string", "description": "References the FriendThread, when applicable."},
    "provider": {"type": "string", "maxLength": 100, "description": "Selected model provider recorded at the pre-beta pinning gate."},
    "modelVersion": {"type": "string", "maxLength": 100, "description": "Exact pinned model version used for this step."},
    "inputTokens": {"type": "integer", "minimum": 0, "description": "Input tokens consumed by this step."},
    "outputTokens": {"type": "integer", "minimum": 0, "description": "Output tokens produced by this step."},
    "costMinor": {"type": "integer", "minimum": 0, "description": "Personal data. Financial cost in minor currency units."},
    "costCurrency": {"type": "string", "pattern": "^[A-Z]{3}$", "description": "Personal data. Currency of costMinor."},
    "createdAt": {"type": "string", "format": "date-time", "description": "Creation time (UTC)."}
  },
  "required": ["id", "featureId", "provider", "modelVersion", "inputTokens", "outputTokens", "costMinor", "costCurrency", "createdAt"]
}
```
