# game-artwork-export Specification

## Purpose

Publish selected artwork originals into linked game projects. Keep enough history to retry interrupted exports without overwriting game files edited by hand.

## Requirements

### Requirement: Resolve and reserve slot export destinations

The core SHALL resolve custom relative targets below the saved export root. A default SHALL use NFKC, lowercase ASCII slugs and the original format. Reservations SHALL cover the effective target, the sequence folder, owned files in the last successful export, and unfinished plans. Two slots SHALL NOT own equal or ancestor/descendant Windows destinations, including in nested game projects. A custom overlap SHALL report `CONFLICT` and identify the other slot.

#### Scenario: Resolve and edit a safe target
- **WHEN** a caller reads a new slot's target and then saves a custom target against its current target revision
- **THEN** the service returns the name-derived PNG hint before a selection, the saved path relative to the export root, and the next target revision
- **AND** a later request can restore the default without editing the slot name or selection

#### Scenario: Reserve a format-aware default
- **WHEN** a slot first exports a PNG, GIF or opaque original with no custom target
- **THEN** the path uses `<asset-slug>/<slot-slug>.<ext>`, using `png`, `gif`, or an allowed source-name extension for opaque content and `bin` otherwise
- **AND** if the default overlaps another claim, the core adds the first available suffix `_2`, `_3`, and so on before the extension
- **AND** resolving the first default records revision `1` with the writing intent; a target edit based on revision `0` then reports a revision conflict

#### Scenario: Freeze a default stem and follow the format
- **WHEN** a caller renames the slot or asset after the first export, then selects another format
- **THEN** the new file uses the original stem with the new extension, and the unmodified old file is removed on success
- **AND** an edited file at the old path blocks the move and stays intact, and Use default resolves a new stem from the current names

#### Scenario: Do not silently move a frozen stem on a format collision
- **WHEN** a new format at the slot's frozen stem would overlap another slot's claim
- **THEN** the export reports `failed` and identifies the other slot without moving the default stem or changing either slot's game files

#### Scenario: Resolve an empty or reserved slug
- **WHEN** a default name normalizes to no ASCII slug or would be a reserved Windows component
- **THEN** the core uses an ID-based component for the empty slug and prefixes a reserved component with `_`

#### Scenario: Resolve the default sequence folder
- **WHEN** the slot selects a PNG sequence at its default target
- **THEN** the target folder contains frame names `0000.png`, `0001.png`, and so on under `<asset-slug>/<slot-slug>/`

#### Scenario: Refuse unsafe or stale targets
- **WHEN** a target contains an absolute or drive path, traversal, reserved Windows names, an alternate stream, a reparse point, `.godot`, or a component ending in `.aw-bak`, ends in `.import` or `.aw-tmp` without regard to case, or the guard is stale
- **THEN** the unsafe request returns `INVALID_REQUEST` or the stale guard returns `CONFLICT`
- **AND** neither the target nor the game files change

#### Scenario: Refuse overlap across case, sequence folders, and nested links
- **WHEN** a destination equals, contains, or sits inside another slot's reservation, including a sequence directory, a prior owned path outside today's export root, or a link rooted farther down the directory tree
- **THEN** a conflicting custom target or export returns a conflict identifying the slot and writes no game files
- **AND** disjoint siblings and component prefixes that are not directories of one another remain usable

#### Scenario: Refuse a short-name alias of another slot's path
- **WHEN** Windows resolves an alternate short spelling of an existing component to another slot's reserved path
- **THEN** the claim returns `CONFLICT` and identifies the other slot

#### Scenario: Keep a moved target reserved until cleanup
- **WHEN** A changes its target after a successful export or interrupted attempt and B tries to claim A's old path
- **THEN** the claim fails until A's subsequent export resolves those files and releases the reservation
- **AND** A's cleanup never deletes a file that B has successfully claimed

### Requirement: Publish exact originals after a committed selection

After a committed selection write, including a selected rejection with clear or replace, export SHALL use the latest selection under the slot lock. Every export entry SHALL check for unresolved backups before planning or modifying files. The core SHALL verify originals and publish each with a flushed exclusive sibling temp file and atomic replacement. Failure SHALL NOT undo a decision. Export SHALL NOT modify Godot sidecars or add game files to the content store.

