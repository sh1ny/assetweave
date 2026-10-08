# 02 — Capture, Content Store, Recovery, Media, Playback: parity inventory

Source repo: `F:/Dev/Dart/assetweave` (TypeScript/NestJS/Fastify prototype). All paths below are relative to it.
Citations are `file:line` in the real files.

Files covered:

- `apps/server/src/capture/capture.controller.ts` (64 lines), `capture.module.ts`, `capture.service.ts` (229), `content-store.ts` (361), `reconcile.ts` (57)
- `apps/server/src/media/gif-controls.ts` (68), `media.controller.ts` (91), `media.module.ts`, `media.service.ts` (231), `playback.service.ts` (168)
- Contracts: `packages/contracts/src/capture.ts`, `media.ts`, `playback.ts` (the zod schemas and limit constants live here, not in the server)
- Tests: `apps/server/test/capture.test.ts`, `capture-concurrency.test.ts`, `capture-recovery.test.ts`, `media.test.ts`, `playback.test.ts`, `helpers/media-fixture.ts`, `helpers/store-fixture.ts`; also `apps/web/src/lib/playback.ts` and its test (client frame scheduling)
- `docs/local-workflow.md` lines 47-63 (capture, media, playback) and 25-37 (profile, recovery)
- Related DB DDL: `apps/server/src/database/migrations/001-domain.sql:127-196,381-384`, `002-domain-integrity.sql:86-120`

---

## 0. Every limit and constant in one table

| Constant | Value | Where | Used for |
|---|---|---|---|
| `captureLimits.metadataBytes` | 256 KiB (262144) | `packages/contracts/src/capture.ts:6` | max UTF-8 bytes of the `metadata` multipart field; busboy `fieldSize` |
| `captureLimits.memberBytes` | 32 MiB (33554432) | `capture.ts:7` | per-member max; schema `byteCount.max`; busboy `fileSize`; streaming check; `verifyMember` lstat cap |
| `captureLimits.aggregateBytes` | 128 MiB | `capture.ts:8` | schema superRefine on declared sum (`capture.ts:38`) and the running sum while streaming (`capture.service.ts:251`) |
| `captureLimits.members` | 128 | `capture.ts:9` | `members.max`; busboy `files`; `parts = members+1`; `writeMember` ordinal bound (`content-store.ts:127`) |
| `captureLimits.transferMs` | 120000 ms | `capture.ts:10` | whole-upload timer; aborts and destroys the socket (`capture.service.ts:210-213`) |
| busboy `fields` | 1 | `capture.service.ts:219` | only one non-file field (metadata) |
| busboy `fieldNameSize` | 64 | `capture.service.ts:221` | |
| busboy `headerPairs` | 32 | `capture.service.ts:221` | |
| `maxDescriptorBytes` | metadataBytes + 128 KiB = 384 KiB | `content-store.ts:19` | max size of `manifest.json` on read |
| `operation.json` max | 2048 bytes | `content-store.ts:282` | staging marker read during reconciliation |
| hash read scratch buffer | 64 KiB | `content-store.ts:224,249,312` | streaming SHA-256 verify |
| member stored-name format | `%04d.bin` (`0000.bin`...) | `content-store.ts:132`; schema regex `^\d{4}\.bin$` `capture.ts:57` | |
| file mode for new files | `0o600`, flag `wx` (O_CREAT/O_EXCL) | `content-store.ts:39,133` | |
| `sourceName` | trim, 1..200 chars, no `\ / :` or control chars `\x00-\x1f`, not all dots | `capture.ts:14-16` | filename label, not path |
| `kind`, `name` | trim, 1..200 | `capture.ts:13,28-29` | |
| `notes` | max 16384 | `capture.ts:30` | |
| `mediaType` | trim, 1..100, `^[a-z0-9!#$&^_.+-]+/[a-z0-9!#$&^_.+-]+$` case-insensitive, optional | `capture.ts:22` | |
| `sha256` | `^[0-9a-f]{64}$` (lowercase only) | `capture.ts:17` | |
| `byteCount` | int, positive (>0), <= 32 MiB | `capture.ts:20` | zero-byte members are not allowed |
| claims / inputs / gaps | max 128 each | `capture.ts:33-35` | |
| member ordinal URL param | regex `^\d{1,3}$` AND 0..127 | `capture.controller.ts:15-21`, `media.controller.ts:18-21` | |
| `mediaLimits.maxDimension` | 8192 | `packages/contracts/src/media.ts:4` | width or frame height; also grid/sequence dims max and offsets/gaps max (`playback.ts:175,186-189`) |
| `mediaLimits.maxFrames` | 64 | `media.ts:5` | GIF frames, sharp pages, clip frames length, grid columns/rows, columns*rows |
| `mediaLimits.maxFramePixels` | 4,194,304 (2048²) | `media.ts:6` | per-frame width*height; sharp `limitInputPixels`; GIF logical screen |
| `mediaLimits.maxDecodedPixels` | 16,777,216 (4 × 2048²) | `media.ts:7` | aggregate decoded pixels per capture inspection (and per GIF: frames*w*h) |
| `mediaLimits.maxPendingInspections` | 16 | `media.ts:8` | queue length; beyond -> DecodeLimit |
| `mediaLimits.maxConcurrentInspections` | 2 | `media.ts:9` | active native decodes |
| `mediaLimits.deadlineMs` | 8000 | `media.ts:10` | queue wait + work overall deadline |
| `mediaLimits.sharpTimeoutSeconds` | 7 | `media.ts:11` | `sharp().timeout({seconds})` |
| GIF input bound | 14 bytes min, 32 MiB max | `gif-controls.ts:8` | |
| validated decode cache size | 256 entries, FIFO eviction | `media.service.ts:142` | keyed by member sha256 |
| clip frame index | int 0..127 | `playback.ts:176` | |
| clip `durationsMs` | int, positive, <= 60000 each; count 1..64; sum <= 3,600,000 | `playback.ts:196,202` | |
| clip `name` | trim 1..200 | `playback.ts:206` | |
| clip `source.kind` | trim 1..200; `detail` trim <= 16384 optional | `playback.ts:177-180` | |
| page `limit` | 1..50 default 20; `cursor` 1..65536 chars | `packages/contracts/src/queries.ts:12-15` | artifact list, clip list, history |
| MCP preview bound | 256 KiB | `apps/mcp/src/client.ts:212,216` | client-side only; the server sends original bytes |

---

## 1. Capture flow end to end

### 1.1 HTTP surface (`capture.controller.ts`)

| Route | Line | Behaviour |
|---|---|---|
| `POST /api/captures` | 27-35 | Requires `request.localAuthorization` of kind `browser` or `bridge`; `launcher` or missing -> 400 `INVALID_REQUEST` "Capture requires a browser or bridge." (auth middleware has already returned 401 for no credentials; see concurrency test). Response 202 if `status==='in-progress'`, else **201** (including idempotent replays of committed receipts). |
| `GET /api/captures/operations/:operationId` | 36-39 | uuid-validated (`catalogId = z.uuid()`), else 400. Returns a `CaptureReceipt` (always 200). |
| `GET /api/captures/recovery` | 40-41 | `CaptureRecovery` report (read-only). |
| `GET /api/assets/:assetId/artifacts` | 42-48 | `pageInput` strict (unknown query keys -> 400 with `issues[]`); returns `QueryPage<ArtifactSummary>`. |
| `GET /api/artifacts/:artifactId` | 49-52 | `CaptureRecord` with full byte verification. |
| `GET /api/artifacts/:artifactId/members/:memberOrdinal/original` | 53-63 | Verified exact bytes streamed from disk. Headers: `Cache-Control: no-store`, `Content-Type: application/octet-stream`, `X-Content-Type-Options: nosniff`, `Content-Disposition: attachment; filename="original.bin"`, `Content-Length: byteCount`. |

Error envelopes (Nest exceptions; JSON body `{code, message, ...}`):
- 400 `INVALID_REQUEST` (`capture.service.ts:37-39`)
- 400 `INCOMPLETE_CAPTURE` (`capture.service.ts:43-45`)
- 503 `CONTENT_UNAVAILABLE` "Captured content is unavailable; inspect capture recovery." (`capture.service.ts:40-42`)
- 409 `CONFLICT` (different bytes/context for same operation, `capture.service.ts:261`; multiple orphan dirs claim one op, `:146`)
- 404 `NOT_FOUND` (artifact / asset / member / slot / request)

### 1.2 Inputs (`packages/contracts/src/capture.ts:18-53`)

