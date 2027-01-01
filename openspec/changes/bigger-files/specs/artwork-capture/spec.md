## MODIFIED Requirements

### Requirement: Bound and verify the file copy

Capture SHALL read only the supplied regular files. It SHALL pre-hash every member before creating staging and compare its byte count and SHA-256 during the copy. Both passes SHALL use bounded chunks. The limits SHALL be 256 KiB for the canonical UTF-8 bytes of the metadata embedded in the manifest, 128 MiB per nonempty member, and 128 MiB of total content. A source read stalled beyond 120 seconds SHALL fail. (CAP-2–3, CAP-7, CAP-24–28, SEC-7.)

#### Scenario: Preserve exact bytes at an allowed size
- **WHEN** all sources finish within the limits and the staged byte counts and hashes match the first read
- **THEN** the published members match the source bytes in the original order
- **AND** each member accepts sizes from one byte to 128 MiB inclusive, up to 128 MiB in total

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

## ADDED Requirements

### Requirement: Check available space before staging new artwork

Desktop and agent captures SHALL check the library drive's available bytes after hashing and before staging. Require the exact content bytes plus 8 MiB for overhead. A replay or orphan registration SHALL NOT require space for another copy.

#### Scenario: Have just enough space
- **WHEN** available space equals the requirement
- **THEN** the new capture can proceed and publishes only fully verified files

#### Scenario: Refuse before copying
- **WHEN** space is one byte short or cannot be read
- **THEN** the result is path-free `INCOMPLETE_CAPTURE` with no source ordinal, stage, receipt or catalog change and distinguishes insufficient from unknown space

#### Scenario: Lose free space after the check
- **WHEN** a disk-full error interrupts copy or registration
- **THEN** the result is path-free `INCOMPLETE_CAPTURE` without `memberOrdinal` or `reason` and says the library drive filled up, no partial capture is registered and earlier captures survive
- **AND** recovery can report the incomplete stage or the complete published orphan, and a matching retry can register an orphan without copying it again
