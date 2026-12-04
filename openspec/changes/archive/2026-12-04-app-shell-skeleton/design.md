# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | The placeholder (`apps/assetweave_app/lib/main.dart:4-10`) gains a shell, preferences and a core host. |
| T2 State | Yes | The shell owns selection and draft; the app persists UI choices as set out in `DESIGN.md:72-80`. |
| T3 Concurrency | Yes | The app core runs outside the Flutter isolate (`packages/assetweave_core/lib/src/library.dart:124-126`); the watcher observes commits from another process. |
| T4 Boundaries | Yes | The cursor's current project identity and key are defined in `packages/assetweave_core/lib/src/projects.dart:264-277`. |
| T5 Volume | Yes | Catalog size can grow past one page (`packages/assetweave_core/lib/src/projects.dart:283-296`). |
| T6 Risk | No | Creation uses the existing transaction; the app adds no destructive catalog operation. |

TIER: FULL

## Context

See [proposal.md](proposal.md). The app and agent use the library resolution order in `packages/assetweave_core/lib/src/library.dart:76-108`. Existing name and notes rules live in `packages/assetweave_core/lib/src/projects.dart:391-410`; creation goes through `ProjectCatalog.create` (`packages/assetweave_core/lib/src/projects.dart:176-207`). MCP `catalog_projects` dispatches through the shared catalog registration (`packages/assetweave_core/lib/src/catalog_operations.dart:25-32`). ADR-022 sets the app toolkit and ADR-024 sets write-surviving paging (`DESIGN.md:737-758,774-809`). M1 has not shipped its first zip (ROADMAP.md:134-143), so ADR-026's shipped-migration rule (`DESIGN.md:824-831`) permits updating the pre-release index in migration 1. Existing schema-v1 catalogs retain their old index and return the new order even without the expression index.

## Decisions

### D1: Build the approved responsive shell

- **Choice:** Keep the native Windows title bar. Use the approved pane sizes, compact right overlay, in-pane form, keyboard behavior and placeholder areas. The visual reference is `docs/design/app-shell/mockup.html`; the mockup harness is not part of the app.
- **Rejected:** A custom title bar or a modal create form; both change the approved window and focus interaction.
- **Reversal cost:** Low, while M1 has no router.
- **Important:** Yes, user-facing behavior.
- **Chosen by:** user.

### D2: Keep preferences in the library settings file

- **Choice:** Store the theme mode and any explicit stage choice independently in `<library>/settings.json`, the app's settings file in `DESIGN.md:202,896`. Do not read or write the settings file until the core has opened that library. Before it opens, use Follow Windows and the matching checker unless the user picks a choice in this session.
- **Rejected:** Store preferences next to the library pointer or in SQLite. An app-wide file would mix preferences for different libraries; SQLite writes would change history for a presentation choice.
- **Reversal cost:** Low; only two local choices, no public configuration format.
- **Important:** Yes, persistence and defaults.
- **Chosen by:** user, item 314.

### D3: Make core order authoritative

- **Choice:** Use SQLite `(lower(name), name, id)` for the index, query and cursor boundary. Encode original name and ID; SQLite recomputes `lower(?)` from that name. Change the project query identity to reject old binary-order cursors. Keep cursor v2, history identity, project data, and schema version unchanged. Before a filesystem probe or migration, `Library.open` checks compile options and tests `lower(char(192)) = char(192)` on an in-memory connection. Reject `ENABLE_ICU` or a failed check with the existing unsupported-engine `SERVICE_UNAVAILABLE`. The core comparator compares the A–Z-folded name, original name, and ID, in that order. It compares each by Unicode scalar value, as UTF-8 `BINARY` does. Test its order against SQLite using `éA`/`éa`, names on both sides of the U+FFFF/U+10000 boundary, and exact duplicates.
- **Rejected:** Sort only the received page in Flutter; this disagrees with MCP and breaks navigation across page boundaries. A locale-specific order would also change cursor semantics with machine settings.
- **Reversal cost:** Medium; a new ordering needs a new cursor identity and, after release, a numbered index migration.
- **Important:** Yes, shared order and cursor contract.
- **Chosen by:** user.

### D4: Refresh without a transaction between polls

- **Choice:** Follow `DESIGN.md:1010-1024`. After opening and migrating the catalog, the host isolate opens a core `ChangeWatcher` on it. The watcher uses `OpenMode.readOnly` with the same `busy_timeout=5000` and `trusted_schema=OFF` settings. It baselines `data_version` before the audit watermark; `poll()` reads `data_version` then the watermark if needed and reports only a moved watermark. Hold no transaction between ticks. The host closes both connections. Keep SQLite and library resolution off the Flutter isolate.
- **Rejected:** Opening a fresh connection per poll loses the per-connection `data_version` baseline; a directory watcher cannot identify committed catalog changes.
- **Reversal cost:** Low; the app owns timing and consume-side state.
- **Important:** No, implements the existing RT-8 and isolate decisions.
- **Chosen by:** agent.

