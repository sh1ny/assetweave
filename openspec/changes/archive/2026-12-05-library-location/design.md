# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | Core storage, the desktop host, and MCP startup share the location check. |
| T2 State | No | The check adds no persistent state or cache. |
| T3 Concurrency | Yes | The desktop reports the result from its existing background isolate. |
| T4 Boundaries | Yes | Win32 volume and registry APIs, the core open result, and the isolate handshake. |
| T5 Volume | Yes | Registry work scales with the number of registered providers and roots. |
| T6 Risk | Yes | A catalog opened in a forbidden location can lose data. |

TIER: FULL

## Context

`LibraryRef.resolve` picks a path and fails on an invalid selected source (`packages/assetweave_core/lib/src/library.dart:76-108`). `Library.open` checks SQLite and creates the directory before opening the catalog (`packages/assetweave_core/lib/src/library.dart:129-141`). `AssetWeave.open` calls that method (`packages/assetweave_core/lib/src/asset_weave.dart:11-23`). This change must check the location before both kinds of IO.

The desktop opens the core in a spawned isolate (`apps/assetweave_app/lib/src/core_host.dart:135-147,235-243`). The local host currently returns the requested path (`apps/assetweave_app/lib/src/core_host.dart:51-62`), which the app uses for settings (`apps/assetweave_app/lib/src/catalog_session.dart:84-104`). Open errors already reach the project panel without dropping into the empty state (`apps/assetweave_app/lib/src/catalog_session.dart:108-115`, `apps/assetweave_app/lib/src/workbench.dart:562-576`). The MCP process opens core before `serveStdio` and preserves errors for tool calls (`apps/assetweave_mcp/bin/assetweave_mcp.dart:43-63`). `serveStdio` owns stdin and stdout (`apps/assetweave_mcp/lib/src/transport.dart:19-35`).

## Decisions

### D1: Check once in core before opening

- **Choice:** Add a read-only `LibrarySecurity` check for a `LibraryRef`. It returns an accepted canonical path and an optional path-free warning, or throws an `AssetWeaveError` with a path-free reason. `Library.open` checks before opening SQLite or writing. A wizard preview can call the same check, but an open always checks again. Pass the accepted path to SQLite, the desktop host, and settings. The desktop receives refusal reasons through its existing error handling; it does not receive startup warnings. The first-run wizard will show warnings when it checks a location. MCP logs the warning on stderr before it starts serving.
- **Rejected:** Rely on a check in a picker or on a cached result. MCP and core users can open a library without running the picker, and the folder or sync configuration may change between preview and open.
- **Reversal cost:** Low. The window and MCP protocol have no new messages or controls; the core and its hosts can change together.
- **Important:** Yes. Defines the shared check and which adapters receive the result.
- **Chosen by:** user. The task calls for one check reported to both adapters and excludes new wizard work.

### D2: Check the requested and effective Windows location

- **Choice:** Use Windows drive-absolute syntax, with lexical normalization for separators and dot segments. Refuse UNC, device namespaces, and invalid path components before probing. Check the drive type before resolving directories so a mapped share is rejected without opening it. Resolve the parent and then the candidate directory if it exists. For a directory not yet created, use the resolved parent and validated final component. Check the resolved volume and its root, including mounted volumes, with Win32. Compare both the requested and effective paths with the known sync and install roots, including their resolved names where applicable. Compare full directory components with Windows case-insensitive semantics.
- **Install layout:** Match the running executable's basename against `AssetWeave.exe` or `assetweave-mcp.exe`, ignoring case. Protect the matched executable's directory. If `assetweave-mcp.exe` is under a directory named `bin` whose parent is named `mcp` (also ignoring case), protect the parent of `mcp` too. A Dart SDK or test runner does not have either executable name. Non-Windows behavior does not change here; PROF-13 belongs to process coordination (`ROADMAP.md:231`).
- **Cannot resolve:** The accepted path must be a drive-letter path. Strip the Win32 extended prefix from a resolved drive-letter path; do not strip a UNC prefix and then use it. If the effective local volume has no drive-letter path, refuse without opening the catalog.
- **Rejected:** Use a case-sensitive string prefix or check only the supplied drive letter. That can refuse a sibling or accept a directory reached through a junction or volume mount point.
- **Reversal cost:** Low. The policy sits in one core module and the tests can supply volume and registry observations without changing the machine.
- **Important:** Yes. Decides which Windows locations qualify. The rules are set by DESIGN §9.3 and ADR-010; the implementation checks the actual directory where AssetWeave writes.
- **Chosen by:** user. DESIGN §9.3 and the roadmap require canonicalization, a fixed drive, and protection through the ZIP root.

