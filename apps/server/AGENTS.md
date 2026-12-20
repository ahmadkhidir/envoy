# apps/server

This file is authoritative for work in this directory and its subdirectories. Root
`AGENTS.md` is the coordinator's manual: read it for repository-wide workflow, dispatch,
and verification gates.

## Scope

This directory and its subdirectories: the Fastify monolith (Core Service plus Policy,
Retrieval, Tool, and Model Gateway modules), the separate worker entrypoint for queued
Agent Orchestrator and tool steps, Drizzle-over-Postgres persistence, and server tests.
The issue's `Own` paths are binding; everything outside `Own` is read-only.

## Structure

- `package.json` — this area's manifest (created in Phase 0). Dependencies live only
  here; never name packages in code comments, docs, or this file.
- `src/server.ts` — HTTP entrypoint: builds the Fastify app, registers plugins and
  routes, validates environment at boot and fails fast on missing or invalid values,
  then listens. The only entrypoint that serves HTTP.
- `src/worker.ts` — worker entrypoint in the same codebase: consumes the
  Postgres-backed queue for Agent Orchestrator and tool steps. Never merged into the
  HTTP entrypoint; scaling adds worker processes, not a new deployable.
- `src/modules/core/` — Core Service: accounts, authentication and authorization,
  mutual-friendship consent, owner controls, confirmed memory, safety controls, and
  the action log. HTTP routes live here and delegate to services in this folder.
- `src/modules/policy/` — Policy and Approval Engine: the single permission-decision
  surface (allow, deny, approval-required) and recorded approval state.
- `src/modules/retrieval/` — Retrieval and Session Search: session-scoped context
  assembly and search for one owner.
- `src/modules/orchestrator/` — Agent Orchestrator (worker-run): owner-session
  proposals, friend-thread negotiation steps, thread joining state, and owner-takeover
  pauses. Submits and consumes queued steps; never blocks an HTTP request on a step.
- `src/modules/tools/` — Tool and Integration Layer: connected email, calendar, and
  purchase actions. Provider adapters (Google, Microsoft, Stripe) sit behind local
  interfaces in `src/modules/tools/providers/`; only this folder calls those providers.
- `src/modules/model-gateway/` — Model Gateway: the only outbound caller to the
  foundation model provider. Versioned prompt and output-schema artifacts live in
  `src/modules/model-gateway/prompts/`; handlers never embed prompt strings.
- `src/modules/evaluation/` — Evaluation Harness boundary: release-tooling entrypoint
  that calls the Model Gateway and reads/writes evaluation records, outside the
  production HTTP and worker paths. Generation modules never import it.
- `src/db/` — Drizzle client, schema modules mirroring the entities in
  `docs/Envoy/schema.md`, generated migrations, and the query/repository layer. Schema
  here is derived from that document; never invent or rename owner-scoped fields.
- `src/shared/` — cross-module primitives only: authenticated owner context, structured
  error types, logging, and queue submission. No domain logic here.
- The workspace root `.env` (template: root `.env.example`) is the single environment
  file; the server loads only that file. It lists every variable this area reads with
  placeholder values only. Real secrets stay server-side in the Secrets Store or
  deployment environment.
- Tests: colocate unit tests as `<name>.test.ts` beside the unit under test so a test
  cannot outlive its branch. Put integration and contract tests that need Postgres, the
  queue, or provider doubles under `tests/` mirroring the module folder name.

Call direction is fixed: HTTP routes call Core services; Core submits queued work to
the Orchestrator; the Orchestrator calls Retrieval, Policy, Model Gateway, and Tools
through their exported service interfaces; Tools re-check Policy immediately before
execution. No module reaches into another module's repository layer, and no module
except Model Gateway and the tool providers calls an external provider.

Consume the frozen OpenAPI contract in `.contracts/api/` (`C-###`): generated types
live there, the contract file is read-only for implementers, and route schemas bind to
`C-###` anchors in docstrings under domain-meaningful names (never symbols named after
contract IDs). If the contract is wrong or incomplete, report a change request; never
deviate in code.

## Task rules

- Work only inside the issue's `Own` paths; everything outside `Own` is read-only.
- Code tasks never write under `docs/`. A doc gap becomes a `doc-gap` issue.
- Commit only your owned paths. Conventional Commits linking spec and issue: cite the anchor the specification map defines, and `Fixes #<n>`. Never `git add -A`.
- Branch from `main` with `<class>/<issue-number>-<slug>` (e.g. `implement/12-feat-001-auth`), open a PR, never push to `main`.
- In code and tests, cite the durable anchors the specification map defines (`FEAT-###, NFR-###, EVT-###, R-###, screen routes, entity names`), or `C-###`. Commits and PRs link the spec and the GitHub issue.
- Implement all states, schemas, and events assigned to your area; never leave stubbed states or skip declared non-happy paths.
- Never log or commit secrets, tokens, or unmasked identity; credentials live in the secret store.
- Document code inline with docstrings and comments on non-obvious logic; skip trivial comments. Never create ad-hoc markdown documentation files.
- Write a test only for behavior that can break: a branch, a boundary, an error path, a contract, a security or money rule, or a defect you are fixing.
- Do not test framework wiring, one-line delegation, static markup, configuration, private internals, or third-party code; delete a test that cannot fail for a real defect.
- If a contract is wrong or incomplete, report a change request; never deviate.
- Execute strictly against the assigned issue contract. Never modify files outside your owned paths. If feedback or findings uncover defects outside your scope, report back to the coordinator for triage rather than performing out-of-scope edits.
- Do not reinvent the wheel: prefer established, battle-tested ecosystem packages over bespoke implementations. Research standard libraries and agree with the user before adding or changing external dependencies.
- Check the harness for capabilities that fit the task — installed skills, MCP servers, and tools — and use the ones that apply. They add capability and never replace these rules; when none applies, proceed from them.
- Packages and dependencies belong strictly in this area's manifest (package.json), never in `AGENTS.md`.
- If blocked, state the assumption or ask for clarification before proceeding.
- When a fact resists you, verify it with evidence before falling back on recall.
- User-facing copy reads as human-written.

