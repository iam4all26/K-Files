import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../core/api.dart';
import '../core/models.dart';
import '../core/pdf_native.dart';
import '../ui/dialogs.dart';

const Color _desk = Color(0xFF3A3A40);

/// Shows a PDF page by page with zoom and page jumping. Pops 'external' when the person wants another app to open it.
class PdfViewerScreen extends StatefulWidget {
  final FileEntry entry;
  const PdfViewerScreen({super.key, required this.entry});

  @override
  State<PdfViewerScreen> createState() => _PdfViewerScreenState();
}

class _PdfViewerScreenState extends State<PdfViewerScreen> {
  String? _path;
  double? _download;
  String? _error;
  bool _noPlugin = false;
  bool _protected = false;
  List<Size> _sizes = [];
  int _current = 1;
  double _zoom = 1.0;
  double _vw = 0;
  double _vh = 0;
  final ScrollController _sc = ScrollController();
  final Map<String, Future<Uint8List>> _renders = {};

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void dispose() {
    _sc.dispose();
    final p = _path;
    if (p != null) {
      File(p).delete().catchError((Object _) => File(p));
    }
    super.dispose();
  }

  Future<void> _open() async {
    try {
      final dir = await getTemporaryDirectory();
      final p = '${dir.path}/kfiles_pdf_${DateTime.now().millisecondsSinceEpoch}.pdf';
      await ApiClient.I.downloadTo(p, file: widget.entry.path, onProgress: (f, l) {
        if (mounted) setState(() => _download = f);
      });
      _path = p;
      final info = await PdfNative.info(p);
      if (!mounted) return;
      if (info == null) {
        setState(() => _noPlugin = true);
        return;
      }
      if (info.pages == 0) {
        setState(() => _error = 'This PDF has no pages.');
        return;
      }
      setState(() => _sizes = info.sizes);
    } on PdfError catch (e) {
      if (mounted) setState(() { _error = e.protected ? 'This PDF is password protected.' : e.message; _protected = e.protected; });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'This PDF could not be opened.');
    }
  }

  double get _pageW => (_vw - 16) * _zoom;

  List<double> _heights() => [for (final s in _sizes) _pageW * (s.height <= 0 || s.width <= 0 ? 1.414 : s.height / s.width)];

  double _offsetOf(int page, List<double> hs) {
    var top = 8.0;
    for (var i = 0; i < page - 1 && i < hs.length; i++) {
      top += hs[i] + 8;
    }
    return top - 8;
  }

  void _track(ScrollMetrics m) {
    final hs = _heights();
    var top = 8.0;
    var page = hs.length;
    for (var i = 0; i < hs.length; i++) {
      final bottom = top + hs[i] + 8;
      if (m.pixels + m.viewportDimension / 3 < bottom) {
        page = i + 1;
        break;
      }
      top = bottom;
    }
    if (page != _current && mounted) setState(() => _current = page);
  }

  void _jump(int page) {
    final p = page.clamp(1, _sizes.length);
    if (_sc.hasClients) {
      final hs = _heights();
      _sc.jumpTo(math.min(_offsetOf(p, hs), _sc.position.maxScrollExtent));
    }
    setState(() => _current = p);
  }

  Future<void> _askPage() async {
    final v = await promptText(context, 'Go to page', label: 'Page number (1 to ${_sizes.length})', action: 'Go');
    final n = int.tryParse(v ?? '');
    if (n != null) _jump(n);
  }

  void _setZoom(double z) {
    setState(() {
      _zoom = z.clamp(1.0, 4.0).toDouble();
      _renders.clear();
    });
  }

  Future<Uint8List> _render(int i, int px) {
    final key = '$i@$px';
    final hit = _renders[key];
    if (hit != null) return hit;
    if (_renders.length > 24) _renders.remove(_renders.keys.first);
    return _renders[key] = PdfNative.render(_path!, i, px);
  }

  Widget _pageWidget(int i, double dpr) {
    final px = ((math.min(_pageW * dpr, 2200.0)) / 100).round() * 100;
    return Container(
      color: Colors.white,
      child: FutureBuilder<Uint8List>(
        future: _render(i, px < 500 ? 500 : px),
        builder: (_, snap) {
          if (snap.hasData) return Image.memory(snap.data!, fit: BoxFit.fill, gaplessPlayback: true);
          if (snap.hasError) return Center(child: Text('Page ${i + 1} could not be drawn', style: const TextStyle(color: Colors.black54)));
          return const Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)));
        },
      ),
    );
  }

  Widget _message(String text, {bool showExternal = true}) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.picture_as_pdf_outlined, size: 48, color: Colors.white70),
            const SizedBox(height: 12),
            Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
            if (showExternal) ...[
              const SizedBox(height: 16),
              FilledButton(onPressed: () => Navigator.pop(context, 'external'), child: const Text('Open with another app')),
            ],
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final ready = _sizes.isNotEmpty && _path != null;
    final dpr = MediaQuery.of(context).devicePixelRatio;
    return Scaffold(
      backgroundColor: _desk,
      appBar: AppBar(
        titleSpacing: 0,
        title: Text(widget.entry.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16)),
        actions: [
          if (ready) ...[
            IconButton(tooltip: 'Zoom out', icon: const Icon(Icons.zoom_out), onPressed: _zoom > 1.0 ? () => _setZoom(_zoom - 0.5) : null),
            IconButton(tooltip: 'Zoom in', icon: const Icon(Icons.zoom_in), onPressed: _zoom < 4.0 ? () => _setZoom(_zoom + 0.5) : null),
          ],
          IconButton(tooltip: 'Open with another app', icon: const Icon(Icons.open_in_new), onPressed: () => Navigator.pop(context, 'external')),
        ],
      ),
      body: _error != null
          ? _message(_protected ? 'This PDF is password protected. Open it with another app that can ask for the password.' : _error!)
          : _noPlugin
              ? _message('Viewing PDFs inside the app needs the PDF add-on, which is not part of this build. You can open the file with another app instead.')
              : !ready
                  ? Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        SizedBox(width: 220, child: LinearProgressIndicator(value: _download)),
                        const SizedBox(height: 10),
                        Text(_download == null ? 'Opening PDF...' : 'Downloading ${(_download! * 100).round()}%', style: const TextStyle(color: Colors.white70)),
                      ]),
                    )
                  : Column(
                      children: [
                        Expanded(
                          child: LayoutBuilder(builder: (ctx, box) {
                            _vw = box.maxWidth;
                            _vh = box.maxHeight;
                            final hs = _heights();
                            return NotificationListener<ScrollNotification>(
                              onNotification: (n) {
                                if (n.metrics.axis == Axis.vertical) _track(n.metrics);
                                return false;
                              },
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: SizedBox(
                                  width: math.max(box.maxWidth, _pageW + 16),
                                  height: _vh,
                                  child: ListView.builder(
                                    controller: _sc,
                                    padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
                                    itemCount: _sizes.length,
                                    itemBuilder: (_, i) => Padding(
                                      padding: const EdgeInsets.only(bottom: 8),
                                      child: Center(child: SizedBox(width: _pageW, height: hs[i], child: _pageWidget(i, dpr))),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }),
                        ),
                        Container(
                          color: const Color(0xFF26262B),
                          child: SafeArea(
                            top: false,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                IconButton(color: Colors.white, icon: const Icon(Icons.chevron_left), onPressed: _current > 1 ? () => _jump(_current - 1) : null),
                                TextButton(onPressed: _askPage, child: Text('Page $_current of ${_sizes.length}', style: const TextStyle(color: Colors.white))),
                                IconButton(color: Colors.white, icon: const Icon(Icons.chevron_right), onPressed: _current < _sizes.length ? () => _jump(_current + 1) : null),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
    );
  }
}
