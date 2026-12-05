# Review

## Metadata

- **Round:** 4 (the owner-approved scoped repair pass after round 3; a full checklist of the current design)
- **Prior round:** Round 3, `APPROVE_WITH_CHANGES` / `CHANGES_APPLIED: no`. It had two Moderate findings: final-sigma properties came from the SDK with no CI check, and D2's provenance and Unicode versions were not recorded. Required Changes 1–2 covered them. The owner chose `scoped-pass`, limited to documenting the existing Unicode versions and adding a Dart-only property check with provenance evidence. Behavior, contract and scope stay the same.
- **Reviewer:** fresh-context reviewer (Claude Code, claude-opus-5-5)
- **Reviewed:**
  - **Change artifacts:** `proposal.md`, `design.md`, the three delta specs (`asset-slot-catalog`, `library-storage`, `mcp-stdio`), the round 3 `review.md` and `openspec/.specwright/catalog-assets-slots-review-request.txt`.
  - **Design sources:**
    - `DESIGN.md:1086-1131` (catalog schema, to check D1/C7/ADR citations after the §12 edit)
    - `DESIGN.md:1394-1419` (§12 `normalizeName`)
    - `DESIGN.md:2264-2287` (Appendix D pins)
    - `docs/parity/01-domain-schema.md:364`
  - **Code:** `packages/assetweave_core/pubspec.yaml` (`sdk: '3.14.0'`; no `unorm_dart` entry yet, which is expected before apply). `lib/src/normalization/` and `test/vectors/` do not exist yet, which is also expected before apply. The round 3 code citations were not reopened: no code changed, and I re-checked the `DESIGN.md` line citations below.
  - **Rules:** `openspec/schemas/specwright/templates/review.md`.
  - **Not opened:** `C:/Users/bgshi/.agents/skills/codebase-design/SKILL.md`. The file tools are limited to the worktree. I applied the test rules from the brief instead: tests use only shipped code and self-contained fixtures, temporary libraries, one injected clock and event-based synchronization, and correctness never depends on Windows runner latency.

## Findings

### Critical (blocking)

None.

### Moderate

None open. Both round 3 Moderate findings are resolved:

1. **The SDK sigma properties now have a CI check.** Fixed by Required Change 1.
   - **Generator:** D2 (`design.md:38`) has `generate_lowercase.mjs` write Node 24.15.0's `Cased` and `Case_Ignorable` sets as scalar ranges to `packages/assetweave_core/test/vectors/sigma_properties.json`. That is a self-contained fixture.
   - **Test:** a Dart-only CI test compares the SDK's properties to both sets over every Unicode scalar. The test has no clock, no I/O beyond the fixture and no timing dependence, so it meets the Windows test rules.
   - **Rejected text:** it no longer suggests that only the scalar mappings depend on the SDK (`design.md:39`).
   - **C8 and Risks:** both name the property comparison and the identity vectors as the gate before an SDK upgrade (`design.md:85`, `design.md:189`).
   - **Approved behavior unchanged:** the user-approved use of Dart properties at runtime stays, so no decision was reopened.
2. **Provenance and version skew are now stated.** Fixed by Required Change 2.
   - **Stage versions** (`design.md:38`, `design.md:46`):
     - NFKC: `unorm_dart` 0.3.4, Unicode 18.0 (`DESIGN.md:2279`, citation verified)
     - lowercase: Node 24.15.0, Unicode 17.0
     - sigma: Dart 3.14.0 properties, held equal to Node's Unicode 17.0 sets by the CI test
   - **New scalars:** the design states what happens to scalars first assigned in Unicode 18. They get their NFKC decomposition, and a retained new scalar stays unchanged by the lowercase stage. Normalization stability is the argument given for previously assigned characters, and it is correct: a string of characters assigned in version V normalizes the same way in every later version.
   - **Accepted skew:** C9 records the skew as a deliberate gap with a single destination.
   - **A2:** it records both one-off comparisons (the 465 missing mappings plus the dotted I difference, and the property-set equality), names D2 as the dependent decision and points to the fixture and CI test for verification.
   - **Summary table:** the D2 row matches the new wording (`design.md:68`).

### Suggestions

1. **Give the A2 evidence a path.** A2 says "Keep the comparison result as apply evidence" but names no location. When writing tasks, choose a checked-in path (for example under `packages/assetweave_core/test/vectors/` or the change folder) so the evidence for the 465 mappings and the dotted I difference outlives the session. The property claim is already covered by the CI test.
2. **Pin C9 with a vector.** `normalize.json` comes from Node 24.15.0, which uses Unicode 17.0 NFKC, so it cannot include a Unicode 18.0 compatibility character. Nothing executable therefore pins C9's accepted skew. Add a small hand-written vector with its source noted: one Unicode-18-only compatibility character whose 18.0 decomposition lowercases, and one retained new scalar that stays unchanged. A future `unorm_dart` or table upgrade that changes either would then fail visibly, as C8 intends.
3. **Pin the whitespace set too.** The whitespace stage also uses Unicode data, since ECMAScript `WhiteSpace` includes every `Zs` character. The design does not say whether trimming uses Dart's `\s`, `String.trim`, or an explicit list. Zs changes are very rare. Still, an explicit constant set, emitted by the generator or written in `normalize_name.dart`, would leave the SDK supplying only the sigma properties, which is what D2 claims.
4. **Carried over from round 3, Suggestion 1, and still open:** have the generator write the Node version, Unicode version and a content hash as constants in `lowercase_data.g.dart` and in `sigma_properties.json`, and have a Dart test check them. That would expose a hand edit or a regeneration under a different Node version.
5. **Carried over from round 2:**
   - **Different message for a rename conflict:** renaming a slot to a duplicate name returns `CONFLICT` with a different slot as `current`, under M1's "reload and retry" message. Consider a separate message when you write tasks.
