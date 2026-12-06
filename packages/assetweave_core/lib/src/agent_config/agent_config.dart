import 'dart:convert';
import 'dart:io';

import 'package:toml/toml.dart';

import '../projects.dart';
import 'config_file.dart';
import 'json_config.dart';
import 'toml_config.dart';

export 'config_file.dart' show ConfigPublishPhase;

enum AgentClient {
  claudeCode('.mcp.json'),
  omp('.omp/mcp.json'),
  codex('.codex/config.toml'),
  antigravity('.agents/mcp_config.json');

  const AgentClient(this._projectPath);

  final String _projectPath;
}

/// The already resolved user profile belongs to the caller. Project scope
/// always uses the selected client's native path under the project folder.
final class AgentConfigScope {
  const AgentConfigScope.project() : _userPath = null;
  const AgentConfigScope.user(String configPath) : _userPath = configPath;

  final String? _userPath;

  ConfigFile _file(AgentClient client, String project) {
    final path = _userPath;
    return path == null
        ? ConfigFile.project(project, client._projectPath)
        : ConfigFile.user(path);
  }
}

final class AgentConfigRequest {
  AgentConfigRequest({
    required this.projectFolder,
    required this.libraryPath,
    required this.executablePath,
    required this.projectId,
    required Map<AgentClient, AgentConfigScope> clients,
    this.ignoreProjectConfigs = true,
  }) : clients = Map.unmodifiable(clients);

  final String projectFolder;
  final String libraryPath;
  final String executablePath;
  final String projectId;
  final Map<AgentClient, AgentConfigScope> clients;
  final bool ignoreProjectConfigs;

  String? _validate() {
    if (!absoluteConfigPath(projectFolder) ||
        !absoluteConfigPath(libraryPath) ||
        !absoluteConfigPath(executablePath)) {
      return 'Use absolute paths for the project, library, and MCP executable.';
    }
    if (!isProjectId(projectId)) return 'Use a canonical project UUID.';
    return null;
  }
}

enum AgentConfigStatus { written, alreadyPresent, failed }

typedef AgentConfigResult = ({AgentConfigStatus status, String? reason});

enum AgentRegistrationStatus { current, stale, missing, failed }

typedef AgentRegistrationResult = ({
  AgentRegistrationStatus status,
  String? reason,
});

enum AgentNoteFile {
  agents('AGENTS.md'),
  claude('CLAUDE.md');

  const AgentNoteFile(this._path);

  final String _path;
}

/// Edits client configuration without opening a library or starting any agent.
/// The project registry and wizard supply the targets and own startup wiring;
/// this writer does not retain registrations or touch client trust settings.
final class AgentConfigWriter {
  const AgentConfigWriter() : _hook = null;
  const AgentConfigWriter._(this._hook);

  final ConfigPublishHook? _hook;

  Future<Map<AgentClient, AgentConfigResult>> register(
    AgentConfigRequest request,
  ) async {
    final reason = request._validate();
    final args = [
      '--library',
      request.libraryPath,
      '--project',
      request.projectId,
    ];
    final results = <AgentClient, AgentConfigResult>{};
    for (final MapEntry(key: client, value: scope) in request.clients.entries) {
      results[client] = reason == null
          ? await _write(() async {
              final target = scope._file(client, request.projectFolder);
              final before = await target.read();
              final doc = _config(client, before.text);
              final entry = doc.entry;
              if (scope._userPath != null &&
                  entry != null &&
                  !_matchesBinding(entry, request)) {
                throw const ConfigFailure(
                  'AssetWeave is already configured for another project or library, or the existing binding is missing.',
                );
              }
              final desired = <String, Object?>{
                if (client == AgentClient.claudeCode) 'type': 'stdio',
                'command': request.executablePath,
                'args': args,
                if (client == AgentClient.codex) 'startup_timeout_sec': 20,
                if (entry != null && entry['enabled'] is bool)
                  'enabled': entry['enabled'],
                if (entry != null && entry['disabled'] is bool)
                  'disabled': entry['disabled'],
              };
              final output = _matchesEntry(entry, desired)
                  ? null
                  : before.encode(doc.register(desired));
              if (scope._userPath == null && request.ignoreProjectConfigs) {
                await _ensureIgnored(
                  request.projectFolder,
                  client._projectPath,
                );
              }
              if (output == null) return false;
              await target.publish(before, output, _hook);
              return true;
            })
          : _failure(reason);
    }
    return results;
  }

