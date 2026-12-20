## brand — Brand Mark

**Source:** branding.md → Brand Mark & Logo System (stub; no form defined there) and Color Palette; existing form from the live Stitch screens 01, 02, 04, 06-09 headers, where the identical SVG (256x256 viewBox) is embedded as base64 `<img alt="Envoy brandmark">` (36px on 01, 28px elsewhere) — the sole form definition anywhere, to be extracted without redesign

**Prompt:**
```text
Reproduce exactly the supplied existing brand mark, with no redesign, redrawing, reinterpretation, or simplification: preserve its form, paths, proportions, layering, placement, and the fill of every element exactly as supplied. Use only these five fills, each element keeping its supplied fill: #083344, #0891B2, #0E7490, #67E8F9, #CFFAFE. Square frame, 256x256 viewBox, with the same placement and occupancy as the supplied artwork. Flat vector render target, transparent background. No text, no lettering, no watermark, and no second subject.
```

**Variants:**
- **dark:** Keep the supplied mark's form, paths, proportions, layering, placement, and each element's fill position exactly; replace each master fill with its dark lagoon counterpart — #083344 to #A5F3FC, #0E7490 to #22D3EE, #0891B2 to #06B6D4, #67E8F9 to #155E75, #CFFAFE to #083344; transparent background, no text added.

| Slot | File | Status |
|---|---|---|
| master | brand/master.svg | Pending |
| dark | brand/dark.svg | Pending |

## first-personal-agent-route — Illustration

**Source:** branding.md → Illustration Direction; screens/01-sign-in.md → Declared Assets — Stitch Screen 01 inline SVG (viewBox 280x140, "Declared Asset: First personal agent route illustration"); master is an extraction of that SVG, no redesign

**Prompt:**
```text
Create a flat geometric-organic vector illustration, 280x140 horizontal frame, transparent background, no text and no watermark. Show three abstract circular nodes in a left-to-right flow — an owner node at left, one larger filled personal-agent node in the centre, and a smaller friend node at right — connected by a single smooth flowing route that stays inside one dashed boundary frame, conveying one personal agent acting only within rules set by its owner. The route ends in a short pointer toward the bottom edge, indicating the sign-in action below the illustration. Use bold outlines on the nodes, a medium-weight route stroke, and a fine dashed boundary, with no detail smaller than 2px. Colour: main outlines in near-black green-grey #14201F, the route in lagoon #0891B2, the filled central agent node in deep lagoon #0E7490, soft node fills in pale lagoon #CFFAFE, and the dashed boundary and secondary node strokes in muted neutral #68766F. Flat colour only, no gradients, no shadows, no additional subjects.
```

**Variants:**
- **dark:** Recolor only, keeping the same composition, strokes, and transparent background: main outlines #DDE7E4, the route #06B6D4, the filled central agent node #22D3EE, soft node fills #083344, and the dashed boundary and secondary strokes #8FA39B.

| Slot | File | Status |
|---|---|---|
| master | first-personal-agent-route/master.svg | Pending |
| dark | first-personal-agent-route/dark.svg | Pending |

## no-owner-sessions-route — Illustration

**Source:** `docs/Envoy/branding.md` → Illustration Direction; `docs/Envoy/screens/02-owner-sessions.md` → Declared Assets

**Prompt:**
```text
Flat geometric-organic vector illustration, 180 by 110 pixel wide horizontal frame, for an empty state where a fresh session has not yet begun. A single flowing route in deep cyan-teal #0E7490 with a bold outline in very dark cyan #083344 starts at a round personal-agent node filled in cyan-teal #0891B2 on the left and curves gently across the frame to an open, empty destination node outlined in deep cyan-teal #0E7490 with a pale cyan fill #CFFAFE on the right, showing a route ready to be stated and started. A dashed boundary in muted gray-green #68766F at half the bold outline weight loops loosely around the starting node and the first part of the route. Secondary medium forms in light gray-green #B9C4BF and dark gray-green #3F4A48 support the nodes without competing with the route. Bold outline for the route and nodes, half-weight lines for the dashed boundary and secondary detail, no detail smaller than 2 pixels at this size. Duotone palette only in deep cyan-teal #0E7490, cyan-teal #0891B2, pale cyan #CFFAFE, very dark cyan #083344, muted gray-green #68766F, light gray-green #B9C4BF, and dark gray-green #3F4A48. Transparent background, flat fills, no gradients, no text, no watermark, no people.
```

