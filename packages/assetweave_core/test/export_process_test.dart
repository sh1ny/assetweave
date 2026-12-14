@TestOn('windows')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_core/src/coordination_lock.dart';
import 'package:assetweave_core/src/store/startup_wait.dart';
import 'package:assetweave_core/src/windows_library_probe.dart'
    show windowsNativePath;
import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:win32/win32.dart';

import 'fixtures/capture_fixture.dart';
import 'fixtures/export_fixture.dart';

final class _Rename extends Struct {
  @Uint32()
  external int flags;
  external Pointer<Void> root;
  @Uint32()
  external int length;
  @Array(1024)
  external Array<Uint16> name;
}

void _competingRename(File target, String edit, String temporaryName) => using((
  arena,
) {
  final source = File(p.join(target.parent.path, temporaryName))
    ..writeAsStringSync(edit);
  final opened = CreateFile(
    windowsNativePath(source.path, arena),
    DELETE,
    FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
    null,
    OPEN_EXISTING,
    FILE_FLAG_OPEN_REPARSE_POINT,
    null,
  );
  expect(
    opened.value.isValid,
    isTrue,
    reason: 'Opening competing file: ${opened.error}',
  );
  try {
    final name = (r'\\?\' + target.path).codeUnits;
    final info = arena<_Rename>();
    info.ref.flags =
        3; // FILE_RENAME_REPLACE_IF_EXISTS | FILE_RENAME_POSIX_SEMANTICS.
    info.ref.length = name.length * sizeOf<Uint16>();
    for (final (index, unit) in name.indexed) {
      info.ref.name[index] = unit;
    }
    final changed = SetFileInformationByHandle(
      opened.value,
      FileRenameInfoEx,
      info,
      sizeOf<_Rename>(),
    );
    expect(changed.value, isTrue, reason: 'Competing rename: ${changed.error}');
  } finally {
    CloseHandle(opened.value);
  }
});

final class _Writer {
  _Writer(this.child, this._out, this.errors);
  final Process child;
  final StreamIterator<String> _out;
  final Future<String> errors;

  static Future<_Writer> start(
    ExportFixture f,
    String mode, {
    String? target,
    CandidateRecord? candidate,
  }) async {
    final child = await Process.start(Platform.resolvedExecutable, [
      'run',
      '--verbosity=error',
      'test/fixtures/export_process.dart',
      f.ref.path,
      mode,
      target ?? f.slot,
      candidate?.id ?? '',
      captureTime.toIso8601String(),
    ]);
    final errors = child.stderr.transform(utf8.decoder).join();
    final out = StreamIterator(
      child.stdout.transform(utf8.decoder).transform(const LineSplitter()),
    );
    addTearDown(() async {
      child.kill(ProcessSignal.sigkill);
      await child.exitCode;
      await out.cancel();
    });
    return _Writer(child, out, errors);
  }

  Future<String> read() async {
    if (!await _out.moveNext()) fail(await errors);
    return _out.current;
  }

  Future<void> go() async {
    child.stdin.writeln('go');
    await child.stdin.flush();
  }

  Future<void> success() async =>
      expect(await child.exitCode, 0, reason: await errors);
  Future<void> kill() async {
    expect(child.kill(ProcessSignal.sigkill), isTrue);
    expect(await child.exitCode, isNot(0));
  }

  Future<String> status() async {
    final json = jsonDecode(await read()) as Map<String, Object?>;
    final status =
        (json['export']! as Map<String, Object?>)['status']! as String;
    await success();
    return status;
  }
}

void main() {
  late ExportFixture f;
  setUp(() async => f = await ExportFixture.open());

  Future<AssetWeave> expire({Future<void> Function()? atContention}) async {
    var elapsed = Duration.zero;
    final core = await AssetWeave.open(
      f.ref,
      channel: Channel.app,
      clock: () => captureTime,
      exportWait: StartupWait(
        elapsed: () => elapsed,
        pause: (_) async {
          await atContention?.call();
          elapsed += const Duration(seconds: 30);
        },
      ),
    );
    addTearDown(core.close);
    return core;
  }

  String getStatus() => f.core.getSlotExportStatus(f.slot).state.wireName;
  String slotLock() => 'export-${f.slot}.lock';
  String linkLock() =>
      gameLinkLockName(f.core.getGameProject(f.project)!.link.id);
  Future<_Writer> lock(String name) async {
    final holder = await _Writer.start(f, 'lease', target: name);
    expect(await holder.read(), 'leased');
    return holder;
  }

  Future<void> release(_Writer holder) async {
    await holder.go();
    await holder.success();
  }

  Future<_Writer> renamed(
    CandidateRecord next, {
    String mode = 'disputed',
  }) async {
    final child = await _Writer.start(f, mode, candidate: next);
    expect(await child.read(), 'before-replace');
    _competingRename(f.icon, 'first external edit', 'competitor.png');
    await child.go();
    if (mode == 'disputed') {
      expect(await child.read(), 'after-replace');
      _competingRename(f.icon, 'second external edit', 'next-competitor.png');
      await child.go();
    }
    return child;
  }

  List<String> recovery() => f.core.getSlotExportStatus(f.slot).recoveryPaths;

  test('releases retired claims even for interrupted owners', () async {
    final writer = await _Writer.start(
      f,
      'install',
      candidate: await f.artwork([png]),
    );
    expect(await writer.read(), 'installed');
    await writer.kill();
    expect(getStatus(), 'pending');
    final moved = f.folder('Moved');
    f.link(destination: moved);
    final other = f.core.createProject(CreateProjectInput(name: 'Second'));
    f.core.saveGameProject(other.id, gameFolder: f.game.path);
    final asset = f.core.createAsset(
      other.id,
      CreateCatalogInput(name: 'Gear'),
    );
    final slot = f.core.createSlot(asset.id, CreateCatalogInput(name: 'Icon'));
    final target = f.core.setSlotExportTarget(
      slot.id,
      relativePath: 'gear/icon.png',
      expectedRevision: 0,
    );
    expect(target.relativePath, 'gear/icon.png');
    expect(f.icon.readAsBytesSync(), original(png));
    expect(moved.listSync(), isEmpty);
  }, timeout: captureHangGuard);

  test('commits selection before the slot lease deadline', () async {
    final candidate = await f.artwork([png]);
    final holder = await lock(slotLock());
    final tried = Completer<void>();
    final giveUp = Completer<void>();
    final waiting = await expire(
      atContention: () {
        tried.complete();
        return giveUp.future;
      },
    );
    final pending = f.select(candidate, on: waiting);
    await tried.future;
    expect(f.core.getSlotDecision(f.slot).selected?.candidate.id, candidate.id);
    giveUp.complete();
    final selection = await pending;
    expect(selection.export!.status.wireName, 'pending');
    expect(
      f.core.slotSelectionHistory(f.slot).items.single.id,
      selection.decision.id,
    );
    expect(getStatus(), 'pending');
    expect(f.openCatalog().select('SELECT id FROM exports'), isEmpty);
    expect(f.icon.existsSync(), isFalse);
    await release(holder);
    expect((await f.core.retryExport(f.slot)).status.wireName, 'written');
  }, timeout: captureHangGuard);

  test('returns pending when the exclusive link lease remains held', () async {
    final candidate = await f.artwork([png]);
    final holder = await lock(linkLock());
    final waiting = await expire();
    expect(
      (await f.select(candidate, on: waiting)).export!.status.wireName,
      'pending',
    );
    expect(getStatus(), 'pending');
    expect(f.openCatalog().select('SELECT id FROM exports'), isEmpty);
    await release(holder);
    expect((await f.core.retryExport(f.slot)).status.wireName, 'written');
  }, timeout: captureHangGuard);

  test(
    'serializes exports and publishes the latest committed selection',
    () async {
      final first = await f.artwork([png]);
      final second = await f.artwork([otherPng]);
      final holder = await lock(slotLock());
      final older = await _Writer.start(f, 'waiting', candidate: first);
      expect(await older.read(), 'waiting');
      final newer = await _Writer.start(f, 'waiting', candidate: second);
      expect(await newer.read(), 'waiting');
      final committed = f.core.slotSelectionHistory(f.slot).items.last;
      expect(committed.next?.candidateId, second.id);
      await release(holder);
      await older.go();
      await newer.go();
      expect(await older.status(), anyOf('written', 'up-to-date'));
      expect(await newer.status(), anyOf('written', 'up-to-date'));
      expect(f.icon.readAsBytesSync(), original(otherPng));
      expect(
        f.core.getSlotExportStatus(f.slot).latestAttempt!.selectionAuditEventId,
        committed.auditEventId,
      );
    },
    timeout: captureHangGuard,
  );

  test(
    'blocks a link destination edit under another process\'s shared lease',
    () async {
      final next = await f.artwork([png]);
      final writer = await _Writer.start(f, 'install', candidate: next);
      expect(await writer.read(), 'installed');
      final before = f.core.getGameProject(f.project)!.link;
      final watermark = f.core.watermark;
      final other = f.folder('Other');
      expect(
        () => f.link(destination: other),
        throwsA(
          captureError(AssetWeaveErrorCode.serviceUnavailable)
              .having((error) => error.isBusy, 'busy', isTrue),
        ),
      );
      expect(f.core.getGameProject(f.project)!.link.toJson(), before.toJson());
      expect(f.core.watermark, watermark);
      await writer.go();
      expect(await writer.status(), 'written');
      expect(f.icon.readAsBytesSync(), original(png));
      expect(other.listSync(), isEmpty);
    },
    timeout: captureHangGuard,
  );

  test('refuses a policy change while another process clears files', () async {
    await f.select(await f.artwork([png]));
    final otherFile = f.file('art/gear/user.txt')..writeAsStringSync('notes');
    final before = f.core.setGameProjectClearPolicy(
      f.project,
      policy: ExportClearPolicy.removeUnmodified,
      expectedRevision: f.core.getGameProject(f.project)!.link.revision,
    );
    final writer = await _Writer.start(f, 'clear');
    expect(await writer.read(), 'before-clear-removal');
    final watermark = f.core.watermark;
    GameProjectRecord save(ExportClearPolicy policy) =>
        f.core.setGameProjectClearPolicy(
          f.project,
          policy: policy,
          expectedRevision: before.revision,
        );
    expect(
      () => save(ExportClearPolicy.keep),
      throwsA(
        captureError(AssetWeaveErrorCode.serviceUnavailable)
            .having((error) => error.isBusy, 'busy', isTrue),
      ),
    );
    expect(save(ExportClearPolicy.removeUnmodified).toJson(), before.toJson());
    expect(f.core.getGameProject(f.project)!.link.toJson(), before.toJson());
    expect(f.core.watermark, watermark);
    expect(f.icon.existsSync(), isTrue);
    expect(otherFile.readAsStringSync(), 'notes');
    await writer.go();
    expect(await writer.status(), 'removed');
    expect(f.icon.existsSync(), isFalse);

    final afterClear = f.core.watermark;
    expect(save(ExportClearPolicy.keep).onClear, 'keep');
    expect(f.core.watermark, afterClear + 1);
    expect(f.icon.existsSync(), isFalse);
    expect(otherFile.readAsStringSync(), 'notes');
  }, timeout: captureHangGuard);

  test(
    'resumes after a dead writer without deleting unrelated temp files',
    () async {
      final first = await f.artwork(frames.take(2).toList());
      final second = await f.artwork(frames.skip(2).take(2).toList());
      final writer = await _Writer.start(f, 'install', candidate: first);
      expect(await writer.read(), 'installed');
      final survivor = f.file('art/gear/icon/notes.aw-tmp')
        ..writeAsStringSync('user notes');
      final successor = await expire();
      expect(
        (await f.select(second, on: successor)).export!.status.wireName,
        'pending',
      );
      await writer.kill();
      expect(getStatus(), 'pending');
      expect((await f.core.retryExport(f.slot)).status.wireName, 'written');
      expect(survivor.readAsStringSync(), 'user notes');
      expect(
        f.file('art/gear/icon/0000.png').readAsBytesSync(),
        original(frames[2]),
      );
      expect(
        f.file('art/gear/icon/0001.png').readAsBytesSync(),
        original(frames[3]),
      );
    },
    timeout: captureHangGuard,
  );

  test('removes a proven redundant backup after process death', () async {
    await f.select(await f.artwork([png]));
    final second = await f.artwork([otherPng]);
    final writer = await _Writer.start(f, 'replaced', candidate: second);
    expect(await writer.read(), 'after-replace');
    expect(f.icon.readAsBytesSync(), original(otherPng));
    await writer.kill();
    expect(getStatus(), 'pending');
    expect((await f.core.retryExport(f.slot)).status.wireName, 'written');
    expect(f.icon.readAsBytesSync(), original(otherPng));
    expect(
      f.icon.parent.listSync().where((e) => e.path.endsWith('.aw-bak')),
      isEmpty,
    );
  }, timeout: captureHangGuard);

  test('preserves a competing rename at the native call boundary', () async {
    await f.select(await f.artwork([png]));
    final child = await renamed(await f.artwork([otherPng]), mode: 'race');
    expect(await child.status(), 'blocked-modified');
    expect(f.icon.readAsStringSync(), 'first external edit');
    expect(recovery(), isEmpty);
  }, timeout: captureHangGuard);

  test('keeps unresolved recovery paths visible across retry', () async {
    await f.select(await f.artwork([png]));
    final child = await renamed(await f.artwork([otherPng]));
    expect(await child.status(), 'failed');
    final preserved = recovery();
    expect(preserved, isNotEmpty);
    expect(f.file(preserved.single).readAsStringSync(), 'first external edit');
    expect(f.icon.readAsStringSync(), 'second external edit');
    expect((await f.core.retryExport(f.slot)).status.wireName, 'failed');
    expect(recovery(), preserved);
    f.file(preserved.single).deleteSync();
    expect(
      (await f.core.retryExport(f.slot)).status.wireName,
      'blocked-modified',
    );
    expect(recovery(), isEmpty);
    expect(
      f.core.getSlotExportStatus(f.slot).latestAttempt!.status.wireName,
      'blocked-modified',
    );
  }, timeout: captureHangGuard);

  test('hides the newest recovery bookkeeping row during retry', () async {
    await f.select(await f.artwork([png]));
    expect(
      await (await renamed(await f.artwork([otherPng]))).status(),
      'failed',
    );
    final before = f.core.getSlotExportStatus(f.slot);
    final watermark = f.core.watermark;
    f.file(before.recoveryPaths.single).deleteSync();

    final child = await _Writer.start(f, 'retry-recovery');
    expect(await child.read(), 'after-backup-cleared');
    final single = f.core.getSlotExportStatus(f.slot);
    final grouped = f.core.getSlotExportStatuses(f.project, [f.slot]);
    expect(f.core.watermark, watermark + 1);
    expect(grouped.watermark, watermark + 1);
    for (final status in [single, grouped.slots[f.slot]!]) {
      expect(status.recoveryPaths, isEmpty);
      expect(
        status.latestAttempt!.auditEventId,
        before.latestAttempt!.auditEventId,
      );
      expect(status.latestAttempt!.status, ExportAttemptStatus.failed);
    }
    await child.go();
    expect(await child.status(), 'blocked-modified');
  }, timeout: captureHangGuard);

  test(
    'sweeps without duplicating backup failures online or offline',
    () async {
      await f.select(await f.artwork([png]));
      expect(
        await (await renamed(await f.artwork([otherPng]))).status(),
        'failed',
      );
      final preserved = recovery();
      final watermark = f.core.watermark;
      await f.core.reconcilePendingExports(stopped: () => false);
      expect(f.core.watermark, watermark);
      expect(recovery(), preserved);

      final offline = f.game.renameSync(p.join(f.capture.root.path, 'Offline'));
      await f.core.reconcilePendingExports(stopped: () => false);
      expect(f.core.watermark, watermark);
      expect(recovery(), preserved);

      offline.renameSync(f.game.path);
      expect(
        f.file(preserved.single).readAsStringSync(),
        'first external edit',
      );
      f.file(preserved.single).deleteSync();
      await f.core.reconcilePendingExports(stopped: () => false);
      expect(recovery(), isEmpty);
      expect(getStatus(), 'blocked-modified');
    },
    timeout: captureHangGuard,
  );

  test(
    'reports a partial native replacement and retains recovery bytes',
    () async {
      await f.select(await f.artwork([png]));
      final child = await _Writer.start(
        f,
        'partial',
        candidate: await f.artwork([otherPng]),
      );
      expect(await child.status(), 'failed');
      expect(f.icon.existsSync(), isFalse);
      expect(f.file(recovery().single).readAsBytesSync(), original(png));
      expect((await f.core.retryExport(f.slot)).status.wireName, 'failed');
    },
    timeout: captureHangGuard,
  );

  test(
    'commits a new selection but blocks publication until backup resolution',
    () async {
      await f.select(await f.artwork([png]));
      expect(
        await (await renamed(await f.artwork([otherPng]))).status(),
        'failed',
      );
      final preserved = recovery();
      final next = await f.artwork([gif]);
      final selected = await _Writer.start(f, 'plain', candidate: next);
      expect(await selected.status(), 'failed');
      expect(f.core.getSlotDecision(f.slot).selected?.candidate.id, next.id);
      expect(f.file('art/gear/icon.gif').existsSync(), isFalse);
      expect(recovery(), preserved);
      expect(
        f.file(preserved.single).readAsStringSync(),
        'first external edit',
      );
      f.file(preserved.single).deleteSync();
      f.icon.writeAsBytesSync(original(png));
      expect((await f.core.retryExport(f.slot)).status.wireName, 'written');
      expect(f.file('art/gear/icon.gif').readAsBytesSync(), original(gif));
    },
    timeout: captureHangGuard,
  );

  test('confirms the same bytes for the latest selection audit once', () async {
    final a = await f.artwork([png]);
    final b = await f.artwork([otherPng]);
    await f.select(a);
    final holder = await lock(slotLock());
    final writer = await _Writer.start(f, 'waiting', candidate: b);
    expect(await writer.read(), 'waiting');
    final waiting = await expire();
    final recent = await f.select(a, on: waiting);
    expect(recent.export!.status.wireName, 'pending');
    await release(holder);
    await writer.go();
    expect(await writer.status(), 'up-to-date');
    final db = f.openCatalog();
    expect(
      db
          .select(
            "SELECT selection_audit_event_id FROM exports WHERE status = 'up-to-date'",
          )
          .single['selection_audit_event_id'],
      recent.decision.auditEventId,
    );
    await f.core.retryExport(f.slot);
    expect(
      db.select("SELECT id FROM exports WHERE status = 'up-to-date'"),
      hasLength(1),
    );
  }, timeout: captureHangGuard);

  test(
    'keeps an unreachable backup and current selection in attention',
    () async {
      await f.select(await f.artwork([png]));
      expect(
        await (await renamed(await f.artwork([otherPng]))).status(),
        'failed',
      );
      final preserved = recovery();
      final linked = f.core.createSlot(
        f.capture.asset.id,
        CreateCatalogInput(name: 'Linked'),
      );
      await f.select(await f.artwork([png], slotId: linked.id));
      final untouched = f.core.createSlot(
        f.capture.asset.id,
        CreateCatalogInput(name: 'Untouched'),
      );
      f.game.renameSync(p.join(f.capture.root.path, 'Offline'));
      expect(getStatus(), 'failed');
      expect(recovery(), preserved);
      expect(f.core.getSlotExportStatus(linked.id).state.wireName, 'failed');
      expect(
        f.core.getSlotExportStatus(untouched.id).state.wireName,
        'not-connected',
      );
      final summary = f.core.getProjectExportSummary(f.project, [
        f.capture.asset.id,
      ]);
      expect(summary.attentionCount, 2);
      final counts = summary.assets[f.capture.asset.id]!;
      expect(
        (
          counts.slotCount,
          counts.selectedCount,
          counts.exportedCount,
          counts.attentionCount,
        ),
        (3, 2, 0, 2),
      );
    },
    timeout: captureHangGuard,
  );
}
