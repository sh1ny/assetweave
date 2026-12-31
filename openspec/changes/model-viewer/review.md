# Review

## Metadata

- **Round:** 4, full design at an owner checkpoint
- **Prior round:** Round 3 was APPROVE_WITH_CHANGES with M1 and M2 open. Both are reassessed below.
- **Reviewer:** Claude (claude-opus-5-6)
- **Reviewed:**
  - **Plan:** `proposal.md`, `design.md`, `tasks.md`, the round 3 `review.md` and both delta specs.
  - **Binding design:** `design-note.md`, the state and data parts of `mockup.html`, and the dark `ready-character`, `artwork-character` and `viewer-failed` screenshots.
  - **Decisions:** ADR-009, 013, 015, 016, 019, 022, 032 and 033, `DESIGN.md` §14, `ROADMAP.md` MED-16, `docs/model-viewer-test.md`, and the parser alternatives in the archived `glb-facts` design.
  - **Source:** `glb.dart`, `glb_scene.dart`, `glb_display.dart`, `glb_display_resources.dart`, `media_reader.dart`, `media_runtime.dart`, `model_renderer.dart`, `model_stage.dart`, `model_smoke.dart`, `model_picture.dart`, and the retry part of `media_tile_preview.dart`.
  - **Tests and build:** `glb_display_test.dart`, `glb_budget_test.dart`, `model_stage_test.dart`, `model_open_test.dart`, the `display_models.dart` and `model_proof.dart` fixtures, the smoke check in `tool/release.dart`, `tool/model_pairs.ps1` and `windows.yml`.
- **Not checked:**
  - Nothing was built or run. The run 52847042788 figures are taken as supplied, and the cause of the missing lines stays unknown.
  - Package and spike source is outside this checkout. Claims citing it are unverified here, as A3 says.
  - I did not open the other 63 screenshots or the rest of the test map's files.
  - Tracked status comes from the supplied git status, not a manifest check.
  - Graphics behaviour on other PCs, memory peaks and the longest pause need hardware.

## Findings

### Critical (blocking)

None.

### Moderate

1. **M3: The proof behind the owner's line choice can fail without stopping the build.**
   - **Evidence:** D3 keeps lines on characters because the zero-weight skin passed (`design.md:70-74`). The verifier only requires `zeroPropLines` and `zeroSkinLines` to be booleans, so `false` passes (`tool/release.dart:686-690`). No task makes the skin result mandatory. No task has the release proof check that the zero-weight prop disables both modes.
   - **Consequence:** A driver, SDK or package change could remove the lines from every morphed character while CI stays green. The app would still offer Wireframe and Both. U14a tests the rule, not the pixels.

2. **M4: "Unproven skinning or depth" has no test the app can apply, and the skin proof can miss the known fault.**
   - **No criterion:** The design and spec disable both modes when skinning or depth is unproven (`design.md:68`, `specs/desktop-workbench/spec.md:92`). Neither says how the app decides this for a file. D3 also says there is no universal bone threshold and no guarantee for thin surfaces (`design.md:59-60`).
   - **Coverage gap:** The proof uses 96 joints (`model_proof.dart:42-50`), but admission allows 512 (`glb_display.dart:291`).
   - **Weak check:** The known fault is lines following only the first part's bones. The proof checks total edge pixels and four lit quadrants (`model_smoke.dart:186-190`). The joints fill a 12-column grid from the bottom (`model_proof.dart:160-163`). About the first 55 already reach all four quadrants, so later joints could lose their edges and still pass.
   - **Consequence:** A builder must invent a rule or ignore the clause. A larger rig could show misplaced lines in a mode the page presents as safe.

3. **M5: The approved "couldn't open" screenshots show a file that the settled rules refuse differently.**
   - **Evidence:** Both `viewer-failed` references use `guard_v4.glb` (`mockup.html:348`). It has up to 6 influences per vertex (`mockup.html:212`), which needs a second weight set. S2, D2 and the coordinates scenario give that file "This model can't be shown in 3D" without a retry (`proposal.md:59`, `design.md:46`, `spec.md:111`). The reference shows "The 3D view couldn't open this model" with Try again.
   - **Consequence:** Task 4.5 pairs all 66 references. A faithful fixture gives a different card. Matching the picture without a label would suggest that retrying such a file can help.

### Suggestions

