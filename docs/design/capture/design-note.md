# Capture design note (M3, `capture-sources`)

This note covers the app side of ROADMAP M3 change `capture-sources`: the file
picker, drag and drop from Explorer onto the workbench and onto an asset or
slot, the ordered file list with reorder and remove, the prompt, model and
producer fields, the "made from" picker, progress for large files, every
refusal and error, captures that arrive from an agent over MCP, and the
desktop startup notice for the content-store check. It covers Appendix B
rows CAP-27 (the file-stability part), CAP-29, CAP-30, CAP-34 to CAP-36,
CS-13 (desktop notice), SEC-5 and UI-40 to UI-52.

| File | What it is |
|---|---|
| `mockup.html` | Clickable mockup. Open it in a browser. The bar at the top switches theme, window size and state, and simulates an agent capture and a 64 MiB capture. Real files dragged from Explorer onto the window also work. |
| `tokens.json` | Token additions for capture, mapped to `../app-shell/tokens.json`. |
| `screenshots/` | Every state in both themes at 1440 × 900, plus the form at the 1024 compact width. |
| `design-note.md` | This note. |

The capture UI uses the app-shell design as its visual authority: the same
panes, tokens, type, focus ring and alert style. The owner could not be
asked during this pass, and no PRODUCT.md exists. The design follows the
task brief, ROADMAP, DESIGN.md, the archived `catalog-assets-slots`,
`content-store` and `capture-core` changes and the project notes. Open
points are listed under [Open questions](#open-questions).

## Where capture lives

Capture belongs to an asset, so it starts from an asset or a slot.

- **Navigation pane.** The selected project expands to its assets, and the
  selected asset expands to its named slots. Asset and slot rows are drop
  targets. Who builds this tree is open question 1.
- **Asset view** (content pane). The header holds the asset name and the one
  primary action, **Capture artwork…** (Ctrl+O). The body lists captured
  artwork, newest first. The tiles are stand-ins until `media-and-viewer`
  replaces them with the slot candidate grid, thumbnails and the viewer. The
  viewer bar keeps its place above the grid.
- **Capture form** (content pane). It replaces the asset view body, as the
  shell's create-project form does. The breadcrumb reads
  "Projects › Darksail props › Gear › Capture artwork". The navigation pane
  stays visible, so more files can still be dropped on another slot.
- **Inspector.** In the form it shows "This capture": destination, slot,
  kind, file count and size, and which facts will be recorded. It ends with
  one line: capturing stores an exact copy, never reviews or selects, and
  leaves the original files where they are.
- **Notice bar.** The startup check notice sits under the toolbar, full
  width. A status bar item reopens it.

## Flows

1. **Pick files.** "Capture artwork…" or Ctrl+O opens the Windows file
   picker. Choosing files opens the form with them in it. Cancelling the
   picker leaves the user where they were. With a slot selected in the tree,
   the slot is preset.
2. **Drop on the workbench.** Dragging files over the content pane shows a
   full-pane drop target: "Drop to capture to Gear". The text below says the
   files open in the form first and nothing is saved yet. Dropping opens the
   form.
3. **Drop on an asset or slot.** Dragging over a tree row marks that row as
   the target and shows "Drop to capture to Icon 32" under it. Dropping
   opens the form for that asset with the slot preset.
4. **Add more.** In the form, dropped files and "Add files…" append to the
   end of the list.
5. **Check and capture.** The user checks order and names, fills in details
   and presses Capture (Ctrl+Enter). Small captures finish without a
   progress display. Larger ones show progress in the action bar.
6. **After a capture.** The form stays open, ready for the next files. It
   keeps the slot, kind, model, producer and made-from artwork, and clears the
   files, name, notes and prompt. A banner names what was captured, says what
   was kept, and offers "Clear them" and "Back to Gear". This suits the
   M3 exit check where nine props cut from one sheet are captured one by one,
   each with the sheet as input.
7. **Several single files with one kind.** Dropping nine PNGs with kind PNG
   is invalid (only `png-sequence` takes several members). The files error
   offers "Use PNG sequence" and "Capture 9 separately". The second runs nine
   captures with the same details, one operation each, and the progress reads
   "Artwork 4 of 9" (open question 2).
8. **Agent capture.** An agent calls `capture_files`. The change watcher
   picks up the commit and the artwork appears in the list (see
   [Live arrivals](#live-arrivals)).

### The form

Sections, top to bottom, in a single column up to 760 px wide:

1. **Files.** The ordered list, then a drop strip with "Add files…", then the
   limit hint "Up to 128 files, 32 MiB each, 128 MiB in total." The legend
   carries a running total ("4 files · 3.5 MiB of 128 MiB"). For more than one
   file the hint adds "The order here is the frame order." Each row has the
   ordinal, a 40 px tile, the file name, kind and size, and Move up, Move
   down and Remove buttons. The tile shows the extension until thumbnails
   exist (open question 3).
2. **Details.** Name (required), Kind and Slot side by side, then Notes.
   - Name is filled in from the first file's name without its extension,
     only while the field is empty. Once the user edits it, it stays as
     typed.
   - Kind starts as "Detect from files: PNG" (one PNG → `png`, one GIF →
     `gif`, several PNGs → `png-sequence`, anything else → `opaque`). Picking a
     kind fixes it. The file picker's filter follows the kind: PNG kinds show
     `*.png`, GIF shows `*.gif`, "Other file" shows all files, and "Detect"
     shows images first with "All files" as the second filter.
   - Slot lists this asset's slots, plus "No slot (keep on the asset)". The
     hint says the capture is placed as an unreviewed candidate.
3. **How it was made.** "Saved as facts from you. You can correct them
   later." Prompt (multi-line), Model and Producer side by side, then Made
   from. Each filled field becomes a `known` claim with source
   `{kind: "app"}`. An empty field records nothing (`not-recorded`); the app
   never writes `unknown` or `absent` on its own.
4. **Made from.** Chosen artwork shows as rows with a thumbnail, name,
   "Project › Asset", an optional Role field and Remove. "Add artwork…"
   opens an inline picker under the button, not a dialog. Project and Asset
   start on the draft's destination. Each selector loads one page at a time.
   The "Include hidden" switch also shows hidden artwork (ADR-018). The chosen
   asset's artwork appears newest first, with Load more. Enter or a click
   adds or removes an item. Esc or Done closes the picker.

The action bar is sticky at the bottom of the form: Capture, Cancel, and the
Ctrl+Enter and Esc hints. While a capture runs, it becomes the progress
display.

### Progress

Progress appears only when a capture takes longer than 400 ms, so small
sprites never flash a bar.

- One bar covers the whole capture. Reading (the pre-hash pass) and copying
  each count for half of the bytes, so the bar never runs backwards between
  passes.
- Above the bar: the current step and file ("Reading gear_sheet.png") and
  that step's bytes ("18.2 MiB of 30.0 MiB"). For a batch it adds
  "Artwork 4 of 9".
- Below the bar: the steps Check files, Read, Copy, Save, with a check icon
  on finished steps.
- Each file row shows its own state: Queued, Reading, Copying, Copied, or
  Waiting.
- **Stop** is available while files are being checked and read. Nothing has
  been written yet, so stopping leaves no trace. Once copying starts the
  button is replaced by "Copying can't be stopped" (open question 8).
- If a file sends no data for 5 seconds, the line turns amber: "gear_sheet.png
  isn't responding · Waiting · stops after 2 minutes without data". At 120 s
  the core aborts and the stalled-file error appears.
- Fields are read-only during a capture, and drops are refused with "Wait for
  this capture to finish".

### Operation IDs

Each capture gets a new operation ID when the user presses Capture. "Try
again" after a busy or interrupted attempt reuses the same ID while the files
and details are unchanged, so a retry can never create a second artifact
(CAP-10). Any edit, and the "Capture as new" action, start a fresh ID. The app
keeps the ID in memory only (ADR-023).

## States and copy

Messages follow the shell's wording rules: name the problem, say what happened
to the library, then say what to do next. "Nothing was added" or "Nothing was
changed" appears in every failure, so the user knows no half-saved
capture was left behind. Paths never appear; only file names do, and only in the app.

### Checks in the form

These run in the form with the core's rules (CAP-2, CAP-4, CAP-5, CAP-26), so
the common mistakes never reach the core. Errors show on submit, then update as
the user fixes them. A failed submit moves focus to the first invalid item.

| Case | Where | Message |
|---|---|---|
| No files | files section | "Add at least one file." |
| More than 128 files | files section | "A capture can hold up to 128 files. This one has 131." |
| `png-sequence` with one file | files section | "A PNG sequence needs at least two files." |
| Several files, another kind | files section | "9 files can only be captured together as a PNG sequence." + "Use PNG sequence for frames of one animation, or capture each file as its own artwork with the same details." Actions: Use PNG sequence, Capture 9 separately |
| Total over 128 MiB | files section | "These files add up to 140.3 MiB. A capture can hold up to 128 MiB." |
| File over 32 MiB | its row | "41.2 MiB, over the 32 MiB limit for one file. Remove it." |
| Empty file | its row | "prop_03.png is empty. Remove it." |
| Two files with one name | the later row | "Another file has this name. Rename one of them." + Rename (inline field, Enter saves, Esc cancels) |
| Renamed label invalid | its row | "File names can't contain \ / : or be only dots." |
| Name blank | Name | "Enter a name for this artwork." |
| Name over 200 | Name | "Use 200 characters or fewer. This name has 215." |
| More than 128 made-from | Made from | "Up to 128 made-from artworks." |

### Drop refusals

| Case | Shown | Message |
|---|---|---|
| Over a project row | the row turns `refuse*`, no-drop cursor | "Drop on an asset or a slot. A capture belongs to an asset." |
| Over the content pane with no asset open | full-pane refusal | "Pick an asset first" / "Drop the files on an asset or a slot in the list on the left." |
| While a capture runs | full-pane or row refusal | "Wait for this capture to finish" / "Then drop the files again." |
| A folder or a shortcut was dropped | neutral notice in the form after the drop | "Skipped art_batch (folder). Folders and shortcuts can't be captured. Open the folder and drop the files inside it." The other files are added. |
| The library is unavailable | no drop target at all | The shell's library-unavailable screen covers this. |

### Results from the core

Each alert sits above the files section, takes focus, and is announced. The
files and details stay in place.

| Result | Style | Title | Body | Actions |
|---|---|---|---|---|
| `SERVICE_UNAVAILABLE` (busy, lock contention, or an earlier copy that couldn't be inspected) | error | "Nothing was captured." | "The library is busy right now; nothing was changed. Try again in a moment. Your files and details are still here." | Try again (same operation) |
| `INCOMPLETE_CAPTURE`, file changed (size, modified time, file identity or digest) | error + row mark "Changed while it was being captured." | "gear_sheet.png changed while it was being captured." | "Nothing was added to the library. If another program is still saving the file, wait until it finishes, then capture again." | Capture again |
| `INCOMPLETE_CAPTURE`, file gone or unreadable | error + row mark | "gear_v3.png can't be read any more." | "It may have been moved, deleted, or locked by another program. Nothing was added. Remove it, or add it again from its new place." | Remove it, Add files… |
| `INCOMPLETE_CAPTURE`, read stalled 120 s | error + row mark "Stopped responding." | "gear_sheet.png stopped responding." | "No data arrived from the file for 2 minutes, so the capture stopped. Nothing was added. If the file is on a slow or sleeping drive, wake the drive and try again." | Try again |
| Receipt `in-progress` | neutral | "This capture is already running." | "An agent or another AssetWeave window is capturing these files right now. The artwork appears on Gear when it finishes; you don't need to capture it again." | Back to Gear |
| `CONFLICT`, different bytes or context | warning | "These files don't match the first attempt." | "A file or a detail changed since this capture was first tried, so it can't be finished as the same capture. Capture it as new artwork instead. Nothing was changed." | Capture as new |
| `CONFLICT`, two stored copies claim the operation | warning | "This capture can't be finished automatically." | "Two stored copies claim it, and AssetWeave won't pick one for you. Nothing was changed. Capture it as new artwork." | Capture as new |
| `CONTENT_UNAVAILABLE` or receipt `unavailable` on retry | warning | "The earlier copy of this capture is damaged." | "Its stored files no longer match what was saved, so it can't be finished. Nothing was changed, and the damaged copy stays as it is. Capture it as new artwork." | Capture as new |
| `INVALID_REQUEST`, metadata over 256 KiB | error + field mark "This prompt is 251 KiB. Shorten it." | "The details are too long to save." | "The prompt, notes and other details add up to more than 256 KiB. Shorten the prompt or the notes, then capture again." | (fix the field) |
| `INVALID_REQUEST` with an issue path | field or row mark | the core's message under the mapped field | — | — |
| `NOT_FOUND` (slot or input missing, for example after a library switch) | error + field mark "Pick the slot again." | "Something this capture points to wasn't found." | "The slot or a made-from artwork is no longer in this library. Pick them again, then capture." | — |
| Internal error | error | "Something went wrong, and nothing was captured." | "The details are in the app log. Your files and details are still here." | Try again |
| `committed` or `orphan` on retry | success | Same as a normal capture: "Captured gear_v3 to Gear › Held 48." | — | — |

The three `INCOMPLETE_CAPTURE` messages need to know which file failed and
why. See open question 7.

### Success

- In the form: "Captured gear_v3 to Gear › Held 48." followed by what was kept
  ("Kept the slot, the model, the producer and the made-from artwork for the
  next capture.") with "Clear them" and "Back to Gear".
- Back on the asset: the new tile has a "New" tag and a 2 px `successEdge`
  ring. The banner adds "It's unreviewed; capturing never reviews or selects
  anything." (CAP-19).
- Screen readers hear "Captured gear_v3. Ready for the next capture."

## Live arrivals

The shell's change watcher (RT-8) picks up a commit made by an agent through
`capture_files`.

1. The status bar shows "Change detected…", then "Up to date · changed
   16:01".
2. On the asset view, the tile appears in its sorted place (newest first)
   with a "New" tag and the shell's `arrivalFill` tint, which holds and then
   fades over 1.6 s. The meta line reads "Agent · 16:01 · Held 48". Artifacts
   carry their capture actor, so unlike projects they can be attributed.
3. With the capture form open, the form is left alone. The asset's tree row
   gets a "1 new" tag until the user returns to the asset.
4. A polite live region says "An agent captured gear_v4.png to Gear." Several
   arrivals within 2 s are announced once: "An agent captured 3 artworks to
   Gear."
5. Selection and scroll position never move.

The app shows nothing while an agent's capture is still running (open
question 4).

## Startup check notice (CS-13)

The app runs the content-store check once after the library opens, on a
background isolate. Nothing waits for it. While it runs, the status bar shows
"Checking library…".

- **Nothing found:** nothing is shown.
- **Something found:** an amber notice bar under the toolbar: "The startup
  check found 1 damaged artwork and 3 leftover copies. Nothing was changed."
  with Details and Dismiss. The status bar keeps "Library check: 4 found"
  until the app closes; clicking it reopens the notice. The notice is neutral
  grey when only leftovers were found, and amber when anything is damaged.
- **Details** expands the bar in place, with counts only and no paths or IDs:
  - *Damaged artwork:* "Its record is in the catalog, but its stored files are
    missing or changed. The record and its history stay; its image can't be
    shown or exported."
  - *Unfinished copies:* "Captures that stopped before they finished. They are
    kept as evidence, take some disk space, and appear nowhere else."
  - *Stored but not recorded:* "Captures whose files were stored but never
    added to the catalog, usually because AssetWeave or an agent stopped at
    that moment. An agent that retries the same capture finishes it;
    otherwise they stay as they are."
  - Footer: "AssetWeave never repairs or deletes these by itself. Agents get
    the same report from `capture_recovery`." A placeholder marks where a
    recovery view could go (open question 5).
- **Check failed:** a neutral bar: "The startup library check couldn't
  finish. Capturing and browsing still work; the check runs again next time
  AssetWeave starts."
- The notice shows once per app start (open question 6).

## Keyboard and accessibility

**Shortcuts**

| Key | Where | Does |
|---|---|---|
| Ctrl+O | asset view, or a focused asset or slot row in the tree | Opens the file picker, then the form for that asset or slot |
| Ctrl+O | capture form | Add files… |
| Shift+F10 or the Menu key | asset or slot row | Context menu with "Capture files to Icon 32…" |
| Ctrl+Enter | form | Capture |
| Esc | form | Closes the made-from picker if open, else cancels the form (focus returns to "Capture artwork…") |
| Up, Down | file list | Move between rows |
| Alt+Up, Alt+Down | file row | Move the file up or down |
| Delete | file row | Remove the file |
| F2 | file row | Rename the file's label |
| Up, Down, Enter, Esc | made-from list | Move, add or remove, close |
| F6, Shift+F6 | anywhere | Move between panes (shell) |

**Drag-and-drop alternatives.** Every drop target has a keyboard and
pointer equivalent. The workbench drop equals "Capture artwork…". A drop on an
asset or slot equals Ctrl+O, or the context menu, on that tree row. A drop
into the form equals "Add files…". Reordering never needs dragging; the
buttons and Alt+arrows do it.

**Focus order in the form.** Alert (when present; it takes focus) → file list
(one tab stop; the focused row's buttons follow it) → Add files… → Name → Kind
→ Slot → Notes → Prompt → Model → Producer → each made-from row's Role and
Remove → Add artwork… → Capture → Cancel. The inspector follows via F6. After
a capture, focus goes to the drop zone's "Add files…" button, so the next
capture starts with Enter.

**Screen-reader labels** (Flutter `Semantics`)

| Element | Label |
|---|---|
| File list | "Files, in capture order, 4 items" |
| File row | "File 2 of 4, gear_spin_02.png, PNG, 870 KiB", plus the error when there is one |
| Row buttons | "Move gear_spin_02.png up", "Move … down", "Remove …", "Rename …" |
| Drop zone | "Drop more files here, or add them from a folder" (the button says "Add files…") |
| Progress bar | `progressbar` "Capture progress", value as a percentage, value text "Copy, 73 percent" |
| Step list | "Check files, done", "Read, done", "Copy", "Save" |
| Phase changes | polite: "Capturing. Checking files.", "Reading files.", "Copying into the library.", "Captured gear_v3." |
| Core errors and failed submits | assertive alert |
| Made-from picker | group "Pick made-from artwork"; list "Artwork on this asset, newest first", multi-select; options expose selected state |
| Tree drop target | announced on drop only: "Capture form opened with 2 files." |
| Notice bar | region "Library check"; Details exposes its expanded state |
| Status bar check item | "Library check found 4 items. Show details." |

Drop overlays are visual only (`aria-hidden`); the result of the drop is
announced instead.

**Contrast** (WCAG ratios, measured from the token values; translucent fills
composited on `surface`)

| Pair | Dark | Light |
|---|---|---|
| noticeInk on noticeFill | 12.0 | 15.0 |
| warningInk on warningFill | 8.8 | 6.7 |
| warningEdge on warningFill | 3.8 | 3.5 |
| successInk on successFill | 8.5 | 7.0 |
| successEdge on surface | 4.1 | 3.4 |
| dropInk on dropFill | 9.8 | 8.9 |
| dropEdge on dropFill | 4.1 | 3.8 |
| refuseInk on refuseFill | 8.8 | 7.2 |
| refuseEdge on refuseFill | 3.2 | 3.8 |
| progressFill on progressTrack | 7.5 | 6.0 |
| subtle on errorFill (file row meta) | 5.4 | 5.9 |

Every text pair is above 4.5. Every edge and the progress fill are above the
3:1 needed for non-text UI. The app-shell pairs are unchanged.

## Tokens

`tokens.json` adds five role groups: drop (`dropFill`, `dropEdge`,
`dropInk`), refuse (`refuseFill`, `refuseEdge`, `refuseInk`), progress
(`progressTrack`, `progressFill`), notice (`noticeFill`, `noticeInk`,
`noticeEdge`), warning (`warningFill`, `warningInk`, `warningEdge`) and success
(`successFill`, `successInk`, `successEdge`). It also adds sizes (file row
56, file tile 40, progress bar 4, notice bar 40, form width 760). Most values
alias app-shell tokens: drop uses the accent pair, refuse uses the error
pair, warning and success reuse the undecided and approved status colours.
Only `warningEdge` and `successEdge` are new values.

They keep their own names so review status colours can change in M4
without changing capture messages. In Flutter they join the `AwTokens` theme
extension next to the shell's roles. `lerp` interpolates the colours.

## Placeholders left for later changes

| Area | Owner |
|---|---|
| Thumbnails, slot candidate grid with review badges, Fit and 1:1 viewer | `media-and-viewer` |
| Inspector facts, sources and placement tabs; correcting prompt, model and made-from | `media-and-viewer` |
| Clips | M5 |
| Requests, gaps, and the request picker on the form | M6 |
| New asset, new slot | not assigned (open question 1) |
| Recovery view behind the startup notice | open question 5 |

## Decisions

1. **The form lives in the content pane, not a dialog.** The tree stays
   usable as a drop target, and the shell's create form set this pattern.
2. **Capture starts with files.** "Capture artwork…" opens the picker
   directly, because a form with no files is a dead end.
3. **Drop opens the form; it never captures straight away.** Order, names and
   facts get a look before anything is written to the content store, which
   never deletes.
4. **Drop targets are the content pane and the asset and slot rows.** These
   match the two ways the M3 exit check drops a file; project rows refuse
   because a capture needs an asset.
5. **The name is filled in from the first file.** It saves typing in the
   common one-file case and stays editable.
6. **Kind is detected until the user picks one.** The file extension is right
   most of the time, and the core still validates.
7. **After a capture the form stays open and keeps the repeating details.**
   Batches from one sheet or one prompt session are the normal case for the
   first user.
8. **Empty fact fields record nothing.** Writing `unknown` for every blank
   field would claim knowledge the user never gave.
9. **Made-from uses an inline picker scoped to one asset.** Cross-asset search
   is M7; picking the asset first matches how the user thinks of a base body.
10. **One progress bar for read and copy, shown after 400 ms.** It never runs
    backwards, and small sprites don't flash it.
11. **Stop only before copying.** A stopped copy leaves an unfinished copy
    that the startup check reports forever.
12. **A retry reuses the operation ID only while nothing has changed.** That
    makes "Try again" safe and leaves "Capture as new" for a real change.
13. **Every failure message says what happened to the library.** "Nothing was
    added" tells the user the library is unchanged.
14. **Agent arrivals tint and tag; they never move the selection or interrupt
    the form.** This is the shell's arrival rule.
15. **The startup notice shows counts with plain explanations, amber only when
    something is damaged.** Leftover copies are harmless and shouldn't read as
    an alarm.
16. **No paths anywhere in the notice, and only file names in the form.**
    DESIGN §5.3 forbids storing, logging or returning paths.

## Open questions

1. **Who builds the asset and slot tree and the asset view?** Capture needs
   them, but no M3 change lists them.
   - a) `capture-sources` builds the tree (assets, slots, selection) and a
     plain artwork list; `media-and-viewer` replaces the list with the grid.
     *Recommended:* capture can't be tested end to end without them.
   - b) `media-and-viewer` builds them first, and capture's app part waits.
   - c) Capture starts from a project-level destination picker instead.
   New asset and new slot have no owner in either case.
2. **Keep "Capture N separately"?**
   - a) Yes, as the fix offered by the several-files error. *Recommended:* it
     turns the 3x3 sheet exit check into one drop.
   - b) No. Show the error only and rely on kept details between captures.
