import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

import 'errors.dart';
import 'inputs.dart';
import 'library.dart';
import 'mutation/mutation.dart';
import 'pagination.dart';
import 'store/transaction.dart';

const createProjectInputSchema = OperationInput(
  {
    'name': {
      'type': 'string',
      'description':
          'Use 1 to $_maxProjectName UTF-16 code units after trimming.',
    },
    'notes': {'type': 'string', 'maxLength': _maxProjectNotes},
  },
  required: ['name'],
);

final class CreateProjectInput {
  static const maxNameLength = _maxProjectName;
  static const maxNotesLength = _maxProjectNotes;

  CreateProjectInput({required String name, String notes = ''})
    : name = _projectName(name),
      notes = _projectNotes(notes);

  factory CreateProjectInput.fromJson(Map<String, Object?> input) {
    rejectUnknownFields(input, createProjectInputSchema.properties.keys);
    return CreateProjectInput(
      name: readField<String>(input, 'name', 'Expected a name.'),
      notes: readOptionalField<String>(input, 'notes', 'Expected text.') ?? '',
    );
  }

  final String name;
  final String notes;
}

final class UpdateProjectInput {
  UpdateProjectInput({
    required this.expectedRevision,
    String? name,
    String? notes,
  }) : name = name == null ? null : _projectName(name),
       notes = notes == null ? null : _projectNotes(notes) {
    if (expectedRevision < 1) {
      throw AssetWeaveError.invalidField(
        'expectedRevision',
        'Expected a positive integer.',
      );
    }
    if (name == null && notes == null) {
      throw AssetWeaveError.invalidField(
        '',
        'Supply a name or notes to update.',
      );
    }
  }

  factory UpdateProjectInput.fromJson(Map<String, Object?> input) {
    rejectUnknownFields(input, const {'expectedRevision', 'name', 'notes'});
    return UpdateProjectInput(
      expectedRevision: readField<int>(
        input,
        'expectedRevision',
        'Expected a positive integer.',
      ),
      name: readOptionalField<String>(input, 'name', 'Expected a name.'),
      notes: readOptionalField<String>(input, 'notes', 'Expected text.'),
    );
  }

  final int expectedRevision;
  final String? name;
  final String? notes;
}

final class ProjectRecord implements JsonRecord {
  const ProjectRecord({
    required this.id,
    required this.name,
    required this.notes,
    required this.revision,
    required this.createdAt,
    required this.updatedAt,
  });

  factory ProjectRecord._fromRow(Row row) => ProjectRecord(
    id: row['id'] as String,
    name: row['name'] as String,
    notes: row['notes'] as String,
    revision: row['revision'] as int,
    createdAt: row['created_at'] as String,
    updatedAt: row['updated_at'] as String,
  );

  final String id;
  final String name;
  final String notes;
  final int revision;
  final String createdAt;
  final String updatedAt;

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'notes': notes,
    'revision': revision,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
  };
}

/// Matches the catalog's SQLite (ASCII lower(name), name, id) order.
int compareProjects(ProjectRecord left, ProjectRecord right) {
  final folded = _compareProjectNames(left.name, right.name, foldAscii: true);
  if (folded != 0) return folded;
  final original = _compareProjectNames(left.name, right.name);
  return original != 0 ? original : left.id.compareTo(right.id);
}

int _compareProjectNames(String left, String right, {bool foldAscii = false}) {
  // SQLite BINARY compares UTF-8 bytes, not Dart's UTF-16 code units.
  final a = left.runes.iterator;
  final b = right.runes.iterator;
  while (a.moveNext()) {
    if (!b.moveNext()) return 1;
    final x = foldAscii ? _asciiLower(a.current) : a.current;
    final y = foldAscii ? _asciiLower(b.current) : b.current;
    if (x != y) return x.compareTo(y);
  }
  return b.moveNext() ? -1 : 0;
}

int _asciiLower(int rune) => rune >= 0x41 && rune <= 0x5a ? rune + 0x20 : rune;

final class ProjectHistoryEntry implements JsonRecord {
  const ProjectHistoryEntry._({
    required this.snapshot,
    required this.actor,
    required this.at,
    required this.authority,
    required this.rationale,
  });

  final ProjectRecord snapshot;
  final Channel actor;
  final String at;
  final ProjectHistoryAuthority? authority;
  final String? rationale;

  int get revision => snapshot.revision;

  @override
  Map<String, Object?> toJson() => {
    'revision': revision,
    'actor': actor.name,
    'at': at,
    'snapshot': snapshot.toJson(),
    if (authority case final value?) 'authority': value.toJson(),
    'rationale': ?rationale,
  };
}

