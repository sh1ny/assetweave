import 'package:assetweave_core/assetweave_core.dart';

typedef OpenedLibrary = ({AssetWeave core, String? warning});
// The startup future settles once. Its result succeeds or throws the same
// library refusal on each call, even if the caller starts after stdin EOF.
typedef CoreReady = Future<AssetWeave Function()>;

Future<OpenedLibrary> _openLibrary(String? path) async {
  final core = await AssetWeave.open(
    LibraryRef.resolve(explicitPath: path),
    channel: Channel.agent,
  );
  return (core: core, warning: core.location.warning);
}

/// Starts discovery while the one library open is in progress.
Future<void> serveMcp(
  String? path, {
  required void Function(String) diagnostic,
  required Future<void> Function(CoreReady) serve,
  Future<OpenedLibrary> Function(String?) open = _openLibrary,
}) async {
  AssetWeave? library;
  Future<AssetWeave Function()> openOnce() async {
    try {
      final opened = await open(path);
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
    } finally {
      diagnostic('AssetWeave MCP ready on stdio.');
    }
  }

  final ready = openOnce();
  try {
    await serve(ready);
  } finally {
    try {
      await ready;
    } finally {
      library?.close();
    }
  }
}