1. **Give a timed-out display read true words.** The failure table allows a retry for a busy or timed-out read (`design.md:176`), but the spec names no card. The current code maps it to the "couldn't open" card (`model_stage.dart:117`), which says the file passed the checks and the 3D view stopped on it. Neither is known. The existing "Reading took too long" text fits.
2. **Fix the busy words after a same-file retry.** After a 30 s deadline, Try again can wait on that file's own unfinished import. "3D is still busy with another model" is then false. "3D is still busy. This model opens when it's free." covers both cases, if the owner agrees.
3. **Decide which card wins after a graphics failure.** The spec limits the sticky card to "subsequent drawable models" (`spec.md:129`). The current controller shows it before reading the file (`model_stage.dart:76-79`), so an unsupported or empty model gets the wrong reason. State that admission runs first.
4. **Bound the check after a draw error.** The known-primitive retry after a live model fails has no stated deadline. The current code sets no timer there (`model_stage.dart:170-189`). Apply the same 30 s deadline and opening notice.
5. **List the U14a cases in task 4.1.** Name a node weight overriding a mesh default in both directions, one mesh used both skinned and unskinned, an excluded LOD with morphs, and a skinned morph beside an unskinned plain mesh.
6. **Prepare the owner for RobotExpressive.** It has facial morphs (`docs/model-viewer-test.md:38-40`). If its face is attached to a bone rather than skinned, the rule disables both line modes. I could not check the file. Record the expected result before the walk.
7. **Mark planning-time citations.** Several ranges have moved since the build began. The display branch is now at `media_runtime.dart:239-245`, and the MED-16 exception is at `DESIGN.md:1809-1812`. The claims still hold.

### Prior findings

- **M1: closed.** The owner's 2026-12-31 choice replaces its premise. `guard_v5.glb` is skinned and shown at rest, so both buttons stay available. D3, the spec and the fixture rule now agree with the references I opened.
- **M2: closed in the plan.** U23 is red, and task 3.3 requires distinct child positions, the placement mask and a check of the imported scene. The current smoke check still opens models without the mask (`model_smoke.dart:246-250`), so red is correct.
- **Round 3 suggestions:** The morph source, tooltip words, U14a references and C4 wording are all resolved.

### Checked without a finding

- **Morph rule:** The cited parse has the node, skin, mesh, target and weight data it needs. Node weights already override mesh defaults in the bounds code (`glb_scene.dart:137-141`).
- **Hostile input and volume:** Verification, chunk checks and budgets run off the page thread before import. Budgets count unused meshes, repeated decodes and clip samples, and work at 10x or 100x is refused. The approved character's arithmetic fits.
- **Ownership and ordering:** There is one open slot, a generation check after each await, and only the newest waiting request survives. A stuck import blocks later 3D until restart, which the plan states.
- **Recovery and reversal:** Retries use fresh reads and resources. Removing the viewer changes no stored data.
- **Alternatives and mechanisms:** The rejected options are reasoned. I found no unnecessary mechanism.
- **ADRs and carried constraints:** I found no conflict. C1 to C6 each have one destination. C2, C3, C5 and C6 are already there.
- **Test map:** Every delta scenario has a row. The only user task is the walk, which asks for human judgment and hardware observations.

## Verdict

The architecture, admission limits and owner's line choice hold up. Three gaps need exact text changes: an optional proof, a safety clause the app cannot apply, and one pair of references that conflicts with a settled refusal. None needs a new design.

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

1. **M3, two edits.**
   - In `design.md`, append to the D3 paragraph that begins "Keep Wireframe and Both available only if":

     > The release proof must pass every line check for the zero-weight skinned morph fixture. For the zero-weight unskinned morph prop, it must show that the app's own rule disables both modes. If either fails, stop for the owner.

   - In `tasks.md`, append to task 4.2:

     > Make `zeroSkinLines` a mandatory release check. Replace the `zeroPropLines` pixel result with a mandatory check that the checked prop disables Wireframe and Both through the app's rule. Keep U14a red until both pass in CI.

2. **M4, five edits.**
   - In `design.md` D3, replace "If the skin path or depth result cannot be trusted, disable both line modes." with:

     > The app cannot judge skinning or hidden-line depth for each file. The release proof covers both for the pinned build and the graphics path it ran on. If it fails, stop for the owner. Lines from the back may show through very thin parts.

   - In `design.md` D3, replace "Keep the existing skinning, depth, cutout and blending restrictions." with "Keep the existing cutout and blending restrictions."
   - In `specs/desktop-workbench/spec.md`, replace "Both line modes stay disabled with a reason for unproven skinning or depth, and Wireframe stays disabled for alpha cutouts or blending." with "Wireframe stays disabled with a reason for alpha cutouts or blending."
   - In `tasks.md`, append to task 4.2, after the text from change 1:

     > Raise both skinned proof fixtures to 512 joints, the admission limit. Check for Wireframe and Both edges at the triangles moved by the last joints, so lines that follow only the first part's bones fail. Stop for the owner if this fails.

   - In `design.md`, append to owner walk step 3:

     > Check whether lines from the back show through thin parts.

3. **M5, `design.md`:** append to the D3 paragraph that begins "The `ready-character` and `artwork-character` references":

   > The two `viewer-failed` references bind that card's layout and words, not the outcome for `guard_v4.glb`. Its second weight set gets the unsupported card without Try again. Make the pair on a labelled test surface with an injected import failure and list this difference for the owner.

