import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../packages/assetweave_core/test/fixtures/model_proof.dart';

Future<void> main(List<String> arguments) async {
  if (Abi.current() != Abi.windowsX64) {
    stderr.writeln('Run this build on Windows x64.');
    exitCode = 64;
    return;
  }
  if (arguments.isNotEmpty &&
      !(arguments.length == 1 && arguments.single == '--verify')) {
    stderr.writeln('Usage: dart run tool/release.dart [--verify]');
    exitCode = 64;
    return;
  }

  final workspace = Platform.script.resolve('../');
  try {
    final manifest = await File.fromUri(workspace.resolve('pubspec.yaml'))
        .readAsString();
    final version = RegExp(
      r'^version:[ \t]+([0-9]+\.[0-9]+\.[0-9]+)[ \t]*\r?$',
      multiLine: true,
    ).firstMatch(manifest)?.group(1);
    if (version == null) {
      throw StateError('Expected a version in pubspec.yaml.');
    }
    final archive = File.fromUri(
      workspace.resolve('build/release/AssetWeave-$version-windows-x64.zip'),
    );
    if (arguments.isEmpty) {
      await _buildRelease(workspace, archive);
    } else {
      await _verifyRelease(workspace, archive);
      stdout.writeln('Verified ${archive.path}');
    }
  } catch (error) {
    stderr.writeln('Windows release: $error');
    exitCode = 1;
  }
}

// A runtime GLB has no constant asset path. The linker accounts for every
// reachable feature in that case, which can leave the generic shaders enough.
List<String> plannedShaders(Map<String, Object?> plan) {
  final entries = plan['variants'];
  final notes = plan['notes'];
  if (plan['app'] != 'assetweave_app' ||
      plan['target'] != 'openglEs,vulkan' ||
      entries is! List<Object?> ||
      notes is! List<Object?> ||
      plan.containsKey('left_out') ||
      plan.containsKey('error')) {
    throw StateError('Invalid or incomplete Windows shader plan: $plan');
  }
  for (final note in notes) {
    if (note is! String ||
        !note.startsWith('The build cannot read the content of ') ||
        !note.contains(
          'every scene feature a file could hold counts as reachable',
        )) {
      throw StateError('Unresolved shader plan note: $note');
    }
  }
  return [
    for (final variant in entries)
      switch (variant) {
        {'entry': final String name} when name.isNotEmpty => name,
        _ => throw StateError('Invalid shader variant: $variant'),
      },
  ];
}

Future<List<File>> _shaderReports(Uri workspace) async {
  final reports = <File>[];
  for (final root in [workspace, workspace.resolve('apps/assetweave_app/')]) {
    final link = Directory.fromUri(
      root.resolve('.dart_tool/hooks_runner/shared/scene3d/link/'),
    );
    if (!await link.exists()) continue;
    await for (final dir in link.list(followLinks: false)) {
      if (dir is! Directory) continue;
      final report = File.fromUri(
        dir.uri.resolve('shader_variants/shader_plan.json'),
      );
      if (await report.exists()) reports.add(report);
    }
  }
  return reports;
}

Future<String> _zipDigest(File archive) async =>
    (await sha256.bind(archive.openRead()).single).toString();

Future<void> recordShaderProof(File archive, Map<String, Object?> plan) async {
  await File(
    '${archive.path}.shaders.json',
  ).writeAsString(jsonEncode({'zip': await _zipDigest(archive), 'plan': plan}));
}

Future<List<String>> readShaderProof(File archive) async {
  final proof = jsonDecode(
    await File('${archive.path}.shaders.json').readAsString(),
  ) as Map<String, Object?>;
  if (proof['zip'] != await _zipDigest(archive)) {
    throw StateError('Shader report belongs to a different ZIP.');
  }
  return plannedShaders(proof['plan']! as Map<String, Object?>);
}

