import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'errors.dart';
import 'inputs.dart';

const _defaultLimit = 20;
const _minLimit = 1;
const _maxLimit = 50;
const _maxCursorLength = 65536;
const _invalidCursor = AssetWeaveError(
  AssetWeaveErrorCode.invalidRequest,
  'Invalid continuation cursor.',
);
const _invalidCursorField = AssetWeaveError(
  AssetWeaveErrorCode.invalidRequest,
  'Invalid continuation cursor.',
  issues: [ValidationIssue('cursor', 'Expected a continuation cursor.')],
);

const pageInputSchema = OperationInput({
  'limit': {
    'type': 'integer',
    'minimum': _minLimit,
    'maximum': _maxLimit,
    'default': _defaultLimit,
  },
  'cursor': {'type': 'string', 'minLength': 1, 'maxLength': _maxCursorLength},
});

final class PageInput {
  factory PageInput({int limit = _defaultLimit, String? cursor}) {
    if (limit < _minLimit || limit > _maxLimit) {
      throw AssetWeaveError.invalidField(
        'limit',
        'Expected an integer from 1 to 50.',
      );
    }
    if (cursor != null &&
        (cursor.isEmpty || cursor.length > _maxCursorLength)) {
      throw _invalidCursorField;
    }
    return PageInput._(limit, cursor);
  }

  factory PageInput.fromJson(Map<String, Object?> input) {
    rejectUnknownFields(input, pageInputSchema.properties.keys);
    final limit = readOptionalField<int>(
      input,
      'limit',
      'Expected an integer from 1 to 50.',
    );
    final cursor = input['cursor'];
    if (input.containsKey('cursor') && cursor is! String) {
      throw _invalidCursorField;
    }
    return PageInput(limit: limit ?? _defaultLimit, cursor: cursor as String?);
  }

  const PageInput._(this.limit, this.cursor);

  static const defaults = PageInput._(_defaultLimit, null);

  final int limit;
  final String? cursor;
}

abstract interface class JsonRecord {
  Map<String, Object?> toJson();
}

final class QueryPage<T extends JsonRecord> {
  const QueryPage._(this.items, this.nextCursor, this.watermark);

  const QueryPage.empty({required this.watermark})
    : items = const [],
      nextCursor = null;

  final List<T> items;
  final String? nextCursor;
  final int watermark;

  Map<String, Object?> toJson() => {
    'items': [for (final item in items) item.toJson()],
    'nextCursor': nextCursor,
    'watermark': watermark,
  };
}

final _urlAlphabet = RegExp(r'^[A-Za-z0-9_-]+$');

/// The cursor marks a query position, not a catalog snapshot. Writes never
/// invalidate it and the library stores no signing key.
final class KeysetCursor<K extends Object> {
  KeysetCursor(
    this._queryIdentity,
    this._input, {
    required this._decodeKey,
    required this._encodeKey,
  });

  final String _queryIdentity;
  final PageInput _input;
  final K? Function(Object?) _decodeKey;
  final List<Object> Function(K) _encodeKey;
  late final String _queryHash = sha256
      .convert(utf8.encode(_queryIdentity))
      .toString();

  int get fetchCount => _input.limit + 1;

  K? decode() {
    final token = _input.cursor;
    if (token == null) return null;
    if (!_urlAlphabet.hasMatch(token)) throw _invalidCursor;
    try {
      final Object? decoded = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(token))),
      );
      if (decoded
          case {'k': final data, 'l': int limit, 'q': String hash, 'v': 2}
          when hash == _queryHash && limit == _input.limit) {
        final key = _decodeKey(data);
        // Re-encoding also rejects unknown or duplicate fields, noncanonical
        // numbers, and alternate encodings of the same key.
        if (key != null && _encode(key) == token) return key;
      }
    } on FormatException {
      throw _invalidCursor;
    }
    throw _invalidCursor;
  }

  QueryPage<T> page<R, T extends JsonRecord>(
    List<R> rows,
    int watermark,
    T Function(R) read,
    K Function(T) keyOf,
  ) {
    final limit = _input.limit;
    final items = List<T>.unmodifiable(rows.take(limit).map(read));
    final next = rows.length > limit ? _encode(keyOf(items.last)) : null;
    return QueryPage<T>._(items, next, watermark);
  }

  String _encode(K key) {
    // These are the RFC 8785 property order and JSON types for v2 cursors.
    final data = jsonEncode({
      'k': _encodeKey(key),
      'l': _input.limit,
      'q': _queryHash,
      'v': 2,
    });
    final encoded = base64Url.encode(utf8.encode(data));
    final padding = encoded.indexOf('=');
    return padding < 0 ? encoded : encoded.substring(0, padding);
  }
}