Multipart/form-data, strictly ordered:
1. First part MUST be a non-file field named `metadata`, not truncated, a string, <= 256 KiB UTF-8 (`capture.service.ts:223-226`), valid JSON (`:227-229`), and valid `captureMetadata` (`:230-231`; message lists failing issue paths).
2. Then exactly `members.length` file parts named `member0`, `member1`, ... in order (`:243-253`). A missing part -> 400 `INCOMPLETE_CAPTURE` "Missing ordered file part memberN"; wrong type/name -> 400 `INVALID_REQUEST`.
3. No further parts (`:254`) -> otherwise 400 "Unexpected extra multipart part."

`captureMetadata` (strict object; unknown keys rejected):
- `operationId`, `projectId`, `assetId`: uuid. `requestId?`, `slotId?`: uuid.
- `kind`, `name`: label. `notes?`.
- `claims?: claimInput[]` (discriminated by `state`: known(value: any JSON)/unknown/absent; each has `field` and `source`) — `packages/contracts/src/production.ts:28-32`.
- `inputs?: exactInput[]` (`artifactId`, optional `clipId`+`playbackRevisionId` both or neither, optional `role`) — `production.ts:9-16`.
- `gaps?: lineageGapInput[]` (kind `upstream` with optional `inputArtifactId`, or `playback` with `inputArtifactId`+`clipId`; `description`, `sourceKind`) — `production.ts:40-43`.
- `members`: 1..128 `declaredMember {sourceName, byteCount, sha256, mediaType?}`.
- superRefine (`capture.ts:37-53`):
  - declared byteCount sum <= 128 MiB;
  - `kind === 'png-sequence'` requires >= 2 members;
  - any other kind requires exactly 1 member ("Multiple members require the png-sequence kind.");
  - claim `field`s must be unique;
  - member `sourceName`s must be distinct.

The `kind` string is free-form except: `png-sequence` (multi-member) and `irregular-atlas` (playback forbids grid clips). Tests use `png`, `gif`, `opaque`, `png-sequence`, `irregular-atlas`.

### 1.3 Step-by-step sequence (`capture.service.ts:204-287`)

1. Reject non-multipart (`:205`).
2. Create an `AbortController`. Hook `request.raw` `'aborted'` and `'close'` events: abort only if `!request.raw.complete` (`:206-209`).
3. Start the 120 s transfer deadline: aborts and destroys the socket with "Capture transfer timed out." (`:210-213`).
4. Open the busboy iterator with limits (`:218-222`).
5. Read and validate `metadata` (above). `operation = metadata.operationId`.
6. **In-process claim** (`:234-236`): if `this.active` (an in-memory `Set<string>`, `:50`) already has the op, return `{status:'in-progress', operationId, receiptUrl}` immediately (HTTP 202) without consuming the files. Otherwise add it and set `claimed = true`.
7. `existing = receiptWhileActive(operation)` (`:237`, defined `:288-307`):
   - If there is a `capture_receipts` row: full `getArtifact` verification. If content is unavailable -> `{status:'unavailable'}`, else `{status:'committed', ...}`.
   - Else scan `artwork/` for a published orphan whose `manifest.json` has this `operationId` (`orphan()` `:139-154`; two matches -> 409; unreadable dirs are ignored). If found, verify all members: on failure -> `unavailable`, else `{status:'orphan', artifactId, fingerprint:null}`.
   - Else `undefined`.
8. If `existing.status === 'unavailable'` -> 503 `CONTENT_UNAVAILABLE` (`:238`).
9. `artifactId = existing ? existing.artifactId : randomUUID()` (`:239`). Only when there is no existing record: `stage = content.prepare(artifactId, operation)` (`:240`). On replay **no bytes are written**: `writeMember(null, ...)` hashes and counts only.
10. For each declared member in order: take the next part, check name `member{i}`, and call `content.writeMember(stage|null, i, declared, stream, signal)`. Add the returned `byteCount` to the aggregate and reject above 128 MiB (`:243-253`).
11. Reject extra parts (`:254`). If aborted or `!request.raw.complete`, throw `IncompleteContent` (`:255`).
12. `descriptor = makeDescriptor(metadata, artifactId, members)` (`:256`).
13. **Replay branch** (`:257-267`): `preserved = readDescriptor(existing.artifactId)`. If `descriptor.fingerprint !== preserved.fingerprint`, or (committed and) `descriptor.fingerprint !== existing.fingerprint` -> 409 `CONFLICT` "The operation already identifies different bytes or context." Then `verifyDescriptor(preserved)` (failure -> 503). If committed, return the existing receipt. If orphan, `committed(preserved, actor)`: register the **preserved** descriptor in the DB now.
14. **New branch**: `content.finish(stage, descriptor)` writes `manifest.json` -> `content.publish(stage)` renames staging to artwork -> `stage = undefined` (the reservation was consumed) -> `committed(descriptor, actor)` (`:268-271`).
15. Error mapping in `catch` (`:272-279`), in order: `IncompleteContent` -> 400 `INCOMPLETE_CAPTURE` (keeps the message); `UnavailableContent` -> 503; `signal.aborted` -> 400 `INCOMPLETE_CAPTURE` "interrupted or timed out"; an error with `statusCode` 400/413 (busboy/fastify multipart) -> 400 `INVALID_REQUEST` "Malformed, truncated, or oversized multipart content."; anything else is rethrown (e.g. 404/409 from register).
16. `finally` (`:280-286`): clear the timer, detach listeners, `content.release(stage)` if a stage still exists (removes only the `.reserve-*` dir), and remove the op from `active` if claimed.

Important consequences for parity:
- If DB registration fails **after** publication (missing slot -> 404, lineage cycle -> 400, request mismatch -> 400/404, asset/project mismatch -> 400/404), the published directory stays on disk as a **published orphan**. The receipt endpoint then reports `orphan`. Replaying the identical operation re-attempts registration (and fails again if the cause persists). No DB rows remain because the mutation is one transaction.
- Failure **before** publication leaves the `staging/<artifactId>/` directory (with `operation.json` and any partial `NNNN.bin`). It is never auto-deleted ("Incomplete staging is intentionally retained", `content-store.ts:116,198`).
- Distinct operations with identical bytes produce distinct artifacts (no dedup). Test AE10.

### 1.4 Hashing and fingerprint (`content-store.ts:47-83`)

- Member hash: streaming SHA-256 over the received bytes (`content-store.ts:134,144`). It must equal the declared `sha256` (lowercase hex), and the byte count must equal the declared `byteCount` (`:154-157`).
- `makeDescriptor` (`:66-83`) fills defaults: `version: 1`, `notes ?? ''`, `requestId ?? null`, `slotId ?? null`, `claims/inputs/gaps ?? []`.
- **Fingerprint** = `sha256(JSON.stringify({version, operationId, projectId, assetId, kind, name, notes, requestId, slotId, claims, inputs, gaps, members: members.map(m => [ordinal, storedName, sourceName, byteCount, sha256, mediaType ?? null])}))` as hex (`:47-57`). It **excludes** `artifactId` and `fingerprint`. The key order is fixed by the object-literal order above, and `claims/inputs/gaps` are serialized as parsed (zod output; JS key order is insertion order of the parsed object = schema key order for strict objects... see the note below). Dart must reproduce byte-exact JSON for existing profiles only if migrating data. With no backwards compatibility it only needs to be deterministic and self-consistent. **Recommendation:** define a canonical JSON encoding in Dart.
  - Note: zod `z.strictObject` output key order follows the **schema's** shape order, not the input order. Claim `value` (z.json) keeps the input order.
- `sameMembers` (`:58-65`) compares ordinal, storedName, sourceName, byteCount, sha256, and mediaType (undefined is treated as null).

### 1.5 On-disk layout (content-addressed by artifact UUID, not by hash)

Profile root (`ProfileService.path`; default `%LOCALAPPDATA%/AssetWeave`):

```
<profile>/
  staging/
    <artifactId>/               # created by prepare(); retained forever if unpublished
      operation.json            # {"operationId": "<uuid>"}  (wx, 0600, fsync)
      0000.bin, 0001.bin ...    # member bytes (wx, 0600, fsync via handle.sync())
      manifest.json             # full CaptureDescriptor JSON (wx, 0600, fsync) — written by finish()
  artwork/
    .reserve-<artifactId>/      # transient exclusive reservation dir (mkdir; removed on publish/release)
    <artifactId>/               # renamed from staging/<artifactId> by publish(); immutable thereafter
      operation.json
      manifest.json
      0000.bin ...
```

Note: "content-addressed" here means **addressed by artifact UUID with a SHA-256 manifest**. It does NOT deduplicate by hash. `artifacts.content_directory` = artifactId (`capture.service.ts:178`).

### 1.6 ContentStore operations (`content-store.ts`)