### D3: Keep known roots when registry discovery is incomplete

- **Choice:** Check the three OneDrive environment variables and enumerate `HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\SyncRootManager`. Read the provider `UserSyncRoots` directory values. A missing manager key, no registered roots, or a provider without `UserSyncRoots` does not itself mean a read failed. Check the lexical location first. Do not resolve raw UNC or non-fixed-drive roots. A registry read error other than a missing key, an unreadable value, or an unreadable fixed-local sync root makes discovery incomplete. Keep each known match, even if a different root cannot be read. Warn only on an otherwise accepted location. Do not retry or edit the registry.
- **Rejected:** Refuse every location on a registry read failure or ignore every root from a partial enumeration. The first breaks ADR-010 and the second opens known synced folders.
- **Reversal cost:** Low. Failure is a property of the location result, not a settings value or a wire change.
- **Important:** Yes. Determines what happens if Windows cannot report every registered root.
- **Chosen by:** user. ADR-010 requires warning rather than refusal when the sync roots cannot be read.

### D4: Test probes and startup without executable hooks

- **Choice:** Keep Windows operations behind a core-internal probe with drive/volume classification, directory resolution, and registry iteration. The production library opener uses the real probe; core tests pass observations directly to the check and exercise the real opener against temporary folders. Supply executable path and environment as Dart values to the check. Test desktop startup through its real core isolate and session, without a new injection point now that the desktop does not receive warnings. Move MCP startup into an importable function with Dart ports for opening the core, writing diagnostics, and serving stdio. Test warning delivery there with a permitted temporary library and a startup result carrying the warning. Also start the real console with `OneDrive` pointing to a temporary directory to test a refused location end to end.
- **Rejected:** An executable flag or environment variable that overrides a drive probe or registry outcome. The shipped entry points always use the real probe.
- **Reversal cost:** Low. These seams do not change the command line, settings, or protocol.
- **Important:** Yes. A shipping probe bypass would weaken the location rules.
- **Chosen by:** user. The owner approved Dart-only injection and real child-process coverage for sync refusals.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | Location rules and existing adapters | Wizard or locks in the same change | Low | Yes | User |
| D1 | Where to check | Core at open | Picker-only or cached decisions | Low | Yes | User |
| D2 | Location identity | Canonical Windows path and effective volume | Lexical prefix or drive-letter only | Low | Yes | User |
| D3 | Incomplete discovery | Refuse known roots, otherwise warn | Fail every open or discard known roots | Low | Yes | User |
| D4 | Verification | Dart inputs and real console refusal | Shipping probe override | Low | Yes | User |

## Assumptions

None.

## Carried constraints

- **C1:** Validate at every open before creating directories or opening SQLite. Preview results do not authorize a later open. Kind: invariant. Destination: spec: specs/library-storage/spec.md → Requirement: Check the Windows library location before opening.
- **C2:** Do not read ACLs or write a DACL. Kind: rejected alternative. Destination: ADR 010.
- **C3:** Incomplete sync discovery permits only an otherwise accepted location and never clears a known root. Kind: invariant. Destination: spec: specs/library-storage/spec.md → Requirement: Check Windows sync roots.
- **C4:** Only stdout carries MCP protocol frames. Startup warnings do not enter tool results. Kind: invariant. Destination: spec: specs/mcp-stdio/spec.md → Requirement: Handle the core library location result on startup.
- **C5:** Do not treat a failed open as an empty catalog. The desktop uses its existing unavailable state. Kind: invariant. Destination: spec: specs/desktop-workbench/spec.md → Requirement: Receive the core library location result.
- **C6:** M3 owns the content policy. Its at-open root reparse check must inspect the requested path before canonicalization so a junction is not hidden. Kind: deliberate gap. Destination: ADR 010.

## Diagrams (FULL)

T1, modules:

```mermaid
flowchart LR
  Desktop[Desktop core host] --> Open[Core open]
  MCP[MCP startup] --> Open
  Open --> Check[Core location check]
  Check --> Windows[Windows volume and registry]
  Open --> SQLite[SQLite]
```

T3, startup ordering:

