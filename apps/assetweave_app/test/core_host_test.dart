import 'dart:io';

import 'package:assetweave_app/src/core_host.dart';
import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
