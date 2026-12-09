import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

import '../catalog_records.dart' show validateCatalogName;
import '../catalog_store.dart';
import '../errors.dart';
import '../game_project_paths.dart' show GameEngine;
import '../game_project_registry.dart';
import '../library.dart';
import '../mutation/mutation.dart';
import '../projects.dart';
import '../store/transaction.dart';
import 'export_claims.dart';
import 'export_disk.dart' show ExportCheckpoint;
import 'export_plan.dart';
import 'export_records.dart';

final class ExportSlot {
  const ExportSlot(this.row, this.link);
  final Row row;
  final GameProjectRecord? link;
  String get id => row['id']! as String;
  String get projectId => row['project_id']! as String;
  String? get candidateId => row['selected_candidate_id'] as String?;
  String? get artifactId => row['artifact_id'] as String?;
  int get revision => row['slot_revision']! as int;
  int? get selectionAudit => row['selection_audit'] as int?;
  int get targetRevision => row['target_revision'] as int? ?? 0;
  String? get storedTarget => row['target_path'] as String?;
  bool get custom => row['target_mode'] == 'custom';
  bool get sequence => row['kind'] == 'png-sequence';
  String get assetId => row['asset_id']! as String;
  String get assetName => row['asset_name']! as String;
  String get slotName => row['slot_name']! as String;
  (String, String)? get defaultNames =>
      storedTarget == null ? (assetName, slotName) : null;
  String get proposedStem =>
      _defaultStem(assetId, assetName, slotName, 'slot_$id');
  String get stem => storedTarget ?? proposedStem;

  SlotExportTarget target(ExportTargetShape shape) => SlotExportTarget(
    custom ? ExportTargetMode.custom : ExportTargetMode.defaultTarget,
    custom
        ? storedTarget!
        : targetPath(stem, shape.extension, sequence: shape.sequence),
    targetRevision,
  );
}

final class ExportHistory {
  const ExportHistory(
    this.attempt,
    this.baseline,
    this.pending,
    this.preserved,
  );
  final Row? attempt;
  final Row? baseline;
  final List<Row> pending;
  final List<String> preserved;
  Row? get reservedPlan => pending.lastOrNull ?? baseline;
  List<ExportFile> get owned => filesOf(baseline, 'files_json');
  List<String> get retained => pathsOf(baseline, 'retained_json');
}

List<ExportFile> filesOf(Row? row, String column) => [
  if (row?[column] case final String json)
    for (final entry in jsonDecode(json) as List<Object?>)
      ExportFile.fromJson(entry),
];

List<String> pathsOf(Row? row, String column) => row?[column] == null
    ? const []
    : (jsonDecode(row![column]! as String) as List<Object?>).cast<String>();

List<Object?> planFields(Row? row) => row == null
    ? const []
    : jsonDecode(row['plan_key']! as String) as List<Object?>;

String? displayExportPath(GameProjectRecord? link, String? gameRelative) =>
    gameRelative == null
    ? null
    : '${link?.engine == GameEngine.godot ? 'res://' : ''}$gameRelative';

final class ExportCatalog {
  ExportCatalog(this._library, this._game, this._mutation)
    : claims = ExportClaims(_library.database) {
    _db.createFunction(
      functionName: 'export_sequence_path',
      function: (args) => sequencePath(args[0]! as String),
      argumentCount: const AllowedArgumentCount(1),
      deterministic: true,
    );
    _db.createFunction(
      functionName: 'export_path_key',
      function: (args) => switch (args[0]) {
        final String path => exportPathKey(path),
        _ => null,
      },
      argumentCount: const AllowedArgumentCount(1),
      deterministic: true,
    );
  }
  final Library _library;
  final GameProjectRegistry _game;
  final MutationEngine _mutation;
  final ExportClaims claims;
  Database get _db => _library.database;

