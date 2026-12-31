@TestOn('windows')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import '../release.dart';

void main() {
  const hangGuard = Timeout(Duration(minutes: 5));
  const stem = 'AssetWeave-0.1.0-windows-x64';
  final system = Platform.environment['SystemRoot']!;
  late Directory scratch;
  late File archive;

  setUp(() async {
    scratch = await Directory.systemTemp.createTemp('AssetWeave zip test ');
    archive = File.fromUri(scratch.uri.resolve('$stem.zip'));
    addTearDown(() => scratch.delete(recursive: true));
  });

  Future<File> file(String path, [String contents = 'fixture']) async {
    final destination = File.fromUri(scratch.uri.resolve(path));
    await destination.parent.create(recursive: true);
    return destination.writeAsString(contents);
  }

  test('only an explicit Windows plan may omit app shader variants', () {
    final plan = <String, Object?>{
      'app': 'assetweave_app',
      'target': 'openglEs,vulkan',
      'variants': <Object?>[],
      'notes': [
        'The build cannot read the content of a file loaded at run time, so every scene feature a file could hold counts as reachable.',
      ],
    };
    expect(plannedShaders(plan), isEmpty);
    for (final change in [
      {'app': 'other_app'},
      {'target': 'metalIos'},
      {'variants': null},
      {
        'left_out': ['failed'],
      },
      {
        'notes': [
          'The build cannot read wood.fmat, so the materials drawn with them use the generic variants.',
        ],
      },
    ]) {
      expect(() => plannedShaders({...plan, ...change}), throwsStateError);
    }
    expect(
      plannedShaders({
        ...plan,
        'variants': [
          {'entry': 'skin'},
          {'entry': 'prop'},
        ],
      }),
      ['skin', 'prop'],
    );
  });

  test('shader evidence cannot be reused for a different ZIP', () async {
    await archive.writeAsString('first');
    final plan = <String, Object?>{
      'app': 'assetweave_app',
      'target': 'openglEs,vulkan',
      'notes': <String>[],
      'variants': <Object?>[],
    };
    await expectLater(
      readShaderProof(archive),
      throwsA(isA<FileSystemException>()),
    );
    await recordShaderProof(archive, plan);
    expect(await readShaderProof(archive), isEmpty);
    await archive.writeAsString('other');
    await expectLater(readShaderProof(archive), throwsStateError);
  });

  Future<void> assemble({bool includeRuntime = true}) async {
    final support = File('$system\\System32\\where.exe');
    for (final path in [
      'desktop/AssetWeave.exe',
      'desktop/flutter_windows.dll',
      'desktop/sqlite3.dll',
      'desktop/window_manager_plugin.dll',
      if (includeRuntime) 'desktop/msvcp140.dll',
      'desktop/vcruntime140.dll',
      'desktop/vcruntime140_1.dll',
      'console/bin/assetweave_mcp.exe',
      'console/lib/sqlite3.dll',
    ]) {
      final destination = await file(path);
      await support.copy(destination.path);
    }
    await file('desktop/data/app.so');
    await file('desktop/data/icudtl.dat');
    await file('desktop/data/flutter_assets/NOTICES.Z');
    await file('desktop/data/flutter_assets/sample.txt', 'art asset');
    await file('desktop/AssetWeave.pdb');
    await assembleWindowsRelease(
      desktop: Directory.fromUri(scratch.uri.resolve('desktop/')),
      mcp: Directory.fromUri(scratch.uri.resolve('console/')),
      archive: archive,
      readme: await file(
        'README-FIRST.txt',
        'Extract all files before launch.',
      ),
      license: await file('LICENSE'),
      writeNotices: (destination) async {
        await destination.writeAsString('Bundled notices');
      },
    );
  }

  test('ZIP round trip keeps the desktop assets and MCP layout', () async {
    await assemble();
    final bundle = await extractWindowsRelease(
      archive,
      Directory.fromUri(scratch.uri.resolve('out/')),
    );
    expect(
      await File.fromUri(bundle.uri.resolve('data/flutter_assets/sample.txt'))
          .readAsString(),
      'art asset',
    );
    expect(
      await File.fromUri(bundle.uri.resolve('README-FIRST.txt')).readAsString(),
      'Extract all files before launch.',
    );
    expect(
      await File.fromUri(bundle.uri.resolve('mcp/bin/assetweave_mcp.exe'))
          .exists(),
      false,
    );
    expect(
      await File.fromUri(bundle.uri.resolve('AssetWeave.pdb')).exists(),
      false,
    );
  }, timeout: hangGuard);

  test('missing runtime input fails without a ZIP', () async {
    await expectLater(
      assemble(includeRuntime: false),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('msvcp140.dll'),
        ),
      ),
    );
    expect(await archive.exists(), false);
  }, timeout: hangGuard);

  test('incomplete ZIP is rejected before launch', () async {
    await file('$stem/AssetWeave.exe');
    final create = await Process.run('$system\\System32\\tar.exe', [
      '-a',
      '-cf',
      archive.path,
      stem,
    ], workingDirectory: scratch.path);
    expect(create.exitCode, 0, reason: '${create.stderr}');
    await expectLater(
      extractWindowsRelease(
        archive,
        Directory.fromUri(scratch.uri.resolve('bad out/')),
      ),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('flutter_windows.dll'),
        ),
      ),
    );
  }, timeout: hangGuard);

  test('nonzero child exit rejects verification', () async {
    final program = await file(
      'failed.dart',
      'import "dart:io"; void main() => exit(11);',
    );
    final child = await Process.start(
      Platform.resolvedExecutable,
      [program.path],
      workingDirectory: scratch.path,
      mode: ProcessStartMode.inheritStdio,
    );
    final status = await waitForReleaseChild(
      child,
      'desktop smoke',
      (exit) => exit,
    );
    expect(
      () => requireSmokeSuccess(status, desktop: true),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          allOf(contains('AssetWeave.exe'), contains('render')),
        ),
      ),
    );
  }, timeout: hangGuard);

  test('runner fallback does not pass as a completed smoke run', () {
    expect(
      () => requireSmokeSuccess(13, desktop: true),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('runner exited without a smoke result'),
        ),
      ),
    );
  });

  test('MCP native asset cannot depend on the executable runtime folder', () {
    expect(
      () => requireMcpLibraryImports('mcp/lib/sqlite3.dll', {
        'kernel32.dll',
        'vcruntime140.dll',
      }),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          allOf(contains('mcp/lib/sqlite3.dll'), contains('vcruntime140.dll')),
        ),
      ),
    );
  });

  test('rejects SQLite and VC++ modules from the wrong folders', () {
    final bundle = scratch.uri.resolve('extracted/');
    final sqlite = bundle.resolve('mcp/lib/sqlite3.dll').toFilePath();
    final wrongSqlite = bundle.resolve('mcp/bin/sqlite3.dll').toFilePath();
    final runtime = bundle.resolve('mcp/bin/vcruntime140.dll').toFilePath();
    final systemRuntime = '$system\\System32\\vcruntime140.dll';
    requireBundledMcpModules(bundle, [sqlite, runtime]);
    for (final (modules, diagnostic) in [
      ([wrongSqlite], 'MCP loaded SQLite from $wrongSqlite'),
      ([sqlite, systemRuntime], 'MCP loaded vcruntime140.dll from outside'),
      ([runtime], 'MCP did not load the bundled SQLite'),
    ]) {
      expect(
        () => requireBundledMcpModules(bundle, modules),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains(diagnostic),
          ),
        ),
      );
    }
  });

  test('accepts an alias for the extracted module directory', () async {
    final sqlite = await file('long extraction folder/mcp/lib/sqlite3.dll');
    final extracted = Directory.fromUri(
      scratch.uri.resolve('long extraction folder/'),
    );
    final alias = Link.fromUri(scratch.uri.resolve('alias'));
    final junction = await Process.run(
      '$system\\System32\\WindowsPowerShell\\v1.0\\powershell.exe',
      [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        r'New-Item -ItemType Junction -Path $env:ASSETWEAVE_ALIAS '
            r'-Target $env:ASSETWEAVE_TARGET -ErrorAction Stop | Out-Null',
      ],
      environment: {
        'ASSETWEAVE_ALIAS': alias.path,
        'ASSETWEAVE_TARGET': extracted.path,
      },
    );
    expect(junction.exitCode, 0, reason: '${junction.stderr}');
    addTearDown(alias.delete);
    final aliasedBundle = Directory(alias.path).uri;
    requireBundledMcpModules(aliasedBundle, [sqlite.path]);
    requireBundledMcpModules(extracted.uri, [
      aliasedBundle.resolve('mcp/lib/sqlite3.dll').toFilePath(),
    ]);
  }, timeout: hangGuard);

  test('expiry kills and awaits the child', () async {
    final program = await file('blocked.dart', '''
import 'dart:io';
Future<void> main() async {
  final database = File('held.catalog').openSync(mode: FileMode.write);
  database.lockSync();
  stdout.writeln('ready');
  await stdout.flush();
  await stdin.drain<void>();
  database.closeSync();
}
''');
    final child = await Process.start(Platform.resolvedExecutable, [
      program.path,
    ], workingDirectory: scratch.path);
    final ready = child.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .first;
    final stderrDone = child.stderr.drain<void>();
    final expire = Completer<void>();
    final result = waitForReleaseChild(
      child,
      'blocked smoke',
      (exit) => exit,
      expired: expire.future,
    );
    final failed = expectLater(
      result,
      throwsA(
        isA<TimeoutException>().having(
          (error) => error.message,
          'message',
          contains('blocked smoke'),
        ),
      ),
    );
    try {
      expect(await ready, 'ready');
      expire.complete();
      await failed;
      final held = File.fromUri(scratch.uri.resolve('held.catalog'));
      final handle = await held.open(mode: FileMode.append);
      try {
        await handle.lock(FileLock.exclusive);
      } finally {
        await handle.close();
      }
      await held.delete();
    } finally {
      if (!expire.isCompleted) expire.complete();
      await stderrDone;
    }
  }, timeout: hangGuard);
}
