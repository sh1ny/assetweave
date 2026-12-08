# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | Desktop launch, coordination and core hosts, the wizard, registry, and config writer each have distinct responsibilities. |
| T2 State | Yes | The wizard persists incomplete first-run choices and Finish progress. |
| T3 Concurrency | Yes | Picking a folder starts asynchronous checks; changing libraries replaces the catalog host and ownership lease. |
| T4 Boundaries | Yes | The app writes a bootstrap pointer, extends settings, and sends typed work across the isolate boundary. |
| T5 Volume | Yes | A library can have more projects and saved registration targets than a single page. |
| T6 Risk | Yes | Startup must not recreate a missing library. Config writes must not target a different folder or binding after a relink. |

TIER: FULL

## Context

- `apps/assetweave_app/lib/main.dart:19-41` defers the first frame until desktop coordination decides whether to show the window. `packages/assetweave_core/lib/src/desktop_ownership.dart:31-48,68-84` checks the path, honors a held lock, prepares the catalog, and claims ownership.
- `packages/assetweave_core/lib/src/library.dart:84-115,231-245` resolves launch sources and bootstraps absent catalogs. `packages/assetweave_core/lib/src/asset_weave.dart:39-50` passes the path and canonical flag into storage open.
- `packages/assetweave_core/lib/src/library_security.dart:32-84,90-115,118-152` checks the requested and effective Windows folder and returns an advisory warning only after an accepted incomplete sync scan.
- `apps/assetweave_app/lib/src/catalog_session.dart:86-119` owns the host, settings, and initial content check. `apps/assetweave_app/lib/src/preferences.dart:17-34,53-67` loads JSON and replaces it with a flushed temporary file. It currently treats malformed JSON as empty settings.
- `packages/assetweave_core/lib/src/asset_weave.dart:105-142` exposes game and export inspection, revision-checked link and target writes, and paged targets. `packages/assetweave_core/lib/src/game_project_registry.dart:137-151,162-179` checks the folder, root, revision, and claim. `packages/assetweave_core/lib/src/store/migrations/0004_game_projects.dart:12` defaults the clear policy to `keep`.
- `packages/assetweave_core/lib/src/projects.dart:202-233` generates a fresh UUID during project creation. `packages/assetweave_core/lib/src/mutation/mutation.dart:77-87,106-128` can return an unchanged record inside the write lock without advancing the clock or adding an audit row.
- `packages/assetweave_core/lib/src/agent_config/agent_config.dart:98-107,176-235` returns registration status, not counts. It inspects without writing and rechecks bindings when changing a stale executable. `tool/release.dart:138-139` puts the executable in `mcp/bin/assetweave-mcp.exe` relative to the app distribution.
- `apps/assetweave_mcp/bin/assetweave_mcp.dart:32-41` separates the smoke path and passes the selected library to `serveMcp`. `apps/assetweave_mcp/lib/src/server.dart:10-19` resolves that path before opening the library. Wizard-generated configs already include both launch arguments (`packages/assetweave_core/lib/src/agent_config/agent_config.dart:127-136`).
- `apps/assetweave_app/windows/runner/capture_channel.cpp:90-111` already uses `IFileOpenDialog` with the app as its owner. Folder selection can reuse that dialog implementation without changing capture handling.

## Decisions

### D1: Open saved catalogs without creation

- **Choice:** Require an existing catalog for bootstrap-pointer opens, project-bound MCP launches, and desktop owned reopens. Carry this intent through coordination and core open. Preserve bootstrapping for explicit core creation, unbound MCP, and the self-test. Without an override or pointer, a legacy catalog at the default path opens as existing-only; otherwise a clean desktop launch starts setup without preparing the default folder.
- **Rejected:** Check only in the Flutter widget. MCP and a host reopen would retain the creation path, and a deletion between preview and open could still produce an empty library.
- **Reversal cost:** Low.
- **Important:** yes, startup behavior and data safety.
- **Chosen by:** user.

### D2: Separate an accepted library from unapplied choices

