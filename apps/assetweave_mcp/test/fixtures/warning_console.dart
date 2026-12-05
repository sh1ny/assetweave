import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_mcp/src/server.dart';
import 'package:assetweave_mcp/src/transport.dart';

Future<void> main(List<String> arguments) => serveMcp(
  arguments.single,
  diagnostic: stderr.writeln,
  serve: serveStdio,
  open: (path) async {
    final core = await AssetWeave.open(
      LibraryRef(path!),
      channel: Channel.agent,
      clock: () => DateTime.utc(2026, 12, 4),
    );
    return (
      core: core,
      warning: 'AssetWeave could not check all synced folders.',
    );
  },
);
