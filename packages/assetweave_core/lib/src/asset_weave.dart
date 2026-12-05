import 'asset_slot_catalog.dart';
import 'catalog_records.dart';
import 'library.dart';
import 'library_security.dart';
import 'mutation/mutation.dart';
import 'pagination.dart';
import 'projects.dart';
import 'store/transaction.dart';

/// One open connection shared by core operations within the calling isolate.
final class AssetWeave {
  AssetWeave._(this._library, this._projects, this._assetsAndSlots);

  static Future<AssetWeave> open(
    LibraryRef ref, {
    required Channel channel,
    Clock clock = DateTime.now,
  }) async {
    final library = await Library.open(ref.path);
    final mutation = MutationEngine(
      library.database,
      channel: channel,
      clock: clock,
    );
    return AssetWeave._(
      library,
      ProjectCatalog(library, mutation),
      AssetSlotCatalog(library, mutation),
    );
  }

  final Library _library;
  final ProjectCatalog _projects;
  final AssetSlotCatalog _assetsAndSlots;

  LibraryLocation get location => _library.location;

  int get watermark => protectStorage(() => _library.watermark);

  ChangeWatcher watchCatalog() => _library.watch();

  /// Finds arrivals for the desktop host without exposing audit IDs in
  /// project records or MCP payloads. Each read accepts one page of IDs.
  Set<String> projectsCreatedAfter(int watermark, List<String> ids) =>
      _projects.createdAfter(watermark, ids);

  ProjectRecord createProject(CreateProjectInput input) =>
      _projects.create(input);

  ProjectRecord getProject(String id) => _projects.get(id);

  ProjectRecord updateProject(String id, UpdateProjectInput input) =>
      _projects.update(id, input);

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

  QueryPage<CatalogHistoryEntry<SlotRecord>> slotHistory(
    String slotId, [
    PageInput input = PageInput.defaults,
  ]) => _assetsAndSlots.slotHistory(slotId, input);

  void close() => _library.close();
}
