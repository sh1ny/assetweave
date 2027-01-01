@TestOn('windows')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_core/src/capture/capture_lineage.dart';
import 'package:assetweave_core/src/capture/capture_service.dart';
import 'package:assetweave_core/src/content/content_store.dart';
import 'package:assetweave_core/src/content/windows_content_fs.dart'
    show moveContentDirectory;
import 'package:assetweave_core/src/coordination_lock.dart';
import 'package:assetweave_core/src/library.dart' show Library;
import 'package:assetweave_core/src/mutation/mutation.dart'
    show MutationChange, MutationEngine;
import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:win32/win32.dart';

import 'fixtures/capture_fixture.dart';
import 'fixtures/dart_process.dart';

void main() {
  late CaptureFixture f;
  setUp(() async => f = await CaptureFixture.open());

  final unavailable = throwsA(
    captureError(AssetWeaveErrorCode.contentUnavailable),
  );
  final serviceUnavailable = throwsA(
    captureError(AssetWeaveErrorCode.serviceUnavailable),
  );
  final conflict = throwsA(captureError(AssetWeaveErrorCode.conflict));
  final incompleteStorage = throwsA(
    captureError(AssetWeaveErrorCode.incompleteCapture).having(
      (error) => error.toJson().keys,
      'storage error fields',
      isNot(anyOf(contains('reason'), contains('memberOrdinal'))),
    ),
  );
  const interrupted = AssetWeaveError.unavailable('Injected interruption.');

  Future<ContentManifest> abandon(CaptureInput request) async {
    late ContentManifest manifest;
    final service = f.service(
      await f.connect(),
      afterPublish: (published) async {
        manifest = published;
        throw interrupted;
      },
    );
    await expectLater(service.capture(request), throwsA(same(interrupted)));
    return manifest;
  }

  test(
    'killed publisher leaves an orphan that replays under its original ID',
    () async {
      final op = operationId(1);
      final before = f.core.watermark;
      expect((await f.core.captureOperation(op)).status, CaptureStatus.absent);
      final child = await startDart([
        'test/fixtures/capture_process.dart',
        f.ref.path,
        f.asset.projectId,
        f.asset.id,
        op,
        f.source.path,
        captureTime.toIso8601String(),
      ]);
      addTearDown(() async {
        child.kill(ProcessSignal.sigkill);
        await child.exitCode;
      });
      final errors = child.stderr.transform(utf8.decoder).join();
      final output = StreamIterator(
        child.stdout.transform(utf8.decoder).transform(const LineSplitter()),
      );
      addTearDown(output.cancel);
      if (!await output.moveNext()) fail(await errors);
      final id = output.current;
      expect(
        (await f.core.captureOperation(op)).status,
        CaptureStatus.inProgress,
      );
      final unavailableSource = p.join(f.root.path, 'absent.png');
      final duplicate = await f.core.captureFiles(
        f.input(sources: [FileSource(unavailableSource)]),
      );
      expect(duplicate.status, CaptureStatus.inProgress);
      expect(f.core.watermark, before);
      expect(child.kill(ProcessSignal.sigkill), isTrue);
      await child.exitCode;
      await errors;
      await f.reopen();
      final observed = await f.core.captureOperation(op);
      expect(
        (observed.status, observed.artifactId),
        (CaptureStatus.orphan, id),
      );
      final savedManifest = f.published(id, 'manifest.json').readAsBytesSync();
      final replay = await f.core.captureFiles(f.input());
      expect((replay.status, replay.artifactId), (CaptureStatus.committed, id));
      expect(f.published(id, 'manifest.json').readAsBytesSync(), savedManifest);
      expect(f.core.watermark, before + 1);
      final lock = (await CoordinationLock.open(
        f.ref.path,
        'capture-$op.lock',
        create: false,
      ))!;
      try {
        expect(await lock.tryAcquire(FileLock.exclusive), isTrue);
        expect((await f.core.captureOperation(op)).toJson(), replay.toJson());
        expect(
          (await f.core.captureFiles(f.input())).toJson(),
          replay.toJson(),
        );
      } finally {
        await lock.close();
      }
      expect(f.core.watermark, before + 1);
    },
    timeout: captureHangGuard,
  );

  test('another process sees the committed receipt before the publisher releases its lock', () async {
    final op = operationId(1);
    final before = f.core.watermark;
    final child = await startDart([
      'test/fixtures/capture_process.dart',
      f.ref.path,
      f.asset.projectId,
      f.asset.id,
      op,
      f.source.path,
      captureTime.toIso8601String(),
      '--after-commit',
    ]);
    final errors = child.stderr.transform(utf8.decoder).join();
    final output = StreamIterator(
      child.stdout.transform(utf8.decoder).transform(const LineSplitter()),
    );
    addTearDown(() async {
      child.kill();
      await child.exitCode;
      await output.cancel();
    });
    if (!await output.moveNext()) fail(await errors);
    expect(output.current, 'closing lease');

    final lock = (await CoordinationLock.open(
      f.ref.path,
      'capture-$op.lock',
      create: false,
    ))!;
    try {
      expect(await lock.tryAcquire(FileLock.shared), isFalse);
    } finally {
      await lock.close();
    }
    final receipt = await f.core.captureOperation(op);
    expect(receipt.status, CaptureStatus.committed);
    expect(receipt.operationId, op);
    expect(receipt.artifactId, isNotNull);
    expect(receipt.artifact?.content, ArtifactContent.available);
    expect(f.core.watermark, before + 1);

    await child.stdin.close();
    if (!await output.moveNext()) fail(await errors);
    expect(jsonDecode(output.current), receipt.toJson());
    expect(await output.moveNext(), isFalse);
    expect(await child.exitCode, 0, reason: await errors);
  }, timeout: captureHangGuard);

  test(
    'concurrent process and isolate claims do not read duplicate sources',
    () async {
      final events = ReceivePort();
      final isolate = await Isolate.spawn(
        _holdIsolateCapture,
        (path: f.ref.path, request: f.input(), reply: events.sendPort),
        onExit: events.sendPort,
        onError: events.sendPort,
      );
      final replies = StreamIterator(events);
      addTearDown(() async {
        isolate.kill(priority: Isolate.immediate);
        await replies.cancel();
        events.close();
      });
      expect(await replies.moveNext(), isTrue);
      final signal = replies.current;
      expect(signal, isA<SendPort>());
      final status = await f.core.captureOperation(operationId(1));
      expect(status.status, CaptureStatus.inProgress);
      final service = f.service(
        await f.connect(),
        openSource: (_) => throw StateError('duplicate opened a source'),
      );
      expect(
        (await service.capture(f.input())).status,
        CaptureStatus.inProgress,
      );
      (signal as SendPort).send(null);
      expect(await replies.moveNext(), isTrue);
      expect(replies.current, CaptureStatus.committed.wireName);
      expect(await replies.moveNext(), isTrue);
      expect(replies.current, isNull);
    },
    timeout: captureHangGuard,
  );

  test(
    'shared observation exhausts the bound without reporting a writer',
    () async {
      final held = (await CoordinationLock.open(
        f.ref.path,
        'capture-${operationId(1)}.lock',
        create: true,
      ))!;
      try {
        expect(await held.tryAcquire(FileLock.shared), isTrue);
        var waits = 0;
        final service = f.service(
          await f.connect(),
          openSource: (_) => throw StateError('opened a source'),
          yieldProbe: () async {
            waits++;
          },
        );
        await expectLater(service.capture(f.input()), serviceUnavailable);
        expect(waits, 7);
        expect(
          (await f.core.captureOperation(operationId(1))).status,
          CaptureStatus.absent,
        );
        expect(f.hasStaging, isFalse);
      } finally {
        await held.close();
      }
      expect(
        (await f.core.captureFiles(f.input())).status,
        CaptureStatus.committed,
      );
    },
    timeout: captureHangGuard,
  );

  test(
    'rolls back at receipt insertion and keeps the published orphan',
    () async {
      final library = await f.connect();
      final input = (await f.core.captureFiles(f.input(operation: 2)))
          .artifactId!;
      final before = f.core.watermark;
      library.database.execute('''
      CREATE TEMP TRIGGER fail_before_receipt BEFORE INSERT ON capture_receipts
      BEGIN SELECT RAISE(ABORT, 'fixture rollback'); END;
    ''');
      final request = f.input(
        slotId: f.slot.id,
        claims: [
          ProvenanceClaim.known('prompt', const ClaimSource('agent'), 'value'),
        ],
        inputs: [ArtifactInput(input)],
      );
      final service = f.service(library);
      await expectLater(service.capture(request), serviceUnavailable);
      expect(f.core.watermark, before);
      expect(f.core.listArtifacts(f.asset.id).items.map((item) => item.id), [
        input,
      ]);
      expect(f.core.listCandidates(f.slot.id).items, isEmpty);
      for (final table in [
        'provenance_revisions',
        'input_edge_revisions',
        'candidate_revisions',
      ]) {
        expect(library.database.select('SELECT * FROM $table'), isEmpty);
      }
      final orphan = await f.core.captureOperation(operationId(1));
      expect(orphan.status, CaptureStatus.orphan);
      library.database.execute('DROP TRIGGER fail_before_receipt');
      final saved = await service.capture(request);
      expect(saved.artifactId, orphan.artifactId);
      expect(f.core.watermark, before + 1);
    },
  );

  test(
    'compares committed and orphan fingerprints before verifying bytes',
    () async {
      final committed = await f.core.captureFiles(f.input(operation: 1));
      final orphan = await abandon(f.input(operation: 2));
      final before = f.core.watermark;
      for (final (operation, id) in [
        (1, committed.artifactId!),
        (2, orphan.artifactId),
      ]) {
        await expectLater(
          f.core.captureFiles(
            f.input(operation: operation, name: 'Other name'),
          ),
          conflict,
        );
        f.published(id).deleteSync();
        expect(
          (await f.core.captureOperation(operationId(operation))).status,
          CaptureStatus.unavailable,
        );
        await expectLater(
          f.core.captureFiles(
            f.input(operation: operation, name: 'Other name'),
          ),
          conflict,
        );
        await expectLater(
          f.core.captureFiles(f.input(operation: operation)),
          unavailable,
        );
        expect(f.published(id).existsSync(), isFalse);
      }
      expect(f.core.watermark, before);
    },
  );

  test(
    'refuses changed file bytes and a different member order on replay',
    () async {
      final other = f.file('other.png', 'another member');
      final sources = [FileSource(f.source.path), FileSource(other.path)];
      final saved = await f.core.captureFiles(
        f.input(kind: 'png-sequence', sources: sources),
      );
      final before = f.core.watermark;
      await expectLater(
        f.core.captureFiles(
          f.input(kind: 'png-sequence', sources: sources.reversed.toList()),
        ),
        conflict,
      );
      f.source.writeAsStringSync('changed');
      await expectLater(
        f.core.captureFiles(f.input(kind: 'png-sequence', sources: sources)),
        conflict,
      );
      expect(
        f.core.readArtifactOriginal(saved.artifactId!, 0),
        'artwork'.codeUnits,
      );
      expect(f.core.watermark, before);
    },
  );

  final full = throwsA(
    captureError(
      AssetWeaveErrorCode.incompleteCapture,
    ).having((e) => e.toJson(), 'drive failure without source details', {
      'code': 'INCOMPLETE_CAPTURE',
      'message':
          'The library drive filled up. Check the capture before trying again.',
    }),
  );
  Never outOfSpace(String path, [int code = ERROR_DISK_FULL]) =>
      throw FileSystemException('Injected', path, OSError('no space', code));

  test('Large files: Lose free space after the check', () async {
    final existing = await f.core.captureFiles(f.input(operation: 8));
    final before = f.core.watermark;
    for (final step in ['0000.bin', 'manifest.json', 'rename', 'parent']) {
      final store = ContentStore(
        f.ref.path,
        beforeFlush: (path) {
          if (p.basename(path) == step) {
            outOfSpace(path, ERROR_DISK_QUOTA_EXCEEDED);
          }
        },
        move: step == 'rename'
            ? (from, _) => outOfSpace(from)
            : moveContentDirectory,
        flushArtwork: step == 'parent'
            ? (path) => outOfSpace(path, ERROR_HANDLE_DISK_FULL)
            : null,
      );
      final service = f.service(
        await f.connect(),
        store: store,
        freeBytes: (_) => 7,
      );
      await expectLater(service.capture(f.input()), full);
      expect(f.core.watermark, before);
      expect(
        f.core.readArtifactOriginal(existing.artifactId!, 0),
        'artwork'.codeUnits,
      );
      expect(f.source.readAsStringSync(), 'artwork');
      final status = await service.status(operationId(1));
      expect(
        status.status,
        step == 'parent' ? CaptureStatus.orphan : CaptureStatus.absent,
      );
      expect(Directory(p.join(f.ref.path, 'staging')).listSync(), isEmpty);
      if (step == 'parent') {
        expect(f.published(status.artifactId!).readAsStringSync(), 'artwork');
      }
    }
  });

  test(
    'Large files: preserve leftovers and retry with a fresh stage',
    () async {
      final store = ContentStore(
        f.ref.path,
        beforeFlush: (path) {
          if (p.basename(path) == '0000.bin') {
            File(p.join(p.dirname(path), 'unexpected'))
                .writeAsStringSync('keep');
            outOfSpace(path);
          }
        },
      );
      final service = f.service(await f.connect(), store: store);
      await expectLater(service.capture(f.input()), full);
      final old = (await store.reconcile()).incompleteStaging.single;
      expect(old.operationId, operationId(1));
      final short = f.service(await f.connect(), freeBytes: (_) => 0);
      await expectLater(short.capture(f.input()), incompleteStorage);
      final saved = await f.core.captureFiles(f.input());
      expect(saved.artifactId, isNot(old.name));
      expect((await store.reconcile()).incompleteStaging.single, old);
      final dir = p.join(f.ref.path, 'staging', old.name);
      expect(File(p.join(dir, 'unexpected')).readAsStringSync(), 'keep');
      expect(File(p.join(dir, '0000.bin')).readAsStringSync(), 'artwork');
    },
  );

  test('a partial write cannot remove a competing capture', () async {
    final writing = Completer<void>();
    final release = Completer<void>();
    var pass = 0;
    final competing = f.service(
      await f.connect(),
      openSource: (_) async* {
        yield 'artwork'.codeUnits;
        if (++pass == 2) {
          writing.complete();
          await release.future;
        }
      },
    );
    final result = competing.capture(f.input(operation: 2));
    try {
      await writing.future;
      final service = f.service(
        await f.connect(),
        freeBytes: (_) => 7,
        openSource: (_) =>
            Stream.fromIterable(['art'.codeUnits, 'work'.codeUnits]),
      );
      await expectLater(
        service.capture(
          f.input(),
          control: CaptureControl(
            onProgress: (progress) {
              if (progress.phase == CapturePhase.copying &&
                  progress.memberBytes == 3) {
                outOfSpace('member', ERROR_DISK_FULL);
              }
            },
          ),
        ),
        full,
      );
      final report = await ContentStore(f.ref.path).reconcile();
      expect(report.incompleteStaging.single.operationId, operationId(2));
    } finally {
      release.complete();
      final saved = await result;
      expect(f.published(saved.artifactId!).readAsStringSync(), 'artwork');
    }
  }, timeout: captureHangGuard);

  test(
    'a sharing violation leaves the stage and the drive failure intact',
    () async {
      late HANDLE held;
      final store = ContentStore(
        f.ref.path,
        move: (from, _) {
          final path = p.join(from, '0000.bin');
          held = using(
            (arena) => CreateFile(
              PCWSTR(path.toNativeUtf16(allocator: arena)),
              GENERIC_READ,
              FILE_SHARE_READ,
              null,
              OPEN_EXISTING,
              FILE_FLAG_OPEN_REPARSE_POINT,
              null,
            ).value,
          );
          expect(held.isValid, isTrue);
          outOfSpace(from);
        },
      );
      final service = f.service(await f.connect(), store: store);
      try {
        await expectLater(service.capture(f.input()), full);
      } finally {
        CloseHandle(held);
      }
      final stage = (await store.reconcile()).incompleteStaging.single;
      expect(stage.operationId, operationId(1));
      expect(
        File(p.join(f.ref.path, 'staging', stage.name, '0000.bin'))
            .readAsStringSync(),
        'artwork',
      );
      expect(
        (await service.status(operationId(1))).status,
        CaptureStatus.absent,
      );
    },
  );

  test('Large files: recover without a new copy', () async {
    final library = await f.connect();
    final db = library.database;
    db.execute('CREATE TABLE growth(data BLOB)');
    db.execute(
      'CREATE TEMP TRIGGER fill_drive BEFORE INSERT ON artifacts BEGIN INSERT INTO growth VALUES(zeroblob(1048576)); END',
    );
    final pages = db.select('PRAGMA page_count').single['page_count'];
    db.execute('PRAGMA max_page_count=$pages');
    var available = 7, reads = 0;
    final service = f.service(
      library,
      freeBytes: (_) => available,
      openSource: (_) {
        reads++;
        return Stream.value('artwork'.codeUnits);
      },
    );
    final before = f.core.watermark;
    await expectLater(service.capture(f.input()), full);
    final orphan = await service.status(operationId(1));
    expect(orphan.status, CaptureStatus.orphan);
    available = 0;
    await expectLater(service.capture(f.input()), full);
    expect(
      (await service.status(operationId(1))).artifactId,
      orphan.artifactId,
    );
    expect(f.core.watermark, before);
    db.execute('DROP TRIGGER fill_drive');
    db.execute('PRAGMA max_page_count=1000000');
    for (var attempt = 0; attempt < 2; attempt++) {
      final saved = await service.capture(f.input());
      expect(saved.artifactId, orphan.artifactId);
      expect(saved.status, CaptureStatus.committed);
    }
    expect(f.core.watermark, before + 1);
    expect(reads, 5);
    expect(f.core.listArtifacts(f.asset.id).items.single.id, orphan.artifactId);
  });

  test('failed orphan flush leaves evidence but no receipt', () async {
    final saved = await abandon(f.input());
    final before = f.core.watermark;
    final manifest = f
        .published(saved.artifactId, 'manifest.json')
        .readAsBytesSync();
    final service = f.service(
      await f.connect(),
      store: ContentStore(
        f.ref.path,
        flushArtwork: (_) {
          throw const FileSystemException('Injected parent flush failure');
        },
      ),
    );
    await expectLater(
      service.capture(f.input()),
      throwsA(isA<AssetWeaveError>()),
    );
    expect(f.core.watermark, before);
    expect(
      f.published(saved.artifactId, 'manifest.json').readAsBytesSync(),
      manifest,
    );
    expect(
      (await f.core.captureOperation(operationId(1))).status,
      CaptureStatus.orphan,
    );
  });

  test('refuses two published owners of one operation', () async {
    final first = await abandon(f.input());
    final store = ContentStore(f.ref.path);
    final second = store.stage(operationId(20), first.operationId);
    await store.writeMember(
      second,
      first.members.single,
      f.source.openRead(),
      remainingBytes: 7,
    );
    store.writeManifest(
      second,
      metadata: first.metadata,
      members: first.members,
    );
    store.publish(second, store.reserve(second.artifactId));
    final before = f.core.watermark;
    await expectLater(f.core.captureOperation(first.operationId), conflict);
    await expectLater(f.core.captureFiles(f.input()), conflict);
    expect(f.core.watermark, before);
    expect(f.published(first.artifactId).existsSync(), isTrue);
    expect(f.published(second.artifactId).existsSync(), isTrue);
  });

  test('refuses an unreadable manifest without opening sources', () async {
    final abandoned = await abandon(f.input());
    final library = await f.connect();
    final service = f.service(
      library,
      openSource: (_) => throw StateError('opened a source'),
    );
    final before = f.core.watermark;
    await _denyReads(
      f.published(abandoned.artifactId, 'manifest.json').path,
      () async {
        final report = await f.core.reconcileContent();
        expect(report.publishedOrphans, [
          (name: abandoned.artifactId, operationId: null),
        ]);
        await expectLater(
          f.core.captureOperation(operationId(1)),
          serviceUnavailable,
        );
        await expectLater(
          service.capture(f.input(operation: 2)),
          serviceUnavailable,
        );
        expect(f.core.watermark, before);
      },
    );
    expect(
      (await f.core.captureOperation(operationId(1))).status,
      CaptureStatus.orphan,
    );
  });

  test('reconciles the catalog and store without repairs', () async {
    final good = await f.core.captureFiles(f.input());
    final missing = await f.core.captureFiles(f.input(operation: 2));
    f.core.setArtifactHidden(
      missing.artifactId!,
      expectedRevision: 1,
      hidden: true,
    );
    f.published(missing.artifactId!).deleteSync();
    final orphan = await abandon(f.input(operation: 3));
    final store = ContentStore(f.ref.path);
    store.stage(operationId(25), operationId(4));
    f.published('unknown', 'manifest.json').parent.createSync();
    await f.reopen();
    final before = f.core.watermark;
    final report = await f.core.reconcileContent();
    expect(report.incompleteStaging, [
      (name: operationId(25), operationId: operationId(4)),
    ]);
    expect(
      report.publishedOrphans,
      unorderedEquals([
        (name: orphan.artifactId, operationId: orphan.operationId),
        (name: 'unknown', operationId: null),
      ]),
    );
    expect(report.unavailableRegistered, [
      (name: missing.artifactId, operationId: operationId(2)),
    ]);
    expect(f.core.watermark, before);
    expect(f.published(good.artifactId!).readAsStringSync(), 'artwork');
    expect(f.published(orphan.artifactId).readAsStringSync(), 'artwork');
  });

  test('refuses a junction read while reconciliation is paused', () async {
    final registered = await f.core.captureFiles(f.input());
    final orphan = await abandon(f.input(operation: 2));
    final id = registered.artifactId!;
    final library = await f.connect();
    final facts = {
      for (final row in library.database.select(
        'SELECT artifact_id, operation_id, fingerprint FROM capture_receipts',
      ))
        row['artifact_id'] as String: (
          operationId: row['operation_id'] as String,
          fingerprint: row['fingerprint'] as String,
        ),
    };
    final before = f.core.watermark;
    final reached = Completer<void>();
    final release = Completer<void>();
    final scan = ContentStore(f.ref.path).reconcile(
      registered: facts,
      afterStagingScan: () {
        reached.complete();
        return release.future;
      },
    );
    final registeredPath = f.published(id).parent.path;
    final orphanPath = f.published(orphan.artifactId).parent.path;
    final registeredTarget = p.join(f.root.path, 'registered-target');
    final orphanTarget = p.join(f.root.path, 'orphan-target');
    try {
      expect(
        await Future.any([
          reached.future.then((_) => true),
          scan.then((_) => false),
        ]),
        isTrue,
      );
      Directory(registeredPath).renameSync(registeredTarget);
      Directory(orphanPath).renameSync(orphanTarget);
      await _junction(registeredPath, registeredTarget);
      await _junction(orphanPath, orphanTarget);
      expect(() => f.core.readArtifactOriginal(id, 0), unavailable);
    } finally {
      release.complete();
      await scan;
    }
    final report = await scan;
    expect(report.incompleteStaging, isEmpty);
    expect(report.unavailableRegistered, [
      (name: id, operationId: operationId(1)),
    ]);
    expect(report.publishedOrphans, [
      (name: orphan.artifactId, operationId: null),
    ]);
    expect(f.core.watermark, before);
    for (final target in [registeredTarget, orphanTarget]) {
      expect(File(p.join(target, '0000.bin')).readAsStringSync(), 'artwork');
    }
  }, timeout: captureHangGuard);

  test(
    'orphan replay refuses a slot absent from the restored catalog',
    () async {
      final restoredDirectory = Directory(p.join(f.root.path, 'restored'))
        ..createSync();
      final database = (await f.connect()).database;
      database.execute('VACUUM INTO ?', [
        p.join(restoredDirectory.path, 'catalog.sqlite'),
      ]);
      final slot = f.core.createSlot(
        f.asset.id,
        CreateCatalogInput(name: 'New slot'),
      );
      final request = f.input(slotId: slot.id);
      final orphan = await abandon(request);
      final published = Directory(
        p.join(restoredDirectory.path, 'artwork', orphan.artifactId),
      )..createSync(recursive: true);
      final preserved = {
        for (final name in ['manifest.json', '0000.bin'])
          f
              .published(orphan.artifactId, name)
              .copySync(p.join(published.path, name)): f
              .published(orphan.artifactId, name)
              .readAsBytesSync(),
      };
      final restored = await AssetWeave.open(
        LibraryRef(restoredDirectory.path),
        channel: Channel.app,
        clock: () => captureTime,
      );
      addTearDown(restored.close);
      final before = restored.watermark;
      final prior = await restored.captureOperation(request.operationId);
      expect(
        (prior.status, prior.artifactId),
        (CaptureStatus.orphan, orphan.artifactId),
      );

      await expectLater(
        restored.captureFiles(request),
        throwsA(captureError(AssetWeaveErrorCode.notFound)),
      );
      expect(restored.watermark, before);
      expect(restored.listArtifacts(f.asset.id).items, isEmpty);
      expect(
        (await restored.captureOperation(request.operationId)).toJson(),
        prior.toJson(),
      );
      expect((await restored.reconcileContent()).incompleteStaging, isEmpty);
      for (final MapEntry(key: file, value: bytes) in preserved.entries) {
        expect(file.readAsBytesSync(), bytes);
      }
    },
  );

  test('orphan replay refuses a new lineage cycle without writing', () async {
    final upstream = (await f.core.captureFiles(f.input(operation: 2)))
        .artifactId!;
    final request = f.input(
      slotId: f.slot.id,
      claims: [
        const ProvenanceClaim.known('prompt', ClaimSource('agent'), 'paint'),
      ],
      inputs: [ArtifactInput(upstream)],
    );
    final orphan = await abandon(request);
    final library = await f.connect();
    final db = library.database;
    // Simulate catalog drift that points back to the unpublished record while
    // preserving the real lineage write guard for the subsequent replay.
    db.execute('PRAGMA foreign_keys = OFF');
    try {
      MutationEngine(
        db,
        channel: Channel.app,
        clock: () => captureTime,
      ).mutate<void, Never>(
        targetType: 'artifact',
        targetId: upstream,
        write: (context, _) {
          CaptureLineage(library).addInMutation(context, upstream, [
            ArtifactInput(orphan.artifactId),
          ]);
          return const MutationChange(after: {}, result: null);
        },
      );
    } finally {
      db.execute('PRAGMA foreign_keys = ON');
    }
    final before = f.core.watermark;
    final manifests = [
      f.published(orphan.artifactId, 'manifest.json'),
      f.published(orphan.artifactId),
    ];
    final bytes = manifests.map((file) => file.readAsBytesSync()).toList();
    final prior = await f.core.captureOperation(request.operationId);
    expect(prior.status, CaptureStatus.orphan);
    await expectLater(
      f.core.captureFiles(request),
      throwsA(
        captureError(AssetWeaveErrorCode.conflict).having(
          (error) => error.message,
          'failure',
          contains('lineage cycle'),
        ),
      ),
    );
    expect(f.core.watermark, before);
    expect(f.core.listArtifacts(f.asset.id).items.single.id, upstream);
    expect(f.core.listCandidates(f.slot.id).items, isEmpty);
    expect(db.select('SELECT * FROM provenance_assertions'), isEmpty);
    expect(
      f.core.listArtifactInputs(upstream).items.single.inputArtifactId,
      orphan.artifactId,
    );
    expect(
      (await f.core.captureOperation(request.operationId)).toJson(),
      prior.toJson(),
    );
    expect((await f.core.reconcileContent()).incompleteStaging, isEmpty);
    expect(manifests.map((file) => file.readAsBytesSync()), bytes);
  });

  test(
    'capture keeps existing bytes on staged member and destination collisions',
    () async {
      final library = await f.connect();
      final before = f.core.watermark;
      final stageRoot = Directory(p.join(f.ref.path, 'staging'));
      for (final (operation, destination) in [(1, false), (2, true)]) {
        final request = f.input(operation: operation);
        late File occupied;
        late String stageId;
        var opens = 0;
        final service = f.service(
          library,
          waitForRead: (read) => read,
          openSource: (path) {
            if (++opens == 2) {
              final stage = stageRoot
                  .listSync()
                  .whereType<Directory>()
                  .singleWhere(
                    (entry) =>
                        jsonDecode(
                          File(p.join(entry.path, 'operation.json'))
                              .readAsStringSync(),
                        )['operationId'] ==
                        request.operationId,
                  );
              stageId = p.basename(stage.path);
              occupied = destination
                  ? f.published(stageId, 'sentinel')
                  : File(p.join(stage.path, '0000.bin'));
              occupied.parent.createSync(recursive: true);
              occupied.writeAsStringSync('existing bytes');
            }
            return File(path).openRead();
          },
        );
        await expectLater(service.capture(request), incompleteStorage);
        expect(occupied.readAsStringSync(), 'existing bytes');
        expect(f.published(stageId, 'manifest.json').existsSync(), isFalse);
        expect(
          (await f.core.captureOperation(request.operationId)).status,
          CaptureStatus.absent,
        );
        final report = await f.core.reconcileContent();
        expect(
          report.incompleteStaging,
          contains((name: stageId, operationId: request.operationId)),
        );
        expect(
          report.incompleteStaging.every(
            (entry) => !entry.name.startsWith('.reserve-'),
          ),
          isTrue,
        );
      }
      expect(f.core.watermark, before);
      expect(f.core.listArtifacts(f.asset.id).items, isEmpty);
    },
    timeout: captureHangGuard,
  );

  test(
    'capture reports a parent flush failure without registering the orphan',
    () async {
      final request = f.input();
      final before = f.core.watermark;
      final service = f.service(
        await f.connect(),
        store: ContentStore(
          f.ref.path,
          flushArtwork: (path) {
            throw FileSystemException('Injected flush failure', path);
          },
        ),
      );
      await expectLater(service.capture(request), incompleteStorage);
      expect(f.core.watermark, before);
      expect(f.core.listArtifacts(f.asset.id).items, isEmpty);
      final receipt = await f.core.captureOperation(request.operationId);
      expect(receipt.status, CaptureStatus.orphan);
      final id = receipt.artifactId!;
      expect(f.published(id).readAsStringSync(), 'artwork');
      final report = await f.core.reconcileContent();
      expect(report.incompleteStaging, [
        (name: '.reserve-$id', operationId: null),
      ]);
      expect(report.publishedOrphans, [
        (name: id, operationId: request.operationId),
      ]);
    },
  );

  test(
    'partial source read failure retains staging only in the copy pass',
    () async {
      final library = await f.connect();
      final before = f.core.watermark;
      for (final failedPass in [1, 2]) {
        final request = f.input(operation: failedPass);
        var pass = 0;
        final service = f.service(
          library,
          waitForRead: (read) => read,
          openSource: (path) async* {
            if (++pass == failedPass) {
              yield 'art'.codeUnits;
              throw FileSystemException('Injected source read failure', path);
            }
            yield 'artwork'.codeUnits;
          },
        );
        await expectLater(
          service.capture(request),
          sourceFailure('unreadable', 0),
        );
        expect(
          (await f.core.captureOperation(request.operationId)).status,
          CaptureStatus.absent,
        );
        expect(f.hasArtwork, isFalse);
        final report = await f.core.reconcileContent();
        expect(report.publishedOrphans, isEmpty);
        if (failedPass == 1) {
          expect(f.hasStaging, isFalse);
          expect(report.incompleteStaging, isEmpty);
        } else {
          final stage = report.incompleteStaging.single;
          expect(stage.operationId, request.operationId);
          expect(
            File(p.join(f.ref.path, 'staging', stage.name, '0000.bin'))
                .readAsStringSync(),
            'art',
          );
        }
      }
      expect(f.core.watermark, before);
      expect(f.core.listArtifacts(f.asset.id).items, isEmpty);
    },
    timeout: captureHangGuard,
  );
}

