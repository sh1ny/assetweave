import 'dart:convert';
import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_core/src/asset_slot_catalog.dart';
import 'package:assetweave_core/src/candidates.dart';
import 'package:assetweave_core/src/decisions/decision_catalog.dart';
import 'package:assetweave_core/src/library.dart' show Library;
import 'package:assetweave_core/src/mutation/mutation.dart' show MutationEngine;

Future<void> main(List<String> args) async {
  final [path, candidateId, actor, time] = args;
  final channel = Channel.values.byName(actor);
  final now = DateTime.parse(time);
  final library = await Library.open(path);
  try {
    // The test's outer hang guard ends a stuck race. Do not give the second
    // writer a shorter real-time budget that could fail on a slow runner.
    library.database.execute('PRAGMA busy_timeout = 300000');
    final mutation = MutationEngine(
      library.database,
      channel: channel,
      clock: () => now,
    );
    final candidates = CandidateCatalog(library, mutation);
    final decisions = DecisionCatalog(
      library,
      mutation,
      AssetSlotCatalog(library, mutation),
      candidates,
    );
    final revision = candidates.get(candidateId).revision;
    stdout.writeln(jsonEncode({'ready': revision}));
    await stdout.flush();
    final signal = await stdin
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .first;
    if (signal != 'go') {
      throw StateError('Expected the parent to release both writers.');
    }
    try {
      final result = decisions.review(
        candidateId,
        ReviewCandidateInput(
          expectedCandidateRevision: revision,
          nextState: channel == Channel.app
              ? CandidateReviewState.approved
              : CandidateReviewState.rejected,
          instruction: channel == Channel.agent
              ? 'Reject the first draft.'
              : null,
        ),
      );
      stdout.writeln(jsonEncode({'result': result.toJson()}));
    } on AssetWeaveError catch (error) {
      stdout.writeln(jsonEncode(error.toEnvelope()));
    }
    await stdout.flush();
  } finally {
    library.close();
  }
}
