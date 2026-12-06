import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api.dart';
import '../core/models.dart';
import '../ui/theme.dart';

/// Shows how a font file (.ttf, .otf, .ttc) looks. Pops 'external' when another app should open it.
class FontPreviewScreen extends StatefulWidget {
  final FileEntry entry;
  const FontPreviewScreen({super.key, required this.entry});

  @override
  State<FontPreviewScreen> createState() => _FontPreviewScreenState();
}

class _FontPreviewScreenState extends State<FontPreviewScreen> {
  String? _family;
  String? _error;
  double _size = 40;
  final TextEditingController _sample = TextEditingController(text: 'The quick brown fox jumps over the lazy dog');

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _sample.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      if (widget.entry.size > 12 * 1024 * 1024) {
        setState(() => _error = 'This font file is too large to preview (over 12 MB).');
        return;
      }
      final bytes = await ApiClient.I.fetchBytes(widget.entry.path);
      final family = 'kfprev${DateTime.now().microsecondsSinceEpoch}';
      final loader = FontLoader(family)..addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
      await loader.load();
      if (mounted) setState(() => _family = family);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'This font cannot be previewed here.');
    }
  }

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 4),
        child: Text(t, style: TextStyle(fontSize: 12, color: context.muted)),
      );

  @override
  Widget build(BuildContext context) {
    final f = _family;
    TextStyle st(double s) => TextStyle(fontFamily: f, fontSize: s, height: 1.3);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.entry.name, overflow: TextOverflow.ellipsis),
        actions: [IconButton(tooltip: 'Open with another app', icon: const Icon(Icons.open_in_new), onPressed: () => Navigator.pop(context, 'external'))],
      ),
      body: _error != null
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
          : f == null
              ? const Center(child: CircularProgressIndicator())
              : SelectionArea(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                    children: [
                      TextField(controller: _sample, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Sample text')),
                      Row(children: [
                        const Icon(Icons.text_fields, size: 18),
                        Expanded(child: Slider(value: _size, min: 12, max: 96, onChanged: (v) => setState(() => _size = v))),
                        Text('${_size.round()}'),
                      ]),
                      Text(_sample.text.isEmpty ? ' ' : _sample.text, style: st(_size)),
                      _label('Aa'),
                      Text('Aa Bb Cc', style: st(64)),
                      _label('Uppercase'),
                      Text('ABCDEFGHIJKLMNOPQRSTUVWXYZ', style: st(26)),
                      _label('Lowercase'),
                      Text('abcdefghijklmnopqrstuvwxyz', style: st(26)),
                      _label('Numbers and symbols'),
                      Text('0123456789  !@#\$%&*()?+-=/', style: st(26)),
                      _label('Paragraph'),
                      Text('Pack my box with five dozen liquor jugs. How vexingly quick daft zebras jump. The five boxing wizards jump quickly.', style: st(16)),
                    ],
                  ),
                ),
    );
  }
}