```mermaid
sequenceDiagram
  participant UI as Desktop UI isolate
  participant Host as Core isolate
  UI->>Host: Open selected library
  Host->>Host: Check location, then open catalog
  Host-->>UI: Canonical path or refusal
  UI->>UI: Read settings only after successful open
```

T4, the shared result:

```mermaid
flowchart TD
  Ref[Selected absolute path] --> Validate[Location check]
  Validate -->|Permitted| Path[Canonical directory and optional warning]
  Validate -->|Refused| Error[SERVICE_UNAVAILABLE with path-free reason]
  Path --> Catalog[Open catalog]
  Error --> Stop[No writes, no fallback]
```

## State & Ownership (FULL)

| State | Owner | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Drive, directory and sync-root facts | Windows and the launch environment | One check | Read again at next check | OS and process environment |
| Accepted path and optional warning | Core open | One open connection | Rebuilt at reopen | Core's accepted location result |

## Failure & Visibility (FULL)

| Module | Failure | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Location check | Refused path or unreadable directory | Choose a permitted location | Yes; check has no writes | App unavailable alert; MCP tool error |
| Sync discovery | Partial or failed read | Keep known roots; report incomplete discovery on acceptance | Yes; no automatic retry | MCP stderr; first-run wizard once implemented |
| Existing storage open | Accepted path but catalog open fails | Existing storage handling | Unchanged | Existing app and MCP errors |
| Desktop host | Exits before completing open | Existing host-lost handling | Unchanged | App unavailable alert |

## Resource Bounds (FULL)

| Work | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Path resolution | Candidate, immediate parent, effective volume, and install path. No directory listing or ACL walk. | Unreadable candidate or parent fails the check. | No added timeout. | Work does not scale with the library size. |
| Sync-root enumeration | One pass; read one provider/root value at a time, checking against the candidate. Keep a match or incomplete-read flag, not a cached root list. | Stop on a proven match; on other read failures retain findings and warn if the location is accepted. | No added timeout. | Work grows with registered roots, not with the contents of synced folders. |
| Root resolution | Only resolve fixed-local roots, at most once per root. | Check lexical matches even if resolution is skipped or fails; mark discovery incomplete on an unreadable fixed-local sync root. | No added timeout. | At most one root resolution is in flight. |

## Flow & State Gaps (FULL)

Validation reads Windows state at open; it does not reserve a path. Using the canonical path for the rest of the open avoids reusing the supplied alias. This does not protect against a concurrent replacement of the accepted directory by another local process. No location check mutates state, so an interrupted check needs no recovery. SQLite opening and later coordination keep their existing responsibilities.

The portable ZIP root comes from the executable layout (`tool/release.dart:127-140`). Keep the existing output formats and resolution priority. The first-run wizard can show the warning returned by the shared check; this change adds no warning screen, ACL notice, or setup write.

The location check already supplies path-free `SERVICE_UNAVAILABLE` for a forbidden location. Process coordination reuses that refusal and separately handles the missing or unsupported library states listed in its roadmap row (`ROADMAP.md:231`).

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why | Evidence that would change the call |
|---|---|---|---|
| Canonical path and effective volume | Yes | An alias or mount can redirect an otherwise safe-looking path. | None while rules apply to the location being opened. |
| Read-only registry discovery | Yes | OneDrive environment variables do not identify all providers. | A supported Windows discovery API with equivalent sync roots and failure semantics. |
| Cached result or automatic retry | No | The next open should see the current OS state; a refusal or warning is already reported. | A measured setup delay with a defined invalidation rule. |
| ACL, content-link checks, and locks | No | ADR-010 drops ACL work; other roadmap changes own content paths and locks. | A roadmap or ADR change. |

## Risks / Trade-offs

Windows may follow an existing directory alias to a remote target during canonicalization, so an unavailable target can delay startup before the check refuses it. This change does not add a per-operation timeout or a reparse-point walk. Registry access can fail without identifying the missed providers. A warning does not mean the path is definitely unsynced.

## ADRs

- **In force, constraining this change:** ADR-001 (no server), ADR-004 (cross-process coordination), ADR-005 (MCP transport boundary), ADR-010 (location rules), ADR-016 (background core isolate), ADR-017 (Windows-first Darksail scope).
- **Recorded with this design:** Clarify the requested-root reparse check in DESIGN §9.4 and ADR-010. Do not add a requested-path field to the accepted location result or implement M3 checks in this change.
