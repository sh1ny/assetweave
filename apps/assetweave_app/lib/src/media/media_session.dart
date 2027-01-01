import 'dart:async';
import 'dart:convert';
import 'dart:ui' show Offset;

import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter/foundation.dart';

import '../capture_workbench.dart';
import '../catalog_session.dart';
import '../core_host.dart';
import '../decision_commands.dart';
import '../export_workbench.dart';
import '../preferences.dart';
import 'decision_timeline.dart';
import 'media_commands.dart';
import 'model_picture.dart';
import 'media_save.dart';
import 'media_stage.dart' show reviewLabel;

part 'compare_session.dart';
part 'game_size_session.dart';
part 'review_session.dart';
part 'stage_session.dart';

enum MediaScope { candidate, artwork }

enum MediaInspectorTab { facts, placement, decisions }

final class MediaNavigation {
  const MediaNavigation({
    this.projectId,
    this.assetId,
    this.slotId,
    this.artworkId,
    this.candidateId,
    this.scope,
    this.inspector = MediaInspectorTab.facts,
  });

  factory MediaNavigation.fromJson(Map<String, Object?> data) {
    String? id(String field) => switch (data[field]) {
      final String id when isProjectId(id) => id,
      _ => null,
    };
    final project = id('projectId');
    final asset = project == null ? null : id('assetId');
    final slot = asset == null ? null : id('slotId');
    final artwork = asset == null ? null : id('artworkId');
    final candidate = slot == null || artwork == null
        ? null
        : id('candidateId');
    final scope = switch (data['scope']) {
      'candidate' when candidate != null => MediaScope.candidate,
      'artwork' when artwork != null => MediaScope.artwork,
      _ => null,
    };
    final placement =
        candidate != null &&
        scope != MediaScope.artwork &&
        data['inspector'] == 'placement';
    final decisions =
        candidate != null &&
        scope == MediaScope.candidate &&
        data['inspector'] == 'decisions';
    return MediaNavigation(
      projectId: project,
      assetId: asset,
      slotId: scope == MediaScope.artwork ? null : slot,
      artworkId: artwork,
      candidateId: scope == MediaScope.artwork ? null : candidate,
      scope: scope,
      inspector: placement
          ? MediaInspectorTab.placement
          : decisions
          ? MediaInspectorTab.decisions
          : MediaInspectorTab.facts,
    );
  }

  final String? projectId;
  final String? assetId;
  final String? slotId;
  final String? artworkId;
  final String? candidateId;
  final MediaScope? scope;
  final MediaInspectorTab inspector;

  Map<String, Object?> toJson() => {
    'projectId': ?projectId,
    'assetId': ?assetId,
    'slotId': ?slotId,
    'artworkId': ?artworkId,
    'candidateId': ?candidateId,
    'scope': ?scope?.name,
    'inspector': inspector.name,
  };
}

final class ViewerPosition {
  ViewerPosition(this.artworkId, {this.candidateId, this.zoom});
  final entered = Stopwatch()..start();
  final String artworkId;
  final String? candidateId;
  int file = 0;
  int? zoom;
  Offset pan = Offset.zero;
}

String claimLabel(String field) => switch (field) {
  'productionTime' => 'Made at',
  'prompt' => 'Prompt',
  'model' => 'Model',
  _ => 'Producer',
};

final class CorrectionDraft {
  CorrectionDraft(ProvenanceRecord record)
    : id = record.id,
      artworkId = record.artifactId,
      field = record.field,
      revision = record.revision,
      state = record.state,
      text = record.value?.toString() ?? '';
  final String id;
  final String artworkId;
  final String field;
  int revision;
  ClaimState state;
  String text;
  String? error;
  ProvenanceRecord? conflict;
  bool saving = false;
}

final class MediaSession extends ChangeNotifier {
  MediaSession(this.catalog) : _captures = catalog.captureWorkbench {
    catalog.addListener(_sync);
    _captures.addListener(_sync);
    _sync();
  }

