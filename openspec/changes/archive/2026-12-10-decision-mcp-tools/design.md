# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | MCP dispatch calls the shared operation catalogue and facade. The facade calls decisions and export (`apps/assetweave_mcp/lib/src/transport.dart:156-175,232-244`, `packages/assetweave_core/lib/src/asset_weave.dart:300-334`). |
| T2 State | Yes | Agent calls will reach existing decisions and export state. Selection commits before export runs (`packages/assetweave_core/lib/src/asset_weave.dart:320-334`). No new state is needed. |
| T3 Concurrency | Yes | MCP awaits asynchronous operations and drains outstanding calls at EOF (`apps/assetweave_mcp/lib/src/transport.dart:107-127,232-233`). The app and agent can request the same guarded revision. |
| T4 Boundaries | Yes | Tool schemas and result envelopes are public stdio contracts (`apps/assetweave_mcp/lib/src/transport.dart:140-175,233-247`). |
| T5 Volume | No | This adds no growing store or collection. Export fields enumerate paths for an existing bounded plan; DESIGN §20 and the archived `godot-export` design own exporter bounds. |
| T6 Risk | Yes | The core validates agent authority before deciding, and overwrite retry has its own instruction requirement (`packages/assetweave_core/lib/src/decisions/decision_inputs.dart:140-159`, `packages/assetweave_core/lib/src/export/export_service.dart:213-251`). |

TIER: FULL

## Context

Scope and milestone checks are in `proposal.md`. `catalogOperations` supplies the operation's name, schema, hints, description and invocation (`packages/assetweave_core/lib/src/catalog_operations.dart:16-40,56-101`). `transport.dart` appends the stored-evidence suffix by operation and disables SDK argument validation so the core can return field-specific errors (`apps/assetweave_mcp/lib/src/transport.dart:156-175`). The MCP process opens its library as `Channel.agent` (`apps/assetweave_mcp/lib/src/server.dart:10-22`). The desktop already uses the typed facade for these operations (`apps/assetweave_app/lib/src/decision_commands.dart:10-49,101-125,164-180`).

## Decisions

### D1: Use the existing operation catalogue and typed results

- **Choice:** Add the seven declarations to the core catalogue. Decode JSON shape into the typed arguments and serialize the result with its existing `toJson()`. Preserve the existing transport's success text and `structuredContent.data`, and its error conversion. Carry the authority warning on the four decision tools. As specified by DESIGN §18.2, omit the stored-evidence suffix on the three additive export tools; correct ROADMAP MCP-5's older list of exceptions.
- **Decision descriptions:** Use DESIGN Appendix B as the wording source. `decisions_slot` says `Get current slot selection.` because M4 returns no clips or playback. `decisions_review` uses the listed text. `decisions_select` and `decisions_set_stage` keep the listed meaning and use `ONLY after a specific reported human instruction` to match ROADMAP DEC-21..24. These are v1 description adjustments, not changes to ADR-020's naming or registration rules.
- **Rejected:** Register tools and reconstruct their results in MCP. A second registry could diverge from the typed results and existing strict envelopes.
- **Reversal cost:** Medium once clients call the tools.
- **Important:** yes, binds the public names and the shared interface.
- **Chosen by:** user, through the M4 scope, DESIGN §§5.1 and 18.2, and the requirement for parity with the typed service.

### D2: Keep authority, error order and file safety in the core

