# Game project registry

## ADDED Requirements

### Requirement: Carry the clear policy on the game link

The game link SHALL retain `keep` or `remove-unmodified` as its clear policy. It SHALL default to `keep` and allow an explicit audited change guarded by the game link revision. A save that omits the policy SHALL preserve it. Saving the policy alone SHALL NOT change game files.

#### Scenario: Set and retain the clear policy
- **WHEN** the app changes the policy to `remove-unmodified` at the current revision, then updates the game link without specifying a policy
- **THEN** the link records the policy and keeps it across the update and library reopen
- **AND** changing the policy advances the link revision and watermark once without modifying game files
- **AND** repeating the identical policy save at the current revision leaves the revision and watermark unchanged

#### Scenario: Refuse a stale policy edit
- **WHEN** the app changes the clear policy using a stale link revision
- **THEN** the core returns `CONFLICT` and records no change to the link, its audit history, or any game file

### Requirement: Protect active exports when updating a game link

Changing the game folder SHALL retire the former location's claims in the same audited save and SHALL NOT use its export records as ownership at the new location. Returning to a former folder SHALL NOT revive retired ownership. Changing only the root SHALL preserve ownership so a successful export can clean up old unmodified files inside the still-linked game folder. A link save SHALL NOT move or delete game files.

#### Scenario: Relink without adopting previous exports
- **WHEN** the app relinks a project to a different game folder containing a file with the same relative path as a previously exported file
- **THEN** the new file is not treated as an export of that slot solely because its relative path matches
- **AND** saving the link does not touch either file

#### Scenario: Do not redirect a running export
- **WHEN** a caller tries to change the game folder or export root during publication for that link
- **THEN** the save returns `SERVICE_UNAVAILABLE` with a path-free message, and the saved link and its audit history do not change
- **AND** a save that only changes the clear policy does not take the export link lease

#### Scenario: Release former claims as part of a relink
- **WHEN** the app relinks from folder A to folder B and another project claims the former destination in A
- **THEN** the former epoch's reservations do not block the new claim, even when the previous slot is cleared or has an unfinished export

#### Scenario: Do not revive ownership when a link returns
- **WHEN** a project links to A, moves to B, and returns to A after a slot in a link nested inside A comes to own an old path holding identical bytes
- **THEN** a retry or clear at the original slot cannot delete or replace the other slot's file
