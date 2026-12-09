# Export design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | The core facade owns decision, capture, media, and game registry modules (`packages/assetweave_core/lib/src/asset_weave.dart:59-86`). The exporter uses their records and returns results through the desktop host. |
| T2 State | Yes | The game link already includes an export root and clear policy (`packages/assetweave_core/lib/src/game_project_registry.dart:31-41`). Targets, reservations, and export history are new persisted state. |
| T3 Concurrency | Yes | `MutationEngine` runs locked checks before writes (`packages/assetweave_core/lib/src/mutation/mutation.dart:82-86`). The export must run after that transaction and coordinate two processes. |
| T4 Boundaries | Yes | The migration list ends at schema 5 (`packages/assetweave_core/lib/src/library.dart:215`). The new schema, desktop result types, and game filesystem all change. |
| T5 Volume | Yes | Artwork can have multiple original members (`packages/assetweave_core/lib/src/capture/artifact_catalog.dart:239-255`). Attempts also accumulate over the life of a slot. |
| T6 Risk | Yes | The registry's validation provides no later write authority (`packages/assetweave_core/lib/src/game_project_registry.dart:108-110`). Export must enforce the destination and preserve human edits itself. |

TIER: FULL

## Context

Scope and milestone checks are in `proposal.md`. The committed decision already returns its typed selection record and audit ID (`openspec/changes/archive/2026-12-09-review-and-selection/design.md:49-55`). A game link can retain its ID while its canonical folder or export root changes (`packages/assetweave_core/lib/src/game_project_registry.dart:148-168,192-205`). The existing registry checks the saved folder but does not confer write authority. Original registration holds the SHA-256, byte count and media type per member, and the content module reconciles the descriptor against those values (`packages/assetweave_core/lib/src/capture/artifact_catalog.dart:30-60,239-255`). `ContentStore` already hashes the bytes read from the same file handle (`packages/assetweave_core/lib/src/content/content_store.dart:482-500`). Existing coordination files are empty and confer ownership through an OS byte lock (`packages/assetweave_core/lib/src/coordination_lock.dart:60-74`).

## Decisions

### D1: Commit the decision before publishing its files

- **Choice:** `AssetWeave.selectCandidate` returns `Future<SelectionResult>` and `AssetWeave.reviewCandidate` returns `Future<ReviewResult>`. The existing `DecisionCommand<T>` family still carries `SelectionResult` and `ReviewResult`; `run` returns `FutureOr<T>`. The database commits before the future waits for any export lease. Re-read the current selection under the slot lease, and record its audit ID if a newer selection overtakes the trigger. Return an outcome with the durable decision, including `pending` at the lease deadline. The result field is null with no link or no selection write; a status read without a link returns `not-connected`.
- **Rejected:** Export in the decision transaction or from a listener. The transaction would hold the database writer through file I/O, and a listener could miss a decision while the app is closed and cannot return its outcome.
- **Reversal cost:** Medium.
- **Important:** Yes. Both future adapters depend on the result contract.
- **Chosen by:** user, through DESIGN §§12 and 20 and the archived decision handoff.

### D2: Keep reservations and recovery in SQLite

- **Choice:** Persist the current target, destination claims, immutable attempts and their selection audit references. Use canonical Windows destinations, including claims under nested links. Within the current game-folder ownership epoch, use the last success and unfinished intents for ownership. Keep planned files, owned files left on disk, and paths retained without ownership separate. A default keeps its stem through catalog renames until Use default. The extension follows the selected format. If the new extension collides, report failed and name the other slot without moving either file. Use ID-based components for empty slugs and prefix reserved Windows components with `_`.
- **Rejected:** Treat the latest result as the hash baseline, or use a file or directory scan to infer ownership. A failed result cannot prove what was written, and a file with the right suffix does not belong to AssetWeave.
- **Reversal cost:** High. Released ledger history must survive a migration.
- **Important:** Yes. This defines persisted ownership and history.
- **Chosen by:** user, through the M4 scope and DESIGN §20.

### D3: Clear without prompting and never clean up a former game folder

- **Choice:** Clear keeps all game files unless the link opts in to removing unmodified files. Modified files remain after either kind of clear and still block a later replacement. Clean up unmodified exports after moving within the same linked folder, including a change to the export root. Changing folders starts a new ownership epoch and retires the former epoch's claims in the same audited registry transaction, without touching either folder. Relinking back never revives older history as current ownership.
- **Rejected:** Run the selection overwrite check before clearing, or use old absolute paths to clean a folder no longer registered. Clearing has no incoming file, and the saved link no longer authorizes work in the former folder.
- **Reversal cost:** High. An incorrect delete cannot be reversed.
- **Important:** Yes. These rules decide what happens to files people edited.
- **Chosen by:** user, in the answer to the clear and relink gate.

