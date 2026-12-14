# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | The app dispatches typed messages through a local host to the core (`apps/assetweave_app/lib/src/core_host.dart:551-562`). Decisions add a core module and reuse the catalog and mutation engine. |
| T2 State | Yes | Candidates already have review states, and slots already hold a nullable selection (`packages/assetweave_core/lib/src/store/migrations/0002_catalog.dart:32-57`). Decisions write those fields and retain their history. |
| T3 Concurrency | Yes | The engine checks revisions under `BEGIN IMMEDIATE` (`packages/assetweave_core/lib/src/mutation/mutation.dart:77-85`). App and agent calls can contend on that transaction. |
| T4 Boundaries | Yes | The open catalog uses four numbered migrations (`packages/assetweave_core/lib/src/library.dart:214`). This change adds one migration and typed app-host commands. |
| T5 Volume | Yes | Each accepted decision retains a revision and a history row. History needs indexed pages. |
| T6 Risk | Yes | The engine already takes its actor from the open channel and records authority separately (`packages/assetweave_core/lib/src/mutation/mutation.dart:89-105`). Decisions must not trust stored text as authorization. |

TIER: FULL

## Context

Scope and milestone checks are in `proposal.md`. The open facade creates one mutation engine with the supplied channel and clock and shares it with its catalogs (`packages/assetweave_core/lib/src/asset_weave.dart:49-72`). The app opens its host with `Channel.app` (`apps/assetweave_app/lib/src/core_host.dart:91-107`). Candidate placement starts unreviewed without a slot write (`packages/assetweave_core/lib/src/candidates.dart:187-204`); hiding a candidate preserves review and adds a snapshot in the same mutation (`packages/assetweave_core/lib/src/candidates.dart:211-242`). Asset and slot edits keep stage and selection respectively (`packages/assetweave_core/lib/src/asset_slot_catalog.dart:65-83,187-212`).

Catalog snapshots carry the audit event. Their history reader joins audit and authority, with one read transaction for items and watermark (`packages/assetweave_core/lib/src/catalog_store.dart:68-80,103-145`). The slot's selection pointer already has a deferred same-slot foreign key (`packages/assetweave_core/lib/src/store/migrations/0002_catalog.dart:38-45`). The engine inserts authority before domain writes, then inserts the audit event once (`packages/assetweave_core/lib/src/mutation/mutation.dart:89-127`). Reuse this order for a rejection that also writes selection history.

## Decisions

### D1: Keep decision history alongside catalog snapshots

- **Choice:** Add a decisions module in core. Reuse catalog row loading and snapshot insertion for candidate, slot, and asset revisions. Decisions update only review, selection, or stage plus revision and timestamp where present. The module appends the three typed decision histories in the same mutation. Each row has its own ID, owner revision, authority ID, and audit event ID. The historical selection's artifact identities come from its immutable candidate references.
- **Rejected:** Derive decision history from audit JSON. That loses indexed decision history and makes disposition and historical references depend on parsing audit snapshots.
- **Reversal cost:** Medium; replacing a persisted history format requires a migration.
- **Important:** Yes; persists the typed history and revision coupling specified in DESIGN §§10–12 and ADR-012.
- **Chosen by:** user, through the accepted decision inventory and architecture.

### D2: Separate malformed input, authority, and revision failures

- **Choice:** Validate IDs, field combinations, positive revisions, and text bounds before authority. An app-supplied instruction is invalid. No instruction or only whitespace produces `MISSING_AUTHORITY` on the agent channel. The app action text comes from the operation and its explicit inputs, not stored labels: `App action: review candidate <id> as <state>` with `; reject selected: <disposition>` and, for replace, ` with candidate <id>`; `App action: select candidate <id> in slot <id>` or `App action: clear selection in slot <id>`; `App action: set human stage for asset <id> to <stage>` or `App action: clear human stage for asset <id>`.
  Stage action text uses the same trimmed stage as the stored record.
- **Choice:** Under the lock, check the following for review, in order:
  1. Check the reviewed candidate revision. A stale record returns `CONFLICT` with its full current snapshot; a missing primary record returns `CONFLICT` with `current: null`.
  2. Check any supplied slot revision, using the same conflict contract.
  3. Check replacement existence (`NOT_FOUND` if absent) and revision (`CONFLICT` if stale).
  4. Check disposition applicability and required selected-rejection fields. Violations return `INVALID_REQUEST`.
  5. Check that the current replacement is a different candidate in the same slot. A mismatch returns `CONFLICT` with the replacement as current.

  For selection, check the slot revision, then candidate existence and revision if selecting, then slot membership. For stage, check the asset revision. These checks use the same primary and referenced-record errors.
