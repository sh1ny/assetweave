# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | The core adds file storage. MCP startup already opens core before serving (`apps/assetweave_mcp/lib/src/server.dart:23-36`). |
| T2 State | Yes | A staged directory becomes published through a durable rename (`DESIGN.md:1434-1448`). |
| T3 Concurrency | Yes | The app and any number of MCP processes may share the library (`DESIGN.md:392-397`). |
| T4 Boundaries | Yes | The manifest is a versioned on-disk contract (`DESIGN.md:1438-1439`). |
| T5 Volume | Yes | The store retains incomplete stages and published orphans (`DESIGN.md:191-192`). |
| T6 Risk | Yes | A linked path can redirect a read or write (`DESIGN.md:507-522`). |

TIER: FULL

## Context

Scope and rollout are in `proposal.md`. `AssetWeave.open` opens one `Library` for its catalogs (`packages/assetweave_core/lib/src/asset_weave.dart:20-36`). `Library.open` checks the location before probing or creating SQLite (`packages/assetweave_core/lib/src/library.dart:134-162`). Its Windows location check normalizes the requested path and resolves the parent and candidate (`packages/assetweave_core/lib/src/library_security.dart:32-71`). The new requested-root check belongs between drive validation and resolution. A version-zero catalog next to either content path is already rejected (`packages/assetweave_core/lib/src/library.dart:303-321`). Preserve that behavior by deferring creation of the store directories until the first write.

The catalog has a future `artifacts(id)` reference (`packages/assetweave_core/lib/src/store/migrations/0002_catalog.dart:49-55`) and ships no parent table (`packages/assetweave_core/lib/src/store/migrations/0002_catalog.dart:4-5`). The error enum already names `CONTENT_UNAVAILABLE` (`packages/assetweave_core/lib/src/errors.dart:1-8`). MCP startup already has an injected path-free stderr writer and keeps a refused library available for tool discovery (`apps/assetweave_mcp/lib/src/server.dart:14-38`).

## Decisions

### D1: Check the requested root before resolution

- **Choice:** Validate Windows path syntax and the requested fixed drive first, then inspect the requested leaf without following it. Preserve the existing canonical location checks. Inspect the canonical library and any existing store roots before the SQLite probe or writes. At content access, inspect the library root and each directory beneath it and open existing content files without following the final entry. Check file attributes, disk file type, link count, and size on the handle used to read. Reuse the pinned Win32 bindings. Do not write or inspect ACLs. Preserve non-Windows catalog behavior; the new content operations require Windows and have no weaker fallback.
- **Rejected:** Inspect just the resolved root or use Dart's generic file type to check Win32 reparse tags and link count; neither establishes the required facts.
- **Reversal cost:** Low. The OS details stay inside the core content and location modules.
- **Important:** yes, affects refused opens and whether content paths can be followed.
- **Chosen by:** user, through ADR-010, the location handoff, and Windows-first scope.

### D2: Separate reservation ownership from registration

- **Choice:** A core-internal `ContentStore` rooted at the accepted library path stages and publishes content; it takes no database connection. A successful exclusive directory creation grants the caller a reservation tied to that store and artifact. Publication consumes that reservation only on success. A failure leaves evidence; explicit release removes only the reservation directory and never recurses. Read methods cannot see staged bytes. Reconciliation accepts registration facts (artifact ID and operation ID) from its caller without inferring registration from disk. `AssetWeave.reconcileContent()` supplies the empty set permitted by schema 2; `capture-core` replaces that input with the actual catalog snapshot when it adds `artifacts`.
- **Rejected:** Use a database row for the reservation or query a table that has not shipped. That couples durability to catalog registration and makes crash evidence ambiguous.
- **Reversal cost:** Medium. Capture will compose this storage interface with its transaction.
- **Important:** yes, binds publication order and the capture seam.
- **Chosen by:** user, through the accepted layout, ROADMAP CS-4 and CS-12, and the decision not to create an artifact table here.

### D3: Make the manifest authoritative after validation

