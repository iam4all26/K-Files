import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/models.dart';
import '../ui/theme.dart';
import 'db/db_widgets.dart';

/// Read-only preview of Word (.docx) and Excel (.xlsx) files. Your server reads the file and sends back the text and cells.
/// Pops 'external' when the person wants another app to open it.
class DocPreviewScreen extends StatefulWidget {
  final FileEntry entry;
  const DocPreviewScreen({super.key, required this.entry});

  @override
  State<DocPreviewScreen> createState() => _DocPreviewScreenState();
}

class _DocPreviewScreenState extends State<DocPreviewScreen> {
  bool _loading = true;
  String? _error;
  Map<String, dynamic>? _data;
  int _sheet = 0;
  bool _sheetLoading = false;

  @override
  void initState() {
    super.initState();
    _load(0);
  }

  Future<void> _load(int sheet) async {
    setState(() {
      if (_data == null) _loading = true;
      _sheetLoading = _data != null;
      _error = null;
    });
    try {
      final j = await ApiClient.I.docPreview(widget.entry.path, sheet: sheet);
      if (!mounted) return;
      setState(() {
        _data = j;
        _sheet = (j['sheet'] is num) ? (j['sheet'] as num).toInt() : sheet;
        _loading = false;
        _sheetLoading = false;
      });
    } catch (e) {
      var msg = e is ApiException ? e.message : 'Could not open the file.';
      if (msg.toLowerCase().contains('unknown action')) {
        msg = 'Your server needs an update before it can preview Office files. Upload the new actions.php and includes/doc_preview.php to your M-Files folder.';
      }
      if (mounted) setState(() { _loading = false; _sheetLoading = false; _error = msg; });
    }
  }

  // ----- Word

  TextStyle _paraStyle(BuildContext context, String kind) {
    final base = TextStyle(fontSize: 15, height: 1.5, color: Theme.of(context).textTheme.bodyMedium?.color);
    switch (kind) {
      case 'title':
        return base.copyWith(fontSize: 28, fontWeight: FontWeight.w600, height: 1.25);
      case 'subtitle':
        return base.copyWith(fontSize: 18, color: context.muted);
      case 'h1':
        return base.copyWith(fontSize: 23, fontWeight: FontWeight.w600, height: 1.3);
      case 'h2':
        return base.copyWith(fontSize: 20, fontWeight: FontWeight.w600, height: 1.3);
      case 'h3':
        return base.copyWith(fontSize: 18, fontWeight: FontWeight.w600);
      case 'h4':
      case 'h5':
      case 'h6':
        return base.copyWith(fontSize: 16, fontWeight: FontWeight.w600);
      default:
        return base;
    }
  }

