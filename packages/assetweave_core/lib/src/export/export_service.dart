import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:uuid/uuid.dart';

import '../capture/artifact_catalog.dart';
import '../content/content_manifest.dart';
import '../coordination_lock.dart';
import '../errors.dart';
import '../game_project_registry.dart';
import '../library.dart';
import '../mutation/mutation.dart';
import '../store/startup_wait.dart';
import '../store/transaction.dart';
import 'export_catalog.dart';
import 'export_claims.dart';
import 'export_disk.dart';
import 'export_plan.dart';
import 'export_records.dart';
import 'windows_export_fs.dart';

const _cannotWrite =
    'The game files could not be written safely. Retry after checking the linked folder.';
const _cannotReplace =
    'This volume does not support safe replacement of an existing game file.';
const _backupRemains =
    'Preserved game files need attention before export can continue.';
const _editDetected = 'A game file has changed.';
const _disconnected = 'The linked game folder is not available.';
const _claimed = 'The export destination is reserved by another slot.';
const _budget = Duration(seconds: 30);
const _pageSize = 50;

final class ExportService {
  ExportService(
    Library library,
    this._registry,
    MutationEngine mutation,
    this._artifacts,
    this._fs,
    this._wait,
  ) : _catalog = ExportCatalog(library, _registry, mutation),
      _channel = mutation.channel,
      _library = library.location.path;

  final GameProjectRegistry _registry;
  final ExportCatalog _catalog;
  final ArtifactCatalog _artifacts;
  final WindowsExportFs _fs;
  final StartupWait _wait;
  final Channel _channel;
  final String _library;
  late final _consentNonce = const Uuid().v4();

  SlotExportTarget target(String id) => _catalog.readTarget(id);
  SlotExportStatus status(String id) => _catalog.status(id);

  SlotExportStatuses statuses(String projectId, List<String> slotIds) =>
      _catalog.statuses(projectId, slotIds);

  ProjectExportSummary summary(String projectId, List<String> assetIds) =>
      _catalog.summary(projectId, assetIds);

  DefaultExportTargetHint targetHint(
    String assetId,
    String name,
    ExportTargetFormat format,
  ) => _catalog.targetHint(assetId, name, format);

  SlotExportTarget setTarget(
    String id,
    String? relativePath,
    int expectedRevision,
  ) {
    final slot = protectStorage(() => _catalog.slot(id));
    final link = slot.link;
    if (link == null) {
      throw const AssetWeaveError(
        AssetWeaveErrorCode.notFound,
        'Game link was not found.',
      );
    }
    final shape = _catalog.shapeOf(slot, _catalog.history(slot));
    _catalog.guardTarget(slot, expectedRevision, shape);
    final custom = relativePath == null
        ? null
        : validateExportRelative(relativePath);
    return underCoordinationLock(
      _library,
      gameLinkLockName(link.id),
      FileLock.shared,
      () {
        final ExportPathScope scope;
        try {
          scope = ExportPathScope(link.gameFolder);
        } on FileSystemException {
          throw const AssetWeaveError.unavailable(_disconnected);
        }
        try {
          final (path, claims) = custom == null
              ? _hintClaims(slot, shape, scope)
              : _customClaims(slot, custom, scope, sequence: shape.sequence);
          return _catalog.editTarget(
            slot,
            expectedRevision,
            path: path,
            custom: custom != null,
            shape: shape,
            nextClaims: claims,
          );
        } on UnsafeExportEntry {
          throw AssetWeaveError.invalidField(
            'relativePath',
            unsafeExportTarget,
          );
        } on FileSystemException {
          throw AssetWeaveError.invalidField(
            'relativePath',
            unsafeExportTarget,
          );
        } finally {
          scope.close();
        }
      },
    );
  }

  (String, List<Claim>) _hintClaims(
    ExportSlot slot,
    ExportTargetShape shape,
    ExportPathScope scope,
  ) {
    final stem = slot.proposedStem;
    for (var suffix = 1; ; suffix++) {
      final proposed = suffix == 1 ? stem : '${stem}_$suffix';
      final relative = targetPath(
        proposed,
        shape.extension,
        sequence: shape.sequence,
      );
      final (_, claims) = _customClaims(
        slot,
        relative,
        scope,
        sequence: shape.sequence,
        deriveFolder: false,
      );
      if (claims.every(
        (claim) => _catalog.claims.conflict(slot.id, claim) == null,
      )) {
        return (proposed, claims);
      }
      if (_catalog.claims.ancestorConflict(slot.id, claims.single)
          case final other?) {
        throw AssetWeaveError(
          AssetWeaveErrorCode.conflict,
          _claimed,
          current: {'slotId': other},
        );
      }
    }
  }

