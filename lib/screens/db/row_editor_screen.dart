import 'package:flutter/material.dart';

import '../../core/db_api.dart';
import '../../ui/dialogs.dart';
import '../../ui/kit.dart';
import '../../ui/theme.dart';

/// Inserts a new row (key0 == null) or edits an existing one.
class RowEditorScreen extends StatefulWidget {
  final String db;
  final String table;
  final List<Map<String, dynamic>> columns;
  final Map<String, dynamic>? key0;
  const RowEditorScreen({super.key, required this.db, required this.table, required this.columns, this.key0});

  @override
  State<RowEditorScreen> createState() => _RowEditorScreenState();
}

class _RowEditorScreenState extends State<RowEditorScreen> {
  final Map<String, TextEditingController> _ctl = {};
  final Map<String, bool> _isNull = {};
  Map<String, dynamic> _orig = {};
  bool _loading = true;
  bool _saving = false;
  String? _error;

  bool get _isInsert => widget.key0 == null;

  @override
  void initState() {
    super.initState();
    for (final c in widget.columns) {
      _ctl['${c['name']}'] = TextEditingController();
      _isNull['${c['name']}'] = false;
    }
    _load();
  }

  Future<void> _load() async {
    if (_isInsert) {
      setState(() => _loading = false);
      return;
    }
    try {
      final row = await DbApi.rowGet(widget.db, widget.table, widget.key0!);
      _orig = row;
      for (final c in widget.columns) {
        final n = '${c['name']}';
        final v = row[n];
        _isNull[n] = v == null;
        _ctl[n]!.text = v == null ? '' : '$v';
      }
      if (mounted) setState(() => _loading = false);
    } catch (e) {
      if (mounted) setState(() { _loading = false; _error = e.toString(); });
    }
  }

  bool _auto(Map<String, dynamic> c) => '${c['extra']}'.toLowerCase().contains('auto_increment');
  bool _bin(Map<String, dynamic> c) => c['bin'] == true;

  Future<void> _save() async {
    final data = <String, dynamic>{};
    for (final c in widget.columns) {
      final n = '${c['name']}';
      if (_bin(c)) continue;
      final isNull = _isNull[n] == true;
      final text = _ctl[n]!.text;
      if (_isInsert) {
        if (isNull) {
          data[n] = null;
        } else if (text.isNotEmpty) {
          data[n] = text;
        }
      } else {
        final before = _orig[n];
        final same = isNull ? before == null : (before != null && '$before' == text);
        if (!same) data[n] = isNull ? null : text;
      }
    }
    if (!_isInsert && data.isEmpty) {
      Navigator.pop(context, false);
      return;
    }
    setState(() => _saving = true);
    try {
      await DbApi.rowSave(widget.db, widget.table, _isInsert ? 'insert' : 'update', data, key: widget.key0 ?? const {});
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) await showError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canSave = !(_saving || _loading || _error != null);
    return Scaffold(
      backgroundColor: context.bg,
      appBar: AppBar(title: Row(children: [Icon(_isInsert ? Icons.add_box_outlined : Icons.edit_outlined, size: 22), const SizedBox(width: 10), Text(_isInsert ? 'Insert row' : 'Edit row')])),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Panel(child: SelectableText(_error!, textAlign: TextAlign.center))))
              : ListView(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
                  children: [
                    for (final c in widget.columns) _field(c),
                    if (_isInsert) Padding(padding: const EdgeInsets.fromLTRB(4, 0, 4, 0), child: Text('Empty fields are left out, so the column default is used.', style: TextStyle(fontSize: 12, color: context.muted))),
                  ],
                ),
      bottomNavigationBar: _loading || _error != null
          ? null
          : SafeArea(
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                decoration: BoxDecoration(color: context.bg, border: Border(top: BorderSide(color: context.line))),
                child: GradientButton(label: _isInsert ? 'Insert row' : 'Save changes', icon: Icons.save_outlined, busy: _saving, onPressed: canSave ? _save : null),
              ),
            ),
    );
  }

  Widget _pill(String t, {Color? bg, Color? fg}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: bg ?? context.soft, borderRadius: BorderRadius.circular(99)),
        child: Text(t, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: fg ?? context.accent)),
      );

  Widget _field(Map<String, dynamic> c) {
    final n = '${c['name']}';
    final bin = _bin(c);
    final isNull = _isNull[n] == true;
    final multi = c['text'] == true;
    final hint = _isInsert ? (_auto(c) ? 'auto' : (c['default'] != null ? 'default: ${c['default']}' : '')) : '';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Panel(
        padding: const EdgeInsets.fromLTRB(14, 10, 10, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(
                child: Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text(n, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                  _pill('${c['type']}'),
                  if (c['key'] == 'PRI') _pill('PRIMARY', bg: const Color(0x40F6C101), fg: const Color(0xFF9A7500)),
                ]),
              ),
              if (c['null'] == true && !bin)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Text('NULL', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: context.muted)),
                  Checkbox(value: isNull, onChanged: (v) => setState(() => _isNull[n] = v ?? false)),
                ]),
            ]),
            const SizedBox(height: 6),
            TextField(
              controller: _ctl[n],
              enabled: !bin && !isNull,
              minLines: multi ? 3 : 1,
              maxLines: multi ? 10 : 1,
              keyboardType: multi ? TextInputType.multiline : (c['num'] == true ? const TextInputType.numberWithOptions(decimal: true, signed: true) : TextInputType.text),
              autocorrect: false,
              decoration: InputDecoration(hintText: bin ? 'Binary data cannot be edited here' : (isNull ? 'NULL' : hint)),
            ),
          ],
        ),
      ),
    );
  }
}