3. **Thumbnails in the file list before capture?**
   - a) Extension tiles now; `media-and-viewer` adds thumbnails through its
     decode budgets. *Recommended.*
   - b) Decode in `capture-sources` with Flutter's codec. This bypasses
     MED-3, MED-4 and MED-9, so it is not advised.
   - c) Never show them.
4. **Show an agent's capture while it runs (CAP-16)?**
   - a) Only on commit, plus the "already running" result on a retry.
     *Recommended:* probing lock files can delay the writer (ADR-029), and a
     lock doesn't name the asset.
   - b) A status bar count from the lock folder, without probing.
   - c) The core records an in-progress row with the asset.
5. **A recovery view behind the startup notice?** DESIGN §6.2 mentions one;
   the roadmap row lists only the notice.
   - a) Counts only in v1; the view stays in the backlog. *Recommended.*
   - b) A list view in `capture-sources`.
6. **How often does the notice show?**
   - a) Once per app start while counts are non-zero. *Recommended:* damaged
     artwork should not go quiet.
   - b) Until dismissed for the same counts (remembered in settings).
7. **How does the app learn which file failed and why?** `INCOMPLETE_CAPTURE`
   is path-free.
   - a) `capture-sources` returns a reason (`changed`, `unreadable`,
     `stalled`, `too-large`) and the member ordinal with the error, still
     path-free, in both the app and MCP. *Recommended:* agents benefit too.
   - b) Only the app gets the detail.
   - c) One generic message for every case.
