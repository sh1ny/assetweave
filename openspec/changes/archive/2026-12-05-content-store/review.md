# Review

## Metadata

- **Round:** 2
- **Prior review:** Round 1 (Claude CLI, FULL design review), `VERDICT: APPROVE_WITH_CHANGES`, `CHANGES_APPLIED: no`, Required Changes 1–5
- **Reviewer:** Claude CLI
- **Scope:** I rechecked only Required Changes 1–5 from round 1, against the four owner-approved decisions.
- **Files read:**
  - `openspec/changes/content-store/review.md` (round 1)
  - `openspec/changes/content-store/proposal.md`
  - `openspec/changes/content-store/design.md`
  - `openspec/changes/content-store/specs/content-store/spec.md`
  - `openspec/changes/content-store/specs/library-storage/spec.md`
  - `openspec/changes/content-store/specs/mcp-stdio/spec.md`
  - `apps/assetweave_mcp/lib/src/server.dart` (full)
  - `DESIGN.md:524` and `ROADMAP.md:538-540` (CS-12, CS-13, CS-14), found by grep
- **Not read:** The tool would not read the `codebase-design` skill at `C:/Users/bgshi/.agents/skills/codebase-design/SKILL.md` because it is outside the restricted working directory. I applied the review criteria from the request directly.

## Findings and resolution

### RC1 (M1): Startup reconciliation must not hash member bytes. **Resolved.**

- **Design D5** (`design.md:56-62`, new):
  - Reconciliation compares registered identity with the validated manifest.
  - It checks that each member is present, is a regular file, has the expected link count, and has the exact size.
  - It does not read member bytes. Hashing happens only in explicit verification and original reads.
  - Hashing with a cutoff is rejected, with the reason given.
- **Resource Bounds, Walk row** (`design.md:174`):
  - The walk reads at most one bounded manifest (384 KiB) per checked artifact and makes at most one file-information probe per registered member.
  - At 10x/100x entries, I/O is at most 10x/100x per entry. No member data is read.
  - This satisfies the bound ADR-010 asks for in `DESIGN.md:524` ("a full walk would not" be cheap).
- **Flow & State Gaps** (`design.md:183`) and **Risks** (`design.md:198`) now agree with the Walk row. Scan time depends on the number of entries and members, not on their data size. The round-1 contradiction is gone.
- **Spec** (`specs/content-store/spec.md:84`): the requirement says "without hashing members". The scenario "A same-size edit needs a digest check" (`:100-103`) says reconciliation does not report such a change, while explicit verification and original reads refuse it. This matches CS-14 (`ROADMAP.md:540`).
- **Owner decision:** "file facts and manifests with no member hashing". Implemented.

### RC2 (M2): Reservations versus orphan classification. **Resolved.**

- **Spec requirement** (`specs/content-store/spec.md:84`): "incomplete staging (including leftover reservations)". This matches CS-12 (`ROADMAP.md:538`).
- **New scenario** "An orphan and its leftover reservation" (`:91-93`): the report has exactly one published orphan and one incomplete-staging entry. That count rules out also counting `.reserve-<uuid>` as a non-UUID orphan, because that would produce two published orphans.
- **Design Flow & State Gaps** (`design.md:182`):
  - `artwork/.reserve-<uuid>` is classified as incomplete staging "before considering published orphans".
  - When both entries remain, the report has one in each category.
- The stderr counts in the mcp-stdio scenarios therefore no longer depend on an implementation choice.

### RC3 (M3): Publish retry contract after marker removal. **Resolved.**

- **Design D6** (`design.md:64-70`, new):
  - The store makes no automatic retries.
  - Before a successful rename, the holder of the same live reservation may retry explicitly.
  - A marker that is missing because publication already removed it does not block the retry.
  - The stage and manifest must still match the held artifact and operation, and every member must pass the same checks again.
  - A successful rename ends the staged state, even if a later flush or release fails.
- **Failure & Visibility, "Publisher before rename" row** (`design.md:162`): "Same live reservation can explicitly retry after full stage revalidation."
- **Spec scenario** "Explicitly retry a failed rename" (`specs/content-store/spec.md:44-48`):
  - Revalidation does not require the removed marker.
  - Intact content publishes once the rename obstruction is gone.
  - Changed content stays staged and is refused.
  - The store makes no automatic retry.
- **Owner decision:** "explicit retry of fully revalidated staging under the same live reservation". Implemented.

### RC4 (M4): Number handling, strict parser, and malformed-input scenarios. **Resolved.**

