import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

enum Tok { keyword, string, comment, number, variable, function, tag, attr, type }

const Map<Tok, Color> kTokColors = {
  Tok.keyword: Color(0xFFFF79C6),
  Tok.string: Color(0xFFF1FA8C),
  Tok.comment: Color(0xFF7A83A8),
  Tok.number: Color(0xFFBD93F9),
  Tok.variable: Color(0xFF8BE9FD),
  Tok.function: Color(0xFF50FA7B),
  Tok.tag: Color(0xFFFF79C6),
  Tok.attr: Color(0xFF50FA7B),
  Tok.type: Color(0xFFFFB86C),
};

class Lang {
  final String id;
  final String label;
  final List<Tok> kinds;
  final RegExp? re;
  const Lang(this.id, this.label, this.kinds, this.re);
}

String _kw(List<String> w) => r'\b(?:' + w.join('|') + r')\b';
const String _dq = r'"(?:\\.|[^"\\])*"';
const String _sq = r"'(?:\\.|[^'\\])*'";

Lang _make(String id, String label, List<(Tok, String)> rules, {bool ci = false}) {
  final src = rules.map((r) => '(${r.$2})').join('|');
  return Lang(id, label, rules.map((r) => r.$1).toList(), RegExp(src, caseSensitive: !ci));
}

final Map<String, Lang> kLangs = {
  'php': _make('php', 'PHP', [
    (Tok.comment, r'//[^\n]*|#[^\n]*|/\*[\s\S]*?(?:\*/|$)'),
    (Tok.string, '$_dq|$_sq'),
    (Tok.tag, r'<\?php|<\?=|\?>'),
    (Tok.variable, r'\$[A-Za-z_]\w*'),
    (Tok.keyword, _kw(['abstract', 'and', 'array', 'as', 'break', 'case', 'catch', 'class', 'clone', 'const', 'continue', 'declare', 'default', 'do', 'echo', 'else', 'elseif', 'empty', 'enum', 'extends', 'final', 'finally', 'fn', 'for', 'foreach', 'function', 'global', 'if', 'implements', 'include', 'include_once', 'instanceof', 'interface', 'isset', 'list', 'match', 'namespace', 'new', 'null', 'or', 'print', 'private', 'protected', 'public', 'readonly', 'require', 'require_once', 'return', 'static', 'switch', 'throw', 'trait', 'true', 'false', 'try', 'unset', 'use', 'var', 'while', 'yield'])),
    (Tok.function, r'\b[A-Za-z_]\w*(?=\s*\()'),
    (Tok.number, r'\b\d+(?:\.\d+)?\b'),
  ]),
  'js': _make('js', 'JavaScript', [
    (Tok.comment, r'//[^\n]*|/\*[\s\S]*?(?:\*/|$)'),
    (Tok.string, '$_dq|$_sq|`(?:\\\\.|[^`\\\\])*`'),
    (Tok.keyword, _kw(['async', 'await', 'break', 'case', 'catch', 'class', 'const', 'continue', 'default', 'delete', 'do', 'else', 'export', 'extends', 'false', 'finally', 'for', 'from', 'function', 'if', 'import', 'in', 'instanceof', 'let', 'new', 'null', 'of', 'return', 'static', 'super', 'switch', 'this', 'throw', 'true', 'try', 'typeof', 'undefined', 'var', 'void', 'while', 'yield', 'interface', 'type'])),
    (Tok.function, r'\b[A-Za-z_$][\w$]*(?=\s*\()'),
    (Tok.number, r'\b\d+(?:\.\d+)?\b'),
  ]),
  'css': _make('css', 'CSS', [
    (Tok.comment, r'/\*[\s\S]*?(?:\*/|$)'),
    (Tok.string, '$_dq|$_sq'),
    (Tok.tag, r'@[\w-]+'),
    (Tok.variable, r'--[\w-]+'),
    (Tok.number, r'#[0-9a-fA-F]{3,8}\b|-?\b\d+(?:\.\d+)?(?:px|em|rem|%|vh|vw|s|ms|deg)?'),
    (Tok.attr, r'[\w-]+(?=\s*:)'),
    (Tok.function, r'[\w-]+(?=\()'),
    (Tok.type, r'[.#][\w-]+'),
  ]),
  'html': _make('html', 'HTML', [
    (Tok.comment, r'<!--[\s\S]*?(?:-->|$)'),
    (Tok.string, r'"[^"]*"|' "'[^']*'"),
    (Tok.tag, r'</?[A-Za-z!][\w:-]*|/?>'),
    (Tok.attr, r'[A-Za-z_:@][\w:.-]*(?=\s*=)'),
  ]),
  'json': _make('json', 'JSON', [
    (Tok.attr, r'"(?:\\.|[^"\\])*"(?=\s*:)'),
    (Tok.string, _dq),
    (Tok.keyword, r'\b(?:true|false|null)\b'),
    (Tok.number, r'-?\b\d+(?:\.\d+)?(?:[eE][+-]?\d+)?\b'),
  ]),
  'sql': _make('sql', 'SQL', [
    (Tok.comment, r'--[^\n]*|/\*[\s\S]*?(?:\*/|$)'),
    (Tok.string, r"'(?:''|[^'])*'"),
    (Tok.keyword, _kw(['select', 'from', 'where', 'and', 'or', 'not', 'null', 'insert', 'into', 'values', 'update', 'set', 'delete', 'create', 'table', 'alter', 'drop', 'index', 'primary', 'key', 'foreign', 'references', 'join', 'inner', 'left', 'right', 'outer', 'on', 'as', 'order', 'by', 'group', 'having', 'limit', 'offset', 'distinct', 'union', 'default', 'auto_increment', 'engine', 'if', 'exists', 'like', 'in', 'is', 'between', 'case', 'when', 'then', 'else', 'end', 'int', 'varchar', 'text', 'datetime', 'timestamp', 'unique', 'database', 'use'])),
    (Tok.function, r'\b[A-Za-z_]\w*(?=\s*\()'),
    (Tok.number, r'\b\d+(?:\.\d+)?\b'),
  ], ci: true),
  'conf': _make('conf', 'Config', [
    (Tok.comment, r'#[^\n]*|;[^\n]*'),
    (Tok.string, '$_dq|$_sq'),
    (Tok.variable, r'\$\{?\w+\}?'),
    (Tok.attr, r'(?:^|(?<=\n))[ \t]*[\w.-]+(?=\s*[=:])'),
    (Tok.number, r'\b\d+(?:\.\d+)?\b'),
  ]),
  'plain': const Lang('plain', 'Plain text', [], null),
};

