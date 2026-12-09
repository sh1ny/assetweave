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
  const DecisionFailure(this.message, {this.current});
  final String message;
  final Map<String, Object?>? current;
}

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
  SlotDecisionState? selection;
  String? notice;
  DecisionFailure? failure;
  bool writing = false;
  Future<void>? pending;
  (String, int, String?)? _undo;

  Future<T> read<T>(DecisionCommand<T> command) =>
      media.catalog.withHost((host) => host.decision(command));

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

  bool get canDecide => placed != null && selection != null && !writing;
  bool get canUndo => _undo != null && !writing;
  bool get isSelected =>
      selection?.slot.selectedCandidateId != null &&
      selection?.slot.selectedCandidateId == placed?.candidate.id;

  String get selectionLabel {
    final result = selection;
    if (result == null) return 'Loading selection…';
    final id = result.slot.selectedCandidateId;
    if (id == null) return 'No selection';
    if (id == placed?.candidate.id) return '${placed!.name} (this one)';
    for (final row in media.items) {
      if (row.candidate.id == id) return row.name;
    }
    final summary =
        media._captures.assetOverview?.slots[result.slot.id]?.selected;
    return summary?.candidateId == id ? summary!.name : 'Selected candidate';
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
      form.candidateRevision = row.candidate.revision;
      form.slotRevision = slot.revision;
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
  }) async {
    final id = observed.candidate.id;
    if (!canDecide ||
        placed?.candidate.id != id ||
        selection?.slot.id != slot.id) {
      return;
    }
    await _write((epoch) async {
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
            rationale: _reason(rejection?.reason ?? form?.reason),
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
    }, form: form);
  }

  Future<void> selectCurrent({ReviewDraft? form, bool clear = false}) async {
    final row = placed;
    final before = selection;
    if (row == null || before == null || !canDecide || clear != isSelected) {
      return;
    }
    await _write((epoch) async {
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
      if (form != null) _drafts.remove(row.candidate.id);
      _undo = clear
          ? null
          : (slot.id, slot.revision, before.slot.selectedCandidateId);
      notice = clear
          ? 'Cleared selection for ${slot.name}.'
          : 'Selected ${row.name} for ${slot.name}.';
    }, form: form);
  }

  Future<void> undo() async {
    if (!canUndo || _undo == null) return;
    final (id, revision, previousId) = _undo!;
    _undo = null;
    await _write((epoch) async {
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
    }, undo: true);
  }

  Future<void> _write(
    Future<void> Function(int) action, {
    ReviewDraft? form,
    bool undo = false,
  }) {
    final work = _apply(action, form: form, undo: undo);
    pending = work;
    return work.whenComplete(() {
      if (identical(pending, work)) pending = null;
    });
  }

  Future<void> _apply(
    Future<void> Function(int) action, {
    ReviewDraft? form,
    bool undo = false,
  }) async {
    final epoch = media._epoch;
    final id = placed?.candidate.id;
    if (form != null && id != null) _drafts[id] = form;
    writing = true;
    failure = null;
    notice = null;
    form?.failure = null;
    media._signal();
    void failed(DecisionFailure problem) {
      if (form != null) {
        form.failure = problem;
      } else if (media._live(epoch)) {
        failure = problem;
      }
    }

    try {
      await action(epoch);
    } on AssetWeaveError catch (error) {
      failed(
        DecisionFailure(
          undo && error.code == AssetWeaveErrorCode.conflict
              ? 'Undo did not change the selection. The slot or its previous candidate changed.'
              : error.message,
          current: undo ? null : error.current,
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
      if (media._live(epoch)) {
        await media._captures.refresh();
        await media.refresh();
        if (media._live(epoch)) {
          writing = false;
          media._signal();
        }
      }
    }
  }

  void dismiss() {
    notice = null;
    failure = null;
    _undo = null;
    media._signal();
  }

  void _atLibrary(String? path) {
    if (path == null || path == _libraryPath) return;
    _libraryPath = path;
    _drafts.clear();
  }

  void _reset() {
    selection = null;
    notice = null;
    failure = null;
    writing = false;
    _undo = null;
  }

  static String? _reason(String? reason) =>
      reason == null || reason.trim().isEmpty ? null : reason;
}
