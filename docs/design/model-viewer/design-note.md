# 3D model viewer design note

This note covers how the viewer page shows one captured GLB as a model you can turn, with its facts beside it. The owner approved it on 2026-12-30 (item 772). The look is binding, with the amendments below.

| File | What it is |
|---|---|
| `mockup.html` | The mockup. Open it in a browser and pick a state, or use `?state=ready-character&theme=dark`. Dragging, the wheel, the keys and the menu work. |
| `screenshots/` | Every state in both themes at 1440 × 900, five at 1024 × 720 (`compact-1024-`) and two at 1920 × 1080 (`wide-1920-`). Also the other backdrops, scrolled facts and the focus ring. |
| `design-note.md` | This note. |

Every shape was drawn in code for this mockup. Every name and number is invented. A small renderer inside the mockup draws the models, so light and line weight only approximate the app's. Nobody has compared the app's colours with Blender or Unreal, and the page doesn't claim they match.

Not included: bundles, higher file limits, thumbnails, Unreal export, model compare and clip playback. Grid cards and the filmstrip keep their cube.

## Owner decisions, 2026-12-30

| Question | Decision |
|---|---|
| Where the facts go | In a column on the right that can be hidden |
| Arrow keys on a model | Turn it. Shift+arrows pan. |
| 1.8 m figure | On when the page opens a model |
| Backdrop | One setting for pictures and models |
| Files with LODs and collision | Only LOD 0 is drawn |
| Textures that can't be shown | The model is drawn, with a notice |
| Size of small models | In centimetres when the longest side is under 1 m. See "Size of a model". |
| Clip playback | The next change, not this one. The place for its bar is kept, see "A character with clips". |
| Wireframe alone | Available on opaque models, subject to the morph rule below. |

## Layout

The model takes the left of the stage and the approved facts take a column on the right. The header, review cells, footer, review bar and filmstrip keep their sizes.

| Window | Model | Facts column |
|---|---|---|
| 1024 × 720 | 480 × 240 px | 304 px |
| 1440 × 900 | 544 × 394 px | 336 px |
| 1920 × 1080 | 888 × 574 px | 400 px |

"Model facts" in the bar hides the column and gives the model the full width. While the column is hidden, the button also shows the warning count, so warnings stay visible. "See all facts" in the inspector always opens the viewer with the column shown.

Apart from the changes listed in this note, the facts keep their order, words and type colours. The narrow column changes three things:

- The six facts sit in two columns (1 : 1.35, 16 px gap, 12 px between rows), with values at 15/20 instead of 16/22.
- Lists use one column. A mesh's role and vertices, a texture's use and an extension's result move to a second line at 12/16.
- Padding is 16 px at the sides instead of 24.

## The bar

The 44 px bar holds, left to right:

1. Frame, −, +
2. Shaded, Wireframe, Both
3. View, which opens a menu
4. Compare…, Model facts, then "GLB · 28.7 MiB"

"Both" has the tooltip "Wireframe over shaded". The View menu has the backdrop, "Ground grid", "1.8 m figure", "Frame with the figure" and "Reset the camera". These sit in a menu because people set them once. Frame, zoom and shading stay in the bar because people use them on every model.

Everything fits at 1024 px without scrolling. While a model opens or can't be drawn, the model controls are dimmed and stay in place.

## Defaults

| Setting | Default |
|---|---|
| Shading | Shaded |
| Backdrop | Neutral, `#4a4d52` in both themes. Black, Grey and White are the picture viewer's. |
| Ground grid | On, at the model's lowest point |
| 1.8 m figure | On |
| Facts column | Shown |
| Light | One neutral environment light, the same for every model. No control. |
| Camera | 30° to the model's front left, 18° above, 35° vertical field of view |

A model has no checker, because the checker means transparent pixels. Neutral takes the checker's place in the same setting. If a picture was on Black, the next model is on Black. If it was on the checker, the next model is on Neutral.

The figure stands to the left, 0.25 m clear of the model and 0.3 m behind it. A "1.8 m" tag marks its head and disappears when the head is outside the view. The figure never takes the wireframe.

The viewer draws the meshes that the triangle total counts: LOD 0, without collision. Otherwise all the LODs and the collision boxes would overlap in one place. A mesh with a misspelt LOD or collision name counts in the total, so it is also drawn.

