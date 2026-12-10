part of 'media_session.dart';

final class ReviewDraft {
  ReviewDraft(CandidateRecord candidate, SlotRecord slot)
    : candidateRevision = candidate.revision,
      slotRevision = slot.revision,
      state = candidate.reviewState;

  int candidateRevision;
  int slotRevision;
  CandidateReviewState state;
  String reason = '';
  DecisionFailure? failure;
}

final class DecisionFailure {
  const DecisionFailure(this.message, {this.current, this.latest});
  final String message;
  final Map<String, Object?>? current;
  final DecisionRecord? latest;
}

typedef DecisionRetry = ({
  CandidateReviewState? state,
  bool clear,
  String? reason,
});

final class RejectionChoice {
  const RejectionChoice(this.disposition, this.reason, this.replacement);
  final SelectionDisposition disposition;
  final String reason;
  final CandidateRecord? replacement;
}

final class ReviewSession {
  ReviewSession._(this.media);
  String? _libraryPath;
  final MediaSession media;
  final _drafts = <String, ReviewDraft>{};
  late final stage = AssetStageSession._(this);
  DecisionTimeline<CandidateReviewDecision>? candidateHistory;
  DecisionTimeline<SlotSelectionDecision>? selectionHistory;
  String? _candidateScope;
  String? _selectionScope;
  final _arrived = <int, DecisionRecord>{};
  final decisionTints = <int>{};
  final candidateTints = <String>{};
  String? announcement;
  VoidCallback? _fadeDecisions;
  VoidCallback? _announceDecisions;
  SlotDecisionState? selection;
  String? notice;
  DecisionFailure? failure;
  DecisionRetry? retry;
  bool writing = false;
  Future<void>? pending;
  (String, int, String?)? _undo;

  Future<T> read<T>(DecisionCommand<T> command) =>
      media.catalog.withHost((host) => host.decision(command));

  Future<void> _syncHistory() async {
    final candidate = placed?.candidate.id;
    final slot = candidate == null ? null : media.slot?.id;
    if (_candidateScope != candidate) {
      if (failure != null) {
        failure = null;
        retry = null;
      }
      candidateHistory?.close();
      _candidateScope = candidate;
      candidateHistory = candidate == null
          ? null
          : DecisionTimeline(
              (input) => read(
                ReadCandidateReviewHistory(
                  candidate,
                  input,
                  DecisionHistoryOrder.newestFirst,
                ),
              ),
              media._signal,
              onNewHead: _reported,
            );
    }
    if (_selectionScope != slot) {
      selectionHistory?.close();
      _selectionScope = slot;
      selectionHistory = slot == null
          ? null
          : DecisionTimeline(
              (input) => read(
                ReadSlotSelectionHistory(
                  slot,
                  input,
                  DecisionHistoryOrder.newestFirst,
                ),
              ),
              media._signal,
              onNewHead: _reported,
            );
    }
    if (candidateHistory != null && selectionHistory != null) {
      await Future.wait([
        candidateHistory!.refresh(),
        selectionHistory!.refresh(),
      ]);
    }
  }

  void _reported(Iterable<DecisionRecord> entries) {
    var changed = false;
    for (final entry in entries) {
      if (entry.actor != Channel.agent) continue;
      changed = true;
      _arrived[entry.auditEventId] = entry;
      decisionTints.add(entry.auditEventId);
      switch (entry) {
        case CandidateReviewDecision(:final candidateId):
          candidateTints.add(candidateId);
        case SlotSelectionDecision(:final previous, :final next):
          if (previous != null) candidateTints.add(previous.candidateId);
          if (next != null) candidateTints.add(next.candidateId);
        case AssetStageDecision():
          break;
      }
    }
    if (!changed) return;
    _fadeDecisions?.call();
    _fadeDecisions = media.catalog.schedule(
      CatalogSession.arrivalDuration,
      () async {
        decisionTints.clear();
        candidateTints.clear();
        media._signal();
      },
    );
    _announceDecisions ??= media.catalog.schedule(const Duration(seconds: 2), () async {
      _announceDecisions = null;
      if (_arrived.isEmpty) return;
      final newest = _arrived.values.reduce(
        (left, right) => left.auditEventId > right.auditEventId ? left : right,
      );
      final count = _arrived.length;
      announcement =
          'Agent relayed $count ${count == 1 ? 'decision' : 'decisions'}. ${newest.authority.instruction}';
      _arrived.clear();
      media._signal();
    });
  }

  Future<DecisionRecord?> _conflictProvenance(
    Map<String, Object?>? current, {
    String? assetId,
  }) async {
    final id = current?['id'];
    if (id is! String) return null;
    final request = PageInput(limit: 1);
    const order = DecisionHistoryOrder.newestFirst;
    try {
      final DecisionRecord? latest = id == assetId
          ? (await read(ReadAssetStageHistory(id, request, order)))
                .items
                .firstOrNull
          : id == media.slot?.id
          ? (await read(ReadSlotSelectionHistory(id, request, order)))
                .items
                .firstOrNull
          : (await read(ReadCandidateReviewHistory(id, request, order)))
                .items
                .firstOrNull;
      return latest?.revision == current?['revision'] ? latest : null;
    } on Exception {
      return null;
    }
  }

