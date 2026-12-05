import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

import 'catalog_records.dart';
import 'catalog_store.dart';
import 'errors.dart';
import 'library.dart';
import 'mutation/mutation.dart';
import 'pagination.dart';
import 'projects.dart' show isProjectId;
import 'store/transaction.dart';

enum CandidateReviewState {
  unreviewed('unreviewed'),
  reviewedUndecided('reviewed-undecided'),
  approved('approved'),
  rejected('rejected');

  const CandidateReviewState(this.wireName);

  final String wireName;
}

final class CandidateRecord implements CatalogSnapshot {
  const CandidateRecord({
    required this.id,
    required this.slotId,
    required this.artifactId,
    required this.reviewState,
    required this.hidden,
    required this.revision,
    required this.placedAt,
  });

  final String id;
  final String slotId;
  final String artifactId;
  final CandidateReviewState reviewState;
  final bool hidden;
  @override
  final int revision;
  final String placedAt;

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'slotId': slotId,
    'artifactId': artifactId,
    'reviewState': reviewState.wireName,
    'hidden': hidden,
    'revision': revision,
    'placedAt': placedAt,
  };
}

typedef _PlacementKey = ({String placedAt, String id});
final _placementTime = RegExp(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$');

/// Capture owns `artifacts` and calls [placeInMutation] in its existing
/// transaction. Placement never creates an artifact row or opens a nested
/// transaction. It shares capture's artifact audit event.
///
/// Any change to candidate review or visibility appends a snapshot at the new
/// revision in the same mutation. When M5 introduces clips, replace the named
/// placement index and update its insert guard to distinguish whole artifacts
/// and clips. Enforce clip and artifact pairing without rebuilding the
/// populated candidates table.
final class CandidateCatalog {
  const CandidateCatalog(this._library, this._mutation);

  final Library _library;
  final MutationEngine _mutation;
  Database get _db => _library.database;

  CandidateRecord place(String slotId, String artifactId) {
    validateCatalogId(slotId, 'slotId');
    validateCatalogId(artifactId, 'artifactId');
    final id = const Uuid().v4();
    return _mutation.mutate<CandidateRecord, Never>(
      targetType: 'candidate',
      targetId: id,
      write: (context, _) {
        final record = placeInMutation(
          context,
          id: id,
          slotId: slotId,
          artifactId: artifactId,
        );
        return MutationChange(after: record.toJson(), result: record);
      },
    );
  }

  /// Inserts placement and its revision using the caller's mutation and audit ID.
  /// IDs must already be validated. Missing targets and duplicates have the same
  /// errors here as in standalone placement.
  CandidateRecord placeInMutation(
    MutationContext context, {
    required String id,
    required String slotId,
    required String artifactId,
  }) {
    CatalogTable.slot.requireId(_db, slotId);
    // Catalogs on this schema may not have had the capture migration yet.
    if (_db
            .select(
              "SELECT 1 FROM sqlite_schema WHERE type = 'table' AND name = 'artifacts'",
            )
            .isEmpty ||
        _db.select('SELECT 1 FROM artifacts WHERE id = ?', [
          artifactId,
        ]).isEmpty) {
      throw const AssetWeaveError(
        AssetWeaveErrorCode.notFound,
        'Artifact was not found.',
      );
    }
    final duplicate = _db.select(
      'SELECT * FROM candidates WHERE slot_id = ? AND artifact_id = ?',
      [slotId, artifactId],
    );
    if (duplicate.isNotEmpty) {
      throw AssetWeaveError(
        AssetWeaveErrorCode.conflict,
        'This artifact is already placed in this slot.',
        current: _candidateFromRow(duplicate.single).toJson(),
      );
    }
    final record = CandidateRecord(
      id: id,
      slotId: slotId,
      artifactId: artifactId,
      reviewState: CandidateReviewState.unreviewed,
      hidden: false,
      revision: 1,
      placedAt: context.at,
    );
    _db.execute(
      '''
      INSERT INTO candidates (id, slot_id, artifact_id, placed_at) VALUES (?, ?, ?, ?)
    ''',
      [id, slotId, artifactId, context.at],
    );
    _recordRevision(record, context.eventId);
    return record;
  }

  CandidateRecord get(String id) {
    validateCatalogId(id, 'candidateId');
    return protectStorage(() => _find(id) ?? CatalogTable.candidate.notFound());
  }

  CandidateRecord setHidden(
    String id, {
    required int expectedRevision,
    required bool hidden,
  }) {
    validateCatalogId(id, 'candidateId');
    validateExpectedRevision(expectedRevision);
    return _mutation.mutate<CandidateRecord, CandidateRecord>(
      targetType: 'candidate',
      targetId: id,
      checkRevisions: () => requireCatalogRevision(_find(id), expectedRevision),
      write: (context, observed) {
        final current = observed!;
        final record = CandidateRecord(
          id: id,
          slotId: current.slotId,
          artifactId: current.artifactId,
          reviewState: current.reviewState,
          hidden: hidden,
          revision: current.revision + 1,
          placedAt: current.placedAt,
        );
        _db.execute(
          'UPDATE candidates SET hidden = ?, revision = ? WHERE id = ?',
          [hidden ? 1 : 0, record.revision, id],
        );
        _recordRevision(record, context.eventId);
        return MutationChange(
          before: current.toJson(),
          after: record.toJson(),
          result: record,
        );
      },
    );
  }

  QueryPage<CandidateRecord> list(
    String slotId,
    bool includeHidden,
    PageInput input,
  ) {
    validateCatalogId(slotId, 'slotId');
    final scope = includeHidden ? 'all' : 'visible';
    final cursor = KeysetCursor<_PlacementKey>(
      'candidates/slot/$slotId/$scope',
      input,
      decodeKey: (data) => switch (data) {
        [String at, String id]
            when _placementTime.hasMatch(at) && isProjectId(id) =>
          (placedAt: at, id: id),
        _ => null,
      },
      encodeKey: (key) => [key.placedAt, key.id],
    );
    return catalogPage(
      _library,
      cursor,
      (after, count) {
        CatalogTable.slot.requireId(_db, slotId);
        return _db.select(
          '''
          SELECT * FROM candidates WHERE slot_id = ?
          ${includeHidden ? '' : 'AND hidden = 0'}
          ${after == null ? '' : 'AND (placed_at, id) > (?, ?)'}
          ORDER BY placed_at, id LIMIT ?
        ''',
          [
            slotId,
            if (after != null) ...[after.placedAt, after.id],
            count,
          ],
        );
      },
      _candidateFromRow,
      (record) => (placedAt: record.placedAt, id: record.id),
    );
  }

  QueryPage<CatalogHistoryEntry<CandidateRecord>> history(
    String id,
    PageInput input,
  ) => catalogHistory(
    _library,
    CatalogTable.candidate,
    id,
    input,
    'current.slot_id, current.artifact_id, current.placed_at',
    _candidateFromRow,
  );

  CandidateRecord? _find(String id) {
    final rows = _db.select('SELECT * FROM candidates WHERE id = ?', [id]);
    return rows.isEmpty ? null : _candidateFromRow(rows.single);
  }

  void _recordRevision(CandidateRecord record, int eventId) => _db.execute(
    '''
    INSERT INTO candidate_revisions (candidate_id, revision, review_state, hidden, audit_event_id)
    VALUES (?, ?, ?, ?, ?)
  ''',
    [
      record.id,
      record.revision,
      record.reviewState.wireName,
      record.hidden ? 1 : 0,
      eventId,
    ],
  );
}

CandidateRecord _candidateFromRow(Row row) => CandidateRecord(
  id: row['id'] as String,
  slotId: row['slot_id'] as String,
  artifactId: row['artifact_id'] as String,
  reviewState: CandidateReviewState.values.firstWhere(
    (state) => state.wireName == row['review_state'],
  ),
  hidden: row['hidden'] == 1,
  revision: row['revision'] as int,
  placedAt: row['placed_at'] as String,
);
