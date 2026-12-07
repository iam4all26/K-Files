import 'package:flutter/material.dart';

import '../../core/workspace.dart';
import '../../core/api.dart';
import '../../core/db_api.dart';
import '../../core/models.dart';
import '../../ui/dialogs.dart';
import '../../ui/theme.dart';
import 'db_widgets.dart';
import 'export_screen.dart';
import 'import_screen.dart';
import 'sql_editor_screen.dart';
import 'table_screen.dart';

class TablesScreen extends StatefulWidget {
  final String db;
  const TablesScreen({super.key, required this.db});

  @override
  State<TablesScreen> createState() => _TablesScreenState();
}

class _TablesScreenState extends State<TablesScreen> {
  List<Map<String, dynamic>> _tables = [];
  bool _loading = true;
  String? _error;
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
      final t = await DbApi.tables(widget.db);
      if (mounted) setState(() { _tables = t; _loading = false; });
    } catch (e) {
      if (mounted) setState(() { _loading = false; _error = e is ApiException ? e.message : '$e'; });
    }
  }

  Future<void> _guard(Future<void> Function() f) async {
    try {
      await f();
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  bool _isView(Map<String, dynamic> t) => '${t['type']}'.toUpperCase().contains('VIEW');

  void _open(String name, {int tab = 0}) {
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => TableScreen(db: widget.db, table: name, initialTab: tab))).then((_) => _load());
  }

  Future<void> _op(Map<String, dynamic> t, String op) => _guard(() async {
        final name = '${t['name']}';
        if (op == 'rename') {
          final n = await promptText(context, 'Rename table', label: 'New name', initial: name, action: 'Rename');
          if (n == null || n.isEmpty || n == name) return;
          await DbApi.tableOp(widget.db, name, 'rename', {'to': n});
        } else if (op == 'drop' || op == 'truncate' || op == 'empty') {
          final label = op == 'drop' ? (_isView(t) ? 'Delete view' : 'Delete table') : (op == 'truncate' ? 'Truncate table' : 'Empty table');
          final ok = await confirmDialog(context, label, '"$name" will be changed permanently. This cannot be undone.', action: 'Continue', danger: true);
          if (!ok) return;
          await DbApi.tableOp(widget.db, name, op == 'drop' && _isView(t) ? 'drop_view' : op);
        } else {
          await DbApi.tableOp(widget.db, name, op);
          if (mounted) toast(context, 'Done');
        }
        await _load();
      });

  @override
  Widget build(BuildContext context) {
    final q = _search.text.trim().toLowerCase();
    final list = _tables.where((t) => q.isEmpty || '${t['name']}'.toLowerCase().contains(q)).toList();
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.db, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'SQL editor',
            icon: const Icon(Icons.terminal),
            onPressed: () => Workspace.I.open<void>(context, key: 'tool:sql:${widget.db}', title: 'SQL ${widget.db}', icon: Icons.terminal, builder: (_) => SqlEditorScreen(db: widget.db)),
          ),
          IconButton(
            tooltip: 'Export',
            icon: const Icon(Icons.file_download_outlined),
            onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => ExportScreen(db: widget.db))),
          ),
          IconButton(
            tooltip: 'Import',
            icon: const Icon(Icons.file_upload_outlined),
            onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => ImportScreen(db: widget.db))).then((_) => _load()),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? ErrorPanel(message: _error!, onRetry: _load)
              : Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: TextField(
                        controller: _search,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(hintText: 'Search ${_tables.length} tables...', prefixIcon: const Icon(Icons.search)),
                      ),
                    ),
                    Expanded(
                      child: RefreshIndicator(
                        onRefresh: _load,
                        child: list.isEmpty
                            ? ListView(children: const [SizedBox(height: 100), Center(child: Text('No tables'))])
                            : ListView.separated(
                                itemCount: list.length,
                                separatorBuilder: (_, __) => const Divider(height: 1),
                                itemBuilder: (_, i) {
                                  final t = list[i];
                                  final size = DbApi.n(t['dl']) + DbApi.n(t['il']);
                                  return ListTile(
                                    onTap: () => _open('${t['name']}'),
                                    leading: Icon(_isView(t) ? Icons.visibility_outlined : Icons.table_chart_outlined, color: context.accent),
                                    title: Text('${t['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                                    subtitle: Text('${DbApi.n(t['rows']).toInt()} rows  -  ${fmtBytes(size)}${t['engine'] != null ? '  -  ${t['engine']}' : ''}'),
                                    trailing: PopupMenuButton<String>(
                                      onSelected: (v) {
                                        if (v == 'browse') _open('${t['name']}');
                                        if (v == 'structure') _open('${t['name']}', tab: 1);
                                        if (v == 'sql') _open('${t['name']}', tab: 2);
                                        if (v == 'export') Navigator.push(context, MaterialPageRoute<void>(builder: (_) => ExportScreen(db: widget.db, table: '${t['name']}')));
                                        if (v == 'optimize' || v == 'rename' || v == 'empty' || v == 'truncate' || v == 'drop') _op(t, v);
                                      },
                                      itemBuilder: (_) => [
                                        const PopupMenuItem(value: 'browse', child: Text('Browse')),
                                        const PopupMenuItem(value: 'structure', child: Text('Structure')),
                                        const PopupMenuItem(value: 'sql', child: Text('SQL')),
                                        const PopupMenuItem(value: 'export', child: Text('Export')),
                                        if (!_isView(t)) const PopupMenuItem(value: 'optimize', child: Text('Optimize')),
                                        if (!_isView(t)) const PopupMenuItem(value: 'rename', child: Text('Rename')),
                                        if (!_isView(t)) const PopupMenuItem(value: 'empty', child: Text('Empty (delete all rows)')),
                                        if (!_isView(t)) const PopupMenuItem(value: 'truncate', child: Text('Truncate')),
                                        PopupMenuItem(value: 'drop', child: Text(_isView(t) ? 'Delete view' : 'Delete table')),
                                      ],
                                    ),
                                  );
                                },
                              ),
                      ),
                    ),
                  ],
                ),
    );
  }
}