  (String, List<Claim>) _customClaims(
    ExportSlot slot,
    String path,
    ExportPathScope scope, {
    required bool sequence,
    bool deriveFolder = true,
  }) {
    final link = slot.link!;
    final root = validateExportRelative(link.exportRoot);
    final lexical = validateExportRelative('$root/$path');
    final relative = validateExportRelative(scope.resolve(lexical));
    final folder = sequence && deriveFolder ? sequencePath(relative) : relative;
    final checkedFolder = folder == relative
        ? relative
        : validateExportRelative(scope.resolve(folder, directory: true));
    return (
      relative.split('/').skip(root.split('/').length).join('/'),
      [
        _catalog.claims.inLink(
          link,
          relative,
          tree: sequence && checkedFolder == relative,
        ),
        if (checkedFolder != relative)
          _catalog.claims.inLink(link, checkedFolder, tree: true),
      ],
    );
  }

  Future<ExportResult?> afterDecision(String slotId, int auditId) async {
    try {
      if (protectStorage(() => _catalog.slot(slotId)).link == null) return null;
      return await _withLeases(slotId, _write);
    } on AssetWeaveError catch (error) {
      return _withoutAttempt(
        error.isBusy ? ExportAttemptStatus.pending : ExportAttemptStatus.failed,
        auditId,
        detail: error.isBusy ? null : _cannotWrite,
      );
    } on FileSystemException {
      return _withoutAttempt(
        ExportAttemptStatus.failed,
        auditId,
        detail: _cannotWrite,
      );
    }
  }

  Future<ExportResult> retry(
    String slotId, {
    required bool overwriteModified,
    String? instruction,
    String? confirmation,
  }) async {
    final text = instruction?.trim();
    if (_channel == Channel.app && instruction != null) {
      throw AssetWeaveError.invalidField(
        'instruction',
        'The app provides overwrite confirmation, not an instruction.',
      );
    }
    if (_channel == Channel.agent && confirmation != null) {
      throw AssetWeaveError.invalidField(
        'confirmation',
        'Agent retries use a fresh reported instruction.',
      );
    }
    if (overwriteModified &&
        _channel == Channel.agent &&
        (text == null || text.isEmpty)) {
      throw const AssetWeaveError(
        AssetWeaveErrorCode.missingAuthority,
        'A human instruction is required to overwrite game files.',
      );
    }
    if (text != null && (!overwriteModified || text.length > 16384)) {
      throw AssetWeaveError.invalidField(
        'instruction',
        'Use 1 to 16384 characters for an overwrite retry.',
      );
    }
    return _retry(
      slotId,
      overwriteModified: overwriteModified,
      instruction: text,
      confirmation: confirmation,
    );
  }

  Future<ExportResult> _retry(
    String slotId, {
    bool overwriteModified = false,
    String? instruction,
    String? confirmation,
    bool reconciling = false,
  }) async {
    final before = protectStorage(() => _catalog.slot(slotId));
    try {
      return await _withLeases(
            slotId,
            (slot) => _write(
              slot,
              overwrite: overwriteModified,
              instruction: instruction,
              confirmation: confirmation,
              reconciling: reconciling,
            ),
          ) ??
          _withoutAttempt(
            ExportAttemptStatus.notConnected,
            before.selectionAudit,
          );
    } on AssetWeaveError catch (error) {
      return _withoutAttempt(
        error.isBusy ? ExportAttemptStatus.pending : ExportAttemptStatus.failed,
        before.selectionAudit,
        detail: error.isBusy ? null : _cannotWrite,
      );
    }
  }

  Future<T?> _withLeases<T>(
    String id,
    Future<T> Function(ExportSlot) action,
  ) async {
    final deadline = _wait.deadline(_budget);
    final slotLock = (await CoordinationLock.open(
      _library,
      'export-$id.lock',
      create: true,
    ))!;
    try {
      await _acquire(slotLock, FileLock.exclusive, deadline);
      final slot = protectStorage(() => _catalog.slot(id));
      final link = slot.link;
      if (link == null) return null;
      final linkLock = (await CoordinationLock.open(
        _library,
        gameLinkLockName(link.id),
        create: true,
      ))!;
      try {
        await _acquire(linkLock, FileLock.shared, deadline);
        return await action(protectStorage(() => _catalog.slot(id)));
      } finally {
        await linkLock.close();
      }
    } finally {
      await slotLock.close();
    }
  }

