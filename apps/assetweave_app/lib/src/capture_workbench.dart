import 'dart:async';
import 'dart:math' as math;

import 'package:assetweave_core/assetweave_core.dart';
import 'package:flutter/foundation.dart';

import 'capture_draft.dart';
import 'capture_io.dart';
import 'catalog_session.dart';
import 'core_host.dart';
import 'disk_readout.dart';
import 'media/media_commands.dart';
import 'export_workbench.dart';
import 'workspace_commands.dart';

export 'capture_draft.dart';

const _pageSize = 50;

/// The asset view and its drafts are session state, not catalog mutations.
final class CaptureWorkbench extends ChangeNotifier {
  CaptureWorkbench(this.catalog) {
    exports.addListener(_signal);
    catalog.addListener(_catalogChanged);
    _catalogChanged();
  }

  final CatalogSession catalog;
  late final exports = ExportWorkbench(this);
  final _drafts = <(String, String?), CaptureDraft>{};
  final _unseen = <String, Set<String>>{};
  final newArtwork = <String>{};
  final tintedArtwork = <String>{};
  final _unannounced = <ArtifactSummary>[];
  String? _announceAsset;
  int _catalogVersion = -1;
  String? _projectId;
  int _viewRevision = 0;
  int? _artworkWatermark;
  String? _assetsCursor;
  String? _slotCursor;
  String? _artworkCursor;
  int _assetsDepth = 1;
  int _slotDepth = 1;
  int _artworkDepth = 1;
  int _previewLimit = 0;
  // Pins extend the visible window; their records still come from each read.
  String? _pinnedAssetId;
  String? _pinnedSlotId;
  Future<void>? _refreshing;
  bool _refreshAgain = false;
  VoidCallback? _fade;
  VoidCallback? _announce;
  VoidCallback? _reveal;
  VoidCallback? _wait;
  Future<void>? _attempt;
  bool _paused = false;
  bool _disposed = false;

  List<AssetRecord> assets = const [];
  List<SlotRecord> slots = const [];
  List<ArtifactSummary> artworks = const [];
  List<String> producers = const [];
  CaptureDestination? destination;
  CaptureDraft? draft;
  ProjectOverview? projectOverview;
  AssetOverview? assetOverview;
  bool overviewFailed = false;
  bool viewLoading = false;
  int catalogReadVersion = 0;
  String? loadError;
  String? announcement;
  int announcementVersion = 0;
  String? locallySaved;
  bool running = false;
  bool closing = false;
  bool showProgress = false;
  bool waiting = false;
  double fraction = 0;
  CaptureProgress? progress;
  int batchPosition = 1;
  int batchCount = 1;
  int _attemptBytes = 0;
  DateTime? _lastProgressNotification;

  bool get canStop =>
      running &&
      (progress?.phase.index ?? 0) < CapturePhase.copying.index &&
      !_paused;
  bool get hasMoreAssets => _assetsCursor != null;
  bool get hasMoreSlots => _slotCursor != null;
  bool get hasMoreArtwork => _artworkCursor != null;
  int newOn(String assetId) => _unseen[assetId]?.length ?? 0;

  void _signal() {
    if (!_disposed) notifyListeners();
  }

  void _catalogChanged() {
    final projectId = catalog.selected?.id;
    if (_projectId != projectId) {
      _projectId = projectId;
      _viewRevision++;
      destination = null;
      draft = null;
      assets = const [];
      slots = const [];
      _pinnedAssetId = null;
      _pinnedSlotId = null;
      projectOverview = null;
      assetOverview = null;
      overviewFailed = false;
      viewLoading = projectId != null;
      loadError = null;
      _assetsCursor = _slotCursor = null;
      _assetsDepth = _slotDepth = 1;
      _resetArtworks();
      _signal();
      _catalogVersion = catalog.contentVersion;
      unawaited(refresh());
    } else if (_catalogVersion != catalog.contentVersion) {
      _catalogVersion = catalog.contentVersion;
      unawaited(refresh());
    }
  }

