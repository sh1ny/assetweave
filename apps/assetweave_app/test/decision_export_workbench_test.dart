import 'dart:async';
import 'dart:io';

import 'package:assetweave_app/src/catalog_session.dart';
import 'package:assetweave_app/src/controls.dart';
import 'package:assetweave_app/src/core_host.dart';
import 'package:assetweave_app/src/decision_commands.dart';
import 'package:assetweave_app/src/media/media_commands.dart';
import 'package:assetweave_app/src/workbench.dart';
import 'package:assetweave_app/src/workspace_commands.dart';
import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../packages/assetweave_core/test/fixtures/display_models.dart'
    show testPng;
import 'session_test.dart' show ManualTicks;

final _now = DateTime.utc(2026, 12, 10, 15, 21);
Finder _key(String value) => find.byKey(ValueKey(value));

void main() {
  if (!Platform.isWindows) return;
  late _Fixture f;
  setUp(() async => f = await _Fixture.open());

  testWidgets(
    'opens project and asset overviews with current export and artwork',
    (tester) async {
      final first = (await tester.runAsync(() => f.capture('First')))!;
      await tester.runAsync(() => f.capture('Unplaced', unslotted: true));
      await tester.runAsync(() => f.select(first));
      await f.mount(tester, project: true);
      expect(find.textContaining('1 exported'), findsWidgets);
      final summary = f.host.commands.whereType<ReadProjectExportSummary>();
      expect(
        summary.any((command) => command.assetIds.contains(f.asset.id)),
        isTrue,
      );
      await f.tap(tester, 'overview-row-${f.asset.id}');
      await f.refreshView(tester);
      expect(
        find.textContaining('Exported to res://art/gear/held.png'),
        findsWidgets,
      );
      expect(find.text('Unplaced'), findsOneWidget);
      expect(
        f.host.commands.whereType<ReadSlotExportStatuses>().any(
          (command) => command.slotIds.contains(f.slot.id),
        ),
        isTrue,
      );
      expect(f.host.commands.whereType<ReadSlotExportStatus>(), isEmpty);
    },
  );

  testWidgets(
    'preserves navigation when grouped catalog or export summary fails',
    (tester) async {
      f.host.failSummary = true;
      await f.mount(tester, project: true);
      expect(find.textContaining('Export summary unavailable'), findsWidgets);
      expect(find.textContaining('0 exported'), findsNothing);
      await f.tap(tester, 'overview-row-${f.asset.id}');
      await f.refreshView(tester);
      expect(_key('overview-row-${f.slot.id}'), findsOneWidget);
      f.host.failOverview = true;
      await f.refreshView(tester);
      expect(_key('overview-row-${f.slot.id}'), findsOneWidget);
      expect(find.text('Summary unavailable'), findsWidgets);
    },
  );

  testWidgets(
    'distinguishes active pending written cleared and disconnected export states',
    (tester) async {
      final first = (await tester.runAsync(() => f.capture('First')))!;
      await f.mount(tester, item: first);
      final gate = _Gate();
      f.host.holdSelection = gate;
      await f.tap(tester, 'decision-select', settle: false);
      try {
        expect(gate.entered.isCompleted, isTrue);
        expect(find.textContaining('Exporting'), findsWidgets);
        expect(f.file.existsSync(), isFalse);
      } finally {
        await tester.runAsync(() async {
          gate.release.complete();
          await f.reviewPending;
        });
      }
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Exported to res://art/gear/held.png'),
        findsWidgets,
      );
      expect(f.file.existsSync(), isTrue);
      f.core.setSlotExportTarget(
        f.slot.id,
        relativePath: 'another.png',
        expectedRevision: f.target.revision,
      );
      await f.refreshView(tester);
      expect(find.textContaining('Export pending'), findsWidgets);
      expect(
        find.textContaining('Exported to res://art/gear/held.png'),
        findsNothing,
      );
      await f.tap(tester, 'decision-undo');
      expect(f.selected, isNull);
      expect(f.file.existsSync(), isTrue);
      expect(find.textContaining('stale'), findsWidgets);
      final unlinked = f.core.createProject(
        CreateProjectInput(name: 'Unlinked'),
      );
      final asset = f.core.createAsset(
        unlinked.id,
        CreateCatalogInput(name: 'Other'),
      );
      final slot = f.core.createSlot(
        asset.id,
        CreateCatalogInput(name: 'Idle'),
      );
      await tester.runAsync(() async {
        f.session.select(unlinked);
        await f.session.captureWorkbench.select(asset, slot);
        await f.session.mediaWorkbench.refresh();
      });
      await tester.pumpAndSettle();
      expect(find.textContaining('no game project is connected'), findsWidgets);
    },
  );

  testWidgets(
    'retries failed export without a decision and drops obsolete results',
    (tester) async {
      final first = (await tester.runAsync(() => f.capture('First')))!;
      final obstruction = Directory(f.file.path);
      obstruction.createSync(recursive: true);
      await tester.runAsync(() => f.select(first));
      await f.mount(tester, item: first);
      expect(find.textContaining('selection is saved'), findsWidgets);
      expect(find.textContaining('1 export needs attention'), findsWidgets);
      expect(_key('export-attention-${f.slot.id}'), findsOneWidget);
      obstruction.deleteSync();
      final gate = _Gate();
      f.host.holdRetry = gate;
      final revision = f.core.getSlot(f.slot.id).revision;
      try {
        await f.tap(tester, 'export-retry', settle: false);
        await f.until(tester, () => gate.entered.isCompleted);
        f.core.setSlotExportTarget(
          f.slot.id,
          relativePath: 'changed.png',
          expectedRevision: f.target.revision,
        );
      } finally {
        gate.release.complete();
      }
      await f.until(
        tester,
        () => f.session.captureWorkbench.exports.pending == null,
      );
      await f.refreshView(tester);
      expect(f.core.getSlot(f.slot.id).revision, revision);
      expect(f.selected, first.id);
      expect(
        find.textContaining('Exported to res://art/gear/held.png'),
        findsNothing,
      );
    },
  );

  testWidgets(
    'prompts only on direct Select and overwrites only with preview consent',
    (tester) async {
      final first = (await tester.runAsync(() => f.capture('First')))!;
      final second = (await tester.runAsync(
        () => f.capture('Second', fileIndex: 1),
      ))!;
      await tester.runAsync(() => f.select(first));
      f.edit(2);
      await f.mount(tester, item: second);
      await f.tap(tester, 'decision-select-reason');
      expect(f.selected, second.id);
      expect(_key('modified-export-dialog'), findsOneWidget);
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        'Keep the game file',
      );
      expect(_key('export-game-preview'), findsOneWidget);
      expect(_key('export-selection-preview'), findsOneWidget);
      await f.previewReady(tester);
      final preview = find.descendant(
        of: _key('export-game-preview'),
        matching: find.byType(RawImage),
      );
      expect(tester.getSize(preview).shortestSide, greaterThan(32));
      expect(f.file.readAsBytesSync(), f.image(2));
      await f.tap(tester, 'export-confirm-overwrite');
      expect(f.file.readAsBytesSync(), f.image(1));
      expect(f.core.getSlotExportStatus(f.slot.id).state, ExportState.inSync);
    },
  );

  testWidgets('does not offer overwrite for an oversized edited raster', (
    tester,
  ) async {
    final first = (await tester.runAsync(() => f.capture('First')))!;
    final second = (await tester.runAsync(
      () => f.capture('Second', fileIndex: 1),
    ))!;
    await tester.runAsync(() => f.select(first));
    final changed = testPng(4097, 4096);
    f.file.writeAsBytesSync(changed);
    await f.mount(tester, item: second);
    await f.tap(tester, 'decision-select');
    await f.until(
      tester,
      () => find.text('Preview unavailable').evaluate().isNotEmpty,
    );
    expect(
      tester.widget<AwButton>(_key('export-confirm-overwrite')).onPressed,
      isNull,
    );
    await f.tap(tester, 'export-keep-file');
    expect(f.file.readAsBytesSync(), changed);
  });

  testWidgets('keeps the game file on dismiss or stale consent', (
    tester,
  ) async {
    final first = (await tester.runAsync(() => f.capture('First')))!;
    final second = (await tester.runAsync(
      () => f.capture('Second', fileIndex: 1),
    ))!;
    await tester.runAsync(() => f.select(first));
    f.edit(2);
    await f.mount(tester, item: second);
    await f.tap(tester, 'decision-select');
    expect(_key('modified-export-dialog'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_key('modified-export-dialog'), findsNothing);
    expect(f.file.readAsBytesSync(), f.image(2));
    await f.tap(tester, 'export-overwrite');
    expect(_key('modified-export-dialog'), findsOneWidget);
    await f.previewReady(tester);
    final changed = [...f.image(2), 99];
    f.file.writeAsBytesSync(changed);
    await f.tap(tester, 'export-confirm-overwrite');
    expect(f.file.readAsBytesSync(), changed);
    expect(f.selected, second.id);
    expect(_key('export-overwrite'), findsWidgets);
  });

  testWidgets(
    'keeps a reported block passive and refuses consent without an image',
    (tester) async {
      final first = (await tester.runAsync(() => f.capture('First')))!;
      final second = (await tester.runAsync(
        () => f.capture('Second', fileIndex: 1),
      ))!;
      await tester.runAsync(() => f.select(first));
      f.file.writeAsStringSync('Not an image');
      final agent = await tester.runAsync(
        () => AssetWeave.open(
          LibraryRef(f.game.parent.uri.resolve('library').toFilePath()),
          channel: Channel.agent,
          clock: () => _now,
        ),
      );
      try {
        await tester.runAsync(
          () => agent!.selectCandidate(
            f.slot.id,
            SelectCandidateInput(
              expectedSlotRevision: f.core.getSlot(f.slot.id).revision,
              nextCandidateId: second.id,
              expectedCandidateRevision: second.revision,
              instruction: 'Use the second candidate',
            ),
          ),
        );
      } finally {
        agent!.close();
      }
      await f.mount(tester, item: second);
      expect(_key('modified-export-dialog'), findsNothing);
      await f.tap(tester, 'export-overwrite');
      await f.until(
        tester,
        () => find.text('Preview unavailable').evaluate().isNotEmpty,
      );
      expect(
        tester.widget<AwButton>(_key('export-confirm-overwrite')).onPressed,
        isNull,
      );
      await f.tap(tester, 'export-keep-file');
      expect(f.file.readAsStringSync(), 'Not an image');
      expect(f.selected, second.id);
    },
  );

  testWidgets('leaves blocked replace Undo and retry as passive warnings', (
    tester,
  ) async {
    final first = (await tester.runAsync(() => f.capture('First')))!;
    final second = (await tester.runAsync(
      () => f.capture('Second', fileIndex: 1),
    ))!;
    await tester.runAsync(() => f.select(first));
    await f.mount(tester, item: second);
    await f.tap(tester, 'decision-select');
    f.edit(2);
    await f.tap(tester, 'decision-undo');
    expect(f.selected, first.id);
    expect(_key('modified-export-dialog'), findsNothing);
    expect(_key('export-overwrite'), findsWidgets);
    await tester.runAsync(() async {
      await f.core.retryExport(f.slot.id);
      await f.session.mediaWorkbench.viewAlternative(
        f.session.mediaWorkbench.items.firstWhere(
          (row) => row.candidate.id == first.id,
        ),
      );
    });
    await f.refreshView(tester);
    expect(_key('modified-export-dialog'), findsNothing);
    await f.tap(tester, 'decision-reject');
    await f.tap(tester, 'reject-replace');
    await f.tap(tester, 'reject-confirm');
    expect(f.selected, second.id);
    expect(_key('modified-export-dialog'), findsNothing);
    expect(_key('export-overwrite'), findsWidgets);
    expect(f.file.readAsBytesSync(), f.image(2));
  });

  testWidgets('shows the new slot hint and changes then resets the target', (
    tester,
  ) async {
    await f.mount(tester, asset: true);
    await f.tap(tester, 'overview-new-slot');
    await tester.runAsync(
      () => tester.enterText(_key('workspace-name'), 'Left Hand'),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('gear/left_hand.png'), findsOneWidget);
    expect(f.core.listSlots(f.asset.id).items.map((row) => row.name), ['Held']);
    await f.tap(tester, 'workspace-save');
    await f.until(
      tester,
      () => _key('export-target-change').hitTestable().evaluate().isNotEmpty,
    );
    final id = f.session.captureWorkbench.destination!.slot!.id;
    await f.tap(tester, 'export-target-change');
    await tester.enterText(_key('export-target-path'), 'player/left.png');
    await f.tap(tester, 'export-target-save');
    expect(f.core.getSlotExportTarget(id).relativePath, 'player/left.png');
    await f.tap(tester, 'export-target-default');
    expect(f.core.getSlotExportTarget(id).mode, ExportTargetMode.defaultTarget);
    expect(f.core.getSlot(id).selectedCandidateId, isNull);
  });

  testWidgets(
    'preserves the path draft on overlap traversal and stale revision',
    (tester) async {
      final other = f.core.createSlot(
        f.asset.id,
        CreateCatalogInput(name: 'Other'),
      );
      f.core.setSlotExportTarget(
        other.id,
        relativePath: 'shared.png',
        expectedRevision: 0,
      );
      await f.mount(tester);
      await f.tap(tester, 'export-target-change');
      await tester.enterText(_key('export-target-path'), 'shared.png');
      await f.tap(tester, 'export-target-save');
      expect(find.textContaining('reserved by Other'), findsOneWidget);
      expect(f.field(tester, 'export-target-path'), 'shared.png');
      await tester.enterText(_key('export-target-path'), '../traversal.png');
      await f.tap(tester, 'export-target-save');
      expect(f.field(tester, 'export-target-path'), '../traversal.png');
      expect(f.target.revision, 0);
      await tester.enterText(_key('export-target-path'), 'mine.png');
      f.core.setSlotExportTarget(
        f.slot.id,
        relativePath: 'external.png',
        expectedRevision: 0,
      );
      await f.tap(tester, 'export-target-save');
      expect(f.field(tester, 'export-target-path'), 'mine.png');
      expect(find.textContaining('The target changed'), findsWidgets);
      expect(f.target.relativePath, 'external.png');
    },
  );
}