## Small and large models

- A model whose longest side is 0.6 m or more opens framed together with the figure. The 40 m wall opens this way, and the figure is about 30 px high.
- A smaller model opens framed alone. The 5 cm coin fills the view and the figure is outside it. Shift+F frames both, and the coin becomes a few pixels at the figure's feet.
- Grid squares are 1 mm, 1 cm, 10 cm, 1 m or 10 m. The size is the power of ten at or below one sixth of the height in view, so it follows zoom. A tag says "Grid squares 10 cm". Every tenth line is stronger.
- Zoom limits follow the model: from 0.05 to 50 times its longest side. The far limit always leaves room for the figure.

## Keys and mouse

| Input | Picture | Model |
|---|---|---|
| F | Fit | Frame, keeping the angle |
| Shift+F | Nothing | Frame with the figure |
| 1 | 1:1 | Nothing |
| + − | Zoom | Zoom, 25% a step |
| Arrows | Pan 32 px | Turn 15° |
| Shift+arrows | Pan 160 px | Pan 32 px |
| Home | Centre | Reset the camera |
| W | Nothing | Next shading: Shaded, Wireframe, Both |
| G | Game size | Nothing |
| PgUp PgDn | Previous, next | The same |
| Esc | Back | Close the menu if it is open, otherwise Back |
| Drag | Pan | Turn |
| Right, middle or Shift+drag | Nothing new | Pan |
| Wheel | Pan | Zoom |
| Ctrl+wheel | Zoom | Zoom |

A, U, R, S, H and C keep their review meanings, so none of them is a model key. The footer reads "Arrows Turn   Shift+arrows Pan   + − Zoom   F Frame   Home Reset   W Shading   PgUp PgDn Previous, next   Esc Back". Without a live model it reads "PgUp PgDn Previous, next   Esc Back".

## A character with clips

The model stands in the rest pose. A tag at the bottom left says "Rest pose · 42 clips in the file", and the facts list the clips. Nothing on the page looks like a play button.

Clip playback is the next change. Its bar takes a 40 px strip under the model and to the left of the facts, where that tag is now. The mockup doesn't draw the strip. The model uses that space until the bar exists.

## States and their words

| State | Where | Words |
|---|---|---|
| Opening | On the backdrop | **Opening the model…** You can leave this page while it opens. |
| Facts still being read | Facts column | Reading the model… (unchanged) |
| Ready | Model | Tags only |
| Some textures failed | Tag, top right | 2 textures couldn't be shown |
| 3D can't start | Card | **3D view can't start on this PC** AssetWeave couldn't start 3D drawing. The facts still work. Updating the graphics driver may help. [Try again] |
| The viewer fails on a checked file | Card | **The 3D view couldn't open this model** The file passed AssetWeave's checks, but the 3D view stopped on it. The original is kept. Save it to check it in another program. [Try again] |
| Facts but no visible triangles | Card | **Nothing to show in 3D** This file has no visible triangles. It holds 64 bones and 42 clips. |
| Fails the length check | Full stage card | **This model can't be read** Part of its data is damaged or doesn't follow the GLB format, so AssetWeave doesn't open it in 3D. The original is kept exactly as captured. |
| Over a parser limit | Full stage card | **This model is too large to open** It lists 412,000 nodes. AssetWeave opens models with up to 16,384. The original is kept. |
| Reading timed out | Full stage card | Unchanged. The bar says "The 3D view opens after the facts are read." |
| FBX | Full stage card | **No 3D view or facts for FBX files** AssetWeave opens GLB models only. The original is kept byte for byte. Save it to open it in another program. |
| .blend | Full stage card | **No 3D view or facts for Blender files** Then the same body as FBX. |

The first seven states keep the facts column. The full stage cards have no facts and no column. Except after a timeout, their bar says "This file has no 3D view." The viewer never receives a file whose facts are not `ready`.

Timing rules:

- The "Opening the model…" box appears after 300 ms.
- Opening starts after a candidate has stayed on the page for 300 ms, so holding PgDn doesn't open every model on the way.
- One model opens at a time. If you leave, AssetWeave drops the result.
- After 30 s without a result, the page shows the "couldn't open" card. The 30 s is a proposal. The slowest measured open was 2.98 s.
- When 3D can't start, every model shows that card until "Try again" works or the app restarts.

