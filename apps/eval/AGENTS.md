# apps/eval

This file is authoritative for work in this directory and its subdirectories. Root
`AGENTS.md` is the coordinator's manual: read it for repository-wide workflow, dispatch,
and verification gates.

## Scope

`apps/eval` and its subdirectories: the Evaluation Harness release-tooling package that
runs the NFR-020, NFR-021, and NFR-022 evaluation sets and deterministic policy, approval,
header, and validator checks against the pinned Model Gateway and reports pass/fail with
measured cost per feature to the release gate. The issue's `Own` paths are binding;
everything outside `Own` is read-only.

## Structure

- `package.json` — the `@envoy/eval` manifest in the pnpm workspace (Phase 0 creates it);
  it owns all dependencies, the `test` and `eval` scripts, and version pins. Never list
  packages in `AGENTS.md` or elsewhere in this package.
- `src/` — TypeScript harness code on the workspace-pinned Node LTS. `src/cli.ts` wires
  case loading, gateway calls, scorers, and reporting; keep it thin.
  - `src/gateway/` — Model Gateway client, pinned-model assertion, and the deterministic
    mocked gateway used for local/dev runs.
  - `src/scorers/` — deterministic policy, approval, header, and structured-proposal
    validators, plus the interface that feeds rubric and human review for NFR-020.
    Rubric judging stays independent of the generation path under test.
  - `src/report/` — per-case recording, per-feature aggregation, measured-cost accounting,
    and Relational Store persistence of evaluation records.
- `cases/` — versioned evaluation sets as data only, with stable case IDs. Scoring logic
  never lives in case data. Feature, prompt, and model work treats this directory as
  read-only (see Discipline).
- `test/` — harness unit tests mirroring `src/`; shared fixtures in `test/fixtures/`.
  Tests run offline against the mocked gateway only.
- The workspace root `.env` (template: root `.env.example`) is the single documented
  environment source; the CLI loads it when present and process environment values win.
  `.env`, package-local env files, and local run output under `out/` stay git-ignored and
  are never treated as release records.
- Place new work by role: a new deterministic check goes in `src/scorers/` with its test
  in `test/scorers/`; new gateway behavior goes in `src/gateway/`; a new evaluation set
  goes in `cases/`.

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

- **Verifier separation:** Treat `cases/`, rubrics, thresholds, and cost ceilings as
  read-only to feature, prompt, and model work. Never tune a case, threshold, rubric, or
  ceiling to make a run pass; fix the feature path, or raise a `doc-gap` when the
  specification itself is wrong.
- **Pinned-model gate:** Run the gate before release and before any model, prompt, or
  policy change ships. Before a gate run, confirm through the Model Gateway that the
  provider, exact model/version, and decoding settings match the pin recorded for the run,
  and record that identity with the prompt versions under test on every result. On pin
  mismatch, substitution, or a mocked/unpinned model, abort and fail — never record a
  pass. Any pin or prompt change invalidates prior results and requires a rerun.
- **Gateway-only model access:** Reach models only through the Model Gateway. Never call a
  foundation provider directly, embed provider credentials, or add provider packages to
  this package; the mobile app holds no provider credentials either. Configuration comes
  from the single documented environment source; secrets never enter code, cases, logs, or
  results.
- **Verbatim, per-case reporting:** Record every case outcome with its case ID, expected
  vs. actual result, the verbatim failure reason, and measured cost; aggregate pass/fail
  and cost per feature — FEAT-003/NFR-020, FEAT-005/NFR-021, FEAT-008/NFR-022 — for the
  release gate. Refusals, timeouts, and malformed or unusable outputs fail the case under
  the governing feature fallback; never skip a case, retry it into a pass, or soften the
  report.
- **Boundary validation:** Validate case inputs, gateway responses, structured proposals,
  agent-name headers, and action parameters against their contracts at harness entry,
  before scoring; cite `FEAT-###`/`NFR-###` anchors in code and tests. Invalid output is a
  failing case with the validation error recorded verbatim, not a harness crash.
- **Deterministic, offline tests:** Run harness tests only against the mocked gateway with
  recorded responses — offline, fast, and repeatable. Live pinned-model calls belong only
  to gate execution; deterministic policy, header, and validator checks never depend on a
  model call.
- **Release-artifact integrity:** Persist evaluation cases and results to the Relational
  Store as release artifacts, reached only through the server's Model Gateway path, with
  synthetic data only — never production personal data. Write idempotently so a rerun
  cannot duplicate or overwrite a recorded result, and keep toolchain and dependency
  versions pinned in the workspace lockfile so gate runs reproduce exactly.

## Checks

- Harness unit tests (offline, mocked gateway): `pnpm --filter @envoy/eval test`
- Full NFR-020/021/022 gate execution against the pinned model: `pnpm --filter @envoy/eval run eval`

## Definition of Done

- The tests this area owns pass; every test can fail for a real defect.
- Checks run cleanly with no unresolved stubs or TODOs.

## Report

- Report the issue number, the files changed, and the commands run with their results.
