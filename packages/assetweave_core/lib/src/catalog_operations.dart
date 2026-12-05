import 'asset_weave.dart';
import 'catalog_records.dart';
import 'catalog_store.dart' show catalogIdMessage;
import 'errors.dart';
import 'inputs.dart';
import 'pagination.dart';
import 'projects.dart';

final class CatalogOperation {
  const CatalogOperation._(
    this.name,
    this.description,
    this.readOnly,
    this._input,
    this.invoke,
  );

  final String name;
  final String description;
  final bool readOnly;
  final OperationInput _input;
  final Map<String, Object?> Function(AssetWeave, Map<String, Object?>) invoke;

  Map<String, Object?> get inputSchema => _input.toJsonSchema();
}

const catalogOperations = [
  CatalogOperation._(
    'catalog_projects',
    'List projects by ASCII lowercase name, then original name and ID, '
        'with a continuation cursor and watermark.',
    true,
    pageInputSchema,
    _listProjects,
  ),
  CatalogOperation._(
    'catalog_project',
    'Get one project and its human notes.',
    true,
    _getProjectInput,
    _getProject,
  ),
  CatalogOperation._(
    'catalog_create_project',
    'Create a named project.',
    false,
    createProjectInputSchema,
    _createProject,
  ),
  CatalogOperation._(
    'catalog_update_project',
    'Correct project name/notes; requires current expectedRevision.',
    false,
    _updateProjectInput,
    _updateProject,
  ),
  CatalogOperation._(
    'catalog_create_asset',
    'Create an asset under a known project.',
    false,
    _createAssetInput,
    _createAsset,
  ),
  CatalogOperation._(
    'catalog_update_asset',
    'Correct asset name/notes with expectedRevision.',
    false,
    _updateAssetInput,
    _updateAsset,
  ),
  CatalogOperation._(
    'catalog_create_slot',
    'Define a user-named purpose on an asset.',
    false,
    _createSlotInput,
    _createSlot,
  ),
  CatalogOperation._(
    'catalog_update_slot',
    'Correct slot name/notes with expectedRevision.',
    false,
    _updateSlotInput,
    _updateSlot,
  ),
  CatalogOperation._(
    'catalog_place_candidate',
    'Place whole artwork into a slot without reviewing or selecting it.',
    false,
    _placeCandidateInput,
    _placeCandidate,
  ),
];

const _projectId = 'projectId';
const _assetId = 'assetId';
const _slotId = 'slotId';
const _artifactId = 'artifactId';
const _uuid = {'type': 'string', 'pattern': projectIdPattern};
const _recordText = {'name': catalogNameField, 'notes': catalogNotesField};
const _expectedRevision = 'expectedRevision';
const _getProjectInput = OperationInput(
  {_projectId: _uuid},
  required: [_projectId],
);
const _updateProjectInput = OperationInput(
  {_projectId: _uuid, _expectedRevision: expectedRevisionField, ..._recordText},
  required: [_projectId, _expectedRevision],
);
const _createAssetInput = OperationInput(
  {_projectId: _uuid, ..._recordText},
  required: [_projectId, 'name'],
);
const _updateAssetInput = OperationInput(
  {_assetId: _uuid, _expectedRevision: expectedRevisionField, ..._recordText},
  required: [_assetId, _expectedRevision],
);
const _createSlotInput = OperationInput(
  {_assetId: _uuid, ..._recordText},
  required: [_assetId, 'name'],
);
const _updateSlotInput = OperationInput(
  {_slotId: _uuid, _expectedRevision: expectedRevisionField, ..._recordText},
  required: [_slotId, _expectedRevision],
);
const _placeCandidateInput = OperationInput(
  {_slotId: _uuid, _artifactId: _uuid},
  required: [_slotId, _artifactId],
);

/// Pass the core page through unchanged. The transport does not sign, unwrap,
/// or bind its cursor. Cursor validation stays in the catalog (ADR-024).
Map<String, Object?> _listProjects(
  AssetWeave core,
  Map<String, Object?> input,
) => core.listProjects(PageInput.fromJson(input)).toJson();

Map<String, Object?> _getProject(AssetWeave core, Map<String, Object?> input) {
  rejectUnknownFields(input, _getProjectInput.properties.keys);
  final id = readField<String>(input, _projectId, catalogIdMessage);
  try {
    return core.getProject(id).toJson();
  } on AssetWeaveError catch (error) {
    if (error.code != AssetWeaveErrorCode.invalidRequest) rethrow;
    throw AssetWeaveError.invalidField(_projectId, catalogIdMessage);
  }
}

Map<String, Object?> _createProject(
  AssetWeave core,
  Map<String, Object?> input,
) => core.createProject(CreateProjectInput.fromJson(input)).toJson();

Map<String, Object?> _updateProject(
  AssetWeave core,
  Map<String, Object?> input,
) {
  rejectUnknownFields(input, _updateProjectInput.properties.keys);
  final id = readField<String>(input, _projectId, catalogIdMessage);
  final update = UpdateProjectInput(
    expectedRevision: readExpectedRevision(input),
    name: readOptionalField<String>(input, 'name', 'Expected a name.'),
    notes: readOptionalField<String>(input, 'notes', 'Expected text.'),
  );
  try {
    return core.updateProject(id, update).toJson();
  } on AssetWeaveError catch (error) {
    if (error.code != AssetWeaveErrorCode.invalidRequest) rethrow;
    throw AssetWeaveError.invalidField(_projectId, catalogIdMessage);
  }
}

Map<String, Object?> _createAsset(AssetWeave core, Map<String, Object?> input) {
  rejectUnknownFields(input, _createAssetInput.properties.keys);
  return core
      .createAsset(
        readField<String>(input, _projectId, catalogIdMessage),
        readCatalogCreateFields(input),
      )
      .toJson();
}

Map<String, Object?> _updateAsset(AssetWeave core, Map<String, Object?> input) {
  rejectUnknownFields(input, _updateAssetInput.properties.keys);
  return core
      .updateAsset(
        readField<String>(input, _assetId, catalogIdMessage),
        readCatalogUpdateFields(input),
      )
      .toJson();
}

Map<String, Object?> _createSlot(AssetWeave core, Map<String, Object?> input) {
  rejectUnknownFields(input, _createSlotInput.properties.keys);
  return core
      .createSlot(
        readField<String>(input, _assetId, catalogIdMessage),
        readCatalogCreateFields(input),
      )
      .toJson();
}

Map<String, Object?> _updateSlot(AssetWeave core, Map<String, Object?> input) {
  rejectUnknownFields(input, _updateSlotInput.properties.keys);
  return core
      .updateSlot(
        readField<String>(input, _slotId, catalogIdMessage),
        readCatalogUpdateFields(input),
      )
      .toJson();
}

Map<String, Object?> _placeCandidate(
  AssetWeave core,
  Map<String, Object?> input,
) {
  rejectUnknownFields(input, _placeCandidateInput.properties.keys);
  return core
      .placeCandidate(
        readField<String>(input, _slotId, catalogIdMessage),
        readField<String>(input, _artifactId, catalogIdMessage),
      )
      .toJson();
}
