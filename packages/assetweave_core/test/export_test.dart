@TestOn('windows')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_core/src/export/windows_export_fs.dart';
import 'package:assetweave_core/src/windows_library_probe.dart'
    show windowsNativePath;
import 'package:crypto/crypto.dart';
import 'package:ffi/ffi.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';
import 'package:win32/win32.dart';

import 'fixtures/capture_fixture.dart';
import 'fixtures/export_fixture.dart';

class _MeteredWrites extends WindowsExportFs {
  const _MeteredWrites(this.report, {this.fail = false});
  final SendPort report;
  final bool fail;

  @override
  void stageMember(
    void Function(void Function(Uint8List, int)) copy,
    void Function(Uint8List, int) write,
  ) {
    var total = 0, largest = 0, active = 0, peak = 0;
    try {
      copy((bytes, count) {
        active++;
        if (active > peak) peak = active;
        if (bytes.length > largest) largest = bytes.length;
        if (fail && total > 0) {
          throw const FileSystemException(
            'Write failed',
            '',
            OSError('Disk full', ERROR_DISK_FULL),
          );
        }
        write(bytes, count);
        total += count;
        active--;
      });
    } finally {
      report.send((total, largest, peak));
    }
  }
}

class _UnsupportedReplacement extends WindowsExportFs {
  const _UnsupportedReplacement();
  @override
  bool supportsReplacement(PinnedExportFile file) => false;
}

HANDLE _writer(File file) => using((arena) {
  final open = CreateFile(
    windowsNativePath(file.path, arena),
    GENERIC_WRITE,
    FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
    null,
    OPEN_EXISTING,
    FILE_FLAG_OPEN_REPARSE_POINT,
    null,
  );
  expect(
    open.value.isValid,
    isTrue,
    reason: 'Write handle unavailable: ${open.error}',
  );
  return open.value;
});