### D4: Separate attempt outcomes from slot status

- **Choice:** Use the DESIGN §20 attempt names and §18.2 derived state names. The app maps `in-sync` to exported, `blocked-modified` to game file modified, `stale-cleared` to cleared, and can display paths kept on clear. The desktop tracks active calls locally. The core exposes a bounded, app-only preview of a path from the latest matching blocked result. The preview returns a consent token for that blocked attempt and the files now modified; an app retry that would replace different bytes must block. An agent overwrite requires and records a fresh reported instruction.
- **Rejected:** Pass paths to the UI for it to open, or return only the newest ledger status. That would move filesystem rules to the adapter and report old results as current.
- **Reversal cost:** Medium.
- **Important:** Yes. These results drive the approved desktop design and the next MCP change.
- **Chosen by:** user, through DESIGN §§18 and 20 and the approved decisions design.

### D5: Guard link changes and file replacement

- **Choice:** Export takes a slot lease then a shared link lease, both before SQLite. Registry destination and actual clear-policy changes use a synchronous nonblocking Windows exclusive link lease; contention returns `SERVICE_UNAVAILABLE` with no writes. At a current revision, an identical policy save takes no lease; a stale revision is a conflict even for the same policy. Existing destinations use a no-write-sharing guard and same-volume `ReplaceFileW` with an intent-owned sibling backup. Verify what was displaced before reporting success. Displaced edits that remain in backup stay visible in slot and project status and block further publication until the user moves or removes them. Reserve `.aw-bak` names for this protocol.
- **Volume support:** Existing-file replacement requires NTFS or ReFS and a stable file identity. Using a content hash alone would not establish that the reviewed file was the object displaced. A first write to an absent target still uses a no-replace rename on a supported fixed local path.
- **Rejected:** Hold SQLite through filesystem calls or use POSIX rename without a displaced-file backup. The transaction stalls unrelated catalog writers. A competing POSIX rename can change the name despite the guard; a second POSIX rename can lose the edit without any detectable difference on the original handle.
- **Reversal cost:** Medium.
- **Important:** Yes. Both future adapters rely on the failure result and on preserving edits.
- **Chosen by:** user, after Claude rounds 1–3 and 6; the owner also approved the clear-policy lease after KintsugiReview on PR #32.

### D6: Group summary reads by project

- **Choice:** Expose `AssetWeave.getProjectExportSummary(projectId, assetIds)` and `ReadProjectExportSummary(projectId, assetIds)` through the existing desktop decision command family. Accept up to 50 distinct IDs from one project. Return `ProjectExportSummary` with `watermark`, project-wide `attentionCount` and `assets`, a map from asset ID to `AssetExportSummary`. Each entry contains `slotCount`, `selectedCount`, `exportedCount`, and `attentionCount`. Both counters named `attentionCount` count slots classified `failed` or `blocked-modified`, including failure for an unreachable saved folder when the slot has work. `exportedCount` counts only selected slots classified `in-sync`.
- **Rejected:** Let the desktop request each slot and count results. That creates one isolate call per slot, depends on the loaded page for the project total, and can mix revisions between calls.
- **Reversal cost:** Medium.
- **Important:** Yes. `decision-ui` uses the result for its project page and status bar.
- **Chosen by:** user, after Claude round 2.

### D7: Read visible slot statuses and proposed targets

