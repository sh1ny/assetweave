# Tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| desktop-setup → Enter and leave setup without unrequested writes | Finish without a game | `apps/assetweave_app/test/setup_startup_test.dart` | completes the no-game draft without a project in `refuses a switch while work is active` | green |
| desktop-setup → Enter and leave setup without unrequested writes | Quit or discard before confirmation | `apps/assetweave_app/test/setup_workbench_test.dart` | quits or cancels an unapplied draft without writes | green |
| desktop-setup → Enter and leave setup without unrequested writes | Switch explicitly in a rerun | `apps/assetweave_app/test/setup_startup_test.dart` | swaps sessions without carrying old drafts or notices | green |
| desktop-setup → Enter and leave setup without unrequested writes | Do not switch during active work | `apps/assetweave_app/test/setup_startup_test.dart` | refuses a switch while work is active | green |
| desktop-setup → Enter and leave setup without unrequested writes | Keep setup when another window owns the selection | `apps/assetweave_app/test/setup_startup_test.dart` | keeps the current selection on ownership handoff | green |
| desktop-setup → Enter and leave setup without unrequested writes | Open a library without a setup record | `apps/assetweave_app/test/setup_startup_test.dart` | opens a legacy or override library without a draft | green |
| desktop-setup → Enter and leave setup without unrequested writes | Preserve bad settings | `apps/assetweave_app/test/preferences_test.dart` and `workbench_test.dart` | leaves malformed or invalid setup settings unchanged; explains how to recover invalid settings without replacing them | green |
| desktop-setup → Preview and commit a library selection | Create or adopt a permitted library | `apps/assetweave_app/test/setup_startup_test.dart` | does not open a catalog or write a pointer before acceptance; creates an override library only on explicit confirmation | green |
| desktop-setup → Preview and commit a library selection | Keep the environment override authoritative | `apps/assetweave_app/test/setup_startup_test.dart` and `setup_workbench_test.dart` | creates an override library only on explicit confirmation and never switches to a different folder; shows the locked override choice and relaunch guidance | green |
| desktop-setup → Preview and commit a library selection | Do not create a missing override directory | `apps/assetweave_app/test/setup_startup_test.dart`, `setup_workbench_test.dart`, and `packages/assetweave_core/test/library_test.dart` | refuses a missing override directory before and after preview; the core requires the folder to remain present at open | green |
| desktop-setup → Preview and commit a library selection | Reopen the library this window already owns | `apps/assetweave_app/test/setup_startup_test.dart` | reopens the selected library using its existing lease | green |
| desktop-setup → Preview and commit a library selection | Refuse unsafe or occupied locations | `packages/assetweave_core/test/library_location_test.dart` and packaged walkthrough | refuses unsafe paths; rejects an occupied selection without writing a pointer | green |
| desktop-setup → Preview and commit a library selection | Warn only for incomplete sync detection | `packages/assetweave_core/test/library_location_test.dart` and packaged walkthrough | identifies a complete or incomplete sync check without guessing; incomplete discovery warns with Create library still available | green |
| desktop-setup → Preview and commit a library selection | Preview an older or unsupported catalog | `packages/assetweave_core/test/library_test.dart` | counts an older catalog without upgrading and refuses an unsupported catalog | green |
| desktop-setup → Preview and commit a library selection | Recover after pointer publication fails | `apps/assetweave_app/test/setup_startup_test.dart` | leaves the old pointer and retries adoption after a failed publish | green |
| desktop-setup → Resume an accepted library's setup | Return after quitting with a draft | `apps/assetweave_app/test/setup_startup_test.dart` | reopens at the accepted library's saved Game step in `does not open a catalog or write a pointer before acceptance` | green |
| desktop-setup → Resume an accepted library's setup | Resume after an interrupted Finish | `apps/assetweave_app/test/setup_finish_test.dart` | resumes first run and rerun after project or link commit | green |
| desktop-setup → Resume an accepted library's setup | Start over after a partial Finish | `apps/assetweave_app/test/setup_finish_test.dart` | starts over with the already created project | green |
| desktop-setup → Resume an accepted library's setup | Discard a rerun after a partial Finish | `apps/assetweave_app/test/setup_startup_test.dart` and `setup_workbench_test.dart` | does not resume a discarded rerun after Start over; Discard writes nothing and its confirmation says that previously saved work stays and does not say nothing was applied | green |
| desktop-setup → Choose a game connection and export root | Preview a game and an export root | `packages/assetweave_core/test/game_project_paths_test.dart` and packaged walkthrough | detects Godot 4 and names generic folders; shows `res://art/` and accepts `res://art-alt/` | green |
| desktop-setup → Choose a game connection and export root | Refuse an invalid folder | `packages/assetweave_core/test/game_project_paths_test.dart` and packaged walkthrough | refuses unsafe game and export paths, including a `.godot` pick in the app | green |
| desktop-setup → Choose a game connection and export root | Offer recovery for conflicts and missing projects | `apps/assetweave_app/test/setup_finish_test.dart` | keeps the draft after duplicate, stale and missing project failures | green |
| desktop-setup → Choose a game connection and export root | Open a rerun for the selected project | `apps/assetweave_app/test/setup_startup_test.dart` | prefills the selected project for a revision-checked relink | green |
| desktop-setup → Apply setup and report file outcomes | Finish and open the workbench | `apps/assetweave_app/test/setup_workbench_test.dart` | opens the linked project with its heading focused and configured clients | green |
| desktop-setup → Apply setup and report file outcomes | Report and retry a failed config file | `apps/assetweave_app/test/setup_finish_test.dart` | retries a failed config without repeating successful work | green |
| desktop-setup → Apply setup and report file outcomes | Resume after the agent targets were saved | `apps/assetweave_app/test/setup_finish_test.dart` | recognizes a committed target batch without writing it again | green |
| desktop-setup → Apply setup and report file outcomes | Keep registrations when a client is deselected | `apps/assetweave_app/test/setup_finish_test.dart` | leaves a deselected client and repair target alone | green |
| desktop-setup → Apply setup and report file outcomes | Refuse agent setup for a missing bundled executable | `apps/assetweave_app/test/setup_finish_test.dart` | writes no agent files without the bundled executable | green |
| desktop-setup → Navigate setup by keyboard and assistive technology | Visit an earlier step | `apps/assetweave_app/test/setup_workbench_test.dart` | navigates the visited rail and three regions by keyboard | green |
| desktop-setup → Navigate setup by keyboard and assistive technology | Block an incomplete step without losing focus | `apps/assetweave_app/test/setup_workbench_test.dart` | keeps the blocked primary and quit confirmation accessible | green |
| desktop-workbench → Receive the core library location result | Refuse a forbidden path on desktop startup | `apps/assetweave_app/test/core_host_test.dart` | reports a forbidden location as unavailable | green |
| desktop-workbench → Receive the core library location result | Use the canonical path for desktop startup | `apps/assetweave_app/test/core_host_test.dart` | opens the desktop catalog at the canonical location | green |
| desktop-workbench → Receive the core library location result | Retry after an upgrade blocker exits | `apps/assetweave_app/test/desktop_coordination_test.dart` | A refused upgrade can reopen only on Check again | green |
| desktop-workbench → Receive the core library location result | Do not substitute an empty catalog | `apps/assetweave_app/test/setup_startup_test.dart` | refuses a missing saved catalog without falling back | green |
| desktop-workbench → Receive the core library location result | Repeat an open that fails before ownership | `apps/assetweave_app/test/desktop_coordination_test.dart` | Pre-claim refusals never create ownership | green |
| desktop-workbench → Receive the core library location result | Keep workbench context while unavailable | `apps/assetweave_app/test/workbench_test.dart` and `setup_startup_test.dart` | shows the load alert rather than an empty catalog; reopens the selected library using its existing lease | green |
| desktop-workbench → Receive the core library location result | Recover an unavailable environment-selected library | `apps/assetweave_app/test/setup_workbench_test.dart` and `setup_startup_test.dart` | shows how to recover an unavailable override; Check again retries that path, not the pointer | green |
| desktop-workbench → Show the read-only library check at startup | Show and reopen a counts-only notice | `apps/assetweave_app/test/capture_workbench_test.dart` | reopens counts-only startup findings with 0 damaged / 1 damaged | green |
| desktop-workbench → Show the read-only library check at startup | Keep a slow, clean or failed scan from blocking capture | `apps/assetweave_app/test/capture_workbench_test.dart` | can capture during a pending check and shows no clean notice / neutral failure | green |
| desktop-workbench → Show the read-only library check at startup | Check a switched library | `apps/assetweave_app/test/setup_startup_test.dart` | swaps sessions without carrying old drafts or notices | green |
| desktop-workbench → Show the selected project's game connection | Show a connected project | `apps/assetweave_app/test/setup_workbench_test.dart` | opens the linked project with its heading focused and configured clients | green |
| desktop-workbench → Show the selected project's game connection | Start a connection | `apps/assetweave_app/test/setup_workbench_test.dart` | opens Game project from an unlinked chip and discards its draft | green |
| desktop-workbench → Show the selected project's game connection | Notice a moved game folder | `apps/assetweave_app/test/setup_startup_test.dart` | prefills the selected project for a revision-checked relink | green |
| desktop-workbench → Offer explicit repair for stale agent registrations | Repair a moved installation | `apps/assetweave_app/test/setup_repair_test.dart` | repairs only the command in a stale saved registration | green |
| desktop-workbench → Offer explicit repair for stale agent registrations | Dismiss or repair after a target changed | `apps/assetweave_app/test/setup_repair_test.dart` | dismisses without writing and rechecks missing or rebound files | green |
| desktop-workbench → Offer explicit repair for stale agent registrations | Refuse repair for a missing bundled executable | `apps/assetweave_app/test/setup_repair_test.dart` | does not offer or write a repair without a usable executable | green |
| library-storage → Resolve the library path | Overrides and fallback | `packages/assetweave_core/test/library_test.dart` | resolves explicit, environment, pointer and default in order | green |
| library-storage → Resolve the library path | Unreadable or invalid pointer | `packages/assetweave_core/test/library_test.dart` | rejects invalid or unreadable pointers without opening the default | green |
| library-storage → Resolve the library path | Explicit or environment path is relative | `packages/assetweave_core/test/library_test.dart` | rejects relative explicit and environment paths | green |
| library-storage → Resolve the library path | Do not recreate a saved library | `packages/assetweave_core/test/library_test.dart` and `apps/assetweave_mcp/test/stdio_test.dart` | refuses missing pointer and owned catalogs; does not create an environment-selected MCP catalog | green |
| library-storage → Report structured library location checks | Identify a qualified location and incomplete sync discovery | `packages/assetweave_core/test/library_location_test.dart` | identifies a complete or incomplete sync check without guessing | green |
| library-storage → Report structured library location checks | Identify the failed check without inferring later results | `packages/assetweave_core/test/library_location_test.dart` | identifies a failed rule without asserting unchecked outcomes | green |
| mcp-stdio → Open the selected library for the agent | Select a library by explicit path or environment | `apps/assetweave_mcp/test/stdio_test.dart` | selects an explicit library ahead of the environment | green |
| mcp-stdio → Open the selected library for the agent | Refuse unsafe startup paths without writing | `apps/assetweave_mcp/test/stdio_test.dart` | refuses relative paths and missing parents without writing | green |
| mcp-stdio → Open the selected library for the agent | Project arguments stay explicit | `apps/assetweave_mcp/test/stdio_test.dart` | reads and writes the shared catalog across the process boundary | green |
| mcp-stdio → Open the selected library for the agent | Reject invalid console arguments | `apps/assetweave_mcp/test/console_test.dart` | invalid invocations only write usage to stderr | green |
| mcp-stdio → Open the selected library for the agent | A project-bound launch cannot create an empty catalog | `apps/assetweave_mcp/test/stdio_test.dart` | refuses a deleted library on bound MCP launch | green |
| mcp-stdio → Open the selected library for the agent | An environment override cannot create an empty catalog | `apps/assetweave_mcp/test/stdio_test.dart` | does not create an environment-selected MCP catalog | green |
| project-catalog → Create and read projects | Create and get by ID | `packages/assetweave_core/test/mutation_test.dart` | creates distinct projects with the same trimmed name | green |
| project-catalog → Create and read projects | Invalid project input | `packages/assetweave_core/test/mutation_test.dart` | rejects invalid names, notes and unknown keys | green |
| project-catalog → Create and read projects | Missing project read | `packages/assetweave_core/test/pagination_test.dart` | returns not found for a missing project or its history | green |
| project-catalog → Create and read projects | Replay a desktop setup project creation | `packages/assetweave_core/test/catalog_test.dart` | replays a reserved setup project without another audit event | green |
| project-catalog → Create and read projects | Refuse replay over a changed project | `packages/assetweave_core/test/catalog_test.dart` | refuses invalid and changed reserved projects without writes | green |

