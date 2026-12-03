# 05 — Browser UI and user-facing docs: Flutter parity inventory

Source: `F:/Dev/Dart/assetweave` at `a8b9bef`. All paths are relative to the repo root. Web sources are under `apps/web/src/`, abbreviated `web/`.

Read-only research. Line citations are per file.

Legend:
- **[BROWSER-ONLY]** marks behaviour that exists only because of the browser platform. Flutter must provide an equivalent, not copy it literally (see section 6).
- **[EXIT]** marks an item that should become a Flutter exit criterion.

---

## 1. Screens, routes and navigation model

### 1.1 Top-level screens (single SPA, no router library)

`web/App.svelte` renders one of two top-level screens:

| Screen | Condition | Citation |
|---|---|---|
| **Pairing / connection** | No valid session (initial load, after a 401, or after "End session") | `App.svelte` L874-884 (markup), L886-918 (styles) |
| **Workbench** (`WorkbenchShell` with nav / content / inspector) | Session valid | `App.svelte` L711-872 |

The workbench content pane has three mutually exclusive modes (`App.svelte` L749-814):

1. **Capture mode** (toggled by "Capture artwork"; this is local state and **not in the URL**). Shows "← Return to artwork", the destination text, `CaptureForm`, and on success "Committed artwork · Open captured record".
2. **Review mode** (`artifactId` is set in the URL). Shows `ReviewWorkspace`, made up of the viewed artwork, `MediaViewer` and `AlternativesFilmstrip`.
3. **Browse mode** (default):
   - Header: eyebrow "Artwork workbench", contextual subtitle, slot selection callout.
   - `FilterBar`.
   - `CandidateGrid` and "Load more artwork".
   - When text is set, an extra section "Other matching records".

The inspector pane (`App.svelte` L815-872) is either:
- `ArtifactInspector`, when an artifact is viewed; or
- **Workspace context**, containing:
  - paired origin;
  - project and asset notes;
  - human stage form;
  - "New named slot" form;
  - "Named slot details" edit form;
  - `RequestPanel`;
  - "Exact recorded text match" revision JSON;
  - a hint when nothing is selected.

### 1.2 URL state (`web/lib/navigation.ts`)

The full navigation state is serialised into `/?…` query params.

| Key | Type / validation | Notes |
|---|---|---|
| `projectId`, `assetId`, `slotId`, `artifactId`, `candidateId`, `clipId`, `requestId` | UUID via `catalogId` (L37-42) | Invalid values are dropped silently |
| `revisionId` | `revisionKey` (L37-42) | Pinned/historical revision being viewed |
| `filters` | JSON parsed and validated by the `artifactFilters` schema | Invalid value means it is dropped |
| `text` | string, kept only if its trimmed value is non-empty | Full-text query |
| `scope` | `current` \| `history` | Text scope |
| `tab` | `/^[a-z][a-z0-9-]{0,39}$/` | Inspector tab (facts, sources, placement, playback, decisions, requests, history) |

Supporting functions:
- `parseNavigation` drops unknown keys and invalid values (L45-67).
- `navigationHref` builds the query string (L70-85).
- `patchNavigation`: a key set to `undefined` is cleared (L88-94).
- `push`/`replace` use `history.pushState`/`replaceState` and do not fire popstate (L97-103).
- `backNavigation` calls `history.back()` (L106-108).
- Design rule in the file comment: *"URL state is browsing context only; selection and review are server decisions."* This matches plan KTD13 (`docs/plans/2026-09-29-1434-feat-first-complete-art-workflow-plan.md` L415) and the navigation contract (L536-546).

### 1.3 Navigation behaviours (`App.svelte`)

- **popstate** re-parses the URL and refreshes (L217-227).
- **Window focus**, when the document is visible, calls `refreshSession()` (L217-227). This is the refresh policy: explicit action, focus or mutation; there is no realtime push (plan L536-546).
- **`navigate(patch, replace)`** (L228-248): if the "query identity" (project, asset, slot, text, scope, filters, request) is unchanged, only the candidate, detail or revision is refreshed and the grid and pages are kept. This preserves scroll and loaded pages when switching the viewed artwork. [EXIT]
- **viewClip** uses replace navigation, so a clip change does not add a history entry (L261-270).
- **goProject** sets `filters={projectIds:[p]}`. **goAsset** sets `{projectIds, assetIds}`. **goSlot** sets `slotIds` and clears the project, asset and unslotted filters (L271-296).
- **applyFilters** and **effectiveFilters** are at L297-304.
- **Deep-link resolution** (`resolveDeepLink`, L329-356): when the URL names a child (candidate, slot, request, artifact or asset) but not its parents, the app GETs that record to fill in the missing parents, then calls `replaceNavigation`. [EXIT: deep links to any record id open with full context]
- **Locked session keeps the URL** (`lock()`, L142-155). It clears every in-memory record but deliberately keeps the URL. After re-pairing, the user returns to the same record. The message is "Browser session ended. Pair again to return to this record." (L156-162). Plan L545: "A locked session preserves the intended return destination but never displays stale private content as authenticated." [EXIT]
- **Back from review**: "← Back to candidates" calls `backNavigation`, restoring the exact slot, filters and grid (verified in U9/U10, see section 4).
- Inspector **tab switching** replace-navigates `tab=` (`ArtifactInspector.svelte`, `onTab`).
- **Text-hit routing** (`openText`, L526-540): `hit.scope` of artifact, request, slot, asset or project routes to the matching view; history-scope hits set `revisionId` and `tab=history`.
- **History jump** (`HistoryPanel.jumpRevision`) navigates with `revisionId` and `tab=history`, plus the pinned `clipId`, and can switch to a different artwork.

---

## 2. Feature components

Conventions shared by every component:
- **Paged lists** use `{items, nextCursor, watermark}`. "Load more X" appends the next page. If the watermark changes between pages, or a cursor returns 409, the loaded pages are discarded and a stale message is shown: "Records changed while pages were loading. Refresh this collection to begin a new query; pages were not combined." (`App.svelte` L31). Generation counters discard late responses. Page limit is 1..50, default 20 (`docs/local-workflow.md` L75).
- **Optimistic concurrency**: every edit sends `expectedRevision` (or a variant). On a 409, the draft is kept and the user must explicitly click "Use latest revision" or "Adopt revision N…" before retrying. There is never an automatic replay. [EXIT]
- **Drafts survive** unmount and tab switches through module-level caches (ClipEditor, DecisionPanel, RequestPanel). Private notes are never written to the URL or storage (`RequestPanel.svelte` comment). [EXIT]
- **Errors** render in a `role=alert` notice: 3px left border in the rejected-ink colour (`tokens.css`).

