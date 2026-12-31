import 'dart:async';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding;

import 'model_renderer.dart';

enum ModelPhase {
  idle,
  waiting,
  busy,
  opening,
  ready,
  damaged,
  unreadable,
  empty,
  limit,
  unsupported,
  failed,
  unavailable,
}

typedef ModelRead = Future<ModelDisplay> Function();

/// One app owns the open slot. Leaving detaches immediately, but a late
/// completion holds the slot until its resources are gone. Only the newest
/// waiting request may then start. Windows has no reliable browser-style
/// device-loss flag, so reported draw errors need a separate probe. Silent
/// native loss may hang or close the app. Engine objects stay behind the
/// drawing adapter, never in the core, descriptions or export.
final class ModelStage extends ChangeNotifier {
  static String? restriction(ModelDisplay model, ModelShading mode) {
    if (mode == ModelShading.shaded) return null;
    if (model.unsafeMorph) {
      return "Lines can't be shown on a model with morph targets";
    }
    if (mode == ModelShading.wireframe && !model.opaque) {
      return "Wireframe can't show cutouts or transparency";
    }
    return null;
  }

  ModelShading preferred = ModelShading.shaded;
  bool showFacts = true, grid = true, figure = true;

  static const dwell = Duration(milliseconds: 300);
  static const deadline = Duration(seconds: 30);
  final _clock = Stopwatch()..start();
  Duration? _start;
  Timer? _delay, _notice, _timeout;
  int _generation = 0;
  bool _running = false, _sticky = false, _proven = false;
  ModelRead? _pending;
  bool _retry = false;
  bool notice = false;
  ModelPhase phase = ModelPhase.idle;
  ModelDrawing? drawing;
  ModelDisplay? display;
  Future<void> Function() probe = ModelRenderer.probe;
  Future<ModelDrawing> Function(ModelDisplay) importModel =
      ModelRenderer.fromDisplay;

  void enter(
    ModelRead read, {
    bool retry = false,
    Duration elapsed = Duration.zero,
  }) {
    _clear();
    final token = _generation;
    _retry = retry;
    phase = ModelPhase.waiting;
    _delay = Timer(retry ? Duration.zero : dwell - elapsed, () {
      if (token != _generation) return;
      _pending = read;
      _resume();
    });
    notifyListeners();
  }

  void _resume() {
    final read = _pending;
    if (read == null) return;
    if (_running) {
      phase = ModelPhase.busy;
      notifyListeners();
      return;
    }
    _pending = null;
    _running = true;
    final token = _generation;
    _beginDeadline(token);
    phase = ModelPhase.opening;
    notifyListeners();
    unawaited(_open(token, read));
  }

  void _beginDeadline(int token) {
    _start = _clock.elapsed;
    _timeout = Timer(deadline, () => _expire(token));
    _notice = Timer(dwell, () {
      if (token == _generation && phase == ModelPhase.opening) {
        notice = true;
        notifyListeners();
      }
    });
  }

  bool _current(int token) {
    if (token != _generation) return false;
    if (_start != null && _clock.elapsed - _start! >= deadline) {
      _expire(token);
      return false;
    }
    return true;
  }

  void _expire(int token) {
    if (token != _generation || phase != ModelPhase.opening) return;
    _clear();
    _finish(ModelPhase.failed);
  }

  Future<void> _open(int token, ModelRead read) async {
    try {
      final checked = await read();
      if (!_current(token)) return;
      if (checked.reason case final failure?) {
        _finish(switch (failure) {
          ModelRefusal.damaged => ModelPhase.damaged,
          ModelRefusal.timeout => ModelPhase.failed,
          ModelRefusal.unreadable => ModelPhase.unreadable,
          ModelRefusal.empty => ModelPhase.empty,
          ModelRefusal.limit => ModelPhase.limit,
          ModelRefusal.unsupported => ModelPhase.unsupported,
        });
        return;
      }
      if (_sticky && !_retry) {
        _finish(ModelPhase.unavailable);
        return;
      }
      await WidgetsBinding.instance.endOfFrame;
      if (!_current(token)) return;
      if (!_proven) {
        if (!await _checkDevice(token)) return;
      }
      final opened = await importModel(checked);
      if (!_current(token)) {
        opened.dispose();
        return;
      }
      display = checked;
      drawing = opened;
      notifyListeners();
    } catch (error) {
      if (_current(token)) _finish(ModelPhase.failed);
    } finally {
      _running = false;
      _resume();
    }
  }

  Future<bool> _checkDevice(int token) async {
    try {
      await probe();
    } catch (error) {
      if (_current(token)) {
        _sticky = true;
        _proven = false;
        _finish(ModelPhase.unavailable);
      }
      return false;
    }
    if (!_current(token)) return false;
    _sticky = false;
    _proven = true;
    return true;
  }

  void painted(ModelDrawing source, Object? error) {
    if (!identical(drawing, source) || !_current(_generation)) return;
    if (error == null) {
      if (phase == ModelPhase.opening) {
        _finish(ModelPhase.ready);
      }
      return;
    }
    drawing = null;
    display = null;
    source.dispose();
    _running = true;
    final token = _generation;
    if (_start == null) _beginDeadline(token);
    phase = ModelPhase.opening;
    notifyListeners();
    unawaited(_diagnose(token));
  }

  Future<void> _diagnose(int token) async {
    try {
      if (await _checkDevice(token) && _current(token)) {
        _finish(ModelPhase.failed);
      }
    } finally {
      _running = false;
      _resume();
    }
  }

  void _cancelTimers() {
    _start = null;
    _delay?.cancel();
    _notice?.cancel();
    _timeout?.cancel();
    notice = false;
  }

  void _finish(ModelPhase next) {
    _cancelTimers();
    phase = next;
    notifyListeners();
  }

  void _clear() {
    _generation++;
    _pending = null;
    _cancelTimers();
    final old = drawing;
    drawing = null;
    display = null;
    old?.dispose();
  }

  void leave() {
    if (phase == ModelPhase.idle) return;
    _clear();
    phase = ModelPhase.idle;
    notifyListeners();
  }

  @override
  void dispose() {
    _clear();
    phase = ModelPhase.idle;
    super.dispose();
  }
}
