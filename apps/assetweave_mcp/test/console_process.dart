import 'dart:io';

final _package = Directory.current.absolute;
final _target = _package.uri.resolve('bin/assetweave_mcp.dart').toFilePath();
final _compiled = Platform.environment['ASSETWEAVE_MCP_TEST_EXE'];

String childPath(Directory parent, String relative) =>
    parent.uri.resolve(relative).toFilePath();

Map<String, String> testEnvironment(Directory directory) => {
  'APPDATA': childPath(directory, 'roaming'),
  'LOCALAPPDATA': childPath(directory, 'local'),
  'ASSETWEAVE_DATA_DIR': childPath(directory, 'fallback library'),
};

Future<Process> startConsole(
  List<String> options,
  Directory directory, {
  Map<String, String> environment = const {},
}) => Process.start(
  _compiled ?? Platform.resolvedExecutable,
  [
    if (_compiled == null) ...['run', '--verbosity=error', _target],
    ...options,
  ],
  workingDirectory: (_compiled == null ? _package : directory).path,
  environment: {...testEnvironment(directory), ...environment},
);

Future<ProcessResult> runConsole(
  List<String> options,
  Directory directory, {
  bool useNativeAssets = false,
  Map<String, String> environment = const {},
}) => Process.run(
  _compiled ?? Platform.resolvedExecutable,
  [
    if (_compiled == null) ...[
      if (useNativeAssets) ...['run', '--verbosity=error'],
      _target,
    ],
    ...options,
  ],
  workingDirectory:
      (_compiled == null && useNativeAssets ? _package : directory).path,
  environment: {...testEnvironment(directory), ...environment},
);

File relativeToChild(Directory directory, String path) =>
    File(childPath(_compiled == null ? _package : directory, path));
