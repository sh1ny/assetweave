import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

import 'catalog_records.dart';
import 'catalog_store.dart';
import 'errors.dart';
import 'library.dart';
import 'mutation/mutation.dart';
import 'normalization/normalize_name.dart';
import 'pagination.dart';
import 'store/transaction.dart';

final class AssetSlotCatalog {
  const AssetSlotCatalog(this._library, this._mutation);

  final Library _library;
  final MutationEngine _mutation;
  Database get _db => _library.database;

  AssetRecord createAsset(String projectId, CreateCatalogInput input) {
    validateCatalogId(projectId, 'projectId');
    final id = const Uuid().v4();
    return _mutation.mutate<AssetRecord, Never>(
      targetType: 'asset',
      targetId: id,
      write: (context, _) {
        CatalogTable.project.requireId(_db, projectId);
        final record = AssetRecord(
          id: id,
          projectId: projectId,
          name: input.name,
          notes: input.notes,
          stage: null,
          revision: 1,
          createdAt: context.at,
          updatedAt: context.at,
        );
        _db.execute(
          '''
          INSERT INTO assets (id, project_id, name, notes, created_at, updated_at)
          VALUES (?, ?, ?, ?, ?, ?)
        ''',
          [id, projectId, record.name, record.notes, context.at, context.at],
        );
        _recordAssetRevision(record, context.eventId);
        return MutationChange(after: record.toJson(), result: record);
      },
    );
  }

  AssetRecord getAsset(String id) {
    validateCatalogId(id, 'assetId');
    return protectStorage(() => findAsset(id) ?? CatalogTable.asset.notFound());
  }

  AssetRecord updateAsset(String id, UpdateCatalogInput input) {
    validateCatalogId(id, 'assetId');
    return _mutation.mutate<AssetRecord, AssetRecord>(
      targetType: 'asset',
      targetId: id,
      checkRevisions: () =>
          requireCatalogRevision(findAsset(id), input.expectedRevision),
      write: (context, observed) {
        final current = observed!;
        final record = AssetRecord(
          id: id,
          projectId: current.projectId,
          name: input.name ?? current.name,
          notes: input.notes ?? current.notes,
          stage: current.stage,
          revision: current.revision + 1,
          createdAt: current.createdAt,
          updatedAt: context.at,
        );
        _db.execute(
          '''
          UPDATE assets SET name = ?, notes = ?, revision = ?, updated_at = ? WHERE id = ?
        ''',
          [record.name, record.notes, record.revision, context.at, id],
        );
        _recordAssetRevision(record, context.eventId);
        return MutationChange(
          before: current.toJson(),
          after: record.toJson(),
          result: record,
        );
      },
    );
  }

  QueryPage<AssetRecord> listAssets(String? projectId, PageInput input) {
    if (projectId != null) validateCatalogId(projectId, 'projectId');
    return catalogPage(
      _library,
      nameCursor(
        projectId == null ? 'assets/all' : 'assets/project/$projectId',
        input,
      ),
      (after, count) {
        if (projectId != null) CatalogTable.project.requireId(_db, projectId);
        return _db.select(
          '''
          SELECT * FROM assets
          ${projectId == null ? '' : 'WHERE project_id = ?'}
          ${after == null ? '' : '${projectId == null ? 'WHERE' : 'AND'} (name, id) > (?, ?)'}
          ORDER BY name, id LIMIT ?
        ''',
          [
            ?projectId,
            if (after != null) ...[after.name, after.id],
            count,
          ],
        );
      },
      _assetFromRow,
      (record) => (name: record.name, id: record.id),
    );
  }

  QueryPage<CatalogHistoryEntry<AssetRecord>> assetHistory(
    String id,
    PageInput input,
  ) => catalogHistory(
    _library,
    CatalogTable.asset,
    id,
    input,
    'current.project_id, current.created_at',
    _assetFromRow,
  );

  SlotRecord createSlot(String assetId, CreateCatalogInput input) {
    validateCatalogId(assetId, 'assetId');
    final id = const Uuid().v4();
    final key = normalizeName(input.name);
    return _mutation.mutate<SlotRecord, Never>(
      targetType: 'slot',
      targetId: id,
      write: (context, _) {
        CatalogTable.asset.requireId(_db, assetId);
        _requireFreeSlotName(assetId, key);
        final record = SlotRecord(
          id: id,
          assetId: assetId,
          name: input.name,
          normalizedName: key,
          notes: input.notes,
          selectedCandidateId: null,
          revision: 1,
          createdAt: context.at,
          updatedAt: context.at,
        );
        _db.execute(
          '''
          INSERT INTO slots (id, asset_id, name, normalized_name, notes, created_at, updated_at)
          VALUES (?, ?, ?, ?, ?, ?, ?)
        ''',
          [id, assetId, record.name, key, record.notes, context.at, context.at],
        );
        _recordSlotRevision(record, context.eventId);
        return MutationChange(after: record.toJson(), result: record);
      },
    );
  }

  SlotRecord getSlot(String id) {
    validateCatalogId(id, 'slotId');
    return protectStorage(() => findSlot(id) ?? CatalogTable.slot.notFound());
  }

