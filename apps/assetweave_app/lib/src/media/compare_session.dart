part of 'media_session.dart';

final class CompareColumn {
  CompareColumn._(this.row);

  CandidateArtwork row;
  bool eligible = true;
  MediaDescription? description;
  ArtworkFrame? frame;
  bool failed = false;

  String get id => row.candidate.id;
  MemberMedia? get member => frame?.member ?? description?.members.firstOrNull;
}

/// The ordered marks own the comparison's previews, but the active placement
/// is always the workbench viewer. Decision actions never carry a second ID.
final class CompareSession {
  CompareSession._(this._media);

  static const _full = 'Compare shows up to 4 candidates. Remove one first.';
  static const _needAlternative =
      'Mark one or more alternatives in the filmstrip with X, then compare.';
  static const _pending =
      'Wait for the current action to finish before changing the active candidate.';
  static const _pendingRemoval =
      'The active candidate cannot be removed while its action is pending.';

  final MediaSession _media;
  final _marks = <String, CompareColumn>{};
  bool _comparing = false;
  int _generation = 0;
  Future<void>? _loading;
  int? zoom;
  Offset pan = Offset.zero;
  String? notice;

  bool get active => _comparing && _media.viewer?.candidateId != null;
  bool get locked => _media.review.writing || _media.exports.pending != null;
  Iterable<String> get ids => _marks.keys;
  Iterable<CompareColumn> get columns => _marks.values;
  Future<void>? get loading => _loading;

  bool contains(String id) => _marks.containsKey(id);

  CandidateArtwork? _listed(String id) {
    for (final row in _media.items) {
      if (row.candidate.id == id) return row;
    }
    final placed = _media.current;
    return placed?.candidate.id == id ? placed : null;
  }

  bool _eligible(CandidateArtwork row) =>
      row.candidate.slotId == _media.slot?.id &&
      (_media.includeHidden || !row.candidate.hidden);

  Future<void> toggle(String id) async {
    if (contains(id)) {
      await remove(id);
      return;
    }
    final row = _listed(id);
    if (row == null || !_eligible(row)) return;
    if (_marks.length == 4) {
      _announce(_full);
      return;
    }
    _marks[id] = CompareColumn._(row);
    _announce(null);
    if (active) await _load();
  }

  Future<void> open({required bool fromReview}) async {
    if (_comparing || _media.slot == null || locked) return;
    if (fromReview) {
      final current = _media.review.placed;
      if (current == null) return;
      final id = current.candidate.id;
      if (!_marks.keys.any((key) => key != id)) {
        _announce(_needAlternative);
        return;
      }
      if (!contains(id) && _marks.length == 4) {
        _announce(_full);
        return;
      }
      _marks.putIfAbsent(id, () => CompareColumn._(current));
      _comparing = true;
      _media.gameSize.pan = Offset.zero;
      await _show(_marks[id]!);
    } else if (_marks.length >= 2 && _media.viewer == null) {
      _comparing = true;
      await _show(_marks.values.first);
    }
  }

  /// The identity and review guard change before the first await. A column's
  /// button may use the existing review API immediately after activation.
  Future<void> activate(String id) {
    final column = _marks[id];
    final old = _media.viewer?.candidateId;
    if (!_comparing || column == null) return Future.value();
    if (old != null && locked && old != id) {
      _announce(_pending);
      return Future.value();
    }
    if (old == id) return Future.value();
    return _show(column);
  }

  Future<void> _show(CompareColumn column) {
    final id = column.id;
    final old = _media.viewer?.candidateId;
    if (old != id) {
      _media.review.failure = null;
      _media.review.retry = null;
    }
    notice = null;
    _media._active = id;
    _media.arrivals.remove(id);
    _media.inspector = MediaInspectorTab.decisions;
    return _media._open(
      ViewerPosition(column.row.candidate.artifactId, candidateId: id),
      column.eligible ? column.row : null,
    );
  }

  Future<void> step(int delta) {
    final current = ids.toList();
    final next = current.indexOf(_media.viewer?.candidateId ?? '') + delta;
    if (!active || next < 0 || next >= current.length) return Future.value();
    return activate(current[next]);
  }

