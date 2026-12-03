# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | Library resolution, SQLite store, mutation engine, and project catalog are new core modules. DESIGN.md:165-168 names their boundaries. |
| T2 State | Yes | The catalog file, mutation clock, audit log, and project revisions persist. DESIGN.md §10 specifies their tables. |
| T3 Concurrency | Yes | Each adapter can hold a connection and run transactions against the same file. DESIGN.md:82-89 sets the concurrency model. |
| T4 Boundaries | Yes | The migration, typed Dart API, and cursor format persist across process restarts. DESIGN.md §5.1 and §11.4 specify these contracts. |
| T5 Volume | Yes | Catalog and history counts grow with use. DESIGN.md:103-108 requires bounded reads. |
| T6 Risk | Yes | Recreating a missing catalog can leave retained files without records. DESIGN.md §9.5 rules it out. |

TIER: FULL

## Context

The shared core exports the product name (`packages/assetweave_core/lib/assetweave_core.dart:15-16`). The workspace declares the core and both adapters together (`pubspec.yaml:9-12`). See [proposal.md](proposal.md) for what M1 change 2 delivers.

## Decisions

### D1: Open the chosen library or fail

- **Choice:** Resolve the path in the order in DESIGN.md §9.2. Probe an existing catalog before writing. Without a catalog, bootstrap only a new or empty folder. Refuse an unrecognized non-empty folder with `SERVICE_UNAVAILABLE` and a reason that does not contain its path.
- **Rejected:** Create a catalog alongside unrelated files. A mistaken choice in the wizard would turn an arbitrary directory into a library.
- **Reversal cost:** medium
- **Important:** yes, because the rule changes which folders users can open.
- **Chosen by:** user

### D2: Keep one SQLite transaction per write

- **Choice:** Follow DESIGN.md §10 and §11.1. Use a deferred audit foreign key, allocate the watermark inside `BEGIN IMMEDIATE`, write the revision, insert the audit event once, and commit. Roll back on a failed write, projection, or commit.
- **Rejected:** Insert a placeholder audit event and patch it after the domain write. That requires an exception to immutable audit history.
- **Reversal cost:** high
- **Important:** yes, because the transaction and schema bind later changes.
- **Chosen by:** user

### D3: Page by keyset position

- **Choice:** Follow ADR-024 and ROADMAP.md:996-998. Keep a versioned, unsigned cursor bound to its query and limit. Use a read transaction for a page and its current watermark, not a transaction that lasts between pages.
- **Rejected:** Sign cursors and reject them on any intervening write. That would make paging fail during normal work in the other adapter.
- **Reversal cost:** low
- **Important:** yes, because the wire format and write behavior bind later adapters.
- **Chosen by:** user

### D4: Embed the numbered migration SQL in the Dart core

- **Choice:** Keep each handwritten migration in one numbered Dart file as a raw SQL string. The same source runs under `dart test` and compiles into both executables.
- **Rejected:** Ship `.sql` files next to each executable and find them relative to `Platform.resolvedExecutable`. That adds a packaging requirement and allows users to end up with an executable and migration from different versions. Keeping `.sql` source and generating a Dart copy would add a synchronization check.
- **Reversal cost:** low
- **Important:** yes, because the source format binds future migrations.
- **Chosen by:** user, item 293

### D5: Require absolute library paths

- **Choice:** Require every source to supply an absolute library path. Reject relative explicit or environment values before creating any files or directories.
- **Rejected:** Resolve relative paths against the working directory. The app and MCP process can have different working directories, so they could open different libraries with the same setting.
- **Reversal cost:** medium
- **Important:** yes, because this changes what the caller can configure.
- **Chosen by:** user, item 293

### D6: Keep shipped schema versions upgradable

