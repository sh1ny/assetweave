# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | The core registry connects the catalog, Windows filesystem, config writer inputs, and MCP adapter. |
| T2 State | Yes | A migration adds game links and agent targets to SQLite. |
| T3 Concurrency | Yes | App and MCP connections share the catalog. `packages/assetweave_core/lib/src/mutation/mutation.dart:75-84` serializes writes. |
| T4 Boundaries | Yes | The change adds a catalog schema, typed core methods, and an MCP result. |
| T5 Volume | Yes | Each catalog project can have a link, with up to four agent targets per link. |
| T6 Risk | Yes | A wrong game folder can direct future config writes or exports to someone else's project. |

TIER: FULL

## Context

- `packages/assetweave_core/lib/src/library.dart:133,279-298,396-416` registers migrations and opens the upgraded catalog after the exclusive migration connection closes. `DESIGN.md:1317-1325,1344-1354` defines the game-project row, audit target, and migration policy.
- `packages/assetweave_core/lib/src/mutation/mutation.dart:75-84,102-124` checks revisions before incrementing the watermark and commits each snapshot with the domain mutation. The registry adds an opt-in no-op result before the clock update. `packages/assetweave_core/lib/src/catalog_store.dart:68-81` shows the read-transaction pattern for a consistent catalog snapshot.
- `packages/assetweave_core/lib/src/windows_library_probe.dart:29-72,196-259` queries Windows volume types and directory entries, resolves folders, and compares Windows paths by segment boundary and ordinal case. `packages/assetweave_core/lib/src/library_security.dart:32-84` checks whether a drive is fixed and inspects a requested leaf before resolving its parent. The registry uses the same fixed-volume and leaf checks without the library's other location rules.
- `packages/assetweave_core/lib/src/agent_config/agent_config.dart:40-75,125-172,174-234` takes one scope per client, returns an outcome per client, inspects only the supplied targets, and rechecks the binding before repair. The registry will read the user-scope path through an internal accessor in `agent_config.dart`, where the private field lives. The config writer's public inputs and file behavior remain unchanged.
- `apps/assetweave_mcp/bin/assetweave_mcp.dart:60-81` validates and currently discards the project ID. `apps/assetweave_mcp/lib/src/transport.dart:85-101,115-126` registers operations with their own evidence flags and awaits their results before enveloping them. `DESIGN.md:1816-1820` defines the additive `workspace_info` tool.

## Decisions

### D1: Check the saved folder and relink only on request

- **Choice:** Inspect the selected folder and export root without writes. Accept ordinary drive-letter paths on fixed local volumes, subject to the 32,760 UTF-16 code unit limit. Check locality before and after resolution. Refuse any reparse point at the game-folder leaf, including a cloud placeholder. Allow ordinary folders in sync roots and resolve linked parents. Do not request hydration. Keep disconnected links on status reads. An explicit relink that omits the export root keeps and revalidates the saved root. Recognize Godot 4 via `config_version=5`, treat Godot 3 as generic, and refuse `.godot` export directories.
- **Rejected:** Search for candidates by game name after a move, or accept network paths. A second checkout can have the same name and layout, and an unavailable share could block MCP on the OS network timeout.
- **Reversal cost:** Medium. The wizard and M4 export will use the saved path as the link's destination.
- **Important:** Yes. Defines disconnected status and changes that need user action.
- **Chosen by:** user, item 341 and design review rounds 1, 3, and 4.

### D2: Give each canonical folder one project per library

- **Choice:** Keep the `game_projects` row with a stable link ID and its own revision. Refuse overlap with the library. Check for an identical canonical game folder inside the same immediate transaction as the save. Use Windows ordinal path equality, not SQLite's ASCII `NOCASE`. Return the claiming project ID without a path on duplicate-folder conflicts. Allow distinct nested game roots and leave cross-project export-overlap checks to M4. A claim stays with its project until relinked; M2 has no unlink or transfer.
- **Rejected:** Allow two projects to share a game folder, so project-scope MCP files and later exports could have competing owners. An unlink operation would also need rules for targets and eventual export records, which are outside this change.
- **Reversal cost:** Medium. Supporting multiple owners would require new config and export ownership rules.
- **Important:** Yes. Defines the persistent ownership rule.
- **Chosen by:** user, item 341 and design review rounds 1, 3, and 4. ROADMAP Appendix A records the M4 export check in `godot-export`.

### D3: Save known-good agent targets beside the link

