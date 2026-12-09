import 'dart:io';

import 'package:assetweave_app/src/catalog_session.dart';
import 'package:assetweave_app/src/core_host.dart';
import 'package:assetweave_app/src/decision_commands.dart';
import 'package:assetweave_app/src/media/media_commands.dart';
import 'package:assetweave_app/src/workbench.dart';
import 'package:assetweave_app/src/workspace_commands.dart';
import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'session_test.dart' show ManualTicks;

void main() {
  late _Fixture f;
  setUp(() async => f = await _Fixture.open());

  Future<void> tapDecision(WidgetTester tester, String key) async {
    expect(_key(key).hitTestable(), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(_key(key));
      await f.session.mediaWorkbench.review.pending;
    });
    await tester.pumpAndSettle();
  }

  testWidgets(
    'selects rejected artwork and records Undo to the prior or empty slot',
    (tester) async {
      final first = await tester.runAsync(() => f.capture('First'));
      final second = await tester.runAsync(() => f.capture('Second'));
      f.review(second!, CandidateReviewState.rejected);
      await f.mount(tester, second);
      await tapDecision(tester, 'decision-select');
      expect(f.selection, second);
      expect(
        f.core.getCandidate(second).reviewState,
        CandidateReviewState.rejected,
      );
      await tapDecision(tester, 'decision-undo');
      expect(f.selection, isNull);
      expect(
        f.core.slotSelectionHistory(f.slot.id).items.map((e) => e.revision),
        [2, 3],
      );

      f.select(first!);
      await f.refresh(tester);
      await tapDecision(tester, 'decision-select');
      expect(f.selection, second);
      f.review(first, CandidateReviewState.approved);
      await tapDecision(tester, 'decision-undo');
      expect(f.selection, first);
      expect(f.core.getSlot(f.slot.id).revision, 6);
      expect(f.core.getCandidate(second).revision, 2);
    },
  );

  testWidgets('refuses stale Undo after an external selection', (tester) async {
    final first = await tester.runAsync(() => f.capture('First'));
    final second = await tester.runAsync(() => f.capture('Second'));
    await f.mount(tester, first!);
    await tapDecision(tester, 'decision-select');
    expect(f.selection, first);
    f.select(second!);
    final watermark = f.core.watermark;
    await tapDecision(tester, 'decision-undo');
    expect(f.selection, second);
    expect(f.core.watermark, watermark);
    expect(find.textContaining('Undo did not change'), findsOneWidget);
  });

  testWidgets('gates decision shortcuts while typing and in modal focus', (
    tester,
  ) async {
    final candidate = (await tester.runAsync(() => f.capture('First')))!;
    f.select(candidate);
    await f.mount(tester, candidate);
    final before = f.core.watermark;
    await tester.tap(_key('decision-reason'));
    for (final key in [
      LogicalKeyboardKey.keyA,
      LogicalKeyboardKey.keyU,
      LogicalKeyboardKey.keyR,
      LogicalKeyboardKey.keyS,
    ]) {
      await tester.sendKeyEvent(key);
    }
    await tester.enterText(
      _key('decision-reason'),
      'The silhouette reads at 48 px.',
    );
    await tester.pump();
    expect(f.core.watermark, before);
    await tapDecision(tester, 'decision-state-approved');
    await tapDecision(tester, 'decision-save-review');
    expect(
      f.core.getCandidate(candidate).reviewState,
      CandidateReviewState.approved,
    );
    expect(
      f.core.candidateReviewHistory(candidate).items.single.rationale,
      'The silhouette reads at 48 px.',
    );
    await tapDecision(tester, 'decision-reject');
    final saved = f.core.watermark;
    await tester.sendKeyEvent(LogicalKeyboardKey.keyU);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.pump();
    expect(f.core.watermark, saved);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(f.core.watermark, saved);
    expect(find.byKey(const ValueKey('decision-rejection')), findsNothing);
  });

  for (final disposition in SelectionDisposition.values) {
    testWidgets(
      'records keep clear and replace only after a disposition choice: ${disposition.name}',
      (tester) async {
        final preferred = (await tester.runAsync(
          () => f.capture('Approved earlier'),
        ))!;
        f.review(preferred, CandidateReviewState.approved);
        await tester.runAsync(() => f.capture('Latest alternate'));
        final selected = (await tester.runAsync(() => f.capture('Selected')))!;
        f.select(selected);
        await f.mount(tester, selected);
        final before = f.core.watermark;
        await tapDecision(tester, 'decision-reject');
        expect(
          FocusManager.instance.primaryFocus?.debugLabel,
          'Keep it selected',
        );
        expect(f.core.watermark, before);
        await tapDecision(tester, 'reject-${disposition.name}');
        expect(f.core.watermark, before);
        await tester.enterText(_key('reject-reason'), 'Too detailed.');
        await tapDecision(tester, 'reject-confirm');
        expect(
          f.core.getCandidate(selected).reviewState,
          CandidateReviewState.rejected,
        );
        final review = f.core.candidateReviewHistory(selected).items.single;
        expect(review.selectionDisposition, disposition);
        expect(review.rationale, 'Too detailed.');
        expect(f.selection, switch (disposition) {
          SelectionDisposition.keep => selected,
          SelectionDisposition.clear => null,
          SelectionDisposition.replace => preferred,
        });
        expect(
          f.core.getSlot(f.slot.id).revision,
          disposition == SelectionDisposition.keep ? 2 : 3,
        );
      },
    );
  }

  testWidgets(
    'does not reject on cancel and disables replace with no other candidate',
    (tester) async {
      final candidate = (await tester.runAsync(() => f.capture('Only')))!;
      f.select(candidate);
      await f.mount(tester, candidate);
      final before = f.core.watermark;
      await tapDecision(tester, 'decision-reject');
      expect(find.text('No other candidate is available.'), findsOneWidget);
      await tapDecision(tester, 'reject-cancel');
      expect(f.core.watermark, before);
      expect(f.selection, candidate);
      expect(
        f.core.getCandidate(candidate).reviewState,
        CandidateReviewState.unreviewed,
      );
      expect(find.byKey(const ValueKey('decision-rejection')), findsNothing);
    },
  );
}

