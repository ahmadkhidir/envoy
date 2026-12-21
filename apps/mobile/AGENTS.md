# apps/mobile

This file is authoritative for work in this directory and its subdirectories. Root
`AGENTS.md` is the coordinator's manual: read it for repository-wide workflow, dispatch,
and verification gates.

## Scope

This area covers the `apps/mobile/` directory and its subdirectories: the Flutter
iOS/Android app, Dart code, assets, tests, and Flutter platform scaffolding. The
issue's `Own` paths are binding; everything outside `Own` is read-only.

## Structure

Greenfield area: this file declares the area before code exists. Phase 0 creates the
manifest and platform scaffolding; place all later work in the layout below.

- `pubspec.yaml` — the area manifest and the only place package choices are recorded;
  never name a third-party package in this file. Phase 0 creates it.
- `lib/main.dart` — app bootstrap only. Root widget, theme application, and router
  hosting live in `lib/` beside it, kept out of feature folders.
- `lib/theme/` — design tokens generated from `docs/Envoy/branding.md` (light and
  dark) and the Flutter themes built from them. This is the sole source of raw
  colour, spacing, type, radius, shadow, and motion values for UI code.
- `lib/routing/` — the declarative Flutter route table and entry guards. Routes are
  exactly those the inventory and navigation map in `docs/Envoy/screens.md` declare;
  never invent a destination.
- `lib/features/` — one folder per screen destination, named after the screen the
  inventory links. The screen widget, its screen-local state, and widgets used by
  only that screen live in its folder.
- `lib/shared/` — components reused across screens: the component library items in
  `docs/Envoy/screens.md`, shared sheets, cards, lists, feedback, and the agent
  activity motion panel. A component starts screen-local in `lib/features/` and
  moves here only when a second screen uses it.
- `lib/data/` — the client for the Core Service only (see Mobile App in
  `docs/Envoy/architecture.md`), implementing the frozen mobile-to-core contracts in
  `.contracts/` with generated types living in this area: request/response mapping
  and cached read views for offline display. It holds no model provider credentials
  and no connected-account secrets.
- `lib/l10n/` — externalized user-facing strings. Format dates, numbers, and
  currency (amounts, spend limit) through platform locale APIs; never concatenate
  sentences for translation.
- `assets/` — embedded fonts, Lucide icons, declared illustrations, and motion
  assets named by the screen documents and `branding.md`.
- `android/`, `ios/` — Flutter platform scaffolding from Phase 0. Change these only
  for app configuration, permissions, and branding, never for feature logic.
- `test/` — `flutter test` suites mirroring the `lib/` layout they cover, and the
  Maestro flow files for end-to-end journeys.

Design authority, in precedence order for distinct questions: the Stitch project at
https://stitch.google.com/projects/2559229289860396007 (design system "Envoy - Design
System", its screens, and Agent Activity Motion) governs the visual look — layout,
surfaces, component styling, spacing, radius, elevation, icon usage, and copy; the
screen documents under `docs/Envoy/screens/` govern each screen's requirements,
states, data bindings, and routes; `docs/Envoy/branding.md` governs the base token
palette, the embedded Clash Display/Satoshi fonts (the Stitch substitutes Alata and
Instrument Sans never ship), copy tone, and accessibility. Colour values come only
from the `branding.md` palette and its structural role mappings — never from a hex
copied out of Stitch, and never invented. Stitch screen and DS Tailwind role names
(`surface`, `surface-variant`, `primary`, `on-primary`, `primary-container`, `outline`,
`success/warning/danger` and their `on-*` pairs) resolve only to those branding tokens.
Where a Stitch screen or DS component uses a colour that is not a branding token, that
is a Stitch defect: report it to the coordinator and render the branding token value
until Stitch is corrected. A screen that renders with a different look from its Stitch
screen is a defect even when its layout and behaviour read correctly.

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
- Packages and dependencies belong strictly in this area's manifest (pubspec.yaml), never in `AGENTS.md`.
- If blocked, state the assumption or ask for clarification before proceeding.
- When a fact resists you, verify it with evidence before falling back on recall.
- User-facing copy reads as human-written.

## Discipline

- **Token and theme fidelity:** Build exclusively through `lib/theme/`, generated from
  the tokens `docs/Envoy/branding.md` declares: every colour family and shade in light
  and dark, the type scale, spacing and sizing, radii, shadows and elevation, and
  component tokens. Never hardcode a raw colour, spacing, size, radius, shadow, or
  font value at a call site; a missing token is a `doc-gap` report, never inlined.
  Ship embedded Clash Display and Satoshi per the branding typography table; the
  Stitch font substitutes (Alata, Instrument Sans) do not ship. Font licence
  verification is a Phase 0 task: until it verifies, raise it to the coordinator
  rather than substitute a font silently.
