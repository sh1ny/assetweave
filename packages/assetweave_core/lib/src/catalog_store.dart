import 'package:sqlite3/sqlite3.dart';

import 'catalog_records.dart';
import 'errors.dart';
import 'library.dart';
import 'mutation/mutation.dart';
import 'pagination.dart';
import 'projects.dart' show isProjectId;
import 'store/transaction.dart';

const catalogIdMessage = 'Expected a canonical UUID v4.';

void validateCatalogId(String id, String field) {
  if (!isProjectId(id)) {
    throw AssetWeaveError.invalidField(field, catalogIdMessage);
  }
}

enum CatalogTable {
  project('projects', 'Project'),
  asset('assets', 'Asset'),
  slot('slots', 'Slot'),
  candidate('candidates', 'Candidate'),
  artifact('artifacts', 'Artifact');

  const CatalogTable(this.table, this.label);

  final String table;
  final String label;

  Never notFound() => throw AssetWeaveError(
    AssetWeaveErrorCode.notFound,
    '$label was not found.',
  );

  void requireId(Database db, String id) {
    if (db.select('SELECT 1 FROM $table WHERE id = ?', [id]).isEmpty) {
      notFound();
    }
  }
}

T requireCatalogRevision<T extends CatalogSnapshot>(T? current, int expected) {
  if (current != null && current.revision == expected) return current;
  throw AssetWeaveError(
    AssetWeaveErrorCode.conflict,
    'This record has changed. Reload the current record and explicitly retry your edit.',
    expectedRevision: expected,
    current: current?.toJson(),
  );
}

typedef NameKey = ({String name, String id});

KeysetCursor<NameKey> nameCursor(String identity, PageInput input) =>
    KeysetCursor(
      identity,
      input,
      decodeKey: (data) => switch (data) {
        [String name, String id]
            when isCatalogNameKey(name) && isProjectId(id) =>
          (name: name, id: id),
        _ => null,
      },
      encodeKey: (key) => [key.name, key.id],
    );

QueryPage<T> catalogPage<T extends JsonRecord, K extends Object>(
  Library library,
  KeysetCursor<K> cursor,
  ResultSet Function(K? after, int fetchCount) select,
  T Function(Row) read,
  K Function(T) keyOf,
) {
  final after = cursor.decode();
  return protectStorage(
    () => inTransaction(library.database, 'BEGIN', () {
      final rows = select(after, cursor.fetchCount);
      return cursor.page(rows, library.watermark, read, keyOf);
    }),
  );
}

QueryPage<CatalogHistoryEntry<T>> catalogHistory<T extends CatalogSnapshot>(
  Library library,
  CatalogTable kind,
  String id,
  PageInput input,
  String identityColumns,
  T Function(Row) read,
) {
  validateCatalogId(id, '${kind.name}Id');
  final cursor = KeysetCursor<int>(
    '${kind.table}/$id/history',
    input,
    decodeKey: (data) => switch (data) {
      [int revision] when revision > 0 => revision,
      _ => null,
    },
    encodeKey: (revision) => [revision],
  );
  final db = library.database;
  final owner = '${kind.name}_id';
  return catalogPage(
    library,
    cursor,
    (after, count) {
      kind.requireId(db, id);
      return db.select(
        '''
        SELECT r.*, r.$owner AS id, $identityColumns,
               a.actor, a.recorded_at AS updated_at, a.rationale,
               u.id AS authority_id, u.channel AS authority_channel, u.instruction,
               u.recorded_by AS authority_actor, u.recorded_at AS authority_at
        FROM ${kind.name}_revisions r
        JOIN ${kind.table} current ON current.id = r.$owner
        JOIN audit_events a ON a.id = r.audit_event_id
        LEFT JOIN authorities u ON u.id = a.authority_id
        WHERE r.$owner = ? AND r.revision > ?
        ORDER BY r.revision LIMIT ?
      ''',
        [id, after ?? 0, count],
      );
    },
    (row) {
      final snapshot = read(row);
      final authorityId = row['authority_id'] as String?;
      return CatalogHistoryEntry(
        snapshot: snapshot,
        revision: snapshot.revision,
        actor: Channel.values.byName(row['actor'] as String),
        at: row['updated_at'] as String,
        authority: authorityId == null
            ? null
            : CatalogHistoryAuthority(
                id: authorityId,
                channel: row['authority_channel'] as String,
                instruction: row['instruction'] as String,
                recordedBy: Channel.values.byName(
                  row['authority_actor'] as String,
                ),
                recordedAt: row['authority_at'] as String,
              ),
        rationale: row['rationale'] as String?,
      );
    },
    (entry) => entry.revision,
  );
}