## 1. Library opening and preview

- [x] 1.1 Write failing core and stdio tests for absent and emptied pointer, owned, and bound catalogs, with tool discovery intact. Run the new focused tests before changing storage; a valid explicit unbound launch remains covered.
- [x] 1.2 Carry existing-only intent through real core and desktop opens and project-bound MCP startup. Verify temporary-library refusals, path-free diagnostics, and unchanged self-test behavior.
- [x] 1.3 Write focused preview tests for forbidden paths, partial sync results, occupied folders, and existing, upgradeable, and unsupported catalogs. Observe red before implementing typed check outcomes and the read-only count. Verify the cases without touching a real user library.
- [x] 1.4 Record existing-only open semantics in DESIGN §9.2 and verify C1 and C6 stay in the library-storage and mcp-stdio requirements. Run the core library tests and the affected MCP startup and discovery tests.

## 2. Settings and Finish recovery

- [x] 2.1 Test reserved UUID create, exact replay and rejection of changed or invalid rows before implementing the audited desktop-only entry point. Verify history, watermark, and the unchanged MCP tool contract.
- [x] 2.2 Test and implement serialized settings updates that preserve unrelated fields and leave malformed files untouched. Cover first-run drafts, legacy settings and persisted Finish intent in both entry modes.
- [x] 2.3 Test and implement idempotent Finish and Start over against temporary game and library folders. Stop on duplicate ownership, stale revision, or a missing selected project. Interrupt after project, link, and target commits with event barriers and verify replay adds no duplicate effects.
- [x] 2.4 Test and implement existing-writer integration. Cover independent malformed-file outcomes, failed-only retry, saved project scopes, preserved deselected targets, opted-out ignore rules, and a missing bundled executable.
- [x] 2.5 Verify C2, C3, C7, and C9 stay in the desktop-setup requirements. Record resume and Finish semantics in DESIGN §19.1, then run settings, catalog, and Finish tests.

