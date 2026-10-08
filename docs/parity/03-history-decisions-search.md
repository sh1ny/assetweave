# Parity inventory 03: production history, provenance, lineage, requests, decisions, search, context

Paths are relative to `F:/Dev/Dart/assetweave`. `S` = `apps/server/src`, `C` = `packages/contracts/src`, `T` = `apps/server/test`, `M` = `S/database/migrations`.

Read in full: `S/requests/*`, `S/provenance/provenance.service.ts`, `S/lineage/lineage.service.ts`, `S/decisions/*`, `S/queries/*`, `C/production.ts`, `C/decisions.ts`, `C/queries.ts`, migrations 001-005 (the relevant tables), `S/database/database.service.ts:107-205` (mutate), `S/runtime/api-error.filter.ts`, and tests `production`, `lineage`, `decisions`, `search`, `context`.

---

## 0. Cross-cutting machinery (needed by every section)

### 0.1 Mutation transaction (`S/database/database.service.ts:163-205`)
Every write goes through `DatabaseService.mutate(options, change)`:
1. It rejects a nested or closed mutation, an empty actor, or an empty target type or id (plain Error, so 500). If `authority` is present, its instruction must be non-blank.
2. `BEGIN IMMEDIATE`.
3. **Optimistic checks first.** For each `expected[i]`, it calls `readCurrent(conn)`. If the result is missing or `.revision !== expectedRevision`, it throws `RevisionConflict(expectedRevision, current ?? null)`, which becomes HTTP 409 `{code:'CONFLICT', message:'This record has changed. Reload the current record and explicitly retry your edit.', expectedRevision, current}` (`:107-111`, filter `S/runtime/api-error.filter.ts:21-25`). These checks run **before** any in-transaction validation. Ordering matters for parity: zod 400, then auth/recorder 400, then revision 409, then in-transaction 400/404/409.
4. `eventId = UPDATE mutation_clock SET watermark = watermark+1 RETURNING watermark`. The watermark is the audit event id and the global catalog version.
5. If an authority is present, it inserts `authorities(id uuid, channel, instruction, recorded_by=actor, recorded_at=at)`.
6. It inserts `audit_events(id=eventId, actor, recorded_at=at, target_type, target_id, before_json='null', after_json='null', authority_id, rationale)`.
7. It runs `change({connection, eventId, at, authorityId})`, which returns `{before, after, result}`.
8. It updates the audit event's before_json and after_json with JSON.stringify(before/after). The trigger allows exactly one fill while both are `'null'` (`M/001:388`).
9. It runs the registered projections (the search index, §5.1) inside the same transaction.
10. COMMIT. On any throw it rolls back, so the watermark, authority and audit rows are not consumed. Tests rely on "failed write leaves the watermark unchanged" repeatedly.
- `at` = `new Date().toISOString()` (ISO with ms and `Z`).

Audit `target_type` values in this area: `request`, `request-outcome`, `artifact-claims`, `assertion`, `artifact-inputs`, `input-edge`, `lineage-gaps`, `lineage-gap`, `candidate-review`, `slot-selection`, `asset-stage`, plus `capture` (capture composes claims, inputs and gaps into its own event; `S/capture/capture.service.ts:167-192`).

### 0.2 Error envelope (`S/runtime/api-error.filter.ts`)
`{code, message, issues?, expectedRevision?, current?, alternatives?, alternativesTruncated?, alternativesUrl?, watermark?, cursorWatermark?}`. Codes: `UNAUTHORIZED, FORBIDDEN, INVALID_REQUEST, NOT_FOUND, CONFLICT, MISSING_AUTHORITY, INCOMPLETE_CAPTURE, CONTENT_UNAVAILABLE, SERVICE_UNAVAILABLE`. When there is no code, the status picks the default (400 INVALID_REQUEST, 404 NOT_FOUND, 409 CONFLICT, ...). Non-HTTP errors become 500 with code `SERVICE_UNAVAILABLE` and the message "The local service could not complete this operation.".

Zod parse failure in the controllers gives 400 `{code:'INVALID_REQUEST', message, issues:[{path:'a.b', message}]}`. The message depends on the controller:
- requests controller: `'Invalid production input.'` (`S/requests/requests.controller.ts:18-23`)
- decisions controller: `'Invalid creative decision input.'` (`S/decisions/decisions.controller.ts:14-21`)
- queries controller: `'Invalid retrieval query.'` (`S/queries/queries.controller.ts:9-14`)

All bodies and queries are **strict objects**: unknown keys give 400 (tested: `{intent, hidden}` gives 400, `T/production.test.ts:181-184`). Path ids are `catalogId = z.uuid()` (`C/catalog.ts:3`); a non-UUID gives 400.

### 0.3 Auth (`S/runtime/local-access.service.ts:140-177`)
Everything is under `/api`. A request is either `bridge` (an `Authorization: Bearer <bridgeBearer>` header, with no Origin and no cookie) or `browser` (a paired session cookie; a non-GET also needs the matching Origin and the `x-assetweave-csrf` header). `launcher` exists only for `/__local/pair-capability`.

The production write actor is `authorization.kind`: `'browser'` or `'bridge'`. Launcher or missing auth gives 400 `'Production writes require a browser or bridge.'` (`S/requests/requests.controller.ts:24-30`).

HTTP statuses: Nest defaults, so **POST gives 201** and GET/PATCH give 200.

### 0.4 Pagination and cursor (`S/queries/pagination.ts`)
- `pageInput = {limit: coerce int 1..50 default 20, cursor?: string 1..65536}` (`C/queries.ts:12-15`). The response is `QueryPage<T> = {items, nextCursor: string|null, watermark: number}`.
- `paginate(db, input, identity, load(after: string[]|null, count), key(row)=>string[])`:
  - `fingerprint = sha256hex(JSON.stringify([identity, input.limit]))` (`:49`).
  - The cursor is decoded and verified. A mismatched signature (a different query, filter, direction or limit) or `cursor.watermark !== current watermark` gives **409** `{code:'CONFLICT', message:'The query or catalog changed. Start a fresh query.', watermark, cursorWatermark}` (`:52-55`). **Any committed mutation anywhere invalidates all outstanding cursors.**
  - `load(cursor?.key ?? null, limit+1)`. The loader must return at most limit+1 rows; otherwise it throws an Error. `items = rows[0..limit)`. `nextCursor` is set only if `rows.length > limit` and items is non-empty.
- Cursor wire format: `base64url(JSON.stringify({v:1, signature, watermark, key, mac}))`, where `mac = HMAC-SHA256(secret, JSON.stringify({v, signature, watermark, key}))` in hex (`:19-21`, `:41-43`). The secret is 32 random bytes in `query_cursor_secrets(id=1)` (`M/003:14-18`), so cursors survive a restart.
- Decode validation (`:25-40`) gives 400 `'Invalid continuation cursor.'` when any of these fails:
  - raw length is at most 65536 and the raw matches `^[A-Za-z0-9_-]+$`
  - the payload is valid JSON and a non-array object
  - `v===1`
  - signature is 64 hex characters
  - watermark is a safe int >= 0
  - key is an array of 1..4 strings, each of at most 48000 characters
  - mac is 64 hex characters and passes a timing-safe compare
- Dart port: wire compatibility with TS cursors is not required (no backward compatibility), but the semantics are: signed, bound to the query identity, limit and watermark, and opaque. Keep the 65536 limit, because the lineage test asserts `nextCursor.length <= 65536` and that the cursor passes `lineageQuery`.

---

## 1. Requests

### 1.1 Schema (`M/001:99-123`, `M/001:200-214`, `M/002:110,117-118`)
- `requests(id, project_id, asset_id, slot_id NULL, intent NOT blank, notes default '', recorded_by, recorded_at, outcome_revision INT default 0 >=0)`
  - FKs: (asset_id, project_id) references assets; (slot_id, asset_id) references slots.
  - `UNIQUE(id, asset_id, project_id)` so that artifacts can FK `(request_id, asset_id, project_id)` (`M/001:142`).
  - Immutability triggers: UPDATE of any column **except `outcome_revision`** aborts with "request intent is immutable" (`M/001:385`); DELETE aborts (`M/002:110`).
- `request_outcomes(id, request_id, revision>0, status IN (succeeded, failed, cancelled), notes default '', audit_event_id, UNIQUE(request_id, revision))`. It is immutable ("outcome history is immutable").
- `proposed_inputs(id, request_id, ordinal>=0, artifact_id, clip_id, playback_revision_id, role, UNIQUE(request_id, ordinal))`. A CHECK makes clip and playback both-or-neither. An FK requires `(playback_revision_id, clip_id, artifact_id)` to exist in playback_revisions. It is immutable ("proposed inputs are immutable").

### 1.2 Contracts (`C/production.ts`)
- `text` = trimmed string of 1..16384 characters. `role` = trimmed string of 1..200 characters.
- `exactInput = {artifactId: uuid, clipId?: uuid, playbackRevisionId?: uuid, role?: role}` plus a refine that clip and playback must be both present or both absent. Message: "A known playback input requires both its clip and immutable playback revision." (`:9-16`)
- `createRequestInput = {intent: text, notes?: string<=16384, slotId?: uuid, proposedInputs?: exactInput[] max 128}` (`:17-22`)
- `reportOutcomeInput = {expectedRevision: int>=0, status: succeeded|failed|cancelled, notes?: <=16384}` (`:23-27`)
- `RequestRecord = {id, projectId, assetId, slotId|null, intent, notes, recordedBy, recordedAt, outcomeRevision, outcome: {status:'unknown'} | OutcomeReport, proposedInputs: ProposedInputRecord[], capturedArtifacts: {id, capturedAt}[]}` (`:63-70`)
- `OutcomeReport = {id, requestId, revision, status, notes, actor, at}` (`:59-62`). Actor and at come from the audit event.
- `ProposedInputRecord = {id, ordinal, requestId, artifactId, clipId|null, playbackRevisionId|null, role|null}` (`:55-58`)
- `RequestSummary` is the list item. It is RequestRecord without proposedInputs and capturedArtifacts, plus `proposedInputCount`, `capturedArtifactCount`, and `detailUrl: '/api/requests/{id}'` (`S/requests/requests.service.ts:19-24`). The comment there says "Collections carry counts and a full-detail link, never an apparently complete nested array."

