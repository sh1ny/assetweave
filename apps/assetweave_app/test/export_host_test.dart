import 'dart:io';

import 'package:assetweave_app/src/core_host.dart';
import 'package:assetweave_app/src/decision_commands.dart';
import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter_test/flutter_test.dart';

final _now = DateTime.utc(2026, 12, 9);
const _original = [13, 78, 42];
const _next = [2, 1, 0, 3];
const _unknown = 'a4d39dfd-b882-4fc6-820e-6f97a22f213e';

final class _Fixture {
  _Fixture(
    this.home,
    this.game,
    this.ref,
    this.writer,
    this.project,
    this.asset,
    this.slot,
  );
  final Directory home;
  final Directory game;
  final LibraryRef ref;
  final AssetWeave writer;
  final ProjectRecord project;
  final AssetRecord asset;
  final SlotRecord slot;
  int _operation = 0;
  File get icon => File.fromUri(game.uri.resolve('art/gear/icon.bin'));

  static Future<_Fixture> open({bool connected = true}) async {
    final directory = await Directory.systemTemp.createTemp(
      'assetweave-export-host-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final ref = LibraryRef(directory.uri.resolve('library').toFilePath());
    final game = Directory.fromUri(directory.uri.resolve('game/'))
      ..createSync();
    File.fromUri(game.uri.resolve('project.godot')).writeAsStringSync(
      'config_version=5\n[application]\nconfig/name="Harbor"\n',
    );
    final writer = await AssetWeave.open(
      ref,
      channel: Channel.app,
      clock: () => _now,
    );
    addTearDown(writer.close);
    final project = writer.createProject(CreateProjectInput(name: 'Harbor'));
    final asset = writer.createAsset(
      project.id,
      CreateCatalogInput(name: 'Gear'),
    );
    final slot = writer.createSlot(asset.id, CreateCatalogInput(name: 'Icon'));
    final fixture = _Fixture(
      directory,
      game,
      ref,
      writer,
      project,
      asset,
      slot,
    );
    if (connected) fixture.link();
    return fixture;
  }

  GameProjectRecord link() =>
      writer.saveGameProject(project.id, gameFolder: game.path);
  AssetRecord assetIn(String project, String name) =>
      writer.createAsset(project, CreateCatalogInput(name: name));
  SlotRecord slotIn(AssetRecord asset, String name) =>
      writer.createSlot(asset.id, CreateCatalogInput(name: name));
  Future<IsolateCoreHost> host() async {
    final host = await IsolateCoreHost.open(ref: ref, fixedTime: _now);
    addTearDown(host.close);
    return host;
  }

  Future<CandidateRecord> capture(
    List<int> bytes, {
    AssetRecord? asset,
    SlotRecord? slot,
  }) async {
    final owner = asset ?? this.asset;
    final target = slot ?? this.slot;
    final number = (++_operation).toString().padLeft(12, '0');
    final file = File.fromUri(home.uri.resolve('source-$number'))
      ..writeAsBytesSync(bytes);
    final captured = await writer.captureFiles(
      CaptureInput(
        operationId: 'aa5bd1a2-c48c-4121-be50-$number',
        projectId: owner.projectId,
        assetId: owner.id,
        slotId: target.id,
        kind: 'opaque',
        name: 'Draft $number',
        sources: [FileSource(file.path)],
      ),
    );
    return writer.getCandidate(captured.artifact!.candidateId!);
  }

  SelectCandidate selection(String slot, CandidateRecord? candidate) =>
      SelectCandidate(
        slot,
        SelectCandidateInput(
          expectedSlotRevision: writer.getSlotDecision(slot).slot.revision,
          nextCandidateId: candidate?.id,
          expectedCandidateRevision: candidate?.revision,
        ),
      );
}

Matcher _error(AssetWeaveErrorCode code) =>
    throwsA(isA<AssetWeaveError>().having((e) => e.code, 'code', code));

void main() {
  test('Large files: Do not grant blind overwrite consent', () async {
    final f = await _Fixture.open();
    final host = await f.host();
    final first = await f.capture(_original);
    final second = await f.capture(_next);
    await host.decision(f.selection(f.slot.id, first));
    const cap = 32 << 20;
    final file = f.icon.openSync(mode: FileMode.write);
    try {
      file.truncateSync(cap + 1);
    } finally {
      file.closeSync();
    }
    final blocked = await host.decision(f.selection(f.slot.id, second));
    expect(blocked.export!.status.wireName, 'blocked-modified');
    final before = f.writer.watermark;
    expect(await host.decision(ReadModifiedExportPreview(f.slot.id)), isNull);
    expect(f.icon.lengthSync(), cap + 1);
    final shorter = f.icon.openSync(mode: FileMode.append);
    try {
      shorter.truncateSync(cap);
    } finally {
      shorter.closeSync();
    }
    final shown = await host.decision(ReadModifiedExportPreview(f.slot.id));
    expect(shown?.bytes.length, cap);
    expect(f.writer.watermark, before);
  }, skip: !Platform.isWindows);

  test(
    'reads blocked bytes through the app isolate without catalog writes',
    () async {
      final f = await _Fixture.open();
      final host = await f.host();
      final first = await f.capture(_original);
      final second = await f.capture(_next);
      await host.decision(f.selection(f.slot.id, first));
      final edited = <int>[12, 34, 56, 78, 90];
      f.icon.writeAsBytesSync(edited);
      f.icon.setLastModifiedSync(_now);
      final next = await host.decision(f.selection(f.slot.id, second));
      expect(next.export!.status.wireName, 'blocked-modified');
      final before = f.writer.watermark;
      final preview = (await host.decision(
        ReadModifiedExportPreview(f.slot.id),
      ))!;
      expect(preview.path, 'res://art/gear/icon.bin');
      expect(preview.bytes, orderedEquals(edited));
      expect(preview.byteCount, edited.length);
      expect(preview.modifiedAt, f.icon.lastModifiedSync().toUtc());
      expect(f.writer.watermark, before);
      expect(f.icon.readAsBytesSync(), edited);
      final replaced = await host.decision(
        RetryExport(
          f.slot.id,
          overwriteModified: true,
          confirmation: preview.confirmation,
        ),
      );
      expect(replaced.status.wireName, 'written');
      expect(f.icon.readAsBytesSync(), _next);
      expect(await host.decision(ReadModifiedExportPreview(f.slot.id)), isNull);
    },
    skip: !Platform.isWindows,
  );

  test(
    'returns the written path and retained paths through the app isolate',
    () async {
      final f = await _Fixture.open();
      final host = await f.host();
      final selected = await host.decision(
        f.selection(f.slot.id, await f.capture(_original)),
      );
      final exported = await host.decision(ReadSlotExportStatus(f.slot.id));
      expect(exported.state.wireName, 'in-sync');
      expect(exported.path, 'res://art/gear/icon.bin');
      expect(exported.latestAttempt!.recordedAt, _now.toIso8601String());
      expect(
        exported.latestAttempt!.selectionAuditEventId,
        selected.decision.auditEventId,
      );
      final first = selected.selection.selected!.candidate;
      final kept = await host.decision(
        ReviewCandidate(
          first.id,
          ReviewCandidateInput(
            expectedCandidateRevision: first.revision,
            nextState: CandidateReviewState.rejected,
            expectedSlotRevision: selected.selection.slot.revision,
            disposition: SelectionDisposition.keep,
          ),
        ),
      );
      expect(kept.export, isNull);
      final alternate = await f.capture(_next);
      final replaced = await host.decision(
        ReviewCandidate(
          first.id,
          ReviewCandidateInput(
            expectedCandidateRevision: kept.candidate.revision,
            nextState: CandidateReviewState.rejected,
            expectedSlotRevision: selected.selection.slot.revision,
            disposition: SelectionDisposition.replace,
            replacementCandidateId: alternate.id,
            expectedReplacementCandidateRevision: alternate.revision,
          ),
        ),
      );
      expect(
        replaced.export!.selectionAuditEventId,
        replaced.selectionDecision!.auditEventId,
      );
      expect(f.icon.readAsBytesSync(), _next);
      final cleared = await host.decision(
        ReviewCandidate(
          alternate.id,
          ReviewCandidateInput(
            expectedCandidateRevision: alternate.revision,
            nextState: CandidateReviewState.rejected,
            expectedSlotRevision: replaced.selection!.slot.revision,
            disposition: SelectionDisposition.clear,
          ),
        ),
      );
      expect(cleared.export!.status.wireName, 'kept');
      final clear = await host.decision(ReadSlotExportStatus(f.slot.id));
      expect(clear.state.wireName, 'stale-cleared');
      expect(clear.retainedPaths, ['art/gear/icon.bin']);
      expect(f.icon.readAsBytesSync(), _next);
      final link = f.writer.getGameProject(f.project.id)!.link;
      await host.decision(
        SetGameProjectClearPolicy(
          f.project.id,
          policy: ExportClearPolicy.removeUnmodified,
          expectedRevision: link.revision,
        ),
      );
      expect(
        (await host.decision(RetryExport(f.slot.id))).status.wireName,
        'removed',
      );
      expect(f.icon.existsSync(), isFalse);
    },
    skip: !Platform.isWindows,
  );

  test(
    'summarizes visible assets and computes attention for the whole project',
    () async {
      final f = await _Fixture.open();
      final host = await f.host();
      final other = f.assetIn(f.project.id, 'Elsewhere');
      final hiddenSlot = f.slotIn(other, 'Hidden');
      final failed = f.slotIn(other, 'Unavailable');
      final published = await f.capture(_original);
      await host.decision(f.selection(f.slot.id, published));
      final blocked = await f.capture(
        _original,
        asset: other,
        slot: hiddenSlot,
      );
      await host.decision(f.selection(hiddenSlot.id, blocked));
      final manual = File.fromUri(
        f.game.uri.resolve('art/elsewhere/hidden.bin'),
      );
      manual.writeAsBytesSync(_next);
      await host.decision(RetryExport(hiddenSlot.id));
      f.writer.setCandidateHidden(
        blocked.id,
        expectedRevision: blocked.revision,
        hidden: true,
      );
      final damaged = await f.capture(_original, asset: other, slot: failed);
      File.fromUri(
        Directory(f.ref.path).uri
            .resolve('artwork/${damaged.artifactId}/0000.bin'),
      ).writeAsBytesSync(_next);
      await host.decision(f.selection(failed.id, damaged));
      final result = await host.decision(
        ReadProjectExportSummary(f.project.id, [f.asset.id]),
      );
      expect(result.watermark, f.writer.watermark);
      expect(result.attentionCount, 2);
      expect(result.assets.keys, [f.asset.id]);
      final visible = result.assets[f.asset.id]!;
      expect(
        (
          visible.slotCount,
          visible.selectedCount,
          visible.exportedCount,
          visible.attentionCount,
        ),
        (1, 1, 1, 0),
      );
      final projectOnly = await host.decision(
        ReadProjectExportSummary(f.project.id, []),
      );
      expect(projectOnly.assets, isEmpty);
      expect(projectOnly.attentionCount, 2);
    },
    skip: !Platform.isWindows,
  );

  test('rejects summary inputs outside the page and project scope', () async {
    final f = await _Fixture.open();
    final host = await f.host();
    final other = f.writer.createProject(CreateProjectInput(name: 'Other'));
    final foreign = f.assetIn(other.id, 'Gear');
    final before = f.writer.watermark;
    for (final ids in [
      [f.asset.id, f.asset.id],
      [foreign.id],
      [_unknown],
      List.filled(51, f.asset.id),
    ]) {
      await expectLater(
        host.decision(ReadProjectExportSummary(f.project.id, ids)),
        _error(AssetWeaveErrorCode.invalidRequest),
      );
    }
    expect(f.writer.watermark, before);
  }, skip: !Platform.isWindows);

  test('reads only requested slot states with a common watermark', () async {
    final f = await _Fixture.open();
    final host = await f.host();
    final blank = f.slotIn(f.asset, 'Unused');
    f.slotIn(f.asset, 'Outside request');
    await host.decision(f.selection(f.slot.id, await f.capture(_original)));
    final ids = [f.slot.id, blank.id];
    final before = f.writer.watermark;
    final batch = await host.decision(
      ReadSlotExportStatuses(f.project.id, ids),
    );
    expect(batch.watermark, before);
    expect(batch.slots.keys, unorderedEquals(ids));
    for (final id in ids) {
      expect(
        batch.slots[id]!.toJson(),
        (await host.decision(ReadSlotExportStatus(id))).toJson(),
      );
    }
    final empty = await host.decision(ReadSlotExportStatuses(f.project.id, []));
    expect(empty.slots, isEmpty);
    expect(empty.watermark, before);
    expect(f.writer.watermark, before);
  }, skip: !Platform.isWindows);

  test('rejects oversized duplicate missing and foreign slots', () async {
    final f = await _Fixture.open();
    final host = await f.host();
    final page = [
      f.slot.id,
      for (var index = 1; index < 50; index++)
        f.slotIn(f.asset, 'Frame $index').id,
    ];
    final other = f.writer.createProject(CreateProjectInput(name: 'Other'));
    final foreign = f.slotIn(f.assetIn(other.id, 'Gear'), 'Face');
    final before = f.writer.watermark;
    expect(
      (await host.decision(ReadSlotExportStatuses(f.project.id, page)))
          .slots
          .keys,
      unorderedEquals(page),
    );
    for (final ids in [
      [...page, foreign.id],
      [f.slot.id, f.slot.id],
      [foreign.id],
      [_unknown],
      ['bad-id'],
    ]) {
      await expectLater(
        host.decision(ReadSlotExportStatuses(f.project.id, ids)),
        _error(AssetWeaveErrorCode.invalidRequest),
      );
    }
    await expectLater(
      host.decision(ReadSlotExportStatuses(_unknown, [])),
      _error(AssetWeaveErrorCode.notFound),
    );
    expect(f.writer.watermark, before);
  }, skip: !Platform.isWindows);

  test(
    'hints target formats without claiming a path or requiring a link',
    () async {
      final f = await _Fixture.open();
      final host = await f.host();
      await host.decision(
        SetSlotExportTarget(
          f.slot.id,
          relativePath: 'gear/face.png',
          expectedRevision: 0,
        ),
      );
      final unlinked = f.writer.createProject(
        CreateProjectInput(name: 'Unlinked'),
      );
      final unlinkedAsset = f.assetIn(unlinked.id, 'Unlinked Gear');
      final before = f.writer.watermark;
      final files = f.game
          .listSync(recursive: true)
          .map((entry) => entry.path)
          .toList();
      for (final (format, leaf) in [
        (ExportTargetFormat.png, 'face.png'),
        (ExportTargetFormat.gif, 'face.gif'),
        (ExportTargetFormat.pngSequence, 'face'),
        (ExportTargetFormat.opaque, 'face.bin'),
      ]) {
        final hint = await host.decision(
          ReadDefaultExportTargetHint(
            f.asset.id,
            slotName: 'Ｆａｃｅ',
            format: format,
          ),
        );
        expect((hint.relativePath, hint.needsSlotId), ('gear/$leaf', false));
      }
      final hint = await host.decision(
        ReadDefaultExportTargetHint(
          unlinkedAsset.id,
          slotName: ' Face ',
          format: ExportTargetFormat.png,
        ),
      );
      expect(hint.relativePath, 'unlinked_gear/face.png');
      expect(f.writer.watermark, before);
      expect(
        f.game.listSync(recursive: true).map((entry) => entry.path),
        unorderedEquals(files),
      );
    },
    skip: !Platform.isWindows,
  );

  test('hints ID-dependent and Windows-reserved default names', () async {
    final f = await _Fixture.open(connected: false);
    final host = await f.host();
    final asset = f.assetIn(f.project.id, '人物');
    final unknown = await host.decision(
      ReadDefaultExportTargetHint(
        asset.id,
        slotName: '札',
        format: ExportTargetFormat.gif,
      ),
    );
    expect(
      (unknown.relativePath, unknown.needsSlotId),
      ('asset_${asset.id}/slot_{id}.gif', true),
    );
    final reserved = await host.decision(
      ReadDefaultExportTargetHint(
        asset.id,
        slotName: 'ＣＯＮ',
        format: ExportTargetFormat.png,
      ),
    );
    expect(
      (reserved.relativePath, reserved.needsSlotId),
      ('asset_${asset.id}/_con.png', false),
    );
  }, skip: !Platform.isWindows);

  test('rejects missing assets and invalid prospective slot inputs without writing', () async {
    final f = await _Fixture.open();
    final host = await f.host();
    final before = f.writer.watermark;
    for (final (asset, name, code, field) in [
      (_unknown, 'Face', AssetWeaveErrorCode.notFound, null),
      ('bad-id', 'Face', AssetWeaveErrorCode.invalidRequest, 'assetId'),
      (f.asset.id, ' \t ', AssetWeaveErrorCode.invalidRequest, 'slotName'),
      (f.asset.id, '😀' * 101, AssetWeaveErrorCode.invalidRequest, 'slotName'),
    ]) {
      await expectLater(
        host.decision(
          ReadDefaultExportTargetHint(
            asset,
            slotName: name,
            format: ExportTargetFormat.png,
          ),
        ),
        throwsA(
          isA<AssetWeaveError>()
              .having((error) => error.code, 'code', code)
              .having(
                (error) => error.issues?.firstOrNull?.path,
                'field',
                field,
              ),
        ),
      );
    }
    expect(f.writer.watermark, before);
  }, skip: !Platform.isWindows);

  test(
    'desktop startup publishes pending artwork and close drains the attempt',
    () async {
      final f = await _Fixture.open(connected: false);
      final candidate = await f.capture(_original);
      final selection = await f.writer.selectCandidate(
        f.slot.id,
        f.selection(f.slot.id, candidate).input,
      );
      expect(selection.export, isNull);
      f.link();
      expect(f.icon.existsSync(), isFalse);
      final host = await f.host();
      await host.close();
      expect(f.icon.readAsBytesSync(), _original);
      expect(f.writer.getSlotExportStatus(f.slot.id).state.wireName, 'in-sync');
    },
    skip: !Platform.isWindows,
  );
}
