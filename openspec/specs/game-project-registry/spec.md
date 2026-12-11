# game-project-registry Specification

## Purpose
Keep each project's game folder and export root in the library. Give the app saved agent config targets for checking and repairing registrations after an install move.

## Requirements

### Requirement: Inspect a game folder before linking it

The core SHALL inspect game folders without writing. It SHALL classify `project.godot` with `config_version=5` as `godot`, otherwise `generic`. It SHALL read the Godot name only from `[application]` `config/name`, with a folder-name fallback. The core SHALL refuse an unreadable marker or one over 4 MiB. Display names SHALL be at most 200 UTF-16 code units and contain no control characters.

#### Scenario: Inspect Godot 4 and plain folders
- **WHEN** the caller inspects a folder with a Godot 4 marker and an application name, a Godot 4 folder without a name, a Godot 3 folder, and a folder without a marker
- **THEN** the first two report `godot`, using the application name when present and the folder name otherwise
- **AND** the other two report `generic` with their folder names, and the inspection writes nothing

#### Scenario: Refuse unsafe or missing game folders
- **WHEN** the caller selects a relative path, a path longer than 32,760 UTF-16 code units, a missing folder, a file, or an unreadable folder
- **THEN** the core returns a path-free validation error and writes nothing

#### Scenario: Do not guess the engine when the marker cannot be read
- **WHEN** `project.godot` is unreadable, a reparse point, not a regular file, or larger than 4 MiB
- **THEN** the core returns a path-free validation error, does not classify the folder as generic, and writes nothing

#### Scenario: Use a folder name for a broken Godot name
- **WHEN** a recognized Godot marker has a name that cannot be parsed, contains control characters, or exceeds the name limit
- **THEN** the engine remains `godot` and the core returns the folder name within the same display-name limit

### Requirement: Keep the game folder on a fixed local volume

The core SHALL accept only ordinary absolute Windows drive-letter paths up to 32,760 UTF-16 code units for the game folder. It SHALL refuse UNC paths, mapped network drives, device namespace paths, and any non-fixed volume. The requested and resolved game folders SHALL both meet this rule.

#### Scenario: Accept a fixed local game folder
- **WHEN** the caller selects an existing game folder with an ordinary fixed-local drive-letter path
- **THEN** the core can preview its canonical path without writing to it

#### Scenario: Refuse unsafe path forms and volumes
- **WHEN** the caller selects a UNC path, mapped network path, device namespace path, non-fixed volume, or a path whose canonical folder is not on a fixed local volume
- **THEN** the core returns a path-free validation error and writes nothing

### Requirement: Resolve linked parents without accepting a linked leaf

The core SHALL refuse any reparse point at the selected game folder itself before resolution, including a cloud placeholder, with a specific path-free reason. It SHALL allow ordinary folders under sync roots and allow linked parents after resolution. It SHALL NOT hydrate a placeholder. It SHALL refuse a game folder equal to, inside, or containing the library, including an alternate spelling or a path through a linked parent.

#### Scenario: Resolve a permitted linked parent
- **WHEN** a caller selects a plain game folder under a junction that resolves outside the library
- **THEN** the core accepts it and returns its canonical path without writing to it

#### Scenario: Refuse a linked leaf or library overlap
- **WHEN** the selection is itself a junction, symlink, or cloud placeholder, or its canonical path equals, contains, or is inside the library
- **THEN** the core returns a path-free validation error that distinguishes a reparse point from an overlapping library, and writes nothing

### Requirement: Confine the export root to the game folder

The core SHALL save a nonempty relative export root below the game folder, defaulting to `art` for a new link. A relink that omits it SHALL preserve and revalidate the saved root. Inputs SHALL be relative paths without `res://` or absolute folder selections. The core SHALL allow missing subdirectories without creating them. It SHALL refuse escapes, traversal, Windows device names, reparse points, file components, and `.godot` directories.

#### Scenario: Use a new or existing safe export folder
- **WHEN** the caller previews an export root that exists or that would need creation inside the game folder
- **THEN** the core returns the relative root and whether it exists without creating it
- **AND** creating a link with no chosen root stores `art` without creating that folder

#### Scenario: Convert an absolute export selection to a relative root
- **WHEN** the caller selects an absolute export folder below the canonical game folder or below the requested path through a linked parent
- **THEN** the core returns the same relative export root for both selections

#### Scenario: Refuse unsafe export folders
- **WHEN** a caller supplies the game root itself, an absolute folder outside the game folder, `res://art`, a path whose joined length exceeds 32,760 UTF-16 code units, a traversal component, a reserved Windows name, a reparse point, a file component, or `.GODOT` or a path below it
- **THEN** the core returns a path-free validation error and neither changes the saved link nor creates a directory

### Requirement: Link an existing project to one game folder