### 2.1 ApiClient (`web/lib/api/client.ts`)

- Requests use `credentials: same-origin` and `cache: no-store`.
- Mutations (POST/PATCH/DELETE) add the `x-assetweave-csrf` header.
- Errors arrive as an envelope and become `ApiClientError{status, code, unauthorized}`. Fallback message: "The local service returned HTTP {status}."
- A 204 returns `undefined`.
- The **first 401** calls `onUnauthorized`, which runs `lock()`.
- `upload()` sends multipart `FormData`: a `metadata` JSON part, then `member0..N`, to `POST /api/captures`.
- `page(path, cursor)` adds the cursor parameter.
- `search(filters, text, scope, cursor)` calls `GET /api/queries/search?filters=&scope=&text=`.

### 2.2 Pairing screen (`App.svelte` L193-209, L874-918)

What the user sees:
- Topbar "A·W AssetWeave LOCAL WORKSPACE".
- Kicker "YOUR ARTWORK, YOUR MACHINE — CONNECTION"; status "NOT PAIRED".
- h1 "Keep your work / close to home." in Georgia serif.
- Steps: 01 `corepack pnpm start`, 02 `corepack pnpm pair`.
- Field "ONE-TIME PAIRING CODE": password input, autocomplete off, spellcheck false.
- Button "Pair browser".
- Footer "LOCAL FIRST, BY DESIGN. · ASSETWEAVE / PRIVATE CONNECTION".

Actions:
- `POST /api/pair {capability}`. On success it runs `refreshSession`, which calls `GET /api/session`, then `GET /api/connection`, then `refreshRecords`.

Errors:
- 401: "Code rejected or expired. Request a new code in the terminal and try again."
- Other failure: "Could not pair with the local service. Check the terminal and try again."
- Network error: "Cannot reach the local service. Start it from the project terminal, then try again."
- `refreshSession` (L163-192):
  - non-401 failure: "The local service could not check your session. Your unsent entries remain here; try Refresh."
  - network error: "Cannot reach the local service. Start it from the project terminal, then refresh this page. Unsent entries remain in this tab."

Constraints (`docs/local-workflow.md` L15-23, L39):
- Codes expire after 2 minutes and are single use.
- A service restart invalidates sessions.
- The session is an HttpOnly SameSite=Strict cookie plus CSRF.

Palette (L886-918):

| Element | Value |
|---|---|
| Background | `#111b20` with a radial `#1b3734` |
| Text | `#edf1e9` |
| Accent | `#edbd78` / `#cfaa77` |
| Panel | `#19262a`, border `#465555` |
| Notice | `#412d2b` / `#f3c5a8` / `#a86953` |
| h1 | `clamp(39px, …, 69px)` |

At ≤620px the pairing row stacks vertically. `index.html` sets theme-color `#111b20` and the title "AssetWeave · Local connection".

### 2.3 End session (`App.svelte` L210-216)

- Header "End session" sends `DELETE /api/session`, then locks.
- Error: "Could not end this browser session. Try again."
- Verified with a held response (signout racing an in-flight request), per verification L160-172.

### 2.4 WorkbenchShell (`web/lib/components/WorkbenchShell.svelte`)

Header (L126-137):
- Menu button, visible only at ≤900px: aria-label "Open project and asset navigation", `aria-controls`, `aria-expanded`.
- Brand "A·W AssetWeave".
- Context label and title. The context label is hidden at ≤1080px.

Header actions:
- **Refresh** calls `refreshSession`/`refreshRecords`.
- **Capture artwork** (primary) is present only when both a project and an asset are chosen. It toggles capture mode.
- **Theme toggle**: aria-label "Use light theme" / "Use dark theme".
- **End session**.

Regions:
- `aside#workbench-navigation`: aria-label "Project and asset navigation", tabindex -1. It is `inert` when narrow and closed.
- `main` content.
- `aside` "Record details" (inspector). Both `main` and the inspector are `inert` while the drawer is open.
- At ≤900px the inspector is wrapped in `details/summary`: "Record details / Show or hide contextual information" with a chevron and a 64px summary. On desktop it is forced open.

Drawer keyboard and focus (L44-120):
- Opening focuses the close button; closing refocuses the menu button.
- `trapDrawer`: Escape closes; Tab and Shift-Tab cycle within the drawer.
- A backdrop button "Close navigation" closes the drawer.
- Clicking a nav item closes the drawer when narrow.
- On resize across 900px, focus moves to the menu button or the nav panel, and the drawer closes when crossing to 901px or wider (desktop menu correction, verification L114-120). [EXIT]

Theme (L27-71):
- localStorage `assetweave-theme` (`light`/`dark`); otherwise follows `prefers-color-scheme`.
- The toggle persists the choice.
- `data-theme` is set on the root.

### 2.5 Navigation pane (`App.svelte` L713-748)

- "All artwork" nav item clears the project, asset and slot.
- **ProjectBrowser**, then **AssetBrowser** (sections 2.6–2.7).
- Section "Named slots":
  - "All captured artwork";
  - "Unslotted artwork" (filter unslotted);
  - one item per slot of the current asset, using `aria-current` when active;
  - "Load more slots".
- Footnote: "Local records only · viewing never selects or reviews artwork."

### 2.6 ProjectBrowser (`web/features/catalog/ProjectBrowser.svelte`)

List:
- Heading "Projects" with "Refresh projects".
- Loading text: "Loading projects…".
- Each item is a button with the name and "Notes available" / "No notes", using `aria-current`.
- Empty: "No projects yet. Create one below."
- "Load more projects".

Selected project:
- Shows notes and revision.
- Edit form: Name (maxlength 200), Notes (maxlength 16384). Sends `PATCH /api/projects/:id {expectedRevision, name, notes}`.
- Drift notice: "A newer revision is displayed above…" with "Use latest revision".
- 409: "This project changed elsewhere. Your draft is still here. Refresh, review the current details, then use the latest revision to retry."
- Other errors: "Could not save the project…"

Create project:
- `POST /api/projects {name, notes}`.
- Error: "Could not create the project. Your entries are still here; please try again."

