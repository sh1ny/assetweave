# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | A core file writer sits between the future onboarding caller and four client formats and locations. |
| T2 State | Yes | Agent config, `.gitignore`, and marked notes persist outside the library. |
| T3 Concurrency | Yes | File operations are asynchronous, and a client or editor can change a config while AssetWeave stages an edit. |
| T4 Boundaries | Yes | Typed core interface; JSON, TOML, and text files; existing MCP launch arguments. |
| T5 Volume | Yes | Existing client configs and project notes have no app-imposed size limit. |
| T6 Risk | Yes | Reformatting or replacing the wrong file can lose settings, and checking in generated configs exposes machine-local paths. |

TIER: FULL

## Context

- The console already accepts `--library` and validates a `--project` UUID without using it to supply tool inputs (`apps/assetweave_mcp/bin/assetweave_mcp.dart:59-68`, `openspec/specs/mcp-stdio/spec.md:64-67`).
- The release contains `mcp/bin/assetweave-mcp.exe` (`tool/release.dart:138-139`, `DESIGN.md:2119-2125`). The caller supplies the installed executable as an absolute path; config writing does not open the library or run the executable.
- `LibraryRef` requires an absolute path and an explicit path takes precedence (`packages/assetweave_core/lib/src/library.dart:66-91`). The desktop host runs library work in an isolate (`apps/assetweave_app/lib/src/core_host.dart:135-147`). Neither the host nor the MCP transport changes here.

## Decisions

### D1: Validate the whole file and edit source spans

