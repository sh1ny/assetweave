import 'dart:async';
import 'dart:isolate';

import 'package:assetweave_core/assetweave_core.dart';

final class ProjectWindow {
  const ProjectWindow(
    this.items,
    this.cursor,
    this.firstWatermark,
    this.selected,
  );

  final List<ProjectRecord> items;
  final String? cursor;
  final int firstWatermark;
  final ProjectRecord? selected;
}

abstract interface class CoreHost {
  String get path;
  Future<ProjectWindow> window(int depth, String? selectedId);
  Future<ProjectWindow> page(String cursor);
  Future<Set<String>> projectsCreatedAfter(int watermark, List<String> ids);
  Future<ProjectRecord> create(CreateProjectInput input);
  Future<int?> poll();
  Future<void> close();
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
final class LocalCoreHost implements CoreHost {
  LocalCoreHost._(this.path, this._core, this._watcher);

  static Future<LocalCoreHost> open(LibraryRef ref, {required Clock clock}) =>
      _classifyBusy(() async {
        final core = await AssetWeave.open(
          ref,
          channel: Channel.app,
          clock: clock,
        );
        try {
          return LocalCoreHost._(core.location.path, core, core.watchCatalog());
        } catch (_) {
          core.close();
          rethrow;
        }
      });

  @override
  final String path;
  final AssetWeave _core;
  final ChangeWatcher _watcher;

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
        return ProjectWindow(first.items, cursor, first.watermark, selected);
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
  Future<int?> poll() => _classifyBusy(_watcher.poll);

  @override
  Future<void> close() async {
    try {
      _watcher.close();
    } finally {
      _core.close();
    }
  }
}

enum _Op { window, page, createdAfter, create, poll, close }

typedef _Request = (int, _Op, Object?);
typedef _Reply = (int, Object?);

final class IsolateCoreHost implements CoreHost {
  IsolateCoreHost._() {
    _events.listen(_receive);
  }

  static Future<IsolateCoreHost> open({
    LibraryRef? ref,
    DateTime? fixedTime,
  }) async {
    final host = IsolateCoreHost._();
    try {
      await Isolate.spawn(
        _serve,
        (host._events.sendPort, ref, fixedTime),
        onExit: host._events.sendPort,
        onError: host._events.sendPort,
        debugName: 'AssetWeave catalog',
      );
    } catch (_) {
      host._events.close();
      throw const CoreHostLost();
    }
    if (await host._ready.future case final error?) {
      await host._exited.future;
      throw error;
    }
    return host;
  }

  final _events = ReceivePort();
  final _ready = Completer<Exception?>();
  final _exited = Completer<void>();
  final _pending = <int, Completer<Object?>>{};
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
      case (final int id, final Object? result):
        final call = _pending.remove(id)!;
        if (result is Exception) {
          call.completeError(result);
        } else {
          call.complete(result);
        }
      case final Exception error:
        _ready.complete(error);
      case null:
        _commands = null;
        if (!_ready.isCompleted) _ready.complete(const CoreHostLost());
        for (final call in _pending.values) {
          call.completeError(const CoreHostLost());
        }
        _pending.clear();
        _events.close();
        _exited.complete();
      // A fatal isolate error is followed by exit. Do not send its diagnostic
      // text, paths or stack to the shell.
      case List<Object?>():
        break;
    }
  }

  Future<T> _send<T>(_Op op, [Object? data]) async {
    final commands = _commands;
    if (commands == null) throw const CoreHostLost();
    final id = _next++;
    final result = _pending[id] = Completer<Object?>();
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
  Future<int?> poll() => _send(_Op.poll);

  @override
  Future<void> close() {
    _commands?.send((-1, _Op.close, null));
    _commands = null;
    return _exited.future;
  }
}

Future<void> _serve((SendPort, LibraryRef?, DateTime?) args) async {
  final (reply, target, fixedTime) = args;
  final LocalCoreHost host;
  try {
    host = await LocalCoreHost.open(
      target ?? LibraryRef.resolve(),
      clock: fixedTime == null ? DateTime.now : () => fixedTime,
    );
  } on Exception catch (error) {
    Isolate.exit(reply, error);
  }
  final requests = ReceivePort();
  reply.send((requests.sendPort, host.path));
  try {
    await for (final (id, op, data) in requests.cast<_Request>()) {
      if (op == _Op.close) break;
      try {
        final Object? result = switch ((op, data)) {
          (_Op.window, (final int depth, final String? selected)) =>
            await host.window(depth, selected),
          (_Op.page, final String cursor) => await host.page(cursor),
          (_Op.createdAfter, (final int watermark, final List<String> ids)) =>
            await host.projectsCreatedAfter(watermark, ids),
          (_Op.create, final CreateProjectInput input) => await host.create(
            input,
          ),
          (_Op.poll, _) => await host.poll(),
          _ => throw StateError('Invalid host request'),
        };
        final _Reply response = (id, result);
        reply.send(response);
      } on CoreBusy catch (error) {
        reply.send((id, error));
      } on AssetWeaveError catch (error) {
        reply.send((id, error));
      }
    }
  } finally {
    requests.close();
    await host.close();
  }
}
