import 'dart:async';
import 'dart:isolate';
import 'dart:io';
import 'dart:typed_data';

import '../capture/artifact_catalog.dart';
import '../content/content_store.dart';
import 'export_plan.dart';
import 'windows_export_fs.dart';

const _unsafe = UnsafeExportEntry();
const exportIoFailure = FileSystemException(
  'The game file could not be written safely.',
);

typedef ExportCheckpoint = ({
  String staged,
  String observed,
  String sha256,
  String directory,
});
typedef ExportObservation = ({ObservedFile stamp, bool canReplace});
typedef PublishOutcome = ({bool blocked, List<String> preserved});
typedef ExportPreviewBytes = ({
  Uint8List bytes,
  DateTime modifiedAt,
  ObservedFile stamp,
});

enum _Command {
  openArtwork,
  resolve,
  observe,
  prepare,
  publish,
  clearTemp,
  remove,
  recover,
  preserved,
  preview,
  close,
}

/// One I/O isolate owns all Windows handles during an attempt. The caller
/// sends only path/member records, and commits SQLite between commands.
final class ExportDisk {
  ExportDisk._(this._replies, this._responses, this._send);

  static Future<ExportDisk> open(
    String root,
    String library,
    WindowsExportFs fs,
  ) async {
    final replies = ReceivePort();
    final responses = StreamIterator<Object?>(replies);
    try {
      await Isolate.spawn(
        _serve,
        (replies.sendPort, root, library, fs),
        onError: replies.sendPort,
        onExit: replies.sendPort,
      );
      if (!await responses.moveNext()) throw exportIoFailure;
      if (responses.current case final SendPort commands) {
        Isolate.current.addOnExitListener(commands);
        return ExportDisk._(replies, responses, commands);
      }
      if (responses.current case (false, final Object error)) throw error;
      throw exportIoFailure;
    } catch (_) {
      replies.close();
      await responses.cancel();
      rethrow;
    }
  }

  final ReceivePort _replies;
  final StreamIterator<Object?> _responses;
  final SendPort _send;

  Future<T> _run<T>(_Command command, [Object? data]) async {
    _send.send((command, data));
    if (!await _responses.moveNext()) throw exportIoFailure;
    return switch (_responses.current) {
      (true, final value) => value as T,
      (false, final Object error) => throw error,
      _ => throw exportIoFailure,
    };
  }

  Future<String> openArtwork(RegisteredArtwork artwork) =>
      _run(_Command.openArtwork, artwork);
  Future<String> resolve(String path, {required bool directory}) =>
      _run(_Command.resolve, (path, directory));
  Future<Map<String, ExportObservation>> observe(
    Map<String, Set<int>?> sizes,
  ) => _run(_Command.observe, sizes);
  Future<ExportCheckpoint?> prepare(
    String path,
    String intent,
    int ordinal,
    ObservedFile? expected,
  ) => _run(_Command.prepare, (path, intent, ordinal, expected));
  Future<PublishOutcome> publish(ExportFile file, String intent) =>
      _run(_Command.publish, (file, intent));
  Future<void> cleanTemp(String path) => _run(_Command.clearTemp, path);
  Future<bool> remove(String path, ObservedFile expected) =>
      _run(_Command.remove, (path, expected));
  Future<List<String>> recover(
    ExportFile file,
    String intent,
    ExportCheckpoint? checkpoint,
  ) => _run(_Command.recover, (file, intent, checkpoint));
  Future<List<String>> preserved(List<String> paths) =>
      _run(_Command.preserved, paths);
  Future<ExportPreviewBytes?> preview(String path) =>
      _run(_Command.preview, path);

  Future<void> close() async {
    Isolate.current.removeOnExitListener(_send);
    try {
      await _run<void>(_Command.close);
    } finally {
      _replies.close();
      await _responses.cancel();
    }
  }
}

Future<void> _serve((SendPort, String, String, WindowsExportFs) options) async {
  final (reply, root, library, fs) = options;
  final _DiskSession disk;
  try {
    disk = _DiskSession(ExportPathScope(root), ContentStore(library), fs);
  } catch (error) {
    reply.send((false, error));
    return;
  }
  final inbox = ReceivePort();
  reply.send(inbox.sendPort);
  try {
    await for (final message in inbox) {
      if (message == null) return;
      final (command, raw) = message as (_Command, Object?);
      try {
        final Object? result;
        switch (command) {
          case _Command.openArtwork:
            result = disk.openArtwork(raw! as RegisteredArtwork);
          case _Command.resolve:
            final (path, directory) = raw! as (String, bool);
            result = disk.scope.resolve(path, directory: directory);
          case _Command.observe:
            result = disk.observe(raw! as Map<String, Set<int>?>);
          case _Command.prepare:
            final (path, intent, ordinal, expected) =
                raw! as (String, String, int, ObservedFile?);
            result = disk.prepare(path, intent, ordinal, expected);
          case _Command.publish:
            final (file, intent) = raw! as (ExportFile, String);
            result = await disk.publish(file, intent);
          case _Command.clearTemp:
            disk.cleanTemp(raw! as String);
            result = null;
          case _Command.remove:
            final (path, expected) = raw! as (String, ObservedFile);
            result = disk.remove(path, expected);
          case _Command.recover:
            final (file, intent, checkpoint) =
                raw! as (ExportFile, String, ExportCheckpoint?);
            result = disk.recover(file, intent, checkpoint);
          case _Command.preserved:
            result = disk.preserved(raw! as List<String>);
          case _Command.preview:
            result = disk.preview(raw! as String);
          case _Command.close:
            disk.close();
            reply.send((true, null));
            return;
        }
        reply.send((true, result));
      } catch (error) {
        reply.send((false, error));
      }
    }
  } finally {
    disk.close();
    inbox.close();
  }
}

