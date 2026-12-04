import 'dart:convert';
import 'dart:io';

import 'package:assetweave_app/src/catalog_session.dart';
import 'package:assetweave_app/src/core_host.dart';
import 'package:assetweave_app/src/preferences.dart';
import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter_test/flutter_test.dart';

import 'session_test.dart' show ManualTicks;

void main() {
  test(
    'reopens a library with independent preferences and no catalog write',
    () async {
      final folder = await Directory.systemTemp.createTemp('assetweave-prefs-');
      addTearDown(() => folder.delete(recursive: true));
      final ref = LibraryRef(folder.uri.resolve('library').toFilePath());
      final date = DateTime.utc(2026, 12, 4);
      DateTime clock() => date;
      final ticks = ManualTicks();
      CatalogSession session() => CatalogSession(
        connect: () => LocalCoreHost.open(ref, clock: clock),
        clock: clock,
        schedule: ticks.schedule,
      );
      final first = session();
      final observer = await AssetWeave.open(
        ref,
        channel: Channel.agent,
        clock: clock,
      );
      addTearDown(observer.close);
      final watcher = observer.watchCatalog();
      addTearDown(watcher.close);
      final settings = File(
        '${ref.path}${Platform.pathSeparator}settings.json',
      );
      await settings.writeAsString('{"otherSetting":"keep"}');
      try {
        await first.open();
        await first.chooseBackdrop(StageBackdrop.black);
        await first.chooseTheme(ThemeChoice.light);
      } finally {
        await first.close();
      }
      final reopened = session();
      try {
        await reopened.open();
        expect(reopened.theme, ThemeChoice.light);
        expect(reopened.backdrop, StageBackdrop.black);
        expect(
          (jsonDecode(await settings.readAsString())
              as Map<String, Object?>)['otherSetting'],
          'keep',
        );
        expect(observer.watermark, 0);
        expect(watcher.poll(), isNull);
      } finally {
        await reopened.close();
      }
    },
  );
}