Helpers:
- `directory(path)` (`:21-24`): `lstat`; must be a real directory and not a symlink or junction, else `UnavailableContent`.
- `occupied(path)` (`:25-31`): lstat exists? ENOENT -> false; other errors propagate.
- `regularFile(path, max?)` (`:32-37`): lstat; must be a regular file, not a symlink, with **`nlink === 1`** (rejects hard links), and size <= max.
- `writeNew(path, s)` (`:38-46`): `open(path,'wx',0o600)`, write UTF-8, `fsync`, close.

`roots()` (`:89-96`): **every** operation first calls `profile.verifyAsync()`, a full Windows profile ACL/ownership/reparse-point check (`runtime/profile.service.ts:150`), then checks that `staging/` and `artwork/` are real directories. That is why the tests add a junction or an icacls grant and expect `unavailable`.

`prepare(artifactId, operationId)` (`:105-123`):
1. Both must be uuids.
2. `artwork/<artifactId>` must not exist (else `UnavailableContent`).
3. `mkdir artwork/.reserve-<artifactId>` (fails if it exists, giving exclusivity).
4. `mkdir staging/<artifactId>`; `writeNew(operation.json)`.
5. On failure in 4, rmdir the reservation and rethrow.

`writeMember(stage|null, ordinal, declared, stream, signal)` (`:124-163`):
- ordinal must be an integer in 0..127. If staged, `stage.directory` must equal `staging/<artifactId>` and be a real directory.
- storedName `NNNN.bin`. Open with `wx` 0600 (an existing file gives EEXIST, which propagates as a raw error; see the test).
- For each chunk: if aborted -> `IncompleteContent`. Accumulate; if total > 32 MiB or > declared -> `IncompleteContent` "Member exceeds its declared byte count or transfer limit." Hash and write fully (loop on short writes; 0 bytes written -> Incomplete).
- At the end: aborted, or stream `.truncated` (busboy sets this when fileSize is hit), or count != declared, or hash != declared -> `IncompleteContent` "Member bytes are truncated, missing, or differ from their declared hash."
- `handle.sync()` (fsync) and close. Returns `{ordinal, storedName, ...declared}`.

`finish(stage, descriptor)` (`:164-170`): the stage dir must be real; the stage artifactId and operationId must match the descriptor; the recomputed fingerprint must match. Then `writeNew(manifest.json, JSON.stringify(descriptor))`.

`publish(stage)` (`:171-197`):
1. Stage paths must be exactly `staging/<id>` and `artwork/.reserve-<id>`.
2. Both must be real directories; `artwork/<id>` must not exist.
3. Re-read `manifest.json` (regular file, <= 384 KiB), parse it, validate with the `captureDescriptor` schema, match the ids, and recompute the fingerprint.
4. For each member: ordinal == index, storedName == `%04d.bin`, `regularFile(..., byteCount)` and size == byteCount (also rejects hard links: test "linked").
5. `renameSync(staging/<id>, artwork/<id>)` (atomic same-volume rename), then `rmdirSync(reservation)`.
   - Note: no directory fsync after the rename. Docs state "no tested hardware power-loss durability guarantee" (`docs/local-workflow.md:37`).

`release(stage)` (`:199-207`): best-effort removal of `artwork/.reserve-<id>` only if the path matches and is a real directory. It swallows all errors. It never touches staging.

`readDescriptor(artifactId)` (`:208-222`): `artwork/<id>` must be a real dir; `manifest.json` is a regular file <= 384 KiB with valid JSON matching the schema; `artifactId` matches the dir name; the fingerprint recomputes; every member has ordinal == index and storedName `%04d.bin`.

`verifyMember(artifactId, member)` (`:224-247`): storedName check; `regularFile(path, 32 MiB)`; open; `fstat` must be a file with nlink 1 and size == byteCount; read in 64 KiB chunks, abort if over byteCount; total == byteCount and sha256 matches. Returns the path.

`verifyDescriptor(descriptor)` (`:248-251`): verifyMember for every member, in order.

`memberPath(artifactId, member)` (`:252-258`): cheap check (no hash): published dir real, storedName ok, regularFile size == byteCount. Used by `resolveMember` after a full `getArtifact`, and by media `readBytes` (which hashes itself).

`inspectForReconciliation()` (`:261-354`): `verifyAsync()` at **entry and exit** (in `finally`) around a single read-only walk (docs `:33`):
- `staging/`: every entry name -> `{directory: name, operationId}`. operationId is read only if the name is a uuid and `operation.json` is a regular file <= 2048 bytes and strict `{operationId: uuid}`; otherwise null.
- `artwork/`: every entry -> `{name, descriptor?}`. The descriptor is set only when the name is a uuid, the dir is real, the manifest is valid, and **every member hash verifies** (re-checking `directory(artwork)`/`directory(root)` before each member).

`listDirectories(kind)` (`:357-360`): readdir names only (used by `orphan()`).

Exceptions: `UnavailableContent` ("Captured content is missing, substituted, or differs from its preserved manifest.") and `IncompleteContent(message)` (`:11-16`).

### 1.7 What is recorded in the DB and in what order (`capture.service.ts:167-201`)

`committed()` runs `database.mutate({actor, targetType:'capture', targetId: artifactId}, ...)`. `mutate` (`database/database.service.ts:163-205`) does: `BEGIN IMMEDIATE` -> optional revision checks -> bump `mutation_clock.watermark` (this becomes the `eventId`) -> `INSERT audit_events(...before/after 'null')` -> change fn -> `UPDATE audit_events SET before_json/after_json` -> run transactional projections (search/FTS index) -> `COMMIT`. On error, ROLLBACK.

Inside `register` (`capture.service.ts:167-192`), in order:
1. `SELECT project_id FROM assets WHERE id = assetId`: missing -> 404 "Asset was not found."; project mismatch -> 400.
2. If `requestId`: `requests.requireAssociation` -> 404 if the request is missing, 400 if it belongs to another project/asset (`requests/requests.service.ts:31-38`).
3. `INSERT artifacts (id, project_id, asset_id, request_id, operation_id, kind, name, notes, content_directory=artifactId, captured_at=context.at, recorded_by=actor)`.
4. `INSERT content_members` per member `(artifact_id, ordinal, stored_name, source_name, byte_count, sha256, media_type|null)`.
5. `provenance.addClaimsInTransaction(context, artifactId, claims)`.
6. `lineage.addInputsInTransaction(...)`: for each input, `requireExactInput` (artifact exists -> else 404; clip/revision consistency -> 400), then `assertAcyclic` (self input -> 400 "An artifact cannot be its own input."; a reachable cycle -> 409) (`lineage/lineage.service.ts:154-166,222-230`).
7. `lineage.addGapsInTransaction(...)`.
8. If `slotId`: `catalog.placeCandidateInTransaction(context, randomUUID(), slotId, {artifactId})`. Slot missing -> 404; duplicate candidate -> conflict; the candidate starts `reviewState:'unreviewed'`, revision 1 (`catalog/catalog.service.ts:148-162`). It does **not** select.
9. `INSERT capture_receipts(operation_id, artifact_id, fingerprint, recorded_at)` **last**.
- Audit `after` = `{artifactId, operationId, fingerprint}`; `before` = null.
- Returns `{status:'committed', operationId, artifactId, fingerprint, receiptUrl:'/api/captures/operations/<op>'}`.

DB constraints (`001-domain.sql:127-164`): `artifacts.operation_id UNIQUE`, `content_directory UNIQUE`; `content_members PK(artifact_id, ordinal)`, `UNIQUE(artifact_id, stored_name)`, `sha256` CHECK lowercase hex 64; `capture_receipts.operation_id PK`, `artifact_id UNIQUE`, FK `(operation_id, artifact_id) -> artifacts(operation_id, id)`. Triggers make `artifacts` and `content_members` immutable: UPDATE/DELETE raise (`001-domain.sql:381-384`).

### 1.8 Reads

`getArtifact(id, verification='all'|'metadata')` (`capture.service.ts:86-108`):
- Row = `artifacts JOIN capture_receipts` (an artifact without a receipt is NOT FOUND) (`:70-76`).
- Members from `content_members ORDER BY ordinal`; a null media_type is omitted from the object (`:77-85`).
- `content='available'` unless any of these throws: `readDescriptor`; descriptor fields (fingerprint, operationId, projectId, assetId, requestId, kind, name, notes, members via `sameMembers`) differ from the DB; or (when `'all'`) `verifyDescriptor` (full hashing). Any throw -> `'unavailable'` (errors are swallowed, so profile-verify failures also yield unavailable).
- `candidateId` = the candidate in `descriptor.slotId` with `clip_id IS NULL` for this artifact (only if the descriptor was readable).

