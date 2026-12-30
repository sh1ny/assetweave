import 'dart:collection';

import 'package:sqlite3/sqlite3.dart';

import 'candidates.dart';
import 'catalog_store.dart';
import 'errors.dart';
import 'library.dart';
import 'media/glb.dart';
import 'store/transaction.dart';

typedef SlotSelectionPreview = ({String slotId, String? artworkId, bool model});
typedef ProjectAssetOverview = ({
  int slotCount,
  int selectedCount,
  String? firstSelectedArtworkId,
  String? newestUnselectedArtworkId,
  bool model,
  List<SlotSelectionPreview> previews,
});
typedef ProjectOverview = ({
  int assetCount,
  Map<String, ProjectAssetOverview> assets,
});
typedef OverviewSelection = ({
  String candidateId,
  String artworkId,
  String name,
  bool model,
});
typedef OverviewSlot = ({
  SlotCandidateCounts counts,
  OverviewSelection? selected,
  OverviewSelection? newestUnselected,
});
typedef AssetOverview = ({int slotCount, Map<String, OverviewSlot> slots});

/// Picks the candidate that stands in for a missing selection: the first of
/// the slot grid's order that is neither hidden nor rejected.
const _newestEligible = '''
  c.hidden = 0 AND c.review_state <> 'rejected'
  ORDER BY c.placed_at DESC, c.id DESC LIMIT 1
''';

/// Reads metadata for the caller's catalog window without opening media.
///
/// An unselected candidate has its own field, filled only where nothing is
/// selected. A selection field never holds one.
final class CatalogOverview {
  const CatalogOverview(this._library, this._candidates);

  final Library _library;
  final CandidateCatalog _candidates;
  Database get _db => _library.database;

  ProjectOverview project(
    String projectId,
    List<String> assetIds,
    int previewLimit,
  ) {
    validateCatalogId(projectId, 'projectId');
    final ids = _windowIds(assetIds, 'assetIds');
    if (previewLimit < 0 || previewLimit > 24) {
      throw AssetWeaveError.invalidField(
        'previewLimit',
        'Use 0 to 24 slot previews.',
      );
    }
    return protectStorage(
      () => inTransaction(_db, 'BEGIN', () {
        CatalogTable.project.requireId(_db, projectId);
        final count =
            _db.select(
                  'SELECT count(*) AS total FROM assets WHERE project_id = ?',
                  [projectId],
                ).single['total']
                as int;
        if (ids.isEmpty) return (assetCount: count, assets: const {});
        final rows = _db.select(
          '''
        SELECT cards.*, ${modelSourceSql('coalesce(cards.first_artwork,cards.newest_unselected)')} AS model_source FROM (
        SELECT a.id, count(s.id) AS slots, count(s.selected_candidate_id) AS selected,
          (SELECT c.artifact_id
           FROM slots first_slot JOIN candidates c ON c.id = first_slot.selected_candidate_id
           WHERE first_slot.asset_id = a.id
           ORDER BY first_slot.name, first_slot.id LIMIT 1) AS first_artwork,
          CASE WHEN count(s.selected_candidate_id) = 0 THEN
            (SELECT c.artifact_id
             FROM slots any_slot JOIN candidates c ON c.slot_id = any_slot.id
             WHERE any_slot.asset_id = a.id AND $_newestEligible)
          END AS newest_unselected
        FROM assets a LEFT JOIN slots s ON s.asset_id = a.id
        WHERE a.project_id = ? AND a.id IN (${_parameters(ids)})
        GROUP BY a.id
        ) cards
      ''',
          [projectId, ...ids],
        );
        if (rows.length != ids.length) CatalogTable.asset.notFound();
        final preview = previewLimit == 0
            ? null
            : _db.prepare('''
        SELECT s.id, c.artifact_id, ${modelSourceSql('c.artifact_id')} AS model_source FROM slots s
        LEFT JOIN candidates c ON c.id = s.selected_candidate_id
        WHERE s.asset_id = ? ORDER BY s.name, s.id LIMIT ?
      ''');
        final assets = <String, ProjectAssetOverview>{};
        try {
          for (final row in rows) {
            final id = row['id'] as String;
            assets[id] = (
              slotCount: row['slots'] as int,
              selectedCount: row['selected'] as int,
              firstSelectedArtworkId: row['first_artwork'] as String?,
              newestUnselectedArtworkId: row['newest_unselected'] as String?,
              model: modelHint(row['model_source']) != null,
              previews: preview == null
                  ? const []
                  : List.unmodifiable([
                      for (final slot in preview.select([id, previewLimit]))
                        (
                          slotId: slot['id'] as String,
                          artworkId: slot['artifact_id'] as String?,
                          model: modelHint(slot['model_source']) != null,
                        ),
                    ]),
            );
          }
        } finally {
          preview?.close();
        }
        return (assetCount: count, assets: UnmodifiableMapView(assets));
      }),
    );
  }

  AssetOverview asset(String assetId, List<String> slotIds) {
    validateCatalogId(assetId, 'assetId');
    final ids = _windowIds(slotIds, 'slotIds');
    return protectStorage(
      () => inTransaction(_db, 'BEGIN', () {
        CatalogTable.asset.requireId(_db, assetId);
        final count =
            _db.select(
                  'SELECT count(*) AS total FROM slots WHERE asset_id = ?',
                  [assetId],
                ).single['total']
                as int;
        if (ids.isEmpty) return (slotCount: count, slots: const {});
        final rows = _db.select(
          '''
        SELECT s.id, s.selected_candidate_id, shown.id AS candidate_id,
          shown.artifact_id, a.name, ${modelSourceSql('shown.artifact_id')} AS model_source
        FROM slots s LEFT JOIN candidates shown ON shown.id = coalesce(
          s.selected_candidate_id,
          (SELECT c.id FROM candidates c
           WHERE c.slot_id = s.id AND $_newestEligible))
        LEFT JOIN artifacts a ON a.id = shown.artifact_id
        WHERE s.asset_id = ? AND s.id IN (${_parameters(ids)})
      ''',
          [assetId, ...ids],
        );
        if (rows.length != ids.length) CatalogTable.slot.notFound();
        final counts = _candidates.batchCounts(ids);
        return (
          slotCount: count,
          slots: UnmodifiableMapView({
            for (final row in rows)
              row['id'] as String: _slot(row, counts[row['id']]!),
          }),
        );
      }),
    );
  }
}

OverviewSlot _slot(Row row, SlotCandidateCounts counts) {
  final shown = switch (row['candidate_id']) {
    final String candidate => (
      candidateId: candidate,
      artworkId: row['artifact_id'] as String,
      name: row['name'] as String,
      model: modelHint(row['model_source']) != null,
    ),
    _ => null,
  };
  final hasSelection = row['selected_candidate_id'] != null;
  return (
    counts: counts,
    selected: hasSelection ? shown : null,
    newestUnselected: hasSelection ? null : shown,
  );
}

List<String> _windowIds(List<String> ids, String field) {
  if (ids.length > 50) {
    throw AssetWeaveError.invalidField(field, 'Use at most 50 IDs.');
  }
  for (var index = 0; index < ids.length; index++) {
    validateCatalogId(ids[index], '$field.$index');
  }
  return ids.toSet().toList(growable: false);
}

String _parameters(List<String> ids) => List.filled(ids.length, '?').join(', ');