- **D3** (`design.md:42`):
  - Every metadata number is converted to IEEE 754 binary64 before serialization, including rounding of integers outside ±(2^53−1).
  - Numbers use the SDK's shortest representation, with ECMAScript spelling for zero and integers.
  - Invalid Unicode, duplicate keys, and non-finite values are rejected.
  - RFC 8785 and JavaScript fixtures are required.
  - This closes the Dart `int` versus JCS divergence that round 1 described.
- **Mechanism Ledger** (`design.md:191`): adds "Strict JSON checks and canonical serializer | Built". The reason given is that `dart:convert` accepts duplicate keys and does not produce JCS ordering or number spelling.
- **Spec:**
  - New scenario "Canonicalize numbers as binary64" (`specs/content-store/spec.md:62-64`): a literal beyond safe integer precision is fingerprinted from its binary64 value with ECMAScript spelling.
  - "Refuse malformed or changed descriptors" (`:66-68`) now covers duplicate keys, a lone surrogate, and a number that converts to infinity.
  - Under the conversion rule, the only "out of range" case is overflow to infinity, so the scenario covers what round 1 asked for.
- **Owner decision:** "RFC 8785 binary64 conversion for all finite metadata numbers". Implemented.

### RC5 (M5): MCP behavior when a scan fails and on non-Windows. **Resolved.**

- **mcp-stdio requirement** (`specs/mcp-stdio/spec.md:7`):
  - Reconciliation runs only on Windows, after a successful open and before the ready banner.
  - It is skipped on non-Windows and after a failed open.
- **New scenario** "The library opens but the scan fails" (`:18-21`):
  - stderr reports the failure with no paths, IDs, input values, or counts.
  - The ready banner still appears.
  - Catalog tools remain available.
- **New scenario** "Start on non-Windows" (`:23-25`): no scan, no reconciliation diagnostic, and startup and tool behavior are unchanged.
- **Design mirrors this:**
  - D4 (`design.md:50`): "On non-Windows MCP skips the scan without an output change", and a failed scan does not make an open catalog unavailable.
  - D1 (`design.md:26`): content operations require Windows "and have no weaker fallback".
- **Source check:** `server.dart:24-35` already has one point between a successful open (`:25-28`) and the banner (`:35`), and an `AssetWeaveError` path (`:29-31`) that skips the scan. The specified order can be implemented without restructuring the adapter.
- **Owner decision:** "silent skip on non-Windows with no unsafe content fallback". Implemented.

### Non-blocking notes (not Required Changes)

- **N1:** The spec says a refused retry leaves changed content staged, but it names no error code for that refusal or for other publish failures. Capture tasks can choose a code. Naming it in the spec would make the scenario stricter.
- **N2:** "Keep names for unreadable or unknown entries" (`specs/content-store/spec.md:95-98`) still says "non-UUID name" without excluding reservations. The orphan-and-reservation scenario and the design's precedence rule already settle this. A short clause such as "other than `.reserve-<uuid>`" would remove the remaining ambiguity for readers.

## Verdict

All five Required Changes from round 1 are present in `design.md` and the delta specs. Each has the requested scenario, and each matches the owner-approved decision:

- reconciliation checks file facts and manifests without hashing members
- explicit retry under the same live reservation after full revalidation
- RFC 8785 binary64 conversion for metadata numbers
- silent skip on non-Windows with no weaker content fallback
- reservations classified as incomplete staging
- a path-free, count-free diagnostic when an MCP scan fails

No Critical issue was found, and no new issue blocks approval.

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

None remaining. Round 1 Required Changes 1–5 are resolved.

CHANGES_APPLIED: yes

## Rebuttals

None. The author's revisions adopted every Required Change from round 1, and none was contested.

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6Miwic2NvcGVfcm91bmQiOjIsImV4dGVuZGVkIjpmYWxzZSwibG9nIjpbeyJyb3VuZCI6MiwicmVwYWlycyI6IkRlZmluZSBzdHJ1Y3R1cmFsIHJlY29uY2lsaWF0aW9uIGFuZCBleGNsdXNpdmUgcmVzZXJ2YXRpb24gY2xhc3NpZmljYXRpb24sIGV4cGxpY2l0IHJldmFsaWRhdGVkIG1hcmtlcmxlc3MgcmV0cnksIGJpbmFyeTY0IGFuZCBzdHJpY3QgSlNPTiBydWxlcywgYW5kIFdpbmRvd3Mtb25seSBzdGFydHVwIHNjYW4gd2l0aCBwYXRoLWZyZWUgZmFpbGVkLXNjYW4gZGlhZ25vc3RpY3MuIn1dfQ== -->

## Review progress

- Validated round: 2 (scope round 2)
- Repairs before round 2: "Define structural reconciliation and exclusive reservation classification, explicit revalidated markerless retry, binary64 and strict JSON rules, and Windows-only startup scan with path-free failed-scan diagnostics."
