import 'package:assetweave_core/assetweave_core.dart';
import 'package:path/path.dart' as p;

import 'setup_actions.dart';
import 'setup_draft.dart';

final class FinishSetup {
  const FinishSetup({
    required this.run,
    required this.save,
    required this.executablePath,
  });

  final RunSetupAction run;
  final Future<void> Function(SetupDraft) save;
  final String executablePath;

  Future<void> apply(SetupDraft draft) async {
    final pending = draft.finish;
    if (pending == null) {
      if (draft.gameFolder case final folder?) {
        final game = await run(SetupAction.gameFolder(folder, saved: true));
        final export = await run(
          SetupAction.exportRoot(folder, draft.exportRoot),
        );
        draft.gameFolder = game.path;
        draft.gameName = game.name;
        draft.gameEngine = game.engine;
        draft.exportRoot = export.relativePath;
        if (draft.createProject) {
          CreateProjectInput(name: draft.projectName);
          draft.projectId ??= AssetWeave.reserveSetupProjectId();
        } else if (draft.projectId == null) {
          throw AssetWeaveError.invalidField(
            'projectId',
            'Choose an AssetWeave project.',
          );
        }
      }
      draft.visit(SetupStep.finish);
      draft.finish = SetupFinishProgress();
    } else if (draft.gameFolder case final folder?) {
      final resumesWrites =
          pending.stage != SetupFinishStage.done || pending.hasFileFailures;
      if (resumesWrites) {
        await run(SetupAction.exportRoot(folder, draft.exportRoot));
      }
    }
    await save(draft);

    final progress = draft.finish!;
    if (draft.gameFolder == null) {
      await _advance(draft, SetupFinishStage.done);
      return;
    }
    if (progress.stage == SetupFinishStage.done && !progress.hasFileFailures) {
      return;
    }

    final id = draft.projectId!;
    if (progress.stage == SetupFinishStage.intent) {
      if (draft.createProject) {
        await run(
          SetupAction.create(id, CreateProjectInput(name: draft.projectName)),
        );
      } else {
        await run(SetupAction.project(id));
      }
      await _advance(draft, SetupFinishStage.projectSaved);
    }
    if (progress.stage.index < SetupFinishStage.linkSaved.index) {
      final link = await _saveLink(draft, id);
      progress.linkId = link.id;
      progress.linkRevision = link.revision;
      await _advance(draft, SetupFinishStage.linkSaved);
    }

    if (progress.stage == SetupFinishStage.agentResultsSaved) {
      await _saveTargets(draft);
    }
    final clients = [
      for (final client in draft.clients)
        if (!setupFileSucceeded(progress.clientResults[client])) client,
    ];
    final notes = [
      for (final note in draft.notes)
        if (!setupFileSucceeded(progress.noteResults[note])) note,
    ];
    if (clients.isNotEmpty) {
      final link = await _currentLink(draft);
      final outcomes = await run(
        SetupAction.register(
          link,
          clients,
          draft.ignoreConfigs,
          executablePath,
        ),
      );
      progress.clientResults.addAll(outcomes);
      progress.pendingTargets.addAll(
        outcomes.entries
            .where((entry) => setupFileSucceeded(entry.value))
            .map((entry) => entry.key),
      );
      await _advance(draft, SetupFinishStage.agentResultsSaved);
      await _saveTargets(draft);
    }
    if (notes.isNotEmpty) {
      final link = await _currentLink(draft);
      progress.noteResults.addAll(
        await run(SetupAction.writeNotes(link, notes, executablePath)),
      );
    }
    await _advance(draft, SetupFinishStage.done);
  }

  Future<SetupDraft> startOver(SetupDraft draft) async {
    ProjectRecord? created;
    if (draft.finish != null &&
        draft.createProject &&
        draft.projectId != null) {
      try {
        created = await run(SetupAction.project(draft.projectId!));
      } on AssetWeaveError catch (error) {
        if (error.code != AssetWeaveErrorCode.notFound) rethrow;
      }
    }
    final link = created == null
        ? null
        : (await run(SetupAction.link(created.id)))?.link;
    final registered = link == null
        ? null
        : await run(SetupAction.projectClients(link.projectId));
    return SetupDraft(
      firstRun: draft.firstRun,
      step: SetupStep.library,
      furthest: SetupStep.library,
      gameFolder: link?.gameFolder,
      gameName: link?.name,
      gameEngine: link?.engine,
      projectId: created?.id,
      projectName: created?.name ?? '',
      createProject: created == null,
      expectedRevision: link?.revision,
      exportRoot: link?.exportRoot ?? 'art',
      clients: registered,
    );
  }

  Future<GameProjectRecord> _saveLink(SetupDraft draft, String id) async {
    if (draft.finish!.stage == SetupFinishStage.savingLink) {
      final current = (await run(SetupAction.link(id)))?.link;
      if (current != null &&
          current.revision == (draft.expectedRevision ?? 0) + 1 &&
          _matchesChoice(current, draft)) {
        return current;
      }
    } else {
      await _advance(draft, SetupFinishStage.savingLink);
    }
    try {
      return await run(
        SetupAction.saveLink(
          id,
          draft.gameFolder!,
          draft.exportRoot,
          draft.expectedRevision,
        ),
      );
    } on AssetWeaveError catch (error) {
      final claimant = error.current?['projectId'];
      if (error.code != AssetWeaveErrorCode.conflict ||
          claimant is! String ||
          claimant == id) {
        rethrow;
      }
      var owner = claimant;
      try {
        owner = (await run(SetupAction.project(claimant))).name;
      } on AssetWeaveError {
        // The registry identifies the claimant even if a separate read fails.
      }
      throw AssetWeaveError(
        AssetWeaveErrorCode.conflict,
        'That folder is linked to $owner. Relink that project to use the folder here.',
        current: error.current,
      );
    }
  }

  Future<GameProjectRecord> _currentLink(
    SetupDraft draft, {
    bool allowTargetAdvance = false,
  }) async {
    // Refuse to touch files for a different link even if its folder happens to match.
    final progress = draft.finish!;
    final actual = (await run(SetupAction.link(draft.projectId!)))?.link;
    final recorded = progress.linkRevision!;
    if (actual == null ||
        actual.id != progress.linkId ||
        !_matchesChoice(actual, draft) ||
        (actual.revision != recorded &&
            !(allowTargetAdvance && actual.revision == recorded + 1))) {
      throw changedSetupLink();
    }
    return actual;
  }

  Future<void> _saveTargets(SetupDraft draft) async {
    final progress = draft.finish!;
    final pending = progress.pendingTargets;
    if (pending.isNotEmpty) {
      final link = await _currentLink(draft, allowTargetAdvance: true);
      final saved = await run(SetupAction.projectClients(draft.projectId!));
      if (saved.containsAll(pending)) {
        progress.linkRevision = link.revision;
      } else {
        if (link.revision != progress.linkRevision) throw changedSetupLink();
        final savedLink = await run(
          SetupAction.saveTargets(link, {
            for (final client in pending)
              client: progress.clientResults[client]!,
          }),
        );
        progress.linkRevision = savedLink.revision;
      }
      pending.clear();
    }
    await _advance(draft, SetupFinishStage.targetsSaved);
  }

  Future<void> _advance(SetupDraft draft, SetupFinishStage stage) async {
    draft.finish!.stage = stage;
    await save(draft);
  }
}

bool _matchesChoice(GameProjectRecord link, SetupDraft draft) =>
    p.windows.equals(link.gameFolder, draft.gameFolder!) &&
    link.exportRoot == draft.exportRoot;
