# 01 — Domain model and persistent schema (parity inventory)

Source repo: `F:/Dev/Dart/assetweave` (TypeScript prototype). All citations are repo-relative `file:line`.
Abbreviations: `M1`..`M5` = `apps/server/src/database/migrations/00N-*.sql`; `DB` = `apps/server/src/database/database.service.ts`;
`C/*` = `packages/contracts/src/*.ts`; `CAT.svc|repo|ctl` = `apps/server/src/catalog/catalog.{service,repository,controller}.ts`;
`DEC` = `apps/server/src/decisions/decisions.service.ts`; `REQ` = `apps/server/src/requests/requests.service.ts`;
`PROV` = `apps/server/src/provenance/provenance.service.ts`; `LIN` = `apps/server/src/lineage/lineage.service.ts`;
`PB` = `apps/server/src/media/playback.service.ts`; `CAP` = `apps/server/src/capture/capture.service.ts`;
`CS` = `apps/server/src/capture/content-store.ts`; `PAG` = `apps/server/src/queries/pagination.ts`;
`SRCH` = `apps/server/src/queries/search.service.ts`; `ERRF` = `apps/server/src/runtime/api-error.filter.ts`.

Since the Dart port drops backwards compatibility, the **effective final schema** (after M1..M5) is what matters; section 1 describes that final shape and flags where M2 rewrote M1.

---

## 0. Domain map (one paragraph per concept)

```
Project 1─* Asset 1─* Slot 1─* Candidate *─1 Artifact          (Candidate may also pin a Clip of that Artifact)
Asset 1─* Artifact (captured, immutable)   Artifact 1─* ContentMember   Artifact 1─1 CaptureReceipt
Asset 1─* Request (immutable intent) 0..1─ Slot ; Request 1─* ProposedInput ; Request 1─* RequestOutcome (append-only)
Artifact 1─* Clip 1─* PlaybackRevision (append-only; Clip.current_revision_id pointer)
Artifact 1─* ProvenanceAssertion (one per field) 1─* ProvenanceRevision (append-only; current pointer)
Artifact(output) 1─* InputEdge 1─* InputEdgeRevision (append-only; current pointer; is_effective)  ─> input Artifact [+Clip+PlaybackRevision]
Artifact(output) 1─* LineageGap 1─* LineageGapRevision (append-only; current pointer; is_effective)
Candidate 1─* CandidateReview (append-only)   Slot 1─* SlotSelection (append-only)   Asset 1─* AssetStageDecision (append-only)
AuditEvent (one per mutation, id == mutation clock tick)   Authority (one per decision event)
SearchDocument (+FTS5) projection of every recorded text revision
```

- **Project / Asset / Slot**: mutable "current" rows with integer `revision`, plus an immutable full-snapshot `*_revisions` row per revision (pattern A, "current + snapshot").
- **Artifact**: an immutable captured creative result (1..128 byte members). Identity, bytes and metadata never change.
- **Request**: immutable recorded intent (pre-production). Only its outcome pointer moves; outcomes are append-only revisions. No outcome = `unknown`.
- **Clip / Assertion / InputEdge / LineageGap**: stable identity row + immutable revision rows; identity row holds `current_revision_id` and `revision` (pattern B, "identity + pointer + revisions"). Edges/gaps can be retracted via a revision with `is_effective=0`.
- **Candidate**: placement of a whole artifact or a named clip into a slot. Mutable `review_state`/`revision`; history lives in `candidate_reviews`.
- **Selection**: `slots.selected_candidate_id` (0 or 1 per slot) with history in `slot_selections`.
- **Stage**: optional free-text human label on an asset, `assets.stage`, history in `asset_stage_decisions`.
- **Decisions** (review / selection / stage) always carry an `Authority` (human instruction, channel `browser` or `reported`).

---

## 1. Tables (final schema)

All tables are `STRICT` (M1, M2). Text IDs are UUIDs generated server side (`randomUUID()`), except `audit_events.id` (INTEGER = mutation clock) and `search_documents.id` (rowid). Timestamps are TEXT ISO‑8601 from `new Date().toISOString()` (`YYYY-MM-DDTHH:mm:ss.sssZ`, UTC, ms) (DB:167); several keyset paginations rely on their lexicographic order.

### 1.1 `mutation_clock` (M1:3-7) — singleton, mutable
| col | type | null | default | constraints |
|---|---|---|---|---|
| id | INTEGER PK | no | | `CHECK (id = 1)` |
| watermark | INTEGER | no | 0 | `CHECK (watermark >= 0)` |

Seeded with `(1, 0)`. Incremented by exactly 1 per committed mutation, and the new value **is** the audit event id (DB:178-179). Rolled back with the transaction on failure. Exposed as `DatabaseService.watermark` (DB:159-161) and in every `QueryPage.watermark`.

### 1.2 `authorities` (M1:9-15) — append-only (triggers M1:390-391)
| col | type | null | constraints |
|---|---|---|---|
| id | TEXT PK | no | UUID |
| channel | TEXT | no | `IN ('browser','reported')` |
| instruction | TEXT | no | `length(trim(instruction)) > 0` |
| recorded_by | TEXT | no | actor (`browser`/`bridge`) |
| recorded_at | TEXT | no | |

One row per decision mutation, created inside `mutate` when `options.authority` is given (DB:180-184). Browser instruction is a server-synthesised action string (see 3.6).

### 1.3 `audit_events` (M1:17-28) — append-only after finalisation
| col | type | null | constraints |
|---|---|---|---|
| id | INTEGER PK | no | `CHECK (id > 0)`; = mutation_clock value |
| actor | TEXT | no | `length(trim(actor)) > 0` |
| recorded_at | TEXT | no | |
| target_type | TEXT | no | free text; values used: `project, asset, slot, candidate, candidate-review, slot-selection, asset-stage, request, request-outcome, capture, clip, artifact-claims, assertion, artifact-inputs, input-edge, lineage-gaps, lineage-gap` |
| target_id | TEXT | no | |
| before_json | TEXT | no | `json_valid` |
| after_json | TEXT | no | `json_valid` |
| authority_id | TEXT | yes | FK `authorities(id)` |
| rationale | TEXT | yes | |

Index `audit_target(target_type, target_id, id DESC)` (M1:28).
Triggers: `audit_immutable_update` aborts **unless** both `OLD.before_json = 'null'` and `OLD.after_json = 'null'` (M1:388); `audit_immutable_delete` (M1:389).
Write protocol: insert with `'null','null'` first (DB:185-186), run the change, then `UPDATE ... SET before_json, after_json` (DB:193-194). (See smell S2.)

### 1.4 `projects` (M1:30-38) — mutable current row
| col | type | null | default | constraints |
|---|---|---|---|---|
| id | TEXT PK | no | | |
| name | TEXT | no | | `length(trim(name)) > 0` |
| notes | TEXT | no | `''` | |
| revision | INTEGER | no | 1 | `> 0` |
| created_at | TEXT | no | | |
| updated_at | TEXT | no | | |
Index `projects_name(name)`. No uniqueness on name (same-named projects allowed).

### 1.5 `project_revisions` (M1:39-46) — immutable (M5:2-3)
`project_id` FK projects, `revision` (>0), `name`, `notes`, `audit_event_id` **UNIQUE** FK audit_events; PK `(project_id, revision)`.

### 1.6 `assets` (M1:48-60) — mutable current row
| col | type | null | default | constraints |
|---|---|---|---|---|
| id | TEXT PK | no | | |
| project_id | TEXT | no | | FK projects |
| name | TEXT | no | | non-blank |
| notes | TEXT | no | `''` | |
| stage | TEXT | **yes** | NULL | free text (human label); NULL = no stage |
| revision | INTEGER | no | 1 | > 0 |
| created_at, updated_at | TEXT | no | | |
`UNIQUE(id, project_id)` (composite FK target). Indexes `assets_project_name(project_id, name, id)`, `assets_stage(stage, id)`. Asset never moves project (no API).

