# ADR-003: Retention processor review (OpenCode Go, Muse Ember 1.1)

- Status: Accepted
- Date: 2026-12-20
- Satisfies: the processor-review condition in ADR-002 (condition 2), for the
  scope decided below

## Context

ADR-002 pinned OpenCode Go `muse-ember-1.1` conditionally: before staging
holds EU/US personal data, a processor review of the provider's retention
must confirm it against NFR-023/NFR-024, with retention recorded as a known
processor term rather than assumed away. This ADR is that review. It records
engineering findings against the published processor terms; it is not a
legal determination, which remains with the Trust and Safety Handler named
as owner of the NFR-023/NFR-024 drills in `docs/Envoy/nfr.md`.

Evidence checked 2026-12-20 against the OpenCode Go documentation (Privacy
section and model metadata at `https://opencode.ai/inference/go/v1/models`)
and Meta's Model API Model Designation and Geographic Use Policy (last
updated 2026-12-17):

- **Retention and training:** Muse Ember 1.1 prompts and completions are not
  used to train models, and request data is retained for 30 days. The model
  metadata agrees (`training: false`, `zdr: false`): this is a fixed
  retention window, not zero-retention, and no early-deletion mechanism is
  published.
- **Geographic scope:** availability is limited to regions permitted by
  Meta's Geographic Use Policy. Muse Ember 1.1 is a Standard model with no
  model-specific exclusions; the policy's Restricted Territories list
  (including China including Hong Kong and Macau, Russia, Iran, and
  others listed there) contains no EU or US jurisdiction, so the EU/US
  launch regions contemplated by `docs/Envoy/architecture.md` are within
  the permitted scope. The policy also reserves Meta's right to enable or
  restrict access in any jurisdiction at its sole discretion, so permitted
  scope must be re-checked at region pinning and launch.

Deletion implications against the privacy requirements:

- **NFR-023 (GDPR) and NFR-024 (CCPA/CPRA):** erasure and deletion duties
  apply immediately inside Envoy, but a deletion or erasure request cannot
  purge the processor's copy before its 30-day retention expires. The
  processing record and owner-facing transparency must therefore name the
  processor, its 30-day retention, and no-training term rather than claim
  zero retention or same-day processor purge. Copy expiry also bounds the
  commitment: once Envoy stops sending a subject's data, the newest
  processor copy is at most 30 days old, which fits the 30-day completion
  targets for access and deletion requests in `nfr.md` — provided no
  provider calls for that subject happen after the request, and expiry is
  tracked from the recorded call timestamps (ModelUsageRecord).
- **NFR-032 (confirmed memory), NFR-030 (session content), NFR-031 (thread
  content):** deletion takes effect for later sessions immediately, because
  Envoy removes the deleted material from retrieval context at deletion
  time; the processor's residual copy is never fed back into later context.
  What lags is only the processor-side purge, by at most the retention
  window from the last call that included the data.
- **Compensating limits:** the gateway sends only the bounded context the
  caller assembled (current session plus confirmed carried data), never
  credentials or secrets, and identifies the conversation to the provider
  by session/thread correlation identifier only (ADR-002). That identifier
  is processor-visible metadata and belongs in the processing record.

## Decision

- **GO** for development and for staging carrying synthetic or anonymized
  test data only (the staging definition in `architecture.md`), with the
  deterministic mock gateway as the default outside an explicit live flag.
- **NO-GO** for staging (or any non-production environment) holding real
  EU/US personal data, and for production personal data, until all of the
  following exist:
  1. The processing record and privacy disclosures are updated to name
     OpenCode Go/Meta as processor, the 30-day retention and no-training
     terms, and the geographic scope (evidence for NFR-023/NFR-024).
  2. A deletion drill passes (NFR-023, NFR-024, NFR-032) showing Envoy-side
     deletion, no post-request provider calls for the subject, and
     processor-copy expiry tracked from ModelUsageRecord timestamps.
  3. The single beta region is pinned by a later ADR (the ADR-001 deferral)
     and checked against Meta's Geographic Use Policy at pinning time, with
     end users outside the Restricted Territories.
  4. The other ADR-002 conditions remain in force and unwaived: the
     NFR-020/NFR-021/NFR-022 evaluations pass against this exact model
     version, and usage-limit monitoring with alerts is in place.

## Consequences

- Retention is recorded as a known processor term (ADR-002 condition 2 is
  satisfied as a review for the GO scope above; the NO-GO scope stays gated
  on the four items until they are evidenced).
- Re-review triggers: any change to retention length, training use, or
  geographic policy; the beta-region pin; a model re-pin; or a failed
  deletion drill. A restriction covering the beta region, or a retention
  change that breaks the 30-day deletion bound, pauses personal-data
  traffic under the feature fallbacks pending a new decision — never an
  unpinned substitute model (ADR-002).