### 1.3 Lifecycle rules
- **Record before invoking the producer.** A request is a standalone record created by `POST .../requests` (requirement R9 in the plan). Nothing enforces ordering in code. The request simply exists independently of any capture, can be found by text search with no capture (`T/search.test.ts:96-99`), and may later be referenced by a capture's `requestId`.
- Create (`S/requests/requests.service.ts:96-128`). Target type `request`; before is null; after and result are the hydrated record.
  1. The asset must exist (404 'Asset was not found.') and belong to projectId (400 'Asset does not belong to the specified project.').
  2. If slotId is given, the slot must belong to the asset (400 'Destination slot does not belong to the request asset.').
  3. Each proposed input goes through `requireExactInput` (`S/lineage/lineage.service.ts:23-32`):
     - the artifact must exist (404 'Artifact was not found.')
     - clip and playback must be both present or both absent (400 'A clip input must identify its exact playback revision.')
     - the playback revision must match the clip and artifact (400 'The playback revision does not belong to the input clip and artifact.')
  4. Proposed inputs **may reference artifacts from other projects or assets** (`T/production.test.ts:116-117`).
  5. It inserts the request with `recorded_by=actor` and `recorded_at=context.at`, then proposed inputs with `ordinal` = array index. Notes default to `''`.
  6. `createRequestInTransaction` is exposed so a request can join an outer mutation (`:103-105`).
- **Unreported outcome.** While `outcome_revision = 0`, the outcome is `{status:'unknown'}` (`:48`).
- Report outcome (`:130-151`). Target type `request-outcome`.
  - The expected check reads `{revision: outcomeRevision}`; there is also a duplicate in-transaction check (`:143-145`).
  - On success it appends a `request_outcomes` row with revision = previous + 1 and the event id, then sets `requests.outcome_revision`.
  - `expectedRevision` starts at **0**. A stale value gives 409.
  - Statuses can be reported repeatedly (failed, then cancelled, and so on). Every report appends a revision. The current outcome is the row where `revision = requests.outcome_revision` (`:79-86`).
- **Capture never changes the outcome.** Capture with `requestId` calls `requireAssociation` (`:31-38`):
  - 404 'Request was not found.'
  - 400 'The request belongs to a different project or asset.'
  - After that, the artifact row gets `request_id`. `capturedArtifacts` lists artifacts with that `request_id`, ordered by `captured_at, id` (`:49-50`).
- **Proposed vs actual inputs** are separate tables. Proposed inputs live on the request and are immutable. Actual inputs are `input_edges` on the output artifact (§3). There is no automatic copy between them. A proposal pins an exact playback revision, and the pin survives later clip corrections (`T/production.test.ts:28-37`).
- Roles are free text (1..200 characters, trimmed) on both proposed and actual inputs.
- Multi-input branches: up to 128 proposals per request, and up to 128 actual inputs per add call.
- Clip revisions as inputs: `{artifactId, clipId, playbackRevisionId}` must be an existing playback revision of that clip on that artifact. Old (superseded) revisions are allowed.
- Reads:
  - `getRequest` returns the hydrated record, with proposals ordered by ordinal.
  - `listRequests(assetId)`:
    - 404 if the asset does not exist.
    - Order `recorded_at DESC, id ASC`; keyset `[recordedAt, id]`; identity `['assets', assetId, 'requests']` (`:57-78`).
  - `outcomeHistory(id)`:
    - 404 if the request does not exist.
    - Order revision ASC; key `[String(revision)]`; identity `['requests', id, 'outcomes']` (`:87-94`).

---

## 2. Provenance (claims)

### 2.1 Schema (`M/001:216-242`; `audit_event_id` made non-unique by `M/002:10-31`; immutable via `M/002:111-112`)
- `provenance_assertions(id, artifact_id, field NOT blank, current_revision_id, revision, UNIQUE(artifact_id, field))`. There is **one assertion per (artifact, field)**. A deferred FK requires the current revision to exist.
- `provenance_revisions(id, assertion_id, artifact_id, revision, state IN (known, unknown, absent), value_json, source_kind NOT blank, source_detail, audit_event_id)`. A CHECK requires `value_json` to be non-null if and only if the state is `known`. Rows are immutable ("claim history is immutable").

### 2.2 Contracts (`C/production.ts:6-8,28-36,71-76`)
- Standard fields (`productionFields`): `producer, productionTime, model, prompt, negativePrompt, seed, parameters, context`. These are used only for context "not-recorded" synthesis and search filters (`producer`, `productionTime`). The field name itself is any trimmed string of 1..200 characters (`productionField`). Custom fields such as `extra-00` are allowed (`T/context.test.ts:133-136`).
- `source = strict {kind: role(1..200 trimmed), detail?: string<=16384}`.
- `claimInput` is a discriminated union on `state`:
  - `{field, state:'known', value: any JSON, source}`
  - `{field, state:'unknown', source}`
  - `{field, state:'absent', source}`
- `recordClaimsInput = {claims: claimInput[1..128]}`. `correctClaimInput = {expectedRevision: int>0, claim}`.
- `ClaimRevision = {id (revision id), assertionId, artifactId, revision, claim, actor, at}`. `ClaimRecord = ClaimRevision + currentRevisionId`. `NotRecordedClaim = {artifactId, field, state:'not-recorded'}`.

### 2.3 Rules (`S/provenance/provenance.service.ts`)
- Row to record mapping (`:17-25`):
  - `claim.source = {kind}` plus `detail` **only when it is non-null**. The key is omitted, not null.
  - A known value is the result of `JSON.parse(value_json)`. Nested objects and arrays round-trip exactly (`T/production.test.ts:68-69`).
  - `actor` and `at` come from the revision's audit event.
- Explicit states:
  - `known` means a value was recorded.
  - `unknown` means the value existed but was not retained or exposed.
  - `absent` means no such thing existed, for example "no negative prompt supplied".
  - **Not recorded** is not stored. `getClaim(artifact, field)` returns `{artifactId, field, state:'not-recorded'}` with HTTP 200 when no assertion exists (`:39-46`). The artifact must exist (404).
- Add (`:76-96`). Target type `artifact-claims`.
  - The artifact must exist.
  - For each claim in order: if an assertion for (artifact, field) already exists, including one created **earlier in the same batch**, it throws 409 `'The {field} assertion already exists; correct it with its revision.'`.
  - Each new claim creates an assertion at revision 1 and a revision 1 row.
  - The whole batch is atomic. On failure nothing is recorded and the watermark is unchanged (`T/production.test.ts:52-58`).
  - `addClaimsInTransaction` is used by capture so all claims share the capture's event.
- Correct (`:97-112`). Target type `assertion`.
  - The expected check uses the current assertion's `revision` (409 RevisionConflict, with `current` = the full ClaimRecord).
  - In the transaction, `claim.field` must equal the existing field (400 'A correction cannot change the assertion field.').
  - It inserts revision n+1 and moves `current_revision_id` and `revision`.
  - **A correction can change the state** (for example unknown to known) and the source.
- Reads:
  - `getAssertion(id)` returns the current ClaimRecord (404 'Assertion was not found.').
  - `listClaims(artifactId)` returns current claims ordered by `field, id`, with key `[field, assertionId]`.
  - `assertionHistory(id)` returns every revision ordered by `revision, id`, with key `[String(revision)]`. History items omit `currentRevisionId` (`:59-73`).

---

## 3. Lineage

### 3.1 Graph model (`M/001:244-302`; `M/002:33-82`; immutable revisions `M/002:113-116`)
- Nodes are artifacts. The edge identity is `input_edges(id, output_artifact_id, current_revision_id, revision)`.
- The edge content lives in `input_edge_revisions(id, edge_id, output_artifact_id, revision, input_artifact_id, clip_id, playback_revision_id, role, is_effective 0|1, audit_event_id)`.
  - A CHECK requires `input <> output`.
  - A CHECK makes clip and playback both-or-neither.
  - An FK requires `(playback_revision_id, clip_id, input_artifact_id)` to exist in playback_revisions.
- **An edge is effective if and only if its current revision has `is_effective = 1`.** All graph queries use only `e.current_revision_id = r.id AND r.is_effective = 1`.
- Gaps record explicitly unknown lineage. `lineage_gaps(id, output_artifact_id, current_revision_id, revision)` holds identity; `lineage_gap_revisions(..., gap_kind IN (upstream, playback), input_artifact_id, clip_id, description, source_kind, is_effective, audit_event_id)` holds content.
  - CHECK: `upstream` requires clip_id NULL.
  - CHECK: `playback` requires input_artifact_id and clip_id to be NOT NULL.
  - FK `(clip_id, input_artifact_id)` references clips.
