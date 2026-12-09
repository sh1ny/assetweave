# Decisions, compare and game-size design note (M4)

This note covers everything M4 adds to the screen, for two changes:
`decision-ui` and `compare-and-game-size`. It covers ROADMAP Appendix B rows
UI-6, UI-11 (M4 part), UI-55, UI-60 to UI-72 (v1 part), UI-75 to UI-78,
EXP-12, the app side of EXP-5 to EXP-7, and the two issues the owner folded
into `decision-ui`: #28 (the project page still shows the M1 placeholder
panels) and #29 (no way to create assets or slots in the app).

| File | What it is |
|---|---|
| `mockup.html` | Clickable mockup. Open it in a browser. The bar at the top switches theme, window size and state, and simulates an agent decision, an edited game file and a failed export. Inside the window the buttons, filmstrip, compare marks and keys work. |
| `tokens.json` | Token additions, each mapped to an existing token. |
| `screenshots/` | Every state in both themes at 1440 × 900, plus the review workspace and a four-way compare at 1024 × 720. |
| `design-note.md` | This note. |

The visual authority is the app-shell design, with the capture design for
alerts and the arrival tint, and the M3 viewer design for the grid, stage
and inspector. Images are the content and the chrome stays neutral: the
only colour on screen comes from the artwork, the four review states, the
solid Selected badge and the export state. The owner couldn't be asked
during this pass; the design follows the task brief, ROADMAP M4, DESIGN.md
(ADR-006, ADR-008, §12, §20, §21), the archived M3 specs, issues #28 and
#29, and the project notes. Open points are under
[Open questions](#open-questions).

## Who uses it and for what

A solo developer reviews AI-generated 2D sprites for Darksail, a Godot game,
while coding agents capture candidates over MCP. The M4 job: look at the
candidates for a slot, compare the good ones side by side, check the
favourite at its real size in the game, select it, and see the file appear
in Godot. Agents can record decisions too, but only by relaying the
developer's words, and the app has to show whose decision is whose.

## Which change owns what

| Screen or part | Change | Rows |
|---|---|---|
| Project page: asset overview, empty state, loading and error (replaces `_FutureArea`) | `decision-ui` | #28 |
| New asset form, new slot form | `decision-ui` | #29, UI-55 |
| Asset page with its slot list; stage form and stage history in the inspector | `decision-ui` | UI-55, DEC-12, DEC-18 |
| Slot details with the export target field | `decision-ui` | UI-55, EXP-12 |
| Grid badges, the selection summary, "Exported to res://…" on the selected tile | `decision-ui` | UI-20 (v1), EXP-12 |
| Review workspace: header, state cells, IDs, mismatch alert, decision bar, filmstrip | `decision-ui` | UI-6, UI-75, UI-76 |
| Review buttons, Select, the selected-rejection dialog | `decision-ui` | UI-60 to UI-72 (v1) |
| Decisions tab: status, review with a reason, history, audit record | `decision-ui` | UI-60 to UI-72 (v1), DEC-13, DEC-18 |
| Conflict, save-failed and loading states for every decision form | `decision-ui` | UI-11 |
| Export feedback: state cell, decision bar alert, edited-game-file dialog, tree marker, status bar count | `decision-ui`, built on the statuses `godot-export` returns | EXP-5 to EXP-7, EXP-12 |
| Compare marks (tile and filmstrip checkboxes, X, the Compare button) | `compare-and-game-size` | UI-77 |
| Compare view, 2 to 4 columns | `compare-and-game-size` | UI-77 |
| Game size mode, tile-size setting, footprint field, reference sprite | `compare-and-game-size` | UI-78 |

`decision-ui` can ship before `compare-and-game-size`. Until it does, the
Game size segment and the Compare button are left out, not disabled.

## Flows

1. **Start a project (#28, #29).** A new project shows "No assets in
   Darksail UI yet" with **New asset**. The button opens the New asset form
   in the inspector with focus in Name. **Create asset** (Ctrl+Enter) adds
   the asset, selects it in the tree and opens its page, where **New slot**
   does the same for a slot. The tree has a quiet "+ New asset" row under
   the open project's assets and "+ New slot" under the open asset's slots.
2. **Review a slot.** Pick a slot. The grid shows review badges, the solid
   Selected badge, and "Exported to res://art/gear/held_48.png" on the
   selected tile. The header repeats the selection and its export state.
   Enter or double-click opens the review workspace on that candidate.
3. **Decide.** In the review workspace, **Approve** (A), **Undecided** (U)
   and **Reject** (R) save at once. **Select for Held 48** (S) selects and
   exports. Page Up and Page Down move through the slot; the filmstrip shows
   where you are. To add a reason, use the Decisions tab in the inspector.
4. **Reject the selected candidate.** Reject opens a dialog: keep it
   selected, clear the selection, or select another candidate instead
   (DEC-5, DEC-6).
5. **Compare.** Mark 2 to 4 candidates with X (or the checkbox on a tile or
   filmstrip item), then **Compare 3**. Each column has its own review
   buttons and Select. Esc goes back.
6. **Check game size.** **Game size** (G) in the view bar shows the
   candidate at the project's tile size, next to a reference sprite, on a
   tile grid. It works in the single view and in compare.
7. **See it in Godot.** After Select, the state cell reads "Exporting to
   res://art/gear/held_48.png…", then "Exported to … · 16:48". Godot picks
   the file up when its window regains focus (EXP-8).
8. **Agent decision.** An agent records "Select v9 for Held 48, because I
   said so." The slot selection cell, the filmstrip item and the new history
   entry take the arrival tint. The history shows the instruction as a
   quote, labelled "Your instruction, as the agent reported it". A polite
   announcement reads it out.
9. **Back.** Esc or "← Held 48" returns to the grid with the same slot,
   filters, tile size, scroll position and current tile (UI-6).

## Project and asset pages (#28)

The project page drops both `_FutureArea` panels and the sample tiles.

- **Header:** name, "Created 3 Dec · Revision 6 · 3 assets", the notes, and
  **New asset**.
- **Assets:** one row per asset: the selected art of its first selected slot
  (56 px), the name, the stage as a quiet pill, "3 slots · 1 selected", and
  one export line: "Every selection exported", "1 of 3 slots exported" or
  "1 export needs attention" (warning). On the right, one 40 px stage per
  slot showing its selection, or an empty dashed square. A row opens the
  asset page.
- **Empty project:** "No assets in Darksail UI yet" / "An asset is one thing
  in your game, such as a character, a prop or an icon. Give it a slot for
  each place it's used, then capture candidates into the slots and pick
  one." / "Agents connected to this library can create assets too." with
  **New asset** as the primary button.
- **Loading:** three skeleton rows. **Failed:** "Couldn't load the assets in
  Darksail props." / "The library is busy right now. Nothing was changed.
  Try again in a moment." with **Try again**.

The asset page has the same shape: header with name, stage, revision, notes
and **New slot**, then one row per slot with its selection, candidate count
and export line. Empty: "No slots in Prop sheet yet" / "A slot is one place
the asset is used in the game, such as Held 48 or Icon 32. Each slot holds
candidates and at most one selection, which AssetWeave exports to the game."

## Forms (#29, UI-55)

All forms live in the inspector (decision 3) and follow UI-11 and UI-12:
they send the expected revision, keep the draft across tab and view switches,
and never retry on their own. Ctrl+Enter saves, Esc cancels. A newly opened
form takes the arrival tint once so the eye finds it after a click in the
content pane.

| Form | Fields | Copy and checks |
|---|---|---|
| New asset (project inspector) | Name (1 to 200 characters, trimmed), Notes (optional, up to 16,384) | Empty: "Enter a name for the asset." Over 200: "Use 200 characters or fewer. This has 215." Duplicate asset names are allowed (CAT-2, CAT-3), so there's no check. Save failed: "Couldn't create the asset." / "The library is busy right now. Your draft is still here. Try again in a moment." |
| New slot (asset inspector) | Name | Hint under the field: "Exports to res://art/gear/held_48.png. Change it in the slot details after you create it." Duplicate (CAT-6): "Gear already has a slot called Held 48." / "Slot names count as the same when they differ only in case or spacing. Nothing was created." with **Open Held 48**. Afterwards the slot opens on its empty grid with "Created Floor 64 in Gear. Capture artwork into it, or ask an agent to." |
| Stage (asset inspector) | Stage (1 to 200 characters), Reason (optional) | Chips for stages used before in this library: "Concept", "Generating", "Picking a favourite", "Final". **Save stage**, **Cancel**, **Clear stage** (sets null). Hint: "Up to 200 characters. Recorded as your decision in the app, revision 5." The stage never changes on its own (DEC-12). |
| Export target (slot details) | Path under a fixed `res://art/` prefix | Shows "Default, from the asset and slot names." or "Set by you." with **Change** and **Use default**. Overlap (§20.1): "Gear › Held 48 already exports to res://art/gear/held_48.png. Pick another path." Escaping the folder: "Use a path inside res://art/." |

Conflicts in every form use the UI-11 alert inside the form, which takes
focus: "The stage changed while you were editing." / "An agent set it to
"Final art" at 16:45 (revision 5), relaying "Gear is done, mark it final."
Your draft is still here." with **Use latest revision** and **Adopt revision
5 as base, keep my draft**.

## Slot grid additions

- **Badges:** Selected (solid accent, first), then Approved, Undecided or
  Rejected. Unreviewed still has no badge on tiles (M3 decision 4).
- **Selected tile:** the meta line becomes the export line, "✓ Exported to
  res://art/gear/held_48.png", or the short failure or edited-file text.
- **Header:** "Gear · 9 candidates · Target res://art/gear/held_48.png", then
  a 28 px thumbnail with "Selected: gear_v8.png" and the export line.
- **Compare marks:** a checkbox in each tile's top-left corner, shown on hover
  and on the current tile, and on every tile once one is marked. X toggles
  the current tile. The view bar reads "3 marked · Clear marks · Compare 3".
  A fifth mark is refused: "Compare shows up to 4 candidates. Remove one
  first."

## Review workspace (UI-75, UI-76)

It replaces the M3 viewer in the content pane and keeps everything the
viewer had: Fit, 1:1, zoom, pan, backdrop, Hide, Save original as…, previous
and next. From top to bottom:

1. **Header:** "← Held 48", the name, all badges including a quiet
   Unreviewed, Hide, Save original as…, ‹ "3 of 9" ›.
2. **State cells**, one row, three cells and an IDs toggle:
   - **Viewing:** "gear_v8.png" / "PNG · 48 × 48 · revision 2".
   - **Review in Held 48:** the state badge / who and when ("You · 15:20" or
     "Agent, your instruction · 14:54").
   - **Held 48 selection:** the selected candidate ("gear_v8.png (this
     one)"), who selected it and when, and the export line.
   - **IDs** opens a row with the candidate, artwork and slot IDs in mono.
3. **Identity mismatch** (UI-75), when the open candidate is no longer
   placed in this slot: "gear_v6.png isn't a candidate in Held 48 any more."
   / "Its placement was hidden while you were looking at it, so Review and
   Select are off here. Pick a candidate from the filmstrip, or go back to
   the grid." with **Back to Held 48**.
4. **View bar:** Fit · 1:1 · Game size, zoom, backdrop, and **Compare…**.
5. **Stage**, as in M3.
6. **Decision bar:** "Review" with **Approve A**, **Undecided U**,
   **Reject R** as toggle buttons. The current state is pressed and carries
   its status colour and its word. On the right, the export line, then the
   primary **Select for Held 48 S** (40 px high, the only filled button in
   the workspace). When this candidate is the selection, the button turns
   into a solid "✓ Selected for Held 48" that isn't a control; clearing is
   in the Decisions tab and the rejection dialog. Unreviewed has no button
   here; it's in the Decisions tab, since going back to unreviewed is rare.
7. **Filmstrip:** "Alternatives in Held 48 · 9 of 11 loaded · newest first".
   Items are 128 px (88 px at the compact width) with a 96 px stage, the
   name and a state line ("● Selected · Approved", "○ Unreviewed"). The
   viewed item has the current-tile ring and a 2 px accent bar above it. One
   tab stop; arrows move, Enter views, X marks for compare. **Load more** ends
   a paged list.

The inspector opens on the **Decisions** tab in the review workspace and
keeps Facts and Placement from M3.

## Review and Select

- **Review buttons save at once** with the expected candidate revision
  (DEC-2). A toast confirms: "Approved: gear_v9.png. Revision 2." There's no
  Undo; another review is the undo, and the history keeps both (decision 4).
- **Select saves at once** with the expected slot and candidate revisions
  (DEC-9), then the export runs. The toast reads "Selected gear_v9.png for
  Held 48." with **Undo**, which selects the previous candidate again as a
  new decision (open question 2).
- **A rejected candidate can be selected** (DEC-3). Nothing warns; the
  badges show both facts.
- **Viewing never decides** (DEC-20, UI-7). Opening, stepping, comparing and
  game size change nothing.

### Rejecting the selected candidate (DEC-5, DEC-6)

Reject on the selected candidate opens a modal dialog instead of saving:

> **Reject gear_v8.png?**
> It's the selected candidate for Held 48, exported to
> `res://art/gear/held_48.png`. Choose what happens to the selection.

- **Keep it selected:** "The review changes to Rejected. The game file stays
  as it is." (default, focused first)
- **Clear the selection:** "Held 48 has no selection. The exported file stays
  in Darksail and is marked stale." When the project removes unmodified
  files on clear (EXP-6): "…AssetWeave removes it unless you've edited it."
- **Select another candidate instead:** "AssetWeave exports it to the same
  path." A list of up to four other candidates appears (thumbnail, name,
  state, time) with **Show all 7**; the first approved one is preselected.
  With no other candidate the option is disabled with "No other candidate in
  Held 48."
- **Reason** (optional).
- The primary button names the result: **Reject and keep it selected**,
  **Reject and clear the selection**, **Reject and select gear_v7.png**.
  **Cancel** and Esc close it with nothing saved.

## Decisions tab

1. **Status:** Review ("Approved · revision 2" / "You, in the app ·
   15:20"), the slot ("Selected", or "Not selected. gear_v8.png is."),
   Export, and the asset's Stage.
2. **Review with a reason:** a four-way choice (Unreviewed, Undecided,
   Approved, Rejected), a Reason field ("Why, in a sentence. Kept in the
   history.", up to 16,384 characters with a counter), **Save review**, and
   **Select with this reason** or **Clear selection…**. Lead text: "The
   buttons under the image save at once. Use this to add a reason."
3. **History,** two views: "This candidate" (its reviews) and "Held 48
   selections". Newest first. Each entry: an icon, the state badge or
   "Selected gear_v9.png" / "Cleared the selection", the revision, who and
   when, the reported instruction or the reason, and **Audit record**.
4. **Audit record** expands in place: Channel (`app` or `reported`),
   Recorded by (`app` or `agent`), Action text or Instruction, Recorded (full
   time), Revision, Disposition (reviews), Rationale, Audit event ID.

Stage history sits in the asset inspector in the same entry format.

## Agent decisions next to yours (DEC-13, DEC-14, ADR-006)

The two channels differ by a word and an icon, never by colour alone.

| | Your decision in the app | An agent's decision |
|---|---|---|
| Who line | person icon, "You in the app · 15:20" | small outlined tag with a robot icon, "Agent relayed your instruction · 16:50" |
| Text shown | your reason, if any: "Reason: Cleaner outline than v7…" | the instruction as a quote with a 2 px rule: "Your instruction, as the agent reported it" / "Select v9 for Held 48, because I said so." |
| Audit record | Channel `app`, the synthesised action text in mono | Channel `reported`, the instruction |
| State cells | "You · 15:21" | "Agent · 16:50" |
| When it arrives | (you just did it) | arrival tint on the state cell, filmstrip item and history entry; polite announcement with the instruction |

Instructions and reasons render as plain, inert text (UI-14, SEC-11).

## Export feedback (EXP-5 to EXP-7, EXP-12)

The export never blocks or undoes the decision, and the copy always says the
selection is saved.

| Status | Where it shows | Copy | Actions |
|---|---|---|---|
| written | state cell, decision bar, selected tile, slot header, slot details | "✓ Exported to res://art/gear/held_48.png · 16:48" | (none) |
| writing | same places, with a small spinner (static under reduced motion) | "Exporting to res://art/gear/held_48.png…" | (none) |
| pending (at start, §20.3) | same, status bar "Exporting…" | "Export pending · retrying once at start" | (none) |
| failed | error alert in the decision bar; warning mark on the slot in the tree; status bar "1 export needs attention" | "Selected, but the export failed" / "held_48.png is open in another program, so it couldn't be replaced. The selection is saved." | **Try again** |
| blocked-modified, from your Select | modal alert dialog, then the decision-bar alert | see below | **Keep the file in Darksail** (default), **Overwrite with gear_v9.png** |
| blocked-modified, kept or from an agent | warning alert in the decision bar, tree mark, status bar count; no dialog | "Selected, but held_48.png wasn't overwritten" / "The file in Darksail was edited after the last export. You kept it." | **Overwrite…** |
| kept (selection cleared) | state cell, slot details | "Selection cleared. res://art/gear/held_48.png stays in the game (stale)" | (none) |
| not connected | same places; game chip says "No game project" | "Not exported: no game project is connected" | (the chip opens setup) |

**Edited game file dialog:**

> **held_48.png was changed outside AssetWeave**
> You selected gear_v9.png for Held 48, and the selection is saved. The file
> at `res://art/gear/held_48.png` no longer matches what AssetWeave exported
> at 15:21, so it wasn't overwritten.
> [In Darksail now, changed today 16:20 · 1.9 KB] [gear_v9.png, your
> selection · 1.7 KB]
> If you keep the file, Held 48 shows "Not exported" until you overwrite it
> or select again.

Focus starts on **Keep the file in Darksail**, the choice that loses
nothing. Esc keeps the file. An agent's blocked export never opens a dialog
in your face; it shows as the warning state.

## Compare (UI-77)

- **Entry:** Compare N in the grid's view bar, Compare… or C in the review
  workspace (the viewed candidate joins the marked ones), or X on filmstrip
  items while comparing.
- **Columns:** 2, 3 or 4 side by side, separated by 1 px lines. Four become
  2 × 2 below 1280 px wide. Each column: a number tag, the name and a remove
  button; a line with all badges and size and time; the stage; review
  buttons in a row of three; then **Select for Held 48**, or a solid
  "Selected for Held 48" badge.
- **One scale for all.** Every column uses the same zoom, picked so the
  largest candidate fits (the line under the columns says "Every column uses
  the same scale (6×), set by the largest candidate (48 px), so sizes compare
  truthfully."). Pan is linked. Fit, 1:1, zoom, backdrop and Game size apply
  to every column (decision 8).
- **Active column:** ← and → move it; it gets the selection tint on its
  header and a 1 px inner ring. A, U, R and S act on it. Clicking a column
  makes it active.
- **Selected-rejection** in a column opens the same dialog.
- **Game size in compare** puts all candidates on one tile grid, numbered 1
  to 4, with the reference sprite, and lists their names and badges below.

## Game size (UI-78)

- **Scale:** the game project's tile size on a 1920 × 1080 screen, default
  48 px, range 8 to 256. "Change…" opens a small popover: "Tile size on a
  1920 × 1080 screen [48] px" / "Darksail's tiles are about 37–57 px at
  1080p. Saved for this game project, so every asset uses it." Out of range:
  "Use a tile size from 8 to 256 px."
- **Footprint:** the slot's size in tiles, default 1 × 1, two small number
  fields in the view bar. The candidate is scaled so its longer side fills
  the footprint, nearest-neighbour, the way the game draws it. A 48 px sprite
  in a 1 × 1 footprint at 48 px per tile shows at exactly 1×.
- **Stage:** the flat mid-grey backdrop with a 1 px tile grid and a ground
  line. The reference sprite (here Base body › Front 64's selection) stands
  next to the candidate for scale. The tag "1 tile = 48 px, as on a 1920 ×
  1080 screen · nearest-neighbour" sits bottom right, and a 3× detail inset
  top left.
- **Large images:** a 1280 × 960 concept shrinks to its footprint with
  smooth filtering, which is what it would look like if someone dropped it
  in as is.

## Empty, loading, error and conflict states

| State | Where | Copy |
|---|---|---|
| No assets | project page | see [Project and asset pages](#project-and-asset-pages-28) |
| No slots | asset page | as above |
| No candidates | slot grid | M3's empty slot text, unchanged |
| Loading | project page | three skeleton rows |
| Loading | review workspace | skeleton state cells, disabled decision buttons, placeholder filmstrip items, "Loading…" on the stage, skeleton Status in the inspector |
| Load failed | project page | "Couldn't load the assets in Darksail props." / "The library is busy right now. Nothing was changed. Try again in a moment." |
| Save failed | decision bar | "Couldn't save the review." / "The library is busy right now. Nothing was changed. Try again in a moment." **Try again** |
| Review conflict | decision bar, takes focus | "gear_v9.png changed before your review was saved." / "An agent reviewed it as Rejected at 16:41 (revision 2), relaying "Too similar to v8, reject it." Your draft: Approved. Nothing was saved." **Use latest revision**, **Adopt revision 2 as base, keep my draft** |
| Select conflict | decision bar, takes focus | "Held 48's selection changed before yours was saved." / "An agent selected gear_v7.png at 16:42 (slot revision 5). Your draft: select gear_v9.png. Nothing was saved and nothing was exported." same two actions |
| Stage conflict | stage form | see [Forms](#forms-29-ui-55) |
| Duplicate slot | new slot form | see [Forms](#forms-29-ui-55) |
| Identity mismatch | review workspace | see [Review workspace](#review-workspace-ui-75-ui-76) |

For a quick action, the "draft" in UI-11 is the action you tried. Adopting
re-runs it against the new revision when you press it; nothing retries on
its own.

## Keyboard

| Key | Where | Does |
|---|---|---|
| Enter, double-click | grid | Open the current candidate in the review workspace |
| X | grid, review, filmstrip, compare | Mark or unmark for compare |
| A, U, R | review, compare (active column) | Approve, Undecided, Reject. R on the selected candidate opens the dialog. |
| S | review, compare (active column) | Select for this slot and export |
| C | review | Compare the viewed candidate with the marked ones |
| G | review, compare | Game size on and off |
| F, 1, +, −, arrows | review | Fit, 1:1, zoom, pan (M3) |
| Page Up, Page Down | review | Previous, next candidate |
| ←, → | compare | Move the active column |
| Arrows, Enter | filmstrip | Move, view |
| Ctrl+Enter, Esc | any form or dialog | Save, cancel |
| Esc | review, compare | Back to the grid, same slot, filters and tile (UI-6) |
| F6, Shift+F6 | anywhere | Move between panes (shell) |

Single-letter keys work only when focus isn't in a text field, and never
while a dialog is open.

## Accessibility

**Focus order, review workspace:** back → Hide → Save original as… →
previous → next → IDs → view mode → zoom → backdrop → Compare → stage →
Approve → Undecided → Reject → Select (or the export alert's action first
when there is one) → filmstrip (one stop) → Load more. The inspector follows
by F6 or Tab: tabs → review choice → Reason → Save review → Select with
this reason → history views → each Audit record toggle.

**Focus moves:** opening the workspace puts focus on the stage. A conflict or
save-failed alert takes focus. The selected-rejection dialog focuses "Keep it
selected"; the edited-file dialog focuses "Keep the file in Darksail". Both
trap Tab and return focus to the button that opened them. **New asset** and
**New slot** move focus to the form's Name field. After a form saves, focus
goes to the new item in the tree.

**Screen-reader labels** (Flutter `Semantics`)

| Element | Label |
|---|---|
| Review buttons | toggle buttons "Approve, A", "Undecided, U", "Reject, R" with pressed state |
| Select | "Select gear_v9.png for Held 48 and export it, S"; the selected state reads "gear_v8.png is selected for Held 48" |
| State cells | group "Decision state": "Viewing gear_v8.png, revision 2", "Review in Held 48: Approved, by you at 15:20", "Held 48 selection: gear_v8.png, this one, exported to res://art/gear/held_48.png at 15:21" |
| Filmstrip | listbox "Alternatives in Held 48"; item "gear_v9.png, 1 of 9, Unreviewed, marked for compare" |
| Compare column | region "Column 2: gear_v8.png, Selected, Approved"; "active" when active |
| Compare mark | checkbox "Mark gear_v9.png for compare" |
| History entry | "Selected gear_v9.png, slot revision 5, by an agent relaying your instruction at 16:50: Select v9 for Held 48, because I said so." |
| Export line | live region (polite): "Exporting…", then "Exported to res://art/gear/held_48.png" |
| Export failure | alert (assertive): "The export failed. The selection is saved." |
| Dialogs | dialog and alertdialog, labelled by the title, described by the first paragraph |
| Agent arrivals | polite, grouped within 2 s, as in capture |
| Game-size stage | image "gear_v8.png at game size, 48 pixels, 1 by 1 tiles, next to Base body" |

**Contrast** (WCAG ratios from the token values)

| Pair | Dark | Light |
|---|---|---|
| exportOk on cellFill | 11.6 | 7.6 |
| exportBlocked on cellFill | 12.4 | 7.2 |
| exportFailed on cellFill | 10.6 | 7.8 |
| subtle on cellFill | 6.5 | 6.4 |
| text on quoteFill | 12.0 | 15.0 |
| quoteEdge on quoteFill (non-text) | 3.6 | 4.1 |
| compareMarkInk on compareMarkFill | 9.0 | 7.4 |
| compareMarkFill on surface (non-text) | 8.6 | 7.4 |
| selectionInk on compareActiveFill | 10.4 | 9.8 |
| compareActiveEdge on surface (non-text) | 4.9 | 4.6 |
| text on arrivalFill | 10.6 | 13.7 |
| status inks on fills (pressed review buttons) | 8.5, 8.8, 8.2 | 7.0, 6.7, 6.9 |
| selectedInk on selectedFill | 9.0 | 7.4 |

Every text pair passes 4.5:1, and every edge and indicator passes 3:1.
States always carry a word as well as a colour.

## Tokens

`tokens.json` adds roles, all aliases of existing tokens: `cellFill`
(chrome), `quoteFill` and `quoteEdge` (surfaceRaised, controlLine),
`compareMark*` (accent, onAccent), `compareActive*` (selectionFill,
selectionEdge), `filmViewedEdge` (tileCurrentEdge), `reviewPressed*` (the
status pairs) and `export*` (successInk, subtle, errorInk, warningInk). New
values: only the game-size grid (`gameGrid`, white at 14 %) and ground line
(white at 30 %), which sit on the stage and so ignore the theme. Sizes: state
cells 52, decision bar 56, Select 40 high, filmstrip items 128 and 88 with
stages 96 and 72, dialog 520, popover 320, quote rule 2, game tile 48 (8 to
256), footprint 1 × 1, detail inset 3×. One elevation: `dialog`. No new
motion.

## Decisions

1. **The project page shows the assets, not placeholders (#28).** A page
   that lists what exists and what is exported is useful every day, and an
   empty project gets one clear way forward.
2. **Create from the app with a name and nothing else required (#29).** The
   developer needs to unblock themself without an agent; notes are optional
   and the export target has a default.
3. **Forms live in the inspector.** UI-55 already puts the new slot form
   there, and the content pane stays on the images.
4. **Review buttons save at once, with no Undo.** Reviews can move between
   any states (DEC-1), so the next click is the undo, and the history stays
   honest.
5. **Select is the one primary button and the only one that touches the
   game.** It's the "this one" act of ADR-008; approval stays a quiet
   toggle.
6. **Rejecting the selection always asks.** DEC-5 needs a disposition, and
   the game file is at stake.
7. **Reasons go through the Decisions tab, not a prompt on every click.**
   Most reviews need none; asking every time would slow the main loop.
8. **Compare uses one scale for every column.** Fitting each column on its
   own would make a 32 px sprite look as big as a 48 px one.
9. **Game size uses tiles, not a raw scale factor.** The roadmap gives
   Darksail's scale in tiles, and AI output often isn't at game resolution.
10. **The edited-game-file prompt defaults to keeping the file.** Nothing
    the developer made by hand should be lost by pressing Enter.
11. **Agent decisions show the instruction as a quote with its label.** The
    authority rule (ADR-006) is the reason the instruction exists; showing it
    verbatim is how the developer checks the agent.
12. **The workspace keeps the M3 viewer intact.** Review is added around
    the stage, so judging the art stays the same as in M3.
13. **The compact filmstrip goes below UI-76's 112 px.** At 1024 × 720 the
    stage would otherwise shrink to about 150 px high.

## Open questions

1. **How should game size be scaled?**
   - a) A tile size per game project plus a footprint in tiles per slot.
     *Recommended:* it works whatever resolution the art was generated at,
     and the roadmap's 48 px default is a tile size. Needs one small slot
     field (core lane).
   - b) One scale factor per project (screen pixels per art pixel). Only
     right if art is always drawn at game resolution.
   - c) A target size in pixels per slot.
2. **Should the S key select at once?** It writes into the game project.
   - a) At once, with Undo in the toast that selects the previous candidate
     again as a new decision. *Recommended:* the export is atomic and
     reversible, and a confirm would slow the main loop.
   - b) S opens a small confirm; Enter selects.
   - c) No key; Select is pointer-only.
3. **Show a preview of the edited game file in the prompt?**
   - a) Yes, read it for the dialog only and never store it (EXP-11 still
     holds). *Recommended:* "keep theirs or overwrite" is a visual choice.
   - b) No preview, only the file's time and size.
4. **Who builds the export feedback UI?**
   - a) `decision-ui`, using the statuses `godot-export` returns.
     *Recommended:* it owns Select, and every message sits in its screens.
   - b) `godot-export`, adding to `decision-ui`'s screens afterwards.
5. **Set the export target in the new slot form?**
   - a) No: name only, the default target shown as a hint, change it in slot
     details. *Recommended:* one write, one error to explain.
   - b) Yes, an optional field, which needs the core to create a slot and its
     target in one transaction.