  CandidateArtwork? get placed {
    final slot = media.slot;
    final viewer = media.viewer;
    final row = media.current;
    final candidate = row?.candidate;
    if (slot == null ||
        viewer?.candidateId == null ||
        candidate == null ||
        candidate.id != viewer!.candidateId ||
        candidate.slotId != slot.id ||
        candidate.artifactId != viewer.artworkId ||
        (candidate.hidden && !media.includeHidden)) {
      return null;
    }
    return row;
  }

  bool get canDecide =>
      placed != null &&
      selection != null &&
      !writing &&
      media.exports.pending == null &&
      failure?.current == null;
  bool get canUndo =>
      _undo != null && !writing && media.exports.pending == null;
  bool get isSelected =>
      selection?.slot.selectedCandidateId != null &&
      selection?.slot.selectedCandidateId == placed?.candidate.id;

  String get selectionLabel {
    final result = selection;
    if (result == null) return 'Loading selection…';
    final id = result.slot.selectedCandidateId;
    if (id == null) return 'No selection';
    if (id == placed?.candidate.id) return '${placed!.name} (this one)';
    return candidateName(id) ?? 'Selected candidate';
  }

  String? candidateName(String id) {
    for (final row in media.items) {
      if (row.candidate.id == id) return row.name;
    }
    final summary =
        media._captures.assetOverview?.slots[media.slot?.id]?.selected;
    return summary?.candidateId == id ? summary!.name : null;
  }

  ReviewDraft? get draft {
    final row = placed;
    final slot = selection?.slot;
    return row == null || slot == null
        ? null
        : _drafts[row.candidate.id] ?? ReviewDraft(row.candidate, slot);
  }

  void updateDraft({CandidateReviewState? state, String? reason}) {
    final row = placed;
    final slot = selection?.slot;
    if (row == null || slot == null || writing) return;
    final form = _drafts.putIfAbsent(
      row.candidate.id,
      () => ReviewDraft(row.candidate, slot),
    );
    if (state != null) form.state = state;
    if (reason != null) form.reason = reason;
    media._signal();
  }

  void resolveDraft({required bool keep}) {
    final row = placed;
    final slot = selection?.slot;
    final form = _drafts[row?.candidate.id];
    if (row == null || slot == null || form == null) return;
    if (keep) {
      final current = form.failure?.current;
      if (current?['revision'] case final int revision) {
        final id = current!['id'];
        if (id == row.candidate.id) form.candidateRevision = revision;
        if (id == slot.id) form.slotRevision = revision;
      }
      form.failure = null;
    } else {
      _drafts.remove(row.candidate.id);
    }
    media._signal();
  }

  Future<void> saveReview(
    CandidateArtwork observed,
    SlotRecord slot,
    CandidateReviewState state, {
    ReviewDraft? form,
    RejectionChoice? rejection,
    String? initialReason,
  }) async {
    final id = observed.candidate.id;
    if (!canDecide ||
        placed?.candidate.id != id ||
        selection?.slot.id != slot.id) {
      return;
    }
    if (form != null && rejection != null) form.reason = rejection.reason;
    await _write(
      (epoch) async {
        final result = await read(
          ReviewCandidate(
            id,
            ReviewCandidateInput(
              expectedCandidateRevision:
                  form?.candidateRevision ?? observed.candidate.revision,
              expectedSlotRevision: state == CandidateReviewState.rejected
                  ? (form?.slotRevision ?? slot.revision)
                  : null,
              nextState: state,
              rationale: _reason(
                rejection?.reason ?? form?.reason ?? initialReason,
              ),
              disposition: rejection?.disposition,
              replacementCandidateId: rejection?.replacement?.id,
              expectedReplacementCandidateRevision:
                  rejection?.replacement?.revision,
            ),
          ),
        );
        if (!media._live(epoch)) return;
        if (form != null) _drafts.remove(id);
        if (result.selection case final latest?) selection = latest;
        notice =
            '${reviewLabel(state)}: ${observed.name}. Revision ${result.candidate.revision}.';
      },
      form: form,
      exportSlot: switch (rejection?.disposition) {
        SelectionDisposition.clear || SelectionDisposition.replace => slot.id,
        _ => null,
      },
      retryOnConflict: (
        state: state,
        clear: false,
        reason: rejection?.reason ?? initialReason,
      ),
    );
  }

