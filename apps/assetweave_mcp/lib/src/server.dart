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
    diagnostic('AssetWeave MCP ready on stdio.');
    await serve(core);
  } finally {
    library?.close();
  }
}
