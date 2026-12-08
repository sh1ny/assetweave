import 'dart:convert';
import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:test/test.dart';

import 'unicode_fixtures.dart';

const _unknownId = 'c0c6d502-3efa-449b-bfc2-38d138d8167f';

TypeMatcher<AssetWeaveError> _error(AssetWeaveErrorCode code) =>
    isA<AssetWeaveError>().having((error) => error.code, 'code', code);

void main() {
  late LibraryRef ref;
  late AssetWeave core;
  late DateTime time;

  Future<AssetWeave> connect([Channel channel = Channel.app]) async {
    final connection = await AssetWeave.open(
      ref,
      channel: channel,
      clock: () => time,
    );
    addTearDown(connection.close);
    return connection;
  }

  setUp(() async {
    final root = Directory.systemTemp.createTempSync('assetweave-catalog-');
    addTearDown(() => root.deleteSync(recursive: true));
    ref = LibraryRef(root.path);
    time = DateTime.utc(2026, 12, 5);
    core = await connect();
  });

  ProjectRecord project([String name = 'Project']) =>
      core.createProject(CreateProjectInput(name: name));
  AssetRecord asset(String projectId, [String name = 'Asset']) =>
      core.createAsset(projectId, CreateCatalogInput(name: name));
  SlotRecord slot(String assetId, [String name = 'Slot']) =>
      core.createSlot(assetId, CreateCatalogInput(name: name));

  test(
    'replays a reserved setup project without another audit event',
    () async {
      final request = CreateProjectInput(name: 'Harbor');
      final first = core.createSetupProject(_unknownId, request);
      final reopened = await connect();
      expect(
        reopened.createSetupProject(_unknownId, request).toJson(),
        first.toJson(),
      );
      expect(first.id, _unknownId);
      expect(reopened.watermark, 1);
      expect(
        reopened.projectHistory(first.id).items.single.snapshot.toJson(),
        first.toJson(),
      );
    },
  );

  test(
    'refuses invalid and changed reserved projects without writes',
    () async {
      final request = CreateProjectInput(name: 'Harbor');
      final invalid = _error(AssetWeaveErrorCode.invalidRequest);
      final conflict = _error(AssetWeaveErrorCode.conflict);
      final agent = await connect(Channel.agent);
      expect(
        () => agent.createSetupProject(_unknownId, request),
        throwsA(invalid),
      );
      expect(() => core.createSetupProject('bad', request), throwsA(invalid));
      expect(core.watermark, 0);

      final row = core.createSetupProject(_unknownId, request);
      expect(
        () =>
            core.createSetupProject(row.id, CreateProjectInput(name: 'Other')),
        throwsA(conflict),
      );
      agent.updateProject(
        row.id,
        UpdateProjectInput(expectedRevision: 1, name: 'Renamed'),
      );
      expect(() => core.createSetupProject(row.id, request), throwsA(conflict));
      expect(core.getProject(row.id).name, 'Renamed');
      expect(core.watermark, 2);
    },
  );

  test('creates distinct assets with the same name', () {
    final owner = project();
    final first = asset(owner.id, '  Body  ');
    final second = asset(owner.id, 'Body');
    expect(first.id, isNot(second.id));
    for (final record in [first, second]) {
      final loaded = core.getAsset(record.id);
      expect(loaded.toJson(), record.toJson());
      expect(loaded.projectId, owner.id);
      expect(loaded.name, 'Body');
      expect(loaded.stage, isNull);
      expect(loaded.revision, 1);
      expect(loaded.createdAt, '2026-12-05T00:00:00.000Z');
      expect(loaded.updatedAt, loaded.createdAt);
    }
  });

  test('rejects an unknown parent without writing', () {
    expect(
      () => asset(_unknownId),
      throwsA(_error(AssetWeaveErrorCode.notFound)),
    );
    expect(
      () => slot(_unknownId),
      throwsA(_error(AssetWeaveErrorCode.notFound)),
    );
    expect(core.watermark, 0);
  });

  test('preserves notes in partial and unchanged edits', () async {
    final a = asset(project().id);
    final s = slot(a.id);
    expect([a.notes, s.notes], ['', '']);
    final agent = await connect(Channel.agent);
    time = time.add(const Duration(milliseconds: 5));
    const notes = '  note  \n';
    final body = UpdateCatalogInput(expectedRevision: 1, notes: notes);
    final a2 = agent.updateAsset(a.id, body);
    final s2 = agent.updateSlot(s.id, body);
    expect(a2.projectId, a.projectId);
    expect(a2.stage, a.stage);
    expect(s2.assetId, s.assetId);
    expect(s2.selectedCandidateId, s.selectedCandidateId);
    expect([a2.name, s2.name], [a.name, s.name]);
    expect([a2.notes, s2.notes], [notes, notes]);
    expect([a2.createdAt, s2.createdAt], [a.createdAt, s.createdAt]);
    expect(a2.updatedAt, '2026-12-05T00:00:00.005Z');
    final unchanged = UpdateCatalogInput(expectedRevision: 2, notes: notes);
    final watermark = core.watermark;
    final a3 = core.updateAsset(a.id, unchanged);
    final s3 = core.updateSlot(s.id, unchanged);
    expect([core.getAsset(a.id).revision, core.getSlot(s.id).revision], [3, 3]);
    expect(core.watermark, watermark + 2);
    for (final (page, records) in [
      (core.assetHistory(a.id).items, [a, a2, a3]),
      (core.slotHistory(s.id).items, [s, s2, s3]),
    ]) {
      expect(
        page.map((entry) => entry.snapshot.toJson()),
        records.map((record) => record.toJson()),
      );
      expect(page.map((entry) => entry.actor), [
        Channel.app,
        Channel.agent,
        Channel.app,
      ]);
    }
  });

  test('rejects invalid editable values before checking revisions', () {
    final a = asset(project().id);
    final s = slot(a.id);
    final watermark = core.watermark;
    for (final invalid in <Map<String, Object?>>[
      {'name': ' \t\u00a0'},
      {'name': '𐐀' * 101},
      {'notes': 'x' * 16385},
      {'stage': 'ready'},
      {'name': null},
      {},
    ]) {
      expect(
        () => core.updateSlot(
          s.id,
          UpdateCatalogInput.fromJson({'expectedRevision': 123, ...invalid}),
        ),
        throwsA(_error(AssetWeaveErrorCode.invalidRequest)),
      );
    }
    expect(
      () => UpdateCatalogInput(expectedRevision: 0, name: 'Valid'),
      throwsA(_error(AssetWeaveErrorCode.invalidRequest)),
    );
    expect(
      () => CreateCatalogInput(name: '　'),
      throwsA(_error(AssetWeaveErrorCode.invalidRequest)),
    );
    expect(core.watermark, watermark);
    expect(core.slotHistory(s.id).items.map((entry) => entry.revision), [1]);
  });

  test('scopes normalized slot identity to an asset', () {
    final p = project();
    final first = slot(asset(p.id, 'First').id, ' Ｂｏｄｙ\t  Front ');
    final second = slot(asset(p.id, 'Second').id, 'body front');
    expect(first.normalizedName, 'body front');
    expect(second.normalizedName, first.normalizedName);
    expect(first.name, 'Ｂｏｄｙ\t  Front');
    expect(first.selectedCandidateId, isNull);
    expect(core.getSlot(second.id).toJson(), second.toJson());
  });

  test(
    'uses the pinned Unicode vectors for normalized slot identity',
    () async {
      final vectors = (jsonDecode(
        await unicodeFixture('normalize.json'),
      ) as List<Object?>).cast<List<Object?>>();
      final owner = project();
      for (final (index, vector) in vectors.indexed) {
        final a = asset(owner.id, 'Vector $index');
        final input = vector[0] as String;
        final expected = vector[1] as String;
        final actual = slot(a.id, input);
        expect(actual.normalizedName, expected, reason: jsonEncode(input));
        expect(
          () => slot(a.id, expected),
          throwsA(_error(AssetWeaveErrorCode.conflict)),
          reason: jsonEncode(input),
        );
      }
      final a = asset(owner.id, 'Dotted I');
      expect(slot(a.id, 'İ').id, isNot(slot(a.id, 'i').id));
    },
  );

  test('renames a slot within its own identity', () {
    final s = slot(asset(project().id).id, '  ＡＲＭ  ');
    final latest = core.updateSlot(
      s.id,
      UpdateCatalogInput(expectedRevision: 1, name: 'Arm'),
    );
    expect(latest.normalizedName, 'arm');
    expect(latest.name, 'Arm');
    expect(latest.revision, 2);
    expect(core.slotHistory(s.id).items.map((entry) => entry.snapshot.name), [
      'ＡＲＭ',
      'Arm',
    ]);
  });

  test('returns the occupying slot for a duplicate identity', () {
    final a = asset(project().id);
    final occupied = slot(a.id, 'Left　Hand');
    final edit = slot(a.id, 'Right Hand');
    final watermark = core.watermark;
    final conflict = _error(AssetWeaveErrorCode.conflict)
        .having((error) => error.current, 'occupying slot', occupied.toJson());
    expect(() => slot(a.id, ' LEFT  HAND '), throwsA(conflict));
    expect(
      () => core.updateSlot(
        edit.id,
        UpdateCatalogInput(expectedRevision: 1, name: 'left hand'),
      ),
      throwsA(conflict),
    );
    expect(core.getSlot(edit.id).toJson(), edit.toJson());
    expect(core.watermark, watermark);
  });

  test('rejects stale and missing asset and slot edits', () async {
    final a = asset(project().id);
    final s = slot(a.id);
    final agent = await connect(Channel.agent);
    final update = UpdateCatalogInput(expectedRevision: 1, name: 'From agent');
    final a2 = agent.updateAsset(a.id, update);
    final s2 = agent.updateSlot(s.id, update);
    final watermark = core.watermark;
    for (final (run, current) in <(Object? Function(), Map<String, Object?>?)>[
      (() => core.updateAsset(a.id, update), a2.toJson()),
      (() => core.updateSlot(s.id, update), s2.toJson()),
      (() => core.updateAsset(_unknownId, update), null),
      (() => core.updateSlot(_unknownId, update), null),
    ]) {
      expect(
        run,
        throwsA(
          _error(AssetWeaveErrorCode.conflict)
              .having((error) => error.toJson()['current'], 'current', current)
              .having(
                (error) => error.toJson().containsKey('current'),
                'has current',
                true,
              )
              .having((error) => error.expectedRevision, 'expectedRevision', 1),
        ),
      );
    }
    expect(core.watermark, watermark);
  });

  test('pages raw asset and slot names within scope', () {
    final owner = project();
    final elsewhere = project('Elsewhere');
    final first = asset(owner.id, 'Z');
    final second = asset(owner.id, 'Z');
    final third = asset(owner.id, 'a');
    final other = asset(elsewhere.id, 'A');
    final tied = [first.id, second.id]..sort();
    final page = core.listAssets(
      projectId: owner.id,
      input: PageInput(limit: 1),
    );
    expect(page.items.single.id, tied.first);
    final next = core.listAssets(
      projectId: owner.id,
      input: PageInput(limit: 1, cursor: page.nextCursor),
    );
    expect(next.items.single.id, tied.last);
    final last = core.listAssets(
      projectId: owner.id,
      input: PageInput(limit: 1, cursor: next.nextCursor),
    );
    expect(last.items.single.id, third.id);
    expect(last.nextCursor, isNull);
    expect(core.listAssets().items.map((item) => item.id), [
      other.id,
      ...tied,
      third.id,
    ]);
    final lower = slot(first.id, 'a');
    final upper = slot(first.id, 'Z');
    slot(second.id, 'Not in scope');
    final slots = core.listSlots(first.id, PageInput(limit: 1));
    expect(slots.items.single.id, upper.id);
    expect(
      core
          .listSlots(first.id, PageInput(limit: 1, cursor: slots.nextCursor))
          .items
          .single
          .id,
      lower.id,
    );
  });

  test('binds asset and slot cursors to their query', () {
    final p = project();
    final q = project('Other');
    final a = asset(p.id);
    final b = asset(p.id);
    final s = slot(a.id, 'First');
    slot(a.id, 'Second');
    core.updateSlot(
      s.id,
      UpdateCatalogInput(expectedRevision: 1, notes: 'Second revision'),
    );
    core.updateAsset(
      a.id,
      UpdateCatalogInput(expectedRevision: 1, notes: 'Second revision'),
    );
    PageInput after(String? cursor) => PageInput(limit: 1, cursor: cursor!);
    final assets = after(
      core.listAssets(input: PageInput(limit: 1), projectId: p.id).nextCursor,
    );
    final slots = after(core.listSlots(a.id, PageInput(limit: 1)).nextCursor);
    final history = after(
      core.slotHistory(s.id, PageInput(limit: 1)).nextCursor,
    );
    final assetHistory = after(
      core.assetHistory(a.id, PageInput(limit: 1)).nextCursor,
    );
    expect(core.slotHistory(s.id, history).items.single.revision, 2);
    expect(core.assetHistory(a.id, assetHistory).items.single.revision, 2);
    for (final bad in [
      () => core.listAssets(input: assets),
      () => core.listAssets(input: assets, projectId: q.id),
      () => core.listSlots(b.id, slots),
      () => core.assetHistory(a.id, history),
      () => core.slotHistory(s.id, PageInput(limit: 2, cursor: history.cursor)),
    ]) {
      expect(bad, throwsA(_error(AssetWeaveErrorCode.invalidRequest)));
    }
  });

  test('returns not found for missing asset and slot reads and history', () {
    for (final missing in [
      () => core.getAsset(_unknownId),
      () => core.getSlot(_unknownId),
      () => core.assetHistory(_unknownId),
      () => core.slotHistory(_unknownId),
      () => core.listAssets(projectId: _unknownId),
      () => core.listSlots(_unknownId),
    ]) {
      expect(missing, throwsA(_error(AssetWeaveErrorCode.notFound)));
    }
  });
}
