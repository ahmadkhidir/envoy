## Brand Identity

| Field | Value |
|---|---|
| Product Name | Envoy |
| Tagline | Your personal agent coordinates with friends' agents, inside rules you set. |
| Brand Personality | Modern, beautiful, liquid, smart, trustworthy |
| Tone of Voice | Clear, concise, and reassuring; playful only in empty states and never at the expense of consent, cost, or approval clarity. Agent messages are always identified as agent messages. |

## Design Character

*The feel the UI carries: audience, character, motion, and the inspirations to adapt during implementation. Direction for composition and tone, not a layout.*

**Audience:** [user-personas](user-personas.md)
**Feels like:** Modern, beautiful, liquid, smart, trustworthy
**Must not feel like:** Clinical enterprise software, a toy-like companion, or decorative glass that hides who sent a message
**Motion character:** Fluid and precise: controls and sheets respond immediately, morph through the shared route motif, settle calmly, and honor reduced motion.
**Inspirations to pick from:**
- [Apple HIG Materials](https://developer.apple.com/design/human-interface-guidelines/materials): borrow a distinct floating control layer over content, with hierarchy from depth and adaptive contrast; leave platform-only glass treatment and decorative blur over content on Android.
- [Material 3 Expressive](https://m3.material.io): borrow expressive shape and motion that improve recognition and feedback; leave novelty shape changes that distract from consent, cost, or approval decisions.

## Design System

### Responsive & Device Targets

| Device class | Breakpoint | Input | Layout posture |
|---|---|---|---|
| Mobile | 0-1023 | Touch | One-column task layout with comfortable touch targets and a maximum readable content width |

### Color Palette

| Token | Light | Dark | Role |
|---|---|---|---|
| `lagoon-900` | #083344 | #A5F3FC | Primary text on light surfaces |
| `lagoon-700` | #0E7490 | #22D3EE | Filled primary surfaces, hover and pressed backgrounds |
| `lagoon-500` | #0891B2 | #06B6D4 | Base brand accent and active states |
| `lagoon-300` | #67E8F9 | #155E75 | Selected backgrounds and focus rings |
| `lagoon-100` | #CFFAFE | #083344 | Tinted backgrounds and labels on filled lagoon surfaces |
| `neutral-900` | #14201F | #DDE7E4 | Primary text |
| `neutral-700` | #3F4A48 | #A8B8B3 | Secondary text and pressed neutral surfaces |
| `neutral-500` | #68766F | #8FA39B | Disabled content and non-text secondary signals |
| `neutral-300` | #B9C4BF | #2C3A37 | Borders and selected neutral backgrounds |
| `neutral-100` | #EEF3F1 | #12201E | Base surface and tinted neutral backgrounds |
| `success-900` | #064E3B | #A7F3D0 | Success text on light surfaces |
| `success-700` | #047857 | #34D399 | Filled success surfaces |
| `success-500` | #059669 | #10B981 | Success accents and active states |
| `success-300` | #6EE7B7 | #065F46 | Selected success backgrounds |
| `success-100` | #D1FAE5 | #022C22 | Success tints and labels on filled success surfaces |
| `warning-900` | #78350F | #FDE68A | Warning text on light surfaces |
| `warning-700` | #B45309 | #FBBF24 | Filled warning surfaces |
| `warning-500` | #D97706 | #F59E0B | Warning accents and active states |
| `warning-300` | #FCD34D | #92400E | Selected warning backgrounds |
| `warning-100` | #FEF3C7 | #451A03 | Warning tints and labels on filled warning surfaces |
| `danger-900` | #7F1D1D | #FECACA | Danger text on light surfaces |
| `danger-700` | #B91C1C | #F87171 | Filled danger surfaces |
| `danger-500` | #DC2626 | #EF4444 | Danger accents and active states |
| `danger-300` | #FCA5A5 | #991B1B | Selected danger backgrounds |
| `danger-100` | #FEE2E2 | #450A0A | Danger tints and labels on filled danger surfaces |
| `surface-variant` | #FFFFFF | #1B2D2A | Card, input, and resting component surfaces (Stitch DS role) |
| `on-primary` | #FFFFFF | #083344 | Text and icon colour on filled primary surfaces (Stitch DS role) |

Structural role mappings:

- `surface`: `neutral-100`
- `surface-secondary`: `lagoon-100`
- `text-primary`: `neutral-900`
- `text-secondary`: `neutral-700`
- `border`: `neutral-300`
- `status-bar`: `neutral-100`
- `system-nav-bar`: `neutral-100`
- `primary`: light `#0E7490` (`lagoon-700`), dark `#22D3EE` (`lagoon-700` dark)
- `on-primary`: light `#FFFFFF`, dark `#083344` (`lagoon-100` dark)
- `primary-container`: light `#CFFAFE` (`lagoon-100`), dark `#155E75` (`lagoon-300` dark)
- `on-primary-container`: light `#083344` (`lagoon-900`), dark `#A5F3FC` (`lagoon-900` dark)
- `on-surface`: light `#14201F` (`neutral-900`), dark `#DDE7E4` (`neutral-900` dark)
- `surface-variant`: light `#FFFFFF`, dark `#1B2D2A`
- `on-surface-variant`: light `#3F4A48` (`neutral-700`), dark `#A8B8B3` (`neutral-700` dark)
- `on-surface-secondary`: light `#083344` (`lagoon-900`), dark `#A5F3FC` (`lagoon-900` dark)
- `outline`: light `#B9C4BF` (`neutral-300`), dark `#2C3A37` (`neutral-300` dark)
- `success` / `on-success`: light `#047857` / `#FFFFFF`, dark `#34D399` / `#022C22`
- `warning` / `on-warning`: light `#B45309` / `#FFFFFF`, dark `#FBBF24` / `#451A03`
- `danger` / `on-danger`: light `#B91C1C` / `#FFFFFF`, dark `#F87171` / `#450A0A`

### Typography

| Role | Font | Fallback |
|---|---|---|
| Display and headings | Clash Display | system-ui, sans-serif |
| Body | Satoshi | system-ui, sans-serif |

Clash Display and Satoshi require app-embedding licence verification before release.

| Token | Mobile | Weight | Line height | Usage |
|---|---|---|---|---|
| `hero` | 40px | 700 | 1.1 | Onboarding and empty-state titles |
| `display` | 32px | 700 | 1.15 | Top-level screen titles |
| `title` | 24px | 600 | 1.2 | Section and sheet titles |
| `heading` | 20px | 600 | 1.25 | Card and thread headings |
| `body-lg` | 18px | 400 | 1.5 | Lead text and empty-state explanations |
| `body` | 16px | 400 | 1.5 | Default interface text |
| `label` | 14px | 600 | 1.35 | Controls, fields, and chips |
| `caption` | 13px | 400 | 1.4 | Secondary metadata |

### Spacing & Sizing

| Token | Mobile | Usage |
|---|---|---|
| `space-1` | 4px | Icon gaps and fine adjustments |
| `space-2` | 8px | Compact inline spacing |
| `space-3` | 12px | Control-group spacing |
| `space-4` | 16px | Default screen and card padding |
| `space-5` | 24px | Section spacing |
| `space-6` | 32px | Major block spacing |
| `space-8` | 48px | Onboarding and empty-state spacing |

| Token | Mobile | Usage |
|---|---|---|
| `control-touch-min` | 44px | Minimum touch target |
| `control-primary` | 48px | Primary button and input height |
| `icon-sm` | 20px | Inline icons |
| `icon-md` | 28px | Navigation and list icons |
| `icon-lg` | 36px | Empty-state icons |
| `radius-sm` | 8px | Chips and inputs |
| `radius-md` | 16px | Buttons and cards |
| `radius-lg` | 24px | Sheets and large cards |
| `radius-full` | 999px | Pills and avatars |

### Shadows & Elevation

| Token | Light | Dark | Usage |
|---|---|---|---|
| `shadow-1` | 0 1px 2px rgb(8 51 68 / 0.08) | 0 1px 2px rgb(0 0 0 / 0.35), inset 0 0 0 1px rgb(255 255 255 / 0.06) | Cards and resting surfaces |
| `shadow-2` | 0 4px 16px rgb(8 51 68 / 0.12) | 0 4px 16px rgb(0 0 0 / 0.45), inset 0 0 0 1px rgb(255 255 255 / 0.08) | Floating controls and menus |
| `shadow-3` | 0 12px 32px rgb(8 51 68 / 0.16) | 0 12px 32px rgb(0 0 0 / 0.55), inset 0 0 0 1px rgb(255 255 255 / 0.10) | Bottom sheets and dialogs |
| `shadow-4` | 0 24px 64px rgb(8 51 68 / 0.20) | 0 24px 64px rgb(0 0 0 / 0.65), inset 0 0 0 1px rgb(255 255 255 / 0.12) | Full-screen overlays |

### Internationalization & Localization

| Aspect | Decision |
|---|---|
| Launch locales | English launch locales for US and EU markets |
| Direction | LTR |
| Text expansion | Allow 30-40% growth over English source strings |
| Formats | Dates, numbers, currency, and names through platform locale APIs |
| Content | Strings externalized; no concatenated sentences |
| Fallback | English source string when a locale entry is missing |

## Brand Mark & Logo System

*The mark is informed by [overview](overview.md), Brand Identity, Design Character, and the Design System. It has no separate brief.*

## Accessibility

**Target:** `NFR-027` in [nfr](nfr.md) (WCAG 2.2 Level AA through WCAG2ICT, plus iOS and Android accessibility guidance). This section implements that level and never sets it.

- **Contrast:** 4.5:1 for normal text, 3:1 for large text.
- **Accessible color:** dark text on a light tint beats white on a dark color; rotate the hue rather than pushing a secondary label toward white.
- **Touch targets:** 44x44px on touch and coarse-pointer devices; 36-40px with spacing on pointer-only.
- **Focus:** a visible 2px `lagoon-500` ring at 2px offset on every interactive element.
- **Color independence:** color is never the only carrier; pair it with an icon, label, or pattern.
- **Screen reader:** alt text on images, labels on inputs, `aria-live` for dynamic regions, announced acting-agent identity for agent messages, and support for platform dynamic type.

## Asset Style Guide

### Iconography Direction

| Aspect | Direction |
|---|---|
| Grid and stroke | 24px grid with a 2px stroke |
| Style | Outlined |
| Corner radius | Rounded joins and caps |
| Set | Lucide, used as-is across iOS and Android |
| States | Default `neutral-700`, active `lagoon-700`, disabled `neutral-300`, always paired with a label where meaning is not universal |
| Render target | SVG-ready vector, single colour, transparent background, no text, no gradients |

### Illustration Direction

| Aspect | Direction |
|---|---|
| Style | Flat geometric-organic vector |
| Line weight | Bold outline, medium forms, fine detail scaled to the canvas |
| Palette | Duotone lagoon and neutral tokens |
| Usage | Onboarding and empty states showing flowing routes between personal agent nodes |
| Render target | Flat vector, transparent background, no text, no gradients unless stated |

### Motion Direction

| Aspect | Direction |
|---|---|
| Shot grammar | Abstract macro route paths joining nodes, with one slow push-in |
| Camera feel | Smooth digital glide |
| Pacing | Calm and slow |
| Loop character | Continuous loop: a route grows between nodes, settles, then returns to the opening state |
| Grade | Cool lagoon-tinted |
| Audio | None |
| Render target | Rendered video or animation, no text burn-in, loop per instance, audio only when stated |