  Future<void> _acquire(
    CoordinationLock lock,
    FileLock mode,
    StartupDeadline deadline,
  ) async {
    while (!await lock.tryAcquire(mode)) {
      if (!await deadline.retry()) throw busyStorageError;
    }
  }

  Future<ModifiedExportPreview?> preview(String slotId) async {
    if (_channel != Channel.app) {
      throw AssetWeaveError.invalidField(
        'slotId',
        'Only the app can preview modified game files.',
      );
    }
    protectStorage(() => _catalog.slot(slotId));
    try {
      return await _withLeases<ModifiedExportPreview?>(slotId, (slot) async {
        final state = status(slot.id);
        final attempt = state.latestAttempt;
        if (state.state != ExportState.blockedModified ||
            attempt == null ||
            attempt.modifiedPaths.isEmpty) {
          return null;
        }
        final disk = await ExportDisk.open(
          slot.link!.gameFolder,
          _library,
          _fs,
        );
        try {
          final path = attempt.modifiedPaths.first;
          final shown = await disk.preview(path);
          if (shown == null) return null;
          final stamps = await disk.observe({
            for (final path in attempt.modifiedPaths.skip(1)) path: null,
          });
          final checked = <String, ObservedFile>{
            path: shown.stamp,
            for (final MapEntry(key: path, value: observed) in stamps.entries)
              path: observed.stamp,
          };
          if (checked.length != attempt.modifiedPaths.length ||
              checked.values.any(
                (stamp) =>
                    stamp.sha256 == null ||
                    stamp.byteCount > modifiedPreviewByteLimit,
              )) {
            return null;
          }
          final plan = _catalog.history(slot).attempt!['plan_key']! as String;
          return ModifiedExportPreview(
            path: displayExportPath(slot.link, path)!,
            bytes: shown.bytes,
            modifiedAt: shown.modifiedAt,
            confirmation: _confirmation(
              slot,
              attempt.auditEventId!,
              plan,
              checked,
            ),
          );
        } finally {
          await disk.close();
        }
      });
    } on FileSystemException {
      return null;
    } on AssetWeaveError {
      return null;
    }
  }

  String _confirmation(
    ExportSlot slot,
    int attempt,
    String plan,
    Map<String, ObservedFile> checked,
  ) {
    final sorted = checked.keys.toList()..sort();
    return sha256
        .convert(
          utf8.encode(
            jsonEncode([
              _consentNonce,
              slot.id,
              slot.selectionAudit,
              slot.link!.ownershipEpoch,
              attempt,
              plan,
              for (final path in sorted)
                [
                  path,
                  checked[path]!.identity,
                  checked[path]!.byteCount,
                  checked[path]!.sha256,
                ],
            ]),
          ),
        )
        .toString();
  }

  ExportResult _recoveryFailure(
    ExportSlot slot,
    ExportPlan plan,
    ExportHistory history,
    List<String> paths, {
    required bool reconciling,
  }) {
    if (reconciling) {
      final previous = _catalog.publicAttempt(history.attempt, slot.link);
      if (previous != null &&
          previous.status == ExportAttemptStatus.failed &&
          previous.selectionAuditEventId == slot.selectionAudit &&
          previous.recoveryPaths.length == paths.length &&
          previous.recoveryPaths.toSet().containsAll(paths)) {
        return previous;
      }
    }
    return _catalog.outcome(
      slot,
      plan,
      ExportAttemptStatus.failed,
      detail: _backupRemains,
      preserved: paths,
    );
  }