  /// Reads only the supplied targets. A stale result is not authority to
  /// overwrite a config later: repair reads and checks the binding again.
  Future<Map<AgentClient, AgentRegistrationResult>> inspect(
    AgentConfigRequest request,
  ) async {
    final reason = request._validate();
    final results = <AgentClient, AgentRegistrationResult>{};
    for (final MapEntry(key: client, value: scope) in request.clients.entries) {
      if (reason != null) {
        results[client] = (
          status: AgentRegistrationStatus.failed,
          reason: reason,
        );
        continue;
      }
      final result = await _guard(() async {
        final before = await scope._file(client, request.projectFolder).read();
        final entry = _config(client, before.text).entry;
        if (entry == null) return AgentRegistrationStatus.missing;
        final command = _boundCommand(entry, request);
        return sameLaunchPath(command, request.executablePath)
            ? AgentRegistrationStatus.current
            : AgentRegistrationStatus.stale;
      });
      results[client] = (
        status: result.value ?? AgentRegistrationStatus.failed,
        reason: result.reason,
      );
    }
    return results;
  }

  /// Replaces only the executable path in a registration that still targets
  /// this project and library. Missing or rebound registrations stay as found.
  Future<Map<AgentClient, AgentConfigResult>> repair(
    AgentConfigRequest request,
  ) async {
    final reason = request._validate();
    final results = <AgentClient, AgentConfigResult>{};
    for (final MapEntry(key: client, value: scope) in request.clients.entries) {
      results[client] = reason == null
          ? await _write(() async {
              final target = scope._file(client, request.projectFolder);
              final before = await target.read();
              final doc = _config(client, before.text);
              final entry = doc.entry;
              if (entry == null) {
                throw const ConfigFailure(
                  'The AssetWeave registration is missing.',
                );
              }
              final command = _boundCommand(entry, request);
              if (sameLaunchPath(command, request.executablePath)) return false;
              final output = before.encode(doc.repair(request.executablePath));
              if (scope._userPath == null && request.ignoreProjectConfigs) {
                await _ensureIgnored(
                  request.projectFolder,
                  client._projectPath,
                );
              }
              await target.publish(before, output, _hook);
              return true;
            })
          : _failure(reason);
    }
    return results;
  }

  Future<AgentConfigResult> setNote(
    String projectFolder,
    AgentNoteFile file, {
    required bool present,
  }) => _write(() async {
    if (!absoluteConfigPath(projectFolder)) {
      throw const ConfigFailure('The project path must be absolute.');
    }
    final target = ConfigFile.project(projectFolder, file._path);
    final before = await target.read();
    final text = before.text ?? '';
    final updated = _editNote(text, present);
    if (updated == text) return false;
    await target.publish(before, before.encode(updated), _hook);
    return true;
  });

  Future<void> _ensureIgnored(String project, String relative) async {
    try {
      final target = ConfigFile.project(project, '.gitignore');
      final before = await target.read();
      final text = before.text ?? '';
      final pending = {'/$relative', stagingIgnoreRule};
      for (final line in const LineSplitter().convert(text)) {
        pending.remove(line);
        if (pending.isEmpty) return;
      }
      final newline = lineEnding(text);
      final separator = text.isEmpty || text.endsWith('\n') ? '' : newline;
      await target.publish(
        before,
        before.encode('$text$separator${pending.join(newline)}$newline'),
        _hook,
      );
    } on FileSystemException {
      throw const ConfigFailure('The project ignore rules could not be saved.');
    } on FormatException {
      throw const ConfigFailure('The project ignore file is not valid UTF-8.');
    }
  }
}

/// Internal seam for deterministic tests of an external writer at publication.
AgentConfigWriter withAgentConfigPublishHook(ConfigPublishHook hook) =>
    AgentConfigWriter._(hook);

ConfigDocument _config(AgentClient client, String? text) => switch (client) {
  AgentClient.codex => TomlConfig(text ?? ''),
  _ => JsonConfig(text ?? '{}'),
};

