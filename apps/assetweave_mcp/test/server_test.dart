import 'dart:async';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_mcp/src/server.dart';
import 'package:test/test.dart';

void main() {
  test('Transport starts before the library has opened', () async {
    final opened = Completer<OpenedLibrary>();
    final diagnostics = <String>[];
    var started = false;
    final serving = serveMcp(
      null,
      diagnostic: diagnostics.add,
      serve: (_) async => started = true,
      open: (_) => opened.future,
    );
    // Drain queued startup work, without resolving the opener.
    await Future<void>(() {});
    final discoveryBeforeOpen = started;
    final diagnosticsBeforeOpen = diagnostics.toList();
    opened.completeError(const AssetWeaveError.unavailable('Restart MCP.'));
    await serving;
    expect(discoveryBeforeOpen, isTrue);
    expect(diagnosticsBeforeOpen, isEmpty);
    expect(diagnostics.last, 'AssetWeave MCP ready on stdio.');
  });
}
