## ADDED Requirements

### Requirement: Preserve art when allowing larger files

Both programs SHALL upgrade versions 1 through 7 to version 8 under the migration lock. They SHALL preserve existing rows, history, watermark, manifests and originals. New libraries SHALL use the same schema.

#### Scenario: Upgrade a populated library
- **WHEN** either program upgrades a library with hidden and visible artwork, receipts, decisions and exports
- **THEN** all IDs, visibility, hashes, ordering and links survive, and the same operation can replay without a new record
- **AND** the catalog accepts 134,217,728 bytes, rejects zero and 134,217,729, and still rejects replacement, update or deletion of a member

#### Scenario: Protect both versions
- **WHEN** an older program holds the library open or the drive fills during migration
- **THEN** no partial version becomes visible and the old library remains usable after the obstruction clears
- **WHEN** a version 7 program opens the upgraded library
- **THEN** it refuses the newer catalog without changing it
