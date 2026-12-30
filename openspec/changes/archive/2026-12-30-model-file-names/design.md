# Model export names

## Triage

Paths below `packages/assetweave_core/lib/src/` are relative to that directory.

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | The service calls disk and catalog code, `export/export_service.dart:451-454,523-538`. |
| T2 State | Yes | The plan key records the extension, `export/export_plan.dart:126-133`. |
| T3 Concurrency | Yes | Retry can follow an unfinished write, `export/export_service.dart:517-525`. |
| T4 Boundaries | Yes | The extension names a game file, `export/export_service.dart:842-862`. |
| T5 Volume | No | The choice needs one member regardless of library size (`export/export_disk.dart:207-214`). |
| T6 Risk | Yes | A changed path can remove the old file, `export/export_service.dart:729-747`. |

TIER: FULL

## Context

See `proposal.md` for scope. Capture defaults `sourceName` to the input basename, rejects separators, colons and controls, and allows several members only for PNG sequences (`capture/capture_input.dart:15-18,224-235,260-268`). Export reads eight prefix bytes. PNG and GIF signatures take priority over the five opaque image extensions (`export/export_disk.dart:207-214`, `export/export_plan.dart:18,53-70`). The catalog can show a stored extension or a provisional hint without opening the original (`export/export_catalog.dart:210-230,805-830`). A hint is not proof of a prior export.

## Decisions

The owner chose D1 through D3 on 2026-12-30 in item 762, event e21051.

### D1: Extend the existing list

- **Choice:** Add `glb`, `gltf`, `fbx`, `blend`, `obj`, `dae`, `stl` and `ply` to the opaque suffix policy. Use the same rule for Godot and plain folders.
- **Rejected:** Also including `usd`, `usda`, `usdc` and `usdz` would expand the set of files exposed to importers without a stated need.
- **Reversal cost:** medium. Projects may refer to published paths.
- **Important:** yes, users see the paths.
- **Chosen by:** user

### D2: Keep signature priority, then use the name

- **Choice:** Keep `memberExtension` and the existing Dart `path` call. Only a listed lowercase suffix reaches the generated stem. Leave custom names, sequences and provisional hints alone. A name describes the capture, not a validated model. Export never follows glTF references.
- **Rejected:** A MIME fallback could assign an importer to unnamed bytes on a caller's say-so. Mapping a type to a preferred suffix with `mime` 2.1.0 (`pubspec.lock:355-362`) would not preserve the original spelling. Core already pins `path` 1.9.1 (`packages/assetweave_core/pubspec.yaml:7-14`). Reuse it without modification or new dependencies. Require the final suffix only and treat a lone leading dot as part of the name.
- **Reversal cost:** low
- **Important:** yes, conflicting labels affect the exported path.
- **Chosen by:** user

### D3: Use normal export rules on retry

- **Choice:** A completed default `.bin` moves on the next explicit retry or selection. A pending write moves on the next startup recovery. An exact custom `.bin` stays. Startup skips completed exports that are in sync (`export/export_catalog.dart:744-754,865-899`, `export/export_service.dart:869-882`).
- **Rejected:** A special rule for old model names would protect nothing in the owner's two libraries. Neither held a 3D file when the owner decided.
- **Reversal cost:** medium. A game may reference the old name.
- **Important:** yes, users see the changed path.
- **Chosen by:** user

Recovery checks backups and includes unfinished writes among known files before it reads the current original (`export/export_service.dart:480-526`). The normal move checks both paths, publishes first and removes only an unchanged owned file. An edited old file blocks the move visibly even with overwrite consent for the new target (`export/export_service.dart:559-575,605-639,707-748`).

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | Export names | Broader 3D support | low | yes | user |
| D1 | Formats | Eight model suffixes | USD family too | medium | yes | user |
| D2 | Evidence | Signature then name | MIME fallback | low | yes | user |
| D3 | Existing files | Normal protected move | Special retry rule | medium | yes | user |

## Assumptions

None.

## Carried constraints

- **C1:** A model name does not imply a complete bundle. Kind: deliberate gap. Destination: spec: specs/game-artwork-export/spec.md → Requirement: Preserve known model extensions on default exports

## Diagrams (FULL)

```mermaid
flowchart LR
  Service --> Catalog
  Service --> Disk --> memberExtension
```

```mermaid
stateDiagram-v2
  RecordedBin --> Blocked: unknown bytes
  RecordedBin --> Model: protected move
  Blocked --> Model: conflict resolved and retry succeeds
```

```mermaid
sequenceDiagram
  participant S as Export under leases
  participant C as Catalog
  participant D as Disk
  S->>C: Read current decision and history
  S->>D: Verify original and choose suffix
  S->>C: Check claims
  S->>D: Check old and new files
  S->>C: Record intent if writing
  S->>D: Publish then clean unchanged old path
  S->>C: Record outcome
```

```mermaid
flowchart LR
  Signature --> Suffix
  SourceName --> Suffix
  Suffix --> Default
  Default --> GuardedWrite
  Custom --> GuardedWrite
```

## State & Ownership (FULL)

| State | Owner | Lifetime | Rebuild | Authority |
|---|---|---|---|---|
| Chosen suffix | Export service | One attempt | Recompute under leases | Verified member |
| Claims and hashes | Export catalog | Across restarts | Reconcile within the current epoch | Ledger, not the file name |
| Game bytes | Disk writer for this slot | Until replaced, removed or edited externally | Retry from the original | Current disk contents for edit checks |

## Failure & Visibility (FULL)

| Component | Failure | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Catalog | Cannot read ownership | Stop before publication and retry after access returns | Yes | Caller sees failure or pending contention |
| Disk | Unknown bytes or claim conflict | Keep claims and baseline. Resolve the edit or conflict first. | Yes | Existing blocked or failed status identifies paths or slot |
| Service | Interrupted publication | Startup or manual retry reconciles outstanding intent and backups | Yes | Slot status shows pending work or recovery failure |

## Resource Bounds (FULL)

| Work | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Name and prefix | 200 UTF-16 units after trimming at capture, eight bytes at export | Capture rejects longer names, no further sniffing | None added | Same per file (`capture/capture_input.dart:260-268,489-495`, `export/export_disk.dart:207-214`) |

## Flow & State Gaps (FULL)

Follow `DESIGN.md:2119-2165`. Re-read under the slot and link leases. A relink excludes the old epoch. A frozen-stem collision fails rather than picking another name. If an edit races cleanup after publication, keep the edited file and report the block. Retry reconciles the unfinished write before dropping any claim. A stale selection or overwrite token cannot authorize the move.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why | Reconsider when |
|---|---|---|---|
| Suffix list and path validation | Reuse | A raw label could supply an unsafe extension | The accepted formats change |
| Lease, claim, hash, backup and retry checks | Reuse | A concurrent edit can displace bytes | The publication protocol changes |

## Risks / Trade-offs

A mislabeled or incomplete model may fail to import. Keep the original bytes and explain that users supply external glTF files separately.

## ADRs

- **In force, constraining this change:** ADR-008 and ADR-031 (`DESIGN.md:463-473,928-948`).
- **To record during apply:** None. Update `DESIGN.md` section 20.1 to match the export spec.
