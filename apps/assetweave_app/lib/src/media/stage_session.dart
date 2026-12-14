part of 'media_session.dart';

final class AssetStageDraft {
  AssetStageDraft(AssetRecord asset)
    : revision = asset.revision,
      name = asset.stage ?? '';

  int revision;
  String name;
  String reason = '';
  DecisionFailure? failure;
}

final class AssetStageSession {
  AssetStageSession._(this._review);
  final ReviewSession _review;
  final _drafts = <String, AssetStageDraft>{};
  AssetRecord? asset;
  DecisionTimeline<AssetStageDecision>? history;
  List<String> suggestions = const [];
  bool suggestionsFailed = false;

  AssetStageDraft? get draft => _drafts[asset?.id];
  bool get writing => _review.pending != null;

  void _sync(AssetRecord? next) {
    final old = asset;
    if (old?.id == next?.id && old?.revision == next?.revision) return;
    asset = next;
    if (old?.id != next?.id) {
      history?.close();
      history = next == null
          ? null
          : DecisionTimeline(
              (input) => _review.read(
                ReadAssetStageHistory(
                  next.id,
                  input,
                  DecisionHistoryOrder.newestFirst,
                ),
              ),
              _review.media._signal,
            );
    }
    if (history case final active?) unawaited(active.refresh());
  }

  Future<void> start() async {
    final current = asset;
    if (current == null || writing) return;
    _drafts.putIfAbsent(current.id, () => AssetStageDraft(current));
    _review.media._signal();
    await readSuggestions();
  }

  Future<void> readSuggestions() async {
    final path = _review._libraryPath;
    try {
      final loaded = await _review.read(const ReadRecentStages());
      if (_review._libraryPath != path) return;
      suggestions = loaded;
      suggestionsFailed = false;
    } on Exception {
      if (_review._libraryPath == path) suggestionsFailed = true;
    }
    _review.media._signal();
  }

  void update({String? name, String? reason}) {
    final form = draft;
    if (form == null || writing) return;
    if (name != null) form.name = name;
    if (reason != null) form.reason = reason;
    _review.media._signal();
  }

  void resolve({required bool keep}) {
    final current = asset;
    final form = draft;
    if (current == null || form == null || writing) return;
    if (keep) {
      if (form.failure?.current?['revision'] case final int revision) {
        form.revision = revision;
      }
      form.failure = null;
    } else {
      _drafts.remove(current.id);
    }
    _review.media._signal();
  }

  Future<void> save({bool clear = false}) async {
    final current = asset;
    final form = draft;
    if (current == null ||
        form == null ||
        writing ||
        form.failure?.current != null) {
      return;
    }
    final work = _save(current, form, clear: clear);
    _review.pending = work;
    _review.media._signal();
    try {
      await work;
    } finally {
      if (identical(_review.pending, work)) _review.pending = null;
      _review.media._signal();
    }
  }

  Future<void> _save(
    AssetRecord current,
    AssetStageDraft form, {
    required bool clear,
  }) async {
    form.failure = null;
    try {
      final result = await _review.read(
        SetAssetStage(
          current.id,
          SetAssetStageInput(
            expectedAssetRevision: form.revision,
            stage: clear ? null : form.name,
            rationale: ReviewSession._reason(form.reason),
          ),
        ),
      );
      _drafts.remove(current.id);
      _sync(asset?.id == result.asset.id ? result.asset : asset);
    } on AssetWeaveError catch (error) {
      form.failure = DecisionFailure(
        error.message,
        current: error.code == AssetWeaveErrorCode.conflict
            ? error.current
            : null,
        latest: error.code == AssetWeaveErrorCode.conflict
            ? await _review._conflictProvenance(
                error.current,
                assetId: current.id,
              )
            : null,
      );
    } on CoreBusy {
      form.failure = const DecisionFailure(
        'The library is busy; nothing was saved.',
      );
    } on CoreHostLost {
      form.failure = const DecisionFailure(
        'The save outcome is unknown. Reopen the library and check the latest decision.',
      );
    } finally {
      await _review.media._captures.refresh();
      if (asset?.id == current.id) await history?.refresh();
    }
  }

  void _reset() {
    _drafts.clear();
    suggestions = const [];
    suggestionsFailed = false;
    _sync(null);
  }
}