void main() {
  late ExportFixture f;
  setUp(() async => f = await ExportFixture.open());

  Iterable<Row> attempts() => f.openCatalog().select(
    'SELECT * FROM exports WHERE slot_id = ? ORDER BY audit_event_id',
    [f.slot],
  );
  Matcher error(AssetWeaveErrorCode code) => throwsA(captureError(code));

  Win32Result<bool> failed(WIN32_ERROR reason) =>
      Win32Result(value: false, error: reason);

  group('backup folder', () {
    late ExportPathScope scope;
    late Directory backup;
    late String id;
    late List<HANDLE> handles;

    setUp(() {
      scope = ExportPathScope(f.game.resolveSymbolicLinksSync());
      addTearDown(scope.close);
      id = scope.createBackupDirectory('backup');
      backup = Directory(f.file('backup').path);
      handles = [];
    });

    /// Fails once for each of [reasons], then asks Windows.
    void remove(List<WIN32_ERROR> reasons) => scope.removeBackupDirectory(
      'backup',
      id,
      setInformation: (handle, kind, data, size) {
        handles.add(handle);
        return reasons.isEmpty
            ? SetFileInformationByHandle(handle, kind, data, size)
            : failed(reasons.removeAt(0));
      },
    );

    test('keeps a backup folder that holds a file when the reason is lost', () {
      final kept = f.file('backup/kept.png')..writeAsStringSync('kept');
      remove([ERROR_SUCCESS, ERROR_DIR_NOT_EMPTY]);
      expect(handles, hasLength(2));
      expect(handles.first, handles.last);
      expect(kept.readAsStringSync(), 'kept');
    });

    test('removes an empty backup folder on the second try', () {
      remove([ERROR_SUCCESS]);
      expect(handles, hasLength(2));
      expect(handles.first, handles.last);
      expect(backup.existsSync(), isFalse);
    });

    test('reports a backup folder that cannot be removed', () {
      for (final (reasons, calls) in [
        ([ERROR_SUCCESS, ERROR_SUCCESS], 2),
        ([ERROR_ACCESS_DENIED], 1),
      ]) {
        handles.clear();
        expect(() => remove(reasons), throwsA(isA<FileSystemException>()));
        expect(handles, hasLength(calls));
        expect(backup.existsSync(), isTrue);
      }
    });
  });

  test('deletes a file with one call even when the reason is lost', () {
    final file = f.file('icon.png')..writeAsStringSync('kept');
    final scope = ExportPathScope(f.game.resolveSymbolicLinksSync());
    addTearDown(scope.close);
    final pinned = scope.openFile('icon.png')!;
    addTearDown(pinned.close);
    var calls = 0;
    expect(
      () => pinned.delete(
        setInformation: (_, _, _, _) {
          calls++;
          return failed(ERROR_SUCCESS);
        },
      ),
      throwsA(isA<FileSystemException>()),
    );
    expect(calls, 1);
    expect(file.existsSync(), isTrue);
  });

  group('new folder', () {
    late Directory folder;
    late int calls;

    setUp(() {
      folder = Directory(f.file('art').path);
      calls = 0;
    });

    void create(WIN32_ERROR reason, {bool exclusive = false}) =>
        createExportDirectory(
          folder.path,
          exclusive: exclusive,
          createDirectory: (_, _) {
            calls++;
            return failed(reason);
          },
        );

    test('accepts a shared folder when the reason is lost', () {
      void refuses() {
        create(ERROR_SUCCESS);
        final scope = ExportPathScope(f.game.resolveSymbolicLinksSync());
        try {
          expect(
            () => scope.stage('art/icon.png', (_) {}),
            throwsA(isA<UnsafeExportEntry>()),
          );
        } finally {
          scope.close();
        }
      }

      folder.createSync();
      create(ERROR_SUCCESS);
      expect(calls, 1);
      folder.deleteSync();
      final file = File(folder.path)..writeAsStringSync('not a folder');
      refuses();
      expect(file.readAsStringSync(), 'not a folder');
      file.deleteSync();
      final made = Process.runSync('cmd.exe', [
        '/d',
        '/c',
        'mklink',
        '/J',
        folder.path,
        f.folder('Elsewhere').path,
      ]);
      expect(made.exitCode, 0, reason: '${made.stderr}');
      addTearDown(folder.deleteSync);
      refuses();
    });

    test('reports a folder that cannot be created', () {
      final reported = throwsA(isA<FileSystemException>());
      expect(() => create(ERROR_SUCCESS), reported);
      expect(calls, 1);
      expect(folder.existsSync(), isFalse);
      folder.createSync();
      expect(() => create(ERROR_ACCESS_DENIED), reported);
      expect(() => create(ERROR_SUCCESS, exclusive: true), reported);
      expect(() => create(ERROR_ALREADY_EXISTS, exclusive: true), reported);
      expect(calls, 4);
    });
  });

  test('returns a failed export with the durable selection audit', () async {
    final candidate = await f.artwork([png]);
    f.game.deleteSync();
    final selected = await f.select(candidate);
    expect(selected.export!.status.wireName, 'failed');
    expect(
      selected.export!.selectionAuditEventId,
      selected.decision.auditEventId,
    );
    final reopened = await f.connect();
    expect(
      reopened.slotSelectionHistory(f.slot).items.single.id,
      selected.decision.id,
    );
    expect(
      reopened.getSlotDecision(f.slot).selected?.candidate.id,
      candidate.id,
    );
  });

  test(
    'publishes and atomically replaces exact originals and audits hashes',
    () async {
      final first = await f.artwork([png]);
      final second = await f.artwork([otherPng]);
      expect((await f.select(first)).export!.status.wireName, 'written');
      expect(f.icon.readAsBytesSync(), original(png));
      final sidecar = f.file('art/gear/icon.png.import')
        ..writeAsStringSync('Godot generated');
      final selection = await f.select(second);
      expect(selection.export!.status.wireName, 'written');
      expect(f.icon.readAsBytesSync(), original(otherPng));
      expect(sidecar.readAsStringSync(), 'Godot generated');
      final row = attempts().last;
      final bytes = original(otherPng);
      final members = [
        {
          'path': 'art/gear/icon.png',
          'byteCount': bytes.length,
          'sha256': sha256.convert(bytes).toString(),
        },
      ];
      expect(
        (
          row['candidate_id'],
          row['artifact_id'],
          row['status'],
          row['selection_audit_event_id'],
          row['recorded_at'],
        ),
        (
          second.id,
          second.artifactId,
          'written',
          selection.decision.auditEventId,
          captureTime.toIso8601String(),
        ),
      );
      expect(jsonDecode(row['files_json'] as String), members);
      expect(jsonDecode(row['planned_json'] as String), members);
    },
  );

  const model = [1, 2, 3, 4];
  const bin = 'art/gear/icon.bin';
  const glb = 'art/gear/icon.glb';

  void expectOriginal(String path, List<int> bytes) {
    final row = attempts().last;
    expect(jsonDecode(row['files_json'] as String), [
      {
        'path': path,
        'byteCount': bytes.length,
        'sha256': sha256.convert(bytes).toString(),
      },
    ]);
    expect(f.file(path).readAsBytesSync(), bytes);
  }

  Future<void> exportAs(
    String name,
    String extension, {
    List<int> bytes = model,
    String? type,
    GameEngine engine = GameEngine.generic,
  }) async {
    final candidate = await f.artwork([name], raw: bytes, typeHint: type);
    final result = (await f.select(candidate)).export!;
    final path = 'art/gear/icon.$extension';
    final display = engine == GameEngine.godot ? 'res://$path' : path;
    expect(result.path, display, reason: name);
    expectOriginal(path, bytes);
  }

  Future<CandidateRecord> largeSelection(int operation, int count) async {
    final sources = <FileSource>[];
    for (var index = 0; index < count; index++) {
      final file = f.capture.file(
        'source-$index.bin',
        'item $operation-$index',
      );
      final handle = file.openSync(mode: FileMode.append);
      try {
        handle.truncateSync((128 << 20) ~/ count);
      } finally {
        handle.closeSync();
      }
      sources.add(FileSource(file.path));
    }
    final receipt = await f.core.captureFiles(
      f.capture.input(
        operation: operation,
        slotId: f.slot,
        sources: sources,
        kind: count == 1 ? 'opaque' : 'png-sequence',
      ),
    );
    return f.core.getCandidate(receipt.artifact!.candidateId!);
  }

  test('Large files: Replace an unmodified large selection', () async {
    final reports = ReceivePort();
    addTearDown(reports.close);
    final measurements = reports.take(6).toList();
    Future<AssetWeave> metered(Channel channel) async {
      final owner = await AssetWeave.open(
        f.ref,
        channel: channel,
        clock: () => captureTime,
        exportFileSystem: _MeteredWrites(reports.sendPort),
      );
      addTearDown(owner.close);
      return owner;
    }

    final app = await metered(Channel.app);
    final agent = await metered(Channel.agent);
    for (final count in [1, 2]) {
      final first = await largeSelection(10 * count, count);
      final second = await largeSelection(10 * count + 1, count);
      for (final candidate in [first, second]) {
        final owner = candidate == first ? app : agent;
        final result = await owner.selectCandidate(
          f.slot,
          SelectCandidateInput(
            expectedSlotRevision: owner.getSlotDecision(f.slot).slot.revision,
            nextCandidateId: candidate.id,
            expectedCandidateRevision: candidate.revision,
            instruction: owner == agent ? 'Replace the selected artwork' : null,
          ),
        );
        expect(result.export!.status.wireName, 'written');
        final members = owner.readRecordedArtwork(candidate.artifactId).members;
        for (final member in members) {
          final target = f.file(
            count == 1 ? bin : 'art/gear/icon/000${member.ordinal}.png',
          );
          expect(target.lengthSync(), member.byteCount);
          expect(
            (await sha256.bind(target.openRead()).single).toString(),
            member.sha256,
          );
        }
      }
    }
    expect(await measurements, [
      for (final count in [1, 1, 2, 2, 2, 2])
        ((128 << 20) ~/ count, 64 << 10, 1),
    ]);
  }, timeout: captureHangGuard);

  test('Large files: Stop a failed write', () async {
    final first = await f.artwork(['old.bin'], raw: model);
    final next = await f.artwork([
      'new.bin',
    ], raw: List.filled((2 << 16) + 1, 42));
    await f.select(first);
    final reports = ReceivePort();
    addTearDown(reports.close);
    final filling = await AssetWeave.open(
      f.ref,
      channel: Channel.app,
      clock: () => captureTime,
      exportFileSystem: _MeteredWrites(reports.sendPort, fail: true),
    );
    addTearDown(filling.close);
    final failed = await f.select(next, on: filling);
    expect(failed.export!.status.wireName, 'failed');
    expect(await reports.first, (64 << 10, 64 << 10, 1));
    expect(f.core.getSlotDecision(f.slot).selected?.candidate.id, next.id);
    expect(f.file(bin).readAsBytesSync(), model);
    expect(attempts().last['status'], 'failed');
    final source = f.capture.published(next.artifactId);
    final handle = source.openSync(mode: FileMode.append);
    try {
      handle.setPositionSync(handle.lengthSync() - 1);
      handle.writeByteSync(99);
    } finally {
      handle.closeSync();
    }
    expect((await f.core.retryExport(f.slot)).status.wireName, 'failed');
    expect(f.core.getSlotDecision(f.slot).selected?.candidate.id, next.id);
    expect(f.file(bin).readAsBytesSync(), model);
    expect(attempts().last['status'], 'failed');
    source.writeAsBytesSync(List.filled((2 << 16) + 1, 42));
    expect((await f.core.retryExport(f.slot)).status.wireName, 'written');
    expect(f.file(bin).readAsBytesSync(), List.filled((2 << 16) + 1, 42));
    expect(attempts().last['status'], 'written');
  });

  test('exports known model suffixes to both folder types', () async {
    for (final engine in [GameEngine.generic, GameEngine.godot]) {
      if (engine == GameEngine.godot) {
        f.file('project.godot').writeAsStringSync('config_version=5\n');
      }
      expect(f.link().engine, engine);
      for (final ext in [
        'glb',
        'gltf',
        'fbx',
        'blend',
        'obj',
        'dae',
        'stl',
        'ply',
      ]) {
        await exportAs(
          'crate.v2.${ext.toUpperCase()}',
          ext,
          type: 'image/png',
          engine: engine,
        );
      }
    }
  }, timeout: captureHangGuard);

  test('image signatures beat model names', () async {
    await exportAs('crate.fbx', 'png', bytes: original(png));
    await exportAs('crate.fbx', 'gif', bytes: original(gif));
  });

  test('only the final allowed suffix reaches the target', () async {
    for (final name in [
      'crate',
      '.glb',
      'crate.glb.exe',
      'crate.aw-tmp',
      'crate.import',
      'crate.usdz',
    ]) {
      await exportAs(name, 'bin', type: 'model/gltf-binary');
    }
    for (final ext in ['bmp', 'jpeg', 'jpg', 'tga', 'webp']) {
      await exportAs('crate.glb.$ext', ext);
    }
    await exportAs('crate.exe.GlB', 'glb');
  }, timeout: captureHangGuard);

  test('writes only the original glTF', () async {
    final bytes = utf8.encode(
      '{"asset":{"version":"2.0"},"buffers":[{"uri":"mesh.bin","byteLength":4}],'
      '"images":[{"uri":"texture.png"}]}',
    );
    await exportAs('crate.gltf', 'gltf', bytes: bytes);
    expect(
      f.game
          .listSync(recursive: true)
          .whereType<File>()
          .map((file) => file.path),
      [f.file('art/gear/icon.gltf').path],
    );
  });

  test('keeps an exact custom .bin target on selection and retry', () async {
    f.core.setSlotExportTarget(
      f.slot,
      relativePath: 'Models/Body.bin',
      expectedRevision: 0,
    );
    await f.select(await f.artwork(['crate.glb'], raw: model));
    expectOriginal('art/Models/Body.bin', model);
    expect((await f.core.retryExport(f.slot)).path, 'art/Models/Body.bin');
    expectOriginal('art/Models/Body.bin', model);
  });

  group('earlier model exports', () {
    Future<void> seedBin({bool pending = false}) async {
      final result = (await f.select(
        await f.artwork(['crate.glb'], raw: model),
      )).export!;
      final path = result.path!;
      if (path != bin) f.file(path).renameSync(f.file(bin).path);

      // Recreate the old plan and claims in this test's private catalog.
      // An interrupted export published the file but not its final audit row.
      final db = f.openCatalog();
      final triggers = db.select(
        "SELECT sql FROM sqlite_schema WHERE name IN ('exports_no_update', 'exports_no_delete')",
      );
      db.execute(
        'DROP TRIGGER exports_no_update; DROP TRIGGER exports_no_delete;',
      );
      if (pending) db.execute("DELETE FROM exports WHERE status = 'written'");
      db.execute(
        r'''
        UPDATE exports SET plan_key = json_set(plan_key, '$[0]', ?, '$[1]', 'bin'),
          planned_json = replace(planned_json, ?, ?), files_json = replace(files_json, ?, ?)
        WHERE slot_id = ?
      ''',
        [bin, path, bin, path, bin, f.slot],
      );
      db.execute(
        "UPDATE export_claims SET path = substr(path, 1, length(path) - 3) || 'bin' WHERE slot_id = ?",
        [f.slot],
      );
      for (final row in triggers) {
        db.execute(row['sql'] as String);
      }
    }

    Future<void> startup() =>
        f.core.reconcilePendingExports(stopped: () => false);

    void expectMoved() {
      expectOriginal(glb, model);
      expect(f.file(bin).existsSync(), isFalse);
      expect(f.core.getSlotExportStatus(f.slot).state.wireName, 'in-sync');
    }

    test('startup skips a completed .bin until explicit retry', () async {
      await seedBin();
      final before = f.core.watermark;
      await startup();
      expect(f.core.watermark, before);
      expectOriginal(bin, model);
      expect(f.file(glb).existsSync(), isFalse);
      await f.core.retryExport(f.slot);
      expectMoved();
    });

    test('startup moves an unfinished .bin write', () async {
      await seedBin(pending: true);
      expect(f.core.getSlotExportStatus(f.slot).state.wireName, 'pending');
      await startup();
      expectMoved();
    });

    for (final edited in [bin, glb]) {
      test(
        'blocks a move without changing ownership when $edited differs',
        () async {
          await seedBin();
          final db = f.openCatalog();
          String claim() =>
              db.select('SELECT path FROM export_claims WHERE slot_id = ?', [
                    f.slot,
                  ]).single['path']
                  as String;
          final before = claim();
          f.file(edited).writeAsStringSync('edited');
          final result = await f.core.retryExport(f.slot);
          expect(result.status.wireName, 'blocked-modified');
          expect(result.modifiedPaths, [edited]);
          expect(claim(), before);
          expect(f.file(edited).readAsStringSync(), 'edited');
          if (edited == bin) {
            expect(f.file(glb).existsSync(), isFalse);
            f.file(bin).writeAsBytesSync(model);
          } else {
            expect(f.file(bin).readAsBytesSync(), model);
            f.file(glb).deleteSync();
          }
          await f.core.retryExport(f.slot);
          expectMoved();
        },
      );
    }
  });

  test('shrinks the sequence without touching sidecars', () async {
    await f.select(await f.artwork(frames));
    final import = f.file('art/gear/icon/0005.png.import')
      ..writeAsStringSync('Godot generated');
    final short = frames.skip(1).take(4).toList();
    await f.select(await f.artwork(short));
    for (final (index, name) in short.indexed) {
      expect(
        f.file('art/gear/icon/000$index.png').readAsBytesSync(),
        original(name),
      );
    }
    expect(f.file('art/gear/icon/0004.png').existsSync(), isFalse);
    expect(f.file('art/gear/icon/0005.png').existsSync(), isFalse);
    expect(import.readAsStringSync(), 'Godot generated');
  });

  test('distinguishes an absent link from unreachable folders and damaged originals', () async {
    final unlinked = await ExportFixture.open(connected: false);
    expect(
      (await unlinked.select(await unlinked.artwork([png]))).export,
      isNull,
    );
    expect(
      unlinked.core.getSlotExportStatus(unlinked.slot).state.wireName,
      'not-connected',
    );
    final candidate = await f.artwork([png]);
    f.capture.published(candidate.artifactId).writeAsStringSync('corrupt');
    expect((await f.select(candidate)).export!.status.wireName, 'failed');
    expect(f.icon.existsSync(), isFalse);
    expect(f.core.getSlotDecision(f.slot).selected?.candidate.id, candidate.id);
    f.game.deleteSync(recursive: true);
    expect(f.core.getSlotExportStatus(f.slot).state.wireName, 'failed');
  });

  test('refuses to replace a file held open for writing', () async {
    await f.select(await f.artwork([png]));
    final replacement = await f.artwork([otherPng]);
    final writer = _writer(f.icon);
    try {
      final result = await f.select(replacement);
      expect(result.export!.status.wireName, 'failed');
      expect(f.icon.readAsBytesSync(), original(png));
      expect(
        f.core.getSlotDecision(f.slot).selected?.candidate.id,
        replacement.id,
      );
    } finally {
      CloseHandle(writer);
    }
  });

  test('refuses unsupported replacement before writing intent', () async {
    final scanned = await AssetWeave.open(
      f.ref,
      channel: Channel.app,
      clock: () => captureTime,
      exportFileSystem: const _UnsupportedReplacement(),
    );
    addTearDown(scanned.close);
    final first = await f.artwork([png]);
    expect(
      (await f.select(first, on: scanned)).export!.status.wireName,
      'written',
    );
    final intents = attempts().where((r) => r['status'] == 'writing').length;
    final second = await f.artwork([otherPng]);
    final result = await f.select(second, on: scanned);
    expect(result.export!.status.wireName, 'failed');
    expect(attempts().where((r) => r['status'] == 'writing').length, intents);
    expect(f.icon.readAsBytesSync(), original(png));
    expect(f.core.getSlotDecision(f.slot).selected?.candidate.id, second.id);
  });

  test('blocks edited bytes and rechecks overwrite authority', () async {
    await f.select(await f.artwork([png]));
    final second = await f.artwork([otherPng]);
    f.icon.writeAsStringSync('local drawing');
    final result = await f.select(second);
    expect(result.export!.status.wireName, 'blocked-modified');
    final agent = await f.connect(channel: Channel.agent);
    expect(
      (await agent.retryExport(f.slot)).status.wireName,
      'blocked-modified',
    );
    await expectLater(
      agent.retryExport(f.slot, overwriteModified: true, instruction: '  '),
      error(AssetWeaveErrorCode.missingAuthority),
    );
    await expectLater(
      f.core.retryExport(
        f.slot,
        overwriteModified: true,
        instruction: 'Not an app instruction',
      ),
      error(AssetWeaveErrorCode.invalidRequest),
    );
    expect(f.icon.readAsStringSync(), 'local drawing');
    await expectLater(
      agent.readModifiedExportPreview(f.slot),
      error(AssetWeaveErrorCode.invalidRequest),
    );
    const consent = 'Overwrite the game edit with the selection.';
    final forced = await agent.retryExport(
      f.slot,
      overwriteModified: true,
      instruction: consent,
    );
    expect(forced.status.wireName, 'written', reason: '${forced.toJson()}');
    expect(f.icon.readAsBytesSync(), original(otherPng));
    expect(
      f.openCatalog().select('''
      SELECT authorities.instruction FROM exports JOIN audit_events ON audit_events.id = exports.audit_event_id
      JOIN authorities ON authorities.id = audit_events.authority_id WHERE exports.status = 'writing'
    ''').single['instruction'],
      consent,
    );
  });

  test('does not replace a second edit using a stale preview', () async {
    await f.select(await f.artwork([png]));
    final second = await f.artwork([otherPng]);
    f.icon.writeAsStringSync('the first edit');
    await f.select(second);
    final view = (await f.core.readModifiedExportPreview(f.slot))!;
    final replacementPath = f.file('art/gear/swap-source.png')
      ..writeAsStringSync('the first edit');
    f.icon.deleteSync();
    replacementPath.renameSync(f.icon.path);
    final denied = await f.core.retryExport(
      f.slot,
      overwriteModified: true,
      confirmation: view.confirmation,
    );
    expect(denied.status.wireName, 'blocked-modified');
    expect(f.icon.readAsStringSync(), 'the first edit');
    final refreshed = (await f.core.readModifiedExportPreview(f.slot))!;
    f.icon.writeAsStringSync('different edit');
    expect(
      (await f.core.retryExport(
        f.slot,
        overwriteModified: true,
        confirmation: refreshed.confirmation,
      )).status.wireName,
      'blocked-modified',
    );
    final approved = (await f.core.readModifiedExportPreview(f.slot))!;
    expect(
      (await f.core.retryExport(
        f.slot,
        overwriteModified: true,
        confirmation: approved.confirmation,
      )).status.wireName,
      'written',
    );
    expect(f.icon.readAsBytesSync(), original(otherPng));
  });

  test('keeps edited files under both clear policies', () async {
    final sequence = await f.artwork(frames.take(2).toList());
    final next = await f.artwork(frames.skip(2).take(2).toList());
    await f.select(sequence);
    final edited = f.file('art/gear/icon/0000.png')
      ..writeAsStringSync('keep the edit');
    final known = f.file('art/gear/icon/0001.png');
    expect((await f.select(null)).export!.status.wireName, 'kept');
    expect(edited.readAsStringSync(), 'keep the edit');
    expect(known.readAsBytesSync(), original(frames[1]));
    expect(f.core.getSlotExportStatus(f.slot).retainedPaths, [
      'art/gear/icon/0000.png',
      'art/gear/icon/0001.png',
    ]);
    f.core.setGameProjectClearPolicy(
      f.project,
      policy: ExportClearPolicy.removeUnmodified,
      expectedRevision: f.core.getGameProject(f.project)!.link.revision,
    );
    expect((await f.core.retryExport(f.slot)).status.wireName, 'removed');
    expect(known.existsSync(), isFalse);
    expect(f.core.getSlotExportStatus(f.slot).retainedPaths, [
      'art/gear/icon/0000.png',
    ]);
    expect((await f.select(next)).export!.status.wireName, 'blocked-modified');
    expect(edited.readAsStringSync(), 'keep the edit');
  });

  test('uses kept owned hashes when selecting again', () async {
    await f.select(await f.artwork([png]));
    await f.select(null);
    final result = await f.select(await f.artwork([otherPng]));
    expect(result.export!.status.wireName, 'written');
    expect(f.icon.readAsBytesSync(), original(otherPng));
  });

  test(
    'retries after release of a locked frame and trims stale frames',
    () async {
      await f.select(await f.artwork(frames));
      final next = frames.skip(1).take(4).toList();
      final candidate = await f.artwork(next);
      final writer = _writer(f.file('art/gear/icon/0001.png'));
      try {
        expect((await f.select(candidate)).export!.status.wireName, 'failed');
      } finally {
        CloseHandle(writer);
      }
      expect((await f.core.retryExport(f.slot)).status.wireName, 'written');
      for (final (ordinal, name) in next.indexed) {
        expect(
          f.file('art/gear/icon/000$ordinal.png').readAsBytesSync(),
          original(name),
        );
      }
      expect(f.file('art/gear/icon/0004.png').existsSync(), isFalse);
      expect(f.file('art/gear/icon/0005.png').existsSync(), isFalse);
    },
  );

  test('restores a deleted target and refuses an unapproved edit', () async {
    await f.select(await f.artwork([png]));
    f.icon.deleteSync();
    expect((await f.core.retryExport(f.slot)).status.wireName, 'written');
    expect(f.icon.readAsBytesSync(), original(png));
    f.icon.writeAsStringSync('an unapproved edit');
    expect(
      (await f.core.retryExport(f.slot)).status.wireName,
      'blocked-modified',
    );
    expect(f.icon.readAsStringSync(), 'an unapproved edit');
  });

  test(
    'records up-to-date and clears attention after a verified revert',
    () async {
      await f.select(await f.artwork([png]));
      f.icon.writeAsStringSync('edited then reverted');
      await f.core.retryExport(f.slot);
      final before = attempts().length;
      f.icon.writeAsBytesSync(original(png));
      expect((await f.core.retryExport(f.slot)).status.wireName, 'up-to-date');
      expect(attempts().length, before + 1);
      expect(attempts().last['status'], 'up-to-date');
      expect(f.core.getSlotExportStatus(f.slot).state.wireName, 'in-sync');
      await f.core.retryExport(f.slot);
      expect(attempts().length, before + 1);
    },
  );

  test('classifies current status by plan epoch and selection audit', () async {
    await f.select(await f.artwork([png]));
    expect(f.core.getSlotExportStatus(f.slot).state.wireName, 'in-sync');
    f.link(root: 'new-root');
    expect(f.core.getSlotExportStatus(f.slot).state.wireName, 'pending');
    f.link(root: 'art');
    expect(f.core.getSlotExportStatus(f.slot).state.wireName, 'in-sync');
    f.link(destination: f.folder('Relink'));
    expect(f.core.getSlotExportStatus(f.slot).state.wireName, 'pending');
    f.link();
    expect(f.core.getSlotExportStatus(f.slot).state.wireName, 'pending');
  });
}