Lang langForExt(String ext) {
  switch (ext.toLowerCase()) {
    case 'php':
    case 'phtml':
      return kLangs['php']!;
    case 'js':
    case 'mjs':
    case 'ts':
    case 'tsx':
    case 'jsx':
    case 'vue':
      return kLangs['js']!;
    case 'css':
      return kLangs['css']!;
    case 'html':
    case 'htm':
    case 'xml':
    case 'svg':
    case 'tpl':
    case 'twig':
    case 'rss':
      return kLangs['html']!;
    case 'json':
      return kLangs['json']!;
    case 'sql':
      return kLangs['sql']!;
    case 'sh':
    case 'yml':
    case 'yaml':
    case 'env':
    case 'ini':
    case 'conf':
    case 'cfg':
    case 'htaccess':
    case 'toml':
    case 'gitignore':
      return kLangs['conf']!;
    default:
      return kLangs['plain']!;
  }
}

class CodeController extends TextEditingController {
  Lang lang = kLangs['plain']!;
  static const int maxHighlight = 300000;

  CodeController({super.text});

  void setLang(Lang l) {
    lang = l;
    notifyListeners();
  }

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    final t = text;
    final re = lang.re;
    if (re == null || t.length > maxHighlight) return TextSpan(style: style, text: t);
    final spans = <TextSpan>[];
    var last = 0;
    for (final m in re.allMatches(t)) {
      if (m.end == m.start) continue;
      if (m.start > last) spans.add(TextSpan(text: t.substring(last, m.start)));
      Tok? kind;
      for (var i = 0; i < lang.kinds.length; i++) {
        if (m.group(i + 1) != null) {
          kind = lang.kinds[i];
          break;
        }
      }
      spans.add(TextSpan(
        text: m.group(0),
        style: TextStyle(
          color: kind == null ? null : kTokColors[kind],
          fontStyle: kind == Tok.comment ? FontStyle.italic : null,
        ),
      ));
      last = m.end;
    }
    if (last < t.length) spans.add(TextSpan(text: t.substring(last)));
    return TextSpan(style: style, children: spans);
  }
}

/// Keeps the indentation of the previous line when Enter is pressed (and adds 4 spaces after an opening bracket).
class AutoIndentFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final nt = newValue.text;
    if (nt.length != oldValue.text.length + 1) return newValue;
    final pos = newValue.selection.baseOffset;
    if (pos <= 0 || pos > nt.length || nt[pos - 1] != '\n') return newValue;
    final prevEnd = pos - 1;
    final ls = prevEnd == 0 ? 0 : nt.lastIndexOf('\n', prevEnd - 1) + 1;
    final line = nt.substring(ls, prevEnd);
    final indent = RegExp(r'^[ \t]*').firstMatch(line)?.group(0) ?? '';
    final trimmed = line.trimRight();
    final extra = (trimmed.endsWith('{') || trimmed.endsWith('(') || trimmed.endsWith('[')) ? '    ' : '';
    final add = indent + extra;
    if (add.isEmpty) return newValue;
    return TextEditingValue(
      text: nt.substring(0, pos) + add + nt.substring(pos),
      selection: TextSelection.collapsed(offset: pos + add.length),
    );
  }
}
