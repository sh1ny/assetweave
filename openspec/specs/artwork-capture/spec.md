# artwork-capture Specification

## Purpose
Preserve ordered source files as immutable artwork and give callers a durable record of each capture, even if a process stops between publishing the bytes and registering the artifact.

## Requirements

### Requirement: Validate source labels and capture metadata

The core SHALL accept a canonical operation UUID, project and asset IDs, kind, name, optional notes and slot ID, up to 128 claims, up to 128 artifact-level inputs, and 1–128 explicit local files. Kind and name SHALL be trimmed and use 1–200 UTF-16 code units; notes SHALL use at most 16384. The core SHALL validate metadata before reading source bytes. Only `png-sequence` SHALL accept multiple members, and it SHALL require at least two. (CAP-1, CAP-4–6, CAP-8–9, SEC-4, SEC-6.)

#### Scenario: Capture a named sequence in the supplied order
- **WHEN** a caller supplies two or more files for `png-sequence` with distinct labels
- **THEN** the artifact's member ordinals follow input order, starting at zero
- **AND** each member records its trimmed label, optional media type, byte count and SHA-256

#### Scenario: Capture a single file with a free-form kind
- **WHEN** a caller supplies one file under a valid kind other than `png-sequence` and omits the label
- **THEN** the artifact records that kind and uses only the basename as its member's source name
- **AND** the core does not store, return, or log the source path

#### Scenario: Reject invalid metadata before any source read
- **WHEN** a caller supplies an invalid ID, collection count or field value, including a string with an unpaired surrogate, a wrong member count for the kind, repeated claim fields, or an unsupported metadata field
- **THEN** the core returns `INVALID_REQUEST` with the applicable issue path and creates neither staging nor a receipt

#### Scenario: Reject unsafe member names or invalid media types
- **WHEN** a trimmed source name is empty, exceeds 200 UTF-16 code units, contains a slash, backslash, colon or control character, consists only of dots, or repeats another trimmed name
- **OR** a supplied trimmed media type exceeds 100 code units or does not consist of a type and subtype separated by `/`, each using the case-insensitive ASCII letters, digits or `!#$&^_.+-`
- **THEN** the core returns `INVALID_REQUEST` and does not read the file

### Requirement: Bound and verify the file copy

Capture SHALL read only the supplied regular files. It SHALL pre-hash every member before creating staging and compare its byte count and SHA-256 during the copy. The limits SHALL be 256 KiB for the canonical UTF-8 bytes of the metadata embedded in the manifest, 32 MiB per nonempty member, and 128 MiB of total content. A source read stalled beyond 120 seconds SHALL fail. (CAP-2–3, CAP-7, CAP-24–28, SEC-7.)

#### Scenario: Preserve exact bytes at an allowed size
- **WHEN** all sources finish within the limits and the staged byte counts and hashes match the first read
- **THEN** the published members match the source bytes in the original order
- **AND** each member accepts sizes from one byte to 32 MiB inclusive, up to 128 MiB in total

#### Scenario: Refuse oversized metadata
- **WHEN** serialized UTF-8 metadata exceeds 256 KiB
- **THEN** capture returns `INVALID_REQUEST` and writes no stage or catalog row

#### Scenario: Refuse a missing, empty, non-file, oversized or stalled source
- **WHEN** a source cannot be read as a regular non-empty file, a member or aggregate exceeds its byte limit, or a read stalls beyond the copy limit
- **THEN** capture returns a path-free `INCOMPLETE_CAPTURE` with the failing zero-based `memberOrdinal` and `reason` of `unreadable`, `too-large`, or `stalled`, respectively, and registers nothing
- **AND** if the failure occurs during the copy, any incomplete staging is retained

#### Scenario: Detect a change between passes
- **WHEN** a source exceeds its pre-hash byte count during copying, its final byte count differs, or its copy SHA-256 differs from the pre-hash digest
- **THEN** capture returns `INCOMPLETE_CAPTURE` with `reason: changed` and the failing `memberOrdinal`, leaves incomplete staging, and publishes nothing for the operation

#### Scenario: Do not blame a source for a staging error
- **WHEN** an error opening, writing or flushing a staging file prevents preserving a member
- **THEN** capture returns path-free `INCOMPLETE_CAPTURE` without `memberOrdinal` or `reason`, registers nothing, and retains any incomplete staging

### Requirement: Publish artwork before atomically registering it

