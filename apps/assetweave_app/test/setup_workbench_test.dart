import 'dart:io';

import 'package:assetweave_app/src/setup_draft.dart';
import 'package:assetweave_app/src/setup_startup.dart';
import 'package:assetweave_app/src/setup_wizard.dart';
import 'package:assetweave_app/src/workbench.dart';
import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show FocusManager;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory root;
  late String library;
  late String pointer;
  late DesktopSetup desktop;
  late bool quit;
  final at = DateTime.utc(2026, 12, 8);
  DateTime clock() => at;

  Future<void> start(WidgetTester tester) async {
    root = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('assetweave-ui-'),
    ))!;
    library = p.join(root.path, 'library');
    pointer = p.join(root.path, 'pointer', 'library.json');
    final previews = (await tester.runAsync(() => previewLibrary(library)))!;
    desktop = DesktopSetup(
      paths: PlatformPaths(defaultLibrary: library, bootstrapPointer: pointer),
      environment: const {},
      executablePath: p.join(root.path, 'assetweave-mcp.exe'),
      clock: clock,
      schedule: (_, _) => () {},
      onFocus: () {},
      onCoordinationFault: () => fail('Unexpected coordination fault.'),
      onCoordinationLost: () => fail('Unexpected loss of coordination.'),
      preview: (_) async => previews,
    );
    quit = false;
    addTearDown(() async {
      await desktop.close();
      desktop.dispose();
      await root.delete(recursive: true);
    });
    await tester.runAsync(desktop.start);
    await tester.binding.setSurfaceSize(const Size(960, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      AssetWeaveApp.desktop(
        setup: desktop,
        setTitle: (_) {},
        onQuit: () => quit = true,
      ),
    );
  }

  testWidgets('quits or cancels an unapplied draft without writes', (
    tester,
  ) async {
    await start(tester);
    await tester.tap(find.text('Quit setup'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Nothing has been saved yet. Setup starts again next time you open AssetWeave.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Quit setup').last);
    await tester.pumpAndSettle();
    expect(quit, isTrue);
    expect(File(pointer).existsSync(), isFalse);
    expect(Directory(library).existsSync(), isFalse);
  });

  testWidgets('navigates the visited rail and three regions by keyboard', (
    tester,
  ) async {
    await start(tester);
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    expect(find.text('Where should the library live?'), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.f6);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('Start'), findsOneWidget);
    expect(find.byType(SetupWizard), findsOneWidget);
  });

  testWidgets('keeps the blocked primary and quit confirmation accessible', (
    tester,
  ) async {
    await start(tester);
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Another folder'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('setup-primary')));
    await tester.pumpAndSettle();
    expect(
      find.text('Choose a folder that passes the checks first.'),
      findsOneWidget,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Keep going'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Keep going'), findsNothing);
    expect(quit, isFalse);
    expect(File(pointer).existsSync(), isFalse);
  });

  testWidgets(
    'opens the linked project with its heading focused and configured clients',
    (tester) async {
      await start(tester);
      final game = (await tester.runAsync(() async {
        await File(desktop.executablePath).create();
        final game = await Directory(p.join(root.path, 'Harbor')).create();
        await File(p.join(game.path, 'project.godot')).writeAsString(
          'config_version=5\n\n[application]\nconfig/name="Harbor"\n',
        );
        await desktop.acceptLibrary(library, await previewLibrary(library));
        desktop.draft!
          ..gameFolder = game.path
          ..projectName = 'Harbor';
        await desktop.advance(SetupStep.finish);
        await desktop.finish();
        return game;
      }))!;
      await tester.pumpAndSettle();
      expect(find.text('Before you start an agent'), findsOneWidget);
      expect(find.text('Claude Code'), findsWidgets);
      await tester.runAsync(desktop.openWorkbench);
      await tester.pumpAndSettle();
      expect(find.text('Godot · Harbor · connected'), findsOneWidget);
      expect(
        find.text('Harbor is connected. Selected art goes to res://art/.'),
        findsOneWidget,
      );
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'Project heading');
      final configured = File(p.join(game.path, '.mcp.json'));
      expect(
        configured.readAsStringSync(),
        contains(desktop.catalog!.selected!.id),
      );
    },
  );

  testWidgets(
    'opens Game project from an unlinked chip and discards its draft',
    (tester) async {
      await start(tester);
      await tester.runAsync(() async {
        await desktop.acceptLibrary(library, await previewLibrary(library));
        await desktop.advance(SetupStep.finish);
        await desktop.finish();
        await desktop.openWorkbench();
      });
      await tester.pumpAndSettle();
      final before = File(pointer).readAsStringSync();
      await tester.tap(find.text('Connect a game project'));
      await tester.pumpAndSettle();
      expect(find.text('Which game is this art for?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard changes'));
      await tester.pumpAndSettle();
      expect(find.text('No projects yet'), findsOneWidget);
      expect(File(pointer).readAsStringSync(), before);
    },
  );
}
