import 'dart:async';
import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter/foundation.dart';

import 'capture_workbench.dart';
import 'core_host.dart';
import 'disk_readout.dart';
import 'media/media_session.dart';
import 'media/model_stage.dart';
import 'preferences.dart';
import 'setup_actions.dart';

enum CatalogState { opening, ready, refreshing, busy, unavailable }

enum LibraryCheck { notStarted, checking, clean, findings, failed }

typedef Schedule = VoidCallback Function(Duration, Future<void> Function());

VoidCallback scheduleTimer(Duration delay, Future<void> Function() task) {
  final timer = Timer(delay, () => unawaited(task()));
  return timer.cancel;
}

/// Owns the visible catalog window; only the host owns SQLite handles.
final class CatalogSession extends ChangeNotifier {
  CatalogSession({
    required this.connect,
    this.clock = DateTime.now,
    this.schedule = scheduleTimer,
    this.deferLibraryCheck = false,
    this.countBytes = countLibraryBytes,
    this.freeBytes = readLibrarySpace,
    String? requestedPath,
  }) : libraryPath = requestedPath;

  static const _visibleCadence = Duration(milliseconds: 500);
  static const _minimizedCadence = Duration(seconds: 5);
  static const arrivalDuration = Duration(milliseconds: 1600);

  final Future<CoreHost> Function() connect;
  final Clock clock;
  final Schedule schedule;
  final bool deferLibraryCheck;
  final Future<int?> Function(String) countBytes;
  final Future<int?> Function(String) freeBytes;
  DiskReadout? disk;
  String? _lastCaptureId;

  void captured(String id) {
    if (id == _lastCaptureId || _closed) return;
    _lastCaptureId = id;
    unawaited(disk?.recount());
    unawaited(disk?.check());
  }

  CoreHost? _host;
  LibraryPreferences? _preferences;
  ThemeChoice? _pendingTheme;
  StageBackdrop? _pendingBackdrop;
  Future<void>? _writing;
  Future<void>? _closing;
  Completer<void>? _work;
  VoidCallback? _cancelPoll;
  VoidCallback? _cancelArrival;
  bool _closed = false;
  bool _minimized = false;
  bool _refreshPending = false;
  int _depth = 1;
  int _generation = 0;
  int _firstWatermark = 0;
  String? _cursor;
  List<ProjectRecord> _rows = const [];
  ProjectRecord? _pinned;
  final _localCreates = <String>{};

  CatalogState state = CatalogState.opening;
  List<ProjectRecord> projects = const [];
  ProjectRecord? selected;
  Set<String> arrivals = const {};
  Set<String> tinted = const {};
  int arrivalVersion = 0;
  String? loadError;
  String? pageError;
  String? settingsError;
  String? announcement;
  int announcementVersion = 0;
  DateTime? lastChange;
  String? libraryPath;
  DateTime? lastOpened;
  ThemeChoice theme = ThemeChoice.system;
  StageBackdrop? backdrop;
  int contentVersion = 0;
  LibraryCheck libraryCheck = LibraryCheck.notStarted;
  CaptureWorkbench? _capture;
  CaptureWorkbench get captureWorkbench => _capture ??= CaptureWorkbench(this);
  MediaSession? _media;
  MediaSession get mediaWorkbench => _media ??= MediaSession(this);
  final modelStage = ModelStage();
  RecoveryCounts? recoveryCounts;

  bool get available => _host != null;
  bool get working => _work != null;
  bool get hasMore => _cursor != null;
  bool get captureRunning => _capture?.running ?? false;
  LibraryPreferences? get preferences => _preferences;

  Future<T> setup<T>(SetupAction<T> action) => withHost((host) {
    if (host is! SetupHost) throw const CoreHostLost();
    return (host as SetupHost).setup(action);
  });

  void selectFromSetup(ProjectRecord? record, {required bool created}) {
    if (record != null && created) _localCreates.add(record.id);
    selected = _pinned = record;
    arrivals = tinted = const {};
    _publishRows();
    _signal();
  }

  Future<void> open() async {
    if (_closed || working || available) return;
    await _run(() async {
      state = CatalogState.opening;
      loadError = null;
      _signal();
      try {
        final host = await connect();
        _host = host;
        libraryPath = host.path;
        try {
          final data = await host.window(_depth, selected?.id);
          _adopt(data, selected?.id);
          _lastCaptureId = data.lastCaptureId;
        } catch (_) {
          _host = null;
          await host.close();
          rethrow;
        }
        try {
          final settings = await LibraryPreferences.read(host.path);
          _preferences = settings;
          theme = _pendingTheme ?? settings.theme;
          backdrop = _pendingBackdrop ?? settings.backdrop;
          settingsError = null;
          unawaited(_persist());
        } on FileSystemException {
          _preferences = null;
          settingsError = 'Could not read the library settings. Check that settings.json is readable, then reopen AssetWeave.';
        } on FormatException {
          _preferences = null;
          settingsError = 'The library settings are invalid. The file was not changed. Restore a valid settings.json, then reopen AssetWeave.';
        }
        _refreshPending = false;
        state = CatalogState.ready;
        final usage = disk = DiskReadout(
          host.path,
          clock,
          schedule,
          _signal,
          count: countBytes,
          probe: freeBytes,
        );
        unawaited(usage.check());
        unawaited(usage.recount());
        contentVersion++;
        lastOpened = clock();
        if (!deferLibraryCheck) startLibraryCheck();
      } on CoreBusy {
        _unavailable('The library is busy; nothing was changed.');
      } on AssetWeaveError catch (error) {
        _unavailable(error.message);
      } on CoreHostLost {
        _unavailable('AssetWeave could not open the library.');
      } finally {
        _queuePoll();
      }
    });
  }