### 2.7 AssetBrowser (`AssetBrowser.svelte`)

Mirrors ProjectBrowser, with these differences:
- Endpoints: `PATCH /api/assets/:id` and `POST /api/projects/:id/assets`.
- Shows "Project: X".
- Empty: "No assets in this project yet…"
- No project selected: "Select a project to browse its assets."
- Create button: "Create asset in {project}".

### 2.8 FilterBar (`web/lib/components/FilterBar.svelte`)

Primary row:
- "Search recorded text": maxlength 1000, placeholder "Names, notes, prompts…".
- "Text scope": Current records / Current and history.
- "Placement": All placements / Unslotted artwork / one option per slot.
- **Find artwork**.
- "More filters" / "Fewer filters" toggle (`aria-expanded`). It auto-expands when any extra filter is set.

Extra filters:
- Captured project.
- Captured asset (label "name · project").
- Human stage, with a datalist of existing stages, plus a "no stage" checkbox (`stageNone`).
- Artifact kind, with a datalist: png / png-spritesheet / png-sequence / gif.
- Review state: All including rejected / unreviewed / reviewed-undecided / approved / rejected. Rejected items are visible by default (plan L61).
- Slot selection: Any / selected / not-selected / formerly-selected.
- Recorded producer.
- Captured from/through and Produced from/through: date inputs converted to local-day ISO bounds.
- Checkbox "Include unknown production date".
- Ancestor-of and Descendant-of: UUID inputs with a 36-character pattern.
- Explanatory text.

Validation:
- "Historical search requires text."
- "A date range must end on or after its start."

Layout: flex-wrap. At ≤620px each label takes 50% width.

Server filter semantics are in `docs/local-workflow.md` L77-85.

### 2.9 Browse results (`App.svelte` L357-525, L749-814)

**`refreshRecords`** (L357-412)
- Loads pages for projects, assets and slots, plus the selected project, asset, slot, request and candidate details.
- Identity mismatch errors:
  - "Candidate identity does not match this artwork, clip target, and slot. No review is attributed to the viewed target."
  - "This slot belongs to a different asset. Open its owner asset before placing artwork."

**`readPlacements`** (L413-462)
- Used when a slot is the scope.
- Loops `GET /api/queries/context?assetId&slotId&section=candidates&limit=50` with watermark checks.
- The "formerly-selected" state reads `GET /api/slots/:id/selection-history`.
- Error: "Slot context is unavailable. Refresh the query."

**`readOwners`** (L463-475)
- GETs project and asset names for hits from other owners.

**`refreshSearch`** (L476-508)
- Calls `ApiClient.search`.

**`refreshText`** (L509-525)
- Runs when text is set: `GET /api/queries/text?text&scope`.

States:
- Loading: "Finding artwork and resolving placements…"
- Error: the notice plus "Refresh search".
- Empty: "No artwork matches this view. Rejected candidates are included unless you filter them out; adjust the filters or capture an original."
- Slot scope with no placement on this page: "No matching placement on this results page…"

"Other matching records" section (L802-812):
- Text hits by scope, each opened via `openText`.
- Has loading, error and empty states, plus "Load more text matches".

### 2.10 CandidateGrid (`web/features/catalog/CandidateGrid.svelte`)

- One card per search hit. When a slot is in scope, there is one card per **placement**, so the same artwork may appear for different clips.
- Card button aria-label: "View {name}[, clip X]".
- Thumbnail:
  - `GET /api/artifacts/:id/media/thumbnail`, lazy loaded via `IntersectionObserver`, at most **2 concurrent** per surface (`docs/local-workflow.md` L61; verification L160-172). [BROWSER-ONLY: IntersectionObserver]
  - Aspect ratio 1.12, on the `stage` background.
  - Text states "Loading preview…" / "Preview unavailable".
  - The canvas stays transparent while loading (verification L160-172).
- Text lines:
  - name and kind;
  - "Clip placement · X";
  - "Placed here · captured by P / A", or "Captured by P / A";
  - captured time (`toLocaleString`).
- Badges:
  - review status pill (unreviewed / reviewed-undecided / approved / rejected);
  - "Selected for this slot";
  - "Formerly selected";
  - "Placement not checked";
  - "Viewed record";
  - "Historical match · revision N".
- Grid layout: 3 columns, gap 12. 2 columns at ≤1150px; 1 column at ≤360px.

### 2.11 CaptureForm (`web/features/capture/CaptureForm.svelte`)

Draft fields:
- Name: required, 200.
- Input type: png / png-spritesheet / irregular-atlas / gif / png-sequence / opaque.
- Notes: 16384.
- Candidate slot: optional, only this asset's slots. Unslotted capture is allowed (plan L55).
- Checkbox "Associate this capture with request {id}", shown when a request is in context.

Files:
- File input (`multiple`, `accept` depends on kind) plus a drag-and-drop zone.
- Ordered list with ↑ / ↓ / Remove buttons, each aria-labelled.
- Hint: "Up to 128 files; 32 MiB each; 128 MiB total."

Fieldsets:

1. **Sourced production facts**
   - Fields: field (datalist of `productionFields`), state (known / unknown / absent), value, source kind, detail.
   - At most 128 facts.
   - Errors:
     - "Supply a claim field and source; known facts also need a value."
     - "A field can have only one initial claim."
     - "Enter the known value, or record it as unknown or absent."
2. **Actual input artifacts**
   - Fields: UUID, role, clip, pinned revision.
   - Error: "Enter an actual input artifact UUID. For playback inputs, supply both clip UUID and pinned playback revision UUID."
3. **Known upstream gap**
   - Error: "Describe the missing upstream input and its source kind; any linked input artifact must have a valid UUID."

Selection validation (`web/lib/capture-manifest.ts`, `validateCaptureSelection`):
- "Select all files before capturing."
- "Select no more than {N} files."
- "A PNG sequence needs at least two frames."
- "Multiple files require the PNG sequence kind."
- "File N (name) is empty or missing."
- "File N exceeds the 32 MiB per-file limit."
- "Files exceed the 128 MiB total limit."
- "File N needs a valid filename label."
- "Duplicate filename X; each member needs a distinct filename."
- "File N is not a PNG frame."

Submit sequence:
1. Name check: "Give the captured artwork a name."
2. `crypto.randomUUID()` creates the operationId.
3. `buildCaptureManifest` computes SHA-256 for each member.
   - Errors:
     - "…no longer readable. Reselect the files."
     - "…changed while hashing. Reselect the files."
     - "Capture metadata exceeds the 256 KiB limit. Shorten notes or claims."
