# Overview artwork preview design note

This note covers the pictures on the project page and the asset page while artwork is unselected. The owner approved the mockup on 2026-12-22. The build must match its look.

| File | What it is |
|---|---|
| `mockup.html` | The approved mockup. Open it in a browser with `?view=asset`, `project`, `rows` or `tiles`, and `&theme=dark` or `light`. |
| `screenshots/` | Each view in both themes. |
| `design-note.md` | This note. |

The mockup uses an invented project called Orchard with invented pictures. It adds no colour or spacing token, so there is no `tokens.json`.

## Owner answers

- "Which marking should a picture that is not selected get?" "A: dashed frame". The corner badge and the text-only option were not chosen and are no longer in the mockup.
- "If the newest picture was reviewed as Rejected, should the row still show it?" "No, show the newest one not rejected". The box is empty if every candidate is rejected.
- "Should the small slot pictures at the right of each project page row stay empty until you select?" "Yes, selected pictures only".
- The owner was told that Artwork tiles grow from 128 to 168 px and did not object.

## Overview rows

A slot row shows the selected picture without a frame, as today. With no selection it shows the newest candidate that is neither hidden nor rejected. An asset row does the same across all slots of the asset, and only when none of its slots has a selection.

| Part | Value |
|---|---|
| Picture box | 56 px, radius 6 |
| Not-selected frame | 1.5 px `controlLine` stroke, 4 px dash, 3 px gap, radius 6 |
| Picture inside the frame | 50 px backdrop, inset 3 px. The picture keeps the 48 px limit of a selected one. |
| Empty box | 1 px solid `controlLine` with the 14 px image icon, as today |
| Slot row text | `2 candidates · Showing newest, not selected: can_plum_v2.png` |
| Asset row text | `2 slots · 0 selected · Showing newest, not selected` |

"Showing newest, not selected" is semibold in the `text` colour. The rest of the line stays `muted`. The words carry the meaning for screen readers, because row pictures are left out of the accessibility tree.

The owner approved this wording. When a newer candidate is rejected, the row shows an older one under the same words.

## Artwork tiles

Tiles are 168 px tall with 8 px between rows. The picture area is about 109 px tall and uses the chosen backdrop. One click opens the artwork.

| State | Look |
|---|---|
| Picture | Largest whole-pixel scale that fits, or a smooth shrink below 1:1 |
| Opaque file | `FILE` on the `raised` colour. The app reads no preview. |
| Loading | Empty backdrop. The `Loading…` tag appears after one second. |
| Damaged | "Stored copy damaged" and "Kept in the record" in the warning colours |
| Unsupported | "No preview" and "Not a PNG or GIF" on the `raised` colour |
| PNG sequence | `Sequence` tag at the top right |
| Hover | `controlLine` edge, slight `raised` wash, hand pointer |
| Keyboard focus | The app's 2 px focus ring. Enter or Space opens the artwork. |
| New | The tint and the New tag, as today |

## Details added in planning

The mockup does not draw these. Each follows the slot grid.

- An animated GIF gets the slot grid's `GIF · 3 frames` tag once its preview has loaded.
- Other preview failures use the slot grid's words, such as "Too large to preview" and "Preview timed out".
- The grid is one Tab stop. Arrow keys, Home and End move the focus ring between tiles.
- A row picture that cannot be shown keeps today's 14 px icon, inside the dashed frame when it is not selected.
