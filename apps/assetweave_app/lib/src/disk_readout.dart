import 'dart:async';

import 'package:assetweave_core/assetweave_core.dart';
import 'package:intl/intl.dart';

import 'catalog_session.dart' show Schedule;

enum DiskRounding { nearest, up, down }

String diskSize(int bytes, [DiskRounding rounding = DiskRounding.nearest]) {
  const units = ['B', 'KiB', 'MiB', 'GiB', 'TiB'];
  var unit = 0, scale = 1;
  while (unit < units.length - 1 && bytes >= scale * 1024) {
    scale *= 1024;
    unit++;
  }
  final bias = switch (rounding) {
    DiskRounding.up => scale - 1,
    DiskRounding.down => 0,
    DiskRounding.nearest => scale ~/ 2,
  };
  final tenths = bytes ~/ scale * 10 + (bytes % scale * 10 + bias) ~/ scale;
  return '${tenths ~/ 10}.${tenths % 10} ${units[unit]}';
}

final _day = DateFormat('d MMM', 'en_US');
final _clock = DateFormat('HH:mm', 'en_US');
String checkedTime(DateTime time) => _clock.format(time.toLocal());

final class DiskReadout {
  DiskReadout(
    this.path,
    this.clock,
    this.schedule,
    this.changed, {
    this.count = countLibraryBytes,
    this.probe = readLibrarySpace,
  });
  final String path;
  final Clock clock;
  final Schedule schedule;
  final void Function() changed;
  final Future<int?> Function(String) count, probe;
  int? used, free;
  DateTime? _lastGood;
  bool _failed = false,
      _slow = false,
      _running = false,
      _again = false,
      _closed = false;
  int _revision = 0;
  void Function()? _cancel;
  Future<void>? _reading;

  String get drive => path.substring(0, 2);
  String get remaining => free == null
      ? 'Free space unknown'
      : '${diskSize(free!, DiskRounding.down)} free';
  String get _stamp {
    final last = _lastGood!.toLocal();
    final today = clock().toLocal();
    return last.year == today.year &&
            last.month == today.month &&
            last.day == today.day
        ? checkedTime(last)
        : _day.format(last);
  }

  String get label {
    final size = used == null
        ? (_failed ? 'Library size unknown' : 'Counting library size…')
        : 'Library ${diskSize(used!)}${_failed ? ' at $_stamp' : ''}';
    return '$size · $remaining${_slow ? ' · Counting again…' : ''}';
  }

  String get tooltip {
    if (_failed && used == null && free == null) {
      return "AssetWeave couldn't count the library folder, and Windows didn't report the free space on drive $drive.";
    }
    if (_failed) {
      if (used == null) {
        return "AssetWeave couldn't count the library folder. It counts again after the next capture or when you reopen the app.";
      }
      final reason = 'The last count failed, so this is the size at $_stamp.';
      return '$reason AssetWeave counts again after the next capture or when you reopen the app.';
    }
    if (free == null) {
      return "Windows didn't report the free space on drive $drive.";
    }
    return 'The library size covers artwork, files still being saved and the database. Drive $drive has $remaining.';
  }

  Future<void> check() {
    final revision = ++_revision;
    return _reading = probe(path).then((value) async {
      if (_closed) return;
      if (revision != _revision) return _reading!;
      if (value != free) {
        free = value;
        changed();
      }
    });
  }

  Future<void> recount() async {
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    if (used != null) {
      _cancel = schedule(const Duration(milliseconds: 400), () async {
        _slow = true;
        changed();
      });
    }
    do {
      _again = false;
      final value = await count(path);
      if (_closed) return;
      _failed = value == null;
      if (value != null) {
        used = value;
        _lastGood = clock();
      }
    } while (_again);
    _cancel?.call();
    _running = _slow = false;
    changed();
  }

  void close() {
    _closed = true;
    _cancel?.call();
  }
}
