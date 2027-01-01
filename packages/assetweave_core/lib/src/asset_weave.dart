import 'dart:typed_data';

import 'package:uuid/uuid.dart';

import 'agent_config/agent_config.dart';
import 'asset_slot_catalog.dart';
import 'candidates.dart';
import 'capture/artifact_catalog.dart';
import 'capture/capture_input.dart';
import 'capture/capture_lineage.dart';
import 'capture/capture_service.dart';
import 'capture/provenance_catalog.dart';
import 'capture/windows_capture_reader.dart';
import 'catalog_overview.dart';
import 'catalog_records.dart';
import 'content/content_manifest.dart' show ContentMember;
import 'content/content_recovery.dart';
import 'decisions/decision_catalog.dart';
import 'decisions/decision_inputs.dart';
import 'decisions/decision_records.dart';
import 'errors.dart';
import 'export/export_claims.dart';
import 'export/export_records.dart';
import 'export/export_service.dart';
import 'export/windows_export_fs.dart';
import 'game_project_paths.dart';
import 'game_project_registry.dart';
import 'game_size_catalog.dart';
import 'library.dart';
import 'library_security.dart';
import 'media/glb.dart' show ModelDisplay, ModelRefusal;
import 'media/media_reader.dart';
import 'media/media_runtime.dart';
import 'media/media_types.dart';
import 'mutation/mutation.dart';
import 'pagination.dart';
import 'projects.dart';
import 'store/startup_wait.dart';
import 'store/transaction.dart';

/// One open connection shared by core operations within the calling isolate.
final class AssetWeave {
  AssetWeave._(
    this._library,
    this._projects,
    this._assetsAndSlots,
    this._candidates,
    this._decisions,
    this._capture,
    this._media,
    this._channel,
    this._gameProjects,
    this._gameSize,
    this._exports,
  );

  static Future<AssetWeave> open(
    LibraryRef ref, {
    required Channel channel,
    Clock clock = DateTime.now,
    CaptureReaderPool? captureReaders,
    int? Function(String)? freeBytes,
    OpenCaptureLease openLease = openCaptureLease,
    MediaRuntime? mediaRuntime,
    WindowsExportFs exportFileSystem = const WindowsExportFs(),
    StartupWait? exportWait,
  }) async {
    final library = await Library.open(
      ref.path,
      ownedPath: ref.canonical ? ref.path : null,
      existingOnly: ref.existingOnly,
      requireDirectory: ref.requireDirectory,
    );
    final mutation = MutationEngine(
      library.database,
      channel: channel,
      clock: clock,
    );
    final projects = ProjectCatalog(library, mutation);
    final catalog = AssetSlotCatalog(library, mutation);
    final candidates = CandidateCatalog(library, mutation);
    final capture = CaptureService(
      library,
      mutation,
      readerPool: captureReaders,
      freeBytes: freeBytes,
      openLease: openLease,
    );
    final game = GameProjectRegistry(
      library,
      projects,
      mutation,
      retireClaims: (linkId, epoch) =>
          retireExportClaims(library.database, linkId, epoch),
    );
    return AssetWeave._(
      library,
      projects,
      catalog,
      candidates,
      DecisionCatalog(library, mutation, catalog, candidates),
      capture,
      MediaReader(
        library.location.path,
        capture.artifacts,
        mediaRuntime ?? MediaRuntime.shared,
      ),
      channel,
      game,
      GameSizeCatalog(library, mutation),
      ExportService(
        library,
        game,
        mutation,
        capture.artifacts,
        exportFileSystem,
        exportWait ?? StartupWait.real(),
      ),
    );
  }

  final Library _library;
  final Channel _channel;
  final ProjectCatalog _projects;
  final AssetSlotCatalog _assetsAndSlots;
  final CandidateCatalog _candidates;
  final DecisionCatalog _decisions;
  late final _overview = CatalogOverview(_library, _candidates);
  final CaptureService _capture;
  final MediaReader _media;
  final GameProjectRegistry _gameProjects;
  final GameSizeCatalog _gameSize;
  final ExportService _exports;

  LibraryLocation get location => _library.location;

  /// Receipts are append-only. A changed tail means another capture committed,
  /// including one outside the current project or the visible catalog page.
  String? get lastCaptureId => protectStorage(
    () =>
        _library.database
                .select(
                  'SELECT artifact_id FROM capture_receipts ORDER BY rowid DESC LIMIT 1',
                )
                .firstOrNull?['artifact_id']
            as String?,
  );