## 3. Desktop session and setup screens

- [x] 3.1 Verify A1: confirm the Win32 dialog's directory mode, initial directory, and cancellation contracts; exercise them in the packaged app once the adapter is wired.
- [x] 3.2 Test and implement initial routing, explicit library acceptance, atomic pointer publication, and library switching with the current lease and workbench retained on failure. Reject a switch during active capture, Finish, or repair. Check each new session's counts independently.
- [x] 3.3 Test and implement the approved six steps, native pickers, recovery and Finish states, keyboard navigation, quit/discard focus, disabled action explanation, and the minimum-size layout. Verify that refusals and partial outcomes are visible without revealing unchosen paths.
- [x] 3.4 Test and implement the unavailable shell, Settings entry, and game status with a selected-project relink. Verify the startup, reconnect, disconnected, and hand-off states in the workbench.
- [x] 3.5 Test and implement startup repair of only saved registrations, with explicit confirmation, moved-exe updates, dismissal, and per-file failures. Verify that unregistered, missing, rebound and ineligible files are unchanged.
- [x] 3.6 Record desktop wiring in DESIGN §21.2 and the Windows release walkthrough. Verify C4, C5, and C8 stay in the desktop-workbench and desktop-setup requirements. Run wizard, startup, coordination, capture notice, and repair tests.