- **Choice:** Starting with the first M1 zip that can open a user library, leave every shipped migration unchanged and add a new `000N_*.dart` for each schema change. A later baseline for new catalogs must preserve an upgrade path from every shipped `user_version` to the current schema.
- **Rejected:** Squash into migration 1 before 1.0 and require users to start over. Old and new catalogs would report the same version with different tables. Existing project history would be stranded.
- **Reversal cost:** high
- **Important:** yes, because the rule binds future migrations and baselines and is costly to reverse after shipping.
- **Chosen by:** user, item 293 (round-four owner checkpoint)

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | M1 change boundary | Storage and project catalog only | Whole walking skeleton | medium | yes | user |
| D1 | New library detection | Absent or empty folder only | Create a catalog in an arbitrary directory | medium | yes | user |
| D2 | Mutation boundary | One SQLite transaction with immutable audit | Patch a placeholder audit row | high | yes | user |
| D3 | Write-tolerant paging | Query-bound keyset | Signed, watermark-bound cursor | low | yes | user |
| D4 | Migration input | SQL compiled with both executables | Ship separate files or generate a second source | low | yes | user |
| D5 | Library path | Require an absolute path | Resolve against the process working directory | medium | yes | user |
| D6 | Shipped schema versions | Keep shipped migrations unchanged and every shipped version upgradable | Squash into migration 1 before 1.0 | high | yes | user |

## Assumptions

None.

## Carried constraints

- **C1:** Do not create a replacement catalog in a non-empty folder without one. Kind: invariant. Destination: spec: specs/library-storage/spec.md → Requirement: Open a compatible catalog.
- **C2:** Keep records and audit history. No purge command. Kind: invariant. Destination: spec: specs/library-storage/spec.md → Requirement: Commit an audited mutation.
- **C3:** Do not invalidate cursors on writes or store a signing key. Kind: rejected alternative. Destination: doc comment: packages/assetweave_core/lib/src/pagination.dart KeysetCursor.
- **C4:** OS lock policy and location checks land in M2. Kind: deliberate gap. Destination: doc comment: packages/assetweave_core/lib/src/library.dart Library.open.
- **C5:** From the first build that can open a user library (the M1 release zip) on, never edit a numbered migration that has shipped. Add `000N_*.dart` instead. A later baseline must preserve an upgrade path from every shipped `user_version` to the current schema. Kind: invariant. Destination: doc comment: packages/assetweave_core/lib/src/store/migrations/0001_v1.dart schemaV1.
- **C6:** Flutter calls the synchronous core off the UI isolate. Kind: invariant. Destination: doc comment: packages/assetweave_core/lib/src/library.dart Library.open.
- **C7:** M1 writes no project search documents. When search lands, backfill one document per existing project revision and mark the latest revision current. Kind: deliberate gap. Destination: doc comment: packages/assetweave_core/lib/src/mutation/mutation.dart ProjectMutationProjection.
- **C8:** Any directory entry occupies a folder without a catalog. A later change must keep `locks`, `logs`, and `settings.json` out of a new library until the catalog exists, or amend the folder policy before using those entries. Kind: invariant. Destination: spec: specs/library-storage/spec.md → Requirement: Open a compatible catalog.
- **C9:** Every immutability guard also rejects an insert that collides with an existing key. SQLite `REPLACE` deletes rows without firing delete triggers when recursive triggers are off. Kind: invariant. Destination: doc comment: packages/assetweave_core/lib/src/store/migrations/0001_v1.dart schemaV1.

## Diagrams (FULL)

### T1. Components

```mermaid
flowchart LR
  Adapters[Future app and MCP adapters] --> Core[Typed core API]
  Core --> Library[Library and store]
  Core --> Projects[Project catalog]
  Projects --> Mutation[Mutation engine]
  Mutation --> Library
  Library --> SQLite[(catalog.sqlite)]
```

### T2. Catalog open

```mermaid
stateDiagram-v2
  [*] --> Resolve
  Resolve --> Probe: catalog exists
  Resolve --> Bootstrap: folder absent or empty
  Resolve --> Refused: catalog missing and folder occupied
  Probe --> Refused: unsupported or unreadable
  Probe --> Configure: supported schema
  Bootstrap --> Configure: create catalog
  Configure --> Ready: no pending migration
  Configure --> Migrate: WAL enabled
  Migrate --> Ready: version 1 committed
```

### T3. Concurrent writes

