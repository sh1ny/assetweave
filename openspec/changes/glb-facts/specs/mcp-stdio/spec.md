## ADDED Requirements

### Requirement: Return model facts with media descriptions

`media_describe` SHALL add `members[].model` for verified model members only. It SHALL preserve preview reasons, resource URIs, playback, integrity and the existing result envelopes. The model SHALL give `format` and `status`, with `facts` and `warnings` only on success and `limit` only for an exceeded budget. Names are untrusted data. No raw bytes, external URIs, local paths or parser diagnostics belong in this field.

#### Scenario: Describe a model owned by a Godot project
- **WHEN** an agent describes a verified GLB that requires WebP in a project linked to Godot
- **THEN** the model has `format: glb`, `status: ready`, numeric facts, a required `EXT_texture_webp` declaration and `warnings: []` without Unreal judgements
- **AND** a generic folder or no link gives the required-extension warning for the same file
- **AND** the preview remains `unavailable` with reason `unsupported` and the original URI is unchanged

#### Scenario: Describe anisotropy without an optional warning
- **WHEN** `media_describe` reports `KHR_materials_anisotropy`
- **THEN** it SHALL keep the declaration and issue no optional warning
- **AND** only a required declaration outside a Godot project SHALL contribute to the required warning
#### Scenario: Report refusal without changing the tool error contract
- **WHEN** a verified model is malformed, exceeds a budget, times out or has a supported label but no reader
- **THEN** the successful description gives `unreadable`, `limit`, `timeout` or `unsupported` respectively, without facts
- **AND** `limit` identifies the metric, observed value and maximum, and a fresh call can retry a timeout

#### Scenario: Do not certify unchecked bytes
- **WHEN** verification fails or cannot start, or the member is not a model
- **THEN** no `model` field appears and the existing media result remains unchanged
