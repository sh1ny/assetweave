import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'catalog_session.dart';
import 'core_host.dart';
import 'desktop_coordinator.dart';
import 'setup_actions.dart';
import 'setup_draft.dart';
import 'setup_finish.dart';
import 'setup_repair.dart';

Future<LibraryPreview> previewLibrary(String path) =>
    Isolate.run(() => LibraryRef(path).preview());

bool acceptsLibrary(LibraryPreview result) => switch (result.kind) {
  LibraryPreviewKind.newLibrary ||
  LibraryPreviewKind.existing ||
  LibraryPreviewKind.upgrade => true,
  _ => false,
};

Future<void> publishLibraryPointer(String path, String library) async {
  if (!p.isAbsolute(path) || p.isRootRelative(path)) {
    throw const FileSystemException(
      'The library pointer folder is unavailable.',
    );
  }
  final pointer = File(path);
  await pointer.parent.create(recursive: true);
  final stage = await pointer.parent.createTemp('.assetweave-pointer-');
  try {
    final replacement = File(p.join(stage.path, 'library.json'));
    await replacement.writeAsString(
      jsonEncode({'library': library}),
      flush: true,
    );
    await replacement.rename(pointer.path);
  } finally {
    await stage.delete(recursive: true);
  }
}

/// Owns the library lease and setup route, never the transient picker controls.
final class DesktopSetup extends ChangeNotifier {
  DesktopSetup({
    required this.paths,
    required this.environment,
    required this.executablePath,
    required this.onFocus,
    required this.onCoordinationFault,
    required this.onCoordinationLost,
    Clock? clock,
    this.schedule = scheduleTimer,
    this.publish = publishLibraryPointer,
    this.preview = previewLibrary,
  }) : _clock = clock ?? DateTime.now,
       _testClock = clock;

  final PlatformPaths paths;
  String? get libraryOverride => environment['ASSETWEAVE_DATA_DIR'];
  static const overrideSwitchHint =
      'Clear or change ASSETWEAVE_DATA_DIR, then reopen AssetWeave to choose a different library.';
  static const missingOverrideFolder =
      'The override folder does not exist. Create the folder first, then run setup again.';
  final Map<String, String> environment;
  final String executablePath;
  final FutureOr<void> Function() onFocus;
  final VoidCallback onCoordinationFault;
  final VoidCallback onCoordinationLost;
  final Schedule schedule;
  final Future<void> Function(String pointer, String library) publish;
  final Future<LibraryPreview> Function(String path) preview;
  final Clock _clock;
  final Clock? _testClock;

  CatalogSession? catalog;
  SetupDraft? draft;
  bool resumed = false;
  bool Function()? interceptClose;
  GameProjectStatus? connection;
  AgentRepair? agentRepair;
  String? setupNotice;
  int handoff = 0;
  String? workbenchError;

  _AttachedLibrary? _attached;
  String? _observedProject;
  int _statusGeneration = 0;
  Future<void>? _operation;
  Future<void>? _closingSession;
  bool _closing = false;
  bool _minimized = false;

  bool get busy => _operation != null;

  Future<bool> start() async {
    LibraryRef? ref;
    try {
      ref = await _resolve(paths, environment);
    } on AssetWeaveError catch (error) {
      final failed = CatalogSession(
        connect: () async => throw error,
        clock: _clock,
        schedule: schedule,
      );
      await failed.open();
      await _use(failed, null);
      return true;
    }
    if (ref == null) {
      draft = SetupDraft(firstRun: true);
      _notify();
      return true;
    }
    final constructed = _build(ref);
    await constructed.catalog.open();
    if (constructed.focusFailure case final error?) {
      await constructed.close();
      throw error;
    }
    if (constructed.forwarded) {
      await constructed.close();
      return false;
    }
    draft = constructed.catalog.preferences?.setup;
    resumed = draft != null;
    await _use(constructed.catalog, constructed);
    return true;
  }

  Future<void> checkAgain() => _work(() async {
    final current = catalog;
    if (_attached == null) {
      await start();
      return;
    }
    if (current == null || current.available) return;
    await _reopen(current);
  });