#### Scenario: Select then reselect with a new original
- **WHEN** a caller selects a candidate and then selects a different candidate for the same file target
- **THEN** the file contains each candidate's exact original bytes after its export, with no remove-before-replace window
- **AND** the ledger identifies the slot, candidate, artifact, triggering selection audit, published paths and SHA-256 values, byte counts, and recorded time
- **AND** existing `.import` sidecars remain unchanged

#### Scenario: Replace a longer sequence with a shorter one
- **WHEN** the slot replaces an exported six-frame sequence with a four-frame sequence at the same target
- **THEN** only `0000.png` through `0003.png` remain among the exported frames in the target directory, in member order

#### Scenario: Serialize two selection writes across processes
- **WHEN** two processes commit successive selection writes for the same slot and then contend for its export lock
- **THEN** the final file and latest export attempt reflect the newer selection regardless of which export acquires the lock first
- **AND** neither process mistakes the other's bytes for a human edit

#### Scenario: Report an unavailable destination or source
- **WHEN** there is no game link, the saved game folder has disappeared, a file is locked, or the registered source cannot be verified
- **THEN** the first case reports `not-connected` through export status, and the other cases report `failed` with retry information
- **AND** the selection remains committed and no unverifiable bytes are published

#### Scenario: Do not fall back from guarded replacement
- **WHEN** another process holds the destination open for writing, or the volume cannot perform guarded atomic replacement
- **THEN** export returns `failed` without replacing the destination or rolling back the selection

#### Scenario: Preserve an existing file on an unsupported volume
- **WHEN** a caller can link a fixed local game folder but tries to replace an existing file on a volume other than NTFS or ReFS, or the preflight cannot verify stable identity or native replacement support
- **THEN** the committed selection reports `failed` before any file intent or game write
- **AND** a write to a genuinely absent target on such a fixed local volume still uses a no-replace rename

### Requirement: Preserve modifications in the game folder

The core SHALL check current bytes against the last successful record and unfinished plans before replacing files. An unknown hash SHALL block replacement unless the caller authorizes retry. The agent SHALL submit a fresh human instruction for overwrite. App overwrite SHALL require the token from a current preview. Reading a preview SHALL NOT store the game file. Clearing SHALL NOT ask to overwrite or delete an edited file.

#### Scenario: Block an edit and authorize a retry
- **WHEN** a target is edited by hand after export and a caller selects another original
- **THEN** the new decision is saved and its export is `blocked-modified`; the game file remains unchanged
- **AND** a normal retry remains blocked, but an authorized overwrite retry can restore the selected original
- **AND** an agent overwrite without a nonblank reported instruction returns `MISSING_AUTHORITY` and leaves the file unchanged
- **AND** the app cannot supply an instruction on overwrite retry; the core returns `INVALID_REQUEST`

#### Scenario: Read a preview without adopting the game file
- **WHEN** the app requests a preview of a blocked target through its current slot status
- **THEN** the app can show the file's current bytes, modification time and size, and receives a token tied to the attempt and observed modifications
- **AND** an unsafe, superseded or unreadable preview target yields no bytes; the preview creates no artifact or ledger entry and accepts no arbitrary path

#### Scenario: Refuse stale preview consent
- **WHEN** the app previews a modified file and another edit changes it before the app confirms overwrite
- **THEN** the overwrite retry reports `blocked-modified` without replacing the file

#### Scenario: Preserve the file actually displaced by a competing rename
- **WHEN** another program renames edited bytes over the destination after the last preflight check
- **THEN** a verified restoration returns `blocked-modified`; if restoration cannot safely complete, export returns `failed` with the game-relative recovery path
- **AND** restoration is attempted only while the export's own publication still occupies the target, and no new publication discards the edited bytes

