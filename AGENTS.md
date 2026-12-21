# Envoy — build guide

This repository is built from its specification by whichever coding agent is working in it. The rules
live with the code: this file coordinates the build, and the nearest `AGENTS.md` in a folder governs
work in that folder.

## Source of truth

The specification is `docs/Envoy/`, owned through `docs/AGENTS.md`. Coding tasks treat it as
read-only. A build task never edits the specification. A gap in it becomes a `doc-gap` issue, not an
assumption and not a silent change.

The rendered UI design (Stitch project `2559229289860396007`,
https://stitch.google.com/projects/2559229289860396007) governs screen composition and component
appearance; `docs/Envoy/branding.md` governs design tokens, screen requirements and states, and
fonts. Where they differ, the screen document and `branding.md` win on requirements and tokens, and
Stitch wins on composition. The mobile UI area `AGENTS.md` carries the binding composition,
positioning, copy-length, and simplicity rules the rendered-screen review enforces.

### Specification modifications & subagent isolation

The specification is modified only in these situations:
1. **Unsettled requirement (`doc-gap`):** An implementation or verification task discovers an unhandled
   edge case, missing data field, ambiguous behavior, or conflicting requirement. The worker pauses, logs
   the `doc-gap` issue, and halts implementation on that path.
2. **User-directed change:** The user requests a scope adjustment, new feature addition, or requirement revision.
3. **Architectural or platform shift:** Structural, scaling, or environmental changes require updating
   the architecture, data, or quality document the specification map names.

**Mandatory subagent isolation:** Spec modifications must **never** run inside an active coding or
debugging session. Mixing compiler logs, code diffs, and stack traces into specification writing
contaminates the product requirements. The coordinator dispatches a dedicated, isolated subagent
targeting `docs` with a clean context window. That subagent loads `docs/AGENTS.md`,
aligns with the user, updates the specification under `docs/Envoy/`, and commits the changes.
The implementation session resumes only after the specification is committed, reading the updated
documents as its single source of truth.

## Specification Map

- **Specification:** docs/Envoy
- **Docs root:** docs
- **Product:** Envoy
- **Authoring:** authoring-bprd
- **Validation:** python3 scripts/validate_bprd.py docs/Envoy (run from the authoring-bprd skill directory)
- **Anchors:** FEAT-###, NFR-###, EVT-###, R-###, screen routes, entity names

| Purpose | Document | Read it for |
|---|---|---|
| scope | docs/Envoy/overview.md | what the product is, non-goals, users, success metrics |
| users | docs/Envoy/user-personas.md | Maya, Jonas, Elena: goals, frustrations, scenarios |
| design | docs/Envoy/branding.md | visual direction, brand, design tokens, typography, motion |
| behavior | docs/Envoy/features.md | capabilities, priorities, what each feature must deliver |
| behavior | docs/Envoy/features/ | FEAT-001 to FEAT-011 capability files |
| flow | docs/Envoy/user-flow.md | flows, entry points, outcomes |
| screens | docs/Envoy/screens.md | screen inventory, routes, shared components |
| screens | docs/Envoy/screens/ | per-screen components and states (01 to 09) |
| roadmap | docs/Envoy/roadmap.md | phases and order |
| architecture | docs/Envoy/architecture.md | services, layers, data stores, deployment shape |
| interfaces | docs/Envoy/architecture.md | protocols and boundaries (mobile to core service) |
| data | docs/Envoy/schema.md | entities, relationships, properties |
| quality | docs/Envoy/nfr.md | NFR-001 to NFR-036: performance, security, model quality, privacy, accessibility |
| analytics | docs/Envoy/analytics.md | EVT-001 to EVT-015 events and taxonomy, metric definitions, governance |
| risks | docs/Envoy/risk-log.md | risk register and mitigations |
| assets | docs/Envoy/branding.md | asset classes and style (iconography, illustration, motion) |
| assets | docs/Envoy/screens.md | screen-declared assets (agent activity motion) |

Purposes with no document have no row: there is no interfaces, operations, release, or
monetization document. The mobile-to-core HTTP/JSON surface is declared in architecture and screens
and frozen in `.contracts/`.

## Where truth lives

| Question | Source | How to read it |
|---|---|---|
| What to build | the `## Specification Map` | the document its purpose row names |
| Current phase | Lowest open `phase` issue | `gh issue list --label phase --state open` |
| Task scope | Issue body | `gh issue view <n>` |
| Ready work | Blocked-by links | `gh issue list --state open`, then `gh issue view <n> --json blockedBy` |
| Task status | Issue state | `gh issue view <n> --json state` |
| In flight | Pull requests | `gh pr list --state open` |
| Why a choice | `.decisions/` | `ls .decisions/`, `git log -- .decisions/` |
| Interfaces | `.contracts/` | the `C-###` file and its index row |
| Asset paths | `.assets/ASSETS.md` | the family section and its slot table |
| Area rules | nearest `AGENTS.md` | `git ls-files '*AGENTS.md'` |
| Done | this file | Definition of Done and Verification |

State that changes per task or phase lives in GitHub. Decisions that outlive a task live in this
repository. Never copy live state into a file.

## Stack

| Layer | Choice | Pin / note |
|---|---|---|
| Workspace | pnpm workspaces, TypeScript | Node LTS; root `package.json` + `pnpm-workspace.yaml` (Phase 0) |
| Mobile app | Flutter (Dart), iOS + Android | `apps/mobile/pubspec.yaml` (Phase 0); embedded Clash Display/Satoshi fonts, licence verified in Phase 0 |
| Backend | Fastify on TypeScript, Node LTS | Monolith: Core Service plus Policy, Retrieval, Tool, and Model Gateway modules; worker entrypoint in the same codebase |
| Data | PostgreSQL via Drizzle | One Relational Store; schema derived from `docs/Envoy/schema.md` entities and `.contracts/schemas/` |
| Queue | pg-boss on PostgreSQL | Queued orchestrator/tool steps; idempotent step handling |
| Contracts | OpenAPI 3.1 in `.contracts/api/`, JSON Schemas in `.contracts/schemas/` | Lint with Redocly; conformance with Schemathesis |
| Tests | Vitest, `flutter test`, Maestro | Unit/integration in Vitest and Flutter tests; mobile e2e in Maestro flows |
| Local infrastructure | Docker PostgreSQL | Development and staging parity; no production vendor pinned yet |
| Model | Muse Ember 1.1 via OpenCode Go inference API (AI SDK, server-side only) | Pinned `muse-ember-1.1` per `.decisions/ADR-002-model-provider.md`; go-live gated on NFR-020/NFR-021/NFR-022 evaluations and the retention processor review |
| Auth | Firebase Auth (ID-token verification server-side) | Pinned per `.decisions/ADR-005-firebase-auth.md`; project config files land when the owner creates the Firebase project |
| Deferred pins | Cloud region | Recorded by ADR before staging; see `.decisions/ADR-001-stack.md`, `.decisions/ADR-002-model-provider.md`, `.decisions/ADR-005-firebase-auth.md` |

Changing a stack choice is a decision: record it in `.decisions/` and update this table.

## Repository structure

```
docs/Envoy/        specification (read-only for code tasks); router at docs/AGENTS.md
apps/mobile/       Flutter app — screens 01-09, theme tokens, Maestro flows
apps/server/       Fastify monolith (core, policy, retrieval, tools, model gateway) + worker entrypoint
apps/eval/         Evaluation harness — NFR-020, NFR-021, NFR-022 gate runs
.contracts/        frozen interfaces: C-### API + emitted entity schemas
.assets/           asset ledger (ASSETS.md) and generated asset files
.decisions/        ADR-### decision records
.github/           issue templates, PR template
```

## Area rules

Area rules live in the nearest `AGENTS.md`: any coding agent working in the area loads them.
Read the nearest `AGENTS.md` at or above the issue's `Own` paths. List them with
`git ls-files '*AGENTS.md'` or `find . -name AGENTS.md`.

## Work classes

Every task is exactly one class:

- `implement` — writes product code, assets, and configuration under the issue's `Own` paths.
- `verify` — writes test files and test configuration only, under the phase gate.
- `spec` — writes only under `docs/Envoy/`, governed by `docs/AGENTS.md`. Always executed in an isolated subagent.
- `asset` — writes asset paths only, governed by `.assets/AGENTS.md` and `.assets/ASSETS.md`.

## Build workflow

1. **Read the specification.** Resolve the `## Specification Map` and read the documents it names at
   plan level: scope, users, behavior, design, roadmap, architecture, data, interfaces, quality,
   risks, and any other purpose the map declares. The docs are the authority; recall is not.
2. **Adopt the roadmap.** Take the phases of the roadmap document the map names, in their order, as
   the build order. Do not re-sequence or re-group them. If the map names no roadmap or it is silent
   on order, raise a doc gap.
3. **Phase 0: Foundation.** Before any roadmap feature phase is implemented, Phase 0 (Foundation) must
   be drafted, executed, and verified. Foundation sets up:
   - manifests and lockfiles: root `package.json` + `pnpm-workspace.yaml` + `pnpm-lock.yaml`, `apps/mobile/pubspec.yaml`, `apps/server/package.json`, `apps/eval/package.json`, Docker PostgreSQL for local development;
   - Verified Git and GitHub infrastructure (remote repository configured, `phase` label created, `gh` CLI operational with sub-issues and blocked-by dependencies, and default branch protection enabled);
   - Verified commands (build, test, boot, lint in scripts or Makefile);
   - Root `README.md` updated with the verified build, test, lint, and run commands, and a badge only
     when the check it reports exists;
   - CI/CD workflow (`.github/workflows/ci.yml`) ensuring clean build and test runs;
   - Base test harness and verification boot check;
   - The theme and design tokens generated from the design document the map names when the map
     declares a design or screen purpose: every colour family and shade in both modes, the type scale
     per device class, spacing and sizing, radii, shadows, and component tokens; a token audit proves
     no screen inlines a value;
   - Operational and data baseline when declared: health check endpoint (`/healthz` or equivalent), structured logging, and base database connection and migration harness from the operations and data documents the map names;
   - Foundational assets: every `.assets/ASSETS.md` slot marked `Pending` that a Phase 1 screen renders, generated or imported from Stitch at its recorded path before the screen task closes.
   Roadmap feature phases (Phase 1..N) are strictly blocked by Phase 0.
4. **Confirm frozen contracts.** When interfaces exist, verify that every `.contracts/` file a task cites
   is `frozen` before feature tasks dispatch. Any interface modification requires an approved
   `change-request` issue.
5. **Draft the dispatch plan.** One phase issue for Phase 0 (Foundation) and one phase issue per roadmap
   phase from the phase template, each parented with child task issues from the task template.
   - **Declare the Phase Specification Slice:** In each phase issue, record the complete slice the
     phase delivers, using the purposes the specification map declares: behavior, design, screens,
     data, interfaces, analytics, quality, monetization, and any other purpose the phase covers. Cite
     the anchors the map defines; cite `C-###` when contracts exist.
   - **Decompose features across declared areas for parallel dispatch:** Slices features by area and frozen contract (`C-###`) so workers execute concurrently:
     - *Client & Presentation:* Tasks in client/UI areas map to the screen and design documents the map names, and to theme tokens, wired to frozen contracts (`C-###`). For CLIs, tasks map to commands, arguments, and terminal output.
     - *Services & Data:* Tasks in backend/service areas map to contract files (`.contracts/`), the data document the map names, and the quality document the map names.
     - *Model & Intelligence:* Tasks in AI areas map to model behaviors, prompt definitions, and golden-set evaluation bars.
     - *Unused surfaces:* Decompose only across surfaces the specification explicitly defines (e.g. no UI tasks for headless services).
   Every task carries `Depends on` — the issue numbers that must close first, or `none`. Tasks in different areas
   bound to a frozen contract run concurrently. Present the tree — phases, tasks, edges — and create nothing yet.
6. **Create the plan on agreement.** After the user agrees, create the `phase` label if it is missing
   (`gh label create phase`), then the phase issues in order with `gh issue create --label phase`, then
   each task with `gh issue create --parent <phase>`, then every dependency with
   `gh issue edit <n> --add-blocked-by <dep>`. Change the draft when the user asks.
7. **Ask about dispatch.** With the issues in GitHub, ask once whether to dispatch subagents or work
   them in this session. Follow Dispatch below.
8. **Gate each phase.** The gate is a `verify` task, parented to the phase and blocked by every other
   task in it. When those tasks are closed, verify the deliverable against the phase's full Specification
   Slice (contracts, acceptance criteria, screen completeness, schema migrations, telemetry events, and
   NFR budgets) and full regression suite. Close the phase issue only when the gate passes.

## Dispatch

The user decides who does the work. Once the plan exists, ask once whether to dispatch subagents or
work the issues in this session. Either answer is valid, the answer holds for the plan, and the user
can stop it at any point.

- **Draft, approve, then create.** The phase issues, the task issues, and their dependencies are a
  draft. Create them only after the user agrees, and change the draft when they ask.
- **The graph is the schedule.** A task is ready when it is in the lowest open phase and every issue
  blocking it is closed. Tasks with no edge between them may run at the same time and in any order.
  The parent phase groups its tasks; it does not order them.
- **A frozen contract is a precondition.** When interfaces exist, an issue whose `C-###` is not `frozen` is not ready, even
  with its blockers closed.
- **Subagent dispatch prompt.** When dispatching a subagent for a task, the subagent prompt is strictly
  the issue identifier:
  ```
  Issue: #<number>
  ```
  Never restate the issue description, acceptance criteria, or boundaries in the dispatch prompt. The
  subagent runs `gh issue view <number>` to read the task contract (`Class`, `Own`, `Depends on`,
  `Contract`, `Specification`, `Criteria`).
- **Task execution.** A worker focuses on its assigned issue, reads the nearest `AGENTS.md` at or above its
  `Own` paths and the documents it names, stays within its owned paths, and reports back upon completion.
- **Tasks are leaves.** Only a phase issue has sub-issues. Never nest a task under a task.
- **A phase issue is never dispatched.** It groups its tasks and parents the gate.
- **The coordinating session works too.** When the user keeps the work here, do it under the same
  dependency rule.
- **Spec task isolation.** When dispatching a `spec` task or resolving a `doc-gap`, always run it in an
  isolated subagent targeting `docs/`. Never execute spec tasks in an active implementation
  session.
- **The phase gate.** Verify the phase with a clean test and boot sweep against the criteria before
  closing the phase issue.

## In-flight feedback and defect triage

When the user points out a defect, missing behavior, or desired change in conversation—whether during an
active phase or after earlier tasks have closed—never jump directly into editing code. Impromptu edits bypass
verification, violate path boundaries, and create fragmented issue churn.

Follow this triage protocol:

1. **Inspect and trace first.** Before proposing a fix or opening an issue, inspect the relevant codebase,
   test suites, and specification. Identify the true root cause and trace all affected surfaces (client UI states,
   service endpoints, data models, contracts when present).
2. **Conduct a diagnostic interview.** Ask targeted, clarifying questions to establish complete intent:
   - Determine whether the feedback reflects an implementation bug against the existing specification or
     an intentional shift in product requirements.
   - Clarify edge-case behavior and inquire whether adjacent screens, commands, or workflows should follow
     the same pattern.
3. **Consolidate and propose the scope.** Synthesize the findings into a clear diagnosis. Present a single,
   comprehensive plan to the user rather than opening fragmented, symptom-by-symptom issues.
4. **Contract-first execution:**
   - For defects or implementation gaps against existing requirements: draft a `Class: fix` task parented
     to the active phase issue, establish exact `Own` boundaries, confirm with the user, create the issue,
     and dispatch.
   - For requirement shifts or new features: dispatch an isolated subagent under `docs/AGENTS.md`
     to update the specification under `docs/Envoy/` first, commit it separately, and then draft the
     implementation task(s).
   - For a boundary change (when contracts exist): file a `change-request` issue for the `C-###` and update
     its contract file before the application code.
   - For a data model change: update the data document the map names through a `spec` task under
     `docs/AGENTS.md` first. When the map's data purpose is a JSON Schema source, regenerate
     `.contracts/schemas/`; then update any contract that selects the changed property.

## Task contract

Every task is an issue from `.github/ISSUE_TEMPLATE/task.md`, parented to its phase issue, with:

- `Class` — implement, fix, refactor, verify, spec, asset, or chore.
- `Own` — the paths the task may write; everything outside `Own` is read-only. The nearest `AGENTS.md` at or above `Own` governs the work.
- `Depends on` — the issue numbers that must close first, or `none`. The issue's blocked-by links
  mirror this line; when they disagree, the issue body is the record and the coordinator fixes the
  links.
- `Contract` — the `C-###` it implements, or `none`.
- `Specification` - the purposes and anchors the specification map defines for this task: behavior, design, screens, data, interfaces, analytics, quality, or another declared purpose.
- `Criteria` - where the acceptance criteria live in the documents the map names.
  A screen task's `Criteria` names the screen's declared focus, its declared states, and the design
  direction the map names.

A task closes when its PR merges and the issue closes. There is no route file and no separate
delivery board.

## Contracts

`.contracts/` holds one file per interface, `C-###-<slug>.<ext>`, with one index row in
`.contracts/README.md`. The file format is the profile for its surface, and only the surfaces this
product ships exist. `.contracts/AGENTS.md` carries the profile table and the conformance command for
each.

A contract is a specification, not code: it states shape, transport, status codes, and guarantees, and
contains no behavior. Generated clients, stubs, types, and mocks are derived output that lives in the
consuming area. Entity properties come from the data document the map names; a contract never
redefines one.

`frozen` means both sides agree; `implemented` means it shipped and conforms; `frozen-revision-N`
means it changed after freezing. A change after `frozen` is a `change-request` issue and a PR that
updates both sides. Never deviate silently.

## Assets

`.assets/ASSETS.md` is the ledger: one section per asset family. The section carries the prompt block —
source, prompt, and variants — followed by the family's slot table (`Slot | File | Status`).
`.assets/AGENTS.md` is the asset area's manual and names the prompt skill. The user is the sole
authority on what exists and where; agents read the ledger and never invent a missing asset. Asset work
writes only the asset paths its issue owns.

## Definition of Done

A task is done when:

- the tests covering its behavior pass, and coverage percentage is never a gate;
- it conforms to the frozen contract;
- only its owned paths changed;
- all states and specifications assigned to the task are fully implemented;
- when the task renders a visual interface, every declared screen and state was rendered and viewed
  at each declared target, including the narrowest; the screen's declared focus owns the first view,
  the narrowest target carries only its declared content, each control sits with the content it acts
  on and never beside an unrelated control, the composition stays simple rather than boxed into
  modules, and visible copy is short and uncluttered;
- no placeholder, stub, or `TODO` remains;
- the build and boot still work;
- user-facing copy reads as human-written, concise, and free of repeated or filler text.

A phase is done when its gate task passes and the phase issue closes.

## Verification

A phase is verified after all its tasks are done.

Inputs: the phase's tasks, `.contracts/`, the acceptance criteria those issues name,
the parent phase's Specification Slice, the quality bar in the quality document the map names, the
nearest `AGENTS.md` for each area the phase touched, and the commands in this file.

1. Build the deliverable the way it ships and boot it. A green suite is not proof it runs; the build
   and the boot are. On failure, report the log.
2. Run the full suite, not the slice.
3. Write the integration, end-to-end, and acceptance tests the criteria require. Unit tests belong to
   the implementers; never duplicate one at another layer.
4. Verify behavior against the criteria and contracts.
5. Verify screen completeness when the map declares a design or screen purpose: confirm that all
   declared screen states (empty, loading, error, submitting, success) are implemented and functional
   rather than stubbed.
6. Verify appearance when the map declares a design or screen purpose: render every declared screen
   and state at every declared target, including the narrowest. Judge each against the screen's
   declared focus, the UI area's target-window, element-fitness, composition and craft rules, and the
   design direction the map names. Report what reads wrong — hierarchy, a control positioned away
   from the content it acts on or beside an unrelated control, a boxed-up modular layout, spacing,
   type, colour, depth, overflow, copy that is too long or repeated, a missing state treatment, or
   content that should be dropped at a narrower target — with the screen, state, and target.
7. Verify telemetry when the map declares an analytics purpose: confirm that declared events fire with
   schema-valid payloads during user flows.
8. Verify quantitative NFRs from the quality document the map names: test password hashing standards,
   session TTLs, rate limits, and latency budgets.
9. When the product has model-backed behavior, run the golden set against the pinned model, compute
   the metric, and compare it to the quality anchor the map defines. Report the metric, sample size,
   pass rate, and failing cases.
10. Treat placeholders, stubs, `TODO`s, and "just for now" shortcuts as Definition-of-Done failures.
11. Report each failure with file/line and expected vs actual. Never fix it.

Write only test files and test configuration; feature code is read-only. Never tune a threshold or
the evaluation set to make a run pass. Never disable the build check to reach a green gate. If a
requirement has no acceptance criterion, report a doc gap; do not invent the test. Behaviour is
verified by tests; appearance is verified by the rendered screen. Judge appearance against the stated
criteria, not taste.

## Git and GitHub

- `main` is protected. Work on a short-lived branch and open a PR.
- Branch naming: `<class>/<issue-number>-<slug>` where `<class>` matches the task class (`implement`, `fix`, `refactor`, `verify`, `spec`, `asset`, `chore`), `<issue-number>` is the GitHub issue number without `#`, and `<slug>` is a short kebab-case description or spec anchor (e.g. `implement/12-feat-001-auth`, `fix/45-session-ttl`, `verify/60-phase-0-gate`).
- Conventional Commits. Commits link the spec and the issue: cite the anchor the specification map defines (for
  example `FEAT-###` when the docs use feature IDs), and `Fixes #<n>`.
- Commit only the paths the issue owns. Never `git add -A`.
- A PR carries the issue number, the `C-###` it conforms to (when contracts exist), and the checks run.
- A phase issue closes only after its gate task passes.
- Sub-issues and dependencies need GitHub CLI 2.94.0 or newer: `--parent`, `--add-sub-issue`, and
  `--blocked-by`.
- Single-repository topology: specification and code share this repository. Spec changes are committed here with a `docs(envoy):` prefix from an isolated spec subagent; coding tasks never write under `docs/`.

## Decisions

`.decisions/ADR-###-<slug>.md`, one decision per file, append-only. A decision records the choice,
the reason, and the consequences. Supersede a decision with a new file; never rewrite an accepted
one.

## Commands

| Command | Runner | Purpose |
|---|---|---|
| `pnpm install` | pnpm | Install workspace dependencies (TypeScript areas) |
| `flutter pub get` (in `apps/mobile`) | Flutter | Resolve the mobile app's packages |
| `pnpm --filter @envoy/server dev` | pnpm / Fastify | Run the Core Service and worker locally |
| `flutter run` (in `apps/mobile`) | Flutter | Run the mobile app on a device or emulator |
| `pnpm --filter @envoy/server build` | pnpm | Build the server |
| `flutter build apk` / `flutter build ios` (in `apps/mobile`) | Flutter | Build the mobile app |
| `pnpm --filter @envoy/server test` | Vitest | Server unit and integration tests |
| `flutter test` (in `apps/mobile`) | Flutter | Mobile unit and widget tests |
| `pnpm --filter @envoy/eval run eval` | eval harness | Run the NFR-020, NFR-021, NFR-022 evaluation gate |
| `pnpm --filter @envoy/server lint` and `pnpm --filter @envoy/server typecheck` | ESLint / tsc | Server lint and types |
| `flutter analyze` (in `apps/mobile`) | Flutter | Mobile analysis |
| `pnpm --filter @envoy/server contracts:lint` | Redocly (pinned) | Lint the HTTP/JSON contract (bare `npx @redocly/cli` does not resolve inside the pnpm workspace) |

Root scripts and CI wiring for these commands are created and verified in Phase 0; until then the
per-area commands above are the canonical targets Phase 0 must wire.

## Boundaries

- Never write under the specification path from an implementation task.
- Never invent a requirement. A missing answer is a doc gap.
- Never log or commit secrets, tokens, or unmasked identity.
- Never tune a test, threshold, or evaluation set to make a run pass.
- Never add a markdown document where inline documentation is enough.
- In durable code comments and tests, cite the anchors the specification map defines, or `C-###` when
  contracts exist. Commits and PRs link the spec and the GitHub issue.
