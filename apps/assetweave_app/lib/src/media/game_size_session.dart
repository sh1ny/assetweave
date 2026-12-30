part of 'media_session.dart';

final class GameSizeSession {
  GameSizeSession._(this._media);

  final MediaSession _media;
  bool _selected = false;
  bool _loaded = false;
  int _revision = 0;
  Future<void>? _reading;
  Future<void>? _writing;
  GameSizeSnapshot? snapshot;
  bool failed = false;
  Offset pan = Offset.zero;
  StageBackdrop backdrop = StageBackdrop.midGrey;
  ArtworkFrame? referenceFrame;
  bool referenceFailed = false;
  String? _previewId;
  String? savedNotice;

  bool get _inSlot => _media.viewer?.candidateId != null && _media.slot != null;
  bool get _eligible =>
      _inSlot && (_media.compare.active || _media.modelView == null);
  bool get active => _selected && _eligible;
  bool get canEnter => _eligible && (snapshot != null || failed);
  Future<void>? get pending => _writing ?? _reading;

  Future<void> enter() {
    if (!canEnter || active) return Future.value();
    _selected = true;
    pan = Offset.zero;
    backdrop = StageBackdrop.midGrey;
    return refresh();
  }

  void leave() {
    if (!_selected) return;
    _selected = false;
    referenceFrame = null;
    referenceFailed = false;
    _previewId = null;
    savedNotice = null;
    _media._signal();
  }

  void _reset() {
    _revision++;
    _selected = false;
    _loaded = false;
    _reading = _writing = null;
    failed = referenceFailed = false;
    snapshot = null;
    referenceFrame = null;
    _previewId = null;
    savedNotice = null;
    pan = Offset.zero;
  }

  void setPan(Offset value) {
    if (pan == value) return;
    pan = value;
    _media._signal();
  }

  void setBackdrop(StageBackdrop value) {
    if (backdrop == value) return;
    backdrop = value;
    _media._signal();
  }

  Future<void> _ensure() => !_loaded || active ? refresh() : Future.value();

  Future<void> refresh() {
    final slot = _media.slot;
    final project = _media.catalog.selected?.id;
    if (!_inSlot || slot == null || project == null) return Future.value();
    final token = ++_revision;
    final operation = _read(project, slot.id, token);
    _reading = operation;
    return operation;
  }

  bool _live(int token) => !_media._disposed && token == _revision;

  Future<void> _read(String project, String slot, int token) async {
    _media._signal();
    GameSizeSnapshot? value;
    var readFailed = false;
    try {
      value = await _media.request(ReadGameSize(project, slot));
    } on Exception {
      readFailed = true;
    }
    if (!_live(token)) return;
    failed = readFailed;
    if (!failed) snapshot = value;
    // Do not display the old scale after a settings read failed. Keep the
    // last known link for retry, not as the scene's paint input.
    _loaded = true;
    if (!failed && value == null) leave();
    _media._signal();
    try {
      if (active && !failed) {
        await _readReference(value?.reference?.artworkId, token);
      }
    } finally {
      if (_live(token)) {
        _reading = null;
        _media._signal();
      }
    }
  }

  Future<void> _readReference(String? artworkId, int token) async {
    if (_previewId == artworkId &&
        (artworkId == null || referenceFrame != null)) {
      return;
    }
    _previewId = artworkId;
    referenceFrame = null;
    referenceFailed = false;
    _media._signal();
    if (artworkId == null) return;
    bool current() => _live(token) && active && _previewId == artworkId;
    try {
      final info = await _media.request(
        DescribeArtwork(artworkId, inspectModels: false),
      );
      if (!current()) return;
      final first = info.members.first;
      final preview = await _media._decodeStage(artworkId, first, current);
      if (current()) referenceFrame = preview;
    } on Exception {
      if (current()) referenceFailed = true;
    }
  }

  Future<void> saveFootprint(SlotFootprint base, int width, int height) =>
      _commit(SaveSlotFootprint(base.slotId, base.revision, width, height));

  Future<void> saveSettings(
    GameSizeSettings base,
    int tileSize,
    GameReferenceSlot? reference,
  ) async {
    final epoch = _media._epoch;
    await _commit(
      SaveGameSize(base.gameLinkId, base.revision, tileSize, reference?.slotId),
    );
    if (!_media._live(epoch) || !active) return;
    savedNotice = reference == null
        ? 'Game size saved. No reference shows.'
        : 'Game size saved. Showing next to ${reference.label}.';
    _media._signal();
  }

  Future<T> _commit<T>(MediaCommand<T> command) {
    final operation = _write(command);
    _writing = operation;
    return operation;
  }

  Future<T> _write<T>(MediaCommand<T> command) async {
    final epoch = _media._epoch;
    try {
      return await _media.request(command);
    } finally {
      if (_media._live(epoch)) {
        _writing = null;
        await refresh();
      }
    }
  }
}
