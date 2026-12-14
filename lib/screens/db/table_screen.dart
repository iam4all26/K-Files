import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/api.dart';
import '../../core/db_api.dart';
import '../../ui/dialogs.dart';
import '../../ui/theme.dart';
import 'db_widgets.dart';
import 'export_screen.dart';
import 'row_editor_screen.dart';
import 'structure_editor.dart';
import 'table_filters.dart';
import 'sql_editor_screen.dart';

class TableScreen extends StatelessWidget {
  final String db;
  final String table;
  final int initialTab;
  /// Text to put in the Browse search box when the table opens (used by the database search).
  final String initialSearch;
  const TableScreen({super.key, required this.db, required this.table, this.initialTab = 0, this.initialSearch = ''});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      initialIndex: initialTab,
      child: Scaffold(
        appBar: AppBar(
          title: Text(table, overflow: TextOverflow.ellipsis),
          actions: [
            IconButton(
              tooltip: 'Export this table',
              icon: const Icon(Icons.file_download_outlined),
              onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => ExportScreen(db: db, table: table))),
            ),
          ],
          bottom: const TabBar(
            indicatorColor: kYellow,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            tabs: [Tab(text: 'Browse'), Tab(text: 'Structure'), Tab(text: 'SQL')],
          ),
        ),
        body: TabBarView(
          children: [
            BrowseTab(db: db, table: table, initialSearch: initialSearch),
            StructureTab(db: db, table: table),
            SqlEditorPane(initialDb: db, initialSql: 'SELECT * FROM `$table` LIMIT 50;'),
          ],
        ),
      ),
    );
  }
}

class BrowseTab extends StatefulWidget {
  final String db;
  final String table;
  final String initialSearch;
  const BrowseTab({super.key, required this.db, required this.table, this.initialSearch = ''});

  @override
  State<BrowseTab> createState() => _BrowseTabState();
}