  Future<ExportResult> _write(
    ExportSlot slot, {
    bool overwrite = false,
    String? instruction,
    String? confirmation,
    bool reconciling = false,
  }) async {
    final link = slot.link!;
    final history = protectStorage(() => _catalog.history(slot));
    final shape = _catalog.shapeOf(slot, history);
    var plan = _logicalPlan(slot, shape, const []);
    if (slot.selectionAudit == null &&
        slot.candidateId == null &&
        history.attempt == null) {
      return _withoutAttempt(ExportAttemptStatus.notConnected, null);
    }
    if (!_registry.paths.connected(link.gameFolder)) {
      if (history.preserved.isNotEmpty) {
        return _recoveryFailure(
          slot,
          plan,
          history,
          history.preserved,
          reconciling: reconciling,
        );
      }
      return _catalog.outcome(
        slot,
        plan,
        ExportAttemptStatus.failed,
        detail: _disconnected,
      );
    }
    ExportDisk? disk;
    String? intent;
    try {
      disk = await ExportDisk.open(link.gameFolder, _library, _fs);
      if (history.preserved.isNotEmpty) {
        final remaining = await disk.preserved(history.preserved);
        if (remaining.isNotEmpty) {
          return _recoveryFailure(
            slot,
            plan,
            history,
            remaining,
            reconciling: reconciling,
          );
        }
        _catalog.resolvedBackups(slot, plan);
      }
      final outstanding = <String>{};
      final known = <String, List<ExportFile>>{};
      void own(ExportFile file) => (known[file.path] ??= []).add(file);
      for (final file in history.owned) {
        own(file);
      }
      for (final open in history.pending) {
        final id = open['id']! as String;
        final journal = _catalog.checkpoints(id);
        for (final file in filesOf(open, 'planned_json')) {
          outstanding.addAll(await disk.recover(file, id, journal[file.path]));
          own(file);
        }
      }
      if (outstanding.isNotEmpty) {
        return _recoveryFailure(
          slot,
          plan,
          history,
          outstanding.toList(),
          reconciling: reconciling,
        );
      }
      for (final open in history.pending) {
        for (final file in filesOf(open, 'planned_json')) {
          await disk.cleanTemp(exportTemp(file.path, open['id']! as String));
        }
      }
      String? freeze;
      if (slot.artifactId case final artifact?) {
        final registered = _artifacts.readRegistration(artifact);
        final format = await disk.openArtwork(registered);
        final stem = slot.stem;
        for (var suffix = 1; ; suffix++) {
          final name = suffix == 1 ? stem : '${stem}_$suffix';
          final logical = _logicalPlan(
            slot,
            (extension: format, sequence: shape.sequence),
            registered.$3,
            stem: name,
          );
          plan = logical;
          plan = await _resolve(slot, logical, disk);
          final conflict = _firstConflict(slot, plan);
          if (conflict == null) {
            if (slot.storedTarget == null) freeze = name;
            break;
          }
          final ancestor = slot.storedTarget == null
              ? _catalog.claims.ancestorConflict(
                  slot.id,
                  _catalog.claims.inLink(link, plan.target!),
                )
              : null;
          if (slot.storedTarget != null || ancestor != null) {
            return _catalog.outcome(
              slot,
              plan,
              ExportAttemptStatus.failed,
              detail: _claimed,
              conflict: ancestor ?? conflict,
            );
          }
        }
      }
      final planPaths = {for (final entry in plan.files) entry.path: entry};
      final observed = await disk.observe({
        for (final path in {
          ...planPaths.keys,
          ...known.keys,
          ...history.retained,
        })
          path: overwrite
              ? null
              : {
                  if (planPaths[path] case final file?) file.byteCount,
                  for (final file in known[path] ?? const <ExportFile>[])
                    file.byteCount,
                },
      });
      bool isKnown(String path, ObservedFile stamp) =>
          known[path]?.any((file) => matchesStamp(stamp, file)) ?? false;
      if (slot.candidateId == null) {
        final policy = link.onClear == ExportClearPolicy.removeUnmodified.value;
        if (policy &&
            observed.entries.any((e) => isKnown(e.key, e.value.stamp))) {
          intent = _catalog.writing(slot, plan);
        }
        final kept = <ExportFile>[];
        final retained = <String>[];
        for (final MapEntry(key: path, value: file) in observed.entries) {
          final owns = isKnown(path, file.stamp);
          if (policy && owns) {
            if (await disk.remove(path, file.stamp)) continue;
          } else if (owns) {
            kept.add(
              ExportFile(path, file.stamp.sha256!, file.stamp.byteCount),
            );
          }
          retained.add(path);
        }
        retained.sort();
        return _catalog.outcome(
          slot,
          plan,
          policy ? ExportAttemptStatus.removed : ExportAttemptStatus.kept,
          intent: intent,
          files: kept,
          retained: retained,
        );
      }
      final modified = <String, ObservedFile>{};
      for (final MapEntry(key: path, value: file) in observed.entries) {
        if (!isKnown(path, file.stamp) &&
            (planPaths.containsKey(path) || known.containsKey(path))) {
          modified[path] = file.stamp;
        }
      }
      if (modified.isNotEmpty) {
        final latest = history.attempt;
        final approved =
            overwrite &&
            modified.keys.every(planPaths.containsKey) &&
            modified.values.every((stamp) => stamp.sha256 != null) &&
            (_channel == Channel.agent ||
                latest?['status'] == 'blocked-modified' &&
                    latest?['selection_audit_event_id'] ==
                        slot.selectionAudit &&
                    _attemptMatchesPlan(planFields(latest), plan) &&
                    confirmation ==
                        _confirmation(
                          slot,
                          latest!['audit_event_id']! as int,
                          latest['plan_key']! as String,
                          modified,
                        ));
        if (!approved) {
          return _catalog.outcome(
            slot,
            plan,
            ExportAttemptStatus.blockedModified,
            detail: _editDetected,
            modified: modified.keys.toList(),
          );
        }
      }
      final plannedAlreadyPresent = plan.files.every(
        (file) => matchesStamp(observed[file.path]?.stamp, file),
      );
      final baselineMatches = _sameFiles(
        filesOf(history.baseline, 'planned_json'),
        plan.files,
      );
      if (history.pending.isEmpty && plannedAlreadyPresent && baselineMatches) {
        final last = history.attempt;
        if (last?['selection_audit_event_id'] == slot.selectionAudit &&
            _attemptMatchesPlan(planFields(last), plan) &&
            (last?['status'] == 'written' || last?['status'] == 'up-to-date')) {
          final current = _catalog.publicAttempt(last, link)!;
          return ExportResult(
            status: ExportAttemptStatus.upToDate,
            auditEventId: current.auditEventId,
            recordedAt: current.recordedAt,
            selectionAuditEventId: current.selectionAuditEventId,
            path: current.path,
          );
        }
        return _catalog.outcome(
          slot,
          plan,
          ExportAttemptStatus.upToDate,
          files: plan.files,
        );
      }
      final replacements = <ExportFile>[];
      for (final file in plan.files) {
        final existing = observed[file.path];
        if (existing != null &&
            isKnown(file.path, existing.stamp) &&
            matchesStamp(existing.stamp, file)) {
          continue;
        }
        if (existing != null && !existing.canReplace) {
          return _catalog.outcome(
            slot,
            plan,
            ExportAttemptStatus.failed,
            detail: _cannotReplace,
          );
        }
        replacements.add(file);
      }
      intent = _catalog.writing(
        slot,
        plan,
        freeze: freeze,
        instruction: modified.isEmpty
            ? null
            : _channel == Channel.agent
            ? instruction
            : 'App action: overwrite modified export for slot ${slot.id}',
      );
      for (final file in replacements) {
        final ordinal = plan.files.indexOf(file);
        final checkpoint = await disk.prepare(
          file.path,
          intent,
          ordinal,
          observed[file.path]?.stamp,
        );
        if (checkpoint != null) {
          _catalog.checkpoint(intent, file.path, checkpoint);
        }
        final result = await disk.publish(file, intent);
        if (result.preserved.isNotEmpty) {
          return _catalog.outcome(
            slot,
            plan,
            ExportAttemptStatus.failed,
            intent: intent,
            detail: _backupRemains,
            preserved: result.preserved,
          );
        }
        if (result.blocked) {
          return _catalog.outcome(
            slot,
            plan,
            ExportAttemptStatus.blockedModified,
            intent: intent,
            detail: _editDetected,
            modified: [file.path],
          );
        }
      }
      for (final path in known.keys) {
        if (planPaths.containsKey(path)) continue;
        final current = observed[path]?.stamp;
        if (current == null) continue;
        if (!isKnown(path, current) || !await disk.remove(path, current)) {
          return _catalog.outcome(
            slot,
            plan,
            ExportAttemptStatus.blockedModified,
            intent: intent,
            detail: _editDetected,
            modified: [path],
          );
        }
      }
      return _catalog.outcome(
        slot,
        plan,
        ExportAttemptStatus.written,
        intent: intent,
        files: plan.files,
      );
    } on ExportChanged catch (error) {
      return _catalog.outcome(
        slot,
        plan,
        ExportAttemptStatus.blockedModified,
        intent: intent,
        detail: _editDetected,
        modified: [error.relativePath],
      );
    } on AssetWeaveError catch (error) {
      if (error.isBusy) rethrow;
      if (error.code == AssetWeaveErrorCode.conflict && error.current is Map) {
        return _catalog.outcome(
          slot,
          plan,
          ExportAttemptStatus.failed,
          intent: intent,
          detail: _claimed,
          conflict: (error.current! as Map)['slotId'] as String?,
        );
      }
      return _catalog.outcome(
        slot,
        plan,
        ExportAttemptStatus.failed,
        intent: intent,
        detail: _cannotWrite,
      );
    } on FileSystemException {
      return _catalog.outcome(
        slot,
        plan,
        ExportAttemptStatus.failed,
        intent: intent,
        detail: _cannotWrite,
      );
    } finally {
      await disk?.close();
    }
  }