- **Choice:** The MCP process uses its existing agent channel. Let the core validate revision guards, instruction content, dispositions, targets, and file replacement. A decision `instruction` is an optional string in the JSON schema so the tool can return `MISSING_AUTHORITY` when it is absent or blank. A decision result can include a failed or blocked export without becoming a tool error. A forced retry requires fresh reported authority and cannot bypass a preserved backup. Do not accept app preview confirmation or expose the clear-policy setting.
- **Export error order:** Preserve the typed method order after argument decoding. `export_retry` validates overwrite authority before it checks slot ID shape and existence (`packages/assetweave_core/lib/src/export/export_service.dart:219-245,254-263`, `packages/assetweave_core/lib/src/export/export_catalog.dart:112-136`). Target edits check the slot, then the saved link, target revision, and path safety in that order (`packages/assetweave_core/lib/src/export/export_service.dart:71-89`). Missing, unknown and wrong-typed wire fields still fail during decoding.
- **Rejected:** Ask for consent from MCP, infer authority from a stored instruction, or run the exporter from the adapter. These paths would change how the core handles authority or bypass its checks.
- **Reversal cost:** High for any change that could displace a human edit.
- **Important:** yes, defines who may make a decision or overwrite a game file.
- **Chosen by:** user, in the assigned authority, error-order and game-file rules.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Scope | Seven M4 tools over existing operations | History, clips, preview or policy tools | Medium | yes | user |
| D1 | Contract | Shared operation catalogue and result serializers | MCP-owned registry and result types | Medium | yes | user |
| D2 | Authority and safety | Core decisions and guarded export | Adapter authority or file actions | High | yes | user |

## Assumptions

None.

## Carried constraints

- **C1:** Stdio uses the explicit agent instruction and preserves the core's error order and revision conflict record. Kind: invariant. Destination: spec: `specs/mcp-stdio/spec.md` → Requirement: Read and record artwork decisions over stdio.
- **C2:** An agent cannot bypass modified-file or unresolved-backup checks or request app-only preview consent. Kind: invariant. Destination: spec: `specs/mcp-stdio/spec.md` → Requirement: Read, configure, and retry slot exports over stdio.
- **C3:** Decision history, clips, preview and policy are not among the seven tools. Kind: deliberate gap. Destination: spec: `specs/mcp-stdio/spec.md` → Requirement: Discover the seven M4 decision and export tools.

## Diagrams

```mermaid
flowchart LR
  Client[MCP client] -->|stdio| MCP[Existing tool dispatch]
  MCP --> Catalogue[Core operation catalogue]
  Catalogue --> Agent[AssetWeave agent channel]
  Desktop[Typed desktop service] --> App[AssetWeave app channel]
  Agent --> Library[(Shared catalog)]
  App --> Library
```

```mermaid
stateDiagram-v2
  [*] --> Submitted
  Submitted --> Refused: malformed, unauthorized or conflict
  Submitted --> Committed: valid selection and current guards
  Committed --> Outcome: export writes, blocks, fails or remains pending
  Outcome --> [*]
  Refused --> [*]
```

```mermaid
sequenceDiagram
  participant A as App process
  participant L as Shared catalog
  participant M as MCP process
  A->>L: Review at revision N
  L-->>A: Commit N+1
  Note over A,M: Stdio parity test waits for the winner's result
  M->>L: Review using the previously observed revision N
  L-->>M: Conflict with the committed record
```

```mermaid
flowchart LR
  Args[JSON arguments] --> Typed[Typed call]
  Typed --> Result[Core record or AssetWeaveError]
  Result --> Wire[Existing data or error envelope]
```

## State & ownership

| State | Owner | Lifetime | Invalidation or rebuild | Authoritative copy |
|---|---|---|---|---|
| In-flight request | Existing stdio dispatch | Until reply or process exit | Drain on stdin EOF; callers reload after a lost reply | Pending request and then the committed core result |
| Catalog decision and authority | Core mutation engine on the caller's channel | Library lifetime | Revision-guard future writes; history stays immutable | Shared catalog |
| Target, attempt and backups | Core exporter under its existing reservation and lease rules | Existing export lifecycle | New plans or supported core recovery | Catalog ledger, checked game files and preserved backups |

## Failure & visibility

| Component | Failure | Recovery and retry | Who sees it |
|---|---|---|---|
| JSON decoding or authorization | No decision writes | Correct input or obtain the specific instruction | Agent receives `INVALID_REQUEST` or `MISSING_AUTHORITY` |
| Guarded decision | Stale guard or missing record | Fetch current state and obtain a new decision as needed; no implicit retry | Agent receives the core error and relevant current snapshot |
| Export after commit | Modified file, held lease, I/O failure, or unresolved backup | Use status and explicit retry; consent never bypasses backup recovery | Agent receives an export outcome in data; the app can read the durable selection |
| Stdio process exit | Reply may be lost after commit | A new connection reads current state before retrying; no transport replay | Client sees EOF |

