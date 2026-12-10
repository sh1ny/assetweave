**Review — decision-ui, Round 5**

# Review

## Metadata

- **Round:** 5
- **Prior round:** Round 4 (APPROVE_WITH_CHANGES, CHANGES_APPLIED: no) found one Moderate, M-14: the asset page and the tree had no single owner or read for slot counts. It also left three Suggestions open: S-11, S-12 and S-13. The owner then recorded a `scoped-pass` that limited repairs to M-14's three Required Changes, with no change to behavior, contract or scope. This round runs the full checklist on the entire current design, as the owner checkpoint requires.
- **Reviewer:** fresh-context subagent (Claude Agent SDK, claude-opus-5-5)
- **Reviewed:**
  - **Change artifacts:** `openspec/changes/decision-ui/proposal.md`, `design.md`, `review.md` (round 4), `.openspec.yaml`, `specs/desktop-workbench/spec.md`, `specs/artwork-decisions/spec.md`, `specs/asset-slot-catalog/spec.md`.
  - **Schema and config:** `openspec/schemas/specwright/schema.yaml` (review checklist, lines 505-600), `openspec/schemas/specwright/templates/review.md`, `openspec/specwright.yaml`.
  - **In-force specs:**
    - `openspec/specs/asset-slot-catalog/spec.md`: requirement headings, and "Read candidate counts and newest-first pages for a slot".
    - `openspec/specs/desktop-workbench/spec.md`: lines 1-100 and 330-399, including "Browse and refresh the slot candidate grid".
    - `openspec/specs/artwork-decisions/spec.md`: requirement headings.
  - **ADRs and architecture:** `DESIGN.md` section index, ADR-030, §21 (Flutter app) and §23 (Testing strategy). The in-force list in design.md (ADR-006, ADR-008, ADR-018, ADR-023, ADR-024; §§12, 20, 21) was checked against the §7 index.
  - **Cited sources, all re-read:**
    - `apps/assetweave_app/lib/src/workbench.dart:640-667,1384-1499`
    - `apps/assetweave_app/lib/src/core_host.dart:38-67,560-581`
    - `apps/assetweave_app/lib/src/media/media_session.dart:115-314,548-699`
    - `apps/assetweave_app/lib/src/media/media_commands.dart:88-107`
    - `apps/assetweave_app/lib/src/catalog_session.dart:203-252`
    - `apps/assetweave_app/lib/src/capture_workbench.dart:75-394`
    - `apps/assetweave_app/lib/src/capture_panels.dart:370-469`
    - `apps/assetweave_app/lib/src/decision_commands.dart:1-88`
    - `packages/assetweave_core/lib/src/asset_slot_catalog.dart:15-164`
    - `packages/assetweave_core/lib/src/catalog_records.dart:18-37`
    - `packages/assetweave_core/lib/src/decisions/decision_catalog.dart:395-439`
    - `packages/assetweave_core/lib/src/store/migrations/0005_decisions.dart:38-55`
    - `packages/assetweave_core/lib/src/asset_weave.dart:308-329`
  - **Supporting evidence:** a repository search for `ReadTreeCounts`, `treeCounts` and `batchSlotCandidateCounts`, and `apps/assetweave_app/test/media_workbench_test.dart:86-112`.
- **Limits:**
  - **Skill not read.** The `codebase-design` skill (`C:/Users/bgshi/.agents/skills/codebase-design/SKILL.md`) is outside this worktree. Read isolation (`--restricted`) blocked it, so its rules were not applied.
  - **Tracking not confirmed.** No shell was available, so `git ls-files` could not run. Every cited path is under the tracked `apps/` and `packages/` trees, and none is a design-time scratch, ignored or outside path. Tracked status was still not confirmed mechanically.
  - **No baseline diff.** `openspec/changes/decision-ui/` is untracked, so there is no committed baseline to diff against. All current text was reviewed as written.
  - **Export lane not read.** The `godot-export` typed contract stays a dependency to verify before export apply (Context; A1 to A3). No other worktree was read, as instructed.

## Findings

### Critical (blocking)

None.

### Moderate

None open.

