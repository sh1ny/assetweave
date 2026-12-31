# Review

## Metadata

- **Round:** 3, amendment 84acd0c2eb only
- **Prior round:** Round 2 was APPROVE_WITH_CHANGES, with all 13 Required Changes confirmed as applied.
- **Reviewer:** Claude (claude-opus-5-6)
- **Reviewed:**
  - **Amended lines:** the D3 amendment and D3 summary row in `design.md`, the C4 placement requirement, nested scenario and morph clause in `specs/desktop-workbench/spec.md`, and U14a and U23 in `tasks.md`.
  - **Consistency only:** the rest of those three files, `proposal.md`, the prior `review.md`, the design note, parts of `mockup.html`, one character screenshot, and ADR-009, 013, 015, 016, 019, 022, 032 and 033 in `DESIGN.md`.
  - **Source and tests:** `glb_display_test.dart`, `glb_scene.dart`, `glb_display.dart`, `model_renderer.dart`, `model_smoke.dart`, `model_proof.dart`, `model_stage_test.dart` and the proof checks in `tool/release.dart`.
- **Scope:** a design review of the amended text against hostile files, stalls, driver failure, memory and misleading output. U14a is planned for group 4, so its missing test is not a finding.
- **Not checked:**
  - Implementation quality, the package source, the CI logs and the cause of the missing lines. The run 52847042788 figures are taken as supplied.
  - The commit diff. I located the amended lines from the request and the current files.
  - Nothing was built or run.

## Findings

### Critical (blocking)

None.

### Moderate

1. **M1: The morph rule contradicts the approved character page, and the amendment doesn't say so.**
   - **Evidence:** `guard_v5.glb` has 12 morph targets (`mockup.html:210`). `dark-ready-character.png` shows "12 morph targets" with Wireframe and Both at normal strength. The mockup dims the shading group only as a whole and has no per-mode disabled state (`mockup.html:366`). This affects the six `ready-character` screenshots and the two `artwork-character` screenshots.
   - **Conflict:** The new clause disables both modes for this model (`specs/desktop-workbench/spec.md:93`). The same requirement binds the build to those screenshots, except for individual owner-approved amendments (`spec.md:76`). Task 4.5 pairs the build against them.
   - **Consequence:** A builder who matches the screenshots offers modes that can draw no lines. One who follows the clause gets eight unexplained visual differences. The owner may also not realise that the approved character loses both line modes.

2. **M2: U23 is green, but its test doesn't prove the scenario.**
   - **Evidence:** The scenario says both children "appear in their own positions and the collision mesh does not appear" (`spec.md:80-82`). In the mapped case, neither child has a transform, so their positions are identical (`glb_display_test.dart:230-238`). It checks core's lists and a callback on integer IDs (`glb_display_test.dart:239-257`), not an imported scene.
   - **Gap in the release proof:** `placementOrder` checks positions, but `runModelSmoke` calls `ModelRenderer.open` without `model`, so the placement mask is never applied (`model_smoke.dart:246-261`, `model_renderer.dart:107`).
   - **Consequence:** If the importer swapped the two same-named children, or clearing the parent's mesh affected them, U23 would stay green. C4 exists to prevent that misleading output. The mapped test is still good evidence for order, indices and cardinality.

### Suggestions

1. **Name the source of the morph check in D3.** The model facts' `morphTargets` total already counts only included meshes and ignores weight (`glb_scene.dart:136-142`). Using it needs no new field or scan. The per-mesh rows also list excluded meshes (`glb_scene.dart:244-254`), so checking those would disable lines wrongly.
2. **Confirm the tooltip words with the owner.** The supplied approval covers disabling with a reason, not this sentence. The same page says "12 morph targets", so "shape changes" introduces a second name for one thing. "Lines can't be shown on a model with morph targets" would match.
3. **Name U14a in tasks 4.1 and 4.2.** "U13–U15" and "U13–U14" leave it unclear whether U14a is included.
4. **Tighten the C4 sentence.** "Never hide a mesh's children when it leaves out that mesh" can be read as drawing a child that is itself collision or a higher LOD. "Leaving out a mesh SHALL NOT by itself hide its children" avoids that.

### Checked without a finding

- **Breadth of the rule:** The zero-weight skin did show lines, so the rule disables more than the observed failure. With the cause unknown, one rule for the whole model is simpler and safer than a skin exception, and the design states it openly.
- **Ordering and state:** The check follows LOD and collision exclusion. W skips disabled modes, and the preference returns on the next eligible model, consistent with the session-owned mode.
- **Work bounds and failures:** The amendment adds no import, retry, allocation or render pass. Shaded stays available.
- **ADRs:** I found no conflict with the ADRs listed above. C4's stated destination now exists in the spec.

