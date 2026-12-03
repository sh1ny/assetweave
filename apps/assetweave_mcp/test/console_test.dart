import 'dart:io';

import 'package:test/test.dart';

void main() {
  final target = File.fromUri(
    Directory.current.uri.resolve('bin/assetweave_mcp.dart'),
  ).absolute.path;
  const hangGuard = Timeout(Duration(minutes: 5));
  late Directory workingDirectory;

  setUp(() async {
    workingDirectory = await Directory.systemTemp.createTemp('assetweave cli ');
    addTearDown(() => workingDirectory.delete(recursive: true));
  });

  Future<ProcessResult> run(List<String> arguments) => Process.run(
    Platform.resolvedExecutable,
    [target, ...arguments],
    workingDirectory: workingDirectory.path,
  );

  test('help exits successfully from outside the checkout', () async {
    for (final option in ['--help', '-h']) {
      final result = await run([option]);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, startsWith('Usage: assetweave-mcp'));
      expect(result.stderr, isEmpty);
    }
  }, timeout: hangGuard);

  test('invalid invocations only write usage to stderr', () async {
    for (final arguments in <List<String>>[
      [],
      ['--unknown'],
      ['--help', '--unknown'],
    ]) {
      final result = await run(arguments);
      expect(result.exitCode, 64, reason: 'Arguments: $arguments');
      expect(result.stdout, isEmpty);
      expect(result.stderr, contains('Usage: assetweave-mcp'));
    }
  }, timeout: hangGuard);
}
