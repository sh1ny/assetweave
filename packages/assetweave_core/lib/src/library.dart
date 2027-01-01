import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import 'coordination_lock.dart';
import 'errors.dart';
import 'library_security.dart';
import 'store/migration.dart';
import 'store/migrations/0001_v1.dart';
import 'store/migrations/0002_catalog.dart';
import 'store/migrations/0003_capture.dart';
import 'store/migrations/0004_game_projects.dart';
import 'store/migrations/0005_decisions.dart';
import 'store/migrations/0006_exports.dart';
import 'store/migrations/0007_game_size.dart';
import 'store/migrations/0008_large_members.dart';
import 'store/startup_wait.dart';
import 'store/transaction.dart';
import 'windows_library_probe.dart'
    show
        NotRegularLocalFile,
        Win32LocationProbe,
        localWindowsDirectory,
        regularFileExistsAtCheckedParent,
        regularLocalFileExists,
        sameWindowsDirectory;

final class PlatformPaths {
  const PlatformPaths({
    required this.bootstrapPointer,
    required this.defaultLibrary,
  });

  factory PlatformPaths.current(Map<String, String> environment) {
    final String? config;
    final String? data;
    if (Platform.isWindows) {
      config = environment['APPDATA'];
      data = environment['LOCALAPPDATA'];
    } else if (Platform.isMacOS) {
      config = _under(environment['HOME'], 'Library', 'Application Support');
      data = config;
    } else {
      return xdgPlatformPaths(environment);
    }
    return PlatformPaths(
      bootstrapPointer: _under(config, 'AssetWeave', 'library.json'),
      defaultLibrary: _under(data, 'AssetWeave'),
    );
  }

  final String? bootstrapPointer;
  final String? defaultLibrary;
}

PlatformPaths xdgPlatformPaths(Map<String, String> environment) {
  final home = environment['HOME'];
  String? base(String key, String fallback) {
    final value = environment[key];
    if (value != null && value.isNotEmpty) return value;
    return home == null || home.isEmpty ? null : p.posix.join(home, fallback);
  }

  final config = base('XDG_CONFIG_HOME', '.config');
  final data = base('XDG_DATA_HOME', '.local/share');
  return PlatformPaths(
    bootstrapPointer: config == null
        ? null
        : p.posix.join(config, 'AssetWeave', 'library.json'),
    defaultLibrary: data == null ? null : p.posix.join(data, 'AssetWeave'),
  );
}

String? _under(String? base, String child, [String? leaf]) =>
    base == null || base.isEmpty ? null : p.join(base, child, leaf);

bool _isAbsolute(String path) =>
    !path.contains('\u0000') && p.isAbsolute(path) && !p.isRootRelative(path);

final class LibraryRef {
  factory LibraryRef(String path, {bool requireDirectory = false}) {
    if (!_isAbsolute(path)) {
      throw const AssetWeaveError.unavailable(
        'The library path must be absolute.',
      );
    }
    return LibraryRef._(path, requireDirectory: requireDirectory);
  }

  const LibraryRef._(
    this.path, {
    this.canonical = false,
    this.existingOnly = false,
    this.requireDirectory = false,
  });

  /// A configured but invalid source is an error, not a reason to fall back.
  factory LibraryRef.resolve({
    String? explicitPath,
    Map<String, String>? environment,
    PlatformPaths? paths,
  }) {
    if (explicitPath != null) return LibraryRef(explicitPath);
    final env = environment ?? Platform.environment;
    final platformPaths = paths ?? PlatformPaths.current(env);
    final configured = _configured(env, platformPaths);
    if (configured != null) return configured;
    if (platformPaths.defaultLibrary case final path?) return LibraryRef(path);
    throw const AssetWeaveError.unavailable(
      'The default library folder is unavailable.',
    );
  }

  /// The desktop wizard is responsible for all unconfigured library creation.
  static LibraryRef? resolveDesktop({
    Map<String, String>? environment,
    PlatformPaths? paths,
  }) {
    final env = environment ?? Platform.environment;
    final platformPaths = paths ?? PlatformPaths.current(env);
    final configured = _configured(env, platformPaths);
    if (configured != null) return configured;
    final path = platformPaths.defaultLibrary;
    if (path == null || !_isAbsolute(path)) return null;
    if (!_checkCatalogFiles(_catalogPath(path))) return null;
    return LibraryRef(path).requireCatalog();
  }

