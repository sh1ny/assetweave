import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_mcp/src/server.dart';
import 'package:assetweave_mcp/src/self_test.dart';
import 'package:assetweave_mcp/src/transport.dart';

const _usage =
    'Usage: assetweave-mcp [--library <path>] '
    '[--project <uuid>] [--self-test]\n'
    '       assetweave-mcp --help';

Future<void> main(List<String> arguments) async {
  if (arguments.length == 1 &&
      (arguments.single == '--help' || arguments.single == '-h')) {
    stdout.writeln('$_usage\n$assetWeaveName MCP executable');
    return;
  }

  final options = _Options.parse(arguments);
  if (options == null) {
    stderr.writeln('Invalid AssetWeave MCP arguments.\n$_usage');
    exitCode = 64;
    return;
  }

  final captureReaders = !options.selfTest && Platform.isWindows
      ? CaptureReaderPool(limit: 2)
      : null;

  try {
    if (options.selfTest) {
      await runSelfTest();
      stderr.writeln('ok');
    } else {
      await serveMcp(
        options.libraryPath,
        diagnostic: stderr.writeln,
        serve: (core) => serveStdio(core, projectId: options.projectId),
        requireExistingCatalog: options.projectId != null,
        captureReaders: captureReaders,
      );
    }
  } catch (_) {
    stderr.writeln(
      options.selfTest
          ? 'AssetWeave MCP self-test failed.'
          : 'AssetWeave MCP stopped unexpectedly.',
    );
    exitCode = 1;
  }
  if (!options.selfTest) await finishConsole(captureReaders);
}

final class _Options {
  const _Options(this.libraryPath, this.projectId, this.selfTest);

  final String? libraryPath;
  final String? projectId;
  final bool selfTest;

  static _Options? parse(List<String> arguments) {
    String? library;
    String? project;
    var selfTest = false;
    for (var i = 0; i < arguments.length; i++) {
      switch (arguments[i]) {
        case '--library' when library == null && i + 1 < arguments.length:
          final value = arguments[++i];
          if (value.startsWith('-')) return null;
          library = value;
        case '--project' when project == null && i + 1 < arguments.length:
          final value = arguments[++i];
          if (!isProjectId(value)) return null;
          // Only workspace_info uses the launch binding.
          project = value;
        case '--self-test' when !selfTest:
          selfTest = true;
        default:
          return null;
      }
    }
    return _Options(library, project, selfTest);
  }
}