8. **Stop during copying?**
   - a) Stop only before copying starts. *Recommended:* see decision 11.
   - b) Stop at any time and accept an unfinished copy in the next check.
9. **Producer field shape?**
   - a) Free text with suggestions from earlier captures. *Recommended:* the
     producer vocabulary isn't settled.
   - b) A fixed choice (You, An agent, Another tool).

## Screenshots

Names are `{dark,light}-<state>.png` at 1440 × 900. `-lower` means the form
scrolled to its lower half.

| State | File stem |
|---|---|
| Asset view | `asset` |
| Startup check: notice, details, running, failed | `startup-notice`, `startup-details`, `startup-running`, `startup-failed` |
| Drag over the workbench, over a slot | `drop-workbench`, `drop-slot` |
| Drag refused: project row, no asset, capture running | `drop-refused-project`, `drop-refused-noasset`, `drop-refused-busy` |
| Form: no files, one file, facts, made-from picker | `form-empty`, `form-filled`, `form-filled-lower`, `form-picker-lower` |
| Form: PNG sequence, skipped folder | `form-sequence`, `form-skipped` |
| Validation, several files with one kind | `validation`, `validation-split` |
| Progress: reading, copying, not responding, batch | `progress`, `progress-copy`, `progress-stalled`, `progress-batch` |
| Captured: in the form, back on the asset | `success`, `success-asset` |
| Agent capture arrives: asset view, form open | `agent-arrival`, `agent-arrival-form` |
| Core results | `err-busy`, `err-changed`, `err-unreadable`, `err-stalled`, `err-inprogress`, `err-conflict`, `err-twoCopies`, `err-damaged`, `err-tooBig-lower`, `err-gone`, `err-internal` |
| Compact width (1024) | `dark-compact-1024-form-filled.png` |
