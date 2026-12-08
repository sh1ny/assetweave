import 'dart:async';
import 'dart:collection';

import 'package:assetweave_core/assetweave_core.dart';

final class ThumbnailTicket {
  ThumbnailTicket._(this.id, this.width, this.height, this._cancel);
  final String id;
  final int width;
  final int height;
  final void Function(ThumbnailTicket) _cancel;
  final _reply = Completer<ArtworkFrame?>();
  Future<ArtworkFrame?> get result => _reply.future;
  void cancel() => _cancel(this);
}

/// The grid owns one queue. Cancelling an offscreen tile clears its queued
/// work but does not free a live call's slot until the host actually returns.
final class ThumbnailQueue {
  ThumbnailQueue(this._read);
  final Future<ArtworkFrame> Function(String id, int width, int height) _read;
  final _waiting = Queue<ThumbnailTicket>();
  final _active = <ThumbnailTicket>{};
  bool _closed = false;

  ThumbnailTicket request(String id, int width, int height) {
    final ticket = ThumbnailTicket._(id, width, height, _cancel);
    if (_closed) {
      ticket._reply.complete(null);
      return ticket;
    }
    _waiting.addLast(ticket);
    _advance();
    return ticket;
  }

  void _cancel(ThumbnailTicket ticket) {
    _waiting.remove(ticket);
    if (!ticket._reply.isCompleted) ticket._reply.complete(null);
  }

  void _advance() {
    while (!_closed && _active.length < 2 && _waiting.isNotEmpty) {
      final ticket = _waiting.removeFirst();
      _active.add(ticket);
      unawaited(_finish(ticket));
    }
  }

  Future<void> _finish(ThumbnailTicket ticket) async {
    try {
      final frame = await _read(ticket.id, ticket.width, ticket.height);
      if (!ticket._reply.isCompleted) ticket._reply.complete(frame);
    } on Exception catch (error, stack) {
      if (!ticket._reply.isCompleted) ticket._reply.completeError(error, stack);
    } finally {
      _active.remove(ticket);
      _advance();
    }
  }

  void dispose() {
    _closed = true;
    while (_waiting.isNotEmpty) {
      _waiting.removeFirst()._reply.complete(null);
    }
    for (final ticket in _active) {
      if (!ticket._reply.isCompleted) ticket._reply.complete(null);
    }
  }
}
