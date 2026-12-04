# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | DESIGN.md:54-57 separates the agent-launched console from the desktop app. |
| T2 State | Yes | The console progresses from startup to open or refused, then stops at EOF. Both open processes share the catalog from DESIGN.md:72-74. |
| T3 Concurrency | Yes | DESIGN.md:82-85 permits different processes to write the same library. |
| T4 Boundaries | Yes | DESIGN.md:91-95 defines stdio JSON-RPC as the agent interface. |
| T5 Volume | Yes | DESIGN.md:297-300 bounds bytes per MCP request and bounds SQLite lock waits. Requests can arrive in an arbitrary-length stream. |
| T6 Risk | Yes | DESIGN.md:905-915 requires the console to refuse an invalid selected path instead of opening a different catalog. |

TIER: FULL

## Context

See [proposal.md](proposal.md) for the M1 scope. The console currently handles help and rejects other input (`apps/assetweave_mcp/bin/assetweave_mcp.dart:5-15`). The core resolves the library and refuses an invalid selected path (`packages/assetweave_core/lib/src/library.dart:64-109`). Its directory create is nonrecursive (`packages/assetweave_core/lib/src/library.dart:132-137`). The open checks SQLite version, FTS5, and DQS (`packages/assetweave_core/lib/src/library.dart:133-135` and `packages/assetweave_core/lib/src/library.dart:208-221`). The core accepts a fixed channel and clock (`packages/assetweave_core/lib/src/asset_weave.dart:11-23`) and exposes create, get, list, and close (`packages/assetweave_core/lib/src/asset_weave.dart:31-48`). Windows CI already builds both targets and runs compiled console help (`.github/workflows/windows.yml:59-65`).

## Decisions

### D1: Load the core directly from the stdio process

- **Choice:** Follow ADR-005. Use only `dart_mcp` 0.5.2 in `lib/src/transport.dart`. Open one core instance with `Channel.agent` and use the core's public interface for every operation.
- **Rejected:** A separate process or HTTP listener to own the MCP connection and catalog calls. The MCP and app processes already share the SQLite library through the core.
- **Reversal cost:** medium
- **Important:** yes, because ADR-005 and the process interface bind later MCP tools.
- **Chosen by:** user, through DESIGN.md and the exact package pin

### D2: Share operation definitions with the core

- **Choice:** Follow DESIGN.md:213-223. Put the three operation descriptors in the core. Build declared arguments from the same field names, limits, and requiredness the core decoders use. The CLI asks the core to invoke a typed operation and does not implement catalog rules. Report a malformed wire ID at `projectId`.
- **Rejected:** Maintain an independent adapter schema and reproduce project validation there. Changes to a field could then be advertised without taking effect at the core.
- **Reversal cost:** medium
- **Important:** yes, because the operation definitions are shared with later adapters and tools.
- **Chosen by:** user, through DESIGN.md §5.1 and §18.2 and the round-one decision on `projectId`

### D3: Keep a refused library visible over MCP

- **Choice:** Follow DESIGN.md:903-919 and DESIGN.md:1659-1669. Keep the resolved library or its safe failure for the process lifetime. Print the ready banner in either case. The existing nonrecursive open enforces the missing-parent rule. Parse the optional project UUID without resolving it at startup or changing catalog arguments.
- **Rejected:** Exit after a library error or try another path. A client would see a disconnect rather than a reason, or could write to the wrong catalog.
- **Reversal cost:** medium
- **Important:** yes, because callers rely on library selection and startup failure behavior.
- **Chosen by:** user, through DESIGN.md, the path decisions, and the round-one decision on readiness

### D4: Use an isolated project self-test

- **Choice:** Carry the self-test in the console itself. Create a temporary library under `Directory.systemTemp` and open it through the normal core interface. That open verifies the SQLite requirements. Keep capture out of the round trip, as required by the M1 change order.
- **Rejected:** Run the check against the configured library or only check console help. The former can leave a test project in the user's library, and the latter does not open SQLite.
- **Reversal cost:** low
- **Important:** yes, because this is the console check used by the release zip.
- **Chosen by:** user, through the change scope and DESIGN.md §18.1

### D5: Drain complete requests at EOF

- **Choice:** Flush replies for all complete frames before closing the library. EOF does not cancel a request already received. Discard an unfinished last frame.
- **Rejected:** Close the SDK connection immediately at EOF. A client writing to a pipe could commit a project without getting its reply.
- **Reversal cost:** medium
- **Important:** yes, because EOF changes whether callers can observe the result of a write.
- **Chosen by:** user, item 305 round-one decision

### D6: Keep M1 diagnostics path-free