  final CatalogSession catalog;
  late final review = ReviewSession._(this);
  late final compare = CompareSession._(this);
  late final gameSize = GameSizeSession._(this);
  final CaptureWorkbench _captures;
  ExportWorkbench get exports => _captures.exports;
  bool _disposed = false;
  String? _library;
  int _epoch = 0;
  int _catalogVersion = -1;
  int _factsRequest = 0;
  int _frameRequest = 0;
  Future<ArtworkFrame?>? _decodingStage;
  String? _cursor;
  int? _watermark;
  String? _active;
  Future<void>? _refreshing;
  bool _moreRefresh = false;
  bool _paging = false;
  VoidCallback? _loadingDelay;
  VoidCallback? _fade;
  VoidCallback? _announce;
  final _newNames = <String>[];
  final _back =
      <(ViewerPosition, CandidateArtwork?, MediaInspectorTab, String?)>[];
  String? _gridInputOrigin;
  String? restoredInput;
  final _drafts = <String, CorrectionDraft>{};
  final _corrected = <String, VoidCallback>{};
  final _damagedArtwork = <String>{};
  String? _editing;
  Future<void>? _saving;
  String? saveNotice;
  bool saveWarning = false;
  CandidateArtwork? _viewerPlacement;
  MediaDescription? description;
  ArtworkFrame? frame;
  ArtworkFacts? facts;
  int? _openRevision;
  (String, int, bool)? _undo;

  SlotRecord? slot;
  AssetRecord? asset;
  List<CandidateArtwork> items = const [];
  SlotCandidateCounts counts = (shown: 0, hidden: 0);
  final arrivals = <String>{};
  final tinted = <String>{};
  String? announcement;
  String? visibilityNotice;
  bool visibilityConflict = false;
  bool _writingVisibility = false;
  bool includeHidden = false;
  bool loading = false;
  bool gridError = false;
  bool frameError = false;
  bool showLoadingFrame = false;
  ViewerPosition? viewer;
  MediaInspectorTab inspector = MediaInspectorTab.facts;

  final _visibleModels = <String, MemberMedia>{};
  void tileSummary(String id, MemberMedia? member) {
    if (member == null) {
      _visibleModels.remove(id);
      return;
    }
    if (member.model == null &&
        member.format == null &&
        member.reason != MediaReason.missingOrCorrupt) {
      return;
    }
    _visibleModels[id] = member;
    if (inspectedId == id && viewer == null) _signal();
  }

  ModelView? get modelView {
    final row = current;
    final member = viewer == null ? _visibleModels[inspectedId] : displayMember;
    final content = facts?.artwork.members;
    final hint =
        row?.modelFormat ??
        (content?.length == 1 ? modelFormat(content!.single.sourceName) : null);
    return ModelView.of(
      member,
      hint,
      godot: facts == null
          ? row?.godot ?? true
          : facts!.engine == GameEngine.godot,
    );
  }

  bool get canLoadMore => _cursor != null && !_paging && _refreshing == null;
  bool get canUndo => _undo != null && !_writingVisibility;
  MemberMedia? get displayMember =>
      frame?.member ??
      (description == null || viewer == null
          ? null
          : description!.members[viewer!.file]);
  bool get damaged =>
      _damagedArtwork.contains(inspectedId) ||
      description?.integrity == MediaIntegrity.unavailable ||
      frame?.member?.reason == MediaReason.missingOrCorrupt;
  bool get canSave => inspectedId != null && !damaged && _saving == null;
  Future<void>? get saving => _saving;
  CandidateArtwork? get current {
    final view = viewer;
    if (view != null) return _viewerPlacement;
    for (final item in items) {
      if (item.candidate.id == _active) return item;
    }
    return null;
  }

  String? get inspectedId => viewer?.artworkId ?? current?.candidate.artifactId;
  String? get artworkName => facts?.artwork.name ?? current?.name;
  MediaNavigation get navigation => MediaNavigation(
    projectId: facts?.artwork.projectId ?? catalog.selected?.id,
    assetId: facts?.artwork.assetId ?? asset?.id,
    slotId: viewer != null && viewer!.candidateId == null ? null : slot?.id,
    artworkId: inspectedId,
    candidateId: current?.candidate.id,
    scope: viewer == null
        ? null
        : viewer!.candidateId == null
        ? MediaScope.artwork
        : MediaScope.candidate,
    inspector: inspector,
  );

