## Risk Assessment Scale

### Likelihood

| Score | Label | Definition |
|---|---|---|
| 1 | Rare | <5% chance in the project timeline |
| 2 | Unlikely | 5-20% |
| 3 | Possible | 20-50% |
| 4 | Likely | 50-80% |
| 5 | Almost Certain | >80% |

### Impact

| Score | Label | Definition |
|---|---|---|
| 1 | Negligible | Minor inconvenience |
| 2 | Minor | Manageable with existing resources |
| 3 | Moderate | Requires dedicated effort |
| 4 | Major | Threatens timeline or budget |
| 5 | Critical | Threatens viability or reputation |

### Risk Score

Risk Score = Likelihood x Impact

| Range | Severity | Action |
|---|---|---|
| 1-4 | Low | Monitor |
| 5-9 | Medium | Plan mitigation, monitor |
| 10-19 | High | Active mitigation, escalate |
| 20-25 | Critical | Immediate action, possible pivot |

## Risk Register

### Market

| ID | Risk | L | I | Score | Mitigation | Contingency | Owner |
|---|---|---|---|---|---|---|---|
| `R-001` | The beta cohort contains too few owners whose mutual friends are also on Envoy, so personal agent threads stay rare during the one-month beta | 4 | 5 | 20 | Launch to complete invited friend groups and families under FEAT-002 consent so both sides of the first threads exist | Pause cohort expansion and recruit complete groups instead of individual owners | Product Owner |
| `R-002` | Apple, Google, or Meta ships agents in its default messaging app before Envoy establishes its policy, log, and connected-action position (external, unverified) | 3 | 4 | 12 | Differentiate on owner policy, named-agent disclosure, approvals, action log, and connected actions under FEAT-005 to FEAT-009 | Narrow the launch segment and support cross-product agent protocols first | Product Owner |

### Technical

| ID | Risk | L | I | Score | Mitigation | Contingency | Owner |
|---|---|---|---|---|---|---|---|
| `R-003` | A personal agent invents a confirmed-memory detail or plan commitment that the owner must repair with a friend | 4 | 4 | 16 | FEAT-003 fallback forbids invented confirmed memory, FEAT-005 blocks unconfirmed plans, and NFR-020 sets the judged bar | Owner corrects memory or takes over the thread, eligible actions are undone under FEAT-009, and the affected agent step is suspended | Engineering Lead |
| `R-004` | Injected content in a friend personal agent message, retrieved session text, or tool result causes an unauthorized disclosure or connected action | 3 | 5 | 15 | Policy and Approval Engine checks every action under NFR-016, and FEAT-007 gates high-risk actions | Revoke affected sessions and connected credentials, disable tool execution for the affected agents, and review the incident before re-enabling | Engineering Lead |
| `R-005` | Retrieval packs another session's or another owner's content into a personal agent's context | 2 | 5 | 10 | Retrieval returns only current-session messages and confirmed carried data, enforced by the NFR-030, NFR-031, and NFR-032 lifecycle rows | Purge and rebuild affected agent context, suspend retrieval for the affected agents, and notify affected owners through operations | Engineering Lead |
| `R-006` | The selected model silently drifts, is retired by its provider, or fails re-evaluation after a version change | 3 | 4 | 12 | Model Gateway pins one economical model version and Evaluation Harness reruns NFR-020, NFR-021, and NFR-022 before substitution | Freeze rollout, reselect a model, rerun evaluations, and keep agent actions paused under feature fallbacks until the new pin passes | Engineering Lead |

### Operational

| ID | Risk | L | I | Score | Mitigation | Contingency | Owner |
|---|---|---|---|---|---|---|---|
| `R-007` | A personal agent mistake becomes a social mistake that creates a support surge during the one-month beta | 4 | 3 | 12 | Approvals under FEAT-007, complete action log and undo under FEAT-009, and owner takeover under FEAT-005 limit harm | Support assists the owner correction, the owner's personal agent pauses for that owner, and the cause is added to beta scenarios | Trust and Safety Handler |
| `R-008` | Connected email, calendar, or payment credentials are compromised or misused through a personal agent action | 3 | 5 | 15 | Secrets Store with scoped short-lived credentials under NFR-015, allowlist validation under NFR-016, and revocable sessions under NFR-017 | Revoke credentials and sessions, disconnect affected accounts, and notify affected owners | Engineering Lead |
| `R-009` | A fraudster uses a delegated personal agent to impersonate an owner and phish that owner's friends (external, unverified) | 3 | 5 | 15 | Mutual consent under FEAT-002, named-agent headers under FEAT-005, owner policy under FEAT-006, and safety controls under FEAT-011 | Block the reported contact, suspend the affected personal agents, and contact affected friends through the incident process | Trust and Safety Handler |

### Legal & Compliance

| ID | Risk | L | I | Score | Mitigation | Contingency | Owner |
|---|---|---|---|---|---|---|---|
| `R-010` | Regulators classify personal agents as companion chatbots or high-risk systems and Envoy misses the resulting duties (https://artificialintelligenceact.eu/article/50/, https://leginfo.legislature.ca.gov/faces/billTextClient.xhtml?bill_id=202520260SB243) | 3 | 5 | 15 | Named-agent disclosure under NFR-025, California SB 243 protocol under NFR-026, and legal review dependency D4 before affected launch | Delay the affected region or feature, add the required disclosure or protocol controls, and re-review before launch | Product Owner |
| `R-011` | A safety incident produces liability, press coverage, or app-store removal during the beta (external, unverified) | 2 | 5 | 10 | Safety controls under FEAT-011, disclosure audits under NFR-025, and rollback triggers named at the release gate | Halt rollout under the release rollback triggers, suspend affected agents, and respond to the store with incident records | Trust and Safety Handler |

### Financial

| ID | Risk | L | I | Score | Mitigation | Contingency | Owner |
|---|---|---|---|---|---|---|---|
| `R-012` | Model and connected-action costs exceed the NFR-020, NFR-021, and NFR-022 ceilings before any revenue model is chosen | 4 | 4 | 16 | One economical pinned model, bounded context, per-owner and per-thread rate limits, and cost recording in the Model Gateway | Throttle or pause agent steps, shrink context, reselect the model, and delay purchases until unit cost returns inside ceilings | Engineering Lead |

## Review Cadence

- Weekly: every High and Critical risk (score 10 or more).
- Monthly: the full register with stakeholders.
- Per milestone: re-assess before each roadmap phase.
