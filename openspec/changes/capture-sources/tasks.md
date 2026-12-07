# Tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| Bound and verify the file copy | Preserve exact bytes at an allowed size | `packages/assetweave_core/test/capture_test.dart` | enforces the inclusive member and aggregate byte limits | green |
| Bound and verify the file copy | Refuse oversized metadata | `packages/assetweave_core/test/capture_test.dart` | refuses oversized combined metadata without opening files | green |
| Bound and verify the file copy | Refuse a missing, empty, non-file, oversized or stalled source | `packages/assetweave_core/test/capture_test.dart` | reports source limits, unavailable files and deadline by ordinal | green |
| Bound and verify the file copy | Detect a change between passes | `packages/assetweave_core/test/capture_test.dart` | rejects a same-size edit or overrun between the two file passes | green |
| Bound and verify the file copy | Do not blame a source for a staging error | `packages/assetweave_core/test/capture_sources_test.dart` | stage-side failure is not a source failure | green |
| Verify Windows source handles across reads | Use a stable source in either entry point | `packages/assetweave_core/test/capture_sources_test.dart` | preserves stable sources without leaking handle facts | green |
| Verify Windows source handles across reads | Refuse an otherwise byte-identical source change | `packages/assetweave_core/test/capture_sources_test.dart` | rejects same-byte replacement and metadata changes | green |
| Verify Windows source handles across reads | Read a hydrated cloud file | `packages/assetweave_core/test/capture_sources_test.dart` | preserves a hydrated placeholder from a temporary sync root | green |
| Verify Windows source handles across reads | Refuse a link or an unavailable cloud file | `packages/assetweave_core/test/capture_sources_test.dart` | rejects links and unavailable or partial placeholders | green |
| Stop desktop capture before copying | Stop while a source read is pending | `packages/assetweave_core/test/capture_sources_test.dart` | stops pre-hash and immediately releases the operation lock | green |
| Stop desktop capture before copying | Finish saving once copy begins | `packages/assetweave_core/test/capture_sources_test.dart` | does not stop once copying starts | green |
| Finish requests before closing stdio | Client closes stdin right after requests | `apps/assetweave_mcp/test/stdio_test.dart` | drains complete requests and discards the unfinished frame at EOF | green |
| Finish requests before closing stdio | Client leaves an unfinished frame | `apps/assetweave_mcp/test/stdio_test.dart` | drains complete requests and discards the unfinished frame at EOF | green |
| Finish requests before closing stdio | Client closes stdin during capture | `apps/assetweave_mcp/test/stdio_test.dart` | drains a capture reply after client EOF | green |
| Finish requests before closing stdio | Exit while a source reader is still closing | `apps/assetweave_mcp/test/stdio_test.dart` | exits at EOF while a stalled native read is still closing | green |
| Register strict tool contracts | List schemas and annotations | `apps/assetweave_mcp/test/stdio_test.dart` | advertises catalog and capture tools with strict schemas | green |
| Register strict tool contracts | Reject invalid tool arguments without a write | `apps/assetweave_mcp/test/stdio_test.dart` | rejects invalid arguments without writing | green |
| Capture and look up an operation over MCP | Capture exact bytes and look up the result | `apps/assetweave_mcp/test/stdio_test.dart` | captures exact bytes and returns the original placement link | green |
| Capture and look up an operation over MCP | Do not present an uncommitted operation as captured | `apps/assetweave_mcp/test/stdio_test.dart` | reports nested validation and source failures without source paths; keeps a still-closing reader counted without blocking reads; pages artwork and inspects recovery without repairing | green |
| Capture and look up an operation over MCP | Report a source failure without leaking its path | `apps/assetweave_mcp/test/stdio_test.dart` | reports nested validation and source failures without source paths | green |
| Capture and look up an operation over MCP | Report the nested field that was rejected | `apps/assetweave_mcp/test/stdio_test.dart` | reports nested validation and source failures without source paths | green |
| Bound active and abandoned MCP source reads | Allow independent captures within available slots | `apps/assetweave_mcp/test/stdio_test.dart` | keeps a still-closing reader counted without blocking reads | green |
| Bound active and abandoned MCP source reads | Keep a still-closing reader counted | `apps/assetweave_mcp/test/stdio_test.dart` | keeps a still-closing reader counted without blocking reads | green |
| Read artifact details, pages and recovery over MCP | List and inspect committed artwork | `apps/assetweave_mcp/test/stdio_test.dart` | pages artwork and inspects recovery without repairing | green |
| Read artifact details, pages and recovery over MCP | Inspect leftover and damaged material without repair | `apps/assetweave_mcp/test/stdio_test.dart` | pages artwork and inspects recovery without repairing | green |
| Read artifact details, pages and recovery over MCP | Reject out-of-scope read arguments | `apps/assetweave_mcp/test/stdio_test.dart` | pages artwork and inspects recovery without repairing | green |
| Lay out the Windows workbench | Resize across the approved breakpoints | `apps/assetweave_app/test/workbench_test.dart` | sizes panes at 1279, 1280, 1679 and 1680 | green |
| Lay out the Windows workbench | Close the compact inspector with Escape | `apps/assetweave_app/test/workbench_test.dart` | closes compact inspector and restores focus | green |
| Lay out the Windows workbench | Open a project with markup in its notes | `apps/assetweave_app/test/workbench_test.dart` | opens project details as plain text and sets the title | green |
| Pick or drop files into a capture draft | Open, return to and add to a destination draft | `apps/assetweave_app/test/capture_workbench_test.dart` | opens a slot with the picker and returns to the same draft on drop | green |
| Pick or drop files into a capture draft | Retain separate drafts after editing the slot field | `apps/assetweave_app/test/capture_workbench_test.dart` | editing placement does not change the draft row | green |
| Pick or drop files into a capture draft | Cancel the open capture draft | `apps/assetweave_app/test/capture_workbench_test.dart` | opens a slot with the picker and returns to the same draft on drop | green |
| Pick or drop files into a capture draft | Restart with a draft open | `apps/assetweave_app/test/capture_workbench_test.dart` | a new session has no previous draft or retry | green |
| Pick or drop files into a capture draft | Refuse a drop without a destination or during capture | `apps/assetweave_app/test/capture_io_test.dart` | accepts files only for a current eligible drop region | green |
| Pick or drop files into a capture draft | Skip folders and shortcuts without losing files | `apps/assetweave_app/test/capture_workbench_test.dart` | opens a slot with the picker and returns to the same draft on drop | green |
| Submit ordered files with sourced capture details | Capture one ordered sequence with facts and an input | `apps/assetweave_app/test/capture_workbench_test.dart` | keeps ordered bytes and sourced details, then resets transient fields | green |
| Submit ordered files with sourced capture details | Browse a later project and asset page | `apps/assetweave_app/test/capture_workbench_test.dart` | pages made-from projects and assets before listing artwork | green |
| Submit ordered files with sourced capture details | Suggest producers from recent captures on the destination asset | `apps/assetweave_app/test/capture_workbench_test.dart` | producer suggestions use only recent artwork from the destination asset | green |
| Submit ordered files with sourced capture details | Correct invalid fields without sending a command | `apps/assetweave_app/test/capture_workbench_test.dart` | does not send an invalid draft or start an invalid batch; opens a slot with the picker and returns to the same draft on drop | green |
| Submit ordered files with sourced capture details | Explain an unreadable source | `apps/assetweave_app/test/capture_workbench_test.dart` | resumes a separate batch without repeating its committed prefix | green |
| Present capture progress and preserve safe retry | Follow reading, copying and a stall | `apps/assetweave_app/test/capture_workbench_test.dart` | progress is delayed and monotonic through copy and a stall | green |
| Present capture progress and preserve safe retry | Recover from an unknown outcome without duplicating artwork | `apps/assetweave_app/test/capture_workbench_test.dart` | retries a lost reply using the committed operation ID | green |
| Present capture progress and preserve safe retry | Retry after a core host exits before publishing | `apps/assetweave_app/test/core_host_test.dart` | an exited host releases the operation lease for same-ID retry | green |
| Present capture progress and preserve safe retry | Use a new operation after an edit | `apps/assetweave_app/test/capture_workbench_test.dart` | edits and Capture as new allocate different operation IDs | green |
| Close the window without leaving an unobserved write | Close while reading | `apps/assetweave_app/test/capture_workbench_test.dart` | close stops while reading and does not register artwork | green |
| Close the window without leaving an unobserved write | Close while copying | `apps/assetweave_app/test/capture_workbench_test.dart` | close during member four waits for copy and stops the later members | green |
| Close the window without leaving an unobserved write | Close during a separate-file batch | `apps/assetweave_app/test/capture_workbench_test.dart` | close during member four waits for copy and stops the later members | green |
| Capture multiple files as separate artwork | Refuse a batch whose derived name is invalid | `apps/assetweave_app/test/capture_workbench_test.dart` | does not send an invalid draft or start an invalid batch | green |
| Capture multiple files as separate artwork | Save each file from a batch exactly once | `apps/assetweave_app/test/capture_workbench_test.dart` | resumes a separate batch without repeating its committed prefix | green |
| Capture multiple files as separate artwork | Resume after partial batch failure | `apps/assetweave_app/test/capture_workbench_test.dart` | resumes a separate batch without repeating its committed prefix | green |
| Show committed artwork without taking focus | Add committed agent artwork to a visible asset | `apps/assetweave_app/test/capture_workbench_test.dart` | shows committed agent arrivals without replacing a draft | green |
| Show committed artwork without taking focus | Keep a draft through an external capture | `apps/assetweave_app/test/capture_workbench_test.dart` | shows committed agent arrivals without replacing a draft | green |
| Show committed artwork without taking focus | Do not announce a local commit as an agent arrival | `apps/assetweave_app/test/capture_workbench_test.dart` | shows committed agent arrivals without replacing a draft | green |
| Show committed artwork without taking focus | Keep the current view when refresh fails | `apps/assetweave_app/test/capture_workbench_test.dart` | refresh failure preserves the open draft and retries without a write | green |
| Show the read-only library check at startup | Show and reopen a counts-only notice | `apps/assetweave_app/test/capture_workbench_test.dart` | reopens counts-only startup findings with 0 damaged; reopens counts-only startup findings with 1 damaged | green |
| Show the read-only library check at startup | Keep a slow, clean or failed scan from blocking capture | `apps/assetweave_app/test/capture_workbench_test.dart`, `apps/assetweave_app/test/session_test.dart` | can capture during a pending check and shows no clean notice; can capture during a pending check and shows neutral failure; startup reconciliation does not block browse and runs once across reconnect | green |