- **Choice:** `AssetWeave.getSlotExportStatuses(projectId, slotIds)` and `ReadSlotExportStatuses(projectId, slotIds)` return `SlotExportStatuses {watermark, slots}`. The map contains the same `SlotExportStatus` records as the single-slot read, keyed by slot ID. Accept zero to 50 distinct IDs from one project. Validate all IDs and read in one catalog snapshot, using the same classification as the project summary and checking the saved game folder at most once.
- `AssetWeave.getDefaultExportTargetHint(assetId, {slotName, format})` and `ReadDefaultExportTargetHint(assetId, {slotName, format})` return `DefaultExportTargetHint {relativePath, needsSlotId}`. `format` is `ExportTargetFormat.png`, `.gif`, `.pngSequence`, or `.opaque`; an opaque hint uses `.bin` because there is no captured source name. Use the same asset and slot slug rules as a real default target. If the proposed name has no ASCII slug, show `slot_{id}` in the path hint and set `needsSlotId`; creating the slot provides the ID. The hint is export-root-relative and works without a saved link. It checks neither collisions nor game files and does not reserve anything.
- Reuse catalog validation for the hint: a malformed `assetId` or a proposed `slotName` outside 1–200 UTF-16 units after catalog trimming returns `INVALID_REQUEST` on that field. A well-formed asset ID with no row returns `NOT_FOUND`. `format` is required on the typed request. A hint containing the literal `{id}` token is display-only, not a custom target. The batch watermark orders catalog changes, not live folder reachability; the same watermark does not imply the same connectivity.
- **Rejected:** Make one desktop call per row or allocate a prospective slot ID and reserve its path just to display a hint. The former can mix revisions; the latter cannot safely predict a later registration.
- **Reversal cost:** Medium.
- **Important:** Yes. Decision UI group 5 depends on both typed reads.
- **Chosen by:** user, following Claude round 9.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | Core and desktop service | Screens, MCP tools, game sizing | Medium | Yes | User |
| D1 | Decision handoff | Async result after decision commit | Export inside the decision or in a listener | Medium | Yes | User |
| D2 | Ownership and default | Epoch-scoped ledger and claims; frozen stem, current extension | Infer ownership from latest result or file scan | High | Yes | User |
| D3 | Cleanup | Preserve edits and retire former-folder claims | Block clear or clean a former folder | High | Yes | User |
| D4 | Feedback | Derived state, attempt result, and scoped preview consent | Expose paths or raw status only | Medium | Yes | User |
| D5 | Guards | Ordered link leases for destination and policy changes; displaced-file verification | Hold SQLite or discard the displaced file | Medium | Yes | User |
| D6 | Grouped status | Bounded asset summaries and project-wide attention count | Desktop per-slot reads | Medium | Yes | User |
| D7 | Decision UI reads | Up to 50 visible slot statuses per project snapshot; unreserved new-slot hint | Per-slot fan-out or reserve before create | Medium | Yes | User |

## Assumptions

None.

## Carried constraints

- **C1:** A selection and its authority commit before export, even when export fails. Kind: invariant. Destination: spec: `specs/artwork-decisions/spec.md` → Requirement: Expose decision results and histories through the core and app service.
- **C2:** Neither game files nor their previews enter the content store. Kind: invariant. Destination: spec: `specs/game-artwork-export/spec.md` → Requirement: Preserve modifications in the game folder.
- **C3:** A target reservation must cover physical aliases and old owned files, not just paths under the link's currently configured export root. Kind: invariant. Destination: spec: `specs/game-artwork-export/spec.md` → Requirement: Resolve and reserve slot export destinations.
- **C4:** The decision UI and MCP registration are separate changes. The preview is app-only. Kind: deliberate gap. Destination: doc comment: `packages/assetweave_core/lib/src/asset_weave.dart` `readModifiedExportPreview`.
- **C5:** Slots use the slot → link → SQLite acquisition order. A registry save never waits for a slot. Kind: invariant. Destination: ADR 0031.
- **C6:** Status counts and per-slot status use the same classifier. Kind: invariant. Destination: spec: `specs/game-artwork-export/spec.md` → Requirement: Summarize export status for a project and its visible assets.

## Diagrams

```mermaid
flowchart LR
  Desktop[Desktop host] --> Facade[AssetWeave]
  Agent[Agent core caller] --> Facade
  Facade --> Decisions[Decision catalog]
  Facade --> Export[Export module]
  Export --> Registry[Game registry]
  Export --> Catalog[(SQLite catalog)]
  Export --> Content[Verified originals]
  Export --> Game[Windows game filesystem]
```

```mermaid
stateDiagram-v2
  [*] --> Pending: new selection or target
  [*] --> NotConnected: no link
  NotConnected --> Pending: link registered
  Pending --> Writing: durable intent
  Pending --> Blocked: unknown hash
  Pending --> Current: current attempt already covers verified files
  Pending --> Current: audited up-to-date supersedes older problem
  Writing --> Current: success
  Writing --> Failed: I/O error
  Writing --> Pending: process exits
  Blocked --> Pending: confirmed retry or restored original
  Failed --> Pending: retry
  Current --> Pending: new selection or target
  Writing --> Cleared: keep or remove unmodified
  Writing --> Blocked: competing save preserved
```

