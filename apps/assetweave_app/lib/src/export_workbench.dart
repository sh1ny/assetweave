import 'dart:math' as math;

import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter/foundation.dart';

import 'capture_workbench.dart';
import 'core_host.dart';
import 'decision_commands.dart';
import 'workspace_commands.dart';

typedef ExportBlock = ({
  String library,
  String slot,
  int attempt,
  int decision,
  int target,
  String? path,
});

final class ExportTargetDraft {
  ExportTargetDraft(SlotExportTarget target)
    : path = target.relativePath,
      revision = target.revision;
  String path;
  int revision;
  String? issue;
  int? latestRevision;
  String? latestPath;
  bool saving = false;
}

final class ExportWorkbench extends ChangeNotifier {
  ExportWorkbench(this._capture);
  final CaptureWorkbench _capture;
  final _drafts = <String, ExportTargetDraft>{};
  final _active = <String>{};
  final _errors = <String, String>{};
  Map<String, AssetExportSummary> _assets = const {};
  Map<String, SlotExportStatus> _slots = const {};
  (String?, String?, String?)? _loaded;
  String? _library;
  int? _attention;
  ExportBlock? _prompt;

  void offerPrompt(String id, ExportResult result) {
    final block = blocked(id);
    if (block?.attempt == result.auditEventId &&
        block?.decision == result.selectionAuditEventId) {
      _prompt = block;
    }
  }

  ExportBlock? takePrompt() {
    final block = _prompt;
    _prompt = null;
    return block != null && isCurrent(block) ? block : null;
  }

  bool _failed = false;
  bool _disposed = false;
  Future<void>? pending;

  (String?, String?, String?) get _scope => (
    _capture.catalog.available ? _capture.catalog.libraryPath : null,
    _capture.catalog.selected?.id,
    _capture.destination?.asset.id,
  );
  String? get slotId => _capture.destination?.slot?.id;
  bool get summaryFailed => _loaded == _scope && _failed;
  int? get attention => _loaded == _scope ? _attention : null;
  AssetExportSummary? asset(String id) =>
      _loaded == _scope ? _assets[id] : null;
  SlotExportStatus? status(String id) => _loaded == _scope ? _slots[id] : null;
  bool active(String id) => _active.contains(id);
  String? error(String id) => _errors[id];
  ExportTargetDraft? draft(String id) => _drafts[id];

  void _signal() {
    if (!_disposed) notifyListeners();
  }

  Future<T> read<T>(DecisionCommand<T> command) =>
      _capture.catalog.withHost((host) => host.decision(command));

  Future<void> readWindow(
    String projectId,
    String? assetId,
    List<String> ids, {
    required bool Function() live,
  }) async {
    final scope = _scope;
    if (scope.$1 == null || scope.$2 != projectId || scope.$3 != assetId) {
      return;
    }
    if (_library != scope.$1) {
      _drafts.clear();
      _errors.clear();
      _active.clear();
      _library = scope.$1;
    }
    final assets = <String, AssetExportSummary>{};
    final slots = <String, SlotExportStatus>{};
    int? count;
    var failed = false;
    if (assetId != null) {
      try {
        count = (await read(ReadProjectExportSummary(projectId, const [])))
            .attentionCount;
      } on Exception {
        failed = true;
      }
    }
    for (var start = 0; start == 0 || start < ids.length; start += 50) {
      if (_disposed || !live() || _scope != scope) return;
      final window = ids.sublist(start, math.min(start + 50, ids.length));
      try {
        if (assetId == null) {
          final result = await read(
            ReadProjectExportSummary(projectId, window),
          );
          count = result.attentionCount;
          assets.addAll(result.assets);
        } else if (window.isNotEmpty) {
          slots.addAll(
            (await read(ReadSlotExportStatuses(projectId, window))).slots,
          );
        }
      } on Exception {
        failed = true;
      }
    }
    if (_disposed || !live() || _scope != scope) return;
    _loaded = scope;
    _attention = count;
    _failed = failed;
    _assets = assets;
    _slots = slots;
    _signal();
  }

  VoidCallback begin(String id) {
    final scope = _scope;
    final linked = status(id)?.path != null;
    _errors.remove(id);
    if (linked) _active.add(id);
    _signal();
    return () {
      if (_scope.$1 != scope.$1) return;
      _active.remove(id);
      _signal();
    };
  }

  ExportBlock? blocked(String id) => _block(id, status(id));

  ExportBlock? _block(String id, SlotExportStatus? status) {
    final library = _scope.$1;
    final attempt = status?.latestAttempt;
    final attemptId = attempt?.auditEventId;
    final decision = attempt?.selectionAuditEventId;
    if (library == null ||
        slotId != id ||
        status?.state != ExportState.blockedModified ||
        attemptId == null ||
        decision == null) {
      return null;
    }
    return (
      library: library,
      slot: id,
      attempt: attemptId,
      decision: decision,
      target: status!.target.revision,
      path: status.path,
    );
  }

