import 'dart:io';
import 'dart:isolate';

import 'package:assetweave_core/assetweave_core.dart';

/// One owner per core host generation. A killed host cannot strand a lock in
/// the desktop process: the supervisor closes this owner before reconnecting.
final class CaptureLeaseOwner {
  CaptureLeaseOwner._(this.commands, this._exited);

  static Future<CaptureLeaseOwner> start() async {
    final control = ReceivePort();
    final exited = ReceivePort();
    try {
      await Isolate.spawn(
        _serve,
        control.sendPort,
        onExit: exited.sendPort,
        onError: control.sendPort,
        debugName: 'AssetWeave capture leases',
      );
      final done = exited.first;
      try {
        final commands = await Future.any<Object?>([control.first, done]);
        if (commands is SendPort) return CaptureLeaseOwner._(commands, done);
        await done;
        throw const AssetWeaveError.unavailable(
          'AssetWeave could not start capture coordination.',
        );
      } finally {
        control.close();
      }
    } catch (_) {
      control.close();
      exited.close();
      rethrow;
    }
  }

  final SendPort commands;
  final Future<Object?> _exited;

  Future<void> close() async {
    commands.send(null);
    await _exited;
  }

  static Future<void> _serve(SendPort ready) async {
    final requests = ReceivePort();
    final leases = <int, CoordinationLease>{};
    var next = 0;
    ready.send(requests.sendPort);
    try {
      await for (final event in requests) {
        if (event == null) break;
        final (reply, command) = event as (SendPort, Object);
        try {
          switch (command) {
            case (
              final String library,
              final String operationId,
              final bool create,
            ):
              final lease = await openCaptureLease(
                library,
                operationId,
                create: create,
              );
              if (lease == null) {
                reply.send(null);
              } else {
                final id = next++;
                leases[id] = lease;
                reply.send(id);
              }
            case (final int id, final FileLock mode):
              reply.send(await leases[id]!.tryAcquire(mode));
            case (final int id, _LeaseAction.unlock):
              await leases[id]!.unlock();
              reply.send(null);
            case (final int id, _LeaseAction.close):
              await leases[id]!.close();
              leases.remove(id);
              reply.send(null);
          }
        } on AssetWeaveError catch (error) {
          reply.send(error);
        }
      }
    } finally {
      requests.close();
      await Future.wait(leases.values.map((lease) => lease.close()));
    }
  }
}

enum _LeaseAction { unlock, close }

final class RemoteCaptureLeases {
  const RemoteCaptureLeases(this._commands);

  final SendPort _commands;

  Future<CoordinationLease?> open(
    String library,
    String operationId, {
    required bool create,
  }) async {
    final id = await _call<int?>((library, operationId, create));
    return id == null ? null : _RemoteLease(this, id);
  }

  Future<T> _call<T>(Object command) async {
    final reply = ReceivePort();
    _commands.send((reply.sendPort, command));
    final result = await reply.first;
    if (result is AssetWeaveError) throw result;
    return result as T;
  }
}

final class _RemoteLease implements CoordinationLease {
  const _RemoteLease(this._owner, this._id);

  final RemoteCaptureLeases _owner;
  final int _id;

  @override
  Future<bool> tryAcquire(FileLock mode) => _owner._call((_id, mode));
  @override
  Future<void> unlock() => _owner._call((_id, _LeaseAction.unlock));
  @override
  Future<void> close() => _owner._call((_id, _LeaseAction.close));
}