6. **Update the parity note:** `docs/parity/01-domain-schema.md:364` still suggests Dart `toLowerCase` is "similar". A one-line pointer to `DESIGN.md` §12 would keep porters from going back to native lowercasing.

### Rechecked and holding

- **Triage and tier:** T1–T6 evidence is unchanged and `TIER: FULL` holds. Every trigger that applies has its diagram.
- **Citations after the `DESIGN.md` edit:**
  - The §12 edit added two lines after line 1129, so the D1 citation (`DESIGN.md:1089-1129`), C7 (`1125-1126`) and the ADR note (`1118-1124`) still point to the catalog DDL. I checked this.
  - The pin row moved to `2279` and D2 cites `2279`.
- **`DESIGN.md` §12 and Appendix D:** round 3's Suggestion 2 was adopted.
  - `DESIGN.md:1398-1404` names the generator source, the two Unicode versions, the Dart properties and that Node does not run in CI.
  - `DESIGN.md:2279-2280` lists both data sources in the pin table, where someone upgrading the SDK will look.
- **D1 and D3:** unchanged since round 2 and consistent with the specs, C1, C3–C7 and the State, Failure, Resource and Mechanism tables.
- **Specs:**
  - **Coverage:** every requirement in the three deltas still has a happy path and a failure scenario with an assertable THEN.
  - **Unicode scenario:** the lowercase scenario (`İ`/`i̇`, `ΟΣ`/`ος`, Cherokee, Georgian, Osage) still matches D2. The NFKC version split does not affect any of these pairs, because they are all assigned before Unicode 17.
- **Scope:** the scoped pass changed no behavior, wire contract or scope. It adds no new dependency beyond the `unorm_dart` pin already in the proposal's Impact, and Node stays out of runtime and CI.
- **Windows test rules:** the property test and the vector tests are pure and deterministic. The migration, paging and MCP scenarios use temporary libraries, a second connection and event ordering rather than timing.

## Verdict

VERDICT: APPROVE

## Required Changes

None.

CHANGES_APPLIED: n/a

## Rebuttals

None.

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6NCwic2NvcGVfcm91bmQiOjQsImV4dGVuZGVkIjp0cnVlLCJsb2ciOlt7InJvdW5kIjoyLCJyZXBhaXJzIjoiTWFkZSB0aGUgcGxhY2VtZW50IGluZGV4IGRyb3BwYWJsZTsgZG9jdW1lbnRlZCB0aGUgTTUgYW5kIGNhcHR1cmUgaGFuZG9mZnM7IHBpbm5lZCBmaXh0dXJlIGdlbmVyYXRpb247IGNsYXJpZmllZCBtaXNzaW5nIHZpc2liaWxpdHkgZWRpdHMgYW5kIG5vLXB1cmdlIHRlc3QgY292ZXJhZ2UuIn0seyJyb3VuZCI6MywicmVwYWlycyI6IlJlcGxhY2VkIG5hdGl2ZSBEYXJ0IGxvd2VyY2FzZSB3aXRoIGEgcGlubmVkIGdlbmVyYXRlZCB0YWJsZTsgYWRkZWQgY292ZXJhZ2UgZm9yIENoZXJva2VlLCBHZW9yZ2lhbiwgYW5kIE9zYWdlLiJ9LHsicm91bmQiOjMsImNob2ljZSI6InNjb3BlZC1wYXNzIiwiZGV0YWlsIjoiT3duZXIgc3RhbmRpbmcgYXBwcm92YWw6IGRvY3VtZW50IHRoZSBleGlzdGluZyBVbmljb2RlIHZlcnNpb25zIGFuZCBhZGQgYSBEYXJ0LW9ubHkgY2hlY2sgYW5kIHByb3ZlbmFuY2UgZXZpZGVuY2UgZm9yIHRoZSBhcHByb3ZlZCBzaWdtYSBwcm9wZXJ0aWVzOyBubyBiZWhhdmlvciwgY29udHJhY3QsIG9yIHNjb3BlIGNoYW5nZS4ifSx7InJvdW5kIjo0LCJyZXBhaXJzIjoiRG9jdW1lbnRlZCB0aGUgVW5pY29kZSBzdGFnZXMgYW5kIGFkZGVkIGEgRGFydC1vbmx5IGV4aGF1c3RpdmUgcHJvcGVydHkgY29tcGFyaXNvbiBhbmQgcmVwcm9kdWNpYmxlIGV2aWRlbmNlIHBsYW4uIn1dfQ== -->

## Review progress

- Validated round: 4 (scope round 4)
- Repairs before round 2: "Made the placement index droppable; documented the M5 and capture handoffs; pinned fixture generation; clarified missing visibility edits and no-purge test coverage."
- Repairs before round 3: "Replaced native Dart lowercase with a pinned generated table; added coverage for Cherokee, Georgian, and Osage."
- Owner round 3: `scoped-pass` — "Owner standing approval: document the existing Unicode versions and add a Dart-only check and provenance evidence for the approved sigma properties; no behavior, contract, or scope change."
- Repairs before round 4: "Documented the Unicode stages and added a Dart-only exhaustive property comparison and reproducible evidence plan."