- **Rejected:** Treat all missing records as `NOT_FOUND`, or classify blank agent instructions as a general validation error. Primary writes would no longer follow the catalog's optimistic-read contract (`packages/assetweave_core/lib/src/catalog_store.dart:43-51`), or the agent would not get the authority error specified by ADR-006.
- **Reversal cost:** Medium; the desktop needs the right current record for conflict handling, and later MCP tools must preserve the same error codes.
- **Important:** Yes; callers rely on error precedence and authority requirements.
- **Chosen by:** user.

### D3: Return a committed decision through one app-host operation family

- **Choice:** Expose typed `reviewCandidate`, `selectCandidate`, `setAssetStage`, `getSlotDecision`, `candidateReviewHistory`, `slotSelectionHistory`, and `assetStageHistory` methods on `AssetWeave`. Put corresponding sealed `DecisionCommand<T>` values behind one `decision<T>` app-host operation, as the host does for media and setup (`apps/assetweave_app/lib/src/core_host.dart:559-562`). Both host implementations forward the result and existing errors. No screen or MCP tool calls these methods in this change.
- **Choice:** The core's slot state has `{slot, selected: {candidate} | null}`. Review returns `{candidate, decision, selection, selectionDecision}`; selection returns `{selection, decision}`; stage returns `{asset, decision}`. Selection effects are explicit in the returned selection decision, including its audit event ID; callers need not infer a write from the slot's current state. Export can distinguish a new recorded selection from a changed target using `previous` and `next`. No export hook runs here.
- **Rejected:** Delay the app host until the UI change or pass arbitrary requests through the media operation. The UI would need another service change, or non-media mutations would have to enter through the media family.
- **Reversal cost:** Medium; later UI, export, and MCP changes use the types and committed audit reference.
- **Important:** Yes; binds the callers' shared core interface.
- **Chosen by:** user.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | Core and app service | Screens, export, or MCP tools here | Medium | Yes | User |
| S2 | Targets | Whole artifacts only | Clip fields before clip support | Medium | Yes | User |
| D1 | History | Typed rows and catalog snapshots in one audit | Audit JSON as history query | Medium | Yes | User |
| D2 | Error and authority contract | Validation and authority, then revisions, disposition applicability, and replacement membership | Generic absence and blank-instruction errors | Medium | Yes | User |
| D3 | Handoff | Typed core results and one app-host family | Delay the host or reuse media | Medium | Yes | User |

## Assumptions

None.

## Carried constraints

- **C1:** A rejection that clears or replaces selection produces one authority and one audit event across both decisions and snapshots. Kind: invariant. Destination: spec: `specs/artwork-decisions/spec.md` → Requirement: Require an explicit disposition when rejecting the selected candidate.
- **C2:** The export change can use a selection decision's audit reference and prior and next targets only after the core mutation commits. This change performs no export. Kind: deliberate gap. Destination: doc comment: `packages/assetweave_core/lib/src/decisions/decision_records.dart` `SlotSelectionDecision`.
- **C3:** Stored artwork metadata and prior instructions do not authorize a new decision. Kind: invariant. Destination: spec: `specs/artwork-decisions/spec.md` → Requirement: Retain the human authority for every decision.
- **C4:** Capture, candidate placement, catalog edits, and reads do not make decisions. Kind: invariant. Destination: spec: `specs/artwork-decisions/spec.md` → Requirement: Keep decision and artwork operations independent.
- **C5:** The MCP change owns tool registration and the agent-facing instruction descriptions. Kind: deliberate gap. Destination: doc comment: `packages/assetweave_core/lib/src/asset_weave.dart` `reviewCandidate`.
- **C6:** Decision tables ship without the clip and playback columns and composite foreign keys in `DESIGN.md` §10. The clip change must add them to populated, immutable tables without dropping history. Kind: deliberate gap. Destination: doc comment: `packages/assetweave_core/lib/src/store/migrations/0005_decisions.dart` `schemaV5`.

## Diagrams

### Modules and authority

```mermaid
flowchart LR
  App[App isolate host] -->|app channel| Core[AssetWeave]
  Agent[Agent core caller] -->|agent channel| Core
  Core --> Decisions[Decisions]
  Decisions --> Catalog[Catalog row access]
  Decisions --> Mutation[Mutation engine]
  Catalog --> DB[(SQLite)]
  Mutation --> DB
```