  void startLibraryCheck() {
    final host = _host;
    if (host == null || libraryCheck != LibraryCheck.notStarted) return;
    libraryCheck = LibraryCheck.checking;
    unawaited(_checkLibrary(host));
  }

  Future<void> _checkLibrary(CoreHost host) async {
    try {
      final counts = await host.reconcileContent();
      recoveryCounts = counts;
      libraryCheck = counts.total == 0
          ? LibraryCheck.clean
          : LibraryCheck.findings;
    } on Exception {
      libraryCheck = LibraryCheck.failed;
    }
    _signal();
  }

  Future<T> withHost<T>(Future<T> Function(CoreHost) call) async {
    final host = _host;
    if (host == null || _closed) throw const CoreHostLost();
    try {
      return await call(host);
    } on CoreHostLost {
      await _loseHost(host);
      _signal();
      rethrow;
    }
  }

  void stopCapture() => _host?.stopCapture();

  Future<void> _run(
    Future<void> Function() operation, {
    bool notifyStart = true,
    bool Function()? notifyFinish,
  }) async {
    final work = _work = Completer<void>();
    if (notifyStart) _signal();
    try {
      await operation();
    } finally {
      _work = null;
      work.complete();
      if (notifyFinish?.call() ?? true) _signal();
    }
  }

  void setMinimized(bool value) {
    if (value == _minimized) return;
    _minimized = value;
    _queuePoll();
  }

  void _queuePoll() {
    _cancelPoll?.call();
    _cancelPoll = null;
    if (_closed || _host == null) return;
    _cancelPoll = schedule(
      _minimized ? _minimizedCadence : _visibleCadence,
      () async {
        _cancelPoll = null;
        try {
          await pollNow();
        } finally {
          _queuePoll();
        }
      },
    );
  }

  Future<void> pollNow() async {
    final host = _host;
    if (_closed || working || host == null) return;
    var changedView = state != CatalogState.ready;
    await _run(
      () async {
        try {
          final changed = await host.poll();
          if (changed != null ||
              _refreshPending ||
              _capture?.loadError != null) {
            changedView = true;
            _refreshPending = true;
            state = CatalogState.refreshing;
            _signal();
            await _refresh(host);
            contentVersion++;
            _refreshPending = false;
            lastChange = clock();
          }
          state = CatalogState.ready;
          loadError = null;
        } on CoreHostLost {
          changedView = true;
          await _loseHost(host);
        } on AssetWeaveError catch (error) {
          changedView = true;
          state = CatalogState.busy;
          loadError = error.message;
        } on CoreBusy {
          changedView = true;
          state = CatalogState.busy;
          loadError = 'The library is busy; nothing was changed.';
        }
      },
      notifyStart: false,
      notifyFinish: () => changedView,
    );
  }

  Future<void> _refresh(CoreHost host) async {
    final currentId = selected?.id;
    final window = await host.window(_depth, currentId);
    final previous = {for (final row in projects) row.id};
    final batch = <String>[];
    final newIds = <String>{};
    for (final row in window.items) {
      if (previous.contains(row.id) || _localCreates.contains(row.id)) continue;
      batch.add(row.id);
      if (batch.length == 50) {
        newIds.addAll(await host.projectsCreatedAfter(_firstWatermark, batch));
        batch.clear();
      }
    }
    if (batch.isNotEmpty) {
      newIds.addAll(await host.projectsCreatedAfter(_firstWatermark, batch));
    }
    _adopt(window, currentId);
    if (window.lastCaptureId case final id?) captured(id);
    _localCreates.clear();
    pageError = null;
    _cancelArrival?.call();
    _cancelArrival = null;
    tinted = arrivals = newIds;
    if (newIds.isEmpty) return;
    arrivalVersion++;
    final names = window.items.where((row) => newIds.contains(row.id));
    _announce(
      newIds.length == 1
          ? 'Project ${names.first.name} was added.'
          : '${newIds.length} projects were added.',
    );
    _cancelArrival = schedule(arrivalDuration, () async {
      _cancelArrival = null;
      tinted = const {};
      _signal();
    });
  }

