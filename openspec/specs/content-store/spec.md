# content-store Specification

## Purpose
Preserve the exact artwork bytes supplied to capture, and report when staged or published content cannot be used.

## Requirements

### Requirement: Exclusively stage content by artifact

The store SHALL keep each artifact under its canonical UUID without deduplicating equal bytes. It SHALL exclusively create the staging directory, the `operation.json` marker, `NNNN.bin` members numbered from zero, and `manifest.json`. It SHALL flush each new file and inherit directory permissions under ADR-010. It SHALL NOT overwrite a staged file or remove incomplete staging automatically. (CS-1 through CS-3, CS-7.)

#### Scenario: Stage two artifacts with equal bytes
- **WHEN** two operations stage separate artifact IDs with the same bytes
- **THEN** each gets its own directory, operation marker, and ordered members
- **AND** the written count and SHA-256 describe the bytes copied, independently of the source file

#### Scenario: Existing staging is evidence
- **WHEN** a caller attempts to create a stage or member that already exists
- **THEN** the store refuses and the existing files remain unchanged

### Requirement: Publish without replacing artwork

The store SHALL acquire an exclusive reservation for the artifact. Before publication it SHALL re-read the manifest and check the ordinal, stored name, file type, link count, and size of every member. After validation it SHALL remove the staging marker, atomically rename staging without replacement, flush the artwork parent, and release the reservation. Explicit release SHALL remove only the reservation. (CS-4 through CS-8.)

#### Scenario: Publish and reopen without a source
- **WHEN** a reserved stage passes validation and is published
- **THEN** its numbered members and manifest appear under `artwork/<artifactId>/`, with no staging marker or remaining reservation
- **AND** reopening the library after source deletion still returns the exact bytes

#### Scenario: Reservation or destination already exists
- **WHEN** another caller holds the artifact reservation, or artwork already exists at the target
- **THEN** a competing operation cannot take the reservation or replace the published directory
- **AND** any failed stage remains recoverable

#### Scenario: Reject invalid staged members before publication
- **WHEN** a member is absent, linked, or has the wrong size, or the manifest does not describe the numbered files
- **THEN** publication fails before removing the marker or renaming the stage

#### Scenario: Interrupted after marker removal
- **WHEN** publication is interrupted after the marker is removed but before the directory moves
- **THEN** the staging report recovers the operation ID from its validated manifest without modifying the stage

#### Scenario: Explicitly retry a failed rename
- **WHEN** a rename fails after marker removal and the holder of the same live reservation explicitly retries
- **THEN** the store revalidates the manifest and every member without requiring the removed marker
- **AND** intact content can publish when the rename obstruction is gone; changed content remains staged and is refused
- **AND** the store makes no automatic retry

#### Scenario: Parent flush fails after rename
- **WHEN** the rename succeeds but the parent directory flush fails
- **THEN** publication does not report success, and the moved directory and reservation remain as evidence

### Requirement: Validate versioned manifests on read

The store SHALL accept only a regular single-link UTF-8 `manifest.json` up to 384 KiB with schema 1, the requested artifact ID, a canonical operation UUID, and contiguous members named by their ordinal. It SHALL verify the lower-case SHA-256 fingerprint of RFC 8785 canonical JSON excluding `artifactId` and `fingerprint`. It SHALL NOT derive a published operation ID from any other file. (CS-9, CS-15.)

#### Scenario: Canonical fingerprint is stable
- **WHEN** two valid manifests differ only in object key order, whitespace, or the artifact ID that matches their directory
- **THEN** both have the same valid fingerprint and preserve the members' order

#### Scenario: Canonicalize numbers as binary64
- **WHEN** the metadata contains a finite number whose literal exceeds safe integer precision
- **THEN** the fingerprint uses its IEEE 754 binary64 value and ECMAScript number spelling