6. **Which sprite stands next to the candidate in game size?**
   - a) A reference slot the developer pins per game project ("Show next to:
     Base body › Front 64"), off until pinned. *Recommended:* the right
     reference is a game decision, not a guess.
   - b) Always the first selected slot of the same asset.
   - c) No reference, only the tile grid.
7. **Where does "Reset to unreviewed" live?**
   - a) Only in the Decisions tab. *Recommended:* it's rare, and a fourth
     button in the decision bar adds noise.
   - b) A fourth button with Shift+U.

## Screenshots

Names are `{dark,light}-<state>.png` at 1440 × 900, where `<state>` is the
mockup's state key (`?state=<key>` opens it).

| Area | States |
|---|---|
| Project page (#28) | `project-empty`, `project-overview`, `project-loading`, `project-failed` |
| Asset form (#29) | `asset-form`, `asset-form-error`, `asset-form-failed` |
| Asset page and slot form | `asset-page`, `asset-empty`, `slot-form`, `slot-form-conflict`, `slot-created` |
| Slot details and stage | `slot-target`, `stage-form`, `stage-conflict` |
| Grid | `grid-m4`, `grid-marked` |
| Review workspace | `review`, `review-unreviewed`, `review-reason`, `review-loading`, `review-save-failed`, `review-mismatch` |
| Conflicts | `review-conflict`, `select-conflict` |
| Selected rejection | `reject-selected`, `reject-replace` |
| Agent decision and audit | `agent-decision`, `history-audit` |
| Export | `export-running`, `export-done`, `export-failed`, `export-modified`, `export-modified-kept`, `export-not-connected`, `export-cleared`, `export-pending` |
| Compare | `compare-3`, `compare-4`, `compare-game` |
| Game size | `gamesize`, `gamesize-settings`, `gamesize-settings-error`, `gamesize-large` |
| Compact width (1024 × 720) | `{dark,light}-compact-1024-review.png`, `{dark,light}-compact-1024-compare-4.png` |
