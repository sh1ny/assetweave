import 'package:sqlite3/sqlite3.dart';

import 'catalog_store.dart';
import 'errors.dart';
import 'library.dart';
import 'mutation/mutation.dart';
import 'pagination.dart';
import 'projects.dart' show isProjectId;
import 'store/transaction.dart';

final class GameSizeSettings implements JsonRecord {
  const GameSizeSettings._(
    this.gameLinkId,
    this.tileSize,
    this.referenceSlotId,
    this._savedLabel,
    this.revision,
  );

  static const defaultTileSize = 48;
  static const minTileSize = 8;
  static const maxTileSize = 256;

  final String gameLinkId;
  final int tileSize;
  final String? referenceSlotId;

  /// Used to name the pin only when the slot no longer resolves.
  final String? _savedLabel;
  final int revision;

  @override
  Map<String, Object?> toJson() => {
    'gameLinkId': gameLinkId,
    'tileSize': tileSize,
    'referenceSlotId': referenceSlotId,
    'revision': revision,
  };
}

final class SlotFootprint implements JsonRecord {
  const SlotFootprint._(this.slotId, this.width, this.height, this.revision);

  static const maxDimension = 64;

  final String slotId;
  final int width;
  final int height;
  final int revision;

  @override
  Map<String, Object?> toJson() => {
    'slotId': slotId,
    'width': width,
    'height': height,
    'revision': revision,
  };
}

final class GameReferenceSlot implements JsonRecord {
  const GameReferenceSlot._({
    required this.assetId,
    required this.assetName,
    required this.slotName,
    required this.footprint,
    required this.artworkId,
    required this.selectionName,
  });

  final String assetId;
  final String assetName;
  final String slotName;
  final SlotFootprint footprint;
  final String? artworkId;
  final String? selectionName;

  String get slotId => footprint.slotId;
  String get label => '$assetName › $slotName';

  @override
  Map<String, Object?> toJson() => {
    'assetId': assetId,
    'assetName': assetName,
    'slotName': slotName,
    'footprint': footprint.toJson(),
    'artworkId': ?artworkId,
    'selectionName': ?selectionName,
  };
}

final class GameSizeSnapshot {
  const GameSizeSnapshot._(
    this.gameName,
    this.settings,
    this.footprint,
    this.reference,
  );

  final String gameName;
  final GameSizeSettings settings;
  final SlotFootprint footprint;
  final GameReferenceSlot? reference;

  String? get unavailableReferenceLabel =>
      reference == null ? settings._savedLabel : null;
}

typedef _ReferenceKey = (
  String assetName,
  String assetId,
  String slotName,
  String slotId,
);

/// Preview settings never revise a game link or its ownership epoch, change
/// decisions, or take an export lease. The game folder is not read or written.
final class GameSizeCatalog {
  GameSizeCatalog(this._library, this._mutation) {
    _db.createFunction(
      functionName: 'game_size_lower',
      argumentCount: const AllowedArgumentCount(1),
      deterministic: true,
      function: (args) => (args[0] as String).toLowerCase(),
    );
  }

  final Library _library;
  final MutationEngine _mutation;
  Database get _db => _library.database;

  GameSizeSnapshot? read(String projectId, String slotId) {
    validateCatalogId(projectId, 'projectId');
    validateCatalogId(slotId, 'slotId');
    return protectStorage(
      () => inTransaction(_db, 'BEGIN', () {
        final row = _db
            .select(
              '''
        SELECT s.id AS slot_id, f.width, f.height, f.revision AS footprint_revision,
          g.id AS link_id, g.engine_name, z.tile_size, z.reference_slot_id,
          z.reference_label, z.revision AS settings_revision
        FROM slots s JOIN assets a ON a.id = s.asset_id
        LEFT JOIN slot_footprints f ON f.slot_id = s.id
        LEFT JOIN game_projects g ON g.project_id = a.project_id
        LEFT JOIN game_size_settings z ON z.game_project_id = g.id
        WHERE s.id = ? AND a.project_id = ?
      ''',
              [slotId, projectId],
            )
            .firstOrNull;
        if (row == null) CatalogTable.slot.notFound();
        final link = row['link_id'] as String?;
        if (link == null) return null;
        final settings = _settings(link, row);
        final pin = settings.referenceSlotId;
        return GameSizeSnapshot._(
          row['engine_name'] as String,
          settings,
          _footprint(row),
          pin == null ? null : _reference(projectId, pin),
        );
      }),
    );
  }

