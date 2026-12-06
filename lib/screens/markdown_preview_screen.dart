import 'dart:convert';

import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/models.dart';
import '../ui/markdown_view.dart';

/// Shows Markdown as a formatted page. Give it the text (from the editor) or the file to read.
class MarkdownPreviewScreen extends StatefulWidget {
  final String title;
  final String? text;
  final FileEntry? entry;
  const MarkdownPreviewScreen({super.key, required this.title, this.text, this.entry});

  @override
  State<MarkdownPreviewScreen> createState() => _MarkdownPreviewScreenState();
}

class _MarkdownPreviewScreenState extends State<MarkdownPreviewScreen> {
  String? _text;
  String? _error;

  @override
  void initState() {
    super.initState();
    _text = widget.text;
    if (_text == null && widget.entry != null) _load();
  }

  Future<void> _load() async {
    try {
      final e = widget.entry!;
      final bytes = await ApiClient.I.fetchRange(e.path, 0, 2 * 1024 * 1024 - 1);
      if (mounted) setState(() => _text = utf8.decode(bytes, allowMalformed: true));
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : 'Could not open the file.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title, overflow: TextOverflow.ellipsis)),
      body: _error != null
          ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!)))
          : _text == null
              ? const Center(child: CircularProgressIndicator())
              : MarkdownView(text: _text!),
    );
  }
}
