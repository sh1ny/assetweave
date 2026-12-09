# Decision UI design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | The shell chooses content and inspector panes (`apps/assetweave_app/lib/src/workbench.dart:644-665,1456-1493`); typed commands cross the host to the core (`apps/assetweave_app/lib/src/core_host.dart:570-575`). |
| T2 State | Yes | The media session tracks scope, viewer position, drafts and async request generations (`apps/assetweave_app/lib/src/media/media_session.dart:125-178`). Decision drafts add their own lifetime and conflict states. |
| T3 Concurrency | Yes | The catalog detects changes on a scheduled poll (`apps/assetweave_app/lib/src/catalog_session.dart:211-247`) while app decisions can race an external writer. |
| T4 Boundaries | Yes | Typed creation, overview reads, newest-first history and stage suggestions extend the app-host interface (`apps/assetweave_app/lib/src/core_host.dart:41-60`). Grouped export status comes from `godot-export` (A1). |
| T5 Volume | Yes | History grows with decisions and uses a revision keyset (`packages/assetweave_core/lib/src/decisions/decision_catalog.dart:398-435`). |
| T6 Risk | Yes | A confirmed overwrite can replace a human edit. The export design binds consent to the displayed attempt and modified bytes. |

TIER: FULL

## Context

Scope and the owner hand check are in `proposal.md`. The approved screens and later owner choices are in `docs/design/decisions/design-note.md` and the mockup. The approved asset page amendment is S2.

The capture workbench already pages assets and slots and refreshes on `CatalogSession.contentVersion` (`apps/assetweave_app/lib/src/capture_workbench.dart:84-102,250-294`). It owns arrival state and capture drafts. `ArtworkPane` owns the current asset-level Capture artwork control and Artwork grid (`apps/assetweave_app/lib/src/capture_panels.dart:375-466`). Do not start a parallel tree query or discard the artwork view. `MediaSession` owns candidate order, loading more on a step, and scoped inspector state (`apps/assetweave_app/lib/src/media/media_session.dart:553-591,688-696`). The Decisions tab and filmstrip add presentation around that viewer rather than replacing the stage or its verified media path.

The prior change already defined typed decision writes, slot state, and three history reads (`apps/assetweave_app/lib/src/decision_commands.dart:8-85`). New asset and New slot currently validate parent existence under the write lock; slot creation also checks the normalized name (`packages/assetweave_core/lib/src/asset_slot_catalog.dart:20-47,132-161`). `CreateCatalogInput` carries only a name and notes and no expected revision (`packages/assetweave_core/lib/src/catalog_records.dart:23-34`). A history cursor currently has scope `$table/$id` and SQL seeks forward by revision (`packages/assetweave_core/lib/src/decisions/decision_catalog.dart:408-435`).

Start with the work that does not read or write export state. The sibling `godot-export` change owns target editing, status, retry, preview and grouped export summaries. Check its pinned contract and merged core and host before applying those tasks. The same check gates the export clauses in Browse project assets and asset slots, the default hint in Create assets and slots from the inspector, and the attention markers in Retry a failed export. If export is still unmerged when the other work is ready, ask the coordinator whether to wait or change scope. A scope change that defers export also removes its clauses from this change's specs and repeats design review. Do not archive any export requirement without its implementation and passing tests.

## Decisions

### D1: Keep ascending history and add an opt-in order

- **Choice:** Add a newest-first option to the three core history methods and request it from the desktop. Preserve the ascending scope and use a distinct scope with a descending seek for the opt-in order. Keep shared metadata decoding, limits and watermarks.
- **Rejected:** Reverse each ascending page in Flutter, which starts at the oldest rows, or replace the ascending default, which would break existing caller and cursor behavior.
- **Reversal cost:** Medium.
- **Important:** Yes; affects the shared read contract and saved cursors.
- **Chosen by:** user.

### D2: Create children without a parent revision guard

- **Choice:** Add typed host commands for the existing create methods. Keep the parent-existence and duplicate-slot checks; edit forms keep their expected revisions.
- **Rejected:** Add a parent revision to `CreateCatalogInput`; a stage or notes edit would reject an otherwise independent insertion and change a shared input.
- **Reversal cost:** Medium.
- **Important:** Yes; defines when users see a create failure.
- **Chosen by:** user.

### D3: Make Undo a guarded new selection decision

