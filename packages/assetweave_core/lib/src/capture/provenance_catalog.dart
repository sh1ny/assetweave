import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

import '../catalog_records.dart';
import '../catalog_store.dart';
import '../content/canonical_json.dart';
import '../errors.dart';
import '../library.dart';
import '../mutation/mutation.dart';
import '../normalization/normalize_name.dart';
import '../pagination.dart';
import '../projects.dart' show isProjectId;
import '../store/transaction.dart';
import 'capture_input.dart';

sealed class ProvenanceField implements JsonRecord {
  const ProvenanceField(this.artifactId, this.field);

  final String artifactId;
  final String field;
}

final class UnrecordedClaim extends ProvenanceField {
  const UnrecordedClaim(super.artifactId, super.field);

  @override
  Map<String, Object?> toJson() => {
    'artifactId': artifactId,
    'field': field,
    'state': 'not-recorded',
  };
}

final class ProvenanceRecord extends ProvenanceField
    implements CatalogSnapshot {
  ProvenanceRecord._({
    required this.id,
    required this.revisionId,
    required String artifactId,
    required this.claim,
    required this.revision,
    required this.actor,
    required this.at,
  }) : super(artifactId, claim.field);

  final String id;
  final String revisionId;
  final ProvenanceClaim claim;
  @override
  final int revision;
  final Channel actor;
  final String at;

  ClaimState get state => claim.state;
  ClaimSource get source => claim.source;
  Object? get value => claim.value;

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'revisionId': revisionId,
    'artifactId': artifactId,
    ...claim.toJson(),
    'revision': revision,
    'actor': actor.name,
    'at': at,
  };
}

typedef _ClaimKey = ({String field, String id});

const _claimMissing = AssetWeaveError(
  AssetWeaveErrorCode.notFound,
  'Provenance assertion was not found.',
);

const _selectClaim = '''
  SELECT a.id, a.artifact_id, a.field, r.id AS revision_id, r.revision,
         r.state, r.value_json, r.source_kind, r.source_detail, e.actor, e.recorded_at
  FROM provenance_assertions a
  JOIN provenance_revisions r ON r.assertion_id = a.id
  JOIN audit_events e ON e.id = r.audit_event_id
''';

final class ProvenanceCatalog {
  ProvenanceCatalog(this._library, this._mutation);

  final Library _library;
  final MutationEngine _mutation;
  Database get _db => _library.database;

  ProvenanceRecord get(String id) {
    validateCatalogId(id, 'assertionId');
    return protectStorage(() => _current(id) ?? (throw _claimMissing));
  }

  ProvenanceField readField(String artifactId, String name) {
    validateCatalogId(artifactId, 'artifactId');
    final field = normalizeClaimField(name);
    return protectStorage(() {
      final rows = _db.select(
        '''
        $_selectClaim
        WHERE a.artifact_id = ? AND a.field = ? AND r.revision = a.revision
      ''',
        [artifactId, field],
      );
      if (rows.isNotEmpty) return _fromRow(rows.single);
      CatalogTable.artifact.requireId(_db, artifactId);
      return UnrecordedClaim(artifactId, field);
    });
  }

  QueryPage<ProvenanceRecord> list(String artifactId, PageInput input) {
    validateCatalogId(artifactId, 'artifactId');
    final cursor = KeysetCursor<_ClaimKey>(
      'artifacts/$artifactId/provenance',
      input,
      decodeKey: (data) => switch (data) {
        [String field, String id]
            when field.isNotEmpty &&
                field.length <= 200 &&
                field == trimCatalogName(field) &&
                isProjectId(id) =>
          (field: field, id: id),
        _ => null,
      },
      encodeKey: (key) => [key.field, key.id],
    );
    return catalogPage(
      _library,
      cursor,
      (after, count) {
        CatalogTable.artifact.requireId(_db, artifactId);
        return _db.select(
          '''
        $_selectClaim
        WHERE a.artifact_id = ? AND r.revision = a.revision
        ${after == null ? '' : 'AND (a.field, a.id) > (?, ?)'}
        ORDER BY a.field, a.id LIMIT ?
      ''',
          [
            artifactId,
            if (after != null) ...[after.field, after.id],
            count,
          ],
        );
      },
      _fromRow,
      (record) => (field: record.field, id: record.id),
    );
  }

