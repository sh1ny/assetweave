import 'package:assetweave_core/assetweave_core.dart';
import 'package:path/path.dart' as p;

enum SetupStep { welcome, library, game, export, agents, finish }

enum SetupFinishStage {
  intent,
  projectSaved,
  savingLink,
  linkSaved,
  agentResultsSaved,
  targetsSaved,
  done,
}

/// The wizard owns this draft. Saving takes a snapshot, not a live reference.
final class SetupDraft {
  SetupDraft({
    required this.firstRun,
    this.step = SetupStep.welcome,
    this.furthest = SetupStep.welcome,
    this.gameFolder,
    this.gameName,
    this.gameEngine,
    this.projectName = '',
    this.createProject = true,
    this.projectId,
    this.expectedRevision,
    this.exportRoot = 'art',
    Set<AgentClient>? clients,
    Set<AgentNoteFile>? notes,
    this.ignoreConfigs = true,
    this.finish,
  }) : clients = {
         ...(clients ?? {AgentClient.claudeCode}),
       },
       notes = {...?notes};

  final bool firstRun;
  SetupStep step;
  SetupStep furthest;
  String? gameFolder;
  String? gameName;
  GameEngine? gameEngine;
  String projectName;
  bool createProject;
  String? projectId;
  int? expectedRevision;
  String exportRoot;
  final Set<AgentClient> clients;
  final Set<AgentNoteFile> notes;
  bool ignoreConfigs;
  SetupFinishProgress? finish;

  String get displayExportRoot {
    final path = p.windows.split(exportRoot).join('/');
    return '${gameEngine == GameEngine.godot ? 'res://' : ''}$path/';
  }

  void visit(SetupStep next) {
    step = next;
    if (next.index > furthest.index) furthest = next;
  }

  Map<String, Object?> toJson() => {
    'v': 1,
    'firstRun': firstRun,
    'step': step.name,
    'furthest': furthest.name,
    if (gameFolder != null) 'gameFolder': gameFolder,
    if (gameName != null) 'gameName': gameName,
    if (gameEngine != null) 'gameEngine': gameEngine!.name,
    'projectName': projectName,
    'createProject': createProject,
    if (projectId != null) 'projectId': projectId,
    if (expectedRevision != null) 'expectedRevision': expectedRevision,
    'exportRoot': exportRoot,
    'clients': clients.map((value) => value.name).toList(),
    'notes': notes.map((value) => value.name).toList(),
    'ignoreConfigs': ignoreConfigs,
    if (finish case final progress?) 'finish': progress.toJson(),
  };

  static SetupDraft? decode(Object? value) {
    if (value case {'v': 1, 'complete': true}) return null;
    if (value is! Map<String, Object?> || value['v'] != 1) throw _bad;
    try {
      final draft = SetupDraft(
        firstRun: value['firstRun'] as bool,
        step: SetupStep.values.byName(value['step'] as String),
        furthest: SetupStep.values.byName(value['furthest'] as String),
        gameFolder: value['gameFolder'] as String?,
        gameName: value['gameName'] as String?,
        gameEngine: switch (value['gameEngine']) {
          final String engine => GameEngine.values.byName(engine),
          null => null,
          _ => throw _bad,
        },
        projectName: value['projectName'] as String,
        createProject: value['createProject'] as bool,
        projectId: value['projectId'] as String?,
        expectedRevision: value['expectedRevision'] as int?,
        exportRoot: value['exportRoot'] as String,
        clients: _enumValues(value['clients'], AgentClient.values),
        notes: _enumValues(value['notes'], AgentNoteFile.values),
        ignoreConfigs: value['ignoreConfigs'] as bool,
        finish: value['finish'] == null
            ? null
            : SetupFinishProgress._decode(value['finish']),
      );
      if (draft.step.index > draft.furthest.index ||
          draft.projectName.length > CreateProjectInput.maxNameLength ||
          (draft.gameName?.length ?? 0) > CreateProjectInput.maxNameLength ||
          draft.exportRoot.isEmpty ||
          draft.exportRoot.length > 32760 ||
          (draft.projectId != null && !isProjectId(draft.projectId!)) ||
          (draft.expectedRevision ?? 1) < 1) {
        throw _bad;
      }
      if (draft.gameFolder case final folder?) {
        if (folder.length > 32760 || !p.windows.isAbsolute(folder)) {
          throw _bad;
        }
      }
      if (draft.finish case final progress?) {
        final hasGame = draft.gameFolder != null;
        if (draft.step != SetupStep.finish ||
            (hasGame && draft.projectId == null) ||
            (!hasGame &&
                progress.stage != SetupFinishStage.intent &&
                progress.stage != SetupFinishStage.done) ||
            (hasGame &&
                progress.stage.index >= SetupFinishStage.linkSaved.index &&
                (progress.linkId == null || progress.linkRevision == null)) ||
            !draft.clients.containsAll(progress.clientResults.keys) ||
            !draft.notes.containsAll(progress.noteResults.keys)) {
          throw _bad;
        }
        if (hasGame && draft.createProject) {
          try {
            CreateProjectInput(name: draft.projectName);
          } on AssetWeaveError {
            throw _bad;
          }
        }
      }
      return draft;
    } on TypeError {
      throw _bad;
    } on ArgumentError {
      throw _bad;
    }
  }
}

