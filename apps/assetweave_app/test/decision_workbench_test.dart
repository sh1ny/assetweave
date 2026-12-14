import 'dart:async';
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
      await f.review(second!, CandidateReviewState.rejected);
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

      await f.select(first!);
      await f.refresh(tester);
      await tapDecision(tester, 'decision-select');
      expect(f.selection, second);
      await f.review(first, CandidateReviewState.approved);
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
    await f.select(second!);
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
    await f.select(candidate);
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
        await f.review(preferred, CandidateReviewState.approved);
        await tester.runAsync(() => f.capture('Latest alternate'));
        final selected = (await tester.runAsync(() => f.capture('Selected')))!;
        await f.select(selected);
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
      await f.select(candidate);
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

  testWidgets(
    'keeps conflicts scoped and retries only after an explicit choice',
    (tester) async {
      final other = (await tester.runAsync(() => f.capture('Other')))!;
      final candidate = (await tester.runAsync(() => f.capture('Current')))!;
      await f.mount(tester, candidate);
      await tester.enterText(_key('decision-reason'), 'My retained draft');
      await tapDecision(tester, 'decision-state-approved');
      await f.report(
        candidate,
        CandidateReviewState.reviewedUndecided,
        '<Hold>',
      );
      await f.refresh(tester);
      final before = f.core.watermark;
      await tapDecision(tester, 'decision-save-review');
      expect(f.core.watermark, before);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'Decision alert');
      expect(find.textContaining('Latest revision 2'), findsOneWidget);
      expect(find.textContaining('<Hold>'), findsWidgets);
      await f.view(tester, other);
      expect(f.field(tester, 'decision-reason'), isEmpty);
      await f.view(tester, candidate);
      await f.reveal(tester, 'decision-reason');
      expect(f.field(tester, 'decision-reason'), 'My retained draft');
      await f.reveal(tester, 'decision-adopt', delta: -160);
      await tapDecision(tester, 'decision-adopt');
      expect(f.core.watermark, before);
      await f.reveal(tester, 'decision-save-review');
      await tapDecision(tester, 'decision-save-review');
      expect(
        f.core.getCandidate(candidate).reviewState,
        CandidateReviewState.approved,
      );
      expect(
        f.core.candidateReviewHistory(candidate).items.last.rationale,
        'My retained draft',
      );
    },
  );

  testWidgets(
    'restores draft rationale after navigating and retains a failed save',
    (tester) async {
      final item = (await tester.runAsync(() => f.capture('Gear detail')))!;
      await f.mount(tester, item);
      await tester.enterText(_key('decision-reason'), 'Keeps contrast');
      await tapDecision(tester, 'decision-state-approved');
      await tester.tap(find.text('Facts'));
      await tester.pumpAndSettle();
      expect(_key('decision-reason'), findsNothing);
      await tester.tap(find.text('Decisions'));
      await tester.pumpAndSettle();
      expect(f.field(tester, 'decision-reason'), 'Keeps contrast');
      f.host.failReview = true;
      final before = f.core.watermark;
      await tapDecision(tester, 'decision-save-review');
      expect(f.core.watermark, before);
      expect(f.field(tester, 'decision-reason'), 'Keeps contrast');
      expect(
        find.text('The library is busy; nothing was saved.'),
        findsOneWidget,
      );
      f.host.failReview = false;
      await tapDecision(tester, 'decision-save-review');
      expect(
        f.core.candidateReviewHistory(item).items.single.rationale,
        'Keeps contrast',
      );
    },
  );

  testWidgets('sets and clears stage then expands its audit record', (
    tester,
  ) async {
    final previous = f.core.createAsset(
      f.asset.projectId,
      CreateCatalogInput(name: 'Elsewhere'),
    );
    f.core.setAssetStage(
      previous.id,
      SetAssetStageInput(
        expectedAssetRevision: previous.revision,
        stage: 'Final',
      ),
    );
    await f.mount(tester, null);
    await tapDecision(tester, 'stage-change');
    await tapDecision(tester, 'stage-suggestion-Final');
    expect(f.field(tester, 'stage-name'), 'Final');
    await tester.enterText(_key('stage-reason'), 'Fits the scene.');
    await tapDecision(tester, 'stage-save');
    expect(f.core.getAsset(f.asset.id).stage, 'Final');
    await tapDecision(tester, 'stage-change');
    await tapDecision(tester, 'stage-clear');
    final entries = f.core.assetStageHistory(f.asset.id).items;
    expect(entries.map((entry) => entry.nextStage), ['Final', null]);
    expect(entries.first.rationale, 'Fits the scene.');
    await tester.ensureVisible(
      _key('history-audit-${entries.last.auditEventId}'),
    );
    await tapDecision(tester, 'history-audit-${entries.last.auditEventId}');
    expect(
      find.text('Audit event ID: ${entries.last.auditEventId}'),
      findsOneWidget,
    );
    expect(find.text('Recorded by: app'), findsOneWidget);
  });

  testWidgets(
    'announces current reported decisions and bridges a multi-page history gap',
    (tester) async {
      final item = (await tester.runAsync(() => f.capture('Gear detail')))!;
      for (var index = 0; index < 25; index++) {
        await f.report(
          item,
          CandidateReviewState.approved,
          'Earlier report $index',
        );
      }
      await f.mount(tester, item);
      final review = f.session.mediaWorkbench.review;
      final history = review.candidateHistory!;
      await tester.runAsync(history.loadMore);
      await tester.pumpAndSettle();
      expect(history.rows.length, 25);
      expect(review.announcement, isNull);
      await tester.enterText(_key('decision-reason'), 'Not yet saved');
      for (var batch = 0; batch < 2; batch++) {
        for (var index = 0; index < 24; index++) {
          await f.report(
            item,
            CandidateReviewState.reviewedUndecided,
            '<Reported $batch/$index>',
          );
        }
        await f.refresh(tester);
      }
      expect(history.rows.length, 20);
      await tester.runAsync(() => f.ticks.fire(const Duration(seconds: 2)));
      await tester.pump();
      expect(review.announcement, contains('<Reported 1/23>'));
      expect(f.field(tester, 'decision-reason'), 'Not yet saved');
      final expected = [
        for (var revision = 74; revision >= 2; revision--) revision,
      ];
      for (var page = 0; history.hasMore && page < 4; page++) {
        await tester.runAsync(history.loadMore);
        expect(
          history.rows.map((row) => row.revision),
          expected.take(history.rows.length),
        );
      }
      expect(history.rows.map((row) => row.revision), expected);
      expect(history.hasMore, isFalse);
    },
  );

  testWidgets(
    'preserves history and its draft on read failure and retries on request',
    (tester) async {
      final item = (await tester.runAsync(() => f.capture('Gear detail')))!;
      f.report(item, CandidateReviewState.reviewedUndecided, '<Before>');
      await f.mount(tester, item);
      await tester.enterText(_key('decision-reason'), 'My reason');
      f.host.failHistory = true;
      f.report(item, CandidateReviewState.approved, '<After>');
      await f.refresh(tester);
      final history = f.session.mediaWorkbench.review.candidateHistory!;
      expect(history.rows.single.authority.instruction, '<Before>');
      expect(f.field(tester, 'decision-reason'), 'My reason');
      expect(history.failed, isTrue);
      await f.reveal(tester, 'history-retry');
      f.host.failHistory = false;
      await tapDecision(tester, 'history-retry');
      expect(history.rows.map((entry) => entry.authority.instruction), [
        '<After>',
        '<Before>',
      ]);
    },
  );

  Future<List<String>> compare(WidgetTester tester, {int count = 2}) async {
    final ids = (await tester.runAsync(
      () async => [
        for (var index = 0; index < count; index++)
          await f.capture('Option ${index + 1}'),
      ],
    ))!;
    await f.mount(tester, ids.first);
    final media = f.session.mediaWorkbench;
    await tester.runAsync(() async {
      for (final id in ids) {
        await media.compare.toggle(id);
      }
      await media.compare.open(fromReview: true);
    });
    await tester.pumpAndSettle();
    return ids;
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.runAsync(() async {
      await tester.sendKeyEvent(key);
      await f.session.mediaWorkbench.review.pending;
    });
    await tester.pumpAndSettle();
  }

  testWidgets('keys reject or select only the active compared candidate', (
    tester,
  ) async {
    final [first, second] = await compare(tester);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.keyR);
    expect(
      f.core.getCandidate(second).reviewState,
      CandidateReviewState.rejected,
    );
    expect(
      f.core.getCandidate(first).reviewState,
      CandidateReviewState.unreviewed,
    );
    await press(tester, LogicalKeyboardKey.keyS);
    expect(f.selection, second);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    await tapDecision(tester, 'decision-undo');
    expect(f.selection, isNull);
  });

  testWidgets('direct column actions activate and use that candidate', (
    tester,
  ) async {
    final [first, second] = await compare(tester);
    await tapDecision(tester, 'compare-approve-$second');
    expect(f.session.mediaWorkbench.viewer?.candidateId, second);
    expect(
      f.core.getCandidate(second).reviewState,
      CandidateReviewState.approved,
    );
    expect(
      f.core.getCandidate(first).reviewState,
      CandidateReviewState.unreviewed,
    );
    await tapDecision(tester, 'compare-select-$first');
    expect(f.session.mediaWorkbench.viewer?.candidateId, first);
    expect(f.selection, first);
  });

  Future<void> checkWhileWriting(
    WidgetTester tester, {
    required bool remove,
  }) async {
    final [first, second, third] = await compare(tester, count: 3);
    final media = f.session.mediaWorkbench;
    final unblock = Completer<void>();
    final entered = Completer<void>();
    f.host.beforeReview = () {
      entered.complete();
      return unblock.future;
    };
    try {
      await tester.runAsync(() => tester.tap(_key('compare-approve-$first')));
      await tester.pump();
      expect(entered.isCompleted, isTrue);
      if (remove) {
        await tester.tap(_key('compare-remove-$first'));
      } else {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      }
      await tester.pump();
      expect(media.viewer?.candidateId, first);
      expect(media.compare.ids, [first, second, third]);
    } finally {
      await tester.runAsync(() async {
        unblock.complete();
        await media.review.pending;
      });
      await tester.pumpAndSettle();
    }
    expect(
      f.core.getCandidate(first).reviewState,
      CandidateReviewState.approved,
    );
    expect(
      f.core.getCandidate(second).reviewState,
      CandidateReviewState.unreviewed,
    );
    if (remove) {
      await tester.runAsync(() => tester.tap(_key('compare-remove-$first')));
      await tester.pumpAndSettle();
      expect(media.viewer?.candidateId, second);
    }
  }

  testWidgets(
    'pins the decision target while its write is in flight',
    (tester) => checkWhileWriting(tester, remove: false),
  );
  testWidgets(
    'protects active removal and selects an adjacent column afterward',
    (tester) => checkWhileWriting(tester, remove: true),
  );

  testWidgets("does not adopt a previous column's conflict", (tester) async {
    final [first, second] = await compare(tester);
    await f.review(first, CandidateReviewState.rejected);
    await tapDecision(tester, 'compare-approve-$first');
    expect(f.session.mediaWorkbench.review.retry, isNotNull);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(f.session.mediaWorkbench.review.retry, isNull);
    expect(f.session.mediaWorkbench.viewer?.candidateId, second);
    expect(
      f.core.getCandidate(first).reviewState,
      CandidateReviewState.rejected,
    );
  });

  testWidgets('keeps review-only keys out of Compare', (tester) async {
    final [first, _] = await compare(tester);
    final before = f.core.watermark;
    for (final key in [
      LogicalKeyboardKey.keyH,
      LogicalKeyboardKey.pageUp,
      LogicalKeyboardKey.pageDown,
      LogicalKeyboardKey.comma,
      LogicalKeyboardKey.period,
    ]) {
      await press(tester, key);
    }
    expect(f.core.watermark, before);
    expect(f.session.mediaWorkbench.viewer?.candidateId, first);
    expect(f.session.mediaWorkbench.viewer?.file, 0);
  });
}

