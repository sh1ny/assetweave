import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';

typedef OpenedLibrary = ({AssetWeave core, String? warning});

Future<OpenedLibrary> _openLibrary(String? path) async {
  final core = await AssetWeave.open(
    LibraryRef.resolve(explicitPath: path),
    channel: Channel.agent,
  );
  return (core: core, warning: core.location.warning);
}

/// Sets up the location once, before the transport starts reading requests.
Future<void> serveMcp(
  String? path, {
  required void Function(String) diagnostic,
  required Future<void> Function(AssetWeave Function()) serve,
  Future<OpenedLibrary> Function(String?) open = _openLibrary,
}) async {
  AssetWeave? library;
  try {
    late final AssetWeave Function() core;
    String? warning;
    try {
      final opened = await open(path);
      library = opened.core;
      core = () => opened.core;
      warning = opened.warning;
    } on AssetWeaveError catch (error) {
      diagnostic('AssetWeave MCP could not open the library.');
      core = () => throw error;
    }

    if (warning != null) diagnostic(warning);
    if (library case final opened? when Platform.isWindows) {
      await _reportContent(opened, diagnostic);
    }
    diagnostic('AssetWeave MCP ready on stdio.');
    await serve(core);
  } finally {
    library?.close();
  }
}

Future<void> _reportContent(
  AssetWeave core,
  void Function(String) diagnostic,
) async {
  final ContentRecovery report;
  try {
    report = await core.reconcileContent();
  } on AssetWeaveError {
    diagnostic('AssetWeave content reconciliation could not complete.');
    return;
  }
  final counts = [
    if (report.incompleteStaging.isNotEmpty)
      'incomplete staging: ${report.incompleteStaging.length}',
    if (report.publishedOrphans.isNotEmpty)
      'published orphans: ${report.publishedOrphans.length}',
    if (report.unavailableRegistered.isNotEmpty)
      'unavailable registered: ${report.unavailableRegistered.length}',
  ];
  if (counts.isNotEmpty) {
    diagnostic('AssetWeave content reconciliation: ${counts.join('; ')}.');
  }
}