**Variants:**
- **dark:** Recolor the same composition only: deep cyan-teal #0E7490 becomes bright cyan #22D3EE, cyan-teal node fill #0891B2 becomes #06B6D4, pale cyan destination fill #CFFAFE becomes dark cyan #083344, very dark cyan outline #083344 becomes pale cyan #A5F3FC, muted gray-green dashed boundary #68766F becomes #8FA39B, light gray-green secondary form #B9C4BF becomes dark gray-green #2C3A37, and dark gray-green secondary form #3F4A48 becomes #A8B8B3; keep every shape, line weight, and the transparent background unchanged.

| Slot | File | Status |
|---|---|---|
| master | no-owner-sessions-route/master.svg | Pending |
| dark | no-owner-sessions-route/dark.svg | Pending |

## no-friend-connections-route — Illustration

**Source:** branding.md → Illustration Direction; screens/04-friend-connections.md → Declared Assets, empty state

**Prompt:**
```text
Flat geometric-organic vector illustration for an empty state, 180x110 landscape frame: two equal personal-agent nodes facing each other across the centre, a solid dark cyan-teal circular node on the left and a pale cyan circular node with a dark cyan-teal outline on the right, each with a small central dot. A single flowing S-curve route runs horizontally between them in two separate dark cyan-teal segments, one leaving each node toward the centre and stopping short on both sides of a small open ring at the centre, the consent boundary, so the route does not yet connect. Bold outlines on the nodes and the central ring, a medium-weight route stroke, and fine inner dots at half that weight, with no detail smaller than 2px. Duotone only: dark cyan-teal #0E7490 for the left node, both route segments, the right-node outline, and both centre dots; pale cyan #CFFAFE for the right-node fill; slate grey-green #3F4A48 for the central ring; light grey-green #B9C4BF for two small dots marking where each route segment stops. Flat colour with no gradients, transparent background, no text, no watermark, one centred composition with clear space around both nodes.
```

**Variants:**
- **dark:** Recolor only — #0E7490 becomes bright cyan #22D3EE, #CFFAFE becomes deep teal #083344, #3F4A48 becomes pale grey-green #A8B8B3, and #B9C4BF becomes dark grey-green #2C3A37; keep the same forms, line weights, composition, transparent background, and no-text rule.

| Slot | File | Status |
|---|---|---|
| master | no-friend-connections-route/master.svg | Pending |
| dark | no-friend-connections-route/dark.svg | Pending |

## no-confirmed-memory-route — Illustration

**Source:** branding.md → Illustration Direction; docs/Envoy/screens/07-memory.md (empty state). Master extracted from Stitch Screen 07 inline SVG (180×110).

**Prompt:**
```text
Flat geometric-organic vector illustration in a 180x110 horizontal frame, transparent background, no text. A dashed rounded-rectangle outline in #B9C4BF encloses the composition with even padding on all sides. Inside, one smooth flowing route in #0891B2 curves gently between two solid circular nodes, one left and one right, each node sitting on the route line. Bold outline weight on the route and nodes, medium-width forms, no detail smaller than 2px at final size. Duotone only: #B9C4BF and #0891B2. An empty-state illustration of a not-yet-confirmed path between personal agent nodes. No people, no lettering, no gradients, no watermark.
```

**Variants:**
- **dark:** Recolor the dashed rectangle to #2C3A37 and the route and nodes to #06B6D4; keep the form unchanged.

| Slot | File | Status |
|---|---|---|
| master | no-confirmed-memory-route/master.svg | Pending |
| dark | no-confirmed-memory-route/dark.svg | Pending |

## no-approval-requests-route — Illustration

**Source:** branding.md → Illustration Direction

