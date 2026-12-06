import 'dart:convert';

import 'config_file.dart';

const _server = 'assetweave';
const _serversKey = 'mcpServers';

typedef _Member = ({int key, int start, int end, int? comma});

/// The JSON decoder validates syntax. Scan only keys and value boundaries in
/// the three relevant objects so unselected values stay byte-for-byte intact.
final class JsonConfig implements ConfigDocument {
  JsonConfig._(
    this.source,
    this._root,
    this._servers,
    this._selected,
    this.entry,
  );

  factory JsonConfig(String source) {
    final decoded = jsonDecode(source);
    if (decoded is! Map<String, Object?>) throw invalidConfig;
    final root = _JsonObject(source, _space(source, 0));
    final serversRange = root.members[_serversKey];
    if (serversRange == null) {
      return JsonConfig._(source, root, null, null, null);
    }
    final servers = decoded[_serversKey];
    if (servers is! Map<String, Object?>) throw invalidConfig;
    final object = _JsonObject(source, serversRange.start);
    final selected = servers[_server];
    if (object.members.containsKey(_server) &&
        selected is! Map<String, Object?>) {
      throw invalidConfig;
    }
    final range = object.members[_server];
    return JsonConfig._(
      source,
      root,
      object,
      range == null ? null : _JsonObject(source, range.start),
      selected as Map<String, Object?>?,
    );
  }

  final String source;
  final _JsonObject _root;
  final _JsonObject? _servers;
  final _JsonObject? _selected;
  @override
  final Map<String, Object?>? entry;

  @override
  String register(Map<String, Object?> patch) {
    final candidate = switch ((_servers, _selected)) {
      (_, final selected?) => selected.patch(patch),
      (final servers?, null) => servers.set(_server, patch),
      _ => _root.set(_serversKey, {_server: patch}),
    };
    return JsonConfig(candidate).source;
  }

  @override
  String repair(String command) {
    final candidate = _selected!.set('command', command);
    return JsonConfig(candidate).source;
  }
}

final class _JsonObject {
  _JsonObject(this._source, this._start) {
    var index = _space(_source, _start + 1);
    while (_source.codeUnitAt(index) != 0x7d) {
      final key = index;
      final nameEnd = _endString(_source, index);
      final name = jsonDecode(_source.substring(index, nameEnd)) as String;
      if (members.containsKey(name)) throw invalidConfig;
      _first ??= index;
      final start = _space(_source, _space(_source, nameEnd) + 1);
      final end = _endValue(_source, start);
      final delimiter = _space(_source, end);
      final comma = _source.codeUnitAt(delimiter) == 0x7d ? null : delimiter;
      members[name] = (key: key, start: start, end: end, comma: comma);
      _endOfLast = end;
      if (comma == null) {
        index = delimiter;
        break;
      }
      index = _space(_source, comma + 1);
    }
    _close = index;
  }

  final String _source;
  final int _start;
  final members = <String, _Member>{};
  int? _first;
  int? _endOfLast;
  late final int _close;

  String set(String key, Object? value) {
    final newline = lineEnding(_source);
    final indent = _indentAt(_source, _start) ?? '';
    final nextLine = _source.indexOf('\n', _start);
    final multiline = nextLine >= 0 && nextLine < _close;
    final unit = _indentUnit(_source);
    final memberIndent = _first == null
        ? '$indent$unit'
        : _indentAt(_source, _first!) ?? '$indent$unit';
    if (members[key] case final range?) {
      final formatted = _formatValue(
        value,
        unit,
        memberIndent,
        newline,
        multiline,
      );
      return _source.replaceRange(range.start, range.end, formatted);
    }
    final formatted =
        '${jsonEncode(key)}: ${_formatValue(value, unit, memberIndent, newline, multiline || _emptyRoot)}';
    if (_endOfLast case final last?) {
      final separator = multiline ? '$newline$memberIndent' : ' ';
      return _source.replaceRange(last, last, ',$separator$formatted');
    }
    if (multiline || _emptyRoot) {
      final prefix = '$newline$memberIndent$formatted';
      final suffix = multiline ? '' : '$newline$indent';
      return _source.replaceRange(_start + 1, _start + 1, '$prefix$suffix');
    }
    return _source.replaceRange(_start + 1, _start + 1, formatted);
  }

