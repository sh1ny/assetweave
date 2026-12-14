import 'dart:async';

import 'asset_weave.dart';
import 'candidates.dart' show CandidateReviewState;
import 'capture/capture_input.dart';
import 'capture/capture_service.dart';
import 'catalog_records.dart';
import 'catalog_store.dart' show catalogIdMessage;
import 'decisions/decision_inputs.dart';
import 'errors.dart';
import 'inputs.dart';
import 'media/media_wire.dart';
import 'pagination.dart';
import 'projects.dart';

part 'catalog_decision_operations.dart';
part 'catalog_media_operations.dart';

final class CatalogOperation {
  const CatalogOperation._(
    this.name,
    this.description,
    this.readOnly,
    this._input,
    this.invoke, {
    this.idempotent = false,
    this.evidence = true,
  });

  final String name;
  final String description;
  final bool readOnly;
  final OperationInput _input;
  final FutureOr<Map<String, Object?>> Function(
    AssetWeave,
    Map<String, Object?>,
  )
  invoke;
  final bool idempotent;
  final bool evidence;

  Map<String, Object?> get inputSchema => _input.toJsonSchema();
}

CatalogOperation workspaceInfoOperation({
  required String? projectId,
  required String appVersion,
}) => CatalogOperation._(
  'workspace_info',
  'Report the library and launch-bound project without exposing local paths.',
  true,
  const OperationInput({}),
  (core, input) {
    rejectUnknownFields(input, const []);
    return core.workspaceInfo(projectId: projectId, version: appVersion);
  },
);

final catalogOperations = List<CatalogOperation>.unmodifiable([
  ..._catalogOperations,
  CatalogOperation._(
    'capture_files',
    'Capture ordered explicitly named local files. Opens and hashes every '
        'path before copying it into the library. No file read is inferred '
        'from prompts or records; uncommitted receipt is not a captured artifact.',
    false,
    captureFilesSchema,
    _captureFiles,
    idempotent: true,
    evidence: false,
  ),
  const CatalogOperation._(
    'capture_operation',
    'Read the explicit idempotency operation receipt after a lost or '
        'interrupted response. A noncommitted state is not successful capture.',
    true,
    _captureOperationInput,
    _captureOperation,
    evidence: false,
  ),
  const CatalogOperation._(
    'capture_artifact',
    'Get a captured result and ordered preserved member digests.',
    true,
    _captureArtifactInput,
    _captureArtifact,
  ),
  CatalogOperation._(
    'capture_artifacts',
    'List capture summaries for one asset, without pretending content was checked.',
    true,
    _captureArtifactsInput,
    _captureArtifacts,
  ),
  const CatalogOperation._(
    'capture_recovery',
    'Inspect incomplete staging, published orphans and unavailable registered '
        'content; nothing is auto-repaired.',
    true,
    OperationInput({}),
    _captureRecovery,
  ),
  ..._mediaOperations,
  ..._decisionOperations,
]);

const _catalogOperations = [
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
const _captureOperationInput = OperationInput(
  {'operationId': captureOperationIdField},
  required: ['operationId'],
);
const _captureArtifactInput = OperationInput(
  {_artifactId: _uuid},
  required: [_artifactId],
);
final _captureArtifactsInput = OperationInput(
  {
    _assetId: _uuid,
    'includeHidden': const {'type': 'boolean', 'default': false},
    ...pageInputSchema.properties,
  },
  required: const [_assetId],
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

Future<Map<String, Object?>> _captureFiles(
  AssetWeave core,
  Map<String, Object?> input,
) async {
  try {
    return _captureResult(
      core,
      await core.captureFiles(CaptureInput.fromJson(input)),
    );
  } on AssetWeaveError catch (error) {
    if (error.issues case [final issue]
        when issue.path == 'members' || issue.path.startsWith('members.')) {
      throw AssetWeaveError.invalidField(
        'files${issue.path.substring('members'.length)}',
        issue.message,
      );
    }
    rethrow;
  }
}

Future<Map<String, Object?>> _captureOperation(
  AssetWeave core,
  Map<String, Object?> input,
) async {
  rejectUnknownFields(input, _captureOperationInput.properties.keys);
  final id = readField<String>(
    input,
    'operationId',
    'Expected an operation ID.',
  );
  return _captureResult(core, await core.captureOperation(id));
}

Map<String, Object?> _captureResult(AssetWeave core, CaptureReceipt receipt) {
  final artifact = receipt.artifact;
  final candidate = artifact?.candidateId;
  return {
    'receipt': receipt.toJson(includeArtifact: false),
    'artifact': artifact?.toJson(),
    'link': artifact == null
        ? null
        : Uri(
            scheme: 'assetweave',
            host: 'open',
            queryParameters: {
              'project': artifact.projectId,
              'asset': artifact.assetId,
              if (candidate != null)
                'slot': core.getCandidate(candidate).slotId,
              'artifact': artifact.id,
              'candidate': ?candidate,
            },
          ).toString(),
  };
}

Map<String, Object?> _captureArtifact(
  AssetWeave core,
  Map<String, Object?> input,
) {
  rejectUnknownFields(input, _captureArtifactInput.properties.keys);
  return core
      .getArtifact(readField<String>(input, _artifactId, catalogIdMessage))
      .toJson();
}

Map<String, Object?> _captureArtifacts(
  AssetWeave core,
  Map<String, Object?> input,
) {
  rejectUnknownFields(input, _captureArtifactsInput.properties.keys);
  return core
      .listArtifacts(
        readField<String>(input, _assetId, catalogIdMessage),
        includeHidden:
            readOptionalField<bool>(
              input,
              'includeHidden',
              'Expected true or false.',
            ) ??
            false,
        input: _readPage(input),
      )
      .toJson();
}

Future<Map<String, Object?>> _captureRecovery(
  AssetWeave core,
  Map<String, Object?> input,
) async {
  rejectUnknownFields(input, const []);
  final report = await core.reconcileContent();
  return report.toJson();
}