### 1.7 `asset_revisions` (M1:61-69) — immutable (M3:9-10)
`asset_id` FK, `revision`, `name`, `notes`, `stage` (nullable), `audit_event_id` UNIQUE FK; PK `(asset_id, revision)`. Written by both catalog edits and stage decisions.

### 1.8 `slots` (M1:73-86) — mutable current row
| col | type | null | default | constraints |
|---|---|---|---|---|
| id | TEXT PK | no | | |
| asset_id | TEXT | no | | FK assets |
| name | TEXT | no | | non-blank |
| normalized_name | TEXT | no | | `length > 0` |
| notes | TEXT | no | `''` | |
| selected_candidate_id | TEXT | yes | NULL | |
| revision | INTEGER | no | 1 | > 0 |
| created_at, updated_at | TEXT | no | | |
`UNIQUE(asset_id, normalized_name)`, `UNIQUE(id, asset_id)`, `FOREIGN KEY(selected_candidate_id, id) REFERENCES candidates(id, slot_id) DEFERRABLE INITIALLY DEFERRED` → **the selected candidate must be a candidate of this very slot** (DB-enforced).

### 1.9 `slot_revisions` (M1:87-97) — immutable (M3:11-12)
`slot_id`, `revision`, `name`, `normalized_name`, `notes`, `selected_candidate_id` (nullable), `audit_event_id` UNIQUE; PK `(slot_id, revision)`; FK `(selected_candidate_id, slot_id) → candidates(id, slot_id)` (not deferred). Written for catalog edits *and* for selection changes.

### 1.10 `requests` (M1:99-114) — intent immutable
| col | type | null | default | constraints |
|---|---|---|---|---|
| id | TEXT PK | no | | |
| project_id | TEXT | no | | composite FK |
| asset_id | TEXT | no | | `FK (asset_id, project_id) → assets(id, project_id)` |
| slot_id | TEXT | yes | | `FK (slot_id, asset_id) → slots(id, asset_id)` (slot must belong to the asset) |
| intent | TEXT | no | | non-blank |
| notes | TEXT | no | `''` | |
| recorded_by | TEXT | no | | |
| recorded_at | TEXT | no | | |
| outcome_revision | INTEGER | no | 0 | `>= 0`; 0 = outcome unknown |
`UNIQUE(id, asset_id, project_id)`. Indexes `requests_asset_date(asset_id, recorded_at DESC)`, `requests_slot(slot_id)`.
Triggers: `requests_intent_immutable` — BEFORE UPDATE OF every column except `outcome_revision` (M1:385); `requests_intent_immutable_delete` (M2:110). Only `outcome_revision` is mutable.

### 1.11 `request_outcomes` (M1:115-123) — immutable (M2:117-118)
`id` PK, `request_id` FK, `revision` > 0, `status IN ('succeeded','failed','cancelled')`, `notes` default `''`, `audit_event_id` UNIQUE FK; `UNIQUE(request_id, revision)`. Index `search_outcome_event(audit_event_id)` (M4:94).

### 1.12 `artifacts` (M1:127-146) — immutable (M1:381-382: update + delete abort)
| col | type | null | constraints |
|---|---|---|---|
| id | TEXT PK | no | |
| project_id | TEXT | no | `FK (asset_id, project_id) → assets` |
| asset_id | TEXT | no | |
| request_id | TEXT | yes | `FK (request_id, asset_id, project_id) → requests` (request must be same asset+project) |
| operation_id | TEXT | no | **UNIQUE** (client idempotency key) |
| kind | TEXT | no | free text; UI vocabulary `png, png-spritesheet, irregular-atlas, gif, png-sequence, opaque` (apps/web/src/features/capture/CaptureForm.svelte:287) |
| name | TEXT | no | (no SQL non-blank check; contract enforces) |
| notes | TEXT | no | default `''` |
| content_directory | TEXT | no | **UNIQUE**; always equal to `id` (CAP:178) |
| captured_at | TEXT | no | |
| recorded_by | TEXT | no | |
`UNIQUE(id, asset_id, project_id)`, `UNIQUE(operation_id, id)`. Indexes `artifacts_asset_capture(asset_id, captured_at DESC, id)`, `artifacts_request(request_id)`, `artifacts_kind(kind, captured_at DESC)`.

### 1.13 `content_members` (M1:147-157) — immutable (M1:383-384)
`artifact_id` FK, `ordinal >= 0`, `stored_name` non-empty (always `NNNN.bin`, 4-digit zero-padded ordinal — CS:132), `source_name` (client filename label), `byte_count >= 0`, `sha256` exactly 64 lowercase hex (`NOT GLOB '*[^0-9a-f]*'`), `media_type` nullable. PK `(artifact_id, ordinal)`, `UNIQUE(artifact_id, stored_name)`.

### 1.14 `capture_receipts` (M1:158-164) — no triggers (but never updated)
`operation_id` PK, `artifact_id` UNIQUE, `fingerprint` 64 lowercase hex, `recorded_at`; FK `(operation_id, artifact_id) → artifacts(operation_id, id)`. The **commit marker** for a capture: an artifact row is only "registered" when its receipt exists (CAP:71-72 joins receipts in every artifact read).

### 1.15 `clips` (M1:169-181) — identity + pointer
`id` PK, `artifact_id` FK, `name` non-blank, `normalized_name` non-empty (same normaliser as slots, PB:128), `current_revision_id` NOT NULL, `revision` > 0, `created_at`. `UNIQUE(id, artifact_id)`, `UNIQUE(artifact_id, normalized_name)`; deferred FK `(id, artifact_id, current_revision_id) → playback_revisions(clip_id, artifact_id, id)` → **current pointer must be one of this clip's revisions**. No rename API (name fixed at creation). No `updated_at`.

### 1.16 `playback_revisions` (final = M2:86-107) — immutable (M2:119-120)
`id` PK, `clip_id`, `artifact_id`, `revision` > 0, `geometry_json`/`frames_json`/`timing_json` (all `json_valid`), `source_kind` NOT NULL, `source_detail` nullable, `audit_event_id` FK (**not unique** after M2). `UNIQUE(clip_id, revision)`, `UNIQUE(clip_id, artifact_id, id)`, `UNIQUE(id, clip_id, artifact_id)`, `UNIQUE(id, clip_id)`; FK `(clip_id, artifact_id) → clips(id, artifact_id)`. Index `search_clip_event(audit_event_id)`.
JSON shapes: `geometry_json` = `PlaybackDescription.geometry`; `frames_json` = int array; `timing_json` = `durationsMs` int array (PB:165).

### 1.17 `proposed_inputs` (M1:200-214) — immutable (M1:386-387)
`id` PK, `request_id` FK, `ordinal >= 0`, `artifact_id` FK, `clip_id`, `playback_revision_id`, `role` (all nullable). `UNIQUE(request_id, ordinal)`; `CHECK` clip and playback revision both null or both non-null; FK `(playback_revision_id, clip_id, artifact_id) → playback_revisions(id, clip_id, artifact_id)`. Index `proposed_inputs_artifact(artifact_id)`.

### 1.18 `provenance_assertions` (M1:216-226, 242) — identity + pointer
`id` PK, `artifact_id` FK, `field` non-blank, `current_revision_id`, `revision`. `UNIQUE(id, artifact_id)`, **`UNIQUE(artifact_id, field)`** (one assertion per field per artifact); deferred FK to `provenance_revisions(assertion_id, artifact_id, id)`. Index `provenance_field(field, artifact_id)`.