```mermaid
sequenceDiagram
  participant A as Writer A
  participant S as SQLite
  participant B as Writer B
  A->>S: BEGIN IMMEDIATE and revision check
  B->>S: BEGIN IMMEDIATE waits
  A->>S: Write revision and audit, then commit
  S-->>B: Acquire write lock
  B->>S: Check its expected revision
  S-->>B: Return current record on mismatch
```

### T4. Page boundary

```mermaid
flowchart LR
  Input[Query, limit, cursor] --> Validate[Validate and decode keyset]
  Validate --> Read[Read rows and watermark in one snapshot]
  Read --> Output[Page plus cursor at last returned row]
```

## State & Ownership (FULL)

| State | Owner | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Resolved path and connection | Each core instance | Open through close | Resolve on next open. Close on failed initialization. | Each instance's inputs and open connection |
| Schema version | Migration runner under SQLite's exclusive transaction | Catalog lifetime | Apply numbered migrations once. Never reset a version on open. | `PRAGMA user_version` |
| Current project | Project catalog via mutation engine | Catalog lifetime | Each update commits a new current record. | `projects` |
| Typed history | Project catalog via mutation engine | Catalog lifetime | A snapshot is append-only. A read joins its audit event. | `project_revisions` |
| Watermark and audit | Mutation engine | Catalog lifetime | The commit advances both; rollback changes neither. | `mutation_clock` and `audit_events` |
| Authority evidence | Mutation engine | Catalog lifetime | Append-only. Projects do not require authority. | `authorities` |
| Cursor position | Caller | Between page requests | Discard on query or limit change. Never invalidate on writes. | Last sort key in the token |

## Failure & Visibility (FULL)

| Component | Failure | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Library resolver | The selected path or pointer is unusable | Correct the selected source. Do not fall back. | Yes | Caller receives `SERVICE_UNAVAILABLE`. |
| Store | Incompatible catalog, failed bootstrap, SQLite busy, or an unexpected open failure such as a missing bundled SQLite library | Close any opened connection. SQLite rolls back interrupted transactions. A later open can migrate an empty version-zero catalog. | Yes, after fixing a durable failure | Caller receives a safe reason. Unexpected failures return generic `SERVICE_UNAVAILABLE` without a local path, SQL, or a stack trace. |
| Mutation engine | Revision mismatch, write lock unavailable, or a write, projection, or commit fails | Roll back only a transaction that began. Re-read after conflict. | Only with a fresh revision or known rollback | The caller sees `CONFLICT` with `current`, the specified busy message for a failed lock acquisition, or a sanitized failure. |
| Project reads | Missing ID or rejected input | Correct the ID or input. Restart from the first page after an invalid cursor. | Yes | Caller receives `NOT_FOUND` or `INVALID_REQUEST`. |

## Resource Bounds (FULL)

| Work | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Folder inspection | Read at most one directory entry after an absent catalog check. | Refuse an occupied folder; read no unrelated file. | None for local filesystem calls in the synchronous core. | Same work regardless of file count. |
| SQLite contention | One writer, 5000 ms busy timeout per connection. | On failed write-lock acquisition, return `SERVICE_UNAVAILABLE`: `The library is busy; nothing was changed.` Do not retry internally. | SQLite busy timeout | More writers can receive a busy error; no queue in Dart. |
| Project or history page | Limit + 1 rows. Limits in the project catalog spec. | Return a cursor if the extra row exists. | No independent read timeout. | An index seek precedes each page. History growth does not grow the page result. |
| Audit and revisions | One event and one snapshot per project mutation. | No retention cap. | Same transaction as the write. | Disk use grows with committed writes. No reload of complete history. |
| Request or cursor decoding | Project field limits and cursor limit in the project catalog spec. | Reject invalid input before the write or page query. | None | Same limits. |

## Flow & State Gaps (FULL)