  Future<void> _reopen(CatalogSession current) async {
    await current.open();
    if (!current.available) return;
    draft = current.preferences?.setup;
    resumed = draft != null;
    _startChecks(current);
  }

  Future<void> openWizard({SetupStep step = SetupStep.welcome}) async {
    if (draft != null) return;
    try {
      await _work(() async {
        final current = catalog;
        if (current?.settingsError case final error?) {
          throw AssetWeaveError.unavailable(error);
        }
        final project = current?.selected;
        final linked = project == null || current?.available != true
            ? null
            : (await current!.setup(SetupAction.link(project.id)))?.link;
        final clients = linked == null
            ? null
            : await current!.setup(
                SetupAction.projectClients(linked.projectId),
              );
        draft = SetupDraft(
          firstRun: false,
          gameName: linked?.name,
          gameEngine: linked?.engine,
          step: step,
          furthest: step,
          createProject: project == null,
          projectId: project?.id,
          projectName: project?.name ?? '',
          gameFolder: linked?.gameFolder,
          expectedRevision: linked?.revision,
          exportRoot: linked?.exportRoot ?? 'art',
          clients: clients,
        );
        resumed = false;
        workbenchError = null;
      });
    } on Exception catch (error) {
      workbenchError = setupError(error);
      _notify();
    }
  }

  Future<void> acceptLibrary(String requested, LibraryPreview shown) =>
      _work(() async {
        final override = libraryOverride;
        if (override != null && !p.windows.equals(requested, override)) {
          throw const AssetWeaveError.unavailable(overrideSwitchHint);
        }
        if (!acceptsLibrary(shown)) {
          throw AssetWeaveError.unavailable(
            shown.reason ?? 'Choose a library folder that passes the checks.',
          );
        }
        final previewed = shown.location!.path;
        final actual = await preview(requested);
        if (!acceptsLibrary(actual)) {
          throw AssetWeaveError.unavailable(
            actual.reason ?? 'That library cannot be opened.',
          );
        }
        if (!p.windows.equals(previewed, actual.location!.path) ||
            shown.kind != actual.kind) {
          throw const AssetWeaveError.unavailable(
            'The folder changed after it was checked. Check it again before continuing.',
          );
        }
        final path = actual.location!.path;
        final previous = catalog;
        if (previous?.available == true &&
            p.windows.equals(previous!.libraryPath!, path)) {
          await advance(SetupStep.game);
          return;
        }
        final claimed = _attached?.claimedPath;
        if (previous != null &&
            claimed != null &&
            p.windows.equals(claimed, path)) {
          await _reopen(previous);
          if (!previous.available) {
            throw AssetWeaveError.unavailable(previous.loadError!);
          }
          return;
        }
        final pointer = override == null ? paths.bootstrapPointer : null;
        if (override == null && pointer == null) {
          throw const AssetWeaveError.unavailable(
            'The library pointer folder is unavailable.',
          );
        }
        final isNew = actual.kind == LibraryPreviewKind.newLibrary;
        if (isNew && override != null && !actual.directoryExists) {
          throw const AssetWeaveError.unavailable(missingOverrideFolder);
        }
        final candidate = _build(
          isNew
              ? LibraryRef(path, requireDirectory: override != null)
              : LibraryRef(path).requireCatalog(),
        );
        var adopted = false;
        try {
          await candidate.catalog.open();
          if (candidate.focusFailure case final error?) {
            throw AssetWeaveError.unavailable(error.message);
          }
          if (!candidate.catalog.available) {
            throw AssetWeaveError.unavailable(
              candidate.catalog.loadError ??
                  'AssetWeave could not open the library.',
            );
          }
          if (candidate.catalog.settingsError case final error?) {
            throw AssetWeaveError.unavailable(error);
          }
          final preferences = candidate.catalog.preferences!;
          final saved = preferences.setup;
          final next =
              saved ??
              (isNew || draft?.firstRun == true
                  ? SetupDraft(
                      firstRun: true,
                      step: SetupStep.game,
                      furthest: SetupStep.game,
                    )
                  : null);
          if (saved == null && next != null) await preferences.saveSetup(next);
          if (pointer != null) {
            await publish(pointer, candidate.catalog.libraryPath!);
          }
          draft = next;
          resumed = saved != null;
          adopted = true;
        } on FileSystemException {
          throw const AssetWeaveError.unavailable(
            'Could not save this library selection. The previous selection was not changed.',
          );
        } finally {
          if (!adopted) await candidate.close();
        }
        await _use(candidate.catalog, candidate);
      });

