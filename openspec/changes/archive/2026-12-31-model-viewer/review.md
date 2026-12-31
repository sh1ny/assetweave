# Review

## Metadata

- **Round:** 5, full design at an owner checkpoint
- **Prior round:** Round 4 was APPROVE_WITH_CHANGES with M3, M4 and M5 open. All three are reassessed below.
- **Reviewer:** Claude (claude-opus-5-6)
- **Reviewed:**
  - **Plan:** `proposal.md`, `design.md`, `tasks.md`, the round 4 `review.md` and both delta specs.
  - **Binding design:** `design-note.md`, the model and state data in `mockup.html`, and the dark `viewer-failed`, `ready-character` and `ready-prop-wireframe` screenshots.
  - **Decisions:** `DESIGN.md` ADR-009 to ADR-033 and §14.3–14.4, the MED-16 row in `ROADMAP.md`, and `docs/model-viewer-test.md`.
  - **Core source:** `glb.dart`, `glb_scene.dart`, `glb_display.dart`, `glb_display_resources.dart`, `media_reader.dart` and `media_runtime.dart`.
  - **App source:** `model_renderer.dart`, `model_stage.dart` and `model_smoke.dart`, plus the retry lines in `media_tile_preview.dart`.
  - **Tests and build:** `glb_display_test.dart`, `glb_budget_test.dart`, `model_stage_test.dart`, `model_open_test.dart`, the `display_models.dart` and `model_proof.dart` fixtures, the smoke check in `tool/release.dart`, `tool/model_pairs.ps1` and `windows.yml`.
- **Not checked:**
  - Nothing was built or run. The run 52847042788 figures are taken as supplied, and the cause of the missing lines stays unknown.
  - Package and spike source is outside this checkout. Claims citing it are unverified here, as A3 says.
  - I did not open the other 63 screenshots, the archived `glb-facts` design or the workbench test files in the test map.
  - Tracked status comes from the supplied git status, not a manifest check.
  - Graphics behaviour on other PCs, memory peaks, the longest pause and the 512-joint result need a release run or hardware.

## Findings

### Critical (blocking)

None.

### Moderate

None.

### Suggestions

None of these blocks the build. Items 1 to 6 carry over from round 4 because they still apply.

1. **Give a timed-out display read true words.** The failure table allows a retry for a busy or timed-out read (`design.md:176`), but the spec names no card. The current code uses the "couldn't open" card (`model_stage.dart:117`), which says the 3D view stopped on the file. The existing "Reading took too long" text fits better.
2. **Fix the busy words after a same-file retry.** After a 30 s deadline, Try again can wait on that file's own unfinished import. "3D is still busy with another model" is then false. The wording is approved, so ask the owner before changing it.
3. **Run admission before the sticky graphics card.** The spec limits that card to "drawable models" (`specs/desktop-workbench/spec.md:129`). The current controller shows it before reading the file (`model_stage.dart:76-79`), so an empty or unsupported model gets the wrong reason.
4. **Bound the check after a draw error.** The known-primitive retry after a live model fails has no stated deadline, and the current code sets no timer (`model_stage.dart:170-190`). Use the same 30 s deadline and opening notice.
5. **List the U14a cases in task 4.1.** Name these four:
   - a node weight overriding a mesh default in both directions
   - one morph mesh placed both skinned and unskinned
   - an excluded LOD with morphs
   - a skinned morph beside an unskinned plain mesh
6. **Prepare the owner for RobotExpressive.** It has facial morphs (`docs/model-viewer-test.md:38-40`). If its face is attached to a bone rather than skinned, the rule disables both line modes. I could not check the file. Record the expected result before the walk.
7. **Run the 512-joint proof first in group 4.** A failure stops the build for the owner and could change the line modes. Finding that out before the stage and page work avoids rework.
8. **Adapt the skin fixture, not just its count.** It stores joints as 8-bit values (`model_proof.dart:103-108`), which cannot address joints above 255. Its 12-column grid and triangle size also need to shrink so the last triangles stay separate and in view. The planned last-joint check should catch either mistake.
9. **Clear the sticky state when the device check passes.** Today it clears only after a model draws (`model_stage.dart:164-167`). If Try again proves the device but that file then fails to import, the next model still says 3D can't start on this PC. The design already says to clear it on proven recovery (`design.md:168`). Cover this case in U20 while task 3.2 is open.
10. **Settle required WebP.** The current check refuses every file with any required extension (`glb_display.dart:124`). D4 blocks a required extension only when the importer ignores it, and ADR-033 allows WebP textures. Either admit required `EXT_texture_webp` or record the stricter rule.
11. **Name the cutout tooltip and the near-limit file's source.** The spec requires a reason for disabling Wireframe on cutouts but gives no words. The walk needs the generated near-limit GLB, which stays out of the ZIP. A separate CI artifact would supply it.