  ExportSlot slot(String id) {
    if (!isProjectId(id)) {
      throw AssetWeaveError.invalidField(
        'slotId',
        'Expected a canonical UUID v4.',
      );
    }
    final rows = _db.select(
      '''
      SELECT s.id, s.revision AS slot_revision, s.selected_candidate_id, s.name AS slot_name,
        a.id AS asset_id, a.name AS asset_name, a.project_id, c.artifact_id, art.kind,
        t.path AS target_path, t.mode AS target_mode, t.revision AS target_revision,
        (SELECT x.audit_event_id FROM slot_selections x WHERE x.slot_id = s.id ORDER BY x.revision DESC LIMIT 1) AS selection_audit
      FROM slots s JOIN assets a ON a.id = s.asset_id
      LEFT JOIN candidates c ON c.id = s.selected_candidate_id
      LEFT JOIN artifacts art ON art.id = c.artifact_id
      LEFT JOIN slot_export_targets t ON t.slot_id = s.id
      WHERE s.id = ?
    ''',
      [id],
    );
    if (rows.isEmpty) CatalogTable.slot.notFound();
    final row = rows.single;
    return ExportSlot(row, _game.find(row['project_id']! as String));
  }

  ExportHistory history(ExportSlot slot) {
    final link = slot.link;
    if (link == null) return const ExportHistory(null, null, [], []);
    final scope = [slot.id, link.ownershipEpoch];
    final latest = _first(
      _db.select(
        '''SELECT * FROM exports WHERE slot_id = ? AND epoch = ?
      AND status <> 'recovery-cleared' ORDER BY audit_event_id DESC LIMIT 1''',
        scope,
      ),
    );
    final baseline = _first(
      _db.select(
        '''SELECT * FROM exports WHERE slot_id = ? AND epoch = ?
      AND status IN ('written', 'kept', 'removed') ORDER BY audit_event_id DESC LIMIT 1''',
        scope,
      ),
    );
    final pending = _db.select(
      '''SELECT * FROM exports WHERE slot_id = ? AND epoch = ?
      AND status = 'writing' AND audit_event_id > ? ORDER BY audit_event_id''',
      [...scope, baseline?['audit_event_id'] ?? 0],
    );
    final preserved = _first(
      _db.select(
        '''SELECT preserved_json FROM exports WHERE slot_id = ? AND epoch = ?
      AND preserved_json IS NOT NULL ORDER BY audit_event_id DESC LIMIT 1''',
        scope,
      ),
    );
    return ExportHistory(
      latest,
      baseline,
      pending,
      pathsOf(preserved, 'preserved_json'),
    );
  }

  Map<String, ExportCheckpoint> checkpoints(String intent) => {
    for (final row in _db.select(
      'SELECT * FROM export_member_journal WHERE intent_id = ?',
      [intent],
    ))
      row['path']! as String: (
        staged: row['staged_identity']! as String,
        observed: row['observed_identity']! as String,
        sha256: row['observed_sha256']! as String,
        directory: row['backup_directory_identity']! as String,
      ),
  };

  void checkpoint(String intent, String path, ExportCheckpoint item) =>
      protectStorage(
        () => inTransaction(
          _db,
          'BEGIN IMMEDIATE',
          () => _db.execute(
            '''
      INSERT INTO export_member_journal VALUES (?, ?, ?, ?, ?, ?)
    ''',
            [
              intent,
              path,
              item.staged,
              item.observed,
              item.sha256,
              item.directory,
            ],
          ),
        ),
      );

  ExportTargetShape shapeOf(ExportSlot slot, ExportHistory history) {
    final stored = _storedShape(
      slot,
      history.attempt,
      history.reservedPlan?['plan_key'] as String?,
    );
    if (stored != null) return stored;
    final member = _first(
      _db.select(
        'SELECT source_name, media_type FROM content_members WHERE artifact_id = ? AND ordinal = 0',
        [slot.artifactId],
      ),
    );
    return (
      extension: _hintExtension(
        member?['source_name'] as String?,
        member?['media_type'] as String?,
      ),
      sequence: false,
    );
  }

  SlotExportTarget readTarget(String id) => protectStorage(
    () => inTransaction(_db, 'BEGIN', () {
      final snapshot = slot(id);
      return snapshot.target(shapeOf(snapshot, history(snapshot)));
    }),
  );