### 1.19 `provenance_revisions` (final = M2:10-31) — immutable (M2:111-112)
`id` PK, `assertion_id`, `artifact_id`, `revision`, `state IN ('known','unknown','absent')`, `value_json` nullable `json_valid`, `source_kind` non-blank, `source_detail` nullable, `audit_event_id` (not unique). `UNIQUE(assertion_id, revision)`, `UNIQUE(assertion_id, artifact_id, id)`; `CHECK (state='known' ⇔ value_json IS NOT NULL)`; FK `(assertion_id, artifact_id) → provenance_assertions(id, artifact_id)`. Index `search_claim_event`.

### 1.20 `input_edges` (M1:244-252, 273) — identity + pointer
`id`, `output_artifact_id` FK, `current_revision_id`, `revision`; `UNIQUE(id, output_artifact_id)`; deferred FK to `input_edge_revisions(edge_id, output_artifact_id, id)`. Index `input_edges_output(output_artifact_id)`.

### 1.21 `input_edge_revisions` (final = M2:33-58) — immutable (M2:113-114)
`id`, `edge_id`, `output_artifact_id`, `revision`, `input_artifact_id` FK artifacts, `clip_id`, `playback_revision_id`, `role` (nullable), `is_effective IN (0,1)`, `audit_event_id` (not unique). `UNIQUE(edge_id, revision)`, `UNIQUE(edge_id, output_artifact_id, id)`; `CHECK (input_artifact_id <> output_artifact_id)`; clip/playback both-or-neither; FK `(playback_revision_id, clip_id, input_artifact_id) → playback_revisions(id, clip_id, artifact_id)`. Indexes `input_edge_sources(input_artifact_id)`, `search_input_event`.

### 1.22 `lineage_gaps` (M1:276-284) — identity + pointer
Same shape as input_edges; deferred FK to `lineage_gap_revisions(gap_id, output_artifact_id, id)`.

### 1.23 `lineage_gap_revisions` (final = M2:60-83) — immutable (M2:115-116)
`id`, `gap_id`, `output_artifact_id`, `revision`, `gap_kind IN ('upstream','playback')`, `input_artifact_id` nullable FK, `clip_id` nullable, `description` NOT NULL, `source_kind` NOT NULL, `is_effective IN (0,1)`, `audit_event_id`. `UNIQUE(gap_id, revision)`, `UNIQUE(gap_id, output_artifact_id, id)`; `CHECK ((gap_kind='upstream' AND clip_id IS NULL) OR (gap_kind='playback' AND input_artifact_id IS NOT NULL AND clip_id IS NOT NULL))`; FK `(clip_id, input_artifact_id) → clips(id, artifact_id)`. Index `search_gap_event`.

### 1.24 `candidates` (M1:305-322, M2:8) — mutable (review_state, revision only)
| col | type | null | default | constraints |
|---|---|---|---|---|
| id | TEXT PK | no | | |
| slot_id | TEXT | no | | FK slots |
| artifact_id | TEXT | no | | FK artifacts (any asset/project — cross-asset reuse is allowed) |
| clip_id | TEXT | yes | | FK `(clip_id, artifact_id) → clips(id, artifact_id)` |
| review_state | TEXT | no | `'unreviewed'` | `IN ('unreviewed','reviewed-undecided','approved','rejected')` |
| revision | INTEGER | no | 1 | > 0; revision 1 = placement |
| placed_at | TEXT | no | | |
`UNIQUE(id, slot_id)`, `UNIQUE(id, artifact_id)`, `UNIQUE(id, clip_id, artifact_id)`, unique index `candidate_identity_clip(id, clip_id)` (M2:8).
Partial unique indexes: `candidate_artifact_once(slot_id, artifact_id) WHERE clip_id IS NULL`, `candidate_clip_once(slot_id, clip_id) WHERE clip_id IS NOT NULL` (M1:319-320) → **a target appears at most once per slot**; the same artifact may be both a whole-artifact candidate and (via different clips) clip candidates in one slot; and the same target may be a candidate in many slots.
Indexes `candidates_artifact(artifact_id, slot_id)`, `candidates_review(review_state, slot_id)`. **No immutability triggers** and no revision table of its own.

