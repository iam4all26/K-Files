import 'dart:convert';

import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/models.dart';
import '../ui/dialogs.dart';

class EditorScreen extends StatefulWidget {
  final FileEntry entry;
  const EditorScreen({super.key, required this.entry});

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> {
  final TextEditingController _ctl = TextEditingController();
  bool _loading = true;
  bool _dirty = false;
  bool _saving = false;
  String? _error;
  int _mtime = 0;
  double _font = 13;

  @override
  void initState() {
    super.initState();
    _mtime = widget.entry.mtime;
    _load();
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final bytes = await ApiClient.I.fetchBytes(widget.entry.path);
      final probe = bytes.length > 8000 ? bytes.sublist(0, 8000) : bytes;
      if (probe.contains(0)) {
        if (mounted) setState(() { _loading = false; _error = 'This looks like a binary file, so it cannot be edited as text.'; });
        return;
      }
      final text = utf8.decode(bytes, allowMalformed: true);
      if (!mounted) return;
      setState(() {
        _ctl.text = text;
        _loading = false;
      });
      _ctl.addListener(() {
        if (!_dirty && mounted) setState(() => _dirty = true);
      });
    } catch (e) {
      if (mounted) setState(() { _loading = false; _error = e is ApiException ? e.message : 'Could not open the file.'; });
    }
  }

  Future<void> _save({bool force = false}) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final r = await ApiClient.I.save(widget.entry.path, _ctl.text, _mtime, force);
      if (r['status'] == 3) {
        if (!mounted) return;
        final ok = await confirmDialog(context, 'File changed on the server',
            'This file was changed on the server after you opened it. Overwrite it with your version?',
            action: 'Overwrite', danger: true);
        if (ok) {
          setState(() => _saving = false);
          await _save(force: true);
        }
        return;
      }
      final m = r['mtime'];
      if (m is num) _mtime = m.toInt();
      if (mounted) {
        setState(() => _dirty = false);
        toast(context, 'Saved');
      }
    } catch (e) {
      if (mounted) await showError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _lint() async {
    try {
      final r = await ApiClient.I.lint(widget.entry.path);
      if (!mounted) return;
      if (r['available'] != true) {
        toast(context, 'Syntax check is not available on this server.');
      } else {
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(r['ok'] == true ? 'No syntax errors' : 'Syntax problem'),
            content: SingleChildScrollView(child: Text('${r['message'] ?? ''}')),
            actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
          ),
        );
      }
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isPhp = widget.entry.ext.toLowerCase() == 'php';
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await confirmDialog(context, 'Discard changes?', 'You have unsaved changes in this file.',
            action: 'Discard', danger: true);
        if (leave && context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text('${widget.entry.name}${_dirty ? ' *' : ''}', overflow: TextOverflow.ellipsis),
          actions: [
            IconButton(
              tooltip: 'Save',
              onPressed: (_dirty && !_saving && _error == null) ? _save : null,
              icon: _saving
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.save_outlined),
            ),
            PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'lint') _lint();
                if (v == 'plus') setState(() => _font = (_font + 1).clamp(9.0, 24.0).toDouble());
                if (v == 'minus') setState(() => _font = (_font - 1).clamp(9.0, 24.0).toDouble());
              },
              itemBuilder: (_) => [
                if (isPhp) const PopupMenuItem(value: 'lint', child: Text('Check syntax')),
                const PopupMenuItem(value: 'plus', child: Text('Larger text')),
                const PopupMenuItem(value: 'minus', child: Text('Smaller text')),
              ],
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!)))
                : Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: TextField(
                      controller: _ctl,
                      maxLines: null,
                      expands: true,
                      keyboardType: TextInputType.multiline,
                      textAlignVertical: TextAlignVertical.top,
                      autocorrect: false,
                      enableSuggestions: false,
                      style: TextStyle(fontFamily: 'monospace', fontSize: _font, height: 1.35),
                      decoration: const InputDecoration(border: InputBorder.none),
                    ),
                  ),
      ),
    );
  }
}
