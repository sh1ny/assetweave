import 'dart:convert';

import 'package:path/path.dart' as p;

import '../catalog_store.dart';
import '../content/canonical_json.dart';
import '../content/content_manifest.dart';
import '../errors.dart';
import '../inputs.dart';
import '../normalization/normalize_name.dart';

const captureMetadataLimit = 256 * 1024;
const _textLimit = 16384;
const _maxClaims = 128;
const _maxInputs = 128;
final _unsafeSourceName = RegExp(r'[\\/:\x00-\x1f\x7f-\x9f]|^\.+$');
final _nonLocalPath = RegExp(r'^[\\/]{2}|(?<!^[a-zA-Z]):');
final _mediaType = RegExp(
  r'^[a-z0-9!#$&^_.+-]+/[a-z0-9!#$&^_.+-]+$',
  caseSensitive: false,
);

/// An explicit local source. Only its label reaches the manifest; capture
/// checks the Windows handle facts as well as both passes' bytes.
final class FileSource {
  const FileSource(this.path, {this.sourceName, this.mediaType});

  final String path;
  final String? sourceName;
  final String? mediaType;
}

/// Captures artifact-level inputs only. Clip pins, requests, and gaps are not
/// part of this command.
final class CaptureInput {
  const CaptureInput({
    required this.operationId,
    required this.projectId,
    required this.assetId,
    required this.kind,
    required this.name,
    required this.sources,
    this.notes = '',
    this.slotId,
    this.claims = const [],
    this.inputs = const [],
  });

  final String operationId;
  final String projectId;
  final String assetId;
  final String kind;
  final String name;
  final String notes;
  final String? slotId;
  final List<FileSource> sources;
  final List<ProvenanceClaim> claims;
  final List<ArtifactInput> inputs;
}

final class ArtifactInput {
  const ArtifactInput(this.artifactId, {this.role});

  final String artifactId;
  final String? role;

  Map<String, Object?> toJson() => {'artifactId': artifactId, 'role': ?role};
}

final class ClaimSource {
  const ClaimSource(this.kind, {this.detail});

  final String kind;
  final String? detail;

  Map<String, Object?> toJson() => {'kind': kind, 'detail': ?detail};
}

enum ClaimState { known, unknown, absent }

final class ProvenanceClaim {
  const ProvenanceClaim.known(this.field, this.source, this.value)
    : state = ClaimState.known;
  const ProvenanceClaim.unknown(this.field, this.source)
    : state = ClaimState.unknown,
      value = null;
  const ProvenanceClaim.absent(this.field, this.source)
    : state = ClaimState.absent,
      value = null;

  final String field;
  final ClaimSource source;
  final ClaimState state;
  final Object? value;

  Map<String, Object?> toJson() => {
    'field': field,
    'state': state.name,
    if (state == ClaimState.known) 'value': value,
    'source': source.toJson(),
  };
}

typedef PreparedSource = ({String path, String sourceName, String? mediaType});

List<PreparedSource> prepareSources(String kind, List<FileSource> sources) {
  validateMemberCount(kind, sources.length);
  final names = <String>{};
  return [
    for (final (index, source) in sources.indexed)
      _prepareSource(source, 'members.$index', names),
  ];
}

PreparedSource _prepareSource(
  FileSource source,
  String field,
  Set<String> names,
) {
  final path = source.path;
  if (path.isEmpty || path.contains('\x00') || _nonLocalPath.hasMatch(path)) {
    throw AssetWeaveError.invalidField('$field.path', 'Name a local file.');
  }
  return (
    path: path,
    sourceName: _label(
      source.sourceName ?? p.basename(path),
      '$field.sourceName',
      names,
    ),
    mediaType: _type(source.mediaType, '$field.mediaType'),
  );
}

void validateMemberCount(String kind, int count) {
  final min = kind == 'png-sequence' ? 2 : 1;
  final max = kind == 'png-sequence' ? memberCountLimit : 1;
  if (count < min || count > max) {
    throw AssetWeaveError.invalidField(
      'members',
      min == max
          ? 'Supply exactly one member.'
          : 'Supply $min to $max ordered members.',
    );
  }
}

void validatePreservedMembers(String kind, List<ContentMember> members) {
  validateMemberCount(kind, members.length);
  final names = <String>{};
  for (final member in members) {
    final field = 'members.${member.ordinal}';
    if (member.byteCount == 0 ||
        member.sourceName !=
            _label(member.sourceName, '$field.sourceName', names) ||
        member.mediaType != _type(member.mediaType, '$field.mediaType')) {
      throw AssetWeaveError.invalidField(field, 'Invalid preserved member.');
    }
  }
}