  static LibraryRef? _configured(
    Map<String, String> env,
    PlatformPaths platformPaths,
  ) {
    if (env['ASSETWEAVE_DATA_DIR'] case final override?) {
      return LibraryRef(override).requireCatalog();
    }
    if (platformPaths.bootstrapPointer case final pointer?) {
      if (!_isAbsolute(pointer)) throw _invalidPointer;
      try {
        if (regularLocalFileExists(pointer)) {
          final data = jsonDecode(File(pointer).readAsStringSync());
          if (data case {'library': final String path} when _isAbsolute(path)) {
            return LibraryRef._(path, existingOnly: true);
          }
          throw _invalidPointer;
        }
      } on FormatException {
        throw _invalidPointer;
      } on FileSystemException {
        throw _invalidPointer;
      }
    }
    return null;
  }

  /// Read-only preview. Opening a library checks the location again.
  LibraryLocation checkLocation() => LibrarySecurity.check(path);

  /// Declares that this open cannot initialize a replacement catalog.
  LibraryRef requireCatalog() => existingOnly
      ? this
      : LibraryRef._(path, canonical: canonical, existingOnly: true);

  /// Inspects this choice without creating or migrating a catalog.
  Future<LibraryPreview> preview() => LibraryStartup.preview(path);

  final String path;

  /// A desktop owner must never attach to a different directory on retry.
  final bool canonical;
  final bool existingOnly;
  final bool requireDirectory;
}

enum LibraryPreviewKind { newLibrary, existing, upgrade, occupied, refused }

final class LibraryPreview {
  const LibraryPreview._(
    this.kind,
    this.checks, {
    this.location,
    this.directoryExists = false,
    this.projectCount,
    this.reason,
  });

  final LibraryPreviewKind kind;
  final Map<LibraryLocationRule, LibraryRuleState> checks;
  final LibraryLocation? location;
  final bool directoryExists;
  final int? projectCount;
  final String? reason;
}

final class _OwnerFound implements Exception {
  const _OwnerFound();
}

const _invalidPointer = AssetWeaveError.unavailable(
  'The library settings file is unreadable or has an invalid library path.',
);
const _missingSavedCatalog = AssetWeaveError.unavailable(
  'The saved library catalog is missing.',
);
const _occupiedWithoutCatalog = AssetWeaveError.unavailable(
  'The library folder is non-empty and has no catalog.sqlite.',
);
const _unsafeCatalogFiles = AssetWeaveError.unavailable(
  'The catalog and its companion files must be regular files.',
);
const _unreadableCatalogFiles = AssetWeaveError.unavailable(
  'The catalog or its companion files could not be inspected.',
);
const _windowsOnly = AssetWeaveError.unavailable(
  'AssetWeave libraries are only supported on Windows.',
);
const _migrations = [
  schemaV1,
  schemaV2,
  schemaV3,
  schemaV4,
  schemaV5,
  schemaV6,
  schemaV7,
  schemaV8,
];
String _catalogPath(String directory) => p.join(directory, 'catalog.sqlite');

bool _checkCatalogFiles(String path) {
  try {
    if (Platform.isWindows && localWindowsDirectory(p.dirname(path)) == null) {
      return false;
    }
    final exists = regularFileExistsAtCheckedParent(path);
    for (final suffix in const ['-wal', '-shm', '-journal']) {
      regularFileExistsAtCheckedParent('$path$suffix');
    }
    return exists;
  } on NotRegularLocalFile {
    throw _unsafeCatalogFiles;
  } on FileSystemException {
    throw _unreadableCatalogFiles;
  }
}

Database _openCheckedCatalog(Sqlite3 engine, String path, OpenMode mode) {
  if (!_checkCatalogFiles(path)) throw _missingSavedCatalog;
  return engine.open(path, mode: mode);
}

final class Library {
  Library._(this.database, this.location, this._engine, this._catalogPath);

