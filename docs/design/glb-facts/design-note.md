# 3D model facts design note

This note covers what AssetWeave shows for a GLB file: its facts, its warnings for Unreal, and what stands where a PNG shows its picture. The owner approved it on 2026-12-30. The look is now binding, and the build must match it.

| File | What it is |
|---|---|
| `mockup.html` | The mockup. Open it in a browser and pick a state, or use `?state=viewer-character&theme=dark`. |
| `screenshots/` | Every state in both themes at 1440 × 900, three at 1024 × 720 (`compact-1024-`) and one at 1920 × 1080 (`wide-1920-`). |
| `design-note.md` | This note. |

Every project, model, name and number is invented. The design adds no colour, type or spacing token, so there is no `tokens.json`.

## Where the facts appear

| Place | What it shows |
|---|---|
| Slot grid, tile | Triangles and size, a `GLB` tag with the clip count, and a warning count |
| Slot grid, inspector | A "3D model" section at the top of the Facts tab: seven facts, the warning titles and "See all facts" |
| Viewer | All facts, in the area where a picture would be |
| Asset page, artwork tile | Triangles, then the warning count if there is one, otherwise the size |
| Filmstrip | Triangles |
| Slot rows and project rows | The cube only. The box is too small for text. |

"See all facts" opens the viewer. The inspector does not repeat the "3D model" section there. An artwork opened from the asset page shows the same facts without the review bar and filmstrip.

## The viewer

The facts scroll inside the picture area. The header, review cells, footer, review bar and filmstrip keep their sizes.

The 44 px view bar loses Fit, 1:1, Game size, zoom and the backdrop for models. It says "AssetWeave doesn't draw 3D models. These facts are read from the file." When there are no facts, only the first sentence shows. Compare… stays, and comparing models is not designed here.

Order, top to bottom:

1. Six facts in fixed places: Triangles, Size, Materials, Textures, Bones, Clips. A missing one says "None", so the places do not move when you page between models.
2. Warnings, if any.
3. Meshes, Rig, Clips, Textures, Materials, Names Unreal reads, Extensions. Rig and Clips are left out when the file has none.

Meshes, clips and textures show the first eight. "Show all 42 clips" expands one list in place and becomes "Show fewer". Textures are sorted largest first. Clips and meshes keep the file's order.

At 1440 × 900 the six facts and four warnings fit without scrolling. At 1024 × 720 the six facts and the first two warnings fit.

| Part | Value |
|---|---|
| Padding | 16 px top, 24 px sides and bottom |
| Six facts | Columns 1 : 1.7 : 1 : 1 : 1 : 1, 16 px gap. Label 12/16 `muted`, value 16/22 semibold, second line 12/16 `muted`. "None" is regular weight in `subtle`. |
| Warning panel | The app's existing warning panel: `undecidedFill`, 1 px `warningEdge`, radius 6, padding 8 × 12, 17 px icon, text 13/18 |
| Section | 1 px `line` above, 12 px top and 16 px bottom padding, title 16/22 semibold, count 12/16 `muted` |
| List row | 13/18, 3 px above and below, numbers right-aligned with tabular figures |
| List columns | At least 360 px each, 32 px gap: two at 1440, three at 1920 |
| Mesh row | Name up to 320 px, role 72 px, triangles 104 px, vertices 104 px |

## What stands in for the picture

A flat `raised` box with a 1 px `line` edge and a small outlined cube. It has no checker, because the checker means transparent pixels. The cube is the same for every model, so it cannot be mistaken for a preview.

| Box | Content |
|---|---|
| Slot grid tile, 144 px and up | 24 px cube, "38,214 triangles" semibold, size `muted`, tag top right, warning count bottom left |
| Artwork tile, about 109 px high | The same, with only `GLB` in the tag. A warning count takes the place of the size. |
| Slot grid tile at S (96 px) and filmstrip (96 or 72 px) | 20 px cube, the number, "triangles" |
| Rows (56, 50 and 40 px) | 20 px cube |

