# Windows 3D viewer test, 2026-12-30

The owner chose `flutter_scene` for AssetWeave. It passed every automatic
check and draws inside Flutter without a browser runtime. three.js was faster,
but its run stopped during the memory test. Neither viewer has a picture
comparison verdict. The owner chose to proceed without one, replacing the
requirement in step 9 of the [test plan](https://github.com/sh1ny/assetweave/blob/spike/model-viewer-test/spike/model-viewer-test/PLAN.md).
See ADR-032 in [DESIGN.md](../DESIGN.md).

## Build and models

This was one run on one PC. The standalone app's
[Windows x64 release build](https://github.com/sh1ny/assetweave/actions/runs/52706939414)
ran each viewer separately at 1280 × 720.

- Windows 10.0.26300.0, NVIDIA GeForce RTX 4080, driver 32.0.16.1088.
- Flutter 3.50.3, Dart 3.14.3, `flutter_scene` 0.25.1. Impeller reported
  OpenGLESSDF and the RTX 4080. Flutter selects ANGLE over D3D11 on this
  path. The log does not independently confirm the underlying device or
  rule out software fallback.
- three.js 0.188.0, WebView2 SDK 1.0.4443.33, Evergreen runtime
  159.0.4402.78. WebGL reported ANGLE on the RTX 4080 with D3D11.
- Blender 5.3.1 supplied the EEVEE references. The plan specified Blender's
  CC0 studio light converted to half-float EXR, Khronos PBR Neutral and
  sRGB output. Whether all three matched in exposure, light orientation
  and colour processing is unknown.

The five GLBs, in memory test order, were:

1. Private static prop, 4,422 triangles. Texture dimensions unknown.
2. Private 4K prop, 43,342 triangles. Exact texture dimensions unknown.
3. [Fox](https://github.com/KhronosGroup/glTF-Sample-Assets/tree/main/Models/Fox),
   576 triangles. PixelMannen made the model under CC0.
   [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) covers the rig
   and animation by tomkranis and the glTF conversion by AsoboStudio and scurest.
4. [RobotExpressive](https://github.com/mrdoob/three.js/tree/dev/examples/models/gltf/RobotExpressive),
   3,237 triangles. Tomás Laulhé made the model and Don McCurdy added the
   facial morphs. CC0.
5. [Acropora palmerae](https://3d.si.edu/object/3d/acropora-palmerae:164d7942-f18f-42bb-b762-a1b0aa7937a2),
   150,000 triangles. Smithsonian National Museum of Natural History, CC0,
   via [CodePawl](https://huggingface.co/datasets/codepawl/smithsonian-3d-glb).
   This museum scan stood in for a dense AI mesh. The test included no
   AI-generated mesh.

## Timing and motion

After warm-up and a two-second wait, the camera turned 360° around the scan
in ten seconds. Flutter counted raster frames and three.js counted WebGL
callbacks with a changed camera. Neither count measures display refreshes.

| Check | Plan | flutter_scene | three.js |
|---|---|---:|---:|
| Scan compilation before orbit | Record separately | 0 ms reported | 63.8 ms |
| Orbit frames | At least 300 | 922 | 1,000 |
| 95th percentile frame gap | At most 50 ms | 20.6 ms | 10.1 ms |
| Longest frame gap | At most 200 ms | 20.7 ms | 10.2 ms |
| 4K prop open, request to result | No limit | 2.39 to 2.98 s | 0.85 to 1.06 s |
| Pause Fox Walk | Same pose and clock for 2 s | Passed | Passed |
| Seek to 25% and 75% | Within one frame at 30 fps | Both passed | Both passed |
| WebView2 probes | Block HTTPS, WebSocket and navigation | Not applicable | All blocked |

The owner answered **yes** to each question in both viewers. Fox's joints
bent without the skin coming loose. The robot's face changed and returned
when the owner toggled the morph twice. The scan followed the drag smoothly.

## Memory and bad files

After warm-up with all five models, the plan called for ten rounds of five
opens in one process. The script sampled the process tree, including WebView2
children, with each model open and two seconds after closing it. Growth is
the lowest post-close reading in rounds 6 to 10 minus the lowest in rounds
1 to 5. Each counter had a 64 MiB growth limit. Peaks include open models.

| Counter | flutter_scene growth | flutter_scene peak | three.js peak before exit |
|---|---:|---:|---:|
| Private | −14.54 MiB | 1,427.3 MiB | 2,162.7 MiB |
| Dedicated GPU | −15.00 MiB | 782.6 MiB | 579.4 MiB |
| Shared GPU | +1.125 MiB | 142.0 MiB | 410.0 MiB |

`flutter_scene` completed all 50 opens. three.js finished seven rounds and
exited with code 4 while closing the first model of round 8. WebView2
reported error `80004005`. The owner may have closed the window around
then. The cause is unknown. Missing samples invalidate the growth comparison
for three.js. The peaks alone cannot establish a leak.

`flutter_scene` reported an error within five seconds for each of five cases
and reopened the good prop in the same process after each one. It rejected
the truncated file, false header length and overstated BIN chunk length.
The plan also allowed the last of these to load because all the data was
present. The app guarded the excessive accessor count before allocation and
treated the missing texture warning as an error. three.js never reached
these checks, so all five outcomes are unknown.

Before the run, the owner agreed that AssetWeave's own reader must check
the GLB length and every chunk length before any viewer opens a file.

## What the pictures did not establish

The owner left all 70 picture questions unanswered. The plan required a yes
for every applicable comparison. The check has no verdict. Agreement
with Blender on parts and silhouette, map placement and colour, material
finishes, the two Walk poses and the facial changes at weights 0, 1, 0
remains unknown.

AssetWeave's Blender reference lacked RobotExpressive's legs and upper arms.
Both viewers showed the whole robot. The bone reset in `reference.py` is the
likely cause, but the test did not prove it. The light also appeared to fall
differently in Blender for an unknown reason.

If AssetWeave ever switches:

> A three.js win selects the renderer only. Drawing it inside the Flutter window, with overlays, input and resizing, is unproven and must be tested before the viewer is built.
