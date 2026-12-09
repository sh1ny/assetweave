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
  ]);

  final String candidateId;
  final PageInput input;

  @override
  QueryPage<CandidateReviewDecision> run(AssetWeave core) =>
      core.candidateReviewHistory(candidateId, input);
}

final class ReadSlotSelectionHistory
    extends DecisionCommand<QueryPage<SlotSelectionDecision>> {
  const ReadSlotSelectionHistory(
    this.slotId, [
    this.input = PageInput.defaults,
  ]);

  final String slotId;
  final PageInput input;

  @override
  QueryPage<SlotSelectionDecision> run(AssetWeave core) =>
      core.slotSelectionHistory(slotId, input);
}

final class ReadAssetStageHistory
    extends DecisionCommand<QueryPage<AssetStageDecision>> {
  const ReadAssetStageHistory(this.assetId, [this.input = PageInput.defaults]);

  final String assetId;
  final PageInput input;

  @override
  QueryPage<AssetStageDecision> run(AssetWeave core) =>
      core.assetStageHistory(assetId, input);
}
