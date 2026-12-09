@TestOn('windows')
library;

import 'dart:ffi';
import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:win32/win32.dart';

import 'fixtures/capture_fixture.dart';
import 'fixtures/export_fixture.dart';

void main() {
  late ExportFixture f;
  setUp(() async => f = await ExportFixture.open());

  SlotExportTarget target(String? path, {String? slot, int? revision}) {
    final id = slot ?? f.slot;
    return f.core.setSlotExportTarget(
      id,
      relativePath: path,
      expectedRevision: revision ?? f.core.getSlotExportTarget(id).revision,
    );
  }

  SlotRecord another(String name) =>
      f.core.createSlot(f.capture.asset.id, CreateCatalogInput(name: name));
  Matcher conflictsWith(String slot) => throwsA(
    captureError(AssetWeaveErrorCode.conflict).having(
      (error) => error.current,
      'other slot',
      containsPair('slotId', slot),
    ),
  );

  test('reads a default hint and changes and resets guarded targets', () {
    final before = f.core.getSlotExportTarget(f.slot);
    expect((before.relativePath, before.revision), ('gear/icon.png', 0));
    final custom = target(r'sprites\face.png', revision: 0);
    expect((custom.relativePath, custom.revision), ('sprites/face.png', 1));
    final reset = target(null, revision: 1);
    expect((reset.relativePath, reset.revision), ('gear/icon.png', 2));
    expect(
      f.core.getSlotDecision(f.slot).slot.toJson(),
      f.capture.slot.toJson(),
    );
    expect(f.game.listSync(), isEmpty);
  });

  test('reserves default formats and suffixes at revision one', () async {
    final blocker = another('Blocker');
    target('gear/icon.png', slot: blocker.id);
    final pngCandidate = await f.artwork([png]);
    expect((await f.select(pngCandidate)).export!.status.wireName, 'written');
    expect(f.file('art/gear/icon_2.png').readAsBytesSync(), original(png));
    final first = f.core.getSlotExportTarget(f.slot);
    expect((first.relativePath, first.revision), ('gear/icon_2.png', 1));
    expect(
      () => target('some.png', revision: 0),
      throwsA(captureError(AssetWeaveErrorCode.conflict)),
    );
    final anim = another('Animation');
    final allowed = another('Opaque');
    final fallback = another('Fallback');
    await f.select(await f.artwork([gif], slotId: anim.id));
    await f.select(
      await f.artwork(['ref.JPG'], slotId: allowed.id, raw: [1, 2, 3]),
    );
    await f.select(
      await f.artwork(['ref.html'], slotId: fallback.id, raw: [1, 3, 5]),
    );
    expect(f.file('art/gear/animation.gif').readAsBytesSync(), original(gif));
    expect(f.file('art/gear/opaque.jpg').readAsBytesSync(), [1, 2, 3]);
    expect(f.file('art/gear/fallback.bin').readAsBytesSync(), [1, 3, 5]);
  });

  test('keeps the stem and moves unmodified bytes on format change', () async {
    final still = await f.artwork([png]);
    final animation = await f.artwork([gif]);
    await f.select(still);
    final old = f.core.getSlotDecision(f.slot).slot;
    f.core.updateSlot(
      old.id,
      UpdateCatalogInput(expectedRevision: old.revision, name: 'New Face'),
    );
    f.icon.writeAsStringSync('hand edited');
    expect(
      (await f.select(animation)).export!.status.wireName,
      'blocked-modified',
    );
    expect(f.icon.readAsStringSync(), 'hand edited');
    expect(f.file('art/gear/icon.gif').existsSync(), isFalse);
    f.icon.writeAsBytesSync(original(png));
    expect((await f.core.retryExport(f.slot)).status.wireName, 'written');
    expect(f.icon.existsSync(), isFalse);
    expect(f.file('art/gear/icon.gif').readAsBytesSync(), original(gif));
    expect(target(null).relativePath, 'gear/new_face.gif');
    expect(f.core.getSlotDecision(f.slot).selected?.candidate.id, animation.id);
  });

  test('refuses a format collision without changing files or stem', () async {
    await f.select(await f.artwork([png]));
    final blocker = another('Another');
    target('gear/icon.gif', slot: blocker.id);
    final conflict = await f.select(await f.artwork([gif]));
    expect(conflict.export!.status.wireName, 'failed');
    expect(conflict.export!.conflictingSlotId, blocker.id);
    expect(f.icon.readAsBytesSync(), original(png));
    expect(f.file('art/gear/icon.gif').existsSync(), isFalse);
    expect(f.file('art/gear/icon_2.gif').existsSync(), isFalse);
    expect((await f.select(null)).export!.status, ExportAttemptStatus.kept);
    expect(f.core.getSlotExportTarget(f.slot).relativePath, 'gear/icon.png');
    expect(f.icon.readAsBytesSync(), original(png));
  });

  test('an ancestor claim cannot be escaped by a default suffix', () async {
    final blocker = another('Blocker');
    target('gear', slot: blocker.id);
    final selection = await f.select(await f.artwork([png]));
    expect(selection.export!.status, ExportAttemptStatus.failed);
    expect(selection.export!.conflictingSlotId, blocker.id);
    expect(f.core.getSlotExportTarget(f.slot).revision, 0);
    expect(() => target(null), conflictsWith(blocker.id));
    expect(f.game.listSync(), isEmpty);
  });

  test('retains the claimed default extension after clearing a GIF', () async {
    await f.select(await f.artwork([gif]));
    expect((await f.select(null)).export!.status, ExportAttemptStatus.kept);
    expect(f.core.getSlotExportTarget(f.slot).relativePath, 'gear/icon.gif');
    expect(
      f.core.getSlotExportStatus(f.slot).target.relativePath,
      'gear/icon.gif',
    );
    final other = another('Other');
    expect(
      () => target('gear/icon.gif', slot: other.id),
      conflictsWith(f.slot),
    );
    expect(
      target('gear/icon.png', slot: other.id).relativePath,
      'gear/icon.png',
    );
  });

  for (final custom in [false, true]) {
    final mode = custom ? 'custom' : 'default';
    test('keeps the $mode sequence folder reserved after clearing', () async {
      if (custom) target('sprites/face.png');
      final folder = custom ? 'sprites/face' : 'gear/icon';
      final sequence = await f.artwork(frames.take(2).toList());
      expect(
        (await f.select(sequence)).export!.status,
        ExportAttemptStatus.written,
      );
      expect((await f.select(null)).export!.status, ExportAttemptStatus.kept);
      expect(
        (await f.core.retryExport(f.slot)).status,
        ExportAttemptStatus.kept,
      );
      final status = f.core.getSlotExportStatus(f.slot);
      expect(status.path, 'art/$folder');
      expect(
        f.core.getSlotExportTarget(f.slot).relativePath,
        custom ? 'sprites/face.png' : folder,
      );
      final other = another('Other');
      expect(
        () => target('$folder/0005.png', slot: other.id),
        conflictsWith(f.slot),
      );
      if (!custom) {
        expect(
          target('$folder.png', slot: other.id).relativePath,
          '$folder.png',
        );
      }
      expect(
        f.file('art/$folder/0001.png').readAsBytesSync(),
        original(frames[1]),
      );
    });
  }

  test('derives safe paths from empty and reserved slugs', () async {
    final asset = f.core.createAsset(f.project, CreateCatalogInput(name: '人物'));
    final slot = f.core.createSlot(asset.id, CreateCatalogInput(name: 'ＣＯＮ'));
    await f.select(await f.artwork([png], slotId: slot.id, asset: asset));
    expect(
      f.file('art/asset_${asset.id}/_con.png').readAsBytesSync(),
      original(png),
    );
  });

  test('places default sequence frames in ordinal order', () async {
    await f.select(await f.artwork(frames.take(3).toList()));
    final output = Directory(f.file('art/gear/icon').path);
    expect(output.listSync().map((e) => p.basename(e.path)).toList()..sort(), [
      '0000.png',
      '0001.png',
      '0002.png',
    ]);
    for (final (ordinal, name) in frames.take(3).indexed) {
      expect(
        f.file('art/gear/icon/000$ordinal.png').readAsBytesSync(),
        original(name),
      );
    }
  });

  test('refuses unsafe paths and stale target revisions', () {
    final initial = target('safe.png');
    final outside = f.folder('Outside');
    final junction = Directory(f.file('art/junction').path);
    junction.parent.createSync(recursive: true);
    final linked = Process.runSync('cmd.exe', [
      '/d',
      '/c',
      'mklink',
      '/J',
      junction.path,
      outside.path,
    ]);
    expect(linked.exitCode, 0, reason: '${linked.stderr}');
    addTearDown(junction.deleteSync);
    final before = f.core.watermark;
    for (final unsafe in [
      r'C:\a.png',
      '/a.png',
      r'D:a.png',
      '../a.png',
      'x/../../a.png',
      'CON.png',
      'name. ',
      'x.png:meta',
      'junction/out.png',
      '.godot/out.png',
      'part.aw-BAK/out.png',
      'x.IMPORT',
      'x.AW-tMp',
    ]) {
      expect(
        () => target(unsafe),
        throwsA(captureError(AssetWeaveErrorCode.invalidRequest)),
        reason: unsafe,
      );
    }
    expect(
      () => target('x.png', revision: 0),
      throwsA(captureError(AssetWeaveErrorCode.conflict)),
    );
    expect(f.core.getSlotExportTarget(f.slot).toJson(), initial.toJson());
    expect(f.core.watermark, before);
    expect(outside.listSync(), isEmpty);
  });

  test('refuses nested case and sequence ownership collisions', () async {
    final seq = await f.artwork(frames.take(2).toList());
    await f.select(seq);
    final sibling = another('Sibling');
    expect(
      () => target('GEAR/ICON/0002.PNG', slot: sibling.id),
      conflictsWith(f.slot),
    );
    expect(() => target('gear', slot: sibling.id), conflictsWith(f.slot));
    expect(
      target('gear/icons/face.png', slot: sibling.id).relativePath,
      'gear/icons/face.png',
    );
    final nestedProject = f.core.createProject(
      CreateProjectInput(name: 'Nested'),
    );
    final nested = Directory(f.file('art/gear').path);
    f.core.saveGameProject(
      nestedProject.id,
      gameFolder: nested.path,
      exportRoot: 'icon',
    );
    final asset = f.core.createAsset(
      nestedProject.id,
      CreateCatalogInput(name: 'Gear'),
    );
    final slot = f.core.createSlot(asset.id, CreateCatalogInput(name: 'Face'));
    expect(() => target('other.png', slot: slot.id), conflictsWith(f.slot));
  });

  test(
    'classifies canonical custom targets and previews a blocked edit',
    () async {
      final directory = Directory(f.file('art/Étage').path)
        ..createSync(recursive: true);
      final customPath = 'Étage/face.png';
      expect(target('étage/face.png').relativePath, customPath);
      final selected = await f.select(await f.artwork([png]));
      expect(selected.export!.status, ExportAttemptStatus.written);
      expect(f.core.getSlotExportStatus(f.slot).state, ExportState.inSync);
      final written = File(p.join(directory.path, 'face.png'));
      written.writeAsStringSync('edited artwork');
      expect(
        (await f.core.retryExport(f.slot)).status,
        ExportAttemptStatus.blockedModified,
      );
      expect(
        f.core.getSlotExportStatus(f.slot).state,
        ExportState.blockedModified,
      );
      final preview = (await f.core.readModifiedExportPreview(f.slot))!;
      expect(preview.path, 'art/$customPath');
      expect(String.fromCharCodes(preview.bytes), 'edited artwork');
    },
  );

  test('refuses a canonicalized short path alias', () async {
    final other = another('Other');
    final directory = Directory(f.file('art/Long Artwork Folder').path)
      ..createSync(recursive: true);
    target('Long Artwork Folder/face.png');
    final alternate = using((arena) {
      final buffer = arena<Uint16>(32768).cast<Utf16>();
      final result = GetShortPathName(
        PCWSTR(directory.path.toNativeUtf16(allocator: arena)),
        PWSTR(buffer),
        32768,
      );
      if (result.value == 0 || result.value >= 32768) return null;
      return p.basename(buffer.toDartString());
    });
    if (alternate == null || alternate.toLowerCase() == 'long artwork folder') {
      markTestSkipped('The test volume does not assign Windows short names.');
      return;
    }
    expect(
      () => target('$alternate/FACE.PNG', slot: other.id),
      conflictsWith(f.slot),
    );
    final same = target('$alternate/face.png');
    expect(same.relativePath, 'Long Artwork Folder/face.png');
    expect(
      (await f.select(await f.artwork([png]))).export!.status,
      ExportAttemptStatus.written,
    );
    expect(f.core.getSlotExportStatus(f.slot).state, ExportState.inSync);
  });

  test('releases old paths only after their owner cleans them up', () async {
    await f.select(await f.artwork([png]));
    target('moved.png');
    final other = another('Other');
    expect(
      () => target('gear/icon.png', slot: other.id),
      conflictsWith(f.slot),
    );
    await f.core.retryExport(f.slot);
    target('gear/icon.png', slot: other.id);
    await f.select(await f.artwork([otherPng], slotId: other.id));
    await f.core.retryExport(f.slot);
    expect(f.icon.readAsBytesSync(), original(otherPng));
  });

  test(
    'cleans up paths within the same folder and leaves a former folder alone',
    () async {
      await f.select(await f.artwork([png]));
      f.link(root: 'assets');
      final nestedProject = f.core.createProject(
        CreateProjectInput(name: 'Old root'),
      );
      f.core.saveGameProject(
        nestedProject.id,
        gameFolder: Directory(f.file('art').path).path,
        exportRoot: 'gear',
      );
      final nestedAsset = f.core.createAsset(
        nestedProject.id,
        CreateCatalogInput(name: 'Gear'),
      );
      final nestedSlot = f.core.createSlot(
        nestedAsset.id,
        CreateCatalogInput(name: 'Icon'),
      );
      expect(
        () => target('icon.png', slot: nestedSlot.id),
        conflictsWith(f.slot),
      );
      await f.core.retryExport(f.slot);
      expect(f.icon.existsSync(), isFalse);
      expect(f.file('assets/gear/icon.png').readAsBytesSync(), original(png));
      expect(target('icon.png', slot: nestedSlot.id).relativePath, 'icon.png');
      final moved = f.folder('Moved');
      f.link(destination: moved);
      await f.core.retryExport(f.slot);
      expect(f.file('assets/gear/icon.png').readAsBytesSync(), original(png));
      expect(
        File(p.join(moved.path, 'assets', 'gear', 'icon.png'))
            .readAsBytesSync(),
        original(png),
      );
    },
  );

  test('stays current after changing target mode at the same path', () async {
    await f.select(await f.artwork([png]));
    final before = f.core
        .getSlotExportStatus(f.slot)
        .latestAttempt!
        .auditEventId;
    target('gear/icon.png');
    final after = f.core.getSlotExportStatus(f.slot);
    expect(after.state.wireName, 'in-sync');
    expect(after.latestAttempt!.auditEventId, before);
    expect(f.icon.readAsBytesSync(), original(png));
  });

  test('does not adopt files across game-folder epochs', () async {
    await f.select(await f.artwork([png]));
    final other = f.folder('Other');
    final edited = File(p.join(other.path, 'art', 'gear', 'icon.png'))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('Other project edit');
    f.link(destination: other);
    expect(
      (await f.core.retryExport(f.slot)).status.wireName,
      'blocked-modified',
    );
    expect(f.icon.readAsBytesSync(), original(png));
    expect(edited.readAsStringSync(), 'Other project edit');
  });

  test('does not delete identical files another slot owns on return', () async {
    await f.select(await f.artwork([png]));
    f.link(destination: f.folder('Moved'));
    final second = f.core.createProject(CreateProjectInput(name: 'Nested'));
    f.core.saveGameProject(
      second.id,
      gameFolder: Directory(f.file('art').path).path,
      exportRoot: 'gear',
    );
    final asset = f.core.createAsset(
      second.id,
      CreateCatalogInput(name: 'Other'),
    );
    final slot = f.core.createSlot(asset.id, CreateCatalogInput(name: 'Icon'));
    final candidate = await f.artwork([png], slotId: slot.id, asset: asset);
    target('icon.png', slot: slot.id);
    f.icon.deleteSync();
    await f.select(candidate);
    f.link(destination: f.game);
    f.core.setGameProjectClearPolicy(
      f.project,
      policy: ExportClearPolicy.removeUnmodified,
      expectedRevision: f.core.getGameProject(f.project)!.link.revision,
    );
    await f.select(null);
    expect(f.icon.readAsBytesSync(), original(png));
    expect(f.core.getSlotExportStatus(slot.id).state.wireName, 'in-sync');
  });
}
