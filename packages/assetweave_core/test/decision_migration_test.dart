import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_core/src/library.dart' show Library;
import 'package:assetweave_core/src/store/migrations/0001_v1.dart';
import 'package:assetweave_core/src/store/migrations/0002_catalog.dart';
import 'package:assetweave_core/src/store/migrations/0003_capture.dart';
import 'package:assetweave_core/src/store/migrations/0004_game_projects.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

const _previous = [schemaV1, schemaV2, schemaV3, schemaV4];
const _project = '40000000-0000-4000-8000-000000000001';
const _asset = '40000000-0000-4000-8000-000000000002';
const _slot = '40000000-0000-4000-8000-000000000003';
const _art = '40000000-0000-4000-8000-000000000004';
const _candidate = '40000000-0000-4000-8000-000000000005';

void main() {
  late Directory root;
  late File catalog;
  final now = DateTime.utc(2026, 12, 9);
  final at = now.toIso8601String();

  setUp(() {
    root = Directory.systemTemp.createTempSync('assetweave decisions schema ');
    addTearDown(() => root.deleteSync(recursive: true));
    catalog = File.fromUri(root.uri.resolve('catalog.sqlite'));
  });

  test('upgrades the previous schema without rewriting the catalog', () async {
    final old = await Library.open(root.path, migrations: _previous);
    final before = <String, List<Map<String, Object?>>>{};
    try {
      final db = old.database;
      expect(db.userVersion, _previous.length);
      db.execute('''
        BEGIN IMMEDIATE;
        INSERT INTO projects VALUES ('$_project', 'Game', '', 1, '$at', '$at');
        INSERT INTO assets (id, project_id, name, stage, revision, created_at, updated_at)
          VALUES ('$_asset', '$_project', 'Gear', 'Exploring', 2, '$at', '$at');
        INSERT INTO slots (id, asset_id, name, normalized_name, selected_candidate_id, revision, created_at, updated_at)
          VALUES ('$_slot', '$_asset', 'Portrait', 'portrait', '$_candidate', 2, '$at', '$at');
        INSERT INTO artifacts (id, operation_id, asset_id, project_id, kind, name, captured_at, recorded_by)
          VALUES ('$_art', '$_art', '$_asset', '$_project', 'opaque', 'Sketch', '$at', 'app');
        INSERT INTO candidates (id, slot_id, artifact_id, review_state, revision, placed_at)
          VALUES ('$_candidate', '$_slot', '$_art', 'approved', 2, '$at');
        INSERT INTO authorities VALUES ('old-authority', 'reported', 'Keep the earlier decision.', 'agent', '$at');
        INSERT INTO audit_events VALUES
          (1, 'agent', '$at', 'asset', '$_asset', 'null', '{}', 'old-authority', 'Preserve this rationale.'),
          (2, 'app', '$at', 'slot', '$_slot', 'null', '{}', NULL, NULL),
          (3, 'app', '$at', 'candidate', '$_candidate', 'null', '{}', NULL, NULL);
        INSERT INTO asset_revisions VALUES ('$_asset', 2, 'Gear', '', 'Exploring', 1);
        INSERT INTO slot_revisions VALUES ('$_slot', 2, 'Portrait', 'portrait', '', '$_candidate', 2);
        INSERT INTO candidate_revisions VALUES ('$_candidate', 2, 'approved', 0, 3);
        UPDATE mutation_clock SET watermark = 3;
        COMMIT;
      ''');
      for (final table in [
        'assets',
        'slots',
        'candidates',
        'asset_revisions',
        'slot_revisions',
        'candidate_revisions',
        'authorities',
        'audit_events',
        'mutation_clock',
      ]) {
        before[table] = db
            .select('SELECT * FROM $table ORDER BY rowid')
            .map(Map<String, Object?>.of)
            .toList();
      }
    } finally {
      old.close();
    }

    final ref = LibraryRef(root.path);
    final core = await AssetWeave.open(
      ref,
      channel: Channel.app,
      clock: () => now,
    );
    addTearDown(core.close);
    final db = sqlite3.open(catalog.path, mode: OpenMode.readOnly);
    addTearDown(db.close);
    expect(db.userVersion, greaterThan(_previous.length));
    for (final MapEntry(key: table, value: rows) in before.entries) {
      expect(
        db.select('SELECT * FROM $table ORDER BY rowid'),
        rows,
        reason: table,
      );
    }
    expect(db.select('PRAGMA foreign_key_check'), isEmpty);
    expect(core.candidateReviewHistory(_candidate).items, isEmpty);
    expect(core.slotSelectionHistory(_slot).items, isEmpty);
    expect(core.assetStageHistory(_asset).items, isEmpty);
    final result = core.setAssetStage(
      _asset,
      const SetAssetStageInput(expectedAssetRevision: 2, stage: 'Ready'),
    );
    expect(
      (result.asset.stage, result.asset.revision, result.decision.auditEventId),
      ('Ready', 3, 4),
    );
  });

  test(
    'rejects a claimed decision schema with a missing table before writing',
    () async {
      final old = await Library.open(root.path, migrations: _previous);
      try {
        old.database.execute('''
        CREATE TABLE candidate_reviews (id TEXT PRIMARY KEY) STRICT;
        CREATE TABLE slot_selections (id TEXT PRIMARY KEY) STRICT;
      ''');
        old.database.userVersion = _previous.length + 1;
      } finally {
        old.close();
      }
      final before = catalog.readAsBytesSync();
      await expectLater(
        Library.open(root.path).then((opened) => opened.close()),
        throwsA(
          isA<AssetWeaveError>().having(
            (e) => e.code,
            'code',
            AssetWeaveErrorCode.serviceUnavailable,
          ),
        ),
      );
      expect(catalog.readAsBytesSync(), before);
    },
  );
}
