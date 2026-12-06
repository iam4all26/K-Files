import 'package:flutter/material.dart';

import '../editor/diff.dart';

const Color _bg = Color(0xFF14121F);
const Color _fg = Color(0xFFE6E1F5);
const Color _dim = Color(0xFF7A83A8);

/// Shows what changed between the saved file and the version being edited.
class DiffScreen extends StatelessWidget {
  final String title;
  final String oldText;
  final String newText;
  const DiffScreen({super.key, required this.title, required this.oldText, required this.newText});

  @override
  Widget build(BuildContext context) {
    final ops = diffLines(oldText.split('\n'), newText.split('\n'));
    var added = 0;
    var removed = 0;
    final rows = <Widget>[];
    if (ops != null) {
      for (final o in ops) {
        if (o.kind == DiffKind.add) added++;
        if (o.kind == DiffKind.del) removed++;
      }
      // keep 2 lines of context around every change and fold the rest
      final keep = List<bool>.filled(ops.length, false);
      for (var i = 0; i < ops.length; i++) {
        if (ops[i].kind != DiffKind.same) {
          for (var k = i - 2; k <= i + 2; k++) {
            if (k >= 0 && k < ops.length) keep[k] = true;
          }
        }
      }
      var skipped = 0;
      for (var i = 0; i < ops.length; i++) {
        if (!keep[i]) {
          skipped++;
          continue;
        }
        if (skipped > 0) {
          rows.add(_folded(skipped));
          skipped = 0;
        }
        rows.add(_row(ops[i]));
      }
      if (skipped > 0) rows.add(_folded(skipped));
    }
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(title: Text('Changes in $title', overflow: TextOverflow.ellipsis)),
      body: ops == null
          ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('The two versions differ too much to compare here.', style: TextStyle(color: _fg))))
          : (added == 0 && removed == 0)
              ? const Center(child: Text('No changes', style: TextStyle(color: _fg)))
              : Column(
                  children: [
                    Container(
                      width: double.infinity,
                      color: const Color(0xFF1C1930),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      child: Row(children: [
                        Text('+$added added', style: const TextStyle(color: Color(0xFF50FA7B), fontWeight: FontWeight.w600)),
                        const SizedBox(width: 16),
                        Text('-$removed removed', style: const TextStyle(color: Color(0xFFFF6E6E), fontWeight: FontWeight.w600)),
                      ]),
                    ),
                    Expanded(child: ListView(children: rows)),
                  ],
                ),
    );
  }

  Widget _folded(int n) => Container(
        width: double.infinity,
        color: const Color(0xFF1C1930),
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Center(child: Text('$n unchanged line(s)', style: const TextStyle(color: _dim, fontSize: 11))),
      );

  Widget _row(DiffLine l) {
    final add = l.kind == DiffKind.add;
    final del = l.kind == DiffKind.del;
    final bg = add ? const Color(0xFF1E3A2B) : (del ? const Color(0xFF3F1F26) : Colors.transparent);
    final no = add ? l.newNo : l.oldNo;
    return Container(
      color: bg,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 38, child: Text('${no ?? ''}', textAlign: TextAlign.right, style: const TextStyle(color: _dim, fontSize: 11, fontFamily: 'JetBrainsMono'))),
          SizedBox(width: 18, child: Text(add ? '+' : (del ? '-' : ' '), textAlign: TextAlign.center, style: TextStyle(color: add ? const Color(0xFF50FA7B) : const Color(0xFFFF6E6E), fontSize: 12, fontFamily: 'JetBrainsMono'))),
          Expanded(child: Text(l.text.isEmpty ? ' ' : l.text, style: const TextStyle(color: _fg, fontSize: 12, fontFamily: 'JetBrainsMono', height: 1.35))),
        ],
      ),
    );
  }
}