  final Database database;
  final LibraryLocation location;
  final Sqlite3 _engine;
  final String _catalogPath;

  /// Opens a catalog after checking its location. Flutter callers must keep
  /// this connection and its synchronous operations on a background isolate.
  static Future<Library> open(
    String path, {
    Sqlite3 Function()? loadSqlite,
    StartupWait? wait,
    bool? windows,
    List<String> migrations = _migrations,
    String? ownedPath,
    bool existingOnly = false,
    bool requireDirectory = false,
  }) => _atOpen(() async {
    final startup = await LibraryStartup.prepare(
      path,
      loadSqlite: loadSqlite,
      wait: wait,
      windows: windows,
      migrations: migrations,
      ownedPath: ownedPath,
      existingOnly: existingOnly || ownedPath != null,
      requireDirectory: requireDirectory,
    );
    final db = await startup.connect();
    return Library._(
      db,
      startup.location,
      startup._engine,
      startup.catalogPath,
    );
  });

  int get watermark => _readWatermark(database);

  ChangeWatcher watch() {
    try {
      final reader = _openCheckedCatalog(
        _engine,
        _catalogPath,
        OpenMode.readOnly,
      );
      try {
        _configureProbe(reader);
        return ChangeWatcher._(reader);
      } catch (_) {
        reader.close();
        rethrow;
      }
    } on SqliteException catch (error) {
      throw isSqliteBusy(error) ? busyStorageError : internalStorageError;
    }
  }

  void close() => database.close();
}

/// Validates the location and guarantees that the catalog file exists before
/// either adapter creates coordination state. It holds no SQLite connection.
final class LibraryStartup {
  LibraryStartup._(
    this.location,
    this.catalogPath,
    this._engine,
    this._wait,
    this._schema,
  );

  static LibraryLocation checkLocation(String path, {bool? windows}) {
    if (!(windows ?? Platform.isWindows)) {
      throw _windowsOnly;
    }
    return LibraryRef(path).checkLocation();
  }

  static Future<LibraryPreview> preview(String path) async {
    if (!Platform.isWindows) {
      return LibraryPreview._(
        LibraryPreviewKind.refused,
        {},
        reason: _windowsOnly.message,
      );
    }
    final assessment = LibrarySecurity.inspectWindows(
      path,
      probe: const Win32LocationProbe(),
      executable: Platform.resolvedExecutable,
      environment: Platform.environment,
    );
    final checks = assessment.checks;
    final location = assessment.location;
    if (location == null) {
      return LibraryPreview._(
        LibraryPreviewKind.refused,
        checks,
        reason: assessment.error!.message,
      );
    }
    try {
      return await _atOpen(() async {
        LibrarySecurity.checkContentRoots(location.path);
        final engine = _libraryEngine(sqlite3);
        final catalogPath = _catalogPath(location.path);
        if (!_checkCatalogFiles(catalogPath)) {
          final directory = Directory(location.path);
          final exists = await directory.exists();
          if (exists && !await directory.list(followLinks: false).isEmpty) {
            return LibraryPreview._(
              LibraryPreviewKind.occupied,
              checks,
              directoryExists: true,
              reason: _occupiedWithoutCatalog.message,
            );
          }
          return LibraryPreview._(
            LibraryPreviewKind.newLibrary,
            checks,
            location: location,
            directoryExists: exists,
          );
        }
        final startup = LibraryStartup._(
          location,
          catalogPath,
          engine,
          StartupWait.real(),
          _migrations,
        );
        return startup._withReadGuard(
          () => startup._readCatalog(
            (db) => inTransaction(db, 'BEGIN', () {
              final version = startup._check(db);
              final count = version == 0
                  ? 0
                  : db
                            .select('SELECT count(*) AS count FROM projects')
                            .single['count']
                        as int;
              return LibraryPreview._(
                version < _migrations.length
                    ? LibraryPreviewKind.upgrade
                    : LibraryPreviewKind.existing,
                checks,
                location: location,
                directoryExists: true,
                projectCount: count,
              );
            }),
          ),
        );
      });
    } on AssetWeaveError catch (error) {
      return LibraryPreview._(
        LibraryPreviewKind.refused,
        checks,
        reason: error.message,
      );
    }
  }