```mermaid
sequenceDiagram
  participant A as First caller
  participant B as Second caller
  participant SQL as Catalog
  participant OS as Slot lease
  A->>SQL: Commit selection N
  B->>SQL: Commit selection N+1
  B->>OS: Acquire lease
  B->>SQL: Read N+1 and record intent
  B->>B: Publish and record success
  B->>OS: Release lease
  A->>OS: Acquire lease
  A->>SQL: Read N+1 and its success
  A->>A: Verify current files and skip
  A->>OS: Release lease
```

```mermaid
flowchart LR
  Selection[Selection decision and audit] --> Plan[Paths and registered hashes]
  Claim[Current and prior physical claims] --> Intent[Audited writing record]
  Plan --> Intent
  Intent --> Temp[Exclusive sibling temp files]
  Temp --> Destination[Atomic replacement]
  Destination --> Result[Audited files left and outcome]
```

## State & ownership

| State | Writer | Lifetime | Invalidation or rebuild | Authoritative copy |
|---|---|---|---|---|
| Link, folder ownership epoch, export root and clear policy | Game registry | Link lifetime | Audited revision guard; exclusive link lease for destination or policy changes; new epoch only on folder change | `game_projects` |
| Current selection | Decision catalog | Slot lifetime | New decision revision | Selection pointer and history |
| Current target mode, path and revision | Export module | Slot lifetime | Explicit change or resolved default | `slot_export_targets` |
| Live destination claims | Export module | Until replaced or retired | Rebuilt transactionally from the current epoch's effective target, baseline and interrupted intents; registry uses the same module's retirement function inside a folder change | Export reservation rows |
| Plan, outcome, hashes, retained paths, preserved recovery paths and authority references | Export module | Library lifetime | Immutable; attempts record epoch and export root, and sort by export mutation audit ID rather than timestamp | `exports` |
| Member publication checkpoint | Export module | Library lifetime, bound to its writing intent | Insert-only; records guarded identities before the native call | `export_member_journal` |
| Temp and exported files | Export writer; game users may edit final paths | Temp until completion or recovery; final until safe cleanup or game edit | Verify against ledger on every replacement | On-disk bytes for current game state; never for preserved artwork |
| Active operation and preview memory | Desktop caller | Call or dialog lifetime | Drop on completion, dialog close or library switch | No durable copy |

## Failure & visibility

| Failure | Effect | Recovery | Who sees it |
|---|---|---|---|
| Invalid target or conflict | No claimed path or game file changes | Correct the target and use the current revision | Target editor or caller |
| No link, missing folder, or an unsafe path | No redirected write; saved decision stays committed | Configure the link or retry after fixing the existing location | Export result and slot status |
| Lease deadline | No new ledger row | Leave pending for startup recovery or explicit retry | Export caller |
| Link lease busy on a destination or policy change | `SERVICE_UNAVAILABLE`; no link, audit or file changes | Retry after export releases the shared lease | Registry caller |
| Content check, permissions or sharing violation | No unchecked publish; any durable partial plan remains known | Retry same slot; last success remains the baseline | Export result and ledger when writable |
| Crash after intent | A partial sequence or sibling temp may remain | Retake lease, remove only intent-named temps, compare recognized hashes, and publish the current selection | Desktop startup and explicit status |
| Ledger write fails after publishing | The intent still describes the bytes that may be on disk | Return failed, then recover from the last durable intent and baseline | Export caller; later status is pending |
| Competing rename during publication | Preserve the actual displaced file and withhold success | A verified restore returns `blocked-modified`; otherwise record `failed` with recovery paths until retry verifies they are absent | Export result, slot status and project attention count |
| Game file changed | Keep existing bytes and return blocked | Explicit overwrite retry, or leave it alone. A stale preview does not authorize a different file | Slot and decision feedback |

## Resource bounds