- **Choice:** Store the §13.1 schema as an object with exact envelope and member fields. Capture owns the contents of `metadata`; this module checks that it is an I-JSON object and fingerprints it as stored. Use lowercase SHA-256 and RFC 8785, sorting keys by UTF-16 code units and preserving array order and Unicode values. Reject invalid Unicode, duplicate keys, and non-finite numeric values. Convert metadata numbers to IEEE 754 binary64 before serialization, including the rounding that can occur for integers outside ±(2^53−1). Use the SDK's shortest representation with ECMAScript zero and integer spelling. Verify with RFC 8785 and JavaScript fixtures. Add no production dependency for canonicalization. Write files with exclusive creation, bounded streaming, and `FlushFileBuffers`. Reserve using exclusive directory creation, validate staged sizes and names again, remove the staging marker, rename without replacement or copy, flush the artwork parent, then release the reservation. Published identity comes only from the manifest.
- **Rejected:** Read a second marker for published operation lookup, or use Dart JSON insertion order as a fingerprint. The former can disagree with the manifest; the latter does not meet ADR-011.
- **Reversal cost:** High once captures exist. Changing canonical bytes would invalidate stored fingerprints.
- **Important:** yes, binds the persisted format and capture replay.
- **Chosen by:** user, through ADR-011, §13.1, and the operation-marker and numeric serialization decisions.

### D4: Keep file I/O out of MCP transport and the app UI

- **Choice:** On Windows MCP calls the core report at startup and prints only counts for non-empty categories, before the existing ready banner. A failed scan is reported with a path-free diagnostic and does not make an otherwise open catalog unavailable. On non-Windows MCP skips the scan without an output change. No app adapter or UI changes. Disk reads are synchronous in core, on the app's existing background isolate when capture adopts them. The MCP scan is before stdio service starts.
- **Rejected:** Add a recovery tool or a desktop screen here, or make MCP perform its own walk. These would add scope or duplicate the content checks.
- **Reversal cost:** Low. The core report can serve both adapters.
- **Important:** yes, changes startup output.
- **Chosen by:** user.

### D5: Check structure at startup and hash on demand

- **Choice:** Compare registered identity with the validated manifest and inspect member presence, regular file type, link count, and exact size. Do not read member bytes for reconciliation. Explicit member verification and original reads stream the digest.
- **Rejected:** Hash all registered bytes at startup with a time or byte cutoff. It delays MCP startup and could hide later entries behind the cutoff.
- **Reversal cost:** Low. A deliberate full integrity check can use the same explicit verification.
- **Important:** yes, defines the coverage and startup cost of the report.
- **Chosen by:** user.

### D6: Allow an explicit retry before rename

- **Choice:** Make no automatic retries. Before a successful rename, the holder of the same live reservation can explicitly retry. A missing marker after marker removal does not block the retry, but the stage and manifest must still match the held artifact and operation and every member must pass the same checks. A successful rename ends the staged state, including when a later flush or release fails.
- **Rejected:** Refuse all retries and require new staging under a new ID after a transient rename failure.
- **Reversal cost:** Medium. Capture must distinguish an available stage from an already moved directory.
- **Important:** yes, defines valid transitions and retry behavior for capture.
- **Chosen by:** user.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Storage and registration | Files here, registration in capture | A second registry | Medium | Yes | User |
| S2 | Startup reporting | Core and MCP now, desktop with capture UI | Defer both or add UI now | Low | Yes | User |
| S3 | Published identity | Manifest only | Two published identity files | Medium | Yes | User |
| D1 | Link checks | Requested root and Win32 content checks | Resolved path alone | Low | Yes | User |
| D2 | Ownership | Filesystem reservation and independent catalog registration | Database reservation | Medium | Yes | User |
| D3 | Published format | Versioned manifest and RFC 8785 fingerprint | Marker lookup or insertion-order JSON | High | Yes | User |
| D4 | Startup integration | Thin Windows MCP adapter | Transport-owned walk | Low | Yes | User |
| D5 | Scan coverage | Metadata and file facts at startup | Byte hashing with cutoff | Low | Yes | User |
| D6 | Pre-rename retry | Explicit retry under live reservation | Require a new stage on any failure | Medium | Yes | User |

## Assumptions

