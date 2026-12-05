import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_core/src/library.dart' show Library;
import 'package:assetweave_core/src/store/startup_wait.dart';
import 'package:assetweave_mcp/src/server.dart';
import 'package:assetweave_mcp/src/transport.dart';

Future<void> main(List<String> arguments) async {
  final [path, eventPath, mode] = arguments;
  final release = File(eventPath);
  final now = DateTime.utc(2026, 12, 5);
  var elapsed = Duration.zero;
  var attempted = false;
  await serveMcp(
    path,
    diagnostic: stderr.writeln,
    serve: serveStdio,
    open: (path) async {
      if (attempted) {
        throw StateError('The console tried to reopen the library.');
      }
      attempted = true;
      final probe = await Library.open(
        path!,
        wait: StartupWait(
          elapsed: () => elapsed,
          pause: (_) async {
            final ready = release.parent.watch().firstWhere(
              (event) => event.path == release.path,
            );
            stderr.writeln('Waiting for the catalog upgrade lock.');
            await stderr.flush();
            await ready;
            if (mode == 'expire') elapsed += const Duration(seconds: 30);
          },
        ),
      );
      probe.close();
      final core = await AssetWeave.open(
        LibraryRef(path),
        channel: Channel.agent,
        clock: () => now,
      );
      return (core: core, warning: core.location.warning);
    },
  );
}