### Prior findings

- **M3: closed.** D3 and task 4.2 now make the zero-weight skin result mandatory. They also require proof that the app's own rule disables both modes on the zero-weight prop. The verifier still accepts any boolean (`tool/release.dart:686-690`), which is pending planned work.
- **M4: closed.** The clause the app could not apply is gone from D3 and the spec. The owner's choice is recorded in the decision summary. Task 4.2 tests both skinned fixtures at the 512-joint admission limit and checks edges at the last joints, which targets the known fault. The walk now checks thin parts.
- **M5: closed.** D3 limits the two `viewer-failed` references to layout and words, names the correct card for `guard_v4.glb`, and lists the difference for the owner.
- **M1 and M2: still closed.** The morph rule agrees with the character references. U23 stays red until the imported-scene check and the core test both pass.
- **Round 4 suggestion 7:** The moved citations are planning-time ranges. The claims I checked still hold, so I do not raise it again.

### Checklist results

- **Ownership and ordering:** One app-level controller owns the open slot. Generation checks follow each await, and only the newest waiting request survives. A stuck import blocks later 3D until restart, which the plan states.
- **Failure and retry:** Every listed failure has an owner, a recovery and someone who sees it. Retries use fresh reads and resources. Native crashes and silent device loss are accepted risks.
- **Work bounds at scale:** Verification, chunk checks and budgets run off the page thread before import. They count unused meshes, repeated decodes and clip samples. Work at 10× or 100× is refused. The approved character fits.
- **Hostile input:** The checked buffer is the one opened. External references are never followed, and unbounded formats are refused.
- **Evidence and assumptions:** Unproven claims are labelled. The 512-joint proof is planned, not claimed. It covers the graphics path it runs on, as D3 says.
- **Decisions and alternatives:** The owner's choices are recorded with rejected options and reversal costs. I found no missing alternative that would change the plan.
- **ADRs:** I found no conflict. ADR-033 and the MED-16 exception are already in `DESIGN.md`.
- **Carried constraints:** C1 to C6 each have exactly one destination. C2, C3, C5 and C6 are already there.
- **Test and user task mapping:** Every delta scenario has a row. The only user task is the walk, which asks for human judgment and hardware observations.
- **Unnecessary mechanisms:** I found none. The plan rejects a cache, automatic retry, a fork, a second parser, a custom edge renderer and a separate host.
- **What can be deleted:** No planned feature. Task 4.2 already replaces the `zeroPropLines` pixel result. The old "pending" labels are redundant, but the owner chose to keep them as history.

## Verdict

The three round 4 repairs are in the plan and agree with the specs, tasks and binding design. The full pass found nothing that breaks a requested behaviour, exposes the app to a listed threat or breaks what works on main. The remaining notes are for the builder or the owner.

This approves the design only. The 512-joint proof, the mandatory morph checks and the hardware stop rule must still pass during the build.

VERDICT: APPROVE

## Required Changes

None.

CHANGES_APPLIED: n/a

## Rebuttals

