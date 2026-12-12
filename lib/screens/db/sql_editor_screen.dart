import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/api.dart';
import '../../core/db_api.dart';
import '../../core/storage.dart';
import '../../editor/highlighter.dart';
import '../../ui/dialogs.dart';
import '../../ui/download_actions.dart';
import '../../ui/theme.dart';
import 'db_widgets.dart';

class SqlEditorScreen extends StatelessWidget {
  final String db;
  final String initialSql;
  const SqlEditorScreen({super.key, this.db = '', this.initialSql = ''});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('SQL Editor')),
      body: SqlEditorPane(initialDb: db, initialSql: initialSql),
    );
  }
}

class SqlEditorPane extends StatefulWidget {
  final String initialDb;
  final String initialSql;
  const SqlEditorPane({super.key, this.initialDb = '', this.initialSql = ''});

  @override
  State<SqlEditorPane> createState() => _SqlEditorPaneState();
}

class _SqlEditorPaneState extends State<SqlEditorPane> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  final CodeController _ctl = CodeController();
  final FocusNode _focus = FocusNode();
  String _db = '';
  List<String> _dbNames = [];
  List<Map<String, dynamic>> _results = [];
  bool _running = false;
  String? _error;
  int _ms = 0;

  @override
  void initState() {
    super.initState();
    _db = widget.initialDb;
    _ctl.lang = kLangs['sql']!;
    _ctl.text = widget.initialSql;
    _loadDbs();
  }

  @override
  void dispose() {
    _ctl.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _loadDbs() async {
    try {
      final l = await DbApi.databases();
      if (mounted) setState(() => _dbNames = l.map((d) => '${d['name']}').toList());
    } catch (_) {}
  }

  Future<void> _run({bool selection = false}) async {
    var sql = _ctl.text;
    final sel = _ctl.selection;
    if (selection && sel.isValid && !sel.isCollapsed) sql = sql.substring(sel.start, sel.end);
    sql = sql.trim();
    if (sql.isEmpty) return;
    final danger = RegExp(r'^\s*(drop|truncate)\b', caseSensitive: false, multiLine: true).hasMatch(sql);
    if (danger) {
      final ok = await confirmDialog(context, 'Run this statement?', 'The SQL contains DROP or TRUNCATE. This cannot be undone.', action: 'Run', danger: true);
      if (!ok) return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _running = true;
      _error = null;
    });
    final t0 = DateTime.now();
    try {
      final r = await DbApi.runSql(_db, sql);
      final list = (r['results'] as List? ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      Prefs.addSqlHistory(sql);
      if (mounted) {
        setState(() {
          _results = list;
          _ms = DateTime.now().difference(t0).inMilliseconds;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : '$e');
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  Future<void> _exportResult(String format) async {
    var sql = _ctl.text;
    final sel = _ctl.selection;
    if (sel.isValid && !sel.isCollapsed) sql = sql.substring(sel.start, sel.end);
    sql = sql.trim();
    if (sql.isEmpty) {
      toast(context, 'Write a SELECT query first.');
      return;
    }
    if (_db.isEmpty) {
      toast(context, 'Choose a database first.');
      return;
    }
    try {
      final dir = await downloadDir();
      final target = await uniqueLocalPath(dir, 'query_${DateTime.now().millisecondsSinceEpoch ~/ 1000}.$format');
      if (!mounted) return;
      final ok = await runWithProgress<bool>(context, 'Exporting result', (c) async {
        c.update(null, 'Running query...');
        await DbApi.exportQuery(target, db: _db, sql: sql, format: format, onProgress: c.update, cancel: c.token);
        return true;
      });
      if (ok != true) return;
      if (mounted) await showSavedFileSheet(context, target, title: 'Export complete');
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  // ----- copy, paste and friends

  bool get _hasSelection => _ctl.selection.isValid && !_ctl.selection.isCollapsed;

  Future<void> _copyText() async {
    final t = _hasSelection ? _ctl.text.substring(_ctl.selection.start, _ctl.selection.end) : _ctl.text;
    if (t.isEmpty) {
      toast(context, 'Nothing to copy');
      return;
    }
    final sel = _hasSelection;
    await Clipboard.setData(ClipboardData(text: t));
    if (mounted) toast(context, sel ? 'Selection copied' : 'Whole query copied');
  }

  Future<void> _cutText() async {
    if (_ctl.text.isEmpty) return;
    final all = !_hasSelection;
    final start = all ? 0 : _ctl.selection.start;
    final end = all ? _ctl.text.length : _ctl.selection.end;
    await Clipboard.setData(ClipboardData(text: _ctl.text.substring(start, end)));
    _ctl.value = TextEditingValue(text: _ctl.text.replaceRange(start, end, ''), selection: TextSelection.collapsed(offset: start));
    if (mounted) toast(context, all ? 'Whole query cut' : 'Selection cut');
  }

  Future<void> _pasteText() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    final t = d?.text ?? '';
    if (t.isEmpty) {
      if (mounted) toast(context, 'The clipboard is empty');
      return;
    }
    final v = _ctl.value;
    final sel = v.selection.isValid ? v.selection : TextSelection.collapsed(offset: v.text.length);
    _ctl.value = TextEditingValue(text: v.text.replaceRange(sel.start, sel.end, t), selection: TextSelection.collapsed(offset: sel.start + t.length));
    _focus.requestFocus();
  }

  void _selectAll() {
    _ctl.selection = TextSelection(baseOffset: 0, extentOffset: _ctl.text.length);
    _focus.requestFocus();
  }

  Future<void> _clearText() async {
    if (_ctl.text.isEmpty) return;
    final ok = await confirmDialog(context, 'Clear the editor?', 'The whole query will be removed.', action: 'Clear');
    if (ok) _ctl.clear();
  }

  Future<void> _copyCell(dynamic v) async {
    if (v == null) {
      toast(context, 'This cell is NULL');
      return;
    }
    await Clipboard.setData(ClipboardData(text: '$v'));
    if (mounted) toast(context, 'Copied');
  }

  Future<void> _copyResult(List<String> cols, List<List<dynamic>> rows, String fmt) async {
    String cell(dynamic v, String d) {
      final s = v == null ? '' : '$v';
      if (d == ',') {
        return (s.contains(',') || s.contains('"') || s.contains('\n') || s.contains('\r')) ? '"${s.replaceAll('"', '""')}"' : s;
      }
      return s.replaceAll('\t', ' ').replaceAll('\n', ' ').replaceAll('\r', ' ');
    }

    String out;
    if (fmt == 'json') {
      out = const JsonEncoder.withIndent('  ').convert([
        for (final r in rows) {for (var i = 0; i < cols.length; i++) cols[i]: i < r.length ? r[i] : null},
      ]);
    } else {
      final d = fmt == 'csv' ? ',' : '\t';
      out = [
        cols.map((c) => cell(c, d)).join(d),
        for (final r in rows) [for (var i = 0; i < cols.length; i++) cell(i < r.length ? r[i] : null, d)].join(d),
      ].join('\n');
    }
    await Clipboard.setData(ClipboardData(text: out));
    if (mounted) toast(context, '${rows.length} row(s) copied as ${fmt.toUpperCase()}');
  }

  Widget _editBar() {
    Widget b(IconData icon, String label, VoidCallback onTap) => InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 18, color: context.accent),
              const SizedBox(width: 5),
              Text(label, style: const TextStyle(fontSize: 13)),
            ]),
          ),
        );
    return SizedBox(
      height: 42,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        children: [
          b(Icons.content_paste, 'Paste', _pasteText),
          b(Icons.copy, 'Copy', _copyText),
          b(Icons.content_cut, 'Cut', _cutText),
          b(Icons.select_all, 'Select all', _selectAll),
          b(Icons.delete_sweep_outlined, 'Clear', _clearText),
        ],
      ),
    );
  }

  Future<void> _history() async {
    final h = await Prefs.sqlHistory();
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.7),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: const Text('History', style: TextStyle(fontWeight: FontWeight.w600)),
                trailing: TextButton(
                  onPressed: () async {
                    await Prefs.clearSqlHistory();
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  child: const Text('Clear'),
                ),
              ),
              const Divider(height: 1),
              if (h.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('No queries yet')),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: h.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) => ListTile(
                    dense: true,
                    title: Text(h[i], maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontFamily: 'JetBrainsMono', fontSize: 12)),
                    onTap: () {
                      _ctl.text = h[i];
                      Navigator.pop(ctx);
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _resultCard(Map<String, dynamic> r) {
    final type = '${r['type']}';
    final ms = '${r['ms'] ?? 0} ms';
    if (type == 'error') {
      return Card(
        elevation: 0,
        color: context.isDark ? const Color(0xFF3B1D1D) : const Color(0xFFFDECEA),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Error ${r['code'] ?? ''}', style: TextStyle(fontWeight: FontWeight.w600, color: context.isDark ? Colors.red.shade200 : Colors.red.shade800)),
            const SizedBox(height: 4),
            SelectableText('${r['error']}'),
            const SizedBox(height: 6),
            Text('${r['sql']}', maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: 'JetBrainsMono', fontSize: 11, color: context.muted)),
          ]),
        ),
      );
    }
    if (type == 'ok') {
      return Card(
        elevation: 0,
        color: context.cardBg,
        child: ListTile(
          leading: const Icon(Icons.check_circle, color: Color(0xFF2E7D32)),
          title: Text('Query OK, ${r['affected']} row(s) affected'),
          subtitle: Text('$ms\n${r['sql']}', maxLines: 3, overflow: TextOverflow.ellipsis),
        ),
      );
    }
    final cols = ((r['columns'] as List?) ?? const []).map((e) => '$e').toList();
    final rows = ((r['rows'] as List?) ?? const []).map((e) => List<dynamic>.from(e as List)).toList();
    final h = (rows.length * 40.0 + 46).clamp(120.0, 320.0).toDouble();
    return Card(
      elevation: 0,
      color: context.cardBg,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 4, 0),
            child: Row(children: [
              Expanded(
                child: Text('${r['count']} row(s)${r['truncated'] == true ? ' (limited to 1000)' : ''}  -  $ms', style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
              PopupMenuButton<String>(
                tooltip: 'Copy result',
                icon: const Icon(Icons.copy_all_outlined),
                onSelected: (f) => _copyResult(cols, rows, f),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'csv', child: Text('Copy as CSV')),
                  PopupMenuItem(value: 'tsv', child: Text('Copy as TSV (for sheets)')),
                  PopupMenuItem(value: 'json', child: Text('Copy as JSON')),
                ],
              ),
            ]),
          ),
          SizedBox(height: h, child: DataGrid(columns: cols, rows: rows, onLongPressCell: (rr, cc) => _copyCell(rows[rr][cc]))),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Row(children: [
            Expanded(
              child: PopupMenuButton<String>(
                onSelected: (v) => setState(() => _db = v),
                itemBuilder: (_) => [for (final n in _dbNames) PopupMenuItem(value: n, child: Text(n))],
                child: InputDecorator(
                  decoration: const InputDecoration(labelText: 'Database', suffixIcon: Icon(Icons.arrow_drop_down)),
                  child: Text(_db.isEmpty ? 'None selected' : _db, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ),
            ),
            IconButton(tooltip: 'History', icon: const Icon(Icons.history), onPressed: _history),
            PopupMenuButton<String>(
              tooltip: 'Export result',
              icon: const Icon(Icons.file_download_outlined),
              onSelected: _exportResult,
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'csv', child: Text('Export result as CSV')),
                PopupMenuItem(value: 'json', child: Text('Export result as JSON')),
                PopupMenuItem(value: 'txt', child: Text('Export result as text')),
              ],
            ),
          ]),
        ),
        _editBar(),
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: const Color(0xFF14121F), borderRadius: BorderRadius.circular(12)),
          padding: const EdgeInsets.all(10),
          child: TextField(
            controller: _ctl,
            focusNode: _focus,
            minLines: 5,
            maxLines: 10,
            keyboardType: TextInputType.multiline,
            autocorrect: false,
            enableSuggestions: false,
            cursorColor: const Color(0xFFB9A2FF),
            style: const TextStyle(fontFamily: 'JetBrainsMono', fontSize: 13, height: 1.45, color: Color(0xFFE6E1F5)),
            decoration: const InputDecoration(isCollapsed: true, border: InputBorder.none, hintText: 'SELECT * FROM table;', hintStyle: TextStyle(color: Color(0xFF7A83A8))),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Row(children: [
            Expanded(child: FilledButton.icon(onPressed: _running ? null : () => _run(), icon: _running ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.play_arrow), label: const Text('Run'))),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _running ? null : () => _run(selection: true),
                icon: const Icon(Icons.play_arrow_outlined),
                label: const Text('Run selection'),
                style: OutlinedButton.styleFrom(foregroundColor: context.accent, side: BorderSide(color: context.accent), minimumSize: const Size.fromHeight(40)),
              ),
            ),
          ]),
        ),
        Expanded(
          child: _error != null
              ? Padding(padding: const EdgeInsets.all(16), child: Text(_error!))
              : _results.isEmpty
                  ? Center(child: Text(_running ? 'Running...' : 'Results appear here', style: TextStyle(color: context.muted)))
                  : ListView(
                      padding: const EdgeInsets.all(12),
                      children: [
                        for (final r in _results) _resultCard(r),
                        Padding(padding: const EdgeInsets.all(8), child: Text('Total time $_ms ms', style: TextStyle(color: context.muted, fontSize: 12))),
                      ],
                    ),
        ),
      ],
    );
  }
}