  Future<T> request<T>(MediaCommand<T> command) =>
      catalog.withHost((host) => host.media(command));

  /// Follows the destination that the catalog shows.
  ///
  /// The viewer can be open without a slot, on artwork opened from an asset
  /// page. It then belongs to the asset, so a new asset closes it as a new
  /// slot does.
  void _sync() {
    if (_disposed) return;
    final library = catalog.available ? catalog.libraryPath : null;
    final target =
        library == null ||
            _captures.destination?.asset.projectId != catalog.selected?.id
        ? null
        : _captures.destination;
    final libraryChanged = _library != library;
    final changed =
        libraryChanged ||
        asset?.id != target?.asset.id ||
        slot?.id != target?.slot?.id;
    final versionChanged = catalog.contentVersion != _catalogVersion;
    _catalogVersion = catalog.contentVersion;
    _library = library;
    asset = target?.asset;
    review._atLibrary(catalog.libraryPath);
    slot = target?.slot;
    if (libraryChanged) {
      _drafts.clear();
      _damagedArtwork.clear();
      for (final cancel in _corrected.values) {
        cancel();
      }
      _corrected.clear();
    }
    if (changed) {
      includeHidden = false;
      _reset();
      _signal();
    }
    review.stage._sync(slot == null ? asset : null);
    if (changed || versionChanged) unawaited(refresh());
  }

  void _reset({bool keepCurrent = false}) {
    _epoch++;
    review._reset();
    compare._reset(keepMarks: keepCurrent);
    gameSize._reset();
    catalog.modelStage.leave();
    _frameRequest++;
    _factsRequest++;
    _loadingDelay?.call();
    _fade?.call();
    _announce?.call();
    _back.clear();
    _newNames.clear();
    arrivals.clear();
    tinted.clear();
    announcement = null;
    viewer = null;
    _gridInputOrigin = restoredInput = null;
    frame = null;
    description = null;
    facts = null;
    _viewerPlacement = null;
    _openRevision = null;
    if (!keepCurrent) _active = null;
    items = const [];
    counts = (shown: 0, hidden: 0);
    _cursor = null;
    _watermark = null;
    _undo = null;
    visibilityNotice = null;
    visibilityConflict = false;
    _refreshing = null;
    _moreRefresh = false;
    _paging = false;
    loading = false;
    gridError = false;
    frameError = showLoadingFrame = false;
    saveNotice = null;
    _editing = null;
    inspector = MediaInspectorTab.facts;
  }

  Future<void> setIncludeHidden(bool value) {
    if (includeHidden == value) return Future.value();
    includeHidden = value;
    _reset(keepCurrent: true);
    return refresh();
  }

  Future<void> refresh() {
    if (_disposed) return Future.value();
    if (slot == null) return viewer == null ? Future.value() : readFacts();
    if (_refreshing case final current?) {
      _moreRefresh = true;
      return current;
    }
    if (_paging) {
      _moreRefresh = true;
      return Future.value();
    }
    final epoch = _epoch;
    final ready = _refresh(epoch);
    _refreshing = ready;
    return ready;
  }