#### Scenario: Clear while game files are edited
- **WHEN** the caller clears a selection whose export includes both unchanged and edited files
- **THEN** the default policy keeps every file and exposes the clear as stale, and the opt-in policy removes only unchanged files
- **AND** neither policy prompts to overwrite or deletes an edited game file, and a later selection that would replace one reports `blocked-modified`
- **AND** status includes the paths left after clear, including edited files, without treating edited hashes as export ownership

#### Scenario: Reuse an unchanged kept file
- **WHEN** the caller selects, clears under the keep policy, and selects a different candidate at the original target
- **THEN** the kept hash remains a valid export baseline and the new selection replaces the file without a false modification warning

### Requirement: Recover unpublished or partially published exports

The export ledger SHALL retain the plan before changing files. A successful entry SHALL distinguish planned files from files left on disk. A failure SHALL NOT replace the last successful hash baseline. At startup the desktop SHALL retry pending exports once and reconcile slots with unresolved backups. Retry SHALL re-read the current selection and target, check the on-disk files, and remove only the temp files named by this slot's unfinished plan records.

#### Scenario: Retry after an interrupted export of an older selection
- **WHEN** a process dies after publishing part of a plan and another selection commits before recovery
- **THEN** the unfinished export is pending and retry publishes the current selection without a false modification warning
- **AND** cleanup leaves a user's `.aw-tmp` file and any other slot's temp files alone

#### Scenario: Recover a verified backup left just after replacement
- **WHEN** a process dies after the native replacement succeeds but before it checks the displaced file and records completion
- **THEN** retry verifies that the target and backup still match the interrupted attempt, removes the redundant backup, and completes without `blocked-modified`

#### Scenario: Keep an unrestored edit visible on retry
- **WHEN** a competing edit remains only in an intent's backup and the app retries export while the backup is present
- **THEN** export remains `failed` with its recovery path, the project attention count includes the slot, and retry neither publishes another file nor cleans the backup
- **AND** after the user moves the backup, retry verifies its absence before attempting ordinary publication

#### Scenario: Preserve the backup after a partial replacement fails
- **WHEN** Windows cannot move the replacement after displacing the old file, leaving a backup and no final target
- **THEN** neither startup recovery nor explicit retry reports `in-sync` or recreates the target while that backup remains unresolved

#### Scenario: Refuse publication after another process selects with a backup outstanding
- **WHEN** a partial replacement left only a backup and another process selects a different candidate, or clears or replaces the selection through a review
- **THEN** the decision commits, but export returns `failed` with the same recovery path and does not create, replace or remove a game file
- **AND** moving the target or root in the same game folder does not bypass this guard

#### Scenario: Retry a failed sequence replacement
- **WHEN** a shorter sequence fails to export because a destination frame is locked and the file is later unlocked
- **THEN** retry completes without a false modification warning, removes unchanged stale frames, and records the final hashes

#### Scenario: Retry a missing or edited file
- **WHEN** an otherwise current exported file is deleted or edited
- **THEN** retry restores a missing file, or blocks for an edited file until the caller grants overwrite authority

#### Scenario: Clear an obsolete block when a game edit is reverted
- **WHEN** a game-file edit blocks export, the original exported bytes are restored outside AssetWeave, and the caller retries the plan those bytes already satisfy
- **THEN** retry records `up-to-date`, slot status returns `in-sync`, and project and asset attention counts no longer include that slot
- **AND** the retry neither replaces the destination bytes nor changes the last successful hash baseline

#### Scenario: Confirm an already-exported original for a new selection decision
- **WHEN** X is exported, another process selects Y without publishing it, and X is then selected again
- **THEN** export adds exactly one `up-to-date` attempt for the new selection audit, status is `in-sync`, and the asset's `exportedCount` includes the slot
- **AND** retry returns the verified result without another row or replacing the existing bytes

#### Scenario: Change the target or game root
- **WHEN** the caller changes the target or export root inside the same registered game folder and retries
- **THEN** the new target gets the exact original bytes and the unmodified old export is removed
- **WHEN** the caller explicitly relinks to a different game folder instead
- **THEN** export uses only the new game folder and leaves the former folder untouched

