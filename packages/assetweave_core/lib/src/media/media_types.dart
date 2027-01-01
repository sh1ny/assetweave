import 'dart:typed_data';

import '../capture/artifact_catalog.dart';
import '../content/content_manifest.dart';
import '../game_project_paths.dart' show GameEngine;
import '../pagination.dart';

const mediaAxisLimit = 8192;
const mediaGifFramePixels = 4194304;
const mediaFrameCount = 64;
const mediaGifPixels = 16777216;
const mediaArtworkPixels = 20971520;
const mediaPngPixels = mediaArtworkPixels;
const mediaPreviewByteLimit = 262144;
const inlineOriginalByteLimit = 32 << 20;

enum MediaFormat {
  png('image/png'),
  gif('image/gif');

  const MediaFormat(this.mediaType);
  final String mediaType;
}

enum MediaReason {
  unsupported('unsupported'),
  invalidImage('invalid-image'),
  decodeLimit('decode-limit'),
  missingOrCorrupt('missing-or-corrupt'),
  tooLarge('too-large');

  const MediaReason(this.wireName);
  final String wireName;
}

enum MediaLimit { size, frames, aggregate, busy }

enum MediaPlayback { encoded, unconfigured }

enum MediaIntegrity { verified, unavailable, unchecked }

final class MemberMedia implements JsonRecord {
  const MemberMedia({
    required this.member,
    this.format,
    this.width,
    this.height,
    this.frameCount,
    this.reason,
    this.detail,
    this.model,
  });

  final ContentMember member;
  final MediaFormat? format;
  final int? width;
  final int? height;
  final int? frameCount;
  final MediaReason? reason;
  final MediaLimit? detail;
  final Map<String, Object?>? model;

  MemberMedia refuse(MediaReason reason, [MediaLimit? detail]) => MemberMedia(
    member: member,
    format: format,
    width: width,
    height: height,
    frameCount: frameCount,
    reason: reason,
    detail: detail,
  );

  @override
  Map<String, Object?> toJson() => {
    'member': member.toJson(),
    'preview': reason == null ? 'available' : 'unavailable',
    'format': ?format?.name,
    'width': ?width,
    'height': ?height,
    'frameCount': ?frameCount,
    'reason': ?reason?.wireName,
    'detail': ?detail?.name,
    'model': ?model,
  };
}

final class MediaDescription implements JsonRecord {
  const MediaDescription(
    this.artwork,
    this.integrity,
    this.playback,
    this.members,
  );

  final ArtifactSnapshot artwork;
  final MediaIntegrity integrity;
  final MediaPlayback playback;
  final List<MemberMedia> members;

  MediaDescription forEngine(GameEngine? engine) {
    final member = members.firstOrNull;
    final model = member?.model;
    if (engine != GameEngine.godot ||
        model == null ||
        model['status'] != 'ready') {
      return this;
    }
    return MediaDescription(artwork, integrity, playback, [
      MemberMedia(
        member: member!.member,
        reason: member.reason,
        model: {...model, 'warnings': const <Map<String, Object?>>[]},
      ),
    ]);
  }

  @override
  Map<String, Object?> toJson() => {
    'artifactId': artwork.id,
    'integrity': integrity.name,
    'playback': playback.name,
    'members': [for (final member in members) member.toJson()],
  };
}

final class MediaPixels {
  const MediaPixels(this.width, this.height, this.rgba);

  final int width;
  final int height;
  final Uint8List rgba;
}

final class ArtworkFrame {
  const ArtworkFrame(this.member, [this.pixels]);

  final MemberMedia? member;
  final MediaPixels? pixels;
}

final class ArtworkPreview {
  const ArtworkPreview(this.member, [this.bytes]);

  final MemberMedia member;
  final Uint8List? bytes;
}

final class ArtworkOriginal {
  const ArtworkOriginal(this.member, this.bytes);

  final ContentMember member;
  final Uint8List bytes;
}
