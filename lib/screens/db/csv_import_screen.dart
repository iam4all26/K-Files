import 'dart:io';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/db_api.dart';
import '../../core/models.dart';
import '../../ui/dialogs.dart';
import '../../ui/kit.dart';
import '../../ui/theme.dart';

/// Import a CSV (or TSV) file into an existing table.
class CsvImportScreen extends StatefulWidget {
  final String db;
  final String table;
  const CsvImportScreen({super.key, required this.db, required this.table});

  @override
  State<CsvImportScreen> createState() => _CsvImportScreenState();
}

class _CsvImportScreenState extends State<CsvImportScreen> {
  String _name = '';
  int _size = 0;
  String _uid = '';
  bool _uploaded = false;
  String _delim = ',';
  String _enc = '"';
  bool _header = true;
  bool _emptyNull = true;
  bool _cont = false;
  String _dup = 'error';
  List<List<String>> _preview = [];
  bool _busy = false;
  bool _cancelled = false;
  CancelToken? _token;
  double? _progress;
  String _phase = '';
  int _inserted = 0;
  List<String> _errors = [];
  String? _failure;
  bool _finished = false;

  static const Map<String, String> _delims = {',': 'Comma', ';': 'Semicolon', r'\t': 'Tab', '|': 'Pipe'};

  @override
  void dispose() {
    if (_uid.isNotEmpty) DbApi.importDiscard(_uid);
    super.dispose();
  }

