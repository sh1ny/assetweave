# Project catalog

## MODIFIED Requirements

### Requirement: Create and read projects

The core SHALL create projects with a canonical UUID v4, revision 1, and matching UTC creation and update timestamps at millisecond precision. Project names SHALL be trimmed and use 1–200 UTF-16 code units. Duplicate names are allowed. Notes SHALL use at most 16384 UTF-16 code units and retain whitespace. The core SHALL read projects by ID.

#### Scenario: Create and get by ID
- **WHEN** a caller creates projects with the same trimmed name and reads each by ID
- **THEN** each has a different ID, starts at revision 1, and returns its own notes without trimming

#### Scenario: Invalid project input
- **WHEN** a caller sends an unknown key, a blank or oversized name, or oversized notes
- **THEN** the core returns `INVALID_REQUEST` with validation issues and writes nothing

#### Scenario: Missing project read
- **WHEN** a caller gets a project or requests its history by a valid ID that does not exist
- **THEN** the core returns `NOT_FOUND`

#### Scenario: Replay a desktop setup project creation
- **WHEN** desktop setup creates a project using its reserved canonical UUID v4 and repeats the same creation at revision 1
- **THEN** the first call writes one audited project at that UUID and the second returns that record
- **AND** replay does not add another revision, audit record, or watermark advance

#### Scenario: Refuse replay over a changed project
- **WHEN** a reserved ID is invalid, an existing row at the ID has different values or has advanced beyond revision 1, or an MCP caller supplies a reserved ID
- **THEN** that call returns `INVALID_REQUEST` for invalid input or `CONFLICT` for an existing different or modified row
- **AND** no project, revision, or watermark changes
