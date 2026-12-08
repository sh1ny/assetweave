# Review: media-and-viewer, round 5 (full design after the owner-approved M1 repairs)

## Metadata

- **Scope:** A full design-checklist review of the current change, not just a check that round 4's RC1 was done. I rechecked round 4's only open finding (M1) and the separate PNG decoder repair in the working tree.
- **Sources read:**
  - **Change files:** `review.md` (round 4), `proposal.md`, `design.md`, `tasks.md`, `specs/mcp-stdio/spec.md`, and `specs/artwork-media/spec.md` (searched for the PNG and zlib requirements).
  - **Project docs:**
    - DESIGN.md §18.2 (l.1823–1851) and Appendix B (l.2244–2341)
    - DESIGN ADR-009 (l.478–495) and ADR-020 (l.700–718), plus the headings for the other cited ADRs
    - ROADMAP.md MCP-1–MCP-12 (l.795–812)
    - `docs/parity/04-runtime-mcp.md:127,465`
  - **Code and tests:**
    - `catalog_operations.dart:16–84`
    - `catalog_media_operations.dart` (constructor calls)
    - `media/media_wire.dart`
    - `media/media_png.dart`
    - `media_runtime.dart:232–244`
    - `capture_lineage.dart:70`
    - `transport.dart:15–217`
    - `stdio_test.dart:330–389`
    - `media_png_test.dart` (untracked)
    - `media_test.dart:105–128`
- **Skill files:** I couldn't read either skill file because both are outside the worktree and file access is restricted to it. I applied the criteria from your request instead: one catalogue mechanism, direct prose, and tests that use temporary data rather than design prose.
- **Execution:** I had no shell tool in this session, so I did not run any tests or `git diff`. Every result below comes from reading the files.

## Recheck of round 4's M1 (owner-scoped repair)

| Repair | Where | Result |
|---|---|---|
| Remove `†` from `media_original` and `media_preview` | DESIGN.md:2339–2340 | Done. Neither row has the marker. |
| Keep all other markers | DESIGN.md:2325, 2326, 2341 | `capture_operation †`, `capture_files †` and `media_revision_preview †` are all still marked. The legend (l.2249–2251) is unchanged. |
| Update MCP-5 | ROADMAP.md:803 | Done. The *Changed* note says only `capture_files` and `capture_operation` omit the suffix, and the two media tools carry it, "as in DESIGN §18.2". |
| Record the correction in the change design | design.md:235 | Done. It is attributed to the owner, names both edits, and says the descriptions and results stay unchanged. |
| §18.2 unchanged | DESIGN.md:1834–1836 | It still says that only `capture_files` and `capture_operation` lack the suffix, which agrees with the repaired lines. |

**Repaired lines against the contract.** Neither media reply contains captured text:
- `media_original` returns the fixed `_originalLabel` (`media_wire.dart:9`), IDs, the digest, the byte count, the encoding, the URI and base64 (l.56–68).
- `media_preview` returns `status`, the fixed `_previewLabel` (l.10–11), the MIME type and `originalUri`. It also returns either base64, or a fixed sentence or `wireName` as `reason`, with an optional enum name as `detail` (l.74–93).

So the suffix's "labels" refers only to the fixed constants. The fixed labels and the suffix are both still in place.

**Transport and test are unchanged and agree:**
- **Defaults:** `evidence` defaults to `true` (`catalog_operations.dart:24`). Only `capture_files` and `capture_operation` set it to `false` (l.67, l.76). No call in `catalog_media_operations.dart` overrides it.
- **One rule:** the suffix is applied once, at `transport.dart:164`.
- **Test:** `stdio_test.dart:373–383` covers every registered tool, including `media_preview` (l.345) and `media_original` (l.350). It requires the suffix on every tool except the two capture tools, and requires those two to lack it. It checks the descriptions against the `_suffix` constant (l.17–19) in a temporary library, not against design prose. `tasks.md:68` maps this test.

**M1 is resolved.** `docs/parity/04-runtime-mcp.md:127` still describes the prototype's five hand-registered tools. That is a record of the prototype, not a v1 requirement, and ROADMAP MCP-5 now records the change against it.

## Full checklist