### D5: Use creation audit IDs to detect arrivals

- **Choice:** A host-only core lookup takes a previous watermark and a batch of at most 50 project IDs. It returns IDs whose revision-1 `audit_event_id` exceeds the watermark. This event ID exists in `packages/assetweave_core/lib/src/store/migrations/0001_v1.dart:48-55`. No change to public project records or MCP schemas. Apply the first-page and prior-visible-ID rules below.
- **Rejected:** Use a wall-clock timestamp or send the ID in every public project record. Clocks on successive writes can disagree; MCP consumers do not need this field.
- **Reversal cost:** Low; only the Flutter adapter uses the lookup.
- **Important:** Yes, which rows trigger an announcement.
- **Chosen by:** user, item 314.

### D6: Warn when a save outcome is unknown

- **Choice:** If the host exits mid-save, keep the draft, reopen only on Try again, and show “The project may have been created. Check the list before saving again.” Do not resubmit.
- **Rejected:** Use the busy-write failure message, which says nothing changed. The host can exit after SQLite commits and before it sends its reply.
- **Reversal cost:** Low; no persisted recovery state.
- **Important:** Yes, duplicate creates are valid and can otherwise conceal an accidental repeat.
- **Chosen by:** user, item 314.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | M1 scope | Approved shell and project workflows | Later screens and packaging | Low | Yes | user |
| S2 | Shared project order | `(lower(name), name, id)` | Binary or app-only order | Medium | Yes | user |
| S3 | Visual and preference choices | Approved tokens, independent backdrop, toolbar theme, no actor label | Prototype tokens, theme-bound backdrops, no picker, actor label | Low | Yes | user |
| D1 | Workbench layout | Native chrome and approved panes | Custom chrome and modal create | Low | Yes | user |
| D2 | Preferences | Independent choices in `<library>/settings.json` | App-wide settings or SQLite writes | Low | Yes | user |
| D3 | Cursor | New project query identity, unchanged common envelope | App-only or locale order | Medium | Yes | user |
| D4 | Watcher | Read-only connection and watermark | Directory watcher or reconnect per tick | Low | No | agent |
| D5 | Arrivals | Core-only revision-1 audit lookup | Wall-clock comparison or new MCP field | Low | Yes | user |
| D6 | Unknown save outcome | Keep draft and warn before another submit | Treat a lost reply as a rolled-back save | Low | Yes | user |

## Assumptions

None.

## Carried constraints

- **C1:** Later areas look as in the mockup but do not perform asset, review, export, or game connection operations. Kind: deliberate gap. Destination: spec: specs/desktop-workbench/spec.md → Requirement: Lay out the Windows workbench.
- **C2:** Settings and stage choices do not write catalog history; explicit backdrops do not track the app palette. Kind: invariant. Destination: spec: specs/desktop-workbench/spec.md → Requirement: Apply theme and stage choices independently.
- **C3:** Creation reuses core validation, keeps drafts on errors, and does not retry writes automatically. Kind: invariant. Destination: spec: specs/desktop-workbench/spec.md → Requirement: Create a project in the content pane.
- **C4:** Refresh keeps identity selection and drafts and does not attach an actor to list rows. Kind: invariant. Destination: spec: specs/desktop-workbench/spec.md → Requirement: Refresh projects after an external write.
- **C5:** SQLite project order is authoritative, and pre-change project cursors fail rather than page at the wrong boundary. Kind: invariant. Destination: spec: specs/project-catalog/spec.md → Requirement: Page through projects and project history.
- **C6:** Writes cannot expire project and history cursors; only history uses an immutable order. Kind: invariant. Destination: spec: specs/project-catalog/spec.md → Requirement: Continue paging across writes.
- **C7:** The app may not report rollback if it loses the result of a create. Kind: invariant. Destination: spec: specs/desktop-workbench/spec.md → Requirement: Create a project in the content pane.
- **C8:** Creation audit lookup stays in the core host and never changes the MCP record. Kind: invariant. Destination: doc comment: packages/assetweave_core/lib/src/asset_weave.dart AssetWeave.projectsCreatedAfter.

## Diagrams

```mermaid
flowchart LR
  Shell --> Host[Core host isolate]
  Host --> Core[AssetWeave]
  Host --> Watch[Read-only watcher]
  Core --> SQLite
  Watch --> SQLite
  MCP --> SQLite
  Shell --> Preferences
```