- Contracts (`C/production.ts:37-45,77-87`):
  - `recordInputsInput = {inputs: exactInput[1..128]}`
  - `correctInputInput = {expectedRevision>0, input}`
  - `retractRevisionInput = {expectedRevision>0}`
  - `lineageGapInput` is one of:
    - `{kind:'upstream', inputArtifactId?: uuid, description: text, sourceKind: role}`
    - `{kind:'playback', inputArtifactId: uuid, clipId: uuid, description: text, sourceKind: role}`
  - `recordGapsInput = {gaps[1..128]}`
  - `correctGapInput = {expectedRevision>0, gap}`
  - Record shapes:
    - `InputEdgeRevision = {id, edgeId, outputArtifactId, revision, input:{artifactId, clipId|null, playbackRevisionId|null, role|null}, effective: bool, actor, at}`
    - `InputEdgeRecord` adds `currentRevisionId`.
    - `LineageGapRevision = {id, gapId, outputArtifactId, revision, gap, effective, actor, at}`. In `gap`, an upstream gap includes `inputArtifactId` only if it is non-null (`S/lineage/lineage.service.ts:56-64`).

### 3.2 Writes (`S/lineage/lineage.service.ts`)
- Add inputs (`:154-172`). Target type `artifact-inputs`.
  - The output artifact must exist.
  - Each input goes through `requireExactInput`, then `assertAcyclic`, then a new edge at revision 1 with effective = 1.
  - `addInputsInTransaction` composes with capture.
  - Duplicate edges (the same input added twice) are **allowed** (`T/lineage.test.ts:182`, `T/context.test.ts:140-142`).
- `assertAcyclic(output, input)` (`:222-230`):
  - input == output gives 400 'An artifact cannot be its own input.'
  - Otherwise it runs a recursive CTE upstream from `input` over effective current edges. If `output` is reachable, it throws 409 'The input would introduce a lineage cycle.'
  - The check runs per input, sequentially inside the batch, so earlier inserts in the same batch count.
- Correct and retract (`:173-215`). Target type `input-edge`.
  - The expected check uses the current revision (409).
  - Correct: `requireExactInput` and `assertAcyclic`, then a new revision with effective=1 and the new input.
  - Retract: a new revision that copies the previous input (artifact, clip+playback if present, role if present) with effective=0.
  - **A retracted edge can be restored** by a later correction, which yields effective=1 again (`T/lineage.test.ts:74-76`, history `[true, true, false, true]`).
- **Playback-gap support guard** (`:197-211`). The guard applies when the edge was effective, it was artifact-level (`clipId === null`), and the change does any of the following:
  - retracts it
  - changes `artifactId`
  - turns it into a clip input (`input.clipId !== undefined`)

  After the new revision is written, if there is an effective `playback` gap on the same output for that same input artifact, and **no other** effective artifact-level edge from that input artifact to that output remains, the whole mutation rolls back with 409 'An effective playback gap requires a recorded artifact-level input.'. A role-only correction passes.
- Gap validation (`:233-245`):
  - The output must exist.
  - `inputArtifactId`, if given, must exist (404).
  - For a playback gap, the clip must belong to the input artifact (400 'The playback gap clip does not belong to its input artifact.').
  - For a playback gap, an effective artifact-level (clip NULL) edge from the input artifact to the output must exist (400 'An unknown playback revision requires a recorded artifact-level input.').
- Add gaps (`:246-263`). Target type `lineage-gaps`. Validate, then revision 1 with effective=1.
- Correct and retract a gap (`:264-284`). Target type `lineage-gap`.
  - Correct validates the new gap. The kind **may change** (playback to upstream; `T/lineage.test.ts:188-193`).
  - Retract copies the previous gap with effective=0 and **does not validate**.

### 3.3 Reads and queries offered
- `GET artifacts/:id/inputs` (`listInputs`) returns effective edges only, in their current revision, ordered by `e.id`, key `[edgeId]`, identity `['artifacts', id, 'lineage', 'inputs']` (`:115-133`).
- `GET artifacts/:id/inputs/history` (`listInputHistory`) returns **all edges, including retracted ones, but each in its current revision** (not every revision). Identity `[..., 'input-history']`.
- `GET artifacts/:id/gaps` and `.../gaps/history` work the same way for gaps (`:134-152`).
- `GET inputs/:edgeId` returns the current record (404 'Input edge was not found.'). `GET inputs/:edgeId/history` returns all revisions ordered by `revision, id`, key `[String(revision)]`, with `currentRevisionId` omitted (`:76-91`).
- `GET gaps/:gapId` and `gaps/:gapId/history` work the same way (404 'Lineage gap was not found.').
- **Transitive traversal** is `GET /api/queries/lineage/:artifactId?direction=inputs|dependents&limit&cursor`, implemented by `SearchService.traverse` (`S/queries/search.service.ts:247-352`). See §3.4.
- Search filters `ancestorOf` and `descendantOf` cover transitive upstream and downstream sets (§5.3).

How superseded sources and downstream dependents are found:
- Dependents means the reverse adjacency over `input_edge_revisions.input_artifact_id = X`, joined to `input_edges.current_revision_id = r.id`, with `is_effective = 1` (`search.service.ts:301-305`). Only current effective edges count; superseded edge revisions never connect the graph.
- The index `input_edge_sources(input_artifact_id)` (`M/002:58`) supports this.
- Superseded edge revisions and gap revisions remain reachable only through the history endpoints and historical search (`scope=history`, record types `input` and `gap`).
- Clip corrections never rewrite edges. An edge pins `playbackRevisionId` (`T/decisions.test.ts:257-262`).
- Rejecting or deselecting a source candidate never changes lineage (`T/lineage.test.ts:38,48`; `T/decisions.test.ts:203-212`).

### 3.4 Traversal algorithm (exact; `S/queries/search.service.ts:248-352`)
- Contract: `lineageQuery = {limit 1..50 default 20, cursor?, direction: 'inputs'|'dependents'}` (`C/queries.ts:90`). The origin artifact must exist (404).
- Identity is `['lineage', 'position-v2', origin, direction, limit]`, so a cursor is bound to the direction (409 when it is reused for the other direction; `T/search.test.ts:160-162`).
- **The breadth-first order is replayed from the origin on every page.** The cursor key is `[String(position)]`, where position is a positive integer string. The loader validates it with `/^[1-9]\d*$/` and a safe-int check, else 400 'Invalid lineage continuation position.'. Position counts **emitted steps**.
- State: a FIFO `pending` queue of `FrontierStep {artifactId, depth, via, expanding?, edgeAfter?, gapAfter?}`, the `seen` set, the `pendingIds` set, and `visitedTail` (the last `limit` visited ids).
- Loop, while `pending` is non-empty and `steps < limit+1`:
  1. Shift a node and remove it from pendingIds. If the node was already seen and is not marked `expanding`, skip it. Otherwise, if it is new, add it to seen and visitedTail (trimmed to `limit`).
  2. Fetch up to `limit+1` effective current gaps of the node (`g.output_artifact_id = node`), ordered by `g.id`, after `gapAfter`. Each gap is `{id: gap_id, revisionId, description: first 512 characters, descriptionTruncated: length > 512, kind, url:'/api/gaps/{id}'}`. Add `min(rows, limit)` to the running `gapCount`.
  3. Fetch up to `limit+1` effective links, ordered by `e.id`, after `edgeAfter`:
     - inputs: edges whose output is the node; `next` = the input artifact.
     - dependents: revisions whose input is the node; `next` = the output artifact.
  4. For the first `min(rows, limit)` links, enqueue `next` if it is neither seen nor pending, with `depth+1` and `via = {id: edgeId, revisionId, inputArtifactId, outputArtifactId, role, url:'/api/inputs/{id}'}`.
  5. If either fetch returned more than `limit` rows (a **wide node**), push the node back at the **front** with `expanding=true` and `edgeAfter`/`gapAfter` set to the last consumed ids. The node then emits another step with the next slice. The same artifactId repeats, with the same depth and via.
  6. `position++`. If `position <= start`, the step is not emitted (replay). Otherwise push `step = {artifactId, artifactUrl:'/api/artifacts/{id}', depth, via, links[], gaps[]}`. When `steps.length === limit`, take a snapshot of `{visited: visitedTail copy, visitedCount: seen.size, frontier: first limit pending ids, frontierCount: pending.length, gapCount}`.
  7. If no snapshot was taken but steps exist, take one at the end.
- Response `LineagePage` (`C/queries.ts:92-112`):
  - `{originArtifactId, direction, watermark, items: steps[0..limit), nextCursor}`
  - `visited`, `visitedCount` (cumulative from the origin), `visitedTruncated = visitedCount > limit`
  - `frontier` (default: `[]` if a cursor was given, else `[origin]`), `frontierCount`, `frontierTruncated = frontierCount > limit`
  - `encounteredGaps` = the gaps of this page's items, first `limit` only
  - `encounteredGapCount` = the cumulative snapshot gapCount
  - `encounteredGapsTruncated = page gaps > limit`
- The origin itself is always the first item (depth 0, via null). Tests compare item artifactIds that include the origin.
- Guarantees tested:
  - every edge is emitted exactly once, even with shared ancestors
  - no gap repeats
  - a stable catalog replays an identical page (deep-equal)
  - a 513-artifact ancestor tree at limit 20 needs more than 20 pages
  - `frontier.length > 0` whenever `nextCursor` is set

---

## 4. Decisions

### 4.1 Schema (`M/001:304-379`; immutability `M/003:1-12`)
- `candidates(id, slot_id, artifact_id, clip_id, review_state IN (unreviewed, reviewed-undecided, approved, rejected) default unreviewed, revision default 1, placed_at)`.
  - The same artifact can be placed once per slot (`candidate_artifact_once`), and the same clip once per slot (`candidate_clip_once`).
  - Placement is in another inventory. Placing an artifact in a **foreign asset's slot** never changes the artifact's owner (`T/decisions.test.ts:65,98,128`).