### 1.25 `candidate_reviews` (M1:323-341) — immutable (M3:3-4)
`id`, `candidate_id`, `artifact_id`, `clip_id`, `playback_revision_id` (clip & pb both-or-neither), `revision` **CHECK > 1** (equals the candidate's new revision), `previous_state`, `next_state` (no CHECK on values), `authority_id` NOT NULL FK, `audit_event_id` UNIQUE FK. `UNIQUE(candidate_id, revision)`; FKs `(candidate_id, artifact_id)`, `(candidate_id, clip_id, artifact_id)` → candidates; `(playback_revision_id, clip_id, artifact_id)` → playback_revisions (pins the exact playback revision observed). Index `search_review_event`.

### 1.26 `slot_selections` (M1:342-367) — immutable (M3:5-6)
`id`, `slot_id` FK, `revision` (= slot's new revision), `previous_candidate_id`, `previous_clip_id`, `previous_playback_revision_id`, `next_candidate_id`, `next_clip_id`, `next_playback_revision_id` (all nullable), `authority_id` NOT NULL, `audit_event_id` UNIQUE. `UNIQUE(slot_id, revision)`. CHECKs: clip/pb both null, or candidate+clip+pb all non-null (for previous and next). FKs: `(prev|next candidate, slot_id) → candidates(id, slot_id)`, `(candidate, clip) → candidates(id, clip_id)`, `(pb, clip) → playback_revisions(id, clip_id)`. Index `search_selection_event`.

### 1.27 `asset_stage_decisions` (M1:368-377) — immutable (M3:7-8)
`id`, `asset_id` FK, `revision` (= asset's new revision), `previous_stage`, `next_stage` (nullable), `authority_id` NOT NULL, `audit_event_id` UNIQUE. `UNIQUE(asset_id, revision)`. Index `search_stage_event`.

### 1.28 `query_cursor_secrets` (M4:2-6)
Singleton `id = 1`, `secret BLOB` length 32, seeded `randomblob(32)`. HMAC-SHA256 key for pagination cursors (PAG:9-19).

### 1.29 `search_documents` (M4:10-23) + `search_fts` (M4:24-27)
`id` INTEGER PK (rowid), `record_type`, `record_id`, `revision_id`, `revision`, `scope IN ('project','asset','slot','request','artifact')`, `scope_id`, `body`, `current IN (0,1)`; `UNIQUE(record_type, revision_id)`. Indexes `search_scope(scope, scope_id, current)`, `search_record(record_type, record_id, current)`.
`search_fts` = `fts5(body, content='search_documents', content_rowid='id', tokenize='unicode61')` external-content; only an AFTER INSERT trigger feeds it (no update/delete trigger — documents are never deleted and `body` never changes; only `current` flips).

### 1.30 `search_sources` view (M4:31-92) — the projection definition
| record_type | record_id | revision_id | revision | scope / scope_id | body | current |
|---|---|---|---|---|---|---|
| project | project id | `id:rev` | rev | project / id | name + notes | `p.revision = r.revision` |
| asset | asset id | `id:rev` | rev | asset / id | name + notes + stage | idem |
| slot | slot id | `id:rev` | rev | slot / id | name + notes | idem |
| artifact | artifact id | artifact id | 1 | artifact / id | name + notes + member source names | 1 (joined on audit `target_type IN ('capture','artifact')`) |
| request | request id | request id | 1 | request / id | intent + notes + proposed input roles | 1 (audit `target_type='request'`) |
| outcome | request id | outcome id | rev | request / request id | status + notes | `r.outcome_revision = o.revision` |
| claim | assertion id | revision id | rev | artifact / artifact id | field + source_kind + source_detail + every text/int/real leaf of value_json as `fullkey atom` | `current_revision_id = r.id` |
| clip | clip id | revision id | rev | artifact / artifact id | clip name + source_kind + detail | pointer match |
| input | edge id | revision id | rev | artifact / output id | role | pointer match AND effective |
| gap | gap id | revision id | rev | artifact / output id | description + source_kind | pointer match AND effective |
| review | candidate id | review id | rev | artifact / artifact id | next_state + authority instruction + rationale | `c.revision = r.revision` |
| selection | slot id | selection id | rev | slot / slot id | instruction + rationale | rev = MAX(rev) for slot |
| stage-decision | asset id | decision id | rev | asset / asset id | next_stage + instruction + rationale | rev = MAX(rev) for asset |

Backfilled at migration (M4:102-103). Maintained by a transactional projection registered by `SearchService` (SRCH:40-46): for the committing `event.id`, set `current=0` on every `(record_type, record_id)` that has a source row in that event, then insert all source rows with that `audit_event_id`. Runs after domain writes, before COMMIT (DB:195). Failure rolls back everything.

---

## 2. Enumerations, state values and transitions

| Enum | Values | Where | Transitions |
|---|---|---|---|
| Authority channel | `browser`, `reported` | M1:11; C/decisions.ts:69 | n/a. Browser actor → `browser` with synthesized instruction; bridge actor → `reported` with mandatory supplied instruction (decisions.controller.ts:23-34) |
| Actor | `browser`, `bridge` (authorization.kind); `launcher` refused for catalog (CAT.ctl:23-27) | | |
| Candidate review state | `unreviewed` (initial), `reviewed-undecided`, `approved`, `rejected` | M1:310-311; C/decisions.ts:5 | **Any → any** (including same→same and back to `unreviewed`) via an explicit review decision; never via viewing. Each review increments candidate revision and appends a `candidate_reviews` row (DEC:225-232). |
| Selection disposition | `keep`, `clear`, `replace` | C/decisions.ts:6 | Only legal when `nextState='rejected'` **and** the candidate is the slot's current selection; then mandatory (DEC:207-213). `keep`: no slot change; `clear`: selection→null; `replace`: selection→replacement candidate in same slot. |
| Slot selection | `null` or one candidate of that slot | M1:79,85 | null→c, c→c' , c→null, c→c (re-select same allowed). Independent of review state: selecting an unreviewed or rejected candidate is allowed (no check in DEC:266-293). |
| Asset stage | NULL or free text 1..200 (trimmed) | M1:53; C/decisions.ts:58 | any → any, any → null, same → same; only via `setStage` decision (catalog `updateAsset` cannot change stage — CAT.svc:85-86). |
| Request outcome | implicit `unknown` (outcome_revision=0); then `succeeded`/`failed`/`cancelled` | M1:108,119 | Any number of reports, each appending a revision; any status → any status; never returns to unknown. Capture never changes outcome (REQ:140). |
| Provenance claim state | `known` (with value), `unknown`, `absent`; plus virtual `not-recorded` (no assertion row) | M1:232; C/production.ts:28-32,76 | Any → any by correction; field fixed (PROV:102-104). No retraction (cannot go back to not-recorded). |
| Input edge / gap effectiveness | `is_effective` 1/0 | M2:42,70 | effective→effective (correct), effective→retracted (retract), retracted→effective (correct of a retracted one is allowed — `reviseInput` does not check `before.effective`), retracted→retracted (retract again allowed). |
| Gap kind | `upstream`, `playback` | M2:65 | can change between kinds through correction (only validated). |
| Playback geometry kind | `grid`, `sequence` | C/playback.ts:11-23 | per revision; correction may switch. |
| Search scope (DB) | `project, asset, slot, request, artifact` | M4:16 | |
| Search mode | `current`, `history` | C/queries.ts:47 | |
| Selection filter | `selected`, `not-selected`, `formerly-selected` | C/queries.ts:35 | |
| Capture receipt status | `absent`, `in-progress`, `orphan`, `committed`, `unavailable` | C/capture.ts:80-87 | lifecycle: Staging → Incomplete / Published → Registered(committed) or Orphan → Registered via matching resubmission; Registered → Unavailable on content loss (plan:476-485). |
| Capture content | `available`, `unavailable` (detail), `not-checked` (list) | C/capture.ts:93; CAP:30-35 | |
| Media format / preview / playback | `png|gif|opaque`; `available|unavailable`; `encoded|configured|unconfigured|unavailable`; reasons `unsupported|missing-or-corrupt|invalid-image|decode-limit` | C/media.ts | |
| Encoded timing status | `known` / `unknown` (`missing-or-zero-delay`) | C/media.ts:20-22 | |
| Lineage direction | `inputs`, `dependents` | C/queries.ts:90 | |
| Context section | `slots, candidates, artifacts, claims, inputs, gaps, requests` | C/queries.ts:123 | |
| Error code | see 4.9 | C/errors.ts | |

---

## 3. Domain invariants (SQL and service)

### 3.1 Mutation, audit, concurrency (all writes)
- I1. Exactly one mutation transaction at a time per service; nested `mutate` throws (DB:164). `BEGIN IMMEDIATE` (DB:170).
- I2. Every mutation requires non-blank `actor`, `targetType`, `targetId` (DB:165); decisions require non-blank instruction (DB:166; DEC:76-82 → `MISSING_AUTHORITY`).
- I3. Optimistic concurrency: each `expected` entry reads the current record **inside** the transaction; missing or `revision !== expectedRevision` → `RevisionConflict(expectedRevision, current|null)` → HTTP 409 `CONFLICT` with `expectedRevision` and `current` (DB:172-177; ERRF:21-25). Checked **before** the clock ticks, so a conflict changes nothing.
- I4. One audit event per mutation; its id = new watermark (DB:178-179). All revision rows written by the mutation reference that event id. One event may own many provenance/input/gap/playback revision rows (M2 comment, M2:1-3) but at most one row each in project/asset/slot revisions, request_outcomes, candidate_reviews, slot_selections, asset_stage_decisions (UNIQUE audit_event_id still present there).
- I5. Audit `before`/`after` are JSON of the domain records (creates: `before = null`). Audit history is immutable once finalised (M1:388-389).
- I6. Projections (search) run inside the same transaction, before COMMIT (DB:195).
- I7. Any thrown error → ROLLBACK (clock, audit, records, search all reverted) (DB:198-201).
- I8. Pagination cursors bind query identity + limit + global watermark; any intervening mutation invalidates every cursor → 409 `CONFLICT` with `watermark` and `cursorWatermark` (PAG:44-61).

### 3.2 Catalog
- I9. Names are trimmed (zod `.trim()` is a transform, so stored values are trimmed), 1..200 chars; SQL also requires non-blank (M1:32,51,76). Notes ≤16384, not trimmed, default `''` (C/catalog.ts:4-5).
- I10. Slot name uniqueness per asset on `normalizeSlotName(name)` = `NFKC → trim → collapse \s+ to ' ' → toLowerCase()` (C/catalog.ts:9-11). Enforced by service pre-check returning the existing duplicate slot as `current` in a 409 (CAT.svc:108-109, 123-124) and by `UNIQUE(asset_id, normalized_name)` (M1:83). Renaming to a name that normalizes to its own current value is allowed (CAT.svc:124).
- I11. Clip names use the same normalizer, unique per artifact (PB:128-130; M1:178).
- I12. Every catalog update increments `revision` by 1, sets `updated_at = event time`, and writes a full snapshot revision row (CAT.repo:38-46, 62-70, 89-97), even if values are unchanged.
- I13. Asset/slot/project records are never deleted (no API; FK-referenced by immutable revisions).
- I14. "Corrections retain earlier revisions": all `*_revisions` tables are protected by BEFORE UPDATE/DELETE triggers (M2:110-120, M3, M5).

### 3.3 Candidates / placement
- I15. **Placement does not imply review or selection**: placement inserts `review_state='unreviewed'`, `revision=1`, and does not touch the slot (CAT.svc:158-160). Placement is not an authority-bearing decision (no authority row).
- I16. A target (artifact or artifact+clip) is placed at most once per slot (M1:319-320; service pre-check → 409 with existing candidate, CAT.svc:156-157). Lookup uses `clip_id IS ?` (CAT.repo:108).
- I17. A clip candidate's clip must belong to the artifact (CAT.svc:153-155 → 400; FK M1:317).
- I18. Placement may reference an artifact from any asset/project (no ownership check in CAT.svc:148-162); capture with `slotId` likewise does not check the slot belongs to the capture's asset (CAP:188-189).
- I19. Candidate `slot_id/artifact_id/clip_id/placed_at` are never updated by code (CAT.repo:115-118 updates only state+revision) but no trigger protects them.

### 3.4 Selection ("one per slot")
- I20. A slot has 0 or 1 selected candidate (single nullable column) and it must be a candidate of that slot (deferred composite FK M1:85; service check → 409 `Selected candidate belongs to another slot.`, DEC:284).
- I21. **Selection is independent of approval**: no review-state check on select (DEC:266-293); multiple approved candidates allowed (no constraint).
- I22. Every selection change (incl. clear, re-select, replace) bumps slot revision, writes a slot snapshot revision and a `slot_selections` row whose `revision` = new slot revision, with previous/next candidate+clip+**pinned playback revision** (DEC:251-264).
- I23. Select requires `expectedSlotRevision`; selecting non-null requires `expectedCandidateRevision` (zod C/decisions.ts:51-53 and DEC:285). Clearing must not carry `expectedCandidateRevision`/`observedPlaybackRevisionId` (C/decisions.ts:48-50; DEC:287).
- I24. If the previously selected candidate is a clip, `observedPreviousPlaybackRevisionId` is mandatory and must equal the clip's current revision; if there is no previous selection it must be absent (DEC:278-282).

### 3.5 Review
- I25. Review requires `expectedCandidateRevision`; increments candidate revision; appends `candidate_reviews(revision = new candidate revision > 1, previous_state, next_state, pinned playback revision)` (DEC:225-232).
- I26. Clip-targeted decisions must supply the **observed playback revision** and it must equal the clip's current revision at commit, else 409 (`The named clip playback changed. Reload before deciding.`) with `{candidateId, clipId, currentRevisionId}`; whole-artifact targets must not supply one (400) (DEC:85-98).
- I27. **Rejecting the selected candidate** requires `disposition` and `expectedSlotRevision` (DEC:208-210); disposition is invalid for non-reject or non-selected candidates (DEC:207, 211-213; zod C/decisions.ts:25-37).
- I28. `replace` needs `replacementCandidateId` + `expectedReplacementCandidateRevision` (+ observed replacement playback revision if clip); replacement must be a different candidate of the same slot (409, DEC:217-223). `keep` writes no slot revision; `clear`/`replace` write slot revision + `slot_selections` in the same audit event (DEC:233-237). Rejecting the selected candidate with `keep` leaves a rejected-but-selected candidate (intentional).
- I29. Disposition is stored only in `audit_events.after_json.selectionDisposition` and re-read from there (DEC:126-132, 243-246) — no column.
- I30. Review never changes selection except via clear/replace; selection never changes review state.

### 3.6 Authority
- I31. Bridge decisions **must** include `instruction` (else `MISSING_AUTHORITY` 400); browser decisions **must not** include it (400 `INVALID_REQUEST`); browser authority instruction is synthesized, e.g. `Browser action: review candidate <id> as <state>; reject selected: <disp> with candidate <rid>`, `Browser action: clear selection in slot <id>`, `Browser action: select candidate <cid> in slot <id>`, `Browser action: clear human stage for asset <id>`, `Browser action: set human stage for asset <id> to <stage>` (decisions.controller.ts:23-34, 67-91). Reported instructions are retained, not verified.
- I32. Optional `rationale` (≤16384) goes on the audit event (DB:186).

### 3.7 Stage
- I33. `setStage` requires `expectedAssetRevision`; writes asset revision + `asset_stage_decisions(revision = new asset revision, previous_stage, next_stage)` (DEC:295-313). Stage is never derived from activity.

### 3.8 Requests
- I34. Request asset must exist and belong to the given project (400 otherwise); optional slot must belong to the asset (400) (REQ:106-115; FK M1:110-111).
- I35. Proposed inputs: each exact input's artifact must exist; clip and playback revision both-or-neither, and the playback revision must belong to that clip and artifact (LIN:23-32). Ordinal = array index (REQ:121-126). Proposed inputs are immutable, ≤128.
- I36. Intent, notes, ids, actor, time immutable (M1:385; M2:110). Request is retained even if no artifact is ever captured.
- I37. Outcome report: `expectedRevision` is the current `outcome_revision` (0 = none yet); appends `request_outcomes(revision = n+1)` and updates pointer (REQ:130-151). `outcome` exposed as `{status:'unknown'}` when revision 0.
- I38. A capture referencing a request must match its project and asset (REQ:31-38; FK M1:142). Capture never alters the request outcome.

### 3.9 Capture / artifacts (schema-level; content-store behaviour is another agent's area)
- I39. Artifact identity, members and request link are immutable (M1:381-384).
- I40. **Idempotency key** = client `operationId` (UUID). `artifacts.operation_id` UNIQUE, `capture_receipts.operation_id` PK. Same operation + same fingerprint → returns the existing `committed` receipt (or registers a published orphan); same operation + different fingerprint → 409 `The operation already identifies different bytes or context.` (CAP:257-267). Equal bytes under different operations → distinct artifacts (no dedup).
- I41. Fingerprint = SHA-256 hex of `JSON.stringify({version, operationId, projectId, assetId, kind, name, notes, requestId, slotId, claims, inputs, gaps, members:[[ordinal, storedName, sourceName, byteCount, sha256, mediaType|null]...]})` with exactly that key order and defaults (`notes ''`, `requestId/slotId null`, arrays `[]`) (CS:47-57, 66-82). A Dart port must reproduce byte-identical JSON (key order, number formatting, and the zod-parsed shape of claims/inputs/gaps, including absent optional keys being omitted) to stay compatible with existing descriptors — or define a new canonical form (no back-compat required).
- I42. Registration in ONE transaction (`targetType 'capture'`): asset/project check, request association, artifact row, members, initial claims, inputs, gaps, optional slot placement, then receipt (CAP:167-192). In-flight duplicate operation → `in-progress` (process-local `active` set, CAP:50, 234).
- I43. Member kind rules: `png-sequence` needs ≥2 members; every other kind exactly 1 (C/capture.ts:41-46). Distinct member source names; one initial claim per field.

### 3.10 Provenance
- I44. One assertion per (artifact, field) (M1:223); adding an existing field → 409 `The <field> assertion already exists; correct it with its revision.` (PROV:79-82).
- I45. `known` ⇔ value present (M1/M2 CHECK). Value is arbitrary JSON (`z.json()`), stored as `JSON.stringify(value)`.
- I46. Correction keeps the field (400 otherwise), appends revision n+1, moves pointer (PROV:97-112). `source` (kind/detail) is the claim's stated source, distinct from the recording actor.
- I47. Known production fields list (advisory only, field is free text 1..200): `producer, productionTime, model, prompt, negativePrompt, seed, parameters, context` (C/production.ts:7).

### 3.11 Lineage
- I48. No self-input (SQL CHECK M2:46; service 400 LIN:223).
- I49. **No cycles** among *effective current* edges: recursive reachability from the new input over effective edges must not reach the output → 409 (LIN:222-230). Checked on add and on correction (not on retract).
- I50. A clip input must name its exact playback revision belonging to clip+artifact (LIN:23-32; FK M2:50-51). "Latest" is never implied (M1:166-168 comment).
- I51. A `playback` gap requires: clip belongs to `inputArtifactId`, and an **effective artifact-level edge** (clip NULL) from output to that input exists (LIN:233-245). An `upstream` gap may omit the input artifact.
- I52. Retracting or retargeting the last effective artifact-level edge that supports an effective playback gap → 409 `An effective playback gap requires a recorded artifact-level input.` (LIN:197-211).
- I53. Retract = new revision copying previous values with `is_effective=0` (LIN:176-196, 267-284). History lists all; normal lists only effective current (LIN:121-152).

### 3.12 Playback / clips
- I54. Clip creation validates geometry against actual decoded media before the transaction (PB:94-119): grid → artifact not `irregular-atlas`, exactly one member and `memberOrdinal == 0`, PNG fully decoded, `columns*rows ≤ 64`, grid extent (offset + cells + gaps) within image, every frame index < columns*rows; sequence → ≥2 members, ordinals contiguous, all PNG decoded with exactly `width×height`, every frame < member count. Content unavailable → 503 `SERVICE_UNAVAILABLE`.
- I55. Correction appends playback revision n+1 and moves the pointer; review state and selection are unchanged; current selection "follows" the correction while historical reviews/selections/inputs keep pinned revision ids (DEC:100-107; plan KTD7).
- I56. Derived values: `cumulativeMs` = running sum; `cycleMs` = total; `framesPerSecond = 1000/d` iff all durations equal, else null (PB:29-35).

---

## 4. Contracts package (`packages/contracts/src`)

Zod v4. All object schemas are `strictObject` (unknown keys rejected). `catalogId = z.uuid()` (C/catalog.ts:3) — zod v4 `uuid()` validates RFC-variant UUID format. String lengths are JS UTF-16 code-unit lengths (Dart `String.length` matches).

### 4.1 catalog.ts
- `catalogId` uuid. `name` = trimmed 1..200; `notes` ≤16384; `expectedRevision` int ≥1.
- `normalizeSlotName(value)` (lines 9-11). Dart port needs an NFKC implementation (not in dart:core — e.g. `unorm_dart`), JS `\s` semantics (Dart RegExp `\s` is ECMAScript-compatible), and JS `toLowerCase()` (locale-independent full Unicode; Dart `toLowerCase` similar — verify special cases like `İ`).
- `createProjectInput {name, notes?}`; `updateProjectInput {expectedRevision, name?, notes?}` refine "Supply a name or notes to update." (at least one present). `createAssetInput` = `createSlotInput` = `{name, notes?}`; `updateAssetInput` = `updateSlotInput` = `updateProjectInput`.
- `placeCandidateInput {artifactId, clipId?}`.
- Interfaces: `ProjectRecord{id,name,notes,revision,createdAt,updatedAt}`, `AssetRecord{+projectId, stage|null}`, `SlotRecord{assetId,name,normalizedName,notes,selectedCandidateId|null,...}`, `CandidateRecord{id,slotId,artifactId,clipId|null,reviewState,revision,placedAt}`.

### 4.2 decisions.ts
- `reviewState` enum; `selectionDisposition` enum.
- authority fields: `instruction?` trimmed 1..16384, `rationale?` ≤16384.
- `reviewCandidateInput {expectedCandidateRevision, nextState, observedPlaybackRevisionId?, expectedSlotRevision?, disposition?, replacementCandidateId?, expectedReplacementCandidateRevision?, observedReplacementPlaybackRevisionId?, instruction?, rationale?}` with refinements: selection fields only when `nextState==='rejected'`; `replace` requires replacement id + expected revision; replacement fields only with `replace` (lines 24-38).
- `selectCandidateInput {expectedSlotRevision, nextCandidateId: uuid|null (required key), expectedCandidateRevision?, observedPlaybackRevisionId?, observedPreviousPlaybackRevisionId?, instruction?, rationale?}`; refinements lines 47-54.
- `setStageInput {expectedAssetRevision, stage: trimmed 1..200 | null (required key), instruction?, rationale?}`.
- Output types: `DecisionAuthority{channel,instruction,recordedBy}`, `DecisionHistoryFields{auditEventId,actor,at,authority,rationale}`, `CandidateReviewDecision{id,candidateId,artifactId,clipId,playbackRevisionId,revision,previousState,nextState,selectionDisposition|null}`, `SelectionTarget{candidateId,artifactId,clipId,playbackRevisionId}`, `SlotSelectionDecision{id,slotId,revision,previous|null,next|null}`, `AssetStageDecision{id,assetId,revision,previousStage,nextStage}`, `SlotDecisionState{slot, selected:{candidate, playback: PlaybackRevision|null}|null}`, `ReviewResult{candidate, decision, selection|null, selectionDecision|null}`, `SelectionResult{selection, decision}`, `StageResult{asset, decision}`.

### 4.3 production.ts
- `text` trimmed 1..16384; `role` trimmed 1..200; `source {kind: role, detail?: ≤16384 (not trimmed)}`.
- `productionFields` constant list (advisory); `productionField` trimmed 1..200.
- `exactInput {artifactId, clipId?, playbackRevisionId?, role?}` refine clip ⇔ playback revision.
- `createRequestInput {intent: text, notes? ≤16384, slotId?, proposedInputs? ≤128}`.
- `reportOutcomeInput {expectedRevision: int ≥0, status: succeeded|failed|cancelled, notes? ≤16384}`.
- `claimInput` discriminated on `state`: `known {field, value: z.json(), source}`, `unknown {field, source}`, `absent {field, source}`.
- `recordClaimsInput {claims 1..128}`; `correctClaimInput {expectedRevision ≥1, claim}`.
- `recordInputsInput {inputs 1..128}`; `correctInputInput {expectedRevision, input}`; `retractRevisionInput {expectedRevision}`.
- `lineageGapInput` discriminated on `kind`: `upstream {inputArtifactId?, description: text, sourceKind: role}`, `playback {inputArtifactId, clipId, description, sourceKind}`.
- `recordGapsInput {gaps 1..128}`; `correctGapInput {expectedRevision, gap}`.
- Records: `ProposedInputRecord`, `OutcomeReport{id,requestId,revision,status,notes,actor,at}`, `RequestRecord{..., outcomeRevision, outcome: {status:'unknown'}|OutcomeReport, proposedInputs[], capturedArtifacts:{id,capturedAt}[]}`, `ClaimRevision{id,assertionId,artifactId,revision,claim,actor,at}`, `ClaimRecord = +currentRevisionId`, `NotRecordedClaim{artifactId, field, state:'not-recorded'}`, `InputEdgeRevision{id,edgeId,outputArtifactId,revision,input{artifactId,clipId,playbackRevisionId,role},effective,actor,at}`, `InputEdgeRecord = +currentRevisionId`, `LineageGapRevision{...gap, effective}`, `LineageGapRecord`.

### 4.4 capture.ts
- `captureLimits`: metadata 256 KiB, member 32 MiB, aggregate 128 MiB, members 128, transfer 120 000 ms.
- `label` trimmed 1..200; `sourceName` trimmed 1..200, must not contain `\ / :` or control chars `\x00-\x1f`, and must not be only dots (lines 14-16).
- `declaredMember {sourceName, byteCount int 1..32MiB (positive — zero-byte files rejected), sha256 lowercase hex64, mediaType? trimmed 1..100 matching type/subtype token regex (case-insensitive)}`.
- `captureMetadata {operationId, projectId, assetId, kind: label, name: label, notes? ≤16384, requestId?, slotId?, claims? ≤128, inputs? ≤128, gaps? ≤128, members 1..128}` + superRefine: aggregate declared bytes ≤128 MiB; `png-sequence` ⇒ ≥2 members; otherwise exactly 1; distinct claim fields; distinct member source names.
- `storedMember = declaredMember + {ordinal ≥0, storedName /^\d{4}\.bin$/}`.
- `captureDescriptor {version: 1, artifactId, operationId, projectId, assetId, kind, name, notes, requestId|null, slotId|null, claims, inputs, gaps, members (stored), fingerprint}` — the on-disk recovery descriptor.
- `captureReceiptSchema` discriminated union (see §2). `captureRecordSchema` / `CaptureRecord {id, operationId, projectId, assetId, requestId, kind, name, notes, capturedAt, recordedBy, members, content, candidateId|null}`. `CaptureRecovery {incompleteStaging[{directory, operationId|null}], publishedOrphans[{artifactId, operationId|null}], unavailableContent[{artifactId, operationId}]}`.

### 4.5 playback.ts
- `dimension` int 1..8192; `frame` int 0..127.
- `sourcedBy {kind trimmed 1..200, detail? trimmed ≤16384}`.
- `grid {kind:'grid', memberOrdinal: frame, cellWidth, cellHeight, columns 1..64, rows 1..64, offsetX?, offsetY?, gapX?, gapY? (0..8192)}`; `sequence {kind:'sequence', width, height}`.
- `playbackDescription {geometry, frames 1..64 of frame, durationsMs 1..64 of int 1..60000, source}` + refine: `frames.length == durationsMs.length`; sum ≤ 3 600 000 ms.
- `createClipInput = + name trimmed 1..200`; `correctPlaybackInput = + expectedRevision ≥1`.
- `PlaybackRevision {id, clipId, artifactId, revision, description, cumulativeMs, cycleMs, framesPerSecond|null, actor, at, memberPreviewUrls[{ordinal,url}]}` (url `/api/playback-revisions/<id>/members/<ordinal>/preview`); `ClipRecord {id, artifactId, name, revision, currentRevisionId, current, createdAt}`; `ClipHistory`.

### 4.6 media.ts
- `mediaLimits`: maxDimension 8192, maxFrames 64, maxFramePixels 4 194 304, maxDecodedPixels 16 777 216, maxPendingInspections 16, maxConcurrentInspections 2, deadlineMs 8000, sharpTimeoutSeconds 7.
- Types `GifFrameControl{delayCentiseconds|null, disposal|null}`, `EncodedTiming`, `MediaMember`, `MediaThumbnail`, `MediaDescription` (no zod schemas).

### 4.7 queries.ts
- `revisionKey`: string 1..128 = `UUID` or `UUID:<positive int without leading zero>` (project/asset/slot revisions use `id:rev`; all others are UUIDs).
- `pageInput {limit: coerce int 1..50 default 20, cursor? 1..65536}`. `QueryPage<T>{items, nextCursor|null, watermark}`.
- `artifactFilters` (all optional): `projectIds/assetIds/slotIds/ancestorOf/descendantOf` uuid[1..50]; `unslotted` bool; `stages`, `kinds`, `producers` string(1..200)[1..50]; `stageNone` bool; `reviews` reviewState[≥1]; `selection` enum[≥1]; `captured`, `produced` `{from?, through?}` ISO datetime; `unknownProductionDate` bool.
- `searchInput {limit, cursor?, filters (default {}), text? trimmed 1..1000, scope current|history default current}`; `textSearchInput` (text required).
- `lineageQuery {limit, cursor?, direction}`; `contextQuery {limit, cursor?, projectId?, projectName?, assetId?, assetName?, slotId?, slotName?, sourceArtifactId?, section?}` refine requires assetId or assetName.
- Result interfaces: `TextHit`, `RevisionDetail`, `SearchHit`, `LineageStep`, `LineagePage` (visited/frontier/gaps with counts and truncation flags), `TextExcerpt`, `ContextItem`, `ContextSection`, `ContextResult`.

### 4.8 Cursor format (PAG:6-61)
`base64url(JSON{v:1, signature: sha256hex(JSON.stringify([identity, limit])), watermark, key: string[1..4] (each ≤48000), mac: hmacSha256hex(JSON.stringify({v,signature,watermark,key}))})`; max raw length 65536 and `[A-Za-z0-9_-]+`. Invalid → 400 `Invalid continuation cursor.`; signature/watermark mismatch → 409 `The query or catalog changed. Start a fresh query.` Loader fetches `limit+1`; `nextCursor` only when more rows exist.

### 4.9 errors.ts
`apiErrorSchema {code, message, issues?[{path, message}], expectedRevision?, current?, alternatives?[{category: project|asset|slot, id, name, url}], alternativesTruncated?, alternativesUrl?, watermark?, cursorWatermark?}`. Never embedded in a success result.

| code | HTTP (ERRF + throw sites) | meaning |
|---|---|---|
| UNAUTHORIZED | 401 | no/invalid local session or bridge bearer |
| FORBIDDEN | 403 | origin/host/CSRF/boundary refusal |
| INVALID_REQUEST | 400 | schema failure (`issues` with dotted paths), bad cursor, cross-entity mismatch, malformed multipart |
| NOT_FOUND | 404 | entity missing (`"<Kind> was not found."`) |
| CONFLICT | 409 | stale revision (`expectedRevision`, `current`), duplicate (`current` = existing record), cycle, changed clip playback, changed catalog during pagination (`watermark`, `cursorWatermark`), operation fingerprint mismatch, ambiguity (`alternatives`) |
| MISSING_AUTHORITY | 400 | decision without retained human instruction |
| INCOMPLETE_CAPTURE | 400 (413 default mapping) | transfer truncated/aborted/missing members |
| CONTENT_UNAVAILABLE | 503 | registered capture bytes missing or corrupt |
| SERVICE_UNAVAILABLE | 503, also fallback for unknown 5xx (500 + generic message) | service/media unavailable |

---

## 5. Catalog operations (HTTP routes, CAT.ctl)

Common: path ids validated as uuid (400 `Invalid catalog input.` with issues). Mutations require actor `browser` or `bridge`; `launcher` → 400 `Catalog access requires a browser or bridge.` (CAT.ctl:23-27). `RevisionConflict`/`CatalogConflict` → 409 (CAT.ctl:29-42). Lists return `QueryPage`, ordering keyset (BINARY collation on TEXT).

| Op | Route | Input | Output | Validation / errors |
|---|---|---|---|---|
| listProjects | GET /api/projects | pageInput | `QueryPage<ProjectRecord>` ordered `(name, id)` | cursor errors |
| getProject | GET /api/projects/:id | | ProjectRecord | 404 |
| projectHistory | GET /api/projects/:id/history | pageInput | `QueryPage<CatalogHistoryEntry{revision, actor, at, before, after, authorityId, rationale}>` ordered by revision asc | 404 |
| createProject | POST /api/projects | createProjectInput | ProjectRecord (rev 1, created=updated=event time) | audit target `project`, before null |
| updateProject | PATCH /api/projects/:id | updateProjectInput | ProjectRecord rev+1 | 409 stale; 404 |
| listAssets | GET /api/assets?projectId= | pageInput + projectId? | `QueryPage<AssetRecord>` `(name,id)` | 404 if projectId unknown |
| projectAssets | GET /api/projects/:id/assets | pageInput | same | 404 |
| createAsset | POST /api/projects/:id/assets | createAssetInput | AssetRecord stage null | 404 project (checked before txn) |
| getAsset / assetHistory | GET /api/assets/:id[/history] | | | 404 |
| updateAsset | PATCH /api/assets/:id | updateAssetInput (name/notes only) | AssetRecord rev+1 | 409/404 |
| listSlots | GET /api/assets/:id/slots | pageInput | `(name,id)` | 404 |
| createSlot | POST /api/assets/:id/slots | createSlotInput | SlotRecord with normalizedName, selected null | 404 asset; 409 duplicate normalized name (`current` = existing slot) |
| getSlot / slotHistory | GET /api/slots/:id[/history] | | | 404 |
| updateSlot | PATCH /api/slots/:id | updateSlotInput | SlotRecord rev+1 (selection preserved) | 409 stale / duplicate; 404 |
| listCandidates | GET /api/slots/:id/candidates | pageInput | `(placed_at, id)` | 404 |
| placeCandidate | POST /api/slots/:id/candidates | placeCandidateInput | CandidateRecord (unreviewed, rev 1) | 404 slot/artifact; 400 clip not of artifact; 409 duplicate target (`current` = existing) |
| getCandidate | GET /api/candidates/:id | | CandidateRecord | 404 |

History entries come from joining the revision table to `audit_events`, so `before/after` are the **event's** payloads (CAT.repo:130-137) — for a slot revision written by a selection or by a reject-with-clear/replace, the entry's before/after are `SelectionTarget`s or `{candidate, selection, selectionDisposition}` rather than SlotRecords (see S8).

Related decision routes (decisions.controller.ts): `PATCH /api/candidates/:id/review`, `PATCH /api/slots/:id/selection`, `PATCH /api/assets/:id/stage`, `GET /api/slots/:id/decision` (SlotDecisionState), `GET /api/candidates/:id/reviews`, `GET /api/slots/:id/selection-history`, `GET /api/assets/:id/stage-history` (history pages ordered by revision; decisions.controller.ts:50-84).

---

## 6. Design smells / accidental complexity (parity is default; these are candidates to simplify)

- S1. **Migration archaeology.** M2 rebuilds four revision tables only to drop a mistaken `UNIQUE(audit_event_id)` (M2:1-107) using a preserve/drop/rename/reinsert dance under `defer_foreign_keys`; M2:8 adds an index M1 should have had; M5 adds triggers M1 forgot. With no back-compat, ship one consolidated v1 schema. Also drop unused composite UNIQUEs that exist only as FK targets if the Dart FK design changes (`playback_revisions` has 4 uniques, M2:97-100).
- S2. **Two-phase audit write** with `'null','null'` placeholder and a trigger exemption (M1:388; DB:185-194). Any audit row whose before *and* after are genuinely `null` stays mutable forever. Alternative: make revision→audit FKs `DEFERRABLE INITIALLY DEFERRED` and insert the audit row once at the end, or pre-allocate the id from the clock and insert last.
- S3. **Selection disposition only in audit JSON** (I29, DEC:126-132). Add a `selection_disposition` column on `candidate_reviews`.
- S4. **Redundant columns**: `artifacts.content_directory` always equals `id` (CAP:178); `capture_receipts` duplicates `artifacts.operation_id` and is effectively a 1:1 "committed" flag + fingerprint; `artifacts.project_id`/`requests.project_id` duplicate `assets.project_id` (kept consistent by composite FKs). Consider folding receipt into artifacts (but keep the semantics "registered ⇔ receipt exists" if orphan detection depends on it).
- S5. **Dead branches**: search_sources joins `target_type IN ('capture','artifact')` but no mutation uses `'artifact'` (M4:47); `RequestsService.createRequestInTransaction`/`reportOutcomeInTransaction` composition seams are never used outside the service (REQ:103-151); `reportOutcome` checks the revision twice (REQ:132-133 and 143-145).
- S6. **Unprotected mutable tables**: candidates (identity columns), clips (name/artifact), assertions/edges/gaps identity columns, slots/assets/projects have no update/delete guards except via FK. Cheap to add triggers or enforce in a Dart repository layer.
- S7. **Search projection via a 13-way UNION view** keyed by `audit_event_id`, plus "current" flags computed with correlated `MAX()` subqueries (M4:31-92). Parity of *behaviour* (current vs history hits, revision ids) matters, not the view; a Dart port could write search docs explicitly per command. Note FTS5 external-content table relies on never updating `body`.
- S8. **Heterogeneous history payloads**: slot/asset history endpoints expose the audit event's before/after, which differ by event type (S8 in §5). A typed history (snapshot from `*_revisions`) would be cleaner; parity requires at least the same information.
- S9. **Selection/review revision coupling**: `candidate_reviews.revision` must equal the candidate's revision (CHECK > 1 because 1 = placement), `slot_selections.revision`/`asset_stage_decisions.revision` equal the slot/asset revision, so revision numbers have gaps per history table. Fine, but must be reproduced if revision numbers are exposed (they are).
- S10. **Odd validation edges**: playback `frame` allows 0..127 while frames/cells are capped at 64 and `memberOrdinal` must be 0 for grids (C/playback.ts:6,12; PB:104); `declaredMember.byteCount` is `positive()` (empty files rejected) while SQL allows 0; `artifacts.name` has no SQL non-blank check while every other name does; `candidate_reviews.previous_state/next_state` lack a CHECK; clips are normalized with `normalizeSlotName` (misnomer).
- S11. **Clearing a clip selection needs the old clip's current playback revision** (I24) — arguably UX friction, but it is what pins `previous_playback_revision_id`; keep for parity.
- S12. **Catalog launcher refusal returns INVALID_REQUEST** instead of FORBIDDEN (CAT.ctl:25).
- S13. **Pre-transaction existence checks** (`getProject`/`getAsset`/`getSlot` before `mutate`, CAT.svc:71, 104, 139) duplicate checks done again inside or by FKs; harmless TOCTOU, simplify.
- S14. **CaptureRecord.candidateId** is computed by reading the on-disk descriptor's `slotId` (CAP:92-103) rather than from DB; list endpoint does N+1 member queries (CAP:124).
- S15. **Process-local in-flight set** for operations (CAP:50) — fine for a single-owner process; Dart equivalent is an isolate-local `Set`.
- S16. **SQLite floor 3.51.3 + FTS5 + WAL + synchronous FULL + FK on + no extensions** (DB:18-31, 87-97) and schema versioning via `PRAGMA user_version` (refuse newer; refuse unversioned non-empty DB; each migration in `BEGIN IMMEDIATE`) (DB:35-66). Check the Dart `sqlite3` bundled version satisfies the floor.

---

## 7. Test checklist for the Dart port (derived)

1. Create/update project/asset/slot → revision increments, snapshot row, audit row, watermark +1, search docs (old current=0, new current=1).
2. Stale `expectedRevision` → 409 with `expectedRevision` and `current`, watermark unchanged.
3. Slot names `"Walk  North"` vs `"walk north"` vs full-width variants collide (NFKC); rename to own normalized name OK.
4. Place same artifact twice in a slot → 409; same artifact whole + clip in same slot OK; same target in two slots OK; clip of another artifact → 400.
5. Review any→any; candidate rev increments; review row revision = candidate revision; clip review without/with stale observed revision → 400/409; whole-artifact with observed → 400.
6. Reject selected without disposition → 400; with keep/clear/replace (replacement in other slot or self → 409); clear/replace bumps slot revision and writes one selection row in the same audit event.
7. Select unapproved/rejected candidate OK; candidate from other slot → 409; clearing with expectedCandidateRevision → 400; previous clip selection requires observedPreviousPlaybackRevisionId.
8. Bridge decision without instruction → MISSING_AUTHORITY; browser with instruction → 400; browser instruction strings synthesized exactly.
9. Stage only via decision; updateAsset ignores stage.
10. Request: wrong project/asset/slot → 400; outcome expectedRevision 0 first; unknown until reported; immutable intent (UPDATE/DELETE abort).
11. Triggers: every immutable table rejects UPDATE/DELETE with the exact messages listed in M1:381-391, M2:110-120, M3, M5.
12. Lineage: self-input 400; cycle 409; playback gap without artifact-level edge 400; retracting the supporting edge 409.
13. Cursor: tamper → 400; mutation between pages → 409 with watermarks; limit default 20, max 50.