String _label(String text, String field, Set<String> names) {
  final name = _requiredText(text, field);
  if (_unsafeSourceName.hasMatch(name) || !names.add(name)) {
    throw AssetWeaveError.invalidField(
      field,
      'Use a distinct file name without path separators or control characters.',
    );
  }
  return name;
}

String? _type(String? text, String field) {
  if (text == null) return null;
  final type = trimCatalogName(text);
  if (type.length > 100 || !_mediaType.hasMatch(type)) {
    throw AssetWeaveError.invalidField(
      field,
      'Use a media type such as image/png.',
    );
  }
  return type;
}

void validateOperationId(String id) {
  if (!isContentId(id)) {
    throw AssetWeaveError.invalidField(
      'operationId',
      'Expected a canonical UUID.',
    );
  }
}

final class CaptureMetadata {
  CaptureMetadata._({
    required this.projectId,
    required this.assetId,
    required this.kind,
    required this.name,
    required this.notes,
    required this.slotId,
    required this.claims,
    required this.inputs,
  });

  factory CaptureMetadata.validate({
    required String projectId,
    required String assetId,
    required String kind,
    required String name,
    required String notes,
    required String? slotId,
    required List<ProvenanceClaim> claims,
    required List<ArtifactInput> inputs,
  }) {
    validateCatalogId(projectId, 'projectId');
    validateCatalogId(assetId, 'assetId');
    if (slotId != null) validateCatalogId(slotId, 'slotId');
    if (claims.length > _maxClaims) {
      throw AssetWeaveError.invalidField(
        'claims',
        'Supply at most $_maxClaims claims.',
      );
    }
    if (inputs.length > _maxInputs) {
      throw AssetWeaveError.invalidField(
        'inputs',
        'Supply at most $_maxInputs inputs.',
      );
    }
    final fields = <String>{};
    final metadata = CaptureMetadata._(
      projectId: projectId,
      assetId: assetId,
      kind: _requiredText(kind, 'kind'),
      name: _requiredText(name, 'name'),
      notes: _boundedText(notes, 'notes'),
      slotId: slotId,
      claims: [
        for (final (index, claim) in claims.indexed)
          normalizeClaim(claim, prefix: 'claims.$index'),
      ],
      inputs: [
        for (final (index, input) in inputs.indexed)
          _normalizeInput(input, 'inputs.$index'),
      ],
    );
    for (final (index, claim) in metadata.claims.indexed) {
      if (!fields.add(claim.field)) {
        throw AssetWeaveError.invalidField(
          'claims.$index.field',
          'Claim fields must be distinct.',
        );
      }
    }
    requireMetadataSize(canonicalContentJson(metadata.toJson()), 'metadata');
    return metadata;
  }

  factory CaptureMetadata.fromInput(CaptureInput input) =>
      CaptureMetadata.validate(
        projectId: input.projectId,
        assetId: input.assetId,
        kind: input.kind,
        name: input.name,
        notes: input.notes,
        slotId: input.slotId,
        claims: input.claims,
        inputs: input.inputs,
      );

  factory CaptureMetadata.fromJson(Map<String, Object?> json) {
    rejectUnknownFields(json, const [
      'projectId',
      'assetId',
      'kind',
      'name',
      'notes',
      'slotId',
      'claims',
      'inputs',
    ]);
    return CaptureMetadata.validate(
      projectId: readField<String>(json, 'projectId', 'Expected a project ID.'),
      assetId: readField<String>(json, 'assetId', 'Expected an asset ID.'),
      kind: readField<String>(json, 'kind', 'Expected a kind.'),
      name: readField<String>(json, 'name', 'Expected a name.'),
      notes: readField<String>(json, 'notes', 'Expected text.'),
      slotId: readOptionalField<String>(json, 'slotId', 'Expected a slot ID.'),
      claims: [
        for (final item in readField<List<Object?>>(
          json,
          'claims',
          'Expected a list.',
        ))
          _readClaim(_object(item, 'claims')),
      ],
      inputs: [
        for (final item in readField<List<Object?>>(
          json,
          'inputs',
          'Expected a list.',
        ))
          _readInput(_object(item, 'inputs')),
      ],
    );
  }

  final String projectId;
  final String assetId;
  final String kind;
  final String name;
  final String notes;
  final String? slotId;
  final List<ProvenanceClaim> claims;
  final List<ArtifactInput> inputs;