  String? _firstConflict(ExportSlot slot, ExportPlan plan) {
    for (final claim in _catalog.planClaims(slot.link!, plan)) {
      if (_catalog.claims.conflict(slot.id, claim) case final other?) {
        return other;
      }
    }
    return null;
  }

  Future<ExportPlan> _resolve(
    ExportSlot slot,
    ExportPlan plan,
    ExportDisk disk,
  ) async {
    final target = plan.target;
    if (target == null) return plan;
    final resolved = validateExportRelative(
      await disk.resolve(target, directory: plan.sequence),
    );
    final targetClaim = plan.targetClaim;
    return ExportPlan(
      target: resolved,
      requestedTarget: target == resolved ? null : target,
      extension: plan.extension,
      sequence: plan.sequence,
      defaultNames: plan.defaultNames,
      targetClaim: targetClaim == null
          ? null
          : validateExportRelative(
              await disk.resolve(targetClaim, directory: false),
            ),
      files: [
        for (final (index, file) in plan.files.indexed)
          ExportFile(
            plan.sequence
                ? '$resolved/${index.toString().padLeft(4, '0')}.png'
                : resolved,
            file.sha256,
            file.byteCount,
          ),
      ],
    );
  }

  ExportPlan _logicalPlan(
    ExportSlot slot,
    ExportTargetShape shape,
    List<ContentMember> members, {
    String? stem,
  }) {
    final link = slot.link!;
    final target = slot.candidateId == null
        ? null
        : '${link.exportRoot}/${slot.custom ? slot.storedTarget! : targetPath(stem ?? slot.stem, shape.extension, sequence: shape.sequence)}';
    final checked = target == null ? null : validateExportRelative(target);
    final folder = checked != null && shape.sequence && slot.custom
        ? sequencePath(checked)
        : checked;
    return ExportPlan(
      target: folder,
      extension: shape.extension,
      sequence: shape.sequence,
      defaultNames: slot.defaultNames,
      targetClaim: folder == checked ? null : checked,
      files: [
        for (final media in members)
          ExportFile(
            shape.sequence
                ? '$folder/${media.ordinal.toString().padLeft(4, '0')}.png'
                : folder!,
            media.sha256,
            media.byteCount,
          ),
      ],
    );
  }

