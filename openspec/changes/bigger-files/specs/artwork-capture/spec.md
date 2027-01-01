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
- **WHEN** an error other than a full drive or exhausted quota prevents opening, writing or flushing a staged member
- **THEN** capture returns path-free `INCOMPLETE_CAPTURE` without `memberOrdinal` or `reason`, registers nothing, and retains any incomplete staging

## ADDED Requirements

### Requirement: Check available space before staging new artwork

Desktop and agent captures SHALL compare available bytes on the library drive with the exact sum of file lengths after hashing and before staging, with no margin. Unknown free space SHALL NOT block saving. A replay or orphan registration SHALL NOT require space for another copy.

#### Scenario: Have just enough space
- **WHEN** available space equals the requirement
- **THEN** the new capture can proceed and publishes only fully verified files

#### Scenario: Refuse before copying
- **WHEN** known space is one byte short
- **THEN** the result is path-free `INCOMPLETE_CAPTURE` with no source ordinal, stage, receipt or catalog change

#### Scenario: Continue when Windows gives no free space
- **WHEN** the drive probe fails during an otherwise valid desktop or agent capture and the writes succeed
- **THEN** capture returns the committed receipt and the stored bytes match the source

#### Scenario: Lose free space after the check
- **WHEN** a disk-full or quota error interrupts staging, publication or registration
- **THEN** the result is path-free `INCOMPLETE_CAPTURE` without `memberOrdinal` or `reason` and says the library drive filled up, no partial capture is registered and earlier captures survive
- **AND** before publication the store attempts to remove only this attempt's stage, while after publication it preserves the complete orphan

#### Scenario: Retry without space for another copy
- **WHEN** a matching retry finds a receipt or a verified published orphan but free space is less than the source size
- **THEN** it returns the receipt or registers the orphan without another copy
- **AND** if the database fills during registration, the caller gets the full-drive failure and the same orphan survives for another retry
