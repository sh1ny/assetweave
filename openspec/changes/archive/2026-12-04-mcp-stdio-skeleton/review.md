# Review

## Metadata

- **Round:** 6 (FULL design, scoped pass on owner item 305)
- **Prior round:** Round 5 returned APPROVE_WITH_CHANGES with three Moderate findings on the output-schema amendment: no explicit object root, no assertion method for the rejection cases, and no open task for C11. It listed four required edits to the spec, the design and tasks.
- **Reviewer:** fresh-context subagent (Claude Code, claude-opus-5-5)
- **Reviewed:** `openspec/changes/mcp-stdio-skeleton/proposal.md`, `design.md`, `specs/mcp-stdio/spec.md`, `tasks.md` (bookkeeping only), and the prior `review.md`. Cited sources: `apps/assetweave_mcp/lib/src/transport.dart:1-165`, `apps/assetweave_mcp/test/stdio_test.dart:1-110,311-455`, `packages/assetweave_core/lib/src/catalog_operations.dart:1-80`, `packages/assetweave_core/lib/src/library.dart:60-224`, `packages/assetweave_core/lib/src/asset_weave.dart:1-50`, `packages/assetweave_core/lib/src/projects.dart:285,331` (list ordering), `DESIGN.md:237,1680-1704`, and `ROADMAP.md:131,272,848,858`. This harness has no git access, so I checked the Context citations against the current tracked files, not against blob `0b65ff2`. Every cited range still contains the claimed behavior: nonrecursive `directory.create()` at `library.dart:136`, the version check at :134, FTS5/DQS at :208-221, `open` with channel and clock at `asset_weave.dart:11-23`, and create/get/list/close at :31-48. I did not read the `dart_mcp` 0.5.2 sources because they are outside the checkout.

## Findings

### Critical (blocking)

None.

### Moderate

None.

### Suggestions

- **Status of the prior findings.** All three are resolved in the current artifacts:
  - **Explicit object root.** The spec now requires root `type: "object"` in the requirement (spec :72) and in the scenario (spec :77). The design states it in prose and in the JSON literal (design :200, :204).
  - **Rejection method.** The `tools/list` test now compares each advertised schema with an exact JSON literal (design :200-209). That literal is sound:
    - Each `oneOf` branch requires its own key, so `{data, error}` matches two branches and `{}` matches none.
    - `additionalProperties: false` rejects any extra field.
    - The `data` and `error` properties are object-typed. That covers every result the adapter emits, because each `invoke` returns a `Map` (`catalog_operations.dart:20`) and `_failure` emits `error.toJson()` (`transport.dart:108-114`).
    - Acceptance is still asserted by `_payload`, which checks for exactly one key (`stdio_test.dart:355-362`).
  - **Task for C11.** Task 3.1 names C11 and requires a red run before implementation. It also requires a re-run against the compiled Windows executable and marking row 17 green (`tasks.md:35-37`). The current test checks `required: ['data']` and the `data`-only key set (`stdio_test.dart:88-89`), so it will fail against the new literal as intended.