  QueryPage<ProvenanceRecord> history(String id, PageInput input) {
    validateCatalogId(id, 'assertionId');
    final cursor = KeysetCursor<int>(
      'provenance/$id/history',
      input,
      decodeKey: (data) => switch (data) {
        [int revision] when revision > 0 => revision,
        _ => null,
      },
      encodeKey: (revision) => [revision],
    );
    return catalogPage(
      _library,
      cursor,
      (after, count) {
        if (_db.select('SELECT 1 FROM provenance_assertions WHERE id = ?', [
          id,
        ]).isEmpty) {
          throw _claimMissing;
        }
        return _db.select(
          '''
        $_selectClaim
        WHERE a.id = ? AND r.revision > ? ORDER BY r.revision LIMIT ?
      ''',
          [id, after ?? 0, count],
        );
      },
      _fromRow,
      (record) => record.revision,
    );
  }

  ProvenanceRecord correct(
    String id,
    int expectedRevision,
    ProvenanceClaim claim,
  ) {
    validateCatalogId(id, 'assertionId');
    validateExpectedRevision(expectedRevision);
    final normalized = normalizeClaim(claim);
    requireMetadataSize(canonicalContentJson(normalized.toJson()), 'claim');
    return _mutation.mutate<ProvenanceRecord, ProvenanceRecord>(
      targetType: 'provenance',
      targetId: id,
      checkRevisions: () {
        final current = requireCatalogRevision(_current(id), expectedRevision);
        if (current.field != normalized.field) {
          throw AssetWeaveError.invalidField(
            'claim.field',
            'A correction cannot rename a claim field.',
          );
        }
        return current;
      },
      write: (context, observed) {
        final current = observed!;
        final revision = current.revision + 1;
        final record = ProvenanceRecord._(
          id: id,
          revisionId: _insertRevision(context, id, revision, normalized),
          artifactId: current.artifactId,
          claim: normalized,
          revision: revision,
          actor: _mutation.channel,
          at: context.at,
        );
        _db.execute(
          'UPDATE provenance_assertions SET revision = ? WHERE id = ?',
          [revision, id],
        );
        return MutationChange(
          before: current.toJson(),
          after: record.toJson(),
          result: record,
        );
      },
    );
  }

  ProvenanceRecord? _current(String id) {
    final rows = _db.select(
      '$_selectClaim WHERE a.id = ? AND r.revision = a.revision',
      [id],
    );
    return rows.isEmpty ? null : _fromRow(rows.single);
  }

  void insertInitial(
    MutationContext context,
    String artifactId,
    List<ProvenanceClaim> claims,
  ) {
    for (final claim in claims) {
      final id = const Uuid().v4();
      _db.execute(
        'INSERT INTO provenance_assertions (id, artifact_id, field, revision) VALUES (?, ?, ?, 1)',
        [id, artifactId, claim.field],
      );
      _insertRevision(context, id, 1, claim);
    }
  }

  String _insertRevision(
    MutationContext context,
    String assertionId,
    int revision,
    ProvenanceClaim claim,
  ) {
    final revisionId = const Uuid().v4();
    _db.execute(
      '''
      INSERT INTO provenance_revisions (id, assertion_id, revision, state, value_json, source_kind, source_detail, audit_event_id)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?)
    ''',
      [
        revisionId,
        assertionId,
        revision,
        claim.state.name,
        claim.state == ClaimState.known
            ? canonicalContentJson(claim.value)
            : null,
        claim.source.kind,
        claim.source.detail,
        context.eventId,
      ],
    );
    return revisionId;
  }
}

ProvenanceRecord _fromRow(Row row) {
  final field = row['field'] as String;
  final source = ClaimSource(
    row['source_kind'] as String,
    detail: row['source_detail'] as String?,
  );
  final claim = switch (ClaimState.values.byName(row['state'] as String)) {
    ClaimState.known => ProvenanceClaim.known(
      field,
      source,
      decodeClaimValue(row['value_json'] as String),
    ),
    ClaimState.unknown => ProvenanceClaim.unknown(field, source),
    ClaimState.absent => ProvenanceClaim.absent(field, source),
  };
  return ProvenanceRecord._(
    id: row['id'] as String,
    revisionId: row['revision_id'] as String,
    artifactId: row['artifact_id'] as String,
    claim: claim,
    revision: row['revision'] as int,
    actor: Channel.values.byName(row['actor'] as String),
    at: row['recorded_at'] as String,
  );
}
