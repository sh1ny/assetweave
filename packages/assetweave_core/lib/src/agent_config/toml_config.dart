import 'dart:convert';

import 'package:petitparser/petitparser.dart';
import 'package:toml/toml.dart';

import 'config_file.dart';

const _server = ['mcp_servers', 'assetweave'];
const _servers = ['mcp_servers'];
final _expressions = TomlExpression.parser
    .token()
    .plusSeparated(tomlNewline)
    .end();
final _pairToken = TomlKeyValuePair.parser.token();
final _tableToken = TomlTable.parser.token();
final _valueToken = (
  TomlKey.parser.skip(after: tomlWhitespace & char('=') & tomlWhitespace),
  TomlValue.parser.token(),
).toSequenceParser();

final class TomlConfig implements ConfigDocument {
  TomlConfig._(this.source, this._syntax, this.entry);

  factory TomlConfig(String source) {
    final parsed = _expressions.parse(source);
    if (parsed is Failure) throw invalidConfig;
    final builder = TomlMapBuilder();
    final syntax = <_Expression>[];
    var section = const <String>[];
    for (final token in parsed.value.elements) {
      switch (token.value) {
        case final TomlTable table:
          builder.visitExpression(table);
          section = _parts(table.name);
          if (_startsWith(section, _server)) {
            final start = _space(source, token.start);
            syntax.add(
              _Expression(
                section,
                const [],
                _tableToken.parse(source, start: start).value,
                null,
              ),
            );
          }
        case final TomlKeyValuePair pair:
          builder.visitExpression(pair);
          final name = [...section, ..._parts(pair.key)];
          if (_startsWith(name, _server) || _startsWith(_server, name)) {
            final start = _space(source, token.start);
            final span = _pairToken.parse(source, start: start).value;
            final value = _valueToken.parse(source, start: start).value.$2;
            syntax.add(_Expression(name, section, span, value));
          }
        case null:
          break;
      }
    }
    final servers = builder.build()[_servers.single];
    if (servers == null) return TomlConfig._(source, syntax, null);
    if (servers is! Map<String, Object?>) throw invalidConfig;
    final selected = servers[_server.last];
    if (selected == null) return TomlConfig._(source, syntax, null);
    if (selected is! Map<String, Object?>) throw invalidConfig;
    return TomlConfig._(source, syntax, selected);
  }

  final String source;
  final List<_Expression> _syntax;
  @override
  final Map<String, Object?>? entry;

  @override
  String register(Map<String, Object?> patch) {
    final edits = <ConfigEdit>[];
    final pending = Map.of(patch);
    _Expression? anchor;
    for (final expression in _syntax) {
      final path = expression.path;
      final value = expression.value;
      if (value != null && _startsWith(_server, path)) {
        _editInlineSelection(
          value,
          _server.skip(path.length).toList(),
          patch,
          edits,
        );
        return _checked(spliceConfig(source, edits));
      }
      if (path.length == _server.length) {
        anchor = expression; // Explicit AssetWeave table (including empty).
        continue;
      }
      if (value != null && expression.section.length < _server.length) {
        anchor ??= expression; // The entry uses dotted keys, not a header.
      }
      final field = path[_server.length];
      if (!patch.containsKey(field)) continue;
      final next = patch[field];
      if (next != null && value != null && path.length == _server.length + 1) {
        pending.remove(field);
        edits.add((start: value.start, end: value.stop, text: _literal(next)));
      } else {
        edits.add((
          start: expression.token.start,
          end: expression.token.stop,
          text: '',
        ));
      }
    }

    pending.removeWhere((_, value) => value == null);
    if (pending.isNotEmpty) {
      edits.add(_insertFields(anchor, pending));
    }
    return _checked(spliceConfig(source, edits));
  }

  ConfigEdit _insertFields(_Expression? anchor, Map<String, Object?> fields) {
    final newline = lineEnding(source);
    if (anchor == null) {
      final offset = _syntax.isEmpty
          ? source.length
          : _lineStart(_syntax.first.token.start);
      final gap = offset == 0 || source.codeUnitAt(offset - 1) == 0x0a
          ? ''
          : newline;
      return (
        start: offset,
        end: offset,
        text: '$gap${_table(fields, newline)}$newline',
      );
    }
    final header = anchor.value == null;
    final prefix = header
        ? ''
        : '${_server.skip(anchor.section.length).join('.')}.';
    final block = StringBuffer();
    final newlineAfter = header ? source.indexOf('\n', anchor.token.stop) : -1;
    final offset = header
        ? (newlineAfter < 0 ? source.length : newlineAfter + 1)
        : _lineStart(anchor.token.start);
    if (header && newlineAfter < 0) block.write(newline);
    for (final field in fields.entries) {
      block.write('$prefix${field.key} = ${_literal(field.value)}$newline');
    }
    return (start: offset, end: offset, text: block.toString());
  }