- **Feasibility.** The literal uses `oneOf`, which the `ObjectSchema(...)` constructor at `transport.dart:44-48` may not expose. The file already wraps raw maps with `ObjectSchema.fromMap` (`transport.dart:54`), and that route keeps the exact literal and the C1 import boundary. Because the test uses deep map equality, key order does not matter.
- **Full checklist, no new findings.** I re-checked each item against the current artifacts:
  - **State and ownership.** The table at design :163-170 still matches the code. The amendment adds no state: the schema is a process-lifetime constant built from static metadata.
  - **Failure and visibility.** The amendment changes no payloads, no `isError` values and no text mirrors. Existing `{error}` results now conform to the advertised schema, which closes the masking risk named in D7.
  - **Bounds.** The schema is a constant size independent of input. The 4 MiB frame cap and core page limits are unchanged.
  - **Ordering and EOF.** D5 and C10 are unaffected.
  - **Deterministic Windows process tests (owner's rules).** These hold in the current harness:
    - Assertions wait on replies or child exit (`stdio_test.dart:407-446`).
    - The 5-minute `Timeout` is used only as a hang guard (:26).
    - `dispose` awaits the child exit (:448-453).
    - The temp-directory teardown is registered in `setUp`, before session and app-core teardowns, so it runs last (:29-53).
    - The only injected clock is the app core's. Cross-process checks compare IDs, fields, revisions and actors. List order is `name, id` (`projects.dart:285`), so no assertion depends on a fixed timestamp compared with the child's real clock.
  - **ADRs.** C1/ADR-005 holds (`transport.dart:18`). C7/ADR-024 holds (`catalog_operations.dart:58-59`). The decisions match DESIGN §18.2 (:1690-1691) and ROADMAP MCP-3 (:848).
  - **Mechanism ledger.** It needs no new row, because the schema reuses the existing shared registration path.
  - **Carried constraints.** C1–C11 each have one destination. C11's destination is the "Register strict tool contracts" requirement, and its scenario is assertable through the exact-literal test.
- **Optional wording fix.** `DESIGN.md:1690` describes the output schema as "Exactly one object-valued field, `data` or `error`" without mentioning the object root. The spec governs this change and the root is pinned there, so nothing needs to change now. If the line is ever touched again, adding "root `type: \"object\"`" would keep the later 65-tool registration from repeating the combinator-only shape.

## Verdict

VERDICT: APPROVE

## Required Changes

None.

CHANGES_APPLIED: n/a

## Rebuttals

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6Niwic2NvcGVfcm91bmQiOjYsImV4dGVuZGVkIjp0cnVlLCJsb2ciOlt7InJvdW5kIjoyLCJyZXBhaXJzIjoiQ2xhcmlmaWVkIHNoYXJlZCB2YWxpZGF0aW9uIGFuZCB0ZXN0czsgcmVjb3JkZWQgb3duZXItYXBwcm92ZWQgRU9GIGRyYWluLCBzdGFydHVwIGJhbm5lciwgd2lyZSBpc3N1ZSBwYXRoLCBmaXhlZCBkaWFnbm9zdGljcywgYW5kIC0tdmVyc2lvbiBib3VuZGFyeS4ifSx7InJvdW5kIjozLCJyZXBhaXJzIjoiQWRkZWQgdGhlIHJlcXVpcmVkIGF2b2lkX3ByaW50IGxpbnQgdG8gdGhlIGltcGxlbWVudGF0aW9uIGRlc2lnbjsgbm8gYmVoYXZpb3IsIGNvbnRyYWN0LCBvciBzY29wZSBjaGFuZ2UuIn0seyJyb3VuZCI6NCwicmVwYWlycyI6IlJlY29yZCBDMSBhbmQgQzcgbmV4dCB0byB0aGUgY29kZSB0aGF0IGVuZm9yY2VzIHRoZSBleGlzdGluZyBBRFJzOyBubyBzY29wZSBvciB3aXJlIGNvbnRyYWN0IGNoYW5nZS4ifSx7InJvdW5kIjo1LCJyZXBhaXJzIjoiUmVjb3JkIG93bmVyLWFwcHJvdmVkIGV4Y2x1c2l2ZSBkYXRhL2Vycm9yIG91dHB1dCBzY2hlbWE7IHByZXNlcnZlIGJvdGggcGF5bG9hZHMgYW5kIHRvb2wgZXJyb3IgYmVoYXZpb3IuIn0seyJyb3VuZCI6NSwiY2hvaWNlIjoic2NvcGVkLXBhc3MiLCJkZXRhaWwiOiJPd25lciBpdGVtIDMwNTogb25lIG1vcmUgcGFzcyBsaW1pdGVkIHRvIGV4cGxpY2l0IG9iamVjdCByb290LCBleGFjdCBzY2hlbWEgYXNzZXJ0aW9uLCBhbmQgdGFzayBib29ra2VlcGluZyBmb3IgdGhlIGFwcHJvdmVkIG91dHB1dC1zY2hlbWEgYW1lbmRtZW50LiJ9LHsicm91bmQiOjYsInJlcGFpcnMiOiJFeHBsaWNpdCBvYmplY3Qgcm9vdCBhbmQgZXhhY3Qgb25lT2Ygc2NoZW1hIHRlc3Q7IHRyYWNrZWQgdGFzayAzLjEuIE5vIGZ1cnRoZXIgY29udHJhY3QgY2hhbmdlLiJ9XX0= -->

## Review progress

- Validated round: 6 (scope round 6)
- Repairs before round 2: "Clarified shared validation and tests; recorded owner-approved EOF drain, startup banner, wire issue path, fixed diagnostics, and --version boundary."
- Repairs before round 3: "Added the required avoid_print lint to the implementation design; no behavior, contract, or scope change."
- Repairs before round 4: "Record C1 and C7 next to the code that enforces the existing ADRs; no scope or wire contract change."
- Repairs before round 5: "Record owner-approved exclusive data/error output schema; preserve both payloads and tool error behavior."
- Owner round 5: `scoped-pass` — "Owner item 305: one more pass limited to explicit object root, exact schema assertion, and task bookkeeping for the approved output-schema amendment."
- Repairs before round 6: "Explicit object root and exact oneOf schema test; tracked task 3.1. No further contract change."
