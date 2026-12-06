import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/models.dart';
import '../ui/theme.dart';

/// Image viewer for a whole folder of images: swipe to the next one, zoom, rotate, fit to screen or width, and details.
class ImageViewerScreen extends StatefulWidget {
  final List<FileEntry> images;
  final int index;
  const ImageViewerScreen({super.key, required this.images, required this.index});

  @override
  State<ImageViewerScreen> createState() => _ImageViewerScreenState();
}

class _ImageViewerScreenState extends State<ImageViewerScreen> {
  late final PageController _pc;
  final TransformationController _tc = TransformationController();
  late int _i;
  final Map<String, Uint8List> _bytes = {};
  final Map<String, Size> _dims = {};
  final Map<String, String> _errors = {};
  final Set<String> _loading = {};
  final Map<int, int> _turns = {};
  bool _fitWidth = false;
  bool _zoomed = false;
  Offset _tapAt = Offset.zero;

  FileEntry get _cur => widget.images[_i];

  @override
  void initState() {
    super.initState();
    _i = widget.index.clamp(0, widget.images.length - 1);
    _pc = PageController(initialPage: _i);
    _tc.addListener(() {
      final z = _tc.value.getMaxScaleOnAxis() > 1.02;
      if (z != _zoomed && mounted) setState(() => _zoomed = z);
    });
    _ensure(_i);
    _ensure(_i + 1);
    _ensure(_i - 1);
  }

  @override
  void dispose() {
    _pc.dispose();
    _tc.dispose();
    super.dispose();
  }

  Future<void> _ensure(int i) async {
    if (i < 0 || i >= widget.images.length) return;
    final e = widget.images[i];
    if (_bytes.containsKey(e.path) || _loading.contains(e.path)) return;
    _loading.add(e.path);
    try {
      final b = await ApiClient.I.fetchBytes(e.path, inline: true);
      try {
        final img = await ui.decodeImageFromList(b);
        _dims[e.path] = Size(img.width.toDouble(), img.height.toDouble());
        img.dispose();
      } catch (_) {}
      _bytes[e.path] = b;
    } catch (err) {
      _errors[e.path] = err is ApiException ? err.message : 'Could not load the image.';
    } finally {
      _loading.remove(e.path);
      if (mounted) setState(() {});
    }
  }

  void _onPage(int i) {
    setState(() {
      _i = i;
      _tc.value = Matrix4.identity();
      _zoomed = false;
    });
    _ensure(i);
    _ensure(i + 1);
    _ensure(i - 1);
    // keep only the images next to this one in memory
    final keep = <String>{for (final k in [i - 1, i, i + 1]) if (k >= 0 && k < widget.images.length) widget.images[k].path};
    _bytes.removeWhere((k, _) => !keep.contains(k));
  }

  void _go(int delta) {
    final t = _i + delta;
    if (t < 0 || t >= widget.images.length) return;
    _pc.animateToPage(t, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  void _rotate(int d) => setState(() => _turns[_i] = (((_turns[_i] ?? 0) + d) % 4 + 4) % 4);

  void _doubleTap() {
    if (_zoomed) {
      _tc.value = Matrix4.identity();
    } else {
      const s = 2.5;
      final m = Matrix4.identity();
      m.setEntry(0, 0, s);
      m.setEntry(1, 1, s);
      m.setEntry(0, 3, -_tapAt.dx * (s - 1));
      m.setEntry(1, 3, -_tapAt.dy * (s - 1));
      _tc.value = m;
    }
  }

  void _info() {
    final e = _cur;
    final d = _dims[e.path];
    Widget row(String k, String v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(flex: 2, child: Text(k, style: TextStyle(color: context.muted))),
            Expanded(flex: 4, child: SelectableText(v)),
          ]),
        );
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Image details', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
              const SizedBox(height: 8),
              row('Name', e.name),
              row('Dimensions', d == null ? 'Unknown' : '${d.width.toInt()} x ${d.height.toInt()} px'),
              if (d != null) row('Megapixels', (d.width * d.height / 1000000).toStringAsFixed(1)),
              row('File size', fmtBytes(e.size)),
              row('Modified', fmtDate(e.mtime)),
              row('Path', '/${normPath(e.path)}'),
            ],
          ),
        ),
      ),
    );
  }

  Widget _page(int idx) {
    final e = widget.images[idx];
    final err = _errors[e.path];
    if (err != null) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(err, style: const TextStyle(color: Colors.white))));
    final b = _bytes[e.path];
    if (b == null) return const Center(child: CircularProgressIndicator());
    final turns = _turns[idx] ?? 0;
    final fitWidth = _fitWidth && turns.isEven;
    final img = Image.memory(
      b,
      fit: fitWidth ? BoxFit.fitWidth : BoxFit.contain,
      gaplessPlayback: true,
      errorBuilder: (_, __, ___) => const Center(child: Text('This image cannot be displayed.', style: TextStyle(color: Colors.white))),
    );
    final content = RotatedBox(quarterTurns: turns, child: img);
    final isCur = idx == _i;
    return GestureDetector(
      onDoubleTapDown: isCur ? (d) => _tapAt = d.localPosition : null,
      onDoubleTap: isCur ? _doubleTap : null,
      child: InteractiveViewer(
        transformationController: isCur ? _tc : null,
        maxScale: 8,
        constrained: !fitWidth,
        alignment: fitWidth ? Alignment.topCenter : null,
        child: fitWidth ? SizedBox(width: MediaQuery.of(context).size.width, child: content) : content,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.images.length;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        titleSpacing: 0,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_cur.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16)),
          if (n > 1) Text('${_i + 1} of $n', style: const TextStyle(fontSize: 12, color: Colors.white70)),
        ]),
        actions: [
          IconButton(tooltip: 'Rotate left', icon: const Icon(Icons.rotate_left), onPressed: () => _rotate(-1)),
          IconButton(tooltip: 'Rotate right', icon: const Icon(Icons.rotate_right), onPressed: () => _rotate(1)),
          IconButton(
            tooltip: _fitWidth ? 'Fit to screen' : 'Fit width',
            icon: Icon(_fitWidth ? Icons.fit_screen : Icons.width_normal),
            onPressed: () => setState(() {
              _fitWidth = !_fitWidth;
              _tc.value = Matrix4.identity();
            }),
          ),
          IconButton(tooltip: 'Details', icon: const Icon(Icons.info_outline), onPressed: _info),
        ],
      ),
      body: Stack(
        children: [
          PageView.builder(
            controller: _pc,
            physics: _zoomed ? const NeverScrollableScrollPhysics() : const PageScrollPhysics(),
            itemCount: n,
            onPageChanged: _onPage,
            itemBuilder: (_, i) => _page(i),
          ),
          if (n > 1 && !_zoomed) ...[
            if (_i > 0)
              Align(alignment: Alignment.centerLeft, child: _arrow(Icons.chevron_left, () => _go(-1))),
            if (_i < n - 1)
              Align(alignment: Alignment.centerRight, child: _arrow(Icons.chevron_right, () => _go(1))),
          ],
        ],
      ),
    );
  }

  Widget _arrow(IconData icon, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.all(6),
        child: Material(
          color: Colors.black45,
          shape: const CircleBorder(),
          child: InkWell(customBorder: const CircleBorder(), onTap: onTap, child: Padding(padding: const EdgeInsets.all(6), child: Icon(icon, color: Colors.white, size: 28))),
        ),
      );
}