  Future<void> selectCurrent({ReviewDraft? form, bool clear = false}) async {
    final row = placed;
    final before = selection;
    if (row == null ||
        before == null ||
        !canDecide ||
        (form == null && clear != isSelected)) {
      return;
    }
    ExportResult? exported;
    await _write(
      (epoch) async {
        final result = await read(
          SelectCandidate(
            before.slot.id,
            SelectCandidateInput(
              expectedSlotRevision: form?.slotRevision ?? before.slot.revision,
              nextCandidateId: clear ? null : row.candidate.id,
              expectedCandidateRevision: clear
                  ? null
                  : (form?.candidateRevision ?? row.candidate.revision),
              rationale: _reason(form?.reason),
            ),
          ),
        );
        if (!media._live(epoch)) return;
        final slot = result.selection.slot;
        selection = result.selection;
        if (!clear) exported = result.export;
        if (form != null) _drafts.remove(row.candidate.id);
        _undo = clear
            ? null
            : (slot.id, slot.revision, before.slot.selectedCandidateId);
        notice = clear
            ? 'Cleared selection for ${slot.name}.'
            : 'Selected ${row.name} for ${slot.name}.';
      },
      form: form,
      exportSlot: before.slot.id,
      retryOnConflict: (state: null, clear: clear, reason: null),
    );
    if (exported?.status == ExportAttemptStatus.blockedModified &&
        placed?.candidate.id == row.candidate.id &&
        selection?.slot.id == before.slot.id) {
      media.exports.offerPrompt(before.slot.id, exported!);
      media._signal();
    }
  }

  Future<void> undo() async {
    if (!canUndo || _undo == null) return;
    final (id, revision, previousId) = _undo!;
    _undo = null;
    await _write(
      (epoch) async {
        final previous = previousId == null
            ? null
            : (await media.request(ReadCandidate(previousId))).candidate;
        if (!media._live(epoch)) return;
        final result = await read(
          SelectCandidate(
            id,
            SelectCandidateInput(
              expectedSlotRevision: revision,
              nextCandidateId: previous?.id,
              expectedCandidateRevision: previous?.revision,
            ),
          ),
        );
        if (!media._live(epoch)) return;
        selection = result.selection;
        notice = 'Undid selection for ${result.selection.slot.name}.';
      },
      undo: true,
      exportSlot: id,
    );
  }

  Future<void> _write(
    Future<void> Function(int) action, {
    ReviewDraft? form,
    bool undo = false,
    DecisionRetry? retryOnConflict,
    String? exportSlot,
  }) {
    final work = _apply(
      action,
      form: form,
      undo: undo,
      retryOnConflict: retryOnConflict,
      exportSlot: exportSlot,
    );
    pending = work;
    return work.whenComplete(() {
      if (identical(pending, work)) pending = null;
    });
  }

  Future<void> _apply(
    Future<void> Function(int) action, {
    ReviewDraft? form,
    bool undo = false,
    DecisionRetry? retryOnConflict,
    String? exportSlot,
  }) async {
    final epoch = media._epoch;
    final id = placed?.candidate.id;
    if (form != null && id != null) _drafts[id] = form;
    writing = true;
    failure = null;
    retry = null;
    notice = null;
    form?.failure = null;
    media._signal();
    final finishExport = exportSlot == null
        ? null
        : media.exports.begin(exportSlot);
    void failed(DecisionFailure problem) {
      if (form != null) {
        form.failure = problem;
      } else if (media._live(epoch) && (undo || placed?.candidate.id == id)) {
        failure = problem;
        if (problem.current != null) retry = retryOnConflict;
      }
    }

    try {
      await action(epoch);
    } on AssetWeaveError catch (error) {
      final conflict = error.code == AssetWeaveErrorCode.conflict;
      final current = !undo && conflict ? error.current : null;
      failed(
        DecisionFailure(
          undo && error.code == AssetWeaveErrorCode.conflict
              ? 'Undo did not change the selection. The slot or its previous candidate changed.'
              : error.message,
          current: current,
          latest: current == null ? null : await _conflictProvenance(current),
        ),
      );
    } on CoreBusy {
      failed(const DecisionFailure('The library is busy; nothing was saved.'));
    } on CoreHostLost {
      failed(
        const DecisionFailure(
          'The save outcome is unknown. Reopen the library and check the latest decision.',
        ),
      );
    } finally {
      try {
        if (media._live(epoch)) {
          await media._captures.refresh();
          await media.refresh();
          if (media._live(epoch)) {
            writing = false;
            media._signal();
          }
        }
      } finally {
        finishExport?.call();
      }
    }
  }

  void dismiss() {
    notice = null;
    failure = null;
    retry = null;
    _undo = null;
    media._signal();
  }

  void _atLibrary(String? path) {
    if (path == null || path == _libraryPath) return;
    _libraryPath = path;
    _drafts.clear();
    stage._reset();
  }

  void _reset() {
    candidateHistory?.close();
    selectionHistory?.close();
    candidateHistory = null;
    selectionHistory = null;
    _candidateScope = _selectionScope = null;
    _fadeDecisions?.call();
    _announceDecisions?.call();
    _fadeDecisions = _announceDecisions = null;
    decisionTints.clear();
    candidateTints.clear();
    _arrived.clear();
    announcement = null;
    selection = null;
    notice = null;
    failure = null;
    retry = null;
    writing = false;
    _undo = null;
  }

  static String? _reason(String? reason) =>
      reason == null || reason.trim().isEmpty ? null : reason;
}
