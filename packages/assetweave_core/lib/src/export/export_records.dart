import 'dart:typed_data';

import '../pagination.dart';

enum ExportAttemptStatus {
  pending('pending'),
  notConnected('not-connected'),
  failed('failed'),
  blockedModified('blocked-modified'),
  written('written'),
  upToDate('up-to-date'),
  kept('kept'),
  removed('removed');

  const ExportAttemptStatus(this.wireName);
  final String wireName;
}

enum ExportState {
  notConnected('not-connected'),
  pending('pending'),
  inSync('in-sync'),
  staleCleared('stale-cleared'),
  failed('failed'),
  blockedModified('blocked-modified');

  const ExportState(this.wireName);
  final String wireName;
}

enum ExportTargetMode { defaultTarget, custom }

enum ExportTargetFormat {
  png('png'),
  gif('gif'),
  pngSequence('png'),
  opaque('bin');

  const ExportTargetFormat(this.extension);
  final String extension;
}

final class DefaultExportTargetHint {
  const DefaultExportTargetHint({
    required this.relativePath,
    required this.needsSlotId,
  });

  /// Unreserved display hint; `{id}` is literal when a slot ID is needed.
  final String relativePath;
  final bool needsSlotId;
}

final class SlotExportStatuses {
  const SlotExportStatuses({required this.watermark, required this.slots});

  /// Catalog consistency only, not a version for the game folder's connectivity.
  final int watermark;
  final Map<String, SlotExportStatus> slots;
}

final class SlotExportTarget implements JsonRecord {
  const SlotExportTarget(this.mode, this.relativePath, this.revision);

  final ExportTargetMode mode;

  /// Relative to the configured export root, including the format extension
  /// for a single file or the folder name for a sequence.
  final String relativePath;
  final int revision;

  @override
  Map<String, Object?> toJson() => {
    'mode': mode == ExportTargetMode.custom ? 'custom' : 'default',
    'relativePath': relativePath,
    'revision': revision,
  };
}

final class ExportResult implements JsonRecord {
  const ExportResult({
    required this.status,
    this.auditEventId,
    this.selectionAuditEventId,
    this.recordedAt,
    this.path,
    this.detail,
    this.conflictingSlotId,
    this.modifiedPaths = const [],
    this.retainedPaths = const [],
    this.recoveryPaths = const [],
  });

  final ExportAttemptStatus status;
  final int? auditEventId;
  final int? selectionAuditEventId;
  final String? recordedAt;

  /// Game-folder-relative file or sequence folder.
  final String? path;
  final String? detail;
  final String? conflictingSlotId;
  final List<String> modifiedPaths;
  final List<String> retainedPaths;
  final List<String> recoveryPaths;

  @override
  Map<String, Object?> toJson() => {
    'status': status.wireName,
    'auditEventId': ?auditEventId,
    'selectionAuditEventId': ?selectionAuditEventId,
    'recordedAt': ?recordedAt,
    'path': ?path,
    'detail': ?detail,
    'conflictingSlotId': ?conflictingSlotId,
    if (modifiedPaths.isNotEmpty) 'modifiedPaths': modifiedPaths,
    if (retainedPaths.isNotEmpty) 'retainedPaths': retainedPaths,
    if (recoveryPaths.isNotEmpty) 'recoveryPaths': recoveryPaths,
  };
}

final class SlotExportStatus implements JsonRecord {
  const SlotExportStatus({
    required this.state,
    required this.target,
    this.path,
    this.latestAttempt,
    this.retainedPaths = const [],
    this.recoveryPaths = const [],
  });

  final ExportState state;
  final SlotExportTarget target;
  final String? path;
  final ExportResult? latestAttempt;
  final List<String> retainedPaths;
  final List<String> recoveryPaths;

  @override
  Map<String, Object?> toJson() => {
    'state': state.wireName,
    'target': target.toJson(),
    'path': ?path,
    'latestAttempt': latestAttempt?.toJson(),
    'retainedPaths': retainedPaths,
    'recoveryPaths': recoveryPaths,
  };
}

final class ModifiedExportPreview {
  const ModifiedExportPreview({
    required this.path,
    required this.bytes,
    required this.modifiedAt,
    required this.confirmation,
  });
  final String path;
  final Uint8List bytes;
  int get byteCount => bytes.length;
  final DateTime modifiedAt;
  final String confirmation;
}

final class ProjectExportSummary {
  const ProjectExportSummary({
    required this.watermark,
    required this.attentionCount,
    required this.assets,
  });
  final int watermark;
  final int attentionCount;
  final Map<String, AssetExportSummary> assets;
}

final class AssetExportSummary {
  const AssetExportSummary({
    required this.slotCount,
    required this.selectedCount,
    required this.exportedCount,
    required this.attentionCount,
  });
  final int slotCount;
  final int selectedCount;
  final int exportedCount;
  final int attentionCount;
}
