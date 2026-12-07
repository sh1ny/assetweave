# Review

## Metadata

- **Round:** 2, confirmation of `APPROVE_WITH_CHANGES`
- **Prior verdict:** `VERDICT: APPROVE_WITH_CHANGES`, `CHANGES_APPLIED: no` (five Moderates, N1–N5; nine Required Changes)
- **Reviewer:** Claude (Opus 5.5), design reviewer
- **Sources read:**
  - **Change files:** `openspec/changes/media-and-viewer/{review.md, design.md, proposal.md, specs/artwork-media/spec.md}`.
  - **Consistency check:** I searched `specs/mcp-stdio/spec.md` and `specs/desktop-workbench/spec.md` for flush, busy, background, refresh and verification wording.
- **Tracked citation re-read:** `apps/assetweave_mcp/lib/src/transport.dart`. Lines 22–24 still hold the `StreamController<String>` and `stdout.addStream(outgoing.stream.map((line) => '$line\n').transform(utf8.encoder))` pipeline that Flow 7 says to replace.
- **Skill files:** The restricted file tools refused both skill files (`codebase-design`, `ce-noslop`) because they are outside the worktree. I applied the criteria given in the request instead: event barriers, one injected clock, temporary libraries, and no prose used as test input.
- **Scope:** This round only confirms the round-2 Required Changes against the owner-approved resolutions. I did not reopen decisions or extend the review.

## Findings

### Critical

None.

### Moderate

None outstanding. Each round-2 Moderate is resolved in the current files:

| Round 2 | Status | Evidence |
|---|---|---|
| N1 Parity M5 preview deviation | Fixed | **"To record during apply"** (design.md l.234) amends DESIGN Appendix C and the ROADMAP M3 exit criterion: the member-4 MCP preview becomes `missing-or-corrupt` after members 0–3 are corrupted, and the thumbnail still finds member 4. It also amends §14.4 to the operation-specific verification scopes.<br>**Flow 9** (l.211) ports M5 with only that preview expectation changed.<br>**Thumbnail half:** the thumbnail requirement still walks past members that fail verification, because only `busy` stops the walk (spec l.79). |
| N2 GIF canvas | Fixed | **Flow 2** (l.204) uses a transparent logical screen, leaves transparent-index pixels transparent, and ignores the global background colour. The background-colour branch is gone.<br>**D5** (l.59) and decision row D5 (l.85) match.<br>**Spec:** the requirement sentence and the scenario "Show only the first GIF frame on a transparent canvas" are at spec l.100 and l.106–109.<br>**Fixture:** Flow 9 generates the offset, transparent-index and non-zero background-index GIF in test code, so no pixel expectation comes from prose. |
| N3 Flush mechanism and memory | Fixed | **Flow 7** (l.209) names the replacement of `transport.dart:22–24` with a serial writer. The writer adds UTF-8 bytes and a newline, awaits `stdout.flush()`, and only then takes the next frame. The original slot is released on its frame's flush.<br>**Marker:** spans before and after the marker are encoded without building a second frame string.<br>**Bounds row** (l.199) states at most four large buffers per admitted original.<br>**A3** (l.92) requires measuring and recording peak resident memory for an exact-at-cap original.<br>**Consistency:** the State table (l.170) and the `mcp-stdio` "retain the response slot until stdout flush completes" (l.101) agree. |
| N4 Viewer refresh trigger | Fixed | **Spec** (l.100): full verification only on open, a candidate or artwork change, Try again, and commits that change the open artwork's record. Other commits SHALL NOT trigger it, and the current member is re-verified before rendering.<br>**Scenario** "Ignore unrelated commits when verifying an open viewer" is at l.127–130.<br>**D1** (l.27) and Flow 1 (l.203) match. |
| N5 Busy outside describe | Fixed | **Thumbnail:** the walk stops on `busy` (spec l.79). The scenario "Do not skip a temporarily busy member" (l.94–96) uses an injected deadline.<br>**Saturated verification:** the bounds requirement (l.29) reads no bytes and reports `decode-limit`/`busy` for every describe member, the thumbnail and MCP previews. The scenario "Refuse verification work before reading files" (l.49–52) holds the slots and queue with gated work and asserts that no integrity claim is made.<br>**Design:** D2 (l.35) and Flow 3 (l.205) match. |

**Required Changes confirmed by evidence:**

1. **RC1:** design.md l.234 records the Appendix C and ROADMAP amendment for parity M5 and replaces the §14.4 verification scope. **Applied.**
2. **RC2:** design.md Flow 9 (l.211) ports M5 with the member-4 preview expectation changed to `missing-or-corrupt`. **Applied.**
3. **RC3:**
   - Flow 2 now has the transparent-canvas wording.
   - Flow 9 replaces the unnamed fixture with a GIF generated in test code (offset rectangle, transparent index, non-zero global background index).
   - **Applied.**
