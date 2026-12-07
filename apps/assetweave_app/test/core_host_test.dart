import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:assetweave_app/src/catalog_session.dart';
import 'package:assetweave_app/src/core_host.dart';
import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reports a forbidden location as unavailable', () async {
    final drive = Directory.systemTemp.absolute.path.substring(0, 3);
    final session = CatalogSession(
      connect: () => IsolateCoreHost.open(ref: LibraryRef(drive)),
      schedule: (_, _) => () {},
    );
    addTearDown(() async {
      await session.close();
      session.dispose();
    });

    await session.open();

    expect(session.state, CatalogState.unavailable);
    expect(session.available, isFalse);
    expect(
      session.loadError,
      'A drive root cannot be used as the library folder.',
    );
  }, skip: !Platform.isWindows);

  test('opens the desktop catalog at the canonical location', () async {
    final root = await Directory.systemTemp.createTemp('assetweave-host-path-');
    addTearDown(() => root.delete(recursive: true));
    final ref = LibraryRef('${root.path}\\.\\library');
    final session = CatalogSession(
      connect: () => IsolateCoreHost.open(ref: ref),
      schedule: (_, _) => () {},
    );
    addTearDown(() async {
      await session.close();
      session.dispose();
    });

    await session.open();

    final actual = '${root.resolveSymbolicLinksSync()}\\library';
    expect(session.state, CatalogState.ready);
    expect(session.libraryPath, actual);
    expect(File('$actual\\catalog.sqlite').existsSync(), isTrue);
  }, skip: !Platform.isWindows);

  test(
    'the isolate observes a committed catalog write on explicit poll',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'assetweave-host-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final ref = LibraryRef(directory.uri.resolve('library').toFilePath());
      final time = DateTime.utc(2026, 12, 4, 9);
      final host = await IsolateCoreHost.open(ref: ref, fixedTime: time);
      try {
        final before = await host.create(CreateProjectInput(name: 'Zulu'));
        expect(await host.poll(), 1);
        final writer = await AssetWeave.open(
          ref,
          channel: Channel.agent,
          clock: () => time,
        );
        addTearDown(writer.close);
        final added = writer.createProject(CreateProjectInput(name: 'alpha'));
        expect(await host.poll(), 2);
        expect(await host.poll(), isNull);
        final after = await host.window(1, before.id);
        expect(after.items.map((row) => row.id), [added.id, before.id]);
        expect(after.selected?.id, before.id);
        expect(await host.projectsCreatedAfter(1, [added.id, before.id]), {
          added.id,
        });
      } finally {
        await host.close();
      }
      await expectLater(host.poll(), throwsA(isA<CoreHostLost>()));
    },
  );

  test(
    'an exited host releases the operation lease for same-ID retry',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'assetweave-lease-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final ref = LibraryRef(directory.uri.resolve('library').toFilePath());
      final now = DateTime.utc(2026, 12, 4);
      final app = await AssetWeave.open(
        ref,
        channel: Channel.app,
        clock: () => now,
      );
      addTearDown(app.close);
      final project = app.createProject(CreateProjectInput(name: 'Harbor'));
      final asset = app.createAsset(
        project.id,
        CreateCatalogInput(name: 'Gate'),
      );
      final member = File.fromUri(directory.uri.resolve('gate.png'))
        ..writeAsBytesSync([5, 0, 3]);
      final input = CaptureInput(
        operationId: 'aa5bd1a2-c48c-4121-be50-735566619490',
        projectId: project.id,
        assetId: asset.id,
        kind: 'png',
        name: 'Gate',
        sources: [FileSource(member.path)],
      );
      final entered = ReceivePort();
      addTearDown(entered.close);
      final first = await IsolateCoreHost.open(
        ref: ref,
        fixedTime: now,
        captureReaders: _pauseReads(entered.sendPort),
      );
      addTearDown(first.close);
      final lost = expectLater(
        first.capture(input),
        throwsA(isA<CoreHostLost>()),
      );
      await entered.first;
      expect(
        (await app.captureOperation(input.operationId)).status,
        CaptureStatus.inProgress,
      );
      first.worker.kill(priority: Isolate.immediate);
      await lost;
      expect(
        (await app.captureOperation(input.operationId)).status,
        CaptureStatus.absent,
      );
      final second = await IsolateCoreHost.open(ref: ref, fixedTime: now);
      addTearDown(second.close);
      final success = await second.capture(input);
      expect(success.status, CaptureStatus.committed);
      expect(app.readArtifactOriginal(success.artifactId!, 0), [5, 0, 3]);
      expect(
        app.listArtifacts(asset.id).items.single.operationId,
        input.operationId,
      );
    },
    skip: !Platform.isWindows,
  );
}

CaptureReaderPool _pauseReads(SendPort entered) => CaptureReaderPool(
  limit: 1,
  waitForRead: (read) {
    read.ignore();
    entered.send(null);
    return Completer<bool>().future;
  },
);