Capture SHALL check ownership and references before reading files for a new operation. After publication it SHALL recheck them in the audited registration mutation. That mutation SHALL write the artifact and members, initial claims and inputs, any candidate placement, and finally the receipt. It SHALL use the core's actor and mutation time and SHALL NOT review, select, or change request and decision state. (CAP-13–14, CAP-19, AUD-6.)

#### Scenario: Capture claims and inputs and place a candidate
- **WHEN** an app or agent captures artwork with a prompt claim, an existing input artifact and a valid destination slot, including a slot on another asset
- **THEN** the artifact, its members, initial claim revision, initial input edge revision, candidate revision and receipt commit with one audit event and watermark increment
- **AND** the candidate is visible and unreviewed at revision 1 without a change to the slot revision or selection

#### Scenario: Refuse invalid catalog references before reading a source
- **WHEN** a new operation names a missing asset, slot or input artifact, or pairs an asset with the wrong project
- **THEN** capture returns `NOT_FOUND` for the missing record or `INVALID_REQUEST` for the mismatch
- **AND** it reads no source, creates no staging or published orphan, and writes no receipt

#### Scenario: Roll back failed registration without erasing the orphan
- **WHEN** publication succeeds but the authoritative registration checks or catalog write fail
- **THEN** no part of the composed mutation, audit event or watermark increment survives
- **AND** the directory stays published as an orphan, independently of whether a later replay can register it

### Requirement: Resolve operation receipts across processes

Receipt lookup SHALL check the durable row, then the live writer lock, then published manifests. A live writer without a receipt SHALL make a duplicate capture return `in-progress` without source reads. A reader probing the lock SHALL NOT be mistaken for a writer. Receipt lookup SHALL distinguish `committed`, `in-progress`, `orphan`, `unavailable`, and `absent`. (CAP-15–18, ERR-5, SEC-17.)

#### Scenario: Inspect an unknown, interrupted or committed operation
- **WHEN** a caller looks up an operation without a receipt, live lock or readable matching published manifest
- **THEN** its status is `absent`, even if incomplete staging remains
- **WHEN** exactly one unregistered published manifest claims the operation and its content verifies
- **THEN** the status is `orphan` and identifies the preserved artifact
- **WHEN** a durable receipt exists and its content verifies
- **THEN** the status is `committed` with the operation ID, artifact ID, fingerprint and artifact detail, even if the operation lock has not yet been released

#### Scenario: Observe another process without consuming the sources
- **WHEN** another app or agent process owns the operation lock, but the operation has not committed
- **THEN** receipt lookup and a duplicate capture report `in-progress`
- **AND** the duplicate capture does not open its sources or write staging

#### Scenario: Distinguish an observation from a writer
- **WHEN** a status reader holds a shared probe across all eight nonblocking attempts to start the same operation
- **THEN** capture returns a path-free, retryable `SERVICE_UNAVAILABLE` without reading a source or creating staging
- **AND** a retry can proceed after the reader releases the probe

#### Scenario: Report preserved content that no longer verifies
- **WHEN** a durable receipt exists but the registered content fails verification, or a validated orphan manifest matches but its members fail verification
- **THEN** receipt lookup returns `unavailable` with the operation and artifact IDs
- **AND** a capture retry with the same fingerprint fails with `CONTENT_UNAVAILABLE`

#### Scenario: Refuse to choose between two orphans
- **WHEN** two validated unregistered manifests claim the same operation ID
- **THEN** receipt lookup and retry return `CONFLICT` and neither orphan is changed or registered

#### Scenario: Refuse to overlook an unreadable potential orphan
- **WHEN** a genuine I/O failure prevents inspecting any plausible unregistered published manifest
- **THEN** lookup and capture return a path-free, retryable `SERVICE_UNAVAILABLE`, not `absent`
- **AND** they create no new stage or receipt

### Requirement: Replay captures without rewriting artwork

On retry the core SHALL re-hash the submitted sources and compare the normalized fingerprint with the durable receipt or the matching orphan manifest. A mismatch SHALL return `CONFLICT` before verifying members. On a match, a verified receipt SHALL be returned unchanged. An orphan SHALL be verified and its artwork parent flushed before registration under the preserved artifact ID. Neither replay SHALL rewrite artwork. (CAP-10–12.)

