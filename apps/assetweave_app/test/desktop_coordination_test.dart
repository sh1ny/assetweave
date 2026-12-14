import 'dart:async';
import 'dart:io';

import 'package:assetweave_app/src/catalog_session.dart';
import 'package:assetweave_app/src/core_host.dart';
import 'package:assetweave_app/src/desktop_coordinator.dart';
import 'package:assetweave_app/src/windows_window.dart';
import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_core/src/library.dart' show Library;
import 'package:assetweave_core/src/store/migrations/0001_v1.dart';
import 'package:flutter_test/flutter_test.dart';

final _time = DateTime.utc(2026, 12, 5);
DateTime _clock() => _time;
const _hangGuard = Timeout(Duration(minutes: 5));

Future<DesktopCoordinator> _coordinator(
  LibraryRef ref, {
  FutureOr<void> Function()? onFocus,
}) async {
  final actor = await DesktopCoordinator.start(
    ref: ref,
    fixedTime: _time,
    onFocus: onFocus ?? () {},
    onFault: () => fail('The request inbox failed.'),
    onLost: () => fail('The desktop coordination isolate exited.'),
  );
  addTearDown(actor.close);
  return actor;
}

Future<Directory> _library() async {
  final directory = await Directory.systemTemp.createTemp(
    'desktop coordination ',
  );
  addTearDown(() => directory.delete(recursive: true));
  return directory;
}

