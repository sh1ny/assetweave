import 'dart:convert';
import 'dart:io';

import 'package:assetweave_app/src/catalog_session.dart';
import 'package:assetweave_app/src/core_host.dart';
import 'package:assetweave_app/src/preferences.dart';
import 'package:assetweave_app/src/setup_draft.dart';
import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter_test/flutter_test.dart';

import 'session_test.dart' show ManualTicks;

void main() {
  test('leaves malformed or invalid setup settings unchanged', () async {
    final folder = await Directory.systemTemp.createTemp('assetweave-prefs-');
    addTearDown(() => folder.delete(recursive: true));
    final ref = LibraryRef(folder.uri.resolve('library').toFilePath());
    final at = DateTime.utc(2026, 12, 8);
    DateTime clock() => at;
    final core = await AssetWeave.open(ref, channel: Channel.app, clock: clock);
    core.close();
    final file = File.fromUri(Directory(ref.path).uri.resolve('settings.json'));
    for (final contents in ['{', '{"setup":{"step":42}}']) {
      await file.writeAsString(contents);
      final session = CatalogSession(
        connect: () => LocalCoreHost.open(ref, clock: clock),
        clock: clock,
        schedule: (_, _) => () {},
      );
      try {
        await session.open();
        await session.chooseTheme(ThemeChoice.light);
        expect(session.available, isTrue);
        expect(session.settingsError, isNotNull);
        expect(await file.readAsString(), contents);
      } finally {
        await session.close();
        session.dispose();
      }
    }
  });

  test(
    'refuses redirected settings before reading or replacing them',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'assetweave-settings-path-',
      );
      addTearDown(() => root.delete(recursive: true));
      final library = await Directory.fromUri(root.uri.resolve('library/'))
          .create();
      final target = await Directory.fromUri(root.uri.resolve('target/'))
          .create();
      final keep = await File.fromUri(target.uri.resolve('keep'))
          .writeAsString('keep');
      final settings = await LibraryPreferences.read(library.path);
      final redirected = Directory.fromUri(
        library.uri.resolve('settings.json'),
      );
      final link = await Process.run('cmd.exe', [
        '/d',
        '/c',
        'mklink',
        '/J',
        redirected.path,
        target.path,
      ]);
      expect(link.exitCode, 0, reason: '${link.stderr}');
      addTearDown(() => redirected.delete());

      final refused = isA<FileSystemException>().having(
        (error) => error.message,
        'reason',
        contains('regular local file'),
      );
      await expectLater(
        LibraryPreferences.read(library.path),
        throwsA(refused),
      );
      await expectLater(
        settings.save(ThemeChoice.dark, null),
        throwsA(refused),
      );
      expect(await keep.readAsString(), 'keep');
      expect(await library.list(followLinks: false).length, 1);
      expect(settings.theme, ThemeChoice.system);
    },
    skip: !Platform.isWindows,
  );

  test(
    'serializes draft and preference changes without losing other settings',
    () async {
      final folder = await Directory.systemTemp.createTemp('assetweave-prefs-');
      addTearDown(() => folder.delete(recursive: true));
      final file = File.fromUri(folder.uri.resolve('settings.json'));
      await file.writeAsString('{"extra":{"retained":true}}');
      final preferences = await LibraryPreferences.read(folder.path);
      final draft = SetupDraft(firstRun: true)..visit(SetupStep.game);
      final theme = preferences.save(ThemeChoice.dark, null);
      final save = preferences.saveSetup(draft);
      final backdrop = preferences.save(null, StageBackdrop.white);
      draft.visit(SetupStep.agents);
      await Future.wait([theme, save, backdrop]);
      final reopened = await LibraryPreferences.read(folder.path);
      expect(reopened.setup?.step, SetupStep.game);
      expect(reopened.theme, ThemeChoice.dark);
      expect(reopened.backdrop, StageBackdrop.white);
      expect(
        jsonDecode(await file.readAsString()),
        containsPair('extra', {'retained': true}),
      );
    },
  );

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
