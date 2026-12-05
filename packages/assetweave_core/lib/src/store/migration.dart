import 'package:sqlite3/sqlite3.dart';

import '../errors.dart';
import 'transaction.dart';

void configureCatalog(Database db) {
  db.execute('PRAGMA foreign_keys=ON; PRAGMA synchronous=FULL;');
  // A read-only probe can ignore uncommitted WAL frames on reopen. It
  // cannot roll back a hot rollback journal from an interrupted migration.
  if (db.select('PRAGMA journal_mode=WAL').single['journal_mode'] != 'wal') {
    throw const AssetWeaveError.unavailable(
      'The library cannot use SQLite WAL mode.',
    );
  }
}

void migrateCatalog(
  Database db,
  int Function() verifySchema,
  List<String> migrations,
) {
  final version = verifySchema();
  configureCatalog(db);
  if (version < migrations.length) {
    inTransaction(db, 'BEGIN EXCLUSIVE', () {
      final current = verifySchema();
      for (var index = current; index < migrations.length; index++) {
        db.execute(migrations[index]);
        db.userVersion = index + 1;
      }
    });
  }
}