  SlotExportTarget editTarget(
    ExportSlot before,
    int expected, {
    required String path,
    required bool custom,
    required ExportTargetShape shape,
    required List<Claim> nextClaims,
  }) => _mutation.mutate<SlotExportTarget, ExportSlot>(
    targetType: 'export-target',
    targetId: before.id,
    checkRevisions: () {
      final current = slot(before.id);
      _checkTarget(current, expected, shape);
      if (current.link?.revision != before.link?.revision ||
          current.selectionAudit != before.selectionAudit ||
          !custom && current.proposedStem != before.proposedStem) {
        throw busyStorageError;
      }
      return current;
    },
    unchanged: (observed) =>
        observed!.storedTarget == path && observed.custom == custom
        ? observed.target(shape)
        : null,
    write: (context, observed) {
      final current = observed!;
      final history = this.history(current);
      claims.replace(current.id, current.link!, {
        ...nextClaims,
        ..._historyClaims(current.link!, history),
      });
      _setTarget(current, path, custom: custom, at: context.at);
      final updated = slot(current.id).target(shape);
      return MutationChange(
        before: current.target(shape).toJson(),
        after: updated.toJson(),
        result: updated,
      );
    },
  );

  void guardTarget(
    ExportSlot snapshot,
    int expected,
    ExportTargetShape shape,
  ) => _checkTarget(snapshot, expected, shape);

  void _setTarget(
    ExportSlot slot,
    String path, {
    required bool custom,
    required String at,
  }) => _db.execute(
    '''
    INSERT INTO slot_export_targets (slot_id, mode, path, revision, updated_at) VALUES (?, ?, ?, 1, ?)
    ON CONFLICT(slot_id) DO UPDATE SET mode = excluded.mode, path = excluded.path,
      revision = slot_export_targets.revision + 1, updated_at = excluded.updated_at
  ''',
    [slot.id, custom ? 'custom' : 'default', path, at],
  );

  Iterable<Claim> _historyClaims(
    GameProjectRecord link,
    ExportHistory history,
  ) sync* {
    for (final file in history.owned) {
      yield claims.inLink(link, file.path);
    }
    for (final pending in history.pending) {
      for (final file in filesOf(pending, 'planned_json')) {
        yield claims.inLink(link, file.path);
      }
      final fields = planFields(pending);
      if (fields[0] case final String path) {
        yield claims.inLink(link, path, tree: fields[2] == 1);
      }
    }
  }

  Iterable<Claim> planClaims(GameProjectRecord link, ExportPlan plan) sync* {
    if (plan.target case final path?) {
      yield claims.inLink(link, path, tree: plan.sequence);
    }
    if (plan.targetClaim case final path?) yield claims.inLink(link, path);
    for (final file in plan.files) {
      if (file.path != plan.target) yield claims.inLink(link, file.path);
    }
  }

  String writing(
    ExportSlot before,
    ExportPlan plan, {
    String? freeze,
    String? instruction,
  }) {
    final id = const Uuid().v4();
    final link = before.link!;
    _mutation.mutate<String, ExportSlot>(
      targetType: 'export',
      targetId: before.id,
      authorityInstruction: instruction,
      checkRevisions: () {
        final current = slot(before.id);
        if (current.link?.id != link.id ||
            current.link?.ownershipEpoch != link.ownershipEpoch ||
            current.link?.exportRoot != link.exportRoot ||
            current.selectionAudit != before.selectionAudit ||
            current.targetRevision != before.targetRevision ||
            freeze != null && current.proposedStem != before.proposedStem) {
          throw busyStorageError;
        }
        return current;
      },
      write: (context, observed) {
        final current = observed!;
        claims.replace(current.id, current.link!, {
          ...claims.heldBy(current.id),
          ...planClaims(current.link!, plan),
        });
        if (freeze != null) {
          _setTarget(current, freeze, custom: false, at: context.at);
        }
        _insert(before, plan, 'writing', context, id);
        return MutationChange(
          after: {
            'id': id,
            'status': 'writing',
            'selectionAuditEventId': before.selectionAudit,
          },
          result: id,
        );
      },
    );
    return id;
  }

