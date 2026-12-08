import 'dart:convert';
import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_core/src/library.dart'
    show Library, xdgPlatformPaths;
import 'package:assetweave_core/src/store/migration.dart';
import 'package:assetweave_core/src/store/migrations/0001_v1.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

const _catalogVersion = 4;
const _fixtureProjectId = '40128321-d4df-436b-a17a-9af7a31d2b63';
const _fixtureTime = '2026-12-05T00:00:00.000Z';

void main() {
  late Directory root;
  late String libraryPath;
  late File catalog;
  late File pointer;
  late PlatformPaths paths;

  setUp(() {
    root = Directory.systemTemp.createTempSync('assetweave-library-');
    addTearDown(() => root.deleteSync(recursive: true));
    libraryPath = p.join(root.path, 'library');
    catalog = File(p.join(libraryPath, 'catalog.sqlite'));
    pointer = File(p.join(root.path, 'profile', 'AssetWeave', 'library.json'));
    paths = PlatformPaths(
      bootstrapPointer: pointer.path,
      defaultLibrary: p.join(root.path, 'default'),
    );
  });

  final unavailable = isA<AssetWeaveError>().having(
    (error) => error.code,
    'code',
    AssetWeaveErrorCode.serviceUnavailable,
  );

  test('uses the home defaults for empty XDG paths', () {
    final paths = xdgPlatformPaths({
      'HOME': '/home/test',
      'XDG_CONFIG_HOME': '',
      'XDG_DATA_HOME': '',
    });
    expect(
      paths.bootstrapPointer,
      '/home/test/.config/AssetWeave/library.json',
    );
    expect(paths.defaultLibrary, '/home/test/.local/share/AssetWeave');
  });

  test('refuses a library whose parent is missing', () async {
    final missingParent = p.join(root.path, 'missing');
    final nested = p.join(missingParent, 'library');
    await expectLater(Library.open(nested), throwsA(unavailable));
    expect(Directory(missingParent).existsSync(), isFalse);
  });

  test('opens a canonical fixed-drive location', () async {
    final canonicalRoot = root.resolveSymbolicLinksSync();
    final requested = '${root.path}${p.separator}.${p.separator}library';
    final library = await Library.open(requested);
    addTearDown(library.close);
    expect(library.location.path, p.join(canonicalRoot, 'library'));
    expect(catalog.existsSync(), isTrue);
  }, skip: !Platform.isWindows);

  test('refuses files as a parent or target', () async {
    final existing = File(libraryPath)..writeAsStringSync('keep');
    await expectLater(
      Library.open(libraryPath),
      throwsA(
        unavailable.having(
          (error) => error.message,
          'message',
          'The library folder path points to a file.',
        ),
      ),
    );
    await expectLater(
      Library.open(p.join(libraryPath, 'library')),
      throwsA(
        unavailable.having(
          (error) => error.message,
          'message',
          'The library folder must have an existing, readable parent.',
        ),
      ),
    );
    expect(existing.readAsStringSync(), 'keep');
    expect(root.listSync(), hasLength(1));
  }, skip: !Platform.isWindows);

  test('refuses an unsupported SQLite build before creating files', () async {
    for (final missing in ['ENABLE_FTS5', 'DQS=0']) {
      await expectLater(
        () async {
          final library = await Library.open(
            libraryPath,
            loadSqlite: () => _WithoutCompileOption(missing),
          );
          library.close();
        },
        throwsA(
          unavailable.having(
            (error) => error.message,
            'message',
            'This SQLite build does not meet the library requirements.',
          ),
        ),
      );
      expect(Directory(libraryPath).existsSync(), isFalse);
      expect(catalog.existsSync(), isFalse);
    }
  });

  test(
    'refuses non-ASCII SQLite folding before creating or migrating a catalog',
    () async {
      Future<void> openWithUnicodeLower() async {
        final opened = await Library.open(
          libraryPath,
          loadSqlite: () => const _WithoutCompileOption('', unicodeLower: true),
        );
        opened.close();
      }

      final unsupported = unavailable.having(
        (error) => error.message,
        'message',
        'This SQLite build does not meet the library requirements.',
      );
      await expectLater(openWithUnicodeLower(), throwsA(unsupported));
      expect(Directory(libraryPath).existsSync(), isFalse);

      Directory(libraryPath).createSync();
      sqlite3.open(catalog.path).close();
      await expectLater(openWithUnicodeLower(), throwsA(unsupported));
      final raw = sqlite3.open(catalog.path, mode: OpenMode.readOnly);
      try {
        expect(raw.userVersion, 0);
        expect(raw.select('SELECT name FROM sqlite_schema'), isEmpty);
      } finally {
        raw.close();
      }
    },
  );

  test('resolves explicit, environment, pointer and default in order', () {
    pointer.parent.createSync(recursive: true);
    pointer.writeAsStringSync(jsonEncode({'library': libraryPath}));
    final explicit = p.join(root.path, 'explicit');
    final envPath = p.join(root.path, 'environment');
    final env = {'ASSETWEAVE_DATA_DIR': envPath};

    expect(
      LibraryRef.resolve(
        explicitPath: explicit,
        environment: env,
        paths: paths,
      ).path,
      explicit,
    );
    expect(LibraryRef.resolve(environment: env, paths: paths).path, envPath);
    expect(
      LibraryRef.resolve(environment: const {}, paths: paths).path,
      libraryPath,
    );
    pointer.deleteSync();
    expect(
      LibraryRef.resolve(environment: const {}, paths: paths).path,
      paths.defaultLibrary,
    );
  });

  test(
    'refuses missing pointer and owned catalogs without creating files',
    () async {
      final at = DateTime.utc(2026, 12, 8);
      DateTime clock() => at;
      final reason = unavailable.having(
        (error) => error.message,
        'reason',
        'The saved library catalog is missing.',
      );
      pointer.parent.createSync(recursive: true);
      final contents = jsonEncode({'library': libraryPath});
      pointer.writeAsStringSync(contents);
      final saved = LibraryRef.resolve(environment: const {}, paths: paths);
      final folder = Directory(libraryPath);
      await expectLater(
        AssetWeave.open(
          saved,
          channel: Channel.app,
          clock: clock,
        ).then((core) => core.close()),
        throwsA(reason),
      );
      expect(await folder.exists(), isFalse);
      await folder.create();
      await expectLater(
        DesktopOwnership.claim(
          saved,
          clock: clock,
        ).then((owner) async => owner?.close()),
        throwsA(reason),
      );
      expect(await folder.list().toList(), isEmpty);
      expect(await pointer.readAsString(), contents);
      expect(await Directory(paths.defaultLibrary!).exists(), isFalse);

      final owner = (await DesktopOwnership.claim(
        LibraryRef(libraryPath),
        clock: clock,
      ))!;
      addTearDown(owner.close);
      await catalog.delete();
      await expectLater(
        AssetWeave.open(
          owner.ref,
          channel: Channel.app,
          clock: clock,
        ).then((core) => core.close()),
        throwsA(reason),
      );
      expect(await catalog.exists(), isFalse);
    },
    skip: !Platform.isWindows,
  );

  test(
    'requires the explicitly selected creation directory to remain present',
    () async {
      final at = DateTime.utc(2026, 12, 8);
      DateTime clock() => at;
      final folder = await Directory(libraryPath).create();
      final ref = LibraryRef(folder.path, requireDirectory: true);
      expect((await ref.preview()).directoryExists, isTrue);
      await folder.delete();
      await expectLater(
        DesktopOwnership.claim(
          ref,
          clock: clock,
        ).then((owner) => owner?.close()),
        throwsA(unavailable),
      );
      expect(await folder.exists(), isFalse);
      await expectLater(
        AssetWeave.open(
          ref,
          channel: Channel.app,
          clock: clock,
        ).then((core) => core.close()),
        throwsA(unavailable),
      );
      expect(await folder.exists(), isFalse);
      await folder.create();
      final core = await AssetWeave.open(
        ref,
        channel: Channel.app,
        clock: clock,
      );
      core.close();
      expect(await catalog.exists(), isTrue);
    },
    skip: !Platform.isWindows,
  );

  for (final suffix in ['', '-wal', '-shm', '-journal']) {
    test(
      'refuses redirected catalog files before preview or open (catalog.sqlite$suffix)',
      () async {
        final ref = LibraryRef(libraryPath);
        if (suffix.isEmpty) {
          await Directory(libraryPath).create();
        } else {
          (await Library.open(libraryPath)).close();
          final companion = File('${catalog.path}$suffix');
          if (await companion.exists()) await companion.delete();
        }
        final outside = await Directory(p.join(root.path, 'outside')).create();
        final sentinel = File(p.join(outside.path, 'keep'));
        await sentinel.writeAsString('untouched');
        final redirected = Directory('${catalog.path}$suffix');
        final link = await Process.run('cmd.exe', [
          '/d',
          '/c',
          'mklink',
          '/J',
          redirected.path,
          outside.path,
        ]);
        expect(link.exitCode, 0, reason: '${link.stderr}');
        addTearDown(() async {
          if (await redirected.exists()) await redirected.delete();
        });

        final preview = await ref.preview();
        const reason =
            'The catalog and its companion files must be regular files.';
        expect(preview.kind, LibraryPreviewKind.refused);
        expect(preview.reason, reason);
        await expectLater(
          Library.open(libraryPath).then((opened) => opened.close()),
          throwsA(
            unavailable.having((error) => error.message, 'reason', reason),
          ),
        );
        expect(await sentinel.readAsString(), 'untouched');
        expect(await outside.list().map((entry) => entry.path).toList(), [
          sentinel.path,
        ]);
        expect(await redirected.exists(), isTrue);
      },
      skip: !Platform.isWindows,
    );
  }

  test('counts an older catalog without upgrading and refuses an unsupported catalog', () async {
    final old = await Library.open(libraryPath, migrations: [schemaV1]);
    old.database.execute(
      'INSERT INTO projects (id, name, notes, revision, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?)',
      [_fixtureProjectId, 'Harbor', '', 1, _fixtureTime, _fixtureTime],
    );
    old.close();

    final ref = LibraryRef(libraryPath);
    final preview = await ref.preview();
    expect(preview.kind, LibraryPreviewKind.upgrade);
    expect(preview.projectCount, 1);
    final raw = sqlite3.open(catalog.path);
    try {
      expect(raw.userVersion, 1);
      raw.userVersion = 999;
    } finally {
      raw.close();
    }
    final unsupported = await ref.preview();
    expect(unsupported.kind, LibraryPreviewKind.refused);
    expect(
      unsupported.reason,
      'This library was created by a newer AssetWeave.',
    );
    expect(unsupported.projectCount, isNull);
    expect(await File(p.join(libraryPath, 'settings.json')).exists(), isFalse);
  }, skip: !Platform.isWindows);

  test('previews new and occupied folders without creating metadata', () async {
    final ref = LibraryRef(libraryPath);
    expect((await ref.preview()).kind, LibraryPreviewKind.newLibrary);
    expect(await Directory(libraryPath).exists(), isFalse);
    final entry = File(p.join(libraryPath, 'other'));
    await entry.create(recursive: true);
    await entry.writeAsString('keep');
    expect((await ref.preview()).kind, LibraryPreviewKind.occupied);
    expect(await entry.readAsString(), 'keep');
    expect(await catalog.exists(), isFalse);
    expect(await Directory(p.join(libraryPath, 'locks')).exists(), isFalse);
  }, skip: !Platform.isWindows);

  test(
    'rejects invalid or unreadable pointers without opening the default',
    () {
      pointer.parent.createSync(recursive: true);
      for (final body in ['{', '{"library": 3}', '{"library": "relative"}']) {
        pointer.writeAsStringSync(body);
        expect(
          () => LibraryRef.resolve(environment: const {}, paths: paths),
          throwsA(unavailable),
        );
      }
      pointer.deleteSync();
      Directory(pointer.path).createSync();
      expect(
        () => LibraryRef.resolve(environment: const {}, paths: paths),
        throwsA(unavailable),
      );
      expect(Directory(paths.defaultLibrary!).existsSync(), isFalse);
    },
  );

  test('rejects relative explicit and environment paths', () async {
    final relative = p.join(p.basename(root.path), 'library');
    final candidates = [
      relative,
      if (Platform.isWindows) ...[r'\' + relative, 'C:$relative'],
    ];
    for (final candidate in candidates) {
      expect(
        () => LibraryRef.resolve(
          explicitPath: candidate,
          environment: const {},
          paths: paths,
        ),
        throwsA(unavailable),
      );
      expect(
        () => LibraryRef.resolve(
          environment: {'ASSETWEAVE_DATA_DIR': candidate},
          paths: paths,
        ),
        throwsA(unavailable),
      );
      await expectLater(Library.open(candidate), throwsA(unavailable));
      expect(Directory(candidate).existsSync(), isFalse);
    }
  });

  test('bootstraps and reopens a WAL catalog', () async {
    final created = await Library.open(libraryPath);
    try {
      expect(created.database.userVersion, _catalogVersion);
      expect(created.watermark, 0);
      // A sentinel row distinguishes a reopen from destructive reinitialization.
      created.database.execute(
        "INSERT INTO projects VALUES ('sentinel', 'Project', '', 1, 'at', 'at')",
      );
    } finally {
      created.close();
    }
    final reopened = await Library.open(libraryPath);
    addTearDown(reopened.close);
    final db = reopened.database;
    expect(db.userVersion, _catalogVersion);
    expect(db.select('SELECT id FROM projects').single['id'], 'sentinel');
    expect(db.select('PRAGMA journal_mode').single['journal_mode'], 'wal');
    expect(db.select('PRAGMA foreign_keys').single['foreign_keys'], 1);
    expect(db.select('PRAGMA synchronous').single['synchronous'], 2);
    expect(db.select('PRAGMA busy_timeout').single['timeout'], 5000);
    expect(db.select('PRAGMA trusted_schema').single['trusted_schema'], 0);
    expect(sqlite3.version.versionNumber, greaterThanOrEqualTo(3051003));
    db.execute('CREATE VIRTUAL TABLE temp.search_probe USING fts5(body)');
    expect(
      () => db.select('SELECT "not_a_known_column"'),
      throwsA(isA<SqliteException>()),
    );
  });

  test('migrates an empty version-zero catalog', () async {
    Directory(libraryPath).createSync();
    sqlite3.open(catalog.path).close();
    final library = await Library.open(libraryPath);
    addTearDown(library.close);
    expect(library.database.userVersion, _catalogVersion);
    expect(library.watermark, 0);
  });

  test(
    'recovers a catalog snapshot taken during its first migration',
    () async {
      Directory(libraryPath).createSync();
      final working = p.join(root.path, 'working.sqlite');
      final database = sqlite3.open(working);
      final mode = <Object?>[];
      var spilledWal = false;
      try {
        database.execute('PRAGMA cache_size=2');
        database.createFunction(
          functionName: 'snapshot_open_transaction',
          argumentCount: const AllowedArgumentCount(1),
          function: (args) {
            mode.add(args.single);
            File(working).copySync(catalog.path);
            for (final suffix in ['-wal', '-journal']) {
              final file = File('$working$suffix');
              if (file.existsSync()) {
                if (suffix == '-wal') spilledWal = file.lengthSync() > 32;
                file.copySync('${catalog.path}$suffix');
              }
            }
            return null;
          },
        );
        migrateCatalog(database, () => database.userVersion, const [
          '''
        CREATE TABLE interrupted (data BLOB) STRICT;
        INSERT INTO interrupted VALUES (zeroblob(131072));
        SELECT snapshot_open_transaction(journal_mode) FROM pragma_journal_mode;
      ''',
        ]);
      } finally {
        database.close();
      }

      expect(mode, ['wal']);
      expect(spilledWal, isTrue);
      final recovered = await Library.open(libraryPath);
      addTearDown(recovered.close);
      expect(recovered.database.userVersion, _catalogVersion);
      expect(recovered.watermark, 0);
      expect(
        recovered.database.select(
          "SELECT name FROM sqlite_schema WHERE name='interrupted'",
        ),
        isEmpty,
      );
    },
  );

  for (final entry in ['artwork', 'staging']) {
    test('refuses an empty catalog beside existing content ($entry)', () async {
      final content = Directory(p.join(libraryPath, entry))
        ..createSync(recursive: true);
      final artwork = File(p.join(content.path, 'keep.bin'))
        ..writeAsBytesSync([34, 7]);
      sqlite3.open(catalog.path).close();
      final before = catalog.readAsBytesSync();
      await expectLater(Library.open(libraryPath), throwsA(unavailable));
      expect(catalog.readAsBytesSync(), before);
      expect(artwork.readAsBytesSync(), [34, 7]);
    });
  }

  for (final entry in ['artwork', 'staging', 'unrelated.txt']) {
    test(
      'refuses occupied directories without creating a catalog ($entry)',
      () async {
        Directory(libraryPath).createSync();
        final occupied = p.join(libraryPath, entry);
        if (entry == 'unrelated.txt') {
          File(occupied).writeAsStringSync('keep');
        } else {
          Directory(occupied).createSync();
        }
        await expectLater(
          Library.open(libraryPath),
          throwsA(
            unavailable.having(
              (error) => error.message,
              'message',
              contains('non-empty'),
            ),
          ),
        );
        expect(Directory(libraryPath).listSync().map((entry) => entry.path), [
          occupied,
        ]);
      },
    );
  }

  for (final fixture in ['newer', 'unversioned', 'foreign-v1', 'corrupt']) {
    test(
      'rejects unsupported catalogs without writing to them ($fixture)',
      () async {
        Directory(libraryPath).createSync();
        if (fixture == 'corrupt') {
          catalog.writeAsStringSync('not an SQLite file');
        } else {
          final database = sqlite3.open(catalog.path);
          try {
            database.execute('CREATE TABLE other (id INTEGER PRIMARY KEY)');
            database.userVersion = switch (fixture) {
              'newer' => _catalogVersion + 1,
              'foreign-v1' => 1,
              _ => 0,
            };
          } finally {
            database.close();
          }
        }
        final before = catalog.readAsBytesSync();
        await expectLater(Library.open(libraryPath), throwsA(unavailable));
        expect(catalog.readAsBytesSync(), before);
        expect(Directory(libraryPath).listSync().map((entry) => entry.path), [
          catalog.path,
        ]);
      },
    );
  }

  test('an empty candidate foreign key may precede its parent', () {
    final db = sqlite3.openInMemory();
    addTearDown(db.close);
    db.execute('''
      PRAGMA foreign_keys = ON;
      CREATE TABLE slots (
        id TEXT PRIMARY KEY, selected TEXT,
        FOREIGN KEY (selected, id) REFERENCES candidates(id, slot_id)
          DEFERRABLE INITIALLY DEFERRED
      ) STRICT;
      CREATE TABLE candidates (
        id TEXT PRIMARY KEY, slot_id TEXT NOT NULL REFERENCES slots(id),
        artifact_id TEXT NOT NULL REFERENCES artifacts(id),
        UNIQUE (id, slot_id)
      ) STRICT;
      INSERT INTO slots (id) VALUES ('slot');
    ''');
    expect(db.select('PRAGMA foreign_key_check'), isEmpty);
    db.execute('''
      CREATE TABLE artifacts (id TEXT PRIMARY KEY) STRICT;
      INSERT INTO artifacts VALUES ('artifact');
      INSERT INTO candidates VALUES ('candidate', 'slot', 'artifact');
      UPDATE slots SET selected = 'candidate';
    ''');
    expect(db.select('PRAGMA foreign_key_check'), isEmpty);
    expect(
      db.select('SELECT selected FROM slots').single['selected'],
      'candidate',
    );
    expect(
      () => db.execute(
        "INSERT INTO candidates VALUES ('other', 'slot', 'missing')",
      ),
      throwsA(isA<SqliteException>()),
    );
  });

  test(
    'upgrades an M1 catalog without changing projects or audit history',
    () async {
      Directory(libraryPath).createSync();
      final original = sqlite3.open(catalog.path);
      try {
        original.execute(schemaV1);
        original.userVersion = 1;
        original.execute('INSERT INTO projects VALUES (?, ?, ?, 1, ?, ?)', [
          _fixtureProjectId,
          'M1 project',
          ' original notes ',
          _fixtureTime,
          _fixtureTime,
        ]);
        original.execute(
          '''
        INSERT INTO audit_events VALUES
          (1, 'app', ?, 'project', ?, 'null', '{"name":"M1 project"}', NULL, NULL)
        ''',
          [_fixtureTime, _fixtureProjectId],
        );
        original.execute(
          'INSERT INTO project_revisions VALUES (?, 1, ?, ?, 1)',
          [_fixtureProjectId, 'M1 project', ' original notes '],
        );
        original.execute('UPDATE mutation_clock SET watermark = 1');
      } finally {
        original.close();
      }

      final core = await AssetWeave.open(
        LibraryRef(libraryPath),
        channel: Channel.app,
        clock: () => DateTime.parse(_fixtureTime),
      );
      addTearDown(core.close);
      final snapshot = core.projectHistory(_fixtureProjectId).items.single;
      expect(
        snapshot.snapshot.toJson(),
        core.getProject(_fixtureProjectId).toJson(),
      );
      expect(snapshot.snapshot.notes, ' original notes ');
      expect(snapshot.actor, Channel.app);
      expect(snapshot.at, _fixtureTime);
      expect(core.watermark, 1);
      final upgraded = sqlite3.open(catalog.path);
      addTearDown(upgraded.close);
      expect(upgraded.userVersion, _catalogVersion);
      expect(
        upgraded
            .select('SELECT id, after_json FROM audit_events')
            .single['after_json'],
        '{"name":"M1 project"}',
      );
      expect(upgraded.select('SELECT id FROM assets'), isEmpty);
      expect(upgraded.select('PRAGMA foreign_key_check'), isEmpty);
      final asset = core.createAsset(
        _fixtureProjectId,
        CreateCatalogInput(name: 'Sprite'),
      );
      expect(core.getAsset(asset.id).projectId, _fixtureProjectId);
      expect(core.watermark, 2);
    },
  );

  test(
    'rejects an incomplete catalog at the current version before writing',
    () async {
      Directory(libraryPath).createSync();
      final db = sqlite3.open(catalog.path);
      try {
        db.execute(schemaV1);
        db.userVersion = _catalogVersion;
      } finally {
        db.close();
      }
      final original = catalog.readAsBytesSync();
      await expectLater(
        Library.open(libraryPath),
        throwsA(
          unavailable.having(
            (error) => error.message,
            'message',
            'The catalog is not a supported AssetWeave database.',
          ),
        ),
      );
      expect(catalog.readAsBytesSync(), original);
      expect(File('${catalog.path}-wal').existsSync(), isFalse);
    },
  );

  test(
    'retains catalog records and history against direct SQL edits',
    () async {
      final lib = await Library.open(libraryPath);
      addTearDown(lib.close);
      final db = lib.database;
      db.execute('''
      INSERT INTO projects VALUES ('project', 'Project', '', 1, 'at', 'at');
      INSERT INTO assets (id, project_id, name, created_at, updated_at)
        VALUES ('asset', 'project', 'Asset', 'at', 'at');
      INSERT INTO slots (id, asset_id, name, normalized_name, created_at, updated_at)
        VALUES ('slot', 'asset', 'Slot', 'slot', 'at', 'at'),
               ('other-slot', 'asset', 'Other slot', 'other-slot', 'at', 'at');
      INSERT INTO artifacts
        (id, operation_id, asset_id, project_id, kind, name, captured_at, recorded_by)
        VALUES ('artifact', 'operation', 'asset', 'project', 'opaque', 'Art', 'at', 'app');
      INSERT INTO candidates (id, slot_id, artifact_id, placed_at)
        VALUES ('candidate', 'slot', 'artifact', 'at');
      INSERT INTO audit_events (id, actor, recorded_at, target_type, target_id, before_json, after_json)
        VALUES (1, 'app', 'at', 'asset', 'asset', 'null', '{}'),
               (2, 'app', 'at', 'slot', 'slot', 'null', '{}'),
               (3, 'app', 'at', 'candidate', 'candidate', 'null', '{}');
      INSERT INTO asset_revisions (asset_id, revision, name, notes, audit_event_id)
        VALUES ('asset', 1, 'Asset', '', 1);
      INSERT INTO slot_revisions (slot_id, revision, name, normalized_name, notes, audit_event_id)
        VALUES ('slot', 1, 'Slot', 'slot', '', 2);
      INSERT INTO candidate_revisions (candidate_id, revision, review_state, hidden, audit_event_id)
        VALUES ('candidate', 1, 'unreviewed', 0, 3);
    ''');
      const tables = [
        'assets',
        'slots',
        'candidates',
        'asset_revisions',
        'slot_revisions',
        'candidate_revisions',
      ];
      final original = {
        for (final table in tables) table: db.select('SELECT * FROM $table'),
      };
      final forbidden = isA<SqliteException>().having(
        (error) => error.extendedResultCode,
        'code',
        SqlExtendedError.SQLITE_CONSTRAINT_TRIGGER,
      );
      for (final sql in [
        for (final table in tables) ...[
          'DELETE FROM $table',
          'INSERT OR REPLACE INTO $table SELECT * FROM $table',
          if (table.endsWith('_revisions'))
            'UPDATE $table SET revision = revision + 1',
        ],
        for (final (table, keys) in [
          ('assets', ['id', 'project_id', 'created_at']),
          ('slots', ['id', 'asset_id', 'created_at']),
          ('candidates', ['id', 'slot_id', 'artifact_id', 'placed_at']),
        ])
          for (final key in keys) "UPDATE $table SET $key = 'replacement'",
        """
      INSERT OR REPLACE INTO slots (id, asset_id, name, normalized_name, created_at, updated_at)
        VALUES ('replacement-slot', 'asset', 'SLOT', 'slot', 'at', 'at')
      """,
        """
      UPDATE OR REPLACE slots SET normalized_name = 'slot' WHERE id = 'other-slot'
      """,
        """
      INSERT OR REPLACE INTO candidates (id, slot_id, artifact_id, placed_at)
        VALUES ('other-candidate', 'slot', 'artifact', 'at')
      """,
        "INSERT OR REPLACE INTO asset_revisions (asset_id, revision, name, notes, audit_event_id) VALUES ('asset', 2, 'changed', '', 1)",
        "INSERT OR REPLACE INTO slot_revisions (slot_id, revision, name, normalized_name, notes, audit_event_id) VALUES ('slot', 2, 'changed', 'changed', '', 2)",
        "INSERT OR REPLACE INTO candidate_revisions (candidate_id, revision, review_state, hidden, audit_event_id) VALUES ('candidate', 2, 'rejected', 1, 3)",
      ]) {
        expect(() => db.execute(sql), throwsA(forbidden), reason: sql);
      }
      for (final table in tables) {
        expect(db.select('SELECT * FROM $table'), original[table]);
      }
    },
  );

  test('redacts an unexpected failure to load SQLite', () async {
    await expectLater(
      Library.open(
        libraryPath,
        loadSqlite: () => throw ArgumentError(
          'Cannot load ${p.join(root.path, 'sqlite3.dll')}',
        ),
      ),
      throwsA(
        unavailable.having((error) => error.toEnvelope(), 'envelope', {
          'error': {
            'code': 'SERVICE_UNAVAILABLE',
            'message': 'AssetWeave could not complete the request.',
          },
        }),
      ),
    );
    expect(Directory(libraryPath).existsSync(), isFalse);
  });

  test('serializes only the validation error fields', () {
    final error = AssetWeaveError.invalidField(
      'members.2.sha256',
      'Expected a digest.',
    );
    expect(error.toEnvelope(), {
      'error': {
        'code': 'INVALID_REQUEST',
        'message': 'Invalid request.',
        'issues': [
          {'path': 'members.2.sha256', 'message': 'Expected a digest.'},
        ],
      },
    });
  });
}

final class _WithoutCompileOption implements Sqlite3 {
  const _WithoutCompileOption(this.missing, {this.unicodeLower = false});

  final String missing;
  final bool unicodeLower;

  @override
  Version get version => sqlite3.version;

  @override
  Iterable<String> get compileOptions =>
      sqlite3.compileOptions.where((option) => option != missing);

  @override
  Database openInMemory({String? vfs}) {
    final db = sqlite3.openInMemory(vfs: vfs);
    if (unicodeLower) {
      db.createFunction(
        functionName: 'lower',
        function: (args) => (args[0] as String).toLowerCase(),
      );
    }
    return db;
  }

  @override
  Database open(
    String filename, {
    String? vfs,
    OpenMode mode = OpenMode.readWriteCreate,
    bool uri = false,
    bool? mutex,
  }) => sqlite3.open(filename, vfs: vfs, mode: mode, uri: uri, mutex: mutex);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
