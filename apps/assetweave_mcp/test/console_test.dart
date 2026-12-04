import 'dart:io';

import 'package:test/test.dart';
import 'package:assetweave_core/assetweave_core.dart';

import 'console_process.dart';

void main() {
  const hangGuard = Timeout(Duration(minutes: 5));
  late Directory workingDirectory;

  setUp(() async {
    workingDirectory = await Directory.systemTemp.createTemp('assetweave cli ');
    addTearDown(() => workingDirectory.delete(recursive: true));
  });


  test('help exits successfully from outside the checkout', () async {
    for (final option in ['--help', '-h']) {
      final result = await runConsole([option], workingDirectory);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, startsWith('Usage: assetweave-mcp'));
      expect(result.stderr, isEmpty);
    }
  }, timeout: hangGuard);

  test('invalid invocations only write usage to stderr', () async {
    for (final arguments in <List<String>>[
      ['--unknown'],
      ['--help', '--unknown'],
      ['--library'],
      ['--library', '--project'],
      ['--project'],
      ['--project', 'PRIVATE invalid id'],
      ['--version'],
    ]) {
      final result = await runConsole(arguments, workingDirectory);
      expect(result.exitCode, 64, reason: 'Arguments: $arguments');
      expect(result.stdout, isEmpty);
      expect(result.stderr, contains('Usage: assetweave-mcp'));
      expect(result.stderr, isNot(contains('PRIVATE invalid id')));
    }
  }, timeout: hangGuard);
}
