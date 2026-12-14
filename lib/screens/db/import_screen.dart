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

class ImportScreen extends StatefulWidget {
  final String db;
  const ImportScreen({super.key, required this.db});

  @override
  State<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends State<ImportScreen> {
  String? _path;
  String? _serverPath;
  String _name = '';
  int _size = 0;
  bool _continueOnError = false;
  bool _busy = false;
  bool _cancelled = false;
  CancelToken? _token;
  double? _progress;
  String _phase = '';
  int _executed = 0;
  List<String> _errors = [];
  String? _failure;
  bool _finished = false;

  Future<void> _pick() async {
    final res = await FilePicker.platform.pickFiles();
    if (res == null || res.files.isEmpty || res.files.first.path == null) return;
    final f = res.files.first;
    final lower = f.name.toLowerCase();
    if (!(lower.endsWith('.sql') || lower.endsWith('.gz') || lower.endsWith('.zip') || lower.endsWith('.txt'))) {
      if (mounted) toast(context, 'Choose a .sql file, or a .sql.gz or .zip that contains one.');
      return;
    }
    setState(() {
      _path = f.path;
      _serverPath = null;
      _name = f.name;
      _size = f.size;
      _finished = false;
      _failure = null;
      _errors = [];
      _executed = 0;
    });
  }

  Future<void> _pickServer() async {
    final p = await promptText(context, 'File on the server', label: 'Path, for example backups/site.sql.gz', action: 'Use');
    if (p == null || p.trim().isEmpty) return;
    final path = p.trim();
    setState(() {
      _serverPath = path;
      _path = null;
      _name = path.split('/').last;
      _size = 0;
      _finished = false;
      _failure = null;
      _errors = [];
      _executed = 0;
    });
  }

  Future<void> _start() async {
    final path = _path;
    final spath = _serverPath;
    if (path == null && spath == null) return;
    final ok = await confirmDialog(
      context,
      'Import into ${widget.db}?',
      'The statements in "$_name" will be run on this database. Existing tables with the same name may be replaced.',
      action: 'Import',
      danger: true,
    );
    if (!ok) return;
    var uid = '';
    setState(() {
      _busy = true;
      _cancelled = false;
      _finished = false;
      _failure = null;
      _errors = [];
      _executed = 0;
      _phase = 'Uploading...';
      _progress = 0;
      _token = CancelToken();
    });
    try {
      if (spath != null) {
        if (mounted) setState(() { _phase = 'Preparing the server file...'; });
        uid = await DbApi.importServerFile(spath);
      } else {
        uid = DbApi.newUploadId();
        await DbApi.importUpload(File(path!), uid, cancel: _token, onProgress: (v, l) {
          if (mounted) setState(() { _progress = v; _phase = 'Uploading $_name'; });
        });
      }
      var offset = 0;
      var delim = ';';
      while (true) {
        if (_cancelled) throw ApiException('Import cancelled.');
        if (mounted) setState(() { _phase = 'Running SQL...'; });
        final r = await DbApi.importRun(widget.db, uid, offset, _continueOnError, delim);
        if (r['status'] != 1) {
          final msg = '${r['error'] ?? 'Import failed.'}';
          final st = r['statement'] != null ? '\n\n${r['statement']}' : '';
          throw ApiException('$msg$st');
        }
        offset = DbApi.n(r['offset']).toInt();
        delim = '${r['delim'] ?? ';'}';
        final size = DbApi.n(r['size']).toInt();
        _executed += DbApi.n(r['executed']).toInt();
        final errs = (r['errors'] as List? ?? const []).map((e) => '$e').toList();
        if (mounted) {
          setState(() {
            _progress = size > 0 ? offset / size : null;
            _errors = [..._errors, ...errs].take(50).toList();
          });
        }
        if (r['done'] == true) break;
      }
      if (mounted) setState(() { _finished = true; _phase = 'Import complete'; _progress = 1; });
    } catch (e) {
      if (mounted) {
        setState(() {
          _failure = (e is DioException && CancelToken.isCancel(e)) ? 'Import cancelled.' : (e is ApiException ? e.message : '$e');
        });
      }
    } finally {
      if (uid.isNotEmpty) await DbApi.importDiscard(uid);
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.bg,
      appBar: AppBar(title: Row(children: [const Icon(Icons.storage_rounded, size: 22), const SizedBox(width: 10), Expanded(child: Text('Import: ${widget.db}', overflow: TextOverflow.ellipsis))])),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          DashedBox(
            child: Column(children: [
              Icon(Icons.description_outlined, size: 54, color: context.accent),
              const SizedBox(height: 10),
              Text((_path == null && _serverPath == null) ? 'Choose SQL file' : _name, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
              const SizedBox(height: 4),
              Text(_serverPath != null ? 'On the server: $_serverPath' : (_path == null ? 'Supported: .sql, .sql.gz or .zip' : fmtBytes(_size)), textAlign: TextAlign.center, style: TextStyle(color: context.muted, fontSize: 13)),
              const SizedBox(height: 14),
              SizedBox(
                width: 210,
                child: GradientButton(label: (_path == null && _serverPath == null) ? 'Choose File' : 'Change File', icon: Icons.folder_open, onPressed: _busy ? null : _pick),
              ),
            ]),
          ),
          const SizedBox(height: 12),
          Panel(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            onTap: _busy ? null : _pickServer,
            child: Row(children: [
              Icon(Icons.dns_outlined, color: context.accent),
              const SizedBox(width: 12),
              Expanded(child: Text('Use a file already on the server', style: TextStyle(fontWeight: FontWeight.w700, color: context.accent))),
              Icon(Icons.chevron_right, color: context.accent),
            ]),
          ),
          const SizedBox(height: 12),
          RowGroup(children: [
            SwitchRow(
              icon: Icons.warning_amber_rounded,
              title: 'Continue when a statement fails',
              subtitle: '(Off: stop at the first error)',
              value: _continueOnError,
              onChanged: _busy ? null : (v) => setState(() => _continueOnError = v),
            ),
          ]),
          const SizedBox(height: 8),
          if (_busy)
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              LinearProgressIndicator(value: _progress, minHeight: 6),
              const SizedBox(height: 8),
              Text('$_phase   ${_progress != null ? '${(_progress! * 100).round()}%' : ''}'),
              Text('Statements run: $_executed', style: TextStyle(color: context.muted)),
              const SizedBox(height: 10),
              OutlinedButton(
                onPressed: () {
                  _cancelled = true;
                  _token?.cancel('cancelled');
                },
                child: const Text('Cancel'),
              ),
            ])
          else
            GradientButton(label: 'Start Import', icon: Icons.file_upload_outlined, onPressed: (_path == null && _serverPath == null) ? null : _start),
          if (_finished)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Card(
                elevation: 0,
                color: context.isDark ? const Color(0xFF1D3322) : const Color(0xFFE8F5E9),
                child: ListTile(
                  leading: const Icon(Icons.check_circle, color: Color(0xFF2E7D32)),
                  title: const Text('Import complete'),
                  subtitle: Text('$_executed statements run${_errors.isEmpty ? '' : ', ${_errors.length} error(s) skipped'}'),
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
            for (final e in _errors)
              Padding(padding: const EdgeInsets.only(bottom: 6), child: SelectableText(e, style: const TextStyle(fontFamily: 'JetBrainsMono', fontSize: 11))),
          ],
        ],
      ),
    );
  }
}
