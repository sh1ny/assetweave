# Slot grid and viewer design note (M3, `media-and-viewer`)

This note covers the app side of ROADMAP M3 change `media-and-viewer`: the
slot candidate grid with lazy thumbnails, hidden candidates, badges and the
empty slot; opening a candidate in the viewer; Fit, 1:1 and zoom with pan;
GIFs and PNG sequences; the facts and placement tabs; the prompt, model,
producer and "made from" lists with a simple correction; and a plain state
for every decode failure or refusal. It covers Appendix B rows UI-2, UI-4,
UI-7, UI-10 to UI-12, UI-20 to UI-35 (v1 part), UI-80 to UI-98 (viewer part),
UI-99, UI-100 to UI-109 (v1 part), UI-125, UI-126, PRV-8 to PRV-12 (v1 part),
and the app side of MED-8, MED-15 and MED-16.

| File | What it is |
|---|---|
| `mockup.html` | Clickable mockup. Open it in a browser. The bar at the top switches theme, window size and state, turns the M4 review data on or off, shows the placeholders for later changes, simulates an agent capture and reloads the thumbnails. |
| `tokens.json` | Token additions, mapped to `../app-shell/tokens.json` and `../capture/tokens.json`. |
| `screenshots/` | Every state in both themes at 1440 × 900, plus two at the 1024 compact width. |
| `design-note.md` | This note. |

