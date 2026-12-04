import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/db_api.dart';
import '../../core/storage.dart';
import '../../ui/dialogs.dart';
import '../../ui/download_actions.dart';
import '../../ui/theme.dart';
import 'db_widgets.dart';

class ExportScreen extends StatefulWidget {
  final String db;
  const ExportScreen({super.key, required this.db});

  @override
  State<ExportScreen> createState() => _ExportScreenState();
}

class _ExportScreenState extends State<ExportScreen> {
  List<String> _tables = [];
  final Set<String> _sel = {};
  bool _loading = true;
  String? _error;
  String _format = 'sql';
  bool _structure = true;
  bool _data = true;
  bool _drop = true;
  bool _createDb = false;
  bool _gzip = false;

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
      if (!mounted) return;
      setState(() {
        _tables = t.map((e) => '${e['name']}').toList();
        _sel
          ..clear()
          ..addAll(_tables);
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() { _loading = false; _error = e is ApiException ? e.message : '$e'; });
    }
  }

  Future<void> _export() async {
    if (_sel.isEmpty) {
      toast(context, 'Select at least one table.');
      return;
    }
    final isSql = _format == 'sql';
    if (isSql && !_structure && !_data) {
      toast(context, 'Choose structure, data or both.');
      return;
    }
    final stamp = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final ts = '${stamp.year}${two(stamp.month)}${two(stamp.day)}_${two(stamp.hour)}${two(stamp.minute)}${two(stamp.second)}';
    final base = _sel.length == 1 ? '${widget.db}_${_sel.first}' : widget.db;
    final name = '${base}_$ts.$_format${_gzip ? '.gz' : ''}';
    try {
      final dir = await downloadDir();
      final target = await uniqueLocalPath(dir, name);
      if (!mounted) return;
      final ok = await runWithProgress<bool>(context, 'Exporting', (c) async {
        c.update(null, 'Preparing ${_sel.length} table(s)...');
        await DbApi.exportTables(
          target,
          db: widget.db,
          tables: _tables.where(_sel.contains).toList(),
          opts: {
            'format': _format,
            'structure': _structure,
            'data': isSql ? _data : true,
            'drop': _drop,
            'create_db': _createDb,
            'gzip': _gzip,
            'batch': 100,
          },
          onProgress: c.update,
          cancel: c.token,
        );
        return true;
      });
      if (ok != true) return;
      if (mounted) await showSavedFileSheet(context, target, title: 'Export complete');
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isSql = _format == 'sql';
    return Scaffold(
      appBar: AppBar(title: Text('Export: ${widget.db}', overflow: TextOverflow.ellipsis)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? ErrorPanel(message: _error!, onRetry: _load)
              : Column(
                  children: [
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.all(12),
                        children: [
                          const Text('Format', style: TextStyle(fontWeight: FontWeight.w600)),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            children: [
                              for (final f in const ['sql', 'csv', 'json', 'txt'])
                                ChoiceChip(label: Text(f.toUpperCase()), selected: _format == f, onSelected: (_) => setState(() => _format = f)),
                            ],
                          ),
                          if (isSql) ...[
                            SwitchListTile(contentPadding: EdgeInsets.zero, dense: true, title: const Text('Include structure'), value: _structure, onChanged: (v) => setState(() => _structure = v)),
                            SwitchListTile(contentPadding: EdgeInsets.zero, dense: true, title: const Text('Include data'), value: _data, onChanged: (v) => setState(() => _data = v)),
                            SwitchListTile(contentPadding: EdgeInsets.zero, dense: true, title: const Text('Add DROP TABLE IF EXISTS'), value: _drop, onChanged: (v) => setState(() => _drop = v)),
                            SwitchListTile(contentPadding: EdgeInsets.zero, dense: true, title: const Text('Add CREATE DATABASE'), value: _createDb, onChanged: (v) => setState(() => _createDb = v)),
                          ],
                          SwitchListTile(contentPadding: EdgeInsets.zero, dense: true, title: const Text('Compress (gzip)'), value: _gzip, onChanged: (v) => setState(() => _gzip = v)),
                          const Divider(),
                          Row(children: [
                            Expanded(child: Text('Tables (${_sel.length} of ${_tables.length})', style: const TextStyle(fontWeight: FontWeight.w600))),
                            TextButton(
                              onPressed: () => setState(() {
                                if (_sel.length == _tables.length) {
                                  _sel.clear();
                                } else {
                                  _sel.addAll(_tables);
                                }
                              }),
                              child: Text(_sel.length == _tables.length ? 'Select none' : 'Select all'),
                            ),
                          ]),
                          for (final t in _tables)
                            CheckboxListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              controlAffinity: ListTileControlAffinity.leading,
                              title: Text(t),
                              value: _sel.contains(t),
                              onChanged: (v) => setState(() {
                                if (v == true) {
                                  _sel.add(t);
                                } else {
                                  _sel.remove(t);
                                }
                              }),
                            ),
                        ],
                      ),
                    ),
                    SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: SizedBox(
                          width: double.infinity,
                          height: 48,
                          child: FilledButton.icon(onPressed: _export, icon: const Icon(Icons.file_download_outlined), label: const Text('Export')),
                        ),
                      ),
                    ),
                  ],
                ),
    );
  }
}
