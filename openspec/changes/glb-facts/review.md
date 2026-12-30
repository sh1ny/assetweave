# Review

## Metadata

- **Round:** 2
- **Prior round:** Round 1 returned APPROVE_WITH_CHANGES with nine Required Changes (C1, C2, M1-M7).
- **Reviewer:** fresh-context Claude agent (Claude Agent SDK, Opus 5.6). The coordinator names Astra as the plan's author. I did not verify Astra's model family.
- **Reviewed:**
  - `review.md` (round 1)
  - `design.md`: D3, D4, A2, State & Ownership, Resource Bounds, and Flow & State Gaps
  - `specs/artwork-media/spec.md` and `specs/desktop-workbench/spec.md`: the repaired passages
- **Limits of this review:**
  - This round only confirms the nine Required Changes and the header-only arithmetic added for C1.
  - Nothing was run. The sample files were not available, so I checked the subtraction in the header table but not the observed values.
  - I did not check how `proposal.md` carries the repairs.

## Findings

### Critical (blocking)

None open. C1 and C2 are fixed.

### Moderate

None open. M1-M7 are fixed.

### Suggestions

None new. Round 1's S1-S3 remain non-blocking notes and are not raised again.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

All nine Required Changes are in place. This verdict does not grant the owner approval still pending on D1-D5, including the changed limits and WebP behaviour.

## Required Changes

1. **C1, limits: confirmed.**
   - The new limits are at `specs/artwork-media/spec.md:22`, and the "Read a fully animated character" scenario is at lines 24-26.
   - A2 has the replacement sentence (`design.md:130`). It also says the track sizes are estimates, which is accurate.
   - The header-only arithmetic (`design.md:205-218`) agrees with those limits. All eight "Remaining" values are correct, as are the member overage (71,399,264 bytes), visit remainder (6,389,386) and output remainder (106,074 bytes). The text says these are not full scan or output measurements.
   - The largest eligible member's size is not stated, so I could not recompute its 2,602,132-byte remainder.
2. **C2, WebP textures: confirmed.** D3 step 6 resolves the WebP extension source and reads PNG, JPEG and WebP headers without allocating pixels (`design.md:81`). The scenario is at `specs/artwork-media/spec.md:50-52`.
3. **M1, quantized geometry: confirmed.** D3 step 4 has the `KHR_mesh_quantization` rule in the required position (`design.md:79`). The scenario is at `specs/artwork-media/spec.md:54-56`.
4. **M2, weight sums: confirmed.** D3 step 5 no longer rejects a model over its weight sums. A vertex with no positive weight leaves only size unchecked (`design.md:80`).
5. **M3, morph targets: confirmed.** D3 step 4 reads deltas only for targets with a nonzero initial weight, and an unreadable target at weight zero does not affect size (`design.md:79`).
6. **M4, text caps: confirmed.** Both text caps are gone from Resource Bounds, and the replacement wording is present (`design.md:201`).
7. **M5, saturation: confirmed.** `specs/artwork-media/spec.md:34` separates expiry from saturated verification and reports neither as damage. `specs/desktop-workbench/spec.md:136` maps a timeout or a busy result to "Reading timed out".
8. **M6, link changes: confirmed.** Display and expansion state drops only on disposal or identity change (`design.md:188`). On a link change, the app rereads only the link and does not verify or scan again (`design.md:231`).
9. **M7, morph target meshes: confirmed.** Mesh entries in D4 include `morphTargets` (`design.md:93`).

CHANGES_APPLIED: yes

## Rebuttals

None. Every finding was fixed rather than rebutted.

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6Miwic2NvcGVfcm91bmQiOjIsImV4dGVuZGVkIjpmYWxzZSwibG9nIjpbeyJyb3VuZCI6MiwicmVwYWlycyI6IlJhaXNlZCBjaGFyYWN0ZXIgSlNPTiBhbmQgYXJyYXkgY2FwcyB3aXRoIGhlYWRlciBoZWFkcm9vbSBhbmQgZml4dHVyZTsgYWRkZWQgV2ViUCBhbmQgcXVhbnRpemF0aW9uIGNvdmVyYWdlOyBjbGFyaWZpZWQgemVybyBtb3JwaHMsIHdlaWdodCBoYW5kbGluZywgb3V0cHV0IGJvdW5kcywgYnVzeSwgbGluayBwcm9qZWN0aW9uIGFuZCBwZXItbWVzaCBtb3JwaCBjb3VudHMuIn1dfQ== -->

## Review progress

- Validated round: 2 (scope round 2)
- Repairs before round 2: "Raised character JSON and array caps with header headroom and fixture; added WebP and quantization coverage; clarified zero morphs, weight handling, output bounds, busy, link projection and per-mesh morph counts."