  Future<void> _refresh(int epoch) async {
    loading = true;
    _signal();
    do {
      _moreRefresh = false;
      final tail = items.isEmpty ? null : items.last.candidate;
      final slotId = slot!.id;
      try {
        final result = await request(
          ReadGrid(slotId, includeHidden, through: tail),
        );
        final selection = await review.read(ReadSlotDecision(slotId));
        if (!_live(epoch)) return;
        final oldIndex = items.indexWhere(
          (item) => item.candidate.id == _active,
        );
        final prior = _watermark;
        if (prior != null) {
          final unseen = result.items.where(
            (row) =>
                row.recordedBy == Channel.agent &&
                (row.captureWatermark ?? 0) > prior,
          );
          _arrive(unseen);
        }
        items = result.items;
        counts = result.counts;
        _watermark = result.watermark;
        review.selection = selection;
        _cursor = result.cursor;
        gridError = false;
        if (!items.any((row) => row.candidate.id == _active)) {
          _active = items.isEmpty
              ? null
              : items[oldIndex.clamp(0, items.length - 1)].candidate.id;
        }
        if (viewer?.candidateId case final id? when !compare.active) {
          CandidateArtwork? placement;
          try {
            placement = await request(ReadCandidate(id));
          } on AssetWeaveError catch (error) {
            if (error.code != AssetWeaveErrorCode.notFound) rethrow;
          }
          if (_live(epoch) && viewer?.candidateId == id) {
            _viewerPlacement = placement;
          }
        }
        if (!_live(epoch)) return;
        await compare._refresh(epoch);
        if (!_live(epoch)) return;
        await readFacts();
        await review._syncHistory();
        await gameSize.refresh();
      } on Exception {
        if (!_live(epoch)) return;
        gridError = true;
      }
      if (!_live(epoch)) return;
      _signal();
    } while (_moreRefresh);
    _refreshing = null;
    loading = false;
    _signal();
  }

  Future<void> loadMore() async {
    if (!canLoadMore || slot == null) return;
    _paging = true;
    final epoch = _epoch;
    _signal();
    try {
      final page = await request(
        ReadGrid(slot!.id, includeHidden, cursor: _cursor),
      );
      if (!_live(epoch)) return;
      final seen = items.map((item) => item.candidate.id).toSet();
      items = [
        ...items,
        for (final row in page.items)
          if (seen.add(row.candidate.id)) row,
      ];
      _cursor = page.cursor;
      counts = page.counts;
      gridError = false;
    } on Exception {
      if (_live(epoch)) gridError = true;
    } finally {
      if (_live(epoch)) {
        _paging = false;
        _signal();
        if (_moreRefresh) await refresh();
      }
    }
  }

  void selectCandidate(String id) {
    if (_active == id || !items.any((row) => row.candidate.id == id)) return;
    _active = id;
    facts = null;
    restoredInput = null;
    _editing = null;
    _signal();
    unawaited(readFacts());
  }

  void _arrive(Iterable<CandidateArtwork> rows) {
    var any = false;
    for (final row in rows) {
      if (arrivals.add(row.candidate.id)) {
        tinted.add(row.candidate.id);
        _newNames.add(row.name);
        any = true;
      }
    }
    if (!any) return;
    _fade?.call();
    _fade = catalog.schedule(CatalogSession.arrivalDuration, () async {
      tinted.clear();
      _signal();
    });
    _announce ??= catalog.schedule(const Duration(seconds: 2), () async {
      _announce = null;
      final destination = '${asset?.name} › ${slot?.name}';
      announcement = _newNames.length == 1
          ? 'An agent captured ${_newNames.single} to $destination.'
          : 'An agent captured ${_newNames.length} artworks to $destination.';
      _newNames.clear();
      _signal();
    });
  }

  Future<void> readFacts({bool checkRevision = true}) async {
    final id = inspectedId;
    final token = ++_factsRequest;
    if (id == null) {
      facts = null;
      return;
    }
    final epoch = _epoch;
    try {
      final result = await request(ReadArtworkFacts(id));
      if (!_live(epoch) || token != _factsRequest || inspectedId != id) return;
      facts = result;
      final revision = result.artwork.revision;
      final recheck =
          checkRevision &&
          viewer?.artworkId == id &&
          _openRevision != null &&
          _openRevision != revision;
      if (viewer?.artworkId == id) _openRevision = revision;
      _signal();
      if (recheck) await tryAgain();
    } on Exception {
      if (_live(epoch) && token == _factsRequest) _signal();
    }
  }

  Future<void> openCandidate() async {
    final item = current;
    if (item == null) return;
    arrivals.remove(item.candidate.id);
    inspector = MediaInspectorTab.decisions;
    await _open(
      ViewerPosition(item.candidate.artifactId, candidateId: item.candidate.id),
      item,
    );
  }

