import 'dart:async';
import 'dart:io';

import 'package:assetweave_app/src/capture_workbench.dart';
import 'package:assetweave_app/src/catalog_session.dart';
import 'package:assetweave_app/src/core_host.dart';
import 'package:assetweave_app/src/media/media_commands.dart';
import 'package:assetweave_app/src/decision_commands.dart';
import 'package:assetweave_app/src/workbench.dart';
import 'package:assetweave_app/src/workspace_commands.dart';
import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'session_test.dart' show ManualTicks;

const _name = ValueKey('workspace-name');
const _save = ValueKey('workspace-save');
const _empty = ValueKey('catalog-empty');
const _loading = ValueKey('catalog-loading');
const _loadFailure = ValueKey('catalog-load-failure');
const _duplicate = ValueKey('workspace-open-duplicate');

Finder _action(String name) => find.byKey(ValueKey('overview-$name'));

void main() {
  late _Fixture f;
  setUp(() async => f = await _Fixture.open());

  testWidgets('distinguishes loading empty and failed overviews', (
    tester,
  ) async {
    await f.mount(tester, select: false);
    final gate = _Gate();
    f.probe.holdAssets = gate;
    await tester.runAsync(() async {
      f.session.select(f.project);
      await gate.entered.future;
    });
    await tester.pump();
    expect(find.byKey(_loading), findsOneWidget);
    expect(find.byKey(_empty), findsNothing);
    f.probe.failAssets = true;
    gate.release.complete();
    await tester.runAsync(f.captures.refresh);
    await tester.pump();
    expect(find.byKey(_loadFailure), findsOneWidget);
    expect(find.byKey(_empty), findsNothing);
    f.probe.failAssets = false;
    await tester.runAsync(f.captures.refresh);
    await tester.pump();
    expect(find.byKey(_empty), findsOneWidget);
    expect(_action('new-asset'), findsOneWidget);
  });

  testWidgets('opens a slot list before artwork captured without a slot', (
    tester,
  ) async {
    final asset = f.asset('Gear');
    final slot = f.slot(asset, 'Icon');
    final input = File.fromUri(f.root.uri.resolve('source.dat'))
      ..writeAsStringSync('source');
    await tester.runAsync(
      () => f.writer.captureFiles(
        CaptureInput(
          operationId: CaptureInput.newOperationId(),
          projectId: f.project.id,
          assetId: asset.id,
          kind: 'opaque',
          name: 'Unplaced reference',
          sources: [FileSource(input.path)],
        ),
      ),
    );
    await f.mount(tester);
    await tester.tap(find.byKey(ValueKey('overview-row-${asset.id}')));
    await tester.runAsync(f.captures.refresh);
    await tester.pump();
    expect(find.byKey(ValueKey('overview-row-${slot.id}')), findsOneWidget);
    expect(find.text('Unplaced reference'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Icon').last).dy,
      lessThan(tester.getTopLeft(find.text('Unplaced reference')).dy),
    );
    expect(find.text('Capture artwork…'), findsOneWidget);
  });

  testWidgets(
    'creates and focuses both kinds of child outside the loaded page',
    (tester) async {
      for (var index = 0; index < 50; index++) {
        f.asset('Asset ${index.toString().padLeft(2, '0')}');
      }
      await f.mount(tester);
      await tester.tap(_action('new-asset'));
      await tester.pump();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'Asset name');
      await tester.enterText(find.byKey(_name), 'Zebra');
      await _submit(tester);
      final asset = f.writer
          .listAssets(projectId: f.project.id, input: PageInput(limit: 1))
          .items
          .single;
      expect(asset.name, 'Asset 00');
      final created = f.captures.destination!.asset;
      expect(created.name, 'Zebra');
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'Asset Zebra');
      for (var index = 0; index < 50; index++) {
        f.slot(created, 'Slot ${index.toString().padLeft(2, '0')}');
      }
      await tester.runAsync(f.captures.refresh);
      await tester.pump();
      await tester.tap(_action('new-slot'));
      await tester.pump();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'Slot name');
      await tester.enterText(find.byKey(_name), 'Zulu');
      final grid = _Gate();
      f.probe.holdGrid = grid;
      addTearDown(() {
        if (!grid.release.isCompleted) grid.release.complete();
      });
      await _submit(tester);
      await tester.runAsync(() => grid.entered.future);
      await tester.pump();
      final selected = f.captures.destination!.slot!;
      expect(selected.name, 'Zulu');
      expect(f.writer.getSlot(selected.id).selectedCandidateId, isNull);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'Slot Zulu');
      final emptyGrid = find.text('No candidates in Zulu yet');
      expect(emptyGrid, findsNothing);
      await tester.runAsync(() {
        grid.release.complete();
        return f.session.mediaWorkbench.refresh();
      });
      await tester.pump();
      expect(emptyGrid, findsOneWidget);

      final renamedSlot = f.writer.updateSlot(
        selected.id,
        UpdateCatalogInput(
          expectedRevision: selected.revision,
          name: 'Zulu revised',
        ),
      );
      final changedAsset = f.writer.updateAsset(
        created.id,
        UpdateCatalogInput(
          expectedRevision: created.revision,
          name: 'Zebra revised',
          notes: 'Keep these newer notes',
        ),
      );
      await tester.runAsync(f.captures.refresh);
      await tester.pump();
      final shownSlot = f.captures.destination!.slot!;
      await tester.runAsync(() async {
        f.captures.showProject();
        await f.captures.refresh();
      });
      await tester.pump();
      final shownAsset = f.captures.assets.singleWhere(
        (row) => row.id == created.id,
      );
      expect(
        (
          shownSlot.name,
          shownSlot.revision,
          shownAsset.name,
          shownAsset.notes,
          shownAsset.revision,
        ),
        (
          renamedSlot.name,
          renamedSlot.revision,
          changedAsset.name,
          changedAsset.notes,
          changedAsset.revision,
        ),
      );
    },
  );

  testWidgets(
    'keeps invalid and duplicate drafts and opens the existing slot',
    (tester) async {
      final asset = f.asset('Hull');
      final slot = f.slot(asset, 'A Slot');
      await f.mount(tester);
      await tester.runAsync(() => f.captures.select(asset));
      await tester.pump();
      await tester.tap(_action('new-slot'));
      await tester.pump();
      await _submit(tester);
      expect(f.probe.creates, 0);
      await tester.enterText(find.byKey(_name), List.filled(201, 'x').join());
      await _submit(tester);
      expect(f.probe.creates, 0);
      await tester.enterText(find.byKey(_name), 'a   slot');
      await _submit(tester);
      expect(f.probe.creates, 1);
      expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        'a   slot',
      );
      expect(f.writer.listSlots(asset.id).items.single.id, slot.id);
      await tester.runAsync(() => tester.tap(find.byKey(_duplicate)));
      await tester.pump();
      expect(f.captures.destination?.slot?.id, slot.id);
    },
  );

  testWidgets('refreshes an unknown create before another explicit submit', (
    tester,
  ) async {
    await f.mount(tester);
    await tester.tap(_action('new-asset'));
    await tester.pump();
    await tester.enterText(find.byKey(_name), 'May exist');
    f.probe.loseCreate = true;
    await _submit(tester);
    expect(f.session.available, isFalse);
    expect(
      f.writer.listAssets(projectId: f.project.id).items.single.name,
      'May exist',
    );
    expect(f.probe.creates, 1);
    final gate = _Gate();
    f.probe.holdAssets = gate;
    await tester.runAsync(f.session.open);
    await tester.pump();
    expect(gate.entered.isCompleted, isTrue);
    await _submit(tester);
    expect(f.probe.creates, 1);
    await tester.runAsync(() async {
      gate.release.complete();
      await f.captures.refresh();
    });
    await tester.pump();
    expect(
      tester
          .widget<EditableText>(
            find.descendant(
              of: find.byKey(_name),
              matching: find.byType(EditableText),
            ),
          )
          .controller
          .text,
      'May exist',
    );
    final id = f.writer.listAssets(projectId: f.project.id).items.single.id;
    expect(find.byKey(ValueKey('overview-row-$id')), findsOneWidget);
    expect(f.probe.creates, 1);
  });
}