4. **Before upload**, `{operationId, metadata}` is written to sessionStorage key `assetweave:capture-operation:{projectId}:{assetId}`. [BROWSER-ONLY]
5. `api.upload` sends `POST /api/captures` (multipart).
6. The receipt is validated with `captureReceiptSchema`.

Submit outcomes:
- Committed: success banner and "Open captured record".
- Not committed: "Capture is {status}; no artwork was reported as committed…"
- Unreadable files clear the selection and append " Files must be reselected."
- sessionStorage failure: "Browser session storage is unavailable…"

Operation recovery aside:
- On mount, `recoverCaptureOperation` reads the stored op. It accepts a legacy bare ID or `{operationId, metadata}`; metadata is used only if the op, project and asset match.
  - Notice: "An earlier capture may have reached the service…"
- Shows the operationId code and **Check receipt** (`GET /api/captures/operations/:id`).
- Status-specific messages for committed / orphan / absent / in-progress / unavailable (L163-183).
- Committed: "Open committed artwork" link.
- Orphan or absent: **replay** with the same operationId. This requires `verifyCaptureReplay`: "Reselect the original files with matching names, bytes, media types, and order for this operation." A hash mismatch means no POST is sent (verification L160-172). A legacy ID-only record cannot replay.
- "Start a new operation" clears the stored op.
- Saved metadata is shown in `details/pre`.
- Draft notice: "The fields below are a separate draft…"

Layout: at ≤620px rows become one column and action buttons 40px tall.

Limits:
- Plan/U4: 32 MiB per file, 128 members, 128 MiB total, 256 KiB metadata, 120 s.
- Media: 8192 px per axis, 4,194,304 px per frame, 64 GIF frames (`docs/local-workflow.md` L59-61).

### 2.12 ReviewWorkspace (`web/features/review/ReviewWorkspace.svelte`)

- "← Back to candidates" calls `backNavigation`.
- Label "Slot · X" or "Captured artwork".
- Loading: "Loading verified artwork…"
- Eyebrow "Viewed artwork · reads only". Opening artwork performs reads only (plan L415).
- Shows kind, captured time and original owner.
- Revision notice when a historical revision is viewed.
- Three state cells: **Viewed record** / **Review for this slot** / **Current slot selection**.
- `details` "Record and candidate IDs".
- Identity mismatch alert.
- `MediaViewer`, then `AlternativesFilmstrip`.
- Unavailable: "This artwork record is not available. Return to the same candidates and filters."

Data loading:
- **`refreshDetail`** (`App.svelte` L590-620): `GET /api/artifacts/:id`, plus claims, inputs, gaps and clips pages via `allSettled`.
  - Partial failure: "Some record details are unavailable. Refresh to retry; missing sections do not imply no history."
- **`refreshMedia`** (L568-589): `GET /api/artifacts/:id/media`.
  - Failure: "Media description unavailable: …"
- **`refreshRevision`** (L541-567): tries `GET /api/queries/revisions/{type}/{id}` across candidate types, skipping 404s.
  - Failure: "The requested recorded revision is unavailable; current facts are shown separately."

### 2.13 AlternativesFilmstrip (`AlternativesFilmstrip.svelte`)

- Heading "Alternatives in this view", with "N loaded".
- Uses the same thumbnail queue (at most 2).
- Horizontal scroll strip. Items are flex 112–160px; the viewed item gets an `aria-current` outline.
- Per-item lines:
  - Review;
  - Current slot selection / Formerly selected / Not selected;
  - Placement not verified;
  - Historical match;
  - Viewed now.
- Context note when the viewed target is not among the loaded items.
- Loading: "Loading more alternatives…"
- Error with "Refresh alternatives".
- Empty note; "Load more artwork".

### 2.14 MediaViewer (`MediaViewer.svelte`)

Clip picker:
- select "Named clip", with "Whole artwork · still" plus each clip.
- A missing clip is fetched via `GET /api/clips/:id`.
- "Load more clips".

Revision label:
- Pinned: "Pinned revision …" with **View current clip**.
- Otherwise: "Current clip · name · revision N".
- Pinned playback loads `GET /api/playback-revisions/:id`.
  - Mismatch error: "This playback revision does not belong to the viewed artwork and clip."

Media states:
- Missing / error / loading, with **Refresh media**.
- Preview unavailable: link "Download preserved original (not previewable here)".
- Media URLs must pass the same-origin `/api/` guard (`localUrl`).

Toolbar:
- Kind hint: GIF / PNG grid / sequence / irregular atlas / unconfigured.
- **Fit** / **1:1** toggles (`aria-pressed`).

Viewport:
- `role=region`, tabindex -1, aria-label that differs by mode.
- In 1:1 mode: pointer-drag pan (mouse and pen, not touch) and keyboard scroll when focused.
- Hint: "At 1:1, scroll or drag inside the image to pan…"
- Fit mode max-height: `clamp(220px, 38vh, 420px)`. 1:1 viewport height: `clamp(280px, 52vh, 640px)`.

Rendering:
- PNG grids and sequences draw on a canvas with pixelated image rendering. aria-label "Clip frame N of M, name".
- Frames are pre-decoded ("Loading revision-scoped PNG frames…"). Otherwise an `img` still is shown.
- Errors:
  - "A PNG frame in this playback revision is unavailable."
  - "The recorded frame order cannot be resolved…"
  - "The recorded frame geometry cannot be drawn from the preserved image."
- **GIF** uses the browser's native `img` playback. Stats show frames, cycle and fps, or "timing unknown". A note explains that native playback has no scrub or pause. [BROWSER-ONLY]

Playback (`web/lib/playback.ts`):
- `hasValidTimeline` checks that frames, durations and cumulative lengths are equal, every duration is a positive safe integer, the cumulative sums match, and the total equals cycleMs.
- `playbackPosition` binary-searches `cumulativeMs` and returns `{index, elapsedInCycleMs, untilNextFrameMs}`.
- `frameSource`:
  - sequence: frame maps to a member ordinal;
  - grid: row-major with offset and gap; returns null if out of range.
- Scheduling: `setTimeout` from a `performance.now()` monotonic clock. The displayed playback revision is reported to the parent, so decisions submit the observed revision.