- **Target window and density:** Compose for the mobile target `branding.md` names —
  0-1023px, touch-first, one column, maximum readable content width. The narrowest
  target carries the screen's focus and its primary action; secondary content appears
  only where there is room. Never scale a wide layout down and never drop a required
  action at any width. Verify the narrowest rendered target before accepting a screen.
- **Stitch look first, per phase:** The matching Stitch screen is the visual
  specification for the screen you build or change — its surfaces, cards, pills,
  borders, radii, shadows, buttons, inputs, sheets, app-shell header, bottom
  navigation, floating action button, icon choices, and visible copy. Fetch its HTML
  from the Stitch project (stitch MCP `list_screens` → `download_file` on the screen's
  `htmlCode.name`) and the design system's component sheets (`list_design_systems` →
  manifest `components/*.html`: button, card, input-field, join-confirmation, modal,
  typography) before writing any UI. Translate that HTML into Flutter + `lib/theme/`
  tokens: Tailwind config roles (`surface`, `surface-variant`, `primary`,
  `primary-container`, `outline`, `success/warning/danger` and their `on-*` pairs),
  `space-*` spacing, `rounded-sm/md/lg/full`, `shadow-sm/md/lg`, `min-h-[44px|48px]`
  targets, `font-display/heading/body/label/caption` sizes. Shared widgets that both
  a Stitch screen and a DS component sheet define (app-shell header, 5-tab bottom
  navigation, pill FAB, card variants, button variants, input-field, pills/chips,
  bottom sheet) are built once in `lib/shared/` to the DS component markup and reused
  — never re-invented per screen.
  Build only the screens the current issue or phase owns; do not restyle screens
  belonging to other phases. A later phase reuses the shared primitives and applies
  them to its own screens.
- **No invented look:** The screen document's Components table and States table add
  requirements, states, and data bindings — not a new visual language. Follow Stitch
  role assignments through the branding token each role names (for example the
  `surface` canvas and the card surface role come from the branding role mappings in
  `lib/theme/`), Stitch's component shapes (pill FAB with `shadow-lg`, rounded-md
  buttons and cards, rounded-sm inputs, pill badges), Stitch's border treatment
  (`outline/80`, `outline/60` header divider), and Stitch's shell (brandmark 28px +
  title header, fixed bottom nav). If Stitch's happy-path screen lacks a declared state
  (loading, empty, error, offline, submitting, working), design that state in the same
  visual language with the same primitives; if a screen needs something Stitch does not
  show and no DS component fits, raise it to the coordinator before inventing it.
- **Design direction and craft:** Read the Design Character in `branding.md` before
  composing: modern, beautiful, liquid, smart, trustworthy; refuse clinical enterprise
  software, a toy-like companion, and decorative glass that hides who sent a message.
  One dominant element; space and type from the token scales; shade tokens and token
  elevation do the hierarchy work; no element stretched to fill. A screen that renders
  with a different look from its Stitch screen fails the Definition of Done.
- **Composition, positioning, and UX craft:** Compose each screen as one coherent
  whole, not a stack of boxed modules; the screen's declared Visual Focus owns the
  first view and every other element is quieter. Place each control with the content
  or decision it affects: a control that acts on a region belongs to that region, and
  unrelated controls never share a stack, card, or surface. One unrelated control
  above another is a positioning defect, not a spacing tweak. Keep screens simple and
  not "moduled up": no boxed cards inside
  cards, no redundant chrome, dividers, chips, or containers around every group, and
  no dashboard of separate widgets; use spacing, type hierarchy, and theme tokens to
  group related controls as one group and separate unrelated controls. Let the eye's
  order match the task order: focus first, the primary action attached to its content,
  secondary and tertiary controls quiet and near their subject; never invent duplicate
  affordances for the same decision. Craft the experience end to end: each control has
  one job and sits where the user expects it when acting on the thing above or below
  it; preserve drafts and context while navigating and on error or offline; never make
  the user hunt or jump between unrelated controls. Walk the primary journey on the
  rendered screen before accepting it.
- **Copy length and text discipline:** Write labels and copy short, concrete, and
  human-written using the Tone of Voice in `docs/Envoy/branding.md`: one idea per
  label, action labels state the action, and no repeated headings, filler helper text,
  or explanations that restate the control or screen title. Fit copy within the
  narrowest target and 30-40% locale text expansion; shorten or ellipsize rather than
  wrapping a control label. If a sentence can be a label, make it a label.
