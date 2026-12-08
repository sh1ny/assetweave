import 'dart:convert';
import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_core/src/capture/capture_service.dart';
import 'package:assetweave_core/src/library.dart' show Library;
import 'package:assetweave_core/src/mutation/mutation.dart' show MutationEngine;

Future<void> main(List<String> args) async {
  final [path, projectId, assetId, operationId, source, at, ...mode] = args;
  final afterCommit = mode.contains('--after-commit');
  final clock = DateTime.parse(at);
  final library = await Library.open(path);
  try {
    final capture = CaptureService(
      library,
      MutationEngine(
        library.database,
        channel: Channel.app,
        clock: () => clock,
      ),
      openLease: afterCommit
          ? (library, operationId, {required create}) async {
              final lease = await openCaptureLease(
                library,
                operationId,
                create: create,
              );
              return lease == null ? null : _GatedClose(lease);
            }
          : openCaptureLease,
      afterPublish: afterCommit
          ? null
          : (manifest) => _waitForParent(manifest.artifactId),
    );
    final receipt = await capture.capture(
      CaptureInput(
        operationId: operationId,
        projectId: projectId,
        assetId: assetId,
        name: 'Captured art',
        kind: 'opaque',
        sources: [FileSource(source)],
      ),
    );
    if (afterCommit) {
      stdout.writeln(jsonEncode(receipt.toJson()));
      await stdout.flush();
    }
  } finally {
    library.close();
  }
}

Future<void> _waitForParent(String event) async {
  stdout.writeln(event);
  await stdout.flush();
  await stdin.drain<void>();
}

final class _GatedClose implements CoordinationLease {
  _GatedClose(this._lease);

  final CoordinationLease _lease;

  @override
  Future<bool> tryAcquire(FileLock mode) => _lease.tryAcquire(mode);

  @override
  Future<void> unlock() => _lease.unlock();

  @override
  Future<void> close() async {
    try {
      await _waitForParent('closing lease');
    } finally {
      await _lease.close();
    }
  }
}
