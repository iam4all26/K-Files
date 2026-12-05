import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/models.dart';
import 'theme.dart';

/// Lets the person choose a folder on the server. Returns its path, or null when cancelled.
Future<String?> pickFolder(BuildContext context, {String start = '.', String title = 'Choose folder'}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _FolderPickerDialog(start: start, title: title),
  );
}

class _FolderPickerDialog extends StatefulWidget {
  final String start;
  final String title;
  const _FolderPickerDialog({required this.start, required this.title});

  @override
  State<_FolderPickerDialog> createState() => _FolderPickerDialogState();
}

class _FolderPickerDialogState extends State<_FolderPickerDialog> {
  String _cwd = '.';
  List<FileEntry> _dirs = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load(widget.start);
  }

  Future<void> _load(String path) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await ApiClient.I.list(path, hidden: true, dirsOnly: true);
      final dirs = r.entries.where((e) => e.isDir && !isTrashPath(e.path)).toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      if (!mounted) return;
      setState(() {
        _cwd = normPath(r.cwd.isEmpty ? path : r.cwd);
        _dirs = dirs;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is ApiException ? e.message : 'Could not load this folder.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final shown = _cwd == '.' ? 'Home' : _cwd;
    return AlertDialog(
      title: Text(widget.title),
      contentPadding: const EdgeInsets.fromLTRB(0, 12, 0, 0),
      content: SizedBox(
        width: double.maxFinite,
        height: 360,
        child: Column(
          children: [
            ListTile(
              dense: true,
              leading: const Icon(Icons.folder_open, color: kPurple),
              title: Text(shown, maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: _cwd == '.'
                  ? null
                  : IconButton(icon: const Icon(Icons.arrow_upward), onPressed: () => _load(parentOf(_cwd))),
            ),
            const Divider(height: 1),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? Center(child: Padding(padding: const EdgeInsets.all(16), child: Text(_error!)))
                      : _dirs.isEmpty
                          ? const Center(child: Text('No folders here'))
                          : ListView.builder(
                              itemCount: _dirs.length,
                              itemBuilder: (_, i) => ListTile(
                                dense: true,
                                leading: const Icon(Icons.folder, color: kYellow),
                                title: Text(_dirs[i].name, maxLines: 1, overflow: TextOverflow.ellipsis),
                                onTap: () => _load(_dirs[i].path),
                              ),
                            ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _loading ? null : () => Navigator.pop(context, _cwd), child: const Text('Select this folder')),
      ],
    );
  }
}