- **Choice:** Emit fixed messages on stderr without exception text or stack traces, and correct DESIGN.md §6.2 for M1 MCP.
- **Rejected:** Print raw exceptions or release stack traces. They can contain paths, and the core does not preserve the underlying cause of an unexpected library-open failure.
- **Reversal cost:** low
- **Important:** yes, because users can see stderr and clients can retain it.
- **Chosen by:** user, item 305 round-one decision

### D7: Advertise both structured result envelopes

- **Choice:** Require exactly one of `data` or `error` in the output schema. Keep the payloads, `isError`, and text mirrors unchanged.
- **Rejected:** Advertise only `data` and rely on clients to skip validation for errors. MCP requires structured results to match the advertised schema, and strict clients could mask the original error.
- **Reversal cost:** low
- **Important:** yes, because this changes the schema clients receive from `tools/list`.
- **Chosen by:** user, item 305 PR review decision

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | M1 change boundary | MCP change 3 only | App shell, release zip, capture, or other tools here | medium | yes | user |
| D1 | Process interface | Pinned stdio adapter and in-process core | Additional process or network listener | medium | yes | user |
| D2 | Catalog interface | Shared operation definitions and typed core calls | Separate adapter schema and domain rules | medium | yes | user |
| D3 | Library failure | Keep discovery and return the safe opening error | Exit or open another library | medium | yes | user |
| D4 | Self-test | Temporary project round trip | Use configured library or test help only | low | yes | user |
| D5 | EOF | Flush complete replies before closing | Close the connection immediately | medium | yes | user |
| D6 | Internal diagnostics | Fixed messages without paths or traces | Print raw exceptions or stack traces | low | yes | user |
| D7 | Output schema | Require exactly one of `data` or `error` | Advertise success only | low | yes | user |

## Assumptions

None.

## Carried constraints

- **C1:** Import `dart_mcp` only in `transport.dart` (ADR-005). Kind: invariant. Destination: doc comment: apps/assetweave_mcp/lib/src/transport.dart serveStdio.
- **C2:** Do not advertise prompts, resources, logging, or other capabilities in M1 change 3. Kind: deliberate gap. Destination: spec: specs/mcp-stdio/spec.md → Requirement: Serve catalog tools over stdio.
- **C3:** Discard oversized frames by bytes before decoding. A rejected frame must not prevent the next frame from being processed. Kind: invariant. Destination: spec: specs/mcp-stdio/spec.md → Requirement: Bound incoming frames.
- **C4:** Do not use the project binding as a substitute for tool arguments or authority. Kind: invariant. Destination: spec: specs/mcp-stdio/spec.md → Requirement: Open the selected library for the agent.
- **C5:** Do not open the user's configured library for self-test. Kind: invariant. Destination: spec: specs/mcp-stdio/spec.md → Requirement: Run an isolated console self-test.
- **C6:** Advertise strict tool arguments and render stored prompts, notes, and labels as evidence only. Kind: invariant. Destination: spec: specs/mcp-stdio/spec.md → Requirement: Register strict tool contracts.
- **C7:** Retain the core keyset cursor and result shape. Do not sign, unwrap, or bind cursors in the transport (ADR-024). Kind: rejected alternative. Destination: doc comment: packages/assetweave_core/lib/src/catalog_operations.dart _listProjects.
- **C8:** Capture and reconciliation require the later content store; the M1 self-test exercises projects. Kind: deliberate gap. Destination: spec: specs/mcp-stdio/spec.md → Requirement: Run an isolated console self-test.
- **C9:** Wait for protocol responses or child exit in Windows process tests. Use elapsed time only as a hang guard. Close the child and the app-channel connection before deleting the test directory. Use one injected clock across every path compared by a test, and never compare child or fixed timestamps with the real date. Kind: invariant. Destination: doc comment: apps/assetweave_mcp/test/stdio_test.dart StdioSession.
- **C10:** Do not discard replies for complete requests on EOF. Kind: invariant. Destination: spec: specs/mcp-stdio/spec.md → Requirement: Finish requests before closing stdio.
- **C11:** The advertised output schema must describe both structured envelopes without accepting both keys, neither key, or extra top-level fields. Kind: invariant. Destination: spec: specs/mcp-stdio/spec.md → Requirement: Register strict tool contracts.

## Diagrams (FULL)

### T1. Process and core

```mermaid
flowchart LR
  Agent <-->|stdio JSON-RPC| Transport
  Transport -->|operation descriptor| Core
  Desktop --> Core
  Core --> SQLite[(catalog.sqlite)]
```

### T2. Library lifetime

```mermaid
stateDiagram-v2
  [*] --> Resolve
  Resolve --> Open: chosen library opens
  Resolve --> Refused: resolution or open fails
  Open --> Drain: stdin EOF
  Refused --> Drain: stdin EOF
  Drain --> Closed: flush replies, close core if open
  Closed --> [*]
```