#### Scenario: Replay a committed capture or a published orphan
- **WHEN** a caller submits the same operation with matching bytes, order and metadata
- **THEN** the committed replay returns the same receipt without a new audit event, and the orphan replay creates one receipt for the preserved artifact ID
- **AND** neither replay creates staging or replaces any artwork bytes

#### Scenario: Do not register an orphan if the parent flush fails
- **WHEN** an identical orphan replay verifies the preserved members but cannot flush the artwork parent
- **THEN** the core returns an error, keeps the orphan unchanged, and writes no receipt or audit event

#### Scenario: Reject a changed replay
- **WHEN** a caller reuses an operation ID with different bytes, member order or metadata and the preserved content is intact
- **THEN** capture returns `CONFLICT` with "The operation already identifies different bytes or context." and makes no catalog or content change

#### Scenario: A preserved fingerprint wins over unavailable content
- **WHEN** a caller reuses a committed or orphaned operation ID with input that differs from its receipt or readable manifest and a preserved member is unavailable
- **THEN** capture returns `CONFLICT` before checking the preserved members
- **AND** a retry with the original input still returns `CONTENT_UNAVAILABLE`, without replacing content or adding a receipt

#### Scenario: Keep separate operations separate
- **WHEN** a caller captures the same bytes and context under two operation IDs
- **THEN** each operation commits a distinct artifact and receipt

### Requirement: Read cataloged artwork without trusting external bytes

Artifact detail SHALL return owner, operation ID, kind, name, notes, capture time, actor, visibility, revision, ordered members, and the capture's candidate ID when it exists. Detail SHALL report `available` only after verifying the registered manifest and every member. A verified original read SHALL compare preserved content to the registered facts and return the exact bytes verified by that read. (CAP-20, CAP-23.)

#### Scenario: Read a captured member after the source is gone
- **WHEN** the caller deletes the source and reopens the library
- **THEN** artifact detail is `available` and the original read returns the preserved bytes and not a reference to the source file

#### Scenario: Preserve facts when the stored content is missing or changed
- **WHEN** a registered manifest or member cannot be verified against the catalog and preserved bytes
- **THEN** artifact detail returns its registered facts with `content: unavailable`, and an original read fails with `CONTENT_UNAVAILABLE`

#### Scenario: Refuse a missing artifact or ordinal
- **WHEN** a canonical artifact ID or a valid member ordinal does not resolve to a cataloged member
- **THEN** the original read returns `NOT_FOUND` if the otherwise requested content is intact

### Requirement: Page artifacts without reading content files

Artifact lists SHALL use the shared keyset contract in capture-time descending and ID ascending order, scoped to an existing asset and the visibility filter. Each entry SHALL show `content: not-checked`, the count of whole-artifact candidates, and a candidate ID only when there is exactly one. (CAP-21, Q-1–6.)

#### Scenario: Continue across a tied timestamp and a reopen
- **WHEN** a caller pages artifacts with the same capture time and reopens the library before continuing
- **THEN** the next page resumes in ID order with no duplicate caused by a tie
- **AND** damaged or absent artwork bytes do not affect page retrieval or its `not-checked` statuses

#### Scenario: Count whole-artifact placements
- **WHEN** a caller lists artifacts with zero, one and two whole-artifact candidates
- **THEN** their summaries report candidate counts of zero, one and two
- **AND** only the summary with one candidate returns a candidate ID

#### Scenario: Refuse a page for another asset or visibility filter
- **WHEN** a caller supplies a missing asset or reuses a cursor for a different list identity
- **THEN** the core returns `NOT_FOUND` for the missing asset or `INVALID_REQUEST` for the mismatched cursor

### Requirement: Hide and unhide artifacts without purging them

Artifacts SHALL start visible at revision 1. Hiding or unhiding SHALL follow the candidate expected-revision contract and append an audited revision, even if visibility already matches. Lists SHALL omit hidden artifacts by default. Direct reads and history SHALL still include them. Visibility changes SHALL NOT change ownership, bytes, candidate visibility, review, or selection. (CAT-14, AUD-4–5, ADR-018.)

#### Scenario: Hide again and then unhide an artifact
- **WHEN** a caller hides an artifact, repeats the same value at the new revision and then unhides it
- **THEN** each accepted command increments its revision and adds one history entry
- **AND** the default artifact list omits the hidden record until unhidden, while inclusive lists, direct reads, history and original reads still expose the record or bytes

#### Scenario: Refuse a stale or missing artifact visibility update
- **WHEN** the revision is stale or a canonical artifact ID does not exist
- **THEN** the core returns `CONFLICT` with the expected revision and current artifact or `current: null`
- **AND** visibility, history and the watermark do not change

