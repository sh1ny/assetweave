import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';

const _usage = 'Usage: assetweave-mcp --help';

void main(List<String> arguments) {
  if (arguments.length == 1 &&
      (arguments.single == '--help' || arguments.single == '-h')) {
    stdout.writeln('$_usage\n$assetWeaveName MCP executable');
    return;
  }
  stderr.writeln('Expected --help or -h.\n$_usage');
  exitCode = 64;
}