  void _resetArtworks() {
    artworks = const [];
    newArtwork.clear();
    tintedArtwork.clear();
    _artworkCursor = null;
    _artworkDepth = 1;
    _artworkWatermark = null;
  }

  Future<void> refresh() {
    if (_refreshing case final current?) {
      _refreshAgain = true;
      return current;
    }
    return _refreshing = _refresh().whenComplete(() => _refreshing = null);
  }

  Future<void> _refresh() async {
    do {
      _refreshAgain = false;
      final projectId = _projectId;
      if (projectId == null || !catalog.available || closing || _disposed) {
        return;
      }
      final revision = _viewRevision;
      final pinnedAssetId = _pinnedAssetId;
      final pinnedSlotId = _pinnedSlotId;
      try {
        final (assetPage, extraAsset, assetData) = await catalog.withHost((
          host,
        ) async {
          final assetPage = await _window(
            _assetsDepth,
            (input) => host.assets(projectId, input),
          );
          if (revision != _viewRevision) return (assetPage, null, null);
          final extraAsset =
              pinnedAssetId != null &&
                  !assetPage.items.any((row) => row.id == pinnedAssetId)
              ? await host.workspace(ReadWorkspaceAsset(pinnedAssetId))
              : null;
          final asset = destination?.asset;
          if (asset == null || revision != _viewRevision) {
            return (assetPage, extraAsset, null);
          }
          final slotPage = await _window(
            _slotDepth,
            (input) => host.slots(asset.id, input),
          );
          final extraSlot =
              pinnedSlotId != null &&
                  !slotPage.items.any((row) => row.id == pinnedSlotId)
              ? await host.workspace(ReadWorkspaceSlot(pinnedSlotId))
              : null;
          final artworkPage = await _window(
            _artworkDepth,
            (input) => host.artworks(asset.id, input),
          );
          final baseline = _artworkWatermark;
          final arrivals = <ArtifactSummary>[];
          if (baseline != null) {
            final before = {for (final item in artworks) item.id};
            final fresh = artworkPage.items.where(
              (item) =>
                  item.actor == Channel.agent && !before.contains(item.id),
            );
            final chunk = <ArtifactSummary>[];
            Future<void> collect() async {
              if (chunk.isEmpty) return;
              final ids = await host.agentArtworksCreatedAfter(baseline, [
                for (final item in chunk) item.id,
              ]);
              for (final item in chunk) {
                if (ids.contains(item.id)) arrivals.add(item);
              }
              chunk.clear();
            }

            for (final item in fresh) {
              chunk.add(item);
              if (chunk.length == _pageSize) await collect();
            }
            await collect();
          }
          return (
            assetPage,
            extraAsset,
            (
              asset: extraAsset?.id == asset.id
                  ? extraAsset!
                  : assetPage.items
                            .where((row) => row.id == asset.id)
                            .firstOrNull ??
                        await host.workspace<AssetRecord>(
                          ReadWorkspaceAsset(asset.id),
                        ),
              extraSlot: extraSlot,
              slots: slotPage,
              artworks: artworkPage,
              arrivals: arrivals,
            ),
          );
        });
        if (revision != _viewRevision ||
            _disposed ||
            pinnedAssetId != _pinnedAssetId ||
            pinnedSlotId != _pinnedSlotId) {
          continue;
        }
        _pinnedAssetId = extraAsset?.id;
        assets = extraAsset == null
            ? assetPage.items
            : [...assetPage.items, extraAsset];
        _assetsCursor = assetPage.cursor;
        if (assetData != null) {
          final extraSlot = assetData.extraSlot;
          _pinnedSlotId = extraSlot?.id;
          slots = extraSlot == null
              ? assetData.slots.items
              : [...assetData.slots.items, extraSlot];
          _slotCursor = assetData.slots.cursor;
          if (destination case final current?
              when current.asset.id == assetData.asset.id) {
            final id = current.slot?.id;
            destination = CaptureDestination(
              assetData.asset,
              slots.where((row) => row.id == id).firstOrNull ?? current.slot,
            );
          }
          artworks = assetData.artworks.items;
          _artworkCursor = assetData.artworks.cursor;
          _artworkWatermark = assetData.artworks.watermark;
          _showArrivals(assetData.arrivals);
        }
        loadError = null;
        catalogReadVersion++;
        viewLoading = false;
        _signal();
        await Future.wait([
          _readOverview(revision, projectId),
          exports.readWindow(
            projectId,
            destination?.asset.id,
            destination == null
                ? [for (final row in assets) row.id]
                : [for (final row in slots) row.id],
            live: () => !_disposed && revision == _viewRevision,
          ),
        ]);
      } on CoreHostLost {
        loadError = 'The library is unavailable.';
      } on CoreBusy {
        loadError = 'The library is busy; nothing was changed.';
      } on AssetWeaveError {
        loadError = 'AssetWeave could not refresh the artwork.';
      }
      if (revision != _viewRevision || _disposed) continue;
      viewLoading = false;
      _signal();
    } while (_refreshAgain);
  }