  GameSizeSettings save(
    String gameLinkId, {
    required int expectedRevision,
    required int tileSize,
    required String? referenceSlotId,
  }) {
    validateCatalogId(gameLinkId, 'gameLinkId');
    _validateRevision(expectedRevision);
    if (referenceSlotId != null) {
      validateCatalogId(referenceSlotId, 'referenceSlotId');
    }
    if (tileSize < GameSizeSettings.minTileSize ||
        tileSize > GameSizeSettings.maxTileSize) {
      throw AssetWeaveError.invalidField(
        'tileSize',
        'Use a tile size from 8 to 256 px.',
      );
    }
    return _mutation.mutate<GameSizeSettings, (GameSizeSettings, String?)>(
      targetType: 'game-size-settings',
      targetId: gameLinkId,
      checkRevisions: () {
        final row =
            _db
                .select(
                  '''
          SELECT g.project_id, z.tile_size, z.reference_slot_id, z.reference_label,
            z.revision AS settings_revision
          FROM game_projects g
          LEFT JOIN game_size_settings z ON z.game_project_id = g.id
          WHERE g.id = ?
        ''',
                  [gameLinkId],
                )
                .firstOrNull ??
            _missingLink();
        final current = _settings(gameLinkId, row);
        _checkRevision(
          current,
          current.revision,
          expectedRevision,
          'The game-size settings changed. Reload them before saving again.',
        );
        final pin = referenceSlotId == null
            ? null
            : _reference(row['project_id'] as String, referenceSlotId) ??
                  CatalogTable.slot.notFound();
        return (current, pin?.label);
      },
      unchanged: (observed) {
        final (current, _) = observed!;
        return current.tileSize == tileSize &&
                current.referenceSlotId == referenceSlotId
            ? current
            : null;
      },
      write: (_, observed) {
        final (current, label) = observed!;
        final saved = GameSizeSettings._(
          gameLinkId,
          tileSize,
          referenceSlotId,
          label,
          current.revision + 1,
        );
        _db.execute(
          '''
          INSERT INTO game_size_settings
            (game_project_id, tile_size, reference_slot_id, reference_label, revision)
          VALUES (?, ?, ?, ?, ?)
          ON CONFLICT (game_project_id) DO UPDATE SET
            tile_size = excluded.tile_size, reference_slot_id = excluded.reference_slot_id,
            reference_label = excluded.reference_label, revision = excluded.revision
        ''',
          [gameLinkId, tileSize, referenceSlotId, label, saved.revision],
        );
        return MutationChange(
          before: current.toJson(),
          after: saved.toJson(),
          result: saved,
        );
      },
    );
  }

  SlotFootprint saveFootprint(
    String slotId, {
    required int expectedRevision,
    required int width,
    required int height,
  }) {
    validateCatalogId(slotId, 'slotId');
    _validateRevision(expectedRevision);
    void validateDimension(int value, String field) {
      if (value < 1 || value > SlotFootprint.maxDimension) {
        throw AssetWeaveError.invalidField(
          field,
          'Use 1 to 64 tiles for each dimension.',
        );
      }
    }

    validateDimension(width, 'width');
    validateDimension(height, 'height');
    return _mutation.mutate<SlotFootprint, SlotFootprint>(
      targetType: 'slot-footprint',
      targetId: slotId,
      checkRevisions: () {
        final row =
            _db
                .select(
                  '''
          SELECT s.id AS slot_id, f.width, f.height, f.revision AS footprint_revision
          FROM slots s LEFT JOIN slot_footprints f ON f.slot_id = s.id
          WHERE s.id = ?
        ''',
                  [slotId],
                )
                .firstOrNull ??
            CatalogTable.slot.notFound();
        final current = _footprint(row);
        _checkRevision(
          current,
          current.revision,
          expectedRevision,
          'The slot footprint changed. Reload it before saving again.',
        );
        return current;
      },
      unchanged: (current) =>
          current!.width == width && current.height == height ? current : null,
      write: (_, current) {
        final saved = SlotFootprint._(
          slotId,
          width,
          height,
          current!.revision + 1,
        );
        _db.execute(
          '''
          INSERT INTO slot_footprints (slot_id, width, height, revision) VALUES (?, ?, ?, ?)
          ON CONFLICT (slot_id) DO UPDATE SET
            width = excluded.width, height = excluded.height, revision = excluded.revision
        ''',
          [slotId, width, height, saved.revision],
        );
        return MutationChange(
          before: current.toJson(),
          after: saved.toJson(),
          result: saved,
        );
      },
    );
  }

