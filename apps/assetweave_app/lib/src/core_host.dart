import 'dart:async';
import 'dart:isolate';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import 'capture_lease_owner.dart';
import 'decision_commands.dart';
import 'media/media_commands.dart';
import 'setup_actions.dart';
import 'workspace_commands.dart';

final class ProjectWindow {
  const ProjectWindow(
    this.items,
    this.cursor,
    this.firstWatermark,
    this.selected, {
    this.lastCaptureId,
  });
  final String? lastCaptureId;

  final List<ProjectRecord> items;
  final String? cursor;
  final int firstWatermark;
  final ProjectRecord? selected;
}

final class RecoveryCounts {
  const RecoveryCounts({
    this.incomplete = 0,
    this.orphaned = 0,
    this.damaged = 0,
  });

  final int incomplete;
  final int orphaned;
  final int damaged;

  int get total => incomplete + orphaned + damaged;
}

abstract interface class CoreHost {
  String get path;
  Future<ProjectWindow> window(int depth, String? selectedId);
  Future<ProjectWindow> page(String cursor);
  Future<Set<String>> projectsCreatedAfter(int watermark, List<String> ids);
  Future<ProjectRecord> create(CreateProjectInput input);
  Future<QueryPage<AssetRecord>> assets(String projectId, PageInput input);
  Future<QueryPage<SlotRecord>> slots(String assetId, PageInput input);
  Future<QueryPage<ArtifactSummary>> artworks(
    String assetId,
    PageInput input, {
    bool includeHidden = false,
  });
  Future<Set<String>> agentArtworksCreatedAfter(
    int watermark,
    List<String> ids,
  );
  Future<List<String>> producerSuggestions(String assetId);
  Future<T> media<T>(MediaCommand<T> command);
  Future<T> decision<T>(DecisionCommand<T> command);
  Future<T> workspace<T>(WorkspaceCommand<T> command);
  Future<CaptureReceipt> capture(
    CaptureInput input, {
    void Function(CaptureProgress)? onProgress,
  });
  void stopCapture();
  Future<RecoveryCounts> reconcileContent();
  Future<int?> poll();
  Future<void> close();
}

abstract interface class SetupHost {
  Future<T> setup<T>(SetupAction<T> action);
}

final class CoreBusy implements Exception {
  const CoreBusy();
}

final class CoreHostLost implements Exception {
  const CoreHostLost();
}

Future<T> _classifyBusy<T>(FutureOr<T> Function() work) async {
  try {
    return await work();
  } on AssetWeaveError catch (error) {
    if (error.isBusy) throw const CoreBusy();
    rethrow;
  }
}

/// The same catalog operations serve the worker and in-isolate tests.
final class LocalCoreHost implements CoreHost, SetupHost {
  LocalCoreHost._(this.path, this._core, this._watcher);

  static Future<LocalCoreHost> open(
    LibraryRef ref, {
    required Clock clock,
    CaptureReaderPool? captureReaders,
    OpenCaptureLease openLease = openCaptureLease,
    int? Function(String)? freeBytes,
  }) => _classifyBusy(() async {
    final core = await AssetWeave.open(
      ref,
      channel: Channel.app,
      clock: clock,
      captureReaders: captureReaders,
      openLease: openLease,
      freeBytes: freeBytes,
    );
    try {
      final host = LocalCoreHost._(
        core.location.path,
        core,
        core.watchCatalog(),
      );
      host._exportSweep = host._recoverExports();
      return host;
    } catch (_) {
      core.close();
      rethrow;
    }
  });

  @override
  final String path;
  final AssetWeave _core;
  final ChangeWatcher _watcher;
  CaptureControl? _captureControl;
  Future<CaptureReceipt>? _capture;
  final _mediaInFlight = <Future<void>>{};
  final _decisionsInFlight = <Future<void>>{};
  Future<void>? _exportSweep;
  bool _closing = false;

  Future<void> _recoverExports() async {
    try {
      await _core.reconcilePendingExports(stopped: () => _closing);
    } on AssetWeaveError {
      // The catalog remains available when recovery can't start. The
      // pending intents remain available for the next retry.
    }
  }

  @override
  Future<ProjectWindow> page(String cursor) => _classifyBusy(() {
    final page = _core.listProjects(PageInput(limit: 50, cursor: cursor));
    return ProjectWindow(page.items, page.nextCursor, page.watermark, null);
  });