```mermaid
stateDiagram-v2
  [*] --> Opening
  Opening --> Ready: Library and initial page open
  Opening --> Unavailable: Read fails
  Unavailable --> Opening: Retry
  Ready --> Refreshing: Watermark moves
  Refreshing --> Ready: Publish refreshed page window
  Refreshing --> Busy: Read fails, retain prior view
  Busy --> Refreshing: Next tick
  Ready --> HostExited: Host terminates
  Refreshing --> HostExited: Host terminates
  Busy --> HostExited: Host terminates
  HostExited --> Unavailable: Fail pending reads and warn on pending write
```

```mermaid
sequenceDiagram
  participant Agent
  participant Catalog
  participant Watcher
  participant Shell
  Agent->>Catalog: Commit project and watermark
  Shell->>Watcher: Poll
  Watcher->>Catalog: Read data_version then watermark
  Watcher-->>Shell: New watermark
  Shell->>Catalog: Reread loaded window and selection through host
  Catalog-->>Shell: Rows in core order
  Shell->>Shell: Mark arrivals, retain draft and selection
```

```mermaid
flowchart LR
  Position[SQLite sort position] --> Cursor[Project cursor: identity and key]
  Cursor --> Page[Strictly greater tuple on next page]
  Page --> App[Flutter project rows]
  Page --> MCP[Catalog tool result]
```

## State & Ownership

| State | Owner | Lifetime | Invalidation / rebuild | Authority |
|---|---|---|---|---|
| Project and watermark | Core mutation | Library lifetime | SQLite transaction | Catalog |
| `ChangeWatcher`, observed data version and watermark | Core host isolate | One open library | Close on teardown; take a new baseline on open | Dedicated read connection |
| Creation audit lookup | Core catalog | One host request | No cache; read immutable revision 1 | `project_revisions.audit_event_id` |
| Loaded rows, first-page watermark, generation, visible and local-create IDs, tail cursor and selected detail | Workbench session | Window lifetime | Replace the loaded page window after a successful refresh. Retire a local-create ID after the first successful refresh issued after its reply. | Catalog snapshot per page |
| Selection, draft, arrivals and inspector state | Workbench session | Window lifetime | Only direct selection/create changes the selected ID; closing or successfully submitting clears the draft | Workbench |
| Theme mode and optional backdrop | App preference owner | Across launches | Latest user choice wins; serial writes | Local preferences |

## Failure & Visibility

| Component | Failure | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Library open | No usable catalog or lock is busy | Show unavailable view and allow explicit retry. Retry a busy open at the current watcher cadence while it remains busy. | Read/open only | User |
| Poll or refresh | A read fails after a library has opened | Retain existing rows and draft; keep failed refresh pending and retry on the next tick | Yes, read only | User |
| Load more | Busy or storage error | Keep rows and continuation, show an inline alert, and retry only on request | Yes, read only | User |
| Load more | `INVALID_REQUEST` cursor | Reload from the first page (DESIGN §6.2) | Yes, read only | User |
| Create | Validation or storage failure | Map issues to their fields or show a save alert. Restore focus to the first invalid field. Save again only on request | Not automatic | User |
| Host | Isolate exits unexpectedly | Fail pending reads and reopen only on Try again. If a create was pending, keep the draft and warn that the project may have been created. | Reads only | User |
| Preferences | File unavailable or cannot be saved | Missing or invalid settings default independently. Apply choices immediately before open without a settings alert; report saves that fail after the file is available. | Next user choice | User |

## Resource Bounds

| Resource | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Catalog page and creation lookup | 50 rows or IDs per request | Load more on demand. A refresh reads at most the requested page depth, plus one selected detail. | Core SQLite policy | Work grows with the number of loaded pages, not the number of projects in the catalog |
| Project row projection | Loaded pages plus a just-created selected row if it falls beyond the loaded page window | Deduplicate by ID when paging catches up; no unbounded prefetch to find the created row | None | List renders only visible rows |
| Poll | One in flight, scheduled at the intervals in `DESIGN.md:301` | Skip overlap; a fresh snapshot after the current read sees coalesced writes | Core SQLite policy | Unchanged catalog polls do not read project rows |
| Form and save | One draft; one write in flight | Core limits apply to input; disable duplicate submits until the result | Core SQLite policy | No additional queued writes |
| Preference writes | One in flight and latest pending choice | Coalesce intermediate choices | OS file operation | Constant size |
| Host work | One active list or write operation, one coalesced poll, one selected-detail request for the latest selection | Do not stack duplicate create or Load more requests. Apply typed replies only to their active view. | Core SQLite policy | No polling backlog |

## Flow & State Gaps

