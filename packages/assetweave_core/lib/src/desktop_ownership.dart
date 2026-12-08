import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import 'coordination_lock.dart';
import 'desktop_foreground.dart';
import 'errors.dart';
import 'library.dart';
import 'mutation/mutation.dart' show Clock;

final class FocusDeliveryFailure implements Exception {
  const FocusDeliveryFailure();

  String get message => 'AssetWeave could not focus the existing window.';
}

/// The desktop coordination isolate retains this lease even when the catalog
/// isolate cannot open or loses its connection.
final class DesktopOwnership {
  DesktopOwnership._(this.ref, this._lock, this._requests);

  static const _lockName = 'app.lock';

  static Future<DesktopOwnership?> claim(
    LibraryRef ref, {
    Clock clock = DateTime.now,
    DesktopForeground foreground = const WindowsDesktopForeground(),
  }) async {
    final location = LibraryStartup.checkLocation(ref.path);
    final path = location.path;
    final requests = _FocusFiles(path);
    CoordinationLock? held;
    try {
      final existing = await CoordinationLock.open(
        path,
        _lockName,
        create: false,
      );
      if (existing != null) {
        if (!await _claim(existing)) return await requests.forward(foreground);
        held = existing;
      }
      final startup = await LibraryStartup.prepare(
        path,
        checkedLocation: location,
        existingOnly: ref.existingOnly,
        requireDirectory: ref.requireDirectory,
      );
      final inspected = await startup.inspect(
        handoffBeforeWait: held == null
            ? () async {
                final contender = await CoordinationLock.open(
                  path,
                  _lockName,
                  create: false,
                );
                if (contender == null) return false;
                try {
                  return !await contender.tryAcquire(FileLock.exclusive);
                } finally {
                  await contender.close();
                }
              }
            : null,
      );
      if (inspected == null) return await requests.forward(foreground);

      // Publish an inbox before competing for a new app lock. A contender can
      // deliver a request while the primary is still opening its catalog.
      await requests.prepare(create: true);
      if (held == null) {
        final lock = (await CoordinationLock.open(
          path,
          _lockName,
          create: true,
        ))!;
        if (!await _claim(lock)) return await requests.forward(foreground);
        held = lock;
      }
      await requests.identify(foreground.current());
      await requests.pruneTemporary(clock());
      final owner = DesktopOwnership._(startup.ownedRef, held, requests);
      held = null;
      return owner;
    } on FileSystemException {
      throw coordinationUnavailable;
    } finally {
      await held?.close();
    }
  }

  static Future<bool> _claim(CoordinationLock lock) async {
    var acquired = false;
    try {
      return acquired = await lock.tryAcquire(FileLock.exclusive);
    } finally {
      if (!acquired) await lock.close();
    }
  }

  final LibraryRef ref;
  final CoordinationLock _lock;
  final _FocusFiles _requests;

  Stream<void> get focusHints => _requests.inbox
      .watch(events: FileSystemEvent.create | FileSystemEvent.move)
      .map((_) {});

  Future<bool> takeFocusRequests() => _requests.takeFocusRequests();

  Future<void> close() async {
    try {
      await _requests.retireIdentity();
    } finally {
      await _lock.close();
    }
  }
}

final class _FocusFiles {
  _FocusFiles(String library)
    : run = Directory(p.join(library, 'run')),
      inbox = Directory(p.join(library, 'run', 'requests')),
      identity = File(p.join(library, 'run', 'app.json'));