  @override
  Future<ProjectWindow> window(int depth, String? selectedId) => _classifyBusy(
    () {
      final first = _core.listProjects(PageInput(limit: 50));
      final selected = selectedId == null ? null : _core.getProject(selectedId);
      var cursor = first.nextCursor;
      if (depth == 1 || cursor == null) {
        return ProjectWindow(
          first.items,
          cursor,
          first.watermark,
          selected,
          lastCaptureId: _core.lastCaptureId,
        );
      }
      final items = {for (final row in first.items) row.id: row};
      for (var index = 1; index < depth && cursor != null; index++) {
        final page = _core.listProjects(PageInput(limit: 50, cursor: cursor));
        for (final row in page.items) {
          // A concurrent rename can move a previously-read ID across a cursor.
          items.putIfAbsent(row.id, () => row);
        }
        cursor = page.nextCursor;
      }
      return ProjectWindow(
        items.values.toList(),
        cursor,
        first.watermark,
        selected,
        lastCaptureId: _core.lastCaptureId,
      );
    },
  );

  @override
  Future<Set<String>> projectsCreatedAfter(int watermark, List<String> ids) =>
      _classifyBusy(() => _core.projectsCreatedAfter(watermark, ids));

  @override
  Future<ProjectRecord> create(CreateProjectInput input) =>
      _classifyBusy(() => _core.createProject(input));

  @override
  Future<QueryPage<AssetRecord>> assets(String projectId, PageInput input) =>
      _classifyBusy(() => _core.listAssets(projectId: projectId, input: input));

  @override
  Future<QueryPage<SlotRecord>> slots(String assetId, PageInput input) =>
      _classifyBusy(() => _core.listSlots(assetId, input));

  @override
  Future<QueryPage<ArtifactSummary>> artworks(
    String assetId,
    PageInput input, {
    bool includeHidden = false,
  }) => _classifyBusy(
    () => _core.listArtifacts(
      assetId,
      input: input,
      includeHidden: includeHidden,
    ),
  );

  @override
  Future<Set<String>> agentArtworksCreatedAfter(
    int watermark,
    List<String> ids,
  ) => _classifyBusy(() => _core.agentArtifactsCreatedAfter(watermark, ids));

  @override
  Future<List<String>> producerSuggestions(String assetId) =>
      _classifyBusy(() => _core.producerSuggestions(assetId));

  @override
  Future<T> media<T>(MediaCommand<T> command) async {
    final work = _classifyBusy(() => command.run(_core));
    final settled = work.then<void>((_) {}, onError: (Object _) {});
    _mediaInFlight.add(settled);
    try {
      return await work;
    } finally {
      _mediaInFlight.remove(settled);
    }
  }

  @override
  Future<T> decision<T>(DecisionCommand<T> command) async {
    if (_closing) throw const CoreHostLost();
    final work = _classifyBusy(() => command.run(_core));
    final settled = work.then<void>((_) {}, onError: (Object _) {});
    _decisionsInFlight.add(settled);
    try {
      return await work;
    } finally {
      _decisionsInFlight.remove(settled);
    }
  }

  @override
  Future<T> workspace<T>(WorkspaceCommand<T> command) =>
      _classifyBusy(() => command.run(_core));

  @override
  Future<CaptureReceipt> capture(
    CaptureInput input, {
    void Function(CaptureProgress)? onProgress,
  }) async {
    if (_captureControl != null) throw const CoreBusy();
    final control = _captureControl = CaptureControl(onProgress: onProgress);
    final pending = _capture = _classifyBusy(
      () => _core.captureFiles(input, control: control),
    );
    try {
      return await pending;
    } finally {
      _captureControl = null;
      _capture = null;
    }
  }

  @override
  void stopCapture() => _captureControl?.stop();

  @override
  Future<RecoveryCounts> reconcileContent() async {
    final report = await _classifyBusy(_core.reconcileContent);
    return RecoveryCounts(
      incomplete: report.incompleteStaging.length,
      orphaned: report.publishedOrphans.length,
      damaged: report.unavailableRegistered.length,
    );
  }

  @override
  Future<T> setup<T>(SetupAction<T> action) =>
      _classifyBusy(() => action.invoke(_core));

  @override
  Future<int?> poll() => _classifyBusy(_watcher.poll);

  @override
  Future<void> close() async {
    _closing = true;
    stopCapture();
    await _capture?.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    await Future.wait([
      ..._mediaInFlight,
      ..._decisionsInFlight,
      ?_exportSweep,
    ]);
    try {
      _watcher.close();
    } finally {
      _core.close();
    }
  }
}

enum _Op {
  window,
  page,
  createdAfter,
  create,
  poll,
  close,
  assets,
  slots,
  artworks,
  agentCreatedAfter,
  producers,
  capture,
  stopCapture,
  reconcile,
  media,
  decision,
  workspace,
  setup,
}

typedef _Request = (int, _Op, Object?);
typedef _Reply = (int, Object?);

final class IsolateCoreHost implements CoreHost, SetupHost {
  IsolateCoreHost._(this._leaseOwner) {
    _events.listen(_receive);
  }