final class SetupFinishProgress {
  SetupFinishProgress({
    this.stage = SetupFinishStage.intent,
    this.linkId,
    this.linkRevision,
    Map<AgentClient, AgentConfigResult>? clientResults,
    Map<AgentNoteFile, AgentConfigResult>? noteResults,
    Set<AgentClient>? pendingTargets,
  }) : clientResults = {...?clientResults},
       noteResults = {...?noteResults},
       pendingTargets = {...?pendingTargets};

  SetupFinishStage stage;
  String? linkId;
  int? linkRevision;
  final Map<AgentClient, AgentConfigResult> clientResults;
  final Map<AgentNoteFile, AgentConfigResult> noteResults;
  final Set<AgentClient> pendingTargets;

  bool get hasFileFailures =>
      clientResults.values.any((result) => !setupFileSucceeded(result)) ||
      noteResults.values.any((result) => !setupFileSucceeded(result));

  Map<String, Object?> toJson() => {
    'stage': stage.name,
    if (linkId != null) 'linkId': linkId,
    if (linkRevision != null) 'linkRevision': linkRevision,
    'clientResults': _encodeResults(clientResults),
    'noteResults': _encodeResults(noteResults),
    'pendingTargets': pendingTargets.map((value) => value.name).toList(),
  };

  static SetupFinishProgress _decode(Object? value) {
    final map = value as Map<String, Object?>;
    final progress = SetupFinishProgress(
      stage: SetupFinishStage.values.byName(map['stage'] as String),
      linkId: map['linkId'] as String?,
      linkRevision: map['linkRevision'] as int?,
      clientResults: _decodeResults(map['clientResults'], AgentClient.values),
      noteResults: _decodeResults(map['noteResults'], AgentNoteFile.values),
      pendingTargets: _enumValues(map['pendingTargets'], AgentClient.values),
    );
    if ((progress.linkId != null && !isProjectId(progress.linkId!)) ||
        (progress.linkRevision ?? 1) < 1 ||
        (progress.pendingTargets.isNotEmpty &&
            progress.stage != SetupFinishStage.agentResultsSaved) ||
        progress.pendingTargets.any(
          (client) => !setupFileSucceeded(progress.clientResults[client]),
        )) {
      throw _bad;
    }
    return progress;
  }
}

bool setupFileSucceeded(AgentConfigResult? result) =>
    result != null && result.status != AgentConfigStatus.failed;

const _bad = FormatException('Invalid AssetWeave setup record.');

Set<T> _enumValues<T extends Enum>(Object? input, List<T> allowed) {
  final values = input as List<Object?>;
  if (values.length > allowed.length) throw _bad;
  return {for (final value in values) allowed.byName(value as String)};
}

Map<String, Object?> _encodeResults<T extends Enum>(
  Map<T, AgentConfigResult> values,
) => {
  for (final entry in values.entries)
    entry.key.name: {
      'status': entry.value.status.name,
      'reason': entry.value.reason,
    },
};

Map<T, AgentConfigResult> _decodeResults<T extends Enum>(
  Object? input,
  List<T> allowed,
) => {
  for (final entry in (input as Map<String, Object?>).entries)
    allowed.byName(entry.key): switch (entry.value) {
      {'status': final String status, 'reason': final String? reason} => (
        status: AgentConfigStatus.values.byName(status),
        reason: reason,
      ),
      _ => throw _bad,
    },
};