  int _lineStart(int position) =>
      position == 0 ? 0 : source.lastIndexOf('\n', position - 1) + 1;

  @override
  String repair(String command) {
    const path = [..._server, 'command'];
    for (final expression in _syntax) {
      final value = expression.value;
      if (value == null || !_startsWith(path, expression.path)) continue;
      final token = _valueAt(value, expression.path, path);
      if (token != null) {
        return _checked(
          source.replaceRange(token.start, token.stop, _literal(command)),
        );
      }
    }
    throw invalidConfig;
  }

  Token<TomlValue>? _valueAt(
    Token<TomlValue> token,
    List<String> context,
    List<String> target,
  ) {
    if (_equals(context, target)) return token;
    if (token.value is! TomlInlineTable) return null;
    for (final entry in _inlinePairs(token)) {
      final path = [...context, ..._parts(entry.pair.value.key)];
      if (!_startsWith(target, path)) continue;
      final nested = _valueToken
          .parse(source, start: entry.pair.start)
          .value
          .$2;
      final value = _valueAt(nested, path, target);
      if (value != null) return value;
    }
    return null;
  }

  void _editInlineSelection(
    Token<TomlValue> token,
    List<String> prefix,
    Map<String, Object?> patch,
    List<ConfigEdit> edits,
  ) {
    final pending = Map.of(patch);
    int? lastEnd;
    int? lastComma;
    for (final (pair: pair, comma: comma) in _inlinePairs(token)) {
      final path = _parts(pair.value.key);
      if (prefix.isNotEmpty && _equals(path, prefix)) {
        final nested = _valueToken.parse(source, start: pair.start).value.$2;
        _editInlineSelection(nested, const [], patch, edits);
        return;
      }
      if (_startsWith(path, prefix)) {
        final key = path[prefix.length];
        if (patch.containsKey(key)) {
          final next = patch[key];
          if (next != null && path.length == prefix.length + 1) {
            final value = _valueToken.parse(source, start: pair.start).value.$2;
            edits.add((
              start: value.start,
              end: value.stop,
              text: _literal(next),
            ));
            pending.remove(key);
          } else {
            edits.add((start: pair.start, end: pair.stop, text: ''));
            if (comma != null) {
              edits.add((start: comma, end: comma + 1, text: ''));
            }
            continue;
          }
        }
      }
      lastEnd = pair.stop;
      lastComma = comma;
    }

    pending.removeWhere((_, value) => value == null);
    if (lastComma != null) {
      edits.add((start: lastComma, end: lastComma + 1, text: ''));
    }
    if (pending.isEmpty) return;
    final offset = lastEnd ?? token.start + 1;
    final separator = lastEnd == null ? '' : ', ';
    final path = prefix.isEmpty ? '' : '${prefix.join('.')}.';
    final added = [
      for (final field in pending.entries)
        '$path${field.key} = ${_literal(field.value)}',
    ].join(', ');
    edits.add((start: offset, end: offset, text: '$separator$added'));
  }

  Iterable<({Token<TomlKeyValuePair> pair, int? comma})> _inlinePairs(
    Token<TomlValue> value,
  ) sync* {
    var offset = value.start + 1;
    while (true) {
      offset = tomlWhitespaceCommentNewline
          .parse(source, start: offset)
          .position;
      if (offset >= value.stop - 1) return;
      final pair = _pairToken.parse(source, start: offset).value;
      offset = tomlWhitespaceCommentNewline
          .parse(source, start: pair.stop)
          .position;
      final comma = source.codeUnitAt(offset) == 0x2c ? offset++ : null;
      yield (pair: pair, comma: comma);
      if (comma == null) return;
    }
  }

  static String _checked(String candidate) => TomlConfig(candidate).source;
}

final class _Expression {
  const _Expression(this.path, this.section, this.token, this.value);
  final List<String> path;
  final List<String> section;
  final Token<TomlExpression> token;
  final Token<TomlValue>? value;
}

List<String> _parts(TomlKey key) => [for (final part in key.parts) part.name];

bool _startsWith(List<String> value, List<String> prefix) {
  if (value.length < prefix.length) return false;
  for (var i = 0; i < prefix.length; i++) {
    if (value[i] != prefix[i]) return false;
  }
  return true;
}

bool _equals(List<String> a, List<String> b) =>
    a.length == b.length && _startsWith(a, b);

int _space(String text, int start) =>
    tomlWhitespace.parse(text, start: start).position;

String _table(Map<String, Object?> value, String newline) => [
  '[${_server.join('.')}]',
  for (final field in value.entries) '${field.key} = ${_literal(field.value)}',
].join(newline);

String _literal(Object? value) =>
    jsonEncode(value).replaceAll('\u007f', r'\u007F');