| Item | Result |
|---|---|
| **State and ownership** | Every state in the table has one owner and an authoritative copy. The original response slot belongs to the frame writer (`transport.dart:82–105`). It is released after flush (l.74–75) or by the `finally` path (l.77–78), as the table says. |
| **Failure** | Each component in the failure table states what happens, whether a retry is safe, and who finds out. The PNG repair turns a back reference that goes before the decoded output or past the zlib window into a `FormatException`. That becomes `invalid-image` (`media_runtime.dart:242–243`), which is the existing "damaged image" path. |
| **Resource bounds** | All bounds are stated with what happens at the limit and at 10x/100x. The PNG repair tightens the inflate history to a fixed 32 KiB ring (`media_png.dart:191–193`) instead of keeping output history around. That falls within Flow 2 ("cap inflate"), ADR-009 ("bounds expanded PNG … data"), the mechanism ledger's "Header checks, strict bounded decode" row, and A1. It is not a new decision. |
| **Ordering** | Covered: the `describe` and thumbnail order, the busy barrier, the MCP preview precedence (existence, then eligibility, then cap and type) and serial stdout writes. C7 is recorded at `capture_lineage.dart:70`. |
| **Decisions** | S1–S4 and D1–D6 each give a choice, what was rejected, reversal cost and who chose it. The suffix correction does not change a decision: it carries the §18.2 rule into the parity tables. |
| **Mechanisms** | The ledger is complete. The suffix still comes from one catalogue flag and needs no new mechanism. |
| **Requirements** | The mcp-stdio delta (l.48) agrees with §18.2, Appendix B and MCP-5. The artwork-media requirement (l.11, scenario l.23: "zlib … checks" → `invalid-image`) covers the PNG repair. |
| **Test mapping** | Every scenario in the delta specs maps to a named test (`tasks.md:7–79`). |
| **Tracked citations** | Context lines 18–20 and Flow 7's `transport.dart:22–24` (the `addStream` pipeline) are **historical, pre-implementation** citations. The running code has replaced that pipeline with the serial writer (`transport.dart:55–80`), as Flow 7 required. No current claim about the running code depends on those older line numbers. The design's claims about the running code are true of the current code. |
| **Carried constraints** | C1–C10 are unaffected. C10 holds: the slot is released only after `flush()`. |

## Findings

### Critical

None.

### Moderate

None.

### Suggestions

**S1. Commit and map the PNG history test.** `media_png_test.dart` is untracked. If it is left out of the commit, the `media_png.dart` change ships without its regression test.
- When committing, add the file to the task 2.2 evidence or as a supporting row next to "Reject damaged and unsupported inputs distinctly".
- **Optional end-to-end case:** this unit test only checks `pngCopyStart`. A `media_test.dart` fixture would prove the full path from decoder to `invalid-image`. It needs a stored-block or raw-deflate IDAT that starts with a back reference, or that sets CINFO smaller than a later copy distance.
- No design change is needed.

## Verdict

The owner-scoped repairs are correct and stay within the approved scope:
- **Edits:** only the two Appendix B markers, the MCP-5 note and the design record changed.
- **Code and test:** §18.2, the discovery code, the test and the other markers are unchanged, and the test enforces the stated rule.
- **Wire output:** neither media reply contains captured text.
- **PNG repair:** it stays within the approved strict, bounded validation requirement.

The full checklist found no new issue with a concrete consequence beyond S1, which does not block approval.

VERDICT: APPROVE