- **Choice:** The toast stores the prior target and the slot revision returned by Select. Undo selects the previous candidate again or clears an initially empty slot, using the existing clear policy. A newer slot revision defeats Undo. Resolve the prior candidate in the same slot and send its current candidate revision; the slot guard is never adopted for Undo.
- **Rejected:** Rewind history, undo an export directly, clear every first selection without a user click, or apply Undo against a newer selection.
- **Reversal cost:** Medium.
- **Important:** Yes; changes decisions and may export or clear a game file.
- **Chosen by:** user.

### D4: Use export status and preview consent from core

- **Choice:** Render feedback from the export lane's derived slot status. Use locally active call state only for a live progress display. The overwrite dialog uses the typed preview and its consent; any newer slot, target, attempt or file invalidates stale feedback or consent. No export write occurs in a widget.
- **Rejected:** Infer file state from the candidate selection, open game files by displayed path, or authorize a later attempt with an earlier preview.
- **Reversal cost:** High.
- **Important:** Yes; overwrites user data and binds an interface across changes.
- **Chosen by:** user, through the approved export feedback and edited-file design.

### D5: Read catalog overview metadata in bounded batches

- **Choice:** The core reads the displayed project or asset window in a single typed call. It groups counts and resolves selected artwork by catalog identity without opening artwork files. `godot-export` supplies the grouped export read for per-asset summaries and the project attention count. Give catalog and export reads separate unavailable states; a failed read is not zero.
- **Rejected:** Walk every asset's slots and make a decision and export call for every row on each catalog refresh. That would queue hundreds of host calls while a user is switching views or trying to save.
- **Reversal cost:** Medium.
- **Important:** Yes; binds the shared core and app-host interfaces and another M4 lane.
- **Chosen by:** user.

### D6: Suggest recently entered stages across the library

- **Choice:** Read at most the newest 50 stage decisions by audit event ID across assets and expose the first 20 distinct non-null stages. Keep free text as the input. The unique audit event column already exists (`packages/assetweave_core/lib/src/store/migrations/0005_decisions.dart:41-52`).
- **Rejected:** Hardcode the mockup stages or read only the current asset's history; neither can suggest a stage previously used on another asset.
- **Reversal cost:** Low.
- **Important:** Yes; defines which suggestions the user sees and adds a shared read.
- **Chosen by:** user.

### D7: Show the edited-file dialog only after a direct Select

- **Choice:** Auto-open for the app's current Select or Select with this reason. Blocked reject-and-replace, Undo, retry and agent decisions show a passive warning with Overwrite…; opening it is explicit.
- **Rejected:** Open a modal after every app-originated export failure due to edits. That would put another dialog after the rejection dialog or interrupt Undo.
- **Reversal cost:** Medium.
- **Important:** Yes; changes when the app interrupts a user and asks for overwrite consent.
- **Chosen by:** user.

### D8: Retain older history across a gap

- **Choice:** Keep previously loaded pages. Show only the contiguous newest range and page through a gap before rejoining the older range. Deduplicate by revision and fence reads to their original owner.
- **Rejected:** Append older pages to a disjoint refreshed first page, which hides missing decisions, or discard older pages whenever a burst exceeds one page.
- **Reversal cost:** Medium.
- **Important:** Yes; changes the history and continuation the user sees after external writes.
- **Chosen by:** user.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Workbench scope | Review, create, project overview and export feedback | Omit those surfaces or take other M4 lanes | Medium | Yes | User |
| S2 | Asset page | Slots then existing Artwork and capture | Replace artwork browse with slots | Medium | Yes | User |
| D1 | History ordering | Opt-in newest-first query, separate cursor scope | Reverse client pages or change defaults | Medium | Yes | User |
| D2 | Catalog create | Existing guarded-by-existence inserts | Parent revision prerequisite | Medium | Yes | User |
| D3 | Undo | A new selection or clear at Select's revision | Rewind or stale overwrite | Medium | Yes | User |
| D4 | Export feedback | Typed state and bound preview consent | File access or inferred state in the app | High | Yes | User |
| D5 | Overview reads | Bounded grouped core reads; export lane owns export aggregate | Per-row host fan-out | Medium | Yes | User |
| D6 | Stage suggestions | Bounded recent library stages | Fixed values or current asset only | Low | Yes | User |
| D7 | Edited-file dialog | Automatic only on a current direct Select | Modal on every blocked app export | Medium | Yes | User |
| D8 | History bursts | Retain older pages; bridge gaps on Load more | Hide gaps or discard older pages | Medium | Yes | User |

## Assumptions

