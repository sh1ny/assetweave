import 'package:sqlite3/sqlite3.dart';

/// The registry calls this inside its audited folder-change transaction.
/// Retired paths and files remain only in the immutable attempt history.
void retireExportClaims(Database db, String linkId, int epoch) {
  db.execute(
    'DELETE FROM export_claims WHERE game_project_id = ? AND epoch = ?',
    [linkId, epoch],
  );
}
