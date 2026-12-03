import 'package:sqlite3/sqlite3.dart';

import '../errors.dart';

bool isSqliteBusy(SqliteException error) =>
    error.resultCode == SqlError.SQLITE_BUSY ||
    error.resultCode == SqlError.SQLITE_LOCKED;

T inTransaction<T>(Database db, String begin, T Function() action) {
  try {
    db.execute(begin);
  } on SqliteException catch (error) {
    if (isSqliteBusy(error)) throw busyStorageError;
    rethrow;
  }
  try {
    final result = action();
    db.execute('COMMIT');
    return result;
  } catch (_) {
    // SQLite can already have rolled back on an I/O failure or RAISE(ROLLBACK).
    if (!db.autocommit) db.execute('ROLLBACK');
    rethrow;
  }
}