- **Choice:** Store at most one successful registration target per link and client in a child table. The caller submits every successful target from one config-writer call in one audited save at the original link revision. A stale revision rejects the entire batch. Project scope stores no path and uses the link's current root. User scope stores the resolved config path. Neither stores an executable path. A changed batch advances the link revision once. The wizard supplies the current executable and library path when it invokes the writer. This change does not add a startup check.
- **Rejected:** Save attempted registrations or resolve a user profile again at repair time. Either approach can send the writer to files that the user never configured.
- **Reversal cost:** Medium. Later setups have to read the same targets after an upgrade.
- **Important:** Yes. Defines what gets checked and where.
- **Chosen by:** user, item 341 and the first design review decision.

### D4: Keep `workspace_info` read-only and path-free

- **Choice:** Report a null binding when `--project` was omitted, `NOT_FOUND` for an unknown valid project, or the real project record with null game information if unlinked. Report `res://art/` for the default Godot export root and `art/` for a plain folder. Put the existing untrusted-evidence suffix on `workspace_info` because it returns project notes and a file-derived game name. Bound that display name as specified, with the folder name as the fallback. The core owns the result and strict empty input contract. The console supplies the launch binding and its implementation version. Other tools continue to require explicit IDs.
- **Rejected:** Treat unknown bindings as unbound. The agent would not know that the saved config names a project that no longer exists.
- **Reversal cost:** Medium. Agents will rely on the distinction and result shape.
- **Important:** Yes. Defines the public MCP contract.
- **Chosen by:** user, item 341 and the first design review decision.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | Core and MCP only; wizard owns header and startup repair | Add app UI now | Low | Yes | User |
| D1 | Connection | Check fixed local paths; refuse any reparse-point leaf; preserve an omitted export root on relink | Search for replacement folders, hydrate placeholders, or reset the root | Medium | Yes | User |
| D2 | Ownership | One project per canonical folder; identify its claimant; reject library overlap; relink only | Competing config owners, nesting the library, or unlink | Medium | Yes | User |
| D3 | Repair targets | Save a setup run's successful targets at one link revision | Save clients separately or record failed attempts | Medium | Yes | User |
| D4 | MCP binding | Unknown ID returns `NOT_FOUND`; keep notes and warn about untrusted text | Treat unknown IDs as unbound or omit notes | Medium | Yes | User |

## Assumptions

- **A1:** On Windows, resolving a direct folder path will yield the same long path for the long and 8.3 spellings where 8.3 names are enabled. Prove ordinal equality and segment boundaries with case, separators, and canonicalization tests; the binding logic does not rely on every test volume providing an 8.3 alias. Depends on D2.

## Carried constraints

- **C1:** A folder check cannot change a link, search for it, or remove it. Kind: invariant. Destination: spec: specs/game-project-registry/spec.md → Requirement: Report a disconnected saved path without changing it.
- **C2:** A canonical game folder cannot have two owners in a library. Kind: invariant. Destination: spec: specs/game-project-registry/spec.md → Requirement: Link an existing project to one game folder.
- **C3:** Saved agent targets refer only to successful registrations. The writer keeps authority over the target file and rechecks its binding. Kind: invariant. Destination: spec: specs/game-project-registry/spec.md → Requirement: Keep successful agent config targets for repair.
- **C4:** The launch ID cannot become a default or an authorization check for other MCP tools. Kind: invariant. Destination: spec: specs/mcp-stdio/spec.md → Requirement: Report the launched workspace without changing it.
- **C5:** Registry validation is a status and configuration check. It cannot authorize a later filesystem write. Kind: invariant. Destination: `GameProjectRegistry` doc comment in `packages/assetweave_core/lib/src/game_project_registry.dart`.
- **C6:** A selected export root must stay below the game folder, must not redirect through a reparse point, and may not be a `.godot` folder. Kind: invariant. Destination: spec: specs/game-project-registry/spec.md → Requirement: Confine the export root to the game folder.
- **C7:** Successful targets from one writer call save together at the link revision used for registration. Any change to that revision makes the batch stale. Kind: invariant. Destination: spec: specs/game-project-registry/spec.md → Requirement: Keep successful agent config targets for repair.
- **C8:** Check the selected game-folder leaf before resolving linked parents. Refuse any leaf reparse point, including a cloud placeholder; do not hydrate it. Reject any canonical overlap with the library. Kind: invariant. Destination: spec: specs/game-project-registry/spec.md → Requirement: Resolve linked parents without accepting a linked leaf.
- **C9:** The registry permits distinct nested game roots. Kind: deliberate gap. Destination: ADR-030.
- **C10:** Only relinking the first project releases its claim to a game folder. No unlink or transfer operation ships in M2. Kind: deliberate gap. Destination: spec: specs/game-project-registry/spec.md → Requirement: Link an existing project to one game folder.
- **C11:** Both the requested and canonical paths must be ordinary fixed-local Windows drive-letter paths. Kind: invariant. Destination: spec: specs/game-project-registry/spec.md → Requirement: Keep the game folder on a fixed local volume.
- **C12:** A relink that omits its export root keeps and revalidates the saved root. Kind: invariant. Destination: spec: specs/game-project-registry/spec.md → Requirement: Confine the export root to the game folder.

