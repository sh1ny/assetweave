import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_mcp/src/server.dart';
import 'package:assetweave_mcp/src/transport.dart';

Future<void> main(List<String> arguments) async {
  final [path, eventPath, at] = arguments;
  final now = DateTime.parse(at);
  await serveMcp(
    path,
    diagnostic: stderr.writeln,
    serve: serveStdio,
    open: (path) async => (
      core: await AssetWeave.open(
        LibraryRef(path!),
        channel: Channel.agent,
        clock: () => now,
      ),
      warning: null,
    ),
    reconcile: (core) async {
      final gate = await File(eventPath).open(mode: FileMode.append);
      try {
        await gate.lock(FileLock.blockingExclusive, 0, 1);
        return await core.reconcileContent();
      } finally {
        await gate.close();
      }
    },
  );
}
