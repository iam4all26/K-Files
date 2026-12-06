import 'dart:convert';

import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/csv.dart';
import '../core/models.dart';
import '../ui/theme.dart';
import 'db/db_widgets.dart';

/// Shows a CSV or TSV file as a table. Reads the first 2 MB only.
class CsvPreviewScreen extends StatefulWidget {
  final FileEntry entry;
  const CsvPreviewScreen({super.key, required this.entry});

  @override
  State<CsvPreviewScreen> createState() => _CsvPreviewScreenState();
}

class _CsvPreviewScreenState extends State<CsvPreviewScreen> {
  List<List<String>> _rows = [];
  bool _loading = true;
  bool _header = true;
  bool _cut = false;
  String? _error;
  String _delim = ',';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      const cap = 2 * 1024 * 1024;
      final bytes = await ApiClient.I.fetchRange(widget.entry.path, 0, cap - 1);
      _cut = widget.entry.size > bytes.length;
      var text = utf8.decode(bytes, allowMalformed: true);
      if (_cut) {
        final nl = text.lastIndexOf('\n');
        if (nl > 0) text = text.substring(0, nl); // drop the half line at the end
      }
      if (text.startsWith('\uFEFF')) text = text.substring(1);
      _delim = widget.entry.ext.toLowerCase() == 'tsv' ? '\t' : detectDelimiter(text);
      final rows = parseCsv(text, delimiter: _delim, maxRows: 5000);
      if (mounted) setState(() { _rows = rows; _loading = false; });
    } catch (e) {
      if (mounted) setState(() { _loading = false; _error = e is ApiException ? e.message : 'Could not open the file.'; });
    }
  }

  String get _delimName => _delim == '\t' ? 'tab' : (_delim == ';' ? 'semicolon' : (_delim == '|' ? 'pipe' : 'comma'));

  @override
  Widget build(BuildContext context) {
    final width = _rows.fold<int>(0, (a, r) => r.length > a ? r.length : a);
    List<String> cols;
    List<List<dynamic>> data;
    if (_rows.isEmpty) {
      cols = [];
      data = [];
    } else if (_header) {
      final h = _rows.first;
      cols = [for (var c = 0; c < width; c++) (c < h.length && h[c].trim().isNotEmpty) ? h[c] : 'Column ${c + 1}'];
      data = [for (final r in _rows.skip(1)) [for (var c = 0; c < width; c++) c < r.length ? r[c] : '']];
    } else {
      cols = [for (var c = 0; c < width; c++) 'Column ${c + 1}'];
      data = [for (final r in _rows) [for (var c = 0; c < width; c++) c < r.length ? r[c] : '']];
    }
    return Scaffold(
      appBar: AppBar(title: Text(widget.entry.name, overflow: TextOverflow.ellipsis)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!)))
              : Column(
                  children: [
                    SwitchListTile(
                      dense: true,
                      title: const Text('First row is the header'),
                      subtitle: Text('${data.length} rows, $width columns, separator: $_delimName'),
                      value: _header,
                      onChanged: (v) => setState(() => _header = v),
                    ),
                    if (_cut || _rows.length >= 5000)
                      Container(
                        width: double.infinity,
                        color: context.soft,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                        child: const Text('Showing the first part of this file only.', style: TextStyle(fontSize: 12)),
                      ),
                    Expanded(child: data.isEmpty ? const Center(child: Text('This file is empty')) : DataGrid(columns: cols, rows: data)),
                  ],
                ),
    );
  }
}
