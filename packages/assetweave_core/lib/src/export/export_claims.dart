import 'dart:ffi';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import '../errors.dart';
import '../game_project_registry.dart';

typedef Claim = ({String path, bool tree});

final class ExportClaims {
  const ExportClaims(this._db);
  final Database _db;

  List<Claim> heldBy(String slotId) => [
    for (final row in _db.select(
      'SELECT path, kind FROM export_claims WHERE slot_id = ?',
      [slotId],
    ))
      (path: row['path']! as String, tree: row['kind'] == 'tree'),
  ];

  Claim inLink(
    GameProjectRecord link,
    String gameRelative, {
    bool tree = false,
  }) => (
    path: exportPathKey(
      p.windows.join(link.gameFolder, gameRelative.replaceAll('/', r'\')),
    ),
    tree: tree,
  );

  String? conflict(String slotId, Claim claim) =>
      _conflict(slotId, claim.path, ancestorsOnly: false);

  String? ancestorConflict(String slotId, Claim claim) =>
      _conflict(slotId, claim.path, ancestorsOnly: true);

  String? _conflict(String slotId, String path, {required bool ancestorsOnly}) {
    final root = p.windows.rootPrefix(path);
    final ancestors = [if (!ancestorsOnly) path];
    for (
      var index = path.lastIndexOf(r'\');
      index >= root.length;
      index = path.lastIndexOf(r'\', index - 1)
    ) {
      ancestors.add(path.substring(0, index));
    }
    if (ancestors.isEmpty) return null;
    final marks = List.filled(ancestors.length, '?').join(',');
    final hits = _db.select(
      '''
      SELECT slot_id FROM export_claims WHERE slot_id <> ? AND (
        path COLLATE NOCASE IN ($marks)
        ${ancestorsOnly ? '' : 'OR path COLLATE NOCASE >= ? AND path COLLATE NOCASE < ?'}
      ) LIMIT 1
    ''',
      [
        slotId,
        ...ancestors,
        if (!ancestorsOnly) ...['$path\\', '$path]'],
      ],
    );
    return hits.isEmpty ? null : hits.single['slot_id']! as String;
  }

  void replace(String slotId, GameProjectRecord link, Set<Claim> claims) {
    for (final claim in claims) {
      if (conflict(slotId, claim) case final other?) {
        throw AssetWeaveError(
          AssetWeaveErrorCode.conflict,
          'That destination is reserved by another slot.',
          current: {'slotId': other},
        );
      }
    }
    _db.execute('DELETE FROM export_claims WHERE slot_id = ?', [slotId]);
    final add = _db.prepare('''
      INSERT INTO export_claims (slot_id, game_project_id, epoch, path, kind)
      VALUES (?, ?, ?, ?, ?)
    ''');
    try {
      for (final claim in claims) {
        add.execute([
          slotId,
          link.id,
          link.ownershipEpoch,
          claim.path,
          claim.tree ? 'tree' : 'file',
        ]);
      }
    } finally {
      add.close();
    }
  }
}

// Use the Windows case table rather than SQLite's ASCII-only NOCASE or a
// linguistic expansion such as treating one character as multiple letters.
String exportPathKey(String path) {
  final output = <int>[];
  for (final code in path.codeUnits) {
    output.add(switch (code) {
      >= 97 && <= 122 => code - 32,
      < 128 => code,
      _ => _upcase(code),
    });
  }
  return String.fromCharCodes(output);
}

final _upcase = DynamicLibrary.open('ntdll.dll')
    .lookupFunction<Uint16 Function(Uint16), int Function(int)>(
      'RtlUpcaseUnicodeChar',
      isLeaf: true,
    );

/// The registry calls this inside its audited folder-change transaction.
/// Retired paths and files remain only in the immutable attempt history.
void retireExportClaims(Database db, String linkId, int epoch) {
  db.execute(
    'DELETE FROM export_claims WHERE game_project_id = ? AND epoch = ?',
    [linkId, epoch],
  );
}
