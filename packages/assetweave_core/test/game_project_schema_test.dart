@TestOn('windows')
library;

import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_core/src/library.dart' show Library;
import 'package:assetweave_core/src/store/migrations/0001_v1.dart';
import 'package:assetweave_core/src/store/migrations/0002_catalog.dart';
import 'package:assetweave_core/src/store/migrations/0003_capture.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

void main() {
  late Directory root;
  late String catalog;
  const at = '2026-12-07T00:00:00.000Z';

  setUp(() {
    root = Directory.systemTemp.createTempSync('assetweave game schema ');
    catalog = p.join(root.path, 'catalog.sqlite');
    addTearDown(() => root.deleteSync(recursive: true));
  });

  void seed(int version) {
    final db = sqlite3.open(catalog);
    try {
      db.execute(schemaV1);
      db.execute(schemaV2);
      db.execute(schemaV3);
      db.userVersion = version;
      db.execute('''
        INSERT INTO projects VALUES ('one', 'Existing project', '', 1, '$at', '$at');
        INSERT INTO projects VALUES ('two', 'Other project', '', 1, '$at', '$at');
        INSERT INTO audit_events VALUES
          (1, 'app', '$at', 'project', 'one', 'null', '{"name":"Existing project"}', NULL, NULL);
        UPDATE mutation_clock SET watermark = 1;
      ''');
    } finally {
      db.close();
    }
  }

  test('upgrades v3 without changing project history', () async {
    seed(3);
    final library = await Library.open(root.path);
    addTearDown(library.close);
    final db = library.database;
    expect(db.userVersion, 4);
    expect(library.watermark, 1);
    expect(
      db.select('SELECT name FROM projects WHERE id = ?', [
        'one',
      ]).single['name'],
      'Existing project',
    );
    expect(
      db.select('SELECT target_id FROM audit_events').single['target_id'],
      'one',
    );
    expect(db.select('SELECT * FROM game_projects'), isEmpty);
    expect(db.select('SELECT * FROM game_project_agent_targets'), isEmpty);
    expect(db.select('PRAGMA foreign_key_check'), isEmpty);
  });

  test('refuses v4 without its registry tables before writing', () async {
    seed(4);
    final before = File(catalog).readAsBytesSync();
    await expectLater(
      Library.open(root.path),
      throwsA(
        isA<AssetWeaveError>()
            .having(
              (error) => error.code,
              'code',
              AssetWeaveErrorCode.serviceUnavailable,
            )
            .having(
              (error) => error.message,
              'message',
              'The catalog is not a supported AssetWeave database.',
            ),
      ),
    );
    expect(File(catalog).readAsBytesSync(), before);
  });

  test('does not retarget a saved registry identity', () async {
    seed(3);
    final library = await Library.open(root.path);
    addTearDown(library.close);
    final db = library.database;
    db.execute('''
      INSERT INTO game_projects (id, project_id, root_path, engine, engine_name, created_at, updated_at)
      VALUES ('game', 'one', 'game path', 'generic', 'Game', '$at', '$at');
      INSERT INTO game_project_agent_targets VALUES ('game', 'omp', NULL);
    ''');
    expect(
      db.select('SELECT on_clear, export_root FROM game_projects').single,
      {'on_clear': 'keep', 'export_root': 'art'},
    );
    for (final sql in [
      "UPDATE game_projects SET project_id = 'two' WHERE id = 'game'",
      "UPDATE game_project_agent_targets SET client = 'codex' WHERE game_project_id = 'game'",
    ]) {
      expect(() => db.execute(sql), throwsA(isA<SqliteException>()));
    }
    expect(
      db.select('SELECT project_id FROM game_projects').single['project_id'],
      'one',
    );
    expect(
      db
          .select('SELECT client FROM game_project_agent_targets')
          .single['client'],
      'omp',
    );
  });
}