  bool isCurrent(ExportBlock block) =>
      !_disposed && blocked(block.slot) == block;

  Future<ModifiedExportPreview?> preview(ExportBlock block) async {
    if (!isCurrent(block)) return null;
    try {
      final preview = await read(ReadModifiedExportPreview(block.slot));
      if (preview == null || !isCurrent(block)) return null;
      final fresh = await read(ReadSlotExportStatus(block.slot));
      return isCurrent(block) && _block(block.slot, fresh) == block
          ? preview
          : null;
    } on Exception {
      return null;
    }
  }

  Future<void> retry(
    String id, {
    ExportBlock? block,
    String? confirmation,
  }) async {
    if (pending != null ||
        slotId != id ||
        active(id) ||
        (block != null && !isCurrent(block))) {
      return;
    }
    if ((block == null) != (confirmation == null)) return;
    final before = status(id);
    if (block == null && before?.state != ExportState.failed) return;
    final scope = _scope;
    final done = begin(id);
    final work = _retry(id, scope, before, block, confirmation);
    pending = work;
    try {
      await work;
    } finally {
      pending = null;
      done();
    }
  }

  Future<void> _retry(
    String id,
    (String?, String?, String?) scope,
    SlotExportStatus? before,
    ExportBlock? block,
    String? confirmation,
  ) async {
    bool live() => !_disposed && _scope == scope && slotId == id;
    try {
      final current = await read(ReadSlotExportStatus(id));
      if (!live()) return;
      if (block != null
          ? (_block(id, current) != block)
          : !_sameAttempt(before, current)) {
        return;
      }
      await read(
        RetryExport(
          id,
          overwriteModified: block != null,
          confirmation: confirmation,
        ),
      );
    } on Exception {
      if (live()) {
        _errors[id] = 'Could not retry the export. The selection is saved.';
      }
    } finally {
      if (live()) await _capture.refresh();
    }
  }

  static bool _sameAttempt(SlotExportStatus? before, SlotExportStatus after) =>
      before != null &&
      before.state == after.state &&
      before.path == after.path &&
      before.target.revision == after.target.revision &&
      before.latestAttempt?.auditEventId == after.latestAttempt?.auditEventId;

  void editTarget(String id) {
    final target = status(id)?.target;
    if (target == null || active(id)) return;
    _drafts.putIfAbsent(id, () => ExportTargetDraft(target));
    _signal();
  }

  void closeEditor(String id, {bool adopt = false}) {
    final draft = _drafts[id];
    if (adopt && draft?.latestRevision != null) {
      draft!.revision = draft.latestRevision!;
      draft.latestRevision = null;
      draft.latestPath = null;
      draft.issue = null;
    } else {
      _drafts.remove(id);
    }
    _signal();
  }

  Future<void> saveTarget(String id, {bool useDefault = false}) async {
    if (pending != null || active(id) || slotId != id) return;
    final target = status(id)?.target;
    if (target == null) return;
    final draft = _drafts.putIfAbsent(id, () => ExportTargetDraft(target));
    if (draft.latestRevision != null) return;
    draft.saving = true;
    draft.issue = null;
    _signal();
    final work = _saveTarget(id, draft, useDefault);
    pending = work;
    try {
      await work;
    } finally {
      pending = null;
      draft.saving = false;
      _signal();
    }
  }

  Future<void> _saveTarget(
    String id,
    ExportTargetDraft draft,
    bool useDefault,
  ) async {
    final scope = _scope;
    try {
      await read(
        SetSlotExportTarget(
          id,
          relativePath: useDefault ? null : draft.path,
          expectedRevision: draft.revision,
        ),
      );
      if (_scope.$1 == scope.$1) _drafts.remove(id);
    } on AssetWeaveError catch (error) {
      draft.issue = error.message;
      draft.latestRevision = error.current?['revision'] as int?;
      draft.latestPath = error.current?['relativePath'] as String?;
      if (error.current?['slotId'] case final String other) {
        final slot = _capture.slots
            .where((slot) => slot.id == other)
            .firstOrNull;
        if (slot != null) {
          draft.issue =
              'The path is reserved by ${slot.name}. Pick another path.';
        } else if (_scope == scope) {
          try {
            final conflicting = await _capture.workspace(
              ReadWorkspaceSlot(other),
            );
            draft.issue =
                'The path is reserved by ${conflicting.name}. Pick another path.';
          } on Exception {
            // The core's conflict stays visible if the other slot is unreadable.
          }
        }
      }
    } on CoreBusy {
      draft.issue = 'The library is busy; the target was not changed.';
    } on CoreHostLost {
      draft.issue = 'The save outcome is unknown. Reopen the library and check the target.';
    } finally {
      if (_scope == scope) await _capture.refresh();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
