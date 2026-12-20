# ADR-004: Mobile client infrastructure packages (routing, state, HTTP, token storage)

- Status: Accepted
- Date: 2026-12-20

## Context

Phase 0 shipped route shells with infrastructure hand-rolled in the
mobile app: manual `onGenerateRoute` path parsing in
`lib/routing/app_routes.dart`, screen-local `setState` plumbing for
server state, and no HTTP client or token persistence at all.
Issue #26 (screens 01 and 04 wired to the frozen contracts
C-001..C-016, C-052) is the first task that needs real routing with
path parameters, reactive auth/friendship/group state, an HTTP
client with bearer injection and contract-error mapping, and
durable session-token storage (NFR-015, NFR-017). The owner
directed adopting established Flutter packages instead of
hand-rolling this infrastructure, scoped to
`apps/mobile/pubspec.yaml` (dependencies), `lib/routing/**`, and a
new `lib/data/client/**`.

## Decision

Adopt the following exact package versions (resolved in
`apps/mobile/pubspec.lock` on Flutter 3.50.3 / Dart 3.14.3):

| Package | Version (pubspec constraint) | Area / role |
|---|---|---|
| `go_router` | 18.2.1 (`^18.2.1`) | Declarative routing in `lib/routing/app_routes.dart`: exactly the nine spec routes (`/sign-in`, `/sessions`, `/sessions/:id`, `/friends`, `/threads/:id`, `/agent-controls`, `/memory`, `/approvals`, `/action-log`), `MaterialApp.router`, typed path parameters for `:id`, unknown paths to the sign-in gate |
| `flutter_riverpod` | 3.5.0 (`^3.5.0`, riverpod 3.5.0) | State in `lib/data/client/providers.dart`: `AsyncNotifierProvider`s for auth/session (`authSessionProvider`), friendships (`friendshipsProvider`), and friend groups (`friendGroupsProvider`), plus provider overrides as the test seam |
| `dio` | 5.11.1 (`^5.11.1`) | HTTP in `lib/data/client/dio_envoy_api.dart`: base URL from `--dart-define=ENVOY_API_BASE_URL` (dev default `http://localhost:3000`), an auth interceptor injecting the bearer token and performing one C-002 refresh-and-retry on 401, and mapping of the contract `{code, message}` error envelope onto the generated `ApiError` fields |
| `flutter_secure_storage` | 11.2.0 (`^11.2.0`) | The only token persistence (`lib/data/client/session_store.dart`): access/refresh tokens and account id in platform secure storage, memory-first for the Dio interceptor, restored at startup. Never SharedPreferences or plain files |

Rationale, per package:

- **go_router** replaces hand-parsed route strings with a
  declarative, type-safe route table whose `:id` parameters match
  the screen inventory; deep links and `context.go`/`context.push`
  give the navigation map one mechanical expression.
- **flutter_riverpod** gives auth session and server queries
  (friendships, groups) one observable source of truth with
  loading/error/offline values the screens render, instead of
  per-screen `setState` bookkeeping. Reloads use the notifier
  `update` path so cached data stays readable offline.
- **dio** is the standard Flutter HTTP client with the interceptor
  model the C-002 refresh contract needs (inject, refresh once,
  retry with the rotated token), a fakeable `HttpClientAdapter`
  for transport tests, and JSON/error handling aligned to the
  contract envelope.
- **flutter_secure_storage** is the platform keychain/keystore
  API; NFR-015 requires short-lived credentials with no secrets
  sitting in plain client storage, and this is the only store the
  app uses for tokens.

## Consequences

- `apps/mobile/pubspec.yaml` gains the four dependencies above
  (and their transitive pins in `pubspec.lock`); the asset/font
  registration is unchanged.
- Manual routing parsing (`onGenerateRoute`) is deleted;
  navigation calls use go_router (`context.go`/`context.push`).
- The `EnvoyApi` surface in `lib/data/client/envoy_api.dart` is
  implemented once by `DioEnvoyApi`; screens consume Riverpod
  providers, never the Dio instance directly.
- The #6-generated Dart models under `lib/data/models/` and
  `lib/data/operations.dart` are unchanged: the Dio client maps
  responses through their `fromJson` factories and requests
  through their `toJson` shapes, so the contract remains the
  single shape authority.
- Widget tests override providers (fake `EnvoyApi`, in-memory
  token storage) instead of touching platform channels; the
  secure-storage channel is exercised only on device.
- Future phases (FEAT-003..FEAT-010 screens) extend the same
  providers pattern rather than adding new hand-rolled plumbing;
  changing any of these pins is a new ADR superseding this one.