`listArtifacts(assetId, page)` (`:109-130`): the asset must exist (404). Ordered by `captured_at DESC, id ASC`; cursor key `[capturedAt, id]`. Each row has members, `content:'not-checked'` (no disk access), `candidateCount` (whole-artifact candidates), `candidateId` only when count == 1 (the first by `slot_id, id`), and `detailUrl:'/api/artifacts/<id>'`. Pagination uses the shared `paginate` with a signed cursor bound to the watermark (a stale cursor -> 409; covered elsewhere).

`resolveMember(artifactId, ordinal)` (`:131-138`): full `getArtifact`; unavailable -> 503; `members[ordinal]` must exist with matching ordinal, else 404; `memberPath` failure -> 503.

### 1.9 Receipt states (`CaptureReceipt`, `capture.ts:80-87,112-117`)

`receipt(operationId)` (`capture.service.ts:155-166`):
1. Read the `capture_receipts` row **first** (a durable commit is authoritative even while the request is still unwinding).
2. No row and op in `active` -> `in-progress`.
3. Else `receiptWhileActive(op, row ?? null)`:
   - row exists + full verify ok -> `committed {operationId, artifactId, fingerprint, receiptUrl}`
   - row exists + verify fails -> `unavailable {operationId, artifactId, receiptUrl}`
   - no row, a verified orphan dir claims the op -> `orphan {operationId, artifactId, receiptUrl}`
   - no row, an orphan claims the op but member verify fails -> `unavailable`
   - two dirs claim the op -> 409 CONFLICT
   - nothing -> `absent {operationId, receiptUrl}`

The receipt URL is always `/api/captures/operations/<operationId>`.

### 1.10 Crash/interrupt recovery (`reconcile.ts`)

`reconcileCapture(db, content)` (`reconcile.ts:13-57`). Read-only; never registers, deletes, or repairs:
1. `registered` = all `artifacts JOIN capture_receipts` (id, op, fingerprint, project, asset, request, kind, name, notes) (`:14-18`).
2. `inspection = content.inspectForReconciliation()`. If the profile check fails it **throws** (e.g. "reparse point inside private profile", "Private profile grants another principal access"), and `/api/captures/recovery` errors out.
3. `incompleteStaging` = every entry in `staging/` (`{directory, operationId|null}`).
4. For each `artwork/` entry:
   - name starts `.reserve-` -> push to **incompleteStaging** `{directory: name, operationId: null}` (`:25-28`).
   - name not a uuid -> **publishedOrphans** `{artifactId: name, operationId: null}` (`:29-32`).
   - registered: mark present; if no valid descriptor or any field/members mismatch DB -> **unavailableContent** `{artifactId, operationId}` (`:33-48`).
   - unregistered uuid -> **publishedOrphans** `{artifactId, operationId: descriptor?.operationId ?? null}` (`:49-51`). An orphan with corrupt bytes appears with `operationId: null`.
5. Every registered artifact without a directory -> **unavailableContent** (`:53-55`).

Recovery states summary:

| State | Meaning | Detected by | Remedy |
|---|---|---|---|
| incomplete staging | `staging/<x>` exists (crash/abort before publish, or failed publish) | reconcile | manual inspection; never auto-registered |
| leftover reservation | `artwork/.reserve-<id>` (crash between prepare and publish/release) | reconcile (listed under incompleteStaging) | manual |
| published orphan | `artwork/<uuid>` with no receipt row (crash between publish and commit, or failed final association) | reconcile + receipt `orphan` | client replays the same operation with the same bytes -> commits the preserved descriptor |
| foreign entry | non-uuid name in `artwork/` | reconcile (orphan, op null) | manual |
| unavailable content | registered artifact whose dir is missing, or whose manifest/bytes changed | reconcile + receipt/getArtifact `unavailable` | none (not repaired); downloads 503 |

Startup (`onModuleInit`, `capture.service.ts:60-67`) runs reconcile and `console.warn`s the counts if any are non-zero ("nothing was changed automatically"). An exception here would fail startup.

Browser client side (docs `:55`): it saves the exact metadata and operationId to `sessionStorage` before upload; "Check receipt" sends no files; replay is allowed only for `orphan`/`absent` with reselected files whose names, sizes, and hashes match. (This is web-client parity; not in these server files.)

---

## 2. Concurrency guarantees

| Race | Mechanism | Cite |
|---|---|---|
| Two concurrent uploads of the same operationId | In-memory `active: Set<string>`; the second request gets 202 `in-progress` right after parsing metadata | `capture.service.ts:50,234-236`; test `capture-concurrency.test.ts:15` |
| Receipt poll during upload | `receipt()` returns `in-progress` when no durable row exists and the op is active | `:160-161` |
| Receipt poll after commit but before the request finishes unwinding (release stalled) | DB row checked **before** the active set, so it reports `committed` | `:158-161`; test `capture-concurrency.test.ts:92-100`, `capture-recovery.test.ts:82-88` |
| Two writers creating the same artifact dir | `mkdir .reserve-<id>` exclusive + `occupied(final)` checks in prepare and publish; rename never replaces an existing target | `content-store.ts:110-112,179`; test "publication collision" |
| Pre-existing member file | `open(...,'wx')` -> EEXIST | `:133`; test |
| Hard-link / symlink / junction substitution | `lstat` + `nlink===1` + `fstat` re-check after open; `profile.verifyAsync()` on every root access | `:21-37,89-96,231-232` |
| Bytes changed between verification and serving (media) | media reads the bytes into memory, re-hashes, and serves that buffer (not the path) | `media.service.ts:109-120,196` |
| DB write concurrency | single process (profile lock) + `BEGIN IMMEDIATE`; `operation_id` UNIQUE/PK constraints as the backstop | `database.service.ts:170`; `001-domain.sql:132,159` |
| Reconciliation vs concurrent reads | reconcile does not cache or exempt; a direct `readDescriptor` mid-reconcile still runs its own full profile verify | test `capture-recovery.test.ts:99` |
| Client disconnect mid-stream | `'aborted'`/`'close'` -> AbortController; writeMember checks the signal per chunk; final `!request.raw.complete` check; op claim released in `finally`; staging retained, reservation removed | `capture.service.ts:206-209,255,280-286`; test `capture-recovery.test.ts:258` |
| Slow uploads | 120 s timer destroys the socket | `:210-213` |
| Native decode concurrency | semaphore: 2 active, 16 queued, 8 s deadline; a timed-out caller's slot is released only when the native work actually settles | `media.service.ts:51-80` |

Note: `active` is per-process memory. The Dart port must keep one service per profile (the existing profile lock) or move the claim to durable state.

---

## 3. Media inspection

### 3.1 Supported formats and detection (`media.service.ts:16-22`)

`inferFormat(bytes, member)`, first match wins:
1. PNG magic `89 50 4E 47 0D 0A 1A 0A` -> `png`
2. ASCII `GIF` in the first 3 bytes -> `gif`
3. `mediaType === 'image/png'` or sourceName ends `.png` (case-insensitive) -> `png`
4. `mediaType === 'image/gif'` or sourceName ends `.gif` -> `gif`
5. else `opaque` -> `preview:'unavailable', reason:'unsupported'` (no decode attempted)

So a mislabelled non-image `.png` is still attempted as PNG. It then fails the sharp format check or decode -> `decode-limit` or `invalid-image`. Only PNG and GIF are ever previewable. APNG is treated as PNG; if sharp reports >1 page, the result is DecodeLimit (`:96`). JPEG/WebP etc. without png/gif hints are `opaque`.

### 3.2 GIF grammar parser (`gif-controls.ts`), pure Dart port needed

`gifControls(bytes) -> {width, height, frames: [{delayCentiseconds: int|null, disposal: int|null}]}`. It throws `InvalidGif` on:
- length < 14 or > 32 MiB, or a header other than `GIF89a`/`GIF87a` (`:8-11`)
- logical screen w or h == 0, > 8192, or w*h > 4,194,304 (`:24-25`)
- any truncated read (`:13-15`)
- GCE (`0x21 0xF9`): block size must be 4; flags; delay (LE u16); skip the transparent index; terminator must be 0. pending = `{delay, disposal: (flags>>2)&7}` (`:39-45`)
- Plain Text (`0x01`) / Application (`0xFF`) ext: skip the fixed header + sub-blocks; Plain Text **consumes** the pending GCE (`:46-49`). Other extensions: skip sub-blocks (`:50`).
- Image descriptor (`0x2C`): left, top, w, h (LE u16); w,h != 0 and `left+w <= W`, `top+h <= H`, else "Invalid GIF frame rectangle." Skip the local color table if flag 0x80; read the LZW min code size byte; skip sub-blocks. Push the pending GCE or `{null, null}` (`:51-60`).
- After each frame: frames > 64 or frames*W*H > 16,777,216 -> throw (`:61-63`)
- Trailer `0x3B` must be the last byte and frames >= 1 (`:33-36`); an unknown block byte -> throw (`:65`); end without a trailer -> throw (`:67`)
- The global color table is skipped if packed & 0x80: `3 * 2^((packed&7)+1)` bytes (`:28`)
- **Does not** decode LZW. Pixel validity is delegated to sharp (full decode).

