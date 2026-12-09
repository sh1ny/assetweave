import '../candidates.dart';
import '../catalog_store.dart';
import '../errors.dart';
import '../mutation/mutation.dart';

enum SelectionDisposition { keep, clear, replace }

const _textLimit = 16384;

sealed class DecisionInput {
  const DecisionInput({this.instruction, this.rationale});

  final String? instruction;
  final String? rationale;
}

final class ReviewCandidateInput extends DecisionInput {
  const ReviewCandidateInput({
    required this.expectedCandidateRevision,
    required this.nextState,
    this.expectedSlotRevision,
    this.disposition,
    this.replacementCandidateId,
    this.expectedReplacementCandidateRevision,
    super.instruction,
    super.rationale,
  });

  final int expectedCandidateRevision;
  final CandidateReviewState nextState;
  final int? expectedSlotRevision;
  final SelectionDisposition? disposition;
  final String? replacementCandidateId;
  final int? expectedReplacementCandidateRevision;
}

final class SelectCandidateInput extends DecisionInput {
  const SelectCandidateInput({
    required this.expectedSlotRevision,
    required this.nextCandidateId,
    this.expectedCandidateRevision,
    super.instruction,
    super.rationale,
  });

  final int expectedSlotRevision;
  final String? nextCandidateId;
  final int? expectedCandidateRevision;
}

final class SetAssetStageInput extends DecisionInput {
  const SetAssetStageInput({
    required this.expectedAssetRevision,
    required this.stage,
    super.instruction,
    super.rationale,
  });

  final int expectedAssetRevision;
  final String? stage;
}

void validateReview(String candidateId, ReviewCandidateInput input) {
  validateCatalogId(candidateId, 'candidateId');
  _positive(input.expectedCandidateRevision, 'expectedCandidateRevision');
  if (input.expectedSlotRevision case final revision?) {
    if (input.nextState != CandidateReviewState.rejected) {
      _onlyOnRejection('expectedSlotRevision');
    }
    _positive(revision, 'expectedSlotRevision');
  }
  if (input.disposition != null &&
      input.nextState != CandidateReviewState.rejected) {
    _onlyOnRejection('disposition');
  }
  final replacement = input.replacementCandidateId;
  final revision = input.expectedReplacementCandidateRevision;
  if (input.disposition == SelectionDisposition.replace) {
    if (replacement == null) {
      throw AssetWeaveError.invalidField(
        'replacementCandidateId',
        'Name the replacement candidate.',
      );
    }
    validateCatalogId(replacement, 'replacementCandidateId');
    if (revision == null) {
      throw AssetWeaveError.invalidField(
        'expectedReplacementCandidateRevision',
        'Supply the replacement candidate revision.',
      );
    }
    _positive(revision, 'expectedReplacementCandidateRevision');
  } else {
    if (replacement != null) _onlyOnReplace('replacementCandidateId');
    if (revision != null) {
      _onlyOnReplace('expectedReplacementCandidateRevision');
    }
  }
}

void validateSelection(String slotId, SelectCandidateInput input) {
  validateCatalogId(slotId, 'slotId');
  _positive(input.expectedSlotRevision, 'expectedSlotRevision');
  final next = input.nextCandidateId;
  final revision = input.expectedCandidateRevision;
  if (next == null) {
    if (revision != null) {
      throw AssetWeaveError.invalidField(
        'expectedCandidateRevision',
        'Omit the candidate revision when clearing a selection.',
      );
    }
  } else {
    validateCatalogId(next, 'nextCandidateId');
    if (revision == null) {
      throw AssetWeaveError.invalidField(
        'expectedCandidateRevision',
        'Supply the selected candidate revision.',
      );
    }
    _positive(revision, 'expectedCandidateRevision');
  }
}

String? validatedStage(String assetId, SetAssetStageInput input) {
  validateCatalogId(assetId, 'assetId');
  _positive(input.expectedAssetRevision, 'expectedAssetRevision');
  final stage = input.stage?.trim();
  if (stage != null && (stage.isEmpty || stage.length > 200)) {
    throw AssetWeaveError.invalidField(
      'stage',
      'Use 1 to 200 characters or clear the stage.',
    );
  }
  return stage;
}

/// The supplied input has already passed operation-specific shape validation.
/// A null result means the app must synthesize its action text.
String? reportedDecisionInstruction(DecisionInput input, Channel channel) {
  final instruction = input.instruction?.trim();
  _bound(instruction, 'instruction');
  _bound(input.rationale, 'rationale');
  if (channel == Channel.app) {
    if (input.instruction != null) {
      throw AssetWeaveError.invalidField(
        'instruction',
        'App decisions record the action taken, not a reported instruction.',
      );
    }
    return null;
  }
  if (instruction == null || instruction.isEmpty) {
    throw const AssetWeaveError(
      AssetWeaveErrorCode.missingAuthority,
      'An agent must retain the explicit human instruction authorizing this decision.',
    );
  }
  return instruction;
}

void _positive(int revision, String field) {
  if (revision < 1) {
    throw AssetWeaveError.invalidField(
      field,
      'Use a positive integer revision.',
    );
  }
}

void _bound(String? text, String field) {
  if (text != null && text.length > _textLimit) {
    throw AssetWeaveError.invalidField(
      field,
      'Use at most $_textLimit characters.',
    );
  }
}

Never _onlyOnRejection(String field) => throw AssetWeaveError.invalidField(
  field,
  'Only a rejection accepts this field.',
);
Never _onlyOnReplace(String field) => throw AssetWeaveError.invalidField(
  field,
  'Only a replacement accepts this field.',
);
