# Envoy

[![CI](https://github.com/ahmadkhidir/envoy/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/ahmadkhidir/envoy/actions/workflows/ci.yml)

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

Prerequisites: Node 24 LTS (the root `package.json` pins pnpm 9.15.9 via `packageManager`, so
Corepack picks it up), Flutter on the stable channel (CI pins 3.50.3, the version the baseline
was verified with), and Docker for the local PostgreSQL used by the server and the boot smoke
check. Copy [`.env.example`](.env.example) to `.env` at the repository root — the one
environment file for the whole workspace, loaded by both the server and the evaluation
harness (git-ignored); the local defaults match `docker-compose.yml` and are throwaway
development values only.

Install dependencies once (the Flutter step runs in `apps/mobile`):

```
pnpm install --frozen-lockfile
flutter pub get            # in apps/mobile
docker compose up -d       # local PostgreSQL, needed by the server commands below
```

The root `package.json` scripts mirror the canonical per-area commands in
[`AGENTS.md`](AGENTS.md) exactly; either form works. The commands listed here are the ones
verified locally and in CI:

```
pnpm build:server          # pnpm --filter @envoy/server build
pnpm lint:server           # pnpm --filter @envoy/server lint
pnpm typecheck:server      # pnpm --filter @envoy/server typecheck
pnpm test:server           # pnpm --filter @envoy/server test
pnpm build:eval            # pnpm --filter @envoy/eval build
pnpm test:eval             # pnpm --filter @envoy/eval test (offline mock gateway)
pnpm eval:run              # pnpm --filter @envoy/eval run eval (mock skeleton run)
pnpm analyze:mobile        # flutter analyze (in apps/mobile; see note below)
pnpm test:mobile           # flutter test (in apps/mobile)
pnpm contracts:lint        # Redocly lint of .contracts/api/openapi.yaml (C-001..C-052)
pnpm boot-smoke            # builds + boots the server, checks /healthz, launches the app shell
```

Two notes on the list above. The contract lint runs the lockfile-pinned Redocly from the
server workspace rather than the `npx @redocly/cli` profile form in `.contracts/AGENTS.md`:
inside this pnpm workspace `npx` resolves the binary from the root, where it is not installed,
and fails, while the pinned script lints the same file deterministically. And `flutter analyze`
on the pinned SDK reports info-level `deprecated_member_use` notices for
`package:flutter/material.dart` across the app (no warnings or errors); the root script passes
`--no-fatal-infos` so those framework deprecation infos stay visible without failing the gate.
Warnings and errors still fail.

To run the apps locally (not part of CI): `pnpm dev:server` starts the server with hot reload
once PostgreSQL is up — `GET /healthz` answers on port 3000. `pnpm dev:mobile` runs the Flutter
app on a connected device or emulator. CI proves the mobile shell boots via the launch widget
test inside `boot-smoke` instead of building for a device.

### Connected-account OAuth setup (FEAT-008, C-045, ADR-007)

Connecting Google or Microsoft email/calendar accounts uses `flutter_appauth` in the system
browser (authorization code + PKCE). The mobile app sends the authorization code, PKCE
`codeVerifier`, and `redirectUri` to the Core Service (`POST /connected-accounts`, C-045); the
Core Service exchanges them server-side with the provider and keeps the tokens only in the
Secrets Store (NFR-015).

Server provider variables live in the root `.env` (template [`.env.example`](.env.example)),
never on the device:

- Google: `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET`
- Microsoft: `MICROSOFT_CLIENT_ID`, `MICROSOFT_CLIENT_SECRET`, optional
  `MICROSOFT_TENANT_ID` (default `common`)
- Stripe purchases: `STRIPE_SECRET_KEY`, optional `STRIPE_PAYMENT_METHOD_ID`
- Optional shared local secret store: `SECRETS_STORE_PATH`

A missing provider client id/secret fails the connect request fast naming the variables. The
exact redirect URI used for each authorization is carried in C-045's required `redirectUri`
property and sent unchanged to the provider token endpoint; the legacy
`GOOGLE_REDIRECT_URI`/`MICROSOFT_REDIRECT_URI` entries in `.env.example` are not used for the
token exchange.

Mobile public client configuration is passed at build/run time with `--dart-define`:

```
flutter run \
  --dart-define=ENVOY_GOOGLE_OAUTH_CLIENT_ID=<google-public-client-id> \
  --dart-define=ENVOY_MICROSOFT_OAUTH_CLIENT_ID=<microsoft-public-client-id> \
  --dart-define=ENVOY_OAUTH_REDIRECT_URI=com.example.mobile:/oauthredirect
```

Register the same redirect URI in the Google and Microsoft developer consoles. The platform
registration in this repository is:

- Android: `applicationId`/`namespace` `com.example.mobile`; `appAuthRedirectScheme`
  manifest placeholder `com.example.mobile`; `net.openid.appauth.RedirectUriReceiverActivity`
  registered for scheme `com.example.mobile` in
  `apps/mobile/android/app/src/main/AndroidManifest.xml`
- iOS: bundle identifier `com.example.mobile`; `CFBundleURLTypes` URL scheme
  `com.example.mobile` (and `CFBundleURLName` `com.example.mobile`) in
  `apps/mobile/ios/Runner/Info.plist`
- Redirect URI: `com.example.mobile:/oauthredirect` (scheme `com.example.mobile`, path
  `/oauthredirect`)

If a client id or the redirect URI define is missing, Screen 06 shows an explicit setup-error
state naming the missing variables and makes no connect request; there is no fake success path.

## CI

[`.github/workflows/ci.yml`](.github/workflows/ci.yml) runs on every pull request and on pushes
to `main`, in four jobs: **Server** (build, lint, typecheck, and tests for the server, plus the
eval harness build, typecheck, and offline tests), **Mobile** (`flutter pub get`, analyze, and
tests on Flutter 3.50.3 stable), **Contracts** (Redocly lint), and **Boot smoke** (server
build and boot against a PostgreSQL service, `/healthz` check, mobile shell launch). All four
jobs are required status checks on `main`, so a red run blocks merging. The rule is non-strict:
a pull request branch does not have to be updated onto the latest `main` for its own green run
to count. (Issue #2 originally probed branch protection as unavailable on this repo's plan and
recorded no required checks; the repository is public now, protection exists, and these four
jobs are the required contexts.)

Agent rules live in [`AGENTS.md`](AGENTS.md); read the nearest file at or above the paths you change.

## Status

Phase 0 (Foundation & Tooling) is in progress: the workspace manifests, server baseline
(boot, `/healthz`, Drizzle/PostgreSQL, migrations, pg-boss queue), mobile baseline (nine route
shells, branding tokens, embedded fonts), contract derivations, model gateway client, and test
harnesses are merged, and CI with the root scripts lands with this change. The Phase 0 gate
(issue #11) closes the phase once every foundation task is verified together. Roadmap feature
work (Phase 1) starts after that.
