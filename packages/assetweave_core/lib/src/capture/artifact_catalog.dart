import 'dart:isolate';
import 'dart:typed_data';

import 'package:sqlite3/sqlite3.dart';

import '../catalog_records.dart';
import '../catalog_store.dart';
import '../content/content_manifest.dart';
import '../content/content_recovery.dart';
import '../content/content_store.dart';
import '../errors.dart';
import '../library.dart';
import '../mutation/mutation.dart';
import '../media/glb.dart';
import '../pagination.dart';
import '../projects.dart' show isProjectId;
import '../store/transaction.dart';
import 'capture_input.dart';

const unavailableArtwork = AssetWeaveError(
  AssetWeaveErrorCode.contentUnavailable,
  'The preserved artwork could not be verified.',
);

typedef RegisteredArtwork = (
  ArtifactSnapshot snapshot,
  StoredReceipt receipt,
  List<ContentMember> members,
);

/// Reconcile a read-only SQLite snapshot with the preserved descriptor before
/// trusting any member metadata. The snapshot can cross an isolate boundary.
ContentManifest verifiedArtworkManifest(
  ContentStore store,
  RegisteredArtwork registered,
) {
  final (snapshot, receipt, members) = registered;
  final manifest = store.readManifest(snapshot.id);
  final data = manifest.metadata;
  if (manifest.operationId != receipt.operationId ||
      manifest.fingerprint != receipt.fingerprint ||
      data['projectId'] != snapshot.projectId ||
      data['assetId'] != snapshot.assetId ||
      data['kind'] != snapshot.kind ||
      data['name'] != snapshot.name ||
      data['notes'] != snapshot.notes ||
      manifest.members.length != members.length) {
    throw unavailableArtwork;
  }
  for (var index = 0; index < members.length; index++) {
    final member = members[index];
    final preserved = manifest.members[index];
    if (member.ordinal != preserved.ordinal ||
        member.sourceName != preserved.sourceName ||
        member.byteCount != preserved.byteCount ||
        member.sha256 != preserved.sha256 ||
        member.mediaType != preserved.mediaType) {
      throw unavailableArtwork;
    }
  }
  return manifest;
}

enum ArtifactContent {
  available('available'),
  unavailable('unavailable'),
  notChecked('not-checked');

  const ArtifactContent(this.wireName);
  final String wireName;
}

/// The immutable catalog identity plus the mutable visibility snapshot.
final class ArtifactSnapshot implements CatalogSnapshot {
  const ArtifactSnapshot({
    required this.id,
    required this.operationId,
    required this.projectId,
    required this.assetId,
    required this.kind,
    required this.name,
    required this.notes,
    required this.capturedAt,
    required this.actor,
    required this.hidden,
    required this.revision,
  });

  final String id;
  final String operationId;
  final String projectId;
  final String assetId;
  final String kind;
  final String name;
  final String notes;
  final String capturedAt;
  final Channel actor;
  final bool hidden;
  @override
  final int revision;

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'operationId': operationId,
    'projectId': projectId,
    'assetId': assetId,
    'kind': kind,
    'name': name,
    'notes': notes,
    'capturedAt': capturedAt,
    'actor': actor.name,
    'hidden': hidden,
    'revision': revision,
  };
}

// The read surfaces share metadata, not content availability or placement rules.
abstract base class ArtifactView implements JsonRecord {
  const ArtifactView(this.snapshot, this.content, this.candidateId);

  final ArtifactSnapshot snapshot;
  final ArtifactContent content;
  final String? candidateId;

  String get id => snapshot.id;
  String get operationId => snapshot.operationId;
  String get projectId => snapshot.projectId;
  String get assetId => snapshot.assetId;
  String get kind => snapshot.kind;
  String get name => snapshot.name;
  String get notes => snapshot.notes;
  String get capturedAt => snapshot.capturedAt;
  Channel get actor => snapshot.actor;
  bool get hidden => snapshot.hidden;
  int get revision => snapshot.revision;

  @override
  Map<String, Object?> toJson() => {
    ...snapshot.toJson(),
    'content': content.wireName,
    'candidateId': ?candidateId,
  };
}

final class ArtifactRecord extends ArtifactView {
  const ArtifactRecord(
    super.snapshot,
    super.content,
    super.candidateId,
    this.members,
  );

  final List<ContentMember> members;

