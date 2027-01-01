import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_core/src/library.dart' show Library;
import 'package:assetweave_core/src/store/migrations/0001_v1.dart';
import 'package:assetweave_core/src/store/migrations/0002_catalog.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'fixtures/capture_fixture.dart';
import 'fixtures/export_fixture.dart';
import 'fixtures/legacy_catalog.dart';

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

  test('Large files: Upgrade a populated library', () async {
    final f = await ExportFixture.open();
    await f.select(await f.artwork([png]));
    final input = f.capture.input(operation: 2);
    final id = (await f.core.captureFiles(input)).artifactId!;
    f.core.setArtifactHidden(id, expectedRevision: 1, hidden: true);
    final watermark = f.core.watermark;
    final manifest = f.capture.published(id, 'manifest.json').readAsBytesSync();
    f.core.close();

    // Put the populated fixture's members under the actual v7 schema.
    final legacy = await Library.open(root.path, migrations: throughSeven);
    final schema = legacy.database.select(
      "SELECT sql FROM sqlite_schema WHERE tbl_name='content_members' AND sql IS NOT NULL ORDER BY type",
    );
    legacy.close();
    final db = sqlite3.open(
      File.fromUri(Directory(f.ref.path).uri.resolve('catalog.sqlite')).path,
    );
    Map<String, List<Map<String, Object?>>> rows(Database connection) => {
      for (final table in connection.select(
        "SELECT name FROM sqlite_schema WHERE type='table' AND name NOT LIKE 'sqlite_%'",
      ))
        table['name']! as String: [
          for (final row in connection.select(
            'SELECT * FROM "${table['name']}" ORDER BY rowid',
          ))
            Map<String, Object?>.of(row),
        ],
    };
    late final Map<String, List<Map<String, Object?>>> before;
    try {
      db.execute(
        'CREATE TEMP TABLE saved AS SELECT * FROM content_members; DROP TABLE content_members;',
      );
      for (final row in schema) {
        db.execute(row['sql']! as String);
      }
      db.execute('INSERT INTO content_members SELECT * FROM saved');
      db.userVersion = 7;
      before = rows(db);
      expect(before['exports'], isNotEmpty);
      expect(before['capture_receipts'], hasLength(2));
    } finally {
      db.close();
    }
    f.capture.core = await AssetWeave.open(
      f.ref,
      channel: Channel.agent,
      clock: () => captureTime,
    );
    expect(f.core.watermark, watermark);
    expect(f.core.getArtifact(id).hidden, isTrue);
    expect((await f.core.captureFiles(input)).artifactId, id);
    expect(
      f.capture.published(id, 'manifest.json').readAsBytesSync(),
      manifest,
    );
    expect(f.core.readArtifactOriginal(id, 0), 'artwork'.codeUnits);
    final upgraded = (await f.capture.connect()).database;
    expect(upgraded.userVersion, 8);
    expect(rows(upgraded), before);
    expect(upgraded.select('PRAGMA foreign_key_check'), isEmpty);
    void insert(int bytes, int ordinal, String name) => upgraded.execute(
      'INSERT OR REPLACE INTO content_members VALUES (?, ?, ?, ?, ?, NULL)',
      [id, ordinal, name, bytes, 'a' * 64],
    );
    final refuses = throwsA(isA<SqliteException>());
    for (final size in [0, 134217729]) {
      expect(() => insert(size, 1, 'new'), refuses);
    }
    insert(memberLimit, 1, 'new');
    expect(() => insert(1, 1, 'other'), refuses);
    expect(() => insert(1, 2, 'new'), refuses);
    expect(() => upgraded.execute('DELETE FROM content_members'), refuses);
    expect(
      () => upgraded.execute('UPDATE content_members SET byte_count=1'),
      refuses,
    );
  }, timeout: captureHangGuard);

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