  static Future<LibraryStartup> prepare(
    String path, {
    Sqlite3 Function()? loadSqlite,
    StartupWait? wait,
    bool? windows,
    List<String> migrations = _migrations,
    String? ownedPath,
    LibraryLocation? checkedLocation,
    bool existingOnly = false,
    bool requireDirectory = false,
  }) => _atOpen(() async {
    final location = checkedLocation ?? checkLocation(path, windows: windows);
    if (ownedPath != null && !sameWindowsDirectory(ownedPath, location.path)) {
      throw const AssetWeaveError.unavailable(
        'The library folder changed. Close AssetWeave and open it again.',
      );
    }
    LibrarySecurity.checkContentRoots(location.path);
    final engine = _libraryEngine(loadSqlite == null ? sqlite3 : loadSqlite());
    final directory = Directory(location.path);
    final catalogPath = _catalogPath(location.path);
    final existingCatalog = _checkCatalogFiles(catalogPath);
    if (existingOnly) {
      if (!existingCatalog) throw _missingSavedCatalog;
    } else {
      if (requireDirectory) {
        if (!await directory.exists()) {
          throw const AssetWeaveError.unavailable(
            'The selected library folder no longer exists.',
          );
        }
      } else {
        await directory.create();
      }
      if (!existingCatalog) {
        if (!await directory.list(followLinks: false).isEmpty &&
            !_checkCatalogFiles(catalogPath)) {
          throw _occupiedWithoutCatalog;
        }
        try {
          await File(catalogPath).create(exclusive: true);
        } on PathExistsException {
          // A concurrent opener created it. Never truncate its catalog.
        }
      }
    }
    return LibraryStartup._(
      location,
      catalogPath,
      engine,
      wait ?? StartupWait.real(),
      migrations,
    );
  });

  static const _lockName = 'migrate.lock';
  static const _migrationBudget = Duration(seconds: 30);
  static const _sqliteBudget = Duration(seconds: 5);

  final LibraryLocation location;
  final String catalogPath;
  final Sqlite3 _engine;
  final StartupWait _wait;
  final List<String> _schema;

  LibraryRef get ownedRef =>
      LibraryRef._(location.path, canonical: true, existingOnly: true);

  /// An app handoff can interrupt the probe before it waits on a migrator.
  Future<int?> inspect({Future<bool> Function()? handoffBeforeWait}) =>
      _atOpen(() async {
        try {
          return await _withReadGuard(
            _probe,
            handoffBeforeWait: handoffBeforeWait,
          );
        } on _OwnerFound {
          return null;
        }
      });

  Future<Database> connect() async {
    final version = _schema.length;
    final current = await _withReadGuard(
      () => _probe() == version ? _attach() : null,
    );
    if (current != null) return current;

    final lock = (await CoordinationLock.open(
      location.path,
      _lockName,
      create: true,
    ))!;
    try {
      await _acquire(lock, FileLock.exclusive);
      final before = await _waitForSqlite(_probe);
      if (before < version) _migrate();
    } finally {
      await lock.close();
    }
    return _withReadGuard(_attach);
  }

  Future<T> _withReadGuard<T>(
    T Function() read, {
    Future<bool> Function()? handoffBeforeWait,
  }) async {
    CoordinationLock? guard;
    Future<void> takeShared() async {
      guard = await CoordinationLock.open(
        location.path,
        _lockName,
        create: false,
      );
      if (guard case final lock?) {
        await _acquire(
          lock,
          FileLock.shared,
          handoffBeforeWait: handoffBeforeWait,
        );
      }
    }

    try {
      await takeShared();
      return await _waitForSqlite(
        read,
        onBusy: () async {
          // A first migrator can create the lock after our initial check.
          if (guard != null) return false;
          await takeShared();
          return guard != null;
        },
      );
    } finally {
      await guard?.close();
    }
  }

