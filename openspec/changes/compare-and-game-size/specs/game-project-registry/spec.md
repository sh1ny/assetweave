# Game-size settings

## ADDED Requirements

### Requirement: Keep the game-size settings on the game link

Each game link SHALL start with a 48 px tile and no reference slot. An explicit revision-guarded save SHALL accept an integer tile size from 8 to 256 px and a nullable slot ID from the owning project. It SHALL save both together. Relinking SHALL preserve them. A settings save SHALL NOT change the link destination or create, move, claim or write to a game folder.

#### Scenario: Preserve settings by game link across relink and reopen
- **WHEN** the developer saves a 64 px tile and a reference slot from another asset in the owning project, then relinks and reopens the library
- **THEN** the same game link has the saved tile size and reference, and other game links retain their values
- **AND** clearing the reference explicitly preserves the submitted tile size
- **AND** a changed save records one `game-size-settings` audit event and advances the watermark once without revising the game link

#### Scenario: Guard the first save and skip an identical repeat
- **WHEN** two callers read the default settings at revision 0 and one commits an edit
- **THEN** the other caller receives `CONFLICT` if it submits revision 0
- **AND** repeating the stored settings with the current revision writes no audit and does not advance either revision or watermark

#### Scenario: Reject invalid or stale settings
- **WHEN** the caller submits an out-of-range tile size, a slot from another project, an older settings revision, or a project with no saved link
- **THEN** the core returns `INVALID_REQUEST`, `NOT_FOUND`, `CONFLICT`, or `NOT_FOUND`, respectively; neither field changes, the watermark does not advance, and no export starts

#### Scenario: Keep a pin whose slot cannot be resolved
- **WHEN** the saved slot is no longer available in the linked project's catalog
- **THEN** a read identifies the pin as unavailable, without substituting a slot or deleting the pin
- **AND** a later explicit Save can replace or clear the pin