## 1. Stable source reads and stop control

- [x] 1.1 Verify A2 with a temporary Cloud Files sync root. Create hydrated, partial and dehydrated files, establish their local bytes and attributes without using the user's sync roots, and confirm the hydrated file reads through the no-follow handle. Close handles and unregister the fixture.
- [x] 1.2 Add failing source fact, ordinal, staging failure and Stop tests. Run `capture_sources_test.dart` and the changed cases in `capture_test.dart` and record their red outcomes.
- [x] 1.3 Add the bounded Win32 reader. Preserve core limits, digest verification and typed source reasons; ensure Stop and deadlines fence late bytes. Re-run `capture_sources_test.dart`, `capture_test.dart` and the existing content and replay caller tests. Carry C1–C2 and update DESIGN §13.2 source reads.

## 2. Capture tools and stdio lifecycle

- [x] 2.1 Add failing stdio tests for discovery, exact captures and links, nested input errors, recovery, reader permits and EOF. Keep the existing complete-frame and unfinished-frame checks. Run affected cases in `stdio_test.dart` and record red outcomes.
- [x] 2.2 Register the five tools with shared capture validation, typed envelopes, result links and annotations. Bound Windows capture readers as in C8. Drain accepted work and terminate after shutdown as in C7. Run `stdio_test.dart`, including capture, read and EOF cases. Carry C5, C7 and C8; update DESIGN §18.

