import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

import '../asset_slot_catalog.dart';
import '../candidates.dart';
import '../catalog_records.dart';
import '../catalog_store.dart';
import '../errors.dart';
import '../library.dart';
import '../mutation/mutation.dart';
import '../pagination.dart';
import '../store/transaction.dart';
import 'decision_inputs.dart';
import 'decision_records.dart';

typedef _ReviewObservation = ({
  CandidateRecord candidate,
  SlotRecord slot,
  bool selected,
  CandidateRecord? replacement,
});
typedef _SelectionObservation = ({SlotRecord slot, CandidateRecord? next});

final class DecisionCatalog {
  const DecisionCatalog(
    this._library,
    this._mutation,
    this._catalog,
    this._candidates,
  );

  final Library _library;
  final MutationEngine _mutation;
  final AssetSlotCatalog _catalog;
  final CandidateCatalog _candidates;
  Database get _db => _library.database;

  ReviewResult review(String candidateId, ReviewCandidateInput input) {
    validateReview(candidateId, input);
    final instruction =
        reportedDecisionInstruction(input, _mutation.channel) ??
        _reviewAction(candidateId, input);
    return _mutation.mutate<ReviewResult, _ReviewObservation>(
      targetType: 'candidate-review',
      targetId: candidateId,
      authorityInstruction: instruction,
      rationale: input.rationale,
      checkRevisions: () {
        final candidate = requireCatalogRevision(
          _candidates.find(candidateId),
          input.expectedCandidateRevision,
        );
        final slot = _catalog.findSlot(candidate.slotId)!;
        if (input.expectedSlotRevision case final revision?) {
          requireCatalogRevision(slot, revision);
        }
        final replacement = switch (input.replacementCandidateId) {
          final id? => _target(id, input.expectedReplacementCandidateRevision!),
          null => null,
        };
        final selected = slot.selectedCandidateId == candidate.id;
        _checkDisposition(selected, input);
        if (replacement != null &&
            (replacement.id == candidate.id || replacement.slotId != slot.id)) {
          throw AssetWeaveError(
            AssetWeaveErrorCode.conflict,
            'Replacement must be another candidate in the same slot.',
            current: replacement.toJson(),
          );
        }
        return (
          candidate: candidate,
          slot: slot,
          selected: selected,
          replacement: replacement,
        );
      },
      write: (context, observed) {
        final (:candidate, :slot, :selected, :replacement) = observed!;
        final metadata = _metadata(context, instruction, input.rationale);
        final updated = _candidates.reviseReview(
          candidate,
          input.nextState,
          context,
        );
        final decision = _recordReview(
          candidate,
          updated,
          input.disposition,
          metadata,
        );
        final changed = switch (input.disposition) {
          SelectionDisposition.clear || SelectionDisposition.replace =>
            _writeSelection(slot, candidate, replacement, context, metadata),
          _ => null,
        };
        return MutationChange(
          before: {
            'candidate': candidate.toJson(),
            'selection': slot.selectedCandidateId,
          },
          after: {
            'candidate': updated.toJson(),
            'selection': changed == null
                ? slot.selectedCandidateId
                : changed.selection.slot.selectedCandidateId,
            'selectionDisposition': input.disposition?.name,
          },
          result: ReviewResult(
            candidate: updated,
            decision: decision,
            selection:
                changed?.selection ?? (selected ? _state(slot, updated) : null),
            selectionDecision: changed?.decision,
          ),
        );
      },
    );
  }