  SlotRecord updateSlot(String id, UpdateCatalogInput input) {
    validateCatalogId(id, 'slotId');
    final newName = input.name;
    final newKey = newName == null ? null : normalizeName(newName);
    return _mutation.mutate<SlotRecord, SlotRecord>(
      targetType: 'slot',
      targetId: id,
      checkRevisions: () =>
          requireCatalogRevision(findSlot(id), input.expectedRevision),
      write: (context, observed) {
        final current = observed!;
        if (newKey != null && newKey != current.normalizedName) {
          _requireFreeSlotName(current.assetId, newKey);
        }
        final record = SlotRecord(
          id: id,
          assetId: current.assetId,
          name: newName ?? current.name,
          normalizedName: newKey ?? current.normalizedName,
          notes: input.notes ?? current.notes,
          selectedCandidateId: current.selectedCandidateId,
          revision: current.revision + 1,
          createdAt: current.createdAt,
          updatedAt: context.at,
        );
        _db.execute(
          '''
          UPDATE slots SET name = ?, normalized_name = ?, notes = ?, revision = ?, updated_at = ?
          WHERE id = ?
        ''',
          [
            record.name,
            record.normalizedName,
            record.notes,
            record.revision,
            context.at,
            id,
          ],
        );
        _recordSlotRevision(record, context.eventId);
        return MutationChange(
          before: current.toJson(),
          after: record.toJson(),
          result: record,
        );
      },
    );
  }

  QueryPage<SlotRecord> listSlots(String assetId, PageInput input) {
    validateCatalogId(assetId, 'assetId');
    return catalogPage(
      _library,
      nameCursor('slots/asset/$assetId', input),
      (after, count) {
        CatalogTable.asset.requireId(_db, assetId);
        return _db.select(
          '''
          SELECT * FROM slots WHERE asset_id = ?
          ${after == null ? '' : 'AND (name, id) > (?, ?)'}
          ORDER BY name, id LIMIT ?
        ''',
          [
            assetId,
            if (after != null) ...[after.name, after.id],
            count,
          ],
        );
      },
      _slotFromRow,
      (record) => (name: record.name, id: record.id),
    );
  }

  QueryPage<CatalogHistoryEntry<SlotRecord>> slotHistory(
    String id,
    PageInput input,
  ) => catalogHistory(
    _library,
    CatalogTable.slot,
    id,
    input,
    'current.asset_id, current.created_at',
    _slotFromRow,
  );

  AssetRecord? findAsset(String id) {
    final rows = _db.select('SELECT * FROM assets WHERE id = ?', [id]);
    return rows.isEmpty ? null : _assetFromRow(rows.single);
  }

  SlotRecord? findSlot(String id) {
    final rows = _db.select('SELECT * FROM slots WHERE id = ?', [id]);
    return rows.isEmpty ? null : _slotFromRow(rows.single);
  }

  void _requireFreeSlotName(String assetId, String normalizedName) {
    final rows = _db.select(
      'SELECT * FROM slots WHERE asset_id = ? AND normalized_name = ?',
      [assetId, normalizedName],
    );
    if (rows.isNotEmpty) {
      throw AssetWeaveError(
        AssetWeaveErrorCode.conflict,
        'This asset already has a slot with that name.',
        current: _slotFromRow(rows.single).toJson(),
      );
    }
  }

  AssetRecord reviseStage(
    AssetRecord current,
    String? stage,
    MutationContext context,
  ) {
    final record = _assetFromRow(
      _db
          .select(
            '''
      UPDATE assets SET stage = ?, revision = revision + 1, updated_at = ?
      WHERE id = ? RETURNING *
    ''',
            [stage, context.at, current.id],
          )
          .single,
    );
    _recordAssetRevision(record, context.eventId);
    return record;
  }

  SlotRecord reviseSelection(
    SlotRecord current,
    String? candidateId,
    MutationContext context,
  ) {
    final record = _slotFromRow(
      _db
          .select(
            '''
      UPDATE slots SET selected_candidate_id = ?, revision = revision + 1, updated_at = ?
      WHERE id = ? RETURNING *
    ''',
            [candidateId, context.at, current.id],
          )
          .single,
    );
    _recordSlotRevision(record, context.eventId);
    return record;
  }

  void _recordAssetRevision(AssetRecord record, int eventId) => _db.execute(
    '''
    INSERT INTO asset_revisions (asset_id, revision, name, notes, stage, audit_event_id)
    VALUES (?, ?, ?, ?, ?, ?)
  ''',
    [
      record.id,
      record.revision,
      record.name,
      record.notes,
      record.stage,
      eventId,
    ],
  );

  void _recordSlotRevision(SlotRecord record, int eventId) => _db.execute(
    '''
    INSERT INTO slot_revisions (slot_id, revision, name, normalized_name, notes,
                                selected_candidate_id, audit_event_id)
    VALUES (?, ?, ?, ?, ?, ?, ?)
  ''',
    [
      record.id,
      record.revision,
      record.name,
      record.normalizedName,
      record.notes,
      record.selectedCandidateId,
      eventId,
    ],
  );
}

AssetRecord _assetFromRow(Row row) => AssetRecord(
  id: row['id'] as String,
  projectId: row['project_id'] as String,
  name: row['name'] as String,
  notes: row['notes'] as String,
  stage: row['stage'] as String?,
  revision: row['revision'] as int,
  createdAt: row['created_at'] as String,
  updatedAt: row['updated_at'] as String,
);

SlotRecord _slotFromRow(Row row) => SlotRecord(
  id: row['id'] as String,
  assetId: row['asset_id'] as String,
  name: row['name'] as String,
  normalizedName: row['normalized_name'] as String,
  notes: row['notes'] as String,
  selectedCandidateId: row['selected_candidate_id'] as String?,
  revision: row['revision'] as int,
  createdAt: row['created_at'] as String,
  updatedAt: row['updated_at'] as String,
);
