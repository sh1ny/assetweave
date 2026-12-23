@TestOn('windows')
library;

import 'dart:convert';
import 'dart:io';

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