void main() {
  test('A busy startup can reopen only on Check again', () async {
    final directory = await Directory.systemTemp.createTemp('desktop retry ');
    addTearDown(() => directory.delete(recursive: true));
    final time = DateTime.utc(2026, 12, 5);
    final ref = LibraryRef(directory.path);
    Future<void> Function()? pending;
    var blocked = true;
    final session = CatalogSession(
      clock: () => time,
      connect: () async {
        if (blocked) throw const CoreBusy();
        return IsolateCoreHost.open(ref: ref, fixedTime: time);
      },
      schedule: (_, callback) {
        pending = callback;
        return () => pending = null;
      },
    );
    addTearDown(() async {
      await session.close();
      session.dispose();
    });

    await session.open();
    expect(session.state, CatalogState.unavailable);
    blocked = false;
    await pending?.call();
    expect(session.state, CatalogState.unavailable);
    expect(session.libraryPath, isNull);
    await session.open();
    expect(session.state, CatalogState.ready);
  }, skip: !Platform.isWindows);

  test(
    'A refused upgrade can reopen only on Check again',
    () async {
      final directory = await _library();
      final ref = LibraryRef(directory.path);
      final legacy = await Library.open(ref.path, migrations: [schemaV1]);
      var released = false;
      addTearDown(() {
        if (!released) legacy.close();
      });
      final primary = await _coordinator(ref);
      final session = CatalogSession(
        clock: _clock,
        connect: () async => IsolateCoreHost.open(
          ref: (await primary.claim())!,
          fixedTime: _time,
        ),
        schedule: (_, _) => () {},
      );
      addTearDown(() async {
        await session.close();
        session.dispose();
      });

      await session.open();
      expect(session.state, CatalogState.unavailable);
      expect(session.loadError, contains('close the other AssetWeave'));
      expect(session.loadError, isNot(contains(ref.path)));
      legacy.close();
      released = true;
      expect(session.state, CatalogState.unavailable);
      await session.open();
      expect(session.state, CatalogState.ready);
    },
    skip: !Platform.isWindows,
    timeout: _hangGuard,
  );

  test(
    'Alias launch restores the owned window',
    () async {
      final directory = await _library();
      final ref = LibraryRef(directory.path);
      final focused = Completer<void>();
      final activation = <String>[];
      final primary = await _coordinator(
        ref,
        onFocus: () async {
          await restoreAndFocus(
            isMinimized: () async => true,
            restore: () async => activation.add('restore'),
            focus: () async => activation.add('focus'),
          );
          focused.complete();
        },
      );
      final owned = (await primary.claim())!;
      final core = await AssetWeave.open(
        owned,
        channel: Channel.app,
        clock: _clock,
      );
      addTearDown(core.close);
      final created = core.createProject(CreateProjectInput(name: 'Harbor'));
      final alias = LibraryRef('${directory.path}\\.\\');
      final contender = await _coordinator(alias);
      expect(await contender.claim(), isNull);
      await focused.future;
      expect(activation, ['restore', 'focus']);
      expect(core.getProject(created.id).name, 'Harbor');
    },
    skip: !Platform.isWindows,
    timeout: _hangGuard,
  );

  test('Focus delivered before readiness is handled once', () async {
    final focus = DesktopFocus();
    await focus.request();
    await focus.request();
    var windowActivations = 0;
    await focus.ready(() async => windowActivations++);
    expect(windowActivations, 1);
    await focus.request();
    expect(windowActivations, 2);
  });

  test(
    'a failed identity retirement still releases the desktop lease',
    () async {
      final directory = await _library();
      final ref = LibraryRef(directory.path);
      final primary = await DesktopCoordinator.start(
        ref: ref,
        fixedTime: _time,
        onFocus: () {},
        onFault: () => fail('The request inbox failed.'),
        onLost: () => fail('The desktop coordination isolate exited.'),
      );
      final owned = (await primary.claim())!;
      final identity = File.fromUri(
        Directory(owned.path).uri.resolve('run/app.json'),
      );
      if (await identity.exists()) await identity.delete();
      final badEntry = await Directory(identity.path).create();
      try {
        await expectLater(primary.close(), throwsA(isA<AssetWeaveError>()));
      } finally {
        await badEntry.delete();
      }
      final next = await _coordinator(ref);
      expect(await next.claim(), isNotNull);
    },
    skip: !Platform.isWindows,
    timeout: _hangGuard,
  );

  test(
    'Catalog failure leaves desktop ownership with the first window',
    () async {
      final directory = await _library();
      final ref = LibraryRef(directory.path);
      final activated = Completer<void>();
      final primary = await _coordinator(ref, onFocus: activated.complete);
      var unavailable = true;
      final session = CatalogSession(
        clock: _clock,
        connect: () async {
          final owned = (await primary.claim())!;
          if (unavailable) {
            throw const AssetWeaveError.unavailable(
              'Close the other app and try again.',
            );
          }
          return IsolateCoreHost.open(ref: owned, fixedTime: _time);
        },
        schedule: (_, _) => () {},
      );
      addTearDown(() async {
        await session.close();
        session.dispose();
      });
      await session.open();
      expect(session.state, CatalogState.unavailable);
      final contender = await _coordinator(ref);
      expect(await contender.claim(), isNull);
      await activated.future;
      unavailable = false;
      await session.open();
      expect(session.state, CatalogState.ready);
    },
    skip: !Platform.isWindows,
    timeout: _hangGuard,
  );

  test('A missing catalog keeps the unavailable alert', () async {
    final directory = await _library();
    final kept = File.fromUri(directory.uri.resolve('artwork/keep'));
    await kept.create(recursive: true);
    await kept.writeAsString('kept');
    final actor = await _coordinator(LibraryRef(directory.path));
    final session = CatalogSession(
      clock: _clock,
      connect: () async =>
          IsolateCoreHost.open(ref: (await actor.claim())!, fixedTime: _time),
      schedule: (_, _) => () {},
    );
    addTearDown(() async {
      await session.close();
      session.dispose();
    });
    await session.open();
    expect(session.state, CatalogState.unavailable);
    expect(session.loadError, contains('no catalog.sqlite'));
    expect(session.loadError, isNot(contains(directory.path)));
    expect(await kept.readAsString(), 'kept');
    expect(
      await File.fromUri(directory.uri.resolve('catalog.sqlite')).exists(),
      isFalse,
    );
  }, skip: !Platform.isWindows);

  test('Pre-claim refusals never create ownership', () async {
    final directory = await _library();
    final catalog = File.fromUri(directory.uri.resolve('catalog.sqlite'));
    await catalog.writeAsString('not SQLite');
    final ref = LibraryRef(directory.path);
    final first = await _coordinator(ref);
    final second = await _coordinator(ref);
    for (final actor in [first, second]) {
      await expectLater(actor.claim(), throwsA(isA<AssetWeaveError>()));
    }
    expect(
      await Directory.fromUri(directory.uri.resolve('locks')).exists(),
      isFalse,
    );
    expect(await catalog.readAsString(), 'not SQLite');
  }, skip: !Platform.isWindows);

  for (final refused in [false, true]) {
    test(
      'Closing while a claim is pending (${refused ? 'refused' : 'granted'})',
      () async {
        final directory = await _library();
        final ref = LibraryRef(directory.path);
        final catalog = File.fromUri(directory.uri.resolve('catalog.sqlite'));
        if (refused) await catalog.writeAsString('not SQLite');
        final actor = await _coordinator(ref);
        final claim = actor.claim();
        final close = actor.close();
        final closed = expectLater(close, completes);
        final checked = refused
            ? expectLater(claim, throwsA(isA<AssetWeaveError>()))
            : expectLater(claim, completion(isA<LibraryRef>()));
        await (checked, closed).wait;
        if (!refused) {
          final next = await _coordinator(ref);
          expect(await next.claim(), isA<LibraryRef>());
        }
      },
      skip: !Platform.isWindows,
      timeout: _hangGuard,
    );
  }
}
