import 'errors.dart';
import 'inputs.dart';
import 'mutation/mutation.dart';
import 'normalization/normalize_name.dart';
import 'pagination.dart';

const _maxName = 200;
const _maxNotes = 16384;
const catalogNameField = <String, Object?>{
  'type': 'string',
  'description': 'Use 1 to $_maxName UTF-16 code units after trimming.',
};
const catalogNotesField = <String, Object?>{
  'type': 'string',
  'maxLength': _maxNotes,
  'description': 'Use at most $_maxNotes UTF-16 code units.',
};
const expectedRevisionField = <String, Object?>{
  'type': 'integer',
  'minimum': 1,
};

final class CreateCatalogInput {
  CreateCatalogInput({required String name, String notes = ''})
    : name = validateCatalogName(name),
      notes = _notes(notes);

  factory CreateCatalogInput.fromJson(Map<String, Object?> input) {
    rejectUnknownFields(input, const ['name', 'notes']);
    return readCatalogCreateFields(input);
  }
  final String name;
  final String notes;
}

CreateCatalogInput readCatalogCreateFields(Map<String, Object?> input) =>
    CreateCatalogInput(
      name: readField<String>(input, 'name', 'Expected a name.'),
      notes: readOptionalField<String>(input, 'notes', 'Expected text.') ?? '',
    );

final class UpdateCatalogInput {
  UpdateCatalogInput({
    required this.expectedRevision,
    String? name,
    String? notes,
  }) : name = name == null ? null : validateCatalogName(name),
       notes = notes == null ? null : _notes(notes) {
    validateExpectedRevision(expectedRevision);
    if (name == null && notes == null) {
      throw AssetWeaveError.invalidField(
        '',
        'Supply a name or notes to update.',
      );
    }
  }

  factory UpdateCatalogInput.fromJson(Map<String, Object?> input) {
    rejectUnknownFields(input, const ['name', 'notes', 'expectedRevision']);
    return readCatalogUpdateFields(input);
  }
  final int expectedRevision;
  final String? name;
  final String? notes;
}

UpdateCatalogInput readCatalogUpdateFields(Map<String, Object?> input) =>
    UpdateCatalogInput(
      expectedRevision: readExpectedRevision(input),
      name: readOptionalField<String>(input, 'name', 'Expected a name.'),
      notes: readOptionalField<String>(input, 'notes', 'Expected text.'),
    );

const expectedRevisionMessage = 'Expected a positive integer.';

int readExpectedRevision(Map<String, Object?> input) =>
    readField<int>(input, 'expectedRevision', expectedRevisionMessage);

void validateExpectedRevision(int revision) {
  if (revision < 1) {
    throw AssetWeaveError.invalidField(
      'expectedRevision',
      expectedRevisionMessage,
    );
  }
}

String validateCatalogName(String value, {String field = 'name'}) {
  final name = trimCatalogName(value);
  if (name.isEmpty || name.length > _maxName) {
    throw AssetWeaveError.invalidField(field, 'Use 1 to $_maxName characters.');
  }
  return name;
}

String _notes(String notes) {
  if (notes.length > _maxNotes) {
    throw AssetWeaveError.invalidField(
      'notes',
      'Use at most $_maxNotes characters.',
    );
  }
  return notes;
}

bool isCatalogNameKey(String value) =>
    value.isNotEmpty && value.length <= _maxName;

abstract interface class CatalogSnapshot implements JsonRecord {
  int get revision;
}

final class AssetRecord implements CatalogSnapshot {
  const AssetRecord({
    required this.id,
    required this.projectId,
    required this.name,
    required this.notes,
    required this.stage,
    required this.revision,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String projectId;
  final String name;
  final String notes;
  final String? stage;
  @override
  final int revision;
  final String createdAt;
  final String updatedAt;

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'projectId': projectId,
    'name': name,
    'notes': notes,
    'stage': stage,
    'revision': revision,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
  };
}

final class SlotRecord implements CatalogSnapshot {
  const SlotRecord({
    required this.id,
    required this.assetId,
    required this.name,
    required this.normalizedName,
    required this.notes,
    required this.selectedCandidateId,
    required this.revision,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String assetId;
  final String name;
  final String normalizedName;
  final String notes;
  final String? selectedCandidateId;
  @override
  final int revision;
  final String createdAt;
  final String updatedAt;

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'assetId': assetId,
    'name': name,
    'normalizedName': normalizedName,
    'notes': notes,
    'selectedCandidateId': selectedCandidateId,
    'revision': revision,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
  };
}

final class CatalogHistoryEntry<T extends JsonRecord> implements JsonRecord {
  const CatalogHistoryEntry({
    required this.snapshot,
    required this.revision,
    required this.actor,
    required this.at,
    required this.authority,
    required this.rationale,
  });

  final T snapshot;
  final int revision;
  final Channel actor;
  final String at;
  final CatalogHistoryAuthority? authority;
  final String? rationale;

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

final class CatalogHistoryAuthority implements JsonRecord {
  const CatalogHistoryAuthority({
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
