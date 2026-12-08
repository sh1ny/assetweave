import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:assetweave_app/src/catalog_session.dart';
import 'package:assetweave_app/src/core_host.dart';
import 'package:assetweave_app/src/setup_actions.dart';
import 'package:assetweave_app/src/setup_draft.dart';
import 'package:assetweave_app/src/setup_startup.dart';
import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory root;
  late String fallback;
  late String pointer;
  late String executable;
  final at = DateTime.utc(2026, 12, 8);
  DateTime clock() => at;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('assetweave-setup-');
    addTearDown(() => root.delete(recursive: true));
    root = Directory(await root.resolveSymbolicLinks());
    fallback = p.join(root.path, 'default');
    pointer = p.join(root.path, 'config', 'library.json');
    executable = (await File(
      p.join(root.path, 'assetweave-mcp.exe'),
    ).create()).path;
  });

  DesktopSetup startup({
    Map<String, String> environment = const {},
    Future<void> Function(String, String)? publish,
  }) {
    final setup = DesktopSetup(
      paths: PlatformPaths(defaultLibrary: fallback, bootstrapPointer: pointer),
      environment: environment,
      executablePath: executable,
      clock: clock,
      schedule: (_, _) => () {},
      onFocus: () {},
      onCoordinationFault: () => fail('Unexpected coordination fault.'),
      onCoordinationLost: () => fail('Unexpected loss of coordination.'),
      publish: publish ?? publishLibraryPointer,
    );
    addTearDown(() async {
      await setup.close();
      setup.dispose();
    });
    return setup;
  }

  Future<String> create(String path, [String? projectName]) async {
    final core = await AssetWeave.open(
      LibraryRef(path),
      channel: Channel.app,
      clock: clock,
    );
    try {
      if (projectName != null) {
        core.createProject(CreateProjectInput(name: projectName));
      }
      return core.location.path;
    } finally {
      core.close();
    }
  }

  String readPointer() =>
      (jsonDecode(File(pointer).readAsStringSync())
              as Map<String, Object?>)['library']!
          as String;

  Future<void> waitForCheck(CatalogSession catalog) async {
    if (catalog.libraryCheck != LibraryCheck.checking) return;
    final done = Completer<void>();
    void changed() {
      if (catalog.libraryCheck != LibraryCheck.checking && !done.isCompleted) {
        done.complete();
      }
    }

    catalog.addListener(changed);
    try {
      await done.future;
    } finally {
      catalog.removeListener(changed);
    }
  }

  test('refuses the bootstrap pointer and bundled launcher under a redirected parent', () async {
    final target = await Directory(p.join(root.path, 'outside')).create();
    final existing = File(p.join(target.path, 'library.json'));
    final original = jsonEncode({'library': fallback});
    await existing.writeAsString(original);
    await File(p.join(target.path, 'assetweave-mcp.exe')).create();
    final alias = Directory(p.dirname(pointer));
    final link = await Process.run('cmd.exe', [
      '/d',
      '/c',
      'mklink',
      '/J',
      alias.path,
      target.path,
    ]);
    expect(link.exitCode, 0, reason: '${link.stderr}');
    addTearDown(() => alias.delete());

    final paths = PlatformPaths(
      bootstrapPointer: pointer,
      defaultLibrary: fallback,
    );
    expect(
      () => LibraryRef.resolve(paths: paths, environment: const {}),
      throwsA(isA<AssetWeaveError>()),
    );
    await expectLater(
      publishLibraryPointer(pointer, p.join(root.path, 'other')),
      throwsA(isA<FileSystemException>()),
    );
    expect(await existing.readAsString(), original);
    expect(
      await usableMcpExecutable(p.join(alias.path, 'assetweave-mcp.exe')),
      isFalse,
    );
    expect(await target.list(followLinks: false).length, 2);
  });

  test(
    'does not open a catalog or write a pointer before acceptance',
    () async {
      final setup = startup();
      expect(await setup.start(), isTrue);
      expect(setup.draft?.step, SetupStep.welcome);
      expect(setup.catalog, isNull);
      final preview = await previewLibrary(fallback);
      expect(preview.kind, LibraryPreviewKind.newLibrary);
      expect(await Directory(fallback).exists(), isFalse);
      expect(await File(pointer).exists(), isFalse);

      await setup.acceptLibrary(fallback, preview);
      expect(readPointer(), setup.catalog!.libraryPath);
      expect(setup.catalog!.preferences?.setup?.step, SetupStep.game);
      await setup.close();

      final reopened = startup();
      expect(await reopened.start(), isTrue);
      expect(reopened.draft?.step, SetupStep.game);
      expect(reopened.resumed, isTrue);
    },
  );

  test(
    'leaves the old pointer and retries adoption after a failed publish',
    () async {
      final current = await create(fallback, 'Old library');
      await publishLibraryPointer(pointer, current);
      var failNext = true;
      final setup = startup(
        publish: (pointer, path) async {
          if (failNext) {
            failNext = false;
            throw const FileSystemException('simulated publish failure');
          }
          await publishLibraryPointer(pointer, path);
        },
      );
      await setup.start();
      final original = setup.catalog;
      await setup.openWizard();
      final next = p.join(root.path, 'candidate');
      await expectLater(
        setup.acceptLibrary(next, await previewLibrary(next)),
        throwsA(isA<AssetWeaveError>()),
      );
      expect(setup.catalog, same(original));
      expect(readPointer(), current);
      expect(setup.draft?.firstRun, isFalse);
      final retry = await previewLibrary(next);
      expect(retry.kind, LibraryPreviewKind.existing);
      await setup.acceptLibrary(next, retry);
      expect(readPointer(), next);
      expect(setup.catalog, isNot(same(original)));
      expect(setup.draft?.step, SetupStep.game);
    },
  );

  test('swaps sessions without carrying old drafts or notices', () async {
    final originalFolder = await create(fallback, 'Old library');
    final other = await create(p.join(root.path, 'other'), 'Other library');
    final incomplete = p.join(originalFolder, 'staging', 'leftover');
    await Directory(incomplete).create(recursive: true);
    final setup = startup();
    await setup.start();
    final original = setup.catalog!;
    await waitForCheck(original);
    expect(original.libraryCheck, LibraryCheck.findings);
    expect(original.recoveryCounts?.incomplete, 1);
    original.select(original.projects.single);
    await setup.openWizard();
    setup.draft!.projectName = 'Unapplied edit';
    await setup.acceptLibrary(other, await previewLibrary(other));
    final chosen = setup.catalog!;
    await waitForCheck(chosen);
    expect(chosen, isNot(same(original)));
    expect(chosen.selected, isNull);
    expect(chosen.projects.single.name, 'Other library');
    expect(chosen.libraryCheck, LibraryCheck.clean);
    expect(setup.draft, isNull);
    expect(readPointer(), other);
  });

  test('keeps the current selection on ownership handoff', () async {
    final original = await create(fallback);
    final candidate = await create(p.join(root.path, 'held'));
    await publishLibraryPointer(pointer, original);
    final owner = startup(environment: {'ASSETWEAVE_DATA_DIR': candidate});
    await owner.start();
    final setup = startup();
    await setup.start();
    await setup.openWizard();
    final before = setup.catalog;
    await expectLater(
      setup.acceptLibrary(candidate, await previewLibrary(candidate)),
      throwsA(
        isA<AssetWeaveError>().having(
          (error) => error.message,
          'message',
          contains('another window'),
        ),
      ),
    );
    expect(setup.catalog, same(before));
    expect(readPointer(), original);
    expect(setup.draft, isNotNull);
  });

  test('opens a legacy or override library without a draft', () async {
    final legacy = await create(fallback, 'Legacy');
    final explicit = await create(p.join(root.path, 'explicit'), 'Explicit');
    final legacyOpen = startup();
    expect(await legacyOpen.start(), isTrue);
    expect(legacyOpen.catalog!.libraryPath, legacy);
    expect(legacyOpen.draft, isNull);
    final override = startup(environment: {'ASSETWEAVE_DATA_DIR': explicit});
    expect(await override.start(), isTrue);
    expect(override.catalog!.libraryPath, explicit);
    expect(override.draft, isNull);
    expect(await File(pointer).exists(), isFalse);
  });

  test('refuses a missing saved catalog without falling back', () async {
    final saved = p.join(root.path, 'missing');
    await publishLibraryPointer(pointer, saved);
    final setup = startup();
    await setup.start();
    expect(setup.draft, isNull);
    expect(
      setup.catalog!.loadError,
      contains('saved library catalog is missing'),
    );
    expect(setup.catalog!.libraryPath, saved);
    expect(await Directory(saved).exists(), isFalse);
    expect(await Directory(fallback).exists(), isFalse);
    await create(saved, 'Returned');
    await setup.checkAgain();
    expect(setup.catalog!.projects.single.name, 'Returned');
  });

  test('creates an override library only on explicit confirmation', () async {
    final chosen = p.join(root.path, 'override');
    final other = await create(fallback, 'Pointer project');
    await publishLibraryPointer(pointer, other);
    final folder = await Directory(chosen).create();
    final setup = startup(environment: {'ASSETWEAVE_DATA_DIR': chosen});
    await setup.start();
    await setup.checkAgain();
    expect(setup.catalog!.available, isFalse);
    expect(setup.catalog!.libraryPath, chosen);
    expect(await folder.list().toList(), isEmpty);
    await setup.openWizard(step: SetupStep.library);
    await expectLater(
      setup.acceptLibrary(other, await previewLibrary(other)),
      throwsA(isA<AssetWeaveError>()),
    );
    expect(readPointer(), other);
    await setup.acceptLibrary(chosen, await previewLibrary(chosen));
    expect(setup.draft?.firstRun, isTrue);
    expect(setup.draft?.step, SetupStep.game);
    expect(setup.catalog!.libraryPath, chosen);
    expect(readPointer(), other);
    await setup.advance(SetupStep.finish);
    await setup.finish();
    await setup.openWorkbench();
    await setup.openWizard(step: SetupStep.library);
    await expectLater(
      setup.acceptLibrary(other, await previewLibrary(other)),
      throwsA(isA<AssetWeaveError>()),
    );
    expect(setup.catalog!.libraryPath, chosen);
    expect(readPointer(), other);
    await setup.close();

    final reopened = startup(environment: {'ASSETWEAVE_DATA_DIR': chosen});
    await reopened.start();
    expect(reopened.catalog!.libraryPath, chosen);
    expect(reopened.draft, isNull);
  });

  test(
    'refuses a missing override directory before and after preview',
    () async {
      final chosen = p.join(root.path, 'override');
      final other = await create(fallback, 'Pointer project');
      await publishLibraryPointer(pointer, other);
      final folder = Directory(chosen);
      final setup = startup(environment: {'ASSETWEAVE_DATA_DIR': chosen});
      await setup.start();
      await setup.checkAgain();
      expect(setup.catalog!.available, isFalse);
      expect(await folder.exists(), isFalse);
      await setup.openWizard(step: SetupStep.library);
      await expectLater(
        setup.acceptLibrary(chosen, await previewLibrary(chosen)),
        throwsA(isA<AssetWeaveError>()),
      );
      await folder.create();
      final shown = await previewLibrary(chosen);
      await folder.delete();
      await expectLater(
        setup.acceptLibrary(chosen, shown),
        throwsA(isA<AssetWeaveError>()),
      );
      expect(await folder.exists(), isFalse);
      expect(readPointer(), other);
      await create(chosen, 'Override project');
      await setup.checkAgain();
      expect(setup.catalog!.projects.single.name, 'Override project');
      expect(readPointer(), other);
    },
  );

  test('reopens the selected library using its existing lease', () async {
    final chosen = await create(fallback, 'Selected project');
    await publishLibraryPointer(pointer, chosen);
    final setup = startup(
      publish: (_, _) async => fail('Unexpected pointer write.'),
    );
    await setup.start();
    final session = setup.catalog!;
    final selected = session.projects.single;
    session.select(selected);
    await expectLater(
      session.withHost<void>((_) async => throw const CoreHostLost()),
      throwsA(isA<CoreHostLost>()),
    );
    expect(session.available, isFalse);
    expect(session.libraryPath, chosen);
    expect(session.lastOpened, at);
    expect(session.selected?.id, selected.id);
    await setup.openWizard(step: SetupStep.library);
    await setup.acceptLibrary(chosen, await previewLibrary(chosen));
    expect(setup.catalog, same(session));
    expect(session.available, isTrue);
    expect(session.selected?.id, selected.id);
    expect(setup.draft, isNull);
  });

  test('does not resume a discarded rerun after Start over', () async {
    final chosen = await create(fallback, 'Link owner');
    final game = await Directory(p.join(root.path, 'game')).create();
    final setup = startup();
    await setup.start();
    final session = setup.catalog!;
    await session.setup(
      SetupAction.saveLink(session.projects.single.id, game.path, 'art', null),
    );
    await setup.openWizard(step: SetupStep.game);
    setup.draft!
      ..gameFolder = game.path
      ..projectName = 'Committed project';
    await setup.advance(SetupStep.finish);
    await expectLater(setup.finish(), throwsA(isA<AssetWeaveError>()));
    final committed = setup.draft!.projectId;
    final settings = File(p.join(chosen, 'settings.json'));
    final finishBytes = await settings.readAsBytes();
    final savedSettings = await settings.rename('$chosen/settings-backup');
    await Directory(settings.path).create();
    await expectLater(setup.startOver(), throwsA(isA<FileSystemException>()));
    expect(setup.draft?.step, SetupStep.finish);
    await Directory(settings.path).delete();
    await savedSettings.rename(settings.path);
    expect(await settings.readAsBytes(), finishBytes);

    await setup.startOver();
    expect(setup.draft?.projectId, committed);
    final resetBytes = await settings.readAsBytes();
    setup.discard();
    expect(await settings.readAsBytes(), resetBytes);
    await setup.close();
    final reopened = startup();
    await reopened.start();
    expect(reopened.draft, isNull);
    expect(
      reopened.catalog!.projects.map((row) => row.id),
      contains(committed),
    );
  });

  test('refuses a switch while work is active', () async {
    final setup = startup();
    await setup.start();
    await setup.acceptLibrary(fallback, await previewLibrary(fallback));
    final next = p.join(root.path, 'next');
    final preview = await previewLibrary(next);
    await setup.advance(SetupStep.finish);
    final work = setup.finish();
    try {
      await expectLater(
        setup.acceptLibrary(next, preview),
        throwsA(isA<AssetWeaveError>()),
      );
      expect(await Directory(next).exists(), isFalse);
      expect(readPointer(), fallback);
    } finally {
      await work;
    }
    await setup.openWorkbench();
    expect(setup.catalog!.projects, isEmpty);
    expect(setup.draft, isNull);
  });

  test('prefills the selected project for a revision-checked relink', () async {
    final setup = startup();
    await create(fallback, 'Selected');
    await setup.start();
    final session = setup.catalog!;
    final project = session.projects.single;
    session.select(project);
    await setup.refreshConnection();
    expect(setup.connection, isNull);
    final original = (await Directory(
      p.join(root.path, 'original'),
    ).create()).path;
    final newGame = (await Directory(p.join(root.path, 'moved')).create()).path;
    final linked = await session.setup(
      SetupAction.saveLink(project.id, original, 'art', null),
    );
    await setup.refreshConnection();
    expect(setup.connection?.connected, isTrue);
    await Directory(original).delete();
    await setup.refreshConnection();
    expect(setup.connection?.connected, isFalse);
    expect(setup.connection?.link.id, linked.id);
    await setup.openWizard(step: SetupStep.game);
    expect(setup.draft?.projectId, project.id);
    expect(setup.draft?.gameFolder, original);
    expect(setup.draft?.expectedRevision, linked.revision);
    setup.draft!.gameFolder = newGame;
    await setup.advance(SetupStep.finish);
    await setup.finish();
    await setup.openWorkbench();
    expect(setup.connection?.connected, isTrue);
    expect(setup.connection?.link.gameFolder, newGame);
    expect(session.selected?.id, project.id);
  });
}