  Map<String, Object?> toJson() => {
    'projectId': projectId,
    'assetId': assetId,
    'kind': kind,
    'name': name,
    'notes': notes,
    'slotId': ?slotId,
    'claims': [for (final claim in claims) claim.toJson()],
    'inputs': [for (final input in inputs) input.toJson()],
  };
}

String normalizeClaimField(String text, [String field = 'field']) =>
    _requiredText(text, field);

ProvenanceClaim normalizeClaim(
  ProvenanceClaim claim, {
  String prefix = 'claim',
}) {
  final field = normalizeClaimField(claim.field, '$prefix.field');
  final detail = claim.source.detail;
  final source = ClaimSource(
    _requiredText(claim.source.kind, '$prefix.source.kind'),
    detail: detail == null
        ? null
        : _boundedText(detail, '$prefix.source.detail'),
  );
  switch (claim.state) {
    case ClaimState.known:
      final String canonical;
      try {
        canonical = canonicalContentJson(claim.value, maxDepth: 64);
      } on FormatException {
        throw AssetWeaveError.invalidField(
          '$prefix.value',
          'Use valid JSON with finite numbers and at most 64 levels of nesting.',
        );
      }
      requireMetadataSize(canonical, '$prefix.value');
      return ProvenanceClaim.known(field, source, decodeClaimValue(canonical));
    case ClaimState.unknown:
      return ProvenanceClaim.unknown(field, source);
    case ClaimState.absent:
      return ProvenanceClaim.absent(field, source);
  }
}

Object? decodeClaimValue(String canonical) => jsonDecode(
  canonical,
  reviver: (_, value) => switch (value) {
    final Map<String, Object?> map => Map<String, Object?>.unmodifiable(map),
    final List<Object?> list => List<Object?>.unmodifiable(list),
    _ => value,
  },
);

void requireMetadataSize(String canonical, String field) {
  if (canonical.length > captureMetadataLimit ||
      utf8.encode(canonical).length > captureMetadataLimit) {
    throw AssetWeaveError.invalidField(
      field,
      'Use at most 256 KiB of canonical UTF-8 JSON.',
    );
  }
}

ArtifactInput _normalizeInput(ArtifactInput input, String field) {
  validateCatalogId(input.artifactId, '$field.artifactId');
  final role = input.role;
  return ArtifactInput(
    input.artifactId,
    role: role == null ? null : _requiredText(role, '$field.role'),
  );
}

String _requiredText(String text, String field) {
  final value = trimCatalogName(text);
  if (value.isEmpty || value.length > 200) {
    throw AssetWeaveError.invalidField(field, 'Use 1 to 200 characters.');
  }
  return _unicodeText(value, field);
}

String _boundedText(String text, String field) {
  if (text.length > _textLimit) {
    throw AssetWeaveError.invalidField(
      field,
      'Use at most $_textLimit characters.',
    );
  }
  return _unicodeText(text, field);
}

String _unicodeText(String text, String field) {
  try {
    requireContentUnicode(text);
    return text;
  } on FormatException {
    throw AssetWeaveError.invalidField(field, 'Use valid Unicode text.');
  }
}

Map<String, Object?> _object(Object? json, String field) =>
    json is Map<String, Object?>
    ? json
    : throw AssetWeaveError.invalidField(field, 'Expected an object.');

ArtifactInput _readInput(Map<String, Object?> json) {
  rejectUnknownFields(json, const ['artifactId', 'role']);
  return ArtifactInput(
    readField<String>(json, 'artifactId', 'Expected an artifact ID.'),
    role: readOptionalField<String>(json, 'role', 'Expected a role.'),
  );
}

ProvenanceClaim _readClaim(Map<String, Object?> json) {
  rejectUnknownFields(json, const ['field', 'state', 'source', 'value']);
  final sourceJson = _object(json['source'], 'source');
  rejectUnknownFields(sourceJson, const ['kind', 'detail']);
  final source = ClaimSource(
    readField<String>(sourceJson, 'kind', 'Expected a source kind.'),
    detail: readOptionalField<String>(sourceJson, 'detail', 'Expected text.'),
  );
  final field = readField<String>(json, 'field', 'Expected a field.');
  final hasValue = json.containsKey('value');
  return switch (json['state']) {
    'known' when hasValue => ProvenanceClaim.known(
      field,
      source,
      json['value'],
    ),
    'unknown' when !hasValue => ProvenanceClaim.unknown(field, source),
    'absent' when !hasValue => ProvenanceClaim.absent(field, source),
    _ => throw AssetWeaveError.invalidField(
      'state',
      'Expected a valid claim state and value.',
    ),
  };
}
