@TestOn('windows')
library;

import 'dart:io';

import 'package:test/test.dart';

void main() {
  final tool = Directory.current.uri.resolve('tool/');
  final smoke = File.fromUri(tool.resolve('check_clean_machine.ps1')).path;
  final system = Platform.environment['SystemRoot']!;
  const hangGuard = Timeout(Duration(minutes: 5));
  late Directory fixture;

  setUp(() async {
    fixture = await Directory.systemTemp.createTemp('assetweave tools ');
    addTearDown(() => fixture.delete(recursive: true));
  });

  Future<ProcessResult> check(String app, String console) => Process.run(
    '$system\\System32\\WindowsPowerShell\\v1.0\\powershell.exe',
    [
      '-NoProfile',
      '-NonInteractive',
      '-ExecutionPolicy',
      'Bypass',
      '-File',
      smoke,
      '-AppExecutable',
      app,
      '-McpExecutable',
      console,
    ],
    workingDirectory: fixture.path,
  );

  test('missing input is rejected before either program starts', () async {
    final app = File.fromUri(fixture.uri.resolve('unlaunchable.exe'));
    await app.create();
    final result = await check(app.path, 'absent.exe');
    expect(result.exitCode, isNonZero);
    expect(result.stderr, contains('MCP executable not found: absent.exe'));
  }, timeout: hangGuard);

  test('a failed help process is named', () async {
    final app = File.fromUri(fixture.uri.resolve('unlaunchable.exe'));
    await app.create();
    final console = '$system\\System32\\where.exe';
    final result = await check(app.path, console);
    expect(result.exitCode, isNonZero);
    expect(result.stderr, contains('where.exe --help exited with code'));
  }, timeout: hangGuard);

  test('successful exit without AssetWeave usage is rejected', () async {
    final app = File.fromUri(fixture.uri.resolve('unlaunchable.exe'));
    await app.create();
    final where = await Process.run('$system\\System32\\where.exe', [
      'git.exe',
    ]);
    expect(where.exitCode, 0, reason: '${where.stderr}');
    final git = (where.stdout as String).trim().split(RegExp(r'\r?\n')).first;
    final result = await check(app.path, git);
    expect(result.exitCode, isNonZero);
    expect(
      result.stderr,
      contains('git.exe --help did not print AssetWeave usage'),
    );
  }, timeout: hangGuard);

  test(
    'a failed rebuild removes the old app and does not start the console build',
    () async {
      final release = File.fromUri(fixture.uri.resolve('tool/release.dart'));
      await release.parent.create();
      await File.fromUri(tool.resolve('release.dart')).copy(release.path);
      final oldApp = File.fromUri(
        fixture.uri.resolve(
          'apps/assetweave_app/build/windows/x64/runner/Release/AssetWeave.exe',
        ),
      );
      final oldConsole = File.fromUri(
        fixture.uri.resolve('build/mcp/bundle/bin/assetweave_mcp.exe'),
      );
      for (final artifact in [oldApp, oldConsole]) {
        await artifact.parent.create(recursive: true);
        await artifact.writeAsString('previous build');
      }
      final result = await Process.run(Platform.resolvedExecutable, [
        release.path,
      ], workingDirectory: fixture.path);
      expect(result.exitCode, isNonZero);
      expect(
        '${result.stdout}${result.stderr}',
        contains('No pubspec.yaml file found'),
      );
      expect(await oldApp.exists(), isFalse);
      expect(await oldConsole.readAsString(), 'previous build');
    },
    timeout: hangGuard,
  );
}
