## Screen 6: Agent Controls

**Route:** `/agent-controls`
**Device Classes:** All
**Purpose:** Let the owner set personal agent policy by action category and relationship or group, spend limit, response design, and connected email or calendar accounts.
**Visual Focus:** Owner controls form
**Design note:** The controls form owns the screen; missing permission defaults to deny is stated beside categories with no rule.
**Entry Points:** [Sign In](01-sign-in.md), [Owner Sessions](02-owner-sessions.md), [Friend Connections](04-friend-connections.md)
**Exit Points:** [Owner Sessions](02-owner-sessions.md), [Friend Connections](04-friend-connections.md), [Memory](07-memory.md)

### Components

| Component | Type | Purpose | Available On | Priority | Data Source |
|---|---|---|---|---|---|
| Policy rules list (List) | Display | Shows saved rules by action category, scope, and effect | All | — | `READ[PolicyRule(actionCategory, scopeType, scopeAccountId, scopeFriendGroupId, effect)]` |
| Policy editor (Card) | Input | Adds or edits one messaging, scheduling, data-sharing, or purchases rule | All | Secondary | `WRITE[PolicyRule(accountId, personalAgentId, actionCategory, scopeType, scopeAccountId, scopeFriendGroupId, effect)]` |
| Friend group picker (Dropdown) | Input | Chooses a specific friend or one of the owner's friend groups as rule scope | All | Secondary | `READ[FriendGroup(name)]; READ[FriendGroupMember(memberAccountId)]` |
| Spend limit (Text field) | Input | Sets the per-purchase limit and currency for purchases | All | Secondary | `WRITE[Account(spendLimitMinor, spendCurrency)]` |
| Response design editor (Text field) | Input | Sets how the personal agent responds, within disclosure rules | All | Secondary | `WRITE[ResponseDesign(instructionText)]` |
| Connected accounts list (List) | Display | Shows Google and Microsoft accounts connected for later connected actions | All | — | `READ[ConnectedAccount(provider, providerAccountLabel, status, connectedAt)]` |
| Provider choice (Radio group) | Input | Chooses Google or Microsoft for a new connected account | All | Secondary | Static |
| Connect account | Action | Connects the chosen provider account for FEAT-008 actions | All | Secondary | `WRITE[ConnectedAccount(accountId, provider, providerAccountLabel, externalAccountId, secretReference, status, connectedAt)]` |
| Disconnect account | Action | Revokes and disconnects the selected connected account | All | Tertiary | `WRITE[ConnectedAccount(status, revokedAt)]` |
| Save controls | Action | Saves the displayed policy rules, spend limit, and response design as the owner's controls | All | Primary | `WRITE[PolicyRule(actionCategory, scopeType, effect)]; WRITE[ResponseDesign(instructionText)]; WRITE[Account(spendLimitMinor, spendCurrency)]` |

### States

| Scope | State | Condition | What the User Sees |
|---|---|---|---|
| Screen | loading | Controls are being fetched | Progress indicator over the form |
| Screen | empty | No owner control has been saved yet | Blank form stating that missing permission denies the action |
| Screen | error | Controls failed to load or save | Inline error with retry; unsaved edits remain in the form |
| Screen | offline | No connection | Cached controls readable; save actions disabled |
| Connected accounts list (List) | empty | No connected account exists yet | Provider choice and connect action with no account listed |
