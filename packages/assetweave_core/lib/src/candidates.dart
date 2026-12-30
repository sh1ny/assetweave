import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

import 'catalog_records.dart';
import 'catalog_store.dart';
import 'errors.dart';
import 'library.dart';
import 'mutation/mutation.dart';
import 'media/glb.dart';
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

typedef SlotCandidateCounts = ({int shown, int hidden});

/// Catalog facts for a desktop tile. No artwork bytes have been checked.
final class CandidateArtwork implements JsonRecord {
  const CandidateArtwork({
    required this.candidate,
    required this.name,
    required this.kind,
    required this.fileCount,
    this.modelFormat,
    this.godot = false,
    required this.capturedAt,
    required this.recordedBy,
    required this.placedBy,
    required this.selected,
    required this.captureWatermark,
  });

  final CandidateRecord candidate;
  final String name;
  final String kind;
  final int fileCount;
  final String? modelFormat;
  final bool godot;
  final String capturedAt;
  final Channel recordedBy;
  final Channel placedBy;
  final bool selected;
  final int? captureWatermark;

  @override
  Map<String, Object?> toJson() => {
    'candidate': candidate.toJson(),
    'name': name,
    'kind': kind,
    'fileCount': fileCount,
    'capturedAt': capturedAt,
    'recordedBy': recordedBy.name,
    'placedBy': placedBy.name,
    'selected': selected,
    'captureWatermark': captureWatermark,
  };
}

typedef _PlacementKey = ({String placedAt, String id});
final _placementTime = RegExp(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$');

final _selectArtwork =
    '''
  SELECT c.*, a.name, a.kind, a.captured_at, a.recorded_by,
      (SELECT count(*) FROM content_members m WHERE m.artifact_id = a.id)
          AS file_count,
      ${modelSourceSql('a.id')} AS model_source,
      (SELECT engine FROM game_projects WHERE project_id=a.project_id) AS owner_engine,
      (c.id = s.selected_candidate_id) AS is_selected,
      p.actor AS placed_by, ar.audit_event_id AS capture_watermark
  FROM candidates c
  JOIN slots s ON s.id = c.slot_id
  JOIN artifacts a ON a.id = c.artifact_id
  JOIN candidate_revisions cr ON cr.candidate_id = c.id AND cr.revision = 1
  JOIN audit_events p ON p.id = cr.audit_event_id
  LEFT JOIN capture_receipts capture ON capture.artifact_id = a.id AND capture.candidate_id = c.id
  LEFT JOIN artifact_revisions ar ON ar.artifact_id = capture.artifact_id AND ar.revision = 1
''';

KeysetCursor<_PlacementKey> _placementCursor(String scope, PageInput input) =>
    KeysetCursor(
      scope,
      input,
      decodeKey: (data) => switch (data) {
        [String at, String id]
            when _placementTime.hasMatch(at) && isProjectId(id) =>
          (placedAt: at, id: id),
        _ => null,
      },
      encodeKey: (key) => [key.placedAt, key.id],
    );

_PlacementKey _placementKey(CandidateRecord record) =>
    (placedAt: record.placedAt, id: record.id);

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
    CatalogTable.artifact.requireId(_db, artifactId);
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
    return protectStorage(() => find(id) ?? CatalogTable.candidate.notFound());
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
      checkRevisions: () => requireCatalogRevision(find(id), expectedRevision),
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
    final cursor = _placementCursor('candidates/slot/$slotId/$scope', input);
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
      _placementKey,
    );
  }

  QueryPage<CandidateArtwork> browse(
    String slotId,
    bool includeHidden,
    PageInput input,
  ) {
    validateCatalogId(slotId, 'slotId');
    final scope = includeHidden ? 'all' : 'visible';
    return catalogPage(
      _library,
      _placementCursor('candidates/slot/$slotId/$scope/newest', input),
      (after, count) {
        CatalogTable.slot.requireId(_db, slotId);
        return _db.select(
          '''
          $_selectArtwork
          WHERE c.slot_id = ?
          ${includeHidden ? '' : 'AND c.hidden = 0'}
          ${after == null ? '' : 'AND (c.placed_at, c.id) < (?, ?)'}
          ORDER BY c.placed_at DESC, c.id DESC LIMIT ?
          ''',
          [
            slotId,
            if (after != null) ...[after.placedAt, after.id],
            count,
          ],
        );
      },
      _artworkFromRow,
      (artwork) => _placementKey(artwork.candidate),
    );
  }

  String browseAfter(CandidateRecord record, bool includeHidden, int limit) {
    final scope = includeHidden ? 'all' : 'visible';
    return _placementCursor(
      'candidates/slot/${record.slotId}/$scope/newest',
      PageInput(limit: limit),
    ).encode(_placementKey(record));
  }

  CandidateArtwork getArtwork(String candidateId) {
    validateCatalogId(candidateId, 'candidateId');
    return protectStorage(() {
      final rows = _db.select('$_selectArtwork WHERE c.id = ?', [candidateId]);
      if (rows.isEmpty) CatalogTable.candidate.notFound();
      return _artworkFromRow(rows.single);
    });
  }

  SlotCandidateCounts counts(String slotId) => batchCounts([slotId])[slotId]!;

  Map<String, SlotCandidateCounts> batchCounts(List<String> slotIds) {
    if (slotIds.isEmpty) return const {};
    if (slotIds.length > 50) {
      throw AssetWeaveError.invalidField('slotIds', 'Use at most 50 slots.');
    }
    for (var index = 0; index < slotIds.length; index++) {
      validateCatalogId(
        slotIds[index],
        slotIds.length == 1 ? 'slotId' : 'slotIds.$index',
      );
    }
    final distinct = slotIds.toSet();
    return protectStorage(() {
      final parameters = List.filled(distinct.length, '?').join(', ');
      final rows = _db.select('''
        SELECT s.id,
            count(*) FILTER (WHERE c.hidden = 0) AS shown,
            count(*) FILTER (WHERE c.hidden = 1) AS hidden
        FROM slots s
        LEFT JOIN candidates c ON c.slot_id = s.id
        WHERE s.id IN ($parameters)
        GROUP BY s.id
        ''', distinct.toList(growable: false));
      if (rows.length != distinct.length) CatalogTable.slot.notFound();
      return Map.unmodifiable({
        for (final row in rows)
          row['id'] as String: (
            shown: row['shown'] as int,
            hidden: row['hidden'] as int,
          ),
      });
    });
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

  CandidateRecord? find(String id) {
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

  CandidateRecord reviseReview(
    CandidateRecord current,
    CandidateReviewState state,
    MutationContext context,
  ) {
    final record = _candidateFromRow(
      _db
          .select(
            '''
      UPDATE candidates SET review_state = ?, revision = revision + 1
      WHERE id = ? RETURNING *
    ''',
            [state.wireName, current.id],
          )
          .single,
    );
    _recordRevision(record, context.eventId);
    return record;
  }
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

CandidateArtwork _artworkFromRow(Row row) => CandidateArtwork(
  candidate: _candidateFromRow(row),
  name: row['name'] as String,
  kind: row['kind'] as String,
  fileCount: row['file_count'] as int,
  modelFormat: modelHint(row['model_source']),
  godot: row['owner_engine'] == 'godot',
  capturedAt: row['captured_at'] as String,
  recordedBy: Channel.values.byName(row['recorded_by'] as String),
  placedBy: Channel.values.byName(row['placed_by'] as String),
  selected: row['is_selected'] == 1,
  captureWatermark: row['capture_watermark'] as int?,
);