  String patch(Map<String, Object?> change) {
    final edits = <ConfigEdit>[];
    _Member? lastRetained;
    for (final MapEntry(key: name, value: member) in members.entries) {
      if (!change.containsKey(name) || change[name] != null) {
        lastRetained = member;
      }
    }
    for (final MapEntry(key: name, value: member) in members.entries) {
      final remove = change.containsKey(name) && change[name] == null;
      if (remove) {
        edits.add((start: member.key, end: member.end, text: ''));
      } else if (change[name] case final value?) {
        edits.add((
          start: member.start,
          end: member.end,
          text: jsonEncode(value),
        ));
      }
      if (member.comma case final comma?
          when remove || member == lastRetained) {
        edits.add((start: comma, end: comma + 1, text: ''));
      }
    }
    final missing = [
      for (final MapEntry(key: name, value: value) in change.entries)
        if (value != null && !members.containsKey(name))
          '${jsonEncode(name)}: ${jsonEncode(value)}',
    ];
    if (missing.isNotEmpty) {
      final end = lastRetained?.end ?? _start + 1;
      final nextLine = _source.indexOf('\n', _start);
      final separator = nextLine >= 0 && nextLine < _close
          ? '${lineEnding(_source)}${_indentAt(_source, _first ?? _start) ?? _indentUnit(_source)}'
          : ' ';
      final prefix = lastRetained != null ? ',$separator' : separator;
      edits.add((
        start: end,
        end: end,
        text: '$prefix${missing.join(',$separator')}',
      ));
    }
    return spliceConfig(_source, edits);
  }

  bool get _emptyRoot =>
      members.isEmpty &&
      _space(_source, 0) == _start &&
      _source.length == _close + 1;
}

String _formatValue(
  Object? value,
  String unit,
  String indent,
  String newline,
  bool pretty,
) {
  if (!pretty || value is! Map) return jsonEncode(value);
  return JsonEncoder.withIndent(unit)
      .convert(value)
      .replaceAll('\n', '$newline$indent');
}

String _indentUnit(String text) =>
    RegExp(r'\n([ \t]+)"').firstMatch(text)?.group(1) ?? '  ';

String? _indentAt(String text, int offset) {
  final start = offset == 0 ? 0 : text.lastIndexOf('\n', offset - 1) + 1;
  var end = start;
  while (end < offset &&
      (text.codeUnitAt(end) == 0x20 || text.codeUnitAt(end) == 0x09)) {
    end++;
  }
  return end == offset ? text.substring(start, end) : null;
}

int _space(String text, int index) {
  while (index < text.length) {
    final code = text.codeUnitAt(index);
    if (code != 0x20 && code != 0x09 && code != 0x0d && code != 0x0a) break;
    index++;
  }
  return index;
}

int _endString(String text, int start) {
  var i = start + 1;
  while (true) {
    final code = text.codeUnitAt(i++);
    if (code == 0x22) return i;
    if (code == 0x5c) i++;
  }
}

int _endValue(String text, int start) {
  final first = text.codeUnitAt(start);
  if (first == 0x22) return _endString(text, start);
  if (first == 0x7b || first == 0x5b) {
    var depth = 1;
    var i = start + 1;
    while (depth != 0) {
      switch (text.codeUnitAt(i++)) {
        case 0x22:
          i = _endString(text, i - 1);
        case 0x7b || 0x5b:
          depth++;
        case 0x7d || 0x5d:
          depth--;
      }
    }
    return i;
  }
  var end = start + 1;
  while (true) {
    switch (text.codeUnitAt(end)) {
      case 0x2c || 0x7d || 0x20 || 0x09 || 0x0d || 0x0a:
        return end;
      default:
        end++;
    }
  }
}