The visual authority is the app-shell design, with the capture design for
alerts, notices and the arrival rule. Images are the content; the chrome
stays neutral. The owner could not be asked during this pass, and no
PRODUCT.md exists. The design follows the task brief, ROADMAP, DESIGN.md
(ADR-009, ADR-015, ADR-018, §6, §14, §21), the archived catalog, capture and
provenance specs, and the project notes. Open points are listed under
[Open questions](#open-questions).

## Where it lives

- **Navigation pane.** Project › asset › slot, as capture left it. Selecting
  a slot opens the slot view. Each slot row shows its count of shown
  candidates.
- **Slot view** (content pane). Header: slot name, asset, "10 candidates ·
  2 hidden", the current selection once M4 exists, and **Capture
  artwork…**. A view bar under it holds tile size (S, M, L), the stage
  backdrop and the **Show hidden** switch. The grid fills the rest.
- **Viewer** (content pane). It replaces the slot view, as the capture form
  does. The breadcrumb reads "Projects › Darksail props › Gear › Held 48 ›
  gear_v8.png". The grid, its loaded pages and its scroll position are kept
  and come back on Esc (UI-4).
- **Inspector.** With a candidate current, in the grid or the viewer, it
  shows the candidate's tabs: **Facts** and **Placement** (UI-99). With
  nothing current it shows slot facts. Later tabs (Decisions, Playback,
  Requests, History) appear only as placeholders.

## Flows

1. **Browse a slot.** Pick a slot in the tree. The first page of candidates
   loads, newest placement first. Thumbnails load as tiles scroll into
   view, at most 2 at a time (UI-35). A paged slot ends with **Load more**
   (UI-10); a write in between keeps the loaded pages (ADR-024).
2. **Inspect.** Click a tile, or move to it with the arrow keys. It becomes
   current: a 1 px inner ring and border in `tileCurrentEdge`, and the
   inspector shows it. Nothing else changes; navigation never decides
   anything (UI-7).
3. **Open.** Double-click or Enter opens the current candidate in the
   viewer at Fit. Focus goes to the stage.
4. **Judge.** Fit, 1:1, zoom steps, pan, backdrop. Page Up and Page Down
   move to the previous and next candidate in grid order. The zoom mode and
   backdrop carry over; pan resets.
5. **Back.** Esc or the "← Held 48" button returns to the grid with the
   same candidate current and in view.
6. **Hide.** "Hide" (H) in the viewer, the placement tab or on the current
   tile hides the candidate at once, with no confirmation. A toast says
   "Hid gear_v4.png. It stays in the record; turn on Show hidden to see it."
   with **Undo**. In the grid the tile leaves and the next one becomes
   current; in the viewer the candidate stays open with a Hidden badge and
   an **Unhide** button. This is the M3 exit check: "Hide two rejected
   props; they leave the grid and stay in the record."
7. **Correct a fact.** "Correct" on prompt, model or producer opens an
   inline form in that row (see [Correction](#correction)).
8. **Follow "made from".** A made-from row opens that artwork in the viewer
   (open question 7).
9. **Agent capture arrives.** The shell's arrival rule from capture: the
   tile appears in its sorted place with a New badge and the arrival tint,
   selection and scroll stay put, and a polite announcement says "An agent
   captured gear_v10.png to Gear › Held 48."

## The grid

- **Tiles.** A square stage on the chosen backdrop, then the name, a meta
  line ("48×48 · Agent · 16:01", or "32×32 · GIF 8 fr · …", "5 files · …")
  and a badge row. The badge row keeps its height when empty, so rows line
  up. Small tiles drop the meta line.
- **Sprite scaling in tiles.** A sprite smaller than the stage is scaled by
  the largest whole multiple that fits inside the tile padding, with
  nearest-neighbour filtering, so a 32 px sprite in a 144 px tile is drawn
  at exactly 3×. A larger image is shrunk smoothly to fit.
- **Stage tags** (overlay tags, fixed dark so they read on any backdrop):
  "GIF · 8 frames" and "5 files" top right; "Hidden" with an eye-off icon
  top left; "Loading…" bottom left after 1 s.
- **Badges.** Review state with the app-shell status colours: Approved,
  Rejected, Undecided. **Selected** is a solid accent badge with a check,
  placed first. Unreviewed shows no badge on a tile (decision 4); the
  inspector and screen readers still say "Unreviewed". "Hidden" and "New"
  are neutral and accent tags. In M3 the core has no reviews or selections
  yet, so every candidate is unreviewed and unselected; the harness toggle
  "Review data (arrives in M4)" shows both views.
- **Hidden candidates.** Left out by default (ADR-018). **Show hidden (2)**
  brings them back in place, under a 65 % surface veil with the Hidden tag
  and muted text. The switch is per view and not remembered.
- **Loading.** The placeholder stays transparent, so only the backdrop
  shows (UI-35). After 1 s a "Loading…" tag appears; the status bar says
  "Loading 5 thumbnails".
- **Empty slot.** "No candidates in Floor 64 yet" / "Artwork you or an agent
  capture to this slot shows up here. Capturing places it as an unreviewed
  candidate; it never reviews or selects anything." with **Capture
  artwork…**.
- **Every candidate hidden.** "All 2 candidates here are hidden" / "Hidden
  candidates stay in the record with their history. Show them to look at
  them again or unhide one." with **Show hidden**.
- **Page failed to load.** An error alert in place of the grid: "Couldn't
  load the candidates for Held 48." / "The library is busy right now.
  Nothing was changed. Try again in a moment." with **Try again**.

## The viewer

**Header:** back button, name, badges (including Hidden), then **Hide** or
**Unhide**, **Save original as…** (a native save dialog, UI-125), and
‹ "3 of 10" › for the previous and next candidate. M4's Review and Select
buttons get the space left of Hide.

**View bar:** Fit and 1:1 as a segmented pair, − and + with a readout
("Fit · 11×", "Fit · 59%", "16×"), a file stepper for sequences ("File 2
of 5"), the backdrop, and "48 × 48 px · PNG" at the right.

**Stage.** The artwork on the backdrop with a 24 px margin. The backdrop
uses the app-shell stage tokens, which ignore the theme; the choice is
shared with the grid and remembered (DESIGN §21.3).

- **Fit** fits the stage. When the image is smaller, Fit uses the largest
  whole multiple that fits, so pixel art is never drawn at 10.6×. When the
  image is larger, Fit shrinks it by the exact fraction with a smooth
  filter, and the footer says "Fit shrinks this image to 59%, so it's
  smoothed. 1:1 and above show every pixel." (open question 6).
- **1:1** shows one image pixel per logical pixel.
- **Zoom steps** are 1, 2, 3, 4, 6, 8, 12, 16, 24 and 32×, all whole
  multiples, all nearest-neighbour. + and − move between steps; − below
  the smallest step that is still above Fit goes back to Fit.
- **Pan** works when the image is larger than the stage: drag with the
  pointer, the wheel (Shift+wheel for horizontal), or the arrow keys when
  the stage has focus. Thin position indicators along the bottom and right
  edges show where the view sits. Panning stops at the image edge plus the
  margin. Ctrl+wheel zooms by one step.
- The roadmap row's Fit clamp (220–420 px high) and 1:1 viewport (280–640)
  came from a web column. Here the stage fills the content pane, so neither
  applies (decision 6).

**GIFs** (ADR-009: version 1 shows GIFs as stills). The stage shows the
first frame. The footer reads "Animated GIF, 8 frames. AssetWeave shows the
first frame; it doesn't play GIFs yet." The tile tag, header info and facts
tab all say how many frames there are, so nobody mistakes the still for a
single image (open question 2).

**PNG sequences.** File 1 shows first. "File 2 of 5" with ‹ › (or the , and
. keys) steps through the files in capture order. Each file has its own
preview state, so file 5 can be over the budget while files 1 to 4 show.

**Footer.** The notice for the artwork (GIF, sequence, smoothed Fit) and the
key hints: F Fit, 1 1:1, + − zoom, arrows pan, PgUp PgDn previous and next,
Esc back. Hints for zoom and pan disappear when there is nothing to zoom.

## Preview states and copy

Each reason from MED-8 and ADR-015 has one tile state and one viewer state.
The viewer copy names the problem, says what happened to the artwork, then
says what to do. Only `missing-or-corrupt` uses the warning colour, because
it's the one case where something in the library is damaged. The others are the
image's own limits and stay neutral. An unavailable preview never blocks
the original (MED-15), except when the stored copy is damaged (DESIGN §6.2
disables the download). Opaque bytes are never rendered (MED-16).

| Reason | Tile | Viewer title | Viewer body | Actions |
|---|---|---|---|---|
| loading | transparent stage; "Loading…" after 1 s | (none) | "Loading preview…" after 1 s | (none) |
| `unsupported` | "No preview" / "Not a PNG or GIF" | "AssetWeave can't show this file" | "It isn't a PNG or a GIF, so it's stored as other data and never opened here. The original is kept byte for byte. Save it to open it in another program." | Save original as… |
| `missing-or-corrupt` | warning tint: "Stored copy damaged" / "Kept in the record" | "The stored copy of this artwork is damaged" | "Its files in the library no longer match what was captured, so AssetWeave won't show them or save them. The record, its facts and its history are kept. The startup library check counts it as damaged." | none; Save is disabled with "The stored copy is damaged, so it can't be saved." on the facts tab |
| `invalid-image` | "Can't show" / "Image data is damaged" | "This image can't be shown" | PNG: "Part of its data is damaged or doesn't follow the PNG format. The original is kept exactly as captured. Save it to check it in another program." GIF: "Part of its data is damaged, or a frame doesn't follow the GIF format. …" | Save original as… |
| `decode-limit`, size or frames | "Too large to preview" | "This image is too large to preview" | "It's 9,000 × 9,000 pixels. AssetWeave previews images up to 8,192 pixels a side and 4,194,304 pixels a frame (2048 × 2048), and GIFs up to 64 frames. The original is kept. Save it to open it in another program." | Save original as… |
| `decode-limit`, aggregate (a sequence file) | file row: "Over pixel budget" | "File 5 is over the pixel budget for this artwork" | "Files 1 to 4 already use the 16,777,216 pixels AssetWeave decodes for one artwork, so file 5 isn't shown. Its original is kept. Save it to see it in another program." | Save original as… |
| `decode-limit`, queue full or 8 s deadline | "Preview timed out" / "Retries when shown again" after the first timeout, "Open to try again" after the second (owner decision, 2026-12-30) | "The preview took too long" | "Decoding stopped after 8 seconds, or too many previews were waiting at once. Nothing is wrong with the artwork. Try again." | Try again, Save original as… |

`decode-limit` covers both "this image is too big" and "the pool was busy",
which need different copy. The table assumes the app learns which one it
was, and the dimensions from the header pass (open question 1).

A timed-out thumbnail retries once on its own the next time its tile
scrolls into view; there's no button inside a tile, so the grid stays one
tab stop.

## The inspector

### Facts tab (UI-125, PRV-8 to PRV-12 v1 part, UI-100 to UI-109 v1 part)

The head shows a 56 px stage, the name, "PNG · 48 × 48 px" and all badges,
including a quiet "Unreviewed".

**How it was made.** One row per field: Prompt, Model, Producer, Made at.
Each row shows the field, then the value or state, then where it came from:

| State | Shown as | Source line |
|---|---|---|
| `known` | the value as plain, inert text (UI-14); prompts clamp to 4 lines with **Show all** | "From you · at capture 15:12", "From an agent · at capture 14:50", "From you · corrected 16:40 · revision 2" |
| `unknown` | "**Unknown.** Recorded as not known." | as above |
| `absent` | "**None.** Recorded as not used." | as above |
| `not-recorded` | "Not recorded" | "Nothing was recorded at capture." |

**Made from.** The artifact-level inputs, in recorded order: a 36 px
thumbnail, the name, "Project › Asset · role", and a Hidden badge for a
hidden input (inputs may be hidden or from another project). "Recorded at
capture. Changing made-from links comes in a later version." Input
correction is LIN-5 and LIN-6, which wait for M6. With no inputs: "Not
recorded" / "No made-from artwork was recorded at capture."

**Artwork.** Captured by (You, in the app / An agent), Captured (date and
time), Owner (Project › Asset), Kind, Playback ("Still", or "Still. The GIF
has 8 frames; AssetWeave doesn't play them yet."), Notes. The request link
waits for M6.

**Files.** One row per file: ordinal, file name, the SHA-256 shortened in
mono with a **Copy** button that copies the full hash, the preview state,
and the size. **Save original as…** saves the whole artwork; a sequence
saves its files into a folder the user picks.

### Correction

1. "Correct" on Prompt, Model or Producer opens a form inside the row. Focus
   goes to the value.
2. The form offers **A value** (a text field; a text area for the prompt),
   **Unknown** ("Nobody knows what it was.") and **None** ("It wasn't used,
   for example no prompt."). The source is always the user in the app; there
   is no source field. Hint: "Saved as a new revision from you. Revision 1
   stays in the history."
3. **Save correction** (Ctrl+Enter) sends the correction with the expected
   revision (PRV-5, UI-11). **Cancel** (Esc) closes it. The draft survives
   tab and view switches while the app runs (UI-12).
4. **Saved:** the row takes the success tint for the arrival time, the
   source line reads "From you · corrected 16:40 · revision 2", focus
   returns to its Correct button, and a polite announcement says "Saved the
   model correction as revision 2."
5. **Validation:** an empty value says "Enter the model, or choose Unknown
   or None." A non-prompt value over 200 characters says "Use 200 characters
   or fewer. This has 215." A correction over 256 KiB says "This prompt is
   260 KiB. Shorten it to 256 KiB or less."
6. **Conflict:** a warning alert inside the form, which takes focus: "The
   model changed while you were editing." / "An agent saved revision 2:
   "sprite-diffusion 2.2". Your draft is still here." Actions: **Use latest
   revision** (drops the draft and shows the latest) and **Adopt revision 2
   as base, keep my draft** (keeps the draft and saves against revision 2
   next time). Nothing retries on its own.

Made at (`productionTime`) and fields that were never recorded can't be
corrected: a correction needs an existing assertion (open question 3).

### Placement tab (UI-126)

Slot (Asset › Slot), What ("The whole artwork"; clips wait for M5), Placed
(time, and "by you when it was captured" or "by an agent"), Visibility
("Shown in the grid" with **Hide**, or "Hidden from the grid" with
**Unhide**), Revision. Then the note "Placement does not select or approve
artwork." A read-only line gives the review and selection state; the
buttons arrive with M4 `decision-ui`.

A hide that hits a stale revision gets the capture-style warning: "This
candidate changed while you were looking at it. Nothing was changed." with
**Reload**.

## Keyboard

| Key | Where | Does |
|---|---|---|
| Arrows | grid | Move the current tile (Up and Down by one row) |
| Home, End | grid | First, last loaded tile |
| Enter | grid | Open the current tile in the viewer |
| H | grid or viewer | Hide or unhide the current candidate (Undo in the toast) |
| Shift+F10, Menu key | grid tile | Context menu: Open, Hide, Save original as… |
| Esc | viewer | Back to the grid, same tile current and in view |
| Page Up, Page Down | viewer | Previous, next candidate |
| F | viewer | Fit |
| 1 | viewer | 1:1 |
| + (or =), − | viewer | Zoom in, out by one step |
| Arrows | viewer stage | Pan by 32 px; Shift+arrows by 160 px |
| Home | viewer stage | Centre the image |
| , and . | viewer, sequences | Previous, next file |
| Ctrl+wheel | viewer stage | Zoom by one step |
| Ctrl+Enter, Esc | correction form | Save, cancel |
| Left, Right | inspector tabs | Move between tabs |
| F6, Shift+F6 | anywhere | Move between panes (shell) |

Single-letter keys work only when focus is not in a text field.

## Accessibility

**Focus order.** Slot view: view bar controls → grid (one tab stop; arrow
keys move the current tile) → Load more. Viewer: back button → Hide →
Save original as… → previous → next → Fit and 1:1 → zoom out → zoom in →
file stepper → backdrop → stage. The inspector follows through F6 or Tab:
tabs (one tab stop) → each Correct button → made-from rows → Copy buttons
→ Save original as…. Opening the viewer puts focus on the stage; Esc puts
it back on the grid with the same tile current.

**Pan and zoom without a pointer.** Every pointer action has a key: F, 1,
+ and − for zoom, arrows for pan, Home to centre. The stage is focusable
and shows the 2 px focus ring inside its edge.

**Screen-reader labels** (Flutter `Semantics`)

| Element | Label |
|---|---|
| Grid | list "Candidates in Held 48, 10 shown" |
| Tile | "gear_v8.png, 3 of 10, Approved, selected for this slot, PNG, 48 by 48, captured by you 15:12"; failed previews add the reason ("too large to preview"); hidden ones add "hidden" |
| Stage | image "gear_v8.png, 48 by 48 pixels, fitted" or "at 16 times"; with no preview, "gear_hires.png, no preview" and the failure card is read as a group |
| Zoom readout | polite live region: "Fit", "16 times" |
| Previous, next | "Previous candidate (Page Up)", "Next candidate (Page Down)"; after a move: "gear_v7.png, 4 of 10" |
| Backdrop buttons | "Checker", "Black", "Grey", "White", each with pressed state |
| Tabs | tablist "Candidate details"; later tabs are not in the tree until they exist |
| Claim row | "Model, sprite-diffusion 2.1, from you at capture 15:12" and its button "Correct model" |
| Correction | form labelled by its field; errors are tied to the field and announced assertively; the conflict alert takes focus |
| Made-from row | button "Open prop_sheet_3x3.png, Darksail props › Prop sheet, role sheet" |
| Copy hash | "Copy the full SHA-256 of gear_v8.png" |
| Toast | status: "Hid gear_v4.png. It stays in the record; turn on Show hidden to see it." |
| Arrivals | polite, grouped within 2 s, as in capture |

**Contrast** (WCAG ratios from the token values; translucent fills
composited on what they sit on)

| Pair | Dark | Light |
|---|---|---|
| selectedInk on selectedFill | 9.0 | 7.4 |
| selectedFill on surface (badge edge) | 8.6 | 7.4 |
| tileCurrentEdge on surface | 4.9 | 4.5 |
| mediaFailInk on mediaFailFill | 12.0 | 15.0 |
| mediaFailMuted on mediaFailFill | 6.6 | 6.9 |
| mediaDamagedInk on mediaDamagedFill | 8.8 | 6.7 |
| overlayTagInk on overlayTagFill over a white backdrop | 8.2 | 8.2 |
| overlayTagInk on overlayTagFill over the light checker | 8.6 | 8.6 |
| subtle (hidden tile text) on surface | 6.2 | 7.1 |
| status inks on fills (approved, rejected, undecided, unreviewed) | 8.5, 8.2, 8.8, 8.3 | 7.0, 6.9, 6.7, 8.2 |
| panThumb over the lighter checker cell | 4.7 | 4.3 |

Every text pair is above 4.5. Every edge and indicator is above the 3:1
needed for non-text UI. Each badge has a word, so none relies on colour
alone.

**Reduced motion.** The grid and viewer swap without animation in any
case. Arrivals keep their tint without fading, as in the shell.

## Tokens

`tokens.json` adds:

- **Colour roles:** `selectedFill` and `selectedInk` (the Selected badge,
  aliasing accent and onAccent), `tileCurrentEdge` (selectionEdge),
  `mediaFail*` (surfaceRaised, text, muted), `mediaDamaged*` (capture's
  warning pair), `hiddenVeil` (surface at 65 %), `stageChrome` (canvas),
  `panThumb` and `panTrack`, and `overlayTag*` (fixed dark in both themes,
  because the stage ignores the theme). The only new values are the two
  pan track colours and the alpha variants.
- **Sizes:** tile stages 96, 144 and 208 with their padding, grid gaps,
  badge height 20, viewer header 56, bar 44, footer 36, stage margin 24,
  pan track 3, inspector thumbnail 56, made-from thumbnail 36.
- **Zoom:** the step list, the Fit rule, the filters, and the pan steps.
- **Timing:** thumbnail concurrency 2 and the 1 s delay before "Loading…".

They keep their own names, like capture's, so M4 can restyle review state
without touching the viewer. In Flutter they join the `AwTokens` theme
extension.

## Placeholders left for later changes

Turn on "Show placeholders for later changes" in the mockup to see where
they go.

| Area | Owner |
|---|---|
| Review and Select buttons in the viewer header and placement tab; review workspace and filmstrip | M4 `decision-ui` |
| Compare and game-size view | M4 `compare-and-game-size` |
| Decisions tab | M4 |
| GIF playback, clips, Playback tab, frame and time readouts | M5 `playback-ui` |
| Clip placement ("What: a clip") | M5 |
| Request link, Requests tab, gaps, input correction | M6 |
| History tab, filters, "Other matching records" | M7 |

## Decisions

1. **The viewer replaces the grid in the content pane and keeps its
   state.** The image gets the widest stage, the tree and inspector stay,
   and Esc lands exactly where the user left (UI-4).
2. **Click inspects, Enter or double-click opens.** Reading facts across
   many candidates shouldn't mean opening each one.
3. **Below 1× smooth, at 1× and above only whole multiples and nearest
   neighbour.** Pixel art stays crisp at every zoom the user can pick, and
   a shrunken large image doesn't drop pixels unpredictably.
4. **No badge for Unreviewed on tiles.** In M3 every candidate is
   unreviewed, so a badge on every tile would be noise; marked states stand
   out against the unmarked ones.
5. **Selected is a solid accent badge, not a ring.** A ring would look like
   the focus ring and the current-tile ring.
6. **The stage fills the pane; the prototype's Fit clamp is dropped.** The
   clamp sized a web column, and a solo developer judging 32 px sprites
   wants the biggest crisp view.
7. **Hide acts at once with Undo, no confirmation.** Hiding never deletes
   (ADR-018), and the M3 exit check hides several in a row.
8. **Only a damaged stored copy uses the warning colour.** The other
   reasons are limits of the image, not problems with the library.
9. **The viewer shows a GIF's first frame and says so.** ADR-009 makes
   version 1 still-only, and stating the frame count avoids a silent
   mismatch.
10. **Sequences step file by file.** Each file has its own preview state
    under the aggregate budget, so a failure names the file.
11. **Corrections are inline in the facts tab, and the source is always the
    app.** The roadmap asks for a simple correction; the JSON claim form is
    M6.
12. **Made-from is read-only, with a sentence saying so.** Input correction
    is backlog (M6), and an editable-looking list would mislead.
13. **The backdrop is shared by grid and viewer.** One remembered choice
    matches DESIGN §21.3 and keeps thumbnails and the viewer comparable.
14. **Previous and next are Page Up and Page Down.** Arrow keys belong to
    pan in the viewer and to tile movement in the grid; reusing them would
    change meaning with the zoom level.

## Open questions

1. **How does the app tell the `decode-limit` cases apart?** One reason
   covers "too big", "over the sequence budget" and "the pool was busy",
   which need different copy and only one of which is worth retrying.
   - a) `describe` and `thumbnail` add a path-free detail (`size`, `frames`,
     `aggregate`, `busy`) and the header dimensions when known.
     *Recommended:* agents get the same help through `media_describe`.
   - b) One generic message for every `decode-limit`.
   - c) The app guesses "busy" from elapsed time.
2. **GIFs in version 1?**
   - a) First frame as a still, frame count shown. *Recommended:* ADR-009,
     and no timing that could disagree with MED-7.
   - b) Step through frames with `image` 4.13's compositor.
   - c) Play with the `dart:ui` codec, which applies its own delay rules.