None.

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6NSwic2NvcGVfcm91bmQiOjUsImV4dGVuZGVkIjp0cnVlLCJsb2ciOlt7InJvdW5kIjoyLCJyZXBhaXJzIjoiQzEtQzIgYW5kIE0xLU0xMTogYnVkZ2V0IGNvdW50cyBhbmQgZ3VhcmQsIEFEUiBleGNlcHRpb25zLCByZWFkIGFkbWlzc2lvbiBhbmQgZGVhZGxpbmVzLCByZWZ1c2FsIHN0YXRlcywgZmluaXRlIGNvb3JkaW5hdGVzLCByaWcgY29weSwgY29uZGl0aW9uYWwgbGluZSBtb2RlcyBhbmQgb3duZXIgY2hvaWNlcywgb3B0aW9uYWwgbWF0ZXJpYWxzLCByZWxlYXNlIHByb29mLCBhcnR3b3JrIG5hdmlnYXRpb24gYW5kIHJldHJ5IGV2aWRlbmNlLiJ9LHsicm91bmQiOjMsInJlcGFpcnMiOiJEaXNhYmxlIGxpbmVzIG9uIG1vZGVscyB3aXRoIGRyYXduIG1vcnBoIHRhcmdldHMgYW5kIGNhcnJ5IEM0IGludG8gdGhlIGRlc2t0b3AgZGVsdGEgd2l0aCB0aGUgbmVzdGVkIGNhc2UuIn0seyJyb3VuZCI6MywiY2hvaWNlIjoic2NvcGVkLXBhc3MiLCJkZXRhaWwiOiJBcHBseSB0aGUgb3duZXIgY2hvaWNlIHRvIEQzLCBpdHMgc3VtbWFyeSwgdGhlIHN0YWdlIHNjZW5hcmlvIGFuZCBVMTRhOiBhbGxvdyBkcmF3biBtb3JwaCBtZXNoZXMgb25seSBpZiBza2lubmVkIGF0IHplcm8gZWZmZWN0aXZlIHJlc3Qgd2VpZ2h0cy4gTmFtZSB0aGUgY2hlY2tlZCBzb3VyY2UgYW5kIG5vZGUgb3ZlcnJpZGVzLiBSZXNvbHZlIE0xIHdpdGggdGhlIGNoYXJhY3RlciByZWZlcmVuY2VzIGFuZCBtYXRjaGluZyBmaXh0dXJlLCBhcHBseSBNMiB0byBVMjMgYW5kIHRhc2sgMy4zLCBhbGlnbiB0b29sdGlwIHdvcmRpbmcsIG5hbWUgVTE0YSBpbiA0LjEgYW5kIDQuMiBhbmQgdGlnaHRlbiBDNC4ifSx7InJvdW5kIjo0LCJyZXBhaXJzIjoiTTEgb3duZXIgY2hvaWNlIHByZXNlcnZlcyB0aGUgcmVmZXJlbmNlIGNoYXJhY3RlciB3aXRoIHNraW5uZWQgbW9ycGhzIGF0IHplcm8gZWZmZWN0aXZlIHdlaWdodHMuIE0yIG1hcmtzIFUyMyByZWQgYW5kIHJlcXVpcmVzIGFuIGltcG9ydGVkIG1hc2tlZCBwYXJlbnQgd2l0aCBkaXN0aW5jdCBjaGlsZCBwbGFjZW1lbnRzLiBDbGFyaWZpZWQgdG9vbHRpcCwgVTE0YSwgY2hlY2tlZCBpbnB1dHMgYW5kIEM0LiJ9LHsicm91bmQiOjQsImNob2ljZSI6InNjb3BlZC1wYXNzIiwiZGV0YWlsIjoiUmVwYWlycyBhbHJlYWR5IG1hZGUgaW4gZTU0ZDE3NGQ4OTogTTMgbWFuZGF0b3J5IG1vcnBoIGNoZWNrcywgTTQgcmVsZWFzZS1sZXZlbCBza2lubmluZyBhbmQgZGVwdGggcHJvb2Ygd2l0aCB0aGUgb3duZXIgZGVjaXNpb24gdG8gdGVzdCA1MTIgam9pbnRzIG9uIGV2ZXJ5IGJ1aWxkLCBhbmQgTTUgZmFpbHVyZS1yZWZlcmVuY2UgY2xhcmlmaWNhdGlvbi4ifSx7InJvdW5kIjo1LCJyZXBhaXJzIjoiTTMgbWFuZGF0b3J5IG1vcnBoIGNoZWNrcywgTTQgcmVsZWFzZS1sZXZlbCBza2lubmluZyBhbmQgZGVwdGggcHJvb2Ygd2l0aCB0aGUgb3duZXIgZGVjaXNpb24gdG8gdGVzdCA1MTIgam9pbnRzIG9uIGV2ZXJ5IGJ1aWxkLCBhbmQgTTUgZmFpbHVyZS1yZWZlcmVuY2UgY2xhcmlmaWNhdGlvbiBpbiBlNTRkMTc0ZDg5LiJ9XX0= -->

## Review progress

- Validated round: 5 (scope round 5)
- Repairs before round 2: "C1-C2 and M1-M11: budget counts and guard, ADR exceptions, read admission and deadlines, refusal states, finite coordinates, rig copy, conditional line modes and owner choices, optional materials, release proof, artwork navigation and retry evidence."
- Repairs before round 3: "Disable lines on models with drawn morph targets and carry C4 into the desktop delta with the nested case."
- Owner round 3: `scoped-pass` — "Apply the owner choice to D3, its summary, the stage scenario and U14a: allow drawn morph meshes only if skinned at zero effective rest weights. Name the checked source and node overrides. Resolve M1 with the character references and matching fixture, apply M2 to U23 and task 3.3, align tooltip wording, name U14a in 4.1 and 4.2 and tighten C4."
- Repairs before round 4: "M1 owner choice preserves the reference character with skinned morphs at zero effective weights. M2 marks U23 red and requires an imported masked parent with distinct child placements. Clarified tooltip, U14a, checked inputs and C4."
- Owner round 4: `scoped-pass` — "Repairs already made in e54d174d89: M3 mandatory morph checks, M4 release-level skinning and depth proof with the owner decision to test 512 joints on every build, and M5 failure-reference clarification."
- Repairs before round 5: "M3 mandatory morph checks, M4 release-level skinning and depth proof with the owner decision to test 512 joints on every build, and M5 failure-reference clarification in e54d174d89."
