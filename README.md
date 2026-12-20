# Envoy

Your personal agent coordinates with friends' agents, inside rules you set.

## Overview

Envoy is a mobile social app where every person has a personal agent that talks to friends'
personal agents and acts for its owner under rules the owner sets: negotiating plans, answering
routine questions, and carrying out confirmed actions in connected accounts, with approvals and a
complete action log the owner can inspect.

## Project structure

```
docs/Envoy/        specification (read-only for code tasks)
apps/mobile/       Flutter app — screens 01-09
apps/server/       Fastify monolith (core service) + queued worker
apps/eval/         Evaluation harness for the model quality gate
.contracts/        frozen API contract and entity schemas
.assets/           asset ledger and generated assets
.decisions/        decision records
```

## Specification

The product specification is the source of truth for what to build: [`docs/Envoy`](docs/Envoy).
The rendered UI design lives in Stitch project `2559229289860396007`
(https://stitch.google.com/projects/2559229289860396007): it governs screen composition and
component appearance, while the specification's design document governs tokens, screens, states,
and fonts.

## Development

The repository is scaffolded; application manifests, toolchains, CI, and the verified build/test
commands land in Phase 0 (Foundation & Tooling), which blocks all roadmap feature work. The
canonical command targets are listed in [`AGENTS.md`](AGENTS.md) under Commands.

Agent rules live in [`AGENTS.md`](AGENTS.md); read the nearest file at or above the paths you change.

## Status

Pre-release scaffold. Specification and coordination files are in place; no application code exists
yet. Next step is Phase 0: Foundation & Tooling.