| Work | Bound and behavior at the bound | Timeout | At 10x / 100x |
|---|---|---|---|
| Slot plan | At most 128 registered members. Verify and stage one member at a time, retaining only a chunk and per-member metadata | Existing content limits | Hash and write work scale with exact bytes selected |
| Compare game file | Check byte count before hashing against owned files. Stream SHA-256 with a reusable chunk. Never buffer a game file above the current member byte cap for preview | OS file access; return a sharing or access error | No sequence-sized byte buffer |
| Startup | Keyset through pending slots with a reachable saved folder and slots with an unresolved backup in their current epoch; at most one reconciliation attempt per slot per desktop start | Shared 30 s deadline for slot and link acquisition | Memory stays bounded; larger libraries can take longer. Startup replies do not wait for the recovery sweep |
| Claims | Keep only current targets, last-success files, and unfinished intent paths. Restrict collision queries to the canonical destination and its ancestors or descendants; compare overlapping Windows components before changing claims | SQLite busy timeout | No scan of historical successful or failed attempts during reservation |
| Durable history | No total cap on audit history. Indexed reads fetch the latest attempt, newest successful row, unfinished range, and latest non-null preservation record in the current epoch. The member journal adds at most one row per planned replacement and is read by intent during recovery | SQLite busy timeout | Disk grows with attempts; history does not grow the in-memory state of a completed attempt |
| Displaced backup | At most two backup files for the one failing member of an attempt; stop that attempt immediately. No further attempt writes while recovery paths remain present | OS file access | Verified backups are removed. A disputed backup stays in the game folder for the user to recover |
| Project summary | At most 50 requested asset rows plus one project count and watermark. SQLite classifies current project slots and reduces them in one read snapshot | SQLite busy timeout | Work scales with current slots in that project only. No ledger-history scan, per-slot host messages or per-slot disk reads |
| Visible slot statuses | At most 50 distinct slot IDs in one project. Return the same typed payload as a single-slot status and the common watermark | SQLite busy timeout | No unrelated slot rows or file reads beyond checking the saved link once |
| Default target hint | One asset ID and one proposed slot name, subject to the catalog name bound | SQLite busy timeout | Reads one catalog asset, without path checks, reservations or file I/O |

## Flow & state gaps

1. Add `0006_exports.dart` on the verified base. Preserve shipped migrations. Protect all immutable unique insert keys in the ledger and member journal against `REPLACE` as well as update and delete. Each attempt writes an `export` event through `MutationEngine`, which provides the ordered audit ID and injected clock. Store the separate triggering selection audit ID; null is only for a slot that has never had a decision. A target edit uses an `export-target` event. Target revision zero represents no persisted target. First successful default reservation writes revision one in the same mutation as the writing intent; an editor who read revision zero must reload after that conflict. A custom target stores its relative path. A resolved default stores its stem, including any disambiguating suffix. Reset resolves the default from the current names. Empty components use `asset_<id>` or `slot_<id>` and reserved names get a leading `_`. For a sequence, claim the effective folder as well as its target.
   An internal `recovery-cleared` row uses the same `MutationEngine` `export` event and records the slot, game link, epoch and ordered audit ID. It is not a public attempt or a hash baseline.
