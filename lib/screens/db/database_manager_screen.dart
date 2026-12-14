import 'package:flutter/material.dart';

import '../../core/workspace.dart';
import '../../core/api.dart';
import '../../core/db_api.dart';
import '../../core/models.dart';
import '../../ui/dialogs.dart';
import '../../ui/theme.dart';
import 'connection_dialogs.dart';
import '../../ui/kit.dart';
import 'cpanel_screen.dart';
import 'db_objects_screen.dart';
import 'db_search_screen.dart';
import 'db_tools.dart';
import 'db_widgets.dart';
import 'export_screen.dart';
import 'import_screen.dart';
import 'mysql_users_screen.dart';
import 'process_list_screen.dart';
import 'server_info_screen.dart';
import 'create_database_screen.dart';
import 'sql_editor_screen.dart';
import 'tables_screen.dart';

const _systemDbs = {'information_schema', 'mysql', 'performance_schema', 'sys'};

class DatabaseManagerScreen extends StatefulWidget {
  /// Opens the "create database" form straight away (used by the dashboard's Create Database button).
  final bool createOnOpen;
  const DatabaseManagerScreen({super.key, this.createOnOpen = false});

  @override
  State<DatabaseManagerScreen> createState() => _DatabaseManagerScreenState();
}

class _DatabaseManagerScreenState extends State<DatabaseManagerScreen> {
  Map<String, dynamic>? _info;
  List<Map<String, dynamic>> _dbs = [];
  bool _loading = true;
  String? _error;
  bool _showSystem = false;
  bool _noConn = false;
  List<String> _cpMissing = [];
  String _sort = 'name';
  bool _selMode = false;
  final Set<String> _sel = {};
  final TextEditingController _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
    if (widget.createOnOpen) WidgetsBinding.instance.addPostFrameCallback((_) => _create());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final has = await DbApi.ensureConnection(force: true);
      if (!has) {
        if (mounted) setState(() { _noConn = true; _loading = false; });
        return;
      }
      _noConn = false;
      final info = await DbApi.serverInfo();
      final dbs = await DbApi.databases();
      var missing = <String>[];
      try {
        final st = await DbApi.cpStatus();
        if (st['configured'] == true) {
          final have = dbs.map((d) => '${d['name']}').toSet();
          missing = [for (final n in await DbApi.cpDatabases()) if (!have.contains(n)) n];
        }
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _info = info;
        _dbs = dbs;
        _cpMissing = missing;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is ApiException ? e.message : '$e';
      });
    }
  }

  Future<void> _guard(Future<void> Function() f) async {
    try {
      await f();
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _create() => _guard(() async {
        final r = await Navigator.push<Map<String, String>>(context, MaterialPageRoute<Map<String, String>>(builder: (_) => const CreateDatabaseScreen()));
        if (r == null || !mounted) return;
        final n = r['name'] ?? '';
        final made = await DbApi.createDb(n, collation: r['coll'] ?? '');
        if (mounted) toast(context, made == n ? 'Database created' : 'Database created as $made');
        await _load();
      });

  Future<void> _sortSheet() async {
    final v = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: context.panel,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final o in const [('name', 'Name (A to Z)', Icons.sort_by_alpha), ('size', 'Size (largest first)', Icons.data_usage), ('tables', 'Tables (most first)', Icons.table_rows_outlined)])
            ListTile(leading: Icon(o.$3, color: context.accent), title: Text(o.$2), trailing: _sort == o.$1 ? const Icon(Icons.check) : null, onTap: () => Navigator.pop(ctx, o.$1)),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (v != null && mounted) setState(() => _sort = v);
  }

  void _endSelect() => setState(() {
        _selMode = false;
        _sel.clear();
      });

  Future<void> _dropSelected() => _guard(() async {
        final names = _sel.toList()..sort();
        if (names.isEmpty) return;
        final ok = await confirmDialog(
          context,
          'Delete ${names.length} database(s)?',
          '${names.join(', ')}\n\nAll the data in them will be lost permanently.',
          action: 'Delete',
          danger: true,
        );
        if (!ok) return;
        for (final n in names) {
          await DbApi.dropDb(n);
        }
        if (mounted) {
          _endSelect();
          toast(context, 'Deleted');
        }
        await _load();
      });

  Future<void> _grantMissing() => _guard(() async {
        final r = await DbApi.cpGrantAll();
        final bad = (r['failed'] as List? ?? const []).length;
        if (mounted) toast(context, 'Access granted on ${DbApi.n(r['granted']).toInt()} database(s)${bad > 0 ? ', $bad failed' : ''}');
        await _load();
      });

  Future<void> _rename(String db) => _guard(() async {
        final n = await promptText(context, 'Rename database', label: 'New name', initial: db, action: 'Rename');
        if (n == null || n.isEmpty || n == db) return;
        await DbApi.renameDb(db, n);
        await _load();
      });

  Future<void> _drop(String db) => _guard(() async {
        final t = await promptText(context, 'Delete database', label: 'Type "$db" to confirm', action: 'Delete');
        if (t == null) return;
        if (t != db) {
          if (mounted) toast(context, 'Name did not match. Nothing was deleted.');
          return;
        }
        await DbApi.dropDb(db);
        await _load();
      });

  void _open(String db) {
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => TablesScreen(db: db))).then((_) => _load());
  }

  @override
  Widget build(BuildContext context) {
    final q = _search.text.trim().toLowerCase();
    final list = _dbs.where((d) {
      final name = '${d['name']}';
      if (!_showSystem && _systemDbs.contains(name.toLowerCase())) return false;
      return q.isEmpty || name.toLowerCase().contains(q);
    }).toList()
      ..sort((a, b) {
        if (_sort == 'size') return DbApi.n(b['size']).compareTo(DbApi.n(a['size']));
        if (_sort == 'tables') return DbApi.n(b['tables']).compareTo(DbApi.n(a['tables']));
        return '${a['name']}'.toLowerCase().compareTo('${b['name']}'.toLowerCase());
      });
    final info = _info;
    return Scaffold(
      bottomNavigationBar: _selMode
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: Colors.red.shade600),
                  onPressed: _sel.isEmpty ? null : _dropSelected,
                  icon: const Icon(Icons.delete_outline),
                  label: Text('Delete ${_sel.length} selected'),
                ),
              ),
            )
          : null,
      appBar: _selMode
          ? AppBar(
              leading: IconButton(icon: const Icon(Icons.close), onPressed: _endSelect),
              title: Text('${_sel.length} selected'),
              actions: [
                IconButton(
                  tooltip: 'Select all',
                  icon: const Icon(Icons.select_all),
                  onPressed: () => setState(() {
                    _sel
                      ..clear()
                      ..addAll([for (final d in list) '${d['name']}']);
                  }),
                ),
              ],
            )
          : AppBar(
        title: const Text('Database Manager'),
        actions: [
          IconButton(
            tooltip: 'SQL editor',
            icon: const Icon(Icons.terminal),
            onPressed: () => Workspace.I.open<void>(context, key: 'tool:sql', title: 'SQL', icon: Icons.terminal, builder: (_) => const SqlEditorScreen()),
          ),
          IconButton(
            tooltip: 'MySQL users',
            icon: const Icon(Icons.group_outlined),
            onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const MysqlUsersScreen())),
          ),
          IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh), onPressed: _load),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'select') setState(() => _selMode = true);
              if (v == 'server') Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const ServerInfoScreen()));
              if (v == 'processes') Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const ProcessListScreen()));
              if (v == 'cpanel') Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const CpanelScreen())).then((_) => _load());
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'select', child: Text('Select databases')),
              PopupMenuItem(value: 'server', child: Text('Server status and variables')),
              PopupMenuItem(value: 'processes', child: Text('MySQL processes')),
              PopupMenuItem(value: 'cpanel', child: Text('cPanel link')),
            ],
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _noConn
              ? _noConnection()
              : _error != null
              ? ErrorPanel(message: _error!, onRetry: _load)
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Panel(
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                        onTap: () async {
                          if (await showConnectionManager(context)) _load();
                        },
                        child: Row(children: [
                          Container(width: 46, height: 46, decoration: const BoxDecoration(color: Color(0xFF16A34A), shape: BoxShape.circle), child: const Icon(Icons.check, color: Colors.white)),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(DbApi.connName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                              Text('Connected (${info?['server'] ?? ''})', style: TextStyle(color: context.muted, fontSize: 13)),
                            ]),
                          ),
                          Icon(Icons.swap_horiz, color: context.accent),
                        ]),
                      ),
                      if (_cpMissing.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Card(
                          elevation: 0,
                          color: context.isDark ? const Color(0xFF3A3217) : const Color(0xFFFFF6DA),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${_cpMissing.length} cPanel database(s) are not accessible to this user yet', style: const TextStyle(fontWeight: FontWeight.w600)),
                                const SizedBox(height: 4),
                                Text(_cpMissing.join(', '), style: TextStyle(color: context.muted, fontSize: 12)),
                                const SizedBox(height: 8),
                                FilledButton(onPressed: _grantMissing, child: const Text('Give this user access')),
                              ],
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      Row(children: [
                        _stat(context, Icons.storage_outlined, '${_dbs.where((d) => !_systemDbs.contains('${d['name']}'.toLowerCase())).length}', 'Databases'),
                        const SizedBox(width: 8),
                        _stat(context, Icons.dns_outlined, '${info?['type'] ?? ''}', '${info?['version'] ?? ''}'.split('-').first),
                        const SizedBox(width: 8),
                        _stat(context, Icons.text_fields, '${info?['charset'] ?? ''}', 'Charset'),
                      ]),
                      const SizedBox(height: 12),
                      Row(children: [
                        Expanded(flex: 6, child: GradientButton(label: 'Create Database', icon: Icons.add, onPressed: _create)),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 4,
                          child: OutlinedButton.icon(
                            onPressed: _load,
                            icon: const Icon(Icons.refresh),
                            label: const Text('Refresh'),
                            style: OutlinedButton.styleFrom(foregroundColor: context.accent, side: BorderSide(color: context.accent, width: 1.4), minimumSize: const Size.fromHeight(54), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
                          ),
                        ),
                      ]),
                      const SizedBox(height: 12),
                      Row(children: [
                        Expanded(
                          child: TextField(
                            controller: _search,
                            onChanged: (_) => setState(() {}),
                            decoration: const InputDecoration(hintText: 'Search databases...', prefixIcon: Icon(Icons.search)),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Material(
                          color: context.panel,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: _sort == 'name' ? context.line : context.accent)),
                          child: InkWell(borderRadius: BorderRadius.circular(14), onTap: _sortSheet, child: SizedBox(width: 48, height: 48, child: Icon(Icons.filter_alt_outlined, color: _sort == 'name' ? null : context.accent))),
                        ),
                      ]),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: const Text('Show system databases'),
                        value: _showSystem,
                        onChanged: (v) => setState(() => _showSystem = v),
                      ),
                      Padding(padding: const EdgeInsets.only(top: 4), child: Text('Databases (${list.length})', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
                      const SizedBox(height: 6),
                      if (list.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('No databases found'))),
                      for (final d in list)
                        Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          decoration: BoxDecoration(color: context.panel, borderRadius: BorderRadius.circular(18), border: Border.all(color: context.line)),
                          child: ListTile(
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                            onTap: _selMode
                                ? () => setState(() {
                                      final n = '${d['name']}';
                                      if (!_sel.remove(n)) _sel.add(n);
                                    })
                                : () => _open('${d['name']}'),
                            leading: _selMode
                                ? Checkbox(
                                    value: _sel.contains('${d['name']}'),
                                    onChanged: (_) => setState(() {
                                      final n = '${d['name']}';
                                      if (!_sel.remove(n)) _sel.add(n);
                                    }),
                                  )
                                : Container(width: 42, height: 42, decoration: BoxDecoration(color: context.soft, borderRadius: BorderRadius.circular(13)), child: Icon(Icons.storage_rounded, color: context.accent, size: 22)),
                            title: Text('${d['name']}', style: const TextStyle(fontWeight: FontWeight.w800)),
                            subtitle: Text('${DbApi.n(d['tables']).toInt()} tables  -  ${fmtBytes(DbApi.n(d['size']))}'),
                            trailing: _selMode ? null : PopupMenuButton<String>(
                              onSelected: (v) {
                                final name = '${d['name']}';
                                if (v == 'open') _open(name);
                                if (v == 'sql') Workspace.I.open<void>(context, key: 'tool:sql:$name', title: 'SQL $name', icon: Icons.terminal, builder: (_) => SqlEditorScreen(db: name));
                                if (v == 'export') Navigator.push(context, MaterialPageRoute<void>(builder: (_) => ExportScreen(db: name)));
                                if (v == 'import') Navigator.push(context, MaterialPageRoute<void>(builder: (_) => ImportScreen(db: name))).then((_) => _load());
                                if (v == 'search') Navigator.push(context, MaterialPageRoute<void>(builder: (_) => DbSearchScreen(db: name)));
                                if (v == 'objects') Navigator.push(context, MaterialPageRoute<void>(builder: (_) => DbObjectsScreen(db: name)));
                                if (v == 'copy') copyDatabaseFlow(context, name).then((ok) {
                                  if (ok) _load();
                                });
                                if (v == 'collation') collationFlow(context, name, '${d['coll'] ?? ''}').then((ok) {
                                  if (ok) _load();
                                });
                                if (v == 'rename') _rename(name);
                                if (v == 'drop') _drop(name);
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(value: 'open', child: Text('Open')),
                                PopupMenuItem(value: 'sql', child: Text('SQL editor')),
                                PopupMenuItem(value: 'export', child: Text('Export')),
                                PopupMenuItem(value: 'import', child: Text('Import')),
                                PopupMenuItem(value: 'search', child: Text('Search in database')),
                                PopupMenuItem(value: 'objects', child: Text('Views, triggers and routines')),
                                PopupMenuItem(value: 'copy', child: Text('Copy...')),
                                PopupMenuItem(value: 'collation', child: Text('Change collation')),
                                PopupMenuItem(value: 'rename', child: Text('Rename')),
                                PopupMenuItem(value: 'drop', child: Text('Delete')),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
    );
  }

  Widget _noConnection() => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.storage_outlined, size: 56, color: context.accent),
              const SizedBox(height: 14),
              const Text('No MySQL connection saved yet', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 17)),
              const SizedBox(height: 8),
              Text(
                'Add a MySQL user that has access to your databases (created in cPanel). The app saves it on your server, the same way the M-Files web panel does.',
                textAlign: TextAlign.center,
                style: TextStyle(color: context.muted),
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: () async {
                  if (await showConnectionForm(context)) _load();
                },
                icon: const Icon(Icons.add),
                label: const Text('Add connection'),
              ),
            ],
          ),
        ),
      );

  Widget _stat(BuildContext context, IconData icon, String top, String bottom) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
          decoration: BoxDecoration(color: context.panel, borderRadius: BorderRadius.circular(18), border: Border.all(color: context.line)),
          child: Row(children: [
            Icon(icon, color: context.accent, size: 26),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(top, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
                Text(bottom, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.muted, fontSize: 11.5)),
              ]),
            ),
          ]),
        ),
      );
}