### Requirement: Report capture recovery without repairing the library

The core SHALL report incomplete staging, published orphans and unavailable registered content, using the catalog's registration facts for both captured and hidden artifacts. It SHALL report only what it can inspect without hashing members or following links. It SHALL NOT register, modify or delete anything. (CAP-22, CS-12–13.)

#### Scenario: Reconcile a mixed library after an interruption
- **WHEN** a reopened library holds incomplete staging, a published orphan, intact registered artwork and missing registered artwork
- **THEN** the three report categories distinguish the incomplete stage, orphan and missing registered artwork
- **AND** the library and catalog remain unchanged

#### Scenario: An unreadable manifest does not supply an operation ID
- **WHEN** a published directory has no valid registered or on-disk identity
- **THEN** the recovery report retains the directory name in published orphans without inferring an operation ID

### Requirement: Record artifact-level inputs with the capture

Capture SHALL record each artifact-level input as a separate effective first revision in its audit event. Inputs SHALL refer to existing artifacts and can name an optional role. Duplicate, hidden and cross-project inputs SHALL be allowed. The lineage write guard SHALL reject self-edges with `INVALID_REQUEST` and effective cycles with `CONFLICT`. A newly allocated capture can only reference existing artifacts, so these checks cannot fail for a valid new capture. (LIN-1–4, AUD-6.)

#### Scenario: Keep two uses of the same input separate
- **WHEN** a capture lists the same existing hidden artwork from another project as two inputs
- **THEN** both edges are readable as distinct effective revision 1 records with the same capture audit actor and time

#### Scenario: Reject self-edges and cycles at the lineage write boundary
- **WHEN** an attempted lineage write links an artifact to itself or connects an existing input back to a dependent
- **THEN** the write returns `INVALID_REQUEST` or `CONFLICT`, respectively, and the mutation writes nothing

### Requirement: Verify Windows source handles across reads

On Windows capture SHALL compare volume serial, file identity, size and last-write time on the handles that read source bytes before and after each pass and between passes. Only regular disk files are eligible. Capture SHALL NOT follow a final name-surrogate reparse point. A hydrated cloud file is eligible when readable through the checked no-follow handle; other reparse tags SHALL be refused as `unreadable`. Handle checks SHALL supplement digest and byte-count checks. (CAP-27, SEC-5.)

#### Scenario: Use a stable source in either entry point
- **WHEN** desktop or MCP capture reads a file with matching handle facts before and after pre-hash and copying
- **THEN** the two passes can commit with the exact bytes in the submitted order
- **AND** the source path and handle facts do not enter the stored metadata, results or logs

#### Scenario: Refuse an otherwise byte-identical source change
- **WHEN** the file's last-write time or size changes during a pass, or the copy opens a different file identity with identical bytes and timestamps
- **THEN** the command returns `INCOMPLETE_CAPTURE` with `reason: changed` and the failing `memberOrdinal` without registering artwork

#### Scenario: Read a hydrated cloud file
- **WHEN** a hydrated cloud file has stable handle facts and its data is readable on the checked handle
- **THEN** capture preserves its bytes as a regular source without following a link

#### Scenario: Refuse a link or an unavailable cloud file
- **WHEN** the final source entry is a symbolic link, junction, unrecognized reparse tag, or a partial or unavailable cloud placeholder
- **THEN** capture returns path-free `INCOMPLETE_CAPTURE` with `reason: unreadable` and its `memberOrdinal` without following the link or fetching remote bytes

### Requirement: Stop desktop capture before copying

A desktop stop request SHALL stop a capture while it is checking or hashing sources, without staging or publishing artwork. The core SHALL distinguish Stopped from failures and release the operation lock before returning it. Once copying begins, stop SHALL no longer be accepted. A pending read SHALL NOT contribute late bytes after a stop or deadline.

#### Scenario: Stop while a source read is pending
- **WHEN** a user stops an operation during pre-hash with an outstanding read
- **THEN** the app receives Stopped without a stage, receipt or catalog change, and late bytes are ignored
- **AND** an immediate unchanged retry with the same operation ID is not blocked by the stopped attempt's lock

#### Scenario: Finish saving once copy begins
- **WHEN** a stop request arrives after the command has entered its copy phase
- **THEN** the command does not cancel and returns its normal capture result or error