The core SHALL keep at most one game link per AssetWeave project and at most one link per canonical game folder within the library. An explicit update SHALL match the link revision. Each changed link SHALL commit with its audit event and watermark advance. Retrying the identical save at the current revision SHALL leave it unchanged. The core SHALL NOT create an AssetWeave project as a side effect of linking.

#### Scenario: Save and read an audited link
- **WHEN** a caller links an existing project and opens the library again
- **THEN** the linked project, game folder, engine, name, and export root are unchanged, and the clear policy defaults to `keep`
- **AND** the first save advances the watermark by one and records one `game-project` audit event with the caller's actor
- **AND** retrying an identical save at the current revision leaves the revision and watermark unchanged

#### Scenario: Refuse a stale update or duplicate canonical folder
- **WHEN** a caller saves an older revision, or a second project attempts to claim the same canonical folder through a different Windows spelling
- **THEN** the core returns `CONFLICT` and leaves the existing link, history, and watermark unchanged
- **AND** the duplicate-folder error identifies the claiming project as `current.projectId` without including a folder path

#### Scenario: Do not replace an existing link with a create-only save
- **WHEN** the caller requests a new link for a project that already has one
- **THEN** the core returns `CONFLICT` with the current link and writes nothing

#### Scenario: Refuse a missing project
- **WHEN** a caller tries to link a valid project ID that does not exist
- **THEN** the core returns `NOT_FOUND` and creates neither a project nor a link

#### Scenario: Keep a wrong claim until the first project relinks
- **WHEN** one project already claims a folder that another project needs
- **THEN** the second claim returns `CONFLICT` with the claiming project ID until the first project is explicitly relinked to another folder
- **AND** M2 provides no unlink or transfer operation

### Requirement: Report a disconnected saved path without changing it

The core SHALL check the saved game folder when asked for its connection status. An absent, unsafe, or unreadable folder SHALL report disconnected without removing or changing the link. The core SHALL NOT search for a replacement. An explicit relink SHALL validate the new folder and export root, keep the same link ID, and use the normal revision check.

#### Scenario: Notice a move and relink explicitly
- **WHEN** the saved folder is renamed away while the library is open
- **THEN** the next status read reports disconnected and preserves the link and watermark
- **AND** an explicit relink to the new folder at the current revision makes the same link report connected, advances its revision by one, and records one audit event

#### Scenario: Preserve and revalidate an omitted export root on relink
- **WHEN** a caller relinks without passing a root and the link has a custom root
- **THEN** the core keeps the custom root when it is safe under the new folder
- **AND** if the saved root is unsafe under the new folder, the core refuses the relink without changing the saved link

#### Scenario: Restore a saved folder or reject an unsafe replacement
- **WHEN** the saved folder is restored as a readable, permitted directory
- **THEN** the next read reports connected without a write
- **AND** when a file or reparse point replaces the saved folder, the next read reports disconnected without a write

#### Scenario: Notice redirection of a saved canonical path
- **WHEN** a junction replaces a parent of the saved canonical path and points to a different directory containing the same game folder name
- **THEN** the next status read reports disconnected and preserves the saved path, revision, and watermark

### Requirement: Keep successful agent config targets for repair

The core SHALL save only `written` and `alreadyPresent` targets from one config-writer call in one audited batch at the expected link revision. A changed batch SHALL advance the revision once. The result SHALL be the current link. Each project and client SHALL have at most one target. Project scope SHALL follow the game folder; user scope SHALL keep the resolved config path. The registry SHALL NOT store executable paths, scan for targets, or write configs.

#### Scenario: Read saved targets after relinking
- **WHEN** the caller saves successful project- and user-scope targets from one writer call, relinks the game folder, and reopens the library
- **THEN** the targets for `AgentConfigWriter` use the new game folder for project scope and the same absolute config path for user scope
- **AND** the changed batch returns the link at the next revision, and an identical repeat returns the same link without changing the revision or watermark

#### Scenario: Ignore failed targets and reject invalid batches
- **WHEN** a batch contains a failed registration, an invalid successful user-scope path, or a target for a project without a game link
- **THEN** the core skips the failed registration without replacing its prior target, returns `INVALID_REQUEST` for the invalid path, or returns `NOT_FOUND` for the unlinked project, respectively
- **AND** an error writes no targets and leaves the watermark unchanged

#### Scenario: Reject a target batch after relinking
- **WHEN** the caller created the configs at an older link revision and submits the successful targets after the link revision changes
- **THEN** the core returns `CONFLICT` and records none of the batch

#### Scenario: Repair only a saved, matching registration after an install move
- **WHEN** the caller reads the stored targets and passes them to the existing writer with a new MCP executable path
- **THEN** inspection reports a matching old config as stale without writing
- **AND** explicit repair changes only the executable in the matching saved config, leaving unrecorded or rebound configs unchanged

#### Scenario: Continue reading saved targets across pages
- **WHEN** the caller requests a page smaller than the saved target count and continues with its cursor
- **THEN** the caller can read each target once in link ID and client order, and the final page has no continuation cursor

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