- **Choice:** Store the first-run draft in library settings after acceptance, including the step. Keep unapplied rerun edits in memory. Persist intent and progress before and during Finish in both modes. Open an existing library with no setup record in the workbench, resume a valid draft, and show a settings error without replacing an unreadable or malformed file. An explicit switch to a new library starts a first-run draft.
- **Rejected:** Put setup progress in the bootstrap pointer or apply game edits as each page advances. The pointer locates a library; early writes prevent Cancel and make interrupted setup harder to recover.
- **Reversal cost:** Medium.
- **Important:** yes, defines durable setup and cancellation behavior.
- **Chosen by:** user, approved design note §§ Flow and Re-running from the app.

### D3: Replay Finish at committed boundaries

- **Choice:** Reserve a UUID in settings before the first create. Add a desktop-only creation method with that UUID, using the existing audited create. Inside the write transaction, return an exact replay at revision 1 without an audit advance. Refuse an existing different or modified row. On Start over after a partial Finish, keep an already-created project selected. Use the existing registry and writer for Finish.
- **Rejected:** Remember the ID only after the create returns. A crash between catalog commit and settings publication would create a duplicate on resume. Matching by display name is also unsafe because names need not be unique.
- **Reversal cost:** Low.
- **Important:** yes, the creation replay and partial recovery behavior become a contract.
- **Chosen by:** user, the approved resume behavior and round 1 decision. The UUID is the implementation of that decision.

### D4: Keep repair in the existing workbench

- **Choice:** Scan saved targets on library open. Show stale targets with Repair and Dismiss in the workbench banner, and show failures there. Check for a usable bundled executable before offering repair or writing agent files, and check again on Repair. On the Agents page, state that unrelated entries stay as they are without counting them. Deselecting a client does not remove its config or target.
- **Rejected:** Write on startup, add a repair view, or expose config-file internals to the wizard for the count.
- **Reversal cost:** Low.
- **Important:** yes, defines startup behavior and visible controls.
- **Chosen by:** user.

### D5: Switch library state only after a successful open

- **Choice:** Create a new library session for a switch and keep the old one until the new session opens and the pointer publishes. Block a switch during capture, Finish, or repair. A failed switch or claim against another owner leaves the current window and pointer intact. A successful switch clears library-scoped UI state and runs startup checks for the new session.
- **Rejected:** Retarget the current host or release the old lease before the new open. Either makes library-scoped drafts or recovery results cross into another library, or loses the working session on failure.
- **Reversal cost:** Low.
- **Important:** yes, determines switch behavior and the visible failure path.
- **Chosen by:** user, approved design and round 1 decision.

### D6: Keep reruns tied to the selected project

- **Choice:** Prefill the selected project's link, export root, and saved registration choices. Its chip starts an explicit relink; other existing projects can be selected only if unlinked. An already claimed folder still goes through the registry's normal ownership check.
- **Rejected:** Pick the last project from the settings file or silently replace a link when the picker selects another project. The workbench selection defines the rerun target, and replacing a link requires consent and its current revision.
- **Reversal cost:** Low.
- **Important:** yes, defines who owns edits in a rerun.
- **Chosen by:** user, round 1 decision.

### D7: Count existing projects with a read-only SQLite connection

- **Choice:** Use SQLite's normal read-only access for the existing-library count. SQLite can manage WAL and shared-memory sidecars for that read. Do not initialize a catalog, change its contents, or write AssetWeave metadata during preview.
- **Rejected:** Open the catalog as immutable or count only the main file. A live or uncheckpointed WAL can contain committed projects absent from that file.
- **Reversal cost:** Low.
- **Important:** yes, defines the writes permitted during preview.
- **Chosen by:** user, round 1 decision.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | M2 scope | Ship the wizard, header status, and startup repair with the merged dependencies | Move registry operations into setup or ship export actions | Low | yes | user |
| S2 | Remove exports on clear | Hide the control until M4; use the existing policy | Add a registry setter now | Low | yes | user |
| D1 | Saved catalog | Existing-only for pointer resolution, owned reopen, and project-bound MCP | Flutter-only check | Low | yes | user |
| D2 | Draft | Library settings for first run and active Finish; memory before Finish for reruns | Draft in pointer or page-by-page game writes | Medium | yes | user |
| D3 | Replay | Reserve ID first, refuse changed rows, retain a committed project on Start over | Record after create or match by name | Low | yes | user |
| D4 | Repair | Explicit action and outcomes in the workbench banner; usable executable required | Automatic writes or new view | Low | yes | user |
| D5 | Library switch | Move to a fresh session only after a successful open and pointer publish | Retarget the current session | Low | yes | user |
| D6 | Rerun target | Prefill selected project; replace its link only on explicit relink | Infer a project or replace another link | Low | yes | user |
| D7 | Preview count | Normal read-only SQLite snapshot with SQLite-managed sidecars | Immutable or main-file-only reader | Low | yes | user |

