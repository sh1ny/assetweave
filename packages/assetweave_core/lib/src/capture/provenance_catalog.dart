import 'package:uuid/uuid.dart';

import '../content/canonical_json.dart';
import '../library.dart';
import '../mutation/mutation.dart';
import 'capture_input.dart';

final class ProvenanceCatalog {
  ProvenanceCatalog(this._library);

  final Library _library;

  void insertInitial(
    MutationContext context,
    String artifactId,
    List<ProvenanceClaim> claims,
  ) {
    for (final claim in claims) {
      final id = const Uuid().v4();
      _library.database.execute(
        'INSERT INTO provenance_assertions (id, artifact_id, field, revision) VALUES (?, ?, ?, 1)',
        [id, artifactId, claim.field],
      );
      _insertRevision(context, id, 1, claim);
    }
  }

  void _insertRevision(
    MutationContext context,
    String assertionId,
    int revision,
    ProvenanceClaim claim,
  ) {
    _library.database.execute(
      '''
      INSERT INTO provenance_revisions (id, assertion_id, revision, state, value_json, source_kind, source_detail, audit_event_id)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?)
    ''',
      [
        const Uuid().v4(),
        assertionId,
        revision,
        claim.state.name,
        claim.state == ClaimState.known
            ? canonicalContentJson(claim.value)
            : null,
        claim.source.kind,
        claim.source.detail,
        context.eventId,
      ],
    );
  }
}
