# Export model files

## ADDED Requirements

### Requirement: Preserve known model extensions on default exports

For a single original, the default export SHALL use the PNG or GIF signature first. Otherwise it SHALL use the last extension of the captured source name in lowercase if it is `bmp`, `jpeg`, `jpg`, `tga`, `webp`, `glb`, `gltf`, `fbx`, `blend`, `obj`, `dae`, `stl` or `ply`, and `bin` otherwise. Neither the declared media type nor the source stem SHALL determine the exported name. A custom target SHALL keep its exact extension.

#### Scenario: Select a model in a linked folder
- **WHEN** a user selects `crate.v2.GLB` for a new default slot `Body` under `Hero` in a Godot or plain folder project
- **THEN** the export under the root is `hero/body.glb` even if the media type says `image/png`, provided the bytes have no PNG or GIF signature
- **AND** the ledger records that path and the original byte count and hash

#### Scenario: Prefer recognized image bytes
- **WHEN** a file named `crate.fbx` starts with a PNG or GIF signature
- **THEN** the export ends in `.png` or `.gif` respectively

#### Scenario: Reject arbitrary suffixes
- **WHEN** opaque bytes have the captured name `crate`, `.glb`, `crate.glb.exe`, `crate.aw-tmp` or `crate.import`
- **THEN** the default ends in `.bin` even if the media type says `model/gltf-binary`
- **AND** no source text supplies a directory or stem

#### Scenario: Export a glTF with external references
- **WHEN** the selected `.gltf` refers to a separate buffer or texture
- **THEN** only the captured `.gltf` is published, byte for byte, without reading, copying or rewriting its references
