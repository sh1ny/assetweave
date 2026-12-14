# First-run wizard design note (M2, `first-run-wizard`)

> This note records the approved mockup. For shipped behavior, see the
> `desktop-setup` and `desktop-workbench` specs. They supersede the resume
> and discard messages, the export clear-policy control, the Agents and
> Finish placeholders, and the original open questions about game linking
> and agent configuration.

This note covers ROADMAP M2 change 3: the setup wizard (welcome, library,
game project, export folder, agents), the settings file and bootstrap
pointer it writes, re-running it from the app, and the library-unavailable
screen. It covers Appendix B rows ONB-1..ONB-6 and UI-8, and leaves a slot
for `mcp-config-writer` (ONB-7..ONB-12) and `game-project-registry`
(ONB-13, ONB-14).

Files in this folder:

| File | What it is |
|---|---|
| `mockup.html` | Clickable mockup. Open it in a browser. The bar at the top switches theme, window size, how the wizard was opened (first run or from Settings), whether the agents step is the full one or this change's placeholder, and jumps to any state. |
| `tokens.json` | Token additions, each mapped to an app-shell token where one fits. |
| `screenshots/` | Every step in both themes, and each state in one theme. |
| `design-note.md` | This note. |

Context: no PRODUCT.md exists, and the owner could not be asked during this
pass. The design follows the task brief, ROADMAP, DESIGN.md (§9, §19, §21,
ADR-010, ADR-021), the archived `library-location` and
`process-coordination` changes, the app-shell design, and the Mastermind
project notes. Points that need the owner are under
[Open questions](#open-questions).

## The user and the job

The first user is a solo developer who reviews AI-generated 2D sprites for a
Godot game (Darksail). They run the wizard once, on their own machine,
probably with the Godot editor and a coding agent open beside it. They know
what a folder, a git ignore file and an MCP server are. The wizard should
take about two minutes, ask only what AssetWeave cannot work out, and get
out of the way. It uses the app shell's tokens, type and controls, so the
hand-off into the workbench does not look like a different program.

## Layout

The wizard fills the app window (same native title bar, default 1440 × 900,
minimum 960 × 640). There is no dialog: the library is not open yet, so
there is nothing behind the wizard to protect.

- **Step rail** (248 px, `chrome`): the six steps (Welcome, Library, Game
  project, Export folder, Agents, Finish). Each shows a status mark and,
  once done, a one-line summary of the choice ("Darksail · Godot",
  `res://art/`, "Claude Code, Codex"). Because the summaries are always
  visible, the rail also serves as the review. A note at the bottom says only the
  library is required.
- **Page** (`surface`): content in a 640 px column, 48 px from the top,
  56 px from the rail.
- **Footer** (64 px, `chrome`): Quit setup (or Cancel) on the left; Back,
  Skip for now and the primary action on the right.

At the minimum window size the column keeps its width and the page scrolls;
nothing reflows. Screenshots: `dark-resumed-960.png`, `light-agents-960.png`.

## Flow

```
Welcome ─▶ Library ─▶ Game project ─▶ Export folder ─▶ Agents ─▶ Finish ─▶ Done ─▶ workbench
                          │ skip                          ▲   │ skip       ▲
                          └───────────────────────────────┘   └────────────┘
```

| Step | Required | Skip | Primary button |
|---|---|---|---|
| Welcome | — | — | Start |
| Library | yes | no | Create library, or Use this library for an existing one |
| Game project | no | Skip for now (goes to Agents; Export folder shows "Not needed") | Next, enabled once a folder passes |
| Export folder | yes when a game project is chosen; the default passes | no | Next |
| Agents | no | Skip for now | Next |
| Finish | — | — | Finish setup, then Open AssetWeave |

The rail lets the user jump back to any step already visited. Steps ahead of
the furthest one reached are not clickable (they are `aria-disabled`, so
screen readers still list them).

### What is written, and when (ONB-1)

"Cancelling leaves nothing half-created" is met by having two write points
only:

1. **Library, on its primary button.** The core runs the location check
   again (an open always rechecks, per `library-location`), creates the
   empty library or adopts the existing one, writes the bootstrap pointer
   `%APPDATA%\AssetWeave\library.json`, and starts a `setup` record in
   `<library>/settings.json`. A new, empty library is a complete thing on
   its own, so stopping here leaves nothing half-made.
2. **Finish setup.** Everything else is held as a draft in the `setup`
   record until Finish. Finish then creates or links the AssetWeave
   project, saves the game folder and export folder, writes the agent files
   (once `mcp-config-writer` exists), saves settings, and marks setup
   complete. Each task is idempotent. The draft records the id of a project
   it has already created, so running Finish again after a crash or a failed
   file write does not create a second project.

Before the library step nothing is written. Quitting there means setup
starts from Welcome next time.

### Resume after quitting mid-way

On start, if the bootstrap pointer exists and the library's `setup` record
is not marked complete, the app opens the wizard at the step the user was
on, with every earlier choice filled in and marked done in the rail. A
notice at the top says "Picking up where you left off", what is already
saved, and that nothing has been written to a game folder yet. Its Start
over button clears the draft and returns to the Library step; it never
deletes the library. Screenshots: `dark-resumed.png`, `light-resumed.png`.

The quit dialog says what will happen before the user confirms:

| When | Dialog text |
|---|---|
| Before the library step | "Nothing has been saved yet. Setup starts again next time you open AssetWeave." |
| After it | "The library is ready and your choices so far are saved. Setup picks up from here next time you open AssetWeave." |
| Re-run from Settings | Title "Discard changes?": "Nothing you changed here has been applied. Your current setup stays as it was." |

"Keep going" has the initial focus. Screenshot: `light-quit-dialog.png`.

### Re-running from the app (ONB-1)

Settings › Run setup opens the same wizard in place of the workbench. The
title is "Setup", the left footer button is Cancel, and the welcome text
says nothing changes until Finish. Every step starts filled in from the
current setup. Two differences:

- **Library.** The current library is shown as in use. Choosing another
  folder is a library switch, not a setup choice: its button reads "Switch
  library", the app reopens on the new library, and if that library is new
  the wizard continues there as a first run. Mixing a library switch with
  game-project edits for the old library in one Finish would be hard to
  explain and harder to undo.
- **Cancel** returns to the workbench with nothing changed.

## The steps

Copy follows the app shell: plain words, the core's own refusal text, no
raw paths except the ones the user picked.

### Welcome

Three sentences on what AssetWeave does, then the four questions setup asks,
marking which are required and which can be skipped. "About two minutes" is
in the rail. Screenshots: `dark-welcome.png`, `light-welcome.png`.

### Library (ONB-2, ONB-3)

Two options, as radio rows:

- **Default folder** (recommended): `%LOCALAPPDATA%\AssetWeave`, shown
  expanded, with "Private to your Windows account."
- **Another folder**: a read-only path field and **Choose folder…**, which
  opens the Windows folder picker.

After each pick the core's location check runs off the UI isolate (PROF-9)
and the result appears under the options. "What AssetWeave checks" lists the
rules in the order the core checks them, each marked passed, failed, could
not be fully checked, or not checked. The core reports only the first
refusal, so rules after a failure show "not checked" rather than a
guess. The list is collapsed when the folder passes and open when it fails
or warns.

| Result | Panel | Primary |
|---|---|---|
| Checking | spinner, "Checking the folder…" | disabled |
| New folder passes | pass mark, "This folder can hold the library. A new, empty library will be created here when you continue." | Create library |
| Existing library | pass mark, "This folder already holds an AssetWeave library. It has 4 projects. Setup will use it as it is and change nothing in it." | Use this library |
| Sync roots could not all be read (ADR-010, PROF-3) | warning, "AssetWeave could not check all synced folders" (the core's text), then what to do: "If a sync service covers this folder, choose another folder. If not, you can continue." | Create library (allowed) |
| Refused | error, "This folder can't hold the library" plus the core's reason, for example "Choose a library folder outside OneDrive and other synced folders." | disabled |
| Folder has unrelated files | error, "This folder has other files in it. Choose an empty folder, a new one, or a folder that already holds an AssetWeave library." | disabled |
| Custom folder that passes or warns | extra neutral note: "AssetWeave doesn't change permissions on a folder you choose. Anyone who can open this folder can read the library." (DESIGN §9.4) | — |

The refusal reasons are the core's path-free strings from
`library_security.dart`: drive root, not a fixed local drive (covers UNC,
mapped, removable), missing or unreadable parent, path is a file, no
drive-letter path, inside the install folder, inside a synced folder. The
wizard never adds the path to a message; the path the user picked is
already visible in the field above.

The "other files" case comes from DESIGN §9.5 step 2, which refuses an absent
catalog in a non-empty folder at open. The wizard runs that check as a
read-only preview so the user hears it here instead of on the
unavailable screen.

Screenshots: `*-library-default`, `dark-library-custom-ok`,
`light-library-existing`, `dark-library-warning`,
`light-library-refused-sync`, `dark-library-refused-network`,
`light-library-nonempty`, `dark-library-custom-ok-picker-library` (the
simulated picker).

### Game project (ONB-4, ONB-5)

A folder field and **Choose folder…**. After the pick:

| Folder | Shown |
|---|---|
| `project.godot` with `config_version=5` | "Godot project "Darksail"": Godot 4.x, name from `config/name` (folder name if missing). "Exports use `res://` paths." |
| `project.godot` from Godot 3 or earlier | "Folder "old-prototype"": treated as a plain folder. |
| No `project.godot` | "Folder "pixel-tests"": plain folder, exports use paths relative to it. |
| Inside the library folder | error, "Choose a game folder outside the AssetWeave library." |

Then "AssetWeave project for this game":

- **Create a new project**, with the name prefilled from the game and
  editable (1–200 characters, same rules as the app shell's create form).
- **Use a project already in the library**, with a list. On a new library
  this option is disabled with "This library has no projects yet."

Skip for now is always available. With no folder chosen a hint says the game
can be connected later from Settings › Run setup.

Screenshots: `*-game-godot`, `light-game-generic`,
`dark-game-link-existing`, `light-game-refused`.

### Export folder (ONB-6)

The field shows the export root as the user will meet it in the game:
`res://art/` for Godot, `art/` for a plain folder. **Choose folder…** opens
the picker in the game folder. Results:

| Pick | Shown |
|---|---|
| Default, not created yet | "Inside Darksail. This folder doesn't exist yet. AssetWeave creates it with the first export." |
| Existing folder | "Inside Darksail. AssetWeave adds its files next to what is already here." |
| Outside the game folder | error, "Choose a folder inside the game folder." |
| Inside `.godot/` | error, "Godot rebuilds the .godot folder and would delete these files. Choose a folder outside it." |

The checkbox "Remove an exported file when its selection is cleared", with
"Only if nobody changed the file since AssetWeave wrote it. Off by
default." (DESIGN §19.1).

Screenshots: `*-export-default`, `dark-export-refused`.

### Agents (ONB-7..ONB-11, filled by `mcp-config-writer`)

Full step, as `mcp-config-writer` will fill it:

- One checkbox row per client, with the file it writes: Claude Code
  (`.mcp.json`, checked by default), OMP (`.omp/mcp.json`), Codex
  (`.codex/config.toml`), Antigravity (`agy`, `.agents/mcp_config.json`,
  tagged "Location not confirmed" until ROADMAP Appendix D open item 1 is
  closed).
- When a file already exists, the row says what will be kept: "This file
  already lists 2 other servers. They stay as they are."
- "These files hold paths on this PC": **Keep them out of git**
  (recommended, adds them to `.gitignore`) or **Commit them** ("Other
  machines get paths that don't exist there.").
- Agent instructions: optional sections in `AGENTS.md` and `CLAUDE.md`.

With no game project the step explains that agents need one, links back to
Game project, and has no skip (Next simply continues).

**What this change builds.** The step's frame, its place in the rail, its
draft fields in the `setup` record, and the Finish task list. Until
`mcp-config-writer` lands, the step body is a placeholder ("Agents" mode
"This change only" in the mockup) and Finish writes nothing to the game
folder. `mcp-config-writer` replaces the body with the client list and adds
its tasks to Finish. The step needs no other change for that. See open
question 3 on whether the placeholder is shown at all.

Screenshots: `*-agents`, `light-agents-this-change`, `dark-agents-no-game`.

### Finish and Done

**Before writing**, the Finish step is a review page ("Ready to finish")
listing library, game project, export folder and agents, with "Nothing has
been written to Darksail yet." Changes are made by picking a step in the
rail.

**Finish setup** shows the task list with each task's state (done, running,
waiting): create or link the project, connect the game folder, write each
agent file, add the `.gitignore` entries, add the agent sections, save
settings. The lede says each file is written in one step, which is true of
the atomic writes in DESIGN §19.2.

**Done** says what is connected and where art goes, then "Before you start
an agent" with each chosen client's next step (DESIGN §19.1): Claude Code
asks for approval, Codex needs a trusted project, OMP loads project servers
by default, and `agy`'s location is unconfirmed.

**A file that fails** (for example an invalid `.codex/config.toml`) does not
undo the rest. Done shows an error panel naming the file, saying it was left
unchanged and why, with Try again. Its client is left out of the next-steps
list.

Screenshots: `*-review`, `light-applying`, `*-done`, `dark-done-partial`.

### Hand-off into the workbench

**Open AssetWeave** replaces the wizard with the workbench (a cross-fade at
`motion.base`, none with reduced motion):

- the new or linked project is selected and its heading has focus;
- the window title becomes "Darksail – AssetWeave";
- a dismissable banner at the top of the content pane says "Setup finished.
  The game folder Darksail is connected. Selected art goes to
  `res://art/`." and is announced politely;
- the toolbar's game-project chip (the M2 placeholder in the app-shell
  design) shows "Godot · Darksail · connected". Its full status comes with
  `game-project-registry` and M4 export.

When the game project was skipped, no project is selected and the chip is a
"Connect a game project" button that opens setup at that step.

Screenshots: `*-handoff`, `dark-handoff-no-game`.

## Library-unavailable screen (UI-8)

It replaces the workbench body when the library cannot be opened: a refused
location, a missing parent, an unsupported catalog, an unusable lock. The
toolbar stays and the navigation state is kept in memory (UI-8). It shows:

- "The library isn't available" and the core's path-free reason;
- "AssetWeave hasn't changed anything." and what to try;
- the library folder, as a separate labelled fact (it is the path the user
  chose; the reason text stays path-free, per RT-6 and SEC-18), and when it
  was last opened;
- **Check again** (primary), which starts a new open (the existing retry from
  `process-coordination`; DESIGN §21.2 names it Check again), and **Run
  setup**, which opens the wizard at the Library step in re-run mode.

The status bar shows the red "Library unavailable" state from the app
shell. Screenshots: `*-unavailable`.

## Keyboard and accessibility

**Focus order.** Step rail → page content in reading order → footer (Quit
or Cancel, Back, Skip for now, primary). After every step change, focus
moves to the page heading (focusable, `tabindex -1` in the mockup; a
`Focus` node with `Semantics(header: true)` in Flutter), so the screen
reader reads the new step and Tab continues into its first control.

**Keys.**

- The rail is one tab stop. Up and Down move between steps, Enter or Space
  opens a visited step.
- Enter triggers the primary button unless focus is on a button, checkbox,
  radio, list or disclosure. It works from the project name field.
- Esc opens the quit dialog. In the dialog, Esc means Keep going, Tab is
  trapped, and closing returns focus to Quit setup.
- After a folder picker closes, focus returns to its Choose folder… button.
- F6 and Shift+F6 move between rail, page and footer, as F6 moves between
  panes in the shell.

**Disabled primary.** The primary button is `aria-disabled`, not removed
from focus. Pressing it announces why ("Choose a folder that passes the
checks first.") instead of doing nothing.

**Screen-reader labels** (Flutter `Semantics`):

| Element | Label |
|---|---|
| Step rail | "Setup steps", a list |
| Step | "<name>, <current step / done / skipped / not needed / not started>, <summary>"; the current step is marked as current |
| Path fields | "Chosen folder", "Game folder", "Export folder", value is the path |
| Choose folder… | button, "Choose folder", opens a dialog |
| Check result | polite status; refusals are assertive alerts |
| Location rules | "Location checks", list; each item "<rule>, <passed / failed / could not be fully checked / not checked>" |
| Step change | polite: "Step 3 of 6: Game project" |
| Finish tasks | "Setup tasks", list; each item's state |
| Quit dialog | alert dialog with its title and body |
| Hand-off | polite: "Setup finished." |
| Unavailable screen | alert region with the heading and reason |

**Contrast.** Existing pairs are in the app-shell note. New ones, from
`tokens.json` in this folder: warning ink on warning fill 8.84 dark and
6.70 light; warning edge on warning fill 3.65 and 3.18; pass mark on
surface 11.01 and 8.43; `muted` on `selectionFill` (the current step's
summary) 5.84 and 6.49; the selected option's `selectionEdge` border on
surface 4.90 and 4.55. All meet A11Y-1. The path field and text inputs sit
on `surface`, never on `surfaceRaised` (the app-shell rule).

**Never colour alone.** Each result has an icon and a title in words; each
rule has a state word as well as its mark.

## Tokens

`tokens.json` extends the app-shell file. Additions:

- `warningFill`, `warningInk`: the same values as `statusUndecidedFill/Ink`,
  under their own names so review status colours stay review-only.
  `warningEdge` is new (3.65 / 3.18 on the fill).
- `passInk`: the value of `statusApprovedInk`, for pass marks.
- Sizes: `wizardRail` 248, `wizardStepRow` 44, `wizardFooter` 64,
  `wizardMeasure` 640, page padding 48 × 56.

Flutter mapping: the colours go into the `AwTokens` theme extension next to
the status pairs; the sizes into its `size` group. Nothing changes in
`ColorScheme`.

## Decisions

1. **Full window, not a dialog.** No library is open, so there is nothing
   behind a dialog to protect, and a full window shows that the app is
   being set up.
2. **A step rail with summaries instead of a separate review step.** Every
   choice stays visible and editable, and the Finish page only has to
   confirm.
3. **Two write points: the library, then Finish.** This meets ONB-1 and still
   lets the draft be resumed.
4. **Library commits on its own button, labelled with what it does** ("Create
   library" or "Use this library"). The one early write is named, not hidden
   behind "Next".
5. **Known sync roots are refused; incomplete sync discovery warns.** This is
   what ADR-010 and the merged `library-location` spec say. The brief's
   "non-blocking synced-folder warning" is that warning (see open question 5).
6. **Show the checked rules, with "not checked" after the first failure.**
   ROADMAP asks for the rules and the result; the core stops at the first
   refusal, so the list doesn't claim more than was checked.
7. **Preview the "folder has other files" refusal in the wizard.** Otherwise
   the user meets it on the unavailable screen after choosing.
8. **Folder pickers only, no typed paths.** The core refuses relative and
   malformed paths anyway, and the Windows picker already accepts a pasted
   path in its own address bar.
9. **Godot 3 projects are treated as plain folders.** `res://` export paths
   assume Godot 4, and a plain folder still works.
10. **Refuse an export folder inside `.godot/`.** Godot rebuilds that folder
    and would delete exported art.
11. **The primary button stays focusable when blocked** and says why. A
    button that does nothing when pressed leaves a keyboard or screen-reader
    user without the reason.
12. **A partial failure at Finish keeps what succeeded.** Each write is atomic
    and independent; undoing working files to retry one broken file would
    cost the user more.
13. **A re-run that changes the library switches libraries and stops there.**
    Mixing a library switch with edits for the old library would be hard to
    explain.
14. **Hand-off selects the project and moves focus to it.** The next
    thing the user does is work in that project.
15. **No new accent or illustration.** The wizard stays as quiet as the shell;
    images are the product's content.

## Open questions

1. **A library folder that disappears after setup.** The core creates a
   catalog in an absent folder whose parent exists. If the user renames or
   deletes the library folder, the next start makes a new, empty library at
   the old path and the old one appears lost.
   - A: when the library comes from the bootstrap pointer, refuse an absent
     folder and show the unavailable screen. Only the wizard creates
     libraries. **(recommended: an empty catalog is the failure RT-6 already
     forbids)**
   - B: keep the core behaviour and recreate.
   - C: refuse, and offer "Create a new empty library here" on the
     unavailable screen.
2. **Where the game folder and export root live before
   `game-project-registry`.** This change saves them, but the
   `game_projects` table arrives two changes later.
   - A: move the `game_projects` table (folder, engine kind, export root,
     linked project) into this change; `game-project-registry` keeps path
     checks, the header status and `workspace_info`. **(recommended: no
     temporary format to migrate)**
   - B: store them in `<library>/settings.json` now and migrate later.
   - C: save only the draft here and apply the game project when the
     registry lands.
3. **The agents step before `mcp-config-writer` ships.**
   - A: hide the step until then; the rail has five steps. **(recommended:
     the placeholder only tells the one user something they know, and both
     changes land before the M2 user check)**
   - B: show the placeholder page.
4. **Godot 3 projects.**
   - A: treat them as plain folders, as designed. **(recommended)**
   - B: refuse them with "AssetWeave supports Godot 4 projects."
5. **OneDrive: refusal or warning.** The brief calls the synced-folder
   message non-blocking. ADR-010 and the merged `library-location` spec
   refuse known sync roots, including OneDrive, and warn only when the sync
   roots cannot all be read. The design follows the spec.
   - A: keep it as designed. **(recommended: a synced live WAL database is
     the data loss ADR-010 exists to stop)**
   - B: make OneDrive and known sync roots a warning, which needs an ADR-010
     amendment and a core change.

## Screenshots

`screenshots/<theme>-<state>.png`, 1280 × 800 unless the name ends in
`-960` (960 × 640, the minimum window). Every step is in both themes:
`welcome`, `library-default`, `game-godot`, `export-default`, `agents`,
`review`, `done`, `handoff`, `resumed`, `unavailable`. Single-theme states:
`dark-library-custom-ok`, `light-library-existing`, `dark-library-warning`,
`light-library-refused-sync`, `dark-library-refused-network`,
`light-library-nonempty`, `dark-library-custom-ok-picker-library`,
`light-game-generic`, `dark-game-link-existing`, `light-game-refused`,
`dark-export-refused`, `light-agents-this-change`, `dark-agents-no-game`,
`light-applying`, `dark-done-partial`, `light-quit-dialog`,
`dark-handoff-no-game`, `dark-resumed-960`, `light-agents-960`.

To recreate one, open `mockup.html?s=<state>&theme=<dark|light>&shot=1`
at the window size.
