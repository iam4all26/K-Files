import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/models.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';

class _AE {
  final String name;
  final int size;
  final int mtime;
  const _AE(this.name, this.size, this.mtime);
}

/// Shows what is inside a zip or tar archive without extracting it. Pops true when the user chooses Extract.
class ArchivePreviewScreen extends StatefulWidget {
  final FileEntry entry;
  const ArchivePreviewScreen({super.key, required this.entry});

  @override
  State<ArchivePreviewScreen> createState() => _ArchivePreviewScreenState();
}

class _ArchivePreviewScreenState extends State<ArchivePreviewScreen> {
  List<_AE> _all = [];
  bool _loading = true;
  String? _error;
  int _count = 0;
  int _total = 0;
  bool _truncated = false;
  String _prefix = '';
  final TextEditingController _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final j = await ApiClient.I.post('archive_list', {'path': widget.entry.path});
      if (j['status'] != 1) {
        final errs = (j['errors'] as List?)?.join('\n') ?? '${j['error'] ?? 'Cannot read this archive.'}';
        throw ApiException(errs);
      }
      final rows = (j['rows'] as List? ?? const []).map((e) {
        final m = Map<String, dynamic>.from(e as Map);
        return _AE('${m['name']}', (m['size'] is num) ? (m['size'] as num).toInt() : 0, (m['mtime'] is num) ? (m['mtime'] as num).toInt() : 0);
      }).toList();
      if (!mounted) return;
      setState(() {
        _all = rows;
        _count = (j['count'] is num) ? (j['count'] as num).toInt() : rows.length;
        _total = (j['total'] is num) ? (j['total'] as num).toInt() : 0;
        _truncated = j['truncated'] == true;
        _loading = false;
      });
    } catch (e) {
      var msg = e is ApiException ? e.message : '$e';
      if (msg.toLowerCase().contains('unknown action')) {
        msg = 'Your server needs a small update before it can preview archives. Replace actions.php in your M-Files folder with the new one.';
      }
      if (mounted) setState(() { _loading = false; _error = msg; });
    }
  }

  /// Entries directly inside the current folder of the archive.
  ({List<MapEntry<String, (int, int)>> folders, List<_AE> files}) _level() {
    final folders = <String, (int, int)>{};
    final files = <_AE>[];
    for (final e in _all) {
      if (!e.name.startsWith(_prefix) || e.name == _prefix) continue;
      final rest = e.name.substring(_prefix.length);
      if (rest.isEmpty) continue;
      final i = rest.indexOf('/');
      if (i < 0) {
        files.add(_AE(rest, e.size, e.mtime));
      } else {
        final f = rest.substring(0, i);
        final cur = folders[f] ?? (0, 0);
        final isDirMarker = i == rest.length - 1;
        folders[f] = (cur.$1 + (isDirMarker ? 0 : 1), cur.$2 + (isDirMarker ? 0 : e.size));
      }
    }
    final fl = folders.entries.toList()..sort((a, b) => a.key.toLowerCase().compareTo(b.key.toLowerCase()));
    files.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return (folders: fl, files: files);
  }

  FileEntry _fe(String name, {bool dir = false}) {
    final dot = name.lastIndexOf('.');
    return FileEntry(name: name, path: '', isDir: dir, ext: (!dir && dot > 0) ? name.substring(dot + 1) : '');
  }

  Widget _body() {
    final q = _search.text.trim().toLowerCase();
    if (q.isNotEmpty) {
      final hits = _all.where((e) => !e.name.endsWith('/') && e.name.toLowerCase().contains(q)).toList();
      return ListView.separated(
        itemCount: hits.length,
        separatorBuilder: (_, __) => const Divider(height: 1),
        itemBuilder: (_, i) {
          final e = hits[i];
          final base = e.name.split('/').last;
          return ListTile(
            dense: true,
            leading: FileBadge(_fe(base), size: 34),
            title: Text(base, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text('${e.name}  -  ${fmtBytes(e.size)}', maxLines: 1, overflow: TextOverflow.ellipsis),
          );
        },
      );
    }
    final lv = _level();
    final n = lv.folders.length + lv.files.length;
    if (n == 0) return const Center(child: Text('This folder is empty'));
    return ListView.separated(
      itemCount: n,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (_, i) {
        if (i < lv.folders.length) {
          final f = lv.folders[i];
          return ListTile(
            dense: true,
            leading: FileBadge(_fe(f.key, dir: true), size: 34),
            title: Text(f.key, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text('${f.value.$1} files  -  ${fmtBytes(f.value.$2)}'),
            onTap: () => setState(() => _prefix = '$_prefix${f.key}/'),
          );
        }
        final e = lv.files[i - lv.folders.length];
        return ListTile(
          dense: true,
          leading: FileBadge(_fe(e.name), size: 34),
          title: Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text('${fmtBytes(e.size)}${e.mtime > 0 ? '  -  ${fmtDate(e.mtime)}' : ''}'),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final segs = _prefix.isEmpty ? <String>[] : _prefix.substring(0, _prefix.length - 1).split('/');
    return PopScope(
      canPop: _prefix.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        setState(() {
          final s = _prefix.substring(0, _prefix.length - 1);
          final i = s.lastIndexOf('/');
          _prefix = i < 0 ? '' : s.substring(0, i + 1);
        });
      },
      child: Scaffold(
        appBar: AppBar(title: Text(widget.entry.name, overflow: TextOverflow.ellipsis)),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        FilledButton(onPressed: _load, child: const Text('Try again')),
                      ]),
                    ),
                  )
                : Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                        child: TextField(
                          controller: _search,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(hintText: 'Search inside archive...', prefixIcon: Icon(Icons.search)),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(children: [
                            InkWell(onTap: () => setState(() => _prefix = ''), child: Padding(padding: const EdgeInsets.all(6), child: Icon(Icons.folder_zip_outlined, color: context.accent))),
                            for (var i = 0; i < segs.length; i++) ...[
                              Icon(Icons.chevron_right, size: 18, color: context.muted),
                              InkWell(
                                onTap: () => setState(() => _prefix = '${segs.sublist(0, i + 1).join('/')}/'),
                                child: Padding(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8), child: Text(segs[i])),
                              ),
                            ],
                          ]),
                        ),
                      ),
                      Expanded(child: _body()),
                      if (_truncated)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                          child: Text('Showing the first ${_all.length} of $_count entries.', style: TextStyle(fontSize: 12, color: context.muted)),
                        ),
                      SafeArea(
                        top: false,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                          child: Row(children: [
                            Expanded(child: Text('$_count items  -  ${fmtBytes(_total)} when extracted', style: TextStyle(color: context.muted, fontSize: 13))),
                            FilledButton.icon(onPressed: () => Navigator.pop(context, true), icon: const Icon(Icons.unarchive_outlined), label: const Text('Extract...')),
                          ]),
                        ),
                      ),
                    ],
                  ),
      ),
    );
  }
}
