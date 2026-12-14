import 'dart:io';

import 'package:assetweave_app/src/catalog_session.dart';
import 'package:assetweave_app/src/core_host.dart';
import 'package:assetweave_app/src/decision_commands.dart';
import 'package:assetweave_app/src/preferences.dart';
import 'package:assetweave_app/src/stage.dart';
import 'package:assetweave_app/src/workbench.dart';
import 'package:assetweave_app/src/workspace_commands.dart';
import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'session_test.dart' show ManualTicks, project;

const _name = ValueKey('project-name');
const _notes = ValueKey('project-notes');
const _theme = ValueKey('theme-menu');
const _inspector = ValueKey('inspector');
const _projectScroll = ValueKey('project-scroll');

void main() {
  testWidgets('sizes panes at 1279, 1280, 1679 and 1680', (tester) async {
    await _mount(tester, width: 1279);
    expect(tester.getSize(find.byKey(const ValueKey('navigation'))).width, 240);
    expect(find.byKey(_inspector), findsNothing);
    for (final (width, nav, inspector) in [
      (1280, 256, 304),
      (1679, 256, 304),
      (1680, 272, 360),
    ]) {
      tester.view.physicalSize = Size(width.toDouble(), 700);
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byKey(const ValueKey('navigation'))).width,
        nav,
      );
      expect(tester.getSize(find.byKey(_inspector)).width, inspector);
    }
  });

  testWidgets('closes compact inspector and restores focus', (tester) async {
    await _mount(tester, width: 1024);
    await _chord(tester, LogicalKeyboardKey.keyI);
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byKey(_inspector)).width, 320);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(_inspector), findsNothing);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Inspector toggle');
  });

  testWidgets('opens project details as plain text and sets the title', (
    tester,
  ) async {
    final record = ProjectRecord(
      id: project('a', 1).id,
      name: '<em>Sky</em>',
      notes: '<b>literal notes</b>',
      revision: 1,
      createdAt: '2026-12-04T09:00:00.000Z',
      updatedAt: '2026-12-04T09:00:00.000Z',
    );
    final fixture = await _mount(tester, rows: [record]);
    await tester.tap(find.text('<em>Sky</em>').first);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(ValueKey('project-content-${record.id}')),
        matching: find.text('<b>literal notes</b>'),
      ),
      findsOneWidget,
    );
    expect(fixture.titles.last, '<em>Sky</em> – AssetWeave');
  });

  testWidgets('follows theme until a stage backdrop is picked', (tester) async {
    final fixture = await _mount(tester);
    Future<void> theme(ThemeChoice value) async {
      await tester.runAsync(() => fixture.session.chooseTheme(value));
      await tester.pumpAndSettle();
    }

    StageBackdrop preview() => tester
        .widget<StageSurface>(find.byKey(const ValueKey('inspector-stage')))
        .backdrop;
    await theme(ThemeChoice.dark);
    expect(preview(), StageBackdrop.darkChecker);
    await theme(ThemeChoice.light);
    expect(preview(), StageBackdrop.lightChecker);
    await tester.runAsync(
      () => fixture.session.chooseBackdrop(StageBackdrop.black),
    );
    await theme(ThemeChoice.dark);
    expect(preview(), StageBackdrop.black);
  });

  testWidgets('keeps a toolbar choice made before settings load', (
    tester,
  ) async {
    final fixture = await _mount(
      tester,
      open: false,
      settings: '{"theme":"light","stageBackdrop":"white"}',
    );
    await tester.tap(find.byKey(_theme));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(fixture.session.theme, ThemeChoice.dark);
    await tester.runAsync(fixture.session.open);
    await tester.pumpAndSettle();
    expect(fixture.session.theme, ThemeChoice.dark);
    expect(fixture.session.backdrop, StageBackdrop.white);
    final saved = await tester.runAsync(() async {
      await fixture.session.close();
      return LibraryPreferences.read(fixture.host.path);
    });
    expect(saved?.theme, ThemeChoice.dark);
    expect(saved?.backdrop, StageBackdrop.white);
  });

  testWidgets('navigates the catalog by keyboard', (tester) async {
    final fixture = await _mount(
      tester,
      rows: [project('Alpha', 1), project('Zulu', 2)],
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.f6);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(fixture.session.selected?.name, 'Alpha');
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pump();
    expect(fixture.session.selected?.name, 'Zulu');
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pump();
    expect(fixture.session.selected?.name, 'Alpha');
  });

  testWidgets('shows the load alert rather than an empty catalog', (
    tester,
  ) async {
    await _mount(tester, unavailable: true);
    expect(find.text('The library isn’t available'), findsOneWidget);
    expect(find.text('Check again'), findsOneWidget);
    expect(find.text('No projects yet'), findsNothing);
  });

  testWidgets(
    'explains how to recover invalid settings without replacing them',
    (tester) async {
      final fixture = await _mount(tester, settings: '{');
      expect(find.text('Library settings'), findsOneWidget);
      expect(
        find.textContaining(
          'Restore a valid settings.json, then reopen AssetWeave.',
        ),
        findsOneWidget,
      );
      expect(
        await tester.runAsync(
          () => File.fromUri(
            Directory(fixture.host.path).uri.resolve('settings.json'),
          ).readAsString(),
        ),
        '{',
      );
    },
  );

  testWidgets('creates from the keyboard and announces the selected project', (
    tester,
  ) async {
    final fixture = await _mount(tester);
    await _chord(tester, LogicalKeyboardKey.keyN);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(_name), '  New game  ');
    await tester.enterText(find.byKey(_notes), '  Keep spaces.  ');
    await _chord(tester, LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byKey(_name), findsNothing);
    expect(fixture.session.selected?.name, 'New game');
    expect(fixture.session.selected?.notes, '  Keep spaces.  ');
    expect(find.bySemanticsLabel('Project New game created.'), findsOneWidget);
  });

  testWidgets('validates UTF-16 limits and retains the draft on a busy save', (
    tester,
  ) async {
    final fixture = await _mount(tester);
    await _chord(tester, LogicalKeyboardKey.keyN);
    await tester.pumpAndSettle();
    await _chord(tester, LogicalKeyboardKey.enter);
    await tester.pump();
    expect(find.text('Enter a project name.'), findsOneWidget);
    await tester.enterText(find.byKey(_name), '⚓' * 201);
    await tester.enterText(find.byKey(_notes), 'x' * 16385);
    await _chord(tester, LogicalKeyboardKey.enter);
    await tester.pump();
    expect(find.textContaining('Use 200 characters or fewer.'), findsOneWidget);
    expect(
      find.textContaining('Notes can be up to 16,384 characters.'),
      findsOneWidget,
    );
    expect(fixture.host.saves, 0);
    fixture.host.writeFailure = const CoreBusy();
    await tester.enterText(find.byKey(_name), 'Keep draft');
    await tester.enterText(find.byKey(_notes), '  Do not trim.  ');
    await _chord(tester, LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text("The project wasn't created."), findsOneWidget);
    expect(find.text('Keep draft'), findsOneWidget);
    expect(find.text('  Do not trim.  '), findsOneWidget);
    expect(fixture.host.saves, 1);
  });

  testWidgets('warns when a save outcome is unknown without retrying', (
    tester,
  ) async {
    final fixture = await _mount(tester);
    fixture.host.writeFailure = const CoreHostLost();
    await _chord(tester, LogicalKeyboardKey.keyN);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(_name), 'Check this');
    await _chord(tester, LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(
      find.text(
        'The project may have been created. Check the list before saving again.',
      ),
      findsOneWidget,
    );
    expect(find.text('Check this'), findsOneWidget);
    expect(fixture.host.saves, 1);
  });

  testWidgets(
    'inserts an external project above the viewport without stealing selection',
    (tester) async {
      final rows = [
        for (var index = 0; index < 35; index++)
          project('Project ${index.toString().padLeft(2, '0')}', index + 1),
      ];
      final fixture = await _mount(tester, rows: rows);
      await tester.tap(find.text('Project 00'));
      await tester.pumpAndSettle();
      await tester.drag(find.byKey(_projectScroll), const Offset(0, -580));
      await tester.pumpAndSettle();
      final arrival = project('Aardvark', 50);
      fixture.host.rows = [arrival, ...rows];
      fixture.host.arrival = arrival.id;
      await fixture.ticks.fire(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(fixture.session.selected?.id, rows.first.id);
      expect(
        find.bySemanticsLabel('Project Aardvark was added.'),
        findsOneWidget,
      );
      await tester.tap(find.text('1 new project above'));
      await tester.pumpAndSettle();
      expect(find.text('Aardvark'), findsOneWidget);
      expect(find.text('New'), findsOneWidget);
    },
  );

  testWidgets('responds to the first arrival without opening it', (
    tester,
  ) async {
    final fixture = await _mount(tester);
    expect(find.text('No projects yet'), findsOneWidget);
    final first = project('First from another process', 1);
    fixture.host.rows = [first];
    fixture.host.arrival = first.id;
    await fixture.ticks.fire(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('Pick a project'), findsOneWidget);
    expect(fixture.session.selected, isNull);
  });
}

