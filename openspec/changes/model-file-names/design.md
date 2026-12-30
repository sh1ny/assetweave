# Model export names

## Triage

Paths below `packages/assetweave_core/lib/src/` are relative to that directory.

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | The service calls disk and catalog code, `export/export_service.dart:451-454,523-538`. |
| T2 State | Yes | The plan key records the extension, `export/export_plan.dart:126-133`. |
| T3 Concurrency | Yes | Retry can follow an unfinished write, `export/export_service.dart:517-525`. |
| T4 Boundaries | Yes | The extension names a game file, `export/export_service.dart:842-862`. |
| T5 Volume | No | The choice needs one member and one matching plan, regardless of library size. |
| T6 Risk | Yes | A changed path can remove the old file, `export/export_service.dart:729-747`. |

TIER: FULL

## Context

See `proposal.md` for scope. Capture defaults `sourceName` to the input basename, rejects separators, colons and controls, and allows several members only for PNG sequences (`capture/capture_input.dart:15-18,224-235,260-268`). Export reads eight prefix bytes. PNG and GIF signatures take priority over the five opaque image extensions (`export/export_disk.dart:207-214`, `export/export_plan.dart:18,53-70`). The catalog can show a stored extension or a provisional hint without opening the original (`export/export_catalog.dart:210-230,805-830`). A hint is not proof of a prior export.

## Decisions

The coordinator delegated D1 through D3 as recommendations. The owner will decide before implementation.

### D1: Extend the existing list

- **Choice:** Add `glb`, `gltf`, `fbx`, `blend`, `obj`, `dae`, `stl` and `ply` to the opaque suffix policy. Use the same rule for Godot and plain folders.
- **Rejected:** Also including `usd`, `usda`, `usdc` and `usdz` would expand the set of files exposed to importers without a stated need.
- **Reversal cost:** medium. Projects may refer to published paths.
- **Important:** yes, users see the paths.
- **Chosen by:** agent

### D2: Keep signature priority, then use the name

- **Choice:** Keep `memberExtension` and the existing Dart `path` call. Only a listed lowercase suffix reaches the generated stem. Leave custom names, sequences and provisional hints alone. A name describes the capture, not a validated model. Export never follows glTF references.
- **Rejected:** A MIME fallback could assign an importer to unnamed bytes on a caller's say-so. Mapping a type to a preferred suffix with `mime` 2.1.0 (`pubspec.lock:355-362`) would not preserve the original spelling. Core already pins `path` 1.9.1 (`packages/assetweave_core/pubspec.yaml:7-14`). Reuse it without modification or new dependencies. Require the final suffix only and treat a lone leading dot as part of the name.
- **Reversal cost:** low
- **Important:** yes, conflicting labels affect the exported path.
- **Chosen by:** agent

### D3: Retry the recorded destination

- **Choice:** After opening the original and before resolving claims, override only a newly recognized model suffix on a default target. Keep `bin` if this slot, ownership epoch and selection audit have a `written`, `up-to-date` or outstanding `writing` plan for the same default `.bin` path with recorded extension `bin`. Compare requested or resolved paths with the existing Windows path rules. Match the plan, not an arbitrary `.bin` on disk. A failure or hint alone never qualifies.
- **Rejected:** Recomputing every retry could remove a working `.bin` during startup without a new decision. A migration would also touch inactive slots. Neither is needed.
- **Reversal cost:** medium. A game may still reference the old name.
- **Important:** yes, users may lose a referenced path.
- **Chosen by:** agent

Use the existing history and plan fields (`export/export_catalog.dart:60-65,78-80,138-161,494-512`). An `up-to-date` decision need not own the baseline, and a later failure can hide it (`export/export_service.dart:647-667`). If necessary, read the matching successful plan for this decision from the ledger, not just the latest attempt. Only the existing baseline and unfinished writes establish ownership. Neither `path` nor `mime` can identify the slot's prior selection.

A fresh selection audit, even for the same artwork, uses D1 and D2. The normal move publishes first and removes only a still-owned, unchanged old file. An edited old file blocks the move even with overwrite consent for the new target (`export/export_service.dart:605-639,707-748`). See C3 for the instructions users need before selecting again.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | Export names | Broader 3D support | low | yes | user |
| D1 | Formats | Eight model suffixes | USD family too | medium | yes | agent |
| D2 | Evidence | Signature then name | MIME fallback | low | yes | agent |
| D3 | Existing files | Keep matching retry path | Automatic move | medium | yes | agent |