  static Future<IsolateCoreHost> open({
    LibraryRef? ref,
    DateTime? fixedTime,
    CaptureReaderPool? captureReaders,
  }) async {
    final host = IsolateCoreHost._(await CaptureLeaseOwner.start());
    try {
      host._worker = await Isolate.spawn(
        _serve,
        (
          host._events.sendPort,
          host._leaseOwner.commands,
          ref,
          fixedTime,
          captureReaders,
        ),
        onExit: host._events.sendPort,
        onError: host._events.sendPort,
        debugName: 'AssetWeave catalog',
      );
    } catch (_) {
      host._events.close();
      await host._leaseOwner.close();
      throw const CoreHostLost();
    }
    if (await host._ready.future case final error?) {
      await host._exited.future;
      throw error;
    }
    return host;
  }

  final _events = ReceivePort();
  final CaptureLeaseOwner _leaseOwner;
  late final Isolate _worker;

  @visibleForTesting
  Isolate get worker => _worker;

  final _ready = Completer<Exception?>();
  final _exited = Completer<void>();
  final _pending = <int, Completer<Object?>>{};
  final _progress = <int, void Function(CaptureProgress)>{};
  SendPort? _commands;
  int _next = 0;

  @override
  late final String path;

  void _receive(Object? event) {
    switch (event) {
      case (final SendPort commands, final String libraryPath):
        _commands = commands;
        path = libraryPath;
        _ready.complete(null);
      case (final int id, final CaptureProgress progress, true):
        _progress[id]?.call(progress);
      case (final int id, final Object? result):
        final call = _pending.remove(id)!;
        _progress.remove(id);
        if (result is Exception) {
          call.completeError(result);
        } else {
          call.complete(result);
        }
      case final Exception error:
        _ready.complete(error);
      case null:
        _commands = null;
        _events.close();
        unawaited(_finishExit());
      // A fatal isolate error is followed by exit. Do not send its diagnostic
      // text, paths or stack to the shell.
      case List<Object?>():
        break;
    }
  }

  Future<void> _finishExit() async {
    // Close the dead host's Win32 leases before unblocking retry or reconnect.
    await _leaseOwner.close();
    if (!_ready.isCompleted) _ready.complete(const CoreHostLost());
    for (final call in _pending.values) {
      call.completeError(const CoreHostLost());
    }
    _pending.clear();
    _progress.clear();
    _exited.complete();
  }

  Future<T> _send<T>(
    _Op op, [
    Object? data,
    void Function(CaptureProgress)? onProgress,
  ]) async {
    final commands = _commands;
    if (commands == null) throw const CoreHostLost();
    final id = _next++;
    final result = _pending[id] = Completer<Object?>();
    if (onProgress != null) _progress[id] = onProgress;
    commands.send((id, op, data));
    return await result.future as T;
  }

  @override
  Future<ProjectWindow> window(int depth, String? selectedId) =>
      _send(_Op.window, (depth, selectedId));

  @override
  Future<ProjectWindow> page(String cursor) => _send(_Op.page, cursor);

  @override
  Future<Set<String>> projectsCreatedAfter(int watermark, List<String> ids) =>
      _send(_Op.createdAfter, (watermark, ids));

  @override
  Future<ProjectRecord> create(CreateProjectInput input) =>
      _send(_Op.create, input);

  @override
  Future<QueryPage<AssetRecord>> assets(String projectId, PageInput input) =>
      _send(_Op.assets, (projectId, input));

  @override
  Future<QueryPage<SlotRecord>> slots(String assetId, PageInput input) =>
      _send(_Op.slots, (assetId, input));

  @override
  Future<QueryPage<ArtifactSummary>> artworks(
    String assetId,
    PageInput input, {
    bool includeHidden = false,
  }) => _send(_Op.artworks, (assetId, input, includeHidden));

  @override
  Future<Set<String>> agentArtworksCreatedAfter(
    int watermark,
    List<String> ids,
  ) => _send(_Op.agentCreatedAfter, (watermark, ids));

  @override
  Future<List<String>> producerSuggestions(String assetId) =>
      _send(_Op.producers, assetId);

  @override
  Future<T> media<T>(MediaCommand<T> command) async {
    final value = await _send<Object?>(_Op.media, command);
    return switch (value) {
      (
        final MemberMedia? member,
        final int width,
        final int height,
        final TransferableTypedData data,
      ) =>
        ArtworkFrame(
          member,
          MediaPixels(width, height, data.materialize().asUint8List()),
        ),
      _ => value,
    } as T;
  }

  @override
  Future<CaptureReceipt> capture(
    CaptureInput input, {
    void Function(CaptureProgress)? onProgress,
  }) => _send(_Op.capture, (input, onProgress != null), onProgress);