  Future<void> advance(SetupStep step) async {
    final choice = draft!;
    final stepBefore = choice.step;
    final furthestBefore = choice.furthest;
    choice.visit(step);
    try {
      await saveChoices();
    } on Exception {
      choice
        ..step = stepBefore
        ..furthest = furthestBefore;
      rethrow;
    }
    _notify();
  }

  Future<void> saveChoices() async {
    final choice = draft;
    if (choice?.firstRun == true) {
      await catalog?.preferences?.saveSetup(choice!);
    }
  }

  FinishSetup _finish(CatalogSession current) {
    final settings = current.preferences;
    if (settings == null) {
      throw const AssetWeaveError.unavailable(
        'A readable library settings file is required to finish setup.',
      );
    }
    return FinishSetup(
      run: current.setup,
      executablePath: executablePath,
      save: (snapshot) async {
        await settings.saveSetup(snapshot);
        _notify();
      },
    );
  }

  Future<void> finish() => _work(() => _finish(catalog!).apply(draft!));

  Future<void> startOver() => _work(() async {
    final current = catalog!;
    final choice = draft!;
    final reset = await _finish(current).startOver(choice);
    final preferences = current.preferences!;
    if (choice.firstRun) {
      await preferences.saveSetup(reset);
    } else if (preferences.setup != null) {
      await preferences.completeSetup();
    }
    draft = reset;
    resumed = false;
  });

  Future<void> openWorkbench() => _work(() async {
    final choice = draft!;
    final current = catalog!;
    final id = choice.gameFolder == null ? null : choice.projectId;
    final project = id == null
        ? null
        : await current.setup(SetupAction.project(id));
    await current.preferences!.completeSetup();
    current.selectFromSetup(project, created: choice.createProject);
    setupNotice = project == null
        ? 'You can connect a game project later in Settings.'
        : '${choice.gameName ?? project.name} is connected. Selected art goes to ${choice.displayExportRoot}.';
    handoff++;
    draft = null;
    resumed = false;
    await refreshConnection();
  });

  void discard() {
    if (busy) return;
    draft = null;
    resumed = false;
    _notify();
  }

  void dismissSetupNotice() {
    setupNotice = null;
    _notify();
  }

  void setMinimized(bool value) {
    _minimized = value;
    catalog?.setMinimized(value);
  }

  Future<void> refreshConnection() async {
    final session = catalog;
    final id = session?.selected?.id;
    final generation = ++_statusGeneration;
    if (id == null || session?.available != true) {
      _setConnection(null);
      return;
    }
    try {
      final status = await session!.setup(SetupAction.link(id));
      if (generation == _statusGeneration) _setConnection(status);
    } on Exception {
      if (generation == _statusGeneration) _setConnection(null);
    }
  }

  void _setConnection(GameProjectStatus? next) {
    if (connection?.link.id == next?.link.id &&
        connection?.link.revision == next?.link.revision &&
        connection?.connected == next?.connected) {
      return;
    }
    connection = next;
    _notify();
  }

  void _selectionChanged() {
    final id = catalog?.selected?.id;
    if (id == _observedProject) return;
    _observedProject = id;
    _setConnection(null);
    unawaited(refreshConnection());
  }

  _AttachedLibrary _build(LibraryRef ref) {
    late final _AttachedLibrary holder;
    holder = _AttachedLibrary(
      ref,
      start: () => DesktopCoordinator.start(
        ref: ref,
        fixedTime: _testClock?.call(),
        onFocus: onFocus,
        onFault: onCoordinationFault,
        onLost: () {
          if (identical(_attached, holder) && !_closing) onCoordinationLost();
        },
      ),
      clock: _clock,
      fixedTime: _testClock?.call(),
      schedule: schedule,
    );
    return holder;
  }