- **A1:** The sibling `godot-export` design pins target editing, retry, a consent-bound preview, and derived statuses `in-sync`, `pending`, `blocked-modified`, `failed`, `stale-cleared`, and `not-connected`. The export lane also owns grouped per-asset counts and project attention for the approved overview. The asset page needs one grouped derived-status read for up to 50 slot IDs of one asset. If the merged contract offers only a per-slot read, ask the coordinator before building the asset page export column; do not make a call per row. These types are not on the rebased base. Verify the pinned and merged contracts before the export group. Depends on it: D4, D5, D7 and export feedback.
- **A2:** `godot-export` advances the catalog watermark for a completed or failed attempt, or supplies an export change signal. Verify after merge. If there is no signal, read the bounded displayed export scope and the grouped project count on the existing catalog poll cadence even when catalog data has not changed. Depends on it: refresh of export warnings and the status bar.
- **A3:** The export lane exposes or shares the actual default-name derivation for showing a new-slot hint before there is a slot ID. Verify when integrating, and ask the coordinator for the supported seam if it is absent. Do not copy the path-generation rules into Flutter. Depends on it: New slot export hint.

## Carried constraints

- **C1:** Existing ascending history cursors keep working; a cursor cannot cross orders. Kind: invariant. Destination: spec: `specs/artwork-decisions/spec.md` → Requirement: Page decisions newest first on request.
- **C2:** Asset artwork with no slot remains visible and capturable below the slot list. Kind: invariant. Destination: spec: `specs/desktop-workbench/spec.md` → Requirement: Browse project assets and asset slots.
- **C3:** Undo cannot overwrite a newer slot revision. Kind: invariant. Destination: spec: `specs/desktop-workbench/spec.md` → Requirement: Record deliberate reviews and selections.
- **C4:** Game preview bytes, displayed paths and prior confirmations are not permission to overwrite another attempt. Kind: invariant. Destination: spec: `specs/desktop-workbench/spec.md` → Requirement: Confirm before overwriting an edited game file.
- **C5:** Asset and slot creation use parent existence and, for slots, name uniqueness; a parent revision is not a create prerequisite. Kind: rejected alternative. Destination: spec: `specs/desktop-workbench/spec.md` → Requirement: Create assets and slots from the inspector.
- **C6:** Catalog summaries cannot inspect preserved artwork or derive status from game files. Kind: invariant. Destination: spec: `specs/asset-slot-catalog/spec.md` → Requirement: Read catalog overview metadata for a bounded window.
- **C7:** Keep retained decision pages out of view until a gap is filled. Kind: invariant. Destination: spec: `specs/desktop-workbench/spec.md` → Requirement: Set a human stage and inspect decision history.
- **C8:** Overview rows get counts, selection previews and export summaries from grouped reads. A refresh makes no per-row decision or export host call. Kind: rejected alternative. Destination: spec: `specs/desktop-workbench/spec.md` → Requirement: Browse project assets and asset slots.

## Diagrams

### Modules and isolate seam (T1, T4)

```mermaid
flowchart LR
  Shell --> CatalogTree[Existing catalog and capture session]
  Shell --> Media[Existing grid and viewer session]
  Shell --> Decisions[Decision drafts and status]
  Decisions --> Host[Typed app host]
  Media --> Host
  CatalogTree --> Host
  Host --> Core[Shared core]
  Core --> Catalog[SQLite]
  Core --> Game[Game folder via godot-export]
```

### Draft state (T2)

```mermaid
stateDiagram-v2
  [*] --> Editing
  Editing --> Submitting: Save or quick action
  Submitting --> Saved: Decision committed
  Submitting --> Conflict: Stale revision
  Submitting --> Editing: Known write failure
  Conflict --> Editing: Adopt and keep form draft
  Conflict --> Submitting: Adopt a safe quick action
  Conflict --> [*]: Use latest revision
  Saved --> [*]
```

### Concurrent decision (T3)

```mermaid
sequenceDiagram
  participant UI as Desktop decision UI
  participant Core as Shared core
  participant Agent as Agent process
  UI->>Core: Read viewed candidate and slot revisions
  Agent->>Core: Commit new selection
  UI->>Core: Submit reject with prior slot revision
  Core-->>UI: Conflict and current slot
  UI->>Core: Read current authority and history
  Note over UI: Keep draft; await user choice
```

## State & ownership

