enum AssetWeaveErrorCode {
  invalidRequest('INVALID_REQUEST'),
  notFound('NOT_FOUND'),
  conflict('CONFLICT'),
  missingAuthority('MISSING_AUTHORITY'),
  incompleteCapture('INCOMPLETE_CAPTURE'),
  contentUnavailable('CONTENT_UNAVAILABLE'),
  serviceUnavailable('SERVICE_UNAVAILABLE');

  const AssetWeaveErrorCode(this.wireName);

  final String wireName;
}

final class ValidationIssue {
  const ValidationIssue(this.path, this.message);

  final String path;
  final String message;

  Map<String, Object?> toJson() => {'path': path, 'message': message};
}

final class AssetWeaveError implements Exception {
  const AssetWeaveError(
    this.code,
    this.message, {
    this.issues,
    this.expectedRevision,
    this.current,
    this.alternatives,
    this.alternativesTruncated,
    this.alternativesQuery,
    this.watermark,
  });

  AssetWeaveError.invalidField(String path, String message)
    : this(
        AssetWeaveErrorCode.invalidRequest,
        'Invalid request.',
        issues: [ValidationIssue(path, message)],
      );

  const AssetWeaveError.unavailable(String message)
    : this(AssetWeaveErrorCode.serviceUnavailable, message);

  final AssetWeaveErrorCode code;
  final String message;
  final List<ValidationIssue>? issues;
  final int? expectedRevision;
  final Map<String, Object?>? current;
  final List<Map<String, Object?>>? alternatives;
  final bool? alternativesTruncated;
  final Map<String, Object?>? alternativesQuery;
  final int? watermark;

  Map<String, Object?> toJson() => {
    'code': code.wireName,
    'message': message,
    if (issues case final items?)
      'issues': [for (final issue in items) issue.toJson()],
    if (expectedRevision case final revision?) 'expectedRevision': revision,
    if (current != null ||
        (code == AssetWeaveErrorCode.conflict && expectedRevision != null))
      'current': current,
    if (alternatives case final items?) 'alternatives': items,
    if (alternativesTruncated case final truncated?)
      'alternativesTruncated': truncated,
    if (alternativesQuery case final query?) 'alternativesQuery': query,
    if (watermark case final value?) 'watermark': value,
  };

  Map<String, Object?> toEnvelope() => {'error': toJson()};

  @override
  String toString() => '${code.wireName}: $message';
}

const internalStorageError = AssetWeaveError.unavailable(
  'AssetWeave could not complete the request.',
);

const busyStorageError = AssetWeaveError.unavailable(
  'The library is busy; nothing was changed.',
);