  static const _maxBytes = 256;
  static const _focus = '{"action":"focus"}';
  // Match these small local packets exactly: jsonDecode accepts duplicate keys.
  static final _focusPacket = RegExp(
    r'^[ \t\r\n]*\{[ \t\r\n]*"action"[ \t\r\n]*:[ \t\r\n]*"focus"[ \t\r\n]*\}[ \t\r\n]*$',
  );
  static final _ownerPacket = RegExp(
    r'^\{"v":1,"pid":([1-9][0-9]{0,9}),"created":([1-9][0-9]{0,18})\}$',
  );
  static final _id = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );

  final Directory run;
  final Directory inbox;
  final File identity;

  Future<void> prepare({required bool create}) async {
    if (await coordinationDirectory(run.path, create: create) == null ||
        await coordinationDirectory(inbox.path, create: create) == null) {
      throw coordinationUnavailable;
    }
  }

  Future<DesktopOwnership?> forward(DesktopForeground foreground) async {
    try {
      await prepare(create: false);
      if (await _read(identity) case final packet?) {
        final match = _ownerPacket.firstMatch(packet);
        if (match != null) {
          final process = int.parse(match[1]!);
          final created = int.tryParse(match[2]!);
          if (process < 0xffffffff && created != null) {
            foreground.grantIfLive((process: process, created: created));
          }
        }
      }
      final id = const Uuid().v4();
      await _publish('focus-$id.tmp', p.join(inbox.path, '$id.json'), _focus);
      return null;
    } on FileSystemException {
      throw const FocusDeliveryFailure();
    } on AssetWeaveError {
      throw const FocusDeliveryFailure();
    }
  }

  Future<void> identify(ForegroundIdentity? owner) async {
    if (owner == null) {
      await retireIdentity();
      return;
    }
    final kind = coordinationKind(identity.path);
    if (kind != CoordinationKind.file && kind != CoordinationKind.missing) {
      throw coordinationUnavailable;
    }
    final id = const Uuid().v4();
    await _publish(
      'owner-$id.tmp',
      identity.path,
      '{"v":1,"pid":${owner.process},"created":${owner.created}}',
    );
  }

  Future<void> retireIdentity() async {
    try {
      if (coordinationKind(run.path) != CoordinationKind.directory) {
        throw coordinationUnavailable;
      }
      switch (coordinationKind(identity.path)) {
        case CoordinationKind.missing:
          return;
        case CoordinationKind.file:
          await identity.delete();
        case CoordinationKind.directory || CoordinationKind.other:
          throw coordinationUnavailable;
      }
    } on FileSystemException {
      throw coordinationUnavailable;
    }
  }

  Future<void> _publish(
    String temporary,
    String destination,
    String data,
  ) async {
    if (coordinationKind(run.path) != CoordinationKind.directory ||
        coordinationKind(p.dirname(destination)) !=
            CoordinationKind.directory) {
      throw coordinationUnavailable;
    }
    final draft = File(p.join(run.path, temporary));
    await draft.create(exclusive: true);
    var published = false;
    try {
      if (coordinationKind(draft.path) != CoordinationKind.file) {
        throw coordinationUnavailable;
      }
      await draft.writeAsString(data, flush: true);
      final kind = coordinationKind(destination);
      if (kind != CoordinationKind.missing && kind != CoordinationKind.file) {
        throw coordinationUnavailable;
      }
      await draft.rename(destination);
      published = true;
    } finally {
      if (!published) {
        try {
          if (coordinationKind(draft.path) == CoordinationKind.file) {
            await draft.delete();
          }
        } on FileSystemException {
          // A later primary prunes abandoned drafts outside the request inbox.
        } on AssetWeaveError {
          // An unverifiable draft is not safe to remove.
        }
      }
    }
  }

  Future<void> pruneTemporary(DateTime now) async {
    final cutoff = now.subtract(const Duration(hours: 24));
    try {
      if (coordinationKind(run.path) != CoordinationKind.directory) return;
      await for (final entry in run.list(followLinks: false)) {
        if (entry is! File) continue;
        final name = p.basename(entry.path);
        final stem = p.basenameWithoutExtension(name);
        if (!name.endsWith('.tmp') ||
            !(stem.startsWith('focus-') || stem.startsWith('owner-')) ||
            !_id.hasMatch(stem.substring(6))) {
          continue;
        }
        try {
          if (coordinationKind(entry.path) == CoordinationKind.file &&
              (await entry.lastModified()).isBefore(cutoff)) {
            await entry.delete();
          }
        } on FileSystemException {
          // Cleanup is optional and cannot change ownership.
        } on AssetWeaveError {
          // Do not touch entries whose type cannot be verified.
        }
      }
    } on FileSystemException {
      // A failure to prune drafts does not invalidate a usable inbox.
    } on AssetWeaveError {
      // Do not touch entries whose type cannot be verified.
    }
  }

  Future<bool> takeFocusRequests() async {
    var focus = false;
    try {
      await prepare(create: false);
      await for (final entry in inbox.list(followLinks: false)) {
        if (entry is! File ||
            p.extension(entry.path) != '.json' ||
            !_id.hasMatch(p.basenameWithoutExtension(entry.path))) {
          continue;
        }
        try {
          if (coordinationKind(entry.path) != CoordinationKind.file) continue;
          final data = await _read(entry);
          await entry.delete();
          if (data != null && _focusPacket.hasMatch(data)) {
            focus = true;
          }
        } on FileSystemException {
          // In particular, a failed delete never results in a focus event.
        } on AssetWeaveError {
          // Unverifiable request files are not consumed.
        }
      }
    } on FileSystemException {
      throw coordinationUnavailable;
    }
    return focus;
  }

  Future<String?> _read(File file) async {
    try {
      if (coordinationKind(file.path) != CoordinationKind.file) return null;
      final handle = await file.open();
      try {
        final bytes = await handle.read(_maxBytes + 1);
        return bytes.length > _maxBytes ? null : utf8.decode(bytes);
      } finally {
        await handle.close();
      }
    } on FormatException {
      return null;
    } on FileSystemException {
      return null;
    } on AssetWeaveError {
      return null;
    }
  }
}