  Future<void> openArtwork(String id, {String? fromInput}) async {
    if (viewer case final old?) {
      _back.add((old, _viewerPlacement, inspector, fromInput));
    } else {
      _gridInputOrigin = fromInput;
    }
    await _open(ViewerPosition(id), null);
  }

  Future<void> _open(
    ViewerPosition position,
    CandidateArtwork? placement, {
    String? focusInput,
  }) async {
    catalog.modelStage.leave();
    position.entered.reset();
    viewer = position;
    restoredInput = focusInput;
    _frameRequest++;
    _loadingDelay?.call();
    showLoadingFrame = false;
    _editing = null;
    saveNotice = null;
    _viewerPlacement = placement;
    description = null;
    frame = null;
    facts = null;
    _openRevision = null;
    if (placement == null) inspector = MediaInspectorTab.facts;
    if (compare.active) compare._useActiveStill();
    _signal();
    await Future.wait([
      readFacts(checkRevision: false),
      compare.active ? compare._load() : tryAgain(),
      review._syncHistory(),
      if (position.candidateId != null) gameSize._ensure(),
    ]);
  }

  bool back() {
    final view = viewer;
    if (view == null) return false;
    catalog.modelStage.leave();
    _frameRequest++;
    _loadingDelay?.call();
    frame = null;
    description = null;
    facts = null;
    if (_back.isNotEmpty) {
      final (earlier, placement, tab, input) = _back.removeLast();
      inspector = tab;
      unawaited(_open(earlier, placement, focusInput: input));
    } else {
      if (compare.active) compare._leave();
      viewer = null;
      gameSize._reset();
      restoredInput = _gridInputOrigin;
      _gridInputOrigin = null;
      _viewerPlacement = null;
      unawaited(review._syncHistory());
      if (inspector == MediaInspectorTab.decisions) {
        inspector = MediaInspectorTab.facts;
      }
      _editing = null;
      saveNotice = null;
      _openRevision = null;
      if (view.candidateId case final id?
          when items.any((row) => row.candidate.id == id)) {
        _active = id;
      }
      _signal();
      unawaited(readFacts());
    }
    return true;
  }

  int get viewerIndex =>
      items.indexWhere((row) => row.candidate.id == viewer?.candidateId);
  bool get hasMoreCandidates => _cursor != null;

  Future<void> viewAlternative(CandidateArtwork next) async {
    if (compare.active) return compare.activate(next.candidate.id);
    final old = viewer;
    if (old?.candidateId == null ||
        old?.candidateId == next.candidate.id ||
        !items.any((row) => row.candidate.id == next.candidate.id)) {
      return;
    }
    _active = next.candidate.id;
    arrivals.remove(_active);
    await _open(
      ViewerPosition(
        next.candidate.artifactId,
        candidateId: _active,
        zoom: old?.zoom,
      ),
      next,
    );
  }

  bool canStepCandidate(int delta) {
    if (_viewerPlacement == null) return false;
    final index = _stepIndex(delta);
    return index >= 0 &&
        (index < items.length || (delta > 0 && _cursor != null));
  }

  int _stepIndex(int step) {
    final index = viewerIndex;
    if (index >= 0) return index + step;
    final candidate = _viewerPlacement!.candidate;
    final below = items.indexWhere(
      (row) => comparePlacement(row.candidate, candidate) > 0,
    );
    final insertion = below < 0 ? items.length : below;
    return step < 0 ? insertion - 1 : insertion;
  }

  Future<void> stepCandidate(int delta) async {
    if (!canStepCandidate(delta)) return;
    final old = viewer!;
    var index = _stepIndex(delta);
    if (index >= items.length) {
      await loadMore();
      if (!identical(old, viewer)) return;
      index = _stepIndex(delta);
    }
    if (index < 0 || index >= items.length) return;
    await viewAlternative(items[index]);
  }