final class ProjectHistoryAuthority implements JsonRecord {
  const ProjectHistoryAuthority._({
    required this.id,
    required this.channel,
    required this.instruction,
    required this.recordedBy,
    required this.recordedAt,
  });

  final String id;
  final String channel;
  final String instruction;
  final Channel recordedBy;
  final String recordedAt;

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'channel': channel,
    'instruction': instruction,
    'recordedBy': recordedBy.name,
    'recordedAt': recordedAt,
  };
}

final class ProjectCatalog {
  const ProjectCatalog(this._library, this._mutation);

  final Library _library;
  final MutationEngine _mutation;
  Database get _db => _library.database;

  ProjectRecord create(CreateProjectInput input) =>
      _create(const Uuid().v4(), input, replay: false);

  ProjectRecord createForSetup(String id, CreateProjectInput input) {
    if (_mutation.channel != Channel.app) {
      throw AssetWeaveError.invalidField(
        'id',
        'Only desktop setup reserves project IDs.',
      );
    }
    _validateId(id);
    return _create(id, input, replay: true);
  }

  ProjectRecord _create(
    String id,
    CreateProjectInput input, {
    required bool replay,
  }) {
    return _mutation.mutate<ProjectRecord, ProjectRecord?>(
      targetType: 'project',
      targetId: id,
      checkRevisions: replay
          ? () {
              final existing = _find(id);
              if (existing != null &&
                  (existing.revision != 1 ||
                      existing.name != input.name ||
                      existing.notes != input.notes)) {
                throw const AssetWeaveError(
                  AssetWeaveErrorCode.conflict,
                  'The setup project has changed. Choose the project again.',
                );
              }
              return existing;
            }
          : null,
      unchanged: replay ? (existing) => existing : null,
      write: (context, _) {
        final project = ProjectRecord(
          id: id,
          name: input.name,
          notes: input.notes,
          revision: 1,
          createdAt: context.at,
          updatedAt: context.at,
        );
        _db.execute(
          '''
          INSERT INTO projects (id, name, notes, revision, created_at, updated_at)
          VALUES (?, ?, ?, ?, ?, ?)
        ''',
          [
            id,
            input.name,
            input.notes,
            project.revision,
            context.at,
            context.at,
          ],
        );
        _recordRevision(project, context.eventId);
        return MutationChange(after: project.toJson(), result: project);
      },
    );
  }

  ProjectRecord get(String id) {
    _validateId(id);
    return protectStorage(() => _find(id) ?? _projectNotFound());
  }

  ProjectRecord update(String id, UpdateProjectInput input) {
    _validateId(id);
    return _mutation.mutate<ProjectRecord, ProjectRecord>(
      targetType: 'project',
      targetId: id,
      checkRevisions: () {
        final current = _find(id);
        if (current == null || current.revision != input.expectedRevision) {
          throw AssetWeaveError(
            AssetWeaveErrorCode.conflict,
            'This record has changed. Reload the current record and explicitly retry your edit.',
            expectedRevision: input.expectedRevision,
            current: current?.toJson(),
          );
        }
        return current;
      },
      write: (context, observed) {
        final current = observed!;
        final updated = ProjectRecord(
          id: id,
          name: input.name ?? current.name,
          notes: input.notes ?? current.notes,
          revision: current.revision + 1,
          createdAt: current.createdAt,
          updatedAt: context.at,
        );
        _db.execute(
          '''
          UPDATE projects SET name = ?, notes = ?, revision = ?, updated_at = ? WHERE id = ?
        ''',
          [
            updated.name,
            updated.notes,
            updated.revision,
            updated.updatedAt,
            id,
          ],
        );
        _recordRevision(updated, context.eventId);
        return MutationChange(
          before: current.toJson(),
          after: updated.toJson(),
          result: updated,
        );
      },
    );
  }

  QueryPage<ProjectRecord> list(PageInput input) {
    final cursor = KeysetCursor<({String name, String id})>(
      'projects/lower-name',
      input,
      decodeKey: (data) => switch (data) {
        [String name, String id]
            when name.isNotEmpty &&
                name.length <= _maxProjectName &&
                _projectId.hasMatch(id) =>
          (name: name, id: id),
        _ => null,
      },
      encodeKey: (key) => [key.name, key.id],
    );
    final after = cursor.decode();
    return protectStorage(
      () => inTransaction(_db, 'BEGIN', () {
        final rows = _db.select(
          '''
        SELECT id, name, notes, revision, created_at, updated_at FROM projects
        ${after == null ? '' : '''
          WHERE lower(name) >= lower(?1)
            AND (lower(name), name, id) > (lower(?1), ?1, ?2)
        '''}
        ORDER BY lower(name), name, id LIMIT ?
      ''',
          [
            if (after != null) ...[after.name, after.id],
            cursor.fetchCount,
          ],
        );
        return cursor.page(
          rows,
          _library.watermark,
          ProjectRecord._fromRow,
          (item) => (name: item.name, id: item.id),
        );
      }),
    );
  }

