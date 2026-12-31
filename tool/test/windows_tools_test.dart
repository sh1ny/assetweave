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

  test('a failed rebuild removes the old app and does not start the console build', () async {
    final release = File.fromUri(fixture.uri.resolve('tool/release.dart'));
    await release.parent.create();
    await File.fromUri(tool.resolve('release.dart')).copy(release.path);
    const inputs = 'packages/assetweave_core/test/fixtures/';
    for (final name in [
      'glb.dart',
      'display_models.dart',
      'model_proof.dart',
    ]) {
      final copy = File.fromUri(fixture.uri.resolve('$inputs$name'));
      await copy.parent.create(recursive: true);
      await File.fromUri(tool.resolve('../$inputs$name')).copy(copy.path);
    }
    await File.fromUri(fixture.uri.resolve('pubspec.yaml'))
        .writeAsString('name: failed_release_fixture\nversion: 0.1.0\n');
    final app = fixture.uri.resolve('apps/assetweave_app/');
    final target = File.fromUri(app.resolve('lib/main.dart'));
    await target.parent.create(recursive: true);
    await target.writeAsString('void main() {}');
    await File.fromUri(app.resolve('pubspec.yaml')).writeAsString('''
name: build_failure_fixture
environment:
  sdk: '3.14.3'
dependencies:
  flutter:
    sdk: flutter
''');
    final cmake = File.fromUri(app.resolve('windows/CMakeLists.txt'));
    await cmake.parent.create();
    await cmake.writeAsString(r'''
cmake_minimum_required(VERSION 3.14)
project(build_failure_fixture NONE)
set(output "${CMAKE_BINARY_DIR}/runner/Release")
if(EXISTS "${output}/AssetWeave.exe")
  message(FATAL_ERROR "old output was not removed before configuring")
endif()
file(MAKE_DIRECTORY "${output}")
file(WRITE "${output}/AssetWeave.exe" "partial build")
message(FATAL_ERROR "injected configure failure after writing partial output")
''');
    final resolve = await Process.run(
      'flutter',
      ['pub', 'get', '--offline'],
      workingDirectory: app.toFilePath(),
      runInShell: true,
    );
    expect(resolve.exitCode, 0, reason: '${resolve.stdout}${resolve.stderr}');

    final oldApp = File.fromUri(
      app.resolve('build/windows/x64/runner/Release/AssetWeave.exe'),
    );
    final oldConsole = File.fromUri(
      fixture.uri.resolve('build/mcp/bundle/bin/assetweave_mcp.exe'),
    );
    final oldZip = File.fromUri(
      fixture.uri.resolve('build/release/AssetWeave-0.1.0-windows-x64.zip'),
    );
    for (final artifact in [oldApp, oldConsole, oldZip]) {
      await artifact.parent.create(recursive: true);
      await artifact.writeAsString('previous build');
    }
    final result = await Process.run(Platform.resolvedExecutable, [
      '--packages=${tool.resolve('../.dart_tool/package_config.json').toFilePath()}',
      release.path,
    ], workingDirectory: fixture.path);
    expect(result.exitCode, isNonZero);
    expect(
      '${result.stdout}${result.stderr}',
      contains('injected configure failure after writing partial output'),
    );
    expect(await oldApp.exists(), isFalse);
    expect(await oldConsole.readAsString(), 'previous build');
    expect(await oldZip.exists(), isFalse);
  }, timeout: hangGuard);
}