| State | Owner | Lifetime | Invalidation or rebuild | Authoritative copy |
|---|---|---|---|---|
| Project and tree pages, capture drafts and artwork arrivals | Existing catalog and capture sessions | Library session | Existing generation and watermark; pin a returned child until its page contains it | Core catalog; drafts in memory |
| Viewer, grid position, filter and visible pages | Existing media session and grid | Slot or saved viewer path | Existing scope generation and candidate identity | Core catalog and local navigation |
| Decision forms, pending commands and Undo | App decision state scoped to library and record IDs | Until save, cancel, expiry of the current toast, or library switch | Explicit refresh updates displayed records, not draft revisions | Draft in memory; accepted writes in core |
| Decision histories and provenance | Core decisions; app owns visible pages and presentation | Core history retained; fetched pages within active scope | Reconcile newest contiguous range on watermark, deduplicate when ranges meet, ignore obsolete loads | Typed decision rows and audit joins |
| Overview summaries | Core owns catalog aggregation; the app holds summaries for the requested pages. These summaries also feed the open tree's slot counts; no other state refreshes them | Current project or asset | Replace on refresh of the same view generation. Keep navigable rows and mark a missing or failed summary unavailable | Current typed catalog read; export counts are separate |
| Stage suggestions | Core reads history; the asset inspector holds the displayed suggestions | Open stage editor | Refresh on opening or relevant catalog change | Committed stage decisions |
| Export display and preview | Export core owns status and consent; app owns transient display | Current export query or open dialog | Re-read on the export signal in A2, drop on scope/attempt change or dismiss | Current typed export result |

## Failure & visibility

| Area | Failure | Recovery | Retry safe? | Who sees it |
|---|---|---|---|---|
| Project or asset catalog | Initial read fails, or refresh arrives after navigation | Distinguish initial failure from empty and preserve loaded rows on refresh failure; ignore stale reply | Explicit read retry | User in content pane |
| Overview or history read | One read fails while other rows are ready | Keep navigable records or readable history, report summary unavailable or a history read error, and retry the failed read | Explicit read retry | User in the matching row or inspector |
| Create form | Duplicate normalized slot, invalid input, busy or missing reply | Preserve fields; existing-slot action uses the conflict record. If the result is unknown, refresh before offering another submit | Never automatic; a fresh asset insert can duplicate an unknown prior commit | User in focused inspector alert |
| Decision write | Candidate, slot, replacement or asset revision changes | Refresh current state and history; show current value and keep the draft. Re-evaluate the selected-rejection disposition before a new submit | Explicit adoption or submit only; stale Undo cannot adopt | User in focused decision alert |
| Host lost after write | Commit result is unknown | Reopen and inspect the decision state and history before trying again | No replay | User sees the unavailable state and retained context |
| Export and preview | Destination busy, edited, disconnected, or preview not current | Present current export status separately from decision success. Retry export only; current consent is required to overwrite | Ordinary retry cannot authorize overwrite | User on slot, review, tree and status bar as specified |

## Resource bounds

| Work | Bound and behavior | Timeout | At 10x / 100x |
|---|---|---|---|
| Catalog lists and history | Use keyset pages of at most 50, request more on demand. Retain the loaded depth for the active view and discard older scopes on navigation | Existing host and SQLite behavior | Paging work scales with requested pages, not stored history |
| Overview summaries | One catalog overview call and one grouped export call per loaded page of up to 50 assets or slots in the active view. The user controls loaded depth. Each asset returns at most 24 leading slot selection previews; request only as many as fit the row. Coalesce later poll notifications into at most one follow-up. Rows waiting for a summary show loading, not zero | Existing host and SQLite behavior | At most two calls per loaded page per refresh at 1x, 10x and 100x. Counts use indexed records of the requested parents; each page returns at most 50 rows and 24 previews per row, regardless of library size |
| Artwork previews | Use the existing two-decode queue per visible surface; recycle requests for offscreen or obsolete items. A file comparison holds only the current preview and displayed selection | Existing media and export limits | Offscreen rows do not decode; an oversize or stale preview never enters the image widget |
| Stage suggestions | Read the 50 newest indexed decisions; return up to 20 distinct values | Existing host and SQLite behavior | One indexed read over the same bounded range regardless of library size |
| Writes and announcements | One pending form write for a given draft; one grouped arrival announcement timer per decision surface using the catalog scheduler | No client write timeout or automatic submit | A burst updates catalog state without one timer per arriving row |

## Flow & state gaps