class _BrowseTabState extends State<BrowseTab> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  Map<String, dynamic>? _data;
  bool _loading = true;
  String? _error;
  int _page = 1;
  int _per = 25;
  String _sort = '';
  bool _asc = true;
  final TextEditingController _search = TextEditingController();
  final Set<int> _sel = {};
  List<List<String>> _filters = [];

  // editing a cell in place
  int? _editR;
  int? _editC;
  final TextEditingController _editCtl = TextEditingController();
  final FocusNode _editFocus = FocusNode();
  bool _editNull = false;
  String? _editOriginal;
  bool _editSaving = false;

  @override
  void initState() {
    super.initState();
    _search.text = widget.initialSearch;
    _load();
  }

  @override
  void dispose() {
    _editCtl.dispose();
    _editFocus.dispose();
    _search.dispose();
    super.dispose();
  }

  void _cancelEdit() {
    FocusManager.instance.primaryFocus?.unfocus();
    if (mounted) {
      setState(() {
        _editR = null;
        _editC = null;
        _editNull = false;
        _editOriginal = null;
      });
    }
  }

  /// Saves one cell and updates the row on screen without reloading (the list keeps its place).
  Future<void> _saveCell(int r, int c, String name, Object? value) async {
    final key = _keyFor(r); // taken before the change, in case a key column is edited
    await DbApi.rowSave(widget.db, widget.table, 'update', {name: value}, key: key);
    final rows = _data?['rows'] as List?;
    if (rows != null && r < rows.length) (rows[r] as List)[c] = value;
    if (mounted) {
      setState(() {});
      toast(context, 'Saved');
    }
  }

  Future<void> _copyCell(int r, int c) async {
    final rows = _rows;
    if (r >= rows.length || c >= rows[r].length) return;
    final v = rows[r][c];
    if (v == null) {
      toast(context, 'This cell is NULL');
      return;
    }
    final text = '$v';
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) toast(context, text.length >= 1000 ? 'Copied (long values are shortened in this grid)' : 'Copied');
  }

  Future<void> _startEdit(int r, int c) async {
    final cols = _cols;
    final col = cols[c];
    final name = '${col['name']}';
    if (col['bin'] == true) {
      toast(context, 'Binary columns cannot be edited here.');
      return;
    }
    if (_keyCols.isEmpty) {
      toast(context, 'This table has no primary key, so its rows cannot be edited here.');
      return;
    }
    try {
      final row = await DbApi.rowGet(widget.db, widget.table, _keyFor(r)); // the full value, not the shortened one in the grid
      if (!mounted) return;
      final v = row[name];
      final text = v == null ? '' : '$v';
      if (text.contains('\n') || text.length > 200) {
        await _editInDialog(r, c, name, text, v == null, col['null'] == true);
        return;
      }
      setState(() {
        _editR = r;
        _editC = c;
        _editNull = v == null;
        _editOriginal = v == null ? null : text;
        _editCtl.text = text;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _editFocus.requestFocus();
      });
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _commitEdit() async {
    final r = _editR;
    final c = _editC;
    if (r == null || c == null || _editSaving) return;
    final name = '${_cols[c]['name']}';
    final String? newVal = _editNull ? null : _editCtl.text;
    final same = _editNull ? _editOriginal == null : (_editOriginal != null && _editOriginal == newVal);
    if (same) {
      _cancelEdit();
      return;
    }
    setState(() => _editSaving = true);
    try {
      await _saveCell(r, c, name, newVal);
      _cancelEdit();
    } catch (e) {
      if (mounted) await showError(context, e);
    } finally {
      if (mounted) setState(() => _editSaving = false);
    }
  }

  Future<void> _editInDialog(int r, int c, String name, String text, bool wasNull, bool nullable) async {
    final ctl = TextEditingController(text: text);
    var isNull = wasNull;
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text('Edit $name'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: ctl, enabled: !isNull, minLines: 4, maxLines: 10, keyboardType: TextInputType.multiline, autocorrect: false),
              if (nullable)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('NULL'),
                  value: isNull,
                  onChanged: (v) => setS(() => isNull = v ?? false),
                ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (go != true) return;
    final String? newVal = isNull ? null : ctl.text;
    if (isNull ? wasNull : (!wasNull && newVal == text)) return;
    try {
      await _saveCell(r, c, name, newVal);
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final d = await DbApi.browse(widget.db, widget.table, page: _page, per: _per, sort: _sort, dir: _asc ? 'ASC' : 'DESC', search: _search.text.trim(), filters: _filters);
      if (!mounted) return;
      setState(() {
        _data = d;
        _sel.clear();
        _editR = null;
        _editC = null;
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() { _loading = false; _error = e is ApiException ? e.message : '$e'; });
    }
  }

  List<Map<String, dynamic>> get _cols => ((_data?['columns'] as List?) ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  List<List<dynamic>> get _rows => ((_data?['rows'] as List?) ?? const []).map((r) => List<dynamic>.from(r as List)).toList();
  List<String> get _keyCols => (((_data?['key'] as Map?)?['cols']) as List? ?? const []).map((e) => '$e').toList();
  int get _total => DbApi.n(_data?['total']).toInt();
  int get _pages => _total == 0 ? 1 : ((_total + _per - 1) ~/ _per);

  Map<String, dynamic> _keyFor(int rowIndex) {
    final names = _cols.map((c) => '${c['name']}').toList();
    final row = _rows[rowIndex];
    return {for (final k in _keyCols) k: row[names.indexOf(k)]};
  }

  Future<void> _openEditor({int? rowIndex}) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute<bool>(
        builder: (_) => RowEditorScreen(db: widget.db, table: widget.table, columns: _cols, key0: rowIndex == null ? null : _keyFor(rowIndex)),
      ),
    );
    if (changed == true) await _load();
  }

  Future<void> _delete() async {
    final keys = _sel.map(_keyFor).toList();
    final ok = await confirmDialog(context, 'Delete rows', 'Delete ${keys.length} selected row(s)? This cannot be undone.', action: 'Delete', danger: true);
    if (!ok) return;
    try {
      final n = await DbApi.rowsDelete(widget.db, widget.table, keys);
      if (mounted) toast(context, 'Deleted $n row(s)');
      await _load();
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_loading && _data == null) return const Center(child: CircularProgressIndicator());
    if (_error != null) return ErrorPanel(message: _error!, onRetry: _load);
    final cols = _cols;
    final names = cols.map((c) => '${c['name']}').toList();
    final sortIdx = _sort.isEmpty ? null : names.indexOf(_sort);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: _search,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) {
                  _page = 1;
                  _load();
                },
                decoration: const InputDecoration(hintText: 'Search in table...', prefixIcon: Icon(Icons.search)),
              ),
            ),
            IconButton(
              tooltip: 'Filter rows',
              icon: Icon(_filters.isEmpty ? Icons.filter_alt_outlined : Icons.filter_alt, color: _filters.isEmpty ? null : context.accent),
              onPressed: () async {
                final r = await showFiltersDialog(context, names, _filters);
                if (r == null || !mounted) return;
                _filters = r;
                _page = 1;
                _load();
              },
            ),
            DropdownButton<int>(
              value: _per,
              underline: const SizedBox.shrink(),
              items: const [25, 50, 100, 250].map((n) => DropdownMenuItem(value: n, child: Text('$n rows'))).toList(),
              onChanged: (v) {
                _per = v ?? 25;
                _page = 1;
                _load();
              },
            ),
          ]),
        ),
        if (_filters.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: 6,
                runSpacing: 0,
                children: [
                  for (var i = 0; i < _filters.length; i++)
                    InputChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(filterText(_filters[i]), style: const TextStyle(fontSize: 12)),
                      onDeleted: () {
                        _filters = [..._filters]..removeAt(i);
                        _page = 1;
                        _load();
                      },
                    ),
                ],
              ),
            ),
          ),
        if (_editR != null && _editC != null && _editC! < cols.length)
          Container(
            width: double.infinity,
            color: context.soft,
            padding: const EdgeInsets.fromLTRB(12, 4, 8, 4),
            child: Row(children: [
              Expanded(child: Text('Editing ${cols[_editC!]['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13))),
              if (cols[_editC!]['null'] == true) ...[
                const Text('NULL', style: TextStyle(fontSize: 12)),
                Checkbox(visualDensity: VisualDensity.compact, value: _editNull, onChanged: (v) => setState(() => _editNull = v ?? false)),
              ],
              TextButton(onPressed: _editSaving ? null : _cancelEdit, child: const Text('Cancel')),
              FilledButton(
                style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
                onPressed: _editSaving ? null : _commitEdit,
                child: _editSaving ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Text('Save'),
              ),
            ]),
          ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _rows.isEmpty
                  ? const Center(child: Text('No rows'))
                  : DataGrid(
                      onDoubleTapCell: _startEdit,
                      onLongPressCell: _copyCell,
                      editRow: _editR,
                      editCol: _editC,
                      editController: _editCtl,
                      editFocus: _editFocus,
                      editEnabled: !_editNull,
                      onEditSubmit: _commitEdit,
                      columns: names,
                      rows: _rows,
                      keyColumns: _keyCols.toSet(),
                      sortIndex: sortIdx != null && sortIdx >= 0 ? sortIdx : null,
                      sortAsc: _asc,
                      onSort: (i) {
                        if (_sort == names[i]) {
                          _asc = !_asc;
                        } else {
                          _sort = names[i];
                          _asc = true;
                        }
                        _load();
                      },
                      selected: _sel,
                      onTapRow: (r) => setState(() {
                        if (!_sel.remove(r)) _sel.add(r);
                      }),
                    ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(onPressed: _page > 1 ? () { _page--; _load(); } : null, icon: const Icon(Icons.chevron_left)),
              Text('Page $_page of $_pages  -  ${_data?['approx'] == true ? '~' : ''}$_total rows', style: const TextStyle(fontSize: 13)),
              IconButton(onPressed: _page < _pages ? () { _page++; _load(); } : null, icon: const Icon(Icons.chevron_right)),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Row(children: [
              Expanded(child: OutlinedButton.icon(onPressed: () => _openEditor(), icon: const Icon(Icons.add), label: const Text('Insert'))),
              const SizedBox(width: 8),
              Expanded(child: OutlinedButton.icon(onPressed: _sel.length == 1 ? () => _openEditor(rowIndex: _sel.first) : null, icon: const Icon(Icons.edit_outlined), label: const Text('Edit'))),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _sel.isNotEmpty ? _delete : null,
                  style: OutlinedButton.styleFrom(foregroundColor: Colors.red.shade400),
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Delete'),
                ),
              ),
            ]),
          ),
        ),
      ],
    );
  }
}