Playback controls:
- **Play/Pause**.
- Range slider "Playback position" (`aria-valuetext`).
- "Frame N / M · t / cycle".
- Stats: frame count, fps or "variable frame timing", source.
- Unconfigured: "No animation rate inferred. Configure a named regular-grid or PNG-sequence clip to enable playback." No fps is ever assumed.

### 2.15 ClipEditor (`ClipEditor.svelte`; rendered in the inspector Playback tab)

- Drafts live in the module-level `draftCache` keyed `artifactId:clipId|new`.
- select "Edit": "Create named clip" or each clip with its revision; "Load more clips".
- `canEdit` requires all of:
  - media available;
  - not an irregular atlas;
  - every member is an available PNG;
  - grid: exactly 1 member; sequence: 2 or more.

Fields:
- Grid fieldset: cell width/height, columns, rows, optional offsets and gaps (`inputmode=numeric`).
- Sequence fieldset: member list plus frame width/height.
- Frame order and per-frame durations: textareas parsed by `parseOrderedIntegers` (`/^\d+(?:[\s,]+\d+)*$/`). Empty input is an error.
- Source kind (required) and detail.

Validation:
- "Enter ordered frame indices and exactly one positive duration in milliseconds for each frame. No frame rate is inferred."
- zod issues are rendered as "path: message".
- "All PNG members must be available…"
- "Recorded cells or ordered grid indices extend outside the preserved PNG."
- "Sequence indices must identify captured member ordinals, and every member must match the recorded dimensions."

Endpoints:
- `PATCH /api/clips/:id {description, expectedRevision}`.
- `POST /api/artifacts/:id/clips {description, name}`.

Conflict handling:
- 409 keeps the draft and offers "Adopt revision N as base, keep my draft".
- On create, a name conflict asks for a distinct name.
- "Discard unsaved changes"; success messages.

### 2.16 ArtifactInspector (`ArtifactInspector.svelte`)

Header:
- Kicker "Viewed record · not a selection".
- Viewed label, review state, current slot selection.
- `details` "Full record IDs".
- postSave notice.

Tabs: facts / sources / placement / playback / decisions / requests / history.
- Rendered as a nav of buttons with `aria-current=page`.
- Selecting a tab replace-navigates `tab=`.

**Facts** tab:
- Captured owner, current asset stage, notes, captured by, production-time claim state, content, playback, request (link "Open linked request…").
- Members sorted by ordinal, with bytes and SHA-256.
- Download link `/api/artifacts/:id/members/:ordinal/original`. [BROWSER-ONLY: `<a download>`]

**Sources** tab:

*Claims* (one per `productionFields` entry)
- Read with `GET /api/artifacts/:id/claims/:field`.
- States: Known / Explicitly unknown / Recorded absent / Not recorded / Source unavailable / Checking.
- "Refresh sourced production facts".
- Claim form: state, value (JSON), source kind/detail.
  - Correct an existing claim: `PATCH /api/assertions/:id {expectedRevision, claim}`.
  - Add a claim: `POST /api/artifacts/:id/claims {claims:[…]}`.
- Errors:
  - Invalid JSON: "Known values must be valid JSON…"
  - Custom field: "Enter a provenance field name (up to 200 characters)."
- 409 starts the adopt flow. "Close form (keep draft)".

*Actual inputs*
- "Correct or retract input".
- Retracting requires the checkbox "I intend to retract this exact input".
- Endpoints: `PATCH /api/inputs/:id`, `POST /api/inputs/:id/retract`, `POST /api/artifacts/:id/inputs`, `GET /api/inputs/:id`.

*Gaps* (kind upstream / playback)
- Endpoints: `PATCH /api/gaps/:id`, `POST /api/gaps/:id/retract`, `POST /api/artifacts/:id/gaps`, `GET /api/gaps/:id`.

*Lineage* (upstream and downstream)
- `GET /api/queries/lineage/:id?direction&limit=20&cursor`.
- Shows visited, frontier and gap counts, plus truncation.
- Per-step links; "Open pinned edge revision"; "Continue traversal".
- Watermark change: "Lineage changed during traversal…"

**Placement** tab:
- Destination slot select and target (whole artifact or a clip). **Place candidate** sends `POST /api/slots/:id/candidates {artifactId, clipId?}` (`App.svelte` L632-638).
- Text: "Placement does not select or approve artwork."
- No slots: "No destination slots loaded… Create a named slot first."

**Playback** tab: summary, clip lines and ClipEditor.

**Decisions** tab: DecisionPanel (2.17). **Requests** tab: request controls (2.19). **History** tab: HistoryPanel (2.18).

### 2.17 DecisionPanel (`DecisionPanel.svelte`)

Drafts are module-level maps:
- review keyed `slot:candidate`;
- selection keyed `slot`;
- stage keyed `asset`.

`refreshLatest`:
- GETs `/api/slots/:id/decision`, `/api/candidates/:id` and `/api/assets/:id`.
- Reads the clip's `currentRevisionId` from `GET /api/clips/:id`.
- `fetchTarget` validates the slot: "This candidate belongs to another slot; no decision was recorded."

Status block:
- Viewed review, current selection, purpose.
- `details` "Target IDs and playback".
- Loaded candidate list.

**Review** form:
- select with 4 states.
- Clip gating notices: viewing historical playback, the revision differs, or frames are not displayed. Buttons: "View current clip" / "Reload current clip" / "Refresh latest revision".
- Selected-rejection fieldset (shown when the item being rejected is currently selected): radios keep / clear / replace. Replace uses a replacement select or a manual ID with "Verify replacement ID".
- Rationale.
- Drift notice with "Refresh latest" and "Use latest for review draft".
- **Record review** sends `PATCH /api/candidates/:id/review`:

  ```
  {expectedCandidateRevision, nextState, observedPlaybackRevisionId?,
   expectedSlotRevision + disposition?,
   replacementCandidateId + expectedReplacementCandidateRevision + observedReplacementPlaybackRevisionId?,
   rationale?}
  ```

**Selection** form:
- Candidate select or manual verify.
- **Record selection** / **Explicitly clear selection** send `PATCH /api/slots/:id/selection`:

  ```
  {expectedSlotRevision, nextCandidateId|null, expectedCandidateRevision?,
   observedPlaybackRevisionId?, observedPreviousPlaybackRevisionId?, rationale}
  ```

**Stage** form:
- **Set human stage** / **Explicitly clear stage** send `PATCH /api/assets/:id/stage {expectedAssetRevision, stage|null, rationale}`.