Future<void> _chord(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
}

Future<
  ({
    CatalogSession session,
    _WorkbenchHost host,
    ManualTicks ticks,
    List<String> titles,
  })
>
_mount(
  WidgetTester tester, {
  double width = 1440,
  List<ProjectRecord> rows = const [],
  bool open = true,
  bool unavailable = false,
  String? settings,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 700);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final folder = (await tester.runAsync(() async {
    final directory = await Directory.systemTemp.createTemp(
      'assetweave-widget-',
    );
    if (settings != null) {
      await File.fromUri(directory.uri.resolve('settings.json'))
          .writeAsString(settings);
    }
    return directory;
  }))!;
  final host = _WorkbenchHost(folder.path, rows);
  final ticks = ManualTicks();
  final titles = <String>[];
  final session = CatalogSession(
    connect: () async {
      if (unavailable) {
        throw const AssetWeaveError.unavailable('The library is unavailable.');
      }
      return host;
    },
    clock: () => DateTime.utc(2026, 12, 4, 9),
    schedule: ticks.schedule,
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() async {
      await session.close();
      session.dispose();
      await folder.delete(recursive: true);
    });
  });
  if (open) await tester.runAsync(session.open);
  await tester.pumpWidget(
    AssetWeaveApp(session: session, setTitle: titles.add),
  );
  await tester.pumpAndSettle();
  return (session: session, host: host, ticks: ticks, titles: titles);
}

