import 'dart:ffi';
import 'dart:io';

Future<void> main() async {
  if (Abi.current() != Abi.windowsX64) {
    stderr.writeln('Run this build on Windows x64.');
    exitCode = 64;
    return;
  }

  final workspace = Platform.script.resolve('../');
  final app = workspace.resolve('apps/assetweave_app/');
  final cli = workspace.resolve('apps/assetweave_mcp/');
  final cliBuild = workspace.resolve('build/mcp/');

  exitCode = await _build(
    'flutter',
    ['build', 'windows', '--release', '--no-pub'],
    workingDirectory: app,
    output: app.resolve('build/windows/x64/runner/Release/'),
    runInShell: true,
  );
  if (exitCode != 0) return;

  exitCode = await _build(
    Platform.resolvedExecutable,
    [
      'build',
      'cli',
      '--target',
      'bin/assetweave_mcp.dart',
      '--output',
      cliBuild.toFilePath(),
    ],
    workingDirectory: cli,
    output: cliBuild.resolve('bundle/'),
  );
}

Future<int> _build(
  String executable,
  List<String> arguments, {
  required Uri workingDirectory,
  required Uri output,
  bool runInShell = false,
}) async {
  final directory = Directory.fromUri(output);
  if (await directory.exists()) await directory.delete(recursive: true);

  var code = 1;
  try {
    final process = await Process.start(
      executable,
      arguments,
      workingDirectory: workingDirectory.toFilePath(),
      runInShell: runInShell,
      mode: ProcessStartMode.inheritStdio,
    );
    code = await process.exitCode;
    return code;
  } finally {
    if (code != 0 && await directory.exists()) {
      await directory.delete(recursive: true);
    }
  }
}
