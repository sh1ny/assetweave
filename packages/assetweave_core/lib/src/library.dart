import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import 'errors.dart';
import 'library_security.dart';
import 'store/migration.dart';
import 'store/migrations/0001_v1.dart';
import 'store/migrations/0002_catalog.dart';
import 'store/transaction.dart';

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
  factory LibraryRef(String path) {
    if (!_isAbsolute(path)) {
      throw const AssetWeaveError.unavailable(
        'The library path must be absolute.',
      );
    }
    return LibraryRef._(path);
  }

  const LibraryRef._(this.path);

  /// A configured but invalid source is an error, not a reason to fall back.
  factory LibraryRef.resolve({
    String? explicitPath,
    Map<String, String>? environment,
    PlatformPaths? paths,
  }) {
    if (explicitPath != null) return LibraryRef(explicitPath);
    final env = environment ?? Platform.environment;
    if (env['ASSETWEAVE_DATA_DIR'] case final override?) {
      return LibraryRef(override);
    }
    final platformPaths = paths ?? PlatformPaths.current(env);
    if (platformPaths.bootstrapPointer case final pointer?) {
      if (!_isAbsolute(pointer)) throw _invalidPointer;
      try {
        if (FileSystemEntity.typeSync(pointer, followLinks: false) !=
            FileSystemEntityType.notFound) {
          final data = jsonDecode(File(pointer).readAsStringSync());
          if (data case {'library': final String path} when _isAbsolute(path)) {
            return LibraryRef._(path);
          }
          throw _invalidPointer;
        }
      } on FormatException {
        throw _invalidPointer;
      } on FileSystemException {
        throw _invalidPointer;
      }
    }
    if (platformPaths.defaultLibrary case final path?) return LibraryRef(path);
    throw const AssetWeaveError.unavailable(
      'The default library folder is unavailable.',
    );
  }

  /// Read-only preview. Opening a library checks the location again.
  LibraryLocation checkLocation() => LibrarySecurity.check(path);

  final String path;
}

const _invalidPointer = AssetWeaveError.unavailable(
  'The library settings file is unreadable or has an invalid library path.',
);
const _migrations = [schemaV1, schemaV2];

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
  }) async {
    try {
      final location = LibraryRef(path).checkLocation();
      LibrarySecurity.checkContentRoots(location.path);
      final directory = Directory(location.path);
      final engine = loadSqlite == null ? sqlite3 : loadSqlite();
      if (engine.version.versionNumber < 3051003) throw _unsupportedEngine;
      _checkCompileOptions(engine);
      _checkAsciiLower(engine);
      await directory.create();
      final catalog = File(p.join(directory.path, 'catalog.sqlite'));
      var exists = await catalog.exists();
      if (!exists && !await directory.list(followLinks: false).isEmpty) {
        // Another opener may have created the catalog during the scan.
        exists = await catalog.exists();
        if (!exists) {
          throw const AssetWeaveError.unavailable(
            'The library folder is non-empty and has no catalog.sqlite.',
          );
        }
      }

      if (exists) {
        final probe = engine.open(catalog.path, mode: OpenMode.readOnly);
        try {
          _configureProbe(probe);
          _checkSchema(probe, directory.path);
        } finally {
          probe.close();
        }
      }

      final db = engine.open(
        catalog.path,
        mode: exists ? OpenMode.readWrite : OpenMode.readWriteCreate,
      );
      try {
        _configureProbe(db);
        migrateCatalog(db, () => _checkSchema(db, directory.path), _migrations);
        return Library._(db, location, engine, catalog.path);
      } catch (_) {
        db.close();
        rethrow;
      }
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

  int get watermark => _readWatermark(database);

  ChangeWatcher watch() {
    try {
      final reader = _engine.open(_catalogPath, mode: OpenMode.readOnly);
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

void _configureProbe(Database db) =>
    db.execute('PRAGMA busy_timeout=5000; PRAGMA trusted_schema=OFF;');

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

int _checkSchema(Database db, String path) {
  final version = db.userVersion;
  if (version > _migrations.length) {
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
    final tables = db.select('''
      SELECT count(*) AS present FROM sqlite_schema WHERE type = 'table' AND name IN (
        'mutation_clock', 'authorities', 'audit_events', 'projects', 'project_revisions'
        ${hasAssetCatalog ? ''',
        'assets', 'asset_revisions', 'slots', 'slot_revisions', 'candidates', 'candidate_revisions'
        ''' : ''}
      )
    ''').single['present'];
    if (tables != (hasAssetCatalog ? 11 : 5)) throw _unsupportedCatalog;
  }
  return version;
}