final class _WorkbenchHost extends Fake implements CoreHost {
  _WorkbenchHost(this.path, this.rows);
  @override
  final String path;
  List<ProjectRecord> rows;
  String? arrival;
  bool _polled = false;
  int saves = 0;
  Exception? writeFailure;

  @override
  Future<RecoveryCounts> reconcileContent() async => const RecoveryCounts();

  @override
  Future<QueryPage<AssetRecord>> assets(
    String projectId,
    PageInput input,
  ) async => const QueryPage.empty(watermark: 0);

  @override
  Future<T> workspace<T>(WorkspaceCommand<T> command) async =>
      switch (command) {
        ReadProjectOverview() =>
          (assetCount: 0, assets: const <String, ProjectAssetOverview>{}) as T,
        _ => super.noSuchMethod(Invocation.method(#workspace, [command])) as T,
      };

  @override
  Future<T> decision<T>(DecisionCommand<T> command) async => switch (command) {
    ReadProjectExportSummary() => const ProjectExportSummary(
      watermark: 0,
      attentionCount: 0,
      assets: {},
    ) as T,
    _ => super.noSuchMethod(Invocation.method(#decision, [command])) as T,
  };

  @override
  Future<ProjectWindow> window(int depth, String? selectedId) async =>
      ProjectWindow(
        rows,
        null,
        _polled ? 1 : 0,
        rows.where((row) => row.id == selectedId).firstOrNull,
      );
  @override
  Future<ProjectWindow> page(String cursor) => throw StateError('No next page');
  @override
  Future<Set<String>> projectsCreatedAfter(
    int watermark,
    List<String> ids,
  ) async => {if (watermark == 0 && ids.contains(arrival)) arrival!};
  @override
  Future<ProjectRecord> create(CreateProjectInput input) async {
    saves++;
    if (writeFailure case final error?) throw error;
    final record = project(input.name, 99);
    return ProjectRecord(
      id: record.id,
      name: record.name,
      notes: input.notes,
      revision: 1,
      createdAt: record.createdAt,
      updatedAt: record.updatedAt,
    );
  }

  @override
  Future<int?> poll() async {
    if (_polled || arrival == null) return null;
    _polled = true;
    return 1;
  }

  @override
  Future<void> close() async {}
}
