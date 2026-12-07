@TestOn('windows')
library;

import 'dart:convert';
import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

const _writer = AgentConfigWriter();
const _project = AgentConfigScope.project();
const AgentConfigResult _written = (
  status: AgentConfigStatus.written,
  reason: null,
);
const AgentConfigResult _failed = (
  status: AgentConfigStatus.failed,
  reason: 'Failed',
);

Matcher _error(AssetWeaveErrorCode code) =>
    isA<AssetWeaveError>().having((error) => error.code, 'code', code);

void main() {
  late Directory root;
  late AssetWeave core;
  late String library;
  late String game;
  late String oldExe;
  late String newExe;
  late GameProjectRecord link;
  final time = DateTime.utc(2026, 12, 7);

  Future<AssetWeave> open() async {
    final opened = await AssetWeave.open(
      LibraryRef(library),
      channel: Channel.app,
      clock: () => time,
    );
    addTearDown(opened.close);
    return opened;
  }

  setUp(() async {
    root = Directory.systemTemp.createTempSync('assetweave game targets ');
    addTearDown(() => root.deleteSync(recursive: true));
    library = p.join(root.path, 'library');
    game = (Directory(p.join(root.path, 'Game'))..createSync()).path;
    oldExe = p.join(root.path, 'old', 'assetweave-mcp.exe');
    newExe = p.join(root.path, 'new', 'assetweave-mcp.exe');
    core = await open();
    final project = core.createProject(CreateProjectInput(name: 'Harbor'));
    link = core.saveGameProject(project.id, gameFolder: game);
  });

  AgentConfigRequest request(
    Map<AgentClient, AgentConfigScope> clients, {
    String? projectId,
  }) => AgentConfigRequest(
    projectFolder: game,
    libraryPath: library,
    executablePath: oldExe,
    projectId: projectId ?? link.projectId,
    clients: clients,
    ignoreProjectConfigs: false,
  );

  GameProjectRecord save(
    Map<AgentClient, AgentConfigScope> scopes,
    Map<AgentClient, AgentConfigResult> results, {
    int? revision,
    String? projectId,
  }) => core.saveGameProjectAgentTargets(
    projectId ?? link.projectId,
    expectedRevision: revision ?? link.revision,
    scopes: scopes,
    results: results,
  );

  test(
    'Persist successful targets and retarget project scope on relink',
    () async {
      final user = p.join(root.path, 'user', 'mcp.json');
      final scopes = {
        AgentClient.omp: _project,
        AgentClient.claudeCode: AgentConfigScope.user(user),
      };
      final results = await _writer.register(request(scopes));
      expect(
        results.values.map((r) => r.status),
        everyElement(AgentConfigStatus.written),
      );
      final before = core.watermark;
      final saved = save(scopes, results);
      expect(saved.revision, link.revision + 1);
      expect(core.watermark, before + 1);
      final same = await _writer.register(request(scopes));
      expect(
        same.values.map((r) => r.status),
        everyElement(AgentConfigStatus.alreadyPresent),
      );
      expect(
        save(scopes, same, revision: saved.revision).toJson(),
        saved.toJson(),
      );
      expect(core.watermark, before + 1);

      final newGame = Directory(game).renameSync(p.join(root.path, 'Moved'));
      final moved = core.saveGameProject(
        link.projectId,
        gameFolder: newGame.path,
        expectedRevision: saved.revision,
      );
      final reopened = await open();
      final targets = {
        for (final target in reopened.listGameProjectAgentTargets().items)
          target.client: target,
      };
      final projectTarget = targets[AgentClient.omp]!;
      final userTarget = targets[AgentClient.claudeCode]!;
      expect(projectTarget.gameProjectId, moved.id);
      expect(projectTarget.gameFolder, moved.gameFolder);
      expect(projectTarget.userConfigPath, isNull);
      expect(userTarget.userConfigPath, user);
      expect(
        (await _writer.inspect(
          projectTarget.request(libraryPath: library, executablePath: oldExe),
        )).values.single.status,
        AgentRegistrationStatus.current,
      );
      expect(
        (await _writer.inspect(
          userTarget.request(libraryPath: library, executablePath: oldExe),
        )).values.single.status,
        AgentRegistrationStatus.current,
      );
    },
  );

  test('Skip failures and reject invalid successful batches atomically', () {
    final user = p.join(root.path, 'user', 'mcp.json');
    final saved = save(
      {AgentClient.omp: AgentConfigScope.user(user)},
      {AgentClient.omp: _written},
    );
    final before = core.watermark;
    expect(
      save(
        {AgentClient.omp: _project},
        {AgentClient.omp: _failed},
        revision: saved.revision,
      ).toJson(),
      saved.toJson(),
    );
    expect(
      () => save(
        {
          AgentClient.claudeCode: _project,
          AgentClient.omp: const AgentConfigScope.user('relative'),
        },
        {AgentClient.claudeCode: _written, AgentClient.omp: _written},
        revision: saved.revision,
      ),
      throwsA(_error(AssetWeaveErrorCode.invalidRequest)),
    );
    expect(
      () => save({AgentClient.omp: _project}, {}, revision: saved.revision),
      throwsA(_error(AssetWeaveErrorCode.invalidRequest)),
    );
    final unlinked = core.createProject(CreateProjectInput(name: 'Unlinked'));
    expect(
      () => save(
        {AgentClient.omp: _project},
        {AgentClient.omp: _written},
        projectId: unlinked.id,
      ),
      throwsA(_error(AssetWeaveErrorCode.notFound)),
    );
    final records = core.listGameProjectAgentTargets().items;
    expect(records.single.client, AgentClient.omp);
    expect(records.single.userConfigPath, user);
    expect(core.watermark, before + 1); // Only the unrelated project creation.
  });

  test('Reject a batch written at an older game link revision', () async {
    final scopes = {AgentClient.omp: _project};
    final results = await _writer.register(request(scopes));
    final moved = Directory(game).renameSync(p.join(root.path, 'Moved'));
    core.saveGameProject(
      link.projectId,
      gameFolder: moved.path,
      expectedRevision: link.revision,
    );
    final before = core.watermark;
    expect(
      () => save(scopes, results),
      throwsA(_error(AssetWeaveErrorCode.conflict)),
    );
    expect(core.watermark, before);
    expect(core.listGameProjectAgentTargets().items, isEmpty);
  });

  test('Only a matching saved target is repaired', () async {
    const scopes = {
      AgentClient.omp: _project,
      AgentClient.claudeCode: _project,
    };
    final results = await _writer.register(request(scopes));
    save(scopes, results);
    await _writer.register(request({AgentClient.codex: _project}));
    final second = core.createProject(CreateProjectInput(name: 'Different'));
    await _writer.register(
      request({AgentClient.claudeCode: _project}, projectId: second.id),
    );
    final matching = File(p.join(game, '.omp', 'mcp.json'));
    final rebound = File(p.join(game, '.mcp.json'));
    final unrecorded = File(p.join(game, '.codex', 'config.toml'));
    final matchingText = matching.readAsStringSync();
    final reboundText = rebound.readAsStringSync();
    final unrecordedText = unrecorded.readAsStringSync();
    for (final target in core.listGameProjectAgentTargets().items) {
      final input = target.request(
        libraryPath: library,
        executablePath: newExe,
      );
      final inspected = (await _writer.inspect(input)).values.single.status;
      expect(
        inspected,
        target.client == AgentClient.omp
            ? AgentRegistrationStatus.stale
            : AgentRegistrationStatus.failed,
      );
      expect(matching.readAsStringSync(), matchingText);
    }
    for (final target in core.listGameProjectAgentTargets().items) {
      final result = await _writer.repair(
        target.request(libraryPath: library, executablePath: newExe),
      );
      expect(
        result.values.single.status,
        target.client == AgentClient.omp
            ? AgentConfigStatus.written
            : AgentConfigStatus.failed,
      );
    }
    expect(
      matching.readAsStringSync(),
      matchingText.replaceFirst(jsonEncode(oldExe), jsonEncode(newExe)),
    );
    expect(rebound.readAsStringSync(), reboundText);
    expect(unrecorded.readAsStringSync(), unrecordedText);
  });

  test('Page all targets in link and client order', () {
    const scopes = {
      AgentClient.omp: _project,
      AgentClient.claudeCode: _project,
    };
    const results = {
      AgentClient.omp: _written,
      AgentClient.claudeCode: _written,
    };
    save(scopes, results);
    final other = core.createProject(CreateProjectInput(name: 'Next'));
    final otherFolder = Directory(p.join(root.path, 'Other'))..createSync();
    final otherLink = core.saveGameProject(
      other.id,
      gameFolder: otherFolder.path,
    );
    save(scopes, results, projectId: other.id, revision: otherLink.revision);
    final sorted = [otherLink.id, link.id]..sort();
    final expected = [
      for (final id in sorted)
        for (final client in ['claudeCode', 'omp']) '$id/$client',
    ];
    final actual = <String>[];
    String? cursor;
    for (var index = 0; index < expected.length; index++) {
      final page = core.listGameProjectAgentTargets(
        PageInput(limit: 1, cursor: cursor),
      );
      final target = page.items.single;
      actual.add('${target.gameProjectId}/${target.client.name}');
      cursor = page.nextCursor;
      if (index < expected.length - 1) expect(cursor, isNotNull);
    }
    expect(actual, expected);
    expect(cursor, isNull);
  });
}