2. Set the ownership epoch to the audit event ID of the latest save that set a different canonical game folder. This is the insert for a new link and the relink event when `sameWindowsDirectory` is false. It strictly increases across folder changes. Zero is reserved for links that existed before migration; a spelling, root, or policy change does not change it. Store the epoch on the link, its claims and each attempt. Store the game-folder and export-root snapshot on attempts, internally only. Store files as game-folder-relative paths so a root edit can clean up old paths without leaving the same folder. Baseline, unfinished intents, reserved files, `known` and `old` always filter to the current epoch. On a folder change the registry invokes the claim-retirement participant in the link save transaction under the exclusive lease; the facade supplies that participant and the registry does not import export. Retirement leaves old history and all files, including temporary files, untouched. Other libraries' claims are outside the claim model.
3. Use global order `locks/export-<slotId>.lock` (exclusive) → `locks/game-<linkId>.lock` (shared) → SQLite. `AssetWeave.saveGameProject` and the existing setup-link command remain synchronous. A link destination change or an actual clear-policy change uses a synchronous nonblocking Windows exclusive link lease before opening its database mutation. The registry returns `SERVICE_UNAVAILABLE` with the existing busy classification if it cannot take the lease. Expose synchronous `setGameProjectClearPolicy(projectId, {policy, expectedRevision})` through `SetGameProjectClearPolicy` in the desktop decision command family. Check the revision before testing for a no-op and recheck it in the write transaction. An identical policy at the current revision returns without a lease or audit. A target edit takes the link lease shared before it writes claims. No code acquires a lease while a transaction is open. Repeated nonblocking export lease attempts use `StartupWait` and `StartupDeadline` (`packages/assetweave_core/lib/src/store/startup_wait.dart:3-32`). Inject that wait into the export module for a deterministic 30 s deadline test. It measures elapsed time and is separate from the single injected mutation wall clock. Recheck the latest link, target and destination claims in an immediate transaction before appending intent, then commit before file writes. Compare physical Windows destinations by whole components with ordinal case-insensitive comparison across links. A resolved target that moves retains old claims through the next successful reconciliation of that epoch.
4. Keep filesystem handling in the Windows adapter. Pin ordinary directory components by handles without delete sharing across the checked operation; check canonical handle paths and file types for existing entries. Create missing directories one at a time under a checked parent and reopen each before descending. Existing aliases resolve before claim comparison. Reject reparse points (including cloud placeholders without hydrating them), alternate streams, `.godot`, and final names ending in `.import` or `.aw-tmp`; the opaque extension allowlist contains neither. Open the existing destination with read and delete access, sharing reads and deletes but not writes; hash through that handle. Keep it open for final identity revalidation and `ReplaceFileW` with flags zero. The publication temp is a sibling of the destination; the same-volume backup lives in the reserved sibling directory. For an absent destination, publish by no-replace rename; if a file appeared, block and keep it. Access denied, unsupported replacement or a Windows failure reports failed with no unguarded fallback. Delete through a verified handle only. Create temp files exclusively, and add `ContentStore.copyRegisteredMember` to hash while copying the registered bytes in chunks. Flush a verified temp before publishing it. Do not recurse or remove arbitrary directories.
   An existing destination's identity is its volume serial and `FILE_ID_128` from the checked handle. Before writing any file intent or game file for the plan, verify through `GetVolumeInformationByHandleW` that each existing destination which needs replacement is on NTFS or ReFS, that its identity is readable, and that the native replacement entry point is available. If preflight cannot establish those facts, return a path-free `failed` result. An error returned by the native call after successful preflight follows the partial-failure rules; never try a weaker replacement. An absent destination has no displaced-file identity and does not require the replacement-volume check. Test unsupported preflight through the injected adapter, not by requiring a real FAT-family test volume.
5. Accept an up-to-date plan only when no unfinished intents remain and all planned files still match. Otherwise, check the hash of each final or old file before staging any final replacement. Unknown paths block the batch unless authorized. A stale frame no longer in the plan is removed only if its hash is known, even after overwrite consent. On clear, clean only matched files if configured. Record `retained_json` as the paths left after clear, including edited files, with no hashes or ownership rights; `files_json` carries owned hashes only. The core rejects app-supplied instructions and agent preview requests. An app preview reads the selected path from the current blocked attempt and returns an opaque value binding the attempt, current plan and all currently modified paths, each with a file identity and SHA-256. App overwrite retry checks this value again under the leases; any further edit, path substitution or plan change returns `blocked-modified` without replacement. Record `App action: overwrite modified export for slot <id>` or the agent's new instruction with the committed writing intent before replacement.
   If the baseline plan and disk match, skip the write without a new row only when the latest attempt is `written` or `up-to-date` for the same plan, ownership epoch and selection audit ID the exporter read under the slot lease. Otherwise append an audited `up-to-date` attempt for that selection with the verified `planned_json` and `files_json`. This row can determine current status but never replaces the latest `written`, `kept` or `removed` hash baseline. There is no file intent or I/O write for this outcome.
