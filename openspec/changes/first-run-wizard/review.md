# Review

## Metadata

- **Change:** first-run-wizard
- **Round:** 2, confirming the required changes
- **Scope:** I checked only the four Required Changes from the prior APPROVE_WITH_CHANGES review. This is not a new scope review.
- **Files read:** `openspec/changes/first-run-wizard/design.md`, `openspec/changes/first-run-wizard/specs/desktop-setup/spec.md`, `openspec/changes/first-run-wizard/specs/desktop-workbench/spec.md`, and the existing requirement at `openspec/specs/desktop-workbench/spec.md:307-318`.
- **Not read:** `review.md`, as instructed. The codebase-design skill at `C:/Users/bgshi/.agents/skills/codebase-design/SKILL.md` was blocked because it is outside the working directory. This confirmation does not apply that skill's guidance.

## Findings

### Critical (blocking)

None.

### Moderate

None.

### Suggestions

- **S1 (optional):** `design.md:219` accepts a replay at R+1 only when "saved targets already include every successful client". "Include" would also accept a target set that something else changed at R+1, as long as it still contains these clients. The case is narrow because the desktop owns the lease and Finish runs one at a time. Changing "include" to "equal the recorded batch" would make the rule stricter. The design also does not say outright that R+1 with missing targets is a conflict, though "an unexpected revision is a conflict" covers it by implication.
- **S2 (optional):** The new "Check a switched library" scenario (`specs/desktop-workbench/spec.md:47-49`) does not say that a dismissal from the previous library is cleared. The requirement text already says so ("until the app closes or switches library"). Adding "and the notice is not suppressed by an earlier dismissal" to the THEN clause would make it testable.

## Verdict

VERDICT: APPROVE_WITH_CHANGES
CHANGES_APPLIED: yes

## Required Changes

1. **Registration replay in the design: confirmed.** `design.md:219` now covers each part:
   - It saves the registration revision and successful file outcomes before the target save.
   - At R, or at the expected R+1, with matching identity, folder and root and the successful clients already saved, the target save counts as complete and adds no revision. It does not rewrite those targets.
   - At R with the targets not yet saved, it submits the recorded batch.
   - A different link or an unexpected revision is a conflict.
2. **Sequence diagram and test barriers: confirmed.**
   - T3 (`design.md:162-165`) now orders the steps: register configs, record the revision and outcomes, save targets, then record results.
   - `design.md:221` adds a barrier after the agent-target commit, alongside the project and link barriers.
3. **Target-save interruption in the setup delta: confirmed.** "Resume after the agent targets were saved" (`specs/desktop-setup/spec.md:126-129`) tests an exit after the target save but before the results are recorded. The retry must report the configured clients, finish without a link conflict, avoid rewriting the configs and leave the link revision where it is.
4. **Startup library check in the workbench delta: confirmed.**
   - The MODIFIED requirement (`specs/desktop-workbench/spec.md:34-49`) keeps both original scenarios word for word: "Show and reopen a counts-only notice" and "Keep a slow, clean or failed scan from blocking capture".
   - It starts one scan per library session.
   - Dismissal now ends when the user switches library.
   - It adds the scenario "Check a switched library".
   - This matches the owner's earlier approval of per-library checks after a switch, and replaces the existing once-per-launch wording at `openspec/specs/desktop-workbench/spec.md:309`.

## Rebuttals

None.

<!-- specwright-design-progress -->
<!-- eyJ2ZXJzaW9uIjoxLCJyb3VuZCI6Mywic2NvcGVfcm91bmQiOjMsImV4dGVuZGVkIjpmYWxzZSwibG9nIjpbeyJyb3VuZCI6MiwicmVwYWlycyI6IlJlcXVpcmVkIGV4aXN0aW5nIGNhdGFsb2dzIG9uIGJvdW5kIHN0YXJ0dXA7IGRlZmluZWQgcHJldmlldywgc2V0dGluZ3Mgcm91dGluZywgc3dpdGNoIG93bmVyc2hpcCwgcmVwbGF5IGFuZCByZXJ1biBjb250cmFjdHM7IGFkZGVkIGV4ZWN1dGFibGUgY2hlY2tzIGFuZCBjb250cmFjdCBzY2VuYXJpb3MuIn0seyJyb3VuZCI6MywicmVwYWlycyI6IlJlY29yZGVkIHN1Y2Nlc3NmdWwgb3V0Y29tZXMgYmVmb3JlIHRhcmdldCBzYXZlIGFuZCBkZWZpbmVkIGl0cyByZXBsYXksIGFkZGVkIHJlc3RhcnQgYmFycmllciBhbmQgc2NlbmFyaW8sIGFuZCBhbGlnbmVkIHRoZSBleGlzdGluZyByZWFkLW9ubHkgY2hlY2sgcmVxdWlyZW1lbnQgd2l0aCBhIGxpYnJhcnkgc3dpdGNoLiJ9XX0= -->

## Review progress

- Validated round: 3 (scope round 3)
- Repairs before round 2: "Required existing catalogs on bound startup; defined preview, settings routing, switch ownership, replay and rerun contracts; added executable checks and contract scenarios."
- Repairs before round 3: "Recorded successful outcomes before target save and defined its replay, added restart barrier and scenario, and aligned the existing read-only check requirement with a library switch."