### Selection state

```mermaid
stateDiagram-v2
  [*] --> Empty
  Empty --> Selected: Select a candidate
  Selected --> Selected: Select again or replace
  Selected --> Selected: Reject and keep
  Selected --> Empty: Clear or reject and clear
  Empty --> Empty: Record an explicit clear
```

### Competing reviews

```mermaid
sequenceDiagram
  participant A as App process
  participant DB as Catalog
  participant B as Agent process
  A->>DB: Lock and check candidate at revision N
  B->>DB: Request lock for revision N
  A->>DB: Commit review N+1, authority, and audit
  DB-->>B: Lock granted
  B->>DB: Check revision, then roll back
  DB-->>B: CONFLICT with candidate at N+1
```

### History references

```mermaid
flowchart LR
  Decision[Typed decision] --> Snapshot[Catalog snapshot at its revision]
  Decision --> Authority[Authority]
  Decision --> Audit[Audit event]
  Snapshot --> Audit
  Audit --> Authority
  Selection[Selection decision] --> Candidates[Previous and next candidate identities]
```

## State & ownership

| State | Writer | Lifetime | Invalidation or rebuild | Authoritative copy |
|---|---|---|---|---|
| Candidate review, slot selection, asset stage | Decisions; catalog create initializes each | Library lifetime | Superseded only by an accepted decision | Current catalog rows |
| Catalog revision counters and snapshots | Catalog and decisions each advance the same counter under the mutation engine | Append-only snapshots | No rebuild; the key rejects duplicate revisions | Catalog revision tables |
| Review, selection, and stage histories | Decisions | Append-only | No update, delete, or replacement | `candidate_reviews`, `slot_selections`, `asset_stage_decisions` |
| Authority, audit, and watermark | Mutation engine | Append-only authority and audit; increasing watermark | No rebuild or partial update | `authorities`, `audit_events`, `mutation_clock` |
| Page position | Caller | One history query | Discard on scope or limit change | Bound cursor |

## Failure & visibility

| Failure | Effect | Recovery | Who sees it |
|---|---|---|---|
| Invalid input or missing authority | No write transaction | Correct the input or supply the human's instruction | App host or agent core caller |
| Stale or wrong-slot reference | No committed decision | Read the matching record and explicitly retry after adopting the current revision | Caller gets the domain error |
| Storage failure or process stops before commit | No partial decision, authority, snapshot, or audit | SQLite rolls back; caller may reload and retry | Caller sees an error or the process exit |
| Process stops after commit but before returning | The decision is already stored | Read history and current state before retrying; no automatic retry | Caller sees the lost connection |
| Migration fails | Earlier schema and data remain as they were (`packages/assetweave_core/lib/src/store/migration.dart:24-31`) | Correct the failure and reopen | Core open caller gets `SERVICE_UNAVAILABLE` (`packages/assetweave_core/lib/src/library.dart:629-648`) |
| Invalid history cursor or missing parent | No page and no write | Restart a page or load an existing record | Caller gets the domain error |

## Resource bounds

| Work | Bound and behavior at the bound | Timeout | At 10x / 100x |
|---|---|---|---|
| Decision request and audit | Text limits from the spec; IDs are canonical; one authority and audit event, up to two edited records and snapshots | SQLite busy timeout (`packages/assetweave_core/lib/src/library.dart:597,690-691`) | Constant number of reads and writes per decision; no artwork I/O |
| History read and app reply | Shared page size 1–50, one extra row for continuation; revision index scoped by owner; authority and audit joined per row | Same SQLite busy policy | Indexed seek, no linear offset walk; page memory does not grow with retained rows |
| App-host dispatch | Existing host request queue; decisions use the host's ordered operation path (`apps/assetweave_app/lib/src/core_host.dart:566-570`) | Existing host lifecycle | No extra queue, worker, cache, or polling loop |
| Retained rows | No total cap: the decision record must survive future revisions | Not applicable | Storage grows with accepted writes, not page traffic |

## Flow & state gaps

