import 'asset_weave.dart';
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
];

const _projectId = 'projectId';
const _invalidId = 'Expected a canonical UUID v4.';
const _getProjectInput = OperationInput(
  {
    _projectId: {'type': 'string', 'pattern': projectIdPattern},
  },
  required: [_projectId],
);

/// Pass the core page through unchanged. The transport does not sign, unwrap,
/// or bind its cursor. Cursor validation stays in the catalog (ADR-024).
Map<String, Object?> _listProjects(
  AssetWeave core,
  Map<String, Object?> input,
) => core.listProjects(PageInput.fromJson(input)).toJson();

Map<String, Object?> _getProject(AssetWeave core, Map<String, Object?> input) {
  rejectUnknownFields(input, _getProjectInput.properties.keys);
  final id = readField<String>(input, _projectId, _invalidId);
  try {
    return core.getProject(id).toJson();
  } on AssetWeaveError catch (error) {
    if (error.code != AssetWeaveErrorCode.invalidRequest) rethrow;
    throw AssetWeaveError.invalidField(_projectId, _invalidId);
  }
}

Map<String, Object?> _createProject(
  AssetWeave core,
  Map<String, Object?> input,
) => core.createProject(CreateProjectInput.fromJson(input)).toJson();
