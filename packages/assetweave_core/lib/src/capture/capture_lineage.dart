import 'package:uuid/uuid.dart';

import '../catalog_store.dart';
import '../errors.dart';
import '../library.dart';
import '../mutation/mutation.dart';
import '../pagination.dart';
import '../projects.dart' show isProjectId;
import 'capture_input.dart';

final class ArtifactInputRecord implements JsonRecord {
  const ArtifactInputRecord({
    required this.id,
    required this.revisionId,
    required this.outputArtifactId,
    required this.inputArtifactId,
    required this.role,
    required this.revision,
    required this.actor,
    required this.at,
  });

  final String id;
  final String revisionId;
  final String outputArtifactId;
  final String inputArtifactId;
  final String? role;
  final int revision;
  final Channel actor;
  final String at;

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'revisionId': revisionId,
    'outputArtifactId': outputArtifactId,
    'inputArtifactId': inputArtifactId,
    'role': ?role,
    'revision': revision,
    'actor': actor.name,
    'at': at,
  };
}

final class CaptureLineage {
  CaptureLineage(this._library);

  final Library _library;

  void addInMutation(
    MutationContext context,
    String outputId,
    List<ArtifactInput> inputs,
  ) {
    final db = _library.database;
    for (final (index, input) in inputs.indexed) {
      final inputId = input.artifactId;
      if (outputId == inputId) {
        throw AssetWeaveError.invalidField(
          'inputs.$index.artifactId',
          'An artifact cannot use itself as an input.',
        );
      }
      // UNION deduplicates the walk when multiple edges reach one artifact.
      final reachesOutput = db
          .select(
            '''
        WITH RECURSIVE reach(id) AS (
          SELECT ? UNION
          SELECT r.input_artifact_id FROM reach
          JOIN input_edges e ON e.output_artifact_id = reach.id
          JOIN input_edge_revisions r ON r.edge_id = e.id AND r.revision = e.revision
          WHERE r.is_effective = 1
        ) SELECT 1 FROM reach WHERE id = ? LIMIT 1
      ''',
            [inputId, outputId],
          )
          .isNotEmpty;
      if (reachesOutput) {
        throw const AssetWeaveError(
          AssetWeaveErrorCode.conflict,
          'This input would create an artifact lineage cycle.',
        );
      }
      final id = const Uuid().v4();
      db.execute(
        'INSERT INTO input_edges (id, output_artifact_id, revision) VALUES (?, ?, 1)',
        [id, outputId],
      );
      db.execute(
        '''
        INSERT INTO input_edge_revisions (id, edge_id, output_artifact_id, revision,
                                           input_artifact_id, role, is_effective, audit_event_id)
        VALUES (?, ?, ?, 1, ?, ?, 1, ?)
      ''',
        [const Uuid().v4(), id, outputId, inputId, input.role, context.eventId],
      );
    }
  }

  QueryPage<ArtifactInputRecord> list(String outputId, PageInput input) {
    validateCatalogId(outputId, 'artifactId');
    final db = _library.database;
    final cursor = KeysetCursor<String>(
      'artifacts/$outputId/inputs',
      input,
      decodeKey: (data) => switch (data) {
        [String id] when isProjectId(id) => id,
        _ => null,
      },
      encodeKey: (id) => [id],
    );
    return catalogPage(
      _library,
      cursor,
      (after, count) {
        CatalogTable.artifact.requireId(db, outputId);
        return db.select(
          '''
        SELECT r.*, a.actor, a.recorded_at FROM input_edges e
        JOIN input_edge_revisions r ON r.edge_id = e.id AND r.revision = e.revision
        JOIN audit_events a ON a.id = r.audit_event_id
        WHERE e.output_artifact_id = ? AND e.id > ? AND r.is_effective = 1
        ORDER BY e.id LIMIT ?
      ''',
          [outputId, after ?? '', count],
        );
      },
      (row) => ArtifactInputRecord(
        id: row['edge_id'] as String,
        revisionId: row['id'] as String,
        outputArtifactId: row['output_artifact_id'] as String,
        inputArtifactId: row['input_artifact_id'] as String,
        role: row['role'] as String?,
        revision: row['revision'] as int,
        actor: Channel.values.byName(row['actor'] as String),
        at: row['recorded_at'] as String,
      ),
      (item) => item.id,
    );
  }
}
