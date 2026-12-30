import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_core/src/media/media_runtime.dart';
import 'package:assetweave_mcp/src/server.dart';
import 'package:assetweave_mcp/src/transport.dart';

Future<void> main(List<String> arguments) async {
  final [library, port, at] = arguments;
  final time = DateTime.parse(at);
  final socket = await Socket.connect(
    InternetAddress.loopbackIPv4,
    int.parse(port),
  );
  final flushed = Completer<void>();
  final verified = Completer<void>();
  var holdFlush = false;
  var holdVerify = false;
  var expireDecode = false;
  final control = utf8.decoder
      .bind(socket)
      .transform(const LineSplitter())
      .listen((event) {
        switch (event) {
          case 'expire decode':
            expireDecode = true;
            socket.writeln('armed');
          case 'hold flush':
            holdFlush = true;
            socket.writeln('armed');
          case 'hold verify':
            holdVerify = true;
            socket.writeln('armed');
          case 'release flush':
            flushed.complete();
          case 'release verify':
            verified.complete();
        }
      });

  Stream<List<int>> input() async* {
    yield* stdin;
    await Future<void>(() {});
    socket.writeln('eof');
  }

  try {
    await serveMcp(
      library,
      diagnostic: stderr.writeln,
      serve: (ready) => serveStdio(
        ready,
        input: input(),
        flushOutput: () async {
          await stdout.flush();
          if (holdFlush) {
            holdFlush = false;
            socket.writeln('flushing');
            await flushed.future;
          }
        },
      ),
      open: (_) async => (
        core: await AssetWeave.open(
          LibraryRef(library),
          channel: Channel.agent,
          clock: () => time,
          mediaRuntime: MediaRuntime(
            scheduleDecodeDeadline: (fire) {
              if (expireDecode) {
                expireDecode = false;
                scheduleMicrotask(fire);
              }
              return () {};
            },
            beforeVerify: () async {
              if (holdVerify) {
                holdVerify = false;
                socket.writeln('verifying');
                await verified.future;
              }
            },
          ),
        ),
        warning: null,
      ),
    );
  } finally {
    await socket.flush();
    socket.destroy();
    await control.cancel();
  }
  await finishConsole(null);
}