Finder _key(String name) => find.byKey(ValueKey(name));

final class _Fixture {
  _Fixture(
    this.core,
    this.session,
    this.asset,
    this.slot,
    this.host,
    this.agent,
    this.ticks,
  );
  final AssetWeave core;
  final CatalogSession session;
  final AssetRecord asset;
  final SlotRecord slot;
  final _DecisionHost host;
  final AssetWeave agent;
  final ManualTicks ticks;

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
    final agent = await AssetWeave.open(
      ref,
      channel: Channel.agent,
      clock: () => now,
    );
    final ticks = ManualTicks();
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
      schedule: ticks.schedule,
    );
    addTearDown(() async {
      await session.close();
      session.dispose();
      agent.close();
      core.close();
      await root.delete(recursive: true);
    });
    await session.open();
    session.select(project);
    await session.captureWorkbench.select(asset, slot);
    return _Fixture(core, session, asset, slot, host, agent, ticks);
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

  Future<void> select(String id) async {
    await core.selectCandidate(
      slot.id,
      SelectCandidateInput(
        expectedSlotRevision: core.getSlot(slot.id).revision,
        nextCandidateId: id,
        expectedCandidateRevision: core.getCandidate(id).revision,
      ),
    );
  }

  Future<void> review(String id, CandidateReviewState state) async {
    await core.reviewCandidate(
      id,
      ReviewCandidateInput(
        expectedCandidateRevision: core.getCandidate(id).revision,
        nextState: state,
      ),
    );
  }

  Future<void> report(
    String id,
    CandidateReviewState state,
    String instruction,
  ) async {
    await agent.reviewCandidate(
      id,
      ReviewCandidateInput(
        expectedCandidateRevision: agent.getCandidate(id).revision,
        nextState: state,
        instruction: instruction,
      ),
    );
  }

  String field(WidgetTester tester, String key) => tester
      .widget<EditableText>(
        find.descendant(of: _key(key), matching: find.byType(EditableText)),
      )
      .controller
      .text;

  Future<void> reveal(
    WidgetTester tester,
    String key, {
    double delta = 160,
  }) async {
    final target = _key(key);
    if (target.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        target,
        delta,
        scrollable: find
            .descendant(
              of: _key('decision-inspector-scroll'),
              matching: find.byType(Scrollable),
            )
            .first,
      );
    }
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
  }

  Future<void> view(WidgetTester tester, String id) async {
    await tester.runAsync(() async {
      final media = session.mediaWorkbench;
      await media.viewAlternative(
        media.items.firstWhere((row) => row.candidate.id == id),
      );
    });
    await tester.pumpAndSettle();
  }

  Future<void> refresh(WidgetTester tester) async {
    await tester.runAsync(() async {
      await session.pollNow();
      await session.captureWorkbench.refresh();
      await session.mediaWorkbench.refresh();
    });
    await tester.pumpAndSettle();
  }

  Future<void> mount(WidgetTester tester, String? candidate) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.runAsync(() async {
      if (candidate == null) {
        await session.captureWorkbench.select(asset);
      } else {
        final media = session.mediaWorkbench;
        await media.refresh();
        media.selectCandidate(candidate);
        await media.openCandidate();
      }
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
  bool failReview = false;
  bool failHistory = false;
  Future<void> Function()? beforeReview;

  Future<void> primeThumbnails(String id) async {
    _thumbnails[id] = await inner.media(ReadThumbnail(id, 96, 96));
  }

  @override
  String get path => inner.path;
  @override
  Future<T> decision<T>(DecisionCommand<T> command) async {
    if ((command is ReadCandidateReviewHistory && failHistory) ||
        (command is ReviewCandidate && failReview)) {
      throw const CoreBusy();
    }
    if (command is ReviewCandidate) await beforeReview?.call();
    return inner.decision(command);
  }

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
