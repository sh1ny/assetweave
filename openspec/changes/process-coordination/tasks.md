# Tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| Exclude other processes during migration | Another opener finishes the migration first | `packages/assetweave_core/test/coordination_test.dart` | Two openers apply a migration once | green |
| Exclude other processes during migration | Another process is still migrating | `packages/assetweave_core/test/coordination_test.dart` | A held migration lock waits until release or the injected deadline | green |
| Exclude other processes during migration | A legacy process remains connected | `packages/assetweave_core/test/coordination_test.dart` | An idle legacy process prevents an upgrade until it exits | green |
| Exclude other processes during migration | A migrator dies before commit | `packages/assetweave_core/test/coordination_test.dart` | Death before migration commit leaves the old schema recoverable | green |
| Exclude other processes during migration | Share a current schema | `packages/assetweave_core/test/coordination_test.dart` | Compatible processes share a catalog without holding its migration lock | green |
| Exclude other processes during migration | Survive a transient SQLite startup conflict | `packages/assetweave_core/test/coordination_test.dart` | SQLite startup busy clears before its deadline | green |
| Fail closed on unsupported platforms or invalid locks | Use a permitted location on Windows | `packages/assetweave_core/test/library_test.dart` | opens a canonical fixed-drive location | green |
| Fail closed on unsupported platforms or invalid locks | Refuse unsupported platforms before opening storage | `packages/assetweave_core/test/coordination_test.dart` | A non-Windows open creates nothing | green |
| Fail closed on unsupported platforms or invalid locks | Refuse malformed migration coordination state | `packages/assetweave_core/test/coordination_test.dart` | An invalid migration lock stops a pending migration | green |
| Fail closed on unsupported platforms or invalid locks | Refuse malformed migration state on a compatible catalog | `packages/assetweave_core/test/coordination_test.dart` | An invalid migration lock stops a current-schema open | green |
| Keep one desktop instance per library | Focus the workbench for the same library | `apps/assetweave_app/test/desktop_coordination_test.dart`; packaged Windows verification | Alias launch restores the owned window; Focus contender does not show a window | green |
| Keep one desktop instance per library | Focus request comes before the first window | `apps/assetweave_app/test/desktop_coordination_test.dart` | Focus delivered before readiness is handled once | green |
| Keep one desktop instance per library | Focus metadata does not identify a live primary | `packages/assetweave_core/test/desktop_coordination_test.dart` | Stale foreground metadata cannot authorize a grant | green |
| Keep one desktop instance per library | The existing workbench cannot open its catalog | `apps/assetweave_app/test/desktop_coordination_test.dart` | Catalog failure leaves desktop ownership with the first window | green |
| Keep one desktop instance per library | Defer a newer desktop launch to the existing owner | `packages/assetweave_core/test/desktop_coordination_test.dart` | The current owner is found before the schema probe | green |
| Keep one desktop instance per library | Start desktop windows for distinct libraries | `packages/assetweave_core/test/desktop_coordination_test.dart` | Distinct libraries have independent app ownership | green |
| Keep one desktop instance per library | A previous desktop owner has exited | `packages/assetweave_core/test/coordination_test.dart` | Normal and forced exit leave a reusable app lock | green |
| Keep one desktop instance per library | Cannot deliver focus to a confirmed owner | packaged Windows verification | Delivery failure contender does not show a window | green |
| Keep one desktop instance per library | App lock is unusable without a confirmed owner | `packages/assetweave_core/test/desktop_coordination_test.dart` | Invalid app locks fail before catalog attachment | green |
| Keep one desktop instance per library | Ignore a malformed focus request | `packages/assetweave_core/test/desktop_coordination_test.dart` | Only a complete supported request can focus | green |
| Keep one desktop instance per library | A focus request cannot be removed | `packages/assetweave_core/test/desktop_coordination_test.dart` | A failed delete cannot refocus the app | green |
| Receive the core library location result | Refuse a forbidden path on desktop startup | `apps/assetweave_app/test/core_host_test.dart` | reports a forbidden location as unavailable | green |
| Receive the core library location result | Use the canonical path for desktop startup | `apps/assetweave_app/test/core_host_test.dart` | opens the desktop catalog at the canonical location | green |
| Receive the core library location result | Retry after an upgrade blocker exits | `apps/assetweave_app/test/desktop_coordination_test.dart` | A refused upgrade can reopen only on Try again | green |
| Receive the core library location result | Do not substitute an empty catalog | `apps/assetweave_app/test/desktop_coordination_test.dart` | A missing catalog keeps the unavailable alert | green |
| Receive the core library location result | Repeat an open that fails before ownership | `apps/assetweave_app/test/desktop_coordination_test.dart` | Pre-claim refusals never create ownership | green |
| Share the library without desktop ownership | Serve while the desktop owns the library | `apps/assetweave_mcp/test/stdio_test.dart` | Two MCP clients share an owned library | green |
| Share the library without desktop ownership | An MCP open fails while the app owns the library | `apps/assetweave_mcp/test/stdio_test.dart` | MCP refusal does not touch desktop ownership | green |
| Handle the core library location result on startup | Discover tools after a Windows location refusal | `apps/assetweave_mcp/test/stdio_test.dart` | serves discovery but refuses a OneDrive library without writing | green |
| Handle the core library location result on startup | Keep a permitted library usable despite incomplete sync discovery | `apps/assetweave_mcp/test/stdio_test.dart` | reports a location warning on stderr and still serves the catalog | green |
| Handle the core library location result on startup | Discover tools while the app initializes a fresh library | `apps/assetweave_mcp/test/stdio_test.dart` | Discovery completes before a held migration releases | green |
| Handle the core library location result on startup | Discover tools when a migration wait expires | `apps/assetweave_mcp/test/stdio_test.dart` | Discovery completes before the injected migration deadline | green |
| Handle the core library location result on startup | Serve discovery after a failed migration open | `apps/assetweave_mcp/test/stdio_test.dart` | An upgrade refusal lasts until MCP restarts | green |

