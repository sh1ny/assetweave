# Agent configuration delta

## Purpose

Register the installed AssetWeave MCP executable with selected agent clients without overwriting their other settings, and repair its path after the installation moves.

## ADDED Requirements

### Requirement: Register the selected clients

The core SHALL accept a project folder, a project UUID, an absolute library and MCP executable path, and one scope per selected client. Each client's entry SHALL be named `assetweave` and pass `--library`, the library path, `--project`, and the project UUID as four arguments. The core SHALL return `written`, `already present`, or `failed` with a path-free reason per client, without stopping the others after a failure.

#### Scenario: Write all four project configs
- **WHEN** the caller selects Claude Code, OMP, Codex, and Antigravity for project-scope registration
- **THEN** the core writes `.mcp.json`, `.omp/mcp.json`, `.codex/config.toml`, and `.agents/mcp_config.json` in the project folder, respectively
- **AND** Claude Code's entry declares `type: stdio`; Codex's `[mcp_servers.assetweave]` sets `startup_timeout_sec` to `20`; both formats decode Windows backslashes, spaces, non-ASCII characters, and apostrophes back to the supplied path
- **AND** the core does not alter any client's approval, trust, or enablement settings

#### Scenario: Stop one client without stopping the rest
- **WHEN** one selected client cannot write its config and another can
- **THEN** the first returns `failed` with a reason and the second returns its own successful result
- **AND** an unselected client's config is unchanged

#### Scenario: Reject invalid launch paths and project IDs
- **WHEN** a shared launch path or the project folder is relative, root-relative, or contains NUL, or the project ID is not a canonical UUID
- **THEN** no config is written and each selected client reports a path-free failure

### Requirement: Register at user scope only by request

The core SHALL write user config only for clients selected at user scope. It SHALL refuse to replace a user-level `assetweave` entry associated with a different project UUID, a different library path, or no identifiable binding. It SHALL report the conflict without paths, without adding another name, and without changing that config.

#### Scenario: Register against the selected user config
- **WHEN** the caller requests user scope and supplies the client's config location
- **THEN** only that client's user config receives the entry, and the next identical request returns `already present`
- **AND** no project config or ignore rule is created for that client

#### Scenario: Keep a global registration for another project
- **WHEN** the user-level `assetweave` entry has another project UUID, points to another library for the same project UUID, or does not show both bindings
- **THEN** the core returns `failed` with a path-free explanation and leaves the user config byte-for-byte unchanged

#### Scenario: Refuse an invalid user config location
- **WHEN** a client's supplied user config path is relative, root-relative, or contains NUL
- **THEN** that client's operation fails with a path-free reason without writing its config, and the other clients report their own outcomes

### Requirement: Preserve unrelated config bytes

The core SHALL validate an existing config and edit only the `assetweave` entry and syntax needed to insert it. The core SHALL preserve unrelated entries and their formatting byte-for-byte, publish each changed file atomically, and leave an already matching config unchanged. Invalid or ambiguous config SHALL remain unchanged.

#### Scenario: Merge and repeat without reformatting
- **WHEN** valid JSON and TOML files contain other servers, unrelated settings, and existing formatting
- **THEN** adding or replacing the AssetWeave entries preserves those settings and their bytes
- **AND** applying the same request again returns `already present` without rewriting either file

#### Scenario: Reject damage and leave the prior bytes intact
- **WHEN** a selected config is invalid or ambiguous, is redirected outside its selected location, or fails before atomic publication
- **THEN** the core reports `failed` and leaves the prior bytes intact
- **AND** it does not leave a partial config at the target path

#### Scenario: Refuse a config changed during the edit
- **WHEN** another writer changes the selected config or creates it where none existed, after the core reads it and before it verifies the source for publication
- **THEN** that client reports `failed`, the other writer's bytes remain at the target, and no staged file remains

#### Scenario: Do not replace a late first write
- **WHEN** another writer creates a previously missing config after the source check and before publication
- **THEN** the core does not replace the new file and reports that client's operation as failed

#### Scenario: Refuse an oversized file
- **WHEN** an input or proposed output for a selected config, `.gitignore`, or note exceeds 4 MiB
- **THEN** that operation reports `failed` with a path-free reason and that file is unchanged

### Requirement: Ignore machine-local project configs by default

The core SHALL add a root-relative `.gitignore` rule for each selected project config unless the caller opts out. It SHALL also add `.assetweave-*.tmp` so Git ignores files left by interrupted publication. It SHALL preserve other rules and SHALL NOT publish a project config if it cannot first ensure both rules exist. It SHALL NOT change the Git index.

#### Scenario: Add only selected project ignore rules
- **WHEN** selected project registrations use the default ignore policy
- **THEN** the core adds only the corresponding root-relative rules and `.assetweave-*.tmp`, once each, without editing existing rules

#### Scenario: Leave ignore handling to the caller
- **WHEN** the caller opts out of ignore rules
- **THEN** registration leaves `.gitignore` unchanged, including any rules the caller already set

#### Scenario: Refuse publication if ignore setup fails
- **WHEN** the requested ignore rule cannot be saved and is not already present
- **THEN** that project config is not written, and clients which do not need that rule still report their own outcomes

### Requirement: Manage the marked agent note

The core SHALL add or remove a note between `<!-- assetweave:begin -->` and `<!-- assetweave:end -->` in the selected `AGENTS.md` or `CLAUDE.md` file. The note SHALL explain that the tools record history, agents never decide, decisions require the human's words in `instruction`, and capture accepts explicitly supplied files. Repeated add and remove requests SHALL leave unchanged files untouched.

#### Scenario: Add and remove a single section
- **WHEN** the caller adds the note to a file with existing instructions and later removes it
- **THEN** only one section is added, and removing it restores the original file bytes, including line endings and any lack of a final newline

#### Scenario: Refuse ambiguous note markers
- **WHEN** the selected note file has unmatched, reversed, or duplicate marker lines
- **THEN** the core reports a failure and does not change the file

#### Scenario: Note file is absent
- **WHEN** the selected note file does not exist
- **THEN** removal reports it unchanged and does not create it, and an add request creates a file that contains only the marked note

### Requirement: Detect and explicitly repair stale executable paths

The core SHALL inspect only supplied registrations and identify stale executable paths without writing. Explicit repair SHALL recheck each registration's project and library binding, change only its stale executable path, and return a per-client result. It SHALL NOT recreate a missing entry or modify an entry that no longer has the supplied binding.

#### Scenario: Inspect and repair after an install move
- **WHEN** a known registration still points to an old install and uses the supplied project and library
- **THEN** inspection reports it as stale with no file change
- **AND** explicit repair changes only the executable path to the current installed executable; unrelated settings, other servers, and the launch arguments are unchanged
- **AND** inspecting again reports the registration as current

#### Scenario: Inspect a missing or invalid registration
- **WHEN** a supplied registration's file or `assetweave` entry is missing, or its config is invalid
- **THEN** inspection reports `missing` or `failed`, respectively, and writes nothing

#### Scenario: Recognize equivalent Windows paths
- **WHEN** the current Windows executable and library paths differ from the config only in case, separator spelling, or a trailing separator
- **THEN** inspection reports `current` and repair does not rewrite the config

#### Scenario: Do not recreate or retarget entries during repair
- **WHEN** registrations are deleted or rebound after inspection and before explicit repair
- **THEN** repair reports the affected registrations as failed without recreating or changing them, and it still repairs other stale registrations with matching bindings
