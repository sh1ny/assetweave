# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | The core operation catalogue supplies the stdio module's tool registrations (`apps/assetweave_mcp/lib/src/transport.dart:60-71`). The new operations call the same core that owns the library connection. |
| T2 State | Yes | M1 has projects and project revisions (`packages/assetweave_core/lib/src/store/migrations/0001_v1.dart:38-56`). This change adds asset, slot, and candidate records and histories. |
| T3 Concurrency | Yes | `mutate()` takes a SQLite write lock before reading expected revisions (`packages/assetweave_core/lib/src/mutation/mutation.dart:75-84`). The new edits, placement, and visibility changes use that lock across processes. |
| T4 Boundaries | Yes | The core method interface, JSON tool contracts, and SQLite schema all gain catalog operations and record types. |
| T5 Volume | Yes | Catalog data and history accumulate. Each list uses a bounded page. |
| T6 Risk | Yes | The migration opens catalogs users already created with the M1 executable. |

TIER: FULL

## Context

Scope and rollout are in `proposal.md`. `AssetWeave.open` builds `ProjectCatalog` with the library and a `MutationEngine` on its connection (`packages/assetweave_core/lib/src/asset_weave.dart:16-23`), and the public methods delegate to it (`packages/assetweave_core/lib/src/asset_weave.dart:38-53`). The project update checks the expected revision inside the mutation (`packages/assetweave_core/lib/src/projects.dart:241-257`); project history reads snapshots joined to audit and authority in a read transaction (`packages/assetweave_core/lib/src/projects.dart:347-385`). The new catalogs use those transaction and error conventions and do not change project sort order (`packages/assetweave_core/lib/src/projects.dart:290-325`).

The library probes an existing SQLite file read-only before configuring the writable connection (`packages/assetweave_core/lib/src/library.dart:152-169`). The migration runner applies numbered migrations and updates `user_version` under one exclusive transaction (`packages/assetweave_core/lib/src/store/migration.dart:20-27`). M1's read-only schema probe checks its table names (`packages/assetweave_core/lib/src/library.dart:289-325`). Extend that probe by claimed version, so M1 can migrate and a catalog claiming the new version without its tables fails before a write.

## Decisions

### D1. Declare the candidate-to-artifact key now

- **Choice:** Add the `candidates.artifact_id` foreign key to `artifacts(id)` in the catalog migration. There is no artifact writer or table in this change. Placement checks its destination slot, registered artifact, and placement key under `BEGIN IMMEDIATE`, in that order. For the interim schema, check whether the parent table exists before querying it. A missing parent table or artifact row returns `NOT_FOUND` for the artifact. Once capture creates the parent table, the same lookup and foreign key enforce existence. The package-internal placement writer takes the existing mutation context and performs the same checks for standalone placement and capture, without starting a second transaction.
- **Rejected:** Add the foreign key by rebuilding `candidates` when capture lands. That would have to preserve slot selection references and candidate history through the rebuild. An empty candidate table can already reference its future parent without blocking slot insertion. Cover this on the bundled SQLite in the migration test.
- **Reversal cost:** Medium. Changing the parent name or key would require a catalog migration.
- **Important:** yes, the capture migration must provide the agreed parent key.
- **Chosen by:** user.

Use a new numbered migration after `0001_v1.dart`. Add asset and slot records, their revision tables, candidates, and candidate revisions. Use `STRICT` tables, indexed parent keys, and immutable IDs, owners and creation or placement times. Protect retained records and snapshots against DELETE and conflicting REPLACE, including the slot identity key and the candidate placement key. Match `DESIGN.md:1089-1129` where those definitions apply in v1. Omit clip fields and clip indexes. Use a named unique index for `(slot_id, artifact_id)` that M5 can drop without rebuilding the table. Use a separate `(slot_id, placed_at, id)` list index.

The deferred composite foreign key from `slots(selected_candidate_id, id)` references `candidates` through its `UNIQUE (id, slot_id)` constraint. A slot can select only one of its own candidates. Neither placement nor visibility updates the slot. The capture fixture creates the parent table with a key on `id` and an owner foreign key to the asset and project. Only test libraries get that fixture before capture lands.

### D2. Preserve slot identity across Dart and JavaScript

