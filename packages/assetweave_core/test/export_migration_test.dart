@TestOn('windows')
library;

import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_core/src/library.dart' show Library;
import 'package:assetweave_core/src/store/migrations/0001_v1.dart';
import 'package:assetweave_core/src/store/migrations/0002_catalog.dart';
import 'package:assetweave_core/src/store/migrations/0003_capture.dart';
import 'package:assetweave_core/src/store/migrations/0004_game_projects.dart';
import 'package:assetweave_core/src/store/migrations/0005_decisions.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'fixtures/capture_fixture.dart';

const _prior = [schemaV1, schemaV2, schemaV3, schemaV4, schemaV5];
const _project = '40000000-0000-4000-8000-000000000001';
const _asset = '40000000-0000-4000-8000-000000000002';
const _slot = '40000000-0000-4000-8000-000000000003';
const _art = '40000000-0000-4000-8000-000000000004';
const _candidate = '40000000-0000-4000-8000-000000000005';
const _selection = '40000000-0000-4000-8000-000000000006';
const _link = '40000000-0000-4000-8000-000000000007';

void main() {
  late Directory root;
  late LibraryRef ref;
  late Directory game;
  late File catalog;
  final at = captureTime.toIso8601String();
  Future<AssetWeave> openCore() async {
    final core = await AssetWeave.open(
      ref,
      channel: Channel.app,
      clock: () => captureTime,
    );
    addTearDown(core.close);
    return core;
  }

  Future<void> seedV5() async {
    final prior = await Library.open(ref.path, migrations: _prior);
    try {
      final db = prior.database;
      expect(db.userVersion, 5);
      db.execute('''
        BEGIN IMMEDIATE;
        INSERT INTO projects VALUES ('$_project', 'Game', '', 1, '$at', '$at');
        INSERT INTO assets (id, project_id, name, created_at, updated_at)
          VALUES ('$_asset', '$_project', 'Gear', '$at', '$at');
        INSERT INTO slots (id, asset_id, name, normalized_name, selected_candidate_id, revision, created_at, updated_at)
          VALUES ('$_slot', '$_asset', 'Portrait', 'portrait', '$_candidate', 2, '$at', '$at');
        INSERT INTO artifacts (id, operation_id, asset_id, project_id, kind, name, captured_at, recorded_by)
          VALUES ('$_art', '$_art', '$_asset', '$_project', 'opaque', 'Sketch', '$at', 'app');
        INSERT INTO candidates (id, slot_id, artifact_id, review_state, revision, placed_at)
          VALUES ('$_candidate', '$_slot', '$_art', 'approved', 1, '$at');
        INSERT INTO authorities VALUES ('selection-authority', 'reported', 'Select this original.', 'agent', '$at');
        INSERT INTO audit_events VALUES
          (1, 'agent', '$at', 'slot-selection', '$_slot', 'null', '{}', 'selection-authority', 'Earlier selection');
        INSERT INTO slot_revisions VALUES ('$_slot', 2, 'Portrait', 'portrait', '', '$_candidate', 1);
        INSERT INTO slot_selections VALUES
          ('$_selection', '$_slot', 2, NULL, '$_candidate', 'selection-authority', 1);
        UPDATE mutation_clock SET watermark = 1;
      ''');
      db.execute(
        '''
        INSERT INTO game_projects (id, project_id, root_path, engine, engine_name, created_at, updated_at)
          VALUES (?, ?, ?, 'generic', 'Game', ?, ?)
      ''',
        [_link, _project, game.path, at, at],
      );
      db.execute('COMMIT');
    } finally {
      prior.close();
    }
  }

  setUp(() {
    root = Directory.systemTemp.createTempSync('assetweave export schema ');
    addTearDown(() => root.deleteSync(recursive: true));
    ref = LibraryRef(root.uri.resolve('Library/').toFilePath());
    game = Directory.fromUri(root.uri.resolve('Game/'))..createSync();
    catalog = File.fromUri(root.uri.resolve('Library/catalog.sqlite'));
  });

  test('preserves a v5 selection and audit on upgrade', () async {
    await seedV5();
    final core = await openCore();
    final db = sqlite3.open(catalog.path, mode: OpenMode.readOnly);
    addTearDown(db.close);
    expect(db.userVersion, 6);
    expect(core.getSlotDecision(_slot).selected!.candidate.id, _candidate);
    final decision = core.slotSelectionHistory(_slot).items.single;
    expect(
      (decision.id, decision.auditEventId, decision.rationale),
      (_selection, 1, 'Earlier selection'),
    );
    expect(core.getGameProject(_project)!.link.id, _link);
    expect(core.watermark, 1);
    expect(db.select('SELECT * FROM exports'), isEmpty);
    expect(db.select('PRAGMA foreign_key_check'), isEmpty);
  });

  test('rejects missing schema and immutable row rewrites', () async {
    await seedV5();
    final upgraded = await Library.open(ref.path);
    try {
      final db = upgraded.database;
      db.execute('''
        INSERT INTO audit_events VALUES (2, 'app', '$at', 'export', '$_slot', 'null', '{}', NULL, NULL);
        INSERT INTO exports (id, slot_id, game_project_id, epoch, game_folder, export_root,
          slot_revision, candidate_id, artifact_id, status, plan_key, planned_json, files_json,
          selection_audit_event_id, audit_event_id, recorded_at)
        SELECT 'intent', '$_slot', '$_link', 0, root_path, export_root,
          2, '$_candidate', '$_art', 'writing', 'plan', '[]', '[]', 1, 2, '$at'
        FROM game_projects WHERE id = '$_link';
        INSERT INTO export_member_journal VALUES ('intent', 'art/portrait.png', 'staged', 'observed', 'hash', 'dir');
      ''');
      for (final (table, change) in [
        ('exports', "UPDATE exports SET status = 'failed'"),
        (
          'export_member_journal',
          "UPDATE export_member_journal SET observed_sha256 = 'different'",
        ),
      ]) {
        final before = Map<String, Object?>.of(
          db.select('SELECT * FROM $table').single,
        );
        for (final statement in [
          change,
          'DELETE FROM $table',
          'INSERT OR REPLACE INTO $table SELECT * FROM $table',
        ]) {
          expect(() => db.execute(statement), throwsA(isA<SqliteException>()));
          expect(db.select('SELECT * FROM $table').single, before);
        }
      }
      db.execute('DROP TABLE export_member_journal');
    } finally {
      upgraded.close();
    }
    final before = catalog.readAsBytesSync();
    await expectLater(
      Library.open(ref.path).then((opened) => opened.close()),
      throwsA(captureError(AssetWeaveErrorCode.serviceUnavailable)),
    );
    expect(catalog.readAsBytesSync(), before);
  });

  test(
    'updates clear policy once and preserves it across save and reopen',
    () async {
      final core = await openCore();
      final project = core.createProject(CreateProjectInput(name: 'Game'));
      final link = core.saveGameProject(project.id, gameFolder: game.path);
      final before = core.watermark;
      final updated = core.setGameProjectClearPolicy(
        project.id,
        policy: ExportClearPolicy.removeUnmodified,
        expectedRevision: link.revision,
      );
      expect(
        (updated.onClear, updated.revision, core.watermark),
        ('remove-unmodified', link.revision + 1, before + 1),
      );
      final again = core.setGameProjectClearPolicy(
        project.id,
        policy: ExportClearPolicy.removeUnmodified,
        expectedRevision: updated.revision,
      );
      expect((again.revision, core.watermark), (updated.revision, before + 1));
      core.saveGameProject(
        project.id,
        gameFolder: game.path,
        exportRoot: 'assets',
        expectedRevision: again.revision,
      );
      final reopened = await openCore();
      expect(
        reopened.getGameProject(project.id)!.link.onClear,
        'remove-unmodified',
      );
      expect(game.listSync(), isEmpty);
    },
  );

  test('rejects a stale clear policy without writing', () async {
    final core = await openCore();
    final project = core.createProject(CreateProjectInput(name: 'Game'));
    final old = core.saveGameProject(project.id, gameFolder: game.path);
    final current = core.saveGameProject(
      project.id,
      gameFolder: game.path,
      exportRoot: 'new-art',
      expectedRevision: old.revision,
    );
    final before = core.watermark;
    for (final policy in ExportClearPolicy.values) {
      expect(
        () => core.setGameProjectClearPolicy(
          project.id,
          policy: policy,
          expectedRevision: old.revision,
        ),
        throwsA(captureError(AssetWeaveErrorCode.conflict)),
      );
    }
    expect(core.getGameProject(project.id)!.link.toJson(), current.toJson());
    expect(core.watermark, before);
    expect(game.listSync(), isEmpty);
  });
}
