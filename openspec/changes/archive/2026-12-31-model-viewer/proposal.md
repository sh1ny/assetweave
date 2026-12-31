# Turn a captured GLB in the viewer

## Why

The facts tell a reviewer how big a model is but not whether it looks right. The owner chose `flutter_scene` after the Windows test (ADR-032) and approved the page on 2026-12-30. Like `glb-facts`, this is off-milestone. It advances no roadmap exit criterion.

## What Changes

- Draw one checked GLB at rest beside its facts. Turn, pan, zoom and frame it against a grid and a 1.8 m figure. Keep the facts and original available when drawing fails.
- Share the picture backdrop setting. Show centimetres below one metre wherever the app already shows model size.
- Ship the renderer and its light in the Windows ZIP. Keep pictures, model inspection and agent previews independent of 3D startup.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `artwork-media`: distinguish inspection from the desktop's checked display read.
- `desktop-workbench`: model stage, facts column, controls, units and failure states.

## Impact

Windows app, runner, packaging, CI and a bounded read in core. No storage, export, MCP or file limit change. The plan protects against malformed or hostile input, excessive work and weak drivers. Native crashes and hangs remain risks in an in-process renderer. Approval of the plan does not authorize the build.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: One model

- **Choice:** Follow `docs/design/model-viewer/` at `ff3c70e`, including the keys and words. Draw only the placements counted in the facts. Use the existing page and ADR-032.
- **Rejected:** A separate viewer, playback, bundles, thumbnails, model comparison, Unreal export, higher limits and viewing other formats. Playback comes next.
- **Reversal cost:** medium
- **Important:** yes, visible behaviour and dependency boundary
- **Chosen by:** user

### S2: Wireframe and retry, pending owner approval

- **Choice:** Recommend the approved three modes on eligible geometry, subject to the release proof in D3. The owner chooses each amendment below before the build. If the owner declines an exception without choosing an alternative, wait.
- **Rejected:** Treating the overlay as accurate on every skin and scale. The pinned renderer cannot guarantee that. Fixing only model tiles would leave pictures inconsistent.
- **Reversal cost:** low
- **Important:** yes, visible behaviour
- **Chosen by:** agent (recommendations only)

| Pending owner approval | Recommendation | Alternative the reviewer would see |
|---|---|---|
| Shading | Shaded, Wireframe and Both. Disable unsafe line modes with a reason. | Shaded and Both with the same edge safeguards, or wait with facts only. |
| Tile after two timeouts | Defer for pictures and models. "Open to try again" can remain after a successful viewer retry. | Refresh the matching tile and filmstrip on success now. |
| Native failure | Accept that a crash or silent device loss can close or freeze the app. Reported failures keep facts. | Wait for isolation before shipping. |
| Page-thread import and Flutter texture codecs | Allow only for checked 3D. Stop if the near-limit release fixture shows a frame gap above 1 s. | Choose a stricter threshold or wait for an importer that moves the work off the page thread. |
| Display limits | Keep facts but refuse over-budget files under D2. | Adjust limits with release evidence or wait. |
| Waiting | Start the 30 s deadline at the model's own read. While queued show "3D is still busy with another model." | Choose another deadline or wait without a deadline. |
| Refusal copy | Show "This model is too large to show in 3D" without retry. Omit unknown bone counts on the empty card. | Revise the cards before building. |
| KTX2 or other unsafe embedded pictures | Show facts and an unsupported 3D card when failure cannot be bounded or counted. Ordinary failed textures still draw with a notice. | Wait for safe placeholders with an accurate count. |
| Secondary weights and unsupported geometry | Show facts and an unsupported 3D card, not a silently altered pose or partial model. | Wait for faithful support. |