final class _Gate {
  final entered = Completer<void>();
  final release = Completer<void>();
  final finished = Completer<void>();
}

final class _Fixture {
  _Fixture(
    this.core,
    this.session,
    this.host,
    this.game,
    this.project,
    this.asset,
    this.slot,
  );
  final AssetWeave core;
  final CatalogSession session;
  final _Host host;
  final Directory game;
  final ProjectRecord project;
  final AssetRecord asset;
  final SlotRecord slot;

  static Future<_Fixture> open() async {
    final root = await Directory.systemTemp.createTemp(
      'assetweave-decision-exports-',
    );
    final game = Directory.fromUri(root.uri.resolve('game/'))..createSync();
    File.fromUri(game.uri.resolve('project.godot')).writeAsStringSync(
      'config_version=5\n[application]\nconfig/name="Harbor"\n',
    );
    final ref = LibraryRef(root.uri.resolve('library').toFilePath());
    final core = await AssetWeave.open(
      ref,
      channel: Channel.app,
      clock: () => _now,
    );
    final project = core.createProject(CreateProjectInput(name: 'Harbor'));
    final asset = core.createAsset(
      project.id,
      CreateCatalogInput(name: 'Gear'),
    );
    final slot = core.createSlot(asset.id, CreateCatalogInput(name: 'Held'));
    core.saveGameProject(project.id, gameFolder: game.path);
    final host = _Host(await LocalCoreHost.open(ref, clock: () => _now));
    final session = CatalogSession(
      connect: () async => host,
      clock: () => _now,
      schedule: ManualTicks().schedule,
      deferLibraryCheck: true,
    );
    addTearDown(() async {
      await session.close();
      session.dispose();
      core.close();
      await root.delete(recursive: true);
    });
    await session.open();
    return _Fixture(core, session, host, game, project, asset, slot);
  }