  void _adopt(ProjectWindow window, String? selectedId) {
    _generation++;
    _firstWatermark = window.firstWatermark;
    _rows = window.items;
    _cursor = window.cursor;
    if (selectedId != null && selected?.id == selectedId) {
      if (window.selected case final detail?) {
        selected = detail;
        if (_pinned?.id == selectedId) _pinned = detail;
      }
    }
    _publishRows();
  }

  Future<void> loadMore() async {
    final host = _host;
    final cursor = _cursor;
    if (_closed || working || host == null || cursor == null) return;
    final generation = _generation;
    await _run(() async {
      pageError = null;
      try {
        final page = await host.page(cursor);
        if (_generation != generation) return;
        final ids = {for (final row in _rows) row.id};
        _rows = [..._rows, ...page.items.where((row) => ids.add(row.id))];
        _cursor = page.cursor;
        _depth++;
        _publishRows();
      } on AssetWeaveError catch (error) {
        if (error.code == AssetWeaveErrorCode.invalidRequest) {
          final selectedId = selected?.id;
          try {
            final window = await host.window(1, selectedId);
            _depth = 1;
            _adopt(window, selectedId);
          } on CoreHostLost {
            await _loseHost(host);
          } on CoreBusy {
            pageError = 'The library is busy; nothing was changed.';
          } on AssetWeaveError catch (reloadError) {
            pageError = reloadError.message;
          }
        } else {
          pageError = error.message;
        }
      } on CoreBusy {
        pageError = 'The library is busy; nothing was changed.';
      } on CoreHostLost {
        await _loseHost(host);
      }
    });
  }

  Future<ProjectRecord> create(CreateProjectInput input) async {
    final host = _host;
    if (host == null) throw const CoreHostLost();
    if (_closed || working) throw const CoreBusy();
    late ProjectRecord record;
    await _run(() async {
      try {
        record = await host.create(input);
      } on CoreHostLost {
        await _loseHost(host);
        rethrow;
      }
      _localCreates.add(record.id);
      _pinned = selected = record;
      arrivals = tinted = const {};
      _publishRows();
      _announce('Project ${record.name} created.');
    });
    return record;
  }

  void select(ProjectRecord record) {
    if (selected?.id == record.id) return;
    selected = record;
    if (_pinned?.id != record.id) _pinned = null;
    arrivals = tinted = const {};
    _publishRows();
    _signal();
  }

  void _publishRows() {
    final pinned = _pinned;
    if (pinned == null) {
      projects = _rows;
      return;
    }
    if (_rows.any((record) => record.id == pinned.id)) {
      _pinned = null;
      projects = _rows;
      return;
    }
    var start = 0;
    var end = _rows.length;
    while (start < end) {
      final middle = (start + end) ~/ 2;
      if (compareProjects(_rows[middle], pinned) < 0) {
        start = middle + 1;
      } else {
        end = middle;
      }
    }
    projects = List<ProjectRecord>.of(_rows, growable: true)
      ..insert(start, pinned);
  }

  void _announce(String text) {
    announcement = text;
    announcementVersion++;
  }

  void _unavailable(String message) {
    state = CatalogState.unavailable;
    loadError = message;
  }

  Future<void> _loseHost(CoreHost host) async {
    if (!identical(_host, host)) return;
    _host = null;
    disk?.close();
    disk = null;
    _preferences = null;
    _unavailable('AssetWeave could not read the library.');
    await host.close();
  }

  Future<void> chooseTheme(ThemeChoice value) {
    theme = _pendingTheme = value;
    _signal();
    return _persist();
  }

  Future<void> chooseBackdrop(StageBackdrop value) {
    backdrop = _pendingBackdrop = value;
    _signal();
    return _persist();
  }

  Future<void> _persist() {
    final settings = _preferences;
    if (settings == null) return Future<void>.value();
    return _writing ??= _saveChoices(settings)
        .whenComplete(() => _writing = null);
  }

  Future<void> _saveChoices(LibraryPreferences settings) async {
    while (_pendingTheme != null || _pendingBackdrop != null) {
      final theme = _pendingTheme;
      final backdrop = _pendingBackdrop;
      _pendingTheme = null;
      _pendingBackdrop = null;
      try {
        await settings.save(theme, backdrop);
        settingsError = null;
      } on FileSystemException {
        _pendingTheme ??= theme;
        _pendingBackdrop ??= backdrop;
        settingsError = 'Could not save the library settings.';
        break;
      } finally {
        _signal();
      }
    }
  }

  void _signal() {
    if (!_closed) notifyListeners();
  }

  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    final capture = _capture?.close();
    if (_media?.saving case final saving?) await saving;
    if (_media?.review.pending case final pending?) await pending;
    _media?.dispose();
    modelStage.dispose();
    await capture;
    _closed = true;
    disk?.close();
    _cancelPoll?.call();
    _cancelArrival?.call();
    await _work?.future;
    await _writing;
    await _preferences?.saved;
    await _host?.close();
    _capture?.dispose();
  }

  @override
  void dispose() {
    unawaited(close());
    super.dispose();
  }
}
