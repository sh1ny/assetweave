# Design review: model-viewer

- **Round:** 2, confirmation of the 13 Required Changes only
- **Date:** 2026-12-30
- **Author:** Astra
- **Reviewer:** Claude (claude-opus-5-6)
- **Reviewed:** the repaired parts of `proposal.md`, `design.md`, `specs/artwork-media/spec.md` and `specs/desktop-workbench/spec.md`, plus the tracked source lines those repairs cite.
- **Scope:** one checked captured GLB at rest on the Windows viewer. The defend-against list is hostile files, stalls, bad drivers, memory and misleading output.
- **Not checked:** the rest of the plan, package and spike sources, and anything that needs a build or a run.
- **Not an approval:** this confirms text only. Every item marked pending still needs the owner.

## Resolutions

1. **C1, picture and pose budgets: resolved.** Pictures are charged once per decode, and pose work uses the exact formula with a refusal if times cannot be counted (`design.md:183-184`). The fixture must pass every budget or the build stops for the owner (`design.md:188`). The scenario is at `artwork-media/spec.md:40-42`.
2. **C2, page-thread work: resolved.** ADR-009 and ADR-016 are listed as in force. ADR-033 is to record both exceptions, pending owner approval (`design.md:228-229`). The stop condition is now a measured frame gap, with 1 s recommended (`design.md:196`).
3. **M1, stuck earlier import: resolved.** The 30 s deadline starts at the model's own display read, and the new words are marked pending (`design.md:192`). The scenario is at `desktop-workbench/spec.md:114-117`.
4. **M2, budget refusal: resolved.** It has its own card without Try again, pending owner approval (`design.md:46`, `artwork-media/spec.md:38`).
5. **M3, second read: resolved.** The display read runs inside `_runtime.verify` like `describe`, and the cited lines match the source (`design.md:38`). Stored damage replaces the stage, while a limit or timeout after ready facts keeps the facts and shows a model-area card (`design.md:169-170`).
6. **M4, zero and extreme sizes: resolved.** The refusal before import is in D2 (`design.md:46`). The scenario covers triangles sharing one point and 32-bit overflow (`desktop-workbench/spec.md:100-103`).
7. **M5, bone count: resolved.** The empty card shows bones only when the facts report them (`desktop-workbench/spec.md:98`). The change is listed for the owner (`proposal.md:57`).
8. **M6, shading choice: resolved.** The owner sees three guarded modes, Shaded and Both, or waiting (`proposal.md:51`, `design.md:68`). The spec names the exact W cycle and the disabled cases for the recommended option (`desktop-workbench/spec.md:85-86`). D3 requires updating these if the owner chooses differently.
9. **M7, decisions in one place: resolved.** S2 now covers shading, tile, native failure, page-thread work, budgets, deadline, card copy, KTX2 and secondary weights (`proposal.md:49-59`).
   - **Non-blocking note:** S2 says "unsupported 3D card" without quoting its title, "This model can't be shown in 3D". D2 quotes it and marks it pending (`design.md:46`). Include those words when asking the owner.
10. **M8, optional extensions: resolved.** The rule is in D4 and names `crate_v4` as the test (`design.md:82`).
11. **M9, proof before page work: resolved.** A3 makes the linked release proof the first task, and a failed claim stops the build for the owner (`design.md:101`).
12. **M10, old page wording: resolved.** The MODIFIED requirement says "on the model stage with its facts for models" (`desktop-workbench/spec.md:47-70`). It keeps all five existing scenarios.
13. **M11, tile citation: resolved.** The corrected lines match the source, and all three `busy` maps are named with correct locations (`design.md:206`).

## Verdict

All 13 Required Changes are in the plan. No blocking finding remains from round 1.

VERDICT: APPROVE_WITH_CHANGES

CHANGES_APPLIED: yes

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6Miwic2NvcGVfcm91bmQiOjIsImV4dGVuZGVkIjpmYWxzZSwibG9nIjpbeyJyb3VuZCI6MiwicmVwYWlycyI6IkMxLUMyIGFuZCBNMS1NMTE6IGJ1ZGdldCBjb3VudHMgYW5kIGd1YXJkLCBBRFIgZXhjZXB0aW9ucywgcmVhZCBhZG1pc3Npb24gYW5kIGRlYWRsaW5lcywgcmVmdXNhbCBzdGF0ZXMsIGZpbml0ZSBjb29yZGluYXRlcywgcmlnIGNvcHksIGNvbmRpdGlvbmFsIGxpbmUgbW9kZXMgYW5kIG93bmVyIGNob2ljZXMsIG9wdGlvbmFsIG1hdGVyaWFscywgcmVsZWFzZSBwcm9vZiwgYXJ0d29yayBuYXZpZ2F0aW9uIGFuZCByZXRyeSBldmlkZW5jZS4ifV19 -->

## Review progress

- Validated round: 2 (scope round 2)
- Repairs before round 2: "C1-C2 and M1-M11: budget counts and guard, ADR exceptions, read admission and deadlines, refusal states, finite coordinates, rig copy, conditional line modes and owner choices, optional materials, release proof, artwork navigation and retry evidence."
