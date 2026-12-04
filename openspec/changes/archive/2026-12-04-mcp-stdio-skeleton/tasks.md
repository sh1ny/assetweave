# Tasks

## Test map

| Requirement | Scenario | Test file under `apps/assetweave_mcp/test/` | Test name | State |
|---|---|---|---|---|
| Serve catalog tools over stdio | Initialize and discover exactly three tools | `stdio_test.dart` | `advertises only the three catalog tools` | green |
| Serve catalog tools over stdio | Client offers an older protocol | `stdio_test.dart` | `negotiates a supported protocol above the floor` | green |
| Finish requests before closing stdio | Client closes stdin right after requests | `stdio_test.dart` | `drains complete requests and discards the unfinished frame at EOF` | green |
| Finish requests before closing stdio | Client leaves an unfinished frame | `stdio_test.dart` | `drains complete requests and discards the unfinished frame at EOF` | green |
| Bound incoming frames | Read a frame at the byte limit | `stdio_test.dart` | `bounds frames by bytes and resumes after rejected frames` | green |
| Bound incoming frames | Reject a frame and keep reading | `stdio_test.dart` | `bounds frames by bytes and resumes after rejected frames` | green |
| Open the selected library for the agent | Select a library by explicit path or environment | `stdio_test.dart` | `selects an explicit library ahead of the environment` | green |
| Open the selected library for the agent | Refuse unsafe startup paths without writing | `stdio_test.dart` | `refuses relative paths and missing parents without writing` | green |
| Open the selected library for the agent | Project arguments stay explicit | `stdio_test.dart` | `reads and writes the shared catalog across the process boundary` | green |
| Open the selected library for the agent | Reject invalid console arguments | `console_test.dart` | `invalid invocations only write usage to stderr` | green |
| Register strict tool contracts | List schemas and annotations | `stdio_test.dart` | `advertises only the three catalog tools` | green |
| Register strict tool contracts | Reject invalid tool arguments without a write | `stdio_test.dart` | `rejects invalid arguments without writing` | green |
| Return project data and errors in MCP results | Read projects across the process boundary | `stdio_test.dart` | `reads and writes the shared catalog across the process boundary` | green |
| Return project data and errors in MCP results | Continue a page after another process writes | `stdio_test.dart` | `pages across an intervening app write and reports core errors` | green |
| Return project data and errors in MCP results | Return a missing project or bad cursor as a tool error | `stdio_test.dart` | `pages across an intervening app write and reports core errors` | green |
| Run an isolated console self-test | Complete the project round trip | `console_test.dart` | `self-test succeeds without touching the configured library` | green |
| Run an isolated console self-test | Self-test cannot create its temporary library | `console_test.dart` | `self-test fails without disclosing an unusable temporary path` | green |

## 1. Serve the project catalog over stdio

- [x] 1.1 Add console and raw stdio tests from the test map. Run the tests on the help-only console and confirm the new code paths fail. Carry C9 in the process test helper and wait for responses or exit before inspecting results.
- [x] 1.2 Implement core operation descriptors, strict decoding, data and error results, stdio framing and drain, library selection, and self-test (C1–C8, C10). Run `dart test test/console_test.dart test/stdio_test.dart` in the MCP package and mark the scenarios green. Run the directly affected core test files for validation and pagination.
- [x] 1.3 Record the reviewed edits to DESIGN §6.2, §18.1, and the catalog list description. Enable the `avoid_print` lint. Check analysis, Dart formatting, lockfile resolution and strict OpenSpec validation.

## 2. Verify the compiled executable in Windows CI

- [x] 2.1 Run the same console and stdio tests against the executable from the existing Windows CI build. Verify the child runs outside the checkout with SQLite next to the executable bundle, and preserve the existing compiled help check.

## 3. Advertise both result envelopes

- [x] 3.1 Compare the published `outputSchema` for each tool with the exact JSON in the design. Run `advertises only the three catalog tools` and confirm it fails before implementing the shared schema in `transport.dart` (C11). Run the console and stdio tests against the compiled Windows executable and mark the test map row green.

## Workflow follow-up

- Run Claude pre-ship review. Ship and watch the PR as KintsugiBot, and request Codex and KintsugiReview as sh1ny.
- Archive on the PR branch after code CI and both GitHub reviews pass. Validate OpenSpec and leave the merge to the owner.