### 3.3 Decode validation (`media.service.ts:82-107`)

Run inside `bounded()`:
1. If GIF: `controls = gifControls(bytes)` (InvalidGif is NOT a DecodeLimit, so it maps to `invalid-image`; excess-frames.gif therefore reports `invalid-image`).
2. `sharp(bytes, {animated:true, pages:-1, limitInputPixels: 4194304, failOn:'error', unlimited:false}).timeout({seconds:7})`.
3. `metadata()`: `count = pages ?? 1`, `width`, `frameHeight = pageHeight ?? height`.
4. DecodeLimit unless all of these hold (`:91-98`): `metadata.format === format`; safe positive ints; width <= 8192; frameHeight <= 8192; count <= 64; width*frameHeight <= 4,194,304; `width*frameHeight*count <= remainingPixels` (capture-aggregate budget); PNG count == 1; GIF count == controls.frames.length and width/height == the GIF logical screen.
   - Note: a `metadata.format` mismatch is classified as **decode-limit**, not invalid-image.
5. Full decode: `image.clone().raw().toBuffer({resolveWithObject:true})`. `info.width === width`, `info.height === frameHeight*count`, and (count != 1) `info.pages === count`, else InvalidImage (`:100-103`).
6. Returns `{width, height: frameHeight, frameCount: count, encodedTiming: gif ? timing(controls) : null, gifControls: controls?.frames ?? null}`.

**No preview image is generated.** Sharp is used **only to validate** (metadata + full raw decode into a discarded buffer). The preview endpoint serves the **exact original bytes** with a fixed MIME (`image/png` or `image/gif`). No resize, no re-encode, no thumbnail rendering. GIF disposal is preserved by serving the original (`packages/contracts/src/media.ts:155`; docs `:59`).

### 3.4 Encoded timing (`media.service.ts:23-35`)

- If any frame has `delayCentiseconds` null or 0 -> `{status:'unknown', source:'gif-control-blocks', reason:'missing-or-zero-delay', controls}`.
- Else `durationsMs = delay*10`, cumulative sums, `cycleMs = total`, `framesPerSecond = all equal ? 1000/d0 : null` (a float such as 1000/30 is possible).
- There is no browser-style clamping (e.g. 0/1 cs -> 100 ms). The **encoded** value is reported.

### 3.5 Member result and reasons (`media.service.ts:122-153`; type `MediaMember` `media.ts:145-159`)

`member(artifactId, member, remainingPixels, verifiedBytes?)`:
- `originalUrl = /api/artifacts/<id>/members/<ord>/original`; `previewUrl = /api/artifacts/<id>/media/members/<ord>` when available.
- Cache hit by `sha256` (`:128-136`): if `w*h*frames > remainingPixels` -> `decode-limit`, else available. **No bytes are read** on a hit when `verifiedBytes` is absent (describe relies on its earlier full `getArtifact` verification).
- Else read bytes (`readBytes`: memberPath + fstat(nlink 1, size) + full read + sha256 recheck; mismatch -> InvalidImage), then inferFormat; opaque -> `unsupported`.
- inspect ok -> cache (evict the oldest at 256) -> `available`.
- inspect throws DecodeLimit -> `decode-limit`; any other throw -> `invalid-image`.
- Outer throw (byte read/verify failed) -> `missing-or-corrupt`, with format from mediaType only (`image/png` -> png, `image/gif` -> gif, else opaque).

Reasons: `unsupported` | `missing-or-corrupt` | `invalid-image` | `decode-limit` | null.

### 3.6 `describe(artifactId)` -> `MediaDescription` (`media.service.ts:155-177`)

- `getArtifact(id)` with full verification (404 if missing).
- If `content==='available'`: iterate members in order with `remainingPixels = 16,777,216`. Subtract `w*h*frames` only for available members (so the budget is cumulative across the ordered capture).
- If unavailable: all members are `preview:'unavailable', reason:'missing-or-corrupt'`, with format from mediaType.
- `playback`:
  - `'unavailable'` if any clip exists for the artifact AND (content unavailable OR any member not previewable)
  - else `'encoded'` if member[0] is an available GIF with known timing
  - else `'configured'` if a clip exists
  - else `'unconfigured'` (a GIF with unknown timing is `unconfigured`; a still PNG sheet without a clip is `unconfigured`)

### 3.7 `thumbnail(artifactId)` (`media.service.ts:180-193`)