  @override
  Map<String, Object?> toJson() => {
    ...super.toJson(),
    'members': [for (final member in members) member.toJson()],
  };
}

final class ArtifactSummary extends ArtifactView {
  const ArtifactSummary(
    ArtifactSnapshot snapshot,
    String? candidateId,
    this.candidateCount, {
    this.capturedSlotName,
    this.modelFormat,
    this.godot = false,
  }) : super(snapshot, ArtifactContent.notChecked, candidateId);

  final int candidateCount;
  final String? capturedSlotName;
  final String? modelFormat;
  final bool godot;

  @override
  Map<String, Object?> toJson() => {
    ...super.toJson(),
    'candidateCount': candidateCount,
  };
}

typedef StoredReceipt = ({
  String operationId,
  String artifactId,
  String fingerprint,
  String? candidateId,
});
typedef _CaptureKey = ({String at, String id});

final class ArtifactCatalog {
  ArtifactCatalog(this._library, this._mutation, this._store);

  final Library _library;
  final MutationEngine _mutation;
  final ContentStore _store;
  Database get _db => _library.database;

  void checkReferences(CaptureMetadata metadata) => protectStorage(() {
    final assets = _db.select('SELECT project_id FROM assets WHERE id = ?', [
      metadata.assetId,
    ]);
    if (assets.isEmpty) CatalogTable.asset.notFound();
    if (assets.single['project_id'] != metadata.projectId) {
      throw AssetWeaveError.invalidField(
        'projectId',
        'This project does not own the asset.',
      );
    }
    if (metadata.slotId case final slot?) {
      CatalogTable.slot.requireId(_db, slot);
    }
    for (final input in metadata.inputs) {
      CatalogTable.artifact.requireId(_db, input.artifactId);
    }
  });

  void insert(
    MutationContext context,
    ContentManifest manifest,
    CaptureMetadata metadata,
  ) {
    final id = manifest.artifactId;
    _db.execute(
      '''
      INSERT INTO artifacts (id, operation_id, project_id, asset_id, kind, name, notes, captured_at, recorded_by)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
    ''',
      [
        id,
        manifest.operationId,
        metadata.projectId,
        metadata.assetId,
        metadata.kind,
        metadata.name,
        metadata.notes,
        context.at,
        _mutation.channel.name,
      ],
    );
    _recordRevision(id, 1, false, context.eventId);
    final insert = _db.prepare('''
      INSERT INTO content_members (artifact_id, ordinal, source_name, byte_count, sha256, media_type)
      VALUES (?, ?, ?, ?, ?, ?)
    ''');
    try {
      for (final member in manifest.members) {
        insert.execute([
          id,
          member.ordinal,
          member.sourceName,
          member.byteCount,
          member.sha256,
          member.mediaType,
        ]);
      }
    } finally {
      insert.close();
    }
  }

  void insertReceipt(
    MutationContext context,
    ContentManifest manifest,
    String? candidateId,
  ) {
    _db.execute(
      '''
      INSERT INTO capture_receipts (operation_id, artifact_id, fingerprint, recorded_at, candidate_id)
      VALUES (?, ?, ?, ?, ?)
    ''',
      [
        manifest.operationId,
        manifest.artifactId,
        manifest.fingerprint,
        context.at,
        candidateId,
      ],
    );
  }

  StoredReceipt? receipt(String operationId) => protectStorage(() {
    final rows = _db.select(
      'SELECT * FROM capture_receipts WHERE operation_id = ?',
      [operationId],
    );
    return rows.isEmpty ? null : _receipt(rows.single);
  });

  bool isRegistered(String artifactId) => protectStorage(
    () => _db.select('SELECT 1 FROM capture_receipts WHERE artifact_id = ?', [
      artifactId,
    ]).isNotEmpty,
  );

  Future<ContentRecovery> reconcile() {
    final facts = protectStorage(
      () => {
        for (final row in _db.select(
          'SELECT artifact_id, operation_id, fingerprint FROM capture_receipts',
        ))
          row['artifact_id'] as String: (
            operationId: row['operation_id'] as String,
            fingerprint: row['fingerprint'] as String,
          ),
      },
    );
    return _scanContent(_library.location.path, facts);
  }