  int get watermark => protectStorage(() => _library.watermark);

  ChangeWatcher watchCatalog() => _library.watch();

  /// Finds arrivals for the desktop host without exposing audit IDs in
  /// project records or MCP payloads. Each read accepts one page of IDs.
  Set<String> projectsCreatedAfter(int watermark, List<String> ids) =>
      _projects.createdAfter(watermark, ids);

  ProjectRecord createProject(CreateProjectInput input) =>
      _projects.create(input);

  /// Setup stores this ID before attempting an audited project creation.
  static String reserveSetupProjectId() => const Uuid().v4();

  ProjectRecord createSetupProject(String id, CreateProjectInput input) =>
      _projects.createForSetup(id, input);

  ProjectRecord getProject(String id) => _projects.get(id);

  ProjectRecord updateProject(String id, UpdateProjectInput input) =>
      _projects.update(id, input);

  GameFolderPreview inspectGameFolder(String gameFolder) =>
      _gameProjects.paths.inspect(gameFolder);

  GameExportRootPreview inspectGameExportRoot(
    String gameFolder, [
    String exportRoot = defaultGameExportRoot,
  ]) => _gameProjects.paths.inspectExportRoot(gameFolder, exportRoot);

  /// Validates a saved folder before it is opened or passed to the shell.
  String checkSavedGameFolder(String gameFolder) =>
      _gameProjects.paths.checkSavedGameFolder(gameFolder);

  GameProjectStatus? getGameProject(String projectId) =>
      _gameProjects.status(projectId);

  GameProjectRecord saveGameProject(
    String projectId, {
    required String gameFolder,
    String? exportRoot,
    int? expectedRevision,
  }) => _gameProjects.save(
    projectId,
    gameFolder: gameFolder,
    exportRoot: exportRoot,
    expectedRevision: expectedRevision,
  );

  GameProjectRecord setGameProjectClearPolicy(
    String projectId, {
    required ExportClearPolicy policy,
    required int expectedRevision,
  }) => _gameProjects.setClearPolicy(
    projectId,
    policy: policy,
    expectedRevision: expectedRevision,
  );

  GameProjectRecord saveGameProjectAgentTargets(
    String projectId, {
    required int expectedRevision,
    required Map<AgentClient, AgentConfigScope> scopes,
    required Map<AgentClient, AgentConfigResult> results,
  }) => _gameProjects.saveAgentTargets(
    projectId,
    expectedRevision: expectedRevision,
    scopes: scopes,
    results: results,
  );

  QueryPage<GameProjectAgentTarget> listGameProjectAgentTargets([
    PageInput input = PageInput.defaults,
  ]) => _gameProjects.agentTargets(input);

  /// Metadata for the launch binding, not a default for other operations.
  Map<String, Object?> workspaceInfo({
    required String? projectId,
    required String version,
  }) {
    final snapshot = protectStorage(
      () => inTransaction(_library.database, 'BEGIN', () {
        final project = projectId == null ? null : _projects.get(projectId);
        final link = project == null ? null : _gameProjects.find(project.id);
        return (
          version: _library.database.userVersion,
          watermark: _library.watermark,
          project: project,
          link: link,
        );
      }),
    );
    final link = snapshot.link;
    return {
      'library': {
        'schemaVersion': snapshot.version,
        'watermark': snapshot.watermark,
      },
      'boundProject': snapshot.project?.toJson(),
      'gameProject': link == null
          ? null
          : {
              'engine': link.engine.name,
              'name': link.name,
              'connected': _gameProjects.paths.connected(link.gameFolder),
              'exportRoot':
                  '${link.engine == GameEngine.godot ? 'res://' : ''}${link.exportRoot}/',
            },
      'app': {'version': version},
    };
  }

  QueryPage<ProjectRecord> listProjects([
    PageInput input = PageInput.defaults,
  ]) => _projects.list(input);

  QueryPage<ProjectHistoryEntry> projectHistory(
    String id, [
    PageInput input = PageInput.defaults,
  ]) => _projects.history(id, input);

  AssetRecord createAsset(String projectId, CreateCatalogInput input) =>
      _assetsAndSlots.createAsset(projectId, input);

  AssetRecord getAsset(String assetId) => _assetsAndSlots.getAsset(assetId);

