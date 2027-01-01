@TestOn('windows')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_core/src/library.dart' show Library;
import 'package:assetweave_core/src/store/migration.dart';
import 'package:assetweave_core/src/store/migrations/0001_v1.dart';
import 'package:assetweave_core/src/store/migrations/0008_large_members.dart';
import 'package:assetweave_core/src/store/startup_wait.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'fixtures/dart_process.dart';
import 'fixtures/legacy_catalog.dart';

const _hangGuard = Timeout(Duration(minutes: 5));
final _unavailable = isA<AssetWeaveError>().having(
  (error) => error.code,
  'code',
  AssetWeaveErrorCode.serviceUnavailable,
);

void main() {
  late Directory root;
  late File catalog;
  late File migrationLock;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('assetweave coordination ');
    addTearDown(() => root.delete(recursive: true));
    catalog = File.fromUri(root.uri.resolve('catalog.sqlite'));
    migrationLock = File.fromUri(root.uri.resolve('locks/migrate.lock'));
  });

  void seedEmptyWal() {
    final db = sqlite3.open(catalog.path);
    try {
      expect(
        db.select('PRAGMA journal_mode=WAL').single['journal_mode'],
        'wal',
      );
    } finally {
      db.close();
    }
  }

  test('Large files: Protect both versions', () async {
    (await Library.open(root.path, migrations: throughSeven)).close();
    final legacy = await _child('legacy', catalog.path);
    await legacy.expectReady('ready 7');
    await expectLater(
      Library.open(root.path).then((value) => value.close()),
      throwsA(_unavailable),
    );
    await legacy.close();
    final old = await Library.open(root.path, migrations: throughSeven);
    expect(old.database.userVersion, 7);
    old.close();
    final current = await Library.open(root.path);
    expect(current.database.userVersion, 8);
    current.close();
    final bytes = catalog.readAsBytesSync();
    await expectLater(
      Library.open(root.path, migrations: throughSeven),
      throwsA(
        _unavailable.having(
          (e) => e.message,
          'message',
          'This library was created by a newer AssetWeave.',
        ),
      ),
    );
    expect(catalog.readAsBytesSync(), bytes);
  }, timeout: _hangGuard);

  test('a full catalog rolls back the member rebuild', () async {
    final old = await Library.open(root.path, migrations: throughSeven);
    try {
      final db = old.database;
      db.execute('VACUUM');
      final pages = db.select('PRAGMA page_count').single['page_count'];
      db.execute('PRAGMA max_page_count=$pages');
      expect(
        () => migrateCatalog(db, () => db.userVersion, [
          ...throughSeven,
          schemaV8,
        ]),
        throwsA(
          isA<SqliteException>().having(
            (e) => e.resultCode,
            'code',
            SqlError.SQLITE_FULL,
          ),
        ),
      );
      expect(db.userVersion, 7);
      expect(db.select('SELECT * FROM content_members'), isEmpty);
      expect(db.select('PRAGMA foreign_key_check'), isEmpty);
    } finally {
      old.close();
    }
    final retry = await Library.open(root.path);
    addTearDown(retry.close);
    expect(retry.database.userVersion, 8);
  }, timeout: _hangGuard);

  for (var version = 1; version <= 7; version++) {
    test(
      'catalog v$version reaches the same version as a new library',
      () async {
        (await Library.open(
          root.path,
          migrations: throughSeven.take(version).toList(),
        )).close();
        final upgraded = await Library.open(root.path);
        addTearDown(upgraded.close);
        expect(upgraded.database.userVersion, 8);
        expect(upgraded.database.select('PRAGMA foreign_key_check'), isEmpty);
      },
      timeout: _hangGuard,
    );
  }

  test('An idle legacy process prevents an upgrade until it exits', () async {
    (await Library.open(root.path, migrations: [schemaV1])).close();
    final legacy = await _child('legacy', catalog.path);
    await legacy.expectReady('ready 1');
    final open = Library.open(root.path).then((opened) => opened.close());
    await expectLater(
      open,
      throwsA(
        _unavailable.having(
          (error) => error.message,
          'path-free instruction',
          allOf(
            contains('close the other AssetWeave'),
            isNot(contains(root.path)),
          ),
        ),
      ),
    );
    final before = sqlite3.open(catalog.path, mode: OpenMode.readOnly);
    try {
      expect(before.userVersion, 1);
      expect(
        before.select(
          "SELECT name FROM sqlite_schema WHERE name='candidate_revisions'",
        ),
        isEmpty,
      );
    } finally {
      before.close();
    }

    await legacy.close();
    final opened = await Library.open(root.path);
    addTearDown(opened.close);
    expect(opened.database.userVersion, greaterThan(1));
    expect(opened.watermark, 0);
  }, timeout: _hangGuard);

  for (final (label, current) in [
    ('An invalid migration lock stops a pending migration', false),
    ('An invalid migration lock stops a current-schema open', true),
  ]) {
    test(label, () async {
      if (current) {
        (await Library.open(root.path)).close();
      } else {
        seedEmptyWal();
      }
      await migrationLock.parent.create();
      await migrationLock.writeAsString('invalid lock state');
      final before = await catalog.readAsBytes();
      await expectLater(
        Library.open(root.path).then((opened) => opened.close()),
        throwsA(
          _unavailable.having(
            (error) => error.message,
            'redacted message',
            isNot(contains(root.path)),
          ),
        ),
      );
      expect(await migrationLock.readAsString(), 'invalid lock state');
      expect(await catalog.readAsBytes(), before);
    }, timeout: _hangGuard);
  }

  test('A directory in place of a migration lock is not changed', () async {
    (await Library.open(root.path)).close();
    await migrationLock.delete();
    final wrongType = await Directory(migrationLock.path).create();
    final preserved = File.fromUri(wrongType.uri.resolve('keep'));
    await preserved.writeAsString('not coordination state');
    final before = await catalog.readAsBytes();

    await expectLater(
      Library.open(root.path).then((opened) => opened.close()),
      throwsA(
        _unavailable.having(
          (error) => error.message,
          'redacted message',
          isNot(contains(root.path)),
        ),
      ),
    );
    expect(await preserved.readAsString(), 'not coordination state');
    expect(await catalog.readAsBytes(), before);
  });

  test('Two openers apply a migration once', () async {
    final opened = await Future.wait([
      Library.open(root.path),
      Library.open(root.path),
    ], cleanUp: (library) => library.close());
    for (final library in opened) {
      addTearDown(library.close);
      expect(library.database.userVersion, greaterThan(0));
      expect(
        library.database
            .select(
              "SELECT name FROM sqlite_schema WHERE name='capture_receipts'",
            )
            .single['name'],
        'capture_receipts',
      );
    }
  }, timeout: _hangGuard);

  test(
    'A held migration lock waits until release or the injected deadline',
    () async {
      seedEmptyWal();
      await migrationLock.parent.create();
      final owner = await migrationLock.open(mode: FileMode.append);
      try {
        await owner.lock(FileLock.exclusive, 0, 1);
        var elapsed = Duration.zero;
        final timeout = StartupWait(
          elapsed: () => elapsed,
          pause: (_) async => elapsed = const Duration(seconds: 30),
        );
        await expectLater(
          Library.open(
            root.path,
            wait: timeout,
          ).then((opened) => opened.close()),
          throwsA(
            _unavailable.having(
              (error) => error.message,
              'message',
              contains('try again'),
            ),
          ),
        );
        final before = sqlite3.open(catalog.path, mode: OpenMode.readOnly);
        try {
          expect(before.userVersion, 0);
        } finally {
          before.close();
        }
        final waiting = Completer<void>();
        final resume = Completer<void>();
        final release = StartupWait(
          elapsed: () => elapsed,
          pause: (_) {
            if (!waiting.isCompleted) waiting.complete();
            return resume.future;
          },
        );
        final opening = Library.open(root.path, wait: release);
        await waiting.future;
        await owner.unlock(0, 1);
        resume.complete();
        final opened = await opening;
        addTearDown(opened.close);
        expect(opened.database.userVersion, greaterThan(0));
      } finally {
        await owner.close();
      }
      expect(await migrationLock.length(), 0);
    },
    timeout: _hangGuard,
  );

  test(
    'Death before migration commit leaves the old schema recoverable',
    () async {
      (await Library.open(root.path, migrations: [schemaV1])).close();
      final migrator = await _child('crash', catalog.path, migrationLock.path);
      await migrator.expectReady('ready 2');
      await migrator.kill();
      final reopened = await Library.open(root.path, migrations: [schemaV1]);
      addTearDown(reopened.close);
      expect(reopened.database.userVersion, 1);
      expect(
        reopened.database.select(
          "SELECT name FROM sqlite_schema WHERE name='partial_upgrade'",
        ),
        isEmpty,
      );
      expect(await migrationLock.length(), 0);
    },
    timeout: _hangGuard,
  );

  test(
    'Compatible processes share a catalog without holding its migration lock',
    () async {
      final ref = LibraryRef(root.path);
      final fixed = DateTime.utc(2026, 12, 5);
      DateTime clock() => fixed;
      final app = await AssetWeave.open(
        ref,
        channel: Channel.app,
        clock: clock,
      );
      addTearDown(app.close);
      final legacy = await _child('legacy', catalog.path);
      final info = app.workspaceInfo(projectId: null, version: '0.0.0');
      final version =
          (info['library'] as Map<String, Object?>)['schemaVersion'];
      await legacy.expectReady('ready $version');
      final agent = await AssetWeave.open(
        ref,
        channel: Channel.agent,
        clock: clock,
      );
      addTearDown(agent.close);
      final entry = agent.createProject(CreateProjectInput(name: 'Harbor'));
      expect(app.getProject(entry.id).name, 'Harbor');
      final probe = await migrationLock.open(mode: FileMode.append);
      try {
        await probe.lock(FileLock.exclusive, 0, 1);
      } finally {
        await probe.close();
      }
      await legacy.close();
    },
    timeout: _hangGuard,
  );

  test('SQLite startup busy clears before its deadline', () async {
    (await Library.open(root.path)).close();
    final busy = sqlite3.open(catalog.path);
    var stopped = false;
    try {
      busy.execute('PRAGMA locking_mode=EXCLUSIVE; BEGIN EXCLUSIVE');
      final wait = StartupWait(
        elapsed: () => Duration.zero,
        pause: (_) async {
          busy.close();
          stopped = true;
        },
      );
      final opened = await Library.open(root.path, wait: wait);
      addTearDown(opened.close);
      expect(stopped, isTrue);
      expect(opened.database.userVersion, greaterThan(0));
    } finally {
      if (!stopped) busy.close();
    }
  }, timeout: _hangGuard);

  test('A non-Windows open creates nothing', () async {
    final library = root.uri.resolve('unsupported').toFilePath();
    await expectLater(
      Library.open(library, windows: false),
      throwsA(
        _unavailable.having(
          (error) => error.message,
          'reason',
          contains('only supported on Windows'),
        ),
      ),
    );
    expect(await root.list().isEmpty, isTrue);
  });

  test('Normal and forced exit leave a reusable app lock', () async {
    final ref = LibraryRef(root.path);
    final fixed = DateTime.utc(2026, 12, 5);
    DateTime clock() => fixed;
    final lock = File.fromUri(root.uri.resolve('locks/app.lock'));
    for (final terminate in [false, true]) {
      final child = await _child('desktop', root.path);
      await child.expectReady('ready desktop');
      expect(await lock.length(), 0);
      expect(await DesktopOwnership.claim(ref, clock: clock), isNull);
      if (terminate) {
        await child.kill();
      } else {
        await child.close();
      }
      final restarted = (await DesktopOwnership.claim(ref, clock: clock))!;
      try {
        expect(await lock.length(), 0);
      } finally {
        await restarted.close();
      }
    }
  }, timeout: _hangGuard);
}

Future<_Child> _child(String mode, String catalog, [String? lock]) async {
  final child = _Child(
    await startDart([
      Directory.current.uri
          .resolve('test/fixtures/coordination_process.dart')
          .toFilePath(),
      mode,
      catalog,
      ?lock,
    ]),
  );
  addTearDown(child.kill);
  return child;
}

final class _Child {
  _Child(this.process)
    : output = StreamIterator(
        process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
      ),
      diagnostics = process.stderr.transform(utf8.decoder).join();

  final Process process;
  final StreamIterator<String> output;
  final Future<String> diagnostics;
  bool _exited = false;

  Future<void> expectReady(String expected) async {
    if (!await output.moveNext()) {
      fail(
        'The child exited ${await process.exitCode} before $expected: '
        '${await diagnostics}',
      );
    }
    expect(output.current, expected);
  }

  Future<void> close() async {
    await process.stdin.close();
    final code = await process.exitCode;
    _exited = true;
    await output.cancel();
    expect(code, 0, reason: await diagnostics);
  }

  Future<void> kill() async {
    if (_exited) return;
    process.kill();
    await process.exitCode;
    _exited = true;
    await output.cancel();
    await diagnostics;
  }
}
