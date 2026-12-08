import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_core/src/candidates.dart' show CandidateCatalog;
import 'package:assetweave_core/src/library.dart' show Library;
import 'package:assetweave_core/src/mutation/mutation.dart'
    show MutationChange, MutationEngine;
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

const _first = '6ac76347-9569-4583-a697-5d4cb338145a';
const _second = 'bd20e468-dca6-4367-a0f6-b40468797a8c';
const _third = '954e72e8-7690-4fac-b77e-358d259025a2';
const _unknown = 'a4d39dfd-b882-4fc6-820e-6f97a22f213e';

TypeMatcher<AssetWeaveError> _error(AssetWeaveErrorCode code) =>
    isA<AssetWeaveError>().having((error) => error.code, 'code', code);

void main() {
  late LibraryRef ref;
  late AssetWeave core;
  late Database db;
  late AssetRecord owner;
  late SlotRecord slot;
  late DateTime time;

  Future<AssetWeave> connect(Channel actor) =>
      AssetWeave.open(ref, channel: actor, clock: () => time);

  AssetRecord asset(String projectName) => core.createAsset(
    core.createProject(CreateProjectInput(name: projectName)).id,
    CreateCatalogInput(name: 'Sprite'),
  );

  setUp(() async {
    final directory = Directory.systemTemp.createTempSync(
      'assetweave-candidates-',
    );
    addTearDown(() => directory.deleteSync(recursive: true));
    ref = LibraryRef(directory.path);
    time = DateTime.utc(2026, 12, 5);
    core = await connect(Channel.app);
    addTearDown(core.close);
    db = sqlite3.open(p.join(ref.path, 'catalog.sqlite'));
    addTearDown(db.close);
    db.execute('PRAGMA foreign_keys=ON');
    owner = asset('Destination');
    slot = core.createSlot(owner.id, CreateCatalogInput(name: 'Portrait'));
  });

  void artifact(Database connection, String id, AssetRecord parent) =>
      connection.execute(
        '''
        INSERT INTO artifacts
          (id, operation_id, asset_id, project_id, kind, name, captured_at, recorded_by)
          VALUES (?, ?, ?, ?, 'opaque', 'Fixture artwork', ?, 'app')
        ''',
        [id, id, parent.id, parent.projectId, parent.createdAt],
      );

  void register(List<String> ids, [AssetRecord? parent]) {
    for (final id in ids) {
      artifact(db, id, parent ?? owner);
    }
  }

  CandidateRecord place(String artifactId) =>
      core.placeCandidate(slot.id, artifactId);

  test('places a foreign artifact without changing ownership or selection', () {
    final foreign = asset('Source');
    register([_first, _second], foreign);
    final selected = place(_first);
    db.execute('UPDATE slots SET selected_candidate_id = ? WHERE id = ?', [
      selected.id,
      slot.id,
    ]);
    final slotBefore = core.getSlot(slot.id).toJson();
    final watermark = core.watermark;
    final placed = place(_second);
    expect(placed.toJson(), core.getCandidate(placed.id).toJson());
    expect(placed.artifactId, _second);
    expect(placed.slotId, slot.id);
    expect(placed.revision, 1);
    expect(placed.reviewState, CandidateReviewState.unreviewed);
    expect(placed.hidden, false);
    expect(core.getSlot(slot.id).toJson(), slotBefore);
    expect(core.watermark, watermark + 1);
    expect(
      core.candidateHistory(placed.id).items.single.snapshot.toJson(),
      placed.toJson(),
    );
    final edited = core.updateSlot(
      slot.id,
      UpdateCatalogInput(expectedRevision: 1, name: 'And another name'),
    );
    expect(edited.selectedCandidateId, selected.id);
    expect(
      core.slotHistory(slot.id).items.last.snapshot.selectedCandidateId,
      selected.id,
    );
    final row = db.select(
      'SELECT project_id, asset_id FROM artifacts WHERE id = ?',
      [_second],
    ).single;
    expect(
      (row['project_id'], row['asset_id']),
      (foreign.projectId, foreign.id),
    );
  });

  test('keeps the placement identity of a hidden candidate', () {
    register([_first]);
    final first = place(_first);
    final hidden = core.setCandidateHidden(
      first.id,
      expectedRevision: first.revision,
      hidden: true,
    );
    final watermark = core.watermark;
    expect(
      () => place(_first),
      throwsA(
        _error(AssetWeaveErrorCode.conflict).having(
          (error) => error.current,
          'original candidate',
          hidden.toJson(),
        ),
      ),
    );
    final other = core.createSlot(owner.id, CreateCatalogInput(name: 'Other'));
    expect(core.watermark, watermark + 1);
    final placed = core.placeCandidate(other.id, _first);
    expect(placed.id, isNot(first.id));
    expect(placed.slotId, other.id);
    expect(
      core.candidateHistory(first.id).items.map((entry) => entry.revision),
      [1, 2],
    );
  });

  test('rejects unregistered artifacts and missing slots', () {
    final watermark = core.watermark;
    expect(
      () => place(_first),
      throwsA(
        _error(AssetWeaveErrorCode.notFound)
            .having((e) => e.message, 'message', 'Artifact was not found.'),
      ),
    );
    register([_first]);
    expect(() => place(_second), throwsA(_error(AssetWeaveErrorCode.notFound)));
    expect(
      () => core.placeCandidate(_unknown, _first),
      throwsA(
        _error(AssetWeaveErrorCode.notFound)
            .having((e) => e.message, 'message', 'Slot was not found.'),
      ),
    );
    expect(
      () => place('bad-id'),
      throwsA(
        _error(AssetWeaveErrorCode.invalidRequest)
            .having((e) => e.issues?.single.path, 'issue path', 'artifactId'),
      ),
    );
    expect(core.listCandidates(slot.id).items, isEmpty);
    expect(core.getSlot(slot.id).selectedCandidateId, isNull);
    expect(core.watermark, watermark);
  });

  test(
    'hides and restores a candidate without changing review or selection',
    () {
      register([_first, _second]);
      final selected = place(_first);
      final rejected = place(_second);
      db.execute(
        "UPDATE candidates SET review_state = 'approved' WHERE id = ?",
        [selected.id],
      );
      db.execute(
        "UPDATE candidates SET review_state = 'rejected' WHERE id = ?",
        [rejected.id],
      );
      db.execute('UPDATE slots SET selected_candidate_id = ? WHERE id = ?', [
        selected.id,
        slot.id,
      ]);
      final slotBefore = core.getSlot(slot.id).toJson();
      final hidden = core.setCandidateHidden(
        selected.id,
        expectedRevision: 1,
        hidden: true,
      );
      expect(hidden.reviewState, CandidateReviewState.approved);
      expect(hidden.placedAt, selected.placedAt);
      expect(hidden.hidden, true);
      expect(core.getCandidate(selected.id).toJson(), hidden.toJson());
      expect(core.listCandidates(slot.id).items.single.id, rejected.id);
      expect(
        core
            .listCandidates(slot.id, includeHidden: true)
            .items
            .map((record) => record.id),
        unorderedEquals([selected.id, rejected.id]),
      );
      final restored = core.setCandidateHidden(
        selected.id,
        expectedRevision: 2,
        hidden: false,
      );
      expect(core.getSlot(slot.id).toJson(), slotBefore);
      expect(restored.placedAt, selected.placedAt);
      expect(restored.hidden, false);
      expect(restored.reviewState, CandidateReviewState.approved);
      final history = core.candidateHistory(selected.id).items;
      expect(history.map((entry) => entry.snapshot.toJson()), [
        selected.toJson(),
        hidden.toJson(),
        restored.toJson(),
      ]);
    },
  );

  test('audits an unchanged visibility request', () {
    register([_first]);
    final first = place(_first);
    final hidden = core.setCandidateHidden(
      first.id,
      expectedRevision: 1,
      hidden: true,
    );
    final watermark = core.watermark;
    final repeated = core.setCandidateHidden(
      first.id,
      expectedRevision: hidden.revision,
      hidden: true,
    );
    expect(repeated.revision, 3);
    expect(repeated.hidden, true);
    expect(core.watermark, watermark + 1);
    expect(
      core
          .candidateHistory(first.id)
          .items
          .map((entry) => entry.snapshot.hidden),
      [false, true, true],
    );
  });

  test('rejects stale or missing candidate visibility edits', () async {
    register([_first]);
    final first = place(_first);
    final agent = await connect(Channel.agent);
    addTearDown(agent.close);
    final changed = agent.setCandidateHidden(
      first.id,
      expectedRevision: 1,
      hidden: true,
    );
    final watermark = core.watermark;
    for (final (id, current) in [
      (first.id, changed.toJson()),
      (_unknown, null),
    ]) {
      expect(
        () => core.setCandidateHidden(id, expectedRevision: 1, hidden: false),
        throwsA(
          _error(AssetWeaveErrorCode.conflict)
              .having((e) => e.expectedRevision, 'expected revision', 1)
              .having(
                (e) => e.toJson().containsKey('current'),
                'has current',
                true,
              )
              .having((e) => e.toJson()['current'], 'current', current),
        ),
      );
    }
    expect(core.watermark, watermark);
    expect(core.candidateHistory(first.id).items.length, 2);
  });

  test('resumes candidate history after a write and reopen', () async {
    register([_first]);
    final first = place(_first);
    final reader = await connect(Channel.app);
    final String cursor;
    try {
      core.setCandidateHidden(first.id, expectedRevision: 1, hidden: true);
      final page = reader.candidateHistory(first.id, PageInput(limit: 1));
      expect(page.items.single.snapshot.toJson(), first.toJson());
      cursor = page.nextCursor!;
    } finally {
      reader.close();
    }
    time = time.add(const Duration(milliseconds: 7));
    final agent = await connect(Channel.agent);
    addTearDown(agent.close);
    final changed = agent.setCandidateHidden(
      first.id,
      expectedRevision: 2,
      hidden: false,
    );
    final joined = await connect(Channel.app);
    addTearDown(joined.close);
    final next = joined.candidateHistory(
      first.id,
      PageInput(limit: 1, cursor: cursor),
    );
    expect(next.items.single.revision, 2);
    expect(next.items.single.actor, Channel.app);
    final last = joined.candidateHistory(
      first.id,
      PageInput(limit: 1, cursor: next.nextCursor),
    );
    expect(last.items.single.actor, Channel.agent);
    expect(last.items.single.at, '2026-12-05T00:00:00.007Z');
    expect(last.items.single.snapshot.toJson(), changed.toJson());
    expect(last.nextCursor, isNull);
  });

  test('binds candidate cursors to slot, scope, and page size', () {
    register([_first, _second, _third]);
    final first = place(_first);
    final second = place(_second);
    time = time.add(const Duration(milliseconds: 1));
    final third = place(_third);
    db.execute('UPDATE slots SET selected_candidate_id = ? WHERE id = ?', [
      first.id,
      slot.id,
    ]);
    db.execute('UPDATE slots SET selected_candidate_id = ? WHERE id = ?', [
      third.id,
      slot.id,
    ]);
    db.execute("UPDATE candidates SET review_state = 'rejected' WHERE id = ?", [
      first.id,
    ]);
    final order = [first.id, second.id]..sort();
    final page = core.listCandidates(slot.id, input: PageInput(limit: 1));
    expect(page.items.single.id, order.first);
    final cursor = page.nextCursor!;
    final next = PageInput(limit: 1, cursor: cursor);
    final nextPage = core.listCandidates(slot.id, input: next);
    expect(nextPage.items.single.id, order.last);
    final last = core.listCandidates(
      slot.id,
      input: PageInput(limit: 1, cursor: nextPage.nextCursor),
    );
    expect(last.items.single.id, third.id);
    expect(last.nextCursor, isNull);
    final other = core.createSlot(
      owner.id,
      CreateCatalogInput(name: 'Different'),
    );
    for (final bad in [
      () => core.listCandidates(other.id, input: next),
      () => core.listCandidates(slot.id, includeHidden: true, input: next),
      () => core.listCandidates(
        slot.id,
        input: PageInput(limit: 2, cursor: cursor),
      ),
    ]) {
      expect(bad, throwsA(_error(AssetWeaveErrorCode.invalidRequest)));
    }
  });

  test('counts placements without reading pages or artwork', () {
    final other = core.createSlot(owner.id, CreateCatalogInput(name: 'Empty'));
    for (var index = 0; index < 12; index++) {
      final id = 'a4d39dfd-b882-4fc6-820e-${'$index'.padLeft(12, '0')}';
      register([id]);
      final candidate = place(id);
      if (index >= 10) {
        core.setCandidateHidden(
          candidate.id,
          expectedRevision: 1,
          hidden: true,
        );
      }
    }

    final page = core.browseSlotCandidates(slot.id, input: PageInput(limit: 1));
    final shown = page.items.single.candidate;
    expect(page.nextCursor, isNotNull);
    expect(shown.hidden, isFalse);
    expect(core.slotCandidateCounts(slot.id), (shown: 10, hidden: 2));
    expect(core.batchSlotCandidateCounts([slot.id, other.id]), {
      slot.id: (shown: 10, hidden: 2),
      other.id: (shown: 0, hidden: 0),
    });

    final hidden = core.setCandidateHidden(
      shown.id,
      expectedRevision: shown.revision,
      hidden: true,
    );
    expect(core.slotCandidateCounts(slot.id), (shown: 9, hidden: 3));
    expect(hidden.reviewState, shown.reviewState);
    expect(hidden.placedAt, shown.placedAt);
    expect(
      core
          .browseSlotCandidates(slot.id, includeHidden: true)
          .items
          .map((row) => row.candidate.id),
      contains(shown.id),
    );
    expect(
      core.browseSlotCandidates(slot.id).items.map((row) => row.candidate.id),
      isNot(contains(shown.id)),
    );
  });

  test(
    'pages the desktop grid newest first across a concurrent placement',
    () async {
      register([_first, _second, _third]);
      final first = place(_first);
      final second = place(_second);
      final ordered = [first.id, second.id]..sort((a, b) => b.compareTo(a));
      final page = core.browseSlotCandidates(
        slot.id,
        input: PageInput(limit: 1),
      );
      final tile = page.items.single;
      expect(tile.candidate.id, ordered.first);
      expect(tile.name, 'Fixture artwork');
      final next = PageInput(limit: 1, cursor: page.nextCursor!);

      time = time.add(const Duration(milliseconds: 1));
      final agent = await connect(Channel.agent);
      addTearDown(agent.close);
      final newer = agent.placeCandidate(slot.id, _third);
      final continued = core.browseSlotCandidates(slot.id, input: next);
      expect(continued.items.single.candidate.id, ordered.last);
      expect(continued.nextCursor, isNull);
      final refreshed = core.browseSlotCandidates(slot.id);
      expect(refreshed.items.map((row) => row.candidate.id), [
        newer.id,
        ...ordered,
      ]);
      expect(refreshed.items.first.placedBy, Channel.agent);
      expect(
        () => core.browseSlotCandidates(
          slot.id,
          includeHidden: true,
          input: next,
        ),
        throwsA(_error(AssetWeaveErrorCode.invalidRequest)),
      );
      expect(
        () => core.listCandidates(slot.id, input: next),
        throwsA(_error(AssetWeaveErrorCode.invalidRequest)),
      );
    },
  );

  test('returns zeros for an empty slot and rejects an unknown slot', () {
    expect(core.slotCandidateCounts(slot.id), (shown: 0, hidden: 0));
    expect(
      () => core.slotCandidateCounts(_unknown),
      throwsA(_error(AssetWeaveErrorCode.notFound)),
    );
  });

  test('returns not found for missing candidate reads and history', () {
    expect(
      () => core.getCandidate(_unknown),
      throwsA(_error(AssetWeaveErrorCode.notFound)),
    );
    expect(
      () => core.candidateHistory(_unknown),
      throwsA(_error(AssetWeaveErrorCode.notFound)),
    );
    expect(
      () => core.listCandidates(_unknown),
      throwsA(_error(AssetWeaveErrorCode.notFound)),
    );
  });

  test(
    'can compose artifact registration and placement in one mutation',
    () async {
      final library = await Library.open(ref.path);
      addTearDown(library.close);
      final mutation = MutationEngine(
        library.database,
        channel: Channel.agent,
        clock: () => time,
      );
      final candidates = CandidateCatalog(library, mutation);
      final watermark = core.watermark;
      final placed = mutation.mutate<CandidateRecord, Never>(
        targetType: 'artifact',
        targetId: _first,
        rationale: 'Composite fixture',
        write: (context, _) {
          artifact(library.database, _first, owner);
          final result = candidates.placeInMutation(
            context,
            id: _second,
            slotId: slot.id,
            artifactId: _first,
          );
          return MutationChange(after: {'id': _first}, result: result);
        },
      );
      expect(core.watermark, watermark + 1);
      final audit = db.select(
        'SELECT target_type, target_id FROM audit_events WHERE id = ?',
        [watermark + 1],
      ).single;
      expect((audit['target_type'], audit['target_id']), ('artifact', _first));
      final history = core.candidateHistory(placed.id).items.single;
      expect(history.snapshot.toJson(), placed.toJson());
      expect(history.actor, Channel.agent);
      expect(history.rationale, 'Composite fixture');
    },
  );
}