  Set<String> createdAfter(int watermark, List<String> ids) {
    if (ids.length > 50) {
      throw AssetWeaveError.invalidField('ids', 'Use at most 50 project IDs.');
    }
    if (ids.isEmpty) return {};
    return protectStorage(() {
      final keys = List.filled(ids.length, '?').join(', ');
      final rows = _db.select(
        'SELECT project_id FROM project_revisions '
        'WHERE revision = 1 AND project_id IN ($keys) AND audit_event_id > ?',
        [...ids, watermark],
      );
      return {for (final row in rows) row['project_id'] as String};
    });
  }

  QueryPage<ProjectHistoryEntry> history(String id, PageInput input) {
    _validateId(id);
    final cursor = KeysetCursor<int>(
      'projects/$id/history',
      input,
      decodeKey: (data) => switch (data) {
        [int revision] when revision > 0 => revision,
        _ => null,
      },
      encodeKey: (revision) => [revision],
    );
    final after = cursor.decode() ?? 0;
    return protectStorage(
      () => inTransaction(_db, 'BEGIN', () {
        final projects = _db.select(
          'SELECT created_at FROM projects WHERE id = ?',
          [id],
        );
        if (projects.isEmpty) _projectNotFound();
        final createdAt = projects.single['created_at'] as String;
        final rows = _db.select(
          '''
        SELECT r.revision, r.name, r.notes, a.actor, a.recorded_at, a.rationale,
               u.id AS authority_id, u.channel AS authority_channel, u.instruction,
               u.recorded_by AS authority_actor, u.recorded_at AS authority_at
        FROM project_revisions r
        JOIN audit_events a ON a.id = r.audit_event_id
        LEFT JOIN authorities u ON u.id = a.authority_id
        WHERE r.project_id = ? AND r.revision > ?
        ORDER BY r.revision LIMIT ?
      ''',
          [id, after, cursor.fetchCount],
        );
        return cursor.page(
          rows,
          _library.watermark,
          (row) => _historyEntry(row, id, createdAt),
          (item) => item.revision,
        );
      }),
    );
  }

  ProjectRecord? _find(String id) {
    final row = _db.select(
      '''
      SELECT id, name, notes, revision, created_at, updated_at FROM projects WHERE id = ?
    ''',
      [id],
    );
    return row.isEmpty ? null : ProjectRecord._fromRow(row.single);
  }

  void _recordRevision(ProjectRecord project, int eventId) => _db.execute(
    '''
    INSERT INTO project_revisions (project_id, revision, name, notes, audit_event_id)
    VALUES (?, ?, ?, ?, ?)
  ''',
    [project.id, project.revision, project.name, project.notes, eventId],
  );
}

ProjectHistoryEntry _historyEntry(Row row, String id, String createdAt) {
  final at = row['recorded_at'] as String;
  final authorityId = row['authority_id'] as String?;
  return ProjectHistoryEntry._(
    snapshot: ProjectRecord(
      id: id,
      name: row['name'] as String,
      notes: row['notes'] as String,
      revision: row['revision'] as int,
      createdAt: createdAt,
      updatedAt: at,
    ),
    actor: Channel.values.byName(row['actor'] as String),
    at: at,
    authority: authorityId == null
        ? null
        : ProjectHistoryAuthority._(
            id: authorityId,
            channel: row['authority_channel'] as String,
            instruction: row['instruction'] as String,
            recordedBy: Channel.values.byName(row['authority_actor'] as String),
            recordedAt: row['authority_at'] as String,
          ),
    rationale: row['rationale'] as String?,
  );
}

const _maxProjectName = 200;
const _maxProjectNotes = 16384;

String _projectName(String value) {
  final name = value.trim();
  if (name.isEmpty || name.length > _maxProjectName) {
    throw AssetWeaveError.invalidField('name', 'Use 1 to 200 characters.');
  }
  return name;
}

String _projectNotes(String notes) {
  if (notes.length > _maxProjectNotes) {
    throw AssetWeaveError.invalidField(
      'notes',
      'Use at most 16384 characters.',
    );
  }
  return notes;
}

const projectIdPattern =
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$';
final _projectId = RegExp(projectIdPattern);

bool isProjectId(String value) => _projectId.hasMatch(value);

void _validateId(String id) {
  if (!isProjectId(id)) {
    throw AssetWeaveError.invalidField('id', 'Expected a canonical UUID v4.');
  }
}

Never _projectNotFound() => throw const AssetWeaveError(
  AssetWeaveErrorCode.notFound,
  'Project was not found.',
);
