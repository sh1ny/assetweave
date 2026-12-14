import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'canonical_json.dart';

const manifestLimit = 384 * 1024;
const memberLimit = 32 * 1024 * 1024;
const captureByteLimit = 128 * 1024 * 1024;
const memberCountLimit = 128;

const contentIdPattern = r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$';
final _id = RegExp(contentIdPattern);
final _digest = RegExp(r'^[0-9a-f]{64}$');

bool isContentId(String id) => id.length == 36 && _id.hasMatch(id);

String memberName(int ordinal) {
  if (ordinal < 0 || ordinal >= memberCountLimit) throw _invalid;
  return '${ordinal.toString().padLeft(4, '0')}.bin';
}

const _invalid = FormatException('Invalid content manifest');

final class ContentMember {
  const ContentMember({
    required this.ordinal,
    required this.sourceName,
    required this.byteCount,
    required this.sha256,
    this.mediaType,
  });

  final int ordinal;
  String get storedName => memberName(ordinal);
  final String sourceName;
  final int byteCount;
  final String sha256;
  final String? mediaType;

  static ContentMember _parse(Object? input, int index) {
    if (input is! Map<String, Object?>) throw _invalid;
    if (input
        case {
          'ordinal': final int ordinal,
          'storedName': final String stored,
          'sourceName': final String source,
          'byteCount': final int count,
          'sha256': final String digest,
        }
        when ordinal == index && stored == memberName(index)) {
      final type = input['mediaType'];
      if (type is String ? input.length != 6 : input.length != 5) {
        throw _invalid;
      }
      return ContentMember(
        ordinal: ordinal,
        sourceName: source,
        byteCount: count,
        sha256: digest,
        mediaType: type as String?,
      );
    }
    throw _invalid;
  }

  Map<String, Object?> toJson() => {
    'ordinal': ordinal,
    'storedName': storedName,
    'sourceName': sourceName,
    'byteCount': byteCount,
    'sha256': sha256,
    'mediaType': ?mediaType,
  };
}

final class ContentManifest {
  ContentManifest._(
    this.artifactId,
    this.operationId,
    this.fingerprint,
    this.metadata,
    this.members,
  );

  final String artifactId;
  final String operationId;
  final String fingerprint;
  final Map<String, Object?> metadata;
  final List<ContentMember> members;

  static Uint8List encode({
    required String artifactId,
    required String operationId,
    required Map<String, Object?> metadata,
    required List<ContentMember> members,
  }) {
    final body = _descriptorBody(operationId, metadata, members);
    final fingerprint = _fingerprint(body);
    final bytes = utf8.encode(
      canonicalContentJson({
        ...body,
        'artifactId': artifactId,
        'fingerprint': fingerprint,
      }),
    );
    if (bytes.length > manifestLimit) throw _invalid;
    return bytes;
  }

  static String fingerprintOf({
    required String operationId,
    required Map<String, Object?> metadata,
    required List<ContentMember> members,
  }) => _fingerprint(_descriptorBody(operationId, metadata, members));

  static ContentManifest decode(Uint8List bytes, String expectedId) {
    final document = decodeContentJson(utf8.decode(bytes));
    if (document
        case {
          'schema': 1 && int _,
          'artifactId': final String id,
          'operationId': final String operation,
          'fingerprint': final String fingerprint,
          'metadata': final Map<String, Object?> metadata,
          'members': final List<Object?> entries,
        }
        when document is Map<String, Object?> &&
            document.length == 6 &&
            id == expectedId &&
            isContentId(operation) &&
            _digest.hasMatch(fingerprint) &&
            entries.length <= memberCountLimit) {
      final members = [
        for (var i = 0; i < entries.length; i++)
          ContentMember._parse(entries[i], i),
      ];
      _checkMembers(members);
      // Canonicalize the validated wire values, not a reconstruction that
      // might drop an unknown or differently typed field.
      document.remove('artifactId');
      document.remove('fingerprint');
      if (_fingerprint(document) != fingerprint) throw _invalid;
      return ContentManifest._(
        id,
        operation,
        fingerprint,
        Map.unmodifiable(metadata),
        List.unmodifiable(members),
      );
    }
    throw _invalid;
  }
}

Map<String, Object?> _descriptorBody(
  String operationId,
  Map<String, Object?> metadata,
  List<ContentMember> members,
) {
  _checkMembers(members);
  return {
    'schema': 1,
    'operationId': operationId,
    'metadata': metadata,
    'members': [for (final member in members) member.toJson()],
  };
}

String _fingerprint(Map<String, Object?> body) =>
    sha256.convert(utf8.encode(canonicalContentJson(body))).toString();

void _checkMembers(List<ContentMember> members) {
  if (members.isEmpty || members.length > memberCountLimit) throw _invalid;
  var total = 0;
  for (var i = 0; i < members.length; i++) {
    final member = members[i];
    if (member.ordinal != i ||
        member.byteCount < 0 ||
        member.byteCount > memberLimit ||
        member.sourceName.isEmpty ||
        member.mediaType?.isEmpty == true ||
        !_digest.hasMatch(member.sha256)) {
      throw _invalid;
    }
    total += member.byteCount;
    if (total > captureByteLimit) throw _invalid;
  }
}