  @override
  void stopCapture() => _commands?.send((-1, _Op.stopCapture, null));

  @override
  Future<RecoveryCounts> reconcileContent() => _send(_Op.reconcile);

  @override
  Future<T> decision<T>(DecisionCommand<T> command) async {
    final value = await _send<Object?>(_Op.decision, command);
    return switch (value) {
      (
        final String path,
        final DateTime at,
        final String token,
        final TransferableTypedData data,
      ) =>
        ModifiedExportPreview(
          path: path,
          bytes: data.materialize().asUint8List(),
          modifiedAt: at,
          confirmation: token,
        ),
      _ => value,
    } as T;
  }

  @override
  Future<T> workspace<T>(WorkspaceCommand<T> command) =>
      _send(_Op.workspace, command);

  @override
  Future<T> setup<T>(SetupAction<T> action) => _send(_Op.setup, action);

  @override
  Future<int?> poll() => _send(_Op.poll);

  @override
  Future<void> close() {
    _commands?.send((-1, _Op.close, null));
    _commands = null;
    return _exited.future;
  }
}

Future<void> _serve(
  (SendPort, SendPort, LibraryRef?, DateTime?, CaptureReaderPool?) args,
) async {
  final (reply, leases, target, fixedTime, captureReaders) = args;
  final LocalCoreHost host;
  try {
    host = await LocalCoreHost.open(
      target ?? LibraryRef.resolve(),
      clock: fixedTime == null ? DateTime.now : () => fixedTime,
      captureReaders: captureReaders,
      openLease: RemoteCaptureLeases(leases).open,
    );
  } on Exception catch (error) {
    Isolate.exit(reply, error);
  }
  final requests = ReceivePort();
  reply.send((requests.sendPort, host.path));
  Future<void> report(int id, FutureOr<Object?> Function() work) async {
    try {
      final value = await work();
      final _Reply response = (
        id,
        switch (value) {
          ArtworkFrame(:final member, pixels: final pixels?) => (
            member,
            pixels.width,
            pixels.height,
            TransferableTypedData.fromList([pixels.rgba]),
          ),
          ModifiedExportPreview(
            :final path,
            :final modifiedAt,
            :final confirmation,
            :final bytes,
          ) =>
            (
              path,
              modifiedAt,
              confirmation,
              TransferableTypedData.fromList([bytes]),
            ),
          _ => value,
        },
      );
      reply.send(response);
    } on Exception catch (error) {
      reply.send((id, error));
    }
  }

  try {
    await for (final (id, op, data) in requests.cast<_Request>()) {
      if (op == _Op.close) break;
      if (op == _Op.stopCapture) {
        host.stopCapture();
        continue;
      }
      final work = report(
        id,
        () => switch ((op, data)) {
          (_Op.window, (final int depth, final String? selected)) =>
            host.window(depth, selected),
          (_Op.page, final String cursor) => host.page(cursor),
          (_Op.createdAfter, (final int watermark, final List<String> ids)) =>
            host.projectsCreatedAfter(watermark, ids),
          (_Op.create, final CreateProjectInput input) => host.create(input),
          (_Op.poll, _) => host.poll(),
          (_Op.assets, (final String projectId, final PageInput input)) =>
            host.assets(projectId, input),
          (_Op.slots, (final String assetId, final PageInput input)) =>
            host.slots(assetId, input),
          (
            _Op.artworks,
            (
              final String assetId,
              final PageInput input,
              final bool includeHidden,
            ),
          ) =>
            host.artworks(assetId, input, includeHidden: includeHidden),
          (
            _Op.agentCreatedAfter,
            (final int watermark, final List<String> ids),
          ) =>
            host.agentArtworksCreatedAfter(watermark, ids),
          (_Op.producers, final String assetId) => host.producerSuggestions(
            assetId,
          ),
          (_Op.capture, (final CaptureInput input, final bool observe)) =>
            host.capture(
              input,
              onProgress: observe
                  ? (value) => reply.send((id, value, true))
                  : null,
            ),
          (_Op.reconcile, _) => host.reconcileContent(),
          (_Op.media, final MediaCommand<Object?> command) => host.media(
            command,
          ),
          (_Op.decision, final DecisionCommand<Object?> command) =>
            host.decision(command),
          (_Op.workspace, final WorkspaceCommand<Object?> command) =>
            host.workspace(command),
          (_Op.setup, final SetupAction<Object?> action) => host.setup(action),
          _ => throw StateError('Invalid host request'),
        },
      );
      if (op == _Op.capture ||
          op == _Op.reconcile ||
          op == _Op.media ||
          op == _Op.decision) {
        unawaited(work);
      } else {
        await work;
      }
    }
  } finally {
    requests.close();
    await host.close();
  }
}