Future<void> _submit(WidgetTester tester) async {
  await tester.runAsync(() => tester.tap(find.byKey(_save)));
  await tester.pump();
  await tester.pump();
}

final class _Gate {
  final entered = Completer<void>();
  final release = Completer<void>();
}

final class _Probe {
  _Gate? holdAssets;
  _Gate? holdGrid;
  bool failAssets = false;
  bool loseCreate = false;
  int creates = 0;
}

final class _Fixture {
  _Fixture(this.root, this.writer, this.project, this.session, this.probe);
  final Directory root;
  final AssetWeave writer;
  final ProjectRecord project;
  final CatalogSession session;
  final _Probe probe;
  CaptureWorkbench get captures => session.captureWorkbench;

  static Future<_Fixture> open() async {
    final root = await Directory.systemTemp.createTemp('assetweave-overview-');
    final ref = LibraryRef(root.uri.resolve('library').toFilePath());
    final now = DateTime.utc(2026, 12, 9);
    final writer = await AssetWeave.open(
      ref,
      channel: Channel.app,
      clock: () => now,
    );
    final project = writer.createProject(CreateProjectInput(name: 'Harbor'));
    final probe = _Probe();
    final session = CatalogSession(
      connect: () async =>
          _ProbeHost(await LocalCoreHost.open(ref, clock: () => now), probe),
      clock: () => now,
      schedule: ManualTicks().schedule,
    );
    addTearDown(() async {
      await session.close();
      session.dispose();
      writer.close();
      await root.delete(recursive: true);
    });
    return _Fixture(root, writer, project, session, probe);
  }

