# App shell design note (M1, `app-shell-skeleton`)

This note covers the Flutter app shell for ROADMAP M1 change 4: the window,
the three-pane workbench frame, the theme tokens, the project list with
create, and live updates from the change watcher. It covers Appendix B rows
UI-1 (partial), UI-13, UI-14, UI-130, UI-131, UI-133, A11Y-2 and RT-8.

Files in this folder:

| File | What it is |
|---|---|
| `mockup.html` | Clickable mockup. Open it in a browser. The bar at the top switches theme, window size and state, and simulates an agent creating a project. |
| `tokens.json` | Theme tokens for dark and light, ready to map onto `ThemeData` and a `ThemeExtension`. |
| `screenshots/` | The mockup at each breakpoint in both themes, plus each state. |
| `design-note.md` | This note. |

Context: no PRODUCT.md exists, and the owner could not be asked during this
pass. The design follows the task brief, ROADMAP, DESIGN.md and the
Mastermind project notes. Points that need the owner are listed under
[Open questions](#open-questions).

## The user and the job

The first user is a solo developer who reviews AI-generated 2D flat-style
sprites for a Godot game (Darksail). Sessions are long and often run next to
the Godot editor and a coding agent. In M1 the app only lists and creates
projects, but every later milestone puts images in the middle of the window.
So the chrome uses neutral greys. Colour is reserved for focus,
selection, status and errors, and artwork always sits on a stage backdrop
that ignores the app theme.

## Layout and breakpoints

The window keeps the native Windows title bar. `window_manager` (legacy API)
sets the title, a minimum size of 960 × 640 and a default size of 1440 × 900.
Inside the window, from top to bottom:

1. **Toolbar** (44 px): breadcrumb on the left; on the right the game-project
   chip (placeholder until M2), the theme menu and the inspector toggle.
2. **Three panes**: navigation, content and inspector, separated by 1 px lines.
3. **Status bar** (26 px): the library folder, and the watcher state
   ("Up to date", "Change detected…", "Library busy · checking again").

Breakpoints are measured on the window's inner width. There are two, which
give three layouts:

| Layout | Width | Navigation | Content | Inspector |
|---|---|---|---|---|
| Compact | 960–1279 | 240 | rest, min 400 | 320, an overlay sheet from the right, closed by default |
| Regular | 1280–1679 | 256 | rest, min 400 | 304, docked |
| Wide | 1680 and up | 272 | rest, min 400 | 360, docked |

No layout exists below 960, because the minimum window size prevents it. The
narrow drawer layout stays in the backlog (UI-132, M8). The wide inspector is
360 px so the M3 facts and sources tabs and the M4 decision panel fit without
wrapping. The extra width in Wide goes to the content pane, where the
candidate grid gains columns.

Screenshots: `screenshots/{dark,light}-{compact-1024,regular-1440,wide-1920}.png`,
and `dark-compact-inspector-open.png` for the overlay.

### Where later milestones go

The mockup marks these areas with dashed outlines and milestone tags. The
"Show M2–M4 placeholders" switch hides them.

| Area | Where | Milestone |
|---|---|---|
| Game project status chip ("Godot · Darksail · in sync") | toolbar, right | M2 |
| Assets and named slots under the selected project | navigation pane, nested under the project row | M3 |
| Viewer bar: Fit, 1:1, Game size, Compare | top of the content pane | M3–M4 |
| Slot candidate grid with review and selection badges | content pane body | M3 |
| Review workspace, filmstrip, compare, game-size view, Select | replaces the content pane body; back returns to the grid | M4 |
| Inspector tabs: Facts, Sources, Decisions (Placement and History follow) | inspector, under the header | M3–M4 |
| Stage backdrop picker | inspector; also in the viewer bar from M3 | M1 token, used from M3 |
| Notes editing, stage, export target | inspector | M3–M4 |

## Navigation

M1 has no router. The only navigation state is the selected project ID,
held in memory. The breadcrumb shows "Projects › <name>", or
"Projects › New project" while the create form is open. The window title is
"<project name> – AssetWeave" when a project is selected, otherwise
"AssetWeave", so the taskbar tells two windows apart when the Godot editor is
also open.

When the router arrives in M3 (UI-2), the selected project becomes its
`projectId` key and the shell layout stays the same.

## Project list

- One row per project, 48 px, with two lines: the name (600 weight), then a
  meta line in `subtle`.
- The meta line is "Updated 3 Dec 2026". When two projects share a name
  (allowed by the core), both rows show "Created <date> · <first 8 ID
  characters>" instead, so the user can tell them apart.
- Order is the core's `(lower(name), name, id)` order. SQLite folds ASCII
  capitalization for the first key. "Darksail characters" sorts before
  "Darksail UI icons".
- The list loads 50 rows per page (the core's maximum) and ends with a
  "Load more" button when `nextCursor` is set. The mockup has too few
  projects to show it.
- Selection uses `selectionFill` and `selectionInk`, plus a 1 px
  `selectionEdge` mark on the left of the row.
- Under the selected row, a placeholder shows where its assets and slots will
  nest in M3.

## Creating a project

"New project" opens a form in the content pane, not a dialog. It opens from
the + button in the navigation header, from the button on the empty state,
or with Ctrl+N. The form has:

- **Name**, required. Trimmed before checking, 1–200 characters (UTF-16 code
  units, as the core counts them). A counter appears after 160 characters.
- **Notes**, optional, multi-line, up to 16,384 characters. A counter appears
  after 15,000. Whitespace is kept.
- **Create project** (primary), **Cancel**, and the hints Ctrl+Enter to
  create and Esc to cancel.

Validation runs in the form first, with the same rules as the core, so the
common mistakes never reach it:

| Case | Message, under the field |
|---|---|
| Blank name, after the field loses focus or on submit | "Enter a project name." |
| Name over 200 | "Use 200 characters or fewer. This name has 215." |
| Notes over 16,384 | "Notes can be up to 16,384 characters. These have 16,502." |
| Name already used | not an error: "Another project has this name. Both are kept; the list tells them apart by date." |

If the core still returns `INVALID_REQUEST`, each issue's `path` maps to its
field and the message is shown under that field. If it returns
`SERVICE_UNAVAILABLE`, an alert above the fields says "The project wasn't
created. The library is busy; nothing was changed. Your text is still here."
with a "Try again" button. The draft stays in memory until it is created or
cancelled.

On success the form closes, the new project is selected, and the screen
reader hears "Project <name> created."

Screenshots: `dark-create.png`, `dark-validation.png`, `light-save-failed.png`.

## Live updates (RT-8)

The `ChangeWatcher` polls `PRAGMA data_version` and the watermark (DESIGN
§9.7). When the watermark moves, the shell re-runs the visible queries.
Here that is the first page of the project list plus the selected project.
Loaded pages stay, and the create form's draft is never touched.

A project that another process created (an agent over MCP) appears like this:

1. The status bar shows "Change detected…" while the query runs, then
   "Up to date · changed 16:01".
2. The row appears in its sorted place with a "New" tag and an
   `arrivalFill` tint that holds, then fades over 1.6 s. The tag lasts until
   the user selects another row or the list re-renders.
3. A polite live region says "Project <name> was added."
4. The selection never moves on its own. If the user has scrolled and the new
   row is above the visible area, a "1 new project above" button appears at
   the top of the list and scrolls to it.
5. In the empty state, the content pane switches from "No projects yet" to
   "Pick a project". Nothing is opened for the user.

With reduced motion, the tint is shown for the full 1.6 s without fading.

Screenshots: `dark-agent-arrival.png`, `light-agent-arrival-from-empty.png`.

## States

| State | Navigation pane | Content pane | Status bar |
|---|---|---|---|
| Opening the library | three skeleton rows, `aria-busy` | empty | "Opening library…" |
| No projects | "No projects yet." | empty state: what a project is, New project, and how to ask an agent (`catalog_create_project`) | Up to date |
| Projects, none selected | list | "Pick a project" | Up to date |
| Project selected | list, row selected | header (name, dates, revision, notes as plain text) and M3/M4 placeholders | Up to date |
| Creating | list | create form | Up to date |
| Load failed (`SERVICE_UNAVAILABLE`) | alert: "Couldn't load projects. The library is busy; nothing was changed." with Try again | "Projects aren't available" and an explanation | "Library busy · checking again", red dot |

The library-unavailable screen for a missing or forbidden library is UI-8 in
M2. In M1 every load failure uses the alert above.

User text (names, notes) always renders as plain text (UI-14). In Flutter
that means `Text` and `SelectableText`, never a rich-text or Markdown widget.

Errors use the core's message wording (UI-13), in an alert region with the
`error*` tokens.

## Theme

- The app follows the Windows theme until the user picks one (UI-130). The
  toolbar's theme button opens a menu with Follow Windows, Light and Dark.
  The choice is saved in the app's settings and applies at once.
- The palette is neutral grey with a very slight cool cast. There is one
  accent, a desaturated blue, used for focus, selection, the primary button
  and the arrival tint. Blue is the hue least likely to be confused with the
  review status colours (green, red, amber) or with the art itself.
- The **stage backdrop** sits behind every image and does not follow the app
  theme. The choices are dark checker, light checker, black, mid grey (50 %)
  and white. By default it is the checker that matches the theme. Once the
  user picks one, it is saved separately from the theme. A sprite then looks
  the same in either theme, and its edges and transparency can be checked
  against black, white or mid grey.

## Keyboard and accessibility (A11Y-2)

**Focus ring.** Every focusable control shows a 2 px ring in `focus` with a
2 px offset (A11Y-2). Contrast of the ring: 10.1:1 on dark `surface`, 7.4:1
on light `surface`, both above the A11Y-1 targets of 9.85 and 5.71.

**Focus order.** Toolbar (theme, inspector toggle) → navigation pane (New
project, the list, Load more) → content pane → inspector → status bar
(nothing focusable in M1).

- The list is one tab stop. Up and Down move the selection, Home and End jump
  to either end, and Enter or a click selects.
- F6 and Shift+F6 move between the three panes.
- Ctrl+N opens the create form, with focus in Name.
- Ctrl+I toggles the inspector. At Compact it is an overlay, and Esc closes
  it and returns focus to the toggle.
- In the form, Ctrl+Enter submits and Esc cancels; focus returns to the +
  button. A failed submit moves focus to the first invalid field.
- The theme menu opens with focus on the current choice. Up and Down move,
  Enter picks, and Esc closes it and returns focus to the button.

**Screen-reader labels** (Flutter `Semantics`):

| Element | Label |
|---|---|
| Navigation pane | "Projects" (a header), the list "Projects, 6 items" |
| Project row | "<name>, Updated 3 Dec 2026", plus ", new" while tagged; selected state exposed |
| + button | "New project" |
| Theme button | "Theme", with the expanded state |
| Inspector toggle | "Inspector", with the pressed state |
| Copy ID button | "Copy project ID" |
| Backdrop swatches | "Dark checker", "Light checker", "Black", "Mid grey", "White", with the pressed state |
| Status bar watcher | a live status region |
| Arrivals and successes | polite live region |
| Errors | assertive alert region |

**Contrast.** Measured from `tokens.json`. A11Y-1 itself is in the backlog,
but the tokens already meet its targets, so the M8 test only has to confirm
them.

| Pair | Dark | Light | Target (dark / light) |
|---|---|---|---|
| text on surface | 13.7 | 17.2 | 5.23 / 5.73 |
| muted on surface | 7.5 | 8.0 | 5.23 / 5.73 |
| subtle on surface / chrome / raised | 6.2 / 6.5 / 5.4 | 7.1 / 6.4 / 6.1 | 5.23 / 5.73 |
| accent on surface | 8.6 | 7.4 | — |
| onAccent on accent | 9.0 | 7.4 | 4.5 |
| controlLine on surface / chrome | 4.1 / 4.3 | 4.8 / 4.3 | 3.63 / 4.05 |
| errorInk on errorFill | 8.7 | 7.1 | 4.5 |
| each status ink on its fill | 8.2–8.8 | 6.7–8.2 | 4.5 |

`controlLine` on `surfaceRaised` in dark measures 3.57, just under 3.63. Do
not put inputs on `surfaceRaised`; inputs sit on `surface`.

## Tokens and the Flutter mapping

`tokens.json` holds every value. Suggested mapping:

- **`ColorScheme`** (`brightness` from the theme): `primary` = accent,
  `onPrimary` = onAccent, `primaryContainer` = accentFill,
  `onPrimaryContainer` = accentInk, `surface` = surface, `onSurface` = text,
  `onSurfaceVariant` = muted, `surfaceContainerLowest` = canvas,
  `surfaceContainerLow` = chrome, `surfaceContainerHigh` = surfaceRaised,
  `outline` = controlLine, `outlineVariant` = line, `error` = errorEdge,
  `onError` = onAccent, `errorContainer` = errorFill,
  `onErrorContainer` = errorInk, `scrim` = scrim, `shadow` = shadow.
- **`ThemeExtension<AwTokens>`**: everything `ColorScheme` has no slot for:
  `subtle`, `focus`, `selectionFill`, `selectionInk`, `selectionEdge`,
  `disabledFill`, `disabledInk`, `placeholderLine`, `arrivalFill`, the
  four status pairs, the `stage` backdrops, and the `space`, `radius`,
  `size`, `motion` and `layout` groups. `lerp` interpolates colours and
  keeps the rest as is.
- **`TextTheme`**: `bodyMedium` = body, `bodySmall` = bodySmall,
  `labelLarge` = label, `labelSmall` = labelSmall, `titleSmall` =
  titleSmall, `titleLarge` = title, `headlineSmall` = headline. Caption and
  mono live in the extension. `fontFamily` is "Segoe UI Variable Text" with
  "Segoe UI" as the fallback (Windows 10 lacks the variable font). Line
  heights become `height = lineHeight / size`.
- **Motion**: `fast` for hover, `base` for state changes, `slow` for the
  inspector sheet, `arrival` for the arrival tint. The curves are
  `Cubic(0.2, 0, 0, 1)` (standard), `Cubic(0.3, 0, 1, 1)` (exit) and
  `Cubic(0.4, 0, 0.2, 1)` (arrival fade). When
  `MediaQuery.disableAnimations` is true, use zero durations.
- **Elevation**: panes use 1 px lines, never shadows. Only the menu and the
  compact inspector sheet cast a shadow (`elevation.popover`,
  `elevation.sheet`).

The mockup's CSS uses the same colour values. The colours were checked
against `tokens.json` before commit.

## Decisions

1. **Native title bar, no custom caption.** Windows keeps snap layouts and
   caption accessibility with no extra code, and `window_manager` only needs the title and
   minimum size.
2. **Two breakpoints at 1280 and 1680, minimum window 960 × 640.** Three
   layouts cover laptop to ultrawide, and the minimum keeps the backlog
   drawer layout out of M1.
3. **Inspector overlays at Compact instead of squeezing the content.** The
   content pane holds the art and needs the width.
4. **Create in the content pane, not a dialog.** Notes need room, nothing
   needs protecting from the rest of the window, and the list stays visible
   to show where the project lands.
5. **Validate in the form with the core's rules, and map core issues back to
   fields.** Most mistakes never cost a round trip, and the core still has
   the final say.
6. **Duplicate names are a note, not an error.** The core allows them; the
   meta line tells them apart.
7. **Arrivals never move the selection.** Moving it would change what the user is looking at; a tint,
   a tag and a live-region message are enough.
8. **Stage backdrop independent of the theme.** Sprites must read the same
   whichever theme the chrome uses.
9. **One accent, a desaturated blue.** It stays clear of the status colours
   and of most sprite palettes.
10. **Segoe UI Variable, no bundled font.** It is a Windows-only app, and the
    system face matches the native title bar.
11. **The window title carries the project name.** It helps when the Godot
    editor and the app sit side by side on the taskbar.
12. **Status bar shows the library folder and the watcher state.** It is the
    one place that tells the user that live updates are working.

## Open questions

1. **Token values.** DESIGN §21.3 says the colours are "copied exactly from
   the prototype's `tokens.css`", but the brief asks for a redesign, and these
   tokens are new values under mostly the same role names.
   - A: adopt `tokens.json` and amend DESIGN §21.3 and UI-130 to point at it.
     **(recommended: it is the redesign the brief asked for, and it already
     meets the A11Y-1 targets)**
   - B: keep the prototype values and use only this layout.
   - C: new neutrals and accent, with the prototype's status colours.
2. **Project list order.** The core sorts `(name, id)` with SQLite's default
   binary collation, so capitals sort before lower case ("Darksail UI icons"
   before "Darksail characters"). A person expects alphabetical order.
   - A: sort by a case-folded key in the core (for example
     `(lower(name), name, id)`, with the cursor encoding the same key). This
     changes the `project-catalog` spec before M1 ships.
     **(recommended: it is cheap now and every list from M3 on inherits it)**
   - B: keep binary order and accept the surprise.
   - C: sort in the app. This breaks keyset paging past the first page.
3. **Showing who created a project.** The list item has no actor, so the
   arrival cannot say "added by the agent".
   - A: leave it out in M1. **(recommended: the arrival is visible anyway, and
     the history read already carries the actor)**
   - B: add the creating channel (`app` or `agent`) to the list item.
   - C: read the first history entry for each arrival.
4. **Default stage backdrop.**
   - A: the checker that matches the theme. **(recommended: it matches the lightness of
     the chrome and still shows transparency)**
   - B: always the dark checker, so art looks identical in both themes from
     the start.
   - C: mid grey, the most neutral for judging colour, but it hides
     transparency.
5. **Where the theme choice lives.** M1 has no settings screen.
   - A: the toolbar menu now, and it moves into settings when M2's wizard and
     app menu arrive. **(recommended: one control, easy to find)**
   - B: only in a settings screen added in M2, following Windows until then.