- **A1:** The first supported library filesystem permits `FlushFileBuffers` on an artwork directory opened for write with backup semantics. A Win32 probe on a temporary local directory succeeded. Other fixed-drive filesystems were not tested. If the flush fails, publication fails and retains evidence; see D3.

## Carried constraints

- **C1:** `capture-core` owns artifact registration and supplies its catalog snapshot to reconciliation. Publish and flush files before registering. Kind: deliberate gap. Destination: doc comment: `packages/assetweave_core/lib/src/content/content_store.dart` `ContentStore.reconcile`.
- **C2:** A published orphan's operation ID comes only from a validated manifest. Kind: invariant. Destination: spec: `specs/content-store/spec.md` → Requirement: Validate versioned manifests on read.
- **C3:** Every original read verifies the exact bytes it returns; no positive verification can outlive that read. Kind: invariant. Destination: spec: `specs/content-store/spec.md` → Requirement: Verify bytes before returning an original.
- **C4:** The capture UI owns the desktop notice. Kind: deliberate gap. Destination: doc comment: `packages/assetweave_core/lib/src/asset_weave.dart` `AssetWeave.reconcileContent`.
- **C5:** Reconciliation describes evidence without repairing it. Kind: invariant. Destination: spec: `specs/content-store/spec.md` → Requirement: Reconcile without repairing.

## Diagrams (FULL)

### File ownership and callers

```mermaid
flowchart LR
  MCP[MCP startup] --> Core[AssetWeave]
  Core --> Store[Content store]
  Store --> Files[staging and artwork]
  Core --> DB[Catalog connection]
```

### Publication states

```mermaid
stateDiagram-v2
  [*] --> Staging: Create stage and marker
  Staging --> Reserved: Create exclusive reservation
  Reserved --> ReadyToMove: Verify and remove staging marker
  ReadyToMove --> Moved: Atomic no-replace rename
  Moved --> Published: Flush parent and release reservation
```

### Competing publishers

```mermaid
sequenceDiagram
  participant A as Publisher A
  participant FS as Filesystem
  participant B as Publisher B
  A->>FS: Create reservation
  FS-->>A: Created
  B->>FS: Create same reservation
  FS-->>B: Already exists
  A->>FS: Rename without replacement
  A->>FS: Flush parent, then release
```

### Recovery input and output

```mermaid
flowchart LR
  Registration[Registered artifact and operation IDs] --> Walk[Read-only reconciliation]
  Staging[Staging and reservations] --> Walk
  Artwork[Artwork and manifests] --> Walk
  Walk --> Report[Staging, orphan, unavailable entries]
  Report --> Counts[MCP stderr: counts only]
```

## State & Ownership (FULL)

| State | Owner | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Stage and marker | Stage creator | Creation until rename, or retained after failure | No automatic cleanup | `staging/<artifactId>/` |
| Reservation | Caller that acquired it | Acquire until release; retained on crash | Report leftovers without clearing them | `artwork/.reserve-<artifactId>/` |
| Published descriptor and bytes | Store publisher; no subsequent writer | Library lifetime | Verification can refuse, not repair | `artwork/<artifactId>/` |
| Registration | Future capture mutation | Catalog lifetime | Stored and read by capture | Caller snapshot for this walk |
| Recovery report | One reconciliation call | Until the caller next scans | Recompute, never persist | Observed directories and supplied registration facts |

## Failure & Visibility (FULL)

| Component | Interruption | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Stage writer | Copy or flush fails | Retain available stage files and marker | A new attempt cannot overwrite an existing stage | Core caller and reconciliation |
| Publisher before rename | Validation, marker removal, or rename fails | Leave the stage; recover ID from the marker or validated manifest | Same live reservation can explicitly retry after full stage revalidation | Core caller and reconciliation |
| Publisher after rename | Flush or release fails | Retain the published directory and any reservation; no automatic registration | Verify the orphan before later replay | Core caller and reconciliation |
| Reader | Missing, linked, oversized, invalid, or corrupted content | Return no bytes on failure | A later read verifies afresh | Core caller |
| Reconciliation | Entry disappears, is unsafe, or cannot be read | Report the entry as applicable without reading its target. A whole-root failure is a path-free error. | Read-only and repeatable | Core caller; MCP stderr for startup |

