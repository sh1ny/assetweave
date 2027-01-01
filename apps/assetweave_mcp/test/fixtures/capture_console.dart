import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_mcp/src/server.dart';
import 'package:assetweave_mcp/src/transport.dart';

Future<void> main(List<String> arguments) async {
  final [path, port, at] = arguments;
  final clock = DateTime.parse(at);
  final socket = await Socket.connect(
    InternetAddress.loopbackIPv4,
    int.parse(port),
  );
  final gates = _Gates(socket);
  final readers = CaptureReaderPool(
    limit: 2,
    open: () => _GatedReader(gates),
    waitForRead: gates.waitForRead,
  );
  await serveMcp(
    path,
    diagnostic: stderr.writeln,
    serve: serveStdio,
    open: (_) async => (
      core: await AssetWeave.open(
        LibraryRef(path),
        channel: Channel.agent,
        clock: () => clock,
        captureReaders: readers,
        freeBytes: (_) => gates.free,
      ),
      warning: null,
    ),
  );
  await gates.shutdown();
  await finishConsole(readers);
}

final class _Gates {
  _Gates(this.socket) {
    _events = socket
        .cast<List<int>>()
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((event) {
          switch (event) {
            case 'short':
              free = 1;
              socket.writeln('short');
            case 'unknown':
              free = null;
              socket.writeln('unknown');
            case 'arm':
              _expireNextRead = true;
              socket.writeln('armed');
            case 'resume':
              resume.complete();
            case 'expire':
              deadline.completeError(
                TimeoutException('injected read deadline'),
              );
            case 'release':
              release.complete();
          }
        });
  }

  final Socket socket;
  int? free;
  final resume = Completer<void>();
  final release = Completer<void>();
  final deadline = Completer<bool>();
  bool _expireNextRead = false;
  late final StreamSubscription<String> _events;

  Future<bool> waitForRead(Future<bool> read) {
    if (!_expireNextRead) return read;
    _expireNextRead = false;
    return Future.any([read, deadline.future]);
  }

  Future<void> shutdown() async {
    socket.destroy();
    await _events.cancel();
  }
}

final class _GatedReader implements CaptureSourceReader {
  _GatedReader(this.gates);

  final _Gates gates;
  final _done = Completer<void>();
  WindowsCaptureReader? _native;
  bool _stalled = false;
  RawReceivePort? _liveness;

  @override
  Future<void> get closed => _done.future;

  @override
  Stream<List<int>> read(
    String path, {
    SourceFacts? expected,
    void Function(SourceFacts)? onOpen,
  }) async* {
    final leaf = File(path).uri.pathSegments.last;
    if (expected == null && leaf == 'active.bin') {
      gates.socket.writeln('active');
      await gates.resume.future;
    } else if (expected == null && leaf == 'stalled.bin') {
      _stalled = true;
      _liveness = RawReceivePort();
      gates.socket.writeln('stalled');
      await gates.release.future;
      return;
    }
    yield* (_native ??= WindowsCaptureReader()).read(
      path,
      expected: expected,
      onOpen: onOpen,
    );
  }

  @override
  void close() {
    unawaited(() async {
      if (_stalled) {
        gates.socket.writeln('still-closing');
        await gates.release.future;
        _liveness!.close();
        gates.socket.writeln('closed');
      }
      if (_native case final reader?) {
        reader.close();
        await reader.closed;
      }
      _done.complete();
    }());
  }

  @override
  void detach() => _native?.detach();
}