## Resource bounds

| Work | Bound and behavior | Timeout | At 10x / 100x |
|---|---|---|---|
| JSON input | Existing 4 MiB frame cap rejects a larger frame; the core applies its text and target bounds | Existing stdio policy | Bounds stay per frame; no queue is added |
| Slot or decision reply | One slot or asset and the existing decision and export records; no media payload | Existing invocation and flush behavior | Does not enumerate library history |
| Export work | Core uses the existing per-slot and game-link leases and verified member stream | Existing export deadline and filesystem limits | No adapter buffer, file scan or retry worker |

## Flow & state gaps

1. Use the field list in `specs/mcp-stdio/spec.md`. Reject unknown keys and wrong JSON types before invoking the typed method. For the review enum, use the core's state wire names. For `nextCandidateId`, `stage`, and `relativePath`, check `containsKey` before reading the nullable value. Only explicit `null` can clear a selection, clear stage, or restore a default. Use the positive revision schema for decisions and allow export target revision zero, which denotes no stored target. State the after-trim bounds in schema descriptions rather than applying a raw string bound to instructions or stage. The typed validation also handles cross-field rules before authority (`packages/assetweave_core/lib/src/decisions/decision_inputs.dart:63-159`).
2. Await `reviewCandidate`, `selectCandidate`, and `retryExport`. Value serialization preserves `export: null` versus a typed outcome. Do not map `blocked-modified`, `failed`, or `pending` to `isError`; only raised core errors use the error envelope.
3. If another process commits first, return the current snapshot from the shared revision check. If another selection overtakes a committed decision's export, the exporter reads the latest selection under its lease. Do not compare the returned export audit ID to the initiating request in the adapter or replay the decision after a lost reply.
4. Reuse the stdio process test harness and core open seams. Both processes run the same test time source, initialized with the same instant, for the mutation clock and the export lease clock. Pass both `clock` and `exportWait` through the fixture console; drive `StartupWait(elapsed:, pause:)` with logical time, not `Stopwatch` or a real delay (`packages/assetweave_core/lib/src/asset_weave.dart:51-59,101-108`, `packages/assetweave_core/lib/src/store/startup_wait.dart:3-18`). For the pending case, hold a real slot lease before sending the request and drive only the lease deadline. The service treats a refused lease as busy (`packages/assetweave_core/lib/src/export/export_service.dart:286-325`). To test cross-process revision parity, both sides observe the same revision, then release the second writer after the first commit reply. The existing mixed-channel core test remains the concurrent-writer check (`packages/assetweave_core/test/decision_process_test.dart:16-39`). For backup recovery, use the existing export filesystem fault seam to leave real displaced bytes in a temporary game folder rather than inserting ledger rows (`packages/assetweave_core/test/fixtures/export_process.dart:50-55`). Wait for replies, barriers, and process exits.

## Mechanism ledger

| Mechanism | Build? | Reason |
|---|---|---|
| Seven operation declarations and JSON decoding | Yes | The stdio client needs names, schemas and typed dispatch. |
| Own validation of revision, authority and file safety in MCP | No | The core already owns these rules and supplies the error and result records. |
| New migration, export queue, hash cache, preview or retry policy | No | The existing library and exporter are authoritative; no new state or algorithm is needed. |

## Risks / trade-offs

- A strict decoder can accidentally change which error wins. Test malformed, absent, blank and oversized inputs together with stale guards, and compare structured errors with the typed service where both channels share the rule.
- A structured export outcome can be mistaken for an RPC failure. Test a committed blocked selection and a failed recovery attempt in the normal data envelope, with the on-disk bytes unchanged.

## ADRs

- **In force:** ADR-003, ADR-004, ADR-005, ADR-006, ADR-008, ADR-012, ADR-017, ADR-020 and ADR-031.
- **To record during apply:** none.
