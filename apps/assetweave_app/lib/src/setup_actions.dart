import 'dart:async';
import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:path/path.dart' as p;

const missingMcpExecutable =
    'The bundled AssetWeave MCP executable is missing or unreadable.';

typedef RunSetupAction = Future<T> Function<T>(SetupAction<T> action);

enum _Operation {
  project,
  projects,
  create,
  gameFolder,
  savedGameFolder,
  exportRoot,
  link,
  saveLink,
  targets,
  projectClients,
  register,
  saveTargets,
  writeNotes,
  inspectTarget,
  repairTargets,
}

/// The core host executes these data-only requests on its owning isolate.
final class SetupAction<T> {
  const SetupAction._(this._operation, [this._input]);

  final _Operation _operation;
  final Object? _input;

  static SetupAction<ProjectRecord> project(String id) =>
      SetupAction._(_Operation.project, id);
  static SetupAction<QueryPage<ProjectRecord>> projects(String? cursor) =>
      SetupAction._(_Operation.projects, cursor);
  static SetupAction<ProjectRecord> create(
    String id,
    CreateProjectInput input,
  ) => SetupAction._(_Operation.create, (id, input));
  static SetupAction<GameFolderPreview> gameFolder(
    String path, {
    bool saved = false,
  }) => SetupAction._(_Operation.gameFolder, (path, saved));
  static SetupAction<String> savedGameFolder(String path) =>
      SetupAction._(_Operation.savedGameFolder, path);
  static SetupAction<GameExportRootPreview> exportRoot(
    String game,
    String root,
  ) => SetupAction._(_Operation.exportRoot, (game, root));
  static SetupAction<GameProjectStatus?> link(String projectId) =>
      SetupAction._(_Operation.link, projectId);
  static SetupAction<GameProjectRecord> saveLink(
    String id,
    String game,
    String root,
    int? revision,
  ) => SetupAction._(_Operation.saveLink, (id, game, root, revision));
  static SetupAction<QueryPage<GameProjectAgentTarget>> targets(
    String? cursor,
  ) => SetupAction._(_Operation.targets, cursor);
  static SetupAction<Set<AgentClient>> projectClients(String id) =>
      SetupAction._(_Operation.projectClients, id);
  static SetupAction<Map<AgentClient, AgentConfigResult>> register(
    GameProjectRecord link,
    List<AgentClient> clients,
    bool ignore,
    String executable,
  ) => SetupAction._(_Operation.register, (link, clients, ignore, executable));
  static SetupAction<GameProjectRecord> saveTargets(
    GameProjectRecord link,
    Map<AgentClient, AgentConfigResult> results,
  ) => SetupAction._(_Operation.saveTargets, (link, results));
  static SetupAction<Map<AgentNoteFile, AgentConfigResult>> writeNotes(
    GameProjectRecord link,
    List<AgentNoteFile> notes,
    String executable,
  ) => SetupAction._(_Operation.writeNotes, (link, notes, executable));
  static SetupAction<AgentRegistrationResult?> inspectTarget(
    GameProjectAgentTarget target,
    String executable,
  ) => SetupAction._(_Operation.inspectTarget, (target, executable));
  static SetupAction<List<AgentConfigResult>> repairTargets(
    List<GameProjectAgentTarget> targets,
    String executable,
  ) => SetupAction._(_Operation.repairTargets, (targets, executable));

  Future<T> invoke(AssetWeave core) async {
    final FutureOr<Object?> value = switch ((_operation, _input)) {
      (_Operation.project, final String id) => core.getProject(id),
      (_Operation.projects, final String? cursor) => core.listProjects(
        PageInput(limit: 50, cursor: cursor),
      ),
      (_Operation.create, (final String id, final CreateProjectInput input)) =>
        core.createSetupProject(id, input),
      (_Operation.gameFolder, (final String path, final bool saved)) =>
        core.inspectGameFolder(saved ? core.checkSavedGameFolder(path) : path),
      (_Operation.savedGameFolder, final String path) =>
        core.checkSavedGameFolder(path),
      (_Operation.exportRoot, (final String path, final String root)) =>
        core.inspectGameExportRoot(core.checkSavedGameFolder(path), root),
      (_Operation.link, final String id) => core.getGameProject(id),
      (
        _Operation.saveLink,
        (
          final String id,
          final String game,
          final String root,
          final int? revision,
        ),
      ) =>
        core.saveGameProject(
          id,
          gameFolder: game,
          exportRoot: root,
          expectedRevision: revision,
        ),
      (_Operation.targets, final String? cursor) =>
        core.listGameProjectAgentTargets(PageInput(limit: 50, cursor: cursor)),
      (_Operation.projectClients, final String id) => _projectClients(core, id),
      (
        _Operation.register,
        (
          final GameProjectRecord link,
          final List<AgentClient> clients,
          final bool ignore,
          final String executable,
        ),
      ) =>
        _register(core, link, clients, ignore, executable),
      (
        _Operation.saveTargets,
        (
          final GameProjectRecord link,
          final Map<AgentClient, AgentConfigResult> results,
        ),
      ) =>
        core.saveGameProjectAgentTargets(
          link.projectId,
          expectedRevision: link.revision,
          scopes: _scopes(results.keys),
          results: results,
        ),
      (
        _Operation.writeNotes,
        (
          final GameProjectRecord link,
          final List<AgentNoteFile> notes,
          final String executable,
        ),
      ) =>
        _writeNotes(core, link, notes, executable),
      (
        _Operation.inspectTarget,
        (final GameProjectAgentTarget target, final String executable),
      ) =>
        _inspectTarget(core, target, executable),
      (
        _Operation.repairTargets,
        (final List<GameProjectAgentTarget> targets, final String executable),
      ) =>
        _repairTargets(core, targets, executable),
      _ => throw StateError('Invalid setup request.'),
    };
    return (await value) as T;
  }
}

