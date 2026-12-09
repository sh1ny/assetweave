import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

import 'agent_config/agent_config.dart';
import 'agent_config/config_file.dart';
import 'catalog_store.dart';
import 'coordination_lock.dart';
import 'errors.dart';
import 'game_project_paths.dart';
import 'library.dart';
import 'mutation/mutation.dart';
import 'pagination.dart';
import 'projects.dart';
import 'store/transaction.dart';
import 'windows_library_probe.dart';

enum ExportClearPolicy {
  keep('keep'),
  removeUnmodified('remove-unmodified');

  const ExportClearPolicy(this.value);
  final String value;
}

final class GameProjectRecord implements JsonRecord {
  const GameProjectRecord._({
    required this.id,
    required this.projectId,
    required this.gameFolder,
    required this.engine,
    required this.name,
    required this.exportRoot,
    required this.onClear,
    required this.ownershipEpoch,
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

  /// Internal ownership key; absent from public link JSON.
  final int ownershipEpoch;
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

/// One saved target, attached to the game's current folder even after relink.
final class GameProjectAgentTarget implements JsonRecord {
  const GameProjectAgentTarget._({
    required this.gameProjectId,
    required this.projectId,
    required this.gameFolder,
    required this.client,
    required this.userConfigPath,
  });

  final String gameProjectId;
  final String projectId;
  final String gameFolder;
  final AgentClient client;
  final String? userConfigPath;

  AgentConfigRequest request({
    required String libraryPath,
    required String executablePath,
  }) => AgentConfigRequest(
    projectFolder: gameFolder,
    libraryPath: libraryPath,
    executablePath: executablePath,
    projectId: projectId,
    clients: {
      client: switch (userConfigPath) {
        final path? => AgentConfigScope.user(path),
        null => const AgentConfigScope.project(),
      },
    },
  );

  @override
  Map<String, Object?> toJson() => {
    'gameProjectId': gameProjectId,
    'projectId': projectId,
    'gameFolder': gameFolder,
    'client': client.name,
    'userConfigPath': userConfigPath,
  };
}

typedef _TargetKey = ({String id, String client});
typedef _TargetUpdate = ({
  GameProjectRecord link,
  Map<String, String?> targets,
  Map<String, String?> changed,
});

/// The registry owns links and target metadata, but never edits agent configs.
/// C5 (ADR-030): registry validation checks status and configuration only.
/// A successful check does not authorize a later filesystem write.
final class GameProjectRegistry {
  GameProjectRegistry(
    this._library,
    this._projects,
    this._mutation, {
    required this._retireClaims,
  }) : paths = GameProjectPaths(_library.location.path);

  final Library _library;
  final ProjectCatalog _projects;
  final MutationEngine _mutation;
  final void Function(String linkId, int epoch) _retireClaims;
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
    if (expectedRevision != null) _validatePositiveRevision(expectedRevision);
    _projects.get(projectId);
    final previous = protectStorage(() => find(projectId));
    _checkRevision(previous, expectedRevision);
    final selection = paths.inspectLink(
      gameFolder,
      exportRoot ?? previous?.exportRoot ?? defaultGameExportRoot,
    );
    final folder = selection.folder;
    final id = previous?.id ?? const Uuid().v4();
    final folderChanges =
        previous == null ||
        !sameWindowsDirectory(previous.gameFolder, folder.path);
    GameProjectRecord writeLink() =>
        _mutation.mutate<GameProjectRecord, GameProjectRecord?>(
          targetType: 'game-project',
          targetId: id,
          checkRevisions: () {
            final current = find(projectId);
            _checkRevision(current, expectedRevision);
            return current;
          },
          unchanged: (current) =>
              current != null &&
                  !folderChanges &&
                  current.engine == folder.engine &&
                  current.name == folder.name &&
                  current.exportRoot == selection.exportRoot
              ? current
              : null,
          write: (context, current) {
            if (folderChanges) {
              _checkClaim(projectId, folder.path);
            }
            if (current == null) {
              _db.execute(
                '''
            INSERT INTO game_projects (id, project_id, root_path, engine, engine_name, export_root, created_at, updated_at, ownership_epoch)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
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
                  context.eventId,
                ],
              );
            } else {
              if (folderChanges) {
                _retireClaims(current.id, current.ownershipEpoch);
              }
              _db.execute(
                '''
            UPDATE game_projects SET root_path = ?, engine = ?, engine_name = ?, export_root = ?,
                revision = revision + 1, updated_at = ?, ownership_epoch = ? WHERE id = ?
          ''',
                [
                  folder.path,
                  folder.engine.name,
                  folder.name,
                  selection.exportRoot,
                  context.at,
                  folderChanges ? context.eventId : current.ownershipEpoch,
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
    return folderChanges || previous.exportRoot != selection.exportRoot
        ? underCoordinationLock(
            _library.location.path,
            gameLinkLockName(id),
            FileLock.exclusive,
            writeLink,
          )
        : writeLink();
  }

  GameProjectRecord setClearPolicy(
    String projectId, {
    required ExportClearPolicy policy,
    required int expectedRevision,
  }) {
    _validateProjectId(projectId);
    _validatePositiveRevision(expectedRevision);
    final link = protectStorage(() => _requireLink(projectId));
    _checkRevision(link, expectedRevision);
    if (link.onClear == policy.value) return link;
    return underCoordinationLock(
      _library.location.path,
      gameLinkLockName(link.id),
      FileLock.exclusive,
      () => _mutation.mutate<GameProjectRecord, GameProjectRecord>(
        targetType: 'game-project',
        targetId: link.id,
        checkRevisions: () {
          final current = _requireLink(projectId);
          _checkRevision(current, expectedRevision);
          return current;
        },
        write: (context, observed) {
          final current = observed!;
          _db.execute(
            '''
            UPDATE game_projects SET on_clear = ?, revision = revision + 1,
                updated_at = ? WHERE id = ?
            ''',
            [policy.value, context.at, current.id],
          );
          final updated = _requireLink(projectId);
          return MutationChange(
            before: current.toJson(),
            after: updated.toJson(),
            result: updated,
          );
        },
      ),
    );
  }

  GameProjectRecord saveAgentTargets(
    String projectId, {
    required int expectedRevision,
    required Map<AgentClient, AgentConfigScope> scopes,
    required Map<AgentClient, AgentConfigResult> results,
  }) {
    _validateProjectId(projectId);
    _validatePositiveRevision(expectedRevision);
    final link = protectStorage(() => _requireLink(projectId));
    _checkRevision(link, expectedRevision);
    if (scopes.length != results.length ||
        !results.keys.every(scopes.containsKey)) {
      throw AssetWeaveError.invalidField(
        'results',
        'Provide the scopes and results from the same registration call.',
      );
    }
    final accepted = <String, String?>{};
    for (final MapEntry(key: client, value: result) in results.entries) {
      if (result.status == AgentConfigStatus.failed) continue;
      final path = userConfigPathOf(scopes[client]!);
      if (path != null && !absoluteConfigPath(path)) {
        throw AssetWeaveError.invalidField(
          'scopes.${client.name}',
          'Use the resolved absolute user config path.',
        );
      }
      accepted[client.name] = path == null ? null : p.windows.normalize(path);
    }
    return _mutation.mutate<GameProjectRecord, _TargetUpdate>(
      targetType: 'game-project',
      targetId: link.id,
      checkRevisions: () {
        final current = _requireLink(projectId);
        _checkRevision(current, expectedRevision);
        final targets = <String, String?>{
          for (final row in _db.select(
            '''
            SELECT client, user_config_path FROM game_project_agent_targets
            WHERE game_project_id = ? ORDER BY client
          ''',
            [current.id],
          ))
            row['client'] as String: row['user_config_path'] as String?,
        };
        final changed = <String, String?>{
          for (final MapEntry(key: client, value: path) in accepted.entries)
            if (!targets.containsKey(client) ||
                !_sameTarget(targets[client], path))
              client: path,
        };
        return (link: current, targets: targets, changed: changed);
      },
      unchanged: (observed) => observed!.changed.isEmpty ? observed.link : null,
      write: (context, observed) {
        final (:link, :targets, :changed) = observed!;
        for (final MapEntry(key: client, value: path) in changed.entries) {
          _db.execute(
            '''
            INSERT INTO game_project_agent_targets (game_project_id, client, user_config_path)
            VALUES (?, ?, ?)
            ON CONFLICT (game_project_id, client) DO UPDATE SET user_config_path = excluded.user_config_path
          ''',
            [link.id, client, path],
          );
        }
        _db.execute(
          '''
          UPDATE game_projects SET revision = revision + 1, updated_at = ? WHERE id = ?
        ''',
          [context.at, link.id],
        );
        final updated = _requireLink(projectId);
        return MutationChange(
          before: {...link.toJson(), 'agentTargets': targets},
          after: {
            ...updated.toJson(),
            'agentTargets': {...targets, ...changed},
          },
          result: updated,
        );
      },
    );
  }

  QueryPage<GameProjectAgentTarget> agentTargets(PageInput input) {
    final cursor = KeysetCursor<_TargetKey>(
      'game-project-agent-targets',
      input,
      decodeKey: (data) => switch (data) {
        [String id, String client]
            when isProjectId(id) &&
                AgentClient.values.any((value) => value.name == client) =>
          (id: id, client: client),
        _ => null,
      },
      encodeKey: (key) => [key.id, key.client],
    );
    return catalogPage(
      _library,
      cursor,
      (key, limit) => _db.select(
        '''
        SELECT t.game_project_id, t.client, t.user_config_path, g.project_id, g.root_path
        FROM game_project_agent_targets t JOIN game_projects g ON g.id = t.game_project_id
        ${key == null ? '' : 'WHERE (t.game_project_id, t.client) > (?, ?)'}
        ORDER BY t.game_project_id, t.client LIMIT ?
      ''',
        [
          if (key != null) ...[key.id, key.client],
          limit,
        ],
      ),
      (row) => GameProjectAgentTarget._(
        gameProjectId: row['game_project_id'] as String,
        projectId: row['project_id'] as String,
        gameFolder: row['root_path'] as String,
        client: AgentClient.values.byName(row['client'] as String),
        userConfigPath: row['user_config_path'] as String?,
      ),
      (target) => (id: target.gameProjectId, client: target.client.name),
    );
  }

  GameProjectRecord _requireLink(String projectId) =>
      find(projectId) ??
      (throw const AssetWeaveError(
        AssetWeaveErrorCode.notFound,
        'Game link was not found.',
      ));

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

bool _sameTarget(String? old, String? next) =>
    old == null || next == null ? old == next : sameLaunchPath(old, next);

void _validatePositiveRevision(int revision) {
  if (revision <= 0) {
    throw AssetWeaveError.invalidField(
      'expectedRevision',
      'Use a positive revision.',
    );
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
  ownershipEpoch: row['ownership_epoch'] as int,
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