  Future<ModelDisplay> readModel(ViewerPosition position) async {
    final result = await request(ReadModel(position.artworkId));
    if (identical(viewer, position) && result.reason == ModelRefusal.damaged) {
      _damagedArtwork.add(position.artworkId);
      _signal();
    }
    return result;
  }

  Future<void> tryAgain() async {
    if (compare.active) {
      if (compare._marks[viewer!.candidateId] case final column?) {
        await compare.retry(column);
      }
      return;
    }
    final position = viewer;
    if (position == null) return;
    final token = _startFrame();
    try {
      final info = await request(DescribeArtwork(position.artworkId));
      if (!_liveFrame(position, token)) return;
      description = info;
      if (info.integrity == MediaIntegrity.unavailable) {
        _damagedArtwork.add(position.artworkId);
      } else if (info.integrity == MediaIntegrity.verified) {
        _damagedArtwork.remove(position.artworkId);
      }
      _openRevision = info.artwork.revision;
      _signal();
      await _render(position, token);
    } on Exception {
      if (_liveFrame(position, token)) frameError = true;
    } finally {
      if (_liveFrame(position, token)) _finishFrame();
    }
  }

  Future<void> stepFile(int delta) async {
    final position = viewer;
    final info = description;
    if (position == null || info == null) return;
    final next = position.file + delta;
    if (next < 0 || next >= info.members.length) return;
    position.file = next;
    position.pan = Offset.zero;
    final token = _startFrame();
    try {
      await _render(position, token);
    } on Exception {
      if (_liveFrame(position, token)) frameError = true;
    } finally {
      if (_liveFrame(position, token)) _finishFrame();
    }
  }

  Future<void> _render(ViewerPosition position, int token) async {
    final member = description!.members[position.file];
    final result = await _decodeStage(
      position.artworkId,
      member,
      () => _liveFrame(position, token),
    );
    if (result != null && _liveFrame(position, token)) {
      frame = result;
      if (result.member?.reason == MediaReason.missingOrCorrupt) {
        _damagedArtwork.add(position.artworkId);
      }
    }
  }

  /// Metadata can be read independently. The stages share one in-flight
  /// decode and skip queued work as soon as its view is obsolete.
  Future<ArtworkFrame?> _decodeStage(
    String id,
    MemberMedia member,
    bool Function() current,
  ) async {
    if (member.reason != null) return ArtworkFrame(member);
    final previous = _decodingStage;
    final ready = () async {
      if (previous != null) {
        try {
          await previous;
        } on Exception {
          // The caller of that decode reports its failure.
        }
      }
      return current() ? request(ReadArtworkFrame(id, member)) : null;
    }();
    _decodingStage = ready;
    try {
      return await ready;
    } finally {
      if (identical(_decodingStage, ready)) _decodingStage = null;
    }
  }

  int _startFrame() {
    catalog.modelStage.leave();
    final token = ++_frameRequest;
    frame = null;
    frameError = false;
    showLoadingFrame = false;
    _loadingDelay?.call();
    _loadingDelay = catalog.schedule(const Duration(seconds: 1), () async {
      if (_disposed || token != _frameRequest) return;
      showLoadingFrame = true;
      _signal();
    });
    _signal();
    return token;
  }

  void _finishFrame() {
    _loadingDelay?.call();
    showLoadingFrame = false;
    _signal();
  }

  void noteDamagedThumbnail(String id) {
    if (_damagedArtwork.add(id) && inspectedId == id) _signal();
  }

  void setZoom(int? zoom) {
    final position = viewer;
    if (position == null || position.zoom == zoom) return;
    position.zoom = zoom;
    position.pan = Offset.zero;
    _signal();
  }

  void pan(Offset value) {
    final position = viewer;
    if (position == null || position.pan == value) return;
    position.pan = value;
    _signal();
  }

  void chooseInspector(MediaInspectorTab tab) {
    if (inspector == tab ||
        (tab == MediaInspectorTab.placement && current == null) ||
        (tab == MediaInspectorTab.decisions && viewer?.candidateId == null)) {
      return;
    }
    inspector = tab;
    _editing = null;
    _signal();
  }

