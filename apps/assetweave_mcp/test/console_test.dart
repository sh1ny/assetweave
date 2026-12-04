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
    expect(
      await Directory(testEnvironment(workingDirectory)['ASSETWEAVE_DATA_DIR']!)
          .exists(),
      false,
    );
  }, timeout: hangGuard);

  test('self-test succeeds without touching the configured library', () async {
    final catalog = childPath(workingDirectory, 'existing library');
    final app = await AssetWeave.open(
      LibraryRef(catalog),
      channel: Channel.app,
      clock: () => DateTime.utc(2026, 12, 4),
    );
    addTearDown(app.close);
    final kept = app.createProject(CreateProjectInput(name: 'Keep'));
    final temporary = await Directory(childPath(workingDirectory, 'temporary'))
        .create();
    final result = await runConsole(
      ['--self-test'],
      workingDirectory,
      useNativeAssets: true,
      environment: {
        'ASSETWEAVE_DATA_DIR': catalog,
        'TMP': temporary.path,
        'TEMP': temporary.path,
      },
    );
    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(result.stdout, isEmpty);
    expect((result.stderr as String).trim(), 'ok');
    expect(await temporary.list().isEmpty, true);
    expect(app.listProjects().items.map((item) => item.id), [kept.id]);
    expect(app.watermark, 1);
  }, timeout: hangGuard);

  test(
    'self-test fails without disclosing an unusable temporary path',
    () async {
      final missing = childPath(workingDirectory, 'missing temp');
      final result = await runConsole(
        ['--self-test'],
        workingDirectory,
        environment: {'TMP': missing, 'TEMP': missing},
      );
      expect(result.exitCode, 1, reason: '${result.stderr}');
      expect(result.stdout, isEmpty);
      expect(
        (result.stderr as String).trim(),
        'AssetWeave MCP self-test failed.',
      );
      expect(await Directory(missing).exists(), false);
    },
    timeout: hangGuard,
  );
}
