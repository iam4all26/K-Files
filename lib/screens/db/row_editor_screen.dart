import 'package:flutter/material.dart';

import '../../core/db_api.dart';
import '../../ui/dialogs.dart';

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
    return Scaffold(
      appBar: AppBar(
        title: Text(_isInsert ? 'Insert row' : 'Edit row'),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: const Color(0xFF3B1AA8)),
              onPressed: _saving || _loading || _error != null ? null : _save,
              icon: const Icon(Icons.save_outlined, size: 18),
              label: const Text('Save'),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!)))
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    for (final c in widget.columns) _field(c),
                    if (_isInsert) const Padding(padding: EdgeInsets.only(top: 8), child: Text('Empty fields are left out, so the column default is used.', style: TextStyle(fontSize: 12))),
                    const SizedBox(height: 24),
                  ],
                ),
    );
  }

  Widget _field(Map<String, dynamic> c) {
    final n = '${c['name']}';
    final bin = _bin(c);
    final isNull = _isNull[n] == true;
    final multi = c['text'] == true;
    final hint = _isInsert ? (_auto(c) ? 'auto' : (c['default'] != null ? 'default: ${c['default']}' : '')) : '';
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              child: Text.rich(TextSpan(children: [
                TextSpan(text: n, style: const TextStyle(fontWeight: FontWeight.w600)),
                TextSpan(text: '   ${c['type']}${c['key'] == 'PRI' ? '  PRIMARY' : ''}', style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor)),
              ])),
            ),
            if (c['null'] == true && !bin)
              Row(mainAxisSize: MainAxisSize.min, children: [
                const Text('NULL', style: TextStyle(fontSize: 12)),
                Checkbox(value: isNull, onChanged: (v) => setState(() => _isNull[n] = v ?? false)),
              ]),
          ]),
          const SizedBox(height: 4),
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
    );
  }
}