3. **Recording a fact that was never recorded at capture?** A correction
   needs an existing assertion, and v1 has no single-claim add (PRV-4).
   - a) Not-recorded fields stay read-only in v1. *Recommended:* matches the
     roadmap's "read-only lists with a simple correction" and adds no tool.
   - b) An app-only core operation that records a first claim.
   - c) Also an MCP tool, which counts against ADR-020's tool budget.
4. **Unreviewed badge on tiles?**
   - a) None; absence means unreviewed. *Recommended* (decision 4).
   - b) A quiet "Unreviewed" badge on every tile.
5. **Slot counts.** The header and tree show "10 candidates · 2 hidden".
   - a) The core adds a cheap per-slot count read. *Recommended:* the
     user checks counts after hiding.
   - b) Count only the loaded pages, with "20+" when more exist.
6. **Fit below 1× breaks DESIGN §14.4's "pixelated filtering" rule.**
   - a) Smooth below 1×, nearest at 1× and above, and amend §14.4.
     *Recommended:* nearest-neighbour shrinking drops rows and columns
     unevenly.
   - b) Nearest everywhere, as §14.4 says now.
7. **What does a made-from row open?** The input may live in another asset
   or project, and isn't necessarily a candidate in this slot.
   - a) The viewer in artwork scope (`artifactId`, no previous and next),
     with Esc back to where the user was. *Recommended.*
   - b) The input's owner asset view.
   - c) A larger preview in the inspector only.