#### Scenario: Lock contention leaves no false failure
- **WHEN** an exporter cannot acquire the per-slot lock within its deadline
- **THEN** it reports `pending` without appending a failed attempt or changing game files

#### Scenario: Treat a held game-link lease as pending
- **WHEN** the slot lease is available but a concurrent link save holds the exclusive game-link lease until the export deadline
- **THEN** export returns `pending` without appending a failed attempt or changing game files

### Requirement: Report export state and path for decisions and slot details

The service SHALL expose the effective path, latest attempt, and derived state `in-sync`, `pending`, `blocked-modified`, `failed`, `stale-cleared`, or `not-connected`. Attempt outcomes SHALL distinguish `written`, `up-to-date`, `kept`, `removed`, `pending`, `blocked-modified`, `failed`, and `not-connected`. `writing` marks an unfinished attempt. Internal `recovery-cleared` entries SHALL NOT appear in status results. Godot display paths SHALL use `res://` without exposing absolute game folders.

#### Scenario: Show a completed export and an explicit clear
- **WHEN** the app reads the status of an exported slot and then clears it
- **THEN** it can show the exported path and time for the matching selection and then the paths kept after the clear, if any

#### Scenario: Hide recovery bookkeeping from slot status
- **WHEN** a retry verifies that preserved backups are absent and records that resolution
- **THEN** the latest attempt remains an export attempt, never the `recovery-cleared` record

#### Scenario: Distinguish stale outcomes and a missing link
- **WHEN** a selected slot changes its selection audit ID, ownership epoch or resolved plan
- **THEN** it reports `in-sync` only if the latest attempt is `written` or `up-to-date` and matches all three
- **AND** a slot with no saved game link reports `not-connected`

#### Scenario: Preserve current status when a target edit does not move the file
- **WHEN** the caller saves a custom target equal to the slot's current exported path without changing its selection
- **THEN** slot status remains `in-sync`, and the target edit creates no export attempt or game-file write

#### Scenario: Count current failures when the game folder is unreachable
- **WHEN** a saved game folder becomes unreachable with one slot reporting a failure for an active selection, one slot with an unresolved backup, and an untouched slot
- **THEN** the first two slots report `failed` and both count once toward the project attention count, while the untouched slot reports `not-connected` and does not count
- **AND** a hidden candidate does not change those results while it remains selected

### Requirement: Summarize export status for a project and its visible assets

A typed desktop read SHALL take a project ID and up to 50 distinct asset IDs from that project. It SHALL return a common watermark, project-wide `attentionCount`, and an `assets` map of `slotCount`, `selectedCount`, `exportedCount`, and `attentionCount` by asset ID. The read SHALL use the same classification as slot status, in one snapshot, without reading game or artwork bytes.

#### Scenario: Count attention beyond the visible asset page
- **WHEN** the app requests one visible asset in a project with other assets that also have export problems
- **THEN** the asset map contains only the requested asset, and the project attention count includes every slot classified `failed` or `blocked-modified` in the project
- **AND** only a selected `in-sync` slot counts as exported, and slots classified `pending` or `not-connected` do not count as needing attention
- **AND** an empty asset list still returns the project attention count

#### Scenario: Refuse an invalid summary scope
- **WHEN** the request lists more than 50 asset IDs, repeats an ID, or names an asset not owned by the project
- **THEN** the read rejects the request without writes or a partial count

### Requirement: Read export status for visible slots

`ReadSlotExportStatuses(projectId, slotIds)` and core `getSlotExportStatuses` SHALL return `SlotExportStatuses {watermark, slots}` with at most 50 distinct slots from one project. The map SHALL key `SlotExportStatus` records by ID. One snapshot SHALL use the individual slot and project summary classifier, check the saved link at most once, and read no per-slot game files or artwork.

#### Scenario: Read a visible slot page in one snapshot
- **WHEN** the app requests visible slots with different export states from the same project
- **THEN** the map contains only those slots and each entry agrees with the corresponding single-slot result at the returned watermark
- **AND** an empty request returns the watermark and an empty map without writes
- **AND** the watermark describes catalog state, not whether the folder is currently reachable

