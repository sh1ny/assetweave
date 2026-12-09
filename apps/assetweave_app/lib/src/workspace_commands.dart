import 'package:assetweave_core/assetweave_core.dart';

sealed class WorkspaceCommand<T> {
  const WorkspaceCommand();
  T run(AssetWeave core);
}

final class ReadProjectOverview extends WorkspaceCommand<ProjectOverview> {
  const ReadProjectOverview(this.projectId, this.assetIds, this.previewLimit);
  final String projectId;
  final List<String> assetIds;
  final int previewLimit;

  @override
  ProjectOverview run(AssetWeave core) =>
      core.projectOverview(projectId, assetIds, previewLimit: previewLimit);
}

final class ReadAssetOverview extends WorkspaceCommand<AssetOverview> {
  const ReadAssetOverview(this.assetId, this.slotIds);
  final String assetId;
  final List<String> slotIds;

  @override
  AssetOverview run(AssetWeave core) => core.assetOverview(assetId, slotIds);
}

final class CreateWorkspaceAsset extends WorkspaceCommand<AssetRecord> {
  const CreateWorkspaceAsset(this.projectId, this.input);
  final String projectId;
  final CreateCatalogInput input;

  @override
  AssetRecord run(AssetWeave core) => core.createAsset(projectId, input);
}

final class CreateWorkspaceSlot extends WorkspaceCommand<SlotRecord> {
  const CreateWorkspaceSlot(this.assetId, this.input);
  final String assetId;
  final CreateCatalogInput input;

  @override
  SlotRecord run(AssetWeave core) => core.createSlot(assetId, input);
}

final class EditWorkspaceProjectNotes extends WorkspaceCommand<ProjectRecord> {
  const EditWorkspaceProjectNotes(this.projectId, this.input);
  final String projectId;
  final UpdateProjectInput input;

  @override
  ProjectRecord run(AssetWeave core) => core.updateProject(projectId, input);
}

final class EditWorkspaceAssetNotes extends WorkspaceCommand<AssetRecord> {
  const EditWorkspaceAssetNotes(this.assetId, this.input);
  final String assetId;
  final UpdateCatalogInput input;

  @override
  AssetRecord run(AssetWeave core) => core.updateAsset(assetId, input);
}

final class ReadWorkspaceAsset extends WorkspaceCommand<AssetRecord> {
  const ReadWorkspaceAsset(this.assetId);
  final String assetId;

  @override
  AssetRecord run(AssetWeave core) => core.getAsset(assetId);
}

final class ReadWorkspaceSlot extends WorkspaceCommand<SlotRecord> {
  const ReadWorkspaceSlot(this.slotId);
  final String slotId;

  @override
  SlotRecord run(AssetWeave core) => core.getSlot(slotId);
}