  Future<void> _pick() async {
    final res = await FilePicker.platform.pickFiles();
    if (res == null || res.files.isEmpty || res.files.first.path == null) return;
    final f = res.files.first;
    final lower = f.name.toLowerCase();
    if (!(lower.endsWith('.csv') || lower.endsWith('.tsv') || lower.endsWith('.txt') || lower.endsWith('.gz') || lower.endsWith('.zip'))) {
      if (mounted) toast(context, 'Choose a .csv, .tsv or .txt file (or a .zip / .gz that contains one).');
      return;
    }
    if (_uid.isNotEmpty) await DbApi.importDiscard(_uid);
    final uid = DbApi.newUploadId();
    setState(() {
      _uid = uid;
      _name = f.name;
      _size = f.size;
      _uploaded = false;
      _preview = [];
      _finished = false;
      _failure = null;
      _errors = [];
      _inserted = 0;
      _busy = true;
      _cancelled = false;
      _token = CancelToken();
      _phase = 'Uploading ${f.name}';
      _progress = 0;
      if (lower.endsWith('.tsv')) _delim = r'\t';
    });
    try {
      await DbApi.importUpload(File(f.path!), uid, cancel: _token, onProgress: (v, l) {
        if (mounted) setState(() => _progress = v);
      });
      if (!mounted) return;
      setState(() => _uploaded = true);
      await _loadPreview(detect: !lower.endsWith('.tsv'));
    } catch (e) {
      if (mounted) {
        setState(() => _failure = (e is DioException && CancelToken.isCancel(e)) ? 'Upload cancelled.' : (e is ApiException ? e.message : '$e'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickServer() async {
    final p = await promptText(context, 'File on the server', label: 'Path, for example uploads/data.csv', action: 'Use');
    if (p == null || p.trim().isEmpty) return;
    final path = p.trim();
    if (_uid.isNotEmpty) await DbApi.importDiscard(_uid);
    setState(() {
      _uid = '';
      _name = path.split('/').last;
      _size = 0;
      _uploaded = false;
      _preview = [];
      _finished = false;
      _failure = null;
      _errors = [];
      _inserted = 0;
      _busy = true;
      _phase = 'Preparing the server file...';
      _progress = null;
    });
    try {
      final uid = await DbApi.importServerFile(path);
      if (!mounted) {
        DbApi.importDiscard(uid);
        return;
      }
      setState(() {
        _uid = uid;
        _uploaded = true;
        if (path.toLowerCase().endsWith('.tsv')) _delim = r'\t';
      });
      await _loadPreview(detect: !path.toLowerCase().endsWith('.tsv'));
    } catch (e) {
      if (mounted) setState(() => _failure = e is ApiException ? e.message : '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadPreview({bool detect = false}) async {
    try {
      var rows = await DbApi.csvPreview(_uid, _delim, _enc);
      if (detect && rows.isNotEmpty && rows.first.length == 1) {
        final line = rows.first.first;
        final guess = line.contains(';') ? ';' : (line.contains('\t') ? r'\t' : (line.contains('|') ? '|' : ''));
        if (guess.isNotEmpty) {
          _delim = guess;
          rows = await DbApi.csvPreview(_uid, _delim, _enc);
        }
      }
      if (mounted) setState(() => _preview = rows);
    } catch (e) {
      if (mounted) setState(() => _failure = e is ApiException ? e.message : '$e');
    }
  }

  Future<void> _start() async {
    if (!_uploaded) return;
    final ok = await confirmDialog(
      context,
      'Import into ${widget.table}?',
      'The rows of "$_name" will be added to ${widget.db}.${widget.table}.${_dup == 'replace' ? ' Rows with the same key will be replaced.' : ''}',
      action: 'Import',
      danger: _dup == 'replace',
    );
    if (!ok) return;
    setState(() {
      _busy = true;
      _cancelled = false;
      _finished = false;
      _failure = null;
      _errors = [];
      _inserted = 0;
      _progress = 0;
      _phase = 'Importing rows...';
    });
    try {
      var offset = 0;
      dynamic map;
      while (true) {
        if (_cancelled) throw ApiException('Import cancelled.');
        final r = await DbApi.csvRun(widget.db, widget.table, _uid, offset, {
          'delim': _delim,
          'enc': _enc,
          'header': _header,
          'empty_null': _emptyNull,
          'ignore': _dup == 'ignore',
          'replace': _dup == 'replace',
          'cont': _cont,
          if (map != null) 'map': map,
        });
        if (r['status'] != 1) throw ApiException('${r['error'] ?? 'Import failed.'}');
        map = r['map'] ?? map;
        offset = DbApi.n(r['offset']).toInt();
        final size = DbApi.n(r['size']).toInt();
        _inserted += DbApi.n(r['inserted']).toInt();
        final errs = [for (final e in (r['errors'] as List? ?? const [])) '$e'];
        if (mounted) {
          setState(() {
            _progress = size > 0 ? offset / size : null;
            _errors = [..._errors, ...errs].take(30).toList();
          });
        }
        if (r['done'] == true) break;
      }
      if (mounted) setState(() => _finished = true);
    } catch (e) {
      if (mounted) setState(() => _failure = e is ApiException ? e.message : '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _previewTable() {
    final cols = _preview.fold<int>(0, (m, r) => r.length > m ? r.length : m);
    if (cols == 0) return const SizedBox.shrink();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Table(
        defaultColumnWidth: const IntrinsicColumnWidth(),
        border: TableBorder.all(color: context.muted.withAlpha(60)),
        children: [
          for (var i = 0; i < _preview.length; i++)
            TableRow(
              decoration: BoxDecoration(color: (i == 0 && _header) ? context.cardBg : null),
              children: [
                for (var c = 0; c < cols; c++)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 160),
                      child: Text(c < _preview[i].length ? _preview[i][c] : '', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: (i == 0 && _header) ? FontWeight.w700 : FontWeight.w400)),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Import CSV: ${widget.table}', overflow: TextOverflow.ellipsis)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            elevation: 0,
            color: context.cardBg,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: context.line)),
            child: ListTile(
              leading: Icon(Icons.table_view_outlined, color: context.accent),
              title: Text(_name.isEmpty ? 'No file chosen' : _name, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(_name.isEmpty ? 'CSV, TSV or TXT, or a .zip / .gz of one' : (_size == 0 ? 'On the server' : fmtBytes(_size))),
              trailing: TextButton(onPressed: _busy ? null : _pick, child: Text(_name.isEmpty ? 'Choose' : 'Change')),
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(onPressed: _busy ? null : _pickServer, icon: const Icon(Icons.dns_outlined, size: 18), label: const Text('Use a file already on the server')),
          ),
          if (_busy && !_uploaded) ...[
            const SizedBox(height: 12),
            LinearProgressIndicator(value: _progress, minHeight: 6),
            const SizedBox(height: 6),
            Text('$_phase   ${_progress != null ? '${(_progress! * 100).round()}%' : ''}'),
          ],
          if (_uploaded) ...[
            const SizedBox(height: 14),
            const Text('Separator', style: TextStyle(fontWeight: FontWeight.w600)),
            Wrap(
              spacing: 6,
              children: [
                for (final e in _delims.entries)
                  ChoiceChip(
                    label: Text(e.value),
                    selected: _delim == e.key,
                    onSelected: _busy
                        ? null
                        : (_) {
                            setState(() => _delim = e.key);
                            _loadPreview();
                          },
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (_preview.isNotEmpty) ...[
              Text('First ${_preview.length} row(s)', style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              _previewTable(),
            ],
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('First row has column names'),
              subtitle: const Text('Matched to the table columns by name. Off: columns are filled in the table order.'),
              value: _header,
              onChanged: _busy ? null : (v) => setState(() => _header = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Empty values become NULL'),
              value: _emptyNull,
              onChanged: _busy ? null : (v) => setState(() => _emptyNull = v),
            ),
            const Text('When a row already exists (same key)', style: TextStyle(fontWeight: FontWeight.w600)),
            Wrap(
              spacing: 6,
              children: [
                for (final e in const {'error': 'Stop with an error', 'ignore': 'Skip it', 'replace': 'Replace it'}.entries)
                  ChoiceChip(label: Text(e.value), selected: _dup == e.key, onSelected: _busy ? null : (_) => setState(() => _dup = e.key)),
              ],
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Keep going when a row fails'),
              value: _cont,
              onChanged: _busy ? null : (v) => setState(() => _cont = v),
            ),
            const SizedBox(height: 8),
            if (_busy)
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                LinearProgressIndicator(value: _progress, minHeight: 6),
                const SizedBox(height: 8),
                Text('$_phase   ${_progress != null ? '${(_progress! * 100).round()}%' : ''}'),
                Text('Rows added: $_inserted', style: TextStyle(color: context.muted)),
                const SizedBox(height: 10),
                OutlinedButton(onPressed: () => _cancelled = true, child: const Text('Cancel')),
              ])
            else
              GradientButton(label: 'Start Import', icon: Icons.file_upload_outlined, onPressed: _start),
          ],
          if (_finished)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Card(
                elevation: 0,
                color: context.isDark ? const Color(0xFF1D3322) : const Color(0xFFE8F5E9),
                child: ListTile(
                  leading: const Icon(Icons.check_circle, color: Color(0xFF2E7D32)),
                  title: const Text('Import complete'),
                  subtitle: Text('$_inserted row(s) added${_errors.isEmpty ? '' : ', ${_errors.length} error(s) skipped'}'),
                ),
              ),
            ),
          if (_failure != null)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Card(
                elevation: 0,
                color: context.isDark ? const Color(0xFF3B1D1D) : const Color(0xFFFDECEA),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: SelectableText(_failure!, style: TextStyle(color: context.isDark ? Colors.red.shade200 : Colors.red.shade800)),
                ),
              ),
            ),
          if (_errors.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Text('Skipped errors', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            for (final e in _errors) Padding(padding: const EdgeInsets.only(bottom: 6), child: SelectableText(e, style: const TextStyle(fontFamily: 'JetBrainsMono', fontSize: 11))),
          ],
        ],
      ),
    );
  }
}