Future<void> _buildRelease(Uri workspace, File archive) async {
  if (await archive.exists()) await archive.delete();
  final app = workspace.resolve('apps/assetweave_app/');
  final cli = workspace.resolve('apps/assetweave_mcp/');
  final cliBuild = workspace.resolve('build/mcp/');
  final desktopOutput = app.resolve('build/windows/x64/runner/Release/');
  if (Platform.environment['GITHUB_ACTIONS'] == 'true' &&
      (await _shaderReports(workspace)).isNotEmpty) {
    throw StateError('A shader report predates this CI release build.');
  }

  exitCode = await _build(
    'flutter',
    [
      'build',
      'windows',
      '--release',
      '--no-pub',
      '--dart-define=ASSETWEAVE_PROOF_SHA=${sha256.convert(modelProofInputs())}',
      for (final entry in largeProofs.entries)
        '--dart-define=ASSETWEAVE_SHA_${entry.key}=${sha256.convert(entry.value())}',
    ],
    workingDirectory: app,
    output: desktopOutput,
    runInShell: true,
  );
  if (exitCode != 0) return;

  final reports = await _shaderReports(workspace);
  if (reports.length != 1) {
    throw StateError('Expected one shader link report, found $reports.');
  }
  final plan =
      jsonDecode(await reports.single.readAsString()) as Map<String, Object?>;
  stdout.writeln('Windows shader plan: ${jsonEncode(plan)}');
  plannedShaders(plan);

  // Unlike dart compile exe, this keeps the SQLite hook's native asset.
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
  if (exitCode != 0) return;

  await assembleWindowsRelease(
    desktop: Directory.fromUri(desktopOutput),
    mcp: Directory.fromUri(cliBuild.resolve('bundle/')),
    archive: archive,
    readme: File.fromUri(workspace.resolve('tool/release/README-FIRST.txt')),
    license: File.fromUri(workspace.resolve('LICENSE')),
    writeNotices: (destination) => _writeNotices(workspace, destination),
  );
  await recordShaderProof(archive, plan);
  stdout.writeln('Built ${archive.path}');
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

String _name(FileSystemEntity entity) =>
    entity.uri.pathSegments.lastWhere((segment) => segment.isNotEmpty);

String _releaseFolder(File archive) =>
    _name(archive).replaceFirst(RegExp(r'\.zip$'), '');

Uri get _system => Directory(Platform.environment['SystemRoot']!).uri;
String get _powershell => _system
    .resolve('System32/WindowsPowerShell/v1.0/powershell.exe')
    .toFilePath();

const _desktopFiles = [
  'AssetWeave.exe',
  'flutter_windows.dll',
  'sqlite3.dll',
  'msvcp140.dll',
  'vcruntime140.dll',
  'vcruntime140_1.dll',
  'data/app.so',
  'data/icudtl.dat',
  'data/flutter_assets/NOTICES.Z',
];
const _mcpExe = 'mcp/bin/assetweave-mcp.exe';
const _mcpSqlite = 'mcp/lib/sqlite3.dll';
const _readme = 'README-FIRST.txt';
const _notices = 'THIRD-PARTY-NOTICES.txt';

Future<void> _requireFiles(Uri root, Iterable<String> paths) async {
  for (final path in paths) {
    final file = File.fromUri(root.resolve(path));
    if (!await file.exists()) {
      throw StateError('Missing release file: ${file.path}');
    }
  }
}

Future<void> _copyTree(Directory input, Directory output) async {
  await output.create();
  await for (final entry in input.list(followLinks: false)) {
    final target = output.uri.resolve(Uri.encodeComponent(_name(entry)));
    if (entry is Directory) {
      await _copyTree(entry, Directory.fromUri(target));
    } else if (entry is File) {
      await entry.copy(target.toFilePath());
    } else {
      throw StateError('Unexpected entry in release input: ${entry.path}');
    }
  }
}

Future<void> assembleWindowsRelease({
  required Directory desktop,
  required Directory mcp,
  required File archive,
  required File readme,
  required File license,
  required Future<void> Function(File) writeNotices,
}) async {
  await _requireFiles(desktop.uri, _desktopFiles);
  await _requireFiles(mcp.uri, ['bin/assetweave_mcp.exe', 'lib/sqlite3.dll']);
  await archive.parent.create(recursive: true);
  final staging = await archive.parent.createTemp('.release-');
  try {
    final bundle = await Directory.fromUri(
      staging.uri.resolve('${_releaseFolder(archive)}/'),
    ).create();
    final root = bundle.uri;
    await for (final entry in desktop.list(followLinks: false)) {
      if (entry is File && _name(entry).toLowerCase().endsWith('.dll')) {
        await entry.copy(
          root.resolve(Uri.encodeComponent(_name(entry))).toFilePath(),
        );
      }
    }
    await File.fromUri(desktop.uri.resolve('AssetWeave.exe'))
        .copy(root.resolve('AssetWeave.exe').toFilePath());
    await _copyTree(
      Directory.fromUri(desktop.uri.resolve('data/')),
      Directory.fromUri(root.resolve('data/')),
    );
    await _copyTree(mcp, Directory.fromUri(root.resolve('mcp/')));
    final renamedMcp = await File.fromUri(
      root.resolve('mcp/bin/assetweave_mcp.exe'),
    ).rename(root.resolve(_mcpExe).toFilePath());
    await _copyMcpRuntime(root, desktop.uri, renamedMcp);
    await readme.copy(root.resolve(_readme).toFilePath());
    await license.copy(root.resolve('LICENSE').toFilePath());
    await writeNotices(File.fromUri(root.resolve(_notices)));

    final temporaryZip = staging.uri.resolve('candidate.zip').toFilePath();
    await _checkedTool(_system.resolve('System32/tar.exe').toFilePath(), [
      '-a',
      '-cf',
      temporaryZip,
      '-C',
      staging.path,
      _name(bundle),
    ], 'Create Windows ZIP');
    await File(temporaryZip).rename(archive.path);
  } finally {
    await staging.delete(recursive: true);
  }
}

Future<Directory> extractWindowsRelease(
  File archive,
  Directory destination, {
  Future<void>? expired,
}) async {
  await destination.create();
  await _checkedTool(
    _powershell,
    [
      '-NoProfile',
      '-NonInteractive',
      '-Command',
      // A caller running PowerShell 7 can put its .NET module on PSModulePath.
      // Use the archive module supplied with this Windows PowerShell executable.
      r'$ErrorActionPreference = "Stop"; '
          r'Import-Module (Join-Path $PSHOME "Modules\Microsoft.PowerShell.Archive\Microsoft.PowerShell.Archive.psd1"); '
          r'Expand-Archive -LiteralPath $env:ASSETWEAVE_ZIP '
          r'-DestinationPath $env:ASSETWEAVE_EXTRACT',
    ],
    'Extract Windows ZIP',
    environment: {
      'ASSETWEAVE_ZIP': archive.absolute.path,
      'ASSETWEAVE_EXTRACT': destination.absolute.path,
    },
    expired: expired,
  );
  final entries = await destination.list(followLinks: false).take(2).toList();
  if (entries case [final Directory bundle]
      when _name(bundle) == _releaseFolder(archive)) {
    await _requireFiles(bundle.uri, [
      ..._desktopFiles,
      _mcpExe,
      _mcpSqlite,
      _readme,
      'LICENSE',
      _notices,
    ]);
    return bundle;
  }
  throw StateError('Expected exactly one ${_releaseFolder(archive)} folder.');
}

Future<T> waitForReleaseChild<T>(
  Process child,
  String label,
  Future<T> Function(Future<int>) operation, {
  Future<void>? expired,
}) async {
  var exited = false;
  final status = child.exitCode.then((code) {
    exited = true;
    return code;
  });
  Future<T>? completion;
  try {
    completion = operation(status);
    if (expired == null) return await completion;
    return await Future.any([
      completion,
      expired.then<T>((_) => throw TimeoutException('$label did not finish.')),
    ]);
  } finally {
    if (!exited) child.kill(ProcessSignal.sigkill);
    await status;
    // Let pipe drains and any nested probe finish before scratch is removed.
    await completion?.then<void>((_) {}, onError: (Object _, StackTrace _) {});
  }
}

const _decode = Utf8Decoder(allowMalformed: true);

Future<String> _checkedTool(
  String executable,
  List<String> arguments,
  String label, {
  Uri? workingDirectory,
  Map<String, String>? environment,
  Future<void>? expired,
}) async {
  final child = await Process.start(
    executable,
    arguments,
    workingDirectory: workingDirectory?.toFilePath(),
    environment: environment,
  );
  return waitForReleaseChild(child, label, (status) async {
    final (out, err, code) = await (
      child.stdout.transform(_decode).join(),
      child.stderr.transform(_decode).join(),
      status,
    ).wait;
    if (code != 0) throw StateError('$label exited $code: $out$err');
    return out;
  }, expired: expired);
}

final _vcRuntime = RegExp(
  r'^(?:msvcp|msvcr|vcruntime|vccorlib|concrt|vcomp|vcamp|mfc|mfcm)\d.*\.dll$',
);
final _importLine = RegExp(r'^\s*DLL Name:\s*(\S+)\s*$');

Future<Set<String>> _peImports(File file, {Future<void>? expired}) async {
  final child = await Process.start('llvm-objdump.exe', ['-p', file.path]);
  return waitForReleaseChild(child, 'Inspect ${file.path}', (status) async {
    final imports = <String>{};
    var x64 = false;
    final (_, err, code) = await (
      child.stdout.transform(_decode).transform(const LineSplitter()).forEach((
        line,
      ) {
        if (line.endsWith('file format coff-x86-64')) x64 = true;
        final import = _importLine.firstMatch(line)?.group(1);
        if (import != null) imports.add(import.toLowerCase());
      }),
      child.stderr.transform(_decode).join(),
      status,
    ).wait;
    if (code != 0 || !x64) {
      throw StateError(
        'Could not inspect Windows x64 imports of ${file.path}: $err',
      );
    }
    return imports;
  }, expired: expired);
}

bool _isPe(File file) {
  final name = _name(file).toLowerCase();
  return name.endsWith('.exe') || name.endsWith('.dll');
}

void requireMcpLibraryImports(String path, Iterable<String> imports) {
  final runtime = imports.where(_vcRuntime.hasMatch);
  if (runtime.isNotEmpty) {
    throw StateError(
      '$path imports ${runtime.join(', ')}. '
      'Dart 3.14 loads MCP native assets from mcp/lib, not mcp/bin.',
    );
  }
}

Future<void> _copyMcpRuntime(Uri root, Uri redist, File executable) async {
  final copied = <String>{};
  Future<void> copyImports(File file) async {
    for (final name in (await _peImports(file)).where(_vcRuntime.hasMatch)) {
      if (!copied.add(name)) continue;
      final imported = await File.fromUri(redist.resolve(name))
          .copy(root.resolve('mcp/bin/$name').toFilePath());
      await copyImports(imported);
    }
  }

  await copyImports(executable);
  // Dart 3.14 uses LOAD_WITH_ALTERED_SEARCH_PATH for bundled native assets.
  // Copying a lib DLL's runtime imports to mcp/bin would not satisfy it.
  final library = Directory.fromUri(root.resolve('mcp/lib/'));
  await for (final entity in library.list(
    recursive: true,
    followLinks: false,
  )) {
    if (entity is File && _isPe(entity)) {
      requireMcpLibraryImports(entity.path, await _peImports(entity));
    }
  }
}

Future<void> _auditReleaseImports(
  Directory bundle,
  Future<void> expired,
) async {
  final root = bundle.uri;
  await for (final entity in bundle.list(recursive: true, followLinks: false)) {
    if (entity is! File || !_isPe(entity)) continue;
    final imports = await _peImports(entity, expired: expired);
    final path = entity.uri.path.substring(root.path.length);
    if (path.startsWith('mcp/lib/')) requireMcpLibraryImports(path, imports);
    final installed = path.startsWith('mcp/') ? entity.parent.uri : root;
    stdout.writeln('$path imports: ${imports.join(', ')}');
    for (final name in imports) {
      if (await File.fromUri(installed.resolve(name)).exists()) continue;
      if (!_vcRuntime.hasMatch(name) &&
          (name.startsWith('api-ms-win-') ||
              name.startsWith('ext-ms-win-') ||
              await File.fromUri(_system.resolve('System32/$name')).exists())) {
        continue;
      }
      throw StateError(
        '$path imports $name, which is not in ${installed.toFilePath()}.',
      );
    }
  }
}

Future<void> _writeNotices(Uri workspace, File destination) async {
  final graph = jsonDecode(
    await _checkedTool(
      Platform.resolvedExecutable,
      ['pub', 'deps', '--json'],
      'Read release dependencies',
      workingDirectory: workspace,
    ),
  ) as Map<String, Object?>;
  final packages = {
    for (final package
        in (graph['packages'] as List<Object?>).cast<Map<String, Object?>>())
      package['name'] as String: package,
  };
  final selected = <String>{};
  void visit(String name) {
    if (!selected.add(name)) return;
    for (final dependency
        in (packages[name]!['directDependencies'] as List<Object?>)
            .cast<String>()) {
      visit(dependency);
    }
  }

  visit('assetweave_mcp');

  final config = File.fromUri(
    workspace.resolve('.dart_tool/package_config.json'),
  );
  final configData =
      jsonDecode(await config.readAsString()) as Map<String, Object?>;
  final locations = {
    for (final package
        in (configData['packages'] as List<Object?>)
            .cast<Map<String, Object?>>())
      package['name'] as String: Directory.fromUri(
        config.uri.resolve(package['rootUri'] as String),
      ).uri,
  };
  final sink = destination.openWrite();
  try {
    sink.writeln('AssetWeave third-party notices');
    sink.writeln();
    sink.writeln(
      'Flutter and desktop package notices: data/flutter_assets/NOTICES.Z',
    );
    sink.writeln('SQLite native libraries: https://sqlite.org/copyright.html');
    sink.writeln('Visual C++ runtime DLLs are Microsoft redistributables.');
    sink.writeln(
      'https://learn.microsoft.com/cpp/windows/redistributing-visual-cpp-files',
    );
    sink.writeln();
    sink.writeln('Dart SDK');
    final sdk = File(Platform.resolvedExecutable).uri.resolve('../LICENSE');
    await sink.addStream(File.fromUri(sdk).openRead());
    for (final name in ['scene3d', 'scene_text']) {
      sink.writeln('\n$name dependencies');
      await sink.addStream(
        File.fromUri(locations[name]!.resolve('THIRD_PARTY_NOTICES.md'))
            .openRead(),
      );
    }
    for (final name in selected.toList()..sort()) {
      final package = packages[name]!;
      if (package['source'] == 'root') continue;
      sink.writeln('\n$name ${package['version']}');
      await sink.addStream(
        File.fromUri(locations[name]!.resolve('LICENSE')).openRead(),
      );
    }
  } finally {
    await sink.close();
  }
}

typedef _SmokeWorkspace = ({
  Directory working,
  Directory temp,
  Map<String, String> environment,
});

Future<_SmokeWorkspace> _smokeWorkspace(Uri root, Directory configured) async {
  final working = await Directory.fromUri(root).create();
  final temp = await Directory.fromUri(root.resolve('temp/')).create();
  final local = await Directory.fromUri(root.resolve('local/')).create();
  final roaming = await Directory.fromUri(root.resolve('roaming/')).create();
  return (
    working: working,
    temp: temp,
    environment: {
      for (final key in ['SystemRoot', 'windir', 'SystemDrive'])
        key: ?Platform.environment[key],
      'PATH':
          '${_system.resolve('System32').toFilePath()};${_system.toFilePath()}',
      'USERPROFILE': working.path,
      'APPDATA': roaming.path,
      'LOCALAPPDATA': local.path,
      'TMP': temp.path,
      'TEMP': temp.path,
      'ASSETWEAVE_DATA_DIR': configured.path,
    },
  );
}

void requireSmokeSuccess(int code, {required bool desktop}) {
  if (code == 0) return;
  if (!desktop) {
    throw StateError('assetweave-mcp.exe --self-test exited $code.');
  }
  final stage = switch (code) {
    10 => 'open temporary library',
    11 => 'render workbench',
    12 => 'close or remove temporary library',
    13 => 'runner exited without a smoke result',
    _ => 'native process failure',
  };
  throw StateError('AssetWeave.exe --smoke exited $code ($stage).');
}

Future<void> _smoke(
  File executable, {
  required bool desktop,
  List<String> variants = const [],
  required _SmokeWorkspace scratch,
  required Future<void> expired,
}) async {
  final argument = desktop ? '--smoke' : '--self-test';
  final proof = File.fromUri(scratch.working.uri.resolve('model-proof.json'));
  if (desktop) {
    await File.fromUri(scratch.working.uri.resolve('variants.json'))
        .writeAsString(jsonEncode(variants));
    await File.fromUri(scratch.working.uri.resolve('inputs.json'))
        .writeAsBytes(modelProofInputs());
    final examples = Directory('build/model-walk');
    await examples.create(recursive: true);
    for (final entry in largeProofs.entries) {
      final source = File.fromUri(scratch.working.uri.resolve(entry.key));
      await source.writeAsBytes(entry.value());
      if (entry.key == 'near-limit.glb') {
        await source.copy(examples.uri.resolve(entry.key).toFilePath());
      }
    }
    for (final entry in walkExamples().entries) {
      await File.fromUri(examples.uri.resolve('${entry.key}.glb'))
          .writeAsBytes(entry.value);
    }
  }
  final child = await Process.start(
    executable.path,
    [argument],
    workingDirectory: scratch.working.path,
    environment: {
      ...scratch.environment,
      if (desktop) 'ASSETWEAVE_MODEL_PROOF': proof.path,
    },
    includeParentEnvironment: false,
    mode: ProcessStartMode.inheritStdio,
  );
  final code = await waitForReleaseChild(
    child,
    '${_name(executable)} $argument',
    (exit) => exit,
    expired: expired,
  );
  requireSmokeSuccess(code, desktop: desktop);
  if (desktop) {
    if (!await proof.exists()) {
      throw StateError('The extracted app reported no 3D draw.');
    }
    final result =
        jsonDecode(await proof.readAsString()) as Map<String, dynamic>;
    stdout.writeln(
      'Extracted model proof: device=${result['device']}, idle=${result['idle']}',
    );
    final captures = Directory('build/coin-proof');
    await captures.create(recursive: true);
    for (final name in ['shaded', 'wireframe', 'both', 'control']) {
      final frame = File.fromUri(scratch.working.uri.resolve('$name.png'));
      await frame.copy(captures.uri.resolve('$name.png').toFilePath());
    }
    if (jsonEncode(result['variants']) != jsonEncode(variants)) {
      throw StateError('Extracted shader entries do not match the link plan.');
    }
    for (final check in [
      'picture1to1',
      'placementOrder',
      'maskedChildren',
      'paintError',
      'propLines',
      'skinLines',
      'zeroSkinLines',
      'zeroPropDisabled',
      'coinLines',
      'morphShaded',
      'pictureFailures',
      'studioLight',
    ]) {
      if (result[check] != true) throw StateError('No proof for $check.');
    }
    if (result['failure'] case final String error) throw StateError(error);
    final integrated = result['integrated'];
    if (integrated is! Map ||
        integrated['columns'] != 4 ||
        integrated['editedBytes'] != (32 << 20) ||
        integrated['blocked'] != true ||
        integrated['concurrentPictures'] != 2 ||
        integrated['modelPainted'] != true ||
        integrated['compareUs'] is! int ||
        integrated['editedUs'] is! int ||
        integrated['frameGapUs'] is! int ||
        integrated['eventDelayUs'] is! int ||
        integrated['closedRss'] is! int) {
      throw StateError(
        'Missing combined load, four-column or changed-file proof: $integrated',
      );
    }
    stdout.writeln('Integrated proof: ${jsonEncode(integrated)}');
    final device = result['device'] as Map<String, dynamic>;
    if (device['vendor'] is! int ||
        device['dedicatedBytes'] is! int ||
        device['name'] is! String ||
        result['idle'] is! Map) {
      throw StateError('Missing rendering device or idle trace.');
    }
    for (final name in largeProofs.keys) {
      final samples = result[name];
      final model = name.endsWith('.glb');
      if (samples is! List || samples.length != (model ? 4 : 2)) {
        throw StateError('Missing repeated measurements for $name.');
      }
      for (final sample in samples.cast<Map<String, dynamic>>()) {
        stdout.writeln('Cycle $name: ${jsonEncode(sample)}');
        // Deadlines are findings for the owner, not CI timing assertions.
        if (sample['deadline'] != null) {
          stdout.writeln('Deadline for $name: $sample');
          continue;
        }
        if (sample['painted'] != true ||
            (sample['frames'] as int) < 2 ||
            (sample['events'] as int) < 1 ||
            sample['closedRss'] == null) {
          throw StateError('Incomplete cycle for $name: $sample.');
        }
        for (final key in [
          'describeUs',
          'frameGapUs',
          'eventDelayUs',
          'peakRss',
          'paintUs',
          if (model) ...[
            'readUs',
            'importUs',
            'openUs',
            'closeUs',
          ] else ...[
            'thumbnailUs',
            'frameUs',
            'oneToOneUs',
          ],
        ]) {
          if (sample[key] is! int || (sample[key] as int) < 0) {
            throw StateError('Missing measurement for $name: $key.');
          }
        }
      }
    }
  }
  if (!await scratch.temp.list().isEmpty) {
    throw StateError('${_name(executable)} $argument left temporary files.');
  }
}

Future<void> _probeMcpModules(
  Uri bundle,
  _SmokeWorkspace scratch,
  Future<void> expired,
) async {
  final child = await Process.start(
    bundle.resolve(_mcpExe).toFilePath(),
    ['--library', scratch.working.uri.resolve('probe-library').toFilePath()],
    workingDirectory: scratch.working.path,
    environment: scratch.environment,
    includeParentEnvironment: false,
  );
  final ready = Completer<String?>();
  final diagnostics = child.stderr
      .transform(_decode)
      .transform(const LineSplitter())
      .forEach((line) {
        if (ready.isCompleted) return;
        if (line == 'AssetWeave MCP could not open the library.') {
          ready.complete(line);
        } else if (line == 'AssetWeave MCP ready on stdio.') {
          ready.complete(null);
        }
      });
  final output = child.stdout.drain<void>();
  await waitForReleaseChild(child, 'MCP loaded-module check', (exited) async {
    final failure = await Future.any([
      ready.future,
      exited.then((code) => 'MCP exited $code before reporting ready.'),
    ]);
    if (failure != null) throw StateError(failure);
    final modules = await _checkedTool(
      _powershell,
      [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        r'$ErrorActionPreference = "Stop"; '
            r'[Console]::OutputEncoding = [Text.Encoding]::UTF8; '
            r'(Get-Process -Id ([int]$env:ASSETWEAVE_VERIFY_PID) -Module).FileName',
      ],
      'Read loaded MCP modules',
      environment: {'ASSETWEAVE_VERIFY_PID': '${child.pid}'},
      expired: expired,
    );
    requireBundledMcpModules(bundle, const LineSplitter().convert(modules));
    await child.stdin.close();
    final (_, _, code) = await (output, diagnostics, exited).wait;
    if (code != 0) throw StateError('MCP loaded-module check exited $code.');
  }, expired: expired);
}

bool _sameModuleFile(String loaded, String bundled) {
  if (loaded.toLowerCase() == bundled.toLowerCase()) return true;
  // TEMP can be an 8.3 path while Get-Process reports the long module path.
  try {
    return File(loaded).resolveSymbolicLinksSync().toLowerCase() ==
        File(bundled).resolveSymbolicLinksSync().toLowerCase();
  } on FileSystemException {
    return false;
  }
}

void requireBundledMcpModules(Uri bundle, Iterable<String> paths) {
  final sqlitePath = bundle.resolve(_mcpSqlite).toFilePath();
  final bin = bundle.resolve('mcp/bin/').toFilePath();
  var sqlite = false;
  for (final path in paths) {
    final normalized = path.toLowerCase();
    final name = normalized.substring(normalized.lastIndexOf(r'\') + 1);
    if (name == 'sqlite3.dll') {
      if (!_sameModuleFile(path, sqlitePath)) {
        throw StateError('MCP loaded SQLite from $path.');
      }
      sqlite = true;
    } else if (_vcRuntime.hasMatch(name) &&
        !_sameModuleFile(path, '$bin$name')) {
      throw StateError('MCP loaded $name from outside its bin folder: $path');
    }
  }
  if (!sqlite) throw StateError('MCP did not load the bundled SQLite.');
}

Future<Map<String, List<int>?>> _catalogFiles(Directory directory) async {
  final files = <String, List<int>?>{};
  await for (final entry in directory.list(
    recursive: true,
    followLinks: false,
  )) {
    final path = entry.uri.path.substring(directory.uri.path.length);
    files[path] = entry is File ? await entry.readAsBytes() : null;
  }
  return files;
}

bool _sameFile(List<int>? before, List<int>? after) {
  if (before == null || after == null) return before == after;
  if (before.length != after.length) return false;
  for (var i = 0; i < before.length; i++) {
    if (before[i] != after[i]) return false;
  }
  return true;
}

Future<void> _verifyRelease(Uri workspace, File archive) async {
  final scratch = await Directory.systemTemp.createTemp('AssetWeave verify ');
  final expiry = Completer<void>();
  final guard = Timer(const Duration(minutes: 10), expiry.complete);
  try {
    final expired = expiry.future;
    final root = scratch.uri;
    final bundle = await extractWindowsRelease(
      archive,
      Directory.fromUri(root.resolve('unpacked/')),
      expired: expired,
    );
    final assets = bundle.uri.resolve('data/flutter_assets/');
    final notices = utf8.decode(
      gzip.decode(
        await File.fromUri(assets.resolve('NOTICES.Z')).readAsBytes(),
      ),
    );
    final noticeLines = const LineSplitter().convert(notices).toSet();
    for (final package in [
      'flutter_scene',
      'scene3d',
      'scene_core',
      'scene_text',
    ]) {
      if (!noticeLines.contains(package)) {
        throw StateError('No Flutter licence notice for $package.');
      }
    }
    await _requireFiles(assets, [
      'packages/scene3d/assets/dfg.bin',
      'packages/scene3d/assets/ltc.bin',
      'packages/flutter_scene/flutter_scene_generated/manifest.json',
      'flutter_scene_generated/manifest.json',
    ]);
    final bundles = <String>{};
    stdout.writeln('Windows ZIP bytes: ${await archive.length()}');
    await for (final entry in bundle.list(recursive: true)) {
      if (entry is File) {
        final path = entry.uri.path.substring(bundle.uri.path.length);
        stdout.writeln('Release file: $path ${await entry.length()}');
        if (path.endsWith('.shaderbundle') && await entry.length() > 0) {
          bundles.add(path);
        }
        if (path.endsWith('.glb') || path.endsWith('/inputs.json')) {
          throw StateError('Unexpected model in release: $path');
        }
      }
    }
    const engine =
        'data/flutter_assets/packages/flutter_scene/flutter_scene_generated/opengl_es_vulkan/';
    for (final id in [
      'shaderbundle.base',
      'shaderbundle.canvas',
      'shaderbundle.compute',
      'shaderbundle.parallax',
      'material.physical',
    ]) {
      if (!bundles.any((path) => path.startsWith('$engine$id.'))) {
        throw StateError('Missing Windows engine shader bundle: $id');
      }
    }
    final variants = await readShaderProof(archive);
    final appBundles = bundles.where(
      (p) => p.startsWith('data/flutter_assets/flutter_scene_generated/'),
    );
    if (appBundles.length != (variants.isEmpty ? 0 : 1)) {
      throw StateError(
        'Shader bundles disagree with the link plan: $appBundles',
      );
    }
    await _auditReleaseImports(bundle, expired);
    final configured = Directory.fromUri(root.resolve('configured/'));
    await _checkedTool(
      Platform.resolvedExecutable,
      ['run', 'tool/seed_release_catalog.dart', configured.path],
      'Create the smoke test catalog',
      workingDirectory: workspace.resolve('packages/assetweave_core/'),
      expired: expired,
    );
    final before = await _catalogFiles(configured);
    await _smoke(
      File.fromUri(bundle.uri.resolve('AssetWeave.exe')),
      desktop: true,
      variants: variants,
      scratch: await _smokeWorkspace(root.resolve('desktop/'), configured),
      expired: expired,
    );
    // Use a separate smoke process so the artificial stall is never included
    // in the load measurements. Read the same stderr pipe as the local walk.
    final frames = await _smokeWorkspace(root.resolve('frames/'), configured);
    final probe = await Process.start(
      bundle.uri.resolve('AssetWeave.exe').toFilePath(),
      ['--smoke'],
      environment: {...frames.environment, 'ASSETWEAVE_FRAME_PROOF': '1'},
      workingDirectory: frames.working.path,
      includeParentEnvironment: false,
    );
    await waitForReleaseChild(probe, 'Frame proof', (status) async {
      final (_, lines, code) = await (
        probe.stdout.drain<void>(),
        probe.stderr
            .transform(_decode)
            .transform(const LineSplitter())
            .toList(),
        status,
      ).wait;
      requireSmokeSuccess(code, desktop: true);
      final samples = lines.where(RegExp(r'^\d+,\d+,\d+$').hasMatch);
      if (!samples.any((line) => int.parse(line.split(',').last) >= 250000)) {
        throw StateError('No blocked frame in redirected stderr: $lines');
      }
      stdout.writeln('Redirected frame proof: ${samples.join('; ')}');
    }, expired: expired);
    final handoff = await _smokeWorkspace(
      root.resolve('desktop-handoff/'),
      configured,
    );
    final visibility = await _checkedTool(
      _powershell,
      [
        '-NoProfile',
        '-NonInteractive',
        '-ExecutionPolicy',
        'Bypass',
        '-File',
        workspace
            .resolve('tool/test/fixtures/observe_desktop_contender.ps1')
            .toFilePath(),
        '-Executable',
        bundle.uri.resolve('AssetWeave.exe').toFilePath(),
        '-Scratch',
        handoff.working.path,
      ],
      'Check that neither desktop contender shows a window',
      workingDirectory: handoff.working.uri,
      environment: handoff.environment,
      expired: expired,
    );
    stdout.write(visibility);
    await _smoke(
      File.fromUri(bundle.uri.resolve(_mcpExe)),
      desktop: false,
      scratch: await _smokeWorkspace(
        root.resolve('mcp-self-test/'),
        configured,
      ),
      expired: expired,
    );
    await _probeMcpModules(
      bundle.uri,
      await _smokeWorkspace(root.resolve('mcp-probe/'), configured),
      expired,
    );
    final after = await _catalogFiles(configured);
    if (before.length != after.length ||
        before.entries.any(
          (entry) =>
              !after.containsKey(entry.key) ||
              !_sameFile(entry.value, after[entry.key]),
        )) {
      throw StateError('The smoke checks changed the configured catalog.');
    }
  } finally {
    guard.cancel();
    await scratch.delete(recursive: true);
  }
}
