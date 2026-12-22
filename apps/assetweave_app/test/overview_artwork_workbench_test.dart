import 'dart:io';

import 'package:assetweave_app/src/catalog_session.dart';
import 'package:assetweave_app/src/controls.dart';
import 'package:assetweave_app/src/core_host.dart';
import 'package:assetweave_app/src/decision_commands.dart';
import 'package:assetweave_app/src/media/media_commands.dart';
import 'package:assetweave_app/src/media/media_stage.dart';
import 'package:assetweave_app/src/project_panes.dart';
import 'package:assetweave_app/src/theme.dart';
import 'package:assetweave_app/src/workbench.dart';
import 'package:assetweave_app/src/workspace_commands.dart';
import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'session_test.dart' show ManualTicks;

const _notSelected = 'Showing newest, not selected';

void main() {
  if (!Platform.isWindows) return;
  late _Fixture f;
  setUp(() async => f = await _Fixture.open());

  testWidgets('shows and marks the newest candidate on slot and asset rows', (
    tester,
  ) async {
    f.core.createSlot(f.asset.id, CreateCatalogInput(name: 'World'));
    await tester.runAsync(() => f.capture('plum_v1.png'));
    final newest = (await tester.runAsync(() => f.capture('plum_v2.png')))!;
    await f.mount(tester, project: true);

    final row = _Row(tester, f.asset.id);
    expect(row.picture.artworkId, newest.id);
    expect(row.image, findsOneWidget);
    expect(row.frame, findsOneWidget);
    expect(row.text('2 slots · 0 selected · $_notSelected'), findsOneWidget);
    row.expectWordsStandOut();
    expect(row.smallPictures, [null, null]);
    f.host.workspaceReads.clear();
    f.host.thumbnails.clear();
    await tester.runAsync(f.session.captureWorkbench.refresh);
    expect(
      f.host.workspaceReads.whereType<ReadProjectOverview>(),
      hasLength(1),
    );
    expect(f.host.workspaceReads, hasLength(1));
    expect(f.host.thumbnails, isEmpty);

    await f.openAsset(tester);
    final slot = _Row(tester, f.slot.id);
    expect(slot.picture.artworkId, newest.id);
    expect(slot.image, findsOneWidget);
    expect(slot.frame, findsOneWidget);
    expect(
      slot.text('2 candidates · $_notSelected: plum_v2.png'),
      findsOneWidget,
    );
    slot.expectWordsStandOut();
    f.host.workspaceReads.clear();
    await tester.runAsync(f.session.captureWorkbench.refresh);
    expect(f.host.workspaceReads.single, isA<ReadAssetOverview>());
  });

  testWidgets(
    'updates the row picture after a selection, a clear and a rejection',
    (tester) async {
      final older = (await tester.runAsync(() => f.capture('plum_v1.png')))!;
      final newer = (await tester.runAsync(() => f.capture('plum_v2.png')))!;
      await f.mount(tester);
      final row = _Row(tester, f.slot.id);
      expect(row.picture.artworkId, newer.id);

      await tester.runAsync(() => f.select(older));
      await f.refresh(tester);
      expect(row.picture.artworkId, older.id);
      expect(row.image, findsOneWidget);
      expect(row.frame, findsNothing);
      expect(row.text('2 candidates · Selected: plum_v1.png'), findsOneWidget);

      await tester.runAsync(() => f.select(null));
      await f.refresh(tester);
      expect(row.picture.artworkId, newer.id);
      expect(row.frame, findsOneWidget);

      await tester.runAsync(() => f.reject(newer));
      await f.refresh(tester);
      expect(row.picture.artworkId, older.id);
      expect(row.frame, findsOneWidget);
      expect(
        row.text('2 candidates · $_notSelected: plum_v1.png'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'shows an empty box without eligible candidates and keeps a hidden selection',
    (tester) async {
      final other = f.core.createSlot(
        f.asset.id,
        CreateCatalogInput(name: 'World'),
      );
      await tester.runAsync(() async {
        await f.reject(await f.capture('rejected.png'));
        f.hide(await f.capture('hidden.png'));
      });
      await f.mount(tester, project: true);
      final asset = _Row(tester, f.asset.id);
      expect(asset.picture.artworkId, isNull);
      expect(asset.frame, findsNothing);
      expect(asset.text('2 slots · 0 selected'), findsOneWidget);

      final chosen = await tester.runAsync(() async {
        final chosen = await f.capture('chosen.png', slot: other);
        await f.select(chosen, slot: other);
        f.hide(chosen);
        return chosen;
      });
      await f.openAsset(tester);
      final row = _Row(tester, f.slot.id);
      expect(row.picture.artworkId, isNull);
      expect(row.frame, findsNothing);
      expect(row.text('1 candidate · 1 hidden · No selection'), findsOneWidget);
      final kept = _Row(tester, other.id);
      expect(kept.picture.artworkId, chosen!.id);
      expect(kept.image, findsOneWidget);
      expect(kept.frame, findsNothing);
      expect(
        kept.text('0 candidates · 1 hidden · Selected: chosen.png'),
        findsOneWidget,
      );
      expect(find.textContaining(_notSelected), findsNothing);
    },
  );
}

/// One overview row, read again on each use.
final class _Row {
  _Row(this.tester, String id) : row = find.byKey(ValueKey('overview-row-$id'));
  final WidgetTester tester;
  final Finder row;

  Finder _in(Finder finder) => find.descendant(of: row, matching: finder);
  Iterable<OverviewThumbnail> get _pictures =>
      tester.widgetList<OverviewThumbnail>(_in(find.byType(OverviewThumbnail)));
  OverviewThumbnail get picture => _pictures.first;
  List<String?> get smallPictures => [
    for (final picture in _pictures.skip(1)) picture.artworkId,
  ];
  Finder get image => _in(find.byType(MediaImage));
  Finder get frame => _in(find.byType(DashedFrame));
  Finder text(String value) => _in(find.text(value));

  void expectWordsStandOut() {
    final line = tester.widget<Text>(_in(find.textContaining(_notSelected)));
    final palette = AwPalette.of(tester.element(row));
    final words = (line.textSpan! as TextSpan).children!
        .whereType<TextSpan>()
        .singleWhere((span) => span.text == _notSelected);
    expect(words.style!.fontWeight, FontWeight.w600);
    expect(words.style!.color, palette[AwColor.text]);
    expect(line.style!.color, palette[AwColor.muted]);
  }
}

final class _Fixture {
  _Fixture(this.root, this.core, this.agent, this.session, this.host);

  static Future<_Fixture> open() async {
    final root = Directory.systemTemp.createTempSync('assetweave-overview-');
    final ref = LibraryRef(root.uri.resolve('library').toFilePath());
    late final _Fixture f;
    DateTime clock() => f._now;
    Future<AssetWeave> connect(Channel channel) =>
        AssetWeave.open(ref, channel: channel, clock: clock);
    final core = await connect(Channel.app);
    final agent = await connect(Channel.agent);
    final host = _Host(await LocalCoreHost.open(ref, clock: clock));
    final ticks = ManualTicks();
    final session = CatalogSession(
      connect: () async => host,
      clock: clock,
      schedule: ticks.schedule,
      deferLibraryCheck: true,
    );
    f = _Fixture(root, core, agent, session, host);
    addTearDown(() async {
      await session.close();
      session.dispose();
      agent.close();
      core.close();
      await root.delete(recursive: true);
    });
    await session.open();
    return f;
  }

  final Directory root;
  final AssetWeave core;
  final AssetWeave agent;
  final CatalogSession session;
  final _Host host;
  DateTime _now = DateTime.utc(2026, 12, 22, 9);

  late final project = core.createProject(CreateProjectInput(name: 'Orchard'));
  late final asset = core.createAsset(
    project.id,
    CreateCatalogInput(name: 'Watering can'),
  );
  late final slot = core.createSlot(asset.id, CreateCatalogInput(name: 'Icon'));

  Future<ArtifactRecord> capture(
    String name, {
    SlotRecord? slot,
    bool agent = false,
    String kind = 'png',
    List<String> files = const ['sequence-0.png'],
  }) async {
    _now = _now.add(const Duration(minutes: 1));
    final receipt = await (agent ? this.agent : core).captureFiles(
      CaptureInput(
        operationId: CaptureInput.newOperationId(),
        projectId: project.id,
        assetId: asset.id,
        slotId: (slot ?? this.slot).id,
        kind: kind,
        name: name,
        sources: [
          for (final file in files)
            FileSource(
              File('../../packages/assetweave_core/test/fixtures/media/$file')
                  .absolute
                  .path,
            ),
        ],
      ),
    );
    final artwork = receipt.artifact!;
    await host.prepare(artwork.id);
    return artwork;
  }

  Future<void> reject(ArtifactRecord artwork) => core.reviewCandidate(
    artwork.candidateId!,
    ReviewCandidateInput(
      expectedCandidateRevision: core
          .getCandidate(artwork.candidateId!)
          .revision,
      nextState: CandidateReviewState.rejected,
    ),
  );

  void hide(ArtifactRecord artwork) => core.setCandidateHidden(
    artwork.candidateId!,
    expectedRevision: core.getCandidate(artwork.candidateId!).revision,
    hidden: true,
  );

  Future<void> select(ArtifactRecord? artwork, {SlotRecord? slot}) {
    final id = artwork?.candidateId;
    final target = (slot ?? this.slot).id;
    return core.selectCandidate(
      target,
      SelectCandidateInput(
        expectedSlotRevision: core.getSlot(target).revision,
        nextCandidateId: id,
        expectedCandidateRevision: id == null
            ? null
            : core.getCandidate(id).revision,
      ),
    );
  }

  Future<void> mount(WidgetTester tester, {bool project = false}) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.runAsync(() async {
      session.select(this.project);
      if (!project) await session.captureWorkbench.select(asset);
      await session.captureWorkbench.refresh();
    });
    await tester.pumpWidget(AssetWeaveApp(session: session, setTitle: (_) {}));
    await tester.pumpAndSettle();
  }

  Future<void> openAsset(WidgetTester tester) async {
    await tester.tap(find.byKey(ValueKey('overview-row-${asset.id}')));
    await refresh(tester);
  }

  /// Polls for outside changes and waits for the reads they cause.
  Future<void> refresh(WidgetTester tester) async {
    await tester.runAsync(() async {
      await session.pollNow();
      await session.captureWorkbench.refresh();
    });
    await tester.pumpAndSettle();
  }
}

final class _Host extends Fake implements CoreHost {
  _Host(this.inner);
  final LocalCoreHost inner;
  final _pictures = <String, ArtworkFrame>{};
  final thumbnails = <String>[];
  final workspaceReads = <WorkspaceCommand<Object?>>[];

  /// Decodes on the real clock, before the widget test asks for the picture.
  Future<void> prepare(String id) async =>
      _pictures[id] = await inner.media(ReadThumbnail(id, 96, 96));

  @override
  Future<T> media<T>(MediaCommand<T> command) async {
    if (command case ReadThumbnail(:final id)) {
      thumbnails.add(id);
      return _pictures[id]! as T;
    }
    return inner.media(command);
  }

  @override
  Future<T> workspace<T>(WorkspaceCommand<T> command) {
    workspaceReads.add(command);
    return inner.workspace(command);
  }

  @override
  Future<T> decision<T>(DecisionCommand<T> command) => inner.decision(command);
  @override
  String get path => inner.path;
  @override
  Future<ProjectWindow> window(int depth, String? selectedId) =>
      inner.window(depth, selectedId);
  @override
  Future<Set<String>> projectsCreatedAfter(int watermark, List<String> ids) =>
      inner.projectsCreatedAfter(watermark, ids);
  @override
  Future<QueryPage<AssetRecord>> assets(String projectId, PageInput input) =>
      inner.assets(projectId, input);
  @override
  Future<QueryPage<SlotRecord>> slots(String assetId, PageInput input) =>
      inner.slots(assetId, input);
  @override
  Future<QueryPage<ArtifactSummary>> artworks(
    String assetId,
    PageInput input, {
    bool includeHidden = false,
  }) => inner.artworks(assetId, input, includeHidden: includeHidden);
  @override
  Future<Set<String>> agentArtworksCreatedAfter(
    int watermark,
    List<String> ids,
  ) => inner.agentArtworksCreatedAfter(watermark, ids);
  @override
  Future<RecoveryCounts> reconcileContent() => inner.reconcileContent();
  @override
  Future<int?> poll() => inner.poll();
  @override
  Future<void> close() => inner.close();
}