## Assumptions

- **A1:** The native Windows folder picker supports a starting directory and reports cancellation separately from a selection. The new folder mode is not wired yet; verify both in the packaged app. Depends on the Library, Game project, and Export pages.

## Carried constraints

- **C1:** A pointer does not authorize creation. Kind: invariant. Destination: spec: specs/library-storage/spec.md → Requirement: Resolve the library path.
- **C2:** Quitting before accepting a library or discarding an unapplied Settings draft causes no setup writes. Kind: invariant. Destination: spec: specs/desktop-setup/spec.md → Requirement: Enter and leave setup without unrequested writes.
- **C3:** Resume cannot duplicate a catalog project or claim to undo successful work. Kind: invariant. Destination: spec: specs/desktop-setup/spec.md → Requirement: Resume an accepted library's setup.
- **C4:** Repair is opt-in and does not recreate or retarget entries. Kind: invariant. Destination: spec: specs/desktop-workbench/spec.md → Requirement: Offer explicit repair for stale agent registrations.
- **C5:** The export clear policy has no setup control before M4. Kind: deliberate gap. Destination: spec: specs/desktop-setup/spec.md → Requirement: Choose a game connection and export root.
- **C6:** A project-bound MCP launch does not authorize creation, even with an explicit path. Kind: invariant. Destination: spec: specs/mcp-stdio/spec.md → Requirement: Open the selected library for the agent.
- **C7:** Setup never applies an unconfirmed relink. Kind: invariant. Destination: spec: specs/desktop-setup/spec.md → Requirement: Choose a game connection and export root.
- **C8:** A library switch cannot drop an active capture, Finish, or repair. Kind: invariant. Destination: spec: specs/desktop-setup/spec.md → Requirement: Enter and leave setup without unrequested writes.
- **C9:** A preview may use normal SQLite sidecars but not change catalog data, create a catalog, or write AssetWeave metadata. Kind: invariant. Destination: spec: specs/desktop-setup/spec.md → Requirement: Preview and commit a library selection.

## Diagrams (FULL)

### T1: Component responsibilities

```mermaid
flowchart LR
  Window --> Setup
  Window --> Workbench
  Setup --> Session
  Workbench --> Session
  Session --> Coordination
  Session --> Host
  Host --> Registry
  Host --> Writer
  Session --> Settings
```

### T2: App startup and setup

```mermaid
stateDiagram-v2
  [*] --> Resolve
  Resolve --> Welcome: no configured library
  Resolve --> Unavailable: refused
  Resolve --> Open: configured
  Welcome --> Open: accept library
  Unavailable --> Resolve: Check again
  Unavailable --> Open: select another library in setup
  Open --> Wizard: first acceptance or saved draft
  Open --> Workbench: setup complete or no draft
  Workbench --> Wizard: Run setup or Connect
  Wizard --> Workbench: Open AssetWeave or discard rerun
```

### T3: Finish and restart

```mermaid
sequenceDiagram
  participant UI as Wizard
  participant S as Settings
  participant H as Core host
  UI->>S: Save Finish intent and new project UUID if needed
  UI->>H: Create or get reserved project
  H-->>UI: Project record
  UI->>H: Save link at expected revision
  UI->>S: Record saved link and revision
  UI->>H: Register selected configs
  UI->>S: Record registration revision and successful file outcomes
  UI->>H: Save successful targets
  UI->>S: Record results and mark setup complete
```

