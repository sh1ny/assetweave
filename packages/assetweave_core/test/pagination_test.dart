import 'dart:convert';
import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late LibraryRef ref;
  late AssetWeave app;
  late DateTime now;
  DateTime clock() => now;

  Future<AssetWeave> openCore([Channel channel = Channel.app]) async {
    final core = await AssetWeave.open(ref, channel: channel, clock: clock);
    addTearDown(core.close);
    return core;
  }

  setUp(() async {
    final temp = Directory.systemTemp.createTempSync('assetweave-pages-');
    addTearDown(() => temp.deleteSync(recursive: true));
    ref = LibraryRef(p.join(temp.path, 'library'));
    now = DateTime.utc(2026, 1, 2, 3, 4, 5, 6);
    app = await openCore();
  });

  ProjectRecord create(String name) =>
      app.createProject(CreateProjectInput(name: name));

  final invalid = isA<AssetWeaveError>().having(
    (error) => error.code,
    'code',
    AssetWeaveErrorCode.invalidRequest,
  );
  final badCursor = invalid.having(
    (error) => error.message,
    'message',
    'Invalid continuation cursor.',
  );

  test('returns not found for a missing project or its history', () {
    const missingId = '95dd0790-c8de-4e31-b860-e1e2c85b57ef';
    final notFound = isA<AssetWeaveError>().having(
      (error) => error.code,
      'code',
      AssetWeaveErrorCode.notFound,
    );
    expect(() => app.getProject(missingId), throwsA(notFound));
    expect(() => app.projectHistory(missingId), throwsA(notFound));
  });

  test('bounds the creation audit lookup to 50 project IDs', () {
    final ids = [
      for (var index = 0; index < 51; index++) create('Project $index').id,
    ];
    expect(
      app.projectsCreatedAfter(1, ids.take(50).toList()),
      ids.skip(1).take(49).toSet(),
    );
    expect(() => app.projectsCreatedAfter(1, ids), throwsA(invalid));
  });

  test('paginates duplicate names using IDs to break ties', () {
    final ids = [for (var index = 0; index < 21; index++) create('Same').id]
      ..sort();
    final first = app.listProjects();
    expect(first.items.map((row) => row.id), ids.take(20));
    expect(first.watermark, 21);
    final cursor = first.nextCursor!;
    final body = jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(cursor))),
    );
    expect(body, {
      'v': 2,
      'q': matches(r'^[0-9a-f]{64}$'),
      'l': 20,
      'k': ['Same', ids[19]],
    });
    final last = app.listProjects(PageInput(cursor: cursor));
    expect(last.items.map((row) => row.id), ids.skip(20));
    expect(last.toJson(), {
      'items': [app.getProject(ids.last).toJson()],
      'nextCursor': null,
      'watermark': 21,
    });
    expect(
      app.listProjects(PageInput(limit: 50)).items.map((row) => row.id),
      ids,
    );
  });

  test('pages across case variants and exact duplicates', () {
    final apple = create('apple');
    final appleUpper = [create('Apple').id, create('Apple').id]..sort();
    final beta = create('Beta');
    final seen = <String>[];
    String? cursor;
    do {
      final page = app.listProjects(PageInput(limit: 1, cursor: cursor));
      seen.add(page.items.single.id);
      cursor = page.nextCursor;
      expect(seen.length, lessThanOrEqualTo(4));
    } while (cursor != null);
    expect(seen, [...appleUpper, apple.id, beta.id]);
  });

  test("matches SQLite's ASCII fold and UTF-8 tie-breaks", () {
    final records = [
      for (final name in ['éa', 'éA', '\u{10000}', 'Éz', '\uFFFF', 'éA'])
        create(name),
    ];
    final equalNames = [records[1].id, records[5].id]..sort();
    final page = app.listProjects();
    expect(page.items.map((row) => row.id), [
      records[3].id,
      ...equalNames,
      records[0].id,
      records[4].id,
      records[2].id,
    ]);
    expect((records..sort(compareProjects)).map((row) => row.id), [
      for (final record in page.items) record.id,
    ]);
  });

  test(
    'continues history after another connection appends a revision',
    () async {
      final first = create('First');
      final agent = await openCore(Channel.agent);
      now = now.add(const Duration(milliseconds: 1));
      final second = agent.updateProject(
        first.id,
        UpdateProjectInput(expectedRevision: 1, name: 'Second'),
      );
      final page1 = app.projectHistory(first.id, PageInput(limit: 1));
      expect(page1.items.single.toJson(), {
        'revision': 1,
        'actor': 'app',
        'at': '2026-01-02T03:04:05.006Z',
        'snapshot': first.toJson(),
      });
      expect(page1.watermark, 2);
      // Revisions 2 and 3 share a time. Their order is defined by the revision.
      final third = app.updateProject(
        first.id,
        UpdateProjectInput(expectedRevision: 2, notes: 'Third'),
      );
      final page2 = agent.projectHistory(
        first.id,
        PageInput(limit: 1, cursor: page1.nextCursor!),
      );
      final page3 = agent.projectHistory(
        first.id,
        PageInput(limit: 1, cursor: page2.nextCursor!),
      );
      expect(page2.watermark, 3);
      expect(page2.items.single.toJson(), {
        'revision': 2,
        'actor': 'agent',
        'at': '2026-01-02T03:04:05.007Z',
        'snapshot': second.toJson(),
      });
      expect(page3.items.single.toJson(), {
        'revision': 3,
        'actor': 'app',
        'at': '2026-01-02T03:04:05.007Z',
        'snapshot': third.toJson(),
      });
      expect(page3.nextCursor, isNull);
    },
  );

  test('rejects limits outside the integer range', () {
    for (final limit in [0, 51, 1.5, '20']) {
      expect(
        () => app.listProjects(PageInput.fromJson({'limit': limit})),
        throwsA(
          invalid.having(
            (error) => error.issues?.single.path,
            'issue path',
            'limit',
          ),
        ),
      );
    }
  });

  test('rejects malformed, oversized and mismatched cursors', () {
    final first = create('First');
    final second = create('Second');
    app.updateProject(
      first.id,
      UpdateProjectInput(expectedRevision: 1, notes: 'changed'),
    );
    final projects = app.listProjects(PageInput(limit: 1)).nextCursor!;
    final history = app
        .projectHistory(first.id, PageInput(limit: 1))
        .nextCursor!;
    final body = jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(projects))),
    ) as Map<String, Object?>;
    String withBody(Map<String, Object?> replacement) => base64Url
        .encode(utf8.encode(jsonEncode(replacement)))
        .replaceAll('=', '');
    for (final cursor in [
      '',
      'bad+alphabet',
      'x' * 65537,
      withBody({...body, 'v': 1}),
      withBody({
        ...body,
        // SHA-256 of the retired project query identity, `projects`.
        'q': '2577c0f557b2e4b591e9587374c6330c9c64de8017d5a848a682a135251a6f6f',
      }),
      withBody({
        ...body,
        'k': [1],
      }),
      withBody({
        ...body,
        'k': ['First', 'not-an-id'],
      }),
      history,
    ]) {
      expect(
        () => app.listProjects(PageInput(limit: 1, cursor: cursor)),
        throwsA(badCursor),
      );
    }
    expect(
      () => app.listProjects(PageInput(limit: 2, cursor: projects)),
      throwsA(badCursor),
    );
    expect(
      () => app.projectHistory(second.id, PageInput(limit: 1, cursor: history)),
      throwsA(badCursor),
    );
  });

  test(
    'uses the old cursor after reopening and another writer inserts',
    () async {
      create('bravo');
      create('Echo');
      final reader = await AssetWeave.open(
        ref,
        channel: Channel.agent,
        clock: clock,
      );
      final QueryPage<ProjectRecord> first;
      try {
        first = reader.listProjects(PageInput(limit: 1));
      } finally {
        reader.close();
      }
      expect(first.items.single.name, 'bravo');
      expect(first.watermark, 2);
      create('Alpha');
      create('dElta');
      final reopened = await openCore(Channel.agent);
      final second = reopened.listProjects(
        PageInput(limit: 1, cursor: first.nextCursor!),
      );
      final third = reopened.listProjects(
        PageInput(limit: 1, cursor: second.nextCursor!),
      );
      expect(second.items.single.name, 'dElta');
      expect(second.watermark, 4);
      expect(third.items.single.name, 'Echo');
      expect(third.nextCursor, isNull);
      expect(reopened.listProjects().items.map((row) => row.name), [
        'Alpha',
        'bravo',
        'dElta',
        'Echo',
      ]);
    },
  );

  test(
    'skips or repeats renamed projects only when they cross the cursor',
    () async {
      final alpha = create('Alpha');
      final bravo = create('Bravo');
      final charlie = create('Charlie');
      final delta = create('Delta');
      final first = app.listProjects(PageInput(limit: 2));
      expect(first.items.map((row) => row.id), [alpha.id, bravo.id]);
      final writer = await openCore(Channel.agent);
      writer.updateProject(
        charlie.id,
        UpdateProjectInput(expectedRevision: 1, name: 'Ahead of Bravo'),
      );
      writer.updateProject(
        alpha.id,
        UpdateProjectInput(expectedRevision: 1, name: 'Zulu'),
      );
      final second = app.listProjects(
        PageInput(limit: 2, cursor: first.nextCursor!),
      );
      expect(second.items.map((row) => row.id), [delta.id, alpha.id]);
      expect(second.nextCursor, isNull);
      expect(app.listProjects().items.map((row) => row.id), [
        charlie.id,
        bravo.id,
        delta.id,
        alpha.id,
      ]);
    },
  );
}