  static Future<({List<T> items, String? cursor, int watermark})> _window<
    T extends JsonRecord
  >(int depth, Future<QueryPage<T>> Function(PageInput) fetch) async {
    final first = await fetch(PageInput(limit: _pageSize));
    var cursor = first.nextCursor;
    if (depth == 1 || cursor == null) {
      return (items: first.items, cursor: cursor, watermark: first.watermark);
    }
    final items = <T>[...first.items];
    for (var page = 1; page < depth && cursor != null; page++) {
      final next = await fetch(PageInput(limit: _pageSize, cursor: cursor));
      items.addAll(next.items);
      cursor = next.nextCursor;
    }
    return (items: items, cursor: cursor, watermark: first.watermark);
  }

  void previewLimit(int limit) {
    if (_previewLimit == limit) return;
    _previewLimit = limit;
    if (destination == null) unawaited(refresh());
  }

  Future<T> workspace<T>(WorkspaceCommand<T> operation) =>
      catalog.withHost((host) => host.workspace(operation));

  Future<void> _readOverview(int revision, String projectId) async {
    final assetId = destination?.asset.id;
    final ids = assetId == null
        ? [for (final row in assets) row.id]
        : [for (final row in slots) row.id];
    final project = <String, ProjectAssetOverview>{};
    final slotData = <String, OverviewSlot>{};
    int? total;
    var failed = false;
    for (var start = 0; start == 0 || start < ids.length; start += _pageSize) {
      if (_disposed || revision != _viewRevision) return;
      final end = math.min(start + _pageSize, ids.length);
      final window = ids.sublist(start, end);
      try {
        if (assetId == null) {
          final result = await workspace(
            ReadProjectOverview(projectId, window, _previewLimit),
          );
          total = result.assetCount;
          project.addAll(result.assets);
        } else {
          final result = await workspace(ReadAssetOverview(assetId, window));
          total = result.slotCount;
          slotData.addAll(result.slots);
        }
      } on CoreBusy {
        failed = true;
      } on AssetWeaveError {
        failed = true;
      } on CoreHostLost {
        failed = true;
        break;
      }
    }
    if (_disposed || revision != _viewRevision) return;
    overviewFailed = failed;
    if (assetId == null) {
      projectOverview = total == null
          ? null
          : (assetCount: total, assets: project);
    } else {
      assetOverview = total == null
          ? null
          : (slotCount: total, slots: slotData);
    }
  }