  Future<void> remove(String id) async {
    if (!contains(id)) return;
    final wasActive = active && _media.viewer?.candidateId == id;
    if (wasActive && locked) {
      _announce(_pendingRemoval);
      return;
    }
    final index = wasActive ? ids.toList().indexOf(id) : 0;
    _marks.remove(id);
    notice = null;
    if (!active) {
      _media._signal();
      return;
    }
    if (_marks.length < 2) {
      final remaining = _marks.values.firstOrNull;
      _leave();
      if (remaining == null || !remaining.eligible) {
        _media.back();
      } else {
        final row = remaining.row;
        await _media._open(
          ViewerPosition(row.candidate.artifactId, candidateId: remaining.id),
          row,
        );
      }
    } else if (wasActive) {
      await activate(ids.elementAt(index.clamp(0, _marks.length - 1)));
    } else {
      _media._signal();
    }
  }

  void clear() {
    if (_comparing) return;
    _marks.clear();
    _announce(null);
  }

  void setZoom(int? value) {
    if (zoom == value) return;
    zoom = value;
    setPan(Offset.zero, force: true);
  }

  void setPan(Offset value, {bool force = false}) {
    if (pan == value && !force) return;
    pan = value;
    _media._signal();
  }

  void _announce(String? value) {
    notice = value;
    _media._signal();
  }

  void _leave() {
    _comparing = false;
    _generation++;
    notice = null;
    zoom = null;
    pan = Offset.zero;
    _marks.removeWhere((_, column) => !column.eligible);
    for (final column in columns) {
      column.frame = null;
      column.description = null;
      column.failed = false;
    }
  }

  void _reset({required bool keepMarks}) {
    _leave();
    if (!keepMarks) _marks.clear();
  }

  Future<void> _refresh(int epoch) async {
    for (final column in columns.toList()) {
      var row = _listed(column.id);
      // A mark can lie beyond the currently loaded window or be filtered out.
      if (row == null || row == _media._viewerPlacement) {
        try {
          row = await _media.request(ReadCandidate(column.id));
        } on AssetWeaveError catch (error) {
          if (error.code != AssetWeaveErrorCode.notFound) rethrow;
          row = null;
        }
      }
      if (!_media._live(epoch)) return;
      if (!identical(_marks[column.id], column)) continue;
      column.eligible = row != null && _eligible(row);
      if (column.eligible) column.row = row!;
      if (!column.eligible && !_comparing) _marks.remove(column.id);
      if (active && _media.viewer?.candidateId == column.id) {
        _media._viewerPlacement = column.eligible ? column.row : null;
      }
    }
  }

  void _useActiveStill() {
    if (!active) return;
    final column = _marks[_media.viewer!.candidateId];
    _media.description = column?.description;
    _media.frame = column?.frame;
    _media._openRevision = column?.description?.artwork.revision;
    _media.frameError = column?.failed ?? false;
  }

  Future<void> retry(CompareColumn column) {
    column.description = null;
    column.frame = null;
    column.failed = false;
    return _load();
  }

  // One shared drain even across a rapid slot change. Describe all the stills
  // before publishing decoded ones so decode order doesn't determine Fit.
  Future<void> _load() => _loading ??= _drain();

  Future<void> _drain() async {
    await Future<void>.value();
    try {
      while (active && !_media._disposed) {
        final generation = _generation;
        final pending = columns.where((column) => !column.failed).toList();
        for (final column in pending) {
          if (!_retains(column, generation) || column.description != null) {
            continue;
          }
          try {
            final description = await _media.request(
              DescribeArtwork(
                column.row.candidate.artifactId,
                inspectModels: false,
              ),
            );
            if (_retains(column, generation)) column.description = description;
          } on Exception {
            if (_retains(column, generation)) column.failed = true;
          }
        }
        for (final column in pending) {
          final member = column.member;
          if (!_retains(column, generation) ||
              column.frame != null ||
              column.failed ||
              member == null) {
            continue;
          }
          try {
            final frame = await _media._decodeStage(
              column.row.candidate.artifactId,
              member,
              () => _retains(column, generation),
            );
            if (_retains(column, generation)) column.frame = frame;
          } on Exception {
            if (_retains(column, generation)) column.failed = true;
          }
          if (active) {
            _useActiveStill();
            _media._signal();
          }
        }
        if (!columns.any((column) => column.frame == null && !column.failed)) {
          break;
        }
      }
    } finally {
      _loading = null;
      if (active) {
        _useActiveStill();
        _media._signal();
      }
    }
  }

  bool _retains(CompareColumn column, int generation) =>
      active &&
      !_media._disposed &&
      generation == _generation &&
      identical(_marks[column.id], column);
}