### T3. Committed visibility across processes

```mermaid
sequenceDiagram
  participant App as App channel
  participant DB as Shared SQLite
  participant MCP as Agent channel
  App->>DB: Create and commit project A
  MCP->>DB: List or get project A
  MCP->>DB: Create and commit project B
  App->>DB: Get project B without reopening
```

### T4. Tool request

```mermaid
flowchart LR
  Frame[Bounded UTF-8 frame] --> SDK[JSON-RPC and tool dispatch]
  SDK --> Startup{Library open?}
  Startup -->|yes| Decode[Decode operation arguments]
  Startup -->|no| Error[Return structured error and text]
  Decode -->|invalid| Error
  Decode -->|valid| Call[Typed core call]
  Call -->|failed| Error
  Call -->|success| Data[Return structured data and text]
```

## State & Ownership (FULL)

| State | Owner | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Startup options and library result | CLI | Process | Restart to select or reopen | Parsed invocation and core outcome |
| Partial stdin frame | Transport | Until LF or EOF | Clear after accepted or rejected frame | Buffered bytes up to cap, plus terminator state |
| MCP tool definitions | Core operation catalogue | Process | Rebuilt with binary | Shared metadata and decoders |
| Protocol negotiation and request IDs | MCP library | Connection | New process per connection | Library peer |
| Rows, revisions, actor, watermark | Core and SQLite | Catalog | The core mutates them in one transaction | `catalog.sqlite` |
| Self-test temporary library | Self-test invocation | Until test returns | Close then remove; a killed process may leave a temporary directory | OS temp folder |

## Failure & Visibility (FULL)

| Component | Failure | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Console options | Wrong option, missing value, or invalid UUID | Print usage without echoing the option value | Yes | Caller sees nonzero exit and stderr |
| Library open | Invalid override, missing parent, incompatible or unavailable SQLite | Serve and retain a bounded error; restart after correcting the source | Yes after correction | Any registered tool returns `SERVICE_UNAVAILABLE` |
| Stdio framing | Oversized frame or invalid UTF-8 | Discard the frame and emit one JSON-RPC parse error without the frame contents | Yes after correcting the input | MCP client |
| Tool adapter | Invalid arguments, core error, or unexpected handler exception | Return the core error or a generic failure; do not emit a stack trace | Reads are safe; do not retry an uncertain create | MCP client |
| Catalog mutation | Process exits during a write or before the reply | SQLite controls commit and rollback; read the catalog before retrying an unacknowledged create | Not blindly | Caller sees EOF and can query after reconnecting |
| Self-test | Temp creation, SQLite, round trip or cleanup fails | Attempt cleanup after closing; return a fixed diagnostic and fail the command | Yes; each invocation uses a fresh directory | Caller or CI |

## Resource Bounds (FULL)

| Work | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Incoming line | 4 MiB before UTF-8 decode, plus an optional CR before LF | Drop bytes until the next LF after crossing the cap; emit one error | No idle deadline; EOF ends the stream | Memory per frame stays capped; dropping a large line costs one byte scan |
| Catalog requests | Three static definitions; synchronous work on one open connection | Serialize core calls in the process. Do not add a queue, retry loop, cache, or worker. | Core SQLite busy timeout | More clients use independent processes and contend for the same writer lock |
| List result | Core `PageInput` and `QueryPage` limits | Return the core cursor and watermark | None outside the core | Catalog growth does not grow the page result |
| Self-test | One temporary library, one project, one list and one get | Close and remove the temporary library | No extra deadline inside the command | Each invocation stays independent |

## Flow & State Gaps (FULL)