  AssetRecord updateAsset(String assetId, UpdateCatalogInput input) =>
      _assetsAndSlots.updateAsset(assetId, input);

  QueryPage<AssetRecord> listAssets({
    String? projectId,
    PageInput input = PageInput.defaults,
  }) => _assetsAndSlots.listAssets(projectId, input);

  QueryPage<CatalogHistoryEntry<AssetRecord>> assetHistory(
    String assetId, [
    PageInput input = PageInput.defaults,
  ]) => _assetsAndSlots.assetHistory(assetId, input);

  SlotRecord createSlot(String assetId, CreateCatalogInput input) =>
      _assetsAndSlots.createSlot(assetId, input);

  SlotRecord getSlot(String slotId) => _assetsAndSlots.getSlot(slotId);

  SlotRecord updateSlot(String slotId, UpdateCatalogInput input) =>
      _assetsAndSlots.updateSlot(slotId, input);

  QueryPage<SlotRecord> listSlots(
    String assetId, [
    PageInput input = PageInput.defaults,
  ]) => _assetsAndSlots.listSlots(assetId, input);

  GameSizeSnapshot? readGameSize(String projectId, String slotId) =>
      _gameSize.read(projectId, slotId);

  GameSizeSettings saveGameSize(
    String gameLinkId, {
    required int expectedRevision,
    required int tileSize,
    required String? referenceSlotId,
  }) => _gameSize.save(
    gameLinkId,
    expectedRevision: expectedRevision,
    tileSize: tileSize,
    referenceSlotId: referenceSlotId,
  );

  SlotFootprint saveSlotFootprint(
    String slotId, {
    required int expectedRevision,
    required int width,
    required int height,
  }) => _gameSize.saveFootprint(
    slotId,
    expectedRevision: expectedRevision,
    width: width,
    height: height,
  );

  QueryPage<GameReferenceSlot> listGameReferenceSlots(
    String gameLinkId, {
    String search = '',
    PageInput input = PageInput.defaults,
  }) => _gameSize.listReferences(gameLinkId, search, input);

  ProjectOverview projectOverview(
    String projectId,
    List<String> assetIds, {
    int previewLimit = 0,
  }) => _overview.project(projectId, assetIds, previewLimit);

  AssetOverview assetOverview(String assetId, List<String> slotIds) =>
      _overview.asset(assetId, slotIds);

  QueryPage<CatalogHistoryEntry<SlotRecord>> slotHistory(
    String slotId, [
    PageInput input = PageInput.defaults,
  ]) => _assetsAndSlots.slotHistory(slotId, input);

  CandidateRecord placeCandidate(String slotId, String artifactId) =>
      _candidates.place(slotId, artifactId);

  CandidateRecord getCandidate(String candidateId) =>
      _candidates.get(candidateId);

  CandidateRecord setCandidateHidden(
    String candidateId, {
    required int expectedRevision,
    required bool hidden,
  }) => _candidates.setHidden(
    candidateId,
    expectedRevision: expectedRevision,
    hidden: hidden,
  );

  /// Records a review on this core's app or agent channel. The MCP decision
  /// tools own registration and the agent-facing instruction descriptions.
  Future<ReviewResult> reviewCandidate(
    String candidateId,
    ReviewCandidateInput input,
  ) {
    final result = _decisions.review(candidateId, input);
    final selection = result.selectionDecision;
    if (selection == null) return Future.value(result);
    return _exports
        .afterDecision(selection.slotId, selection.auditEventId)
        .then(
          (attempt) => ReviewResult(
            candidate: result.candidate,
            decision: result.decision,
            selection: result.selection,
            selectionDecision: selection,
            export: attempt,
          ),
        );
  }

  Future<SelectionResult> selectCandidate(
    String slotId,
    SelectCandidateInput input,
  ) {
    final result = _decisions.select(slotId, input);
    return _exports
        .afterDecision(slotId, result.decision.auditEventId)
        .then(
          (attempt) => SelectionResult(
            selection: result.selection,
            decision: result.decision,
            export: attempt,
          ),
        );
  }

  SlotExportTarget getSlotExportTarget(String slotId) =>
      _exports.target(slotId);

  SlotExportTarget setSlotExportTarget(
    String slotId, {
    required String? relativePath,
    required int expectedRevision,
  }) => _exports.setTarget(slotId, relativePath, expectedRevision);

  SlotExportStatus getSlotExportStatus(String slotId) =>
      _exports.status(slotId);