  ExportResult outcome(
    ExportSlot slot,
    ExportPlan plan,
    ExportAttemptStatus status, {
    String? intent,
    List<ExportFile> files = const [],
    List<String> retained = const [],
    List<String>? preserved,
    List<String> modified = const [],
    String? detail,
    String? conflict,
  }) => _mutation.mutate<ExportResult, Never>(
    targetType: 'export',
    targetId: slot.id,
    write: (context, _) {
      final result = ExportResult(
        status: status,
        auditEventId: context.eventId,
        recordedAt: context.at,
        selectionAuditEventId: slot.selectionAudit,
        path: displayExportPath(slot.link, plan.target),
        detail: detail,
        conflictingSlotId: conflict,
        modifiedPaths: modified,
        retainedPaths: retained,
        recoveryPaths: preserved ?? const [],
      );
      _insert(
        slot,
        plan,
        status.wireName,
        context,
        const Uuid().v4(),
        intent: intent,
        files: files,
        retained: retained,
        preserved: preserved,
        modified: modified,
        detail: detail,
        conflict: conflict,
      );
      if (status == ExportAttemptStatus.written ||
          status == ExportAttemptStatus.kept ||
          status == ExportAttemptStatus.removed) {
        final current = this.slot(slot.id);
        if (current.targetRevision == slot.targetRevision ||
            current.targetRevision == 1 &&
                slot.targetRevision == 0 &&
                !current.custom) {
          final link = slot.link!;
          claims.replace(slot.id, link, {
            ...planClaims(link, plan),
            if (plan.target == null)
              ..._clearTargetClaims(current, link, plan, files, retained),
          });
        }
      }
      return MutationChange(after: result.toJson(), result: result);
    },
  );

  Iterable<Claim> _clearTargetClaims(
    ExportSlot slot,
    GameProjectRecord link,
    ExportPlan plan,
    List<ExportFile> files,
    List<String> retained,
  ) sync* {
    if (slot.storedTarget != null) {
      final path = '${link.exportRoot}/${slot.target(plan.shape).relativePath}';
      final folder = slot.custom && plan.sequence ? sequencePath(path) : path;
      yield claims.inLink(link, path, tree: plan.sequence && folder == path);
      if (folder != path) yield claims.inLink(link, folder, tree: true);
    }
    for (final file in files) {
      yield claims.inLink(link, file.path);
    }
    for (final path in retained) {
      yield claims.inLink(link, path);
    }
  }

  void resolvedBackups(ExportSlot slot, ExportPlan plan) =>
      _mutation.mutate<bool, Never>(
        targetType: 'export',
        targetId: slot.id,
        write: (context, _) {
          _insert(
            slot,
            plan,
            'recovery-cleared',
            context,
            const Uuid().v4(),
            preserved: const [],
          );
          return const MutationChange(
            after: {'status': 'recovery-cleared'},
            result: true,
          );
        },
      );

  void _insert(
    ExportSlot slot,
    ExportPlan plan,
    String status,
    MutationContext context,
    String id, {
    String? intent,
    List<ExportFile> files = const [],
    List<String> retained = const [],
    List<String>? preserved,
    List<String> modified = const [],
    String? detail,
    String? conflict,
  }) {
    final link = slot.link!;
    _db.execute(
      '''
      INSERT INTO exports (id, slot_id, game_project_id, epoch, game_folder, export_root,
        slot_revision, candidate_id, artifact_id, status, plan_key, intent_id,
        planned_json, files_json, retained_json, preserved_json, detail, selection_audit_event_id, audit_event_id, recorded_at)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
    ''',
      [
        id,
        slot.id,
        link.id,
        link.ownershipEpoch,
        link.gameFolder,
        link.exportRoot,
        slot.revision,
        slot.candidateId,
        slot.artifactId,
        status,
        plan.key,
        intent,
        jsonEncode(plan.files),
        jsonEncode(files),
        jsonEncode(retained),
        preserved == null ? null : jsonEncode(preserved),
        if (detail != null || (modified.isNotEmpty || conflict != null))
          jsonEncode({
            'message': ?detail,
            if (modified.isNotEmpty) 'modifiedPaths': modified,
            'conflictingSlotId': ?conflict,
          })
        else
          null,
        slot.selectionAudit,
        context.eventId,
        context.at,
      ],
    );
  }