  SelectionResult select(String slotId, SelectCandidateInput input) {
    validateSelection(slotId, input);
    final nextId = input.nextCandidateId;
    final instruction =
        reportedDecisionInstruction(input, _mutation.channel) ??
        (nextId == null
            ? 'App action: clear selection in slot $slotId'
            : 'App action: select candidate $nextId in slot $slotId');
    return _mutation.mutate<SelectionResult, _SelectionObservation>(
      targetType: 'slot-selection',
      targetId: slotId,
      authorityInstruction: instruction,
      rationale: input.rationale,
      checkRevisions: () {
        final slot = requireCatalogRevision(
          _catalog.findSlot(slotId),
          input.expectedSlotRevision,
        );
        final next = nextId == null
            ? null
            : _target(nextId, input.expectedCandidateRevision!);
        if (next != null && next.slotId != slot.id) {
          throw AssetWeaveError(
            AssetWeaveErrorCode.conflict,
            'Selected candidate belongs to another slot.',
            current: next.toJson(),
          );
        }
        return (slot: slot, next: next);
      },
      write: (context, observed) {
        final (:slot, :next) = observed!;
        final previousId = slot.selectedCandidateId;
        final previous = previousId == null
            ? null
            : (next?.id == previousId ? next : _candidates.find(previousId)!);
        final result = _writeSelection(
          slot,
          previous,
          next,
          context,
          _metadata(context, instruction, input.rationale),
        );
        return MutationChange(
          before: result.decision.previous?.toJson(),
          after: result.decision.next?.toJson(),
          result: result,
        );
      },
    );
  }

  StageResult setStage(String assetId, SetAssetStageInput input) {
    final stage = validatedStage(assetId, input);
    final instruction =
        reportedDecisionInstruction(input, _mutation.channel) ??
        (stage == null
            ? 'App action: clear human stage for asset $assetId'
            : 'App action: set human stage for asset $assetId to $stage');
    return _mutation.mutate<StageResult, AssetRecord>(
      targetType: 'asset-stage',
      targetId: assetId,
      authorityInstruction: instruction,
      rationale: input.rationale,
      checkRevisions: () => requireCatalogRevision(
        _catalog.findAsset(assetId),
        input.expectedAssetRevision,
      ),
      write: (context, observed) {
        final current = observed!;
        final updated = _catalog.reviseStage(current, stage, context);
        final metadata = _metadata(context, instruction, input.rationale);
        final decision = AssetStageDecision(
          id: const Uuid().v4(),
          revision: updated.revision,
          metadata: metadata,
          assetId: assetId,
          previousStage: current.stage,
          nextStage: updated.stage,
        );
        _db.execute(
          '''
          INSERT INTO asset_stage_decisions
            (id, asset_id, revision, previous_stage, next_stage, authority_id, audit_event_id)
          VALUES (?, ?, ?, ?, ?, ?, ?)
        ''',
          [
            decision.id,
            assetId,
            updated.revision,
            current.stage,
            updated.stage,
            metadata.authority.id,
            metadata.auditEventId,
          ],
        );
        return MutationChange(
          before: current.toJson(),
          after: updated.toJson(),
          result: StageResult(asset: updated, decision: decision),
        );
      },
    );
  }

  SlotDecisionState getSlot(String slotId) {
    validateCatalogId(slotId, 'slotId');
    return protectStorage(
      () => inTransaction(_db, 'BEGIN', () {
        final slot = _catalog.findSlot(slotId) ?? CatalogTable.slot.notFound();
        final id = slot.selectedCandidateId;
        return _state(slot, id == null ? null : _candidates.find(id)!);
      }),
    );
  }

  QueryPage<CandidateReviewDecision> reviewHistory(
    String candidateId,
    PageInput input,
    DecisionHistoryOrder order,
  ) => _history(
    CatalogTable.candidate,
    'candidate_reviews',
    candidateId,
    input,
    order,
    (row, metadata) => CandidateReviewDecision(
      id: row['id'] as String,
      revision: row['revision'] as int,
      metadata: metadata,
      candidateId: row['candidate_id'] as String,
      artifactId: row['artifact_id'] as String,
      previousState: _stateFromRow(row['previous_state'] as String),
      nextState: _stateFromRow(row['next_state'] as String),
      selectionDisposition: switch (row['selection_disposition']) {
        final String value => SelectionDisposition.values.byName(value),
        _ => null,
      },
    ),
  );

