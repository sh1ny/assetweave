import 'dart:convert';
import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_core/src/library.dart'
    show Library, xdgPlatformPaths;
import 'package:assetweave_core/src/store/migration.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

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
      expect(created.database.userVersion, 1);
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
    expect(db.userVersion, 1);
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
    expect(library.database.userVersion, 1);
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
      expect(recovered.database.userVersion, 1);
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
              'newer' => 2,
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
