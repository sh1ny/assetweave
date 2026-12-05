import 'dart:io';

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
}