- **Every state is composed:** Implement every row of the screen document's States
  table — screen scope and each component or overlay scope: loading, empty, error,
  offline, and working. Each state gets a designed treatment, not a bare message: the
  inline error and retry sit inside the sheet, card, or region that owns the failure
  where the screen document declares it. A failed submission leaves prior server state
  unchanged in the UI and keeps local drafts and unsaved edits exactly as that screen
  document states. Offline, cached read views stay readable while sends, approvals,
  joining and consent confirmations, and connected actions stay disabled until
  reconnected with reconciled server state. In the working state, show the agent
  activity motion panel with a text status. Every agent message names the acting
  personal agent — visible label and screen-reader announcement — never an anonymous
  agent bubble.
- **Platform craft, element fitness, and accessibility:** Use the Flutter platform kit
  first — adaptive Material and Cupertino widgets, `Semantics`, and `MediaQuery` —
  before any custom drawing: minimum 44px touch targets, the contrast, visible-focus,
  dynamic-type, and reduced-motion treatments in the Accessibility section of
  `branding.md`, and colour never as the only carrier of meaning. Use the control the
  kit assigns to the decision the user is making: visible radio or checkbox options
  for a few choices, a text field for composed input, a blocking bottom sheet for
  detail that must resolve without losing context (join confirmation, an approval
  decision, block or report), and confirmation before a destructive or irreversible
  action (delete memory, disconnect an account, block or withdraw consent). Never
  choose a dialog, table, or card grid because it is easier to build; when no kit
  control fits, state the case to the coordinator before composing. Use the Lucide
  icon set as-is per the Iconography Direction in `branding.md`, paired with a label
  wherever meaning is not universal.
- **Navigation and lifecycle:** Follow the navigation map in `docs/Envoy/screens.md`
  and each screen document's entry and exit points through the declarative routing in
  `lib/routing/`: a drill-down pushes its detail destination, returning to the landing
  destination resets the stack to it, in-place detail such as a log entry opens within
  its screen where the design note says so, and a modal or bottom sheet is dismissed
  only by the decision or cancel that its owning scope declares. The sign-in
  destination is the entry gate: unauthenticated routes go there, and authenticated
  exits follow the map. Dispose text controllers, listeners, timers, and stream
  subscriptions in `State.dispose`; never leak a listener past unmount.
- **Look at the rendered result against Stitch:** Render the current Stitch screen
  HTML at 390px (headless Chromium; its Tailwind config and font links resolve from
  the public CDN) and compare it side by side with the app render at the same width and
  mode for every declared state. Review the rendered screen for positioning, grouping,
  copy length, and simplicity as well as styling. Fix what reads different — surface
  colours, card and button styling, radii, shadows, header and bottom-nav presence,
  spacing rhythm, type scale, contrast, overflow — and treat any unrelated controls
  stacked together, a control detached from what it acts on, an over-boxed or
  modularized layout, or copy that is long, repeated, or wraps badly as a defect to
  fix. Look again after each fix. Put the side-by-side montage in the PR and list
  every intentional remaining difference with its reason. A green build and passing
  tests are the floor, not the bar.
- **Client boundary:** Talk only to the Core Service. The app holds no model provider
  credentials and no connected-account secrets; send owner commands and confirmations
  to the Core Service and render its decisions and results. Never implement policy,
  approval, or spend permission locally, and never let the client widen a permission —
  a missing permission renders as the server response and the screen document state it.
- **Test scope:** A widget or screen earns a `flutter test` only for the logic it
  holds: state transitions, formatting, validation, consent and approval decision
  handling, and offline gating. Verify appearance by the rendered screen under the
  rule above, never by DOM, class-name, golden, or snapshot assertions. Maestro flows
  under `test/` cover end-to-end owner journeys and never restate a unit or widget
  assertion.

> Before composing, answer:
> 1. What is the one job this screen does, and what owns the first view?
> 2. Which target does the specification name, and what did I leave out for the narrowest one?
> 3. For each control, what decision does the user make here, and what does it show for none, one, and many?
> 4. Where does the eye go second and third, and is that the intended order?
> 5. What does this screen look like with the longest label, a missing image, an error, and a slow network?

## Checks

- `flutter analyze` — static analysis for the Dart/Flutter code.
- `flutter test` — unit and widget logic tests under `test/`.
- `flutter run` — dev run on a connected device or simulator, for rendered-state verification.
- `maestro test test/` — Maestro end-to-end flows under `test/`.

## Definition of Done

- The tests this area owns pass; every test can fail for a real defect.
- Checks run cleanly with no unresolved stubs or TODOs.
- Every declared state was rendered and viewed at every declared target, including the narrowest; the screen's declared focus owns the first view, the narrowest target carries only its declared content, and the result reads the design direction the map names.

## Report

- Report the issue number, the files changed, and the commands run with their results.
