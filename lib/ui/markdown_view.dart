import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'theme.dart';

/// A small Markdown renderer: headings, bold, italic, code, links, lists, task lists, quotes, tables and code blocks.
class MarkdownView extends StatelessWidget {
  final String text;
  const MarkdownView({super.key, required this.text});

  static final RegExp _fence = RegExp(r'^\s*(```|~~~)');
  static final RegExp _heading = RegExp(r'^(#{1,6})\s+(.*?)\s*#*\s*$');
  static final RegExp _hr = RegExp(r'^\s*([-*_])(\s*\1){2,}\s*$');
  static final RegExp _item = RegExp(r'^(\s*)([-*+]|\d+[.)])\s+(.*)$');
  static final RegExp _tableSep = RegExp(r'^\s*\|?\s*:?-{2,}:?\s*(\|\s*:?-{2,}:?\s*)*\|?\s*$');
  static final RegExp _inline = RegExp(
    r'(`[^`]+`)|(\*\*[^*]+\*\*|__[^_]+__)|(~~[^~]+~~)|(\*[^*\n]+\*|(?<![\w])_[^_\n]+_(?![\w]))|(!?\[[^\]]*\]\([^)]*\))|(<https?://[^>]+>)',
  );

  List<InlineSpan> _spans(BuildContext context, String s, TextStyle base) {
    final out = <InlineSpan>[];
    var last = 0;
    for (final m in _inline.allMatches(s)) {
      if (m.start > last) out.add(TextSpan(text: s.substring(last, m.start), style: base));
      final t = m.group(0)!;
      if (m.group(1) != null) {
        out.add(TextSpan(
          text: t.substring(1, t.length - 1),
          style: base.copyWith(fontFamily: 'JetBrainsMono', fontSize: (base.fontSize ?? 15) - 1.5, backgroundColor: context.soft2),
        ));
      } else if (m.group(2) != null) {
        out.addAll(_spans(context, t.substring(2, t.length - 2), base.copyWith(fontWeight: FontWeight.w600)));
      } else if (m.group(3) != null) {
        out.addAll(_spans(context, t.substring(2, t.length - 2), base.copyWith(decoration: TextDecoration.lineThrough)));
      } else if (m.group(4) != null) {
        out.addAll(_spans(context, t.substring(1, t.length - 1), base.copyWith(fontStyle: FontStyle.italic)));
      } else if (m.group(5) != null) {
        final isImg = t.startsWith('!');
        final close = t.indexOf('](');
        final label = t.substring(isImg ? 2 : 1, close);
        final url = t.substring(close + 2, t.length - 1);
        if (isImg) {
          out.add(TextSpan(text: '[image: ${label.isEmpty ? url : label}]', style: base.copyWith(color: context.muted, fontStyle: FontStyle.italic)));
        } else {
          out.add(TextSpan(
            text: label.isEmpty ? url : label,
            style: base.copyWith(color: context.accent, decoration: TextDecoration.underline),
            recognizer: TapGestureRecognizer()
              ..onTap = () {
                Clipboard.setData(ClipboardData(text: url));
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Link copied: $url'), behavior: SnackBarBehavior.floating));
              },
          ));
        }
      } else if (m.group(6) != null) {
        final url = t.substring(1, t.length - 1);
        out.add(TextSpan(text: url, style: base.copyWith(color: context.accent, decoration: TextDecoration.underline)));
      }
      last = m.end;
    }
    if (last < s.length) out.add(TextSpan(text: s.substring(last), style: base));
    return out;
  }

  Widget _para(BuildContext context, String s, TextStyle base, {EdgeInsets pad = const EdgeInsets.only(bottom: 10)}) {
    return Padding(padding: pad, child: Text.rich(TextSpan(children: _spans(context, s, base)), style: base));
  }

  List<String> _cells(String line) {
    var l = line.trim();
    if (l.startsWith('|')) l = l.substring(1);
    if (l.endsWith('|')) l = l.substring(0, l.length - 1);
    return l.split('|').map((c) => c.trim()).toList();
  }