Errors:
- Conflict: "Refresh latest, inspect it, then explicitly use its revisions before resubmitting."
- Other: "…Your entries were kept."

### 2.18 HistoryPanel (`HistoryPanel.svelte`)

- "Refresh loaded histories".
- Exact recorded match: revision JSON.
- Expandable groups: each is a button with `aria-expanded` and lazy paging.

| Group | Endpoints |
|---|---|
| Provenance assertions | `/api/assertions/:id/history` |
| Inputs | `/api/artifacts/:id/inputs/history`, then `/api/inputs/:id/history` per input |
| Gaps | `/api/artifacts/:id/gaps/history`, `/api/gaps/:id/history` |
| Clips | `/api/clips/:id/history` |
| Reviews | `/api/candidates/:id/reviews` |
| Selections | `/api/slots/:id/selection-history` |
| Stages | `/api/assets/:id/stage-history` |

- `jumpRevision` opens a recorded revision (see 1.3).
- Watermark change: "Records changed during pagination. Refresh this history before continuing."
- Each group has its own empty text.

### 2.19 RequestPanel (`RequestPanel.svelte`)

Drafts are module-level, keyed `project:asset` and by request ID. The file comment says: "Never persist private notes to a URL or storage."

**Lookup**:
- Lookup by UUID. Error: "Enter a valid request UUID."

**Request history**:
- `GET /api/assets/:id/requests`.
- Each entry is a link (href plus click handler) with the outcome and counts.
- "Load more requests".

**Create form**:
- Shown as `details`, open when no request is selected.
- Intent: required, 16384. Notes.
- Destination slot: `GET /api/assets/:id/slots`, paged.
- Proposed inputs are verified with `GET` artifact plus clip and pinned to `clip.current.id`.
  - Errors:
    - "The clip does not belong to that artifact…"
    - "Enter an artifact UUID, an optional clip UUID, and a role of at most 200 characters."
    - "Add or clear the unfinished proposed input…"
- Submit: `POST /api/projects/:p/assets/:a/requests`.
- Error suffix: "…The request was not confirmed. Your draft remains here; check request history before resubmitting an uncertain network result."

**Viewed request**:
- If the request belongs to another project or asset: "This request belongs to another project or asset. Open its recorded asset context."
- Shows intent, IDs, destination, recorded, notes and outcome.
- Proposed inputs: `viewInput` opens the artifact, or its pinned revision in the history tab.
- Captured artifacts: `viewCaptured`.

**Outcome reports**:
- Read with `GET /api/requests/:id/outcomes`.
- Report form: status succeeded / failed / cancelled, plus notes.
- Submit: `POST /api/requests/:id/outcomes {expectedRevision, status, notes}`.
- 409: adopt with "Use latest revision with my draft".

### 2.20 Workspace-context inspector forms (`App.svelte` L639-674, L815-872)

**Human stage**
- Input maxlength 200.
- Drift notice with "Use latest asset revision".
- **Save human stage** sends `PATCH /api/assets/:id/stage {expectedAssetRevision, stage|null}`.

**New named slot**
- Name: required, maxlength 200, placeholder "e.g. Concept, Attack / sword".
- Notes: 16384.
- **Create slot** sends `POST /api/assets/:id/slots {name, notes}`.

**Named slot details**
- Drift notice with "Use latest slot revision".
- **Save slot details** sends `PATCH /api/slots/:id {expectedRevision, name, notes}`.
- Error suffix: "Your slot entries remain here; review the latest record before retrying a conflict."

---

## 3. Design tokens and layout

Source: `web/lib/styles/tokens.css` (174 lines). The plan's R47 baseline (plan L138) is compact and quiet-neutral, with no frozen pixels and no default theme. A rendered prototype was approved, but it is not a design freeze (plan L66, L346).

### 3.1 Colour tokens

| Token | Dark (L2-30) | Light (L33-60; repeated for OS-light without `data-theme`, L63-92) |
|---|---|---|
| canvas | #101315 | #e9edee |
| chrome | #15191c | #f5f7f7 |
| surface | #1b2126 | #fff |
| surface-raised | #242c33 | #e6ebee |
| line | #242b31 | #ccd4d8 |
| control-line | #647380 | #6d7b85 |
| text | #e8edf0 | #1d2429 |
| muted | #9aa8b0 | #4d5a63 |
| subtle | #8694a0 | #5b6871 |
| accent | #86cfc0 | #0f6e60 |
| accent-fill | #1f2f2e | #dceae6 |
| accent-ink | #b9e8dd | #0b4f45 |
| selection-fill | #253241 | #dfe7f2 |
| selection-ink | #cfe0f2 | #24425f |
| selection-edge | #5f7ea6 | #4a6f9e |
| focus | #86cfc0 | #0f6e60 |
| disabled-fill | #20262b | #e2e8ea |
| stage (media backdrop) | #0b0e11 | #171c20 |
| status unreviewed bg/ink | #2a3138 / #c3cdd5 | #dfe5e8 / #3d4a53 |
| status approved bg/ink | #24402f / #a9dfc0 | #d8ecdd / #1e5c34 |
| status rejected bg/ink | #432a2c / #efb9b4 | #f6dfd9 / #8a2f27 |
| status undecided bg/ink | #3d3423 / #ecd9a8 | #f2e8cf / #6b4d12 |

The pairing screen uses its own palette (section 2.2).

Measured contrast (verification U10, L140-150):
- Text minimums: 5.73:1 light, 5.23:1 dark.
- Focus: 5.71 / 9.85.
- Button boundary: 4.05 / 3.63.

These are the floors to keep. [EXIT]

### 3.2 Typography and controls

| Element | Value |
|---|---|
| Body font | Inter / Segoe UI, 14px, line-height 1.45 |
| h1 | 22px, weight 650 |
| h2 | 16px |
| h3 | 14px |
| Labels | 13px, weight 600 |
| Eyebrow / kicker | 11px, weight 650, letter-spacing .075em, uppercase |
| Inputs | min-height 36px, radius 6px |
| Buttons | min-height 34px, radius 6px, 13px, weight 600 |
| Icon buttons | 36px |
| Focus ring | 2px focus colour, offset 2px |
| Disabled | opacity .65 |
| Empty state | 30px padding |
| Notice alert | 3px left border, rejected-ink |
| Nav item | min-height 32px; `aria-current` uses accent-fill |
| Status pill | 22px |
| Inspector tabs | accent underline |
| Fact list | 88px + 1fr grid |
| `.text-button` | accent-ink underline |
| Edit forms | surface-raised background |