## Diagrams (FULL)

T1, modules and calls:

```mermaid
flowchart LR
  Wizard[Later wizard] --> Core[Core registry]
  MCP[MCP workspace_info] --> Core
  Core --> SQLite[SQLite catalog]
  Core --> Windows[Windows folder inspection]
  Wizard --> Writer[Existing agent config writer]
```

T2, observed connection state:

```mermaid
stateDiagram-v2
  [*] --> Unlinked
  Unlinked --> Connected: save link
  Connected --> Disconnected: saved folder fails check
  Disconnected --> Connected: same path available or explicit relink
```

T3, two writers claim the same folder:

```mermaid
sequenceDiagram
  participant A as First caller
  participant DB as Catalog
  participant B as Second caller
  A->>DB: begin immediate, check revision and folder owner
  B->>DB: begin immediate waits
  A->>DB: commit link and audit
  DB-->>B: enter transaction and read canonical owner
  DB-->>B: conflict; rollback
```

T4, the read crosses the database and filesystem without a write:

```mermaid
flowchart LR
  Launch[Launch project ID] --> Snapshot[Read project, link and catalog metadata]
  Snapshot --> Probe[Check saved folder after releasing snapshot]
  Probe --> Result[Return path-free workspace result]
```

## State & Ownership (FULL)

| State | Owner (sole writer) | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Game links | Core registry via the mutation engine | Library lifetime | Explicit save changes the link revision | `game_projects` |
| Successful agent targets | Core registry via the mutation engine | Game-link lifetime | A successful registration can replace the same client target | `game_project_agent_targets`, keyed by link ID and stable client key |
| Connection status | Filesystem probe on demand | One observation | Read the saved path again | Windows filesystem, not SQLite |
| Launch binding and implementation version | MCP adapter | Console process | Restart with the intended arguments or executable | Parsed options and MCP implementation identity |

## Failure & Visibility (FULL)

| Component | Fails / dies mid-operation | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| SQLite migration | Migration runner rolls back; a catalog already in use may refuse the upgrade | Close the older owners and reopen | Yes | App or MCP caller gets the usual library error |
| Link or target mutation | No partial catalog or audit write survives rollback | Reload the record and retry with its revision | Yes, after reconciling changes; an exact repeat at the current revision writes nothing | Core caller gets a conflict or storage error |
| Folder probe | New link validation fails; an existing link reports disconnected | Restore the saved path or select the new folder and relink | Yes, the probe is read-only | Wizard caller or `workspace_info` |
| Wizard file and target writes | The wizard may stop after publishing a config but before saving its target | On resume, repeat registration; `alreadyPresent` is sufficient to save the target | Yes; the writer still checks bindings on later repair | Wizard caller; no partial success is claimed by the registry |
| MCP | A library refusal or unknown binding produces a tool error | Restart after correcting the library or launch binding | Yes | MCP client; initialization remains independent |

## Resource Bounds (FULL)

| Queue / buffer / cache / transfer | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Folder and export probes | One leaf check and resolution for a selected game root, and one component walk for a saved or export path; paths are limited to 32,760 UTF-16 code units | Refuse an oversized or non-local path before probing and reject a non-local result after resolution | No recursive scan, retries, or wait queue | Independent of total projects and files |
| Godot marker | Read at most 4 MiB plus one byte from the selected root's regular `project.godot` | Refuse an unreadable or oversized marker; do not infer a plain folder from a failed read | No parser wait, retries, or background queue | One marker per preview or explicit save, none on a status read |
| Game display name | At most 200 UTF-16 code units | Fall back from an invalid Godot name to the folder name, shortened at a Unicode code point boundary if needed | None | One name per link |
| Folder uniqueness check | Stream canonical roots inside the write transaction with constant working memory | Compare one candidate at a time; stop on first match | Existing SQLite write-lock wait; no additional retry | O(number of links) only when claiming or changing a game root |
| Repair targets | At most one record per each of the four clients per game link | The target for a client is replaced, not appended | Existing SQLite write-lock wait | Read all targets in bounded pages ordered by link ID and client, without touching their files |
| MCP request/result | Existing stdio input size; no workspace arguments, one metadata result and at most one bound project | Reject extra arguments | Existing startup outcome, no new queue or timeout | Independent of library size |

## Flow & State Gaps (FULL)