  void _showArrivals(List<ArtifactSummary> added) {
    if (added.isEmpty) return;
    final asset = destination!.asset;
    for (final item in added) {
      newArtwork.add(item.id);
      tintedArtwork.add(item.id);
      if (draft != null) (_unseen[asset.id] ??= {}).add(item.id);
    }
    _fade?.call();
    _fade = catalog.schedule(CatalogSession.arrivalDuration, () async {
      tintedArtwork.clear();
      _signal();
    });
    if (_announceAsset != asset.id) {
      _announce?.call();
      _announce = null;
      _unannounced.clear();
      _announceAsset = asset.id;
    }
    _unannounced.addAll(added);
    _announce ??= catalog.schedule(const Duration(seconds: 2), () async {
      announcement = _unannounced.length == 1
          ? 'An agent captured ${_unannounced.single.name} to ${asset.name}.'
          : 'An agent captured ${_unannounced.length} artworks to ${asset.name}.';
      _unannounced.clear();
      _announce = null;
      announcementVersion++;
      _signal();
    });
  }

  Future<void> loadMoreAssets() async {
    final cursor = _assetsCursor;
    final projectId = _projectId;
    if (cursor == null || projectId == null) return;
    final page = await _pageOrError(
      (host) =>
          host.assets(projectId, PageInput(limit: _pageSize, cursor: cursor)),
    );
    if (page == null || _projectId != projectId || _assetsCursor != cursor) {
      return;
    }
    final ids = {for (final row in assets) row.id};
    assets = [
      ...assets,
      for (final row in page.items)
        if (ids.add(row.id)) row,
    ];
    _assetsCursor = page.nextCursor;
    _assetsDepth++;
    _signal();
    await refresh();
  }

  Future<void> loadMoreSlots() async {
    final cursor = _slotCursor;
    final asset = destination?.asset;
    if (cursor == null || asset == null) return;
    final page = await _pageOrError(
      (host) =>
          host.slots(asset.id, PageInput(limit: _pageSize, cursor: cursor)),
    );
    if (page == null ||
        destination?.asset.id != asset.id ||
        _slotCursor != cursor) {
      return;
    }
    final ids = {for (final row in slots) row.id};
    slots = [
      ...slots,
      for (final row in page.items)
        if (ids.add(row.id)) row,
    ];
    _slotCursor = page.nextCursor;
    _slotDepth++;
    _signal();
    await refresh();
  }

  Future<void> loadMoreArtwork() async {
    final cursor = _artworkCursor;
    final asset = destination?.asset;
    if (cursor == null || asset == null) return;
    final page = await _pageOrError(
      (host) =>
          host.artworks(asset.id, PageInput(limit: _pageSize, cursor: cursor)),
    );
    if (page == null ||
        destination?.asset.id != asset.id ||
        _artworkCursor != cursor) {
      return;
    }
    final ids = {for (final row in artworks) row.id};
    artworks = [
      ...artworks,
      for (final row in page.items)
        if (ids.add(row.id)) row,
    ];
    _artworkCursor = page.nextCursor;
    _artworkDepth++;
    _signal();
  }

  Future<T?> _pageOrError<T>(Future<T> Function(CoreHost) request) async {
    try {
      return await catalog.withHost(request);
    } on Exception {
      loadError = 'AssetWeave could not refresh the artwork.';
      _signal();
      return null;
    }
  }

  Future<void> select(AssetRecord asset, [SlotRecord? slot]) {
    if (running || closing) return Future<void>.value();
    final target = CaptureDestination(asset, slot);
    _select(target);
    _signal();
    if (draft != null) unawaited(_loadProducers(asset.id));
    return refresh();
  }

  Future<void> openCreatedAsset(AssetRecord record) {
    _pinnedAssetId = record.id;
    if (!assets.any((asset) => asset.id == record.id)) {
      assets = [...assets, record];
    }
    return select(record);
  }

  Future<void> openCreatedSlot(AssetRecord asset, SlotRecord record) async {
    if (destination?.asset.id != asset.id) await select(asset);
    _pinnedSlotId = record.id;
    if (!slots.any((slot) => slot.id == record.id)) {
      slots = [...slots, record];
    }
    await select(asset, record);
  }

