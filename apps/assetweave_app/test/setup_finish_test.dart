import 'dart:async';
import 'dart:io';

import 'package:assetweave_app/src/preferences.dart';
import 'package:assetweave_app/src/setup_actions.dart';
import 'package:assetweave_app/src/setup_draft.dart';
import 'package:assetweave_app/src/setup_finish.dart';
import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

final class _Interrupted implements Exception {
  const _Interrupted();
}

void main() {
  late Directory root;
  late String library;
  late String game;
  late String executable;
  late AssetWeave core;
  late LibraryPreferences preferences;
  final at = DateTime.utc(2026, 12, 8);
  DateTime clock() => at;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('assetweave-finish-');
    addTearDown(() => root.delete(recursive: true));
    root = Directory(await root.resolveSymbolicLinks());
    library = p.join(root.path, 'library');
    game = (await Directory(p.join(root.path, 'Harbor')).create()).path;
    executable = (await File(
      p.join(root.path, 'assetweave-mcp.exe'),
    ).create()).path;
    core = await AssetWeave.open(
      LibraryRef(library),
      channel: Channel.app,
      clock: clock,
    );
    addTearDown(() => core.close());
    preferences = await LibraryPreferences.read(library);
  });

  Future<T> run<T>(SetupAction<T> action) => action.invoke(core);

  SetupDraft draft({bool firstRun = true}) => SetupDraft(
    firstRun: firstRun,
    step: SetupStep.finish,
    furthest: SetupStep.finish,
    gameFolder: game,
    projectName: 'Harbor',
    exportRoot: 'art',
    clients: {AgentClient.claudeCode},
  );

  FinishSetup finish({Future<void> Function(SetupDraft)? save}) => FinishSetup(
    run: run,
    save: save ?? preferences.saveSetup,
    executablePath: executable,
  );

  Future<SetupDraft> resume() async {
    preferences = await LibraryPreferences.read(library);
    return preferences.setup!;
  }

  Future<void> interrupt(SetupDraft selection, SetupFinishStage stage) async {
    final committed = Completer<void>();
    final release = Completer<void>();
    final applying = finish(
      save: (value) async {
        if (value.finish?.stage == stage) {
          committed.complete();
          await release.future;
          throw const _Interrupted();
        }
        await preferences.saveSetup(value);
      },
    ).apply(selection);
    final failure = expectLater(applying, throwsA(isA<_Interrupted>()));
    try {
      await Future.any<void>([
        committed.future,
        applying
            .then<void>((_) => fail('Finish skipped the checkpoint $stage.'))
            .catchError((Object error) {
              if (error is! _Interrupted) throw error;
            }),
      ]);
    } finally {
      release.complete();
    }
    await failure;
  }

  test('resumes first run and rerun after project or link commit', () async {
    for (final (firstRun, barrier) in [
      (true, SetupFinishStage.projectSaved),
      (false, SetupFinishStage.linkSaved),
    ]) {
      final subfolder = await Directory(p.join(game, barrier.name)).create();
      final selection = draft(firstRun: firstRun)..gameFolder = subfolder.path;
      await interrupt(selection, barrier);
      final reserved = selection.projectId;
      expect(reserved, isNotNull);
      final reopened = await resume();
      expect(reopened.projectId, reserved);
      expect(reopened.firstRun, firstRun);
      await finish().apply(reopened);
      expect(core.getProject(reserved!).name, 'Harbor');
      expect(core.projectHistory(reserved).items, hasLength(1));
      expect(core.getGameProject(reserved)?.link.gameFolder, subfolder.path);
    }
    expect(core.listProjects().items, hasLength(2));
  });

  for (final (label, redirectGame) in [('game', true), ('export', false)]) {
    test(
      'refuses a redirected saved destination before resumed Finish writes ($label)',
      () async {
        final selection = draft()..notes.add(AgentNoteFile.agents);
        final export = await Directory(p.join(game, 'art')).create();
        await interrupt(selection, SetupFinishStage.linkSaved);
        await preferences.saveSetup(selection);
        final id = selection.projectId!;
        final revision = core.getGameProject(id)!.link.revision;

        final entry = redirectGame ? Directory(game) : export;
        final moved = await entry.rename('${entry.path}-original');
        final unrelated = await Directory(p.join(root.path, 'unrelated'))
            .create();
        final junction = await Process.run('cmd.exe', [
          '/d',
          '/c',
          'mklink',
          '/J',
          entry.path,
          unrelated.path,
        ]);
        expect(junction.exitCode, 0, reason: '${junction.stderr}');
        var redirected = true;
        addTearDown(() async {
          if (redirected) await entry.delete();
        });

        final reopened = await resume();
        await expectLater(
          finish().apply(reopened),
          throwsA(
            isA<AssetWeaveError>().having(
              (error) => error.issues?.single.path,
              'field',
              redirectGame ? 'gameFolder' : 'exportRoot',
            ),
          ),
        );
        expect(await unrelated.list().toList(), isEmpty);
        final unchanged = redirectGame ? moved.path : game;
        for (final name in ['.mcp.json', '.gitignore', 'AGENTS.md']) {
          expect(await File(p.join(unchanged, name)).exists(), isFalse);
        }
        expect(core.getGameProject(id)!.link.revision, revision);
        expect((await resume()).finish!.stage, SetupFinishStage.linkSaved);

        await entry.delete();
        redirected = false;
        await moved.rename(entry.path);
        await finish().apply(await resume());
        expect(await File(p.join(game, '.mcp.json')).exists(), isTrue);
        expect(await File(p.join(game, 'AGENTS.md')).exists(), isTrue);
        expect(core.listProjects().items.single.id, id);
      },
    );
  }

  test('starts over with the already created project', () async {
    final selection = draft();
    await interrupt(selection, SetupFinishStage.projectSaved);
    final reopened = await finish().startOver(await resume());
    expect(reopened.step, SetupStep.library);
    expect(reopened.projectId, selection.projectId);
    expect(reopened.createProject, isFalse);
    expect(reopened.gameFolder, isNull);
    expect(core.listProjects().items.single.id, selection.projectId);
  });

  test(
    'keeps the draft after duplicate, stale and missing project failures',
    () async {
      final owner = core.createProject(
        CreateProjectInput(name: 'Harbor owner'),
      );
      final link = core.saveGameProject(owner.id, gameFolder: game);
      final other = core.createProject(CreateProjectInput(name: 'Other'));
      final missing = draft()
        ..createProject = false
        ..projectId = 'c0c6d502-3efa-449b-bfc2-38d138d8167f';
      final duplicate = draft()
        ..createProject = false
        ..projectId = other.id;
      final stale = draft()
        ..createProject = false
        ..projectId = owner.id
        ..expectedRevision = link.revision;
      core.saveGameProject(
        owner.id,
        gameFolder: game,
        exportRoot: 'recent',
        expectedRevision: link.revision,
      );
      final before = core.watermark;
      for (final (input, code) in [
        (duplicate, AssetWeaveErrorCode.conflict),
        (stale, AssetWeaveErrorCode.conflict),
        (missing, AssetWeaveErrorCode.notFound),
      ]) {
        var matcher = isA<AssetWeaveError>().having(
          (error) => error.code,
          'code',
          code,
        );
        if (identical(input, duplicate)) {
          matcher = matcher.having(
            (error) => error.message,
            'message',
            contains('Harbor owner'),
          );
        }
        await expectLater(finish().apply(input), throwsA(matcher));
        expect((await resume()).projectId, input.projectId);
        expect(await File(p.join(game, '.mcp.json')).exists(), isFalse);
      }
      expect(core.watermark, before);
    },
  );

  test(
    'recognizes a committed target batch without writing it again',
    () async {
      final selection = draft();
      await interrupt(selection, SetupFinishStage.targetsSaved);
      final id = selection.projectId!;
      final written = File(p.join(game, '.mcp.json'));
      final original = await written.readAsString();
      final before = core.watermark;
      final revision = core.getGameProject(id)!.link.revision;
      await written.writeAsString('changed by another tool');
      final reopened = await resume();
      await finish().apply(reopened);
      expect(
        reopened.finish!.clientResults[AgentClient.claudeCode]?.status,
        AgentConfigStatus.written,
      );
      expect(core.watermark, before);
      expect(core.getGameProject(id)!.link.revision, revision);
      expect(await written.readAsString(), 'changed by another tool');
      expect(original, contains(id));
    },
  );

  test('retries a failed config without repeating successful work', () async {
    final codex = File(p.join(game, '.codex', 'config.toml'));
    await codex.create(recursive: true);
    await codex.writeAsString('[invalid');
    final selection = draft()..clients.add(AgentClient.codex);
    await finish().apply(selection);
    expect(
      selection.finish!.clientResults[AgentClient.codex]?.status,
      AgentConfigStatus.failed,
    );
    expect(
      selection.finish!.clientResults[AgentClient.claudeCode]?.status,
      AgentConfigStatus.written,
    );
    expect(await codex.readAsString(), '[invalid');
    final claude = File(p.join(game, '.mcp.json'));
    await claude.writeAsString('do not touch concluded work');
    await codex.writeAsString('# keep\n');
    await finish().apply(selection);
    expect(await claude.readAsString(), 'do not touch concluded work');
    expect(
      await codex.readAsString(),
      allOf(contains('# keep'), contains(selection.projectId!)),
    );
    expect(
      core.listGameProjectAgentTargets().items.map((value) => value.client),
      unorderedEquals([AgentClient.codex, AgentClient.claudeCode]),
    );
  });

  test('leaves a deselected client and repair target alone', () async {
    final selection = draft()..ignoreConfigs = false;
    await finish().apply(selection);
    final id = selection.projectId!;
    final before = core.getGameProject(id)!.link.revision;
    final config = File(p.join(game, '.mcp.json'));
    final bytes = await config.readAsBytes();
    await finish().apply(
      draft(firstRun: false)
        ..createProject = false
        ..projectId = id
        ..expectedRevision = before
        ..clients.clear(),
    );
    expect(await config.readAsBytes(), bytes);
    expect(await File(p.join(game, '.gitignore')).exists(), isFalse);
    expect(
      core.listGameProjectAgentTargets().items.single.client,
      AgentClient.claudeCode,
    );
    expect(core.getGameProject(id)!.link.revision, before);
  });

  test('writes no agent files without the bundled executable', () async {
    await File(executable).delete();
    final selection = draft()..notes.add(AgentNoteFile.agents);
    await finish().apply(selection);
    expect(
      selection.finish!.clientResults[AgentClient.claudeCode]?.status,
      AgentConfigStatus.failed,
    );
    expect(await Directory(game).list().toList(), isEmpty);
    expect(core.listGameProjectAgentTargets().items, isEmpty);
  });
}
