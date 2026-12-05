import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/app_lock.dart';
import '../core/models.dart';
import '../ui/widgets.dart';

class SearchScreen extends StatefulWidget {
  final String path;
  final String initial;
  const SearchScreen({super.key, required this.path, this.initial = ''});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  late final TextEditingController _q;
  bool _content = false;
  bool _loading = false;
  bool _searched = false;
  String? _error;
  String _filter = 'All';
  List<FileEntry> _results = [];

  @override
  void initState() {
    super.initState();
    _q = TextEditingController(text: widget.initial);
    if (widget.initial.trim().isNotEmpty) _run();
  }

  Future<void> _run() async {
    final q = _q.text.trim();
    if (q.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await ApiClient.I.search(widget.path, q, content: _content);
      final hide = AppLock.I.trashGuarded && !AppLock.I.trashOpen;
      final shown = hide ? r.where((e) => !isTrashPath(e.path)).toList() : r;
      if (mounted) setState(() { _results = shown; _searched = true; _loading = false; });
    } catch (e) {
      if (mounted) setState(() { _loading = false; _error = e is ApiException ? e.message : 'Search failed.'; });
    }
  }

  List<FileEntry> get _filtered {
    switch (_filter) {
      case 'Files':
        return _results.where((e) => !e.isDir).toList();
      case 'Folders':
        return _results.where((e) => e.isDir).toList();
      case 'PHP':
        return _results.where((e) => e.ext.toLowerCase() == 'php').toList();
      case 'Images':
        return _results.where((e) => const {'png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp', 'svg'}.contains(e.ext.toLowerCase())).toList();
      default:
        return _results;
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = _filtered;
    return Scaffold(
      appBar: AppBar(title: const Text('Search files')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: TextField(
              controller: _q,
              autofocus: widget.initial.isEmpty,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _run(),
              decoration: InputDecoration(
                hintText: 'Search in ${widget.path == '.' ? 'Home' : widget.path}',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() { _q.clear(); _results = []; _searched = false; })),
              ),
            ),
          ),
          SwitchListTile(
            dense: true,
            title: const Text('Also search inside files'),
            value: _content,
            onChanged: (v) => setState(() => _content = v),
          ),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (final f in const ['All', 'Files', 'Folders', 'PHP', 'Images'])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(label: Text(f), selected: _filter == f, onSelected: (_) => setState(() => _filter = f)),
                  ),
              ],
            ),
          ),
          if (_searched)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Align(alignment: Alignment.centerLeft, child: Text('${list.length} result(s)', style: const TextStyle(fontWeight: FontWeight.w600))),
            ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!)))
                    : ListView.separated(
                        itemCount: list.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (_, i) {
                          final e = list[i];
                          return ListTile(
                            leading: FileBadge(e),
                            title: Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text(
                              '${normPath(parentOf(e.path)) == '.' ? 'Home' : parentOf(e.path)}${e.isDir ? '' : '  -  ${fmtBytes(e.size)}'}  -  ${fmtDate(e.mtime)}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: () => Navigator.pop(context, e),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