  CorrectionDraft? correctionDraft(String id) => _drafts[id];
  bool editingCorrection(String id) => _editing == id;
  bool recentlyCorrected(String id) => _corrected.containsKey(id);

  CorrectionDraft beginCorrection(ProvenanceRecord record) {
    final draft = _drafts.putIfAbsent(record.id, () => CorrectionDraft(record));
    _editing = record.id;
    _signal();
    return draft;
  }

  bool cancelCorrection() {
    final id = _editing;
    if (id == null) return false;
    if (_drafts[id]?.saving == true) return true;
    _drafts.remove(id);
    _editing = null;
    _signal();
    return true;
  }

  void resolveCorrection(CorrectionDraft draft, {required bool adopt}) {
    final latest = draft.conflict;
    if (latest == null) return;
    if (adopt) {
      draft.revision = latest.revision;
      draft.conflict = null;
    } else {
      _drafts.remove(draft.id);
      if (_editing == draft.id) _editing = null;
    }
    _signal();
    unawaited(readFacts());
  }

  Future<void> saveCorrection(CorrectionDraft draft) async {
    if (draft.saving ||
        draft.conflict != null ||
        _drafts[draft.id] != draft ||
        inspectedId != draft.artworkId ||
        draft.field == 'productionTime') {
      return;
    }
    final value = draft.text.trim();
    final label = claimLabel(draft.field).toLowerCase();
    draft.error = null;
    if (draft.state == ClaimState.known) {
      final count = value.runes.length;
      if (count == 0) {
        draft.error = 'Enter the $label, or choose Unknown or None.';
      } else if (draft.field != 'prompt' && count > 200) {
        draft.error = 'Use 200 characters or fewer. This has $count.';
      }
    }
    if (draft.error != null) {
      _signal();
      return;
    }
    const source = ClaimSource('app');
    final change = switch (draft.state) {
      ClaimState.known => ProvenanceClaim.known(draft.field, source, value),
      ClaimState.unknown => ProvenanceClaim.unknown(draft.field, source),
      ClaimState.absent => ProvenanceClaim.absent(draft.field, source),
    };
    draft.saving = true;
    _signal();
    try {
      final updated = await request(
        CorrectArtworkFact(draft.id, draft.revision, change),
      );
      if (_disposed || _drafts[draft.id] != draft) return;
      _drafts.remove(draft.id);
      if (_editing == draft.id) _editing = null;
      _corrected.remove(draft.id)?.call();
      _corrected[draft.id] = catalog.schedule(
        CatalogSession.arrivalDuration,
        () async {
          _corrected.remove(draft.id);
          _signal();
        },
      );
      announcement =
          'Saved the $label correction as revision ${updated.revision}.';
      if (inspectedId == draft.artworkId) await readFacts();
    } on AssetWeaveError catch (error) {
      if (_drafts[draft.id] != draft) return;
      if (error.code == AssetWeaveErrorCode.conflict) {
        try {
          final latest = await request(ReadAssertion(draft.id));
          if (_drafts[draft.id] == draft) draft.conflict = latest;
        } on Exception {
          draft.error =
              'Couldn’t load the latest revision. Your draft is still here.';
        }
      } else if (error.code == AssetWeaveErrorCode.invalidRequest &&
          draft.field == 'prompt' &&
          utf8.encode(value).length >= 256 * 1024) {
        draft.error =
            'This prompt is ${(utf8.encode(value).length / 1024).ceil()} KiB. Shorten it to 256 KiB or less.';
      } else {
        draft.error = error.message;
      }
    } on Exception {
      draft.error = 'Couldn’t save the correction. Your draft is still here.';
    } finally {
      draft.saving = false;
      _signal();
    }
  }

  void saveOriginal(
    String id, {
    ChooseOriginal choose = pickOriginalDestination,
  }) {
    final library = _library;
    if (library == null || _saving != null || _damagedArtwork.contains(id)) {
      return;
    }
    saveNotice = null;
    saveWarning = false;
    _saving = _saveOriginal(library, id, choose);
    _signal();
  }

