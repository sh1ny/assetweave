import 'dart:convert';
import 'dart:io';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:assetweave_core/src/coordination_lock.dart';
import 'package:assetweave_core/src/export/windows_export_fs.dart';
import 'package:assetweave_core/src/store/startup_wait.dart';

/// Prints [event] and waits for the test to send `go`.
///
/// Read stdin only with `readLineSync()`. On Windows, cancelling a stdin
/// subscription can leave the process running after `main` has finished:
/// https://github.com/dart-lang/sdk/issues/65207
Future<void> barrier(String event) async {
  stdout.writeln(event);
  await stdout.flush();
  if (stdin.readLineSync() != 'go') {
    throw StateError('Expected barrier release: $event');
  }
}

class _BarrierFiles extends WindowsExportFs {
  _BarrierFiles(this.mode);
  final String mode;
  var _paused = false;

  @override
  bool supportsReplacement(PinnedExportFile file) {
    final phase = switch (mode) {
      'clear' => 'before-clear-removal',
      'retry-recovery' => 'after-backup-cleared',
      _ => null,
    };
    if (phase != null && !_paused) {
      _paused = true;
      stdout.writeln(phase);
      if (stdin.readLineSync() != 'go') {
        throw StateError('Expected barrier release: $phase');
      }
    }
    return super.supportsReplacement(file);
  }

  @override
  Future<void> install(String target, String staged) async {
    await super.install(target, staged);
    if (mode == 'install') await barrier('installed');
  }

  @override
  Future<void> replace(String target, String staged, String backup) async {
    if (mode == 'partial') {
      File(target).renameSync(backup);
      throw const FileSystemException('Native replacement was incomplete.');
    }
    if (mode == 'race' || mode == 'disputed') {
      if (backup.endsWith('displaced.aw-bak')) await barrier('before-replace');
    }
    await super.replace(target, staged, backup);
    if ((mode == 'replaced' || mode == 'disputed') &&
        backup.endsWith('displaced.aw-bak')) {
      await barrier('after-replace');
    }
  }
}

Future<void> main(List<String> args) async {
  final [library, mode, slot, candidate, instant] = args;
  if (mode == 'lease') {
    final lock = (await CoordinationLock.open(library, slot, create: true))!;
    try {
      if (!await lock.tryAcquire(FileLock.exclusive)) {
        throw StateError('Lease already held');
      }
      await barrier('leased');
    } finally {
      await lock.close();
    }
    return;
  }
  final clock = DateTime.parse(instant);
  final wait = StartupWait.real();
  var firstPause = true;
  final core = await AssetWeave.open(
    LibraryRef(library),
    channel: Channel.agent,
    clock: () => clock,
    exportFileSystem: _BarrierFiles(mode),
    exportWait: mode == 'waiting'
        ? StartupWait(
            elapsed: wait.elapsed,
            pause: (delay) async {
              if (firstPause) {
                firstPause = false;
                await barrier('waiting');
              } else {
                await wait.pause(delay);
              }
            },
          )
        : wait,
  );
  try {
    if (mode == 'retry-recovery') {
      final result = await core.retryExport(slot);
      stdout.writeln(jsonEncode({'export': result}));
      return;
    }
    final state = core.getSlotDecision(slot);
    final result = await core.selectCandidate(
      slot,
      SelectCandidateInput(
        expectedSlotRevision: state.slot.revision,
        nextCandidateId: candidate.isEmpty ? null : candidate,
        expectedCandidateRevision: candidate.isEmpty
            ? null
            : core.getCandidate(candidate).revision,
        instruction: 'Select this original for the export.',
      ),
    );
    stdout.writeln(jsonEncode(result));
  } finally {
    core.close();
  }
}