1. Reuse shared project and asset selection. Activate the approved inspector form and focus Name; select and focus the committed child from its typed response, then refresh. Keep loading, failed and empty states distinct. Duplicate normalized slot names use the existing core conflict. A host exit with no reply keeps the draft marked as unknown until the parent refreshes. Preserve content drop targets and capture keyboard access. Edit notes with current project or asset revisions as shown in the approved inspector.
2. Add Decisions to candidate viewer navigation serialization without making it available for artwork-only inputs. Use the same candidate session for grid, viewer and filmstrip. Reuse thumbnail tickets, stage controls and grid back restoration. Keep the viewed artwork on placement mismatch and gate every decision entry point, including key bindings. Read slot decision by ID so an off-page selection does not disappear. Review with a reason goes through the inspector even if the state matches the last review.
3. Snapshot candidate and slot identities and revisions when creating a decision request. Guard Reject with the observed slot revision even when initially unselected so a rival selection becomes a conflict rather than silently bypassing the dialog. For replace, use the offered candidate and its revision. Show up to four current alternatives first and expand using slot paging; a late response from another scope must not change the dialog.
4. Store editor drafts keyed by record and intent rather than by widget lifetime. Reconcile history and status after a local result and the catalog watermark. Compare reported audit IDs against the scope's baseline, not a local wall clock. Initial and older pages do not trigger arrivals. If every entry in a refreshed first page is newer than the previous newest loaded revision and the page has a continuation, keep the old pages aside and show only the refreshed range. Continue from its cursor on Load more, merge ranges when they overlap, and deduplicate by revision. Revisions can skip because of unrelated edits; never infer overlap from consecutive revision numbers. If another refresh adds a second gap, retain both older ranges and continue from the newest unfilled gap. A shared focus notice presents only one Undo at a time; expiry uses `CatalogSession.schedule`. Tests inject one clock for writes, history, toast expiry, and arrival scheduling.
5. Match the current selection, target and attempt before showing completion or prompting. Observe an active app attempt without presenting a leftover ledger `writing` record as live work. Map the verified derived states in A1 to exported, pending, game file modified, failed, cleared with kept paths, and not connected, respectively. If the current clear removed files, report that rather than marking them stale. Use A2 to discover external export changes. Route Try again to export rather than Select. D7 determines which blocked results open a dialog. Use the scoped preview and send its consent only on explicit overwrite. Release bytes and consent on dismiss, failure or scope change. Render the root supplied by core.
6. Use the existing catalog indexes for the overview. The project call reads each requested asset's full slot and selection totals, first selected artwork and at most 24 leading slot selection previews. The caller requests the number that fits the row. The asset call reads the requested slot rows, their grouped candidate counts and selected artwork, and the total slot count. All fields are from the same catalog snapshot. The asset overview read is the only source of shown and hidden candidate counts for the asset page and its open tree. It replaces the tree's separate `ReadTreeCounts` refresh (`apps/assetweave_app/lib/src/media/media_session.dart:250-256,298-312`); the tree keeps showing the shown count. Never read every slot for a project just to paint its rows. No requirement in `artwork-decisions` is replaced by this change, and no migration belongs here.
7. Tests use temporary libraries and a temporary game folder when export is involved. Use event barriers for coalesced refreshes and stale replies, and assert structured outcomes such as record IDs, revisions, visibility, and error codes. No test reads design notes, examples, or other prose as a fixture.

## Mechanism ledger

| Mechanism | Build? | Reason |
|---|---|---|
| Existing watermark, paged tree, media navigation and thumbnail queue | Reuse | The same catalog and stage remain authoritative; a second watcher would duplicate reads and arrival state. |
| Bounded catalog and export overview reads | Yes | Asset and slot counts and export state cannot be inferred from loaded pages; fan-out would hold the host queue during refresh. |
| Revision and identity guards, and scoped draft state | Yes | A competing decision can commit while a dialog, form or Undo is open. |
| New catalog schema, independent app decision store, export queue or path parser | No | The current catalog and sibling export lane own durable behavior and already expose the workflow operations. |
| Second confirmation on Select or automatic overwrite | No | The approved design needs immediate Select and fresh authorization only for an edited game file. |

## Risks / trade-offs

- An agent write may complete after a local write but before its reply. Treat the captured result as evidence of that decision, not as the authoritative current slot. Use the refresh and scope fence before prompting or painting completion.
- Rules for a busy write and an unknown commit differ. Keep the draft and preserve history; never claim an outcome the host did not report.
- The default target hint is informative before create, not a path reservation. The real target can change with selected format or collisions resolved by the core.

## ADRs

- **In force:** ADR-006, ADR-008, ADR-018, ADR-023 and ADR-024, plus DESIGN §§12, 20 and 21.
- **To record during apply:** None. No change to authority, export ownership, draft persistence, pagination defaults or architecture.