  @override
  Widget build(BuildContext context) {
    final base = TextStyle(fontSize: 15, height: 1.5, color: Theme.of(context).textTheme.bodyMedium?.color);
    final lines = text.replaceAll('\r\n', '\n').split('\n');
    final out = <Widget>[];
    final para = <String>[];

    void flush() {
      if (para.isNotEmpty) {
        out.add(_para(context, para.join(' '), base));
        para.clear();
      }
    }

    var i = 0;
    while (i < lines.length) {
      final line = lines[i];
      if (_fence.hasMatch(line)) {
        flush();
        final buf = <String>[];
        i++;
        while (i < lines.length && !_fence.hasMatch(lines[i])) {
          buf.add(lines[i]);
          i++;
        }
        i++;
        out.add(Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: const Color(0xFF14121F), borderRadius: BorderRadius.circular(10)),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Text(buf.join('\n'), style: const TextStyle(fontFamily: 'JetBrainsMono', fontSize: 12.5, color: Color(0xFFE6E1F5), height: 1.4)),
          ),
        ));
        continue;
      }
      if (line.trim().isEmpty) {
        flush();
        i++;
        continue;
      }
      final h = _heading.firstMatch(line);
      if (h != null) {
        flush();
        final level = h.group(1)!.length;
        const sizes = [28.0, 23.0, 19.0, 17.0, 15.5, 14.5];
        out.add(Padding(
          padding: EdgeInsets.only(top: level <= 2 ? 10 : 4, bottom: 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text.rich(TextSpan(children: _spans(context, h.group(2)!, base.copyWith(fontSize: sizes[level - 1], fontWeight: FontWeight.w600, height: 1.3)))),
            if (level <= 2) Divider(height: 14, color: Theme.of(context).dividerColor),
          ]),
        ));
        i++;
        continue;
      }
      if (_hr.hasMatch(line)) {
        flush();
        out.add(const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Divider(height: 1)));
        i++;
        continue;
      }
      if (line.trimLeft().startsWith('>')) {
        flush();
        final buf = <String>[];
        while (i < lines.length && lines[i].trimLeft().startsWith('>')) {
          buf.add(lines[i].trimLeft().substring(1).trimLeft());
          i++;
        }
        out.add(Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.fromLTRB(12, 4, 8, 4),
          decoration: BoxDecoration(border: Border(left: BorderSide(color: context.accent, width: 3)), color: context.soft2),
          child: Text.rich(TextSpan(children: _spans(context, buf.join(' '), base.copyWith(color: context.muted)))),
        ));
        continue;
      }
      if (line.contains('|') && i + 1 < lines.length && _tableSep.hasMatch(lines[i + 1]) && lines[i + 1].contains('-')) {
        flush();
        final head = _cells(line);
        i += 2;
        final body = <List<String>>[];
        while (i < lines.length && lines[i].contains('|') && lines[i].trim().isNotEmpty) {
          body.add(_cells(lines[i]));
          i++;
        }
        final cols = head.length;
        TableRow row(List<String> cells, {bool header = false}) => TableRow(
              decoration: header ? BoxDecoration(color: context.soft) : null,
              children: [
                for (var c = 0; c < cols; c++)
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text.rich(TextSpan(children: _spans(context, c < cells.length ? cells[c] : '', base.copyWith(fontSize: 14, fontWeight: header ? FontWeight.w600 : FontWeight.w400)))),
                  ),
              ],
            );
        out.add(Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Table(
              defaultColumnWidth: FixedColumnWidth(cols > 3 ? 150 : 120),
              border: TableBorder.all(color: Theme.of(context).dividerColor),
              children: [row(head, header: true), for (final b in body) row(b)],
            ),
          ),
        ));
        continue;
      }
      final it = _item.firstMatch(line);
      if (it != null) {
        flush();
        final indent = it.group(1)!.replaceAll('\t', '    ').length ~/ 2;
        final marker = it.group(2)!;
        var content = it.group(3)!;
        String bullet = RegExp(r'^\d').hasMatch(marker) ? marker : '\u2022';
        final task = RegExp(r'^\[( |x|X)\]\s+(.*)$').firstMatch(content);
        Widget? box;
        if (task != null) {
          box = Icon(task.group(1) == ' ' ? Icons.check_box_outline_blank : Icons.check_box, size: 18, color: context.accent);
          content = task.group(2)!;
        }
        out.add(Padding(
          padding: EdgeInsets.only(left: 6.0 + indent * 18, bottom: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 24, child: box ?? Text(bullet, style: base)),
            Expanded(child: Text.rich(TextSpan(children: _spans(context, content, base)))),
          ]),
        ));
        i++;
        continue;
      }
      para.add(line.trim());
      i++;
    }
    flush();
    return SelectionArea(
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: out),
    );
  }
}
