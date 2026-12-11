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
import 'package:assetweave_core/src/store/migrations/0006_exports.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'fixtures/capture_fixture.dart';

const _absent = '60000000-0000-4000-8000-000000000099';

Matcher _error(AssetWeaveErrorCode code) => throwsA(captureError(code));

void main() {
  late CaptureFixture fixture;
  late String project;
  late SlotRecord slot;
  late GameProjectRecord link;
  late Directory game;
  late Database probe;
  AssetWeave core() => fixture.core;
  Directory folder(String name) =>
      Directory(p.join(fixture.root.path, name))..createSync();
  SlotRecord createSlot(String projectId, String asset, String slot) =>
      core().createSlot(
        core().createAsset(projectId, CreateCatalogInput(name: asset)).id,
        CreateCatalogInput(name: slot),
      );
  List<Row> audits(String type) => probe.select(
    'SELECT * FROM audit_events WHERE target_type = ? ORDER BY id',
    [type],
  );
  GameSizeSnapshot read() => core().readGameSize(project, slot.id)!;
  Future<AssetWeave> connect() async {
    final other = await AssetWeave.open(
      fixture.ref,
      channel: Channel.app,
      clock: () => captureTime,
    );
    addTearDown(other.close);
    return other;
  }

  setUp(() async {
    fixture = await CaptureFixture.open();
    project = fixture.asset.projectId;
    slot = fixture.slot;
    game = folder('Game');
    link = core().saveGameProject(project, gameFolder: game.path);
    probe = sqlite3.open(p.join(fixture.ref.path, 'catalog.sqlite'));
    addTearDown(probe.close);
  });

  test(
    'saves sizing by stable link and keeps other links independent',
    () async {
      final reference = createSlot(project, 'Base body', 'Front');
      final otherProject = core().createProject(
        CreateProjectInput(name: 'Other'),
      );
      final otherSlot = createSlot(otherProject.id, 'Cap', 'Icon');
      core().saveGameProject(otherProject.id, gameFolder: folder('Other').path);
      final before = core().watermark;
      final starting = read();
      expect(
        (starting.settings.tileSize, starting.settings.referenceSlotId),
        (48, null),
      );
      final chosen = core().saveGameSize(
        link.id,
        expectedRevision: starting.settings.revision,
        tileSize: 64,
        referenceSlotId: reference.id,
      );
      expect(core().watermark, before + 1);
      expect(audits('game-size-settings').single['target_id'], link.id);
      expect(core().getGameProject(project)!.link.revision, link.revision);
      expect(game.listSync(), isEmpty);
      final newFolder = folder('Moved');
      final moved = core().saveGameProject(
        project,
        gameFolder: newFolder.path,
        expectedRevision: link.revision,
      );
      expect(moved.id, link.id);
      final reopened = await connect();
      final current = reopened.readGameSize(project, slot.id)!;
      expect(current.settings.tileSize, 64);
      expect(current.reference!.slotId, reference.id);
      expect(current.reference!.label, 'Base body › Front');
      expect(
        reopened.readGameSize(otherProject.id, otherSlot.id)!.settings.tileSize,
        48,
      );
      final cleared = reopened.saveGameSize(
        link.id,
        expectedRevision: chosen.revision,
        tileSize: 64,
        referenceSlotId: null,
      );
      expect((cleared.tileSize, cleared.referenceSlotId), (64, null));
      expect(newFolder.listSync(), isEmpty);
    },
  );

  test(
    'rejects concurrent first settings saves and skips an identical repeat',
    () async {
      final other = await connect();
      final previous = other.readGameSize(project, slot.id)!.settings;
      expect(previous.revision, 0);
      final saved = core().saveGameSize(
        link.id,
        expectedRevision: previous.revision,
        tileSize: 8,
        referenceSlotId: null,
      );
      final watermark = core().watermark;
      expect(
        () => other.saveGameSize(
          link.id,
          expectedRevision: previous.revision,
          tileSize: 256,
          referenceSlotId: null,
        ),
        _error(AssetWeaveErrorCode.conflict),
      );
      final same = other.saveGameSize(
        link.id,
        expectedRevision: saved.revision,
        tileSize: 8,
        referenceSlotId: null,
      );
      expect(same.revision, saved.revision);
      expect(core().watermark, watermark);
      expect(audits('game-size-settings'), hasLength(1));
    },
  );

  test('rejects invalid and cross-project settings without writing', () {
    final other = core().createProject(CreateProjectInput(name: 'Other'));
    final foreign = createSlot(other.id, 'Other asset', 'Other slot');
    final watermark = core().watermark;
    for (final value in [7, 257]) {
      expect(
        () => core().saveGameSize(
          link.id,
          expectedRevision: 0,
          tileSize: value,
          referenceSlotId: null,
        ),
        _error(AssetWeaveErrorCode.invalidRequest),
      );
    }
    for (final key in [foreign.id, _absent]) {
      expect(
        () => core().saveGameSize(
          link.id,
          expectedRevision: 0,
          tileSize: 256,
          referenceSlotId: key,
        ),
        _error(AssetWeaveErrorCode.notFound),
      );
    }
    expect(
      () => core().saveGameSize(
        'malformed',
        expectedRevision: 0,
        tileSize: 256,
        referenceSlotId: null,
      ),
      _error(AssetWeaveErrorCode.invalidRequest),
    );
    expect(core().readGameSize(other.id, foreign.id), isNull);
    expect(
      () => core().saveGameSize(
        _absent,
        expectedRevision: 0,
        tileSize: 256,
        referenceSlotId: null,
      ),
      _error(AssetWeaveErrorCode.notFound),
    );
    expect(read().settings.tileSize, 48);
    expect(core().watermark, watermark);
    expect(audits('game-size-settings'), isEmpty);
    expect(game.listSync(), isEmpty);
  });

  test('keeps an absent reference until an explicit save', () {
    core().saveGameSize(
      link.id,
      expectedRevision: 0,
      tileSize: 256,
      referenceSlotId: slot.id,
    );
    probe.execute(
      'UPDATE game_size_settings SET reference_slot_id = ? WHERE game_project_id = ?',
      [_absent, link.id],
    );
    final before = core().watermark;
    final current = read();
    expect(current.reference, isNull);
    expect(current.settings.referenceSlotId, _absent);
    expect(current.unavailableReferenceLabel, 'Gear › Icon');
    expect(core().watermark, before);
    core().saveGameSize(
      link.id,
      expectedRevision: current.settings.revision,
      tileSize: 256,
      referenceSlotId: null,
    );
    expect(read().settings.referenceSlotId, isNull);
    expect(read().unavailableReferenceLabel, isNull);
  });

  test('saves footprint without revising the catalog slot or export', () async {
    final other = createSlot(project, 'Second', 'Still');
    final beforeSlot = core().getSlot(slot.id).toJson();
    final beforeLink = core().getGameProject(project)!.link.toJson();
    final watermark = core().watermark;
    final saved = core().saveSlotFootprint(
      slot.id,
      expectedRevision: 0,
      width: 1,
      height: 2,
    );
    expect((saved.width, saved.height, saved.revision), (1, 2, 1));
    expect(core().watermark, watermark + 1);
    final reopened = await connect();
    final current = reopened.readGameSize(project, slot.id)!.footprint;
    expect((current.width, current.height), (1, 2));
    expect(reopened.readGameSize(project, other.id)!.footprint.height, 1);
    expect(reopened.getSlot(slot.id).toJson(), beforeSlot);
    expect(reopened.getGameProject(project)!.link.toJson(), beforeLink);
    expect(audits('slot-footprint').single['target_id'], slot.id);
    expect(probe.select('SELECT * FROM exports'), isEmpty);
    expect(game.listSync(), isEmpty);
  });

  test(
    'rejects concurrent first footprint saves and skips an identical repeat',
    () async {
      final other = await connect();
      expect(other.readGameSize(project, slot.id)!.footprint.revision, 0);
      final saved = core().saveSlotFootprint(
        slot.id,
        expectedRevision: 0,
        width: 64,
        height: 8,
      );
      final watermark = core().watermark;
      expect(
        () => other.saveSlotFootprint(
          slot.id,
          expectedRevision: 0,
          width: 4,
          height: 9,
        ),
        throwsA(
          captureError(AssetWeaveErrorCode.conflict).having(
            (error) => error.message,
            'message',
            startsWith('The slot footprint changed.'),
          ),
        ),
      );
      expect(
        other
            .saveSlotFootprint(
              slot.id,
              expectedRevision: saved.revision,
              width: 64,
              height: 8,
            )
            .revision,
        saved.revision,
      );
      expect(core().watermark, watermark);
      expect(core().getSlot(slot.id).revision, slot.revision);
      expect(audits('slot-footprint'), hasLength(1));
    },
  );

  test('rejects invalid and stale footprint requests atomically', () {
    final saved = core().saveSlotFootprint(
      slot.id,
      expectedRevision: 0,
      width: 2,
      height: 4,
    );
    final watermark = core().watermark;
    for (final (width, height) in [(0, 4), (2, 65), (65, 1), (10, 0)]) {
      expect(
        () => core().saveSlotFootprint(
          slot.id,
          expectedRevision: saved.revision,
          width: width,
          height: height,
        ),
        _error(AssetWeaveErrorCode.invalidRequest),
      );
    }
    expect(
      () => core().saveSlotFootprint(
        slot.id,
        expectedRevision: 0,
        width: 1,
        height: 1,
      ),
      _error(AssetWeaveErrorCode.conflict),
    );
    expect(
      () => core().saveSlotFootprint(
        'bad-id',
        expectedRevision: 0,
        width: 1,
        height: 1,
      ),
      _error(AssetWeaveErrorCode.invalidRequest),
    );
    expect(
      () => core().saveSlotFootprint(
        _absent,
        expectedRevision: 0,
        width: 1,
        height: 1,
      ),
      _error(AssetWeaveErrorCode.notFound),
    );
    final current = read().footprint;
    expect((current.width, current.height), (2, 4));
    expect(core().watermark, watermark);
  });

  test(
    'pages Unicode matches in tree order without crossing the game link',
    () {
      final asset = core().createAsset(
        project,
        CreateCatalogInput(name: 'Éclat'),
      );
      final first = core().createSlot(
        asset.id,
        CreateCatalogInput(name: 'Front %'),
      );
      final last = core().createSlot(
        asset.id,
        CreateCatalogInput(name: 'Side'),
      );
      final other = core().createProject(CreateProjectInput(name: 'Other'));
      createSlot(other.id, 'Éclat', 'Unrelated');
      final page = core().listGameReferenceSlots(
        link.id,
        search: 'éCL',
        input: PageInput(limit: 1),
      );
      expect(page.items.single.slotId, first.id);
      final next = core().listGameReferenceSlots(
        link.id,
        search: 'écl',
        input: PageInput(limit: 1, cursor: page.nextCursor),
      );
      expect(next.items.single.slotId, last.id);
      expect(next.nextCursor, isNull);
      final percent = core().listGameReferenceSlots(link.id, search: '%');
      expect(percent.items.single.slotId, first.id);
      expect(
        () => core().listGameReferenceSlots(
          link.id,
          search: 'Side',
          input: PageInput(limit: 1, cursor: page.nextCursor),
        ),
        _error(AssetWeaveErrorCode.invalidRequest),
      );
    },
  );

  test('upgrades a v6 library without writing settings defaults', () async {
    final ref = LibraryRef(p.join(fixture.root.path, 'legacy'));
    final legacy = await Library.open(
      ref.path,
      migrations: [schemaV1, schemaV2, schemaV3, schemaV4, schemaV5, schemaV6],
    );
    final at = captureTime.toIso8601String();
    try {
      final db = legacy.database;
      expect(db.userVersion, 6);
      db.execute('INSERT INTO projects VALUES (?, ?, ?, 1, ?, ?)', [
        project,
        'Old',
        '',
        at,
        at,
      ]);
      db.execute(
        'INSERT INTO assets (id, project_id, name, created_at, updated_at) VALUES (?, ?, ?, ?, ?)',
        [fixture.asset.id, project, 'Gear', at, at],
      );
      db.execute(
        'INSERT INTO slots (id, asset_id, name, normalized_name, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?)',
        [slot.id, fixture.asset.id, 'Icon', 'icon', at, at],
      );
      db.execute(
        "INSERT INTO game_projects (id, project_id, root_path, engine, engine_name, created_at, updated_at) VALUES (?, ?, ?, 'generic', 'Game', ?, ?)",
        [link.id, project, game.path, at, at],
      );
    } finally {
      legacy.close();
    }
    final upgraded = await AssetWeave.open(
      ref,
      channel: Channel.app,
      clock: () => captureTime,
    );
    addTearDown(upgraded.close);
    final snapshot = upgraded.readGameSize(project, slot.id)!;
    expect(
      (
        snapshot.settings.tileSize,
        snapshot.footprint.width,
        snapshot.footprint.height,
      ),
      (48, 1, 1),
    );
    expect(snapshot.settings.referenceSlotId, isNull);
    expect(upgraded.watermark, 0);
    final db = sqlite3.open(p.join(ref.path, 'catalog.sqlite'));
    addTearDown(db.close);
    expect(db.userVersion, greaterThan(6));
    expect(db.select('SELECT * FROM game_size_settings'), isEmpty);
    expect(db.select('PRAGMA foreign_key_check'), isEmpty);
  });
}
