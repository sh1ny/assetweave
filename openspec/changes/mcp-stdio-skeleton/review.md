# Review

## Metadata

- **Round:** 4
- **Prior round:** Round 3 confirmed the round-2 required change (`avoid_print` lint at `design.md:185`) and recorded APPROVE_WITH_CHANGES with CHANGES_APPLIED: yes. Pre-ship then sent the design back because carried constraints C1 and C7 had no destination in the actual diff.
- **Reviewer:** fresh-context agent (Claude Code, claude-opus-5-5)
- **Reviewed:**
  - `openspec/changes/mcp-stdio-skeleton/design.md:86-97` (Carried constraints) and the round-3 `review.md`.
  - The doc comment on `serveStdio` at `apps/assetweave_mcp/lib/src/transport.dart:18-19`.
  - The doc comment on `_listProjects` at `packages/assetweave_core/lib/src/catalog_operations.dart:58-63`.
  - The C9 destination at `apps/assetweave_mcp/test/stdio_test.dart:369-371`.
  - ADR-005 at `DESIGN.md:405-418` and ADR-024 at `DESIGN.md:774-784`.
  - A workspace search for `package:dart_mcp` imports in `*.dart`.

  This round checks only that C1 and C7 now have destinations. The previous rounds approved the rest of the design, and this round does not re-review it.

C1 at `design.md:88` points to the doc comment on `serveStdio` in `transport.dart`. That comment, at `transport.dart:18`, says: "Only this file imports `dart_mcp` (ADR-005). The core owns tool contracts." It states the same rule as ADR-005 at `DESIGN.md:409-410`, and the code matches it. The search found one `package:dart_mcp` import, at `transport.dart:7`.

C7 at `design.md:94` points to the doc comment on `_listProjects` in `catalog_operations.dart`. That comment, at `catalog_operations.dart:58-59`, says: "Pass the core page through unchanged. The transport does not sign, unwrap, or bind its cursor. Cursor validation stays in the catalog (ADR-024)." It keeps the core cursor and result shape and rules out transport-side signing or binding, as ADR-024 requires at `DESIGN.md:776-784`. The code matches the comment. `catalog_operations.dart:63` returns `core.listProjects(PageInput.fromJson(input)).toJson()` without changing it.

Neither ADR was edited. Each constraint has exactly one destination. In the change artifacts, only `design.md` is modified (git status). `proposal.md` and `specs/mcp-stdio/spec.md` are unchanged, so no requirement or scenario changed. The two doc comments add no behavior. Both are currently uncommitted changes in the working tree. Pre-ship will find them once they are committed with the implementation.

## Findings

### Critical (blocking)

None.

### Moderate

None.

### Suggestions

None.

## Verdict

VERDICT: APPROVE

## Required Changes

None.

CHANGES_APPLIED: n/a

## Rebuttals

None.

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6NCwic2NvcGVfcm91bmQiOjQsImV4dGVuZGVkIjpmYWxzZSwibG9nIjpbeyJyb3VuZCI6MiwicmVwYWlycyI6IkNsYXJpZmllZCBzaGFyZWQgdmFsaWRhdGlvbiBhbmQgdGVzdHM7IHJlY29yZGVkIG93bmVyLWFwcHJvdmVkIEVPRiBkcmFpbiwgc3RhcnR1cCBiYW5uZXIsIHdpcmUgaXNzdWUgcGF0aCwgZml4ZWQgZGlhZ25vc3RpY3MsIGFuZCAtLXZlcnNpb24gYm91bmRhcnkuIn0seyJyb3VuZCI6MywicmVwYWlycyI6IkFkZGVkIHRoZSByZXF1aXJlZCBhdm9pZF9wcmludCBsaW50IHRvIHRoZSBpbXBsZW1lbnRhdGlvbiBkZXNpZ247IG5vIGJlaGF2aW9yLCBjb250cmFjdCwgb3Igc2NvcGUgY2hhbmdlLiJ9LHsicm91bmQiOjQsInJlcGFpcnMiOiJSZWNvcmQgQzEgYW5kIEM3IG5leHQgdG8gdGhlIGNvZGUgdGhhdCBlbmZvcmNlcyB0aGUgZXhpc3RpbmcgQURSczsgbm8gc2NvcGUgb3Igd2lyZSBjb250cmFjdCBjaGFuZ2UuIn1dfQ== -->

## Review progress

- Validated round: 4 (scope round 4)
- Repairs before round 2: "Clarified shared validation and tests; recorded owner-approved EOF drain, startup banner, wire issue path, fixed diagnostics, and --version boundary."
- Repairs before round 3: "Added the required avoid_print lint to the implementation design; no behavior, contract, or scope change."
- Repairs before round 4: "Record C1 and C7 next to the code that enforces the existing ADRs; no scope or wire contract change."