  ArtifactRecord get(String id) {
    final registered = readRegistration(id);
    final (snapshot, receipt, members) = registered;
    final ArtifactContent status;
    try {
      _store.verifyPublished(verifiedArtworkManifest(_store, registered));
      status = ArtifactContent.available;
    } on AssetWeaveError catch (error) {
      if (error.code != AssetWeaveErrorCode.contentUnavailable) rethrow;
      return ArtifactRecord(
        snapshot,
        ArtifactContent.unavailable,
        receipt.candidateId,
        members,
      );
    }
    return ArtifactRecord(snapshot, status, receipt.candidateId, members);
  }

  Uint8List readOriginal(String id, int ordinal) {
    if (ordinal < 0 || ordinal >= memberCountLimit) {
      throw AssetWeaveError.invalidField(
        'ordinal',
        'Use a member ordinal from 0 to 127.',
      );
    }
    final registered = readRegistration(id);
    final bytes = _store.verifyPublished(
      verifiedArtworkManifest(_store, registered),
      originalOrdinal: ordinal < registered.$3.length ? ordinal : null,
    );
    return bytes ??
        (throw const AssetWeaveError(
          AssetWeaveErrorCode.notFound,
          'Artwork member was not found.',
        ));
  }

  RegisteredArtwork readRegistration(String id) {
    validateCatalogId(id, 'artifactId');
    return protectStorage(
      () => inTransaction(_db, 'BEGIN', () {
        final rows = _db.select(
          '''
        SELECT a.*, r.fingerprint, r.candidate_id, r.artifact_id FROM artifacts a
        JOIN capture_receipts r ON r.artifact_id = a.id WHERE a.id = ?
      ''',
          [id],
        );
        if (rows.isEmpty) CatalogTable.artifact.notFound();
        final row = rows.single;
        final members = List<ContentMember>.unmodifiable(
          _db
              .select(
                'SELECT * FROM content_members WHERE artifact_id = ? ORDER BY ordinal',
                [id],
              )
              .map(_member),
        );
        return (_snapshot(row), _receipt(row), members);
      }),
    );
  }

  QueryPage<ArtifactSummary> list(
    String assetId,
    bool includeHidden,
    PageInput input,
  ) {
    validateCatalogId(assetId, 'assetId');
    final cursor = KeysetCursor<_CaptureKey>(
      'artifacts/$assetId/$includeHidden',
      input,
      decodeKey: (data) => switch (data) {
        [String at, String id]
            when DateTime.tryParse(at) != null && isProjectId(id) =>
          (at: at, id: id),
        _ => null,
      },
      encodeKey: (key) => [key.at, key.id],
    );
    return catalogPage(
      _library,
      cursor,
      (after, count) {
        CatalogTable.asset.requireId(_db, assetId);
        return _db.select(
          '''
          SELECT page.*, (SELECT count(*) FROM candidates c WHERE c.artifact_id = page.id) AS candidate_count,
              (SELECT c.id FROM candidates c WHERE c.artifact_id = page.id LIMIT 1) AS one_candidate,
              ${modelSourceSql('page.id')} AS model_source,
              (SELECT engine FROM game_projects WHERE project_id=page.project_id) AS owner_engine,
              (SELECT s.name FROM capture_receipts r JOIN candidates c ON c.id = r.candidate_id
               JOIN slots s ON s.id = c.slot_id WHERE r.artifact_id = page.id) AS captured_slot_name
          FROM (
            SELECT * FROM artifacts WHERE asset_id = ? ${includeHidden ? '' : 'AND hidden = 0'}
            ${after == null ? '' : 'AND (captured_at < ? OR (captured_at = ? AND id > ?))'}
            ORDER BY captured_at DESC, id LIMIT ?
          ) page ORDER BY captured_at DESC, id
        ''',
          [
            assetId,
            if (after != null) ...[after.at, after.at, after.id],
            count,
          ],
        );
      },
      (row) {
        final count = row['candidate_count'] as int;
        return ArtifactSummary(
          _snapshot(row),
          count == 1 ? row['one_candidate'] as String : null,
          count,
          capturedSlotName: row['captured_slot_name'] as String?,
          modelFormat: modelHint(row['model_source']),
          godot: row['owner_engine'] == 'godot',
        );
      },
      (item) => (at: item.capturedAt, id: item.id),
    );
  }