CHANGES_APPLIED: no

## Rebuttals

None yet.

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6NCwic2NvcGVfcm91bmQiOjQsImV4dGVuZGVkIjp0cnVlLCJsb2ciOlt7InJvdW5kIjoyLCJyZXBhaXJzIjoiQzEtQzIgYW5kIE0xLU0xMTogYnVkZ2V0IGNvdW50cyBhbmQgZ3VhcmQsIEFEUiBleGNlcHRpb25zLCByZWFkIGFkbWlzc2lvbiBhbmQgZGVhZGxpbmVzLCByZWZ1c2FsIHN0YXRlcywgZmluaXRlIGNvb3JkaW5hdGVzLCByaWcgY29weSwgY29uZGl0aW9uYWwgbGluZSBtb2RlcyBhbmQgb3duZXIgY2hvaWNlcywgb3B0aW9uYWwgbWF0ZXJpYWxzLCByZWxlYXNlIHByb29mLCBhcnR3b3JrIG5hdmlnYXRpb24gYW5kIHJldHJ5IGV2aWRlbmNlLiJ9LHsicm91bmQiOjMsInJlcGFpcnMiOiJEaXNhYmxlIGxpbmVzIG9uIG1vZGVscyB3aXRoIGRyYXduIG1vcnBoIHRhcmdldHMgYW5kIGNhcnJ5IEM0IGludG8gdGhlIGRlc2t0b3AgZGVsdGEgd2l0aCB0aGUgbmVzdGVkIGNhc2UuIn0seyJyb3VuZCI6MywiY2hvaWNlIjoic2NvcGVkLXBhc3MiLCJkZXRhaWwiOiJBcHBseSB0aGUgb3duZXIgY2hvaWNlIHRvIEQzLCBpdHMgc3VtbWFyeSwgdGhlIHN0YWdlIHNjZW5hcmlvIGFuZCBVMTRhOiBhbGxvdyBkcmF3biBtb3JwaCBtZXNoZXMgb25seSBpZiBza2lubmVkIGF0IHplcm8gZWZmZWN0aXZlIHJlc3Qgd2VpZ2h0cy4gTmFtZSB0aGUgY2hlY2tlZCBzb3VyY2UgYW5kIG5vZGUgb3ZlcnJpZGVzLiBSZXNvbHZlIE0xIHdpdGggdGhlIGNoYXJhY3RlciByZWZlcmVuY2VzIGFuZCBtYXRjaGluZyBmaXh0dXJlLCBhcHBseSBNMiB0byBVMjMgYW5kIHRhc2sgMy4zLCBhbGlnbiB0b29sdGlwIHdvcmRpbmcsIG5hbWUgVTE0YSBpbiA0LjEgYW5kIDQuMiBhbmQgdGlnaHRlbiBDNC4ifSx7InJvdW5kIjo0LCJyZXBhaXJzIjoiTTEgb3duZXIgY2hvaWNlIHByZXNlcnZlcyB0aGUgcmVmZXJlbmNlIGNoYXJhY3RlciB3aXRoIHNraW5uZWQgbW9ycGhzIGF0IHplcm8gZWZmZWN0aXZlIHdlaWdodHMuIE0yIG1hcmtzIFUyMyByZWQgYW5kIHJlcXVpcmVzIGFuIGltcG9ydGVkIG1hc2tlZCBwYXJlbnQgd2l0aCBkaXN0aW5jdCBjaGlsZCBwbGFjZW1lbnRzLiBDbGFyaWZpZWQgdG9vbHRpcCwgVTE0YSwgY2hlY2tlZCBpbnB1dHMgYW5kIEM0LiJ9XX0= -->

## Review progress

- Validated round: 4 (scope round 4)
- Repairs before round 2: "C1-C2 and M1-M11: budget counts and guard, ADR exceptions, read admission and deadlines, refusal states, finite coordinates, rig copy, conditional line modes and owner choices, optional materials, release proof, artwork navigation and retry evidence."
- Repairs before round 3: "Disable lines on models with drawn morph targets and carry C4 into the desktop delta with the nested case."
- Owner round 3: `scoped-pass` — "Apply the owner choice to D3, its summary, the stage scenario and U14a: allow drawn morph meshes only if skinned at zero effective rest weights. Name the checked source and node overrides. Resolve M1 with the character references and matching fixture, apply M2 to U23 and task 3.3, align tooltip wording, name U14a in 4.1 and 4.2 and tighten C4."
- Repairs before round 4: "M1 owner choice preserves the reference character with skinned morphs at zero effective weights. M2 marks U23 red and requires an imported masked parent with distinct child placements. Clarified tooltip, U14a, checked inputs and C4."
