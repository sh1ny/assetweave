import 'dart:async';

import 'package:assetweave_core/assetweave_core.dart';

sealed class DecisionCommand<T> {
  const DecisionCommand();
  FutureOr<T> run(AssetWeave core);
}

final class ReviewCandidate extends DecisionCommand<ReviewResult> {
  const ReviewCandidate(this.candidateId, this.input);

  final String candidateId;
  final ReviewCandidateInput input;

  @override
  Future<ReviewResult> run(AssetWeave core) =>
      core.reviewCandidate(candidateId, input);
}

final class SelectCandidate extends DecisionCommand<SelectionResult> {
  const SelectCandidate(this.slotId, this.input);

  final String slotId;
  final SelectCandidateInput input;

  @override
  Future<SelectionResult> run(AssetWeave core) =>
      core.selectCandidate(slotId, input);
}

final class SetAssetStage extends DecisionCommand<StageResult> {
  const SetAssetStage(this.assetId, this.input);

  final String assetId;
  final SetAssetStageInput input;

  @override
  StageResult run(AssetWeave core) => core.setAssetStage(assetId, input);
}

final class ReadSlotDecision extends DecisionCommand<SlotDecisionState> {
  const ReadSlotDecision(this.slotId);

  final String slotId;

  @override
  SlotDecisionState run(AssetWeave core) => core.getSlotDecision(slotId);
}

final class ReadCandidateReviewHistory
    extends DecisionCommand<QueryPage<CandidateReviewDecision>> {
  const ReadCandidateReviewHistory(
    this.candidateId, [
    this.input = PageInput.defaults,
    this.order = DecisionHistoryOrder.oldestFirst,
  ]);

  final String candidateId;
  final PageInput input;
  final DecisionHistoryOrder order;

  @override
  QueryPage<CandidateReviewDecision> run(AssetWeave core) =>
      core.candidateReviewHistory(candidateId, input, order);
}

final class ReadSlotSelectionHistory
    extends DecisionCommand<QueryPage<SlotSelectionDecision>> {
  const ReadSlotSelectionHistory(
    this.slotId, [
    this.input = PageInput.defaults,
    this.order = DecisionHistoryOrder.oldestFirst,
  ]);

  final String slotId;
  final PageInput input;
  final DecisionHistoryOrder order;

  @override
  QueryPage<SlotSelectionDecision> run(AssetWeave core) =>
      core.slotSelectionHistory(slotId, input, order);
}

final class ReadAssetStageHistory
    extends DecisionCommand<QueryPage<AssetStageDecision>> {
  const ReadAssetStageHistory(
    this.assetId, [
    this.input = PageInput.defaults,
    this.order = DecisionHistoryOrder.oldestFirst,
  ]);

  final String assetId;
  final PageInput input;
  final DecisionHistoryOrder order;

  @override
  QueryPage<AssetStageDecision> run(AssetWeave core) =>
      core.assetStageHistory(assetId, input, order);
}

final class ReadRecentStages extends DecisionCommand<List<String>> {
  const ReadRecentStages();

  @override
  List<String> run(AssetWeave core) => core.recentStages();
}

final class ReadSlotExportTarget extends DecisionCommand<SlotExportTarget> {
  const ReadSlotExportTarget(this.slotId);
  final String slotId;

  @override
  SlotExportTarget run(AssetWeave core) => core.getSlotExportTarget(slotId);
}

final class SetSlotExportTarget extends DecisionCommand<SlotExportTarget> {
  const SetSlotExportTarget(
    this.slotId, {
    required this.relativePath,
    required this.expectedRevision,
  });
  final String slotId;
  final String? relativePath;
  final int expectedRevision;

  @override
  SlotExportTarget run(AssetWeave core) => core.setSlotExportTarget(
    slotId,
    relativePath: relativePath,
    expectedRevision: expectedRevision,
  );
}

final class ReadSlotExportStatus extends DecisionCommand<SlotExportStatus> {
  const ReadSlotExportStatus(this.slotId);
  final String slotId;

  @override
  SlotExportStatus run(AssetWeave core) => core.getSlotExportStatus(slotId);
}

final class ReadSlotExportStatuses extends DecisionCommand<SlotExportStatuses> {
  const ReadSlotExportStatuses(this.projectId, this.slotIds);
  final String projectId;
  final List<String> slotIds;

  @override
  SlotExportStatuses run(AssetWeave core) =>
      core.getSlotExportStatuses(projectId, slotIds);
}

final class ReadProjectExportSummary
    extends DecisionCommand<ProjectExportSummary> {
  const ReadProjectExportSummary(this.projectId, this.assetIds);
  final String projectId;
  final List<String> assetIds;

  @override
  ProjectExportSummary run(AssetWeave core) =>
      core.getProjectExportSummary(projectId, assetIds);
}

final class ReadDefaultExportTargetHint
    extends DecisionCommand<DefaultExportTargetHint> {
  const ReadDefaultExportTargetHint(
    this.assetId, {
    required this.slotName,
    required this.format,
  });
  final String assetId;
  final String slotName;
  final ExportTargetFormat format;

  @override
  DefaultExportTargetHint run(AssetWeave core) => core
      .getDefaultExportTargetHint(assetId, slotName: slotName, format: format);
}

final class RetryExport extends DecisionCommand<ExportResult> {
  const RetryExport(
    this.slotId, {
    this.overwriteModified = false,
    this.confirmation,
  });
  final String slotId;
  final bool overwriteModified;
  final String? confirmation;

  @override
  Future<ExportResult> run(AssetWeave core) => core.retryExport(
    slotId,
    overwriteModified: overwriteModified,
    confirmation: confirmation,
  );
}

final class ReadModifiedExportPreview
    extends DecisionCommand<ModifiedExportPreview?> {
  const ReadModifiedExportPreview(this.slotId);
  final String slotId;

  @override
  Future<ModifiedExportPreview?> run(AssetWeave core) =>
      core.readModifiedExportPreview(slotId);
}

final class SetGameProjectClearPolicy
    extends DecisionCommand<GameProjectRecord> {
  const SetGameProjectClearPolicy(
    this.projectId, {
    required this.policy,
    required this.expectedRevision,
  });
  final String projectId;
  final ExportClearPolicy policy;
  final int expectedRevision;

  @override
  GameProjectRecord run(AssetWeave core) => core.setGameProjectClearPolicy(
    projectId,
    policy: policy,
    expectedRevision: expectedRevision,
  );
}