### T4: Startup repair boundary

```mermaid
flowchart LR
  Targets[Registry page] --> Inspect[Writer inspection]
  Inspect -->|stale| Banner
  Banner -->|Repair| Check[Re-read link and target]
  Check -->|still selected| Repair[Writer rechecks binding and repairs]
  Repair --> Banner
```

## State & Ownership (FULL)

| State | Owner | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Selected library | Desktop launch and setup controller | Across launches | Explicit switch or outside edit | Bootstrap pointer, subject to override precedence |
| Desktop ownership | Coordination isolate | While attached to a library | Close old host before releasing old lease | Kernel lock |
| First-run draft, settings, last open | Shared settings writer in the catalog session | Library lifetime | Atomic replacement, preserving unrelated fields | Per-library `settings.json` |
| Unapplied rerun changes and picker results | Wizard controller | Wizard lifetime | Discard, changed input, or library switch | Memory |
| Project, link, and config targets | Respective core mutations | Library lifetime | Explicit audited writes | SQLite |
| Config and note bytes | Core writer for AssetWeave sections; user for other data | Game-folder lifetime | Re-read each file before write | Config and note files |
| Connection status and repair candidates | Current catalog host and workbench controller | One observation or startup scan | Refresh on focus or selection; discard on library change | Fresh filesystem observation and current target |

## Failure & Visibility (FULL)

| Component | Failure | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Startup or library switch | Refused path, busy catalog, active work, or another owner | Keep the current window and pointer on a failed switch or wizard claim. A configured initial launch still hands off without showing a window | Yes, explicit retry | Desktop user or focus recipient |
| Pointer or settings publish | A file cannot be saved | Keep prior bytes. Adoption can retry against the valid catalog without recreating it; do not report the step as saved | Yes | Wizard user |
| Preview | Selection changes while a check runs | Ignore a reply that no longer belongs to the selected input | Yes | Wizard user sees only the current result |
| Project or link | Missing project, duplicate claim, stale revision, or interruption | Keep the draft and completed project ID. Reconcile current state before retrying; do not write configs against an unconfirmed link | Yes after the relevant fix or explicit relink | Wizard user |
| Agent files | Invalid or unwritable file, or unusable bundled MCP executable | Keep independent file outcomes; refuse new agent writes without a usable executable | Yes, writer rechecks each file | Wizard user |
| Repair | Disconnected or changed link, missing or rebound config | Leave ineligible files untouched and show the affected result | Yes after the user fixes the cause | Workbench user |

## Resource Bounds (FULL)

| Work | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Folder preview | One active check per picker and one current result | Do not queue obsolete checks; discard late results | Existing filesystem and storage bounds | No scan of game contents |
| Existing-library preview | One directory-entry check for an uninitialized folder; one SQLite probe and count for an existing catalog | Never materialize projects just to count them or open a writable catalog | Existing SQLite startup bounds | Count work can scale with rows; it stays off the UI isolate |
| Setup draft | One selected library, one game, one root, four clients, and two note outcomes | Replace choices rather than append attempts | None | Fixed record count; reuse existing name and path bounds |
| Project picker and target reads | Existing keyset pages of at most 50 | Fetch another page on demand or as a scan advances | Existing core bounds | No eager catalog projection into the widget tree |
| Finish and repair writes | One Finish or repair action at a time; each file uses writer bounds | Disable repeated activation while active | Existing writer and SQLite bounds | More registrations cost more startup work; read one page at a time and retain only actionable outcomes |

## Flow & State Gaps (FULL)

