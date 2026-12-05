import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

Future<void> main(List<String> args) async {
  final [mode, catalog, ...extra] = args;
  final lock = mode == 'crash'
      ? await File(extra.single).open(mode: FileMode.append)
      : null;
  try {
    await lock?.lock(FileLock.exclusive, 0, 1);
    final db = sqlite3.open(catalog, mode: OpenMode.readWrite);
    try {
      if (mode == 'crash') {
        db.execute('''
          PRAGMA locking_mode=EXCLUSIVE;
          BEGIN EXCLUSIVE;
          CREATE TABLE partial_upgrade (id INTEGER PRIMARY KEY);
          PRAGMA user_version=2;
        ''');
      }
      stdout.writeln('ready ${db.userVersion}');
      await stdout.flush();
      await stdin.drain<void>();
    } finally {
      db.close();
    }
  } finally {
    await lock?.close();
  }
}
