# ADR-001: Technology stack and platform choices

- Status: Accepted
- Date: 2026-12-20

## Context

The specification defines the architectural, functional, and performance requirements for Envoy. The technology stack, runtime, frameworks, and tooling were selected to fulfill these constraints and quality targets.

Architecture constraints carried into this decision: mobile-first iOS/Android clients talking only to
one Core Service; a monolith core plus queued worker capacity (no microservice, search, vector, or
analytics tier for the beta); one Relational Store and one Secrets Store in a single beta region;
owner-scoped authorization with a policy/approval gate on every agent action; a pinned economical
model behind a Model Gateway; the rendered UI design in Stitch project `2559229289860396007`
governing composition, with `docs/Envoy/branding.md` governing tokens, screens, states, and fonts.

## Decision

The following stack and platform choices are adopted:

| Layer | Choice | Pin / note |
|---|---|---|
| Workspace | pnpm workspaces, TypeScript | Node LTS; root `package.json` + `pnpm-workspace.yaml` + lockfile (Phase 0) |
| Mobile app | Flutter (Dart), iOS + Android | `apps/mobile/pubspec.yaml` (Phase 0); embedded Clash Display/Satoshi fonts, licence verified in Phase 0; Stitch is the composition reference, token values come from branding.md |
| Backend | Fastify on TypeScript, Node LTS | Monolith: Core Service plus Policy, Retrieval, Tool, and Model Gateway modules; worker entrypoint in the same codebase for the Agent Orchestrator and tool steps |
| Data | PostgreSQL via Drizzle | One Relational Store; migrations derived from the schema document's entities |
| Queue | pg-boss on PostgreSQL | Asynchronous, idempotent agent/tool steps behind the policy gate |
| Contracts | OpenAPI 3.1 in `.contracts/api/`, JSON Schemas in `.contracts/schemas/` | Mobile-to-core is the one declared external surface; internal monolith calls are not contracts |
| Tests | Vitest, `flutter test`, Maestro, Schemathesis | Eval harness (`apps/eval`) owns the NFR-020/NFR-021/NFR-022 model gate |
| Local infrastructure | Docker PostgreSQL | Development and staging parity |

Deferred pins, decided by later ADR before their deadline (per architecture.md):

- Cloud vendor and the single beta region — before staging is created.
- OIDC auth provider behind the bearer security scheme — before staging (owner authentication method; MFA required for admin/support roles).
- Foundation model provider, exact model, and version — before the NFR-020/NFR-021/NFR-022 evaluations; any substitution reruns those evaluations.

## Consequences

- Toolchains and package manifests are bootstrapped and pinned during Phase 0 (Foundation).
- Commands defined for build, test, and verification are wired into repo scripts/Makefile and CI/CD.
- Code written in subsequent roadmap phases must conform to these platform choices.
- Flutter (Dart) and the TypeScript server share no generated types: the mobile client derives its
  models from the frozen `.contracts/` schemas, which are the single shape authority.