- **M-14 (round 4): resolved.** All three Required Changes are present and do what they were meant to do.
  - **RC1:** `design.md:211` (Flow & state gaps item 6) names the asset overview read as the only source of shown and hidden candidate counts for the asset page and its open tree. It replaces `ReadTreeCounts`, and the tree keeps showing the shown count.
  - **RC2:** `design.md:179` (the "Overview summaries" Owner cell) says these summaries feed the open tree's slot counts and that no other state refreshes them.
  - **RC3:** `specs/asset-slot-catalog/spec.md:7` now reads "shown and hidden candidate counts". The requirement description is 499 characters, still within the 500 limit.
  - **Code check:** The design matches the code.
    - The tree shows slot rows only for the open asset (`workbench.dart:1396-1400`), and those rows come from the same `_captures.slots` pages the asset page reuses. So the asset overview covers every displayed tree slot.
    - The cited replacement range is accurate: `media_session.dart:250-256` triggers `_readTree`, and `media_session.dart:298-312` performs it.
    - `ReadTreeCounts` has no other caller in the app (repository search). `batchSlotCandidateCounts` (`asset_weave.dart:320-322`) is left for the core to reuse.

### Suggestions

- **S-14: Say that the asset overview stays live while a slot of that asset is open** (Ownership; new in this round).
  - **Why it matters:** The tree shows the open asset's slots, with counts, while the content pane shows `MediaPane` for an open slot (`workbench.dart:1398-1400,1470-1478`).
  - **The ambiguity:** Resource bounds (`design.md:199`) scopes overview calls to "the active view". In that state the active view is a slot, not the asset page. Combined with "no other state refreshes them" (`design.md:179`), an implementer could tie the asset overview to the asset page being displayed.
  - **Consequence:** Tree counts would go stale after an agent capture into the open slot. That breaks the in-force scenario "each shown tree count agrees with the current catalog counts" (`openspec/specs/desktop-workbench/spec.md:352`).
  - **Why it is only a suggestion:**
    - The Lifetime cell ("Current project or asset") already covers this state if read as the destination asset.
    - The existing test `media_workbench_test.dart:105` asserts the tree count with a slot open. It must be ported off `treeCounts`, and the ported test would catch the regression.
  - **Suggested fix:** Add to the "Overview summaries" Lifetime cell: "while the asset or any of its slots, viewer or capture form is open". Note in tasks that `media_workbench_test.dart:105` moves to the overview source.

- **S-15: The overview scenario does not assert the shown and hidden split** (Specs; new in this round).
  - **The gap:** The requirement now promises shown and hidden counts (`specs/asset-slot-catalog/spec.md:7`). The scenario "Count records beyond the loaded page and resolve a hidden selection" sets up a hidden placement, but its THEN and ANDs never say which count it lands in.
  - **Consequence:** A scenario-derived core test could pass with a total. The tree relies on hidden candidates staying out of the shown count.
  - **Why it is only a suggestion:** The in-force UI scenario (`desktop-workbench/spec.md:352`) and the in-force per-slot count requirement still bind the behavior.
  - **Suggested fix:** Add "AND a hidden placement adds to the hidden count, not the shown count, as in the per-slot count read".

- **S-12 (carried from round 4, still open): "View generation" is undefined** (`design.md:179`).
  - Nothing ties the term to `CaptureWorkbench._viewRevision`. That counter changes on project or asset navigation (`capture_workbench.dart:88,341,381`) but not on Load more (`capture_workbench.dart:272-294`).
  - "Replace" does not say whether a refresh merges summaries per record or replaces the whole map.
  - The failure is visible, not silent: the row is marked unavailable and can be retried.
  - **Suggested fix:** Name `_viewRevision` and key summaries by record ID.

- **S-13 (carried from round 4, still open): D5 and Resource bounds describe the call count differently.**
  - D5 says "in a single typed call" (`design.md:62`).
  - Resource bounds says "one catalog overview call … per loaded page" (`design.md:199`).
  - Both are bounded. The existing pattern does the grouping inside one host command (`media_commands.dart:98-103`).
  - **Suggested fix:** Use one phrasing in both places.

