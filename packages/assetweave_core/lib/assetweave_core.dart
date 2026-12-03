export 'src/asset_weave.dart' show AssetWeave;
export 'src/errors.dart'
    show AssetWeaveError, AssetWeaveErrorCode, ValidationIssue;
export 'src/library.dart' show LibraryRef, PlatformPaths;
export 'src/mutation/mutation.dart' show Channel, Clock;
export 'src/projects.dart'
    show CreateProjectInput, ProjectRecord, UpdateProjectInput;

/// Product name shared by the desktop and console applications.
const assetWeaveName = 'AssetWeave';
