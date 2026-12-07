@TestOn('windows')
library;

import 'dart:convert';
import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

TypeMatcher<AssetWeaveError> _error(AssetWeaveErrorCode code) =>
    isA<AssetWeaveError>().having((error) => error.code, 'code', code);

void main() {
  late Directory root;
  late String library;
  late AssetWeave core;
  late ProjectRecord project;
  final time = DateTime.utc(2026, 12, 7);
  final invalid = _error(AssetWeaveErrorCode.invalidRequest);
  final conflict = _error(AssetWeaveErrorCode.conflict);

  Directory dir(String name) =>
      Directory(p.join(root.path, name))..createSync(recursive: true);
  ProjectRecord create(String name) =>
      core.createProject(CreateProjectInput(name: name));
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
    root = Directory.systemTemp.createTempSync('assetweave game registry ');
    addTearDown(() => root.deleteSync(recursive: true));
    library = p.join(root.path, 'library');
    core = await open();
    project = create('Harbor');
  });

  List<Row> audits(String id) {
    final db = sqlite3.open(
      p.join(library, 'catalog.sqlite'),
      mode: OpenMode.readOnly,
    );
    try {
      return db.select(
        "SELECT * FROM audit_events WHERE target_type = 'game-project' AND target_id = ? ORDER BY id",
        [id],
      );
    } finally {
      db.close();
    }
  }

  test('Save a link with one audit and retry it without writing', () async {
    final game = dir('Game');
    File(p.join(game.path, 'project.godot')).writeAsStringSync(
      'config_version=5\n[application]\nconfig/name="Test Game"\n',
    );
    expect(core.inspectGameFolder(game.path).name, 'Test Game');
    expect(core.inspectGameExportRoot(game.path).exists, isFalse);
    final before = core.watermark;
    final link = core.saveGameProject(project.id, gameFolder: game.path);
    expect(link.projectId, project.id);
    expect(link.name, 'Test Game');
    expect(link.engine, GameEngine.godot);
    expect(link.exportRoot, 'art');
    expect(link.onClear, 'keep');
    expect(Directory(p.join(game.path, 'art')).existsSync(), isFalse);
    expect(core.watermark, before + 1);
    final event = audits(link.id).single;
    expect(event['actor'], 'app');
    expect(event['recorded_at'], time.toIso8601String());
    expect(jsonDecode(event['after_json']! as String), link.toJson());
    final again = await open();
    expect(again.getGameProject(project.id)!.link.toJson(), link.toJson());
    expect(again.getGameProject(project.id)!.connected, isTrue);
    expect(
      again
          .saveGameProject(
            project.id,
            gameFolder: game.path,
            expectedRevision: link.revision,
          )
          .toJson(),
      link.toJson(),
    );
    expect(again.watermark, before + 1);
    expect(audits(link.id), hasLength(1));
  });

  test('Reject stale edits and identify a duplicate claimant', () async {
    final game = dir('Hárbor');
    final other = create('Other');
    final link = core.saveGameProject(project.id, gameFolder: game.path);
    final second = await open();
    final changed = second.saveGameProject(
      project.id,
      gameFolder: game.path,
      expectedRevision: link.revision,
      exportRoot: 'sprites',
    );
    final before = core.watermark;
    expect(
      () => core.saveGameProject(
        project.id,
        gameFolder: game.path,
        expectedRevision: link.revision,
      ),
      throwsA(
        conflict.having((error) => error.current, 'current', changed.toJson()),
      ),
    );
    expect(
      () => core.saveGameProject(
        other.id,
        gameFolder: game.path.toUpperCase().replaceAll(r'\', '/'),
      ),
      throwsA(
        conflict.having((error) => error.current, 'claimant', {
          'projectId': project.id,
        }),
      ),
    );
    expect(core.getGameProject(other.id), isNull);
    expect(core.watermark, before);
    expect(audits(link.id), hasLength(2));
  });

  test('Do not replace a link with a create-only save', () {
    final game = dir('Game');
    final link = core.saveGameProject(project.id, gameFolder: game.path);
    final before = core.watermark;
    expect(
      () => core.saveGameProject(project.id, gameFolder: game.path),
      throwsA(
        conflict.having((error) => error.current, 'current', link.toJson()),
      ),
    );
    expect(core.watermark, before);
  });

  test('Refuse a link for an unknown project', () {
    final before = core.watermark;
    expect(
      () => core.saveGameProject(
        'c0c6d502-3efa-449b-bfc2-38d138d8167f',
        gameFolder: dir('Game').path,
      ),
      throwsA(_error(AssetWeaveErrorCode.notFound)),
    );
    expect(core.watermark, before);
  });

  test('Only a relink frees a folder claim', () {
    final game = dir('Game');
    final other = create('Other');
    final first = core.saveGameProject(project.id, gameFolder: game.path);
    expect(
      () => core.saveGameProject(other.id, gameFolder: game.path),
      throwsA(
        conflict.having((error) => error.current, 'claimant', {
          'projectId': project.id,
        }),
      ),
    );
    final nested = dir('Game/Other');
    core.saveGameProject(
      project.id,
      gameFolder: nested.path,
      expectedRevision: first.revision,
    );
    expect(
      core.saveGameProject(other.id, gameFolder: game.path).projectId,
      other.id,
    );
  });

  test('Notice a rename and audit an explicit relink', () {
    final game = dir('Game');
    final link = core.saveGameProject(project.id, gameFolder: game.path);
    final before = core.watermark;
    final moved = game.renameSync(p.join(root.path, 'Moved'));
    expect(core.getGameProject(project.id)!.connected, isFalse);
    expect(core.getGameProject(project.id)!.link.toJson(), link.toJson());
    expect(core.watermark, before);
    final updated = core.saveGameProject(
      project.id,
      gameFolder: moved.path,
      expectedRevision: link.revision,
    );
    expect(updated.id, link.id);
    expect(updated.revision, link.revision + 1);
    expect(core.getGameProject(project.id)!.connected, isTrue);
    expect(audits(link.id), hasLength(2));
  });

  test('Preserve a custom export root when relinking', () {
    final original = core.saveGameProject(
      project.id,
      gameFolder: dir('Old').path,
      exportRoot: 'sprites',
    );
    final game = dir('Game');
    final unsafe = File(p.join(game.path, 'sprites'))..createSync();
    expect(
      () => core.saveGameProject(
        project.id,
        gameFolder: game.path,
        expectedRevision: original.revision,
      ),
      throwsA(invalid),
    );
    expect(core.getGameProject(project.id)!.link.toJson(), original.toJson());
    unsafe.deleteSync();
    expect(
      core
          .saveGameProject(
            project.id,
            gameFolder: game.path,
            expectedRevision: original.revision,
          )
          .exportRoot,
      'sprites',
    );
    expect(Directory(unsafe.path).existsSync(), isFalse);
  });

  test('Restoring the saved folder reconnects without a write', () {
    final game = dir('Game');
    final link = core.saveGameProject(project.id, gameFolder: game.path);
    final before = core.watermark;
    game.deleteSync();
    final file = File(game.path)..createSync();
    expect(core.getGameProject(project.id)!.connected, isFalse);
    file.deleteSync();
    final target = dir('Elsewhere');
    final result = Process.runSync('cmd.exe', [
      '/d',
      '/c',
      'mklink',
      '/J',
      game.path,
      target.path,
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    try {
      expect(core.getGameProject(project.id)!.connected, isFalse);
    } finally {
      game.deleteSync();
    }
    game.createSync();
    expect(core.getGameProject(project.id)!.connected, isTrue);
    expect(core.getGameProject(project.id)!.link.toJson(), link.toJson());
    expect(core.watermark, before);
  });

  test('A replacement parent cannot redirect the saved folder', () {
    final parent = dir('Parent');
    final game = dir('Parent/Game');
    final target = dir('Other');
    dir('Other/Game');
    final linked = core.saveGameProject(project.id, gameFolder: game.path);
    final before = core.watermark;
    parent.renameSync(p.join(root.path, 'Old'));
    final result = Process.runSync('cmd.exe', [
      '/d',
      '/c',
      'mklink',
      '/J',
      parent.path,
      target.path,
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    addTearDown(parent.deleteSync);
    final current = core.getGameProject(project.id)!;
    expect(current.connected, isFalse);
    expect(current.link.toJson(), linked.toJson());
    expect(core.watermark, before);
  });
}