- `candidate_reviews(id, candidate_id, artifact_id, clip_id, playback_revision_id, revision > 1, previous_state, next_state, authority_id NOT NULL, audit_event_id UNIQUE)`. The revision is the candidate's new revision. Rows are immutable.
- `slot_selections(id, slot_id, revision (the slot's new revision), previous_candidate_id, previous_clip_id, previous_playback_revision_id, next_candidate_id, next_clip_id, next_playback_revision_id, authority_id, audit_event_id)`. CHECKs require clip and playback together. Rows are immutable.
- `asset_stage_decisions(id, asset_id, revision (the asset's new revision), previous_stage, next_stage, authority_id, audit_event_id)`. Rows are immutable.
- `authorities(id, channel IN (browser, reported), instruction NOT blank, recorded_by, recorded_at)`. Rows are immutable (`M/001:9-15,390-391`).
- `asset_revisions` and `slot_revisions` are immutable (`M/003:9-12`), and so are `project_revisions` (`M/005`).

### 4.2 Contracts (`C/decisions.ts`)
- `reviewState` enum as above. `selectionDisposition = keep|clear|replace`.
- Authority fields on every decision body: `instruction?: trimmed 1..16384`, `rationale?: <=16384`.
- `reviewCandidateInput` (`:14-38`):
  - Fields: `{expectedCandidateRevision>0, nextState, observedPlaybackRevisionId?, expectedSlotRevision?, disposition?, replacementCandidateId?, expectedReplacementCandidateRevision?, observedReplacementPlaybackRevisionId?, instruction?, rationale?}`.
  - superRefine: if nextState is not `rejected`, then none of expectedSlotRevision, disposition, or the replacement fields may be present.
  - superRefine: `replace` requires replacementCandidateId and expectedReplacementCandidateRevision.
  - superRefine: any disposition other than `replace` forbids all replacement fields.
- `selectCandidateInput` (`:40-54`):
  - Fields: `{expectedSlotRevision>0, nextCandidateId: uuid|null, expectedCandidateRevision?, observedPlaybackRevisionId?, observedPreviousPlaybackRevisionId?, instruction?, rationale?}`.
  - Clearing (null) forbids expectedCandidateRevision and observedPlaybackRevisionId.
  - Selecting requires expectedCandidateRevision.
- `setStageInput = {expectedAssetRevision>0, stage: trimmed 1..200 | null, instruction?, rationale?}` (`:56-60`). The stage is a free string; null clears it.
- `DecisionAuthority = {channel:'browser'|'reported', instruction, recordedBy}`. The comment says "Reported human instruction is retained, not verified as that person's identity." (`:68-73`).
- `DecisionHistoryFields = {auditEventId, actor, at, authority, rationale|null}`.
- `CandidateReviewDecision = {id, candidateId, artifactId, clipId, playbackRevisionId, revision, previousState, nextState, selectionDisposition|null} + history`.
- `SelectionTarget = {candidateId, artifactId, clipId|null, playbackRevisionId|null}`. `SlotSelectionDecision = {id, slotId, revision, previous: Target|null, next: Target|null} + history`.
- `AssetStageDecision = {id, assetId, revision, previousStage, nextStage} + history`.
- `SlotDecisionState = {slot: SlotRecord, selected: {candidate, playback: PlaybackRevision|null}|null}`.
- `ReviewResult = {candidate, decision, selection: SlotDecisionState|null, selectionDecision|null}`. `SelectionResult = {selection, decision}`. `StageResult = {asset, decision}`.

