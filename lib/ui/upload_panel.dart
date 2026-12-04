import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/upload_manager.dart';
import 'theme.dart';
import 'widgets.dart';

/// Upload queue shown inside the file manager page. Hidden when there is nothing to show.
class UploadPanel extends StatefulWidget {
  const UploadPanel({super.key});

  @override
  State<UploadPanel> createState() => _UploadPanelState();
}

class _UploadPanelState extends State<UploadPanel> {
  bool _open = true;
  String _tab = 'active'; // active, done, failed

  String _speed(double bps) => bps <= 0 ? '' : '${fmtBytes(bps)}/s';

  List<UploadTask> _filtered(UploadManager m) {
    switch (_tab) {
      case 'done':
        return m.tasks.where((t) => t.status == UpStatus.done).toList();
      case 'failed':
        return m.tasks.where((t) => t.status == UpStatus.failed || t.status == UpStatus.cancelled).toList();
      default:
        return m.tasks.where((t) => t.active).toList();
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: UploadManager.I,
      builder: (context, _) {
        final m = UploadManager.I;
        if (m.tasks.isEmpty) return const SizedBox.shrink();
        final active = m.activeCount;
        final total = m.tasks.fold<int>(0, (a, t) => a + t.size);
        final sent = m.tasks.fold<int>(0, (a, t) => a + (t.status == UpStatus.done ? t.size : t.sent));
        final frac = total > 0 ? (sent / total).clamp(0.0, 1.0).toDouble() : (active == 0 ? 1.0 : 0.0);
        final title = active > 0 ? 'Uploading $active of ${m.tasks.length}' : (m.failedCount > 0 ? 'Uploads finished with problems' : 'Uploads complete');
        final list = _filtered(m);
        return Container(
          margin: const EdgeInsets.fromLTRB(12, 4, 12, 6),
          decoration: BoxDecoration(color: context.cardBg, borderRadius: BorderRadius.circular(14), border: Border.all(color: context.soft)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => setState(() => _open = !_open),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 6, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Icon(active > 0 ? Icons.cloud_upload_outlined : Icons.cloud_done_outlined, color: context.accent, size: 20),
                        const SizedBox(width: 8),
                        Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w600))),
                        Text('${fmtBytes(sent)} of ${fmtBytes(total)}', style: TextStyle(fontSize: 12, color: context.muted)),
                        if (active == 0) IconButton(tooltip: 'Clear list', visualDensity: VisualDensity.compact, icon: const Icon(Icons.clear_all), onPressed: m.clearFinished),
                        Icon(_open ? Icons.expand_less : Icons.expand_more),
                      ]),
                      const SizedBox(height: 6),
                      LinearProgressIndicator(value: frac, minHeight: 5, borderRadius: BorderRadius.circular(4)),
                    ],
                  ),
                ),
              ),
              if (_open) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Row(children: [
                    for (final o in [
                      ['active', 'Active (${m.activeCount})'],
                      ['done', 'Done (${m.doneCount})'],
                      ['failed', 'Failed (${m.failedCount})'],
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(o[1], style: const TextStyle(fontSize: 12)),
                          visualDensity: VisualDensity.compact,
                          selected: _tab == o[0],
                          onSelected: (_) => setState(() => _tab = o[0]),
                        ),
                      ),
                  ]),
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 230),
                  child: list.isEmpty
                      ? Padding(padding: const EdgeInsets.all(16), child: Text('Nothing here', style: TextStyle(color: context.muted)))
                      : ListView.builder(
                          shrinkWrap: true,
                          itemCount: list.length,
                          itemBuilder: (_, i) => _row(context, list[i], m),
                        ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _row(BuildContext context, UploadTask t, UploadManager m) {
    final dot = t.name.lastIndexOf('.');
    final ext = dot > 0 ? t.name.substring(dot + 1) : '';
    final badge = FileBadge(FileEntry(name: t.name, path: '', ext: ext), size: 32);
    String sub;
    switch (t.status) {
      case UpStatus.uploading:
        sub = '${fmtBytes(t.sent)} of ${fmtBytes(t.size)}  ${_speed(t.speed)}';
        break;
      case UpStatus.paused:
        sub = 'Paused at ${(t.fraction * 100).round()}%';
        break;
      case UpStatus.pending:
        sub = 'Waiting  -  ${fmtBytes(t.size)}';
        break;
      case UpStatus.done:
        sub = 'Uploaded  -  ${fmtBytes(t.size)}';
        break;
      case UpStatus.cancelled:
        sub = 'Cancelled';
        break;
      case UpStatus.failed:
        sub = t.error ?? 'Failed';
        break;
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
      child: Row(
        children: [
          badge,
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 14)),
                Text('${t.dir == '.' ? 'Home' : t.dir}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: context.muted)),
                if (t.active) ...[
                  const SizedBox(height: 3),
                  LinearProgressIndicator(value: t.fraction, minHeight: 4, borderRadius: BorderRadius.circular(3)),
                ],
                Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: t.status == UpStatus.failed ? Colors.red.shade400 : context.muted)),
              ],
            ),
          ),
          if (t.status == UpStatus.uploading || t.status == UpStatus.pending)
            IconButton(tooltip: 'Pause', visualDensity: VisualDensity.compact, icon: const Icon(Icons.pause_circle_outline), onPressed: () => m.pause(t)),
          if (t.status == UpStatus.paused)
            IconButton(tooltip: 'Resume', visualDensity: VisualDensity.compact, icon: const Icon(Icons.play_circle_outline), onPressed: () => m.resume(t)),
          if (t.status == UpStatus.failed || t.status == UpStatus.cancelled)
            IconButton(tooltip: 'Retry', visualDensity: VisualDensity.compact, icon: const Icon(Icons.refresh), onPressed: () => m.retry(t)),
          if (t.active) IconButton(tooltip: 'Cancel', visualDensity: VisualDensity.compact, icon: const Icon(Icons.close), onPressed: () => m.cancel(t)),
          if (t.status == UpStatus.done) const Padding(padding: EdgeInsets.only(right: 8), child: Icon(Icons.check_circle, color: Color(0xFF2E7D32), size: 20)),
        ],
      ),
    );
  }
}
