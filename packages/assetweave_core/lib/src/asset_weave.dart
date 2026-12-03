import 'library.dart';
import 'mutation/mutation.dart';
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

  int get watermark => protectStorage(() => _library.watermark);

  ProjectRecord createProject(CreateProjectInput input) =>
      _projects.create(input);

  ProjectRecord getProject(String id) => _projects.get(id);

  ProjectRecord updateProject(String id, UpdateProjectInput input) =>
      _projects.update(id, input);

  void close() => _library.close();
}
