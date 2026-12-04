import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';

/// Test the bundled SQLite through the same library open and project operations.
Future<void> runSelfTest() async {
  final temporary = await Directory.systemTemp.createTemp('assetweave-mcp-');
  try {
    final core = await AssetWeave.open(
      LibraryRef(temporary.path),
      channel: Channel.agent,
    );
    try {
      final project = core.createProject(CreateProjectInput(name: 'Self-test'));
      final page = core.listProjects();
      final read = core.getProject(project.id);
      if (page.items.single.id != project.id || read.name != project.name) {
        throw StateError('The self-test project did not round-trip.');
      }
    } finally {
      core.close();
    }
  } finally {
    await temporary.delete(recursive: true);
  }
}
