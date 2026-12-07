import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

import 'errors.dart';
import 'game_project_paths.dart';
import 'library.dart';
import 'mutation/mutation.dart';
import 'pagination.dart';
import 'projects.dart';
import 'store/transaction.dart';
import 'windows_library_probe.dart';

final class GameProjectRecord implements JsonRecord {
  const GameProjectRecord._({
    required this.id,
    required this.projectId,
    required this.gameFolder,
    required this.engine,
    required this.name,
    required this.exportRoot,
    required this.onClear,
    required this.revision,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String projectId;
  final String gameFolder;
  final GameEngine engine;
  final String name;
  final String exportRoot;
  final String onClear;
  final int revision;
  final String createdAt;
  final String updatedAt;

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'projectId': projectId,
    'gameFolder': gameFolder,
    'engine': engine.name,
    'name': name,
    'exportRoot': exportRoot,
    'onClear': onClear,
    'revision': revision,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
  };
}

typedef GameProjectStatus = ({GameProjectRecord link, bool connected});

/// The registry owns links and target metadata, but never edits agent configs.
/// C5 (ADR-030): one link per project and canonical root, with no unlink or
/// transfer. Only an explicit, revision-checked relink frees a root claim.
final class GameProjectRegistry {
  GameProjectRegistry(this._library, this._projects, this._mutation)
    : paths = GameProjectPaths(_library.location.path);

  final Library _library;
  final ProjectCatalog _projects;
  final MutationEngine _mutation;
  final GameProjectPaths paths;
  Database get _db => _library.database;

  GameProjectRecord? find(String projectId) {
    final rows = _db.select(
      'SELECT * FROM game_projects WHERE project_id = ?',
      [projectId],
    );
    return rows.isEmpty ? null : _record(rows.single);
  }

  GameProjectStatus? status(String projectId) {
    _validateProjectId(projectId);
    final link = protectStorage(() => find(projectId));
    return link == null
        ? null
        : (link: link, connected: paths.connected(link.gameFolder));
  }

  GameProjectRecord save(
    String projectId, {
    required String gameFolder,
    required String? exportRoot,
    required int? expectedRevision,
  }) {
    _validateProjectId(projectId);
    if (expectedRevision != null && expectedRevision <= 0) {
      throw AssetWeaveError.invalidField(
        'expectedRevision',
        'Use a positive revision.',
      );
    }
    _projects.get(projectId);
    final previous = protectStorage(() => find(projectId));
    _checkRevision(previous, expectedRevision);
    final selection = paths.inspectLink(
      gameFolder,
      exportRoot ?? previous?.exportRoot ?? defaultGameExportRoot,
    );
    final folder = selection.folder;
    final id = previous?.id ?? const Uuid().v4();
    return _mutation.mutate<GameProjectRecord, GameProjectRecord?>(
      targetType: 'game-project',
      targetId: id,
      checkRevisions: () {
        final current = find(projectId);
        _checkRevision(current, expectedRevision);
        return current;
      },
      unchanged: (current) =>
          current != null &&
              sameWindowsDirectory(current.gameFolder, folder.path) &&
              current.engine == folder.engine &&
              current.name == folder.name &&
              current.exportRoot == selection.exportRoot
          ? current
          : null,
      write: (context, current) {
        if (current == null ||
            !sameWindowsDirectory(current.gameFolder, folder.path)) {
          _checkClaim(projectId, folder.path);
        }
        if (current == null) {
          _db.execute(
            '''
            INSERT INTO game_projects (id, project_id, root_path, engine, engine_name, export_root, created_at, updated_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?)
          ''',
            [
              id,
              projectId,
              folder.path,
              folder.engine.name,
              folder.name,
              selection.exportRoot,
              context.at,
              context.at,
            ],
          );
        } else {
          _db.execute(
            '''
            UPDATE game_projects SET root_path = ?, engine = ?, engine_name = ?, export_root = ?,
                revision = revision + 1, updated_at = ? WHERE id = ?
          ''',
            [
              folder.path,
              folder.engine.name,
              folder.name,
              selection.exportRoot,
              context.at,
              id,
            ],
          );
        }
        final updated = find(projectId)!;
        return MutationChange(
          before: current?.toJson(),
          after: updated.toJson(),
          result: updated,
        );
      },
    );
  }

  void _checkClaim(String projectId, String canonical) {
    final statement = _db.prepare(
      'SELECT project_id, root_path FROM game_projects WHERE project_id <> ?',
    );
    try {
      final cursor = statement.selectCursor([projectId]);
      while (cursor.moveNext()) {
        final row = cursor.current;
        if (sameWindowsDirectory(row['root_path'] as String, canonical)) {
          throw AssetWeaveError(
            AssetWeaveErrorCode.conflict,
            'That folder is linked to another project.',
            current: {'projectId': row['project_id']},
          );
        }
      }
    } finally {
      statement.close();
    }
  }
}

GameProjectRecord _record(Row row) => GameProjectRecord._(
  id: row['id'] as String,
  projectId: row['project_id'] as String,
  gameFolder: row['root_path'] as String,
  engine: GameEngine.values.byName(row['engine'] as String),
  name: row['engine_name'] as String,
  exportRoot: row['export_root'] as String,
  onClear: row['on_clear'] as String,
  revision: row['revision'] as int,
  createdAt: row['created_at'] as String,
  updatedAt: row['updated_at'] as String,
);

void _validateProjectId(String projectId) {
  if (!isProjectId(projectId)) {
    throw AssetWeaveError.invalidField(
      'projectId',
      'Expected a canonical UUID v4.',
    );
  }
}

void _checkRevision(GameProjectRecord? current, int? expected) {
  if (current?.revision == expected) return;
  throw AssetWeaveError(
    AssetWeaveErrorCode.conflict,
    'This game link has changed. Reload the current link and explicitly retry your edit.',
    expectedRevision: expected,
    current: current?.toJson(),
  );
}