  void _select(CaptureDestination target) {
    if (destination?.asset.id != target.asset.id) {
      _viewRevision++;
      assetOverview = null;
      overviewFailed = false;
      viewLoading = true;
      loadError = null;
      _pinnedSlotId = null;
      slots = const [];
      _slotCursor = null;
      _slotDepth = 1;
      _resetArtworks();
      producers = const [];
    }
    destination = target;
    draft = _drafts[target.key];
    if (draft != null) unawaited(catalog.disk?.check());
    if (draft == null) _unseen.remove(target.asset.id);
  }

  void addFiles(CaptureDestination target, CaptureFiles selection) {
    if (running || closing || !catalog.available) return;
    _select(target);
    final current = draft = _drafts.putIfAbsent(
      target.key,
      () => CaptureDraft(target),
    );
    current.append(selection);
    if (current.members.length == selection.files.length) {
      unawaited(catalog.disk?.check());
    }
    _signal();
    unawaited(refresh());
    unawaited(_loadProducers(target.asset.id));
  }

  void showAsset() {
    if (running) return;
    if (destination case final target?) _unseen.remove(target.asset.id);
    draft = null;
    _signal();
  }

  void cancelDraft() {
    if (running || closing) return;
    if (draft?.destination.key case final key?) _drafts.remove(key);
    showAsset();
  }

  void showProject() {
    if (running) return;
    _viewRevision++;
    destination = null;
    draft = null;
    _pinnedSlotId = null;
    slots = const [];
    assetOverview = null;
    overviewFailed = false;
    viewLoading = projectOverview == null;
    _slotCursor = null;
    _slotDepth = 1;
    _resetArtworks();
    _signal();
    unawaited(refresh());
  }

  void details(CaptureField field, String value) =>
      _edit((draft) => draft.setField(field, value));
  void setSlot(String? value) => _edit((draft) => draft.slotId = value);
  void setKind(ArtworkKind choice) => _edit((draft) {
    draft.kind = choice;
    if (choice == ArtworkKind.sequence) draft.separate = false;
  });
  void rename(int ordinal, String value) =>
      _edit((draft) => draft.members[ordinal].label = value);
  void remove(int ordinal) => _edit((draft) {
    draft.members.removeAt(ordinal);
    unawaited(catalog.disk?.check());
  });
  void move(int ordinal, int delta) => _edit((draft) {
    final moved = draft.members.removeAt(ordinal);
    draft.members.insert(ordinal + delta, moved);
    unawaited(catalog.disk?.check());
  });

  void toggleInput({
    required ArtifactSummary artifact,
    required AssetRecord asset,
    required ProjectRecord project,
  }) => _edit((draft) {
    final index = draft.inputs.indexWhere(
      (item) => item.artifact.id == artifact.id,
    );
    if (index < 0) {
      draft.inputs.add(MadeFrom(artifact, asset, project));
    } else {
      draft.inputs.removeAt(index);
    }
  });

  void setRole(String artifactId, String role) => _edit((draft) {
    draft.inputs.firstWhere((item) => item.artifact.id == artifactId).role =
        role;
  });

  void clearRetained() => _edit((draft) => draft.clearRetained());

  void _edit(void Function(CaptureDraft) change) {
    final current = draft;
    if (current == null || running || closing) return;
    final recheck = current.issues.isNotEmpty;
    current.edited();
    change(current);
    if (recheck) current.validate(_draftValidationId, batch: current.separate);
    _signal();
  }

  Future<void> _loadProducers(String assetId) async {
    final results = await _pageOrError(
      (host) => host.producerSuggestions(assetId),
    );
    if (results == null || destination?.asset.id != assetId) return;
    producers = results;
    _signal();
  }

  Future<ProjectWindow> inputProjects(String? cursor) => catalog.withHost(
    (host) => cursor == null ? host.window(1, null) : host.page(cursor),
  );

  Future<QueryPage<AssetRecord>> inputAssets(
    String projectId,
    String? cursor,
  ) => catalog.withHost(
    (host) =>
        host.assets(projectId, PageInput(limit: _pageSize, cursor: cursor)),
  );