  Widget _block(BuildContext context, Map<String, dynamic> b) {
    if (b['t'] == 'table') {
      final rows = ((b['rows'] as List?) ?? const []).map((r) => (r as List).map((c) => '$c').toList()).toList();
      final cols = rows.fold<int>(0, (a, r) => r.length > a ? r.length : a);
      if (cols == 0) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Table(
            defaultColumnWidth: FixedColumnWidth(cols > 3 ? 150 : 130),
            border: TableBorder.all(color: Theme.of(context).dividerColor),
            children: [
              for (var r = 0; r < rows.length; r++)
                TableRow(
                  decoration: r == 0 ? BoxDecoration(color: context.soft2) : null,
                  children: [
                    for (var c = 0; c < cols; c++)
                      Padding(padding: const EdgeInsets.all(8), child: Text(c < rows[r].length ? rows[r][c] : '', style: const TextStyle(fontSize: 13.5))),
                  ],
                ),
            ],
          ),
        ),
      );
    }
    final kind = '${b['s'] ?? 'p'}';
    final style = _paraStyle(context, kind);
    final spans = <InlineSpan>[
      for (final r in (b['runs'] as List? ?? const []))
        TextSpan(
          text: '${(r as Map)['x']}',
          style: style.copyWith(
            fontWeight: r['b'] != null ? FontWeight.w600 : null,
            fontStyle: r['i'] != null ? FontStyle.italic : null,
            decoration: r['u'] != null ? TextDecoration.underline : null,
          ),
        ),
    ];
    final text = Text.rich(TextSpan(children: spans), style: style);
    final isHead = kind.startsWith('h') || kind == 'title';
    if (b['list'] != null) {
      final lv = (b['lv'] is num) ? (b['lv'] as num).toInt() : 0;
      return Padding(
        padding: EdgeInsets.only(left: 6.0 + lv * 20, bottom: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [SizedBox(width: 22, child: Text('\u2022', style: style)), Expanded(child: text)]),
      );
    }
    return Padding(padding: EdgeInsets.only(top: isHead ? 10 : 0, bottom: isHead ? 6 : 10), child: text);
  }

  Widget _word(BuildContext context) {
    final blocks = ((_data?['blocks'] as List?) ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    if (blocks.isEmpty) return const Center(child: Text('This document has no text'));
    return SelectionArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text('Text and tables only. Pictures and page layout are not shown.', style: TextStyle(fontSize: 12, color: context.muted)),
          ),
          for (final b in blocks) _block(context, b),
          if (_data?['truncated'] == true) Text('The preview stops after the first part of this document.', style: TextStyle(color: context.muted, fontSize: 12)),
        ],
      ),
    );
  }

  // ----- Excel

  String _colName(int i) {
    var n = i;
    var s = '';
    do {
      s = String.fromCharCode(65 + n % 26) + s;
      n = n ~/ 26 - 1;
    } while (n >= 0);
    return s;
  }

  Widget _excel(BuildContext context) {
    final names = ((_data?['sheets'] as List?) ?? const []).map((e) => '$e').toList();
    final raw = ((_data?['rows'] as List?) ?? const []).map((r) => (r as List).map((c) => '$c').toList()).toList();
    final width = raw.fold<int>(0, (a, r) => r.length > a ? r.length : a);
    final cols = ['#', for (var c = 0; c < width; c++) _colName(c)];
    final rows = <List<dynamic>>[
      for (var r = 0; r < raw.length; r++) ['${r + 1}', for (var c = 0; c < width; c++) c < raw[r].length ? raw[r][c] : ''],
    ];
    final cut = _data?['truncated'] == true;
    return Column(
      children: [
        if (names.length > 1)
          SizedBox(
            height: 46,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              children: [
                for (var i = 0; i < names.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(label: Text(names[i]), selected: i == _sheet, onSelected: _sheetLoading ? null : (_) => _load(i)),
                  ),
              ],
            ),
          ),
        if (_sheetLoading) const LinearProgressIndicator(minHeight: 2),
        Container(
          width: double.infinity,
          color: context.soft2,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Text(
            '${raw.length} rows, $width columns${cut ? ' (first ${_data?['max_rows'] ?? 300} rows and ${_data?['max_cols'] ?? 40} columns)' : ''}. Values only: formulas and date formats show as stored.',
            style: const TextStyle(fontSize: 12),
          ),
        ),
        Expanded(child: rows.isEmpty ? const Center(child: Text('This sheet is empty')) : DataGrid(columns: cols, rows: rows)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final isExcel = _data?['kind'] == 'xlsx' || (_data == null && widget.entry.ext.toLowerCase().startsWith('xls'));
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.entry.name, overflow: TextOverflow.ellipsis),
        actions: [IconButton(tooltip: 'Open with another app', icon: const Icon(Icons.open_in_new), onPressed: () => Navigator.pop(context, 'external'))],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(_error!, textAlign: TextAlign.center),
                      const SizedBox(height: 14),
                      FilledButton(onPressed: () => Navigator.pop(context, 'external'), child: const Text('Open with another app')),
                    ]),
                  ),
                )
              : (_data?['kind'] == 'docx' ? _word(context) : (isExcel ? _excel(context) : const SizedBox.shrink())),
    );
  }
}