## Resource Bounds (FULL)

| Work | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Manifest | 384 KiB; one UTF-8 decode and canonical fingerprint per manifest read | Refuse oversized input before loading it | None added | Processes manifests one at a time |
| Members | §6.1 bounds: 32 MiB each, 128 members, 128 MiB described per artifact | Reject input outside these bounds; count bytes while copying | Source stall policy belongs to capture | Transfers and hashes one member at a time in bounded chunks |
| Original read | One bounded buffer for the exact result; reusable native I/O chunk | Reject a changed length or digest before yielding the result | None added | No cache or second full copy |
| Walk | Two non-recursive directories, at most one bounded manifest per checked artifact, and at most one file information probe per registered member | Report all findings; no cap hides retained evidence | None added | At 10x/100x entries, at most 10x/100x per-entry I/O for the same mix. No member data is read. Memory grows with findings and registration lookup. |

## Flow & State Gaps (FULL)

- Create `staging` and `artwork` only after a catalog has opened, on a store write that needs them. On concurrent root creation, the losing caller verifies the root before proceeding. No reader or scan creates missing roots.
- Validate ID and ordinal before forming child paths. Paths come from controlled components; descriptor names verify against the generated names and are never interpreted as paths. Sharing can fail a read or write rather than returning an unverified result. Deliberate concurrent replacement by another same-user program remains outside ADR-010's threat model.
- Check staged files against the manifest before moving. Verification on original reads checks the full digest even if file size has not changed. The publish check does not need a third pass over member bytes already hashed during staging.
- Between marker removal and rename, read the operation ID from the staging manifest if the marker is absent. Between rename and catalog registration the directory is an orphan. With concurrent capture, reconciliation can observe either side of that gap; it is a report, not a transaction or a decision to replay.
- Classify `artwork/.reserve-<uuid>` as incomplete staging before considering published orphans. When both a published orphan and its reservation remain, the report contains one in each category.
- Reconciliation reports unreadable or non-UUID directory evidence with the observed name and no operation ID. The MCP adapter does not log those names. Registered content is unavailable if identity, manifest, or member safety, presence or size fails the check. A same-size byte change needs an explicit verification or original read.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why | Evidence that would change the call |
|---|---|---|---|
| Exclusive create and no-replace rename | Yes | Another process can publish while this process holds only its own state | None while the library supports concurrent opens |
| Native no-follow checks and flush calls | Yes | Links can redirect content; a failed directory flush must not be reported as durable publication | A platform API with equivalent guarantees |
| Strict JSON checks and canonical serializer | Yes | Dart's standard decoder accepts duplicate keys and does not produce JCS ordering or number spelling. Those differences would change persisted fingerprints. | A conforming Dart implementation that meets the same bounds and fixture coverage |
| Per-read hash and bounded output | Yes | A file can be changed without changing its size | None; callers need verified originals |
| Receipt, repair, cache, background crawl | No | The catalog/receipt handoff belongs to capture, and deleting evidence would violate CS-12 | A later change may add explicit recovery or measure the need for a separate diagnostic policy |

## Risks / Trade-offs

- A fixed local filesystem can refuse a directory flush. Treat that as a publication failure and preserve the orphan and reservation instead of claiming durability.
- Startup scan time grows with the number of retained directories and registered members, not their data size. Read bounded manifests and query file facts without reading any member bytes. Do not run reconciliation from ordinary catalog opens.
- Cross-process reconciliation is not an atomic snapshot. Report observations only; `capture-core` still owns the per-operation lock and must recheck before applying replay.

## ADRs

- **In force, constraining this change:** ADR-004, ADR-005, ADR-010, ADR-011, ADR-016, ADR-017, ADR-025, ADR-026.
- **To record during apply:** No superseding ADR. Correct the file-role and replay descriptions in DESIGN §9.1 and §13.2, and state when §13.1 removes the staging marker. Align the CS-3 and CS-13 wording in the roadmap with the approved permissions and startup scope.