  ExportResult? publicAttempt(Row? row, GameProjectRecord? link) {
    if (row == null) return null;
    final details = row['detail'] == null
        ? null
        : jsonDecode(row['detail']! as String) as Map<String, Object?>;
    final status = row['status'] == 'writing'
        ? ExportAttemptStatus.pending
        : ExportAttemptStatus.values.firstWhere(
            (status) => status.wireName == row['status'],
          );
    return ExportResult(
      status: status,
      auditEventId: row['audit_event_id']! as int,
      recordedAt: row['recorded_at']! as String,
      selectionAuditEventId: row['selection_audit_event_id'] as int?,
      path: displayExportPath(link, planFields(row)[0] as String?),
      detail: details?['message'] as String?,
      conflictingSlotId: details?['conflictingSlotId'] as String?,
      modifiedPaths:
          (details?['modifiedPaths'] as List<Object?>?)?.cast<String>() ??
          const [],
      retainedPaths: pathsOf(row, 'retained_json'),
      recoveryPaths: pathsOf(row, 'preserved_json'),
    );
  }

  DefaultExportTargetHint targetHint(
    String asset,
    String slotName,
    ExportTargetFormat format,
  ) {
    validateCatalogId(asset, 'assetId');
    final name = validateCatalogName(slotName, field: 'slotName');
    return protectStorage(() {
      final row = _first(
        _db.select('SELECT name FROM assets WHERE id = ?', [asset]),
      );
      if (row == null) CatalogTable.asset.notFound();
      const marker = 'slot_{id}';
      final stem = _defaultStem(asset, row['name']! as String, name, marker);
      return DefaultExportTargetHint(
        relativePath: targetPath(
          stem,
          format.extension,
          sequence: format == ExportTargetFormat.pngSequence,
        ),
        needsSlotId: stem.endsWith('/$marker'),
      );
    });
  }

  SlotExportStatus status(String id) => protectStorage(
    () => inTransaction(_db, 'BEGIN', () {
      final snapshot = slot(id);
      return _slotStatus(
        _statusRows(snapshot.projectId, snapshot.link, [id]).single,
        snapshot.link,
      );
    }),
  );

  SlotExportStatuses statuses(String projectId, List<String> slotIds) {
    validateCatalogId(projectId, 'projectId');
    _validateScope(slotIds, 'slotIds');
    return protectStorage(
      () => inTransaction(_db, 'BEGIN', () {
        CatalogTable.project.requireId(_db, projectId);
        if (slotIds.isEmpty) {
          return SlotExportStatuses(
            watermark: _library.watermark,
            slots: const {},
          );
        }
        final link = _game.find(projectId);
        final rows = _statusRows(projectId, link, slotIds);
        if (rows.length != slotIds.length) throw _outsideProject('slotIds');
        return SlotExportStatuses(
          watermark: _library.watermark,
          slots: {
            for (final row in rows)
              row['id']! as String: _slotStatus(row, link),
          },
        );
      }),
    );
  }