#### Scenario: Reject invalid visible slot scope
- **WHEN** a request contains more than 50 slots, duplicate IDs, an unknown slot, or a slot outside the project
- **THEN** the read rejects the request without writes or partial results

### Requirement: Preview a default target before creating a slot

`ReadDefaultExportTargetHint(assetId, {slotName, format})` and core `getDefaultExportTargetHint` SHALL return `DefaultExportTargetHint {relativePath, needsSlotId}` for an existing asset, proposed catalog slot name, and format. The hint SHALL use default naming and escaping, be relative to the export root, and require no slot record, saved link, filesystem check, or reservation.

#### Scenario: Show a format-aware unreserved default
- **WHEN** the app asks for a hint under an asset before the slot exists
- **THEN** a PNG or GIF hint includes its extension, a PNG sequence hint names its folder, and an opaque hint ends in `.bin`
- **AND** the read leaves the catalog and files unchanged, even if an existing slot owns the hinted path

#### Scenario: Mark a hint that needs the eventual slot ID
- **WHEN** the proposed slot name has no ASCII slug
- **THEN** the hint uses `slot_{id}` and sets `needsSlotId` without allocating an ID
- **AND** a name that normalizes to a reserved Windows component uses the default underscore escape without needing an ID
- **AND** for an asset name with no ASCII slug, the hint uses `asset_<assetId>`; the asset fallback alone does not set `needsSlotId`

#### Scenario: Reject an invalid hint request
- **WHEN** a caller supplies a malformed asset ID, an unknown asset ID, or a proposed name that is empty or longer than 200 UTF-16 units after catalog trimming
- **THEN** the request returns `NOT_FOUND` for the unknown asset or `INVALID_REQUEST` on `assetId` or `slotName` for invalid input, with no hint or writes

### Requirement: Upgrade the export catalog without rewriting earlier decisions

Opening a supported library SHALL preserve existing catalog records and decisions while adding export targets, an immutable ledger and immutable member checkpoints. The core SHALL refuse a catalog claiming the new version without its required tables.

#### Scenario: Open a library with a stored selection
- **WHEN** a library at the preceding shipped version is opened by the new build
- **THEN** the existing selection, link and selection audit remain intact, and no export history is invented by migration

#### Scenario: Reject absent or rewritten ledger data
- **WHEN** catalog checks find the new schema version without the ledger or journal, or a writer attempts to update, delete or replace a retained attempt or member checkpoint
- **THEN** the open fails before writes, or the catalog refuses the mutation and the original row remains unchanged

### Requirement: Preserve known model extensions on default exports

For a single original, the default export SHALL use the PNG or GIF signature first. Otherwise it SHALL use the last extension of the captured source name in lowercase if it is `bmp`, `jpeg`, `jpg`, `tga`, `webp`, `glb`, `gltf`, `fbx`, `blend`, `obj`, `dae`, `stl` or `ply`, and `bin` otherwise. Neither the declared media type nor the source stem SHALL determine the exported name. A custom target SHALL keep its exact extension.

#### Scenario: Select a model in a linked folder
- **WHEN** a user selects `crate.v2.GLB` for a new default slot `Body` under `Hero` in a Godot or plain folder project
- **THEN** the export under the root is `hero/body.glb` even if the media type says `image/png`, provided the bytes have no PNG or GIF signature
- **AND** the ledger records that path and the original byte count and hash

#### Scenario: Prefer recognized image bytes
- **WHEN** a file named `crate.fbx` starts with a PNG or GIF signature
- **THEN** the export ends in `.png` or `.gif` respectively

#### Scenario: Reject arbitrary suffixes
- **WHEN** opaque bytes have the captured name `crate`, `.glb`, `crate.glb.exe`, `crate.aw-tmp` or `crate.import`
- **THEN** the default ends in `.bin` even if the media type says `model/gltf-binary`
- **AND** no source text supplies a directory or stem

#### Scenario: Export a glTF with external references
- **WHEN** the selected `.gltf` refers to a separate buffer or texture
- **THEN** only the captured `.gltf` is published, byte for byte, without reading, copying or rewriting its references
