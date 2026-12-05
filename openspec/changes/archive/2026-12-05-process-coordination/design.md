# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | Desktop window, core host, and MCP startup share the core and its library. |
| T2 State | Yes | The library adds lock files and pending focus requests. |
| T3 Concurrency | Yes | App launches and catalog opens can overlap across processes. |
| T4 Boundaries | Yes | A file request crosses processes and a focus event crosses isolates. |
| T5 Volume | Yes | A burst of app launches can add multiple pending requests. |
| T6 Risk | Yes | Changing the schema under an already-open executable risks incompatible reads and writes. |

TIER: FULL

## Context

- `packages/assetweave_core/lib/src/library.dart:137-173` checks the location and SQLite engine, refuses a missing catalog in a non-empty directory, and probes an existing catalog read-only before opening it read-write. `packages/assetweave_core/lib/src/library.dart:294-331` checks the version and basic schema shape.
- `packages/assetweave_core/lib/src/store/migration.dart:11-27` sets WAL mode and uses `BEGIN EXCLUSIVE` for migration. In normal SQLite WAL mode that transaction excludes other writers, not readers ([SQLite WAL §2.2](https://sqlite.org/wal.html#concurrency)).
- `packages/assetweave_core/lib/src/library_security.dart:16-24` currently returns the path unchecked outside Windows. `packages/assetweave_core/lib/src/library_security.dart:44-77` resolves the existing parent and candidate, checking the effective volume on Windows.
- `apps/assetweave_app/lib/main.dart:17-20` configures and shows the window before the session opens. `apps/assetweave_app/lib/src/core_host.dart:235-248` opens the core in a background isolate and returns the canonical path. `apps/assetweave_app/lib/src/catalog_session.dart:108-116,143-158` reports open errors and currently retries busy opens. The shell's alert and manual retry are in `apps/assetweave_app/lib/src/workbench.dart:562-576`.
- `apps/assetweave_app/windows/runner/flutter_window.cpp:30-37` shows the native window on the first rendered Flutter frame, independently of `apps/assetweave_app/lib/src/windows_window.dart:31-33`.
- `apps/assetweave_mcp/lib/src/server.dart:23-36` attempts one open and keeps serving stdio after an `AssetWeaveError`; tools then receive that error rather than an empty catalog.

## Decisions

### D1: Take desktop ownership before showing the window

- **Choice:** A desktop coordination isolate owns `locks/app.lock` and focus delivery for the lifetime of the window, independently of the catalog host. Keep the lock if the catalog fails to open or the catalog host exits. Try again creates a fresh catalog host, not a second app claim. Do not call `runApp` or `windowManager.show` until startup reports that it can show a window. A contender with a confirmed live owner reports successful handoff or a path-free startup diagnostic and exits without showing a window. A pre-claim refusal still uses the existing alert.
- **Rejected:** Tying the lock to the catalog isolate would release it while the alert is visible or make a respawn contend with its own process. A system-wide token would block different libraries.
- **Reversal cost:** Medium. Desktop versions must agree on per-library ownership.
- **Important:** Yes. Defines which process keeps the window and can retry.
- **Chosen by:** user. The owner approved retaining desktop ownership through the unavailable alert and catalog host restarts, and keeping a confirmed contender's window hidden even if delivery fails.

### D2: Require exclusive SQLite access only for schema changes

- **Choice:** Recheck the catalog under the per-library migration file lock. If the schema still needs work, open a short-lived SQLite connection in exclusive locking mode before its first catalog access. Migrate inside `BEGIN EXCLUSIVE`; close that connection before releasing the file lock. Use an ordinary WAL connection after migration. If another process already has the catalog open, fail with instructions to close the other AssetWeave app or MCP processes and try again.
- **Rejected:** A WAL transaction or a new file lock on its own cannot exclude idle M1 connections. Holding an exclusive connection for normal catalog use would prevent app and MCP sharing.
- **Reversal cost:** Medium. Future migration code must preserve the open and close order.
- **Important:** Yes. Changes how a schema upgrade behaves while another process has the catalog open.
- **Chosen by:** user. An idle M1 connection must block any schema change. This change adds no migration.

### D3: Keep failed opens on the current error surfaces

- **Choice:** Reject unsupported platforms before opening storage. The UI shows the existing unavailable alert on a refusal and leaves reopening to Try again. Remove the busy auto-reopen in `CatalogSession.open` without changing the existing read-refresh recovery for an already-open catalog. The desktop does not show the sync warning at startup; MCP still logs it to stderr.
- **Rejected:** Show a new setup screen, fall back to another location, or reopen after a startup refusal. Those choices can hide the actual failure or preempt the first-run wizard.
- **Reversal cost:** Low. The window and MCP protocol keep their existing controls and response format.
- **Important:** Yes. Defines platform refusal, visible errors, and when each adapter opens again.
- **Chosen by:** user. RT-6, PROF-13, and the archived `library-location` design's D1 establish this behavior.

### D4: Grant foreground permission to the current primary only

- **Choice:** Publish the primary's process ID and Windows process creation identity separately from the empty lock file. Grant foreground permission to that process only when both values match a live process after confirmed lock contention. The owner restores its window if minimized and requests focus through `window_manager`. If identity is not yet published or Windows denies permission, deliver the focus request without a grant.
- **Rejected:** `AllowSetForegroundWindow(ASFW_ANY)` grants permission to unrelated processes. An unvalidated PID can be reused after a crash.
- **Reversal cost:** Medium. The metadata format affects mixed-version handoff.
- **Important:** Yes. Defines the recipient of foreground permission and the on-disk contract.
- **Chosen by:** user. The owner approved a grant to the validated primary only.

### D5: Serve MCP discovery during migration

- **Choice:** Start MCP transport with a single shared library-open result. Initialization and tool listing do not await it. Tool calls use that attempt's result. The open yields to the stdio loop while waiting on coordination. Failed opens stay failed until the client restarts MCP.
- **Rejected:** Blocking initialization for the migration deadline can make the client terminate the server without a tool error. A second open attempt in the same MCP session could change the library behind the session.
- **Reversal cost:** Medium. Clients can discover tools before storage finishes opening.
- **Important:** Yes. Changes the timing of the MCP startup contract.
- **Chosen by:** user. The owner approved discovery during the bounded migration wait without changing the deadline or adding an open retry.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | M2 coordination and open failures | Wizard, capture, or export changes | Low | Yes | User |
| D1 | Desktop ownership | Window-lifetime ownership outside the catalog host | Catalog-host ownership or an extra window | Medium | Yes | User |
| D2 | Schema changes | Migration file lock and exclusive SQLite connection | WAL transaction or a file lock alone | Medium | Yes | User |
| D3 | Open refusal | Existing alert and MCP error | New screen, fallback, or automatic reopen | Low | Yes | User |
| D4 | Foreground permission | Validated primary process only | Global grant or trusting a PID alone | Medium | Yes | User |
| D5 | MCP startup | Discovery during a single open | Wait to initialize or open again | Medium | Yes | User |

## Assumptions

- **A1:** The bundled Windows SQLite VFS must refuse exclusive locking mode while an idle legacy process has the WAL catalog open. Prove it with a real child process and the bundled engine. If it does not hold, stop apply and return D2 to the owner rather than substituting a weaker guarantee. See [SQLite WAL locking rules](https://sqlite.org/walformat.html#how_the_various_locks_are_used).
- **A2:** No frame is presented and no code touches the implicit Flutter view before the app knows whether it can show a window. The runner's `ForceRedraw` makes this a runtime assumption, not a guarantee from delaying `runApp` alone. Prove it against the packaged Windows exe; if the runner shows a contender even once, remove its automatic first-frame show and let the existing window adapter show after the decision. Depends on D1.

## Carried constraints

- **C1:** A migrating process must exclude all existing SQLite connections, including those from M1, before changing the schema, and must release exclusive access before ordinary use. Kind: invariant. Destination: ADR-028.
- **C2:** A launch that confirms an app owner does not show a window; the owner keeps its lock through catalog failures and retries. Kind: invariant. Destination: spec: specs/desktop-workbench/spec.md → Requirement: Keep one desktop instance per library.
- **C3:** Failed desktop startup never presents an empty catalog or automatically reopens. Kind: invariant. Destination: spec: specs/desktop-workbench/spec.md → Requirement: Receive the core library location result.
- **C4:** MCP does not take app ownership or act on a focus request. Kind: invariant. Destination: spec: specs/mcp-stdio/spec.md → Requirement: Share the library without desktop ownership.
- **C5:** Only Windows lock error `ERROR_LOCK_VIOLATION` proves contention. Never truncate, unlink, or break a lock. Kind: invariant. Destination: ADR-028.
- **C6:** Only a consumed, strictly decoded focus request can trigger activation; no `open` or other action is implemented. Kind: deliberate gap. Destination: ADR-028.
- **C7:** The core opens only the selected canonical library and fails closed on non-Windows platforms until their platform checks exist. Kind: invariant. Destination: spec: specs/library-storage/spec.md → Requirement: Fail closed on unsupported platforms or invalid locks.
- **C8:** Pre-M2 packages cannot participate in desktop ownership but do block a schema change while attached to the WAL catalog. Kind: deliberate gap. Destination: ADR-028.
- **C9:** The foreground grant must never target unrelated processes. Kind: invariant. Destination: spec: specs/desktop-workbench/spec.md → Requirement: Keep one desktop instance per library.
- **C10:** Discovery may complete while the one library-open attempt is pending. Kind: invariant. Destination: spec: specs/mcp-stdio/spec.md → Requirement: Handle the core library location result on startup.
- **C11:** The kernel lock alone decides desktop ownership. Neither the empty lock file nor the foreground metadata proves ownership or liveness. Kind: invariant. Destination: ADR-028.
- **C12:** Release any shared guard before acquiring exclusive migration ownership. Close exclusive SQLite before releasing the exclusive file lock. Kind: invariant. Destination: ADR-028.
- **C13:** MCP makes one open attempt for its lifetime. A refusal stays in effect until that process restarts. Kind: invariant. Destination: spec: specs/mcp-stdio/spec.md → Requirement: Share the library without desktop ownership.
- **C14:** A pre-claim refusal does not establish app ownership or create a new lock. Multiple launches can show the existing alert when none claims ownership. Kind: deliberate gap. Destination: spec: specs/desktop-workbench/spec.md → Requirement: Receive the core library location result.
- **C15:** A newer desktop that confirms an older desktop's ownership hands off focus; it does not open or migrate the catalog until the older desktop closes and the newer one is launched again. Kind: deliberate gap. Destination: spec: specs/desktop-workbench/spec.md → Requirement: Keep one desktop instance per library.

## Diagrams (FULL)

T1, modules:

```mermaid
flowchart LR
  Window[Desktop window] --> Host[Desktop core host]
  Window --> Coordination[Desktop coordination isolate]
  Host --> Core[Core library open]
  MCP[MCP startup] --> Core
  Core --> Catalog[(SQLite catalog)]
  Core --> Migration[Migration lock]
  Coordination --> Instance[App lock and focus requests]
```

T2, app startup states:

```mermaid
stateDiagram-v2
  [*] --> Checking
  Checking --> Forwarded: Live app confirmed
  Checking --> Opening: App lock acquired
  Checking --> PreclaimAlert: Refusal before claim
  Opening --> Ready: Catalog and watcher open
  Opening --> OwnedAlert: Refusal; keep app lock
  Ready --> OwnedAlert: Catalog host lost; keep app lock
  OwnedAlert --> Opening: Try again without a new claim
  PreclaimAlert --> Checking: Try again
  Forwarded --> [*]: Exit without showing a window
  Ready --> [*]: Close catalog then release app lock
  OwnedAlert --> [*]: Close catalog host then release app lock
```

T3, migration ownership:

```mermaid
sequenceDiagram
  participant P as Opening process
  participant L as Migration lock
  participant DB as Catalog
  P->>L: Wait if a coordinated migration is active
  P->>DB: Read-only schema probe; close probe
  P->>L: Acquire exclusive lock if migration is needed
  P->>DB: Recheck schema; close probe
  alt Still needs migration
    P->>DB: Open exclusive-locking connection
    P->>DB: Verify, migrate, and commit or refuse
    P->>DB: Close exclusive connection
  end
  P->>L: Release
  P->>DB: Open normal connection; verify schema
```

T4, focus handoff:

```mermaid
flowchart LR
  Duplicate[Contending coordination isolate] --> Grant[Grant only to validated primary]
  Grant --> Request[Publish focus JSON]
  Request --> Reader[Primary removes valid request]
  Reader --> Isolate[Focus event to desktop isolate]
  Isolate --> Window[Restore and request focus]
```

## State & Ownership (FULL)

| State | Owner (sole writer) | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| App ownership | Kernel grants one Windows handle; the desktop coordination isolate retains it | From successful claim until window close, independent of the catalog host | Close the catalog host and watcher before releasing; process death releases it too | Kernel lock; neither the lock file nor the foreground metadata confers ownership |
| Foreground identity | Coordination isolate holding the app lock | Publish before showing the window; delete before releasing the lock | Foreground grant requires a live match of process ID and creation identity | `run/app.json`, checked against a live process handle |
| Migration ownership | Kernel grants one exclusive handle per library for migration and allows shared startup probes | Startup only | Close on every outcome; do not remove the file | Kernel lock |
| Schema and version | Migrator with both locks | Lifetime of the catalog | SQLite rolls back uncommitted changes | Committed SQLite catalog and WAL |
| Focus request | Each contender publishes its own UUID; the app lock owner consumes | Publish through consumption | Rescan for missed events; do not activate unless the request is removed | Final request file |
| Open refusal | Adapter that made the open attempt | Desktop until explicit retry; MCP until process exit | A new attempt replaces it | Path-free core error |

## Failure & Visibility (FULL)

| Component | Fails / dies mid-operation → | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| App lock and request publisher | Invalid state or failed publication is not a successful handoff | No confirmed owner: show the existing alert. Confirmed owner: exit nonzero without a window if delivery fails | Yes, after fixing the reported condition | Desktop alert or path-free startup diagnostic |
| Desktop coordination isolate | Losing the isolate means the window cannot guarantee ownership | End the app rather than keeping an unowned workbench; process exit releases the lock | Yes; focus only, no catalog write | Desktop user |
| Desktop catalog host | Open refusal or host loss does not release desktop ownership | Show the existing alert and keep handling focus requests; Try again starts a catalog host | Yes, on explicit retry | Desktop user |
| Core migrator | Contention or a failed upgrade leaves the old schema; crash recovery discards uncommitted SQL | Close both handles; retry only on a fresh open | Yes, after the other program exits or the fault is fixed | Desktop alert and MCP tool callers |
| MCP startup | The selected library cannot open | Keep discovery running; return the refusal for each tool; restart to reopen | Yes; no tool operation starts | Agent; stderr carries startup diagnostics |

## Resource Bounds (FULL)

| Queue / buffer / cache / transfer | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| App lock | Non-blocking, one lifetime handle per open desktop | Only `ERROR_LOCK_VIOLATION` (33) from locking means another owner. Open and sharing errors fail closed | None | Other launches publish independent focus requests |
| Migration file lock | One handle and one pending attempt loop per opener | Only lock contention waits. A lock timeout or a busy exclusive SQLite connection returns the upgrade refusal | 30 s monotonic deadline from the first acquire attempt | No startup lock is retained after normal open |
| SQLite open | One probe or startup connection per phase | Yield between non-blocking startup attempts on transient SQLite busy when no active migration accounts for it; do not retry an open after returning a refusal | Existing 5 s SQLite busy budget at startup and for ordinary operations; a coordinated migration wait has its own file lock deadline | Ordinary reads and writes keep the current WAL rules |
| Focus file | One file per contender; read at most 257 bytes to enforce a 256-byte cap | Stream entries; consume regular managed files; coalesce focus up to one pending notification until the window accepts it | Directory events plus a 1 s rescan | Disk files scale with simultaneous unconsumed launches; no in-memory list of requests |
| Foreground identity | One file with the same byte cap and one process handle | Invalid or unavailable identity never authorizes a grant | None | Reopened only when a contender needs the identity |
| MCP open result | One shared outcome; no separate queue of calls | The existing JSON-RPC router retains in-flight calls; each awaits the same result and the frame cap is unchanged | The migration file lock deadline bounds the wait, not IPC or machine scheduling | No extra open attempt or copy of the request body |

## Flow & State Gaps (FULL)

- Validate the location and engine before writing. If the catalog is missing next to library content, refuse. For a new or empty library, create `catalog.sqlite` without truncating a concurrent creation; an interrupted empty file remains eligible for bootstrap. Never create coordination files before the catalog file exists or for an unsupported existing catalog.
- Before a desktop read-only probe, try the **existing** app lock without creating a file. If it is held, hand off; if unusable, fail closed. If no app lock exists, probe read-only before creating it. If that first probe meets a coordinated migration that began in the meantime, check the existing app lock again before waiting. A probe detects unsupported catalogs without a writable SQLite open. Once ownership is established, the catalog host always opens the locked canonical location, and retries revalidate that location without claiming again or switching libraries.
- Start the coordination isolate before `runApp` or `windowManager.show`; defer the first Flutter frame until the result and do not touch the implicit view before then. While the catalog opens, the primary may render its existing opening state. If a pre-claim alert's Try again finds a confirmed owner, treat it as a handoff and close that alert window; the process must not open a second catalog window. Stop the catalog host first when closing, then cancel and drain the focus watcher, retire the foreground metadata, and release the app lock.
- Validate the coordination directories and empty lock files without following symlinks or junctions, including an existing migration file used by a same-schema reader. Map lock and file I/O exceptions to fixed `AssetWeaveError` messages at the coordination seam without including paths or native text. A confirmed contender's publication failure becomes a distinct nonzero exit and a fixed diagnostic on stderr when a standard error handle is available. It does not show an open refusal shell.
- Publish `run/app.json` atomically while holding the app lock. It contains `v: 1`, a positive PID other than `ASFW_ANY`, and the Windows process creation identity from `GetProcessTimes`. On clean release retire it before unlocking. If it cannot be retired, close the window and exit the process without voluntarily releasing the lock while the publisher remains alive. A contender reads it only after confirming contention; compare the creation identity with `GetProcessTimes` for a live process and hold the handle through the PID-specific `AllowSetForegroundWindow` call. Do not grant on a missing, invalid, stale, or mismatched record. A grant is advisory; it does not determine ownership or whether to deliver an otherwise valid request.
- Write the focus message to `run/` first and atomically rename it into `run/requests/<uuid>.json`. The publisher removes its own temp file on error. Keep abandoned temps out of the scan; on primary startup prune only regular files older than 24 hours that match the publisher's temporary naming scheme. Never remove a link or a fresh publisher's file. The primary reads one bounded regular request at a time and deletes a managed final file before acting. A failed delete leaves the request pending but never refocuses the window. Oversized, malformed, and unrecognized actions are discarded if the file is a regular managed final file; leave unrelated files, directories, and links untouched. An `open` action never triggers focus. Buffer a focus event received before the native window is ready, then handle it once. The periodic rescan covers missed watch events.
- On a catalog open, an existing migration file lets readers wait asynchronously with a shared startup guard while a migrator is active. When it does not yet exist, a busy probe may discover a first migrator; it then waits on that file. Otherwise preserve the ordinary SQLite startup busy budget with non-blocking attempts that yield between probes or attachments. Hold a shared guard through read-only verification and ordinary WAL attachment. When migration is needed, close the probe and release any shared guard before acquiring the exclusive file lock. Recheck under that lock. If no work remains, close it and attach under a shared guard. Otherwise obtain exclusive SQLite access, verify before and inside the SQL transaction, commit version and schema, close exclusive SQLite, release the exclusive file lock, and attach under a shared guard. Verify exact supported version on the returned normal connection. Use a distinct upgrade refusal for busy exclusive SQLite or migration wait expiry.
- Begin the one MCP open during startup; keep initialization and discovery independent from its pending result. Log location warnings on stderr only. After the transport drains complete requests and stops, await the same open if it is still pending and close any resulting catalog before process exit. Do not start a second open.
- Use a temporary absolute library for every fixture, including alternate path spellings. Synchronize real processes and isolates on ready, release, and focus events; await exit codes before reusing a lock or removing a directory. Real time is a generous hang guard only. Inject one clock per test and pass deadlines, scheduling, platform observations, and synthetic migrations through Dart seams. The tests never read prose or the owner's real library. No executable override is introduced.
- For the two contender scenarios that require no visible window, arm a Win32 visibility observer before launching the packaged app. Record its top-level window show events by contender PID through confirmed process exit. Exercise both a successful focus publication and a confirmed owner's blocked request directory; assert no top-level window was shown in either case. An after-exit window enumeration cannot detect a flash.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why (harm nobody catches / expensive later) | Evidence that would change the call |
|---|---|---|---|
| Kernel app lock and focus requests | Yes | A second workbench or stale ownership after a crash would change launch behavior | Moving to an OS-supported library-specific activation channel |
| Coordination isolate independent of the catalog host | Yes | Closing or replacing a failed catalog host cannot drop window ownership, and Windows location and coordination I/O stay off the UI isolate | An equivalent background ownership mechanism that spans catalog host restarts |
| Migration file lock plus exclusive SQLite access | Yes | Concurrent and legacy openers otherwise can use an incompatible schema | A supported database mechanism with the same cross-version exclusion |
| Foreground identity beside an empty lock | Yes | A background owner may be unable to activate itself and PID reuse could target another program | A reliable OS activation mechanism that identifies the same specific primary without a file |
| PID ownership and heartbeat | No | The kernel knows whether its lock is held | No current need |
| Automatic startup retry or fallback catalog | No | It would hide a refused open or start using a different catalog | An explicit change to RT-6 |
| Session-wide MCP lock | No | It would prevent ordinary app and agent sharing | No current need |

## Risks / Trade-offs

- A package built before M2 does not honor `app.lock`, so it cannot participate in duplicate-window coordination. The SQLite restriction still applies to its live catalog connection during an upgrade.
- Windows can deny a primary-specific foreground grant or focus request. Restore the primary within the operating system's rules rather than giving foreground permission to every process.
- Dart's blocking file lock future does not cancel when a wrapper times out. Use short non-blocking attempts with a monotonic deadline so an abandoned opener cannot acquire the file later.

## ADRs

- **In force, constraining this change:** ADR-004, ADR-005, ADR-010, ADR-016, ADR-017, ADR-025, ADR-026.
- **To record during apply:** ADR-028 extends ADR-004 for SQLite exclusion, desktop lock lifetime, and focus handoff. Update DESIGN §9.1, §9.5, §9.6, and §18.1 without changing future capture or export lock rules.