  Future<void> _acquire(
    CoordinationLock lock,
    FileLock mode, {
    Future<bool> Function()? handoffBeforeWait,
  }) async {
    final deadline = _wait.deadline(_migrationBudget);
    if (await lock.tryAcquire(mode)) return;
    if (await handoffBeforeWait?.call() == true) throw const _OwnerFound();
    while (await deadline.retry()) {
      if (await lock.tryAcquire(mode)) return;
    }
    throw migrationBlocked;
  }

  Future<T> _waitForSqlite<T>(
    T Function() work, {
    Future<bool> Function()? onBusy,
  }) async {
    var deadline = _wait.deadline(_sqliteBudget);
    while (true) {
      try {
        return work();
      } on SqliteException catch (error) {
        if (!isSqliteBusy(error)) rethrow;
      }
      if (await onBusy?.call() == true) {
        deadline = _wait.deadline(_sqliteBudget);
        continue;
      }
      if (!await deadline.retry()) throw busyStorageError;
    }
  }

  int _check(Database db) => _checkSchema(db, location.path, _schema.length);

  int _probe() => _readCatalog(_check);

  T _readCatalog<T>(T Function(Database db) action) {
    final probe = _openCheckedCatalog(_engine, catalogPath, OpenMode.readOnly);
    try {
      _configureProbe(probe, busy: 0);
      return action(probe);
    } finally {
      probe.close();
    }
  }

  Database _attach() {
    final db = _openCheckedCatalog(_engine, catalogPath, OpenMode.readWrite);
    try {
      _configureProbe(db, busy: 0);
      if (_check(db) != _schema.length) throw _unsupportedCatalog;
      configureCatalog(db);
      db.execute('PRAGMA busy_timeout=5000');
      return db;
    } catch (_) {
      db.close();
      rethrow;
    }
  }

  void _migrate() {
    final db = _openCheckedCatalog(_engine, catalogPath, OpenMode.readWrite);
    try {
      _configureProbe(db, busy: 0);
      // Set this before the first WAL access. BEGIN EXCLUSIVE alone excludes
      // writers, not idle WAL connections from earlier AssetWeave releases.
      if (db.select('PRAGMA locking_mode=EXCLUSIVE').single['locking_mode'] !=
          'exclusive') {
        throw migrationBlocked;
      }
      migrateCatalog(db, () => _check(db), _schema);
      if (_check(db) != _schema.length) throw _unsupportedCatalog;
    } on SqliteException catch (error) {
      if (isSqliteBusy(error)) throw migrationBlocked;
      rethrow;
    } on AssetWeaveError catch (error) {
      if (error.isBusy) throw migrationBlocked;
      rethrow;
    } finally {
      db.close();
    }
  }
}

Future<T> _atOpen<T>(Future<T> Function() work) async {
  try {
    return await work();
  } on AssetWeaveError {
    rethrow;
  } on FileSystemException {
    throw const AssetWeaveError.unavailable(
      'The library folder could not be opened.',
    );
  } on SqliteException catch (error) {
    if (isSqliteBusy(error)) throw busyStorageError;
    if (error.resultCode == SqlError.SQLITE_NOTADB ||
        error.resultCode == SqlError.SQLITE_CORRUPT) {
      throw _unsupportedCatalog;
    }
    throw internalStorageError;
  } catch (_) {
    throw internalStorageError;
  }
}

/// Reads committed catalog changes on one connection. The caller schedules
/// each poll and closes the watcher before closing the library.
final class ChangeWatcher {
  ChangeWatcher._(this._reader)
    : _version = _readDataVersion(_reader),
      _watermark = _readWatermark(_reader);

  final Database _reader;
  int _version;
  int _watermark;

  /// Returns a new audited watermark, or null if no audit write is visible.
  int? poll() => protectStorage(() {
    final version = _readDataVersion(_reader);
    if (version == _version) return null;
    final watermark = _readWatermark(_reader);
    _version = version;
    if (watermark == _watermark) return null;
    return _watermark = watermark;
  });

  void close() => _reader.close();
}

int _readDataVersion(Database db) =>
    db.select('PRAGMA data_version').single['data_version'] as int;

int _readWatermark(Database db) =>
    db
            .select('SELECT watermark FROM mutation_clock WHERE id = 1')
            .single['watermark']
        as int;

