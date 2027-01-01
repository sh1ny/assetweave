import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_core/src/capture/capture_service.dart';
import 'package:assetweave_core/src/content/content_store.dart';
import 'package:assetweave_core/src/content/member_transfer.dart';
import 'package:assetweave_core/src/library.dart' show Library;
import 'package:assetweave_core/src/media/media_runtime.dart' show MediaRuntime;
import 'package:assetweave_core/src/mutation/mutation.dart' show MutationEngine;
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

final captureHangGuard = Timeout(const Duration(minutes: 5));
final captureTime = DateTime.utc(2026, 12, 6);
String operationId(int n) => '60000000-0000-4000-8000-${'$n'.padLeft(12, '0')}';

TypeMatcher<AssetWeaveError> captureError(AssetWeaveErrorCode code) =>
    isA<AssetWeaveError>().having((error) => error.code, 'code', code);

Matcher sourceFailure(String reason, int ordinal) => throwsA(
  captureError(AssetWeaveErrorCode.incompleteCapture).having(
    (error) => error.toJson(),
    'member failure',
    allOf(
      containsPair('reason', reason),
      containsPair('memberOrdinal', ordinal),
    ),
  ),
);

final class CaptureFixture {
  CaptureFixture._(this.root, this.ref, this.core, this.asset, this.slot);

  static Future<CaptureFixture> open({MediaRuntime? mediaRuntime}) async {
    final root = Directory.systemTemp.createTempSync('assetweave capture ');
    addTearDown(() => root.deleteSync(recursive: true));
    final ref = LibraryRef(p.join(root.path, 'library'));
    final core = await AssetWeave.open(
      ref,
      channel: Channel.app,
      clock: () => captureTime,
      mediaRuntime: mediaRuntime,
    );
    final project = core.createProject(CreateProjectInput(name: 'Game'));
    final asset = core.createAsset(
      project.id,
      CreateCatalogInput(name: 'Gear'),
    );
    final slot = core.createSlot(asset.id, CreateCatalogInput(name: 'Icon'));
    final fixture = CaptureFixture._(root, ref, core, asset, slot);
    addTearDown(() => fixture.core.close());
    return fixture;
  }

  final Directory root;
  final LibraryRef ref;
  AssetWeave core;
  final AssetRecord asset;
  final SlotRecord slot;

  late final File source = file('private source.png');
  File file(String name, [String text = 'artwork']) =>
      File(p.join(root.path, name))..writeAsStringSync(text);
  File published(String id, [String leaf = '0000.bin']) =>
      File(p.join(ref.path, 'artwork', id, leaf));
  bool get hasStaging => Directory(p.join(ref.path, 'staging')).existsSync();
  bool get hasArtwork => Directory(p.join(ref.path, 'artwork')).existsSync();

  Future<void> reopen() async {
    final next = await AssetWeave.open(
      ref,
      channel: Channel.agent,
      clock: () => captureTime,
    );
    core.close();
    core = next;
  }

  CaptureInput input({
    int operation = 1,
    AssetRecord? owner,
    String? assetId,
    String? projectId,
    String? slotId,
    String kind = 'opaque',
    String name = 'Captured art',
    String notes = '',
    List<FileSource>? sources,
    List<ProvenanceClaim> claims = const [],
    List<ArtifactInput> inputs = const [],
  }) => CaptureInput(
    operationId: operationId(operation),
    projectId: projectId ?? (owner ?? asset).projectId,
    assetId: assetId ?? (owner ?? asset).id,
    slotId: slotId,
    kind: kind,
    name: name,
    notes: notes,
    sources: sources ?? [FileSource(source.path)],
    claims: claims,
    inputs: inputs,
  );

  CaptureService service(
    Library library, {
    ContentStore? store,
    int? Function(String)? freeBytes,
    Stream<List<int>> Function(String)? openSource,
    ReadDeadline waitForRead = waitForCaptureRead,
    Future<void> Function()? yieldProbe,
    Future<void> Function(ContentManifest)? afterPublish,
  }) => CaptureService(
    library,
    MutationEngine(
      library.database,
      channel: Channel.agent,
      clock: () => captureTime,
    ),
    store: store,
    freeBytes: freeBytes,
    openSource: openSource,
    waitForRead: waitForRead,
    yieldProbe: yieldProbe,
    afterPublish: afterPublish,
  );

  Future<Library> connect() async {
    final library = await Library.open(ref.path);
    addTearDown(library.close);
    return library;
  }
}
