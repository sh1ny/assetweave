import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

void main() {
  test('both apps share the local pure-Dart core', () async {
    final result = await Process.run('flutter', [
      'pub',
      'deps',
      '--json',
    ], runInShell: Platform.isWindows);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    final graph = jsonDecode(result.stdout as String) as Map<String, Object?>;
    final roots = <String>{};
    final dependencies = <String, List<String>>{};
    for (final entry in graph['packages'] as List<Object?>) {
      final package = entry as Map<String, Object?>;
      final name = package['name'] as String;
      dependencies[name] = (package['directDependencies'] as List<Object?>)
          .cast<String>();
      if (package['source'] == 'root') roots.add(name);
    }

    Set<String> reachableFrom(String package) {
      final seen = <String>{};
      void visit(String name) {
        if (!seen.add(name)) return;
        dependencies[name]!.forEach(visit);
      }

      visit(package);
      return seen;
    }

    const core = 'assetweave_core';
    const app = 'assetweave_app';
    const mcp = 'assetweave_mcp';
    expect(roots, containsAll([core, app, mcp]));
    expect(dependencies[app], contains(core));
    expect(dependencies[mcp], contains(core));
    expect(reachableFrom(core), isNot(contains(anyOf('flutter', app, mcp))));
    expect(reachableFrom(app), isNot(contains(mcp)));
    expect(reachableFrom(mcp), isNot(contains(anyOf('flutter', app))));
  }, timeout: const Timeout(Duration(minutes: 5)));
}
