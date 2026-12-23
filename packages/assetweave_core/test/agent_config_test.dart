import 'dart:convert';
import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_core/src/agent_config/agent_config.dart'
    show ConfigPublishPhase, withAgentConfigPublishHook;
import 'package:assetweave_core/src/agent_config/config_file.dart'
    show ConfigFailure, ConfigFile;
import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:toml/toml.dart';
import 'package:win32/win32.dart';

const _projectId = 'c0d0a939-3bd3-420e-917b-e5490ba16c99';
const _otherId = '0bde86fc-cf87-46a9-81da-f497b65a1d83';
const _all = {
  AgentClient.claudeCode: AgentConfigScope.project(),
  AgentClient.omp: AgentConfigScope.project(),
  AgentClient.codex: AgentConfigScope.project(),
  AgentClient.antigravity: AgentConfigScope.project(),
};
const _claude = {AgentClient.claudeCode: AgentConfigScope.project()};
const _codex = {AgentClient.codex: AgentConfigScope.project()};
const _maxBytes = 4 * 1024 * 1024;
const _begin = '<!-- assetweave:begin -->';
const _end = '<!-- assetweave:end -->';

void main() {
  late Directory root;
  late Directory game;
  late Directory home;
  late String library;
  late String executable;
  const writer = AgentConfigWriter();

  if (!Platform.isWindows) {
    test('refuses file operations outside Windows', () async {
      final directory = await Directory.systemTemp.createTemp(
        'config platform ',
      );
      addTearDown(() => directory.delete(recursive: true));
      final target = File(p.join(directory.path, '.mcp.json'));
      await target.writeAsString('{}');
      final input = AgentConfigRequest(
        projectFolder: directory.path,
        libraryPath: p.join(directory.path, 'library'),
        executablePath: p.join(directory.path, 'assetweave-mcp.exe'),
        projectId: _projectId,
        clients: _claude,
      );
      final registration = (await writer.register(input)).values.single;
      final inspection = (await writer.inspect(input)).values.single;
      final repair = (await writer.repair(input)).values.single;
      final note = await writer.setNote(
        directory.path,
        AgentNoteFile.agents,
        present: true,
      );
      expect(registration.status, AgentConfigStatus.failed);
      expect(inspection.status, AgentRegistrationStatus.failed);
      expect(repair.status, AgentConfigStatus.failed);
      expect(note.status, AgentConfigStatus.failed);
      expect([
        registration.reason,
        inspection.reason,
        repair.reason,
        note.reason,
      ], everyElement(contains('Windows')));
      expect(await target.readAsString(), '{}');
      expect(
        await directory.list().map((entry) => p.basename(entry.path)).toList(),
        ['.mcp.json'],
      );
    });
    return;
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('assetweave config ');
    addTearDown(() => root.delete(recursive: true));
    game = await Directory(p.join(root.path, 'Game')).create();
    home = await Directory(p.join(root.path, 'Test home')).create();
    library = p.join(root.path, "Librería O'Brien");
    executable = p.join(
      root.path,
      'Install space',
      'mcp',
      'bin',
      'assetweave-mcp.exe',
    );
  });

  AgentConfigRequest request(
    Map<AgentClient, AgentConfigScope> clients, {
    String? projectFolder,
    String? libraryPath,
    String? executablePath,
    String projectId = _projectId,
    bool ignore = true,
  }) => AgentConfigRequest(
    projectFolder: projectFolder ?? game.path,
    libraryPath: libraryPath ?? library,
    executablePath: executablePath ?? executable,
    projectId: projectId,
    clients: clients,
    ignoreProjectConfigs: ignore,
  );

  File projectFile(String relative) => File(p.join(game.path, relative));
  File userFile(String relative) => File(p.join(home.path, relative));
  List<String> args([String? boundLibrary, String projectId = _projectId]) => [
    '--library',
    boundLibrary ?? library,
    '--project',
    projectId,
  ];

  Map<String, Object?> entry(File file) {
    final text = file.readAsStringSync();
    if (p.extension(file.path) == '.toml') {
      final doc = TomlDocument.parse(text).toMap();
      return (doc['mcp_servers'] as Map)['assetweave'] as Map<String, Object?>;
    }
    final doc = jsonDecode(text) as Map<String, Object?>;
    return (doc['mcpServers'] as Map)['assetweave'] as Map<String, Object?>;
  }

  Future<void> put(File file, String text) async {
    await file.parent.create(recursive: true);
    await file.writeAsString(text);
  }

  String jsonEntry(String command, List<String> launchArgs) => jsonEncode({
    'mcpServers': {
      'assetweave': {'type': 'stdio', 'command': command, 'args': launchArgs},
    },
  });

  test('writes four native client configs', () async {
    final results = await writer.register(request(_all));
    for (final (client, path) in [
      (AgentClient.claudeCode, '.mcp.json'),
      (AgentClient.omp, '.omp/mcp.json'),
      (AgentClient.codex, '.codex/config.toml'),
      (AgentClient.antigravity, '.agents/mcp_config.json'),
    ]) {
      expect(results[client]?.status, AgentConfigStatus.written);
      final value = entry(projectFile(path));
      expect(value['command'], executable);
      expect(value['args'], args());
      if (client == AgentClient.claudeCode) expect(value['type'], 'stdio');
      if (client == AgentClient.codex) expect(value['startup_timeout_sec'], 20);
    }
    expect(await projectFile('.claude/settings.json').exists(), isFalse);
    expect(await userFile('.claude.json').exists(), isFalse);
  });

  test('isolates a selected client failure', () async {
    final unselected = projectFile('.agents/mcp_config.json');
    await put(unselected, '{"mcpServers":{}}');
    await put(projectFile('.codex'), 'not a directory');
    final result = await writer.register(request({..._codex, ..._claude}));
    expect(result[AgentClient.codex]?.status, AgentConfigStatus.failed);
    expect(result[AgentClient.codex]?.reason, isNot(contains(root.path)));
    expect(result[AgentClient.claudeCode]?.status, AgentConfigStatus.written);
    expect(await unselected.readAsString(), '{"mcpServers":{}}');
    expect(
      await projectFile('.gitignore').readAsLines(),
      isNot(contains('/.codex/config.toml')),
    );
  });

  test('refuses invalid shared inputs without writes', () async {
    for (final value in [
      request(_all, projectFolder: 'relative'),
      request(_all, libraryPath: r'\root-relative'),
      request(_all, executablePath: '$executable\u0000'),
      request(_all, projectId: _projectId.toUpperCase()),
    ]) {
      final result = await writer.register(value);
      expect(
        result.values.map((r) => r.status),
        everyElement(AgentConfigStatus.failed),
      );
      expect(
        result.values.map((r) => r.reason),
        everyElement(isNot(contains(root.path))),
      );
      expect(await game.list().toList(), isEmpty);
    }
  });

  test('writes only explicit user configs', () async {
    final targets = {
      AgentClient.claudeCode: AgentConfigScope.user(
        userFile('.claude.json').path,
      ),
      AgentClient.omp: AgentConfigScope.user(
        userFile('.omp/agent/mcp.json').path,
      ),
      AgentClient.codex: AgentConfigScope.user(
        userFile('.codex/config.toml').path,
      ),
      AgentClient.antigravity: AgentConfigScope.user(
        userFile('.gemini/config/mcp_config.json').path,
      ),
    };
    final result = await writer.register(request(targets));
    expect(
      result.values.map((r) => r.status),
      everyElement(AgentConfigStatus.written),
    );
    for (final file
        in await home
            .list(recursive: true)
            .where((entity) => entity is File)
            .cast<File>()
            .toList()) {
      expect(entry(file)['args'], args());
    }
    final repeat = await writer.register(request(targets));
    expect(
      repeat.values.map((r) => r.status),
      everyElement(AgentConfigStatus.alreadyPresent),
    );
    expect(await game.list().toList(), isEmpty);
  });

  test('refuses to retarget an existing user registration', () async {
    final file = userFile('.claude.json');
    final target = {AgentClient.claudeCode: AgentConfigScope.user(file.path)};
    for (final launchArgs in [
      args(library, _otherId),
      args(p.join(root.path, 'Other library')),
      <String>[],
    ]) {
      final original = jsonEntry(executable, launchArgs);
      await put(file, original);
      final result = (await writer.register(
        request(target),
      ))[AgentClient.claudeCode]!;
      expect(result.status, AgentConfigStatus.failed);
      expect(result.reason, isNot(contains(root.path)));
      expect(await file.readAsString(), original);
    }
  });

  test('isolates an invalid user config location', () async {
    for (final path in [
      'config.json',
      r'\config.json',
      '${home.path}\\a\u0000',
    ]) {
      final result = await writer.register(
        request({
          AgentClient.claudeCode: AgentConfigScope.user(path),
          AgentClient.omp: const AgentConfigScope.project(),
        }),
      );
      expect(result[AgentClient.claudeCode]?.status, AgentConfigStatus.failed);
      expect(result[AgentClient.omp]?.status, isNot(AgentConfigStatus.failed));
      expect(await home.list().toList(), isEmpty);
      expect(await projectFile('.mcp.json').exists(), isFalse);
    }
  });

  test('refuses non-local saved config paths before file access', () async {
    final target = userFile('.claude.json');
    final original = jsonEntry(executable, args(library));
    await put(target, original);
    final input = request({
      AgentClient.claudeCode: AgentConfigScope.user(p.basename(target.path)),
    });
    final inspected = (await writer.inspect(input)).values.single;
    expect(inspected.status, AgentRegistrationStatus.failed);
    expect(inspected.reason, contains('fixed local drive'));
    final repaired = (await writer.repair(input)).values.single;
    expect(repaired.status, AgentConfigStatus.failed);
    expect(repaired.reason, contains('fixed local drive'));
    expect(await target.readAsString(), original);
  });

  test(
    'refuses registrations and notes below a redirected project ancestor',
    () async {
      final parent = await Directory(p.join(root.path, 'other')).create();
      final destination = await Directory(p.join(parent.path, 'selected'))
          .create();
      final alias = Directory(p.join(root.path, 'redirected'));
      final link = await Process.run('cmd.exe', [
        '/d',
        '/c',
        'mklink',
        '/J',
        alias.path,
        parent.path,
      ]);
      expect(link.exitCode, 0, reason: '${link.stderr}');
      addTearDown(() => alias.delete());
      final path = p.join(alias.path, 'selected');
      final result = await writer.register(request(_all, projectFolder: path));
      expect(
        result.values.map((outcome) => outcome.status),
        everyElement(AgentConfigStatus.failed),
      );
      final notes = await writer.setNote(
        path,
        AgentNoteFile.agents,
        present: true,
      );
      expect(notes.status, AgentConfigStatus.failed);
      expect(await destination.list(followLinks: false).toList(), isEmpty);
    },
  );

  test('updates only launcher fields in existing entries', () async {
    final json = projectFile('.mcp.json');
    final toml = projectFile('.codex/config.toml');
    const options =
        '"env" : { "KEEP": "yes" }, "timeout": 60, "enabled": false';
    await put(
      json,
      '{"mcpServers":{"assetweave":{"url":"https://example.invalid", $options, "type":"http"}}}',
    );
    const tableOptions =
        'startup_timeout_sec = 60 # keep\n'
        'tool_timeout_sec = 80\n[mcp_servers.assetweave.env]\nKEEP = "yes"\n';
    await put(
      toml,
      '[mcp_servers.assetweave]\nurl = "https://example.invalid"\n$tableOptions',
    );
    final input = request({..._claude, ..._codex}, ignore: false);
    final result = await writer.register(input);
    expect(
      result.values.map((r) => r.status),
      everyElement(AgentConfigStatus.written),
    );
    expect(await json.readAsString(), contains(options));
    expect(await toml.readAsString(), contains(tableOptions));
    for (final config in [json, toml]) {
      final current = entry(config);
      expect(current['command'], executable);
      expect(current['args'], args());
      expect(current.containsKey('url'), isFalse);
    }
    expect(entry(json)['type'], 'stdio');
    expect(entry(toml)['startup_timeout_sec'], 60);
    expect(
      (await writer.inspect(input)).values.map((r) => r.status),
      everyElement(AgentRegistrationStatus.current),
    );
    expect(
      (await writer.register(input)).values.map((r) => r.status),
      everyElement(AgentConfigStatus.alreadyPresent),
    );
    await put(toml, '[mcp_servers.assetweave]\nstartup_timeout_ms = 25000\n');
    expect(
      (await writer.register(input))[AgentClient.codex]?.status,
      AgentConfigStatus.written,
    );
    expect(entry(toml)['startup_timeout_ms'], 25000);
    expect(entry(toml).containsKey('startup_timeout_sec'), isFalse);
  });

  test('keeps the existing DACL on the stage and replacement', () async {
    final file = userFile('.claude.json');
    await put(file, '{"mcpServers":{"other":{"command":"keep"}}}');
    final before = await _dacl(file, protect: true);
    String? stagedDacl;
    final examining = withAgentConfigPublishHook((path, phase) async {
      if (phase != ConfigPublishPhase.beforeRecheck) return;
      final staged = await home
          .list()
          .where((entry) => entry.path.endsWith('.tmp'))
          .cast<File>()
          .toList();
      stagedDacl = await _dacl(staged.single);
    });
    final result = await examining.register(
      request({AgentClient.claudeCode: AgentConfigScope.user(file.path)}),
    );
    expect(
      result[AgentClient.claudeCode]?.status,
      AgentConfigStatus.written,
      reason: result[AgentClient.claudeCode]?.reason,
    );
    expect(stagedDacl, before);
    expect(await _dacl(file), before);
    expect(entry(file)['command'], executable);
  });

  test('refuses an intervening DACL edit and removes the stage', () async {
    final file = userFile('.claude.json');
    const original = '{"mcpServers":{}}';
    await put(file, original);
    final before = await _dacl(file);
    String? newDacl;
    final racing = withAgentConfigPublishHook((path, phase) async {
      if (phase == ConfigPublishPhase.beforeRecheck) {
        newDacl = await _dacl(file, protect: true);
      }
    });
    final result = await racing.register(
      request({AgentClient.claudeCode: AgentConfigScope.user(file.path)}),
    );
    expect(newDacl, isNot(before));
    expect(result[AgentClient.claudeCode]?.status, AgentConfigStatus.failed);
    expect(await _dacl(file), newDacl);
    expect(await file.readAsString(), original);
    expect(await home.list().map((entry) => p.basename(entry.path)).toList(), [
      '.claude.json',
    ]);
  });

  test('refuses to break a hard-linked config', () async {
    final file = userFile('.claude.json');
    final alias = userFile('alias.json');
    const original = '{"mcpServers":{}}';
    await put(file, original);
    final link = await Process.run('cmd.exe', [
      '/d',
      '/c',
      'mklink',
      '/H',
      alias.path,
      file.path,
    ]);
    expect(link.exitCode, 0, reason: '${link.stdout}\n${link.stderr}');
    final result = await writer.register(
      request({AgentClient.claudeCode: AgentConfigScope.user(file.path)}),
    );
    expect(result[AgentClient.claudeCode]?.status, AgentConfigStatus.failed);
    expect(await file.readAsString(), original);
    expect(await alias.readAsString(), original);
    expect(
      await home.list().where((entry) => entry.path.endsWith('.tmp')).toList(),
      isEmpty,
    );
  });

  test('refuses a target owned by another principal', () async {
    final file = userFile('.claude.json');
    const original = '{"mcpServers":{}}';
    await put(file, original);
    final setup = await Process.run(
      'pwsh',
      [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        r'''
$ErrorActionPreference = 'Stop'
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if (!$principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { exit 3 }
$path = $env:ASSETWEAVE_ACL_TEST_PATH
$acl = Get-Acl -LiteralPath $path
$owner = $acl.GetOwner([Security.Principal.SecurityIdentifier])
$admin = [Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
$newOwner = if ($owner -eq $admin) { $identity.User } else { $admin }
$acl.SetOwner($newOwner)
Set-Acl -LiteralPath $path -AclObject $acl
if ((Get-Acl -LiteralPath $path).GetOwner([Security.Principal.SecurityIdentifier]) -eq $owner) { throw 'Fixture owner did not change.' }
''',
      ],
      environment: {'ASSETWEAVE_ACL_TEST_PATH': file.path},
    );
    if (setup.exitCode == 3) {
      markTestSkipped(
        'Changing the fixture owner requires an administrator token.',
      );
      return;
    }
    expect(setup.exitCode, 0, reason: '${setup.stderr}');
    final result = await writer.register(
      request({AgentClient.claudeCode: AgentConfigScope.user(file.path)}),
    );
    expect(result[AgentClient.claudeCode]?.status, AgentConfigStatus.failed);
    expect(result[AgentClient.claudeCode]?.reason, contains('owner'));
    expect(await file.readAsString(), original);
    expect(await home.list().map((entry) => p.basename(entry.path)).toList(), [
      '.claude.json',
    ]);
  });

  test('preserves unrelated JSON and TOML bytes on write and repeat', () async {
    final jsonFiles = [
      projectFile('.mcp.json'),
      projectFile('.omp/mcp.json'),
      projectFile('.agents/mcp_config.json'),
    ];
    final toml = projectFile('.codex/config.toml');
    const jsonBefore =
        '\uFEFF{\r\n\t"mcpServers" : {\r\n\t\t"other" : { "command": "tool", "args": ["x]}"] },\r\n';
    const jsonAfter = '\r\n\t},\r\n\t"key" : {"nested":true}\r\n}\r\n';
    for (final file in jsonFiles) {
      await put(
        file,
        '$jsonBefore\t\t"asset\\u0077eave": {"command":"old"}$jsonAfter',
      );
    }
    const tomlBefore = 'script = """\r\n[mcp_servers.assetweave]\r\n"""\r\n';
    const tomlAfter =
        '\r\n# Keep this exact comment.\r\n[mcp_servers.another]\r\ncommand = \'tool\'  # keep\r\n[tail]\r\nkey = [1, 2]\r\n';
    await put(
      toml,
      '$tomlBefore["mcp_servers" . \'assetweave\']\r\ncommand = \'old\'\r\n[mcp_servers.assetweave.env]\r\nX = \'old\'\r\n$tomlAfter',
    );
    final input = request(_all, ignore: false);
    expect(
      (await writer.register(input)).values.map((r) => r.status),
      everyElement(AgentConfigStatus.written),
    );
    final first = {
      for (final file in [...jsonFiles, toml]) file: await file.readAsBytes(),
    };
    final prefix = utf8.encode(jsonBefore);
    final suffix = utf8.encode(jsonAfter);
    for (final file in jsonFiles) {
      final bytes = first[file]!;
      expect(bytes.take(prefix.length), prefix, reason: file.path);
      expect(
        bytes.skip(bytes.length - suffix.length),
        suffix,
        reason: file.path,
      );
      expect(entry(file)['args'], args(), reason: file.path);
    }
    final tomlFirst = utf8.decode(first[toml]!);
    expect(tomlFirst, startsWith(tomlBefore));
    expect(tomlFirst, endsWith(tomlAfter));
    expect(
      tomlFirst,
      contains("[mcp_servers.assetweave.env]\r\nX = 'old'\r\n"),
    );
    expect(entry(toml)['args'], args());
    expect(
      (await writer.register(input)).values.map((r) => r.status),
      everyElement(AgentConfigStatus.alreadyPresent),
    );
    for (final MapEntry(key: file, value: bytes) in first.entries) {
      expect(await file.readAsBytes(), bytes, reason: file.path);
    }

    for (final (before, after) in [
      ('mcp_servers = { other = { command = "keep" }, ', ' } # tail\n'),
      ('mcp_servers.other.command = "keep"\n', '\n[unrelated]\nflag = true\n'),
      (
        '[mcp_servers]\nother.command = "keep"\n',
        '\n[unrelated]\nflag = true\n',
      ),
    ]) {
      final subject = before.contains('{')
          ? 'assetweave = { command = "old", env = { KEEP = "yes" }, http_headers = { TEST = "no" } }'
          : '${before.startsWith('[') ? '' : 'mcp_servers.'}assetweave.command = "old"\n'
                '${before.startsWith('[') ? '' : 'mcp_servers.'}assetweave.env.KEEP = "yes"\n'
                '${before.startsWith('[') ? '' : 'mcp_servers.'}assetweave.http_headers.TEST = "no"';
      await put(toml, '$before$subject$after');
      final input = request(_codex, ignore: false);
      expect(
        (await writer.register(input))[AgentClient.codex]?.status,
        AgentConfigStatus.written,
      );
      expect(await toml.readAsString(), startsWith(before));
      expect(await toml.readAsString(), endsWith(after));
      expect(entry(toml)['command'], executable);
      expect(entry(toml)['env'], {'KEEP': 'yes'});
      expect(entry(toml).containsKey('http_headers'), isFalse);
    }
  });

  group(
    'refuses malformed and redirected files; preserves a locked destination',
    () {
      test('malformed or ambiguous', () async {
        final invalid = {
          projectFile('.mcp.json'): '{"mcpServers":{},"mcp\\u0053ervers":{}}',
          projectFile('.codex/config.toml'):
              '[mcp_servers.assetweave]\nargs = [\n',
          projectFile('.omp/mcp.json'): '{broken}',
        };
        for (final file in invalid.entries) {
          await put(file.key, file.value);
        }
        final result = await writer.register(request(_all));
        expect(
          result[AgentClient.antigravity]?.status,
          AgentConfigStatus.written,
        );
        for (final key in [
          AgentClient.claudeCode,
          AgentClient.omp,
          AgentClient.codex,
        ]) {
          expect(result[key]?.status, AgentConfigStatus.failed);
        }
        for (final file in invalid.entries) {
          expect(await file.key.readAsString(), file.value);
        }
      });

      test('redirected directory', () async {
        final target = await Directory(p.join(root.path, 'outside')).create();
        final result = await Process.run('cmd.exe', [
          '/d',
          '/c',
          'mklink',
          '/J',
          p.join(game.path, '.omp'),
          target.path,
        ]);
        expect(result.exitCode, 0, reason: '${result.stderr}');
        final outcome = await writer.register(
          request({AgentClient.omp: const AgentConfigScope.project()}),
        );
        expect(outcome[AgentClient.omp]?.status, AgentConfigStatus.failed);
        expect(await target.list().toList(), isEmpty);
      }, testOn: 'windows');

      test('locked existing destination', () async {
        final file = projectFile('.mcp.json');
        const original = '{"mcpServers":{}}';
        await put(file, original);
        final handle = using(
          (arena) => CreateFile(
            PCWSTR(file.path.toNativeUtf16(allocator: arena)),
            GENERIC_READ,
            FILE_SHARE_READ | FILE_SHARE_WRITE,
            null,
            OPEN_EXISTING,
            FILE_ATTRIBUTE_NORMAL,
            null,
          ),
        ).value;
        expect(handle, isNot(INVALID_HANDLE_VALUE));
        try {
          final result = await writer.register(request(_claude, ignore: false));
          expect(
            result[AgentClient.claudeCode]?.status,
            AgentConfigStatus.failed,
          );
          expect(await file.readAsString(), original);
          expect(
            await game.list().map((entry) => p.basename(entry.path)).toList(),
            ['.mcp.json'],
          );
        } finally {
          CloseHandle(handle);
        }
      }, testOn: 'windows');
    },
  );

  test('refuses changes before the source check', () async {
    final file = projectFile('.mcp.json');
    const foreign = '{"mcpServers":{"other":{"command":"foreign"}}}';
    for (final existing in [false, true]) {
      if (existing) await put(file, '{}');
      final racing = withAgentConfigPublishHook((path, phase) async {
        if (phase == ConfigPublishPhase.beforeRecheck) {
          expect(path, file.path);
          await file.writeAsString(foreign);
        }
      });
      final result = await racing.register(request(_claude, ignore: false));
      expect(result[AgentClient.claudeCode]?.status, AgentConfigStatus.failed);
      expect(await file.readAsString(), foreign);
      expect(
        await game.list().map((entry) => p.basename(entry.path)).toList(),
        ['.mcp.json'],
      );
    }
  });

  test('preserves a late first write', () async {
    final file = projectFile('.mcp.json');
    final racing = withAgentConfigPublishHook((path, phase) async {
      if (phase == ConfigPublishPhase.afterRecheck) {
        await File(path).writeAsString('{}');
      }
    });
    final result = await racing.register(request(_claude, ignore: false));
    expect(result[AgentClient.claudeCode]?.status, AgentConfigStatus.failed);
    expect(await file.readAsString(), '{}');
    expect(await game.list().map((entry) => p.basename(entry.path)).toList(), [
      '.mcp.json',
    ]);
  });

  /// Publishes with a rename that fails for [reason]. Before the rename,
  /// another program writes the target when [appears] is true.
  Future<void> failedRename(
    WIN32_ERROR reason,
    String message, {
    bool appears = false,
  }) async {
    final target = ConfigFile.project(game.path, '.mcp.json');
    var renames = 0;
    await expectLater(
      target.publish(
        await target.read(),
        utf8.encode('{"ours":true}'),
        (path, phase) async {
          if (appears && phase == ConfigPublishPhase.afterRecheck) {
            await File(path).writeAsString('{}');
          }
        },
        setInformation: (_, _, _, _) {
          renames++;
          return Win32Result(value: false, error: reason);
        },
      ),
      throwsA(isA<ConfigFailure>().having((e) => e.reason, 'reason', message)),
    );
    expect(renames, 1);
  }

  List<String> gameFiles() => [
    for (final entry in game.listSync()) p.basename(entry.path),
  ];

  test('reports a changed file when the reason is lost', () async {
    await failedRename(
      ERROR_SUCCESS,
      'The file changed during the edit. Try again.',
      appears: true,
    );
    expect(projectFile('.mcp.json').readAsStringSync(), '{}');
    expect(gameFiles(), ['.mcp.json']);
  });

  test('reports a failed publication when the reason is lost', () async {
    const message =
        'The file could not be published. Check that it is writable and not in use.';
    await failedRename(ERROR_SUCCESS, message);
    expect(gameFiles(), isEmpty);
    await failedRename(ERROR_ACCESS_DENIED, message, appears: true);
    // The file is there now, so this publication replaces it.
    await failedRename(ERROR_SUCCESS, message);
    expect(projectFile('.mcp.json').readAsStringSync(), '{}');
    expect(gameFiles(), ['.mcp.json']);
  });

  test('bounds input and output file sizes', () async {
    final file = projectFile('.mcp.json');
    for (final length in [_maxBytes, _maxBytes + 1]) {
      final original = '${' ' * (length - 2)}{}';
      await put(file, original);
      final result = await writer.register(request(_claude, ignore: false));
      expect(result[AgentClient.claudeCode]?.status, AgentConfigStatus.failed);
      expect(
        result[AgentClient.claudeCode]?.reason,
        isNot(contains(root.path)),
      );
      expect(await file.readAsString(), original);
    }
  });

  test('adds selected ignore and staging rules once', () async {
    final file = projectFile('.gitignore');
    const original = 'cache/\r\n# Keep this rule\r\n';
    await put(file, original);
    final input = request({..._claude, ..._codex});
    await writer.register(input);
    final after = await file.readAsString();
    expect(after, startsWith(original));
    expect(
      LineSplitter.split(after).skip(2),
      unorderedEquals([
        '/.mcp.json',
        '/.codex/config.toml',
        '.assetweave-*.tmp',
      ]),
    );
    await writer.register(input);
    expect(await file.readAsString(), after);
  });

  test('reinstates root ignore rules after negations only once', () async {
    final file = projectFile('.gitignore');
    const prior =
        '\uFEFF!*.json\r\n!*.tmp\r\n/.mcp.json\r\n.assetweave-*.tmp\r\n!unrelated\r\n';
    await put(file, prior);
    final input = request(_claude);
    expect(
      (await writer.register(input))[AgentClient.claudeCode]?.status,
      AgentConfigStatus.written,
    );
    const expected = '$prior/.mcp.json\r\n.assetweave-*.tmp\r\n';
    expect(await file.readAsBytes(), utf8.encode(expected));
    expect(
      (await writer.register(input))[AgentClient.claudeCode]?.status,
      AgentConfigStatus.alreadyPresent,
    );
    expect(await file.readAsBytes(), utf8.encode(expected));
    final escaped = '$expected\\!*.tmp\r\n';
    await put(file, escaped);
    expect(
      (await writer.register(input))[AgentClient.claudeCode]?.status,
      AgentConfigStatus.alreadyPresent,
    );
    expect(await file.readAsBytes(), utf8.encode(escaped));
  });

  test('leaves existing Git rules when opted out', () async {
    final file = projectFile('.gitignore');
    const original = 'cache\n/.mcp.json\n';
    await put(file, original);
    final result = await writer.register(request(_claude, ignore: false));
    expect(result[AgentClient.claudeCode]?.status, AgentConfigStatus.written);
    expect(await file.readAsString(), original);
  });

  test('refuses dependent configs when ignore cannot be saved', () async {
    await Directory(projectFile('.gitignore').path).create();
    final personal = userFile('.claude.json');
    final result = await writer.register(
      request({
        ..._codex,
        AgentClient.claudeCode: AgentConfigScope.user(personal.path),
      }),
    );
    expect(result[AgentClient.codex]?.status, AgentConfigStatus.failed);
    expect(result[AgentClient.claudeCode]?.status, AgentConfigStatus.written);
    expect(await projectFile('.codex/config.toml').exists(), isFalse);
  });

  test('restores the exact note file bytes', () async {
    final file = projectFile('AGENTS.md');
    for (final original in [
      '',
      '\uFEFF',
      'Ångström',
      'First\nSecond\n',
      'First\r\nSecond',
      'First\r\nSecond\r\n',
    ]) {
      await put(file, original);
      expect(
        (await writer.setNote(
          game.path,
          AgentNoteFile.agents,
          present: true,
        )).status,
        AgentConfigStatus.written,
      );
      final withNote = await file.readAsString();
      expect(withNote, contains(_begin));
      expect(withNote, contains('instruction'));
      expect(
        (await writer.setNote(
          game.path,
          AgentNoteFile.agents,
          present: true,
        )).status,
        AgentConfigStatus.alreadyPresent,
      );
      expect(await file.readAsString(), withNote);
      expect(
        (await writer.setNote(
          game.path,
          AgentNoteFile.agents,
          present: false,
        )).status,
        AgentConfigStatus.written,
      );
      expect(await file.readAsBytes(), utf8.encode(original));
      expect(
        (await writer.setNote(
          game.path,
          AgentNoteFile.agents,
          present: false,
        )).status,
        AgentConfigStatus.alreadyPresent,
      );
    }
  });

  test('refuses malformed note markers', () async {
    final file = projectFile('CLAUDE.md');
    for (final value in [
      '$_begin\n',
      '$_end\n$_begin\n',
      '$_begin\n$_end\n$_begin\n',
    ]) {
      await put(file, value);
      for (final present in [true, false]) {
        expect(
          (await writer.setNote(
            game.path,
            AgentNoteFile.claude,
            present: present,
          )).status,
          AgentConfigStatus.failed,
        );
        expect(await file.readAsString(), value);
      }
    }
  });

  test('adds and removes against an absent note file', () async {
    final file = projectFile('CLAUDE.md');
    expect(
      (await writer.setNote(
        game.path,
        AgentNoteFile.claude,
        present: false,
      )).status,
      AgentConfigStatus.alreadyPresent,
    );
    expect(await file.exists(), isFalse);
    expect(
      (await writer.setNote(
        game.path,
        AgentNoteFile.claude,
        present: true,
      )).status,
      AgentConfigStatus.written,
    );
    expect(await file.readAsString(), startsWith('$_begin\n'));
    expect(await file.readAsString(), endsWith('$_end\n'));
    expect(await projectFile('AGENTS.md').exists(), isFalse);
  });

  test('inspects and repairs only the executable path', () async {
    final json = projectFile('.mcp.json');
    final toml = projectFile('.codex/config.toml');
    final old = p.join(root.path, 'old', 'assetweave-mcp.exe');
    final argsText = jsonEncode(args());
    final jsonSource =
        '{"mcpServers":{"assetweave":{"type":"stdio", "command" : ${jsonEncode(old)}, "args" : $argsText, "env":{"KEEP":"yes"}}}}';
    final tomlSource =
        'mcp_servers = { assetweave = { command = ${jsonEncode(old)}, args = $argsText, enabled = false }, other = { command = "keep" } }\n';
    await put(json, jsonSource);
    await put(toml, tomlSource);
    final ignore = projectFile('.gitignore');
    await put(ignore, 'keep/\n');
    final known = request({..._claude, ..._codex});
    expect(
      (await writer.inspect(known)).values.map((r) => r.status),
      everyElement(AgentRegistrationStatus.stale),
    );
    expect(await json.readAsString(), jsonSource);
    expect(await toml.readAsString(), tomlSource);
    expect(
      (await writer.repair(known)).values.map((r) => r.status),
      everyElement(AgentConfigStatus.written),
    );
    expect(
      await json.readAsString(),
      jsonSource.replaceFirst(jsonEncode(old), jsonEncode(executable)),
    );
    expect(
      await toml.readAsString(),
      tomlSource.replaceFirst(jsonEncode(old), jsonEncode(executable)),
    );
    expect(await ignore.readAsString(), 'keep/\n');
    expect(
      (await writer.inspect(known)).values.map((r) => r.status),
      everyElement(AgentRegistrationStatus.current),
    );
  });

  test('distinguishes missing from invalid without writes', () async {
    final malformed = projectFile('.codex/config.toml');
    await put(malformed, 'invalid');
    final noEntry = projectFile('.omp/mcp.json');
    await put(noEntry, '{"mcpServers":{}}');
    final result = await writer.inspect(request(_all));
    expect(
      result[AgentClient.claudeCode]?.status,
      AgentRegistrationStatus.missing,
    );
    expect(result[AgentClient.omp]?.status, AgentRegistrationStatus.missing);
    expect(result[AgentClient.codex]?.status, AgentRegistrationStatus.failed);
    expect(await malformed.readAsString(), 'invalid');
    expect(await noEntry.readAsString(), '{"mcpServers":{}}');
    expect(await projectFile('.mcp.json').exists(), isFalse);
    expect(await projectFile('.gitignore').exists(), isFalse);
  });

  test('recognizes equivalent Windows paths without rewriting', () async {
    final file = projectFile('.mcp.json');
    final source = jsonEntry(
      executable.toUpperCase().replaceAll('\\', '/'),
      args('${library.toUpperCase()}/'),
    );
    await put(file, source);
    final known = request(_claude, ignore: false);
    expect(
      (await writer.inspect(known))[AgentClient.claudeCode]?.status,
      AgentRegistrationStatus.current,
    );
    expect(
      (await writer.repair(known))[AgentClient.claudeCode]?.status,
      AgentConfigStatus.alreadyPresent,
    );
    expect(await file.readAsString(), source);
  }, testOn: 'windows');

  test('does not recreate or retarget registrations during repair', () async {
    final old = p.join(root.path, 'old', 'assetweave-mcp.exe');
    final rebound = projectFile('.mcp.json');
    final removed = projectFile('.omp/mcp.json');
    final remaining = projectFile('.agents/mcp_config.json');
    await put(rebound, jsonEntry(old, args()));
    await put(removed, jsonEntry(old, args()));
    await put(remaining, jsonEntry(old, args()));
    final input = request({
      ..._claude,
      AgentClient.omp: const AgentConfigScope.project(),
      AgentClient.antigravity: const AgentConfigScope.project(),
    });
    final initial = await writer.inspect(input);
    expect(
      initial.values.map((r) => r.status),
      everyElement(AgentRegistrationStatus.stale),
    );
    final reboundText = jsonEntry(old, args(library, _otherId));
    await put(rebound, reboundText);
    await removed.delete();
    final result = await writer.repair(input);
    expect(result[AgentClient.claudeCode]?.status, AgentConfigStatus.failed);
    expect(result[AgentClient.omp]?.status, AgentConfigStatus.failed);
    expect(result[AgentClient.antigravity]?.status, AgentConfigStatus.written);
    expect(await rebound.readAsString(), reboundText);
    expect(await removed.exists(), isFalse);
    expect(entry(remaining)['command'], executable);
  });
}

Future<String> _dacl(File file, {bool protect = false}) async {
  final protected = protect
      ? r'$acl.SetAccessRuleProtection($true, $true); Set-Acl -LiteralPath $env:ASSETWEAVE_ACL_TEST_PATH -AclObject $acl; $acl = Get-Acl -LiteralPath $env:ASSETWEAVE_ACL_TEST_PATH; '
      : '';
  final result = await Process.run(
    'pwsh',
    [
      '-NoProfile',
      '-NonInteractive',
      '-Command',
      r'$ErrorActionPreference = "Stop"; $acl = Get-Acl -LiteralPath $env:ASSETWEAVE_ACL_TEST_PATH; '
          '$protected'
          r'$acl.GetSecurityDescriptorSddlForm([Security.AccessControl.AccessControlSections]::Access)',
    ],
    environment: {'ASSETWEAVE_ACL_TEST_PATH': file.path},
  );
  expect(result.exitCode, 0, reason: '${result.stderr}');
  return (result.stdout as String).trim();
}