4. **RC4:** The artwork-media requirement sentence and the transparent-canvas scenario cover:
   - logical-screen dimensions,
   - transparent pixels outside the frame rectangle and at the transparent index,
   - no later frame composited.
   - **Applied.**
5. **RC5:**
   - Flow 7 has the serial writer with per-frame `stdout.flush()` and releases the slot on flush.
   - The marker spans are encoded without a second frame string.
   - The citation still matches the source.
   - **Applied.**
6. **RC6:** The bounds row lists 32 MiB raw, the base64 string, the frame string and its UTF-8 bytes, with at most four large buffers. A3 adds the measurement of peak resident memory. **Applied.**
7. **RC7:** The trigger list replaces "on open or refresh" in both the spec requirement and D1, with an added scenario. **Applied.**
8. **RC8:** The thumbnail walk stops on `busy` and reports `decode-limit`/`busy`. The injected-deadline scenario checks that ordinal 1 is never attempted. **Applied.**
9. **RC9:** Saturated verification reads no bytes and reports `busy` for every describe member, thumbnails and MCP previews. The gated-work scenario asserts that describe makes no integrity claim. **Applied.**

The wording differs slightly from the round-2 text in RC4, RC5 and RC7. In each case it keeps the same behavior and testable assertions. All four owner-approved resolutions are reflected:

- the transparent canvas,
- viewer verification only on the named events, with fresh verification of the current member,
- a busy earlier thumbnail that stops the walk,
- saturated verification reported as busy, with no bytes read and no integrity claim.

### Suggestions

The non-blocking round-2 suggestions S1–S6 were optional and are not re-raised. No new suggestions.

## Verdict

All nine Required Changes are present in `design.md` and `specs/artwork-media/spec.md`. They agree with D1, D2, D5 and D6, the State and Bounds tables, and the `mcp-stdio` and `desktop-workbench` deltas. The only tracked citation the repairs added, `transport.dart:22–24`, matches the source. The new scenarios use injected deadlines, gated work and fixtures generated in test code. None reads design prose as input.

VERDICT: APPROVE_WITH_CHANGES

CHANGES_APPLIED: yes

## Required Changes

None outstanding. The reviewer confirms RC1–RC9 (N1–N5) as applied.

## Rebuttals

_(left for author)_

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6Mywic2NvcGVfcm91bmQiOjMsImV4dGVuZGVkIjpmYWxzZSwibG9nIjpbeyJyb3VuZCI6MiwicmVwYWlycyI6IkFsaWduZWQgcHJldmlldyBzY29wZXMgYW5kIGJ1c3kgYnVkZ2V0czsgcGlubmVkIEdJRiBjb3N0cyBhbmQgc3RpbGwgY29tcG9zaXRpb247IGJvdW5kZWQgaGFzaGluZywgZGVjb2RlciBleGl0LCBNQ1Agb3V0cHV0IGFuZCBFT0Y7IHNwZWNpZmllZCBzYWZlIG9yaWdpbmFsIHNhdmVzLCByZXNpemVkIHRpbGVzLCByZWZyZXNoIGNvYWxlc2NpbmcsIGNsb2NrIHNlYW1zIGFuZCB0cmVlIGNvdW50cy4ifSx7InJvdW5kIjozLCJyZXBhaXJzIjoiUmVjb3JkZWQgdGhlIHBhcml0eSBleGNlcHRpb24sIHRyYW5zcGFyZW50IEdJRiBjYW52YXMgYW5kIGZpeHR1cmUsIHNlcmlhbCBzdGRvdXQgZmx1c2ggYW5kIGJ1ZmZlciBjb3VudCwgdGFyZ2V0ZWQgdmlld2VyIHZlcmlmaWNhdGlvbiwgYW5kIGRldGVybWluaXN0aWMgYnVzeSByZXN1bHRzIGZvciB0aHVtYm5haWwgYW5kIHZlcmlmaWNhdGlvbiBhZG1pc3Npb24uIn1dfQ== -->

## Review progress

- Validated round: 3 (scope round 3)
- Repairs before round 2: "Aligned preview scopes and busy budgets; pinned GIF costs and still composition; bounded hashing, decoder exit, MCP output and EOF; specified safe original saves, resized tiles, refresh coalescing, clock seams and tree counts."
- Repairs before round 3: "Recorded the parity exception, transparent GIF canvas and fixture, serial stdout flush and buffer count, targeted viewer verification, and deterministic busy results for thumbnail and verification admission."