final class ExportChanged extends FileSystemException {
  const ExportChanged(this.relativePath) : super('A game file changed.');
  final String relativePath;
}

final class _DiskSession {
  _DiskSession(this.scope, this.store, this.fs);
  final ExportPathScope scope;
  final ContentStore store;
  final WindowsExportFs fs;
  ContentManifest? _artwork;
  PinnedExportFile? _guard;
  String? _stagedIdentity;
  ExportCheckpoint? _checkpoint;

  String openArtwork(RegisteredArtwork artwork) {
    final manifest = _artwork = verifiedArtworkManifest(store, artwork);
    if (manifest.members.length > 1) return 'png';
    final first = manifest.members.single;
    return memberExtension(
      first,
      store.readRegisteredPrefix(manifest.artifactId, first, 8),
    );
  }

  Map<String, ExportObservation> observe(Map<String, Set<int>?> sizes) {
    final states = <String, ExportObservation>{};
    for (final MapEntry(key: path, value: lengths) in sizes.entries) {
      final file = scope.openFile(path);
      if (file == null) continue;
      try {
        states[path] = (
          stamp: _stamp(
            file,
            hash: lengths == null || lengths.contains(file.byteCount),
          ),
          canReplace: fs.supportsReplacement(file),
        );
      } finally {
        file.close();
      }
    }
    return states;
  }

  ExportCheckpoint? prepare(
    String path,
    String intent,
    int ordinal,
    ObservedFile? expected,
  ) {
    _guard?.close();
    _guard = null;
    _stagedIdentity = null;
    _checkpoint = null;
    final guard = scope.openFile(path);
    _guard = guard;
    if ((guard == null) != (expected == null) ||
        (guard != null && _stamp(guard) != expected)) {
      throw ExportChanged(path);
    }
    if (guard != null && !fs.supportsReplacement(guard)) throw exportIoFailure;
    final artwork = _artwork!;
    final member = artwork.members[ordinal];
    final staged = exportTemp(path, intent);
    final identity = _stagedIdentity = scope.stage(
      staged,
      (write) => fs.stageMember(
        (consume) =>
            store.copyRegisteredMember(artwork.artifactId, member, consume),
        write,
      ),
    );
    if (guard == null) return null;
    final backup = exportBackupFolder(path, intent);
    final directory = scope.createBackupDirectory(backup);
    return _checkpoint = (
      staged: identity,
      observed: expected!.identity,
      sha256: expected.sha256!,
      directory: directory,
    );
  }

  Future<PublishOutcome> publish(ExportFile file, String intent) async {
    final target = file.path;
    final temp = exportTemp(target, intent);
    final checkpoint = _checkpoint;
    final stage = _stagedIdentity;
    try {
      if (scope.fileIdentity(temp) != stage) throw exportIoFailure;
      if (checkpoint == null) {
        try {
          await fs.install(scope.absolute(target), scope.absolute(temp));
        } on FileSystemException {
          if (scope.fileIdentity(target) != null) {
            return (blocked: true, preserved: const <String>[]);
          }
          rethrow;
        }
        if (!_matches(target, stage, file.sha256)) {
          return (blocked: true, preserved: const <String>[]);
        }
        return (blocked: false, preserved: const <String>[]);
      }
      final folder = exportBackupFolder(target, intent);
      final displaced = displacedBackup(folder);
      final restore = restoreBackup(folder);
      if (scope.directoryIdentity(folder) != checkpoint.directory ||
          scope.fileIdentity(displaced) != null ||
          scope.fileIdentity(restore) != null) {
        throw _unsafe;
      }
      if (scope.fileIdentity(target) != checkpoint.observed) {
        return (blocked: true, preserved: const <String>[]);
      }
      try {
        await fs.replace(
          scope.absolute(target),
          scope.absolute(temp),
          scope.absolute(displaced),
        );
      } on FileSystemException {
        final found = preserved([displaced, restore]);
        if (found.isNotEmpty) return (blocked: false, preserved: found);
        rethrow;
      } finally {
        _guard?.close();
        _guard = null;
      }
      if (!_matches(target, checkpoint.staged, file.sha256)) {
        final found = preserved([displaced, restore]);
        if (found.isEmpty) throw exportIoFailure;
        return (blocked: false, preserved: found);
      }
      final backup = scope.openFile(displaced);
      if (backup == null) throw exportIoFailure;
      var safeToRemoveDirectory = false;
      try {
        final edit = _stamp(backup);
        if (edit.identity == checkpoint.observed &&
            edit.sha256 == checkpoint.sha256) {
          backup.delete();
          safeToRemoveDirectory = true;
        } else {
          final restored = await _restore(
            file,
            checkpoint,
            temp,
            backup,
            edit,
            restore,
          );
          if (!restored) {
            return (blocked: false, preserved: preserved([displaced, restore]));
          }
          final cleaned = remove(restore, (
            identity: checkpoint.staged,
            sha256: file.sha256,
            byteCount: file.byteCount,
          ));
          if (!cleaned) {
            return (blocked: false, preserved: preserved([displaced, restore]));
          }
          backup.delete();
          safeToRemoveDirectory = true;
          return (blocked: true, preserved: const <String>[]);
        }
      } finally {
        backup.close();
        if (safeToRemoveDirectory) {
          scope.removeBackupDirectory(folder, checkpoint.directory);
        }
      }
      return (blocked: false, preserved: const <String>[]);
    } on FileSystemException {
      if (checkpoint != null) {
        final folder = exportBackupFolder(file.path, intent);
        final found = preserved([
          displacedBackup(folder),
          restoreBackup(folder),
        ]);
        if (found.isNotEmpty) return (blocked: false, preserved: found);
      }
      rethrow;
    } finally {
      _guard?.close();
      _guard = null;
    }
  }