const _unsupportedEngine = AssetWeaveError.unavailable(
  'This SQLite build does not meet the library requirements.',
);
const _unsupportedCatalog = AssetWeaveError.unavailable(
  'The catalog is not a supported AssetWeave database.',
);

void _configureProbe(Database db, {int busy = 5000}) =>
    db.execute('PRAGMA busy_timeout=$busy; PRAGMA trusted_schema=OFF;');

Sqlite3 _libraryEngine(Sqlite3 engine) {
  if (engine.version.versionNumber < 3051003) throw _unsupportedEngine;
  _checkCompileOptions(engine);
  _checkAsciiLower(engine);
  return engine;
}

void _checkCompileOptions(Sqlite3 engine) {
  var fts5 = false;
  var dqsDisabled = false;
  for (final option in engine.compileOptions) {
    switch (option) {
      case 'ENABLE_FTS5':
        fts5 = true;
      case 'DQS=0':
        dqsDisabled = true;
      case 'ENABLE_ICU':
        throw _unsupportedEngine;
    }
  }
  if (!fts5 || !dqsDisabled) throw _unsupportedEngine;
}

void _checkAsciiLower(Sqlite3 engine) {
  try {
    final probe = engine.openInMemory();
    try {
      if (probe
              .select('SELECT lower(char(192)) = char(192) AS ascii_only')
              .single['ascii_only'] !=
          1) {
        throw _unsupportedEngine;
      }
    } finally {
      probe.close();
    }
  } on SqliteException {
    throw _unsupportedEngine;
  }
}

int _checkSchema(Database db, String path, int supportedVersion) {
  final version = db.userVersion;
  if (version > supportedVersion) {
    throw const AssetWeaveError.unavailable(
      'This library was created by a newer AssetWeave.',
    );
  }
  if (version < 0) throw _unsupportedCatalog;
  if (version == 0) {
    if (db
        .select(
          "SELECT 1 FROM sqlite_schema WHERE name NOT GLOB 'sqlite_*' LIMIT 1",
        )
        .isNotEmpty) {
      throw _unsupportedCatalog;
    }
    for (final folder in ['artwork', 'staging']) {
      final entry = FileSystemEntity.typeSync(
        p.join(path, folder),
        followLinks: false,
      );
      if (entry != FileSystemEntityType.notFound) {
        throw const AssetWeaveError.unavailable(
          'The library has existing content but no initialized catalog.',
        );
      }
    }
  } else {
    // user_version is not exclusive to AssetWeave. Do not configure a
    // writable database until its expected tables exist.
    final hasAssetCatalog = version >= 2;
    final hasCapture = version >= 3;
    final hasGameProjects = version >= 4;
    final hasDecisions = version >= 5;
    final hasExports = version >= 6;
    final hasGameSize = version >= 7;
    final tables = db.select('''
      SELECT count(*) AS present FROM sqlite_schema WHERE type = 'table' AND name IN (
        'mutation_clock', 'authorities', 'audit_events', 'projects', 'project_revisions'
        ${hasAssetCatalog ? ''',
        'assets', 'asset_revisions', 'slots', 'slot_revisions', 'candidates', 'candidate_revisions'
        ''' : ''}
        ${hasCapture ? ''',
        'artifacts', 'artifact_revisions', 'content_members', 'capture_receipts',
        'provenance_assertions', 'provenance_revisions', 'input_edges', 'input_edge_revisions'
        ''' : ''}
        ${hasGameProjects ? ''',
        'game_projects', 'game_project_agent_targets'
        ''' : ''}
        ${hasDecisions ? ''',
        'candidate_reviews', 'slot_selections', 'asset_stage_decisions'
        ''' : ''}
        ${hasExports ? ''',
        'slot_export_targets', 'export_claims', 'exports', 'export_member_journal'
        ''' : ''}
        ${hasGameSize ? ''',
        'game_size_settings', 'slot_footprints'
        ''' : ''}
      )
    ''').single['present'];
    final expected = switch (version) {
      1 => 5,
      2 => 11,
      3 => 19,
      4 => 21,
      5 => 24,
      6 => 28,
      _ => 30,
    };
    if (tables != expected) throw _unsupportedCatalog;
  }
  return version;
}
