import 'dart:convert';
import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_core/src/library.dart' show Library;
import 'package:assetweave_core/src/mutation/mutation.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

const missingId = '95dd0790-c8de-4e31-b860-e1e2c85b57ef';

void main() {
  late String libraryPath;
  late AssetWeave app;
  late DateTime now;
  DateTime clock() => now;

  Future<AssetWeave> openCore(Channel channel) async {
    final core = await AssetWeave.open(
      LibraryRef(libraryPath),
      channel: channel,
      clock: clock,
    );
    addTearDown(core.close);
    return core;
  }

  Database openRaw() {
    final db = sqlite3.open(
      p.join(libraryPath, 'catalog.sqlite'),
      mode: OpenMode.readWrite,
    );
    addTearDown(db.close);
    return db;
  }

  setUp(() async {
    final temp = Directory.systemTemp.createTempSync('assetweave-mutation-');
    addTearDown(() => temp.deleteSync(recursive: true));
    libraryPath = p.join(temp.path, 'library');
    now = DateTime.utc(2026, 2, 3, 4, 5, 6, 7, 891);
    app = await openCore(Channel.app);
  });

  TypeMatcher<AssetWeaveError> errorCode(AssetWeaveErrorCode code) =>
      isA<AssetWeaveError>().having((error) => error.code, 'code', code);
  final invalid = errorCode(AssetWeaveErrorCode.invalidRequest);

  test(
    'commits each project revision with its audit event and watermark',
    () async {
      final agent = await openCore(Channel.agent);
      final reader = openRaw();
      final first = app.createProject(CreateProjectInput(name: 'Darksail'));
      expect(first.toJson(), {
        'id': first.id,
        'name': 'Darksail',
        'notes': '',
        'revision': 1,
        'createdAt': '2026-02-03T04:05:06.007Z',
        'updatedAt': '2026-02-03T04:05:06.007Z',
      });
      expect(agent.getProject(first.id).toJson(), first.toJson());
      expect(agent.watermark, 1);

      now = now.add(const Duration(milliseconds: 8));
      final second = agent.updateProject(
        first.id,
        UpdateProjectInput(expectedRevision: 1, notes: 'new'),
      );
      expect(app.getProject(first.id).toJson(), second.toJson());
      expect(second.updatedAt, '2026-02-03T04:05:06.015Z');
      expect(app.watermark, 2);
      final rows = reader.select('''
      SELECT a.*, r.revision, r.name, r.notes FROM audit_events a
      JOIN project_revisions r ON r.audit_event_id = a.id ORDER BY a.id
    ''');
      expect(rows.map((row) => row['id']), [1, 2]);
      expect(rows.map((row) => row['actor']), ['app', 'agent']);
      expect(rows.map((row) => row['target_id']), [first.id, first.id]);
      expect(rows.map((row) => row['recorded_at']), [
        first.createdAt,
        second.updatedAt,
      ]);
      expect(rows.map((row) => row['revision']), [1, 2]);
      expect(rows.map((row) => row['notes']), ['', 'new']);
      expect(jsonDecode(rows.first['before_json'] as String), isNull);
      expect(jsonDecode(rows.first['after_json'] as String), first.toJson());
      expect(jsonDecode(rows.last['before_json'] as String), first.toJson());
      expect(jsonDecode(rows.last['after_json'] as String), second.toJson());
    },
  );

  test('rolls back a project write when audit insertion fails', () {
    final project = app.createProject(CreateProjectInput(name: 'Keep'));
    final raw = openRaw();
    raw.execute('''
      CREATE TRIGGER reject_audit BEFORE INSERT ON audit_events
      BEGIN SELECT RAISE(ABORT, 'sensitive SQL at C:/private/catalog.sqlite'); END;
    ''');
    expect(
      () => app.updateProject(
        project.id,
        UpdateProjectInput(expectedRevision: 1, name: 'Change'),
      ),
      throwsA(
        errorCode(AssetWeaveErrorCode.serviceUnavailable)
            .having((error) => error.toEnvelope(), 'envelope', {
              'error': {
                'code': 'SERVICE_UNAVAILABLE',
                'message': 'AssetWeave could not complete the request.',
              },
            }),
      ),
    );
    expect(app.getProject(project.id).toJson(), project.toJson());
    expect(
      raw
          .select('SELECT revision FROM project_revisions')
          .map((row) => row['revision']),
      [1],
    );
    expect(raw.select('SELECT id FROM audit_events').map((row) => row['id']), [
      1,
    ]);
    expect(app.watermark, 1);
    raw.execute('DROP TRIGGER reject_audit');
    expect(
      app
          .updateProject(
            project.id,
            UpdateProjectInput(expectedRevision: 1, name: 'Retry'),
          )
          .revision,
      2,
    );
    expect(
      raw
          .select('SELECT id FROM audit_events ORDER BY id')
          .map((row) => row['id']),
      [1, 2],
    );
  });

  test('SQLite refuses deletion or rewrite of saved history', () {
    final project = app.createProject(CreateProjectInput(name: 'History'));
    final raw = openRaw();
    for (final sql in [
      'DELETE FROM projects',
      "UPDATE projects SET created_at = 'changed'",
      'INSERT OR REPLACE INTO projects SELECT * FROM projects',
      'DELETE FROM audit_events',
      "UPDATE audit_events SET rationale = 'changed'",
      'INSERT OR REPLACE INTO audit_events SELECT * FROM audit_events',
      'DELETE FROM project_revisions',
      "UPDATE project_revisions SET name = 'changed'",
      'INSERT OR REPLACE INTO project_revisions SELECT * FROM project_revisions',
    ]) {
      expect(
        () => raw.execute(sql),
        throwsA(isA<SqliteException>()),
        reason: sql,
      );
    }
    expect(app.getProject(project.id).toJson(), project.toJson());
    expect(app.watermark, 1);
    expect(
      raw.select('SELECT id, rationale FROM audit_events').single['rationale'],
      isNull,
    );
    expect(
      raw.select('SELECT name FROM project_revisions').single['name'],
      'History',
    );
  });

  test('reports contention without consuming an audit ID', () async {
    final contender = await Library.open(libraryPath);
    addTearDown(contender.close);
    final holder = openRaw();
    // Take the busy path on the first lock conflict; the connection's default
    // 5000 ms pragma is covered in library_test.dart, not by elapsed time here.
    contender.database.busyHandler = (_) => false;
    final engine = MutationEngine(
      contender.database,
      channel: Channel.agent,
      clock: clock,
    );
    holder.execute('BEGIN IMMEDIATE');
    try {
      expect(
        () => engine.mutate<Never, Never>(
          targetType: 'project',
          targetId: missingId,
          write: (_, _) => fail('Lock was acquired.'),
        ),
        throwsA(
          errorCode(AssetWeaveErrorCode.serviceUnavailable).having(
            (error) => error.message,
            'message',
            'The library is busy; nothing was changed.',
          ),
        ),
      );
      expect(app.watermark, 0);
      expect(holder.select('SELECT id FROM audit_events'), isEmpty);
    } finally {
      holder.execute('ROLLBACK');
    }
    app.createProject(CreateProjectInput(name: 'After contention'));
    expect(holder.select('SELECT id FROM audit_events').single['id'], 1);
  });

  test('rolls back authority, audit and data when a projector fails', () async {
    final library = await Library.open(libraryPath);
    addTearDown(library.close);
    final db = library.database;
    final engine = MutationEngine(db, channel: Channel.agent, clock: clock);
    Object? seenAudit;
    Object? seenAuthority;
    expect(
      () => engine.mutate<bool, Never>(
        targetType: 'project',
        targetId: missingId,
        authorityInstruction: 'Keep the evidence.',
        requiresAuthority: true,
        write: (context, _) {
          db.execute('INSERT INTO projects VALUES (?, ?, ?, 1, ?, ?)', [
            missingId,
            'Test',
            '',
            context.at,
            context.at,
          ]);
          return MutationChange(after: {'id': missingId}, result: true);
        },
        project: (_, _) {
          seenAudit = db.select('SELECT id FROM audit_events').single['id'];
          seenAuthority = db
              .select('SELECT instruction FROM authorities')
              .single['instruction'];
          throw StateError('failed projector');
        },
      ),
      throwsA(errorCode(AssetWeaveErrorCode.serviceUnavailable)),
    );
    expect(seenAudit, 1);
    expect(seenAuthority, 'Keep the evidence.');
    expect(db.select('SELECT id FROM projects'), isEmpty);
    expect(db.select('SELECT id FROM audit_events'), isEmpty);
    expect(db.select('SELECT id FROM authorities'), isEmpty);
    expect(library.watermark, 0);
  });

  test('creates distinct projects with the same trimmed name', () {
    final first = app.createProject(
      CreateProjectInput(name: '  Shared  ', notes: '  keep  '),
    );
    final second = app.createProject(
      CreateProjectInput(name: 'Shared', notes: 'different'),
    );
    expect(first.id, isNot(second.id));
    expect(
      first.id,
      matches(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
      ),
    );
    expect(app.getProject(first.id).name, 'Shared');
    expect(app.getProject(first.id).notes, '  keep  ');
    expect(app.getProject(second.id).notes, 'different');
  });

  test('rejects invalid names, notes and unknown keys', () {
    for (final (body, field) in [
      ({'name': '  '}, 'name'),
      ({'name': '🎮' * 101}, 'name'),
      ({'name': 'Darksail', 'notes': 'x' * 16385}, 'notes'),
      ({'name': 'Darksail', 'actor': 'agent'}, 'actor'),
      ({'name': 'Darksail', 'notes': null}, 'notes'),
    ]) {
      expect(
        () => app.createProject(CreateProjectInput.fromJson(body)),
        throwsA(
          invalid.having(
            (error) => error.issues?.single.path,
            'issue path',
            field,
          ),
        ),
      );
    }
    expect(app.watermark, 0);
    final boundary = app.createProject(
      CreateProjectInput(name: '🎮' * 100, notes: 'x' * 16384),
    );
    expect(boundary.name, '🎮' * 100);
    expect(boundary.notes, 'x' * 16384);
  });

  test('preserves omitted fields and records unchanged updates', () {
    final first = app.createProject(
      CreateProjectInput(name: 'Initial', notes: 'notes'),
    );
    final second = app.updateProject(
      first.id,
      UpdateProjectInput(expectedRevision: 1, name: 'Changed'),
    );
    final third = app.updateProject(
      first.id,
      UpdateProjectInput(expectedRevision: 2, notes: 'notes'),
    );
    expect(second.notes, first.notes);
    expect(third.name, second.name);
    expect(third.revision, 3);
    expect(third.createdAt, first.createdAt);
    final raw = openRaw();
    expect(
      raw
          .select('SELECT revision FROM project_revisions ORDER BY revision')
          .map((row) => row['revision']),
      [1, 2, 3],
    );
  });

  test('returns the full current row when a writer is stale', () async {
    final agent = await openCore(Channel.agent);
    final first = app.createProject(CreateProjectInput(name: 'Old'));
    final second = agent.updateProject(
      first.id,
      UpdateProjectInput(expectedRevision: 1, name: 'New'),
    );
    expect(
      () => app.updateProject(
        first.id,
        UpdateProjectInput(expectedRevision: 1, notes: 'stale'),
      ),
      throwsA(
        errorCode(AssetWeaveErrorCode.conflict)
            .having(
              (error) => error.toJson()['current'],
              'current',
              second.toJson(),
            )
            .having(
              (error) => error.toJson()['expectedRevision'],
              'expected revision',
              1,
            ),
      ),
    );
    expect(app.watermark, 2);
    final raw = openRaw();
    expect(
      raw
          .select('SELECT revision FROM project_revisions ORDER BY revision')
          .map((row) => row['revision']),
      [1, 2],
    );
  });

  test('returns a null current record for an update to a missing project', () {
    expect(
      () => app.updateProject(
        missingId,
        UpdateProjectInput(expectedRevision: 1, name: 'Missing'),
      ),
      throwsA(
        errorCode(AssetWeaveErrorCode.conflict)
            .having(
              (error) => error.toJson(),
              'error',
              containsPair('current', null),
            )
            .having((error) => error.expectedRevision, 'expected revision', 1),
      ),
    );
    expect(app.watermark, 0);
  });

  test('validates an update before checking the revision', () {
    final project = app.createProject(CreateProjectInput(name: 'Old'));
    app.updateProject(
      project.id,
      UpdateProjectInput(expectedRevision: 1, name: 'New'),
    );
    for (final bad in [
      {'expectedRevision': 1},
      {'expectedRevision': 1, 'name': ' '},
      {'expectedRevision': 0, 'notes': ''},
      {'expectedRevision': 1.5, 'notes': ''},
    ]) {
      expect(
        () => app.updateProject(project.id, UpdateProjectInput.fromJson(bad)),
        throwsA(invalid),
      );
    }
    expect(app.watermark, 2);
  });
}