## 3. Desktop capture host and startup check

- [x] 3.1 Add a regression that kills a real core host with a capture lease held and verifies the unchanged operation can retry. Add a gated reconciliation test. Run `core_host_test.dart` and `session_test.dart` before implementing the host changes.
- [x] 3.2 Add typed host reads for destination and artwork pages, capture progress and Stop, independent lock cleanup, and a one-shot reconciliation result reduced to counts. Run `core_host_test.dart`, `session_test.dart` and `desktop_coordination_test.dart`. Carry C4 and C9.

## 4. Windows file picker and drop adapter

- [x] 4.1 Verify A1 in a temporary window with `OleInitialize`: register and revoke a drop target and check logical coordinates from its client HWND. Add failing tests for the Dart boundary and refusal behavior using the platform channel test binding.
- [x] 4.2 Wire the native ordered multifile picker and Explorer drop effect to Flutter. Build the Windows runner and exercise actual pick, cancel, accepted drop and refused drop against a temporary library. Run the targeted adapter tests after the last edit.

## 5. Capture workbench

- [x] 5.1 Add failing widget and real temporary-library tests for the mapped draft, metadata, batch, progress, close, arrival and notice cases. Use the same injected clock for the UI and core, and events for I/O and host boundaries. Record red outcomes from `capture_workbench_test.dart`.
- [x] 5.2 Add the asset and slot tree, keyboard and drop targets, artwork list and committed arrivals. Run the navigation, refresh and escape cases in `workbench_test.dart` and the corresponding capture cases.
- [x] 5.3 Build the capture form and inspector as approved, including file actions, input paging, producer suggestions, errors, safe retries, separate batches, startup notice and shutdown behavior. Run `capture_workbench_test.dart` and `workbench_test.dart`. Carry C3, C6 and C10, and update DESIGN §6 and ROADMAP CAP-16.

## 6. Integration verification

- [x] 6.1 Verify the shared desktop and MCP flow with a temporary library. Confirm the artwork appears after commit, the source can be removed, and the original stays exact. Exercise both themes and compact and regular layouts in the installed app. Run strict OpenSpec validation and the project analyzer and format check for changed code.

## Workflow follow-up

- Rebase on fetched `origin/main`, run Claude pre-ship review, ship the PR as KintsugiBot, and request both PR reviewers as sh1ny. Watch review and CI before archiving on the PR branch. Do not merge.