  ResultSet _statusRows(
    String projectId,
    GameProjectRecord? link,
    List<String> ids,
  ) => _db.select('''
    $_classification
    SELECT x.id, x.asset_id, x.state, a.name AS asset_name, s.name AS slot_name,
      x.selected AS selected_candidate_id, c.artifact_id, art.kind,
      t.path AS target_path, t.mode AS target_mode, t.revision AS target_revision,
      m.source_name, m.media_type, e.artifact_id AS attempt_artifact_id,
      e.status, e.audit_event_id, e.selection_audit_event_id, e.recorded_at,
      e.plan_key, e.detail, e.retained_json, e.preserved_json,
      CASE WHEN x.selected IS NULL THEN coalesce(
        (SELECT plan_key FROM exports
          WHERE slot_id = x.id AND epoch = (SELECT epoch FROM settings)
            AND status = 'writing' AND audit_event_id > coalesce(x.baseline_id, 0)
          ORDER BY audit_event_id DESC LIMIT 1), b.plan_key)
      END AS reserved_plan_key,
      b.retained_json AS retained_now, x.preserved_now
    FROM classified x JOIN slots s ON s.id = x.id JOIN assets a ON a.id = x.asset_id
    LEFT JOIN slot_export_targets t ON t.slot_id = x.id
    LEFT JOIN candidates c ON c.id = x.selected
    LEFT JOIN artifacts art ON art.id = c.artifact_id
    LEFT JOIN content_members m ON m.artifact_id = art.id AND m.ordinal = 0
    LEFT JOIN exports e ON e.audit_event_id = x.latest_id
    LEFT JOIN exports b ON b.audit_event_id = x.baseline_id
  ''', _bind(projectId, link, ids: ids));

  SlotExportStatus _slotStatus(Row row, GameProjectRecord? link) {
    final current = ExportSlot(row, link);
    final attemptRow = row['audit_event_id'] == null ? null : row;
    final shape =
        _storedShape(
          current,
          attemptRow,
          row['reserved_plan_key'] as String?,
        ) ??
        (
          extension: _hintExtension(
            row['source_name'] as String?,
            row['media_type'] as String?,
          ),
          sequence: false,
        );
    final target = current.target(shape);
    final relative = current.custom && shape.sequence
        ? sequencePath(target.relativePath)
        : target.relativePath;
    return SlotExportStatus(
      state: ExportState.values.firstWhere(
        (state) => state.wireName == row['state'],
      ),
      target: target,
      path: displayExportPath(
        link,
        link == null ? null : '${link.exportRoot}/$relative',
      ),
      latestAttempt: publicAttempt(attemptRow, link),
      retainedPaths: pathsOf(row, 'retained_now'),
      recoveryPaths: pathsOf(row, 'preserved_now'),
    );
  }

  ProjectExportSummary summary(String projectId, List<String> assetIds) {
    validateCatalogId(projectId, 'projectId');
    _validateScope(assetIds, 'assetIds');
    return protectStorage(
      () => inTransaction(_db, 'BEGIN', () {
        CatalogTable.project.requireId(_db, projectId);
        final requested = jsonEncode(assetIds);
        if (assetIds.isNotEmpty &&
            _db
                    .select(
                      '''
        SELECT count(*) AS found FROM assets WHERE project_id = ? AND id IN (SELECT value FROM json_each(?))
      ''',
                      [projectId, requested],
                    )
                    .single['found'] !=
                assetIds.length) {
          throw _outsideProject('assetIds');
        }
        final link = _game.find(projectId);
        final rows = _db.select(
          '''
        $_classification
        SELECT NULL AS asset_id, 0 AS slot_count, 0 AS selected_count, 0 AS exported_count,
          count(CASE WHEN state IN ('failed', 'blocked-modified') THEN 1 END) AS attention
        FROM classified
        UNION ALL
        SELECT a.id, count(c.id), count(c.selected),
          count(CASE WHEN c.selected IS NOT NULL AND c.state = 'in-sync' THEN 1 END),
          count(CASE WHEN c.state IN ('failed', 'blocked-modified') THEN 1 END)
        FROM assets a LEFT JOIN classified c ON c.asset_id = a.id
        WHERE a.project_id = ? AND a.id IN (SELECT value FROM json_each(?))
        GROUP BY a.id
      ''',
          [..._bind(projectId, link), projectId, requested],
        );
        return ProjectExportSummary(
          watermark: _library.watermark,
          attentionCount: rows.first['attention']! as int,
          assets: {
            for (final row in rows.skip(1))
              row['asset_id']! as String: AssetExportSummary(
                slotCount: row['slot_count']! as int,
                selectedCount: row['selected_count']! as int,
                exportedCount: row['exported_count']! as int,
                attentionCount: row['attention']! as int,
              ),
          },
        );
      }),
    );
  }

