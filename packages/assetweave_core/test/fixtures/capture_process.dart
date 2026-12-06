import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_core/src/capture/capture_service.dart';
import 'package:assetweave_core/src/library.dart' show Library;
import 'package:assetweave_core/src/mutation/mutation.dart' show MutationEngine;

Future<void> main(List<String> args) async {
  final [path, projectId, assetId, operationId, source, at] = args;
  final clock = DateTime.parse(at);
  final library = await Library.open(path);
  try {
    final capture = CaptureService(
      library,
      MutationEngine(
        library.database,
        channel: Channel.app,
        clock: () => clock,
      ),
      afterPublish: (manifest) async {
        stdout.writeln(manifest.artifactId);
        await stdout.flush();
        await stdin.drain<void>();
      },
    );
    await capture.capture(
      CaptureInput(
        operationId: operationId,
        projectId: projectId,
        assetId: assetId,
        name: 'Captured art',
        kind: 'opaque',
        sources: [FileSource(source)],
      ),
    );
  } finally {
    library.close();
  }
}