- Resolve library settings through the supplied environment map and `PlatformPaths`, the path seam in DESIGN.md §8. Only production defaults read the process environment. Tests point both profile folders at the test's absolute temporary directory.
- Open an existing catalog with `OpenMode.readOnly`, a busy timeout, and `trusted_schema=OFF`. Inspect `user_version`; for version zero, look for any non-internal schema object. Close the probe even on failure. Open the known file with `OpenMode.readWrite`, not create mode, so a catalog lost after the probe does not get replaced. Verify the supported schema again on the writable connection before persistent changes.
- Use create mode only for the new-folder path. If an initial directory scan sees entries after the catalog existence check, recheck whether a second opener created the catalog. If it did, follow the existing-catalog path. Otherwise refuse. An occupied folder with a version-zero empty database next to `artwork` or `staging` also fails closed.
- Check the bundled SQLite version, FTS5, and DQS configuration. After verifying the catalog, set and verify WAL before starting a migration. A read-only probe can ignore uncommitted WAL frames after a crash. It cannot roll back a hot rollback journal. Apply migrations under `BEGIN EXCLUSIVE`, check the version inside the transaction, and commit each schema change and its version together. No process may migrate an existing newer catalog. The external migration lock and Windows location checks remain M2 work (ROADMAP.md:278-281).
- The core fixes the actor at open and calls one injected clock per write. Convert that instant to UTC, truncate to milliseconds, and use it for all rows in the mutation. Check schema first, authority second for commands that require it, revision inside the write transaction, then domain rules. Project requests do not take authority. The internal mutation engine accepts validated authority evidence and a transaction-local projection callback; M1 registers no project search projector.
- Keep project and history inputs and results typed. Provide strict decoders for map input at the core boundary so later adapters can reject unknown keys without duplicating limits. Treat an absent project in a revision-checked update as a conflict with `current: null`; direct reads and history of an absent project are `NOT_FOUND`.
- Encode the cursor as base64url of the canonical fields `k`, `l`, `q`, `v` in that order. Hash the query identity, including the project ID for history. A project key is `[name, id]`; a history key is `[revision]`. Check the envelope, version, limit, hash, and key types before SQL. Bind key values as SQL parameters. Anyone may manufacture a valid position; the token is not an authorization check.
- SQLite gives each page one snapshot. A rename can move a project across the cursor between snapshots. A project inserted before the position requires a refresh. Revision keys never change, so later history pages neither repeat nor skip surviving revisions after the cursor.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why | Evidence that would change the call |
|---|---|---|---|
| Read-only probe and fail-closed open | Yes | Opening an unknown or missing catalog as writable can change owned files or lose track of artwork. | None within the accepted folder policy. |
| SQLite migration transaction | Yes | Concurrent openers must not migrate the same version twice. An interrupted migration must not publish half its schema. | M2 adds the OS lock without removing this transaction. |
| History and identity guards | Yes | A SQL write that mutates a snapshot or deletes a current project would break history even if it did not use the project API. | None within ADR-012 and ADR-018. |
| Per-page read transaction | Yes | A second connection can commit between the page query and the watermark read. | A single statement that returns both from the same snapshot could replace it. |
| Signing, cursor state, or automatic retry | No | The cursor grants no access. Retries would obscure conflicts or ambiguous errors. | A new trust boundary or evidence of recoverable contention. |
| OS location policy or file lock | No | ROADMAP assigns them to M2. The SQLite transaction serializes catalog migration in M1. | M2 starts. |

## Risks / Trade-offs

- An editable sort key gives up exact-once list traversal under concurrent renames. The caller can refresh the list. History has immutable sort keys.
- The initial SQLite file may exist after a process dies before the first transaction commits. A later opener validates its version and schema before migrating it.
- SQL and catalog writes are synchronous. The adapters must not call this core on the Flutter UI isolate.

## ADRs

- **In force, constraining this change:** ADR-003, ADR-004, ADR-006, ADR-007, ADR-010, ADR-011, ADR-012 except its squash-before-1.0 clause, ADR-016, ADR-017, ADR-018, ADR-024.
- **To record during apply:** ADR-025 supersedes only ADR-003's `.sql` asset wording and ADR-012's migration file name. ADR-026 supersedes only ADR-012's squash-before-1.0 clause and records D6. Update DESIGN §8 and §10 to match, §9.2 for absolute paths, and §9.5 for the fail-closed opening rules.

## Open Questions

None.