  Future<QueryPage<ArtifactSummary>> inputArtworks(
    String assetId, {
    required bool hidden,
    String? cursor,
  }) => catalog.withHost(
    (host) => host.artworks(
      assetId,
      PageInput(cursor: cursor),
      includeHidden: hidden,
    ),
  );

  Future<void> checkSpace() async {
    final current = draft;
    final disk = catalog.disk;
    if (current == null || disk == null || running) return;
    await disk.check();
    if (current != draft || running || closing) return;
    current.checkedAt = current.short(disk)
        ? checkedTime(catalog.clock())
        : null;
    _signal();
  }

  void _alreadyRunning(CaptureDraft current) {
    current.notice = CaptureNotice(
      'This capture is already running.',
      'The artwork appears on ${current.destination.asset.name} when it finishes; you don’t need to capture it again.',
      kind: CaptureNoticeKind.neutral,
      actions: const [CaptureAction.back],
    );
  }

  Future<bool> _canSave(CaptureDraft current) async {
    final disk = catalog.disk;
    if (disk == null) throw const CoreHostLost();
    await disk.check();
    if (!current.short(disk)) return true;
    final id = current.retryId;
    if (id != null) {
      current.driveFull = false;
      final status = await catalog.withHost(
        (host) => host.media(ReadCaptureStatus(id)),
      );
      switch (status) {
        case CaptureStatus.committed:
        case CaptureStatus.orphan:
          return true;
        case CaptureStatus.inProgress:
          _alreadyRunning(current);
          return false;
        case CaptureStatus.unavailable:
          _unavailable(current);
          return false;
        case CaptureStatus.absent:
          current.driveFull = true;
          break;
      }
    }
    current.driveFull = current.driveFull || current.savedInBatch > 0;
    current.checkedAt = checkedTime(catalog.clock());
    return false;
  }

  Future<void> submit({bool separate = false, bool asNew = false}) {
    final current = draft;
    if (current == null || running || closing) return Future<void>.value();
    final batch = separate || current.separate;
    if (!current.validate(_draftValidationId, batch: batch)) {
      current.notice = const CaptureNotice(
        'Check the capture details',
        'Nothing was added to the library.',
      );
      _signal();
      return Future<void>.value();
    }
    if (asNew) current.retryId = null;
    current.separate = batch;
    current.notice = null;
    running = true;
    _paused = false;
    showProgress = waiting = false;
    progress = null;
    fraction = 0;
    batchPosition = batch ? current.savedInBatch + 1 : 1;
    _lastProgressNotification = null;
    batchCount = batch ? current.members.length + current.savedInBatch : 1;
    _reveal = catalog.schedule(const Duration(milliseconds: 400), () async {
      showProgress = true;
      _signal();
    });
    _signal();
    return _attempt = _submit(current).whenComplete(() => _attempt = null);
  }