## 4. Windows release verification

- [x] 4.1 Verify the integrated change with strict OpenSpec validation, Dart analysis of changed packages, and the focused console and desktop release smoke checks.
- [x] 4.2 Verify the packaged Windows wizard at minimum size in dark and light, including the native picker, a refusal, a resume, and stale repair. Keep the fixture library and all client files in temporary locations.
  - At 960 × 640, checked dark Welcome and Library, then resumed at Agents in light mode. The native picker opened in the game folder for the export pick; cancel kept the selection. Incomplete sync detection warned without blocking, an occupied library and `.godot` were refused, and Finish opened the linked Godot project with the chosen export root.
  - Launched a second copy of the package against the same temporary library. The saved Claude Code config stayed byte-for-byte unchanged until Repair; Repair updated only its executable command.

## 5. Override and recovery review findings

- [x] 5.1 Make environment-selected core and MCP opens existing-only. Exercise missing and empty directories, path-free diagnostics, and unchanged explicit path precedence.
- [x] 5.2 Keep the desktop override authoritative. Show the selected folder and relaunch guidance, retry the same path on Check again, and permit explicit setup creation only in an existing, empty, eligible folder without changing the pointer. Reject a folder removed after preview, including at the core open boundary.
- [x] 5.3 Reopen a retained lease without a second claim, retire interrupted rerun progress when Start over succeeds so Discard still writes nothing, and explain how to recover invalid settings. Change the Discard confirmation after Start over to say that previously saved work stays, without saying that nothing was applied or that the setup is unchanged. Verify the app tests and exercise the override alert and Library step in the packaged app.
  - The packaged app left a missing override untouched on Check again and blocked Create library. After the fixture directory was created, Check again still left it empty. Explicit Create library opened Game project; the bootstrap pointer bytes did not change.
- [x] 5.4 Record the override and explicit creation rules in DESIGN §9.2. Verify C10–C13 stay in their spec destinations.

## Workflow follow-up

- After pre-ship review, open the PR, watch CI and required reviews, and archive on that same branch. Do not merge.
- The owner verifies the M2 clean-machine Claude Code, OMP, and Codex walkthrough at milestone close. That check uses an extracted release and the owner's actual agent clients, rather than a test fixture.