## Verdict

The morph rule is sound and fits the owner's decision. Two exact text changes are needed: one for the conflict with the approved character page, and one for U23's overstated coverage.

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

1. **M1, `design.md`:** append this to the end of the D3 "Amendment, 2026-12-31" paragraph:

   > This changes the approved character page. `guard_v5.glb` has 12 morph targets, so the six `ready-character` and two `artwork-character` references must show Wireframe and Both disabled, with Shaded selected. The spec's morph clause takes precedence over those references for these two buttons only. List this difference for the owner in the review pairs.

2. **M2, `tasks.md`:** make both edits.
   - In row U23, change the state from `green` to `red`.
   - Append this to task 3.3:

   > Extend the release proof with an excluded collision parent and two counted children that share a name but have different positions. Open it with its placement mask. Check in the imported scene that both children keep their meshes and positions in file order and that the parent has no mesh. Keep U23 red until this and the mapped core test pass in CI.

CHANGES_APPLIED: no

## Rebuttals

None yet.

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6Mywic2NvcGVfcm91bmQiOjMsImV4dGVuZGVkIjpmYWxzZSwibG9nIjpbeyJyb3VuZCI6MiwicmVwYWlycyI6IkMxLUMyIGFuZCBNMS1NMTE6IGJ1ZGdldCBjb3VudHMgYW5kIGd1YXJkLCBBRFIgZXhjZXB0aW9ucywgcmVhZCBhZG1pc3Npb24gYW5kIGRlYWRsaW5lcywgcmVmdXNhbCBzdGF0ZXMsIGZpbml0ZSBjb29yZGluYXRlcywgcmlnIGNvcHksIGNvbmRpdGlvbmFsIGxpbmUgbW9kZXMgYW5kIG93bmVyIGNob2ljZXMsIG9wdGlvbmFsIG1hdGVyaWFscywgcmVsZWFzZSBwcm9vZiwgYXJ0d29yayBuYXZpZ2F0aW9uIGFuZCByZXRyeSBldmlkZW5jZS4ifSx7InJvdW5kIjozLCJyZXBhaXJzIjoiRGlzYWJsZSBsaW5lcyBvbiBtb2RlbHMgd2l0aCBkcmF3biBtb3JwaCB0YXJnZXRzIGFuZCBjYXJyeSBDNCBpbnRvIHRoZSBkZXNrdG9wIGRlbHRhIHdpdGggdGhlIG5lc3RlZCBjYXNlLiJ9LHsicm91bmQiOjMsImNob2ljZSI6InNjb3BlZC1wYXNzIiwiZGV0YWlsIjoiQXBwbHkgdGhlIG93bmVyIGNob2ljZSB0byBEMywgaXRzIHN1bW1hcnksIHRoZSBzdGFnZSBzY2VuYXJpbyBhbmQgVTE0YTogYWxsb3cgZHJhd24gbW9ycGggbWVzaGVzIG9ubHkgaWYgc2tpbm5lZCBhdCB6ZXJvIGVmZmVjdGl2ZSByZXN0IHdlaWdodHMuIE5hbWUgdGhlIGNoZWNrZWQgc291cmNlIGFuZCBub2RlIG92ZXJyaWRlcy4gUmVzb2x2ZSBNMSB3aXRoIHRoZSBjaGFyYWN0ZXIgcmVmZXJlbmNlcyBhbmQgbWF0Y2hpbmcgZml4dHVyZSwgYXBwbHkgTTIgdG8gVTIzIGFuZCB0YXNrIDMuMywgYWxpZ24gdG9vbHRpcCB3b3JkaW5nLCBuYW1lIFUxNGEgaW4gNC4xIGFuZCA0LjIgYW5kIHRpZ2h0ZW4gQzQuIn1dfQ== -->

## Review progress

- Validated round: 3 (scope round 3)
- Repairs before round 2: "C1-C2 and M1-M11: budget counts and guard, ADR exceptions, read admission and deadlines, refusal states, finite coordinates, rig copy, conditional line modes and owner choices, optional materials, release proof, artwork navigation and retry evidence."
- Repairs before round 3: "Disable lines on models with drawn morph targets and carry C4 into the desktop delta with the nested case."
- Owner round 3: `scoped-pass` — "Apply the owner choice to D3, its summary, the stage scenario and U14a: allow drawn morph meshes only if skinned at zero effective rest weights. Name the checked source and node overrides. Resolve M1 with the character references and matching fixture, apply M2 to U23 and task 3.3, align tooltip wording, name U14a in 4.1 and 4.2 and tighten C4."