  QueryPage<SlotSelectionDecision> selectionHistory(
    String slotId,
    PageInput input,
    DecisionHistoryOrder order,
  ) => _history(
    CatalogTable.slot,
    'slot_selections',
    slotId,
    input,
    order,
    (row, metadata) => SlotSelectionDecision(
      id: row['id'] as String,
      revision: row['revision'] as int,
      metadata: metadata,
      slotId: row['slot_id'] as String,
      previous: _targetFromRow(row, 'previous'),
      next: _targetFromRow(row, 'next'),
    ),
    extraColumns: ', p.artifact_id AS previous_artifact_id, n.artifact_id AS next_artifact_id',
    extraJoins: '''
            LEFT JOIN candidates p ON p.id = d.previous_candidate_id
            LEFT JOIN candidates n ON n.id = d.next_candidate_id
          ''',
  );

  QueryPage<AssetStageDecision> stageHistory(
    String assetId,
    PageInput input,
    DecisionHistoryOrder order,
  ) => _history(
    CatalogTable.asset,
    'asset_stage_decisions',
    assetId,
    input,
    order,
    (row, metadata) => AssetStageDecision(
      id: row['id'] as String,
      revision: row['revision'] as int,
      metadata: metadata,
      assetId: row['asset_id'] as String,
      previousStage: row['previous_stage'] as String?,
      nextStage: row['next_stage'] as String?,
    ),
  );

  List<String> recentStages() => protectStorage(() {
    final stages = <String>{};
    for (final row in _db.select('''
      SELECT next_stage FROM asset_stage_decisions
      ORDER BY audit_event_id DESC LIMIT 50
    ''')) {
      if (row['next_stage'] case final String value) stages.add(value);
      if (stages.length == 20) break;
    }
    return List.unmodifiable(stages);
  });

  CandidateRecord _target(String candidateId, int expectedRevision) {
    final candidate =
        _candidates.find(candidateId) ?? CatalogTable.candidate.notFound();
    return requireCatalogRevision(candidate, expectedRevision);
  }

  DecisionMetadata _metadata(
    MutationContext context,
    String instruction,
    String? rationale,
  ) => (
    auditEventId: context.eventId,
    actor: _mutation.channel,
    at: context.at,
    authority: CatalogHistoryAuthority(
      id: context.authorityId!,
      channel: _mutation.channel == Channel.app ? 'app' : 'reported',
      instruction: instruction,
      recordedBy: _mutation.channel,
      recordedAt: context.at,
    ),
    rationale: rationale,
  );

  CandidateReviewDecision _recordReview(
    CandidateRecord previous,
    CandidateRecord next,
    SelectionDisposition? disposition,
    DecisionMetadata metadata,
  ) {
    final decision = CandidateReviewDecision(
      id: const Uuid().v4(),
      revision: next.revision,
      metadata: metadata,
      candidateId: next.id,
      artifactId: next.artifactId,
      previousState: previous.reviewState,
      nextState: next.reviewState,
      selectionDisposition: disposition,
    );
    _db.execute(
      '''
      INSERT INTO candidate_reviews (id, candidate_id, artifact_id, revision,
        previous_state, next_state, selection_disposition, authority_id, audit_event_id)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
    ''',
      [
        decision.id,
        next.id,
        next.artifactId,
        next.revision,
        previous.reviewState.wireName,
        next.reviewState.wireName,
        disposition?.name,
        metadata.authority.id,
        metadata.auditEventId,
      ],
    );
    return decision;
  }

  SelectionResult _writeSelection(
    SlotRecord slot,
    CandidateRecord? previous,
    CandidateRecord? next,
    MutationContext context,
    DecisionMetadata metadata,
  ) {
    final updated = _catalog.reviseSelection(slot, next?.id, context);
    final decision = SlotSelectionDecision(
      id: const Uuid().v4(),
      revision: updated.revision,
      metadata: metadata,
      slotId: slot.id,
      previous: _selectionTarget(previous),
      next: _selectionTarget(next),
    );
    _db.execute(
      '''
      INSERT INTO slot_selections (id, slot_id, revision, previous_candidate_id,
        next_candidate_id, authority_id, audit_event_id)
      VALUES (?, ?, ?, ?, ?, ?, ?)
    ''',
      [
        decision.id,
        slot.id,
        updated.revision,
        previous?.id,
        next?.id,
        metadata.authority.id,
        metadata.auditEventId,
      ],
    );
    return SelectionResult(
      selection: _state(updated, next),
      decision: decision,
    );
  }