## Assumptions

None.

## Carried constraints

- **C1:** A model name does not imply a complete bundle. Kind: deliberate gap. Destination: spec: specs/game-artwork-export/spec.md → Requirement: Preserve known model extensions on default exports
- **C2:** Retry keeps a matching `.bin` for the same decision. Kind: invariant. Destination: spec: specs/game-artwork-export/spec.md → Requirement: Keep an existing default model export on retry
- **C3:** Explain both limits beside Select in `README.md`. To keep a referenced `.bin`, set that exact custom target before selecting again. Otherwise a successful move removes the unchanged old file. Supply any external glTF buffers and textures separately at their referenced paths. Kind: deliberate gap. Destination: spec: specs/game-artwork-export/spec.md → Requirement: Preserve known model extensions on default exports

## Diagrams (FULL)

```mermaid
flowchart LR
  Service --> Catalog
  Service --> Disk --> memberExtension
```

```mermaid
stateDiagram-v2
  RecordedBin --> RecordedBin: same decision and path
  RecordedBin --> Blocked: unknown bytes
  RecordedBin --> Model: fresh decision and safe move
  Blocked --> Model: conflict resolved and retry succeeds
```

```mermaid
sequenceDiagram
  participant S as Export under leases
  participant C as Catalog
  participant D as Disk
  S->>C: Read current decision and history
  S->>D: Verify original and choose suffix
  S->>C: Check prior plan and claims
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
  Ledger --> Default
  Default --> GuardedWrite
  Custom --> GuardedWrite
```

## State & Ownership (FULL)

| State | Owner | Lifetime | Rebuild | Authority |
|---|---|---|---|---|
| Chosen suffix | Export service | One attempt | Recompute under leases | Verified member and D3 |
| Claims and hashes | Export catalog | Across restarts | Reconcile within the current epoch | Ledger, not the file name |
| Game bytes | Disk writer for this slot | Until replaced, removed or edited externally | Retry from the original | Current disk contents for edit checks |

## Failure & Visibility (FULL)

| Component | Failure | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Catalog | Cannot establish the prior plan | Stop before publication and retry after access returns | Yes | Caller sees failure or pending contention |
| Disk | Unknown bytes or claim conflict | Keep claims and baseline. Resolve the edit or conflict first. | Yes | Existing blocked or failed status identifies paths or slot |
| Service | Interrupted publication | Startup or manual retry reconciles outstanding intent and backups | Yes | Slot status shows pending work or recovery failure |

## Resource Bounds (FULL)

| Work | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Name and prefix | 200 UTF-16 units after trimming at capture, eight bytes at export | Capture rejects longer names, no further sniffing | None added | Same per file (`capture/capture_input.dart:260-268,489-495`, `export/export_disk.dart:207-214`) |
| Prior plan | At most one extra result scoped to this decision | Read only the matching record, no history copy | Existing catalog access rules | Same result size. More attempts can cost more to search. |

## Flow & State Gaps (FULL)

Follow `DESIGN.md:2119-2165`. Re-read under the slot and link leases. A relink excludes the old epoch. A frozen-stem collision fails rather than picking another name. If an edit races cleanup after publication, keep the edited file and report the block. Retry reconciles the unfinished write before dropping any claim. A stale selection or overwrite token cannot authorize the move.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why | Reconsider when |
|---|---|---|---|
| Suffix list and path validation | Reuse | A raw label could supply an unsafe extension | The accepted formats change |
| D3 plan comparison | Yes | A retry otherwise changes the path before cleanup | The owner chooses automatic moves |
| Lease, claim, hash, backup and retry checks | Reuse | A concurrent edit can displace bytes | The publication protocol changes |
| New migration, cache or recovery job | No | Existing plans identify prior writes | Prior plans no longer carry paths |

## Risks / Trade-offs

A mislabeled or incomplete model may fail to import. A fresh selection may break references to the old `.bin`. Keep the original bytes and publish the instructions in C3.

## ADRs

- **In force, constraining this change:** ADR-008 and ADR-031 (`DESIGN.md:463-473,928-948`).
- **To record during apply:** None. Update `DESIGN.md` section 20.1 to match the export spec.