#### Scenario: Refuse malformed or changed descriptors
- **WHEN** a manifest is oversized, malformed, contains duplicate keys or a lone surrogate, contains a number that converts to infinity, has the wrong artifact ID or schema, has invalid or reordered members, or no longer matches its fingerprint
- **THEN** reading it returns `CONTENT_UNAVAILABLE`

### Requirement: Verify bytes before returning an original

On every original read the store SHALL check that content directories are non-reparse directories and the member is a regular single-link file. It SHALL read and hash the file in bounded chunks and verify its exact byte count and SHA-256 before returning its bytes. It SHALL report failed checks as path-free `CONTENT_UNAVAILABLE`. (CS-10, CS-11, CS-14, PROF-8, SEC-3, SEC-10.)

#### Scenario: Read a preserved original repeatedly
- **WHEN** an intact published member is read more than once
- **THEN** each read returns the exact bytes verified by that read

#### Scenario: Reject links and corruption without returning bytes
- **WHEN** a symlink, junction, hard link, non-file, missing member, size change, or same-size digest mismatch affects the requested content
- **THEN** the read returns `CONTENT_UNAVAILABLE` without following a link, returning partial bytes, or repairing anything

### Requirement: Reconcile without repairing

The store SHALL report incomplete staging (including leftover reservations), published orphans, and unavailable registered content. It SHALL use caller-supplied registration facts. For registered content it SHALL check identity, manifest validity, the registered fingerprint, member safety, presence, and size without hashing members. It SHALL NOT follow links or modify the library.

#### Scenario: Report a mix of healthy and unavailable content
- **WHEN** the caller supplies registered artifacts and the library holds intact registered content, unavailable registered content, incomplete staging, reservations, and unregistered artwork
- **THEN** the report lists only incomplete staging and reservations, unregistered artwork, and unavailable registered content in their respective categories
- **AND** the walk leaves the filesystem and catalog unchanged

#### Scenario: An orphan and its leftover reservation
- **WHEN** a published directory is unregistered and its reservation also remains
- **THEN** the report contains one published orphan and one incomplete staging entry for the reservation

#### Scenario: Keep names for unreadable or unknown entries
- **WHEN** an unregistered artwork directory has a non-UUID name, a linked directory, or no valid manifest
- **THEN** it is reported without an operation ID and its contents are not followed through a link
- **AND** a valid manifest is the only source of a published orphan's operation ID

#### Scenario: A same-size edit needs a digest check
- **WHEN** a registered member's contents change without changing its size
- **THEN** reconciliation does not report it on that basis alone
- **AND** explicit verification and original reads refuse it

#### Scenario: Refuse a valid manifest that differs from the receipt
- **WHEN** an artifact's published manifest has the expected operation ID but a valid fingerprint different from the one in its receipt
- **THEN** reconciliation reports unavailable registered content without hashing members or trying to repair the manifest

### Requirement: Stage a member against pre-hashed bytes

The store SHALL consume asynchronously read chunks and enforce the expected byte count, per-member limit and remaining aggregate budget before writing each chunk. It SHALL complete a staged member only when the final count and SHA-256 match the pre-hash. A stalled read SHALL stop the copy and leave incomplete staging in place without publishing it.

#### Scenario: Write and flush a matching member
- **WHEN** the copy delivers the expected bytes and digest within the remaining budgets
- **THEN** the staged member is complete and can be published by capture

#### Scenario: Refuse the first chunk that crosses a budget
- **WHEN** the next source chunk would exceed the expected count or the remaining member or aggregate budget
- **THEN** the store writes none of that chunk, returns `INCOMPLETE_CAPTURE`, and leaves staging unpublished

#### Scenario: Retain staging when a copy read stalls
- **WHEN** a source read is pending during staging and the source-read deadline expires
- **THEN** the store stops receiving bytes, returns `INCOMPLETE_CAPTURE`, and leaves the incomplete staging without publishing
- **AND** data delivered after the deadline never enters staging