### 3.3 Layout and breakpoints (`WorkbenchShell.svelte` L162-218, `tokens.css`, components)

| Width | Behaviour |
|---|---|
| > 1320 | Grid 214px nav / 1fr content / 318px inspector. Header 56px. Content padding 22/28/40 |
| ≤ 1320 | 202 / 1fr / 302 |
| ≤ 1150 | Candidate grid 3 → 2 columns |
| ≤ 1080 | Header context label hidden |
| ≤ 900 | Nav becomes a fixed drawer: width `min(280px, 100vw-42px)`, translateX .18s, backdrop `#101718af`. Menu button shown. Inspector becomes a details disclosure (64px summary) |
| ≤ 620 | Header wraps; buttons min 34px; FilterBar labels 50%; CaptureForm one column with 40px actions; pairing row stacks |
| ≤ 360 | Candidate grid 1 column |

`prefers-reduced-motion` disables the drawer transition.

Media viewer sizing is in section 2.14. Filmstrip items are 112–160px.

Plan R48 (L139):
- Left nav, right inspector, central grid.
- Opening artwork swaps in the viewer plus filmstrip.
- Returning restores the slot and filters.
- Narrow widths use the drawer plus a disclosure.

AE19 (plan L283-286) is the browse/review context acceptance check.

---

## 4. Verification record (`docs/verification/first-art-workflow.md`)

Use this as the **exit-criteria source**. Every exercised scenario should have a Flutter counterpart.

**Current status** (L5-10):
- 77 tests pass: server 52, MCP 7, web 16, integration 2.
- Open by the user's choice: founder asset-state clarity, timed retrieval baseline, reconstruction proportion, founder continuity.
- Noted limitation: OMP Daybreak access.

**U1** (L12-27):
- Pairing expiry and single use; CSRF; Host/Origin checks.
- Browser smoke test at 390px.

**U3/U4**: capture limits of 32 MiB, 128 members, 128 MiB, 256 KiB and 120 s.

**U5–U8**: server and MCP side, covered by other inventories.

**U9 browser organisation and capture** (L100-112):
- Deep link preserved through pairing.
- Project, asset and slot forms.
- Unslotted capture.
- Receipt recovery; aborted upload.
- Placement without review.
- Conflict keeps the draft and offers "Use latest revision".
- Back navigation keeps context.
- Script-like text renders inert (no HTML injection).
- 1440 / 1280 / 390 widths in both themes.
- Drawer focus fix.

**Desktop menu correction 2026-09-30** (L114-120):
- Menu hidden at 1280 and 901; visible at 900 and 390.
- Escape restores focus.
- Resizing to 901 closes the drawer.

**External OpenAI round trip** (L122-128) and **branches** (L130-138).

**U10 review, playback, correction** (L140-150):
- Approvals; keep / clear / replace dispositions.
- Walk-cycle clip correction 500 → 800 → 1000 ms with a stale 409 and adopt.
- Canvas timing.
- Ordered PNG sequence.
- GIF native playback.
- Irregular atlas is still-only.
- Media abort followed by refresh.
- Fit / 1:1; keyboard scroll; 120×80 pan.
- Back returns to the exact URL.
- Mobile inspector disclosure.
- Contrast figures as in 3.1.
- Inspector tabs exercised, including 409 adopt.
- **No full AT/WCAG audit claimed.**

**Security** (L152-158).

**Post-review fixes** (L160-172):
- Signout with a held response.
- Resize focus handling.
- Thumbnail queue max 2.
- Renames refresh labels.
- Canvas transparent while loading.
- Detached panel handling.
- Orphan replay with a hash mismatch sends no POST.
- Recovery from a 500 after commit.
- A legacy ID-only record cannot replay.
- Localhost cookies are shared across ports (a browser cookie-scoping caveat).

**AE15** (L174-176).

**Acceptance matrix** (L178-191). Open row: "founder participation, asset-state clarity proportion, decision-ready retrieval time baseline, reconstruction proportion, founder continuity, producer-unavailable exercise. No numerical results yet." Further limitations:
- No hardware power-loss claim.
- Full AT/WCAG not claimed.
- Non-admin live foreign-owner fixture untested.

**Acceptance boundary** (L193-195): final product acceptance is unclaimed.

### 4.1 Derived Flutter UI exit criteria [EXIT]

1. Pair with a one-time code. A rejected or expired code shows the specified message. Session loss locks the UI without showing stale data and returns to the same record after re-pairing.
2. Every navigation key in 1.2 survives back/forward and deep-link open, including parent resolution. Navigation state never causes a decision.
3. Paged lists discard pages on watermark change or 409 and show the stale message.
4. Every edit form keeps its draft on 409, requires explicit adopt, and drafts survive tab or view switches.
5. Capture covers: validation messages, ordered members, SHA-256 manifest, an operation persisted before upload, receipt check, verified replay (a mismatch sends no request), and recovery after a service 500.
6. Playback uses the recorded cumulative timings only (500/800/1000 ms walk case). No assumed fps. Play, pause and scrub on grid and sequence. GIF behaviour is decided explicitly (see section 6). Irregular atlas is still-only.
7. Fit / 1:1, with pan by pointer and keyboard.
8. Layout at 1440 / 1280 / 900 / 390 in both themes. The narrow drawer has a focus trap and Escape. The inspector is a disclosure when narrow. No page overflow.
9. Contrast is at least the U10 figures. Visible focus ring. Reduced-motion respected.
10. Thumbnail loading is lazy with at most 2 concurrent requests. User text renders inert.

---

## 5. Plan acceptance criteria still open or user-verified

Plan: `docs/plans/2026-09-29-1434-feat-first-complete-art-workflow-plan.md`.

- **Success-criteria measures** (L288-302; `STRATEGY.md` L250-256) are open and have no numbers yet:
  - asset-state clarity proportion;
  - decision-ready retrieval time baseline;
  - history-reconstruction proportion;
  - founder continuity.

  These are founder-participation measures. A port should re-baseline them rather than inherit them.
