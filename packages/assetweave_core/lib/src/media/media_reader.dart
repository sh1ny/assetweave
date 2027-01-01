import 'dart:isolate';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../capture/artifact_catalog.dart';
import '../content/content_manifest.dart' show memberCountLimit, memberLimit;
import '../content/content_store.dart';
import '../content/windows_content_fs.dart' show writeNewOriginal;
import '../errors.dart';
import 'glb.dart';
import 'media_runtime.dart';
import 'media_types.dart';

final class MediaReader {
  const MediaReader(this._root, this._artifacts, this._runtime);

  final String _root;
  final ArtifactCatalog _artifacts;
  final MediaRuntime _runtime;

  ArtifactRecord recordedArtwork(String id) {
    final (artwork, receipt, members) = _artifacts.readRegistration(id);
    return ArtifactRecord(
      artwork,
      ArtifactContent.notChecked,
      receipt.candidateId,
      members,
    );
  }

  Future<MediaDescription> describe(
    String id, {
    bool inspectModels = true,
  }) async {
    final registered = _artifacts.readRegistration(id);
    final (artwork, _, members) = registered;
    final result = await _runtime.verify(
      () => _unlessDamaged(() async {
        final format = inspectModels && members.length == 1
            ? modelFormat(members.single.sourceName)
            : null;
        final bytes = await _verifyArtwork(
          _root,
          registered,
          originalOrdinal: format == null ? null : 0,
        );
        final facts = <MemberMedia>[];
        final timed = await _ordered(
          id,
          members,
          facts.add,
          modelBytes: bytes,
          modelFormat: format,
        );
        return MediaDescription(
          artwork,
          MediaIntegrity.verified,
          timed ? MediaPlayback.encoded : MediaPlayback.unconfigured,
          List.unmodifiable(facts),
        );
      }, () => _refusedDescription(registered, MediaIntegrity.unavailable)),
    );
    return result ?? _refusedDescription(registered, MediaIntegrity.unchecked);
  }

  Future<ModelDisplay> display(String id) async {
    const busy = ModelDisplay.refused(ModelRefusal.timeout);
    const unsupported = ModelDisplay.refused(ModelRefusal.unsupported);
    return await _runtime.verify(
          () => _unlessDamaged(() async {
            final registered = _artifacts.readRegistration(id);
            final members = registered.$3;
            if (members.length != 1 ||
                modelFormat(members.single.sourceName) != 'glb') {
              return unsupported;
            }
            final bytes = await _verifyArtwork(
              _root,
              registered,
              originalOrdinal: 0,
            );
            final decoded = await _runtime.analyze(
              members.single,
              bytes!,
              0,
              display: true,
              modelFormat: 'glb',
            );
            return decoded.display ??
                (decoded.model?['status'] == 'timeout' ? busy : unsupported);
          }, () => const ModelDisplay.refused(ModelRefusal.damaged)),
        ) ??
        busy;
  }

  Future<ArtworkPreview> preview(String id, int ordinal) async {
    final registered = _artifacts.readRegistration(id);
    final member = _ordinal(registered.$3, ordinal);
    final result = await _runtime.verify(
      () => _unlessDamaged(
        () async {
          await _verifyArtwork(_root, registered);
          late MemberMedia media;
          await _ordered(
            id,
            registered.$3,
            (value) => media = value,
            through: ordinal,
          );
          if (media.reason != null) return ArtworkPreview(media);
          if (member.byteCount > mediaPreviewByteLimit) {
            return ArtworkPreview(media.refuse(MediaReason.tooLarge));
          }
          return ArtworkPreview(media, await _readMember(_root, id, member));
        },
        () => ArtworkPreview(
          MemberMedia(member: member, reason: MediaReason.missingOrCorrupt),
        ),
      ),
    );
    return result ?? ArtworkPreview(_busyMember(member));
  }

