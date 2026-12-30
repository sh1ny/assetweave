# Which viewer can AssetWeave use on Windows?

Build both in the first release ZIP. Run them separately on the same files, driver and Blender references. If Flutter GPU fails at startup, the owner can still test three.js that day. Prefer `flutter_scene` if both pass. It draws in Flutter without a browser runtime or a second security boundary.

## Build on `spike/model-viewer-test` only

1. Put a standalone Windows app in `spike/model-viewer-test/app`, outside the root pubspec's member list. Omit `resolution: workspace`. Keep pub and npm locks here. Use Flutter 3.50.3, Dart 3.14.3 and SDK widgets only. One 1280 × 720 viewport shows the current file or error. Drag to orbit. Use keys to reset, close, play, pause, seek and toggle a morph. The script selects the renderer and file order. No product code, facts reader, thumbnails, bundles, animation editor or export.
2. Pin [flutter_scene 0.25.1](https://pub.dev/packages/flutter_scene/versions/0.25.1) (MIT). In `windows/runner/main.cpp`, call `project.set_enable_flutter_gpu(true)` before creating the controller. Keep default Impeller. The package hook builds shaders. Await `Scene.initializeStaticResources()`, then use `Node.fromGlbBytes` at runtime. Reject external URI resolution. Use `AnimationClip` and `setMorphWeights` directly.
3. For `--web`, branch before engine startup. Host [WebView2](https://learn.microsoft.com/microsoft-edge/webview2/concepts/security) in the runner window with the installed Evergreen runtime. [webview_flutter_windows 1.4.0](https://pub.dev/packages/webview_flutter_windows/versions/1.4.0) lacks request and navigation vetoes. Use Microsoft's events directly. Have CMake download `Microsoft.Web.WebView2` 1.0.4443.33 from NuGet with `EXPECTED_HASH SHA512=88d0ce91b8921cd79f29564649972cea032ec8220077cef84cbfce223910574061e345590ded3c78117f0cd0350c05a7be742aa55c876e3d8b19d3f834aa7039`. Bundle [three 0.188.0](https://threejs.org/docs/pages/GLTFLoader.html), GLTFLoader, EXRLoader, OrbitControls and AnimationMixer with esbuild 0.28.2 (both packages MIT). Include notices and Microsoft redistribution terms. Check locked dependencies for advisories before publishing.
4. Install handlers before loading one `NavigateToString` document under 2 MiB including the bundle. Block later navigation, frame navigation and popups. Return 403 for external requests across all contexts and sources. Use a fresh profile without file mapping or a server. The content security policy denies everything except the hashed script, blob images and blob fetches. Pass only the selected GLB through a read-only shared buffer to `parseAsync`. Allow only loader-created blob URLs. Probe HTTPS, WebSocket and navigation. Each must log a matching WebView2 denial or `securitypolicyviolation`. A failed connection alone fails the check. Never change the PC's network settings.
5. Add `.github/workflows/model-viewer-test.yml` for pushes to this branch alone. Reuse `windows.yml`'s pinned checkout, mise, SDK checks and upload action. In the app run locked pub get, `npm ci`, bundle, analyze, test error handling and counters with synthetic data, then `flutter build windows --release --no-pub`. CI tests must never create a `Scene`. Fail on product lock changes. Zip the complete `build/windows/x64/runner/Release` directory with the loader DLL, app-local VC++ runtime, notices and session scripts. Upload only that ZIP, named by SHA. Never merge this branch.

## Before asking the owner for a time

All five self-contained GLBs are in one local folder. The triangle and vertex counts come from each file's JSON block. Keep models, private paths, logs and pictures out of Git and CI.

| Role | File and terms | Triangles |
|---|---|---:|
| Static | Private static prop, local use only | 4,422 |
| 4K | Private 4K prop, local use only | 43,342 |
| Rig | [Fox.glb](https://github.com/KhronosGroup/glTF-Sample-Assets/tree/main/Models/Fox), 162,852 bytes. PixelMannen CC0, rig and conversion CC BY 4.0. Keep credits. | 576 |
| Morph | [RobotExpressive.glb](https://github.com/mrdoob/three.js/tree/dev/examples/models/gltf/RobotExpressive), 463,988 bytes. CC0, Tomás Laulhé, morphs by Don McCurdy. | 3,237 |
| Dense scan, standing in for a dense AI mesh | [Acropora palmerae](https://3d.si.edu/object/3d/acropora-palmerae:164d7942-f18f-42bb-b762-a1b0aa7937a2), Smithsonian NMNH, CC0 1.0. [CodePawl engine GLB](https://huggingface.co/datasets/codepawl/smithsonian-3d-glb/blob/60f313bd9895ba9495fa6500e5371b1f7d402684/engine/acropora-palmerae-164d7942/acropora-palmerae-164d7942.glb). One mesh with 87,789 vertices, 32-bit indices and three embedded 2048 × 2048 JPEGs. No Draco or meshopt. | 150,000 |

## One sitting, 35 minutes expected, 60 booked

6. Nothing launches until the owner picks a time. Run `session.ps1 -Models <folder> -Out <private-folder>` from the extracted ZIP. Allow 10 minutes for preflight and references. Save SHA-256s, versions, Windows build, GPU and driver. Run Blender 5.3.1 in background with factory settings and auto-execution off. Import the five good GLBs and any extra owner-supplied AI model, never the malformed files. Save front and three-quarter EEVEE PNGs, camera settings, Fox Walk poses and robot face close-ups. Quit Blender before timing.

   Use Khronos PBR Neutral and sRGB output in all three programs. Use Blender's CC0 `datafiles/studiolights/world/studio.exr` as the sole light, at strength 1 and zero rotation in Blender coordinates. Match axes and framing, disable extra effects and fix exposure at 0 EV. Bundle the EXR as trusted lighting data, separate from model input.

7. Allow 15 minutes for both automated runs. Save timestamped CSV samples, logs and viewport PNGs per renderer. Run these checks in release mode. Keep failures even if the script continues with the other renderer.

| Check | Measurement and rule |
|---|---|
| Backend | Save Flutter's Impeller log and `FlutterEngine::GetGraphicsAdapter` name. For OpenGLES or OpenGLESSDF, Flutter 3.50.3 `egl/manager.cc` selects ANGLE over D3D11, including WARP software fallback. Save WebGL's unmasked renderer separately. Record unresolved details as unknown without blocking the choice. |
| Orbit | Await `Scene.warmUp` or `WebGLRenderer.compileAsync`. Record compile time separately. After the first complete dense picture, wait 2 seconds, then turn 360° in 10 seconds. Count raster frames or WebGL frame callbacks with changed camera. Exclude repeats whenever `Scene.pacedFrameCount` rises. Require at least 300 frames, p95 gap ≤50 ms, none over 200 ms and responsive manual drag. |
| Motion | Play Walk through a stride. Require bending joints without detached skin. Pause for 2 seconds with unchanged pose and clock. Seek to 25% and 75% within one 30 fps frame and match both Blender poses. Set one facial weight to 0, 1, 0. Require the same visible change and return as Blender. |
| Memory | Warm up with all five. Repeat that order for ten rounds in one process, 50 opens. After rendering, dispose the scene and drop every model reference. In three.js dispose geometries, materials and textures. Wait 2 seconds after each close. Sum private bytes, dedicated GPU bytes and shared GPU bytes separately across the process tree including WebView2 children. Use Windows Process and GPU Process Memory counters by PID. For each counter compare the lowest post-close sample in rounds 6 to 10 with the lowest in rounds 1 to 5. Fail on growth over 64 MiB. Record peaks for context. Missing samples invalidate the test. |
| Bad inputs | Run last. Make separate static prop copies with half the file missing, a false header length, an oversized BIN length, an accessor count of 2,147,483,647 or a missing texture URI. Guard only the huge count before allocation. Send the other four through each loader. Treat a missing texture `onWarning` as an error even if Flutter draws a white placeholder. Each case must report an error within 5 seconds and reopen the good prop in the same process. A hang, crash or silent substitution fails. |

8. Reserve 10 minutes for the owner to compare all ten view pairs per renderer. For each, record yes or no for intact silhouette and parts, matching map placement and colour, and distinguishable material finishes including glass where present. Ignore exposure differences alone. Every applicable answer must be yes.
9. Pick Flutter if it passes every required check. If Flutter fails, pick three.js only if it passes all required checks. Missing required evidence leaves the decision open. If both fail, defer embedded viewing and ask the owner whether to test an external viewer.

Open a separate docs-only PR with the build, machine, measurements, failures and owner verdicts. For the private props publish only triangle counts and texture sizes. State that no AI-generated mesh was tested unless the owner supplies one before the sitting. In that case, run it as an extra file in both viewers and Blender and report it separately. Keep the five-file memory sequence unchanged.

The viewer ADR records the choice, rejected alternative, offline and packaging costs under ADR-013, SDK upgrade risks under ADR-022 and when to rerun. Include this qualification in both the report and ADR:

> A three.js win selects the renderer only. Drawing it inside the Flutter window, with overlays, input and resizing, is unproven and must be tested before the viewer is built.

Estimate: 9 tasks in 3 groups, no spec changes. Allow 55 KB handwritten code, 12 KB tests, 50 KB generated files and 10 KB planning text, about 42,000 review tokens. Generate the JS bundle in CI only.