  File get file => File.fromUri(game.uri.resolve('art/gear/held.png'));
  String? get selected => core.getSlot(slot.id).selectedCandidateId;
  SlotExportTarget get target => core.getSlotExportTarget(slot.id);
  Future<void>? get reviewPending => session.mediaWorkbench.review.pending;
  File source(int index) => File(
    '../../packages/assetweave_core/test/fixtures/media/sequence-$index.png',
  ).absolute;
  List<int> image(int index) => source(index).readAsBytesSync();
  void edit(int index) => file.writeAsBytesSync(image(index));

  Future<CandidateRecord?> capture(
    String name, {
    int fileIndex = 0,
    bool unslotted = false,
  }) async {
    final row = (await core.captureFiles(
      CaptureInput(
        operationId: CaptureInput.newOperationId(),
        projectId: project.id,
        assetId: asset.id,
        slotId: unslotted ? null : slot.id,
        kind: 'still',
        name: name,
        sources: [FileSource(source(fileIndex).path)],
      ),
    )).artifact!;
    host.thumbnails[row.id] = await host.inner.media(
      ReadThumbnail(row.id, 96, 96),
    );
    return row.candidateId == null ? null : core.getCandidate(row.candidateId!);
  }

  Future<void> select(CandidateRecord item) async => core.selectCandidate(
    slot.id,
    SelectCandidateInput(
      expectedSlotRevision: core.getSlot(slot.id).revision,
      nextCandidateId: item.id,
      expectedCandidateRevision: item.revision,
    ),
  );