  Future<void> _submit(CaptureDraft current) async {
    try {
      do {
        if (!await _canSave(current) || _paused || closing) break;
        current.driveFull = false;
        current.checkedAt = null;
        _attemptBytes = current.separate
            ? current.members.first.file.byteCount ?? 0
            : current.totalBytes;
        final command = current.command(
          current.retryId ??= CaptureInput.newOperationId(),
          single: current.separate ? current.members.first : null,
        );
        final result = await catalog.withHost(
          (host) => host.capture(command, onProgress: _onProgress),
        );
        if (result.status == CaptureStatus.inProgress) {
          _alreadyRunning(current);
          break;
        }
        if (result.status != CaptureStatus.committed) {
          _unavailable(current);
          break;
        }
        final saved = result.artifact!;
        locallySaved = saved.id;
        catalog.captured(saved.id);
        if (current.separate) {
          current.members.removeAt(0);
          current.savedNames.add(saved.name);
          current.retryId = null;
          if (current.members.isNotEmpty) {
            if (_paused || closing) break;
            batchPosition++;
            progress = null;
            continue;
          }
        }
        final title = current.separate
            ? 'Captured ${current.savedInBatch} artworks to ${_placement(current)}.'
            : 'Captured ${saved.name} to ${_placement(current)}.';
        current.clearedAfterSave();
        current.notice = CaptureNotice(
          title,
          'Kept the slot, kind, model, producer and made-from artwork for the next capture.',
          kind: CaptureNoticeKind.success,
          actions: const [CaptureAction.clear, CaptureAction.back],
        );
        break;
      } while (!closing);
    } on CaptureStopped {
      current.notice = const CaptureNotice(
        'Stopped',
        'Nothing was added by this attempt. Your files and details are still here.',
        kind: CaptureNoticeKind.neutral,
        actions: [CaptureAction.retry],
      );
    } on CoreHostLost {
      current.notice = const CaptureNotice(
        'The capture outcome is unknown.',
        'AssetWeave lost its connection to the library. Reconnect and try again without changing the files or details to avoid saving a duplicate.',
        kind: CaptureNoticeKind.warning,
        actions: [CaptureAction.retry],
      );
    } on CoreBusy {
      _busy(current);
    } on AssetWeaveError catch (error) {
      if (error.spaceFailure != null) {
        await catalog.disk?.check();
        current.driveFull =
            error.spaceFailure == CaptureSpaceFailure.full ||
            current.savedInBatch > 0;
        if (!current.driveFull &&
            (catalog.disk == null || !current.short(catalog.disk!))) {
          current.notice = const CaptureNotice(
            'Not enough space on the library drive.',
            'Your files and details are still here. Check the drive, then try again.',
            actions: [CaptureAction.retry],
          );
        }
      } else {
        _failed(current, error);
      }
    } finally {
      _reveal?.call();
      _wait?.call();
      _reveal = _wait = null;
      running = showProgress = waiting = false;
      _signal();
      if (!closing) unawaited(refresh());
    }
  }

  String _placement(CaptureDraft current) {
    final slotName = slots
        .where((slot) => slot.id == current.slotId)
        .firstOrNull
        ?.name;
    return slotName == null
        ? current.destination.asset.name
        : '${current.destination.asset.name} › $slotName';
  }

  void _busy(CaptureDraft current) {
    current.notice = const CaptureNotice(
      'Nothing was captured.',
      'The library is busy right now; nothing was changed. Try again in a moment. Your files and details are still here.',
      actions: [CaptureAction.retry],
    );
  }

  void _unavailable(CaptureDraft current) {
    current.notice = const CaptureNotice(
      'The earlier copy of this capture is damaged.',
      'Its stored files no longer match what was saved. Nothing was changed, and the damaged copy stays as it is. Capture it as new artwork.',
      kind: CaptureNoticeKind.warning,
      actions: [CaptureAction.asNew],
    );
  }

