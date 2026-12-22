import 'dart:io';

/// Starts a test program on the Dart VM, not through `dart run`. Each
/// `dart run` points the shared `.dart_tool/native_assets.yaml` at its own copy
/// of the SQLite DLL and deletes that copy on exit, which can break a program
/// starting at the same time. This one uses the copy `dart test` keeps.
Future<Process> startDart(List<String> arguments) => Process.start(
  File(Platform.resolvedExecutable).absolute.uri
      .resolve('dartvm.exe')
      .toFilePath(),
  arguments,
  workingDirectory: Directory.current.path,
);