## 1. Guard catalog startup and migration

- [x] 1.1 Verify A1 on bundled Windows SQLite with a ready idle child, a rejected exclusive migration, and a successful migration after confirmed child exit.
- [x] 1.2 Add the red catalog-startup scenarios to `coordination_test.dart`. Run them against the current opener and record representative failures for migration exclusion and malformed state.
- [x] 1.3 Record ADR-028 and the library open sequence in DESIGN §9.5 (C1, C5, C6, C8, C11, C12). Verify the destinations against the design and preserve ADR-004's capture and export decisions.
- [x] 1.4 Implement the startup guards, bounded waits, non-Windows refusal, and exclusive migration. Verify C7 with strict OpenSpec validation and run the core coordination, library, location, mutation, and pagination caller tests. Turn the core rows green.

## 2. Keep desktop ownership through catalog failures

- [x] 2.1 Write failing desktop ownership, activation, refusal, and app retry tests, and put the native contender observer in the packaged verification path. Run targeted tests against the old startup and verify the missing ownership behavior.
- [x] 2.2 Implement window-lifetime ownership, targeted focus delivery, and manual startup retry. Put the matching loop and foreground rules in DESIGN §9.1 and §9.6. Verify C2, C3, C9, C14, and C15 in the desktop spec, run the focused core and Flutter tests, and rerun the existing startup, session, workbench, preferences, and desktop smoke callers.
- [x] 2.3 Verify A2 with the packaged contender cases and a primary workbench smoke frame. If the contender presents a frame, remove the runner's early show and rerun the native check. Turn the desktop rows green after the relevant checks pass.

## 3. Serve discovery during MCP startup

- [x] 3.1 Add the MCP stdio tests for discovery while opening, the injected timeout, and the lifetime of a refusal. Confirm that discovery currently waits when the supplied open result is pending.
- [x] 3.2 Use one asynchronous open result for tool calls and drain it at shutdown. Update DESIGN §18.1 and verify C4, C10, and C13 against the MCP delta. Run targeted console and stdio tests, including the carried location and stderr-warning cases, and turn the MCP rows green.

## Workflow follow-up

- Have Claude review the finished change. Push the fenced PR and watch its first CI failures and all reviews.
- Archive the change on the PR branch after code CI and reviews pass. Check current main before reporting ready. The owner merges.