### Owner-approved amendment, 2026-12-30

These cards keep the facts column. None has a retry button.

| State | Words |
|---|---|
| A previous open hasn't finished | **3D is still busy with another model.** |
| The model passes inspection but exceeds a drawing limit | **This model is too large to show in 3D** The facts still work. The original is kept. |
| The viewer can't draw the geometry, weights or textures faithfully | **This model can't be shown in 3D** The facts still work. The original is kept. |

Wait for the previous open to finish before starting the next read and its 30 s deadline. On the empty card, omit the bone count if the facts don't give one. For a cutout or translucent model, disable Wireframe and explain: "Wireframe can't show cutouts or transparency". Both remains available unless the morph rule applies.

### Owner-approved amendment, 2026-12-31

If a drawn mesh has morph targets, it must have a skin and all its rest weights must be zero for lines to work. A node's weights take precedence over the mesh defaults. If any drawn mesh fails this check, disable Wireframe and Both for the model. The tooltip and accessible description say "Lines can't be shown on a model with morph targets". W skips disabled modes. Restore the preferred mode on the next model that supports it.

The approved character has a skin and zero rest weights. The two `viewer-failed` pictures show the layout and wording of an import failure. The extra weights in `guard_v4.glb` itself would stop the viewer before import and show the unsupported card instead.

## Moving between candidates

| Carries over | Starts again |
|---|---|
| Backdrop, shading, grid, figure, facts column shown or hidden | Camera, facts scroll position, open menu |

A picture between two models changes nothing in the first column. It brings back its own Fit, 1:1 and zoom. The backdrop is one setting for pictures and models. It is remembered as it is today, and the other choices last until the app closes.

## Words that change in the approved facts panel

| Today | New |
|---|---|
| AssetWeave doesn't draw 3D models. These facts are read from the file. | Removed. The controls take its place. |
| AssetWeave doesn't draw 3D models. | This file has no 3D view. |
| No facts for FBX files | No 3D view or facts for FBX files |
| No facts for Blender files | No 3D view or facts for Blender files |
| AssetWeave reads facts from GLB files only. | AssetWeave opens GLB models only. |
| Part of its data is damaged or doesn't follow the GLB format. | Part of its data is damaged or doesn't follow the GLB format, so AssetWeave doesn't open it in 3D. |
| This model is too large to read | This model is too large to open |
| AssetWeave reads facts from models with up to N. | AssetWeave opens models with up to N. |
| The total counts LOD 0 and leaves out collision. | The total and the 3D view use LOD 0 and leave out collision. |

Grid cards and the filmstrip keep their words. "The size above describes the rest pose. A clip can move the model outside it." stays true and stays.

The size also changes for small models, as described next.

## Size of a model

| Longest side | Unit | Example |
|---|---|---|
| Under 1 m | Centimetres, one decimal | 5.0 × 0.3 × 5.0 cm |
| 1 m and up | Metres, two decimals | 1.20 × 0.80 × 0.95 m |

- The longest side picks one unit for all three sides. AssetWeave compares it before rounding.
- At exactly 1 m the size is in metres: "1.00 × 0.50 × 0.50 m". A longest side of 0.9996 m is under 1 m and reads "100.0 cm".
- A side above zero that would round to 0.0 cm, so under 0.05 cm, reads "<0.1": "5.0 × <0.1 × 5.0 cm". A side that is exactly zero, as on a flat plane, reads "0.0".
- In metres nothing changes, so a thin side of a large model can still read "0.00".
- A model without geometry still says "None", and an unknown size still says "Not checked".

The rule applies wherever the app shows a size: the facts column, the inspector's "3D model" section, slot grid tiles and artwork tiles. Filmstrip tiles show no size. This replaces the two-decimal metre size in the approved facts design. The mockup has only the facts column for small models, because it doesn't draw the grid or the inspector's "3D model" section.

## Screen readers and contrast

- The model is one Tab stop named "3D view of guard_v5.glb. Arrow keys turn it." The facts column is the next stop and keeps its own arrow keys, Home and End.
- The page announces "Opening the model…", then "Model ready", or the card's title.
- Shading is a group of three buttons with a pressed state. The menu rows are checkable items.
- Motion: framing and reset take 160 ms, or no time with reduced motion. The model never turns by itself.
- The focus ring on the model has a 1 px inner line in the wireframe colour. Without it the light theme's ring is 1.1 : 1 on Neutral.