- **S-11 (carried from rounds 3 and 4, still open):** Context (`design.md:24`) cites "Retry a failed export".
  - The scenario is now titled "Retry a failed export without repeating Select" (`specs/desktop-workbench/spec.md:126`).
  - The requirement that holds it is "Explain an export independently of its decision" (`specs/desktop-workbench/spec.md:117`).
  - Name the requirement.

- **Remaining checklist, all passed:**
  - **Ownership:**
    - Counts for the asset page and tree have one owner (M-14 resolved).
    - Drafts, histories, stage suggestions and export display each have one owner, a lifetime and an invalidation rule.
    - The grid header's per-slot `counts` stays a separate, pre-existing read for the active slot's grid. That is unchanged by this change and not a second writer of tree counts.
  - **Failure:**
    - An unknown create outcome, a host lost after a write, and a failed overview, history or export read each have a visible owner and a retry that is safe.
    - None of them replays automatically.
  - **Bounds:**
    - Pages are at most 50 rows, with at most 24 previews per row.
    - Stage suggestions read 50 decisions and return at most 20 values.
    - Thumbnails decode at most two at a time per surface.
    - Polls coalesce into one follow-up.
    - All of these hold at 10x and 100x.
  - **Ordering:** The design covers each of these:
    - Stale replies are fenced by generation.
    - Undo is guarded by the revision Select returned (D3).
    - A rival selection during Reject becomes a conflict.
    - History gaps are bridged without inferring overlap from revision numbers (D8).
    - A newer slot, target or attempt invalidates export consent (D4).
  - **Decisions:**
    - Every Decision is `Chosen by: user`, and each has a real alternative that was rejected.
    - The design is coherent with:
      - ADR-006: the app never supplies an instruction.
      - ADR-008: export failure does not roll back a selection.
      - ADR-018: hidden placements are kept, not purged.
      - ADR-024: cursors are scoped by order (D1).
      - DESIGN §21.1: query generations, and per-form drafts in memory.
  - **Over-engineering:** Every entry in the mechanism ledger passes its test. The change adds no new schema, store, queue or path parser.
  - **Specs:**
    - Every requirement in the three deltas has a failure or edge scenario.
    - Every THEN can be asserted.
    - No testable scenario is routed to a person.
  - **Test rules:** Item 7 (`design.md:212`) matches DESIGN §23.
  - **Claims:** Every cited range re-read supports its claim. This includes:
    - the existence-only create guards (`asset_slot_catalog.dart:27,140-141`)
    - no expected revision on `CreateCatalogInput` (`catalog_records.dart:23-34`)
    - the ascending `$table/$id` seek (`decision_catalog.dart:408-432`)
    - the unique `audit_event_id` (`0005_decisions.dart:48`)
    - the poll cadence (`catalog_session.dart:211-247`)
  - **Assumptions:** A1 to A3 cover the export dependency, which is verified before export apply.
  - **Carried constraints:**
    - C1 to C8 each have exactly one destination.
    - The new "sole count source" rule is covered by C8 together with the in-force tree-count scenario.

## Verdict

VERDICT: APPROVE

## Required Changes

None.

<!-- yes (applied, and re-checked by the reviewer - only the reviewer sets it) | no (outstanding) | n/a (any other verdict) -->
CHANGES_APPLIED: n/a

## Rebuttals

