## Screen 1: Sign In

**Route:** `/sign-in`
**Device Classes:** All
**Purpose:** Authenticate the owner and provision exactly one personal agent so the owner can enter Envoy.
**Visual Focus:** Sign-in form
**Design note:** The first personal agent route illustration owns the welcome moment above the form; composition and spacing remain open.
**Entry Points:** None
**Exit Points:** [Owner Sessions](02-owner-sessions.md), [Agent Controls](06-agent-controls.md)

### Declared Assets

| Asset | Purpose | Block |
|---|---|---|
| First personal agent route | Show a first-time owner with no personal agent yet that one personal agent will act only inside owner-set rules, and point to the sign-in action. | [Illustration Direction](../branding.md#illustration-direction) |

### Components

| Component | Type | Purpose | Available On | Priority | Data Source |
|---|---|---|---|---|---|
| Sign-in form (Card) | Container | Collects owner authentication details and shows the First personal agent route illustration to a first-time owner | All | Secondary | `WRITE[Account(email)]` |
| Continue | Action | Authenticates the owner and provisions exactly one personal agent | All | Primary | `WRITE[Account(email)]; WRITE[PersonalAgent(accountId)]` |
| Provisioning status | Display | Shows whether authentication and provisioning completed | All | — | `READ[PersonalAgent(status)]` |
| Sign-in feedback (Snackbar) | Feedback | Shows authentication, provisioning, offline, and server-error outcomes inline | All | — | `READ[Screen state]` |

### States

| Scope | State | Condition | What the User Sees |
|---|---|---|---|
| Screen | loading | Authentication or provisioning is in progress | Disabled form with a progress indicator |
| Screen | empty | No authenticated owner yet | First personal agent route illustration with the sign-in form |
| Screen | error | Authentication or provisioning failed | Inline error with retry; no duplicate personal agent is created |
| Screen | offline | No connection | Sign-in actions disabled with an offline message |