  QueryPage<GameReferenceSlot> listReferences(
    String gameLinkId,
    String search,
    PageInput input,
  ) {
    validateCatalogId(gameLinkId, 'gameLinkId');
    final term = search.trim().toLowerCase();
    final filter = term.isNotEmpty;
    final cursor = KeysetCursor<_ReferenceKey>(
      'game-reference-slots/$gameLinkId/$term',
      input,
      decodeKey: (data) => switch (data) {
        [String asset, String assetId, String slot, String slotId]
            when isProjectId(assetId) && isProjectId(slotId) =>
          (asset, assetId, slot, slotId),
        _ => null,
      },
      encodeKey: (key) => [key.$1, key.$2, key.$3, key.$4],
    );
    return catalogPage(
      _library,
      cursor,
      (after, limit) {
        final game =
            _db.select('SELECT project_id FROM game_projects WHERE id = ?', [
              gameLinkId,
            ]).firstOrNull ??
            _missingLink();
        return _db.select(
          '''
          $_referenceQuery
          WHERE a.project_id = ?
          ${filter ? 'AND (instr(game_size_lower(a.name), ?) > 0 OR instr(game_size_lower(s.name), ?) > 0)' : ''}
          ${after == null ? '' : 'AND (a.name, a.id, s.name, s.id) > (?, ?, ?, ?)'}
          ORDER BY a.name, a.id, s.name, s.id LIMIT ?
        ''',
          [
            game['project_id'],
            if (filter) ...[term, term],
            if (after != null) ...[after.$1, after.$2, after.$3, after.$4],
            limit,
          ],
        );
      },
      _referenceFromRow,
      (slot) => (slot.assetName, slot.assetId, slot.slotName, slot.slotId),
    );
  }

  GameReferenceSlot? _reference(String projectId, String slotId) {
    final row = _db.select(
      '$_referenceQuery WHERE a.project_id = ? AND s.id = ?',
      [projectId, slotId],
    ).firstOrNull;
    return row == null ? null : _referenceFromRow(row);
  }
}

const _referenceQuery = '''
  SELECT a.id AS asset_id, a.name AS asset_name, s.id AS slot_id, s.name AS slot_name,
    f.width, f.height, f.revision AS footprint_revision, c.artifact_id AS artwork_id,
    m.source_name AS selection_name
  FROM assets a JOIN slots s ON s.asset_id = a.id
  LEFT JOIN slot_footprints f ON f.slot_id = s.id
  LEFT JOIN candidates c ON c.id = s.selected_candidate_id
  LEFT JOIN content_members m ON m.artifact_id = c.artifact_id AND m.ordinal = 0
''';

GameReferenceSlot _referenceFromRow(Row row) => GameReferenceSlot._(
  assetId: row['asset_id'] as String,
  assetName: row['asset_name'] as String,
  slotName: row['slot_name'] as String,
  footprint: _footprint(row),
  artworkId: row['artwork_id'] as String?,
  selectionName: row['selection_name'] as String?,
);

SlotFootprint _footprint(Row row) => SlotFootprint._(
  row['slot_id'] as String,
  row['width'] as int? ?? 1,
  row['height'] as int? ?? 1,
  row['footprint_revision'] as int? ?? 0,
);

GameSizeSettings _settings(String gameLinkId, Row row) => GameSizeSettings._(
  gameLinkId,
  row['tile_size'] as int? ?? GameSizeSettings.defaultTileSize,
  row['reference_slot_id'] as String?,
  row['reference_label'] as String?,
  row['settings_revision'] as int? ?? 0,
);

Never _missingLink() => throw const AssetWeaveError(
  AssetWeaveErrorCode.notFound,
  'Game link was not found.',
);

void _validateRevision(int revision) {
  if (revision < 0) {
    throw AssetWeaveError.invalidField(
      'expectedRevision',
      'Use a nonnegative revision.',
    );
  }
}

void _checkRevision(
  JsonRecord current,
  int revision,
  int expected,
  String message,
) {
  if (revision != expected) {
    throw AssetWeaveError(
      AssetWeaveErrorCode.conflict,
      message,
      expectedRevision: expected,
      current: current.toJson(),
    );
  }
}
