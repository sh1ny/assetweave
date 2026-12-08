import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';

typedef OpenedLibrary = ({AssetWeave core, String? warning});
// The startup future settles once. Its result succeeds or throws the same
// library refusal on each call, even if the caller starts after stdin EOF.
typedef CoreReady = Future<AssetWeave Function()>;

Future<OpenedLibrary> _openLibrary(
  String? path,
  CaptureReaderPool? readers,
  bool requireExistingCatalog,
) async {
  final ref = LibraryRef.resolve(explicitPath: path);
  final core = await AssetWeave.open(
    requireExistingCatalog ? ref.requireCatalog() : ref,
    channel: Channel.agent,
    captureReaders: readers,
  );
  return (core: core, warning: core.location.warning);
}

Future<ContentRecovery> _reconcile(AssetWeave core) => core.reconcileContent();

/// Starts discovery while the one library open is in progress.
Future<void> serveMcp(
  String? path, {
  required void Function(String) diagnostic,
  required Future<void> Function(CoreReady) serve,
  Future<OpenedLibrary> Function(String?)? open,
  CaptureReaderPool? captureReaders,
  bool requireExistingCatalog = false,
  Future<ContentRecovery> Function(AssetWeave) reconcile = _reconcile,
}) async {
  AssetWeave? library;
  Future<AssetWeave Function()> openOnce() async {
    try {
      final opened =
          await (open?.call(path) ??
              _openLibrary(path, captureReaders, requireExistingCatalog));
      library = opened.core;
      if (opened.warning case final warning?) diagnostic(warning);
      return () => opened.core;
    } on AssetWeaveError catch (error) {
      diagnostic('AssetWeave MCP could not open the library.');
      return () => throw error;
    } catch (_) {
      diagnostic('AssetWeave MCP could not open the library.');
      return () => throw const AssetWeaveError.unavailable(
        'AssetWeave could not open the library. Restart the AssetWeave MCP server to try again.',
      );
    }
  }

  final ready = openOnce();
  final startup = ready.then((_) async {
    if (library case final core? when Platform.isWindows) {
      // Let tool continuations run before taking the scan's catalog snapshot.
      await Future<void>(() {});
      await _reportContent(core, diagnostic, reconcile);
    }
    diagnostic('AssetWeave MCP ready on stdio.');
  });
  try {
    await serve(ready);
  } finally {
    try {
      await startup;
    } finally {
      library?.close();
    }
  }
}

/// Call only after serving has drained replies and closed the library.
Future<Never> finishConsole(CaptureReaderPool? readers) async {
  await stdout.flush();
  await stderr.flush();
  readers?.detachClosing();
  // The kernel closes any handles still inside an abandoned native read.
  exit(exitCode);
}

Future<void> _reportContent(
  AssetWeave core,
  void Function(String) diagnostic,
  Future<ContentRecovery> Function(AssetWeave) reconcile,
) async {
  final ContentRecovery report;
  try {
    report = await reconcile(core);
  } catch (_) {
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