8. **Save original for a sequence.**
   - a) Pick a folder; files are written as their captured names.
     *Recommended.*
   - b) Save the current file only.

## Screenshots

Names are `{dark,light}-<state>.png` at 1440 × 900.

| State | File stem |
|---|---|
| Slot grid: default, small tiles, large tiles on white, M3 data | `grid`, `grid-small`, `grid-large`, `grid-m3` |
| Thumbnails loading | `grid-loading` |
| Show hidden on, candidate hidden with Undo | `grid-hidden`, `grid-hide-toast` |
| Every preview failure in one slot | `grid-reasons` |
| Empty slot, every candidate hidden, failed to load | `grid-empty`, `grid-all-hidden`, `grid-failed` |
| Agent capture arrives | `grid-arrival` |
| Viewer: Fit, 1:1, 16× panned, black backdrop | `viewer-fit`, `viewer-1to1`, `viewer-zoom`, `viewer-black` |
| Large image: Fit below 100 %, 1:1 panned | `viewer-large-fit`, `viewer-large-1to1` |
| Animated GIF, PNG sequence, sequence file over budget | `viewer-gif`, `viewer-sequence`, `viewer-budget` |
| Preview loading | `viewer-loading` |
| Failures: too large, timed out, damaged image, damaged stored copy, unsupported | `viewer-too-large`, `viewer-timeout`, `viewer-invalid`, `viewer-damaged`, `viewer-unsupported` |
| Viewing a hidden candidate | `viewer-hidden` |
| Facts: files section; unknown, none and not recorded | `facts-files`, `facts-states` |
| Placement tab | `placement` |
| Correction: model, prompt, empty value, conflict, saved | `correct`, `correct-prompt`, `correct-error`, `correct-conflict`, `corrected` |
| Placeholders for later changes | `placeholders-grid`, `placeholders-viewer` |
| Compact width (1024 × 720) | `dark-compact-1024-viewer.png`, `light-compact-1024-grid-inspector.png` |