- Validate candidates off the UI isolate. Return rule states from the core check, not by comparing message text. After resolving the safe folder, distinguish a missing or empty library, unrelated files, an existing catalog, an upgradeable catalog, and a refusal. Preview uses the existing read-only schema probe and a count in one read snapshot. On confirmation, run the real open and show that an old catalog will be upgraded before the user commits.
- Open and claim the new library before committing a switch. Publish the new pointer after initializing or reading the new library's settings. If any step fails or ownership is elsewhere, dispose the candidate host and lease, and keep the prior session. If the switch succeeds, replace the entire catalog session and close the old host before releasing its lease. Do not start a switch while capture, Finish, or repair is active.
- If settings exist but fail to decode as a valid object or contain an invalid setup record, show the error and do not write to that file. Keep preference and wizard updates in one serialized writer. Store the current first-run step and accepted choices atomically, and persist Finish intent in both modes before the project write. An interrupted Finish uses the existing progress or Done area with copy that describes the writes already made.
- Reuse registry preview and expected revision. Persist the previous link revision and requested folder/root before saving. On retry after an interrupted link save, accept only the exact desired link at the previous unchanged revision or its single expected advance. Otherwise report conflict. Resolve a duplicate's `current.projectId` through the catalog to get the owning project's name, with the ID available if the name cannot be read. Before a user switches away from a partial Finish, keep any committed project in the draft; apply the same check on Start over.
- Call the native folder picker from the UI; send the answer to the host. A picker cancellation does not replace a prior selection. Use the game folder as the initial export picker directory; the registry, not the picker, enforces confinement.
- Use the existing agent request and note API. After confirming the bundled executable is a regular file, record file outcomes. Save only `written` and `alreadyPresent` targets in a batch at the link revision used for registration. A target save that changes targets advances the link revision by one. Persist the registration revision and successful file outcomes before the target save. On retry, if the current link has the recorded identity, folder and root at that revision or exactly one higher, and its saved targets already include every successful client at the requested scope, treat the target save as complete and add no revision. If the link is unchanged at the recorded revision but the targets are not saved yet, submit the recorded batch. A different link or an unexpected revision is a conflict. If the app exits after file publication but before settings records the result, the writer can confirm unchanged files as `alreadyPresent`. Leave deselected clients alone. The Antigravity row uses the location now documented in DESIGN §19.2.
- On startup, enumerate only saved targets. Do not inspect a disconnected path for project-scope registration or follow a newly redirected folder. Repair only targets in the offer, after re-reading the current link and registration target and checking the executable again. The writer still checks the binding in the file. Dismiss does not save or change a config.
- Test the restart gaps with explicit barriers after the project commit, after the link commit, and after the agent-target commit, before each result is saved to settings. Use the existing agent publication hook where a test needs a file-publish failure. Use one injected clock and temporary locations.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why | Evidence that would change the call |
|---|---|---|---|
| Existing-only intent in core | Yes | A pointer, project-bound MCP launch, or retained app lease must never create a replacement catalog | An approved explicit recovery workflow with a separate create action |
| Flush and replace pointer and settings | Yes | A crash must not truncate the only durable draft or library selection | A single durable settings store could replace the file publisher |
| Saved project UUID and Finish outcomes | Yes | Catalog and settings cannot commit together | A future single-transaction draft store |
| Automatic repair or guessed replacement folders | No | The wizard cannot infer authority to edit an agent file or choose another checkout | An approved change to ownership or repair behavior |
| Export directory or file deletion | No | M4 owns export and the clear policy | M4 export requirements |

## Risks / Trade-offs

- A shutdown after successful file publication but before settings publication can repeat inspection. Use the writer's idempotence; do not delete the file or re-register an already recorded success.
- File status can change after the app checks it. Validate every selected path during actual use and leave repair binding checks in the writer.
- This change does not add a background filesystem watcher for game folders. Refresh status when the workbench opens, gains focus, or changes project or link.

## ADRs

- **In force:** ADR-003, ADR-004, ADR-005, ADR-010, ADR-012, ADR-016, ADR-017, ADR-021, ADR-024, ADR-025, ADR-026, ADR-028, ADR-030.
- **To record during apply:** Update DESIGN §9.2, §19.1, and §21.2 for existing-only opens, setup resume, and connected/disconnected status. No existing ADR changes. The wizard adds no migration or new MCP tool contract.