  List<String> sweepProjects(String after, int limit) => protectStorage(
    () => _db
        .select(
          'SELECT project_id FROM game_projects WHERE project_id > ? ORDER BY project_id LIMIT ?',
          [after, limit],
        )
        .map((row) => row['project_id']! as String)
        .toList(growable: false),
  );

  List<String> sweepPage(String projectId, String after, int limit) =>
      protectStorage(
        () => inTransaction(_db, 'BEGIN', () {
          final link = _game.find(projectId);
          if (link == null) return const [];
          return _db
              .select(
                '''
        $_classification SELECT id FROM classified
        WHERE state = 'pending' OR json_array_length(preserved_now) > 0
        ORDER BY id LIMIT ?
      ''',
                [..._bind(projectId, link, after: after), limit],
              )
              .map((row) => row['id']! as String)
              .toList(growable: false);
        }),
      );

  List<Object?> _bind(
    String projectId,
    GameProjectRecord? link, {
    List<String>? ids,
    String after = '',
  }) => [
    link?.ownershipEpoch,
    link?.exportRoot,
    link != null && _game.paths.connected(link.gameFolder) ? 1 : 0,
    link?.onClear,
    projectId,
    ids == null ? null : jsonEncode(ids),
    after,
  ];
}

Row? _first(ResultSet rows) => rows.isEmpty ? null : rows.first;

void _checkTarget(ExportSlot current, int expected, ExportTargetShape shape) {
  if (expected < 0) {
    throw AssetWeaveError.invalidField(
      'expectedRevision',
      'Use a nonnegative target revision.',
    );
  }
  if (current.targetRevision != expected) {
    throw AssetWeaveError(
      AssetWeaveErrorCode.conflict,
      'The target changed. Reload it before editing.',
      expectedRevision: expected,
      current: current.target(shape).toJson(),
    );
  }
}

String _defaultStem(
  String assetId,
  String assetName,
  String slotName,
  String fallback,
) =>
    '${exportSlug(assetName, 'asset_$assetId')}/${exportSlug(slotName, fallback)}';

ExportTargetShape? _storedShape(
  ExportSlot slot,
  Row? attempt,
  String? reservedPlanKey,
) {
  if (slot.sequence) return (extension: 'png', sequence: true);
  if (slot.candidateId == null) {
    if (reservedPlanKey == null) return (extension: 'png', sequence: false);
    final fields = jsonDecode(reservedPlanKey) as List<Object?>;
    return (extension: fields[1]! as String, sequence: fields[2] == 1);
  }
  return attempt != null && attempt['artifact_id'] == slot.artifactId
      ? (extension: planFields(attempt)[1]! as String, sequence: false)
      : null;
}

String _hintExtension(String? label, String? type) {
  final name = label?.toLowerCase();
  return switch (type) {
    'image/png' => 'png',
    'image/gif' => 'gif',
    _ when name?.endsWith('.png') ?? false => 'png',
    _ when name?.endsWith('.gif') ?? false => 'gif',
    _ => 'bin',
  };
}

void _validateScope(List<String> ids, String field) {
  if (ids.length > 50 || ids.toSet().length != ids.length) {
    throw AssetWeaveError.invalidField(field, 'Use up to 50 distinct IDs.');
  }
  for (final id in ids) {
    validateCatalogId(id, field);
  }
}

AssetWeaveError _outsideProject(String field) => AssetWeaveError.invalidField(
  field,
  'All requested IDs must belong to this project.',
);