  void _failed(CaptureDraft current, AssetWeaveError error) {
    if (error.captureFailure case final issue?) {
      final ordinal = issue.memberOrdinal;
      final label = current.members[ordinal].label;
      final (title, body, mark, actions) = switch (issue.reason) {
        CaptureFailureReason.changed => (
          '$label changed while it was being captured.',
          'Nothing was added. If another program is saving the file, wait for it to finish, then capture again.',
          'Changed while it was being captured.',
          [CaptureAction.retry],
        ),
        CaptureFailureReason.unreadable => (
          '$label can’t be read any more.',
          'Nothing was added. If it’s a cloud file, make it available on this device. If it moved, remove it and add it again.',
          'Can’t read this file.',
          [CaptureAction.remove, CaptureAction.add],
        ),
        CaptureFailureReason.stalled => (
          '$label stopped responding.',
          'No data arrived for 2 minutes. Nothing was added. Wake the drive or make the file available locally, then try again.',
          'Stopped responding.',
          [CaptureAction.retry],
        ),
        CaptureFailureReason.tooLarge => (
          '$label exceeds the size limit.',
          'Nothing was added. Remove the file or replace it with a smaller one.',
          'Over the size limit.',
          [CaptureAction.remove],
        ),
      };
      current.issues['members.$ordinal'] = mark;
      current.notice = CaptureNotice(
        title,
        body,
        reason: issue.reason,
        memberOrdinal: ordinal,
        actions: actions,
      );
      return;
    }
    switch (error.code) {
      case AssetWeaveErrorCode.conflict:
        current.notice = error.ambiguousCapture
            ? const CaptureNotice(
                'This capture can’t be finished automatically.',
                'Two stored copies claim it, and AssetWeave won’t pick one for you. Nothing was changed. Capture it as new artwork.',
                kind: CaptureNoticeKind.warning,
                actions: [CaptureAction.asNew],
              )
            : const CaptureNotice(
                'These files don’t match the first attempt.',
                'A file or detail changed since this capture was first tried. Nothing was changed. Capture it as new artwork instead.',
                kind: CaptureNoticeKind.warning,
                actions: [CaptureAction.asNew],
              );
      case AssetWeaveErrorCode.contentUnavailable:
        _unavailable(current);
      case AssetWeaveErrorCode.serviceUnavailable:
        _busy(current);
      case AssetWeaveErrorCode.invalidRequest:
        for (final issue in error.issues ?? const <ValidationIssue>[]) {
          current.issues[issue.path] = issue.message;
        }
        current.notice = current.issues.containsKey('metadata')
            ? const CaptureNotice(
                'The details are too long to save.',
                'The details add up to more than 256 KiB. Nothing was added. Shorten the prompt or the notes.',
              )
            : const CaptureNotice(
                'Check the capture details',
                'Nothing was added to the library.',
              );
      case AssetWeaveErrorCode.notFound:
        current.issues['slotId'] = 'Pick the slot again.';
        current.notice = const CaptureNotice(
          'Something this capture points to wasn’t found.',
          'The slot or a made-from artwork is no longer in the library. Nothing was added. Pick them again, then capture.',
        );
      default:
        current.notice = const CaptureNotice(
          'Nothing was captured.',
          'AssetWeave could not preserve the artwork. Your files and details are still here.',
          actions: [CaptureAction.retry],
        );
    }
  }

  void _onProgress(CaptureProgress value) {
    final previous = progress;
    progress = value;
    final total = value.totalBytes ?? _attemptBytes;
    final data = total == 0
        ? 0.0
        : (value.bytes / total).clamp(0, 1).toDouble();
    final position = switch (value.phase) {
      CapturePhase.checking => 0.0,
      CapturePhase.reading => data / 2,
      CapturePhase.copying => (1 + data) / 2,
      CapturePhase.saving => 1.0,
    };
    fraction = math.max(fraction, (batchPosition - 1 + position) / batchCount);
    if (value.phase != previous?.phase ||
        value.memberOrdinal != previous?.memberOrdinal ||
        value.bytes != previous?.bytes) {
      waiting = false;
      _wait?.call();
      _wait = switch (value.phase) {
        CapturePhase.reading || CapturePhase.copying => catalog.schedule(
          const Duration(seconds: 5),
          () async {
            waiting = true;
            _signal();
          },
        ),
        _ => null,
      };
    }
    final last = _lastProgressNotification;
    final now = catalog.clock();
    if (previous?.phase != value.phase ||
        (showProgress &&
            (last == null ||
                now.difference(last) >= const Duration(milliseconds: 32)))) {
      _lastProgressNotification = now;
      _signal();
    }
  }

  void stop() {
    if (!canStop) return;
    _paused = true;
    catalog.stopCapture();
    _signal();
  }

  Future<void> close() async {
    closing = true;
    if (running) {
      catalog.stopCapture();
      _signal();
      await _attempt;
    }
    await exports.pending;
  }

  @override
  void dispose() {
    _disposed = true;
    catalog.removeListener(_catalogChanged);
    _announce?.call();
    _fade?.call();
    _reveal?.call();
    _wait?.call();
    exports.dispose();
    super.dispose();
  }
}

// The form validates without reserving or persisting an operation ID.
const _draftValidationId = '00000000-0000-4000-8000-000000000000';