  QueryPage<T> _history<T extends DecisionRecord>(
    CatalogTable owner,
    String table,
    String id,
    PageInput input,
    DecisionHistoryOrder order,
    T Function(Row, DecisionMetadata) decode, {
    String extraColumns = '',
    String extraJoins = '',
  }) {
    validateCatalogId(id, '${owner.name}Id');
    final newest = order == DecisionHistoryOrder.newestFirst;
    final cursor = KeysetCursor<int>(
      newest ? '$table/$id/newest' : '$table/$id',
      input,
      decodeKey: (data) => switch (data) {
        [int revision] when revision > 1 => revision,
        _ => null,
      },
      encodeKey: (revision) => [revision],
    );
    return catalogPage(
      _library,
      cursor,
      (after, count) {
        owner.requireId(_db, id);
        return _db.select(
          '''
        SELECT d.*, a.actor, a.recorded_at AS at, a.rationale,
               u.channel, u.instruction, u.recorded_by, u.recorded_at AS authority_at
               $extraColumns
        FROM $table d
        JOIN audit_events a ON a.id = d.audit_event_id
        JOIN authorities u ON u.id = a.authority_id
        $extraJoins
        WHERE d.${owner.name}_id = ?
          ${after == null ? '' : 'AND d.revision ${newest ? '<' : '>'} ?'}
        ORDER BY d.revision ${newest ? 'DESC' : 'ASC'} LIMIT ?
      ''',
          [id, ?after, count],
        );
      },
      (row) => decode(row, (
        auditEventId: row['audit_event_id'] as int,
        actor: Channel.values.byName(row['actor'] as String),
        at: row['at'] as String,
        authority: CatalogHistoryAuthority(
          id: row['authority_id'] as String,
          channel: row['channel'] as String,
          instruction: row['instruction'] as String,
          recordedBy: Channel.values.byName(row['recorded_by'] as String),
          recordedAt: row['authority_at'] as String,
        ),
        rationale: row['rationale'] as String?,
      )),
      (decision) => decision.revision,
    );
  }
}

String _reviewAction(String candidateId, ReviewCandidateInput input) {
  final action =
      'App action: review candidate $candidateId as ${input.nextState.wireName}';
  return switch (input.disposition) {
    null => action,
    SelectionDisposition.replace =>
      '$action; reject selected: replace with candidate ${input.replacementCandidateId}',
    final disposition => '$action; reject selected: ${disposition.name}',
  };
}

void _checkDisposition(bool selected, ReviewCandidateInput input) {
  if (selected && input.nextState == CandidateReviewState.rejected) {
    const message =
        'Rejecting the selected candidate requires an explicit keep, clear, or replace and the expected slot revision.';
    if (input.disposition == null) {
      throw AssetWeaveError.invalidField('disposition', message);
    }
    if (input.expectedSlotRevision == null) {
      throw AssetWeaveError.invalidField('expectedSlotRevision', message);
    }
  } else if (input.disposition != null) {
    throw AssetWeaveError.invalidField(
      'disposition',
      'Only the currently selected candidate can use a rejection disposition.',
    );
  }
}

SlotDecisionState _state(SlotRecord slot, CandidateRecord? candidate) =>
    SlotDecisionState(
      slot: slot,
      selected: candidate == null ? null : (candidate: candidate),
    );

SelectionTarget? _selectionTarget(CandidateRecord? candidate) =>
    candidate == null
    ? null
    : SelectionTarget(
        candidateId: candidate.id,
        artifactId: candidate.artifactId,
      );

SelectionTarget? _targetFromRow(Row row, String side) =>
    switch (row['${side}_candidate_id']) {
      final String id => SelectionTarget(
        candidateId: id,
        artifactId: row['${side}_artifact_id'] as String,
      ),
      _ => null,
    };

CandidateReviewState _stateFromRow(String value) =>
    CandidateReviewState.values.firstWhere((state) => state.wireName == value);