const _classification = '''
WITH settings(epoch, root, connected, clear_policy, project_id, scope, after_id)
  AS (VALUES (?, ?, ?, ?, ?, ?, ?)),
current_slots AS MATERIALIZED (
  SELECT s.id, a.id AS asset_id, a.name AS asset_name, s.name AS slot_name,
    s.selected_candidate_id AS selected, t.path AS target, t.mode AS mode,
    (SELECT ss.audit_event_id FROM slot_selections ss WHERE ss.slot_id = s.id ORDER BY ss.revision DESC LIMIT 1) AS selection_audit,
    (SELECT e.audit_event_id FROM exports e WHERE e.slot_id = s.id AND e.epoch = settings.epoch
      AND e.status <> 'recovery-cleared' ORDER BY e.audit_event_id DESC LIMIT 1) AS latest_id,
    (SELECT e.audit_event_id FROM exports e WHERE e.slot_id = s.id AND e.epoch = settings.epoch
      AND e.status IN ('written','kept','removed') ORDER BY e.audit_event_id DESC LIMIT 1) AS baseline_id,
    (SELECT e.preserved_json FROM exports e WHERE e.slot_id = s.id AND e.epoch = settings.epoch
      AND e.preserved_json IS NOT NULL ORDER BY e.audit_event_id DESC LIMIT 1) AS preserved_now
  FROM slots s JOIN assets a ON s.asset_id = a.id
  LEFT JOIN slot_export_targets t ON t.slot_id = s.id, settings
  WHERE a.project_id = settings.project_id AND s.id > settings.after_id
    AND (settings.scope IS NULL OR s.id IN (SELECT value FROM json_each(settings.scope)))
), comparable AS (
  SELECT cs.id, cs.asset_id, cs.selected, cs.preserved_now, cs.latest_id, cs.baseline_id, current.status,
    settings.connected, settings.epoch,
    current.selection_audit_event_id IS cs.selection_audit AND (
      cs.selected IS NULL OR (
        export_path_key(settings.root || '/' ||
          CASE WHEN cs.target IS NULL THEN substr(
            coalesce(current.plan_key ->> 5, current.plan_key ->> 0), length(current.export_root) + 2)
            WHEN cs.mode = 'custom' AND current.plan_key ->> 2 = 1 THEN export_sequence_path(cs.target)
            WHEN cs.mode = 'custom' OR current.plan_key ->> 2 = 1 THEN cs.target
            ELSE cs.target || '.' || (current.plan_key ->> 1) END) IN (
          export_path_key(current.plan_key ->> 0), export_path_key(current.plan_key ->> 5)
        )
        AND (cs.target IS NOT NULL OR (current.plan_key ->> 3 = cs.asset_name AND current.plan_key ->> 4 = cs.slot_name))
      )
    ) AS current_attempt,
    (json_array_length(base.files_json) > 0 AND NOT (
      cs.selected IS NULL AND current.selection_audit_event_id IS cs.selection_audit
      AND (current.status = 'removed' OR (current.status = 'kept' AND settings.clear_policy = 'keep'))
    )) OR EXISTS(
      SELECT 1 FROM exports e WHERE e.slot_id = cs.id AND e.epoch = settings.epoch
      AND e.status = 'writing' AND e.audit_event_id > coalesce(cs.baseline_id, 0)
    ) AS has_files
  FROM current_slots cs CROSS JOIN settings
  LEFT JOIN exports current ON current.audit_event_id = cs.latest_id
  LEFT JOIN exports base ON base.audit_event_id = cs.baseline_id
), classified AS (
  SELECT id, asset_id, selected, latest_id, baseline_id, preserved_now, CASE
    WHEN json_array_length(preserved_now) > 0 THEN 'failed'
    WHEN epoch IS NULL THEN 'not-connected'
    WHEN connected = 0 AND (selected IS NOT NULL OR has_files) THEN 'failed'
    WHEN connected = 0 THEN 'not-connected'
    WHEN current_attempt AND status IN ('failed', 'blocked-modified') THEN status
    WHEN current_attempt AND selected IS NOT NULL AND status IN ('written', 'up-to-date') THEN 'in-sync'
    WHEN current_attempt AND selected IS NULL AND status IN ('kept', 'removed') THEN 'stale-cleared'
    WHEN selected IS NOT NULL OR has_files THEN 'pending'
    ELSE 'not-connected'
  END AS state FROM comparable
)
''';