The dashed frame for "Showing newest, not selected" is unchanged. The mockup does not draw the grid at S.

## States

| State | Tile | Viewer |
|---|---|---|
| Not read yet | Cube, then a `Reading…` tag after one second | The six labels with "–" and "Reading the model…" |
| Can't be read | "Can't read", "Model data is damaged" | "This model can't be read. Part of its data is damaged or doesn't follow the GLB format. The original is kept exactly as captured." |
| Over a limit | "Too large to read" | "This model is too large to read. It lists 412,000 nodes. AssetWeave reads facts from models with up to 65,536. The original is kept." |
| Timed out | "Reading timed out", "Retries when shown again" after the first timeout, "Open to try again" after the second (owner decision, 2026-12-30) | "Reading took too long", with Try again |
| FBX | "No facts for FBX" | "No facts for FBX files. AssetWeave reads facts from GLB files only. The original is kept byte for byte. Save it to open it in another program." |
| .blend | "No facts for .blend" | "No facts for Blender files", then the same text |
| Stored copy damaged | Today's warning tile | Today's message |

The node limit is an example. The build plan sets the real limits, and the message names the limit that was hit. A `.gltf` file gets the FBX treatment under its own name.

The Kind row in the inspector says "3D model (GLB)", "3D model (FBX)" or "Blender file" where it says `opaque` today.

## Counting rules

- **Triangles** are what the scene draws. A mesh placed three times counts three times. Recognised collision meshes and LODs above 0 are left out and listed under Meshes.
- **Vertices** follow the same rule. A GLB splits vertices at seams, so the count is higher than Blender's.
- **Size** is width × depth × height in metres. A model with a skin says "Size in the rest pose", and the Rig section says a clip can move the model outside it.
- **Bone influences** need the vertex data. If the file compresses it and AssetWeave can't unpack it, the row says "Not checked" and there is no warning.

## Warnings

### Owner-approved amendment, 2026-12-30

These warnings replace the wording in the mockup and screenshots. They predict what Unreal 5.9 may do. The heading counts kinds, not single problems. Each row names up to three items, then says how many more there are. Required extensions come first.

| Kind | Title | Text |
|---|---|---|
| Required extension | Requires EXT_texture_webp | Unreal 5.9 may refuse this file because it requires EXT_texture_webp. Export the textures as PNG or JPEG. |
| Used extension | Uses KHR_materials_dispersion | Unreal 5.9 may ignore this extension, so the material can look different there. |
| Bone influences | 312 vertices use more than 4 bones | Up to 6 bones move one vertex in `Guard_Body` and `Guard_Gloves`. Unreal 5.9 may read only the first 4 influences. |
| Collision | Collision name looks misspelt | `UXC_Crate_01` may import as a visible mesh. Did you mean `UCX_Crate_01`? |
| Socket | Socket name looks misspelt | `SOCKT_WeaponR` may not become a socket. Did you mean `SOCKET_WeaponR`? |
| LOD | LOD name looks misspelt | `Crate_LOD1` may import as a separate mesh. Try `LOD1_Crate` with another level under the same parent. |

For other unsupported requirements, say "Unreal 5.9 may refuse this file. Export without the required extension." For optional extensions unrelated to materials, say "Unreal 5.9 may ignore this extension. Check the result after import." Count each required extension once, never again as used.

The Extensions list says "Listed by Unreal 5.9", "Read by Unreal 5.9", "Unreal 5.9 may refuse it" or "Unreal 5.9 may ignore it". The note under Meshes says "The total includes Crate_LOD1 and UXC_Crate_01 because their names don't match the LOD or collision patterns.".

These predictions come from the Unreal 5.9.0 importer, changelist 61469031. No file was imported to test them. Under `Engine/Plugins/Interchange/Runtime/Source`, `Import/Private/Gltf/InterchangeGltfTranslator.cpp:59-85,593-642` lists supported extensions and checks required ones. `Parsers/GLTFCore/Private/GLTF/GLTFAsset.cpp:453-506` gives their spelling. AssetWeave matches the exact case.

