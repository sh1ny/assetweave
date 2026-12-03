import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

import 'errors.dart';
import 'inputs.dart';
import 'library.dart';
import 'mutation/mutation.dart';
import 'store/transaction.dart';

final class CreateProjectInput {
  CreateProjectInput({required String name, String notes = ''})
    : name = _projectName(name),
      notes = _projectNotes(notes);

  factory CreateProjectInput.fromJson(Map<String, Object?> input) {
    rejectUnknownFields(input, const {'name', 'notes'});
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

final class ProjectRecord {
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

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'notes': notes,
    'revision': revision,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
  };
}

final class ProjectCatalog {
  const ProjectCatalog(this._library, this._mutation);

  final Library _library;
  final MutationEngine _mutation;
  Database get _db => _library.database;

  ProjectRecord create(CreateProjectInput input) {
    final id = const Uuid().v4();
    return _mutation.mutate<ProjectRecord, Never>(
      targetType: 'project',
      targetId: id,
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

String _projectName(String value) {
  final name = value.trim();
  if (name.isEmpty || name.length > 200) {
    throw AssetWeaveError.invalidField('name', 'Use 1 to 200 characters.');
  }
  return name;
}

String _projectNotes(String notes) {
  if (notes.length > 16384) {
    throw AssetWeaveError.invalidField(
      'notes',
      'Use at most 16384 characters.',
    );
  }
  return notes;
}

final _projectId = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);

void _validateId(String id) {
  if (!_projectId.hasMatch(id)) {
    throw AssetWeaveError.invalidField('id', 'Expected a canonical UUID v4.');
  }
}

Never _projectNotFound() => throw const AssetWeaveError(
  AssetWeaveErrorCode.notFound,
  'Project was not found.',
);
