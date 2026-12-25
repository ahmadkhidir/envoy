# Contracts

The frozen boundaries between parties: client and server, service and service, producer and consumer,
package and its consumers. `docs/Envoy/` owns the specification and its entities; this directory
owns the wire shape — methods, paths, auth, status codes, error payloads, and guarantees.

One interface, one file, named `C-###-<slug>.<ext>`. The format is the profile for that surface. This
directory carries only the surfaces this product ships; a surface the product does not declare has no
row, no folder, and no tooling here. `AGENTS.md` carries the profile rules, the lifecycle, and the
conformance commands for those surfaces.

| Surface | Profile | Files |
|---|---|---|
| HTTP / JSON | OpenAPI 3.1 | [`api/openapi.yaml`](api/openapi.yaml) |

`schemas/<Entity>.json` holds the entity schemas emitted from `docs/Envoy/schema.md`. They are
generated: regenerate with `scaffold.mjs entities --emit` and never edit one by hand.

## Contract index

| ID | Interface | Boundary | Entities | File |
|---|---|---|---|---|
| C-001 | `POST /auth/sign-in` | Mobile App → Core Service | Account | [`api/paths/C-001-auth-sign-in.yaml`](api/paths/C-001-auth-sign-in.yaml) |
| C-002 | `POST /auth/session/refresh` | Mobile App → Core Service | Account | [`api/paths/C-002-auth-session-refresh.yaml`](api/paths/C-002-auth-session-refresh.yaml) |
| C-003 | `POST /auth/sign-out` | Mobile App → Core Service | Account | [`api/paths/C-003-auth-sign-out.yaml`](api/paths/C-003-auth-sign-out.yaml) |
| C-004 | `GET /me` | Mobile App → Core Service | Account | [`api/paths/C-004-get-me.yaml`](api/paths/C-004-get-me.yaml) |
| C-005 | `PATCH /me` | Mobile App → Core Service | Account | [`api/paths/C-005-patch-me.yaml`](api/paths/C-005-patch-me.yaml) |
| C-006 | `POST /me/personal-agent` | Mobile App → Core Service | PersonalAgent, Account | [`api/paths/C-006-provision-personal-agent.yaml`](api/paths/C-006-provision-personal-agent.yaml) |
| C-007 | `GET /me/personal-agent` | Mobile App → Core Service | PersonalAgent | [`api/paths/C-007-get-personal-agent.yaml`](api/paths/C-007-get-personal-agent.yaml) |
| C-008 | `GET /friendships` | Mobile App → Core Service | Friendship, Account | [`api/paths/C-008-list-friendships.yaml`](api/paths/C-008-list-friendships.yaml) |
| C-009 | `POST /friendships` | Mobile App → Core Service | Friendship, Account | [`api/paths/C-009-invite-friendship.yaml`](api/paths/C-009-invite-friendship.yaml) |
| C-010 | `GET /friendships/{friendshipId}` | Mobile App → Core Service | Friendship, Account | [`api/paths/C-010-get-friendship.yaml`](api/paths/C-010-get-friendship.yaml) |
| C-011 | `POST /friendships/{friendshipId}/consent-response` | Mobile App → Core Service | Friendship, Account | [`api/paths/C-011-friendship-consent-response.yaml`](api/paths/C-011-friendship-consent-response.yaml) |
| C-012 | `POST /friendships/{friendshipId}/block` | Mobile App → Core Service | Friendship, Account | [`api/paths/C-012-friendship-block.yaml`](api/paths/C-012-friendship-block.yaml) |
| C-013 | `GET /friend-groups` | Mobile App → Core Service | FriendGroup, FriendGroupMember | [`api/paths/C-013-list-friend-groups.yaml`](api/paths/C-013-list-friend-groups.yaml) |
| C-014 | `POST /friend-groups` | Mobile App → Core Service | FriendGroup, FriendGroupMember | [`api/paths/C-014-create-friend-group.yaml`](api/paths/C-014-create-friend-group.yaml) |
| C-015 | `GET /friend-groups/{friendGroupId}` | Mobile App → Core Service | FriendGroup, FriendGroupMember | [`api/paths/C-015-get-friend-group.yaml`](api/paths/C-015-get-friend-group.yaml) |
| C-016 | `PATCH /friend-groups/{friendGroupId}` | Mobile App → Core Service | FriendGroup, FriendGroupMember | [`api/paths/C-016-update-friend-group.yaml`](api/paths/C-016-update-friend-group.yaml) |
| C-017 | `GET /owner-sessions` | Mobile App → Core Service | OwnerSession | [`api/paths/C-017-list-owner-sessions.yaml`](api/paths/C-017-list-owner-sessions.yaml) |
| C-018 | `POST /owner-sessions` | Mobile App → Core Service | OwnerSession, PersonalAgent | [`api/paths/C-018-create-owner-session.yaml`](api/paths/C-018-create-owner-session.yaml) |
| C-019 | `GET /owner-sessions/{ownerSessionId}` | Mobile App → Core Service | OwnerSession | [`api/paths/C-019-get-owner-session.yaml`](api/paths/C-019-get-owner-session.yaml) |
| C-020 | `GET /owner-sessions/{ownerSessionId}/messages` | Mobile App → Core Service | SessionMessage | [`api/paths/C-020-list-session-messages.yaml`](api/paths/C-020-list-session-messages.yaml) |
| C-021 | `POST /owner-sessions/{ownerSessionId}/messages` | Mobile App → Core Service | SessionMessage | [`api/paths/C-021-send-session-message.yaml`](api/paths/C-021-send-session-message.yaml) |
| C-022 | `GET /owner-sessions/{ownerSessionId}/search` | Mobile App → Core Service | SessionMessage | [`api/paths/C-022-search-owner-session.yaml`](api/paths/C-022-search-owner-session.yaml) |
| C-023 | `POST /friend-threads` | Mobile App → Core Service | FriendThread, ThreadParticipant | [`api/paths/C-023-create-friend-thread.yaml`](api/paths/C-023-create-friend-thread.yaml) |
| C-024 | `GET /friend-threads` | Mobile App → Core Service | FriendThread, ThreadParticipant | [`api/paths/C-024-list-friend-threads.yaml`](api/paths/C-024-list-friend-threads.yaml) |
| C-025 | `GET /friend-threads/{friendThreadId}` | Mobile App → Core Service | FriendThread | [`api/paths/C-025-get-friend-thread.yaml`](api/paths/C-025-get-friend-thread.yaml) |
| C-026 | `GET /friend-threads/{friendThreadId}/participants` | Mobile App → Core Service | ThreadParticipant | [`api/paths/C-026-list-thread-participants.yaml`](api/paths/C-026-list-thread-participants.yaml) |
| C-027 | `GET /friend-threads/{friendThreadId}/messages` | Mobile App → Core Service | ThreadMessage | [`api/paths/C-027-list-thread-messages.yaml`](api/paths/C-027-list-thread-messages.yaml) |
| C-028 | `POST /friend-threads/{friendThreadId}/joining-decision` | Mobile App → Core Service | ThreadParticipant, FriendThread | [`api/paths/C-028-thread-joining-decision.yaml`](api/paths/C-028-thread-joining-decision.yaml) |
| C-029 | `POST /friend-threads/{friendThreadId}/messages` | Mobile App → Core Service | ThreadMessage | [`api/paths/C-029-send-thread-message.yaml`](api/paths/C-029-send-thread-message.yaml) |
| C-030 | `PATCH /friend-threads/{friendThreadId}/participants/me/control-mode` | Mobile App → Core Service | ThreadParticipant | [`api/paths/C-030-thread-control-mode.yaml`](api/paths/C-030-thread-control-mode.yaml) |
| C-031 | `POST /friend-threads/{friendThreadId}/participants` | Mobile App → Core Service | ThreadParticipant, FriendThread | [`api/paths/C-031-add-thread-participant.yaml`](api/paths/C-031-add-thread-participant.yaml) |
| C-032 | `GET /policy-rules` | Mobile App → Core Service | PolicyRule | [`api/paths/C-032-list-policy-rules.yaml`](api/paths/C-032-list-policy-rules.yaml) |
| C-033 | `POST /policy-rules` | Mobile App → Core Service | PolicyRule | [`api/paths/C-033-create-policy-rule.yaml`](api/paths/C-033-create-policy-rule.yaml) |
| C-034 | `PATCH /policy-rules/{policyRuleId}` | Mobile App → Core Service | PolicyRule | [`api/paths/C-034-update-policy-rule.yaml`](api/paths/C-034-update-policy-rule.yaml) |
| C-035 | `GET /response-design` | Mobile App → Core Service | ResponseDesign | [`api/paths/C-035-get-response-design.yaml`](api/paths/C-035-get-response-design.yaml) |
| C-036 | `PUT /response-design` | Mobile App → Core Service | ResponseDesign | [`api/paths/C-036-put-response-design.yaml`](api/paths/C-036-put-response-design.yaml) |
| C-037 | `GET /confirmed-memory` | Mobile App → Core Service | ConfirmedMemory | [`api/paths/C-037-list-confirmed-memory.yaml`](api/paths/C-037-list-confirmed-memory.yaml) |
| C-038 | `POST /confirmed-memory` | Mobile App → Core Service | ConfirmedMemory | [`api/paths/C-038-create-confirmed-memory.yaml`](api/paths/C-038-create-confirmed-memory.yaml) |
| C-039 | `PATCH /confirmed-memory/{confirmedMemoryId}` | Mobile App → Core Service | ConfirmedMemory | [`api/paths/C-039-update-confirmed-memory.yaml`](api/paths/C-039-update-confirmed-memory.yaml) |
| C-040 | `DELETE /confirmed-memory/{confirmedMemoryId}` | Mobile App → Core Service | ConfirmedMemory | [`api/paths/C-040-delete-confirmed-memory.yaml`](api/paths/C-040-delete-confirmed-memory.yaml) |
| C-041 | `GET /approval-requests` | Mobile App → Core Service | ApprovalRequest, Account | [`api/paths/C-041-list-approval-requests.yaml`](api/paths/C-041-list-approval-requests.yaml) |
| C-042 | `GET /approval-requests/{approvalRequestId}` | Mobile App → Core Service | ApprovalRequest, Account | [`api/paths/C-042-get-approval-request.yaml`](api/paths/C-042-get-approval-request.yaml) |
| C-043 | `POST /approval-requests/{approvalRequestId}/decision` | Mobile App → Core Service | ApprovalRequest, Account | [`api/paths/C-043-approval-decision.yaml`](api/paths/C-043-approval-decision.yaml) |
| C-044 | `GET /connected-accounts` | Mobile App → Core Service | ConnectedAccount | [`api/paths/C-044-list-connected-accounts.yaml`](api/paths/C-044-list-connected-accounts.yaml) |
| C-045 | `POST /connected-accounts` | Mobile App → Core Service | ConnectedAccount | [`api/paths/C-045-connect-connected-account.yaml`](api/paths/C-045-connect-connected-account.yaml) |
| C-046 | `DELETE /connected-accounts/{connectedAccountId}` | Mobile App → Core Service | ConnectedAccount | [`api/paths/C-046-disconnect-connected-account.yaml`](api/paths/C-046-disconnect-connected-account.yaml) |
| C-047 | `GET /connected-actions` | Mobile App → Core Service | ConnectedAction | [`api/paths/C-047-list-connected-actions.yaml`](api/paths/C-047-list-connected-actions.yaml) |
| C-048 | `GET /connected-actions/{connectedActionId}` | Mobile App → Core Service | ConnectedAction | [`api/paths/C-048-get-connected-action.yaml`](api/paths/C-048-get-connected-action.yaml) |
| C-049 | `GET /action-log` | Mobile App → Core Service | ActionLogEntry, Account | [`api/paths/C-049-list-action-log.yaml`](api/paths/C-049-list-action-log.yaml) |
| C-050 | `GET /action-log/{actionLogEntryId}` | Mobile App → Core Service | ActionLogEntry, Account | [`api/paths/C-050-get-action-log-entry.yaml`](api/paths/C-050-get-action-log-entry.yaml) |
| C-051 | `POST /action-log/{actionLogEntryId}/undo` | Mobile App → Core Service | ActionLogEntry, ConnectedAction | [`api/paths/C-051-undo-action-log-entry.yaml`](api/paths/C-051-undo-action-log-entry.yaml) |
| C-052 | `POST /safety-reports` | Mobile App → Core Service | SafetyReport | [`api/paths/C-052-create-safety-report.yaml`](api/paths/C-052-create-safety-report.yaml) |

`C-045` is `frozen-revision-1` (change-request #119): its request body carries transport-only `codeVerifier` and `redirectUri`; no entity fields changed.

`C-041`, `C-042`, `C-043`, `C-049`, and `C-050` are `frozen-revision-1` (change-request #124): approval request responses (C-041..C-043) carry the required server-resolved transport projection `requesterDisplayName`, and action log responses (C-049, C-050) carry the optional server-resolved transport projection `actorDisplayName` (present with `personalAgentId`, absent for system/support entries). Both are projections from `Account.displayName`, not entity properties; `ApprovalRequest.approvalReason` is carried via the emitted `ApprovalRequest` schema.