- **Choice:** Apply NFKC with `unorm_dart` 0.3.4 and its Unicode 18.0 data (`DESIGN.md:2279`), then trim and collapse ECMAScript whitespace. Generate the scalar lowercase table, including dotted I, with Node.js 24.15.0's Unicode 17.0 data. Commit `generate_lowercase.mjs` next to `lowercase_data.g.dart` in `packages/assetweave_core/lib/src/normalization/`. For final sigma, use the `Cased` and `Case_Ignorable` properties in Dart 3.14.0. Determine the context before lowercasing and skip case-ignorable characters on either side. The generator also writes Node's two property sets as scalar ranges in `packages/assetweave_core/test/vectors/sigma_properties.json`. A Dart-only CI test compares the SDK's properties to both ranges over every Unicode scalar. Node is used only for generation, not in runtime or CI.
- **Rejected:** Supplement the native Dart lowercase table. The SDK would then determine both the scalar mappings and final-sigma properties. A pinned lookup fixes the scalar mappings, and the fixture checks that the SDK still supplies the intended properties.
- **Reversal cost:** High once users have slot identities; renormalizing could create collisions.
- **Important:** yes, persisted uniqueness and existing normalization behavior.
- **Chosen by:** user.

Generate the expected identity vectors once using Node.js 24.15.0 outside CI and check them into `packages/assetweave_core/test/vectors/normalize.json`. Test the fixture in Dart only. Include ligatures, full-width and mixed-script names, dotted I, final and non-final sigma, combining marks, ECMAScript whitespace, and Cherokee, Georgian, and Osage mappings missing from native Dart. Store the identity separately from the trimmed display name.

The two Unicode versions apply to different stages. Characters first assigned in Unicode 18.0 can receive their new NFKC decomposition. Lowercase the resulting scalars using the pinned Unicode 17.0 rules. A new scalar retained by NFKC has no Unicode 17.0 lowercase mapping, so that scalar stays unchanged. JavaScript compatibility here names lowercase behavior, not Node's older NFKC data. Unicode normalization stability preserves the existing decompositions for previously assigned characters.

Apply the input length limit before normalization. Use binary comparisons for slot identity and `(name, id)` for asset and slot lists, never SQLite's `lower()` for either. Do not change project paging or the M1 ASCII SQLite probe.

### D3. Use an optimistic revision for candidate visibility

- **Choice:** Require `expectedRevision` for hide and unhide. An accepted request increments the candidate revision and writes a full snapshot, even if visibility already matches. Store placement at revision 1 and later snapshots in `candidate_revisions`, with the review state and hidden flag as of that revision. Join the audit event to return the same metadata as asset and slot histories. M4 review can append a snapshot to this sequence without rewriting visibility history.
- **Rejected:** Treat a matching visibility value as a no-op. That would differ from catalog edit semantics and hide the fact that the request was accepted in the revision history.
- **Reversal cost:** Medium. Callers use the returned revision for their next edit.
- **Important:** yes, mutation and history contract.
- **Chosen by:** user.

Updates and history use the current typed snapshot and an increasing revision. Create one shared `MutationEngine` per open library for projects and the new catalogs rather than opening another connection. Use simple catalog modules with parameterized SQL for each record kind. Reuse shared request validation, revision checks, and keyset handling where the behaviors match. Asset and slot updates use `name` and `notes` only. Candidate visibility has a core method but no MCP operation. The six MCP mutations are registered by extending the core operation catalogue; no transport-specific SQL or validation.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Placement targets | Whole artifacts only | Clip placement before M5 | Medium | Yes, wire contract | User |
| S2 | Visibility scope | Candidates now; artifacts in capture | Artifact metadata here | Medium | Yes, persistence and scope | User |
| S3 | MCP rollout | Six mutations here; six reads later | All tools and UI here | Low | Yes, discovery and UI | User |
| D1 | Artifact reference | Declare foreign key now | Rebuild candidates in capture | Medium | Yes, capture migration | User |
| D2 | Slot identity | Unicode 18 NFKC, pinned Unicode 17 lowercase, checked SDK sigma properties | Supplement Dart's lowercase table | High | Yes, persisted uniqueness | User |
| D3 | Visibility writes | Revision and snapshot for each accepted request | Skip unchanged visibility writes | Medium | Yes, history contract | User |

## Assumptions

- **A1:** The bundled SQLite accepts the interim foreign key with no artifact parent table when the candidate table is empty. A local SQLite probe confirmed the behavior, but the bundled library has not been tested with this migration yet. Verify creation, slot writes, foreign-key checks, and restoration of the parent in the migration and placement tests. Depends on D1.
- **A2:** The scalar and property comparison results have no checked-in baseline yet. A one-off comparison of Dart 3.14.0 and Node.js 24.15.0 across all Unicode scalars found 465 missing Dart mappings plus the dotted I difference, and equal `Cased` and `Case_Ignorable` sets. Keep the comparison result as apply evidence. Verify equality for both properties with the generated fixture and Dart-only CI test. Depends on D2.

## Carried constraints