6. A target or export-root edit invalidates older attempt feedback only if it changes the resolved plan. A changed ownership epoch always invalidates it. Unresolved backup visibility follows item 12. Compare attempts to the selection audit ID, epoch and resolved plan, not to the catalog slot or target revision alone. If another decision overtakes the trigger, pair the result with the selection that export read. A latest unresolved intent denotes pending unless a matching terminal failure or block explains the state. Lease contention and SQLite busy return pending, and unavailable coordination or other export failures return failed. They never turn a committed decision into a thrown error. Use the classifier in item 10 for slot reads and grouped results.
7. Add typed desktop commands for target, status, retry, preview and policy. Start the pending sweep from the desktop host after open, not from `AssetWeave.open` on the agent channel. Keep SQLite on the core isolate. Run transfer and file checks off that isolate, with one active transfer per attempt and no SQLite objects crossing that seam. On close, cancel the sweep between slots and drain an in-flight publication before releasing the connection. For crash coverage use a child process with a barrier in its Windows adapter, not a production fault hook. Use a held writer handle for the sharing-violation test and a fake `StartupWait` for the pending deadline. Confirm process exits. Use only temporary libraries and sibling temporary game folders, and inject the same wall clock into every core process in each test.
8. A clear does not use the empty-plan shortcut. Check the current clear policy and retained paths even after a prior clear, so a policy change or a file removed outside the app is not reported as the old clear. Hold the shared link lease from reading the policy through the final clear outcome so a concurrent save cannot change the policy mid-clear. Test with a separate process paused before file removal. A slot never imports edited contents when retaining display paths.
9. Reserve the exact backup names in the writing intent. Use an exclusively created sibling directory `<target>.<intentId>.aw-bak` with `displaced.aw-bak` and, only for one restore, `restore.aw-bak` files. `.aw-bak` is not imported by Godot and is distinct from `.aw-tmp`. Refuse `.aw-bak` components in user destinations. Call `ReplaceFileW` only with a nonexistent reserved backup name inside that checked directory. Remove only an empty directory created by the intent, through its verified handle. Never remove an arbitrary sibling or a directory containing a preserved backup.
   Before the native replacement, add the current member's identities to the insert-only journal keyed by `(intent_id, path)`: staged file, observed destination, and the newly created backup directory. The observed SHA-256 read through this guard is authoritative; the initial plan already records the staged SHA-256. Commit the checkpoint in a short immediate transaction under the slot and link leases after staging but before `ReplaceFileW`, without an audit event or watermark change. A crash after the call can verify both files and the backup directory without trusting freshly discovered identities. There is only one checkpoint per planned path and no new public attempt. Record optional backup paths separately from the `.aw-tmp` name.
10. Use one read transaction for grouped results, the slot status classifier, and the watermark. Check the saved link and its connectivity once per read, and do not open artwork or per-slot game files. Apply these rules in order in both reads: a current-epoch unresolved backup is `failed`, even if the folder is unreachable; no saved link is `not-connected`; an unreachable saved folder is `failed` if the slot has a selection, unmatched owned files that require cleanup or an unfinished plan, and `not-connected` otherwise; a reachable folder uses the current plan and attempt. A matching failure or block otherwise controls that attempt's status. Return safe failure detail without absolute path text. Count every catalog slot belonging to the project. Assets and slots have no hidden or archive field, and candidate visibility is independent of selection (`packages/assetweave_core/lib/src/store/migrations/0002_catalog.dart:7-19,32-59`). SQLite reduces the current slots to one attention count plus one row per requested asset. Accept an empty list for the project count alone. Refuse more than 50 inputs, duplicates and asset IDs outside the project. Count the whole project, not the visible asset page.
    The visible-slot status read filters the classifier inputs to the requested IDs; it does not call the single-slot method repeatedly. Reject foreign, missing or duplicate IDs and oversized input before returning data. Return an empty map with the watermark for an empty list. Form the hint with the shared default name resolver. No slot record or game link is needed for it.
    Validate the proposed name with the slot-creation name rule and reuse the asset read's ID and not-found rules. The typed constructor requires an explicit format; it does not guess from the slot name or read a file.
11. Verify the actual displaced file against the intent. If it differs, retain it and stop publication. Restore from an exclusive copy using the now-vacant intent `.aw-tmp` name only while the target still has our staged identity and bytes; never consume the only copy of the unexpected edit. After verifying the restoration put the edit back and displaced only our own staged file, delete both redundant backups through checked handles, then remove the empty intent directory and report `blocked-modified`. Without a verified restore, or if a partial native failure leaves a backup, report `failed` with path-free detail and a separate list of game-relative recovery paths. Keep a second displaced file if another edit races restoration; do not keep trying to replace the target.
12. Every entry to the exporter runs the recovery check under the slot and link leases before planning or mutating game files. This includes post-commit select, rejection replace or clear, explicit clear, retry, startup, and export after a target or root change. Startup includes backup-failed slots so it can resolve any backups removed since the app last ran. Store a nullable `preserved_json` on the immutable ledger row: null carries forward; a nonempty array names unresolved paths; `[]` records verified absence. Query the latest row with a non-null value using `exports_preserved`, a partial index on `(slot_id, epoch, audit_event_id DESC) WHERE preserved_json IS NOT NULL`. The data is not ownership. If any path remains or cannot be checked safely, return failed with the same paths and do not plan, publish or clear any files. If all are absent, append the internal `recovery-cleared` row with `preserved_json = []` before following the current plan. Exclude that bookkeeping row from attempts and hash baselines. Take no new backup action if the folder is unreachable. Before temp cleanup of an unfinished intent, inspect its exact journaled backup names. A backup is redundant only when the target still has the journaled staged identity and hash, the backup has the journaled observed identity and hash, and the backup directory is the journaled directory. Delete that backup via the verified handle, remove the directory if safely empty and continue. Otherwise record any surviving backup as outstanding, including when a native failure left the target missing. Test the unrestored rename, the partial failure that leaves only a backup, and the other-process selection with that backup present. Place a separate crash barrier after `ReplaceFileW` returns success and before the terminal row, and verify that retry removes the proven redundant backup and finishes.