  Future<void> _use(CatalogSession next, _AttachedLibrary? attached) async {
    final old = catalog;
    final lease = _attached;
    final oldRepair = agentRepair;
    old?.removeListener(_selectionChanged);
    catalog = next;
    _attached = attached;
    _observedProject = null;
    _statusGeneration++;
    connection = null;
    setupNotice = null;
    workbenchError = null;
    agentRepair = null;
    next.addListener(_selectionChanged);
    next.setMinimized(_minimized);
    _startChecks(next);
    _notify();
    await oldRepair?.close();
    oldRepair?.dispose();
    try {
      if (lease != null) {
        await lease.close();
      } else if (old != null) {
        await old.close();
        old.dispose();
      }
    } on Exception {
      workbenchError =
          'AssetWeave could not finish closing the previous library.';
    }
  }

  void _startChecks(CatalogSession session) {
    if (!session.available) return;
    session.startLibraryCheck();
    final repair = agentRepair ??= AgentRepair(
      run: session.setup,
      executablePath: executablePath,
    );
    unawaited(repair.scan());
    unawaited(refreshConnection());
  }

  Future<void> _work(Future<void> Function() action) {
    if (_closing ||
        busy ||
        agentRepair?.running == true ||
        catalog?.captureRunning == true) {
      return Future<void>.error(
        const AssetWeaveError.unavailable(
          'Wait for the current capture, setup or repair before continuing.',
        ),
      );
    }
    final settled = Completer<void>();
    _operation = settled.future;
    _notify();
    return Future<void>.sync(action).whenComplete(() {
      _operation = null;
      settled.complete();
      _notify();
    });
  }

  Future<void> closeSession() => _closingSession ??= _closeSession();

  Future<void> _closeSession() async {
    _closing = true;
    await _operation;
    await agentRepair?.close();
    await catalog?.close();
  }

  Future<void> release() async {
    catalog?.removeListener(_selectionChanged);
    agentRepair?.dispose();
    agentRepair = null;
    await _attached?.release();
    _attached = null;
    catalog?.dispose();
    catalog = null;
  }

  Future<void> close() async {
    await closeSession();
    await release();
  }

  void _notify() {
    if (!_closing) notifyListeners();
  }
}

Future<LibraryRef?> _resolve(
  PlatformPaths paths,
  Map<String, String> environment,
) => Isolate.run(
  () => LibraryRef.resolveDesktop(paths: paths, environment: environment),
);

final class _AttachedLibrary {
  _AttachedLibrary(
    LibraryRef ref, {
    required this.start,
    required Clock clock,
    required this.fixedTime,
    required Schedule schedule,
  }) {
    catalog = CatalogSession(
      connect: _connect,
      clock: clock,
      schedule: schedule,
      requestedPath: ref.path,
      deferLibraryCheck: true,
    );
  }

  final Future<DesktopCoordinator> Function() start;
  final DateTime? fixedTime;
  DesktopCoordinator? _coordination;
  late final CatalogSession catalog;
  bool forwarded = false;
  FocusDeliveryFailure? focusFailure;
  String? claimedPath;

  Future<CoreHost> _connect() async {
    final lease = _coordination ??= await start();
    final LibraryRef? owned;
    try {
      owned = await lease.claim();
    } on FocusDeliveryFailure catch (error) {
      focusFailure = error;
      throw AssetWeaveError.unavailable(error.message);
    }
    if (owned == null) {
      forwarded = true;
      throw const AssetWeaveError.unavailable(
        'This library is already open in another window.',
      );
    }
    claimedPath = owned.path;
    return IsolateCoreHost.open(ref: owned, fixedTime: fixedTime);
  }

  Future<void> release() async => _coordination?.close();

  Future<void> close() async {
    await catalog.close();
    catalog.dispose();
    await release();
  }
}

String setupError(Exception error) => switch (error) {
  AssetWeaveError(:final message, :final issues) =>
    issues == null || issues.isEmpty ? message : issues.first.message,
  CoreBusy() => 'The library is busy; nothing was changed. Try again.',
  CoreHostLost() => 'AssetWeave could not read the library. Check it again.',
  FileSystemException() => 'Could not save setup choices. Try again.',
  _ => 'AssetWeave could not continue setup. Try again.',
};
