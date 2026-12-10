# Tasks

## Test map

All rows run through `apps/assetweave_mcp/test/stdio_test.dart`. The M4 tests use a stdio fixture console for the injected clock. Discovery also runs against the packaged console in Windows CI.

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| Register strict tool contracts | List schemas and annotations | `stdio_test.dart` | advertises 34 v1 tools with strict schemas | green |
| Register strict tool contracts | Reject invalid tool arguments without a write | `stdio_test.dart` | rejects malformed or unauthorized decisions without a write | green |
| Discover the seven M4 decision and export tools | Discover exactly 34 v1 tools | `stdio_test.dart` | advertises 34 v1 tools with strict schemas | green |
| Discover the seven M4 decision and export tools | Advertise the seven argument contracts | `stdio_test.dart` | advertises 34 v1 tools with strict schemas | green |
| Discover the seven M4 decision and export tools | Reject fields reserved for another interface | `stdio_test.dart` | rejects malformed or unauthorized decisions without a write | green |
| Discover the seven M4 decision and export tools | Reject an omitted clear field | `stdio_test.dart` | rejects omitted clear fields without changing the catalog or game | green |
| Read and record artwork decisions over stdio | Review candidates, change selection, and set or clear stage | `stdio_test.dart` | records authorized decisions with app-visible results | green |
| Read and record artwork decisions over stdio | Retain the supplied rationale | `stdio_test.dart` | records authorized decisions with app-visible results | green |
| Read and record artwork decisions over stdio | See the other process's decisions without reopening | `stdio_test.dart` | records authorized decisions with app-visible results | green |
| Read and record artwork decisions over stdio | Preserve validation, authority, and revision error order | `stdio_test.dart` | rejects malformed or unauthorized decisions without a write | green |
| Read and record artwork decisions over stdio | Preserve one winner across processes | `stdio_test.dart` | returns the winning review after a stale cross-process write | green |
| Read, configure, and retry slot exports over stdio | Move a target and retry | `stdio_test.dart` | reads, moves and retries a linked slot export | green |
| Read, configure, and retry slot exports over stdio | Preserve a hand edit unless a person authorizes overwrite | `stdio_test.dart` | reads, moves and retries a linked slot export | green |
| Read, configure, and retry slot exports over stdio | Return outstanding backup recovery without publishing | `stdio_test.dart` | preserves an unresolved backup even on an authorized retry | green |
| Read, configure, and retry slot exports over stdio | Refuse unsafe, stale, or unavailable target edits | `stdio_test.dart` | preserves target and retry error order | green |
| Read, configure, and retry slot exports over stdio | Check overwrite authority before resolving the slot | `stdio_test.dart` | preserves target and retry error order | green |
| Read, configure, and retry slot exports over stdio | Return a pending export as data | `stdio_test.dart` | returns a durable selection while a held lease leaves export pending | green |

## 1. Decision and export tools

- [x] 1.1 Add the discovery and cross-process cases above. Run the named M4 and discovery tests before registering the tools and confirm the failures are due to missing tools.
- [x] 1.2 Register the seven shared core operations and decode their arguments. Rerun the M4 and discovery cases to verify result parity, validation order, and guarded exports. Mark passing rows green.
- [x] 1.3 Carry C1–C3 in the `mcp-stdio` delta at their designated requirements. Match DESIGN Appendix B to the shipped decision descriptions and update ROADMAP's M4 row and MCP-5 suffix inventory. Verify with strict OpenSpec validation and the discovery test.
- [x] 1.4 Run the existing core mixed-channel process test as the concurrent-writer check. Run scoped Dart analysis and formatting for the changed Dart files.

## Workflow follow-up

- Run Claude pre-ship review. Ship and watch the PR, then archive on the same branch after code CI and reviews pass. The owner merges.