CHANGES_APPLIED: n/a

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6NSwic2NvcGVfcm91bmQiOjUsImV4dGVuZGVkIjp0cnVlLCJsb2ciOlt7InJvdW5kIjoyLCJyZXBhaXJzIjoiQWxpZ25lZCBwcmV2aWV3IHNjb3BlcyBhbmQgYnVzeSBidWRnZXRzOyBwaW5uZWQgR0lGIGNvc3RzIGFuZCBzdGlsbCBjb21wb3NpdGlvbjsgYm91bmRlZCBoYXNoaW5nLCBkZWNvZGVyIGV4aXQsIE1DUCBvdXRwdXQgYW5kIEVPRjsgc3BlY2lmaWVkIHNhZmUgb3JpZ2luYWwgc2F2ZXMsIHJlc2l6ZWQgdGlsZXMsIHJlZnJlc2ggY29hbGVzY2luZywgY2xvY2sgc2VhbXMgYW5kIHRyZWUgY291bnRzLiJ9LHsicm91bmQiOjMsInJlcGFpcnMiOiJSZWNvcmRlZCB0aGUgcGFyaXR5IGV4Y2VwdGlvbiwgdHJhbnNwYXJlbnQgR0lGIGNhbnZhcyBhbmQgZml4dHVyZSwgc2VyaWFsIHN0ZG91dCBmbHVzaCBhbmQgYnVmZmVyIGNvdW50LCB0YXJnZXRlZCB2aWV3ZXIgdmVyaWZpY2F0aW9uLCBhbmQgZGV0ZXJtaW5pc3RpYyBidXN5IHJlc3VsdHMgZm9yIHRodW1ibmFpbCBhbmQgdmVyaWZpY2F0aW9uIGFkbWlzc2lvbi4ifSx7InJvdW5kIjo0LCJyZXBhaXJzIjoiS2VlcCB0aGUgdW50cnVzdGVkLWV2aWRlbmNlIHN1ZmZpeCBvbiBib3RoIG1lZGlhIHRvb2xzIGFuZCByZW1vdmUgdGhlIHR3byBleGNlcHRpb25zIGZyb20gdGhlIGRpc2NvdmVyeSBzcGVjOyB0aGUgb25seSBleGNlcHRpb25zIGFyZSBjYXB0dXJlX2ZpbGVzIGFuZCBjYXB0dXJlX29wZXJhdGlvbi4ifSx7InJvdW5kIjo0LCJjaG9pY2UiOiJzY29wZWQtcGFzcyIsImRldGFpbCI6IlRoZSBvd25lciBhcHByb3ZlZCByZW1vdmluZyBqdXN0IHRoZSB0d28gbWVkaWEtdG9vbCBleGVtcHRpb24gbWFya2VycyBpbiBERVNJR04gQXBwZW5kaXggQiwgdXBkYXRpbmcgUk9BRE1BUCBNQ1AtNSwgYW5kIHJlY29yZGluZyB0aGUgY29ycmVjdGlvbiBpbiB0aGUgY2hhbmdlIGRlc2lnbi4gREVTSUdOIHNlY3Rpb24gMTguMiwgZGlzY292ZXJ5IGltcGxlbWVudGF0aW9uIGFuZCB0ZXN0LCBhbmQgYWxsIG90aGVyIG1hcmtlcnMgc3RheSB1bmNoYW5nZWQuIn0seyJyb3VuZCI6NSwicmVwYWlycyI6IkNvcnJlY3RlZCB0aGUgdHdvIERFU0lHTiBBcHBlbmRpeCBCIG1hcmtlcnMsIHRoZSBST0FETUFQIE1DUC01IG5vdGUsIGFuZCB0aGUgY2hhbmdlIGRlc2lnbiByZWNvcmQ7IG5vIHRvb2wgZGVzY3JpcHRpb24gb3IgcmVzdWx0IGNoYW5nZWQuIn1dfQ== -->

## Review progress

- Validated round: 5 (scope round 5)
- Repairs before round 2: "Aligned preview scopes and busy budgets; pinned GIF costs and still composition; bounded hashing, decoder exit, MCP output and EOF; specified safe original saves, resized tiles, refresh coalescing, clock seams and tree counts."
- Repairs before round 3: "Recorded the parity exception, transparent GIF canvas and fixture, serial stdout flush and buffer count, targeted viewer verification, and deterministic busy results for thumbnail and verification admission."
- Repairs before round 4: "Keep the untrusted-evidence suffix on both media tools and remove the two exceptions from the discovery spec; the only exceptions are capture_files and capture_operation."
- Owner round 4: `scoped-pass` — "The owner approved removing just the two media-tool exemption markers in DESIGN Appendix B, updating ROADMAP MCP-5, and recording the correction in the change design. DESIGN section 18.2, discovery implementation and test, and all other markers stay unchanged."
- Repairs before round 5: "Corrected the two DESIGN Appendix B markers, the ROADMAP MCP-5 note, and the change design record; no tool description or result changed."
