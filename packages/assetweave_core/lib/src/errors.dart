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

enum CaptureSpaceFailure { shortage, full }

const insufficientSpace = AssetWeaveError(
  AssetWeaveErrorCode.incompleteCapture,
  'Not enough space on the library drive.',
  spaceFailure: CaptureSpaceFailure.shortage,
);
const libraryDriveFull = AssetWeaveError(
  AssetWeaveErrorCode.incompleteCapture,
  'The library drive filled up. Check the capture before trying again.',
  spaceFailure: CaptureSpaceFailure.full,
);

enum CaptureFailureReason {
  changed('changed'),
  unreadable('unreadable'),
  stalled('stalled'),
  tooLarge('too-large');

  const CaptureFailureReason(this.wireName);
  final String wireName;
}

/// A pre-copy stop is not a storage error or an unconfirmed write.
final class CaptureStopped implements Exception {
  const CaptureStopped();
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
    this.captureFailure,
    this.spaceFailure,
    this.retryable = false,
    this.ambiguousCapture = false,
  });

  AssetWeaveError.invalidField(String path, String message)
    : this(
        AssetWeaveErrorCode.invalidRequest,
        'Invalid request.',
        issues: [ValidationIssue(path, message)],
      );

  const AssetWeaveError.unavailable(String message)
    : this(AssetWeaveErrorCode.serviceUnavailable, message);

  const AssetWeaveError.incompleteSource(
    int memberOrdinal,
    CaptureFailureReason reason,
  ) : this(
        AssetWeaveErrorCode.incompleteCapture,
        'The artwork could not be preserved.',
        captureFailure: (memberOrdinal: memberOrdinal, reason: reason),
      );

  final AssetWeaveErrorCode code;

  /// Whether this operation failed to acquire a database lock.
  bool get isBusy => identical(this, busyStorageError);
  final String message;
  final List<ValidationIssue>? issues;
  final int? expectedRevision;
  final Map<String, Object?>? current;
  final List<Map<String, Object?>>? alternatives;
  final bool? alternativesTruncated;
  final Map<String, Object?>? alternativesQuery;
  final int? watermark;
  final ({int memberOrdinal, CaptureFailureReason reason})? captureFailure;
  final bool retryable;
  final bool ambiguousCapture;
  final CaptureSpaceFailure? spaceFailure;

  Map<String, Object?> toJson() => {
    'code': code.wireName,
    'message': message,
    if (issues case final items?)
      'issues': [for (final issue in items) issue.toJson()],
    'expectedRevision': ?expectedRevision,
    if (current != null ||
        (code == AssetWeaveErrorCode.conflict && expectedRevision != null))
      'current': current,
    'alternatives': ?alternatives,
    'alternativesTruncated': ?alternativesTruncated,
    'alternativesQuery': ?alternativesQuery,
    'watermark': ?watermark,
    if (retryable) 'retryable': true,
    if (captureFailure case final member?) ...{
      'memberOrdinal': member.memberOrdinal,
      'reason': member.reason.wireName,
    },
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