- **Choice:** Decode the complete document before editing, identify the AssetWeave entry by its decoded keys, and change only its source ranges. For JSON, keep the original indentation, newlines, and member order around the edit. For TOML, use `toml` 0.18.0 for the grammar and map builder, and `petitparser` 7.0.2 for source tokens. Handle quoted and dotted keys, inline tables, multiline values and child tables as syntax, not as matching lines of text. Validate the candidate document before publication.
  Keep user settings inside the AssetWeave entry too. Registration changes the launcher and incompatible transport fields only. An existing Codex startup timeout stays; the writer adds 20 seconds when it is absent.
  Each client gets `command` and `args`. Claude Code gets `type = stdio`; OMP keeps the field optional and gets `stdio` if it already declares a transport. Antigravity uses the documented command entry without a non-stdio `type`. JSON writers remove `url`, `serverUrl`, `httpUrl`, `sseUrl`, `headers`, `headersHelper`, `auth`, `authProviderType`, and `oauth` from this entry.
  Codex removes `url`, `auth`, `bearer_token_env_var`, `http_headers`, `env_http_headers`, `http_headers_helper`, `http_headers_helper_env_vars`, `oauth`, `oauth_resource`, and `scopes`. The [Codex schema](https://github.com/openai/codex/blob/main/codex-rs/core/config.schema.json) accepts `startup_timeout_sec` and `startup_timeout_ms`; either one counts as an existing timeout.
  Keep an existing UTF-8 BOM and line endings in every edited file. Quote TOML paths as basic strings so a path like `O'Brien` does not break the file.
- **Rejected:** Decode and serialize the document or regenerate the AssetWeave entry. Both can lose settings or comments the user added.
- **Reversal cost:** Low. Config formats and behavior stay the same if the parser changes.
- **Important:** Yes. Users keep unrelated entries and their formatting; invalid inputs stay in place.
- **Chosen by:** user (ROADMAP Appendix A, DESIGN §19.2, and the decision on PR #17).

### D2: Publish each file independently

- **Choice:** Stage changes as `.assetweave-<random>.tmp` in the destination directory, then flush and close. Recheck the full prior bytes immediately before replacing an existing target. For a target absent at read time, publish without replacement so a late creation cannot be overwritten. Use a test callback at publication to reproduce both races without timers. Refuse unsafe path components and symlinks or reparse points below the selected base. Publish the target and staging ignore rules before writing the project config.
  Before writing any staged content, confirm the stage and an existing target have the same owner and DACL, including inheritance protection. Refuse replacement if these cannot be verified or if a file has more than one hard link, as in capture-core's `readContentFile`. Recheck the target owner, link count, DACL, and bytes before the same-directory rename.
- **Rejected:** Truncate in place, or undo successful writes when a different client fails. The former can destroy a config on interruption; the latter can erase a concurrent edit and contradicts independent outcomes.
- **Reversal cost:** Low. The caller only relies on each completed file and its result.
- **Important:** Yes. Sets failure isolation and the protection against losing config bytes or writing unignored paths.
- **Chosen by:** user (atomic publication, independent outcomes, ignore by default); staging order follows from those constraints.

### D3: Receive explicit user config targets

- **Choice:** The caller supplies one target per client in a map keyed by client. It supplies a resolved user config path only for clients selected at user scope. There is no dual-scope selection, and tests never discover a real home. DESIGN §19.2 lists the documented default paths and records which agent owns profile and home overrides.
- **Rejected:** Search the live environment or invoke the clients to discover targets. The caller may use a different profile and the core does not need to start processes to edit a documented file.
- **Reversal cost:** Low. A later adapter can resolve the user's actual client profile without changing the merge.
- **Important:** Yes. Bounds the core contract and when it may write user config.
- **Chosen by:** user (explicit user-scope selection and temporary test homes); explicit resolved path is how the core receives that selection.

### D4: Support only Windows agent configuration in M2

- **Choice:** Refuse registration, inspection, repair, and note edits on other platforms before touching files. Preserve an existing Windows file's DACL without changing library permission rules.
- **Rejected:** Ship POSIX edits without a permission-preserving publisher, or add and test a POSIX publisher during the Windows milestone.
- **Reversal cost:** Low. A later platform can implement equivalent file safeguards behind the config file interface.
- **Important:** Yes. Defines supported platforms and prevents exposing settings in existing files.
- **Chosen by:** user (PR #17).

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Repair wiring | Core detection and explicit repair | Startup, CLI, or new registration state | Low | Yes | User |
| S2 | Name | `assetweave` in both scopes | Project suffix in user scope | Medium | Yes | User |
| S3 | Antigravity | Documented workspace file | Global command for project scope | Low | Yes | User |
| D1 | Merge | Update launcher fields in place | Serialize the entire entry or document | Low | Yes | User |
| D2 | Publication | Atomic per file, preserve DACL | Truncate or roll back other clients | Low | Yes | User |
| D3 | User target | Caller supplies resolved path | Search or launch agent clients | Low | Yes | User |
| D4 | Platform | Windows only | Unverified POSIX writes | Low | Yes | User |

## Assumptions

- **A1:** The core does not probe whether a client has approved, trusted, or enabled an entry. The existing app has no client hooks in the isolated host (`apps/assetweave_app/lib/src/core_host.dart:20-28`), and the M2 walkthrough checks actual discovery later. No file write depends on approval state.
- **A2:** `toml` 0.18.0 and `petitparser` 7.0.2 are core dependencies (`packages/assetweave_core/pubspec.yaml:9-18`). They expose grammar tokens and source bounds. The focused merge tests exercise quoted and dotted keys, multiline values and inline tables. Release notices enumerate the MCP package's dependency graph and read each dependency's license (`tool/release.dart:413-437,468-474`), so the runtime dependencies need no separate hard-coded notice.

## Carried constraints

- **C1:** User-scope entries keep their names and never change to another project or library binding. Kind: invariant. Destination: spec: specs/agent-configuration/spec.md → Requirement: Register at user scope only by request.
- **C2:** Inspection never writes; repair requires the supplied binding and only updates the executable path. Repair leaves Git rules alone. Kind: invariant. Destination: spec: specs/agent-configuration/spec.md → Requirement: Detect and explicitly repair stale executable paths.
- **C3:** The future wizard/registry own target enumeration and startup wiring; the core does not retain registrations. Kind: deliberate gap. Destination: doc comment: `packages/assetweave_core/lib/src/agent_config/agent_config.dart` `AgentConfigWriter`.
- **C4:** Copy unrelated bytes; refuse observable intervening edits and never replace a newly created destination. Keep the existing file's DACL throughout staging and replacement. Refuse if the stage has a different owner or the target has multiple hard links. Kind: invariant. Destination: spec: specs/agent-configuration/spec.md → Requirement: Preserve unrelated config bytes.
- **C5:** Ignore the selected project config and crash-left staging files by default. Kind: invariant. Destination: spec: specs/agent-configuration/spec.md → Requirement: Ignore machine-local project configs by default.
- **C6:** Approval, trust, and enablement remain with each client. Kind: invariant. Destination: spec: specs/agent-configuration/spec.md → Requirement: Register the selected clients.
- **C7:** The writer refuses platforms without its file safeguards. Kind: invariant. Destination: spec: specs/agent-configuration/spec.md → Requirement: Limit agent configuration to Windows.

## Diagrams

### T1: Caller and file formats

```mermaid
flowchart LR
  C[Onboarding caller] --> W[Core config writer]
  W --> J[Claude Code / OMP / Antigravity JSON]
  W --> T[Codex TOML]
  W --> N[Project ignore file and notes]
```

### T2: Known registration during inspection

```mermaid
stateDiagram-v2
  [*] --> Inspect
  Inspect --> Missing: no entry
  Inspect --> Failed: invalid file or wrong binding
  Inspect --> Current: executable matches
  Inspect --> Stale: executable differs
  Stale --> Inspect: explicit repair rechecks the file
```

### T3: Publish a changed project config

```mermaid
sequenceDiagram
  participant Core
  participant Config
  participant Ignore
  Core->>Config: Read and prepare edit
  Core->>Ignore: Confirm or publish required root rule
  Core->>Config: Stage and flush new bytes
  Core->>Config: Recheck source and rename in place
  Config-->>Core: Return outcome
```

### T4: Launch handoff

```mermaid
flowchart LR
  R[Absolute executable, LibraryRef and project UUID] --> W[Config writer]
  W --> F[One native client config]
  F --> A[Agent approval and loader]
  A --> X[Bundled executable with four arguments]
  X --> S[MCP stdio]
```

## State & ownership

| State | Owner | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| `assetweave` entry | Core edits launch fields and removes incompatible transport fields. The user and client own remaining options | Until edited or removed | The caller rechecks and can repair | Client-selected config |
| Other config, ignore rules and note text | User and client, apart from AssetWeave ignore lines and marked sections | Until changed by their owner | No regeneration by AssetWeave | Existing files |
| Current desired launch values | Caller | One request | Supply values from the current install and selected project | Request |
| Staged bytes | One file update | Until publication, failure or process exit | Closed and removed on handled failure; a crash before publication can leave `.assetweave-<random>.tmp` in the destination directory. The default project ignore rule covers it | Destination file, never the temporary copy |

## Failure & visibility

| Component | Failure | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Config reader/editor | Bad syntax, ambiguous entry, unavailable path, wrong project or library in user scope | Leave input unchanged; correct the file, permissions, or selection | Yes | Caller receives the affected client's reason without config text or paths |
| File publisher | Owner differs from the stage; target has more than one hard link; owner, link count, DACL or bytes changed at recheck; cannot read, apply, or confirm permissions; flush or rename fails | Prior file stays in place. Remove staged file on handled failure. Correct the file's owner, links, or permissions before retrying | Yes | Caller receives the affected client's reason |
| Project ignore writer | File cannot be updated | Do not publish dependent config; continue with unaffected clients | Yes | Caller receives the affected client's reason |
| Note writer | Markers do not identify one section | Leave contents unchanged | Yes, after fixing markers | Caller receives the note file's outcome separately |

## Resource bounds

| Work | Bound | At the bound | Timeout | At 10× / 100× |
|---|---|---|---|---|
| Agent, inspection and note operations | One file at a time; four clients per supplied project, one selected note per note operation | No worker queue | No timer; filesystem result controls the outcome | More projects are separate calls, not one buffered batch |
| Source and candidate | Limit each file to 4 MiB before parsing or publication. Work is proportional to the text at that path | Report the affected file as too large without replacing it | None | A larger unrelated file is never read. An oversized selected file is refused |

## Flow & state gaps

- A matching config is not rewritten. Registration appends a missing ignore rule if it does not appear after the last line in root `.gitignore` that starts with an unescaped `!`. If config publication then fails, keep the rules rather than rolling them back over a hand edit.
- The publisher rechecks its snapshot before publication. No-replace publication protects a destination that did not exist. Replacing an existing file cannot guarantee compare-and-swap against a writer that changes it after the check. No cross-file transaction or retry loop.
- Repair matches `--library` and `--project` against the request and changes only `command`. A current entry, removal or changed binding is handled without recreating the entry or undoing an intervening edit. Repair does not update `.gitignore`.
- For Windows paths, compare case-insensitively after normalizing separators and removing a trailing separator other than the root. Do not resolve the old executable; it can be absent after a move.
- Add the note at the end of the file. If the existing text had no final newline, add a separator but no final newline after the end marker; removing that final section can remove its separator and restore the original bytes. Keep the note text in core code so tests do not read prose.
- A restart reads the published destination, never the staged bytes. Inspection does not load or enumerate saved registrations.

## Mechanism ledger

| Mechanism | Built? | Why | Evidence that would change the call |
|---|---|---|---|
| Grammar-aware edits | Yes | Comments and strings can look like headers or keys; source spans keep other servers untouched | A dependency that exposes both parsed paths and lossless edits would replace local span handling |
| Source snapshot recheck | Yes | An edit made between read and staging should not be lost silently | A supported filesystem compare-and-replace could close the remaining external-writer race |
| Temp file and atomic rename | Yes | A failed write must not damage the prior config | None while configs are user-editable files |
| DACL check on the stage | Yes | Only a stage with the original permissions can hold the edited text | None |
| Ignore ordering after negations | Yes | The root rules should apply even when an existing negation follows a prior rule | None |
| Process-wide writer lock | No | This change has no live app wiring or recurring jobs; agent clients and editors would not take AssetWeave's lock | Multiple AssetWeave instances routinely writing the same user config would justify a cooperating lock |
| Registration store or startup scan | No | The registry and wizard own which targets to supply | The next M2 changes implement the agreed caller |

## Risks / trade-offs

- Adding a root `.gitignore` rule does not untrack files. The writer does not run Git, inspect the index, or inspect nested `.gitignore` files, which can override root rules. The caller must check tracking and nested overrides before committing.
- Replacement keeps the owner and DACL. It does not copy other file metadata, such as attributes or alternate data streams.
- A crash can leave a staging file that Git does not ignore if the caller opted out or removed the staging rule. Repair does not restore that rule.
- Codex only loads project config for trusted projects. Claude Code can require approval, and OMP can disable project config. Writing a file never changes those settings. Antigravity documents that an already running same-name entry can keep its name; do not install both scopes for the same client as if this were a scope migration.
- A user-scope entry is visible outside the project. Its stable name can register one bound project per client, as the owner chose; a second project can use project scope without changing the user entry.
- Claude Code's user config also holds client state. If it exceeds the file limit, the writer refuses it. If the client later overwrites the entry after `written`, inspection reports it missing. The core does not retry.

## ADRs

- **In force:** ADR-021 sets the four supported clients, ADR-001 keeps the runtime stdio-only, and ADR-010 leaves library ACL handling unchanged.
- **Recorded in DESIGN:** No new ADR. §19.1/19.2 give the documented Antigravity paths and the default user-scope paths. §19.2 assigns saved targets to `game-project-registry` and startup repair to `first-run-wizard`. It records the Windows-only contract and refuses replacement if the DACL cannot be preserved, the owner differs, or the file has multiple hard links. It names uncopied metadata, retained settings, removed remote fields, the timeout default, ignore ordering, and repair leaving Git rules alone. §9.4 limits the no-ACL policy to the library. ADR-021's historical pointer stays. The owner authorized changing only the M2 order in ROADMAP.
