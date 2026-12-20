# ADR-002: Model provider and pinned model (OpenCode Go, Muse Ember 1.1)

- Status: Accepted
- Date: 2026-12-20
- Supersedes: the model-pin deferral in ADR-001 (cloud region and auth provider remain deferred there)

## Context

Architecture.md requires one economical pinned model for FEAT-003, FEAT-005, and FEAT-008, selected
and recorded before the NFR-020/NFR-021/NFR-022 evaluations, with no unpinned substitution in
production. It names OpenCode Go as a candidate only if its production terms, pricing, and limits fit.

Evidence checked 2026-12-20 against the Go model metadata endpoint
(`https://opencode.ai/inference/go/v1/models`) and the Go documentation:

- Muse Ember 1.1 (`muse-ember-1.1`, canonical `meta/muse-ember-1.1`): input $0.07 / output $0.35
  per 1M tokens, cache read $0.002 / 1M; 1,048,576-token context, 270,000-token output limit;
  structured output and tool calls supported. At those prices a typical model step costs well under
  the NFR-020 ($0.05), NFR-021 ($0.10), and NFR-022 ($0.05) per-step ceilings by two orders of
  magnitude, so price fits with wide margin even as usage grows.
- Go is a subscription ($10/month) whose shared allowance is denominated in token value: $60/month
  on Go ($240 on Go Plus), with the 5-hour window at 20% of monthly and the weekly window at 50%.
  At beta scale (500 accounts, NFR-006) the $60 allowance covers the expected step volume by a wide
  margin; balance fallback covers overages until a tier change.
- Data terms: no training on prompts/completions, but 30-day retention (not zero-retention) and
  availability limited to regions permitted by Meta's Geographic Use Policy (EU and US launch
  regions are permitted). Go traffic is monitored and documented as designed for coding-agent
  clients; applications calling the Go inference API directly are a documented integration path.

## Decision

- Provider: OpenCode Go (inference API). Model: Muse Ember 1.1, pinned version
  `muse-ember-1.1` for FEAT-003, FEAT-005, and FEAT-008, behind the Model Gateway in `apps/server`.
- Integration: AI SDK (`@ai-sdk/openai`) against the OpenAI Responses API at
  `https://opencode.ai/inference/go/openai/v1`. The server sends its own user-agent and a stable
  per-conversation session identifier correlated with the owner session / friend thread. The
  embedded `@opencode/sdk` agent host is rejected: it is a coding-session harness (worktrees,
  tools, plugins), the wrong shape for completion/negotiation calls.
- Plan: Go ($10/month, $60 allowance) with workspace-balance fallback enabled. The API key lives in
  the Secrets Store, is read only by the Model Gateway for the owning owner's actions, and never
  reaches the mobile app (architecture.md: the app holds no model provider credentials).
- The pin is conditional on the existing gates, which this ADR does not waive:
  1. NFR-020, NFR-021, and NFR-022 evaluations pass against this exact model version before
     production agent traffic (architecture.md model gate).
  2. Before staging holds EU/US personal data, a processor review of the 30-day retention confirms
     it against NFR-023/NFR-024 (GDPR/CCPA duties, deletion propagation); retention is recorded as a
     known processor term, not assumed away.
  3. Usage limits are monitored via the Go usage endpoint with alerts before allowance exhaustion;
     exhaustion pauses agent actions under the feature fallbacks — never an unpinned substitute.

## Consequences

- Model Gateway cost recording (ModelUsageRecord) now has its provider/modelVersion values:
  `opencode-go` / `muse-ember-1.1` (as reported by the Go models endpoint).
- Re-pin triggers: evaluation failure at this version, model retirement or version bump, terms or
  retention changes that fail condition 2, or sustained allowance exhaustion at beta scale. Any
  re-pin reruns the NFR-020/NFR-021/NFR-022 evaluations per architecture.md.
- Go Plus ($40/month, $240 allowance) is the pre-approved escalation if 5-hour/weekly windows bind
  during the beta; that escalation is an operational change, not a re-pin.
