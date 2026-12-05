import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:assetweave_core/assetweave_core.dart';

import 'core_host.dart' show CoreHostLost;

enum _Command { claim, acknowledgedFocus, close }

enum _Event { focus, coordinationFault }

/// Coalesces activation requests until the native workbench is available.
final class DesktopFocus {
  Future<void> Function()? _activate;
  bool _pending = false;

  Future<void> request() async {
    if (_activate case final activate?) {
      await activate();
    } else {
      _pending = true;
    }
  }

  Future<void> ready(Future<void> Function() activate) async {
    _activate = activate;
    if (!_pending) return;
    _pending = false;
    await activate();
  }
}

/// The coordination isolate stays alive when the workbench replaces its
/// catalog host. Only this object talks to the isolate.
final class DesktopCoordinator {
  DesktopCoordinator._(this._onFocus, this._onFault, this._onLost) {
    _events.listen(_receive);
  }

  static Future<DesktopCoordinator> start({
    LibraryRef? ref,
    DateTime? fixedTime,
    required FutureOr<void> Function() onFocus,
    required void Function() onFault,
    required void Function() onLost,
  }) async {
    final coordinator = DesktopCoordinator._(onFocus, onFault, onLost);
    try {
      await Isolate.spawn(
        _serve,
        (coordinator._events.sendPort, ref, fixedTime),
        onExit: coordinator._events.sendPort,
        onError: coordinator._events.sendPort,
        debugName: 'AssetWeave desktop coordination',
      );
    } catch (_) {
      coordinator._events.close();
      throw const CoreHostLost();
    }
    await coordinator._ready.future;
    return coordinator;
  }

  final FutureOr<void> Function() _onFocus;
  final void Function() _onFault;
  final void Function() _onLost;
  final _events = ReceivePort();
  final _ready = Completer<void>();
  final _exited = Completer<void>();
  SendPort? _commands;
  Completer<Object?>? _pending;
  bool _closing = false;

  void _receive(Object? event) {
    switch (event) {
      case final SendPort commands:
        _commands = commands;
        _ready.complete();
      case _Event.focus:
        if (!_closing) unawaited(_focus());
      case _Event.coordinationFault:
        _onFault();
      case (final Object? result,):
        final pending = _pending!;
        _pending = null;
        if (result is Exception) {
          pending.completeError(result);
        } else {
          pending.complete(result);
        }
      case null:
        _commands = null;
        _events.close();
        _exited.complete();
        if (!_ready.isCompleted) {
          _ready.completeError(const CoreHostLost());
        } else if (_pending case final pending?) {
          _pending = null;
          pending.completeError(const CoreHostLost());
        }
        if (!_closing) _onLost();
      case List<Object?>():
        // The exit notification follows. Don't forward diagnostic paths.
        break;
    }
  }

  Future<void> _focus() async {
    try {
      await _onFocus();
    } on Exception {
      _onFault();
    } finally {
      _commands?.send(_Command.acknowledgedFocus);
    }
  }

  Future<LibraryRef?> claim() async {
    final commands = _commands;
    if (commands == null) throw const CoreHostLost();
    final reply = _pending = Completer<Object?>();
    commands.send(_Command.claim);
    return await reply.future as LibraryRef?;
  }

  Future<void> close() async {
    if (!_closing) {
      _closing = true;
      if (_commands case final commands?) {
        final reply = _pending = Completer<Object?>();
        commands.send(_Command.close);
        await reply.future;
      }
    }
    await _exited.future;
  }
}

Future<void> _serve((SendPort, LibraryRef?, DateTime?) args) async {
  final (reply, requested, fixedTime) = args;
  final commands = ReceivePort();
  reply.send(commands.sendPort);
  DesktopOwnership? owner;
  StreamSubscription<void>? events;
  Timer? rescan;
  Future<void>? scan;
  var notified = false;
  var reportedFault = false;

  void fault() {
    if (!reportedFault) {
      reportedFault = true;
      reply.send(_Event.coordinationFault);
    }
  }

  void scanRequests() {
    if (notified || scan != null) return;
    scan = () async {
      try {
        if (await owner!.takeFocusRequests()) {
          notified = true;
          reply.send(_Event.focus);
        }
      } on AssetWeaveError {
        fault();
      }
    }().whenComplete(() => scan = null);
  }

  await for (final command in commands.cast<_Command>()) {
    try {
      switch (command) {
        case _Command.claim:
          if (owner == null) {
            final claimed = await DesktopOwnership.claim(
              requested ?? LibraryRef.resolve(),
              clock: fixedTime == null ? DateTime.now : () => fixedTime,
            );
            if (claimed != null) {
              owner = claimed;
              try {
                events = claimed.focusHints.listen(
                  (_) => scanRequests(),
                  onError: (_) => fault(),
                );
              } on FileSystemException {
                fault();
              }
              rescan = Timer.periodic(
                const Duration(seconds: 1),
                (_) => scanRequests(),
              );
              scanRequests();
            }
          }
          reply.send((owner?.ref,));
        case _Command.acknowledgedFocus:
          notified = false;
          scanRequests();
        case _Command.close:
          rescan?.cancel();
          await events?.cancel();
          await scan;
          await owner?.close();
          Isolate.exit(reply, (null,));
      }
    } on AssetWeaveError catch (error) {
      reply.send((error,));
    } on FocusDeliveryFailure catch (error) {
      reply.send((error,));
    }
  }
}