- **C1:** `capture-core` creates `artifacts(id)` and calls the candidate writer inside its mutation. That writer applies the same checks and errors as standalone placement. Candidate revision 1 then refers to capture's audit event, whose target is the artifact. Placement must not create artifact rows or open a nested transaction. Kind: deliberate gap. Destination: doc comment: `packages/assetweave_core/lib/src/candidates.dart` `CandidateCatalog`.
- **C2:** Slot identity uses JavaScript-compatible lowercasing, separate from the display name and the project sort key. Kind: invariant. Destination: spec: `specs/asset-slot-catalog/spec.md` → Requirement: Identify slots by normalized name within an asset.
- **C3:** Placement uses whole artifacts only in v1 and leaves review and selection unchanged. Kind: invariant. Destination: spec: `specs/asset-slot-catalog/spec.md` → Requirement: Place a whole artifact without a review or selection.
- **C4:** Hidden candidates retain their history and still occupy their placement key. Kind: invariant. Destination: spec: `specs/asset-slot-catalog/spec.md` → Requirement: Place a whole artifact without a review or selection.
- **C5:** Later candidate review writes must append a snapshot at the new candidate revision in the same mutation. Kind: invariant. Destination: doc comment: `packages/assetweave_core/lib/src/candidates.dart` `CandidateCatalog`.
- **C6:** M1 migrations are immutable, and catalogs from that version can advance without losing history. Kind: invariant. Destination: spec: `specs/library-storage/spec.md` → Requirement: Preserve M1 data on upgrade.
- **C7:** M5 adds `clip_id` and replaces the named placement index with the clip and whole-artifact partial indexes in `DESIGN.md:1125-1126`. It must enforce the clip and artifact pair without rebuilding populated `candidates` under the current runner, which keeps foreign keys on for the full migration (`packages/assetweave_core/lib/src/store/migration.dart:12-27`). Kind: deliberate gap. Destination: doc comment: `packages/assetweave_core/lib/src/candidates.dart` `CandidateCatalog`.
- **C8:** Reproduce the pinned Node scalar lookup with the adjacent generator. Run the Dart-only property comparison and identity vector tests before upgrading the Dart SDK or normalization data. Do not silently change stored name identity. Kind: invariant. Destination: doc comment: `packages/assetweave_core/lib/src/normalization/normalize_name.dart` `normalizeName`.
- **C9:** Unicode 18.0 NFKC is intentional. The lowercase stage uses Unicode 17.0 rules and leaves scalars without a mapping unchanged after NFKC. Kind: deliberate gap. Destination: doc comment: `packages/assetweave_core/lib/src/normalization/normalize_name.dart` `normalizeName`.

## Diagrams (FULL)

### T1. Calls and ownership

```mermaid
flowchart LR
  MCP[Stdio MCP] --> Ops[Core tool contracts]
  Ops --> Core[AssetWeave]
  App[Desktop core host] --> Core
  Core --> Catalog[Typed catalogs]
  Catalog --> Sql[SQLite library]
```

### T2. Candidate state

```mermaid
stateDiagram-v2
  [*] --> Visible: Place at revision 1
  Visible --> Hidden: Hide, append revision
  Hidden --> Visible: Unhide, append revision
  Visible --> Visible: Accepted unhide, append revision
  Hidden --> Hidden: Accepted hide, append revision
```

### T3. Concurrent catalog writes

```mermaid
sequenceDiagram
  participant A as Writer A
  participant DB as SQLite
  participant B as Writer B
  A->>DB: BEGIN IMMEDIATE and read revision N
  B->>DB: Request write lock
  A->>DB: Commit record N+1, snapshot and audit event
  DB-->>B: Lock granted
  B->>DB: Read revision N+1
  DB-->>B: Current record at N+1
  B->>DB: Roll back stale write
```

### T4. Stored references

```mermaid
flowchart TD
  Asset --> Project
  Slot --> Asset
  Candidate --> Slot
  Candidate --> Artifact[Artifact parent supplied by capture-core]
  Slot -. selection .-> Candidate
  Revision[Catalog revision] --> Audit[Mutation audit event]
```

## State & Ownership (FULL)

| State | Owner | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Asset and slot content | The corresponding catalog mutation | Library lifetime | No purge. Apply edits by revision. | `assets`, `slots` |
| Slot identity | Slot catalog, derived at create or rename | Current slot revision | Recompute only on name edits | `slots.normalized_name` |
| Candidate placement and visibility | Candidate catalog. Capture may compose the same placement writer in its transaction. | Library lifetime | No purge. Apply visibility by revision. | `candidates` |
| Stage, review, and selection | Later decision commands. Catalog methods initialize them and do not revise them. | Library lifetime | Keep prior values during unrelated writes | Current asset, candidate, and slot rows |
| History and watermark | Catalog mutations write snapshots. `MutationEngine` owns audit and watermark. | Append-only | No destructive rebuild | Revision tables, `audit_events`, `mutation_clock` |
| Page position | Caller | Until refresh or a query change | Restart at page one on a different query | Caller cursor, not a persisted snapshot |