  Future<ArtworkFrame> thumbnail(
    String id,
    ImageBox box, {
    bool inspectModels = false,
  }) async {
    if (box.width <= 0 || box.height <= 0) {
      throw AssetWeaveError.invalidField('size', 'Use a positive image size.');
    }
    final registered = _artifacts.readRegistration(id);
    final members = registered.$3;
    final format = inspectModels && members.length == 1
        ? modelFormat(members.single.sourceName)
        : null;
    final result = await _runtime.verify(
      () => _unlessDamaged(
        () async {
          final original = await _verifyArtwork(
            _root,
            registered,
            descriptorOnly: format == null,
            originalOrdinal: format == null ? null : 0,
          );
          MemberMedia? refused;
          for (final member in members) {
            final attempt = await _unlessDamaged(
              () async {
                final bytes = original ?? await _readMember(_root, id, member);
                final decoded = await _runtime.analyze(
                  member,
                  bytes,
                  mediaArtworkPixels,
                  render: true,
                  box: box,
                  modelFormat: format,
                );
                return ArtworkFrame(decoded.member(member), decoded.pixels);
              },
              () => ArtworkFrame(
                MemberMedia(
                  member: member,
                  reason: MediaReason.missingOrCorrupt,
                ),
              ),
            );
            if (attempt.pixels != null ||
                attempt.member?.detail == MediaLimit.busy) {
              return attempt;
            }
            refused ??= attempt.member;
          }
          return ArtworkFrame(refused);
        },
        () => ArtworkFrame(
          MemberMedia(
            member: members.first,
            reason: MediaReason.missingOrCorrupt,
          ),
        ),
      ),
    );
    return result ?? ArtworkFrame(_busyMember(members.first));
  }

  Future<ArtworkFrame> frame(String id, MemberMedia eligible) async {
    if (eligible.reason != null) return ArtworkFrame(eligible);
    final registered = _artifacts.readRegistration(id);
    final member = _ordinal(registered.$3, eligible.member.ordinal);
    if (member.sha256 != eligible.member.sha256) {
      return ArtworkFrame(eligible.refuse(MediaReason.missingOrCorrupt));
    }
    final result = await _runtime.verify(
      () => _unlessDamaged(() async {
        await _verifyArtwork(_root, registered, descriptorOnly: true);
        final bytes = await _readMember(_root, id, member);
        final decoded = await _runtime.analyze(
          member,
          bytes,
          mediaArtworkPixels,
          render: true,
        );
        return ArtworkFrame(decoded.member(member), decoded.pixels);
      }, () => ArtworkFrame(eligible.refuse(MediaReason.missingOrCorrupt))),
    );
    return result ??
        ArtworkFrame(eligible.refuse(MediaReason.decodeLimit, MediaLimit.busy));
  }

  Future<ArtworkOriginal> original(String id, int ordinal) async {
    final (member, bytes) = await boundedOriginal(id, ordinal, memberLimit);
    return ArtworkOriginal(member, bytes!);
  }

  Future<(ContentMember, Uint8List?)> boundedOriginal(
    String id,
    int ordinal,
    int byteLimit,
  ) async {
    final registered = _artifacts.readRegistration(id);
    final member = _ordinal(registered.$3, ordinal);
    final bytes = await _verifyArtwork(
      _root,
      registered,
      originalOrdinal: ordinal,
      originalByteLimit: byteLimit,
    );
    return (member, bytes);
  }

  /// Save uses the whole-artwork check once, then opens and hashes each member
  /// before publishing it. The caller limits saving to one operation.
  Future<ArtifactRecord> verifyForSave(String id) async {
    final registered = _artifacts.readRegistration(id);
    await _verifyArtwork(_root, registered);
    final (artwork, receipt, members) = registered;
    return ArtifactRecord(
      artwork,
      ArtifactContent.available,
      receipt.candidateId,
      members,
    );
  }

