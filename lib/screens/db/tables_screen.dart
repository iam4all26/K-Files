import 'package:flutter/material.dart';

import '../../core/workspace.dart';
import '../../core/api.dart';
import '../../core/db_api.dart';
import '../../core/models.dart';
import '../../ui/dialogs.dart';
import '../../ui/kit.dart';
import '../../ui/theme.dart';
import 'db_widgets.dart';
import 'export_screen.dart';
import 'csv_import_screen.dart';
import 'db_objects_screen.dart';
import 'db_search_screen.dart';
import 'db_tools.dart';
import 'import_screen.dart';
import 'sql_editor_screen.dart';
import 'structure_editor.dart';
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
  bool _selMode = false;
  final Set<String> _sel = {};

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

  bool _viewName(String n) => _tables.any((t) => '${t['name']}' == n && _isView(t));

  void _toggle(String n) => setState(() {
        if (!_sel.remove(n)) _sel.add(n);
      });

  void _endSelect() => setState(() {
        _selMode = false;
        _sel.clear();
      });

  Future<void> _showMaintenance(List<Map<String, dynamic>> rows) async {
    final lines = [
      for (final r in rows)
        r.containsKey('Msg_text') ? '${r['Table']}: ${r['Msg_type']} - ${r['Msg_text']}' : r.entries.map((e) => '${e.key}: ${e.value}').join('   ')
    ];
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Result'),
        content: SizedBox(width: double.maxFinite, child: SingleChildScrollView(child: SelectableText(lines.join('\n'), style: const TextStyle(fontSize: 13)))),
        actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
      ),
    );
  }

  Future<void> _bulk(String op) => _guard(() async {
        final names = _sel.toList();
        if (names.isEmpty) return;
        final views = names.where(_viewName).toList();
        final tabs = names.where((n) => !_viewName(n)).toList();
        if (op == 'drop' || op == 'empty') {
          final what = op == 'drop' ? 'Delete' : 'Empty';
          final msg = op == 'drop' ? 'The ${names.length} selected item(s) will be deleted permanently. This cannot be undone.' : 'All rows in the selected tables will be deleted. This cannot be undone.';
          final ok = await confirmDialog(context, '$what ${names.length} item(s)?', msg, action: what, danger: true);
          if (!ok) return;
        }
        var res = <Map<String, dynamic>>[];
        if (op == 'drop') {
          if (tabs.isNotEmpty) await DbApi.bulk(widget.db, tabs, 'drop');
          if (views.isNotEmpty) await DbApi.bulk(widget.db, views, 'drop_view');
        } else {
          if (tabs.isEmpty) {
            if (mounted) toast(context, 'Views have nothing to $op.');
            return;
          }
          res = await DbApi.bulk(widget.db, tabs, op);
        }
        if (mounted) _endSelect();
        await _load();
        if (!mounted) return;
        if (res.isNotEmpty) {
          await _showMaintenance(res);
        } else {
          toast(context, 'Done');
        }
      });

  void _exportSelected() {
    final names = _sel.where((n) => !_viewName(n)).toList();
    if (names.isEmpty) {
      toast(context, 'Select at least one table.');
      return;
    }
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => ExportScreen(db: widget.db, tables: names)));
  }

  Widget _bulkBtn(IconData icon, String label, VoidCallback onTap, {bool danger = false}) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        child: OutlinedButton.icon(
          onPressed: _sel.isEmpty ? null : onTap,
          icon: Icon(icon, size: 18, color: danger && _sel.isNotEmpty ? Colors.red.shade400 : null),
          label: Text(label, style: TextStyle(color: danger && _sel.isNotEmpty ? Colors.red.shade400 : null)),
        ),
      );

  Future<List<String>> _otherDbs() async {
    const sys = {'information_schema', 'performance_schema', 'mysql', 'sys'};
    try {
      return [for (final d in await DbApi.databases()) if (!sys.contains('${d['name']}'.toLowerCase())) '${d['name']}'];
    } catch (_) {
      return [widget.db];
    }
  }

  Future<void> _moveTable(Map<String, dynamic> t) => _guard(() async {
        final name = '${t['name']}';
        final dbs = await _otherDbs();
        if (!mounted) return;
        final nameC = TextEditingController(text: name);
        var toDb = widget.db;
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => StatefulBuilder(
            builder: (ctx, set) => AlertDialog(
              title: Text('Move $name'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PickField(
                    label: 'To database',
                    value: toDb,
                    onTap: () async {
                      final r = await pickOne(ctx, 'Database', [for (final d in dbs) MapEntry(d, d)], toDb);
                      if (r != null) set(() => toDb = r);
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(controller: nameC, decoration: const InputDecoration(labelText: 'Table name')),
                ],
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Move')),
              ],
            ),
          ),
        );
        final to = nameC.text.trim();
        nameC.dispose();
        if (ok != true) return;
        if (to.isEmpty || (toDb == widget.db && to == name)) {
          if (mounted) toast(context, 'Choose another database or name.');
          return;
        }
        await DbApi.tableOp(widget.db, name, 'move', {'to_db': toDb, 'to': to});
        if (mounted) toast(context, 'Moved to $toDb.$to');
        await _load();
      });

  Future<void> _maintenance(Map<String, dynamic> t) => _guard(() async {
        final name = '${t['name']}';
        final op = await pickOne(
          context,
          'Maintenance of $name',
          const [MapEntry('analyze', 'Analyze'), MapEntry('check', 'Check'), MapEntry('optimize', 'Optimize'), MapEntry('repair', 'Repair'), MapEntry('checksum', 'Checksum')],
          '',
        );
        if (op == null) return;
        final rows = await DbApi.tableOpRows(widget.db, name, op);
        if (!mounted) return;
        if (rows.isEmpty) {
          toast(context, 'Done');
        } else {
          await _showMaintenance(rows);
        }
      });

  Future<void> _copyTable(Map<String, dynamic> t) => _guard(() async {
        final name = '${t['name']}';
        final dbs = await _otherDbs();
        if (!mounted) return;
        final nameC = TextEditingController(text: '${name}_copy');
        var toDb = widget.db;
        var dropFirst = false;
        var data = true;
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => StatefulBuilder(
            builder: (ctx, set) => AlertDialog(
              title: const Text('Copy table'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PickField(
                    label: 'To database',
                    value: toDb,
                    onTap: () async {
                      final r = await pickOne(ctx, 'Database', [for (final d in dbs) MapEntry(d, d)], toDb);
                      if (r != null) set(() => toDb = r);
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(controller: nameC, autofocus: true, decoration: const InputDecoration(labelText: 'New table name')),
                  SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Copy the rows too'), value: data, onChanged: (v) => set(() => data = v)),
                  SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Delete a table with that name first'), value: dropFirst, onChanged: (v) => set(() => dropFirst = v)),
                ],
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Copy')),
              ],
            ),
          ),
        );
        final to = nameC.text.trim();
        nameC.dispose();
        if (ok != true) return;
        if (to.isEmpty) {
          if (mounted) toast(context, 'Enter a name for the copy.');
          return;
        }
        await DbApi.tableOp(widget.db, name, 'copy', {'to': to, 'to_db': toDb, 'mode': data ? 'both' : 'structure', 'drop': dropFirst});
        if (mounted) toast(context, 'Copied to "$toDb.$to"');
        await _load();
      });

  Future<void> _props(Map<String, dynamic> t) => _guard(() async {
        var ch = <String, dynamic>{};
        try {
          ch = await DbApi.charsets();
        } catch (_) {}
        final engines = [for (final e in (ch['engines'] as List? ?? const [])) '$e'];
        final colls = [for (final x in (ch['collations'] as List? ?? const [])) '${(x as Map)['n']}'];
        final name = '${t['name']}';
        var engine = '${t['engine'] ?? ''}';
        final engine0 = engine;
        var coll = '${t['coll'] ?? ''}';
        final coll0 = coll;
        final comment = TextEditingController(text: '${t['comment'] ?? ''}');
        final comment0 = comment.text;
        final ai = TextEditingController(text: t['ai'] == null ? '' : '${t['ai']}');
        final ai0 = ai.text;
        var convert = false;
        if (!mounted) return;
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => StatefulBuilder(
            builder: (ctx, set) => AlertDialog(
              title: Text('Properties of $name'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    PickField(
                      label: 'Engine',
                      value: engine,
                      onTap: () async {
                        final r = await pickOne(ctx, 'Engine', [for (final e in engines) MapEntry(e, e)], engine);
                        if (r != null) set(() => engine = r);
                      },
                    ),
                    const SizedBox(height: 12),
                    PickField(
                      label: 'Collation',
                      value: coll,
                      onTap: () async {
                        final r = await pickOne(ctx, 'Collation', [for (final c in colls) MapEntry(c, c)], coll);
                        if (r != null) set(() => coll = r);
                      },
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Convert the existing text columns too'),
                      value: convert,
                      onChanged: (v) => set(() => convert = v),
                    ),
                    TextField(controller: ai, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Next auto-increment value')),
                    const SizedBox(height: 12),
                    TextField(controller: comment, decoration: const InputDecoration(labelText: 'Comment')),
                  ],
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
              ],
            ),
          ),
        );
        final aiNow = ai.text.trim();
        final commentNow = comment.text;
        ai.dispose();
        comment.dispose();
        if (ok != true) return;
        final args = <String, dynamic>{};
        if (engine != engine0 && engine.isNotEmpty) args['engine'] = engine;
        if (coll != coll0 && coll.isNotEmpty && !convert) args['collation'] = coll;
        if (aiNow != ai0 && aiNow.isNotEmpty) args['ai'] = aiNow;
        if (commentNow != comment0) args['comment'] = commentNow;
        final doConvert = convert && coll != coll0 && coll.isNotEmpty;
        if (args.isEmpty && !doConvert) {
          if (mounted) toast(context, 'Nothing changed.');
          return;
        }
        if (args.isNotEmpty) await DbApi.tableOp(widget.db, name, 'options', args);
        if (doConvert) await DbApi.tableOp(widget.db, name, 'convert', {'collation': coll});
        if (mounted) toast(context, 'Saved');
        await _load();
      });

  PreferredSizeWidget _selBar() => AppBar(
        leading: IconButton(icon: const Icon(Icons.close), onPressed: _endSelect),
        title: Text('${_sel.length} selected'),
        actions: [
          IconButton(
            tooltip: 'Select all',
            icon: const Icon(Icons.select_all),
            onPressed: () => setState(() {
              _sel
                ..clear()
                ..addAll([for (final t in _tables) '${t['name']}']);
            }),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final q = _search.text.trim().toLowerCase();
    final list = _tables.where((t) => q.isEmpty || '${t['name']}'.toLowerCase().contains(q)).toList();
    return Scaffold(
      floatingActionButton: _selMode
          ? null
          : GradientFab(
              onPressed: () => Navigator.push<bool>(context, MaterialPageRoute<bool>(builder: (_) => CreateTableScreen(db: widget.db))).then((c) {
                if (c == true) _load();
              }),
              icon: Icons.add,
              label: 'New table',
            ),
      bottomNavigationBar: _selMode
          ? SafeArea(
              child: SizedBox(
                height: 56,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  children: [
                    _bulkBtn(Icons.file_download_outlined, 'Export', _exportSelected),
                    _bulkBtn(Icons.speed_outlined, 'Optimize', () => _bulk('optimize')),
                    _bulkBtn(Icons.build_outlined, 'Repair', () => _bulk('repair')),
                    _bulkBtn(Icons.analytics_outlined, 'Analyze', () => _bulk('analyze')),
                    _bulkBtn(Icons.fact_check_outlined, 'Check', () => _bulk('check')),
                    _bulkBtn(Icons.cleaning_services_outlined, 'Empty', () => _bulk('empty'), danger: true),
                    _bulkBtn(Icons.delete_outline, 'Delete', () => _bulk('drop'), danger: true),
                  ],
                ),
              ),
            )
          : null,
      appBar: _selMode ? _selBar() : AppBar(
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
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'select') setState(() => _selMode = true);
              if (v == 'search') Navigator.push(context, MaterialPageRoute<void>(builder: (_) => DbSearchScreen(db: widget.db)));
              if (v == 'objects') Navigator.push(context, MaterialPageRoute<void>(builder: (_) => DbObjectsScreen(db: widget.db))).then((_) => _load());
              if (v == 'collation') collationFlow(context, widget.db, '');
              if (v == 'copy') copyDatabaseFlow(context, widget.db);
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'select', child: Text('Select tables')),
              PopupMenuItem(value: 'search', child: Text('Search in database')),
              PopupMenuItem(value: 'objects', child: Text('Views, triggers and routines')),
              PopupMenuItem(value: 'collation', child: Text('Change collation')),
              PopupMenuItem(value: 'copy', child: Text('Copy database...')),
            ],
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
                                padding: const EdgeInsets.only(bottom: 88),
                                itemCount: list.length,
                                separatorBuilder: (_, __) => const SizedBox(height: 0),
                                itemBuilder: (_, i) {
                                  final t = list[i];
                                  final size = DbApi.n(t['dl']) + DbApi.n(t['il']);
                                  final isSel = _sel.contains('${t['name']}');
                                  return Container(
                                    margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                                    decoration: BoxDecoration(color: isSel ? context.soft : context.panel, borderRadius: BorderRadius.circular(18), border: Border.all(color: isSel ? context.accent : context.line)),
                                    child: ListTile(
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                                    onTap: _selMode ? () => _toggle('${t['name']}') : () => _open('${t['name']}'),
                                    onLongPress: _selMode
                                        ? null
                                        : () => setState(() {
                                              _selMode = true;
                                              _sel.add('${t['name']}');
                                            }),
                                    leading: _selMode
                                        ? Checkbox(value: _sel.contains('${t['name']}'), onChanged: (_) => _toggle('${t['name']}'))
                                        : Container(width: 40, height: 40, decoration: BoxDecoration(color: context.soft, borderRadius: BorderRadius.circular(12)), child: Icon(_isView(t) ? Icons.visibility_outlined : Icons.table_chart_outlined, color: context.accent, size: 21)),
                                    title: Text('${t['name']}', style: const TextStyle(fontWeight: FontWeight.w800)),
                                    subtitle: Text('${DbApi.n(t['rows']).toInt()} rows  -  ${fmtBytes(size)}${t['engine'] != null ? '  -  ${t['engine']}' : ''}'),
                                    trailing: _selMode ? null : PopupMenuButton<String>(
                                      onSelected: (v) {
                                        if (v == 'browse') _open('${t['name']}');
                                        if (v == 'structure') _open('${t['name']}', tab: 1);
                                        if (v == 'sql') _open('${t['name']}', tab: 2);
                                        if (v == 'csv') Navigator.push(context, MaterialPageRoute<void>(builder: (_) => CsvImportScreen(db: widget.db, table: '${t['name']}'))).then((_) => _load());
                                        if (v == 'copy') _copyTable(t);
                                        if (v == 'move') _moveTable(t);
                                        if (v == 'maint') _maintenance(t);
                                        if (v == 'props') _props(t);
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
                                        if (!_isView(t)) const PopupMenuItem(value: 'csv', child: Text('Import CSV...')),
                                        if (!_isView(t)) const PopupMenuItem(value: 'copy', child: Text('Copy table...')),
                                        if (!_isView(t)) const PopupMenuItem(value: 'move', child: Text('Move to another database...')),
                                        if (!_isView(t)) const PopupMenuItem(value: 'maint', child: Text('Check, repair, checksum...')),
                                        if (!_isView(t)) const PopupMenuItem(value: 'props', child: Text('Properties...')),
                                        if (!_isView(t)) const PopupMenuItem(value: 'empty', child: Text('Empty (delete all rows)')),
                                        if (!_isView(t)) const PopupMenuItem(value: 'truncate', child: Text('Truncate')),
                                        PopupMenuItem(value: 'drop', child: Text(_isView(t) ? 'Delete view' : 'Delete table')),
                                      ],
                                    ),
                                  ));
                                },
                              ),
                      ),
                    ),
                  ],
                ),
    );
  }
}