- Take the watcher baseline before reading the initial page. Read `data_version` before the watermark and update the remembered values only when the reads succeed. A pragma change without a new audited watermark is not an arrival. Start and stop polling with the host's lifetime; a failed refresh stays pending even if the next poll observes no new watermark.
- Send create, refresh, Load more and selected-detail reads to one FIFO host. The UI applies each list or write result before issuing the next list or write request. Each replaced page window advances its generation. Drop a Load more response from an older generation without appending or retrying it. Only apply a detail response if it matches the current selected ID and request generation. One host refresh request steps from the first page up to the loaded depth with fresh cursors, and reads the selected record by ID even if it is outside those pages. Keep the prior list on refresh failure and preserve the scroll anchor after insertions above it.
- Only a successful refresh replaces the displayed watermark with that refresh's **first** page watermark. Compare each new visible ID's creation audit ID against the prior displayed watermark. Announce it only if its creation audit ID is greater, it was not visible before the refresh, and it is not a local create. Load more adds IDs to the visible set without advancing the watermark or announcing them. A commit between page reads can then arrive on the current refresh or the next. If a prior page already displayed the ID, do not announce it again.
- Select the record returned by a successful local create and announce the creation once. Merge that row into the displayed rows using the core comparator if its actual page is not loaded. Reapply the merge after loading or refreshing pages while the row is selected and outside the loaded pages. Do not use the inserted row as the continuation boundary. Keep an existing draft if Ctrl+N refocuses its Name field or the user selects a project row to see its details.
- A preference picked before the settings read for this open applies immediately in memory. It takes precedence over that file's value for the same preference, and the app saves it once the library opens. Reopen applies the same rule. Do not show a save alert merely because the library has not opened. A choice for one preference does not overwrite the other. The unset backdrop resolves against theme brightness; an explicit backdrop does not. When writing settings, retain unknown keys and replace the file by renaming a temporary file in the same directory. Separate app instances are last writer wins.
- Keep the form and focus outside the responsive inspector branch. At Compact the overlay closes with Escape and returns focus to the toolbar. Breakpoint changes do not clear project state.

### Test seams

The UI isolate owns the clock used for UI timestamps and the timer scheduler. Watcher cadence, busy-open retries, status times and arrival hold and fade use that scheduler, which is a constructor input. Widget and integration tests inject a manual scheduler that never fires on its own, and trigger each poll, busy-open retry and arrival timeout with an explicit tick, including inside `tester.runAsync`. No test waits for the 500 ms or 5 s cadence. The host starts no timers; it polls only on a `Poll` request. The app uses one typed `CoreHost` request/reply interface, backed by the spawned isolate in production and an in-isolate host for widget tests. The in-isolate host passes the same injected clock to `AssetWeave.open`. Integration tests pass a fixed host clock as an isolate startup input. They never compare host or MCP child timestamps with the UI clock or with real time.

Inject the library location and isolate startup inputs; tests create preferences only under a private temporary library. Await host replies, completed preferences writes, and child exit. Use `tester.runAsync` if a widget test awaits actual I/O. For the cross-process watcher test, await the MCP create reply, invoke a poll directly, and assert the emitted watermark and the refreshed rows' IDs, names and order, not child timestamps or date text derived from them. Use a generous real-time hang guard only; do not retry failed tests or writes.

## Mechanism Ledger

| Mechanism | Built? | Why | Evidence that would change the call |
|---|---|---|---|
| Dedicated read-only probe | Yes | Detects catalog commits without observing uncommitted changes or coupling to the UI's connection. | A reliable cross-process commit stream that replaces polling. |
| App-side SQL and resorting pages | No | The cursor and view must share the core's ordering. Only the core comparator is used to place the one locally created row if necessary. | None for M1. |
| Arrival check with audit creation watermark | Yes | A renamed old row can otherwise look like a new project; two processes may have different clocks. | A durable catalog change feed replacing the existing audit read. |
| Bounded reload of the loaded window | Yes | Replacing only the first page after an insertion can lose the former boundary project between pages or duplicate it. | A stable cursor window invalidation primitive with equivalent guarantees. |
| App router or game status connection | No | Only the project list and selection exist in M1. | The relevant M2 or M3 change. |

## Risks / Trade-offs

- A catalog page is a snapshot, not a snapshot of every loaded page taken together. Concurrent renames can cross a page boundary; deduplicate by ID and allow the next watcher refresh to reconcile. Never retain a SQLite read transaction between UI requests.
- Theme colors and layout dimensions have an approved source. Verify the Flutter mapping and capture both themes on Windows when local work is permitted.

## ADRs

- **In force:** ADR-022 (Flutter dependencies), ADR-024 (cursors survive writes), ADR-025 and ADR-026 (numbered compiled migrations and shipped upgrade support).
- **To record during apply:** document the project-specific query order and cursor identity as an extension of ADR-024, including its Consequences bullet. Update the index listing (DESIGN §10), the mutable-name warning and project order table (§11.4), ROADMAP CAT-1 and the approved design note's description of project order and the loaded-window refresh. Amend DESIGN §21.3 and ROADMAP UI-130 to name the approved tokens. Preserve the settings file location in DESIGN §3, §4 and §9.1.