## Mechanism ledger

| Mechanism | Build? | Reason |
|---|---|---|
| Mutation engine and Windows byte locks | Reuse | SQLite serializes claims; file leases serialize same-slot writes and prevent relocation during publication. |
| Immutable attempt and active claim tables | Yes | An interrupted attempt can publish bytes before a success record, and a nested project can otherwise claim the same destination. |
| Windows no-follow handles and streamed hash | Yes | A path may be replaced after its registry check; only verified source bytes may reach a final file. |
| Separate desktop background service or MCP registration | No | The existing host can run one sweep against its core. The MCP change owns tool registration. |
| Intent-owned displaced-file backup | Yes | A competing atomic rename can bypass the final pathname check. The backup preserves the bytes Windows actually displaced. |
| Directory scan or automatic forced retry | No | Replacing edited files requires fresh consent; unknown files are never cleanup candidates. |

## Risks / trade-offs

- Relinking leaves former-folder backups where they are. Slot and grouped status only report backups for the current folder epoch, even if the link later returns to the same folder.
- Windows replaces one file at a time. A competing POSIX rename can change a destination after its final check. The displaced-file backup prevents silent loss, but a rival edit can be absent from the game path until restoration or manual recovery. Some `ReplaceFileW` errors can leave names changed, so recover from the intent rather than assume that failure left both filenames intact. The approved protocol must never report success until it verifies the displaced file.
- A file editor that does not share writes or deletion can block publication. Report the failure; never delete the file to get around sharing rules.
- An active export or startup reconciliation can make a clear-policy change return busy. The M8 policy control will need to let the user retry.
- The guarded existing-file replacement depends on stable file identities. Fail before publication on filesystems outside NTFS and ReFS. A fixed local filesystem can still accept an initial export to a genuinely absent path.
- The parallel M4 lane may use the same migration number. Fetch main before reporting and rebase and renumber this unshipped migration if required.

## ADRs

- **In force:** ADR-003, ADR-004, ADR-006, ADR-008, ADR-010, ADR-012, ADR-016, ADR-017, ADR-018, ADR-024, ADR-025, ADR-026, ADR-028 and ADR-030.
- **To record during apply:** ADR-031 adds ordered game-link leases and supersedes only ADR-004's export lock inventory and acquisition rule. Align DESIGN §§3–4 with claim ownership and the registry participant, §5.4 with cleanup in a still-registered folder, §6 with preview and lease bounds and path-free failures, §9.6 with lease names and order, §10 with the epoch, target modes, claims, audit references and retained paths, §12 with post-commit asynchronous results and the no-link case, and §§18.2, 20.1 and 20.3 with the confirmed target, retry, lock, replacement and clear rules. In the ROADMAP M4 rows, assign the approved feedback and prompt in EXP-5, EXP-7 and EXP-12 to `decision-ui`. Ship the EXP-6 clear policy in the M4 service; its UI control belongs to M8 `ui-and-accessibility`.
- In DESIGN §18.2, expose the latest attempt, not internal recovery records. Document the `.aw-bak` names, backup refusal and cleanup in §20.3 alongside the `.aw-tmp` rules. In ROADMAP, mark EXP-6 as M4/M8 and list its policy control in the M8 `ui-and-accessibility` row.
- State the NTFS/ReFS existing-file replacement limit in DESIGN §20.3, and specify the native capability and outstanding-backup failure results in §6.2.
- Name `export_member_journal` in DESIGN's ownership table and §10. In §20.3, align the Ordering, Up to date and Recovery rules with the current plan, epoch and selection audit ID. Only `written`, `kept` and `removed` records establish a hash baseline.
- In DESIGN §§6.1 and 18.2, record the desktop reads and the separate 50-slot batch limit. In §20.1, describe the unreserved default target hint and when the future slot ID is needed.