- Use one new numbered Dart SQL migration. Leave prior migrations unchanged. Add the expected v4 tables to the existing catalog shape check. A unique project foreign key and `(game_project_id, client)` primary key back up the core rules. Add guard triggers for `game_projects.id`, `game_projects.project_id`, and both target key columns (ADR-012). The canonical folder check uses the Windows ordinal comparison on roots under an immediate transaction; normal reads are keyed by project ID.
- The registry offers read-only folder/export preview, an explicit link save with an expected revision or a create-only expectation, a current link plus connection status read, and a way to save and page successful targets. Use ADR-024 keyset cursors between pages. The batch save takes the request's `Map<AgentClient, AgentConfigScope>` and the `Map<AgentClient, AgentConfigResult>` returned by that call. An internal accessor in `agent_config.dart`, not exported by the package, returns the private user-scope path. Store stable client names and null versus a resolved absolute user path, not executable or library paths.
- Validate inputs before the mutation. Check expected revision before duplicate ownership. After the revision check and before advancing the clock, the mutation engine calls an optional callback with the checked snapshot. If it returns an unchanged record, commit the transaction without a domain write or an audit event. Existing callers omit the callback and follow the current write path. Filesystem validation runs outside the SQLite write lock. The writer and future export code check paths again when they use them.
- Check the requested game-folder leaf before resolving its path. Reject canonical overlap with the library in either direction under Windows case rules. A preview accepts a selected absolute export folder or a game-relative root. For an absolute selection, derive the relative path under the requested or canonical game folder, then validate it from the canonical game folder. Save forward-slash relative components. Reject raw traversal, device namespaces, reserved names, and alternate data stream syntax. Check each component below the game folder for reparse points. Allow a missing export component below a checked existing ancestor, without creating anything. When an update omits the root, read the saved root at the caller's expected revision and validate it at the proposed folder. Recheck that revision under the write lock before committing.
- Inspect only the bounded marker in the selected root. A recognized Godot 4 marker reads `config/name` from `[application]`, not from a comment or another section. A link records the detected engine and name at save time. Status reads walk the saved canonical path without following a reparse point. This avoids following a parent that was replaced after the save, including one that redirects to a network share. Restoring a safe directory at the saved path reconnects it. The registry does not track directory IDs, marker fingerprints, filesystem events, or retries. New links store the `keep` clear policy; this change adds no clear-policy control.
- Read catalog metadata, bound project, and game link from one SQLite snapshot for `workspace_info`. Release it before the live folder probe and then serialize only the summary. Keep host arguments out of the tool input. Share the console's implementation version between initialization and this tool. No registration path appears in the MCP serializer.
- Return a conflict when the link revision changes after the caller writes the configs, before saving any targets. On retry the caller reconciles against the current folder rather than resubmitting a stale batch. Skip failures within a writer result. Reject an invalid successful target without saving the rest. If no target changes at the current revision, the batch writes nothing.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why | Evidence that would change the call |
|---|---|---|---|
| Transactional ownership and revision check | Yes | Two processes can otherwise select the same folder or lose a concurrent relink. | A different persistence model that enforces both rules. |
| Unchanged result before the audit clock | Yes | Retrying a completed save must not append another audit event when the revision and values still match. Run the check inside the same transaction. | A caller workflow that can prove an identical retry is unnecessary. |
| Bounded folder and marker inspection | Yes | A selected folder may contain links or a large marker file. | A new supported engine or a larger legitimate marker fixture. |
| Saved repair targets | Yes | Startup cannot infer which user profile or client the person chose. | A replacement agent writer that owns the durable targets itself. |
| Search for moves, identity tracking, or background folder watch | No | Status reads notice a missing path and the user can relink it without guessing which copy is theirs. | A requirement to recognize replacement at an occupied path or to notify immediately. |
| Export directory creation, config repair at startup, and UI wiring | No | Those operations belong to the separate wizard and export changes. | Their own approved design and implementation. |

## Risks / Trade-offs

- A folder can change after validation. The registry does not publish files and never uses a successful preview as authority to write later.
- Registry and config commits cannot be one transaction. Resuming the wizard rechecks the config and records only successful targets.
- Two different libraries may point to the same folder. This change serializes ownership in one catalog, not across libraries. Agent config repair still checks both project and library bindings.

## ADRs

- **In force, constraining this change:** ADR-003, ADR-004, ADR-005, ADR-008, ADR-010, ADR-012, ADR-016, ADR-021, ADR-024, ADR-025, ADR-026, and ADR-028.
- **To record during apply:** Record the registry's folder ownership and repair-target decisions in ADR-030 in DESIGN.md. Update §3 and §4 to place both registry tables under the core registry and restrict the export writer to export records. Update the schema and §18.2. Keep the existing capture description exceptions and say that `workspace_info` carries the untrusted-evidence suffix. Pin `exportRoot` in its table row to `res://<root>/` for Godot and `<root>/` for other folders. Do not copy the M4 export check out of ROADMAP or change any earlier ADR.