## Failure & Visibility (FULL)

| Component | Interruption | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Library migration | One or more DDL statements fail or the process exits before commit | SQLite rolls back the transaction; reopen retries from the original version | Yes | Core open caller gets `SERVICE_UNAVAILABLE` on a failed open |
| Mutation | An input, uniqueness, revision, or storage check fails | No record, snapshot, audit event, or watermark increment commits | Read current before retrying an edit. After a response is lost, check for the created record or existing placement. | Core or MCP caller gets the catalog error |
| MCP process | The process exits or the response is lost after commit | A new connection can read committed state | No automatic retry of creates or writes | MCP client sees a disconnect |
| Paged read | The query or filter changes between requests | Start the new query without that cursor | Yes, with a matching cursor or fresh page | Core caller gets `INVALID_REQUEST` on mismatch |

## Resource Bounds (FULL)

| Queue / buffer / cache / transfer | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Name, notes, cursor, MCP frame, and page results | The unchanged input, frame and paging limits are in the delta specs and the existing stdio and project specs | Reject an oversized input; read one extra row to issue a cursor | No new timeout | No increase in memory per request |
| SQLite writes | One writer per database | Use the existing busy timeout; do not retry in core | Existing 5000 ms | Conflicting writes still serialize. Transactions take no file I/O or network dependency. |
| Retained rows and snapshots | No total row limit; retention is intentional | Reads use indexes: asset `(name,id)` and `(project_id,name,id)`, slot `(asset_id,name,id)`, candidate `(slot_id,placed_at,id)`, revision primary keys | SQLite busy timeout only | Index seeks and bounded results, with no offset walk. A default candidate page may scan hidden rows on the way to its limit. |

## Flow & State Gaps (FULL)

- Validate fields and canonical IDs before writing. Inside the write transaction, a missing or stale editable record produces an expected-revision conflict. Check the slot and artifact before placing, then check the placement key. Check normalized slot uniqueness inside the same transaction, excluding the slot being renamed. Unique constraints remain the final database guard.
- Read a page and its watermark in one transaction. Query identity includes the parent ID, the distinction between global and project asset lists, and the candidate visibility filter. History uses ascending revision. Pagination over immutable order keys is stable for rows that remain in scope. A rename or visibility change can move a row across a page boundary. Refresh from the start to see the current set.
- No command here reviews, selects, stages, moves an existing asset, or touches artwork files. No schema migration commits partial changes. An accepted visibility request may change the candidate's revision while the slot still selects that same candidate.
- Test the migration from shipped v1 and fresh opens, scoped pages, mixed-script collisions, stale guards and rollback, candidate placement with and without registered targets, and MCP/core parity. The M3 user check needs capture and the viewer and runs at milestone close.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why | Evidence that would change the call |
|---|---|---|---|
| Unique keys, immutable history triggers, and foreign keys | Yes | SQL must reject invalid relationships and retention violations even if a future command bypasses an application check | A later migration that changes a stored relationship |
| Read-only version probe and exclusive migrations | Extend existing | Reject a mislabeled database before opening it for writing | A schema version adds another required table |
| Transaction-local check for the artifact parent | Yes | Between the catalog and capture changes no parent exists; SQL would otherwise report an internal error | Capture guarantees the table exists at every supported schema version |
| Shared cursor and mutation engine | Reuse existing | Each domain operation needs the same audit and consistent page semantics | A new command with different ordering or ownership |
| Second artifact registry, mock writer, background job, or cache | No | The catalog transaction needs a registered ID, not another owner or copy of artifact records | None for this change |

## Risks / Trade-offs

- A capture migration must create the exact parent key; test fixture placement exercises that handoff before capture is available. Preserve the SQL foreign key rather than allowing an arbitrary ID and repairing it later.
- The parallel M2 lane may claim the same next migration number. Check fetched main before reporting ready. If its migration lands first, renumber this one after rebasing without modifying shipped SQL.
- An SDK or normalization update can affect existing slot identities. Run the Dart-only property comparison and identity vector tests before upgrading. Keep the NFKC and lowercase data pinned and do not silently renormalize an existing slot.

## ADRs

- **In force, constraining this change:** ADR-003, ADR-005, ADR-012, ADR-017, ADR-018, ADR-020, ADR-024, ADR-025, ADR-026, ADR-027.
- **To record during apply:** None. The intermediate catalog schema stages the foreign key already described in `DESIGN.md:1118-1124`. The catalog specs and the candidate writer's comment record the new history and capture handoff rules.