class StructureTab extends StatefulWidget {
  final String db;
  final String table;
  const StructureTab({super.key, required this.db, required this.table});

  @override
  State<StructureTab> createState() => _StructureTabState();
}

class _StructureTabState extends State<StructureTab> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  Map<String, dynamic>? _s;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final s = await DbApi.structure(widget.db, widget.table);
      if (mounted) setState(() => _s = s);
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : '$e');
    }
  }

  Widget _chip(BuildContext context, String t, {Color? color}) => Container(
        margin: const EdgeInsets.only(right: 6, top: 4),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: (color ?? context.accent).withOpacity(0.15), borderRadius: BorderRadius.circular(8)),
        child: Text(t, style: TextStyle(fontSize: 11, color: color ?? context.accent, fontWeight: FontWeight.w600)),
      );

  Widget _title(String t) => Padding(padding: const EdgeInsets.fromLTRB(4, 16, 4, 6), child: Text(t, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)));

  Widget _head(String t, {VoidCallback? onAdd, String addLabel = 'Add'}) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 12, 0, 2),
        child: Row(children: [
          Expanded(child: Text(t, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16))),
          if (onAdd != null) TextButton.icon(onPressed: onAdd, icon: const Icon(Icons.add, size: 18), label: Text(addLabel)),
        ]),
      );

  Future<void> _run(Future<void> Function() f) async {
    try {
      await f();
      await _load();
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _addColumn(List<String> names, {String? after}) async {
    final r = await Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute<Map<String, dynamic>>(
        builder: (_) => ColumnEditorScreen(title: 'Add column', others: names, showIndex: true, showPlacement: true, afterColumn: after),
      ),
    );
    if (r == null || !mounted) return;
    await _run(() => DbApi.alterColumn(widget.db, widget.table, 'add', Map<String, dynamic>.from(r['col'] as Map), pos: '${r['pos']}', after: '${r['after']}'));
  }

  Future<void> _editColumn(Map<String, dynamic> c, List<String> names) async {
    final old = '${c['Field']}';
    final r = await Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute<Map<String, dynamic>>(
        builder: (_) => ColumnEditorScreen(title: 'Edit column', initial: columnFromShow(c), others: names.where((n) => n != old).toList(), showPlacement: true),
      ),
    );
    if (r == null || !mounted) return;
    await _run(() => DbApi.alterColumn(widget.db, widget.table, 'change', Map<String, dynamic>.from(r['col'] as Map), old: old, pos: '${r['pos']}', after: '${r['after']}'));
  }

  Future<void> _dropColumn(Map<String, dynamic> c) async {
    final name = '${c['Field']}';
    final ok = await confirmDialog(context, 'Delete column', 'Column "$name" and all the data in it will be deleted permanently. This cannot be undone.', action: 'Delete', danger: true);
    if (!ok || !mounted) return;
    await _run(() => DbApi.alterColumn(widget.db, widget.table, 'drop', <String, dynamic>{}, old: name));
  }

  Future<void> _addIndex(List<String> names) async {
    final r = await showIndexDialog(context, names);
    if (r == null || !mounted) return;
    await _run(() => DbApi.indexAdd(widget.db, widget.table, '${r['kind']}', '${r['name']}', List<String>.from(r['cols'] as List)));
  }

  Future<void> _dropIndex(String name) async {
    final ok = await confirmDialog(context, 'Delete index', 'Index "$name" will be deleted. The data stays, lookups may become slower.', action: 'Delete', danger: true);
    if (!ok || !mounted) return;
    await _run(() => DbApi.indexDrop(widget.db, widget.table, name));
  }

  Future<void> _addFk(List<String> names) async {
    final r = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => FkDialog(db: widget.db, table: widget.table, cols: names));
    if (r == null || !mounted) return;
    await _run(() => DbApi.fkAdd(widget.db, widget.table, r));
  }

  Future<void> _dropFk(String name) async {
    final ok = await confirmDialog(context, 'Delete relation', 'Relation "$name" will be deleted.', action: 'Delete', danger: true);
    if (!ok || !mounted) return;
    await _run(() => DbApi.fkDrop(widget.db, widget.table, name));
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_error != null) return ErrorPanel(message: _error!, onRetry: _load);
    final s = _s;
    if (s == null) return const Center(child: CircularProgressIndicator());
    List<Map<String, dynamic>> l(dynamic v) => (v as List? ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final cols = l(s['columns']);
    final idx = l(s['indexes']);
    final fks = l(s['fks']);
    final editable = s['view'] != true;
    final names = [for (final c in cols) '${c['Field']}'];
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        _head('Columns (${cols.length})', onAdd: editable ? () => _addColumn(names) : null, addLabel: 'Add column'),
        for (final c in cols)
          Card(
            elevation: 0,
            color: context.cardBg,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: context.line)),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    if ('${c['Key']}' == 'PRI') const Padding(padding: EdgeInsets.only(right: 6), child: Icon(Icons.vpn_key, size: 16, color: kYellow)),
                    Expanded(child: Text('${c['Field']}', style: const TextStyle(fontWeight: FontWeight.w600))),
                    Text('${c['Type']}', style: TextStyle(color: context.muted, fontFamily: 'JetBrainsMono', fontSize: 12)),
                    if (editable)
                      PopupMenuButton<String>(
                        padding: EdgeInsets.zero,
                        onSelected: (v) {
                          if (v == 'edit') _editColumn(c, names);
                          if (v == 'after') _addColumn(names, after: '${c['Field']}');
                          if (v == 'drop') _dropColumn(c);
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'edit', child: Text('Edit column')),
                          PopupMenuItem(value: 'after', child: Text('Add column after this')),
                          PopupMenuItem(value: 'drop', child: Text('Delete column')),
                        ],
                      ),
                  ]),
                  Wrap(children: [
                    _chip(context, '${c['Null']}' == 'YES' ? 'NULL' : 'NOT NULL'),
                    if ('${c['Key']}'.isNotEmpty) _chip(context, '${c['Key']}'),
                    if (c['Default'] != null) _chip(context, 'default: ${c['Default']}'),
                    if ('${c['Extra'] ?? ''}'.isNotEmpty) _chip(context, '${c['Extra']}'),
                    if (c['Collation'] != null) _chip(context, '${c['Collation']}'),
                  ]),
                  if ('${c['Comment'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text('${c['Comment']}', style: TextStyle(color: context.muted, fontSize: 12))),
                ],
              ),
            ),
          ),
        _head('Indexes (${idx.length})', onAdd: editable ? () => _addIndex(names) : null, addLabel: 'Add index'),
        if (idx.isEmpty) Padding(padding: const EdgeInsets.all(4), child: Text('No indexes', style: TextStyle(color: context.muted))),
        for (final i in idx)
          ListTile(
            dense: true,
            leading: Icon(Icons.key, color: context.accent, size: 20),
            title: Text('${i['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text('${(i['cols'] as List?)?.join(', ') ?? ''}  -  ${i['unique'] == true ? 'unique' : 'not unique'}  -  ${i['type']}'),
            trailing: editable ? IconButton(tooltip: 'Delete index', icon: const Icon(Icons.delete_outline, size: 20), onPressed: () => _dropIndex('${i['name']}')) : null,
          ),
        if (fks.isNotEmpty || editable) _head('Relations (${fks.length})', onAdd: editable ? () => _addFk(names) : null, addLabel: 'Add relation'),
        for (final f in fks)
          ListTile(
            dense: true,
            leading: Icon(Icons.link, color: context.accent, size: 20),
            title: Text('${f['col']}  ->  ${f['rtbl']}.${f['rcol']}', style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text('${f['name']}  -  on update ${f['upd']}, on delete ${f['del']}'),
            trailing: editable ? IconButton(tooltip: 'Delete relation', icon: const Icon(Icons.delete_outline, size: 20), onPressed: () => _dropFk('${f['name']}')) : null,
          ),
        _title('Create statement'),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: const Color(0xFF14121F), borderRadius: BorderRadius.circular(12)),
          child: SelectableText('${s['create'] ?? ''}', style: const TextStyle(fontFamily: 'JetBrainsMono', fontSize: 12, color: Color(0xFFE6E1F5), height: 1.4)),
        ),
        const SizedBox(height: 20),
      ],
    );
  }
}
