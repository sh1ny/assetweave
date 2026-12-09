import '../candidates.dart';
import '../catalog_records.dart';
import '../export/export_records.dart';
import '../mutation/mutation.dart';
import '../pagination.dart';
import 'decision_inputs.dart';

enum DecisionHistoryOrder { oldestFirst, newestFirst }

typedef DecisionMetadata = ({
  int auditEventId,
  Channel actor,
  String at,
  CatalogHistoryAuthority authority,
  String? rationale,
});

sealed class DecisionRecord implements JsonRecord {
  const DecisionRecord(
    this._metadata, {
    required this.id,
    required this.revision,
  });

  final String id;
  final int revision;
  final DecisionMetadata _metadata;
  int get auditEventId => _metadata.auditEventId;
  Channel get actor => _metadata.actor;
  String get at => _metadata.at;
  CatalogHistoryAuthority get authority => _metadata.authority;
  String? get rationale => _metadata.rationale;

  Map<String, Object?> _json() => {
    'id': id,
    'revision': revision,
    'auditEventId': auditEventId,
    'actor': actor.name,
    'at': at,
    'authority': {
      'channel': authority.channel,
      'instruction': authority.instruction,
      'recordedBy': authority.recordedBy.name,
    },
    'rationale': rationale,
  };
}

final class CandidateReviewDecision extends DecisionRecord {
  const CandidateReviewDecision({
    required super.id,
    required super.revision,
    required DecisionMetadata metadata,
    required this.candidateId,
    required this.artifactId,
    required this.previousState,
    required this.nextState,
    required this.selectionDisposition,
  }) : super(metadata);

  final String candidateId;
  final String artifactId;
  final CandidateReviewState previousState;
  final CandidateReviewState nextState;
  final SelectionDisposition? selectionDisposition;

  @override
  Map<String, Object?> toJson() => _json()
    ..['candidateId'] = candidateId
    ..['artifactId'] = artifactId
    ..['previousState'] = previousState.wireName
    ..['nextState'] = nextState.wireName
    ..['selectionDisposition'] = selectionDisposition?.name;
}

final class SelectionTarget implements JsonRecord {
  const SelectionTarget({required this.candidateId, required this.artifactId});

  final String candidateId;
  final String artifactId;

  @override
  Map<String, Object?> toJson() => {
    'candidateId': candidateId,
    'artifactId': artifactId,
  };
}

/// The audit ID identifies the committed selection write. Export can compare
/// the prior and next targets after commit; a decision does not export artwork.
final class SlotSelectionDecision extends DecisionRecord {
  const SlotSelectionDecision({
    required super.id,
    required super.revision,
    required DecisionMetadata metadata,
    required this.slotId,
    required this.previous,
    required this.next,
  }) : super(metadata);

  final String slotId;
  final SelectionTarget? previous;
  final SelectionTarget? next;

  @override
  Map<String, Object?> toJson() => _json()
    ..['slotId'] = slotId
    ..['previous'] = previous?.toJson()
    ..['next'] = next?.toJson();
}

final class AssetStageDecision extends DecisionRecord {
  const AssetStageDecision({
    required super.id,
    required super.revision,
    required DecisionMetadata metadata,
    required this.assetId,
    required this.previousStage,
    required this.nextStage,
  }) : super(metadata);

  final String assetId;
  final String? previousStage;
  final String? nextStage;

  @override
  Map<String, Object?> toJson() => _json()
    ..['assetId'] = assetId
    ..['previousStage'] = previousStage
    ..['nextStage'] = nextStage;
}

final class SlotDecisionState implements JsonRecord {
  const SlotDecisionState({required this.slot, required this.selected});

  final SlotRecord slot;
  final ({CandidateRecord candidate})? selected;

  @override
  Map<String, Object?> toJson() => {
    'slot': slot.toJson(),
    'selected': switch (selected) {
      (candidate: final candidate) => {'candidate': candidate.toJson()},
      null => null,
    },
  };
}

final class ReviewResult implements JsonRecord {
  const ReviewResult({
    required this.candidate,
    required this.decision,
    required this.selection,
    required this.selectionDecision,
    this.export,
  });

  final CandidateRecord candidate;
  final CandidateReviewDecision decision;
  final SlotDecisionState? selection;
  final SlotSelectionDecision? selectionDecision;
  final ExportResult? export;

  @override
  Map<String, Object?> toJson() => {
    'candidate': candidate.toJson(),
    'decision': decision.toJson(),
    'selection': selection?.toJson(),
    'selectionDecision': selectionDecision?.toJson(),
    'export': export?.toJson(),
  };
}

final class SelectionResult implements JsonRecord {
  const SelectionResult({
    required this.selection,
    required this.decision,
    this.export,
  });

  final SlotDecisionState selection;
  final SlotSelectionDecision decision;
  final ExportResult? export;

  @override
  Map<String, Object?> toJson() => {
    'selection': selection.toJson(),
    'decision': decision.toJson(),
    'export': export?.toJson(),
  };
}

final class StageResult implements JsonRecord {
  const StageResult({required this.asset, required this.decision});

  final AssetRecord asset;
  final AssetStageDecision decision;

  @override
  Map<String, Object?> toJson() => {
    'asset': asset.toJson(),
    'decision': decision.toJson(),
  };
}
