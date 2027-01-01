export 'src/agent_config/agent_config.dart'
    show
        AgentClient,
        AgentConfigRequest,
        AgentConfigResult,
        AgentConfigScope,
        AgentConfigStatus,
        AgentConfigWriter,
        AgentNoteFile,
        AgentRegistrationResult,
        AgentRegistrationStatus;
export 'src/asset_weave.dart' show AssetWeave;
export 'src/candidates.dart'
    show
        CandidateArtwork,
        CandidateRecord,
        CandidateReviewState,
        SlotCandidateCounts;
export 'src/capture/artifact_catalog.dart'
    show ArtifactContent, ArtifactRecord, ArtifactSnapshot, ArtifactSummary;
export 'src/capture/capture_input.dart'
    show
        ArtifactInput,
        CaptureInput,
        ClaimSource,
        ClaimState,
        FileSource,
        ProvenanceClaim;
export 'src/capture/capture_lineage.dart'
    show ArtifactInputRecord, ArtworkInputFact;
export 'src/capture/capture_service.dart'
    show
        CaptureControl,
        CapturePhase,
        CaptureProgress,
        CaptureReceipt,
        CaptureStatus,
        OpenCaptureLease,
        openCaptureLease;
export 'src/capture/provenance_catalog.dart'
    show ProvenanceField, ProvenanceRecord, UnrecordedClaim;
export 'src/capture/windows_capture_reader.dart'
    show
        CaptureReaderPool,
        CaptureSourceReader,
        SourceFacts,
        WindowsCaptureReader,
        captureSourceAttributes;
export 'src/catalog_operations.dart'
    show CatalogOperation, catalogOperations, workspaceInfoOperation;
export 'src/catalog_overview.dart'
    show
        AssetOverview,
        OverviewSelection,
        OverviewSlot,
        ProjectAssetOverview,
        ProjectOverview,
        SlotSelectionPreview;
export 'src/catalog_records.dart'
    show
        AssetRecord,
        CatalogHistoryAuthority,
        CatalogHistoryEntry,
        CreateCatalogInput,
        SlotRecord,
        UpdateCatalogInput;
export 'src/content/content_manifest.dart'
    show ContentMember, captureByteLimit, memberCountLimit, memberLimit;
export 'src/content/content_recovery.dart'
    show ContentRecovery, ContentRecoveryEntry;
export 'src/coordination_lock.dart' show CoordinationLease;
export 'src/desktop_ownership.dart' show DesktopOwnership, FocusDeliveryFailure;
export 'src/decisions/decision_inputs.dart'
    show
        ReviewCandidateInput,
        SelectCandidateInput,
        SelectionDisposition,
        SetAssetStageInput;
export 'src/decisions/decision_records.dart'
    show
        AssetStageDecision,
        CandidateReviewDecision,
        DecisionHistoryOrder,
        DecisionRecord,
        ReviewResult,
        SelectionResult,
        SelectionTarget,
        SlotDecisionState,
        SlotSelectionDecision,
        StageResult;
export 'src/errors.dart'
    show
        AssetWeaveError,
        AssetWeaveErrorCode,
        CaptureFailureReason,
        CaptureSpaceFailure,
        CaptureStopped,
        ValidationIssue;
export 'src/export/export_records.dart';
export 'src/game_size_catalog.dart'
    show GameReferenceSlot, GameSizeSettings, GameSizeSnapshot, SlotFootprint;
export 'src/game_project_paths.dart'
    show GameEngine, GameExportRootPreview, GameFolderPreview;
export 'src/game_project_registry.dart'
    show
        ExportClearPolicy,
        GameProjectAgentTarget,
        GameProjectRecord,
        GameProjectStatus;
export 'src/library.dart'
    show
        ChangeWatcher,
        LibraryPreview,
        LibraryPreviewKind,
        LibraryRef,
        PlatformPaths;
export 'src/library_usage.dart' show countLibraryBytes, readLibrarySpace;
export 'src/library_security.dart'
    show LibraryLocation, LibraryLocationRule, LibraryRuleState;
export 'src/media/glb.dart'
    show
        ModelDisplay,
        ModelRefusal,
        checkModelDisplay,
        isOptionalAnisotropy,
        modelFormat,
        unrealModelExtensions;
export 'src/media/media_types.dart'
    show
        ArtworkFrame,
        ArtworkOriginal,
        ArtworkPreview,
        MediaDescription,
        MediaFormat,
        mediaGifPixels,
        MediaIntegrity,
        MediaLimit,
        MediaPixels,
        MediaPlayback,
        MediaReason,
        MemberMedia;
export 'src/media/media_wire.dart'
    show
        MediaAddress,
        MediaVariant,
        MediaWirePayload,
        originalMediaTool,
        describeMediaTool,
        mediaDescriptionSchema;
export 'src/mutation/mutation.dart' show Channel, Clock;
export 'src/pagination.dart' show JsonRecord, PageInput, QueryPage;
export 'src/projects.dart'
    show
        CreateProjectInput,
        ProjectHistoryAuthority,
        ProjectHistoryEntry,
        ProjectRecord,
        UpdateProjectInput,
        compareProjects,
        isProjectId;
export 'src/windows_library_probe.dart'
    show
        CreateFileFunction,
        openWithReason,
        regularLocalFileExists,
        replaceRegularLocalFile;

/// Product name shared by the desktop and console applications.
const assetWeaveName = 'AssetWeave';
