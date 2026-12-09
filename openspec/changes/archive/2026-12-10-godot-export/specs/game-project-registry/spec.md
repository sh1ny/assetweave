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
- **WHEN** the app submits a stale link revision to save either the current clear policy or a different one
- **THEN** the core returns `CONFLICT` and records no change to the link, its audit history, or any game file

### Requirement: Serialize clear-policy changes with exports

An actual policy change SHALL take the same nonblocking exclusive link lease as a destination change, before opening the write transaction. The core SHALL check the link revision again in the transaction. Saving the current policy against the current revision is a no-op and SHALL NOT take a lease.

#### Scenario: Do not change the clear policy during export
- **WHEN** another process holds the shared link lease while a clear is paused before file removal, and a caller tries to change the policy at the current revision
- **THEN** the save returns `SERVICE_UNAVAILABLE` with the busy classification and changes neither the saved policy, the audit history, nor a game file
- **AND** an identical save at the current revision remains an audit-free no-op, and after the clear releases the lease the caller can save a new policy without touching the game files
- **AND** when resumed, the clear finishes under the policy it read

### Requirement: Protect active exports when updating a game link

Changing the game folder SHALL retire the former location's claims in the same audited save and SHALL NOT use its export records as ownership at the new location. Returning to a former folder SHALL NOT revive retired ownership. Changing only the root SHALL preserve ownership so a successful export can clean up old unmodified files inside the still-linked game folder. A link save SHALL NOT move or delete game files.

#### Scenario: Relink without adopting previous exports
- **WHEN** the app relinks a project to a different game folder containing a file with the same relative path as a previously exported file
- **THEN** the new file is not treated as an export of that slot solely because its relative path matches
- **AND** saving the link does not touch either file

#### Scenario: Do not redirect a running export
- **WHEN** a caller tries to change the game folder or export root during publication for that link
- **THEN** the save returns `SERVICE_UNAVAILABLE` with a path-free message, and the saved link and its audit history do not change

#### Scenario: Release former claims as part of a relink
- **WHEN** the app relinks from folder A to folder B and another project claims the former destination in A
- **THEN** the former epoch's reservations do not block the new claim, even when the previous slot is cleared or has an unfinished export

#### Scenario: Do not revive ownership when a link returns
- **WHEN** a project links to A, moves to B, and returns to A after a slot in a link nested inside A comes to own an old path holding identical bytes
- **THEN** a retry or clear at the original slot cannot delete or replace the other slot's file
