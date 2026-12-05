import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/models.dart';
import '../ui/dialogs.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';

/// Shown after an extraction: where the files went, which files are new and which were replaced.
/// Pops the destination folder path when the person taps Open folder.
class ExtractSummaryScreen extends StatelessWidget {
  final String archiveName;
  final Map<String, dynamic> result;
  final Map<String, dynamic>? plan;
  const ExtractSummaryScreen({super.key, required this.archiveName, required this.result, this.plan});

  int _n(dynamic v) => v is num ? v.toInt() : (int.tryParse('$v') ?? 0);

  String get _dest {
    final d = result['dest'] ?? plan?['dest'];
    return d == null ? '.' : normPath('$d');
  }

  FileEntry _fe(String name) {
    final base = name.split('/').last;
    final dot = base.lastIndexOf('.');
    return FileEntry(name: base, path: '', ext: dot > 0 ? base.substring(dot + 1) : '');
  }

  Widget _chip(BuildContext context, String t, Color c) => Container(
        margin: const EdgeInsets.only(right: 8, top: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: c.withOpacity(0.15), borderRadius: BorderRadius.circular(10)),
        child: Text(t, style: TextStyle(color: c, fontWeight: FontWeight.w600, fontSize: 12)),
      );

  @override
  Widget build(BuildContext context) {
    final dest = _dest;
    final destLabel = dest == '.' ? 'Home folder' : dest;
    final replace = ((plan?['replace'] as List?) ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final fresh = ((plan?['new'] as List?) ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final skipped = _n(result['skipped']);
    final count = _n(result['count']);
    final hasPlan = plan != null;
    final truncated = plan?['truncated'] == true;
    String full(String name) => dest == '.' ? name : '$dest/$name';
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Extraction summary'),
          bottom: hasPlan
              ? TabBar(
                  indicatorColor: kYellow,
                  labelColor: Colors.white,
                  unselectedLabelColor: Colors.white70,
                  tabs: [Tab(text: 'Replaced (${replace.length})'), Tab(text: 'New (${fresh.length})')],
                )
              : null,
        ),
        body: Column(
          children: [
            Container(
              width: double.infinity,
              margin: const EdgeInsets.all(12),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: context.cardBg, borderRadius: BorderRadius.circular(14)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    const Icon(Icons.check_circle, color: Color(0xFF2E7D32)),
                    const SizedBox(width: 8),
                    Expanded(child: Text('$archiveName extracted', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16))),
                  ]),
                  const SizedBox(height: 10),
                  Text('Extracted to', style: TextStyle(color: context.muted, fontSize: 12)),
                  Row(children: [
                    Expanded(child: SelectableText(destLabel, style: const TextStyle(fontWeight: FontWeight.w600))),
                    IconButton(
                      tooltip: 'Copy path',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.copy, size: 18),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: destLabel));
                        toast(context, 'Path copied');
                      },
                    ),
                  ]),
                  Wrap(children: [
                    _chip(context, '$count extracted', const Color(0xFF2E7D32)),
                    if (hasPlan) _chip(context, '${fresh.length} new', context.accent),
                    if (hasPlan) _chip(context, '${replace.length} replaced', replace.isEmpty ? context.muted : Colors.orange.shade700),
                    if (skipped > 0) _chip(context, '$skipped skipped (unsafe names)', Colors.red.shade400),
                  ]),
                  if (!hasPlan)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text('The exact list of files needs the updated actions.php on your server.', style: TextStyle(color: context.muted, fontSize: 12)),
                    ),
                  if (truncated)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text('The list shows the first ${replace.length + fresh.length} files only.', style: TextStyle(color: context.muted, fontSize: 12)),
                    ),
                ],
              ),
            ),
            Expanded(
              child: hasPlan
                  ? TabBarView(
                      children: [
                        _list(context, replace.map((r) => (name: '${r['name']}', sub: '${full('${r['name']}')}\nWas ${fmtBytes(_n(r['old']))}, now ${fmtBytes(_n(r['new']))}')).toList(), 'No existing files were replaced'),
                        _list(context, fresh.map((r) => (name: '${r['name']}', sub: '${full('${r['name']}')}\n${fmtBytes(_n(r['size']))}')).toList(), 'No new files'),
                      ],
                    )
                  : const SizedBox.shrink(),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                child: Row(children: [
                  Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Done'))),
                  const SizedBox(width: 10),
                  Expanded(child: FilledButton.icon(onPressed: () => Navigator.pop(context, dest), icon: const Icon(Icons.folder_open), label: const Text('Open folder'))),
                ]),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _list(BuildContext context, List<({String name, String sub})> rows, String empty) {
    if (rows.isEmpty) return Center(child: Text(empty, style: TextStyle(color: context.muted)));
    return ListView.separated(
      itemCount: rows.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (_, i) => ListTile(
        dense: true,
        leading: FileBadge(_fe(rows[i].name), size: 32),
        title: Text(rows[i].name.split('/').last, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(rows[i].sub, style: const TextStyle(fontSize: 12)),
        isThreeLine: true,
      ),
    );
  }
}
