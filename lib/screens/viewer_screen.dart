import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/models.dart';

class ImageViewerScreen extends StatefulWidget {
  final FileEntry entry;
  const ImageViewerScreen({super.key, required this.entry});

  @override
  State<ImageViewerScreen> createState() => _ImageViewerScreenState();
}

class _ImageViewerScreenState extends State<ImageViewerScreen> {
  Uint8List? _bytes;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final b = await ApiClient.I.fetchBytes(widget.entry.path, inline: true);
      if (mounted) setState(() => _bytes = b);
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : 'Could not load the image.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(title: Text(widget.entry.name, overflow: TextOverflow.ellipsis)),
      body: Center(
        child: _error != null
            ? Padding(padding: const EdgeInsets.all(24), child: Text(_error!, style: const TextStyle(color: Colors.white)))
            : _bytes == null
                ? const CircularProgressIndicator()
                : InteractiveViewer(
                    maxScale: 8,
                    child: Image.memory(
                      _bytes!,
                      errorBuilder: (_, __, ___) => const Text('This image cannot be displayed.', style: TextStyle(color: Colors.white)),
                    ),
                  ),
      ),
    );
  }
}
