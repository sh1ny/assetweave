import 'dart:convert';
import 'dart:io';

import 'package:assetweave_app/src/setup_actions.dart';
import 'package:assetweave_app/src/setup_repair.dart';
import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory root;
  late String game;
  late String previousExe;
  late String currentExe;
  late AssetWeave core;
  late GameProjectRecord link;
  late AgentRepair repair;
  final at = DateTime.utc(2026, 12, 8);
  DateTime clock() => at;

  Future<T> run<T>(SetupAction<T> action) => action.invoke(core);

  setUp(() async {
    root = await Directory.systemTemp.createTemp('assetweave-repair-');
    addTearDown(() => root.delete(recursive: true));
    game = (await Directory(p.join(root.path, 'game')).create()).path;
    previousExe = p.join(root.path, 'old', 'assetweave-mcp.exe');
    currentExe = (await File(
      p.join(root.path, 'new', 'assetweave-mcp.exe'),
    ).create(recursive: true)).path;
    core = await AssetWeave.open(
      LibraryRef(p.join(root.path, 'library')),
      channel: Channel.app,
      clock: clock,
    );
    addTearDown(() => core.close());
    final project = core.createProject(CreateProjectInput(name: 'Harbor'));
    link = core.saveGameProject(project.id, gameFolder: game);
    repair = AgentRepair(run: run, executablePath: currentExe);
    addTearDown(repair.dispose);
  });

  Future<void> stale(
    Iterable<AgentClient> clients, {
    AgentClient? doNotSave,
  }) async {
    final scopes = {
      for (final client in clients) client: const AgentConfigScope.project(),
    };
    final outcomes = await const AgentConfigWriter().register(
      AgentConfigRequest(
        projectFolder: game,
        libraryPath: core.location.path,
        executablePath: previousExe,
        projectId: link.projectId,
        clients: scopes,
        ignoreProjectConfigs: false,
      ),
    );
    if (doNotSave != null) {
      scopes.remove(doNotSave);
      outcomes.remove(doNotSave);
    }
    link = core.saveGameProjectAgentTargets(
      link.projectId,
      expectedRevision: link.revision,
      scopes: scopes,
      results: outcomes,
    );
  }

  File config(String relative) => File(p.join(game, relative));

  Map<String, Object?> readClaude() =>
      jsonDecode(config('.mcp.json').readAsStringSync())
          as Map<String, Object?>;
  Map<String, Object?> claudeEntry(Map<String, Object?> data) =>
      (data['mcpServers'] as Map<String, Object?>)['assetweave']!
          as Map<String, Object?>;

  test('repairs only the command in a stale saved registration', () async {
    await stale([
      AgentClient.claudeCode,
      AgentClient.omp,
    ], doNotSave: AgentClient.omp);
    final before = readClaude();
    claudeEntry(before)['env'] = {'KEEP': 'value'};
    (before['mcpServers'] as Map<String, Object?>)['other'] = {
      'command': 'keep',
    };
    await config('.mcp.json').writeAsString(jsonEncode(before));
    final savedBytes = await config('.mcp.json').readAsBytes();
    final unsavedBytes = await config('.omp/mcp.json').readAsBytes();
    final watermark = core.watermark;
    await repair.scan();
    expect(repair.offers.single.client, AgentClient.claudeCode);
    expect(await config('.mcp.json').readAsBytes(), savedBytes);
    await repair.repair();
    final expected = before;
    claudeEntry(expected)['command'] = currentExe;
    expect(readClaude(), expected);
    expect(await config('.omp/mcp.json').readAsBytes(), unsavedBytes);
    expect(repair.offers, isEmpty);
    expect(repair.failures, isEmpty);
    expect(core.watermark, watermark);
  });

  test(
    'repairs a fixed-local saved user config and rejects a device path',
    () async {
      final claude = File(p.join(root.path, 'claude.json'));
      final omp = File(p.join(root.path, 'omp.json'));
      final scopes = {
        AgentClient.claudeCode: AgentConfigScope.user(claude.path),
        AgentClient.omp: AgentConfigScope.user(omp.path),
      };
      final outcomes = await const AgentConfigWriter().register(
        AgentConfigRequest(
          projectFolder: game,
          libraryPath: core.location.path,
          executablePath: previousExe,
          projectId: link.projectId,
          clients: scopes,
        ),
      );
      expect(
        outcomes.values.map((item) => item.status),
        everyElement(AgentConfigStatus.written),
      );
      final originalOmp = await omp.readAsBytes();
      scopes[AgentClient.omp] = AgentConfigScope.user(r'\\?\' + omp.path);
      core.saveGameProjectAgentTargets(
        link.projectId,
        expectedRevision: link.revision,
        scopes: scopes,
        results: outcomes,
      );

      await repair.scan();
      expect(repair.offers.single.client, AgentClient.claudeCode);
      expect(repair.failures.single.reason, contains('fixed local drive'));
      final targets = core.listGameProjectAgentTargets().items;
      final ineligible = targets.singleWhere(
        (target) => target.client == AgentClient.omp,
      );
      final attempted = await run(
        SetupAction.repairTargets([ineligible], currentExe),
      );
      expect(attempted.single.status, AgentConfigStatus.failed);
      expect(attempted.single.reason, contains('fixed local drive'));

      await repair.repair();
      final data =
          jsonDecode(await claude.readAsString()) as Map<String, Object?>;
      expect(claudeEntry(data)['command'], currentExe);
      expect(await omp.readAsBytes(), originalOmp);
    },
  );

  test(
    'dismisses without writing and rechecks missing or rebound files',
    () async {
      await stale([AgentClient.claudeCode, AgentClient.omp, AgentClient.codex]);
      await repair.scan();
      final original = await config('.mcp.json').readAsBytes();
      repair.dismiss();
      expect(repair.offers, isEmpty);
      expect(await config('.mcp.json').readAsBytes(), original);

      final again = AgentRepair(run: run, executablePath: currentExe);
      addTearDown(again.dispose);
      await again.scan();
      final rebound = readClaude();
      (claudeEntry(rebound)['args'] as List<Object?>)[3] =
          '48e8520c-063a-46ef-a647-fbb87cd2b628';
      await config('.mcp.json').writeAsString(jsonEncode(rebound));
      await config('.omp/mcp.json').delete();
      await again.repair();
      expect(readClaude(), rebound);
      expect(await config('.omp/mcp.json').exists(), isFalse);
      expect(
        await config('.codex/config.toml').readAsString(),
        contains('new'),
      );
      expect(
        again.failures.map((entry) => entry.file),
        unorderedEquals(['.mcp.json', '.omp/mcp.json']),
      );
    },
  );

  test(
    'does not inspect a disconnected project folder or repair after relink',
    () async {
      await stale([AgentClient.claudeCode]);
      await repair.scan();
      expect(repair.offers, hasLength(1));
      final newGame = (await Directory(
        p.join(root.path, 'other'),
      ).create()).path;
      core.saveGameProject(
        link.projectId,
        gameFolder: newGame,
        expectedRevision: link.revision,
      );
      await repair.repair();
      expect(claudeEntry(readClaude())['command'], previousExe);
      expect(await Directory(newGame).list().toList(), isEmpty);
      expect(repair.failures.map((entry) => entry.file), contains('.mcp.json'));
      await Directory(newGame).delete();
      final another = AgentRepair(run: run, executablePath: currentExe);
      addTearDown(another.dispose);
      await another.scan();
      expect(another.offers, isEmpty);
      expect(another.failures, isEmpty);
    },
  );

  test(
    'does not offer or write a repair without a usable executable',
    () async {
      await stale([AgentClient.claudeCode]);
      await repair.scan();
      expect(repair.offers, hasLength(1));
      await File(currentExe).delete();
      await repair.repair();
      expect(claudeEntry(readClaude())['command'], previousExe);
      expect(repair.problem, missingMcpExecutable);
      final again = AgentRepair(run: run, executablePath: currentExe);
      addTearDown(again.dispose);
      await again.scan();
      expect(again.offers, isEmpty);
      expect(again.problem, missingMcpExecutable);
    },
  );
}