  Future<void> mount(
    WidgetTester tester, {
    bool project = false,
    bool asset = false,
    CandidateRecord? item,
  }) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.runAsync(() async {
      session.select(this.project);
      if (!project) {
        await session.captureWorkbench.select(this.asset, asset ? null : slot);
      }
      await session.captureWorkbench.refresh();
      if (item != null) {
        final media = session.mediaWorkbench;
        await media.refresh();
        media.selectCandidate(item.id);
        await media.openCandidate();
      }
    });
    await tester.pumpWidget(AssetWeaveApp(session: session, setTitle: (_) {}));
    await tester.pumpAndSettle();
  }

  Future<void> refreshView(WidgetTester tester) async {
    final work = () async {
      await session.pollNow();
      await session.captureWorkbench.refresh();
      await session.mediaWorkbench.refresh();
    }();
    var settled = false;
    unawaited(work.then<void>((_) => settled = true));
    await until(tester, () => settled);
  }

  Future<void> tap(
    WidgetTester tester,
    String key, {
    bool settle = true,
  }) async {
    if (key == 'export-confirm-overwrite') await previewReady(tester);
    final action = _key(key).hitTestable().first;
    expect(action, findsOneWidget);
    await tester.runAsync(() => tester.tap(action));
    await tester.pumpAndSettle();
    if (settle) {
      await until(
        tester,
        () =>
            reviewPending == null &&
            session.captureWorkbench.exports.pending == null,
      );
    }
  }

  Future<void> previewReady(WidgetTester tester) => until(
    tester,
    () =>
        tester.widget<AwButton>(_key('export-confirm-overwrite')).onPressed !=
        null,
  );

  Future<void> until(WidgetTester tester, bool Function() ready) async {
    final watch = Stopwatch()..start();
    while (!ready()) {
      if (watch.elapsed > const Duration(seconds: 5)) {
        fail('The export action did not finish.');
      }
      await tester.runAsync(() => Future<void>(() {}));
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  String field(WidgetTester tester, String key) => tester
      .widget<EditableText>(
        find.descendant(of: _key(key), matching: find.byType(EditableText)),
      )
      .controller
      .text;
}

final class _Host extends Fake implements CoreHost {
  _Host(this.inner);
  final LocalCoreHost inner;
  final _io = Zone.current;
  final thumbnails = <String, ArtworkFrame>{};
  final commands = <DecisionCommand<Object?>>[];
  bool failSummary = false;
  bool failOverview = false;
  _Gate? holdSelection;
  _Gate? holdRetry;

  @override
  Future<T> decision<T>(DecisionCommand<T> command) async {
    commands.add(command);
    if (failSummary &&
        (command is ReadProjectExportSummary ||
            command is ReadSlotExportStatuses)) {
      throw const CoreBusy();
    }
    final gate = switch (command) {
      SelectCandidate() => holdSelection,
      RetryExport() => holdRetry,
      _ => null,
    };
    if (gate != null) holdSelection = holdRetry = null;
    if (gate != null && command is SelectCandidate) {
      gate.entered.complete();
      await gate.release.future;
    }
    try {
      final result =
          await (command is ReadModifiedExportPreview || command is RetryExport
              ? _nativeDecision(command)
              : inner.decision(command));
      if (gate != null && command is RetryExport) {
        gate.entered.complete();
        await gate.release.future;
      }
      return result;
    } finally {
      gate?.finished.complete();
    }
  }

  Future<T> _nativeDecision<T>(DecisionCommand<T> command) {
    // Let Windows file I/O finish while the widget test pumps its fake clock.
    // A listener in the I/O zone forwards errors to the test zone.
    final response = Completer<T>();
    _io.run(() {
      unawaited(
        inner
            .decision(command)
            .then<void>(response.complete, onError: response.completeError),
      );
    });
    return response.future;
  }

  @override
  Future<T> workspace<T>(WorkspaceCommand<T> command) async {
    if (failOverview && command is ReadAssetOverview) throw const CoreBusy();
    return inner.workspace(command);
  }

  @override
  Future<T> media<T>(MediaCommand<T> command) {
    if (command case ReadThumbnail(:final id)) {
      return Future.value(thumbnails[id]! as T);
    }
    return inner.media(command);
  }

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
