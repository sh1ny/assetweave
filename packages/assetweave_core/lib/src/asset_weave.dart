import 'library.dart';
import 'library_security.dart';
import 'mutation/mutation.dart';
import 'pagination.dart';
import 'projects.dart';
import 'store/transaction.dart';

/// One open connection shared by core operations within the calling isolate.
final class AssetWeave {
  AssetWeave._(this._library, this._projects);

  static Future<AssetWeave> open(
    LibraryRef ref, {
    required Channel channel,
    Clock clock = DateTime.now,
  }) async {
    final library = await Library.open(ref.path);
    return AssetWeave._(
      library,
      ProjectCatalog(
        library,
        MutationEngine(library.database, channel: channel, clock: clock),
      ),
    );
  }

  final Library _library;
  final ProjectCatalog _projects;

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

  void close() => _library.close();
}