- **Producer-unavailable exercise** is open (verification matrix L178-191).
- **Full assistive-technology / WCAG audit** is not claimed (U10, matrix). Only contrast spot measurements exist.
- **Hardware power-loss durability** is not claimed.
- **Non-admin live foreign-owner fixture** is untested.
- **Final product acceptance** is unclaimed (verification L193-195; README L163-169: "founder acceptance open").
- **AE19** (plan L283-286), the workbench browse/review context check, was verified in U9/U10 at 1440/1280/390. **R47** (plan L138) allows later visual revision, so the design baseline is a starting point rather than frozen.
- The U9/U10/U11 scenario lists (plan L747-800), the verification contract (L804-839: AE19 checks, drawer focus, contrast, Fit/1:1, no page overflow) and the Definition of Done (L843-853) are recorded as met for the TS prototype, except for the open items above.
- **Requirements**: R1–R48 (plan L76-139); flows F1–F4 (L141-177); AE1–AE19 (L191-286). These are the UI-relevant requirements a Flutter port must re-verify.
- **Scope boundaries** (L304-324) apply equally to the port, for example no job runner and no live external-file tracking.

---

## 6. Browser-only behaviours and their Flutter replacements

| # | Browser behaviour | Where | Flutter replacement note |
|---|---|---|---|
| B1 | Pairing code entered in a web form; HttpOnly SameSite=Strict cookie session; `x-assetweave-csrf` header | `App.svelte` L193-209; `client.ts`; `local-workflow.md` L15-23, L39 | A native client holds no cookie jar by default. Choose: keep pairing (code to bearer token in secure storage), or use in-process/IPC trust if the Flutter app embeds the service. CSRF exists only because of browsers. Decide this explicitly; keep the code expiry and single-use rules if pairing is kept |
| B2 | First 401 locks the UI while keeping the URL | `App.svelte` L142-162 | Lock screen that keeps the navigation state object |
| B3 | Window focus triggers a session/record refresh | `App.svelte` L217-227 | `AppLifecycleListener` / window focus (desktop) resume |
| B4 | URL query state, `pushState`/`popstate`, `<a href>` links, `history.back()` | `navigation.ts` L37-108 | go_router (or a Navigator 2.0 stack) with a serialisable state object. Keep the validation rules (UUID, tab regex, filters schema). Desktop "deep links" become a route string or app-link handler |
| B5 | sessionStorage capture-operation record `assetweave:capture-operation:{p}:{a}` | `CaptureForm.svelte`; `capture-manifest.ts` | Durable local app storage written **before** upload. sessionStorage is tab-scoped; Flutter storage will outlive restarts. Decide the clearing semantics deliberately |
| B6 | `<input type=file multiple>` plus drag-drop zone; FileList order; `File.arrayBuffer` readability and changed-while-hashing checks | `CaptureForm.svelte`, `capture-manifest.ts` | file_selector / desktop_drop. Stream-hash with `package:crypto`. Re-check size/mtime after hashing to replace the "changed while hashing" check |
| B7 | `crypto.subtle` SHA-256, `crypto.randomUUID` | `capture-manifest.ts`, `CaptureForm.svelte` | `package:crypto`, `package:uuid` |
| B8 | `FormData` multipart upload | `client.ts` | `http.MultipartRequest`, or direct service calls if embedded |
| B9 | `IntersectionObserver` lazy thumbnails, at most 2 concurrent | `CandidateGrid`, `AlternativesFilmstrip` | Lazy `GridView`/`ListView` builders plus a 2-slot request queue |
| B10 | `<a download>` original members; "Download preserved original" link | `ArtifactInspector`, `MediaViewer` | Save-as dialog (file_selector `getSaveLocation`) or open folder |
| B11 | Native GIF `<img>` playback with no scrub/pause | `MediaViewer` | Flutter `Image` animates GIFs with decoder timing. The prototype explicitly states "native playback has no scrub/pause" and shows timing only if encoded. Parity means the same behaviour; scrubbing is optional and would be an improvement |
| B12 | `Image.decode` plus canvas `drawImage` with pixelated rendering; `setTimeout` plus `performance.now` | `MediaViewer`, `playback.ts` | `ui.Image` via `instantiateImageCodec`, `CustomPainter` with `FilterQuality.none`, a `Ticker`/`Stopwatch`-based scheduler using `cumulativeMs` |
| B13 | Pointer-drag pan and keyboard scroll in 1:1 mode | `MediaViewer` | `InteractiveViewer` or a `Scrollable` with `Focus` and key handling |
| B14 | `details/summary` disclosures; `inert`; `matchMedia(max-width:900px)` | `WorkbenchShell`, many components | `ExpansionTile`/custom disclosure; `ExcludeSemantics` + `IgnorePointer` + `FocusScope` for inert; `LayoutBuilder`/`MediaQuery` breakpoints |
| B15 | Focus trap and Escape in the drawer; focus restore on close and resize | `WorkbenchShell` L44-120 | `Drawer` / `FocusTrap` / `Shortcuts`; restore focus manually |
| B16 | localStorage `assetweave-theme`; `prefers-color-scheme`; `prefers-reduced-motion` | `WorkbenchShell` L27-71; `tokens.css` | shared_preferences; `MediaQuery.platformBrightness`; `MediaQuery.disableAnimations` |
| B17 | Module-level in-memory draft caches (ClipEditor, DecisionPanel, RequestPanel) | as listed | App-scoped state (for example Riverpod providers) that is not persisted. Keep the "never persist private notes" rule |
| B18 | `toLocaleString` dates; `<input type=date>` converted to local-day ISO bounds | `CandidateGrid`, `FilterBar` | `intl` `DateFormat`; date picker with the same local-day bound conversion |
| B19 | `datalist` suggestions (stages, kinds, production fields) | `FilterBar`, `CaptureForm` | `Autocomplete` / `RawAutocomplete` |
| B20 | `localUrl` same-origin `/api/` guard on media URLs; "localhost cookies shared across ports" caveat | `MediaViewer`; verification L160-172 | Equivalent guard if the client fetches by URL. The cookie caveat disappears without cookies |
| B21 | Inert rendering of user text (no HTML injection) | verified U9 | Flutter `Text` is inert by default. Keep a test that script-like text renders literally |
| B22 | `index.html` title and theme-color; static SPA served by the service | `index.html`; plan KTD2 L385 | Window title; no SPA hosting needed |
| B23 | `<input type=password>` with autocomplete off and spellcheck false | pairing | `TextField(obscureText: true, autocorrect: false, enableSuggestions: false)` |