  Set<String> agentCreatedAfter(int watermark, List<String> ids) {
    if (ids.length > 50) {
      throw AssetWeaveError.invalidField('ids', 'Use at most 50 artwork IDs.');
    }
    if (ids.isEmpty) return {};
    return protectStorage(() {
      final keys = List.filled(ids.length, '?').join(', ');
      final rows = _db.select(
        'SELECT a.id FROM artifacts a JOIN artifact_revisions r ON r.artifact_id = a.id '
        'WHERE a.id IN ($keys) AND a.recorded_by = ? AND r.revision = 1 AND r.audit_event_id > ?',
        [...ids, Channel.agent.name, watermark],
      );
      return {for (final row in rows) row['id'] as String};
    });
  }

  // Inspect current assertions only after limiting the indexed artwork page.
  List<String> producerSuggestions(String assetId) {
    validateCatalogId(assetId, 'assetId');
    return protectStorage(
      () => [
        for (final row in _db.select(
          r'''
        WITH recent AS MATERIALIZED (
          SELECT id FROM artifacts WHERE asset_id = ?
          ORDER BY captured_at DESC, id LIMIT 50
        )
        SELECT json_extract(r.value_json, '$') AS label
        FROM recent
        JOIN provenance_assertions a ON a.artifact_id = recent.id AND a.field = 'producer'
        JOIN provenance_revisions r ON r.assertion_id = a.id AND r.revision = a.revision
        WHERE r.state = 'known' AND json_type(r.value_json) = 'text'
          AND trim(json_extract(r.value_json, '$')) <> ''
        GROUP BY label ORDER BY max(r.audit_event_id) DESC, label LIMIT 20
      ''',
          [assetId],
        ))
          row['label'] as String,
      ],
    );
  }

  ArtifactSnapshot setHidden(String id, int expectedRevision, bool hidden) {
    validateCatalogId(id, 'artifactId');
    validateExpectedRevision(expectedRevision);
    return _mutation.mutate<ArtifactSnapshot, ArtifactSnapshot>(
      targetType: 'artifact',
      targetId: id,
      checkRevisions: () {
        final rows = _db.select('SELECT * FROM artifacts WHERE id = ?', [id]);
        return requireCatalogRevision(
          rows.isEmpty ? null : _snapshot(rows.single),
          expectedRevision,
        );
      },
      write: (context, observed) {
        final before = observed!;
        final row = _db.select(
          'UPDATE artifacts SET hidden = ?, revision = ? WHERE id = ? RETURNING *',
          [hidden ? 1 : 0, before.revision + 1, id],
        ).single;
        final updated = _snapshot(row);
        _recordRevision(id, updated.revision, hidden, context.eventId);
        return MutationChange(
          before: before.toJson(),
          after: updated.toJson(),
          result: updated,
        );
      },
    );
  }

  QueryPage<CatalogHistoryEntry<ArtifactSnapshot>> history(
    String id,
    PageInput input,
  ) => catalogHistory(
    _library,
    CatalogTable.artifact,
    id,
    input,
    'current.operation_id, current.project_id, current.asset_id, current.kind, current.name, current.notes, current.captured_at, current.recorded_by',
    _snapshot,
  );

  void _recordRevision(String id, int revision, bool hidden, int eventId) {
    _db.execute(
      'INSERT INTO artifact_revisions (artifact_id, revision, hidden, audit_event_id) VALUES (?, ?, ?, ?)',
      [id, revision, hidden ? 1 : 0, eventId],
    );
  }
}

Future<ContentRecovery> _scanContent(
  String path,
  Map<String, RegisteredContent> facts,
) => Isolate.run(() => ContentStore(path).reconcile(registered: facts));

ArtifactSnapshot _snapshot(Row row) => ArtifactSnapshot(
  id: row['id'] as String,
  operationId: row['operation_id'] as String,
  projectId: row['project_id'] as String,
  assetId: row['asset_id'] as String,
  kind: row['kind'] as String,
  name: row['name'] as String,
  notes: row['notes'] as String,
  capturedAt: row['captured_at'] as String,
  actor: Channel.values.byName(row['recorded_by'] as String),
  hidden: row['hidden'] == 1,
  revision: row['revision'] as int,
);

StoredReceipt _receipt(Row row) => (
  operationId: row['operation_id'] as String,
  artifactId: row['artifact_id'] as String,
  fingerprint: row['fingerprint'] as String,
  candidateId: row['candidate_id'] as String?,
);

ContentMember _member(Row row) => ContentMember(
  ordinal: row['ordinal'] as int,
  sourceName: row['source_name'] as String,
  byteCount: row['byte_count'] as int,
  sha256: row['sha256'] as String,
  mediaType: row['media_type'] as String?,
);