  SlotExportStatuses getSlotExportStatuses(
    String projectId,
    List<String> slotIds,
  ) => _exports.statuses(projectId, slotIds);

  ProjectExportSummary getProjectExportSummary(
    String projectId,
    List<String> assetIds,
  ) => _exports.summary(projectId, assetIds);

  DefaultExportTargetHint getDefaultExportTargetHint(
    String assetId, {
    required String slotName,
    required ExportTargetFormat format,
  }) => _exports.targetHint(assetId, slotName, format);

  Future<ExportResult> retryExport(
    String slotId, {
    bool overwriteModified = false,
    String? instruction,
    String? confirmation,
  }) => _exports.retry(
    slotId,
    overwriteModified: overwriteModified,
    instruction: instruction,
    confirmation: confirmation,
  );

  /// The app can read a currently blocked game file without adopting it.
  /// The decision UI and MCP registration are separate changes; agents
  /// cannot request modified-file previews.
  Future<ModifiedExportPreview?> readModifiedExportPreview(String slotId) =>
      _exports.preview(slotId);

  Future<void> reconcilePendingExports({required bool Function() stopped}) =>
      _exports.sweep(stopped);

  StageResult setAssetStage(String assetId, SetAssetStageInput input) =>
      _decisions.setStage(assetId, input);

  SlotDecisionState getSlotDecision(String slotId) =>
      _decisions.getSlot(slotId);

  QueryPage<CandidateReviewDecision> candidateReviewHistory(
    String candidateId, [
    PageInput input = PageInput.defaults,
    DecisionHistoryOrder order = DecisionHistoryOrder.oldestFirst,
  ]) => _decisions.reviewHistory(candidateId, input, order);

  QueryPage<SlotSelectionDecision> slotSelectionHistory(
    String slotId, [
    PageInput input = PageInput.defaults,
    DecisionHistoryOrder order = DecisionHistoryOrder.oldestFirst,
  ]) => _decisions.selectionHistory(slotId, input, order);

  QueryPage<AssetStageDecision> assetStageHistory(
    String assetId, [
    PageInput input = PageInput.defaults,
    DecisionHistoryOrder order = DecisionHistoryOrder.oldestFirst,
  ]) => _decisions.stageHistory(assetId, input, order);

  List<String> recentStages() => _decisions.recentStages();

  QueryPage<CandidateRecord> listCandidates(
    String slotId, {
    bool includeHidden = false,
    PageInput input = PageInput.defaults,
  }) => _candidates.list(slotId, includeHidden, input);

  QueryPage<CandidateArtwork> browseSlotCandidates(
    String slotId, {
    bool includeHidden = false,
    PageInput input = PageInput.defaults,
  }) => _candidates.browse(slotId, includeHidden, input);

  /// Resume a desktop window that stopped inside a page while refreshing.
  String slotCandidateCursorAfter(
    CandidateRecord record, {
    required bool includeHidden,
    required int limit,
  }) => _candidates.browseAfter(record, includeHidden, limit);

  CandidateArtwork readCandidateArtwork(String candidateId) =>
      _candidates.getArtwork(candidateId);

  SlotCandidateCounts slotCandidateCounts(String slotId) =>
      _candidates.counts(slotId);

  Map<String, SlotCandidateCounts> batchSlotCandidateCounts(
    List<String> slotIds,
  ) => _candidates.batchCounts(slotIds);

  QueryPage<CatalogHistoryEntry<CandidateRecord>> candidateHistory(
    String candidateId, [
    PageInput input = PageInput.defaults,
  ]) => _candidates.history(candidateId, input);

  Future<CaptureReceipt> captureFiles(
    CaptureInput input, {
    CaptureControl? control,
  }) => _capture.capture(input, control: control);

  Future<CaptureReceipt> captureOperation(String operationId) =>
      _capture.status(operationId);

  ArtifactRecord getArtifact(String artifactId) =>
      _capture.artifacts.get(artifactId);

  Uint8List readArtifactOriginal(String artifactId, int ordinal) =>
      _capture.artifacts.readOriginal(artifactId, ordinal);

  ArtifactRecord readRecordedArtwork(String artifactId) =>
      _media.recordedArtwork(artifactId);

  GameEngine? artworkEngine(String projectId) =>
      protectStorage(() => _gameProjects.find(projectId)?.engine);