Future<void> _junction(String path, String target) async {
  final result = await Process.run('cmd.exe', [
    '/d',
    '/c',
    'mklink',
    '/J',
    path,
    target,
  ]);
  expect(result.exitCode, 0, reason: '${result.stderr}');
}

Future<void> _holdIsolateCapture(
  ({String path, CaptureInput request, SendPort reply}) args,
) async {
  final library = await Library.open(args.path);
  try {
    final service = CaptureService(
      library,
      MutationEngine(
        library.database,
        channel: Channel.agent,
        clock: () => captureTime,
      ),
      afterPublish: (_) async {
        final release = ReceivePort();
        try {
          args.reply.send(release.sendPort);
          await release.first;
        } finally {
          release.close();
        }
      },
    );
    args.reply.send((await service.capture(args.request)).status.wireName);
  } finally {
    library.close();
  }
}

Future<void> _denyReads(String path, Future<void> Function() run) =>
    using((arena) async {
      final handle = CreateFile(
        PCWSTR(path.toNativeUtf16(allocator: arena)),
        GENERIC_READ,
        const FILE_SHARE_MODE(0),
        null,
        OPEN_EXISTING,
        FILE_FLAG_OPEN_REPARSE_POINT,
        null,
      ).value;
      expect(handle, isNot(INVALID_HANDLE_VALUE));
      try {
        await run();
      } finally {
        CloseHandle(handle);
      }
    });
