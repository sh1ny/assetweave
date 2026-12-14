import 'package:assetweave_core/assetweave_core.dart';

typedef _Range<T> = ({List<T> rows, String? cursor});

/// The visible prefix is contiguous. A burst can strand one or more already
/// loaded ranges. Keep their seek cursors and rejoin them only at overlap.
final class DecisionTimeline<T extends DecisionRecord> {
  DecisionTimeline(this._read, this._changed, {this.onNewHead});

  final Future<QueryPage<T>> Function(PageInput) _read;
  final void Function() _changed;
  final void Function(Iterable<T>)? onNewHead;
  final _retained = <_Range<T>>[];
  _Range<T> _visible = (rows: const [], cursor: null);
  Future<void>? _active;
  bool _refreshAgain = false;
  bool? _failedAtHead;
  bool ready = false;
  bool _closed = false;

  List<T> get rows => _visible.rows;
  bool get hasMore => _visible.cursor != null;
  bool get reading => _active != null;
  bool get failed => _failedAtHead != null;
  T? get latest => rows.firstOrNull;

  Future<void> refresh() {
    if (_closed) return Future.value();
    if (_active case final active?) {
      _refreshAgain = true;
      return active;
    }
    return _start(head: true);
  }

  Future<void> loadMore() => _closed || _active != null || !hasMore
      ? Future.value()
      : _start(head: false);

  Future<void> retry() => _failedAtHead == false ? loadMore() : refresh();

  Future<void> _start({required bool head}) {
    final active = _drain(head);
    _active = active;
    return active.whenComplete(() {
      _active = null;
      if (!_closed) _changed();
    });
  }

  Future<void> _drain(bool head) async {
    do {
      _refreshAgain = false;
      try {
        final page = await _read(
          PageInput(limit: 20, cursor: head ? null : _visible.cursor),
        );
        if (_closed) return;
        if (head) {
          final prior = latest?.auditEventId ?? 0;
          if (!ready || prior != page.items.firstOrNull?.auditEventId) {
            if (rows.isNotEmpty) _retained.insert(0, _visible);
            _visible = (rows: page.items, cursor: page.nextCursor);
            _rejoin();
            if (ready && onNewHead != null) {
              onNewHead!(
                page.items.takeWhile((row) => row.auditEventId > prior),
              );
            }
          }
        } else {
          _visible = (rows: [...rows, ...page.items], cursor: page.nextCursor);
          _rejoin();
        }
        ready = true;
        if (_failedAtHead == head) _failedAtHead = null;
      } on Exception {
        if (!_closed) _failedAtHead = head;
      }
      head = true;
    } while (_refreshAgain && !_closed);
  }

  void _rejoin() {
    if (_visible.cursor == null) {
      _retained.clear();
      return;
    }
    for (var index = 0; index < _retained.length;) {
      final range = _retained[index];
      final boundary = rows.last.auditEventId;
      if (boundary > range.rows.first.auditEventId) {
        index++;
        continue;
      }
      _retained.removeAt(index);
      if (boundary < range.rows.last.auditEventId) continue;
      final overlap = range.rows.indexWhere(
        (row) => row.auditEventId == boundary,
      );
      if (overlap < 0) continue;
      _visible = (
        rows: overlap + 1 == range.rows.length
            ? rows
            : [...rows, ...range.rows.skip(overlap + 1)],
        cursor: range.cursor,
      );
    }
    if (_visible.cursor == null) _retained.clear();
  }

  void close() {
    _closed = true;
    _retained.clear();
  }
}
