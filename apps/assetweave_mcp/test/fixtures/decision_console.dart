import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_mcp/src/server.dart';
import 'package:assetweave_mcp/src/transport.dart';

import 'decision_time.dart';

Future<void> main(List<String> arguments) async {
  final [library, instant] = arguments;
  final time = DecisionTime(DateTime.parse(instant));
  await serveMcp(
    library,
    diagnostic: stderr.writeln,
    serve: serveStdio,
    open: (_) async => (
      core: await AssetWeave.open(
        LibraryRef(library).requireCatalog(),
        channel: Channel.agent,
        clock: time.now,
        exportWait: time.exportWait,
      ),
      warning: null,
    ),
  );
  await finishConsole(null);
}
