import 'dart:async';
import 'dart:io';

import 'package:assetweave_app/src/controls.dart' show AwButton;
import 'package:assetweave_app/src/setup_actions.dart';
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

  Future<void> start(
    WidgetTester tester, {
    bool override = false,
    Future<String?> Function(String?) pickFolder = chooseSetupFolder,
  }) async {
    root = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('assetweave-ui-'),
    ))!;
    library = p.join(root.path, 'library');
    pointer = p.join(root.path, 'pointer', 'library.json');
    final previews = (await tester.runAsync(() => previewLibrary(library)))!;
    desktop = DesktopSetup(
      paths: PlatformPaths(defaultLibrary: library, bootstrapPointer: pointer),
      environment: override ? {'ASSETWEAVE_DATA_DIR': library} : const {},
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
        pickFolder: pickFolder,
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

  testWidgets('shows how to recover an unavailable override', (tester) async {
    await start(tester, override: true);
    expect(find.text('The library isn’t available'), findsOneWidget);
    expect(
      find.textContaining('Clear or change ASSETWEAVE_DATA_DIR'),
      findsOneWidget,
    );
    await tester.tap(find.text('Run setup'));
    await tester.pumpAndSettle();
    expect(find.text('Folder from ASSETWEAVE_DATA_DIR'), findsOneWidget);
    expect(find.textContaining(library), findsWidgets);
    expect(find.text('Another folder'), findsNothing);
    expect(
      find.textContaining('override folder does not exist'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('setup-primary')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('setup-blocked-reason')), findsOneWidget);
    expect(Directory(library).existsSync(), isFalse);
    expect(File(pointer).existsSync(), isFalse);
  });

  testWidgets(
    'only uses a checked local game folder as the Export picker start',
    (tester) async {
      late Completer<String?> received;
      await start(
        tester,
        pickFolder: (folder) async {
          received.complete(folder);
          return null;
        },
      );
      final game = (await tester.runAsync(() async {
        await desktop.acceptLibrary(library, await previewLibrary(library));
        await desktop.advance(SetupStep.export);
        return Directory(p.join(root.path, 'Harbor')).create();
      }))!;
      await tester.pumpAndSettle();
      expect(find.text('Where should exported art go?'), findsOneWidget);
      final canonical = game.resolveSymbolicLinksSync();
      for (final (saved, expected) in [
        (canonical, canonical),
        (r'\\?\' + canonical, null),
      ]) {
        desktop.draft!.gameFolder = saved;
        await tester.runAsync(() async {
          received = Completer<String?>();
          final choose = tester.widget<AwButton>(
            find.ancestor(
              of: find.text('Choose folder…'),
              matching: find.byType(AwButton),
            ),
          );
          expect(choose.onPressed, isNotNull);
          choose.onPressed!();
          expect(await received.future, expected);
        });
        await tester.pumpAndSettle();
      }
    },
  );

  testWidgets('Discard confirms that previously saved work stays', (
    tester,
  ) async {
    await start(tester);
    await tester.runAsync(() async {
      await desktop.acceptLibrary(library, await previewLibrary(library));
      await desktop.advance(SetupStep.finish);
      await desktop.finish();
      await desktop.openWorkbench();
      final session = desktop.catalog!;
      final owner = await session.create(
        CreateProjectInput(name: 'Link owner'),
      );
      final folder = await Directory(p.join(root.path, 'game')).create();
      await session.setup(
        SetupAction.saveLink(owner.id, folder.path, 'art', null),
      );
      await desktop.openWizard(step: SetupStep.game);
      desktop.draft!
        ..gameFolder = folder.path
        ..createProject = true
        ..projectName = 'New project'
        ..projectId = null
        ..expectedRevision = null;
      await desktop.advance(SetupStep.finish);
      await expectLater(desktop.finish(), throwsA(isA<AssetWeaveError>()));
      await desktop.startOver();
    });
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Unapplied choices will be discarded. Previously saved work stays in place.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Nothing you changed'), findsNothing);
    expect(find.textContaining('Your current setup stays'), findsNothing);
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