  Future<ModelDisplay> readModelForViewer(String artifactId) =>
      _channel == Channel.app
      ? _media.display(artifactId)
      : Future.value(const ModelDisplay.refused(ModelRefusal.unsupported));

  Future<MediaDescription> describeForViewer(
    String artifactId, {
    bool inspectModels = true,
  }) => _media.describe(artifactId, inspectModels: inspectModels);

  Future<MediaDescription> describeMedia(String artifactId) async {
    final description = await _media.describe(artifactId);
    if (description.members.firstOrNull?.model == null) return description;
    return description.forEngine(artworkEngine(description.artwork.projectId));
  }

  Future<ArtworkPreview> readMediaPreview(String artifactId, int ordinal) =>
      _media.preview(artifactId, ordinal);

  Future<ArtworkOriginal> readMediaOriginal(String artifactId, int ordinal) =>
      _media.original(artifactId, ordinal);

  /// A null payload means the whole artwork verified but the member exceeds
  /// the inline reply limit. Missing or damaged artwork still throws.
  Future<(ContentMember, Uint8List?)> readInlineOriginal(
    String artifactId,
    int ordinal,
  ) => _media.boundedOriginal(artifactId, ordinal, inlineOriginalByteLimit);

  Future<ArtworkFrame> readMediaThumbnail(
    String artifactId, {
    required int maxWidth,
    required int maxHeight,
    bool inspectModels = false,
  }) => _media.thumbnail(artifactId, (
    width: maxWidth,
    height: maxHeight,
  ), inspectModels: inspectModels);

  Future<ArtworkFrame> readMediaFrame(
    String artifactId,
    MemberMedia eligible,
  ) => _media.frame(artifactId, eligible);

  Future<ArtifactRecord> verifyArtworkForSave(String artifactId) =>
      _media.verifyForSave(artifactId);

  Future<void> stageArtworkMemberForSave(
    String artifactId,
    ContentMember member,
    String directory,
  ) {
    if (_channel != Channel.app) {
      throw const AssetWeaveError(
        AssetWeaveErrorCode.invalidRequest,
        'Save original as is available only in the app.',
      );
    }
    return _media.stageForSave(artifactId, member, directory);
  }

  QueryPage<ArtifactSummary> listArtifacts(
    String assetId, {
    bool includeHidden = false,
    PageInput input = PageInput.defaults,
  }) => _capture.artifacts.list(assetId, includeHidden, input);

  Set<String> agentArtifactsCreatedAfter(int watermark, List<String> ids) =>
      _capture.artifacts.agentCreatedAfter(watermark, ids);

  List<String> producerSuggestions(String assetId) =>
      _capture.artifacts.producerSuggestions(assetId);

  ArtifactSnapshot setArtifactHidden(
    String artifactId, {
    required int expectedRevision,
    required bool hidden,
  }) => _capture.artifacts.setHidden(artifactId, expectedRevision, hidden);

  QueryPage<CatalogHistoryEntry<ArtifactSnapshot>> artifactHistory(
    String artifactId, [
    PageInput input = PageInput.defaults,
  ]) => _capture.artifacts.history(artifactId, input);

  QueryPage<ArtifactInputRecord> listArtifactInputs(
    String artifactId, [
    PageInput input = PageInput.defaults,
  ]) => _capture.lineage.list(artifactId, input);

  List<ArtworkInputFact> readArtworkInputs(String artifactId) =>
      _capture.lineage.readFacts(artifactId);

  ProvenanceRecord getProvenanceClaim(String assertionId) =>
      _capture.provenance.get(assertionId);

  ProvenanceField readProvenanceField(String artifactId, String field) =>
      _capture.provenance.readField(artifactId, field);

  QueryPage<ProvenanceRecord> listProvenance(
    String artifactId, {
    PageInput input = PageInput.defaults,
  }) => _capture.provenance.list(artifactId, input);

  QueryPage<ProvenanceRecord> provenanceHistory(
    String assertionId, [
    PageInput input = PageInput.defaults,
  ]) => _capture.provenance.history(assertionId, input);

  ProvenanceRecord correctProvenance(
    String assertionId, {
    required int expectedRevision,
    required ProvenanceClaim claim,
  }) => _capture.provenance.correct(assertionId, expectedRevision, claim);

  /// Report startup findings without repairing the catalog or artwork.
  Future<ContentRecovery> reconcileContent() => _capture.artifacts.reconcile();

  void close() => _library.close();
}