  Future<void> sweep(bool Function() stopped) async {
    var afterProject = '';
    while (!stopped()) {
      final projects = _catalog.sweepProjects(afterProject, _pageSize);
      if (projects.isEmpty) return;
      for (final project in projects) {
        var afterSlot = '';
        while (!stopped()) {
          final slots = _catalog.sweepPage(project, afterSlot, _pageSize);
          if (slots.isEmpty) break;
          for (final id in slots) {
            if (stopped()) return;
            await _retry(id, reconciling: true);
          }
          afterSlot = slots.last;
        }
      }
      afterProject = projects.last;
    }
  }
}

ExportResult _withoutAttempt(
  ExportAttemptStatus status,
  int? auditId, {
  String? detail,
}) => ExportResult(
  status: status,
  selectionAuditEventId: auditId,
  detail: detail,
);

bool _attemptMatchesPlan(List<Object?> key, ExportPlan plan) =>
    key.isNotEmpty &&
    key[0] == plan.target &&
    key[1] == plan.extension &&
    key[2] == (plan.sequence ? 1 : 0);
bool _sameFiles(List<ExportFile> first, List<ExportFile> second) {
  if (first.length != second.length) return false;
  for (var index = 0; index < first.length; index++) {
    final left = first[index];
    final right = second[index];
    if (left.path != right.path ||
        left.sha256 != right.sha256 ||
        left.byteCount != right.byteCount) {
      return false;
    }
  }
  return true;
}