Finder _key(String name) => find.byKey(ValueKey(name));

final class _Fixture {
  _Fixture(this.core, this.session, this.asset, this.slot, this.host);
  final AssetWeave core;
  final CatalogSession session;
  final AssetRecord asset;
  final SlotRecord slot;
  final _DecisionHost host;

  static Future<_Fixture> open() async {
    final root = await Directory.systemTemp.createTemp(
      'assetweave-decision-ui-',
    );
    final ref = LibraryRef(root.uri.resolve('library').toFilePath());
    final now = DateTime.utc(2026, 12, 9);
    final core = await AssetWeave.open(
      ref,
      channel: Channel.app,
      clock: () => now,
    );
    final project = core.createProject(CreateProjectInput(name: 'Harbor'));
    final asset = core.createAsset(
      project.id,
      CreateCatalogInput(name: 'Gear'),
    );
    final slot = core.createSlot(asset.id, CreateCatalogInput(name: 'Held'));
    final host = _DecisionHost(await LocalCoreHost.open(ref, clock: () => now));
    final session = CatalogSession(
      connect: () async => host,
      clock: () => now,
      schedule: ManualTicks().schedule,
    );
    addTearDown(() async {
      await session.close();
      session.dispose();
      core.close();
      await root.delete(recursive: true);
    });
    await session.open();
    session.select(project);
    await session.captureWorkbench.select(asset, slot);
    return _Fixture(core, session, asset, slot, host);
  }

  Future<String> capture(String name) async {
    final row = (await core.captureFiles(
      CaptureInput(
        operationId: CaptureInput.newOperationId(),
        projectId: asset.projectId,
        assetId: asset.id,
        slotId: slot.id,
        kind: 'still',
        name: name,
        sources: [
          FileSource(
            File(
              '../../packages/assetweave_core/test/fixtures/media/sequence-0.png',
            ).absolute.path,
          ),
        ],
      ),
    )).artifact!;
    await host.primeThumbnails(row.id);
    return row.candidateId!;
  }

  String? get selection => core.getSlot(slot.id).selectedCandidateId;

  void select(String id) => core.selectCandidate(
    slot.id,
    SelectCandidateInput(
      expectedSlotRevision: core.getSlot(slot.id).revision,
      nextCandidateId: id,
      expectedCandidateRevision: core.getCandidate(id).revision,
    ),
  );
  void review(String id, CandidateReviewState state) => core.reviewCandidate(
    id,
    ReviewCandidateInput(
      expectedCandidateRevision: core.getCandidate(id).revision,
      nextState: state,
    ),
  );

  Future<void> refresh(WidgetTester tester) async {
    await tester.runAsync(() async {
      await session.pollNow();
      await session.captureWorkbench.refresh();
      await session.mediaWorkbench.refresh();
    });
    await tester.pumpAndSettle();
  }

  Future<void> mount(WidgetTester tester, String candidate) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.runAsync(() async {
      final media = session.mediaWorkbench;
      await media.refresh();
      media.selectCandidate(candidate);
      await media.openCandidate();
    });
    await tester.pumpWidget(AssetWeaveApp(session: session, setTitle: (_) {}));
    await tester.pumpAndSettle();
  }
}

// Decode actual fixture images in runAsync, not from a lazy widget's fake
// clock. The real host still handles every catalog and decision command.
final class _DecisionHost extends Fake implements CoreHost {
  _DecisionHost(this.inner);
  final LocalCoreHost inner;
  final _thumbnails = <String, ArtworkFrame>{};

  Future<void> primeThumbnails(String id) async {
    _thumbnails[id] = await inner.media(ReadThumbnail(id, 96, 96));
  }

  @override
  String get path => inner.path;
  @override
  Future<T> decision<T>(DecisionCommand<T> command) => inner.decision(command);
  @override
  Future<T> workspace<T>(WorkspaceCommand<T> command) =>
      inner.workspace(command);
  @override
  Future<T> media<T>(MediaCommand<T> command) {
    if (command case ReadThumbnail(:final id)) {
      return Future.value(_thumbnails[id]! as T);
    }
    return inner.media(command);
  }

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