**Owner decisions, 2026-12-30 (item 766, event e21311).** The owner accepted the panel and the differences listed in [PR 45](https://github.com/sh1ny/assetweave/pull/45). The owner also removed the warning for optional `KHR_materials_anisotropy`. Unreal 5.9.0 reads it in `ExtensionsHandler.cpp:468-477` and passes it to the material in `InterchangeGLTFMaterial.cpp:661-683`. The row says "Read by Unreal 5.9". It adds nothing to the warning count, tile badge or `media_describe` warnings. If the file requires it, the required-extension check still applies, even when both lists name it. Godot projects show the declaration without Unreal advice. No import was tested.

- The importer refuses a file that requires an extension outside its own list. That list has lights, material variants, unlit, IOR, clearcoat, transmission, sheen, specular, specular-glossiness, emissive strength, iridescence, volume, the two Microsoft packing extensions, texture transform, mesh quantization and Draco. WebP, KTX2, meshopt, anisotropy and dispersion are not on it.
- It reads one set of four bone influences per vertex. No code for a second set was found.
- Collision prefixes are `UCX_`, `UBX_`, `USP_`, `UCP_` and `MCDCX_`. The socket prefix is `SOCKET_`.
- An LOD name is `LOD`, a number, `_` and the name. Unreal groups LODs only when at least two share a name and a parent.

## Keyboard and screen readers

- The facts area is one Tab stop and scrolls with the arrow keys, Home and End. PgUp and PgDn still page between artworks. "Show all" buttons are Tab stops.
- G, Fit and zoom keys do nothing for a model.
- A tile reads as "guard_v4.glb, 3D model, 41,870 triangles, 4 warnings, Unreviewed". The cube is decoration and has no label.
- The warning heading is announced when the viewer opens a model that has warnings.

Contrast, dark then light:

| Pair | Dark | Light |
|---|---|---|
| `text` on `raised` | 12.0 | 15.0 |
| `muted` on `raised` | 6.6 | 6.9 |
| `subtle` on `raised` (cube) | 5.4 | 6.1 |
| `muted` on `surface` | 7.5 | 8.0 |
| `subtle` on `surface` ("None") | 6.2 | 7.1 |
| Warning ink on warning fill | 8.8 | 6.7 |
| `disabledInk` on `surface` ("–") | 3.4 | 2.7 |

The "–" while reading uses `disabledInk`, because it is an empty place and "Reading the model…" carries the meaning.

## New components

- Model stand-in: the box, the cube glyph and its four sizes.
- Model facts sheet: the six facts, the sections and the lists that expand.
- Warning tag: the existing tag shape in the warning colours with a 12 px icon.
- "3D model" section in the inspector: the 88 px label rows from the capture inspector.

## Design rules

The design follows these project rules: one accent colour, tabular right-aligned numbers, small labels above larger values, counts beside headings, status on the picture, and empty states that say what happens next.

It breaks one. The view bar is mostly empty for models. Moving the facts up would shift the page when you go from a model to a PNG.

## Left out

- 3D viewer, thumbnails and clip playback. Clips show a name and a length, with no play control.
- Bundles and roles, so an FBX does not point to the GLB beside it.
- Compare for models and Unreal export.
- The program that wrote the file. The Producer field already covers it when it is recorded.

## Owner decisions, 2026-12-30

1. The look is approved, with one wording change. The inspector section with the file's facts is headed "3D model" instead of "Model", because the AI model's section below it is also called "Model".
2. Unreal warnings show everywhere except in a project linked to a Godot game.
3. The full facts go in the viewer, where the picture would be.
4. A tile shows triangles, size and warnings, as drawn.
5. Long lists show the first eight rows, then "Show all".
6. The owner approved the bounded reader in core and the warning amendment above. Only files captured with a `.glb` suffix get facts. Use the approved limit messages, "Not checked" for unavailable measurements and numbered names for unnamed parts. In Godot projects, show plain names and extension declarations without Unreal advice.