- Resolve and open the library before announcing readiness. Print `AssetWeave MCP ready on stdio.` on stderr even when the library was refused. A refused open does not start a retry timer. `--help` remains a separate command that writes usage to stdout; the serve path writes only JSON-RPC there.
- Enable `avoid_print` in the root `analysis_options.yaml`. Windows CI runs `dart analyze --fatal-infos`, so a stray `print` fails analysis even in paths the stdout protocol tests do not exercise.
- Let the pinned SDK negotiate supported versions. If it selects one below the floor, select its latest supported version instead. The client can decline the resulting version. The server does not register prompts, resources, completions, logging, or any sampling behavior.
- In `transport.dart`, put a bounded byte splitter before UTF-8 decoding. LF delimits frames and a preceding CR is part of the terminator. Discard an unfinished frame on EOF. Marshal SDK replies and frame errors through the same stdout sink. No protocol logging sink is installed.
- Take the tool names, descriptions, hints, strict schema fields, and dispatch functions from the same operation descriptors. Register each tool with `validateArguments: false` so the SDK cannot return a different error shape or reject a name before the core trims it. The core decoders enforce project validation and produce the `INVALID_REQUEST` envelope. Advertise the limit on the trimmed name in the field description rather than setting a max length on the raw input. The core descriptor for `catalog_project` validates the canonical UUID at the wire field `projectId`. Reuse the UUID rule for `--project`. An omitted argument object means `{}`; a supplied non-object is invalid. No history, update, SQL, or cursor code runs in the adapter.
- On a ready library, a completed call maps its value to text and `structuredContent.data`, or its error object to both text and `structuredContent.error`. Known core errors use their current JSON fields. Never include a caught exception or stack trace in diagnostics or in a registered tool result.
- Register one shared output schema for the three tools: root `type: "object"`, object-valued `data` and `error` properties, `additionalProperties: false`, and `oneOf` with two branches that require `data` and `error` respectively. The `tools/list` test compares each advertised `outputSchema` with the exact JSON below. An object with both keys matches two branches, and one with neither matches none. `additionalProperties: false` rejects extra fields. The result tests assert a single `data` or `error` key.

  ```json
  {
    "type": "object",
    "properties": {"data": {"type": "object"}, "error": {"type": "object"}},
    "additionalProperties": false,
    "oneOf": [{"required": ["data"]}, {"required": ["error"]}]
  }
  ```

- The advertised list description drops the word `signed` from DESIGN.md:2099 because ADR-024 and the current project catalog contract supersede that cursor claim. The other descriptions and the evidence suffix are unchanged.
- Use the common `0.1.0` version for the console identity and test it against the desktop package version. Run the same protocol tests against the compiled executable in Windows CI after the existing build. Preserve the existing help smoke check. For source runs, invoke the pinned Dart entry point with native build hooks enabled.
- On EOF, drain replies for all complete frames through the transport and flush stdout before closing the `AssetWeave` instance in `finally`. The self-test closes the core before deleting its temporary directory.
- Process tests assert on a protocol response or child exit, never elapsed time. The only timeout is a generous hang guard. Await the child exit and close the app-channel core before deleting the per-test directory. Use one injected clock for every time-dependent path a test compares. The app/MCP test compares IDs, fields, revisions, and actors across processes, not their clocks.
- Give each child isolated `APPDATA` and `LOCALAPPDATA` folders and an explicit test library or `ASSETWEAVE_DATA_DIR`. Set both `TMP` and `TEMP` to the per-test temp parent for self-test assertions. Verify cleanup by listing that parent after exit. For the failure case on Windows, set both variables to an absent directory.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why | Evidence that would change the call |
|---|---|---|---|
| Bounded byte framing | Yes | An unbounded line can allocate before the SDK gets a valid request. | The pinned transport provides equivalent discard and recovery. |
| Shared operation descriptor and envelope helper | Yes | All three tools publish schemas and call the same core rules. | A generated catalogue that preserves the same typed API. |
| SDK argument validation | No, disabled | Core decoders own validation and the error envelope. The SDK returns a different error result and does not apply the core's name normalization. | A single shared validator that preserves these rules and result fields. |
| Raw internal diagnostics on stderr | No | Exception details can contain local paths, and unexpected open failures already lose their cause in the core (`packages/assetweave_core/lib/src/library.dart:184-186`). | A release self-test failure that cannot be diagnosed from the safe error and the bundle contents. |
| Additional write lock, recovery loop, or in-memory catalog | No | The core already owns SQLite transactions and error reporting. | The later cross-process coordination or content-store changes. |
| Project-specific store, implicit project scoping, or workspace inspection | No | This argument is startup configuration; these tools need explicit IDs. | The game-project registry change. |
| Migration, capture round trip, or zip work | No | M1 change 3 ships no new storage schema, capture, or packaging. | The respective roadmap changes. |

## Risks / Trade-offs

- The package is pinned exactly and its types stay in `transport.dart`. The integration tests speak raw JSON-RPC so they do not depend on the same client SDK interpreting the wire results.
- After losing the process, clients cannot tell whether an unacknowledged create committed from the disconnect alone. They can look up existing records before trying again; the adapter does not invent an idempotency key.

## ADRs

- **In force, constraining this change:** ADR-004, ADR-005, ADR-006, ADR-010, ADR-017, ADR-020, ADR-024, ADR-025, ADR-026.
- **To record during apply:** none. Correct the list description in DESIGN.md to reflect ADR-024. Mark M1 MCP internal errors in §6.2 as fixed diagnostics without paths or stack traces. In §18.1 record the unconditional banner, reply flush on EOF, the project-only M1 self-test, and that `--version` is outside M1 change 3.