### 4.3 "Agent-relayed decision requiring explicit reported human instruction" (`S/decisions/decisions.controller.ts:23-36`; `S/decisions/decisions.service.ts:76-82`)
- **Bridge** (agent) requests must carry `instruction` (the human's explicit instruction, relayed by the agent). Without it the server returns 400 `{code:'MISSING_AUTHORITY', message:'An agent must retain the explicit human instruction authorizing this decision.'}`. With it, the recorder is `{actor:'bridge', authority:{channel:'reported', instruction}}`.
- **Browser** requests must **not** carry `instruction` (400 INVALID_REQUEST 'Browser decisions record the deliberate form action, not a reported instruction.'). The server synthesizes the instruction from the form action, and the recorder is `{actor:'browser', authority:{channel:'browser', instruction: action}}`. The action strings must match exactly:
  - review: `` `Browser action: review candidate ${id} as ${nextState}` ``, then `` `; reject selected: ${disposition}` `` if a disposition is present, then `` ` with candidate ${replacementCandidateId}` `` if a replacement is present (`:71-73`).
  - select: `` `Browser action: clear selection in slot ${id}` `` or `` `Browser action: select candidate ${nextCandidateId} in slot ${id}` `` (`:80-81`).
  - stage: `` `Browser action: clear human stage for asset ${id}` `` or `` `Browser action: set human stage for asset ${id} to ${stage}` `` (`:88-89`).
- Any other auth gives 400 'Decisions require an authorized browser or bridge.'.
- The service-level recorder re-validates: the actor and instruction must be non-blank and the channel must be in {reported, browser}, else 400 `MISSING_AUTHORITY` 'A decision requires retained human authority.'.
- Persistence: one `authorities` row per decision (`recorded_by` = actor) linked from the audit event and the decision row. `rationale` is stored on the audit event.
- A losing concurrent command (409) leaves **no** authority row and no watermark bump (`T/decisions.test.ts:283-320`).

### 4.4 Observed playback (clip candidates) (`S/decisions/decisions.service.ts:84-98`)
`observed(candidate, supplied)` behaves as follows:
- **Whole-artifact candidate** (`clipId` null): supplying a revision gives 400 'Whole-artifact targets do not have playback revisions.'; otherwise it returns null.
- **Clip candidate**:
  - If nothing is supplied: 400 'A clip decision requires its observed playback revision.'.
  - If the clip is missing: 404 'Candidate clip was not found.'.
  - If `clips.current_revision_id !== supplied`: 409 'The named clip playback changed. Reload before deciding.' with `current:{candidateId, clipId, currentRevisionId}`.
  - Otherwise it returns `supplied`.

The decision row pins this revision. `getSlotDecision` later returns the clip's **current** playback revision (`:100-112`), so the live view follows corrections and the history stays pinned (`T/decisions.test.ts:217-281`).

### 4.5 Review transitions (`S/decisions/decisions.service.ts:187-249`)
Target type `candidate-review`.
- **Any state can go to any state**, including the same state. There is no transition table. Each review increments `candidate.revision` and appends a `candidate_reviews` row with previous_state and next_state.
- Optimistic checks, in order:
  - the candidate revision
  - the slot revision, only if `expectedSlotRevision` was supplied
  - the replacement candidate revision, if both it and the id were supplied
- In-transaction rules:
  - A disposition with a nextState other than `rejected` gives 400 'Only a rejection can change a selection.'.
  - Rejecting the **currently selected** candidate without a disposition **or** without expectedSlotRevision gives 400 'Rejecting the selected candidate requires an explicit keep, clear, or replace and the expected slot revision.'.
  - A disposition on a non-selected candidate gives 400 'Only the currently selected candidate can use a rejection disposition.'.
  - The observed playback check applies to the reviewed candidate.
  - For `replace`, the replacement must be in the same slot and must not be the same candidate (409 'Replacement must be another candidate in the same slot.', `current:{replacementCandidate}`). The observed playback check applies to the replacement as well.
- Effects:
  - `keep`: the slot is unchanged and `selectionDecision = null`.
  - `clear`: `setSelection(prev to null)`.
  - `replace`: `setSelection(prev to replacement)`.
  - `setSelection` (`:251-264`) increments the slot revision, sets `updatedAt`, and appends a `slot_selections` row in the **same audit event**, so `selectionDecision.auditEventId === decision.auditEventId`.
- Audit before is `{candidate, selection: selectedId|null}`. Audit after is `{candidate, selection, selectionDisposition}`. In history rows, `selectionDisposition` is read back from `audit_events.after_json.selectionDisposition` (`:114-134`).
- Result: `selection` is the SlotDecisionState only if the candidate was selected, else null.

### 4.6 Selection per slot (`S/decisions/decisions.service.ts:266-293`)
Target type `slot-selection`.
- Checks: the slot revision, and the next candidate's revision when one is given.
- Rules:
  - If no previous selection exists and `observedPreviousPlaybackRevisionId` is supplied: 400.
  - The previous target is resolved with `observed(old, observedPreviousPlaybackRevisionId)`, so a clip that was selected before must be confirmed too.
  - A candidate from another slot gives 409 'Selected candidate belongs to another slot.'.
  - A missing candidate gives 404.
  - Selecting without expectedCandidateRevision gives 400.
  - Clearing with an observed playback revision gives 400.
- **Any review state can be selected**, including rejected (`T/decisions.test.ts:188-190`). Re-selecting the same candidate still appends a revision.
- **Approval and selection are independent**:
  - approving never selects, and selecting never changes review state
  - multiple candidates per slot may be approved
  - a slot has at most one `selected_candidate_id`
  - the only coupling is the rejection disposition in §4.5
- Audit before and after are the previous and next SelectionTarget.

### 4.7 Asset stage (`S/decisions/decisions.service.ts:295-313`)
Target type `asset-stage`.
- Optimistic check on the asset revision.
- The new asset has the given stage, revision+1, and `updatedAt`. A `asset_stage_decisions` row is appended.
- The stage is set **only** through this decision endpoint. It starts null and is never inferred.

### 4.8 History reads
- `GET candidates/:id/reviews`: identity `['candidates', id, 'reviews']`.
- `GET slots/:id/selection-history`: identity `['slots', id, 'selection-history']`.
- `GET assets/:id/stage-history`: identity `['assets', id, 'stage-history']`.
- All three order by `revision ASC, id` with key `[String(revision)]`. A missing parent gives 404 '{Candidate|Slot|Asset} was not found.'.
- Each row carries `auditEventId, actor, at, rationale, authority{channel, instruction, recordedBy}` (`:36-52`).
- `GET slots/:id/decision` returns SlotDecisionState.

---

## 5. Search

### 5.1 Index (FTS5) (`M/004-search.sql`; `S/queries/search.service.ts:37-47`)
- `search_documents(id INTEGER PK, record_type, record_id, revision_id, revision, scope IN (project, asset, slot, request, artifact), scope_id, body, current 0|1, UNIQUE(record_type, revision_id))`.
- `search_fts USING fts5(body, content='search_documents', content_rowid='id', tokenize='unicode61')`. This is case-insensitive and strips diacritics (unicode61 default). An AFTER INSERT trigger feeds it.
- **One document per recorded revision.** Revisions are never replaced; only `current` flips.
- Transactional projection, which runs on every mutation inside the transaction:
  1. `UPDATE search_documents SET current=0 WHERE (record_type, record_id) IN (SELECT ... FROM search_sources WHERE audit_event_id = event.id)`.
  2. INSERT all `search_sources` rows with that audit_event_id.
  3. A projection failure rolls back the whole mutation, including the watermark (`T/search.test.ts:284-291`).
- `search_sources` view: what is indexed per record type (`M/004:43-104`):

| record_type | record_id | revision_id | scope / scope_id | body | current |
|---|---|---|---|---|---|
| project | project id | `id:rev` | project / id | name + ' ' + notes | project.revision = r.revision |
| asset | asset id | `id:rev` | asset / id | name, notes, stage | asset.revision = r.revision |
| slot | slot id | `id:rev` | slot / id | name, notes | slot.revision = r.revision |
| artifact | artifact id | artifact id | artifact / id | name, notes, all content_members.source_name | 1 (event: target_type capture/artifact, target_id = artifact) |
| request | request id | request id | request / id | intent, notes, all proposed input roles | 1 |
| outcome | request id | outcome id | request / request id | status + notes | r.outcome_revision = o.revision |
| claim | assertion id | revision id | artifact / artifact id | field, source_kind, source_detail, and for every json_tree leaf of type text/integer/real: `fullkey + ' ' + atom` (nested values and their paths, such as `$.sampler.label precise dithering`) | current_revision_id = r.id |
| clip | clip id | playback revision id | artifact / artifact id | clip name, source_kind, source_detail | current |
| input | edge id | edge revision id | artifact / output id | role | current AND effective |
| gap | gap id | gap revision id | artifact / output id | description, source_kind | current AND effective |
| review | candidate id | review id | artifact / artifact id | next_state, authority instruction, rationale | candidate.revision = r.revision |
| selection | slot id | selection id | slot / slot id | instruction, rationale | latest revision for the slot |
| stage-decision | asset id | decision id | asset / asset id | next_stage, instruction, rationale | latest for the asset |

The 004 migration backfills all existing rows (`M/004:114-115`). Revision ids are a UUID, or `UUID:rev` for project, asset and slot (`revisionKey`, `C/queries.ts:6-10`).

### 5.2 Query syntax
- `text` is trimmed, 1..1000 characters. It is **always one literal FTS5 phrase**: `"` + text with `"` doubled + `"` (`search.service.ts:25-28`). There are no operators, no prefix and no boolean syntax; it is a tokenized phrase match under unicode61.
- **No relevance ranking** (no bm25):
  - artifact search orders by `captured_at DESC, id ASC`
  - historical search orders by `captured_at DESC, a.id, d.record_type, d.revision_id`
  - text corpus search orders by document id ASC (insertion order)

### 5.3 Artifact search `GET /api/queries/search` (`search.service.ts:49-172`)
Input: `searchInput = {limit, cursor, filters: artifactFilters default {}, text?, scope: current|history default current}` (`C/queries.ts:43-48`). Over HTTP, `filters` is passed as a **JSON string** query parameter; it is JSON-parsed (400 'filters must be a JSON object.' on parse failure) and then zod-validated (`queries.controller.ts:20-28`).

`artifactFilters` (strict; `C/queries.ts:23-42`). `ids` = uuid[1..50] and `textValues` = string(1..200)[1..50]. All present filters are combined with **AND**; values within one filter are combined with **OR**.
- `projectIds`, `assetIds`, `kinds`: `a.project_id` / `a.asset_id` / `a.kind IN (...)`. These are the artifact's original owner.
- `slotIds`, `reviews` (reviewState[]), `selection` (selected / not-selected / formerly-selected) are evaluated **on one candidate placement**: `EXISTS candidate c JOIN slot s WHERE c.artifact_id=a.id AND c.slot_id IN slotIds AND c.review_state IN reviews AND (selection predicates OR'd)`.
  - `selected`: `s.selected_candidate_id = c.id`
  - `not-selected`: `s.selected_candidate_id IS NOT c.id`
  - `formerly-selected`: the candidate is not currently selected AND it appears as `previous_candidate_id` in that slot's `slot_selections`
- `unslotted`: the artifact has no candidate anywhere. When it is combined with placement filters, the result is `(placed OR unslotted)` only if all of the following hold (`:87-91`):
  - `unslotted` or `selection` contains `not-selected`
  - there is no `reviews` filter
  - `selection` is absent or contains `not-selected`
  - `slotIds` is absent or `unslotted` is set
- `stages` / `stageNone`: `owner.stage IN (...)` OR `owner.stage IS NULL`, where the owner is the artifact's asset.
- `producers`: the artifact has a current **known** `producer` claim where any **text leaf** of its JSON value equals one of the values (exact, case-sensitive).
- `captured {from?, through?}` (ISO datetimes): `a.captured_at >= from` and `<= through`, both inclusive, compared lexically as strings.
- `produced {from?, through?}`: there is a current known `productionTime` claim whose JSON value is text and parses under `julianday`, and the julianday comparisons are inclusive.
- `unknownProductionDate`: no parseable known text productionTime, which covers missing, unknown, absent, non-text and unparseable. With `produced` as well, the result is `(match OR unknown)`.
- A range whose from is later than through gives 400 'The date range ends before it begins.' (applies to both captured and produced).
- `ancestorOf` / `descendantOf`: artifacts transitively upstream or downstream of any listed id via effective current edges, **excluding the listed ids themselves**.
- `text` with scope `current`: `EXISTS` a **current** document matching the phrase that is *associated* with the artifact (`:140-144`). A document is associated when:
  - scope is artifact and scope_id equals the artifact id, or
  - scope is asset and scope_id equals the artifact's asset, or
  - scope is project and scope_id equals the artifact's project, or
  - scope is request and scope_id equals the artifact's request_id, or
  - scope is slot and the artifact is a candidate in that slot.

  So a match on project notes returns every artifact in the project.
- `text` with scope `history`: a JOIN over **all** documents (current or not). Each (artifact, matching document) pair is a hit, and `matchedRevision` is set. Key `[capturedAt, artifactId, type, revisionId]`. Scope `history` without text gives 400 'Historical search requires text.'.
- Identity: `['artifact-search', filters, text|null, scope, 'captured-desc-id']`, or `[..., 'captured-desc-id-revision']` for history. A cursor reused with different filters gives 409.
- `SearchHit = {artifactId, projectId, assetId, kind, name, capturedAt, recordUrl:'/api/artifacts/{id}', matchedRevision: {type, recordId, revisionId, revision, url:'/api/queries/revisions/{type}/{encodeURIComponent(revisionId)}'} | null}`.

### 5.4 Text corpus `GET /api/queries/text` (`search.service.ts:185-209`)
- `textSearchInput = {limit, cursor, text (required, 1..1000), scope current|history}`. This searches **all** documents, including standalone requests with no capture. `current` restricts the search to `d.current = 1`.
- Order and key are `d.id`. Identity `['text-corpus', text, scope, 'document-id']`.
- `TextHit = {type, recordId, revisionId, revision, scope, scopeId, excerpt: substr(body, 1, 512), excerptTruncated: length(body) > 512, recordUrl, revisionUrl}`.
- `recordUrl = /api/{dest}/{recordId}`, with dest chosen per type: project→projects, asset→assets, slot→slots, artifact→artifacts, request→requests, outcome→requests, claim→assertions, clip→clips, input→inputs, gap→gaps, review→candidates, selection→slots, stage-decision→assets (`:19-24`).

### 5.5 Exact revision `GET /api/queries/revisions/:recordType/:revisionId` (`search.service.ts:212-245`)
- The path params are **not** validated by the server. The MCP client validates them with `revisionKey`.
- It looks up the search document by (type, revision_id); 404 'Recorded revision was not found.' if there is none or the type is unknown.
- It loads the raw source row with `SELECT *`, so the record has **snake_case DB columns**:
  - project, asset, slot: from `*_revisions` by (id, revision)
  - artifact: from `artifacts`
  - request: from `requests`
  - outcome: from `request_outcomes`
  - claim: from `provenance_revisions`
  - clip: from `playback_revisions`
  - input: from `input_edge_revisions`
  - gap: from `lineage_gap_revisions`
  - review: from `candidate_reviews`
  - selection: from `slot_selections`
  - stage-decision: from `asset_stage_decisions`
- It also loads the audit actor and at.
- Returns `RevisionDetail = {type, recordId, revisionId, revision, current: bool, actor, at, record}`.

### 5.6 Limits summary
- Page limit is 1..50 (default 20); text is at most 1000 characters; filter arrays hold 1..50 entries; the cursor is at most 65536 characters.
- Excerpts are 512 characters.
- Alternatives are capped at 50.
- Proposed inputs and related artifacts in context are capped at 5 each.

---

## 6. Context service: fresh-agent task context (`S/queries/context.service.ts`)

`GET /api/queries/context`, with `contextQuery` (`C/queries.ts:114-124`): `{limit 1..50 default 20, cursor?, projectId?, projectName?(1..200), assetId?, assetName?, slotId?, slotName?, sourceArtifactId?, section?: slots|candidates|artifacts|claims|inputs|gaps|requests}`, plus a refine that assetId or assetName is required.

Principle (`:124`): "No slot or source is guessed from names, prior requests, review state, or captured ownership."

### 6.1 Identity resolution
- A cursor without `section` gives 400 'A context cursor requires its section.'.
- Project (`:167-181`):
  - By id: 404 if missing; 400 if a given projectName does not match exactly ('Project ID and name disagree.').
  - By exact name: up to 51 rows. None gives 404. More than one gives 409 (ambiguity, below).
  - If neither is given, the project is null and is later derived from the asset.
- Asset (`:183-199`):
  - By id: 404 if missing; 400 if it is not in the given project ('Asset does not belong to the specified project.'); 400 on a name mismatch.
  - By exact name, scoped to the project if one was resolved. 404 if none; 409 if ambiguous.
- Slot (`:201-217`), only if slotId or slotName is given:
  - It matches by id, or by `normalizeSlotName(name)` within the asset. `normalizeSlotName` is NFKC, trim, collapse whitespace runs to one space, lowercase (`C/catalog.ts:9-11`). For example `'Ａrt   Pose'` matches `'Art Pose'`.
  - 404 if missing; 400 'Slot does not belong to the specified asset.'; 400 'Slot ID and name disagree.'.
- `sourceArtifactId` must exist (404 'Source artifact was not found.'). It may be owned by **any** project.
- Ambiguity 409 (`:92-101`):

  ```
  {code:'CONFLICT', message:'The {category} name is ambiguous. Specify its ID.',
   alternatives:[{category, id, name, url:'/api/{projects|assets|slots}/{id}'}] (first 50, ORDER BY id),
   alternativesTruncated: rows > 50,
   alternativesUrl (only when truncated)}
  ```

  `alternativesUrl` is `/api/projects?limit=50`, or `/api/assets?limit=50[&projectId=...]`, or `/api/assets/{assetId}/slots?limit=50`.

### 6.2 Relevant scope
"Relevant artifacts" = the explicit `sourceArtifactId` ∪ every artifact that is the **currently selected candidate of any slot of the asset** (`relevantPredicate`, `:102-109`; artifacts CTE `:330-336`).

This set excludes artifacts merely owned by the asset and unselected placed candidates. An artifact owned by a foreign asset counts if it is selected in one of this asset's slots.

### 6.3 Result shape (`C/queries.ts:126-137`; built at `:125-165`)

```
{ watermark,
  project:{id, name, notes: TextExcerpt, url:'/api/projects/{id}'},
  asset:{id, name, stage, notes: TextExcerpt, url},
  targetSlot:{id, name, selectedCandidateId, notes, url} | null,
  explicitSource:{id, url:'/api/artifacts/{id}'} | null,
  sections:{slots, candidates, artifacts, claims, inputs, gaps, requests},   // each = {items: ContextItem[], nextCursor, truncated: nextCursor != null}
  alternatives: [] if targetSlot else the FIRST slots page as [{category:'slot', id, name, url}] }
```

- `ContextItem = {id, url, record}`.
- `TextExcerpt = {value, truncated, fullRecordUrl}`. The excerpt limit is **512 Unicode code points**; SQL fetches `substr(col, 1, 513)` and JS counts code points (`:67-85`).
- Sizing: each section is independently bounded by `limit`. Every long text is a 512-code-point excerpt with a link. Nested lists are capped at 5 with a truncated flag and a URL.
- Continuation: per-section pagination identity is `['context', projectId, assetId, targetSlotId|null, sourceId|null, limit, sectionName]` (`:139`, `:219-225`). The `cursor` applies **only** to `section`; every other section returns its first page. `alternatives` always comes from the first slots page, even while paging slots (`:151-152`).

### 6.4 Sections (exact contents and order)
1. **slots** (`:227-278`): all slots of the asset ordered by `(name, id)`; key `[name, id]`. Record:
   - Fields: `{name, notes: Excerpt, selectedCandidateId, selectionState: 'currently-selected'|'unselected', decisionUrl: '/api/slots/{id}/decision', selectionHistoryUrl: '/api/slots/{id}/selection-history', latestSelectionDecision, selected}`.
   - `latestSelectionDecision` is null or `{id, revision, url:'/api/queries/revisions/selection/{id}', historyUrl, actor, at, authority:{channel, instruction: Excerpt, recordedBy}, rationale: Excerpt|null, previous: Target|null, next: Target|null}`, taken from the highest slot_selections revision. The excerpt's `fullRecordUrl` is the selection-history URL.
   - `selected` is null or `{candidateId, candidateUrl, artifactId, artifactUrl, reviewState, clip: null | {id, name, url:'/api/clips/{id}', currentRevisionId, currentRevisionUrl:'/api/playback-revisions/{id}'}}`. The clip shows the **current** revision.
2. **candidates** (`:280-326`): empty unless there is a target slot. The target slot's candidates are ordered by `(placed_at, id)`. Record:
   - Fields: `{placement:{slotId, slotUrl, placedAt}, artifactId, artifactName, artifactUrl, originalOwner:{projectId, projectName, projectUrl, assetId, assetName, assetUrl}, clip|null (current revision), reviewState, revision, selectionState: 'currently-selected'|'not-selected', latestReviewDecision, reviewHistoryUrl, slotDecisionUrl, selectionHistoryUrl}`.
   - `latestReviewDecision` is null or the decision metadata (`url:'/api/queries/revisions/review/{id}'`, history `/api/candidates/{id}/reviews`) plus `previousState, nextState, playbackRevisionId, selectionDisposition` (from the audit after_json).
3. **artifacts** (`:328-357`): the relevant set ordered by id. Record:
   - `{name, kind, capturedAt, recordedBy, notes: Excerpt, memberCount, originalOwner{...}, requestId, requestUrl|null, claimsUrl, inputsUrl, gapsUrl, lineageUrl:'/api/queries/lineage/{id}?direction=inputs', dependentsUrl:'...?direction=dependents'}`.
4. **claims** (`:359-399`): for each relevant artifact, every recorded assertion (any field) **plus** one synthetic row per **standard productionField that is not recorded**. Ordered by `(artifactId, field)`.
   - Item id: the assertion id, or `'{artifactId}:{field}'` for a synthetic row.
   - Item url: `/api/assertions/{id}`, or `/api/artifacts/{a}/claims/{field}` for a synthetic row.
   - Record: `{artifactId, artifactUrl, field, state: known|unknown|absent|'not-recorded', revision, currentRevisionId, historyUrl|null, valueJson: Excerpt of the JSON text (known only) | null, source: {kind, detail: Excerpt|null} | null}`.
5. **inputs** (`:401-423`): effective current edges whose output is relevant, ordered by `(outputArtifactId, edgeId)`. Record:
   - `{kind:'actual-input', outputArtifactId, outputArtifactUrl, inputArtifactId, inputArtifactUrl, clipId, clipUrl, playbackRevisionId, playbackRevisionUrl, role, revision, currentRevisionId, historyUrl, inputLineageUrl, dependentLineageUrl}`.
6. **gaps** (`:425-447`): effective current gaps of relevant outputs, ordered the same way. Record:
   - `{outputArtifactId, outputArtifactUrl, kind, inputArtifactId, inputArtifactUrl, clipId, clipUrl, description: Excerpt, sourceKind, currentRevisionId, revision, historyUrl}`.
7. **requests** (`:449-501`): the request qualifies if either of these holds:
   - its asset is this asset AND (there is no target slot, OR request.slot_id is null, OR request.slot_id equals the target slot)
   - it captured a relevant artifact

   Ordered by `recorded_at DESC, id`. Record:
   - `{projectId, assetId, slotId, slotUrl, intent: Excerpt, notes: Excerpt, recordedBy, recordedAt, outcome, proposedInputCount, proposedInputs, proposedInputsTruncated, proposedInputsUrl: requestUrl, capturedArtifactCount, capturedArtifactsUrl: requestUrl, actualInputsForRelevantArtifacts, actualInputsForRelevantArtifactsTruncated}`.
   - `outcome` is `{status:'unknown'}` or `{status, revision, notes: Excerpt, historyUrl:'/api/requests/{id}/outcomes'}`.
   - `proposedInputs` has at most 5 entries, each `{id, ordinal, artifactId, artifactUrl, clipId, clipUrl, playbackRevisionId, playbackRevisionUrl, role, kind:'proposed-input'}`.
   - `actualInputsForRelevantArtifacts` has at most 5 entries, each `{artifactId, inputsUrl, gapsUrl}`, covering this request's captured artifacts that are relevant.

---

## 7. HTTP endpoints (all are prefixed `/api`; auth per §0.3)

### Requests, provenance and lineage (`S/requests/requests.controller.ts`)
| Method | Path | Body / query | Response | Errors |
|---|---|---|---|---|
| GET | `assets/:assetId/requests` (:48) | pageInput | QueryPage<RequestSummary> | 400, 404 asset, 409 cursor |
| POST | `projects/:projectId/assets/:assetId/requests` (:52) | createRequestInput | 201 RequestRecord | 400 (zod, project/asset/slot mismatch, exact input), 404 asset/artifact |
| GET | `requests/:requestId` (:58) | none | RequestRecord | 404 |
| GET | `requests/:requestId/outcomes` (:60) | pageInput | QueryPage<OutcomeReport> | 404 |
| POST | `requests/:requestId/outcomes` (:64) | reportOutcomeInput | 201 RequestRecord | 400, 404, 409 revision |
| GET | `artifacts/:artifactId/claims` (:70) | pageInput | QueryPage<ClaimRecord> | 404 artifact |
| GET | `artifacts/:artifactId/claims/:field` (:74) | none | ClaimRecord or NotRecordedClaim (200) | 404 artifact |
| POST | `artifacts/:artifactId/claims` (:78) | `{claims[1..128]}` | 201 ClaimRecord[] | 404, 409 duplicate field |
| GET | `assertions/:assertionId` (:83) | none | ClaimRecord | 404 |
| GET | `assertions/:assertionId/history` (:85) | pageInput | QueryPage<ClaimRevision> | 404 |
| PATCH | `assertions/:assertionId` (:89) | correctClaimInput | ClaimRecord | 400 field change, 409 revision |
| GET | `artifacts/:artifactId/inputs` (:95) | pageInput | QueryPage<InputEdgeRecord> (effective) | 404 |
| GET | `artifacts/:artifactId/gaps` (:99) | pageInput | QueryPage<LineageGapRecord> (effective) | 404 |
| GET | `artifacts/:artifactId/inputs/history` (:103) | pageInput | QueryPage<InputEdgeRecord> (all edges, current revision) | 404 |
| GET | `artifacts/:artifactId/gaps/history` (:107) | pageInput | QueryPage<LineageGapRecord> | 404 |
| POST | `artifacts/:artifactId/inputs` (:111) | `{inputs[1..128]}` | 201 InputEdgeRecord[] | 400 self/exact, 404, 409 cycle |
| GET | `inputs/:edgeId` (:116) | none | InputEdgeRecord | 404 |
| GET | `inputs/:edgeId/history` (:118) | pageInput | QueryPage<InputEdgeRevision> | 404 |
| PATCH | `inputs/:edgeId` (:122) | correctInputInput | InputEdgeRecord | 400, 409 revision/cycle/gap-guard |
| POST | `inputs/:edgeId/retract` (:127) | `{expectedRevision}` | 201 InputEdgeRecord | 409 revision/gap-guard |
| POST | `artifacts/:artifactId/gaps` (:132) | `{gaps[1..128]}` | 201 LineageGapRecord[] | 400 playback rules, 404 |
| GET | `gaps/:gapId` (:137) | none | LineageGapRecord | 404 |
| GET | `gaps/:gapId/history` (:139) | pageInput | QueryPage<LineageGapRevision> | 404 |
| PATCH | `gaps/:gapId` (:143) | correctGapInput | LineageGapRecord | 400, 409 |
| POST | `gaps/:gapId/retract` (:148) | `{expectedRevision}` | 201 LineageGapRecord | 409 |

All writes take the actor from the auth kind. Launcher or no auth gives 400.

### Decisions (`S/decisions/decisions.controller.ts`)
| Method | Path | Body / query | Response | Errors |
|---|---|---|---|---|
| GET | `slots/:slotId/decision` (:50) | none | SlotDecisionState | 404 |
| GET | `candidates/:candidateId/reviews` (:54) | pageInput | QueryPage<CandidateReviewDecision> | 404 |
| GET | `slots/:slotId/selection-history` (:58) | pageInput | QueryPage<SlotSelectionDecision> | 404 |
| GET | `assets/:assetId/stage-history` (:62) | pageInput | QueryPage<AssetStageDecision> | 404 |
| PATCH | `candidates/:candidateId/review` (:67) | reviewCandidateInput | ReviewResult | 400 (zod, MISSING_AUTHORITY, disposition rules, observed), 404, 409 (revision, playback changed, replacement slot) |
| PATCH | `slots/:slotId/selection` (:76) | selectCandidateInput | SelectionResult | 400, 404, 409 (revision, other slot, playback changed) |
| PATCH | `assets/:assetId/stage` (:84) | setStageInput | StageResult | 400, 404, 409 revision |

### Queries (`S/queries/queries.controller.ts`, prefix `api/queries`)
| Method | Path | Query | Response | Errors |
|---|---|---|---|---|
| GET | `search` (:20) | limit, cursor, text, scope, `filters`=JSON string | QueryPage<SearchHit> | 400 (filters JSON, zod, date range, history without text), 409 cursor |
| GET | `text` (:30) | limit, cursor, text, scope | QueryPage<TextHit> | 400, 409 |
| GET | `context` (:35) | contextQuery | ContextResult | 400, 404, 409 ambiguity/cursor |
| GET | `lineage/:artifactId` (:40) | direction, limit, cursor | LineagePage | 400, 404, 409 |
| GET | `revisions/:recordType/:revisionId` (:45) | none | RevisionDetail | 404 |

---

## 8. Test parity checklist

All of these tests are skipped off Windows (`process.platform !== 'win32'`). The fixtures `createStore`, `createStoredArtifact`, `createClipRevision` and `mediaServer` live in `T/helpers`.

### `T/production.test.ts`
1. **"request intent and exact proposals remain distinct from actual inputs and an unreported outcome after restart (AE9)"** (:13):
   - A request with a proposed clip input (pinned revision, role "starting artwork") and a captured result whose actual input is a different artifact and clip.
   - After a clip correction and a reopen: the intent and recordedBy persist, the outcome is `{status:'unknown'}`, capturedArtifacts is [result], and the proposal keeps the old playbackRevisionId and role.
   - listInputs shows only the actual input.
   - Raw UPDATE of proposed_inputs and DELETE of requests both fail with the immutability messages.
2. **"distinct claim states, sourced corrections, nested metadata and recording history survive restart (AE10)"** (:47):
   - A duplicate field within one batch gives "already exists"; the watermark is unchanged and no claims are recorded.
   - known, unknown, absent and nested-known claims round-trip exactly (source detail omitted when absent); `prompt` returns not-recorded.
   - The correction unknown to known gives revision 2. A stale expectedRevision gives RevisionConflict. A field change gives "cannot change the assertion field" with the watermark unchanged.
   - After a reopen, history is `[[1, unknown, bridge], [2, known, browser]]`; absent persists; DELETE of revisions fails "claim history is immutable".
3. **"request association errors are atomic; outcome reports remain separate from later capture (AE9)"** (:96):
   - A wrong project, a foreign slot, and a foreign clip playback in a proposal all fail with "does not belong" and leave the watermark unchanged.
   - Foreign artifact proposals are allowed. requireAssociation with another project or asset gives "different project or asset".
   - Outcome failed (rev 0→1), then a capture keeps `failed` and lists the artifact; cancelled (1→2); another capture keeps cancelled; both artifacts are listed. A stale expectedRevision 1 gives a conflict.
   - After a reopen, history is `[failed, agent, 'Tool timed out'], [cancelled, human, '']`. UPDATE of request_outcomes fails "outcome history is immutable".
4. **"HTTP routes expose real durable request, claim, lineage and history records through bridge authorization"** (:141):
   - Over HTTP with the bridge bearer: POST request gives 201 with outcome unknown; POST claims gives 201; GET claims/prompt gives 200; POST outcomes gives 201; GET assertion history gives 200; GET inputs and gaps give 200 with empty items.
   - A request body with an unknown key gives 400.
5. **"forward 002 migration preserves populated 001 revision pointers and permits shared-event history"** (:190): migration-only. It checks that 001 data survives 002 and that multiple revisions may share an audit event (an `audit_event_id` that is not unique). *Dart: N/A for upgrades (no back-compat), but the schema must allow several revision rows per audit event (capture composition).*
6. **"forward 005 migration protects populated project history and retained exact search links"** (:311): migration-only. project_revisions become immutable, and historical `projectId:1` search documents keep `current=0`. *Dart: keep the immutability and the historical-link semantics; the upgrade path itself is N/A.*

### `T/lineage.test.ts`
1. **"three exact inputs across assets preserve roles and do not change rejected source decisions (AE7)"** (:9):
   - Three inputs from three assets (whole artifact with a role, clip with a pinned revision and a role, whole artifact without a role) are stored as recorded.
   - The rejected source candidate stays rejected. After a clip correction the edge keeps the old revision.
   - The inputs traversal from the output returns the output plus the three sources; the dependents traversal from the body source returns that source plus the output.
2. **"correction, retraction, cycles and self-links leave exact earlier edges and failed writes atomic (AE14)"** (:51):
   - Correcting first→second gives rev 2, and the traversal follows it. Retracting gives effective false, so listInputs is empty while listInputHistory still has the edge. History effectives are [T, T, F]. A stale correction gives a conflict.
   - A correction restores it (rev 4).
   - A batch that adds a cycle gives "lineage cycle" with the watermark unchanged and nothing added. A self input gives "own input" with the watermark unchanged. A correction that would create a cycle gives "lineage cycle"; the edge is unchanged.
   - History paginates with limit 2 into 2 pages, with exact `[rev, artifact, effective, actor]` rows. DELETE of revisions fails "input history is immutable".
3. **"explicit upstream and playback gaps preserve unknown history without fictional inputs (AE14)"** (:110):
   - A playback gap without an artifact-level input gives "artifact-level input". After an artifact-level input is added, upstream and playback gaps are recorded; the input keeps playbackRevisionId null.
   - The traversal includes the gaps in encounteredGaps.
   - The gap is corrected, then retracted. listGaps shows only the other gap; gap history has 3 revisions with effective flags; UPDATE fails "gap history is immutable".
4. **"playback gaps keep an effective artifact-level input until explicitly corrected or retracted"** (:150):
   - The gap guard returns 409 CONFLICT, leaves the watermark unchanged and adds no revision, when an edge is changed to another artifact, changed to a clip input, or retracted.
   - A role-only correction is allowed.
   - With a second duplicate edge present, the first can be retracted; the remaining edge is then guarded.
   - Correcting the gap to upstream releases the guard. A new playback gap on the replacement blocks retracting that edge until the gap is retracted.
5. **"composition on an existing capture stores multiple claims, input branches and gaps in one atomic event"** (:208): one `mutate` holds 2 claims, 2 edges and 1 gap, and all 5 revisions share the same audit_event_id; they persist after a reopen.

### `T/decisions.test.ts`
1. **"AE3/AE5: multiple per-slot approvals, absent selection, stage only by instruction, and foreign asset placement"** (:48):
   - Initially there is no selection, the stage is null, and the review history is empty.
   - Bridge review, selection, or stage **without instruction** gives 400.
   - A browser approval gets channel browser, an instruction matching `/review candidate.*approved/`, the rationale, previousState unreviewed, and actor browser.
   - Two approvals coexist in one slot; rejected and reviewed-undecided work elsewhere; the foreign placement keeps the owner asset.
   - Browser stage null→Exploring. A stale stage or review revision gives 409.
   - The selection history stays empty and the decision.selected stays null. The stage history has 1 entry, then a bridge clear stage (Exploring→null, channel reported) brings it to 2. After a reopen the stage is null.
2. **"AE4/AE8: selected rejection keep, clear, replace are atomic; wrong-slot candidate and descendants stay intact"** (:131):
   - Selecting through the browser does not alter the review state.
   - Rejecting the selected candidate without a disposition gives 400. Replace with a candidate from another slot gives 409 with no revision changes. A stale slot revision gives 409.
   - keep: the slot is unchanged and selectionDecision is null. clear: the slot rev becomes 3 and the audit ids match. Re-selecting a rejected candidate is allowed. replace: the selection moves to next and the audit ids match.
   - Review dispositions read back as [keep, clear, replace]. The selection history is `[null→old, old→null, null→old, old→next]`.
   - The dependents lineage is intact, and the descendant's approval and selection are untouched.
3. **"AE14: clip decision pins observed playback while current selection follows corrections and production input stays pinned"** (:217):
   - Selecting a clip candidate without observedPlaybackRevisionId gives 400; with it, the decision pins the revision (cycleMs 500).
   - After a clip correction the live decision shows the new revision (cycleMs 800) while the history keeps the old one. The input edge history keeps the old playbackRevisionId.
   - A review with a stale observed revision gives 409. Clearing with a stale observedPreviousPlaybackRevisionId gives 409. A review with the current revision succeeds and records it.
4. **"mixed browser/bridge commands from one revision commit once; loser retains no authority or watermark event"** (:283):
   - Concurrent browser approve and bridge reject at revision 1 return statuses {200, 409}. One review is recorded with the matching channel, candidate rev 2, and the slot untouched.
   - The watermark equals the winner's audit event id, exactly 1 authority row exists, and UPDATE of candidate_reviews fails.

### `T/search.test.ts`
1. **"AE6/AE8: AND/OR facts, branches after reselection, explicit gaps and keyset continuation"** (:36). A text search finds the orphan request (type request, recordUrl /api/requests/id). Filter expectations, exact sets:
   - projectIds(other) gives elsewhere.
   - asset+slot(concept) gives g003, g005.
   - slot(concept)+asset(sword) gives borrowed.
   - asset+unslotted gives w002, a006, gif.
   - slot(sprite)+unslotted+asset gives g003, g005, s004, w002, a006, gif.
   - slot(sprite)+reviews(rejected) gives ∅.
   - slot(sprite)+selected gives ∅.
   - approved+selected gives ∅.
   - stage Exploring+kind gif gives gif.
   - stageNone+project gives borrowed.
   - rejected gives g003.
   - approved gives g003, g005, s004.
   - formerly-selected gives g003.
   - selected gives g005.
   - producers OpenAI gives g003.
   - captured equal from/through gives the 5 artifacts.
   - produced from 2025 gives g003.
   - unknownProductionDate gives g005, s004, w002, a006, gif.
   - ancestorOf a006 gives g003, borrowed, s004, w002.
   - descendantOf g003 gives s004, w002, a006.
   - a combined filter gives ∅.

   Continuation and lineage checks:
   - Keyset pages at equal timestamps have no duplicates and are complete.
   - A cursor reused with other filters gives 409 CONFLICT.
   - A paged dependents lineage gives g003, s004, w002, a006.
   - encounteredGaps reports the description.
   - A lineage cursor reused with another direction gives 409.
   - Any new mutation (project create) makes an old search cursor give 409.
2. **"R36: a wide lineage branch pages every input and explicit gap without hiding the frontier"** (:174): 52 inputs and 52 gaps at limit 5. Every link and gap is emitted exactly once, the frontier is non-empty while a cursor exists, and visited covers everything.
3. **"R36: signed lineage continuation exhausts a legal 500+ ancestor branch"** (:213):
   - Setup: 4 branches × 128 ancestors with one shared ancestor, limit 20.
   - A repeated first page is deep-equal. Every page has 1..20 items and visitedCount is within the total. Each cursor is at most 65536 characters and passes lineageQuery.
   - It takes more than 20 pages. All artifacts and edges are seen exactly once, and the final visitedCount equals the total.
4. **"R23: transactional FTS current/history nested values, rollback and exact revision link"** (:263):
   - The corrected prompt is not found under current but is found under history, with matchedRevision equal to the old revision id. Text history finds the same revision.
   - getRevision gives current false for the old revision and true for the new one. A nested parameter value can be found.
   - A failing projection rolls back the project update (watermark unchanged, name unchanged, the new term not found).
5. **"R23: schema-3 profile upgrades and backfills current, superseded and nested text"** (:294): migration backfill from version 3 to 5, covering current, superseded and nested text and project notes. *Dart: N/A as an upgrade; equivalent coverage is that indexing covers all record types from the start.*

### `T/context.test.ts`
1. **"context keeps an unselected target and explicit source distinct, with captured ownership and actual provenance"** (:16):
   - With no slot, targetSlot is null; alternatives is [slot]; candidates is empty; artifacts is [source].
   - The NFKC slot name resolves; selectedCandidateId is null; explicitSource is set.
   - The candidate shows its placement and original owner (a foreign project).
   - Claims: seed unknown, negativePrompt absent, prompt not-recorded, parameters truncated with a /api/assertions/ URL.
   - The input has kind actual-input.
   - The request outcome is failed with truncated notes; proposedInputs shows the proposal; actualInputsForRelevantArtifacts lists the source with its URLs.
2. **"ambiguous project or asset names raise 409 with bounded explicit ID alternatives"** (:78):
   - Project and asset name ambiguity produce alternatives with ids and URLs.
   - With 52 projects of the same name: 50 alternatives, truncated true, alternativesUrl `/api/projects?limit=50`.
   - An unknown sourceArtifactId gives NotFound. A foreign slot id gives BadRequest.
3. **"all context categories use independent bounded continuations and note excerpts stay linked"** (:122):
   - Project and asset notes are truncated with the correct fullRecordUrl. Slots at 50 are truncated; the next slots page gives 2 and alternatives is still 50; the union is 52.
   - The claims and gaps second pages complete with no duplicates.
   - At limit 1 with a target slot: the target notes, inputs and requests are truncated. The request intent and notes are truncated and proposedInputCount is 1. The gap description is truncated.
   - The inputs and requests next pages give different ids.
4. **"selected named clip points to its current revision without rewriting its earlier selection"** (:190): after a clip correction, the slot's selected.clip.currentRevisionId and URL show the new revision. selectionHistoryUrl is correct, artifacts holds the captured artifact, the candidate shows currently-selected, and explicitSource is null.
5. **"unselected target still pages every asset slot selection and its provenance, including foreign ownership"** (:224):
   - The overview artifacts are the selected artifacts in the asset's slots, including a foreign-owned one.
   - The target slot has no selection and no candidates, and its latestSelectionDecision is null. Paging artifacts at limit 1 collects both.
   - The slots page is truncated at 50. In the last page, the latest selection's next candidate and an untruncated instruction are correct.
   - The first slot's decision has previous null, the next candidate and artifact, actor bridge, at set, and the instruction and rationale truncated (rationale link to selection-history).
   - The review decision is unreviewed→approved by bridge, with a truncated instruction and rationale linking to /reviews. The foreign candidate has no review, a placement and a foreign owner.
   - Claims include unknown seed and known prompt. The inputs, gaps and requests sections include the foreign-owned selected artifact's records.

---

## 9. Porting notes and gotchas
- The ordering of checks (zod, then recorder, then optimistic revision, then in-transaction) decides 400 vs 409 in several tests. For example, a stale stage revision with a valid instruction gives 409.
- Every mutation must bump the single watermark. Every cursor and page carries it. Lineage traversal replays from the origin, so its cost is O(position).
- History list endpoints order revisions ascending. Request and search lists order newest first by recorded or captured time, then by id ascending for ties.
- `listInputHistory` and `listGapHistory` return *edges or gaps in their current revision* (retracted ones included), not all revisions.
- The claim `source.detail` key is omitted when null in production records. In context records `detail` is explicitly `null`.
- `GET revisions` returns raw snake_case rows. Decide whether the Dart port mirrors this (parity) or maps to camelCase consistently in both server and client.
- Captured and produced range comparisons differ: `captured` is a lexical ISO string compare, while `produced` uses julianday.
- Text search is a phrase match with unicode61 tokenization. A Dart port on SQLite (sqlite3 + FTS5) can reuse the same view and trigger SQL as-is.
