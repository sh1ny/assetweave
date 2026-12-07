import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_core/src/library.dart' show Library;
import 'package:assetweave_core/src/store/migrations/0001_v1.dart';
import 'package:assetweave_core/src/store/migrations/0002_catalog.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

void main() {
  late Directory root;
  late File catalog;

  setUp(() {
    root = Directory.systemTemp.createTempSync('assetweave capture schema ');
    catalog = File.fromUri(root.uri.resolve('catalog.sqlite'));
    addTearDown(() => root.deleteSync(recursive: true));
  });

  void seedVersion(int version) {
    final db = sqlite3.open(catalog.path);
    try {
      db.execute(schemaV1);
      db.execute(schemaV2);
      db.userVersion = version;
    } finally {
      db.close();
    }
  }

  test('upgrades a v2 catalog without rewriting its records', () async {
    seedVersion(2);
    final old = sqlite3.open(catalog.path);
    try {
      old.execute('''
        INSERT INTO projects VALUES ('project', 'Project', '', 1, 'at', 'at');
        INSERT INTO assets (id, project_id, name, created_at, updated_at)
          VALUES ('asset', 'project', 'Sprite', 'at', 'at');
        INSERT INTO slots (id, asset_id, name, normalized_name, created_at, updated_at)
          VALUES ('slot', 'asset', 'Face', 'face', 'at', 'at');
        INSERT INTO audit_events VALUES
          (1, 'app', 'at', 'asset', 'asset', 'null', '{"name":"Sprite"}', NULL, NULL);
        INSERT INTO asset_revisions (asset_id, revision, name, notes, audit_event_id)
          VALUES ('asset', 1, 'Sprite', '', 1);
        UPDATE mutation_clock SET watermark = 1;
      ''');
    } finally {
      old.close();
    }

    final upgraded = await Library.open(root.path);
    addTearDown(upgraded.close);
    final db = upgraded.database;
    expect(db.userVersion, 4);
    expect(upgraded.watermark, 1);
    expect(db.select('SELECT name FROM assets').single['name'], 'Sprite');
    expect(db.select('SELECT name FROM slots').single['name'], 'Face');
    expect(
      db.select('SELECT after_json FROM audit_events').single['after_json'],
      '{"name":"Sprite"}',
    );
    expect(db.select('PRAGMA foreign_key_check'), isEmpty);
    db.execute('''
      INSERT INTO artifacts
        (id, operation_id, project_id, asset_id, name, kind, captured_at, recorded_by)
        VALUES ('artifact', 'operation', 'project', 'asset', 'Art', 'opaque', 'at', 'app');
      INSERT INTO candidates (id, slot_id, artifact_id, placed_at)
        VALUES ('candidate', 'slot', 'artifact', 'at');
    ''');
    expect(
      db.select('SELECT artifact_id FROM candidates').single['artifact_id'],
      'artifact',
    );
    expect(db.select('PRAGMA foreign_key_check'), isEmpty);
  });

  test('refuses a v3 catalog that has no capture tables', () async {
    seedVersion(3);
    final bytes = catalog.readAsBytesSync();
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
    expect(catalog.readAsBytesSync(), bytes);
  });
}
