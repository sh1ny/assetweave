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

typedef _Edit = ({int start, int end, String text});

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
  String register(Map<String, Object?> value) {
    if (_syntax case [final parent] when _equals(parent.path, _servers)) {
      return _checked(_replaceInlineMember(parent.value!, value));
    }
    if (_syntax.isEmpty) {
      final newline = lineEnding(source);
      final gap = source.isEmpty
          ? ''
          : source.endsWith('\n')
          ? newline
          : '$newline$newline';
      return _checked('$source$gap${_table(value, newline)}$newline');
    }
    final first = _syntax.first;
    final existing = first.value;
    if (_equals(first.path, _server) && existing != null) {
      return _checked(
        source.replaceRange(existing.start, existing.stop, _inline(value)),
      );
    }
    final replacement = switch (first.value) {
      null => _table(value, lineEnding(source)),
      _ =>
        '${_server.skip(first.section.length).join('.')} = ${_inline(value)}',
    };
    return _checked(
      _splice([
        (start: first.token.start, end: first.token.stop, text: replacement),
        for (final expression in _syntax.skip(1))
          (start: expression.token.start, end: expression.token.stop, text: ''),
      ]),
    );
  }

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

  String _replaceInlineMember(
    Token<TomlValue> token,
    Map<String, Object?> value,
  ) {
    final entries = _inlinePairs(token).toList();
    final owned = [
      for (var i = 0; i < entries.length; i++)
        if (_parts(entries[i].pair.value.key).first == _server.last) i,
    ];
    final replacement = '${_server.last} = ${_inline(value)}';
    if (owned.isEmpty) {
      if (entries.isEmpty) {
        return source.replaceRange(
          token.start + 1,
          token.start + 1,
          replacement,
        );
      }
      final last = entries.last.pair.stop;
      return source.replaceRange(last, last, ', $replacement');
    }
    final removed = owned.skip(1).toSet();
    var lastRetained = entries.length - 1;
    while (removed.contains(lastRetained)) {
      lastRetained--;
    }
    final edits = <_Edit>[];
    for (var i = 0; i < entries.length; i++) {
      final entry = entries[i];
      final remove = removed.contains(i);
      if (i == owned.first || remove) {
        edits.add((
          start: entry.pair.start,
          end: entry.pair.stop,
          text: remove ? '' : replacement,
        ));
      }
      final comma = entry.comma;
      if (comma != null &&
          (remove || i == lastRetained && i != entries.length - 1)) {
        edits.add((start: comma, end: comma + 1, text: ''));
      }
    }
    return _splice(edits);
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

  String _splice(List<_Edit> edits) {
    final output = StringBuffer();
    var offset = 0;
    for (final edit in edits) {
      output.write(source.substring(offset, edit.start));
      output.write(edit.text);
      offset = edit.end;
    }
    output.write(source.substring(offset));
    return output.toString();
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

String _inline(Map<String, Object?> value) =>
    '{ ${[for (final field in value.entries) '${field.key} = ${_literal(field.value)}'].join(', ')} }';

String _literal(Object? value) =>
    jsonEncode(value).replaceAll('\u007f', r'\u007F');