  Future<void> _saveOriginal(
    String library,
    String id,
    ChooseOriginal choose,
  ) async {
    final page = slot == null ? asset?.id : null;
    // The asset page also reports a save that its closed viewer started.
    bool shown() =>
        _library == library &&
        (inspectedId == id ||
            (page != null &&
                viewer == null &&
                slot == null &&
                asset?.id == page));
    try {
      final count = await catalog.withHost((host) async {
        final art = await host.media(ReadArtwork(id));
        return saveOriginalFiles(
          libraryPath: library,
          artwork: art,
          choose: choose,
          verify: () => host.media(VerifyOriginals(id)),
          stage: (member, directory) =>
              host.media(StageOriginal(id, member, directory)),
        );
      });
      if (shown() && count != null) {
        saveNotice = count == 1
            ? 'Saved the original.'
            : 'Saved $count original files.';
      }
    } on OriginalSaveError catch (error) {
      if (_library != library || _disposed) return;
      if (error.damaged) _damagedArtwork.add(id);
      if (shown()) {
        saveWarning = true;
        saveNotice = error.completed == 0
            ? error.message
            : '${error.message} ${error.completed == 1 ? 'One file was' : '${error.completed} files were'} saved.';
        if (error.damaged && viewer?.artworkId == id) await tryAgain();
      }
    } on Exception {
      if (shown()) {
        saveWarning = true;
        saveNotice = 'Couldn’t read this artwork. No files were saved.';
      }
    } finally {
      _saving = null;
      _signal();
    }
  }

  void clearSaveNotice() {
    saveNotice = null;
    _signal();
  }

  Future<void> toggleHidden() async {
    final row = current;
    if (row == null) return;
    final candidate = row.candidate;
    await _visibility(
      candidate.id,
      candidate.revision,
      !candidate.hidden,
      row.name,
      recordUndo: !candidate.hidden,
    );
  }

  Future<void> undoVisibility() async {
    if (_undo case (final id, final revision, final hidden)) {
      _undo = null;
      await _visibility(id, revision, hidden, null, recordUndo: false);
    }
  }

  Future<void> _visibility(
    String id,
    int revision,
    bool hidden,
    String? name, {
    required bool recordUndo,
  }) async {
    if (_writingVisibility) return;
    _writingVisibility = true;
    visibilityConflict = false;
    visibilityNotice = null;
    final epoch = _epoch;
    try {
      final saved = await request(ChangeVisibility(id, revision, hidden));
      if (!_live(epoch)) return;
      _undo = recordUndo ? (id, saved.revision, false) : null;
      visibilityNotice = hidden
          ? 'Hid $name. It stays in the record; turn on Show hidden to see it.'
          : (name == null ? 'Restored candidate visibility.' : 'Unhid $name.');
      await refresh();
      await _captures.refresh();
    } on AssetWeaveError catch (error) {
      if (_live(epoch)) {
        visibilityConflict = error.code == AssetWeaveErrorCode.conflict;
        visibilityNotice = visibilityConflict
            ? 'This candidate changed while you were looking at it. Nothing was changed.'
            : error.message;
      }
    } on Exception {
      if (_live(epoch)) {
        visibilityNotice = 'Could not change candidate visibility.';
      }
    } finally {
      _writingVisibility = false;
      _signal();
    }
  }

  void clearVisibilityNotice() {
    visibilityNotice = null;
    visibilityConflict = false;
    _undo = null;
    _signal();
  }

  bool _live(int epoch) => !_disposed && _epoch == epoch;
  bool _liveFrame(ViewerPosition position, int token) =>
      !_disposed && identical(viewer, position) && _frameRequest == token;

  void _signal() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _loadingDelay?.call();
    _fade?.call();
    _announce?.call();
    review._reset();
    review.stage._reset();
    for (final cancel in _corrected.values) {
      cancel();
    }
    catalog.removeListener(_sync);
    _captures.removeListener(_sync);
    super.dispose();
  }
}
