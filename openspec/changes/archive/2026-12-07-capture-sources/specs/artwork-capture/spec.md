# Artwork capture delta

## MODIFIED Requirements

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

## ADDED Requirements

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
