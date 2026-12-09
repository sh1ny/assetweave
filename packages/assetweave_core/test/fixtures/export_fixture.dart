import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'capture_fixture.dart';

const png = 'eight-cell-grid.png';
const otherPng = 'irregular-atlas.png';
const gif = 'variable-disposal.gif';
const frames = [
  'bounded-sequence-0.png',
  'bounded-sequence-1.png',
  'bounded-sequence-2.png',
  'bounded-sequence-3.png',
  'bounded-sequence-4.png',
  png,
];

List<int> original(String name) =>
    File(p.join('test', 'fixtures', 'media', name)).readAsBytesSync();

final class ExportFixture {
  ExportFixture._(this.capture, this.game);

  static Future<ExportFixture> open({bool connected = true}) async {
    final capture = await CaptureFixture.open();
    final game = Directory(p.join(capture.root.path, 'Game'))..createSync();
    final fixture = ExportFixture._(capture, game);
    if (connected) fixture.link();
    return fixture;
  }

  final CaptureFixture capture;
  final Directory game;
  int _operation = 0;
  AssetWeave get core => capture.core;
  String get project => capture.asset.projectId;
  String get slot => capture.slot.id;
  LibraryRef get ref => capture.ref;

  File file(String gameRelative) =>
      File(p.joinAll([game.path, ...gameRelative.split('/')]));
  File get icon => file('art/gear/icon.png');
  Directory folder(String name) =>
      Directory(p.join(capture.root.path, name))..createSync();

  GameProjectRecord link({Directory? destination, String? root}) =>
      core.saveGameProject(
        project,
        gameFolder: (destination ?? game).path,
        exportRoot: root,
        expectedRevision: core.getGameProject(project)?.link.revision,
      );

  Future<AssetWeave> connect({Channel channel = Channel.app}) async {
    final result = await AssetWeave.open(
      ref,
      channel: channel,
      clock: () => captureTime,
    );
    addTearDown(result.close);
    return result;
  }

  Database openCatalog() {
    final db = sqlite3.open(p.join(ref.path, 'catalog.sqlite'));
    addTearDown(db.close);
    return db;
  }

  Future<CandidateRecord> artwork(
    List<String> names, {
    String? slotId,
    AssetRecord? asset,
    List<int>? raw,
    String? typeHint,
  }) async {
    final operation = ++_operation;
    final sources = [
      for (final (index, name) in names.indexed)
        FileSource(
          (capture.file(
            'source-$operation-$index',
          )..writeAsBytesSync(raw ?? original(name))).path,
          sourceName: name,
          mediaType: typeHint,
        ),
    ];
    final receipt = await core.captureFiles(
      capture.input(
        operation: operation,
        owner: asset,
        slotId: slotId ?? slot,
        kind: names.length > 1
            ? 'png-sequence'
            : raw == null
            ? 'still'
            : 'opaque',
        sources: sources,
      ),
    );
    return core.getCandidate(receipt.artifact!.candidateId!);
  }

  Future<SelectionResult> select(
    CandidateRecord? candidate, {
    String? slotId,
    AssetWeave? on,
  }) async {
    final owner = on ?? core;
    final target = slotId ?? candidate?.slotId ?? slot;
    return await owner.selectCandidate(
      target,
      SelectCandidateInput(
        expectedSlotRevision: owner.getSlotDecision(target).slot.revision,
        nextCandidateId: candidate?.id,
        expectedCandidateRevision: candidate?.revision,
      ),
    );
  }
}