**Prompt:**
```text
Flat geometric-organic vector illustration on a 180 by 110 landscape canvas, transparent background, no gradients, no text, no watermark. A single flowing route in bold #0891B2 medium cyan-teal sweeps in a smooth S-curve from a small filled origin node at the left edge to a large gate node right of centre. The origin node is a filled circle in #0E7490 deep teal with a smaller #CFFAFE pale cyan centre dot. The gate node is a larger ringed circle with a bold #14201F near-black teal outline and a #CFFAFE pale cyan fill, holding two vertical #0E7490 deep teal pause bars at its centre; the solid route ends at this gate node. Beyond the gate, a short dashed route in #68766F grey-green at half the bold weight continues to a small hollow destination ring in the same grey-green at the right edge, held separate from the solid route by the gate. Bold outlines on the gate and route, medium forms for the nodes, no detail thinner than 2px at this size, calm open spacing between the three nodes, nothing else in frame.
```

**Variants:**
- **dark:** Same composition, frame, forms, and transparent background recoloured to: route #06B6D4 cyan-teal, origin fill and pause bars #22D3EE bright cyan, origin centre dot and gate fill #083344 dark teal, gate outline #DDE7E4 pale grey-green, dashed segment and destination ring #8FA39B muted grey-green.

| Slot | File | Status |
|---|---|---|
| master | no-approval-requests-route/master.svg | Pending |
| dark | no-approval-requests-route/dark.svg | Pending |

## no-action-log-route — Illustration

**Source:** branding.md → Illustration Direction; screens/09-action-log.md → Declared Assets. Existing form from Stitch Screen 09 inline SVG (180x110, “Empty State: No action log route (Declared Asset)”), accepted as-is; the master slot is an extraction of that SVG, not a redesign.

**Prompt:**
```text
Flat geometric-organic vector illustration on a 180x110 horizontal canvas, transparent background, no text, no gradients. Reproduce the accepted sparse form exactly: a wide dashed rounded-rectangle outline centered in the frame, one straight horizontal route line across its middle, and one small filled circular node at each end of the route. Bold outline for the route and nodes, medium weight for the dashed rectangle, no detail below 2px at this size. Duotone only: teal route and nodes in #0891B2, muted gray-green dashed rectangle in #68766F. Single subject, calm and empty, showing where future agent exchanges will appear.
```

**Variants:**
- **dark:** recolor the same form to the dark tokens — teal route and nodes in #06B6D4, dashed rectangle in #8FA39B — keeping the geometry, dash, and transparent background unchanged.

| Slot | File | Status |
|---|---|---|
| master | no-action-log-route/master.svg | Pending |
| dark | no-action-log-route/dark.svg | Pending |

## agent-activity-motion — Motion

**Source:** branding.md → Motion Direction; screens.md → Shared Assets

**Note:** Master is the animated SVG extracted from the Stitch standalone screen "Agent Activity Motion" (360x140 light); the Flutter app implements the native equivalent animation in `apps/mobile` from this reference because CSS cannot ship in Flutter. Trimmed 360x110 copies embedded in screens 03 and 05 are reuse crops of the same asset, not a second slot. No video, Lottie, or Rive file exists.

**Prompt:**
```text
Extract the existing animated SVG described below without redesign. Animated SVG, 360x140, transparent background, looping per instance on a 4.2-second seamless cycle with matching first and last frame at the opening state. Abstract macro view of a single route line growing between small circular nodes, settling still, then returning to the opening state; a small pointer travels the route toward the final node. One slow push-in with a smooth digital glide and calm, slow pacing, in six keyframe animations named camera-glide, route-loop, pointer-loop, and node pulses, so the motion reads as a personal agent at work and points toward the message area where its next message will appear. Route in #0891B2 mid lagoon-teal, filled node centres in #0E7490 deep lagoon-teal, node pulse halos in #67E8F9 bright lagoon-aqua, soft wash in #CFFAFE pale lagoon tint, and start endpoint in #083344 darkest lagoon-teal, cool lagoon grade throughout. Silent, with no audio, no text burn-in, no words, letters, or watermark. Honor prefers-reduced-motion: when reduced motion is preferred, hold the opening frame still, with no glide, route growth, pointer travel, or pulsing.
```

**Variants:**
- **dark:** Recolor only to the dark values — route #06B6D4, node centres #22D3EE, pulse halos #155E75, soft wash #083344, start endpoint #A5F3FC — keeping the same form, 4.2-second loop, transparent background, and reduced-motion behavior.

| Slot | File | Status |
|---|---|---|
| master | agent-activity-motion/master.svg | Pending |
| dark | agent-activity-motion/dark.svg | Pending |
