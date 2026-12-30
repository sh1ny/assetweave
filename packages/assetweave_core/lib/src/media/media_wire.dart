import 'dart:convert';

import '../asset_weave.dart';
import '../errors.dart';
import '../projects.dart';
import 'media_types.dart';

const originalMediaTool = 'media_original';
const describeMediaTool = 'media_describe';

const mediaDescriptionSchema = {
  'type': 'object',
  'properties': {
    'members': {
      'type': 'array',
      'items': {
        'type': 'object',
        'properties': {
          'model': {
            'type': 'object',
            'required': ['format', 'status'],
            'additionalProperties': false,
            'properties': {
              'format': {
                'enum': ['glb', 'gltf', 'fbx', 'blend'],
              },
              'status': {
                'enum': [
                  'ready',
                  'unreadable',
                  'limit',
                  'timeout',
                  'unsupported',
                ],
              },
              'facts': {
                'type': 'object',
                'properties': {
                  'triangles': _count,
                  'vertices': _count,
                  'bones': _count,
                  'skins': _count,
                  'morphTargets': _count,
                  'maxInfluences': _count,
                  'verticesOverFour': _count,
                  'restPose': {'type': 'boolean'},
                  'sizeMetres': {
                    'type': ['object', 'null'],
                  },
                  'meshes': _rows,
                  'textures': _rows,
                  'clips': _rows,
                  'materials': {
                    'type': 'array',
                    'items': {'type': 'string'},
                  },
                  'names': {'type': 'object'},
                  'extensions': _rows,
                },
              },
              'warnings': _rows,
              'limit': {
                'type': 'object',
                'required': ['metric', 'observed', 'maximum'],
                'properties': {
                  'metric': {'type': 'string'},
                  'observed': {'type': 'integer'},
                  'maximum': {'type': 'integer'},
                },
              },
            },
          },
        },
      },
    },
  },
};
const _count = {
  'type': ['integer', 'null'],
};
const _rows = {
  'type': 'array',
  'items': {'type': 'object'},
};
const _originalLabel = 'Exact original bytes; not a display preview.';
const _previewLabel =
    'Bounded verified display preview; not a substitute for the exact original resource.';
const _originalType = 'application/octet-stream';
const _template = 'assetweave://artifacts/{artifactId}/members/{ordinal}';

enum MediaVariant {
  original,
  preview;

  String get template => '$_template/$name';
}

final _resource = RegExp(
  r'^assetweave://artifacts/([a-fA-F0-9-]+)/members/(0|[1-9][0-9]{0,2})/(original|preview)$',
);

final class MediaAddress {
  const MediaAddress(this.artifactId, this.ordinal);

  static (MediaAddress, MediaVariant) parse(String? uri) {
    final match = uri == null ? null : _resource.firstMatch(uri);
    if (match != null && match.end == uri!.length && isProjectId(match[1]!)) {
      final ordinal = int.parse(match[2]!);
      if (ordinal <= 127) {
        return (
          MediaAddress(match[1]!, ordinal),
          MediaVariant.values.byName(match[3]!),
        );
      }
    }
    throw const AssetWeaveError(
      AssetWeaveErrorCode.invalidRequest,
      'Use an opaque UUID and member ordinal 0..127.',
    );
  }

  final String artifactId;
  final int ordinal;

  String uri(MediaVariant variant) =>
      'assetweave://artifacts/$artifactId/members/$ordinal/${variant.name}';

  Future<MediaWirePayload> read(AssetWeave core, MediaVariant variant) async {
    final originalUri = uri(MediaVariant.original);
    if (variant == MediaVariant.original) {
      final result = await core.readMediaOriginal(artifactId, ordinal);
      return MediaWirePayload(
        {
          'label': _originalLabel,
          'artifactId': artifactId,
          'ordinal': ordinal,
          'sha256': result.member.sha256,
          'byteCount': result.member.byteCount,
          'encoding': 'base64',
          'resourceUri': originalUri,
        },
        base64.encode(result.bytes),
        _originalType,
      );
    }
    final result = await core.readMediaPreview(artifactId, ordinal);
    final member = result.member;
    if (result.bytes case final bytes?) {
      final type = member.format!.mediaType;
      return MediaWirePayload(
        {
          'status': 'available',
          'label': _previewLabel,
          'mimeType': type,
          'originalUri': originalUri,
        },
        base64.encode(bytes),
        type,
      );
    }
    return MediaWirePayload({
      'status': 'unavailable',
      'label': _previewLabel,
      'reason': member.reason == MediaReason.tooLarge
          ? 'Verified preview exceeds the $mediaPreviewByteLimit-byte MCP display limit; use the exact original resource.'
          : member.reason!.wireName,
      'detail': ?member.detail?.name,
      'originalUri': originalUri,
    });
  }
}

final class MediaWirePayload {
  const MediaWirePayload(this.metadata, [this.base64Data, this.mediaType]);

  final Map<String, Object?> metadata;
  final String? base64Data;
  final String? mediaType;

  Map<String, Object?> toJson() => {...metadata, 'dataBase64': ?base64Data};
}

Map<String, Object?> mediaDescriptionData(MediaDescription description) => {
  'artifactId': description.artwork.id,
  'integrity': description.integrity.name,
  'playback': description.playback.name,
  'members': [
    for (final member in description.members)
      _describeMember(description.artwork.id, member),
  ],
};

Map<String, Object?> _describeMember(String artifactId, MemberMedia member) {
  final address = MediaAddress(artifactId, member.member.ordinal);
  return {
    ...member.toJson(),
    'originalUri': address.uri(MediaVariant.original),
    'previewUri': address.uri(MediaVariant.preview),
  };
}