## Discipline

- **Owner-scope and policy gate first:** Scope every read and write to the owning
  account in the query itself; a handler that loads a record by ID alone and checks
  ownership afterwards is a defect. Require MFA-derived admin/support roles for admin
  access. Run the Policy and Approval Engine before every model or tool action and
  again in Tools immediately before execution: a missing permission is a deny, the
  narrower matching permission wins conflicts, high-risk actions, purchases above the
  owner's spend limit, and contracts return approval-required, and only a recorded
  owner approval releases them. A pending or absent approval never executes. A personal
  agent can never widen its own policy, approval, spend, or data-sharing permission.
  Centralize these checks server-side in `src/modules/policy/`; never rely on a client
  check.
- **Contract and boundary validation:** Validate and sanitize every external input at
  the HTTP or queue boundary against the `C-###` schema before domain logic runs;
  reject unknown or unpermitted action parameters. Return structured errors matching
  the assigned feature's fallback: an owner-session failure explains in plain language
  and prompts a rephrase with no thread proposed or messaged (FEAT-003); a negotiation
  failure lands in needs-approval or blocked and never marks a plan confirmed
  (FEAT-005); a connected-action failure executes nothing for that step and reports the
  reason with a retry or manual path (FEAT-008). Never leak provider payloads, stack
  traces, or unmasked identity in an error response.
- **Session-fresh retrieval:** A new chat creates a new owner session; never append to
  or resurrect a prior session to continue a conversation. Retrieval returns only the
  current session's messages plus confirmed carried data (confirmed memory, profile,
  policy, response design) whose confirmation the owner recorded; it never returns
  another session's messages, never invents a missing confirmed memory, and a
  late-joining thread participant receives only messages created after confirmed
  joining. Consent withdrawal or owner takeover stops that personal agent sending and
  receiving in the thread until the owner resolves it. Bound every context assembly to
  these sources explicitly in the query; do not rely on prompt wording to limit scope.
- **Secrets scoped server-side:** Store connected-account credential values only in the
  Secrets Store; the relational schema holds a reference, never a value. Read a secret
  only inside Tools for the owning owner's action, scope it to that action, and never
  return it to the client or write it to logs, audit summaries, model context, or error
  payloads. On disconnect, compromise, expiry, or account deletion, revoke the
  credential and delete the secret in the same change that updates connection state,
  and leave queued steps for that account unable to execute.
- **Idempotent queued steps:** Give every queued step and every external action an
  idempotency key persisted before execution; a duplicate delivery returns the recorded
  outcome without re-executing. Guard state transitions and money movement against
  partial writes and races with transactions and unique constraints on the key, and
  bound retries per step. An unknown purchase outcome is terminal for automation: record
  it as unknown, report it to the owner, and never retry it automatically. Report each
  step's outcome separately so one failed step never blocks or replays unrelated
  completed steps. Approvals, confirmations, sends, and connected actions require
  reconciled server state; they are never satisfied from client cache.
- **Pinned model, only through the Gateway:** Call the foundation model provider only
  from `src/modules/model-gateway/`, with provider, exact model version, and decoding
  settings pinned in versioned configuration and prompts/schemas versioned as code
  artifacts. Never substitute an unpinned or different model on failure: if the pinned
  model is unavailable or retired, pause agent actions under the feature fallbacks.
  Record one usage/cost record per model step against its feature before reporting the
  step complete, so a step with missing cost accounting is visibly incomplete. Handle
  provider timeout, rate limit, refusal, and malformed output deterministically in the
  Gateway and surface the feature fallback; no action proceeds on no usable output. The
  server stamps the acting personal agent's name onto every agent-sent thread message
  itself; never trust model text to name the agent.
- **Tamper-evident audit, retention, and separation of verification:** Append an audit
  record for every personal-agent action, approval decision, purchase, export, and
  admin/support access in the same transaction as the action where the store allows;
  expose no update or delete path for audit rows in domain code, and snapshot short
  outcome text into the action log so an owner can inspect an outcome after the source
  session or thread is deleted. Implement each data class's retention, deletion, and
  backup-purge behavior from the `NFR-###` row that declares it in `docs/Envoy/nfr.md`
  (read the period there; never hardcode it), including removing a deleting owner's
  content from later agent context. Keep the Evaluation Harness separate: evaluation
  cases and results are read-only fixtures to generation code, generation never grades
  its own output, and a pinned-model, prompt, or policy change is not production-ready
  until the harness re-runs. Tests mock or record provider responses and run offline
  and deterministically; no test makes a live provider call.

## Checks

- `pnpm --filter @envoy/server dev` — run the HTTP entrypoint locally.
- `pnpm --filter @envoy/server build` — production build of both entrypoints.
- `pnpm --filter @envoy/server test` — Vitest suite (offline; providers mocked or recorded).
- `pnpm --filter @envoy/server lint` — lint, clean.
- `pnpm --filter @envoy/server typecheck` — strict TypeScript check, clean.
- Boot check (Phase 0 baseline): the built server boots against a configured test
  environment; a boot failure fails the check set.

## Definition of Done

- The tests this area owns pass; every test can fail for a real defect.
- Checks run cleanly with no unresolved stubs or TODOs.

## Report

- Report the issue number, the files changed, and the commands run with their results.