bool _matchesBinding(Map<String, Object?> entry, AgentConfigRequest request) {
  final (library, project) = switch (entry['args']) {
    ['--library', final String library, '--project', final String project] => (
      library,
      project,
    ),
    ['--project', final String project, '--library', final String library] => (
      library,
      project,
    ),
    _ => (null, null),
  };
  return library != null &&
      project == request.projectId &&
      absoluteConfigPath(library) &&
      sameLaunchPath(library, request.libraryPath);
}

String _boundCommand(Map<String, Object?> entry, AgentConfigRequest request) {
  if (!_matchesBinding(entry, request)) {
    throw const ConfigFailure(
      'The AssetWeave registration no longer points to this project and library.',
    );
  }
  if (entry['command'] case final String command
      when absoluteConfigPath(command)) {
    return command;
  }
  throw invalidConfig;
}

bool _matchesEntry(Map<String, Object?>? entry, Map<String, Object?> desired) {
  if (entry == null ||
      entry.containsKey('url') ||
      entry.containsKey('serverUrl') ||
      entry.containsKey('httpUrl') ||
      (entry['type'] != null && entry['type'] != 'stdio')) {
    return false;
  }
  for (final field in desired.entries) {
    final actual = entry[field.key];
    if (field.value case final List<String> expected) {
      if (actual is! List || actual.length != expected.length) return false;
      for (var i = 0; i < expected.length; i++) {
        if (actual[i] != expected[i]) return false;
      }
    } else if (actual != field.value) {
      return false;
    }
  }
  return true;
}

Future<({T? value, String? reason})> _guard<T>(
  Future<T> Function() work,
) async {
  try {
    return (value: await work(), reason: null);
  } on ConfigFailure catch (error) {
    return (value: null, reason: error.reason);
  } on FileSystemException {
    return (
      value: null,
      reason: 'The file could not be read or written. Check its location and permissions.',
    );
  } on FormatException {
    return (
      value: null,
      reason: 'The file has invalid text or configuration syntax.',
    );
  } on TomlException {
    return (value: null, reason: invalidConfig.reason);
  } on StackOverflowError {
    return (value: null, reason: 'The configuration is nested too deeply.');
  }
}

Future<AgentConfigResult> _write(Future<bool> Function() work) async {
  final result = await _guard(work);
  final status = switch (result.value) {
    true => AgentConfigStatus.written,
    false => AgentConfigStatus.alreadyPresent,
    null => AgentConfigStatus.failed,
  };
  return (status: status, reason: result.reason);
}

AgentConfigResult _failure(String reason) =>
    (status: AgentConfigStatus.failed, reason: reason);

final _noteMarker = RegExp(
  r'^<!-- assetweave:(begin|end) -->\r?$',
  multiLine: true,
);

const _note = '''<!-- assetweave:begin -->
## AssetWeave

Use AssetWeave tools to record the history of the project's artwork.
Agents do not make review or selection decisions. Record a decision only when
asked by a human, and pass their words in the tool's `instruction` field.
Pass the files to capture explicitly.
<!-- assetweave:end -->''';

String _editNote(String text, bool present) {
  final markers = _noteMarker.allMatches(text).take(3).toList();
  if (markers.isEmpty) {
    if (!present) return text;
    final newline = lineEnding(text);
    final block = newline == '\n' ? _note : _note.replaceAll('\n', newline);
    if (text.isEmpty || text.endsWith('\n')) return '$text$block$newline';
    return '$text$newline$block';
  }
  if (markers.length != 2 ||
      markers.first[1] != 'begin' ||
      markers.last[1] != 'end') {
    throw const ConfigFailure(
      'The AssetWeave note markers do not identify one section.',
    );
  }
  if (present) return text;
  var start = markers.first.start;
  var end = markers.last.end;
  if (end < text.length && text.codeUnitAt(end) == 0x0a) {
    end++;
  } else if (end == text.length && start > 0) {
    start--; // The added separator belongs to the section if it has no final newline.
    if (start > 0 && text.codeUnitAt(start - 1) == 0x0d) start--;
  }
  return text.replaceRange(start, end, '');
}