<!-- Author: fixed (cite) or rebutted (reason) per finding. A Critical/Moderate rebuttal counts only once marked "accepted by reviewer". -->

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6NSwic2NvcGVfcm91bmQiOjUsImV4dGVuZGVkIjp0cnVlLCJsb2ciOlt7InJvdW5kIjoyLCJyZXBhaXJzIjoiUmVjb3JkZWQgb3duZXIgY2hvaWNlcyBmb3IgZ3JvdXBlZCBvdmVydmlldyByZWFkcywgYm91bmRlZCBzdGFnZSBzdWdnZXN0aW9ucywgZGlyZWN0LVNlbGVjdCBwcmV2aWV3IGFuZCBoaXN0b3J5IGdhcHM7IHJlbW92ZWQgdGhlIG92ZXJsYXBwaW5nIGRlbHRhIGJsb2NrLCBkb2N1bWVudGVkIGV4cG9ydCBkZXBlbmRlbmNpZXMgYW5kIHVua25vd24gY3JlYXRlIG91dGNvbWVzLCBhbmQgY29ycmVjdGVkIHRoZSBjaXRhdGlvbiBhbmQgY29uc3RyYWludHMuIn0seyJyb3VuZCI6MywicmVwYWlycyI6Ik1hZGUgdGhlIGxvYWRlZC1wYWdlIGFuZCBwcmV2aWV3IGJvdW5kcyBleHBsaWNpdCwgYWRkZWQgdGhlIGdyb3VwZWQgcGVyLXNsb3QgZGVwZW5kZW5jeSwgZ2F0ZWQgY3Jvc3MtY3V0dGluZyBleHBvcnQgY2xhdXNlcywgYW5kIGNhcnJpZWQgdGhlIG5vLWZhbi1vdXQgY29uc3RyYWludC4ifSx7InJvdW5kIjo0LCJyZXBhaXJzIjoiTm8gZWRpdHMgYWZ0ZXIgdGhlIGNvbmZpcm1hdGlvbjsgcmV2aWV3IHRoZSBmdWxsIGRlc2lnbiwgaW5jbHVkaW5nIHRoZSB0aHJlZSBhY2NvbXBhbnlpbmcgZG9jdW1lbnRhdGlvbiBjbGFyaWZpY2F0aW9ucy4ifSx7InJvdW5kIjo0LCJjaG9pY2UiOiJzY29wZWQtcGFzcyIsImRldGFpbCI6IlN0YW5kaW5nIG93bmVyIGFwcHJvdmFsIGZvciBkb2N1bWVudGF0aW9uLW9ubHkgY2hlY2twb2ludHMgd2l0aCBubyBjcml0aWNhbCBmaW5kaW5nOiBjbGFyaWZ5IHRoYXQgdGhlIGFscmVhZHktYXBwcm92ZWQgZ3JvdXBlZCBhc3NldCBvdmVydmlldyBpcyB0aGUgc29sZSBzb3VyY2Ugb2YgZXhpc3Rpbmcgc2hvd24gYW5kIGhpZGRlbiBjYW5kaWRhdGUgY291bnRzIGZvciB0aGUgYXNzZXQgcGFnZSBhbmQgdHJlZS4gVGhlIHRyZWUga2VlcHMgc2hvd2luZyB0aGUgc2hvd24gY291bnQuIE5vIGJlaGF2aW9yLCBjb250cmFjdCwgb3Igc2NvcGUgY2hhbmdlLiJ9LHsicm91bmQiOjUsInJlcGFpcnMiOiJNYWRlIHRoZSBncm91cGVkIGFzc2V0IG92ZXJ2aWV3IHRoZSBzaW5nbGUgc291cmNlIG9mIHNob3duIGFuZCBoaWRkZW4gY2FuZGlkYXRlIGNvdW50cyBmb3IgYm90aCB0aGUgYXNzZXQgcGFnZSBhbmQgdHJlZS4gVGhlIGRpc3BsYXllZCB0cmVlIGNvdW50IHJlbWFpbnMgc2hvd24gb25seS4ifV19 -->

## Review progress

- Validated round: 5 (scope round 5)
- Repairs before round 2: "Recorded owner choices for grouped overview reads, bounded stage suggestions, direct-Select preview and history gaps; removed the overlapping delta block, documented export dependencies and unknown create outcomes, and corrected the citation and constraints."
- Repairs before round 3: "Made the loaded-page and preview bounds explicit, added the grouped per-slot dependency, gated cross-cutting export clauses, and carried the no-fan-out constraint."
- Repairs before round 4: "No edits after the confirmation; review the full design, including the three accompanying documentation clarifications."
- Owner round 4: `scoped-pass` — "Standing owner approval for documentation-only checkpoints with no critical finding: clarify that the already-approved grouped asset overview is the sole source of existing shown and hidden candidate counts for the asset page and tree. The tree keeps showing the shown count. No behavior, contract, or scope change."
- Repairs before round 5: "Made the grouped asset overview the single source of shown and hidden candidate counts for both the asset page and tree. The displayed tree count remains shown only."