  Future<bool> _restore(
    ExportFile file,
    ExportCheckpoint checkpoint,
    String temp,
    PinnedExportFile backup,
    ObservedFile edit,
    String secondBackup,
  ) async {
    try {
      final current = scope.openFile(file.path);
      if (current == null) return false;
      try {
        if (current.identity != checkpoint.staged ||
            current.sha256OfFile() != file.sha256 ||
            edit.sha256 == null) {
          return false;
        }
        final restored = scope.stage(temp, backup.stream);
        if (scope.fileIdentity(file.path) != checkpoint.staged ||
            scope.fileIdentity(temp) != restored ||
            scope.fileIdentity(secondBackup) != null) {
          return false;
        }
        await fs.replace(
          scope.absolute(file.path),
          scope.absolute(temp),
          scope.absolute(secondBackup),
        );
        return _matches(file.path, restored, edit.sha256!) &&
            _matches(secondBackup, checkpoint.staged, file.sha256);
      } finally {
        current.close();
      }
    } on FileSystemException {
      return false;
    }
  }

  bool _matches(String path, String? identity, String sha256) {
    final current = scope.openFile(path, guard: false);
    if (current == null) return false;
    try {
      return current.identity == identity && current.sha256OfFile() == sha256;
    } finally {
      current.close();
    }
  }

  List<String> recover(
    ExportFile file,
    String intent,
    ExportCheckpoint? checkpoint,
  ) {
    final directory = exportBackupFolder(file.path, intent);
    final displaced = displacedBackup(directory);
    final restore = restoreBackup(directory);
    final found = preserved([displaced, restore]);
    if (checkpoint != null && found.length <= 1 && !found.contains(restore)) {
      try {
        if (scope.directoryIdentity(directory) == checkpoint.directory) {
          if (found.isEmpty) {
            scope.removeBackupDirectory(directory, checkpoint.directory);
          } else if (_matches(file.path, checkpoint.staged, file.sha256)) {
            final backup = scope.openFile(displaced);
            if (backup != null) {
              try {
                if (backup.identity == checkpoint.observed &&
                    backup.sha256OfFile() == checkpoint.sha256) {
                  backup.delete();
                }
              } finally {
                backup.close();
              }
            }
            scope.removeBackupDirectory(directory, checkpoint.directory);
            return preserved(found);
          }
        }
      } on FileSystemException {
        return preserved(found);
      }
    }
    return found;
  }

  List<String> preserved(List<String> paths) => [
    for (final path in paths)
      if (_possiblyPresent(path)) path,
  ];

  bool _possiblyPresent(String path) {
    try {
      return scope.fileIdentity(path) != null;
    } on FileSystemException {
      return true;
    }
  }

  void cleanTemp(String path) {
    final file = scope.openFile(path);
    if (file == null) return;
    try {
      file.delete();
    } finally {
      file.close();
    }
  }

  bool remove(String path, ObservedFile expected) {
    final file = scope.openFile(path);
    if (file == null) return true;
    try {
      if (_stamp(file) != expected) return false;
      file.delete();
      return true;
    } finally {
      file.close();
    }
  }

  ExportPreviewBytes? preview(String path) {
    final file = scope.openFile(path, guard: false);
    if (file == null) return null;
    try {
      final stamp = _stamp(file);
      final bytes = file.bytes();
      return bytes == null
          ? null
          : (bytes: bytes, modifiedAt: file.modifiedAt, stamp: stamp);
    } finally {
      file.close();
    }
  }

  void close() {
    _guard?.close();
    _guard = null;
    scope.close();
  }
}

ObservedFile _stamp(PinnedExportFile file, {bool hash = true}) => (
  identity: file.identity,
  sha256: hash ? file.sha256OfFile() : null,
  byteCount: file.byteCount,
);
