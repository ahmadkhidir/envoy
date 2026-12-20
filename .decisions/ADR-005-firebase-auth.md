# ADR-005: Identity provider pin (Firebase Auth)

- Status: Accepted
- Date: 2026-12-20
- Supersedes: the auth-provider deferral in ADR-001 (cloud region remains deferred there)

## Context

ADR-001 deferred the OIDC auth provider pin to before staging. Phase 1 shipped sign-in against a
dev seam (`AUTH_MOCK_PROVIDER` mock verifier, explicitly dev/test-only), and the owner directed
real implementation with no mock behavior in app paths. A concrete provider is therefore needed
now for the C-001 sign-in flow (`{email, providerAccessToken}`) and FEAT-001 provisioning.

## Decision

- Provider: Firebase Auth. The mobile app signs the owner in with Firebase Auth (email/password
  and provider sign-in via the Firebase SDKs) and sends the Firebase ID token as
  `providerAccessToken` on C-001.
- Server verification is real and cryptographic, with no mock seam: verify the ID token against
  Google's Secure Token JWKS (`securetoken@system.gserviceaccount.com`), checking signature,
  `iss` = `https://securetoken.google.com/<FIREBASE_PROJECT_ID>`, `aud` = project id, expiry, and
  deriving `externalSubjectId` from `sub` and email from the verified `email` claim. Envoy's own
  revocable server sessions (NFR-017) remain the authorization session layer above it.
- The Firebase project id is configuration (`FIREBASE_PROJECT_ID`), never a committed secret.
  App configuration files (`google-services.json`, `GoogleService-Info.plist`,
  `firebase_options.dart` via FlutterFire CLI) are committed when the owner creates the Firebase
  project; until then code compiles and tests verify tokens with locally signed real JWTs against
  a local JWKS fixture (real signature verification, test keys only).
- Firebase Auth is the identity service only. It does not pin the cloud/hosting region, which
  stays deferred per ADR-001.

## Consequences

- The `AUTH_MOCK_PROVIDER` seam from Phase 1 is removed in Phase 2; there is no mock acceptance
  path in server code. Tests mint real signed tokens with a local keypair.
- Account provisioning (FEAT-001) keys off the verified Firebase `sub`; email change handling at
  the provider is a Phase 2 server criterion (verified email claim must match or the account
  binding is rejected, never silently re-bound).
- Processor note: Firebase Auth is a Google processor for EU/US personal data. Before staging
  holds real personal data, record the processor/DPA review alongside ADR-003's retention review
  (same staging gate; no separate approval needed from this ADR).
- Exit path: the verifier is issuer-configurable behind the C-001 contract shape, so a future
  provider change is a verifier + mobile SDK swap, not a contract change.