  Future<void> stageForSave(
    String id,
    ContentMember expected,
    String directory,
  ) async {
    final member = _ordinal(
      _artifacts.readRegistration(id).$3,
      expected.ordinal,
    );
    if (member.sha256 != expected.sha256 ||
        member.byteCount != expected.byteCount) {
      throw unavailableArtwork;
    }
    if (!p.windows.basename(directory).startsWith('.assetweave-original-') ||
        !directory.startsWith(r'\\?\')) {
      throw const FormatException('Expected a private save directory.');
    }
    final root = _root;
    await Isolate.run(() {
      // The app pins the directory and supplies the canonical DOS path.
      writeNewOriginal(
        p.windows.join(directory.substring(4), 'original'),
        (write) => ContentStore(root).copyRegisteredMember(id, member, write),
      );
    }, debugName: 'AssetWeave original save');
  }

  Future<bool> _ordered(
    String id,
    List<ContentMember> members,
    void Function(MemberMedia) emit, {
    int? through,
    Uint8List? modelBytes,
    String? modelFormat,
  }) async {
    var budget = mediaArtworkPixels;
    var blocked = false;
    var timed = false;
    final end = (through ?? members.length - 1) + 1;
    for (var index = 0; index < end; index++) {
      final member = members[index];
      final cached = _runtime.cached(member.sha256);
      if (blocked) {
        emit(
          cached
                  ?.member(member)
                  .refuse(MediaReason.decodeLimit, MediaLimit.busy) ??
              _busyMember(member),
        );
        continue;
      }
      final decoded =
          cached ??
          await _runtime.analyze(
            member,
            modelBytes ?? await _readMember(_root, id, member),
            budget,
            modelFormat: modelFormat,
          );
      final media = decoded.member(member);
      if (decoded.reason == null) {
        if (decoded.cost > budget) {
          emit(media.refuse(MediaReason.decodeLimit, MediaLimit.aggregate));
          continue;
        }
        budget -= decoded.cost;
        if (index == 0) timed = decoded.timed;
      } else if (decoded.detail == MediaLimit.busy) {
        blocked = true;
      }
      emit(media);
    }
    return timed;
  }
}

MediaDescription _refusedDescription(
  RegisteredArtwork artwork,
  MediaIntegrity integrity,
) => MediaDescription(
  artwork.$1,
  integrity,
  MediaPlayback.unconfigured,
  List.unmodifiable([
    for (final member in artwork.$3)
      if (integrity == MediaIntegrity.unchecked)
        _busyMember(member)
      else
        MemberMedia(member: member, reason: MediaReason.missingOrCorrupt),
  ]),
);

MemberMedia _busyMember(ContentMember member) => MemberMedia(
  member: member,
  reason: MediaReason.decodeLimit,
  detail: MediaLimit.busy,
);

ContentMember _ordinal(List<ContentMember> members, int ordinal) {
  if (ordinal < 0 || ordinal >= memberCountLimit) {
    throw AssetWeaveError.invalidField(
      'ordinal',
      'Use a member ordinal from 0 to 127.',
    );
  }
  if (ordinal >= members.length) {
    throw const AssetWeaveError(
      AssetWeaveErrorCode.notFound,
      'Artwork member was not found.',
    );
  }
  return members[ordinal];
}

Future<T> _unlessDamaged<T>(
  Future<T> Function() work,
  T Function() damaged,
) async {
  try {
    return await work();
  } on AssetWeaveError catch (error) {
    if (error.code != AssetWeaveErrorCode.contentUnavailable) rethrow;
    return damaged();
  }
}

Future<Uint8List?> _verifyArtwork(
  String root,
  RegisteredArtwork registered, {
  int? originalOrdinal,
  int originalByteLimit = memberLimit,
  bool descriptorOnly = false,
}) => Isolate.run(() {
  final store = ContentStore(root);
  final verified = verifiedArtworkManifest(store, registered);
  return descriptorOnly
      ? null
      : store.verifyPublished(
          verified,
          originalOrdinal: originalOrdinal,
          originalByteLimit: originalByteLimit,
        );
}, debugName: 'AssetWeave artwork verification');

Future<Uint8List> _readMember(String root, String id, ContentMember member) =>
    Isolate.run(
      () => ContentStore(root).readRegisteredMember(id, member),
      debugName: 'AssetWeave member verification',
    );