1. Validate the entire typed request before authority. Return issue paths named for the submitted fields. Rejected reviews can supply an optional slot revision independently of disposition; if present, check it under the lock, even when the candidate is not selected. A selected rejection without both required fields is invalid. A replacement's ID and revision must travel together with `replace`. Clear has no candidate revision. No clip or playback fields enter the commands.
2. The decisions module returns the specified `MISSING_AUTHORITY` error before calling `mutate()`; the engine's generic message (`packages/assetweave_core/lib/src/mutation/mutation.dart:63-69`) is not used for a decision. Reuse `MutationEngine` to insert one authority at the mutation time. Include its ID in `MutationContext`; build the typed decision metadata from that ID, the channel, the normalized instruction, audit ID, and mutation time. Persist rationale on audit only. Do not copy the audit metadata into separate mutable columns on decision rows.
3. For review, read candidate and slot under the write lock. Write the new candidate snapshot and review row even on a same-state review. `keep` leaves the slot alone. `clear` and `replace` call the same selection writer as direct selection using the same mutation context. If the reviewed candidate was selected before the review, return the slot decision state after it; otherwise return `selection: null`. Use the new candidate record for a kept selection so the result does not report its old review state. Review audit before/after holds the candidate and selected candidate ID, plus disposition after. Direct selection audit holds the previous and next target; use JSON `null` for an empty target. Stage audit holds the full before and after asset record.
4. Add the next numbered migration (`0005_decisions.dart` on the verified base); extend the existing read-only schema probe for the three required tables (`packages/assetweave_core/lib/src/library.dart:734-791`). Keep shipped migrations unchanged. Scope historical selection foreign keys to the slot via `(candidate_id, slot_id)`, link reviews to the candidate/artifact pair, and couple each row by owner and revision to its catalog snapshot. Use deferred audit foreign keys, unique owner/revision keys, and update, delete, and conflicting-insert guards for all protected unique keys. Leave all existing stage, review, selection, authority, and audit data unchanged on upgrade. The app and agent may reopen against the migrated database with the existing migration lock (`packages/assetweave_core/lib/src/library.dart:544-556,605-626`).
5. Load slot decision state with a read transaction; load the three histories using the existing revision keyset and a snapshot of the watermark (`packages/assetweave_core/lib/src/catalog_store.dart:68-80,92-101`). For a history response, resolve selection target artifact IDs through immutable candidate rows. Do not consult visibility, decode bytes, or open a directory. No automatic retry after a stale decision, a busy writer, or a lost response.
6. Port the AE3/AE5 and AE4/AE8 cases to temporary libraries. Check that the retained descendants, source ownership, and artwork bytes stay unchanged. For the mixed-channel race, both real Dart processes open the same temporary library and agree on revision N before an event releases both writers. Assert outcome and cleanup after their exits, not ordering or elapsed time. Inject one fixed clock into both processes and one shared clock into each test that checks timestamps. For rollback, install a SQLite trigger in the test library that aborts the final audit insert after both decision writes; do not add a production fault hook. Exercise app-host dispatch against a real `IsolateCoreHost` (`apps/assetweave_app/lib/src/core_host.dart:280-288`) and the existing error envelope. Test `upgrades the previous schema without rewriting the catalog` in `decision_migration_test.dart` on a temporary library seeded through the previous migration list.

## Mechanism ledger

| Mechanism | Build? | Reason |
|---|---|---|
| SQLite write lock, authority, watermark and audit | Reuse | A second writer must see the revision committed by the first. |
| Typed history rows, immutable triggers, and catalog snapshot foreign keys | Yes | History is durable and selection references must still belong to the same slot. |
| Existing app-host and cursor conventions | Reuse | The UI needs typed commands; later history needs bounded reads without adapter-owned rules. |
| Extra export queue, data cache, clip fields, or transport registry | No | This change commits catalog decisions only. Separate roadmap changes own those responsibilities. |
| Automatic rebase of a stale decision | No | The caller must see the winning record and choose again; implicit adoption can overwrite a human choice. |

## Risks / trade-offs

- A sibling change can land the same migration number. Fetch main before reporting and rebase and renumber this unshipped migration if needed.
- Making a decision about hidden or unavailable art changes no bytes. The app can show a content problem independently; the later export change verifies bytes when it exports.
- The service records reported instructions but cannot verify that an agent quoted a human. No prior text becomes permission to act.

## ADRs

- **In force:** ADR-001, ADR-003, ADR-004, ADR-006, ADR-012, ADR-017, ADR-018, ADR-020, ADR-024, ADR-025, and ADR-026.
- **To record during apply:** None. The decision history and transactional effects implement §§10–12 and the roadmap contract; they do not supersede an ADR.