String bundledMcpExecutable() => p.join(
  p.dirname(Platform.resolvedExecutable),
  'mcp',
  'bin',
  'assetweave-mcp.exe',
);

Future<bool> usableMcpExecutable(String path) async {
  try {
    if (await FileSystemEntity.type(path, followLinks: false) !=
        FileSystemEntityType.file) {
      return false;
    }
    await (await File(path).open()).close();
    return true;
  } on FileSystemException {
    return false;
  }
}

AssetWeaveError changedSetupLink() => const AssetWeaveError(
  AssetWeaveErrorCode.conflict,
  'The game connection changed. Review it before trying again.',
);

void _requireConnected(AssetWeave core, GameProjectRecord expected) {
  final current = core.getGameProject(expected.projectId);
  if (current == null ||
      current.link.id != expected.id ||
      current.link.revision != expected.revision) {
    throw changedSetupLink();
  }
  if (!current.connected) {
    throw const AssetWeaveError.unavailable(
      'The game folder is disconnected. Relink it before writing agent files.',
    );
  }
}

Map<AgentClient, AgentConfigScope> _scopes(Iterable<AgentClient> clients) => {
  for (final client in clients) client: const AgentConfigScope.project(),
};

Set<AgentClient> _projectClients(AssetWeave core, String projectId) {
  final set = <AgentClient>{};
  String? cursor;
  do {
    final page = core.listGameProjectAgentTargets(
      PageInput(limit: 50, cursor: cursor),
    );
    for (final item in page.items) {
      if (item.projectId == projectId && item.userConfigPath == null) {
        set.add(item.client);
      }
    }
    cursor = page.nextCursor;
  } while (cursor != null && set.length < AgentClient.values.length);
  return set;
}

Future<Map<AgentClient, AgentConfigResult>> _register(
  AssetWeave core,
  GameProjectRecord link,
  List<AgentClient> clients,
  bool ignore,
  String executable,
) async {
  if (!await usableMcpExecutable(executable)) {
    return {for (final client in clients) client: _missingExe};
  }
  _requireConnected(core, link);
  return const AgentConfigWriter().register(
    AgentConfigRequest(
      projectFolder: link.gameFolder,
      libraryPath: core.location.path,
      executablePath: executable,
      projectId: link.projectId,
      clients: _scopes(clients),
      ignoreProjectConfigs: ignore,
    ),
  );
}

Future<Map<AgentNoteFile, AgentConfigResult>> _writeNotes(
  AssetWeave core,
  GameProjectRecord link,
  List<AgentNoteFile> notes,
  String executable,
) async {
  if (!await usableMcpExecutable(executable)) {
    return {for (final note in notes) note: _missingExe};
  }
  final results = <AgentNoteFile, AgentConfigResult>{};
  const writer = AgentConfigWriter();
  for (final note in notes) {
    _requireConnected(core, link);
    results[note] = await writer.setNote(link.gameFolder, note, present: true);
  }
  return results;
}

AgentConfigRequest _targetRequest(
  AssetWeave core,
  GameProjectAgentTarget target,
  String executable,
) =>
    target.request(libraryPath: core.location.path, executablePath: executable);

Future<AgentRegistrationResult?> _inspectTarget(
  AssetWeave core,
  GameProjectAgentTarget target,
  String executable,
) async {
  if (target.userConfigPath == null) {
    final actual = core.getGameProject(target.projectId);
    if (actual == null ||
        !actual.connected ||
        !p.windows.equals(actual.link.gameFolder, target.gameFolder)) {
      return null;
    }
  }
  return (await const AgentConfigWriter().inspect(
    _targetRequest(core, target, executable),
  ))[target.client];
}

Future<List<AgentConfigResult>> _repairTargets(
  AssetWeave core,
  List<GameProjectAgentTarget> offered,
  String executable,
) async {
  if (!await usableMcpExecutable(executable)) {
    return List.filled(offered.length, _missingExe);
  }
  final remaining = {
    for (var index = 0; index < offered.length; index++)
      (offered[index].gameProjectId, offered[index].client): index,
  };
  final results = List<AgentConfigResult>.filled(offered.length, (
    status: AgentConfigStatus.failed,
    reason:
        'The saved registration changed. Run setup to review the connection.',
  ));
  String? cursor;
  const writer = AgentConfigWriter();
  do {
    final page = core.listGameProjectAgentTargets(
      PageInput(limit: 50, cursor: cursor),
    );
    for (final target in page.items) {
      final index = remaining.remove((target.gameProjectId, target.client));
      if (index == null) continue;
      final prior = offered[index];
      if (prior.projectId != target.projectId ||
          !p.windows.equals(prior.gameFolder, target.gameFolder) ||
          !_sameScope(prior.userConfigPath, target.userConfigPath)) {
        continue;
      }
      if (target.userConfigPath == null &&
          core.getGameProject(target.projectId)?.connected != true) {
        results[index] = (
          status: AgentConfigStatus.failed,
          reason: 'The game folder is disconnected. Relink the project before repairing it.',
        );
        continue;
      }
      final outcome = await writer.repair(
        _targetRequest(core, target, executable),
      );
      results[index] = outcome[target.client]!;
    }
    cursor = page.nextCursor;
  } while (cursor != null && remaining.isNotEmpty);
  return results;
}

bool _sameScope(String? left, String? right) => left == null || right == null
    ? left == right
    : p.windows.equals(left, right);

const AgentConfigResult _missingExe = (
  status: AgentConfigStatus.failed,
  reason: missingMcpExecutable,
);