| Pair | Contrast |
|---|---|
| Wireframe on Neutral, Black, Grey, White | 6.9, 17.1, 4.7, 18.6 |
| Stage tag text, on Neutral and on White | 13.5, 8.2 |
| "Both" lines on the mockup's wood, on white, on black | 2.0, 2.7, 7.8 |

No single line colour is strong on every texture. "Both" uses a blue because its hue also separates it from most materials.

## New tokens and components

| Token | Value |
|---|---|
| `stageNeutral` | `#4a4d52` |
| `stageWire` on Neutral and Black / on Grey and White | `#e7e8eb` / `#121315` |
| `stageWireOver` ("Both") | `#6f9bff` |
| `stageGrid`, thin and tenth lines | White at 13% and 28% on Neutral, 17% and 34% on Black. Black at 16% and 34% on Grey, 13% and 30% on White. |
| `stageFigure` | `#a6acb6` |

New components: the live model stage with its tags, the shading group, the View menu, the facts column with its toggle, and the 1.8 m figure. The figure is our own simple shape. The cards, tags, warning panel, buttons and swatches exist already.

## What flutter_scene 0.25.1 can do

Checked by reading the source of `flutter_scene` 0.25.1 and `scene3d` 0.25.0. Nothing was built or run.

| Need | Finding |
|---|---|
| Wireframe over shaded | Yes. `DebugOverlay.wireframe` with `wireframeColor`, 1 px lines, in every build. |
| Keep the figure and grid out of the wireframe | Yes. `Node.debugView = DebugView.none`. |
| Second object, hidden meshes | Yes. `Scene.add` takes many nodes, and a node has `visible`. |
| Environment light | Yes. A built-in studio light needs no file. |
| Ground grid | No ready-made grid. `PolylineGeometry` draws lines with a constant pixel width. |
| Framing at any size | Yes. `PerspectiveCamera.framing` sets near and far from the model. It fits by height, so a narrow stage needs our own fit. |
| "1.8 m" tag position | Yes. `Camera.worldToScreen`. |
| Turn, pan, zoom | Yes through `OrbitCameraController`. The ready-made gestures have no right-drag pan, and the default nearest distance is 0.1 m, too far for the coin. |
| No work while idle | Yes. `SceneRenderMode.onDemand`. |
| Clear background | Yes. Without a skybox the scene clears to transparent. |

Check these first when planning:

1. **Wireframe alone.** Not settled. Check this before anything else, and ask the owner if it can't work. No single switch was found. The likely way is to give the model a flat material in the backdrop colour and draw the overlay on top. The mockup shows that look, with hidden lines hidden.
2. **Wireframe on a character with many bones.** A source comment says that when a skin is split into parts, the lines follow only the first part's bones.
3. **Wireframe on tiny models.** The lines move 4 mm toward the camera. A coin is 3 mm thick, so lines from the back may show through.
4. **Smooth edges with wireframe on.** The renderer skips smoothing and other finishing steps while a debug view is active. The figure and grid may look rougher.
5. **A responsive page while opening.** Vertex packing runs on another thread. JSON parsing runs on the page's thread. Scene building and texture upload were not traced. Opening can't be cancelled.
6. **Rest pose.** Without a clip the model should keep the joint positions stored in the file. Those can differ from the bind pose.
7. **Textures in WebP, KTX2 and other formats.** A failed picture gives a warning and a white stand-in. Which formats fail on Windows was not checked.
8. **Matching mesh nodes.** Hiding LODs and collision needs a match between the facts and the loaded nodes.
9. **Losing the graphics device while a model is open.** The source has `graphicsContextLost` and a recovery call. Whether Windows reports a loss through them was not checked. The page should show the "can't start" card.

No contact shadow is drawn, because its cost and look were not checked.

## Interface rules

Followed: one accent colour, tabular numbers, label above value, dim controls instead of removing them, the model gets the most space, every action has a key or a Tab stop, and quiet motion.

Broken: the stage is dark in the light theme. One fixed backdrop keeps a model looking the same in both themes, as the black, grey and white backdrops already do.
