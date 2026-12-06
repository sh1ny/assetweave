@TestOn('windows')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_core/src/capture/capture_service.dart';
import 'package:assetweave_core/src/content/content_store.dart';
import 'package:assetweave_core/src/coordination_lock.dart';
import 'package:assetweave_core/src/library.dart' show Library;
import 'package:assetweave_core/src/mutation/mutation.dart' show MutationEngine;
import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:win32/win32.dart';

import 'fixtures/capture_fixture.dart';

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
      final child = await Process.start(Platform.resolvedExecutable, [
        'run',
        '--verbosity=error',
        'test/fixtures/capture_process.dart',
        f.ref.path,
        f.asset.projectId,
        f.asset.id,
        op,
        f.source.path,
        captureTime.toIso8601String(),
      ], workingDirectory: Directory.current.path);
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