- `getArtifact(id, 'metadata')`: descriptor/DB consistency only, **no** full hashing. If not available -> `{previewUrl: null}`.
- Walk the members in order. For each, `readBytes` (verifies that member's hash), then `member(..., full 16.7M budget, bytes)`. Return the first available previewUrl. Errors are swallowed. None -> null.
- Per-member budget, not aggregate. It does not certify the other members.

### 3.8 `preview(artifactId, ordinal, revisionId?)` (`media.service.ts:196-230`)

- With revisionId (pinned route): the revision row must exist with the same artifact, else 404. Grid: `ordinal === geometry.memberOrdinal`. Sequence: `frames.includes(ordinal)`. Otherwise 404 "Member does not belong to this playback revision."
- `getArtifact(id, 'metadata')`; not available -> 503 `SERVICE_UNAVAILABLE` "Captured media is unavailable." (note: a different code from capture's `CONTENT_UNAVAILABLE`).
- `members[ordinal]` missing -> 400 `INVALID_REQUEST` "Invalid media member ordinal."
- Not pinned: recompute the budget by reading, verifying, and inspecting **every predecessor** (cache use is allowed, but the bytes are re-read). Failed predecessors contribute 0 pixels.
- Pinned: full budget, and only the requested member.
- Read and verify the requested bytes, then inspect. Not available -> 503. Otherwise return `{bytes, mime}`.
- Controller headers (`media.controller.ts:42-52`): `Cache-Control: no-store`, `Content-Type: image/png|image/gif`, `X-Content-Type-Options: nosniff`, `Content-Security-Policy: sandbox; default-src 'none'`, `Cross-Origin-Resource-Policy: same-origin`, `Content-Disposition: inline`, `Content-Length`.

### 3.9 Bounded inspection queue (`media.service.ts:51-80`)

- `deadline = now + 8000`. If active >= 2: if pending >= 16, throw DecodeLimit "queue is full". Otherwise enqueue a grant with an 8 s timer (on expiry, remove it from the queue and throw DecodeLimit).
- When a grant fires, the slot is **transferred** from the releasing task (active is not incremented). Else `active++`.
- If the deadline has already passed after acquiring: release and throw DecodeLimit.
- The work is raced against the remaining-time timer. The slot is released when the **work settles**, not when the caller times out (so a hung native decode keeps holding its slot).
- `release()`: hand the slot to the next waiter, else `active--`.
- Timeouts surface as `decode-limit`.

---

## 4. Playback / clips

### 4.1 Schema (`packages/contracts/src/playback.ts`)

```
geometry = grid {kind:'grid', memberOrdinal:0..127, cellWidth:1..8192, cellHeight:1..8192,
                 columns:1..64, rows:1..64, offsetX?, offsetY?, gapX?, gapY?: 0..8192}
         | sequence {kind:'sequence', width:1..8192, height:1..8192}
playbackDescription = { geometry, frames: int 0..127 [1..64], durationsMs: int 1..60000 [1..64],
                        source: {kind: 1..200 trimmed, detail?: <=16384 trimmed} }
  refine: frames.length == durationsMs.length ("Each ordered frame needs one positive duration.")
  refine: sum(durationsMs) <= 3,600,000 ("A clip cycle must not exceed one hour.")
createClipInput = description + name (1..200 trimmed)
correctPlaybackInput = description + expectedRevision (int >= 1)
```

All objects are strict. Zero durations are rejected (positive). This is what "zero is unknown" means: no invented FPS.

Frame semantics: grid frames = **row-major cell indices**; sequence frames = **captured member ordinals**. Repeats are allowed (e.g. `[0,1,0]`); arbitrary order is allowed (`[3,2,1,0]`, `[2,0,1]`).

### 4.2 Validation before the transaction (`playback.service.ts:94-119`)

1. Re-parse the schema (400 "Invalid playback description.").
2. `media.describe(artifactId)` (full verification and decode). content != available -> 503 `SERVICE_UNAVAILABLE` "Captured content is unavailable."
3. Grid:
   - `media.kind === 'irregular-atlas'` -> 400 "Irregular atlases are still images, not regular-grid playback."
   - members.length != 1 or memberOrdinal != 0 -> 400 "A regular grid needs one PNG member."
   - member format != png or not previewable -> 400 "A regular grid needs a fully decoded PNG." (GIF -> 400)
   - columns*rows > 64, or `offX + cols*cellW + (cols-1)*gapX > width`, or `offY + rows*cellH + (rows-1)*gapY > height`, or any frame >= cols*rows -> 400 "Cells or ordered frame indices exceed the PNG grid."
4. Sequence: members.length >= 2; every member at index i has ordinal i, is a PNG, is previewable, and has width == geometry.width and height == geometry.height; every frame < members.length. Else 400 "A sequence needs equally sized, fully decoded PNG members and valid ordered frame indices." (A grid on a sequence capture -> 400 via the members.length != 1 rule.)

Note: the grid validation has no `kind === 'png'` requirement; any single-member PNG capture of any kind except `irregular-atlas` qualifies. A sequence clip has no kind check either (just >= 2 PNG members).

### 4.3 Create (`playback.service.ts:121-137`)

`POST /api/artifacts/:artifactId/clips` (actor must be browser/bridge, `media.controller.ts:22-28`):
- validate, then `mutate({targetType:'clip', targetId: clipId})`: `requireArtifact` (404); `normalizeSlotName(name)` = NFKC, trim, collapse whitespace to a single space, lowercase (`packages/contracts/src/catalog.ts:9-11`). A duplicate `(artifact_id, normalized_name)` -> 409 "A clip with this name already exists." (e.g. `'  WALK  '` vs `'Walk'`).
- `INSERT clips(id, artifact_id, name, normalized_name, current_revision_id, revision=1, created_at)`, then `insertRevision(revision 1)`.
- Response 201 `ClipRecord`.

### 4.4 Correct (`playback.service.ts:139-155`)

`PATCH /api/clips/:clipId` with the full description + `expectedRevision`:
- read the clip (404); validate against its artifact.
- `mutate` with `expected: [{expectedRevision, readCurrent: clipRow}]`. A mismatch -> `RevisionConflict` -> 409 `{code:'CONFLICT', message, expectedRevision, current}` (`media.controller.ts:78-86`). Nothing changes.
- Insert revision n+1, then `UPDATE clips SET current_revision_id, revision`. Returns 200 `ClipRecord`. The audit before/after are full ClipRecords.
- Correction does not touch candidates/decisions (a candidate referencing the clip stays `unreviewed` and keeps its clipId). Actual-input edges keep their pinned `playbackRevisionId`.

### 4.5 Storage

`playback_revisions(id, clip_id, artifact_id, revision, geometry_json, frames_json, timing_json, source_kind, source_detail, audit_event_id)` (`playback.service.ts:157-167`). The JSON columns hold `JSON.stringify(geometry|frames|durationsMs)`. The table is immutable via triggers (`002-domain-integrity.sql:119-120`). `clips` FK `(id, artifact_id, current_revision_id) -> playback_revisions(clip_id, artifact_id, id)` DEFERRABLE INITIALLY DEFERRED (`001-domain.sql:179-180`). `UNIQUE(clip_id, revision)`.

### 4.6 Read model (`revisionFromRow`, `playback.service.ts:25-39`)

`PlaybackRevision = {id, clipId, artifactId, revision, description{geometry, frames, durationsMs, source{kind, detail?}}, cumulativeMs, cycleMs, framesPerSecond (all-equal ? 1000/d0 : null), actor, at (from audit_events), memberPreviewUrls}`.

`memberPreviewUrls`: grid -> `[memberOrdinal]`; sequence -> `unique(frames)` in **first-occurrence order** (e.g. frames `[2,0,1]` -> ordinals `[2,0,1]`). URL `/api/playback-revisions/<revId>/members/<ord>/preview`.

`ClipRecord = {id, artifactId, name, revision, currentRevisionId, createdAt, current: PlaybackRevision}`.

Routes (`media.controller.ts`):
- `GET /api/artifacts/:id/clips`: requires the artifact (404); paged, ordered `name, id` (raw name, not normalized); cursor `[name, id]`.
- `GET /api/clips/:clipId`: 404 if missing.
- `GET /api/clips/:clipId/history`: ordered `revision, id`; cursor `[String(revision)]`.
- `GET /api/playback-revisions/:revisionId`: 404 if missing.
- `GET /api/playback-revisions/:revisionId/members/:ordinal/preview`: pinned preview (see 3.8).

Pinned semantics: a revision URL never silently follows a correction. Old revisions stay readable after correction and after content loss. The preview then returns 503 if the bytes are gone, but history JSON is still served.

### 4.7 Client-side playback math (`apps/web/src/lib/playback.ts`), to port to Flutter

- `hasValidTimeline(rev)` (`:4-16`): frames non-empty; lengths match; cumulativeMs[i] == running sum; cycleMs a positive safe int == sum.
- `playbackPosition(cumulativeMs, cycleMs, elapsedMs)` (`:26-39`): `t = max(0, elapsed) % cycle`; binary-search the first boundary > t; returns `{index, elapsedInCycleMs, untilNextFrameMs}`. Frame N starts at cumulative[N-1]. Driven by an elapsed clock, not a tick count.
- `frameSource(desc, index)` (`:44-58`): sequence -> `{memberOrdinal: frame, 0, 0, w, h}`; grid -> `x = offX + (f % cols)*(cellW+gapX)`, `y = offY + floor(f / cols)*(cellH+gapY)`.
- `parseOrderedIntegers(text, min)` (`:61-66`): `^\d+(?:[\s,]+\d+)*$`, safe ints >= min, else null. No defaults.

---

## 5. Parity test checklist (every test case)

Note: almost every server test is `{ skip: process.platform !== 'win32' }` (Windows-only: ACLs, junctions, icacls, LOCALAPPDATA). The test stores live under `%LOCALAPPDATA%/AssetWeave-Catalog-Test-*` (`helpers/store-fixture.ts:28-31`).

### 5.1 `apps/server/test/capture.test.ts`

| # | Line | Test name | Asserts |
|---|---|---|---|
| C1 | 55 | AE1/AE2/AE10: private bytes survive original deletion and restart; equal bytes in new operations remain distinct | 201 committed. After deleting the source file, the original download returns 200 with octet-stream, `attachment; filename="original.bin"`, and a matching hash. Detail shows content available, candidateId null, requestId null, members `[0,len,sha]`. Identical replay -> committed with the same artifactId. Changed name -> 409. Changed bytes (same op) -> 409. New op with the same bytes -> 201 with a different artifactId. After restart the receipt is committed and the bytes are intact. After overwriting `0000.bin`: the list says `not-checked`, the detail says `unavailable`, the receipt says `unavailable`, download -> 503 `CONTENT_UNAVAILABLE`, and the recovery `unavailableContent` includes it. |
| C2 | 130 | content verification refuses runtime reparse substitution and insecure ACL after startup | A junction added inside `artwork/` -> detail `unavailable` and download 503; removing it -> available. icacls grant to Users on `artwork` -> unavailable/503; removing it -> available. |
| C3 | 171 | artifact metadata pages advance by captured time and ID and reject invalid queries | 3 artifacts paged with limit=1 cover the set; the last `nextCursor` is null; `limit=51` -> 400; an unknown query key -> 400. |
| C4 | 197 | project name ties paginate without duplicates and mutations invalidate continuations | (catalog) ties broken by id; a mutation makes the old cursor throw /catalog changed/. |
| C5 | 210 | AE18: complete ordered sequence, sourced facts, three actual inputs, request and slot placement commit together | A 3-frame png-sequence with requestId, slotId, 3 claims (known/unknown/absent), 3 inputs with roles, and 1 upstream gap -> 201. Per-ordinal originals match. Members ordered with sourceNames. candidateId is set. The list row has requestId, `not-checked`, the same candidateId, and candidateCount 1. After reopen: the request lists the captured artifact and its outcome stays `unknown`; claims, inputs, and gaps are recorded; the slot has 1 candidate; selection is still null. |
| C6 | 266 | AE18: absent, duplicate and unexpected parts, changed bytes, path metadata and failed final association never register | Missing member part -> 400 `INCOMPLETE_CAPTURE` with receipt `absent`. Duplicate `member0` names -> 400. Extra part -> 400. Same-size altered bytes -> 400. Oversized (body memberBytes+1 while declaring memberBytes) -> 400 with receipt `absent`. Declared aggregate 5×32 MiB -> 400. sourceName `..\catalog.sqlite` -> 400. Missing slotId -> 404, with receipt `orphan` and the recovery publishedOrphans containing the op. After all of these, only the fixture artifact exists and no `prompt` claim was stored. |

### 5.2 `apps/server/test/capture-concurrency.test.ts`

| # | Line | Test name | Asserts |
|---|---|---|---|
| K1 | 15 | active uploads refuse duplicates and committed receipts remain visible without post-publication cleanup; authorization precedes parsing | An unauthenticated POST with headers only -> 401 (auth before body parsing). A streaming upload paused after its file header -> receipt `in-progress`. A duplicate POST -> **202** `{status:'in-progress', receiptUrl:'/api/captures/operations/<op>'}`. With `ContentStore.release` stalled, the receipt reports `committed` while unwinding. The final response is committed and the receiptUrl resolves to committed. |

### 5.3 `apps/server/test/capture-recovery.test.ts`

| # | Line | Test name | Asserts |
|---|---|---|---|
| R1 | 33 | crash boundaries report incomplete staging and exact published orphan; explicit replay commits only matching bytes/context | Partial writeMember (5 bytes) -> IncompleteContent, so incomplete staging carries its op. Fully published but unregistered -> publishedOrphans with its op, and receipt `orphan`. Replay with a changed claim -> 409. Exact replay -> 201 committed with **the orphan's artifactId**, and the original bytes match. After restart: `receipt()` returns committed even with the op forced into `active`. Reconcile still lists the staging but not the orphan; exactly 1 artifact row. After overwriting the bytes, the receipt (op still active) -> `unavailable`. |
| R2 | 99 | reconciliation verifies the whole profile at both operation boundaries without exempting concurrent reads | 2 published orphans -> reconcile `{incompleteStaging:[], unavailableContent:[], publishedOrphans: both ops}`. A junction anywhere in the profile -> reconcile rejects /reparse point inside private profile/. An ACL grant injected after the first verify -> rejects /Private profile grants another principal access/ (proves the **exit** check). With reconcile paused after the entry verify, a concurrent `readDescriptor` with a junction present still rejects. After resuming, reconcile completes. |
| R3 | 185 | replay revalidates references and cycles and leaves no success receipt after a failed final association | An orphan whose descriptor has a self input. Replay with a different input -> 409 (fingerprint mismatch). Exact replay -> 400 (self-input check at registration). The receipt stays `orphan`; 0 artifact rows. |
| R4 | 218 | disk write errors, truncated streams, declaration limits and publication collision preserve evidence without overwrites | A stream with `.truncated=true` -> IncompleteContent. A pre-existing `0000.bin` -> rejects /EEXIST/. A stream longer than declared -> IncompleteContent. An existing target dir with a sentinel -> publish throws UnavailableContent and the sentinel is untouched. A hard-linked member -> publish throws UnavailableContent. 0 receipts. |
| R5 | 258 | aborted HTTP multipart stream cannot commit or claim complete content | A raw request sends metadata + 4 bytes, the receipt shows `in-progress`, then the socket is destroyed. The receipt becomes `absent` within 15 s. Recovery incompleteStaging has the op and **no** `.reserve-` entry. 0 artifact rows and 0 receipt rows. |

### 5.4 `apps/server/test/media.test.ts`

| # | Line | Test name | Asserts |
|---|---|---|---|
| M1 | 14 | encoded GIF control blocks distinguish actual delays, zero and absence from decoder defaults | (Not Windows-gated.) variable-disposal delays `[5,12,7]` and disposal `[1,2,3]`; zero-delay `[5,0,7]`; missing-delay `[5,null,7]`; sharp metadata reports 3 pages for corrupt-later-frame, but the full decode with failOn:error rejects. |
| M2 | 24 | real Sharp validation controls inline MIME, actual GIF timing, and opaque originals | eight-cell-grid.png -> playback `unconfigured`, `[available, 8, 4, 1]`; the preview is 200 `image/png`, nosniff, CSP `sandbox; default-src 'none'`, with bytes identical to the fixture; no auth -> not 200. GIF -> playback `encoded`; disposal `[1,2,3]`; encodedTiming `{known, gif-control-blocks, [50,120,70], [50,170,240], 240, fps null}`; the preview is `image/gif` with identical bytes. opaque-script.html (text/html) -> preview unavailable with previewUrl null; the original is octet-stream, attachment, nosniff, with exact bytes; the inline preview URL -> 503. |
| M3 | 70 | corrupt pixels and exceeded decode budget never qualify, but exact originals and history remain inspectable | For corrupt.png, corrupt-later-frame.gif, over-pixel-budget.png, excess-frames.gif: preview unavailable, previewUrl null, inline 503, original 200 with exact bytes. Overwritten sequence-0 -> content `unavailable`, reason `missing-or-corrupt`, inline 503, original 503. |
| M4 | 98 | thumbnail finds the first eligible member without certifying unrelated captured bytes | `[html, seq0, seq1]` with member 2 corrupted -> thumbnail = member 1 (200, seq0 bytes), while full /media reports content unavailable with all members unavailable. Then member 1 corrupted -> the old thumbnail URL returns 503 and the thumbnail is null. `[4×html, seq0]` -> thumbnail member 4, 200, and full /media available with member 4 available. |
| M5 | 143 | aggregate decoded pixels are bounded across an ordered capture, not only per PNG | 5 × 2048² PNG sequence -> previews `[a,a,a,a,unavailable]` with reason `decode-limit`; member 4's original is intact; inline member 4 -> 503. After corrupting members 0-3: thumbnail = member 4 and the inline preview now returns 200 (failed predecessors contribute 0 pixels); /media content unavailable. |

### 5.5 `apps/server/test/playback.test.ts`

| # | Line | Test name | Asserts |
|---|---|---|---|
| P1 | 20 | AE11/AE12/AE14: two named clips on one sheet retain old revision and actual-input pin on correction | Grid 2×2 cells, 4×2 on the 8×4 sheet. cellWidth 3 -> 400 and no clips created. durations length mismatch -> 400. A zero duration -> 400. Walk `[0..3]@125` -> 201 with cumulative `[125,250,375,500]`, cycle 500, fps 8, source kind human. Attack `[4..7]@100` (agent source) -> cycle 400, fps 10. The clip list with limit=1 gives Attack then Walk (ordered by name), cursor null at the end. `'  WALK  '` -> 409. Placing the Walk clip as a slot candidate -> 201 with clipId. Recording an actual input with clipId+playbackRevisionId -> 201. PATCH with expectedRevision 1 and frames `[3,2,1,0]@200` -> 200, same id, cycle 800, fps 5. History is `[500,800]` with actors `['bridge','bridge']`, paged by revision. The old clip-list cursor -> 409 (watermark). The old revision is still readable with cycle 500 and its pinned preview bytes equal the fixture. The input edge history keeps the old revision id. The candidate keeps clipId and stays `unreviewed`. A stale PATCH (expectedRevision 1) -> 409 with history length still 2 and current unchanged. /media playback `configured`. After overwriting `0000.bin`: content unavailable, playback `unavailable`, pinned preview 503, history still `[500,800]`. |
| P2 | 134 | AE13: sequence order is explicit, dimensions verified, and historical playback survives missing bytes | 3×(2×2) sequence -> `unconfigured`. Wrong dims (3×2) -> 400. Frame 3 out of range -> 400. Frames `[2,0,1]` with `[40,60,100]` -> 201, cumulative `[40,100,200]`, fps null, preview ordinals `[2,0,1]` each returning the right fixture bytes. Pinned preview of member 5 -> 404. A grid on a sequence -> 400. Corrupting member 1: pinned preview of ordinal 2 still 200, of ordinal 1 -> 503, and /media content unavailable. An irregular-atlas (7×5) is `unconfigured`, its preview is available, and a grid on it -> 400. A grid on a GIF -> 400. zero-delay and missing-delay GIFs -> encodedTiming `unknown` and playback `unconfigured`. |

### 5.6 `apps/web/src/lib/playback.test.ts` (client math)

| Line | Name |
|---|---|
| 17 | variable frame durations have exact boundaries and loop against elapsed clock, not tick count |
| 30 | grid extraction follows nonlexical clip order, row-major geometry, offsets and gaps |
| 38 | sequence frame indices resolve captured ordinals in recorded playback order, including repetition |
| 47 | unknown or malformed timing cannot be interpreted as a playback clock |
| 54 | ordered lists reject missing entries and invalid numbers without inventing defaults |

### 5.7 Test helpers

- `helpers/store-fixture.ts`:
  - `createStore(t)` (`:28-83`) opens a real profile plus services under LOCALAPPDATA; `reopen()`; cleanup on `t.after`.
  - `createStoredArtifact` (`:89-126`) inserts DB rows directly and writes `artwork/<id>/0000.png` plus a **legacy-shaped manifest** (no version/fingerprint, storedName `0000.png`) with receipt fingerprint = byte digest. Under the current code these artifacts read as **content 'unavailable'** in `getArtifact` (schema fails), but they are valid rows for lineage, list, and search tests. A Dart helper should probably create proper captures instead.
  - `createClipRevision` (`:128-150`) inserts a 1×1 grid clip revision directly.
- `helpers/media-fixture.ts`:
  - `fixture(name)` reads `tests/fixtures/media/<name>` (`:8-10`).
  - `mediaServer(store)` starts the HTTP server and reads the `bridge.json` bearer (`:11-19`).
  - `captureFixtures(...)` POSTs a real multipart capture (kind defaults to `png` or `png-sequence`; mediaType from the extension) and returns the artifactId (`:21-39`).

---

## 6. Fixtures (`tests/fixtures/media/`)

| File | Bytes | Facts (inspected) | Exercises |
|---|---|---|---|
| `eight-cell-grid.png` | 129 | PNG 8×4 RGBA, IHDR+pHYs+IDAT+IEND | grid sheet with 2×2 cells, 4 cols × 2 rows (M2, P1) |
| `irregular-atlas.png` | 94 | PNG 7×5 RGBA | `kind:'irregular-atlas'`: still-only; a grid clip is rejected (P2) |
| `sequence-0/1/2.png` | 94/95/95 | PNG 2×2 RGBA each, distinct bytes | png-sequence clip order, thumbnails, corruption (M3, M4, P2) |
| `bounded-sequence-0..4.png` | 21243 each | PNG **2048×2048** RGBA (= 4,194,304 px = per-frame max), distinct hashes | 4 fit exactly in the 16,777,216 aggregate budget; the 5th -> `decode-limit` (M5) |
| `over-pixel-budget.png` | 21254 | PNG **2049×2049** (4,198,401 px > per-frame max) | per-frame pixel limit (M3). Reason may be `invalid-image` (sharp `limitInputPixels` throws in `metadata()`) or `decode-limit`; the test only checks unavailability |
| `corrupt.png` | 34 | PNG signature + IHDR(2×2) only; no IDAT/IEND | invalid image (M3) |
| `variable-disposal.gif` | 153 | GIF89a 3×3, NETSCAPE app ext, 3 frames; GCE delays 5/12/7 cs, disposal 1/2/3 | encoded timing known, fps null (M1, M2, P2) |
| `zero-delay.gif` | 153 | as above, frame 2 delay **0** | timing `unknown` (M1, P2) |
| `missing-delay.gif` | 145 | frame 2 has **no GCE** | delay null, timing `unknown` (M1, P2) |
| `corrupt-later-frame.gif` | 153 | valid grammar and 3 GCEs; frame 3 LZW data altered (first byte 0x01 vs 0x00) | grammar parser accepts it and sharp metadata reports 3 pages, but the full decode fails -> `invalid-image` (M1, M3) |
| `excess-frames.gif` | 2633 | GIF89a 3×3 with **65** frames | frame cap 64 -> `InvalidGif`, which maps to reason `invalid-image` (M3) |
| `opaque-script.html` | 75 | `<!doctype html><script>globalThis.assetWeaveFixtureExecuted = true</script>` | opaque/unsupported; never served inline; attachment download only (M2, M4) |

The tests also use an inline 1×1 PNG (base64 `iVBORw0KGgo...`) for capture tests (`capture.test.ts:14`, `store-fixture.ts:87`), and arbitrary byte strings for `opaque` captures.

---

## 7. npm libraries and Dart equivalents

| npm lib | Version | Used for | Dart/Flutter candidate | Library-specific behaviour to replicate |
|---|---|---|---|---|
| `sharp` (libvips) | 0.35.5 | **Validation only**: metadata (format, width, pageHeight, pages) and a full raw decode of every frame; no output encoding | `package:image` (pure Dart PNG/GIF decoders; can decode all GIF frames) or FFI to libvips/libspng/giflib | `limitInputPixels: 4194304` (the sharp check runs in input open, so `metadata()` itself can throw "Input image exceeds pixel limit"; for animated input libvips may count `width × pageHeight × pages`. **Verify** if exact reason parity matters). `failOn:'error'` aborts on truncated/corrupt data (LZW errors in later frames). `unlimited:false` keeps libvips' safety limits on PNG text chunk size etc. `timeout 7s`. `animated:true, pages:-1` loads all frames. The format string must equal 'png'/'gif'. In Dart: decode with an explicit pixel budget check **before** allocation (parse IHDR / GIF LSD first), enforce strict CRC/LZW errors (package:image is lenient by default; enforce strictness or wrap), and run decodes in an isolate with a timeout and a 2-slot semaphore. |
| `@fastify/multipart` (busboy) | 10.1.2 | streaming multipart with limits: fields 1, files 128, parts 129, fileSize 32 MiB, fieldSize 256 KiB, fieldNameSize 64, headerPairs 32; sets `file.truncated` at the fileSize limit; 413/400 `statusCode` errors | `package:mime` `MimeMultipartTransformer` (shelf) with hand-written limits | Field-order enforcement (metadata first), truncation detection, error -> 400 mapping |
| `zod` | 4.6.5 | all schemas (strict objects, uuid, regex, superRefine) | hand-written validators / `json_serializable` + checks; uuid validation (`z.uuid()` accepts RFC-4122 variants with versions 1-8 plus nil/max) | Strict unknown-key rejection; trim-before-length on labels; issue paths in 400 messages |
| `node:crypto` | builtin | SHA-256 streaming, randomUUID (v4) | `package:crypto` (`sha256.startChunkedConversion`), `package:uuid` | lowercase hex |
| `node:fs` | builtin | `open 'wx' 0600`, fsync, lstat (`isSymbolicLink`, `nlink`), rename, mkdir exclusivity, readdir | `dart:io` `RandomAccessFile.flush()` = fsync; `File.create(exclusive: true)`; `FileSystemEntity.type(followLinks:false)`; **`nlink` is not exposed by dart:io**, so FFI `GetFileInformationByHandle` (Windows) or `stat` is needed; junction/reparse detection needs FFI on Windows | hard-link rejection (`nlink===1`), junction detection, Windows ACL verification (`verifyWindowsProfileAsync`) |
| `node:sqlite` (DatabaseSync) | builtin (Node 24) | `BEGIN IMMEDIATE` transactions, STRICT tables, triggers, json_valid | `sqlite3` (FFI) / `drift` | deferred FKs, immutability triggers |
| NestJS / Fastify | 11.2.6 / 5.11.3 | HTTP, exceptions -> JSON `{statusCode?, code, message}` | `shelf` + `shelf_router` (or embedded in a Flutter app as a local service) | Status codes listed in section 1 |

---

## 8. Port pitfalls and behaviours worth deciding explicitly

1. **Error codes differ between modules**: capture unavailable = 503 `CONTENT_UNAVAILABLE`; media/playback unavailable = 503 `SERVICE_UNAVAILABLE`.
2. **The reason classification is quirky**: a GIF over the frame cap (InvalidGif) -> `invalid-image`, while a sharp format mismatch -> `decode-limit`; queue full or timeout -> `decode-limit`. For parity, keep the same mapping or document the change.
3. **The media cache** (sha256 -> details, 256 FIFO) lets `describe` skip byte reads on a hit; it relies on `getArtifact('all')` having just hashed everything.
4. `thumbnail` and `preview` use `getArtifact(..., 'metadata')` (manifest/DB consistency only) and then hash just the members they touch. Full `/media` and `/artifacts/:id` hash everything.
5. The fingerprint excludes artifactId, so replaying an orphan succeeds with the orphan's id.
6. `registration` order matters for which error surfaces first (asset -> request -> claims -> inputs -> gaps -> slot -> receipt).
7. The 201 status applies to both new commits and idempotent replays.
8. No dedup and no GC: staging and orphans accumulate until humans act.
9. Every content access runs a full profile ACL/reparse scan (`profile.verifyAsync`); a performance-sensitive Dart port must still keep that per-access security check (docs `:31,33`).
10. Durability gap: no parent-dir fsync after the rename. Docs disclaim power-loss guarantees, so the Dart port may add a dir fsync (FlushFileBuffers on a directory handle on Windows) as an improvement.
11. `createStoredArtifact` test fixtures are legacy-shaped and read as unavailable. Don't port that quirk blindly.