  AssetRecord asset(String name) =>
      writer.createAsset(project.id, CreateCatalogInput(name: name));
  SlotRecord slot(AssetRecord asset, String name) =>
      writer.createSlot(asset.id, CreateCatalogInput(name: name));

  Future<void> mount(WidgetTester tester, {bool select = true}) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
    await tester.runAsync(() async {
      await session.open();
      if (select) {
        session.select(project);
        await captures.refresh();
      }
    });
    await tester.pumpWidget(AssetWeaveApp(session: session, setTitle: (_) {}));
    await tester.pump();
  }
}

final class _ProbeHost extends Fake implements CoreHost {
  _ProbeHost(this.host, this.probe);
  final LocalCoreHost host;
  final _Probe probe;

  @override
  Future<T> workspace<T>(WorkspaceCommand<T> command) async {
    if (command is CreateWorkspaceAsset || command is CreateWorkspaceSlot) {
      probe.creates++;
      if (probe.loseCreate) {
        probe.loseCreate = false;
        await host.workspace(command);
        throw const CoreHostLost();
      }
    }
    return host.workspace(command);
  }

  @override
  Future<QueryPage<AssetRecord>> assets(
    String projectId,
    PageInput input,
  ) async {
    if (probe.holdAssets case final gate?) {
      probe.holdAssets = null;
      gate.entered.complete();
      await gate.release.future;
    }
    if (probe.failAssets) throw const CoreBusy();
    return host.assets(projectId, input);
  }

  @override
  Future<QueryPage<SlotRecord>> slots(String assetId, PageInput input) =>
      host.slots(assetId, input);
  @override
  Future<QueryPage<ArtifactSummary>> artworks(
    String assetId,
    PageInput input, {
    bool includeHidden = false,
  }) => host.artworks(assetId, input, includeHidden: includeHidden);
  @override
  Future<Set<String>> agentArtworksCreatedAfter(
    int watermark,
    List<String> ids,
  ) => host.agentArtworksCreatedAfter(watermark, ids);
  @override
  Future<T> media<T>(MediaCommand<T> command) async {
    if (probe.holdGrid case final gate? when command is ReadGrid) {
      probe.holdGrid = null;
      gate.entered.complete();
      await gate.release.future;
    }
    return host.media(command);
  }

  @override
  Future<T> decision<T>(DecisionCommand<T> command) => host.decision(command);
  @override
  String get path => host.path;
  @override
  Future<ProjectWindow> window(int depth, String? selectedId) =>
      host.window(depth, selectedId);
  @override
  Future<RecoveryCounts> reconcileContent() => host.reconcileContent();
  @override
  Future<int?> poll() => host.poll();
  @override
  Future<void> close() => host.close();
}
