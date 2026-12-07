import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api.dart';
import '../core/models.dart';
import '../core/storage.dart';
import '../editor/highlighter.dart';
import '../ui/dialogs.dart';
import 'diff_screen.dart';
import 'html_preview_screen.dart';
import 'markdown_preview_screen.dart';

const Color _bg = Color(0xFF14121F);
const Color _bar = Color(0xFF1C1930);
const Color _fg = Color(0xFFE6E1F5);
const Color _dim = Color(0xFF7A83A8);
const Color _accent = Color(0xFFB9A2FF);

class _Snap {
  final String text;
  final TextSelection sel;
  const _Snap(this.text, this.sel);
}

class EditorScreen extends StatefulWidget {
  final FileEntry entry;
  final bool partial; // big file: only the first part is shown, read-only
  const EditorScreen({super.key, required this.entry, this.partial = false});

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> {
  final CodeController _ctl = CodeController();
  final FocusNode _focus = FocusNode();
  final ScrollController _vScroll = ScrollController();
  final ScrollController _hScroll = ScrollController();
  final TextEditingController _findCtl = TextEditingController();
  final TextEditingController _replCtl = TextEditingController();
  final ValueNotifier<String> _cursor = ValueNotifier<String>('Ln 1, Col 1');

  bool _loading = true;
  bool _dirty = false;
  bool _saving = false;
  String? _error;
  int _mtime = 0;
  double _font = 13;

  // undo and redo
  late _Snap _base;
  final List<_Snap> _undo = [];
  final List<_Snap> _redo = [];
  Timer? _debounce;
  bool _applying = false;

  // layout metrics
  int _lineCount = 1;
  int _maxLen = 1;
  String _gutter = '1';

  // find and replace
  bool _findOpen = false;
  bool _replOpen = false;
  bool _matchCase = false;
  List<int> _matches = [];
  int _matchIdx = -1;

  @override
  void initState() {
    super.initState();
    _mtime = widget.entry.mtime;
    _ctl.lang = langForExt(widget.entry.ext);
    Prefs.editorWrap().then((v) {
      if (mounted) setState(() => _wrap = v);
    });
    _focus.addListener(() {
      if (mounted) setState(() {});
    });
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _ctl.dispose();
    _focus.dispose();
    _vScroll.dispose();
    _hScroll.dispose();
    _findCtl.dispose();
    _replCtl.dispose();
    _cursor.dispose();
    super.dispose();
  }

  bool get _ro => !widget.entry.writable || widget.partial;
  bool get _isJson => _ctl.lang.id == 'json';

  // big files
  static const int _chunk = 524288;
  static const int _maxPartial = 8 * 1024 * 1024;
  final List<int> _raw = [];
  bool _more = false;
  bool _loadingMore = false;

  // word wrap, saved text (for Discard and Changes) and line endings
  bool _wrap = false;
  String _savedText = '';
  bool _crlf = false;

  TextStyle get _style => TextStyle(fontFamily: 'JetBrainsMono', fontSize: _font, height: 1.5, color: _fg);
  double get _lineH => _font * 1.5;

  String _decodePartial() {
    var t = utf8.decode(_raw, allowMalformed: true);
    if (_more && t.endsWith('\uFFFD')) t = t.substring(0, t.length - 1); // a character cut in half at the end
    return t.replaceAll('\r\n', '\n');
  }

  Future<void> _load() async {
    try {
      final Uint8List bytes;
      if (widget.partial) {
        bytes = await ApiClient.I.fetchRange(widget.entry.path, 0, _chunk - 1);
        _raw
          ..clear()
          ..addAll(bytes);
        _more = widget.entry.size > _raw.length;
      } else {
        bytes = await ApiClient.I.fetchBytes(widget.entry.path);
      }
      final probe = bytes.length > 8000 ? bytes.sublist(0, 8000) : bytes;
      if (probe.contains(0)) {
        if (mounted) {
          setState(() {
            _loading = false;
            _error = 'This looks like a binary file, so it cannot be edited as text.';
          });
        }
        return;
      }
      final String text;
      if (widget.partial) {
        text = _decodePartial();
      } else {
        final raw = utf8.decode(bytes, allowMalformed: true);
        _crlf = '\r\n'.allMatches(raw).length * 2 > '\n'.allMatches(raw).length; // mostly Windows line endings: keep them when saving
        text = raw.replaceAll('\r\n', '\n');
      }
      _savedText = text;
      _ctl.text = text;
      _ctl.selection = const TextSelection.collapsed(offset: 0);
      _base = _Snap(text, _ctl.selection);
      _metrics();
      _ctl.addListener(_onChanged);
      if (mounted) setState(() => _loading = false);
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e is ApiException ? e.message : 'Could not open the file.';
        });
      }
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_more) return;
    setState(() => _loadingMore = true);
    try {
      final start = _raw.length;
      final bytes = await ApiClient.I.fetchRange(widget.entry.path, start, start + _chunk - 1);
      _raw.addAll(bytes);
      _more = bytes.isNotEmpty && _raw.length < widget.entry.size && _raw.length < _maxPartial;
      final t = _decodePartial();
      final keep = _ctl.selection.isValid ? math.min(_ctl.selection.baseOffset, t.length) : 0;
      _applying = true;
      _ctl.value = TextEditingValue(text: t, selection: TextSelection.collapsed(offset: keep < 0 ? 0 : keep));
      _applying = false;
      _savedText = t;
      _base = _Snap(t, _ctl.selection);
      _metrics();
      _updateCursor();
    } catch (e) {
      if (mounted) await showError(context, e);
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  // ----- word wrap, JSON, discard, changes

  bool get _canPreview => const {'md', 'markdown', 'html', 'htm'}.contains(widget.entry.ext.toLowerCase());

  void _preview() {
    final x = widget.entry.ext.toLowerCase();
    final text = _ctl.text;
    final isMd = x == 'md' || x == 'markdown';
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => isMd ? MarkdownPreviewScreen(title: widget.entry.name, text: text) : HtmlPreviewScreen(title: widget.entry.name, html: text),
      ),
    );
  }

  Future<void> _copyAll() async {
    final t = _ctl.text;
    if (t.isEmpty) {
      toast(context, 'Nothing to copy');
      return;
    }
    await Clipboard.setData(ClipboardData(text: t));
    if (!mounted) return;
    toast(context, _more ? 'Copied the loaded part of the file (${t.length} characters)' : 'Copied all (${t.length} characters)');
  }

  Future<void> _copySelection() async {
    final sel = _ctl.selection;
    final t = _ctl.text;
    if (!sel.isValid || sel.isCollapsed || sel.end > t.length) return;
    await Clipboard.setData(ClipboardData(text: t.substring(sel.start, sel.end)));
    if (!mounted) return;
    toast(context, 'Copied selection');
  }

  Future<void> _toggleWrap() async {
    setState(() => _wrap = !_wrap);
    Prefs.saveEditorWrap(_wrap);
    if (_wrap && mounted) toast(context, 'Word wrap is on. Line numbers are hidden while it is on.');
  }

  Future<void> _formatJson({bool minify = false}) async {
    final text = _ctl.text;
    try {
      final v = jsonDecode(text);
      var out = minify ? jsonEncode(v) : const JsonEncoder.withIndent('  ').convert(v);
      if (text.endsWith('\n')) out += '\n';
      if (out == text) {
        if (mounted) toast(context, minify ? 'Already minified' : 'Already formatted');
        return;
      }
      _ctl.value = TextEditingValue(text: out, selection: const TextSelection.collapsed(offset: 0)); // a normal edit, so Undo works
    } on FormatException catch (e) {
      var where = '';
      final off = e.offset;
      if (off != null) {
        final line = '\n'.allMatches(text.substring(0, off.clamp(0, text.length))).length + 1;
        where = 'Line $line: ';
      }
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Not valid JSON'),
          content: Text('$where${e.message}'),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
        ),
      );
    }
  }

  Future<void> _discard() async {
    final ok = await confirmDialog(context, 'Discard changes?', 'Go back to the saved version of this file. You can still use Undo afterwards.', action: 'Discard', danger: true);
    if (!ok) return;
    _debounce?.cancel();
    _commit();
    _undo.add(_Snap(_ctl.text, _ctl.selection));
    _redo.clear();
    _apply(_Snap(_savedText, const TextSelection.collapsed(offset: 0)));
    if (mounted) setState(() => _dirty = false);
  }

  void _showDiff() {
    _debounce?.cancel();
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => DiffScreen(title: widget.entry.name, oldText: _savedText, newText: _ctl.text)));
  }

  void _metrics() {
    final t = _ctl.text;
    var lines = 1;
    var maxLen = 0;
    var cur = 0;
    for (var i = 0; i < t.length; i++) {
      if (t.codeUnitAt(i) == 10) {
        lines++;
        if (cur > maxLen) maxLen = cur;
        cur = 0;
      } else {
        cur++;
      }
    }
    if (cur > maxLen) maxLen = cur;
    if (lines != _lineCount || _gutter.isEmpty) {
      _gutter = List<String>.generate(lines, (i) => '${i + 1}').join('\n');
    }
    _lineCount = lines;
    _maxLen = math.max(1, maxLen);
  }

  void _updateCursor() {
    final off = _ctl.selection.isValid ? _ctl.selection.baseOffset.clamp(0, _ctl.text.length) : 0;
    final before = _ctl.text.substring(0, off);
    final nl = before.lastIndexOf('\n');
    var line = 1;
    for (var i = 0; i < before.length; i++) {
      if (before.codeUnitAt(i) == 10) line++;
    }
    _cursor.value = 'Ln $line, Col ${off - nl}';
  }

  void _onChanged() {
    if (_applying) return;
    if (_ctl.text != _base.text) {
      if (!_dirty) setState(() => _dirty = true);
      _metrics();
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 500), _commit);
      if (_findOpen) _recount(keepIndex: true);
      setState(() {});
    }
    _updateCursor();
  }

  void _commit() {
    if (_ctl.text == _base.text) return;
    _undo.add(_base);
    final cap = _ctl.text.length > 100000 ? 20 : 200;
    if (_undo.length > cap) _undo.removeAt(0);
    _redo.clear();
    _base = _Snap(_ctl.text, _ctl.selection);
    if (mounted) setState(() {});
  }

  void _apply(_Snap s) {
    _applying = true;
    _ctl.value = TextEditingValue(text: s.text, selection: s.sel);
    _applying = false;
    _base = s;
    _metrics();
    _updateCursor();
    setState(() => _dirty = true);
  }

  void _doUndo() {
    _debounce?.cancel();
    _commit();
    if (_undo.isEmpty) return;
    _redo.add(_Snap(_ctl.text, _ctl.selection));
    _apply(_undo.removeLast());
  }

  void _doRedo() {
    _debounce?.cancel();
    _commit();
    if (_redo.isEmpty) return;
    _undo.add(_Snap(_ctl.text, _ctl.selection));
    _apply(_redo.removeLast());
  }

  void _insert(String s) {
    final v = _ctl.value;
    final sel = v.selection.isValid ? v.selection : TextSelection.collapsed(offset: v.text.length);
    final t = v.text.replaceRange(sel.start, sel.end, s);
    _ctl.value = TextEditingValue(text: t, selection: TextSelection.collapsed(offset: sel.start + s.length));
    _focus.requestFocus();
  }

  // ------------------------------------------------------------- scrolling

  void _scrollToOffset(int offset) {
    final text = _ctl.text;
    final off = offset.clamp(0, text.length);
    var line = 0;
    for (var i = 0; i < off; i++) {
      if (text.codeUnitAt(i) == 10) line++;
    }
    if (!_vScroll.hasClients || _wrap) return;
    final target = math.max(0.0, line * _lineH - _vScroll.position.viewportDimension / 3);
    _vScroll.animateTo(math.min(target, _vScroll.position.maxScrollExtent), duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
  }

  Future<void> _gotoLine() async {
    final v = await promptText(context, 'Go to line', label: 'Line number (1 to $_lineCount)', action: 'Go');
    final n = int.tryParse(v ?? '');
    if (n == null) return;
    final line = n.clamp(1, _lineCount);
    var off = 0;
    var cur = 1;
    final t = _ctl.text;
    while (cur < line) {
      final i = t.indexOf('\n', off);
      if (i < 0) break;
      off = i + 1;
      cur++;
    }
    _ctl.selection = TextSelection.collapsed(offset: off);
    _focus.requestFocus();
    _scrollToOffset(off);
  }

  // ------------------------------------------------------- find and replace

  void _recount({bool keepIndex = false}) {
    final q = _findCtl.text;
    final res = <int>[];
    if (q.isNotEmpty) {
      final hay = _matchCase ? _ctl.text : _ctl.text.toLowerCase();
      final needle = _matchCase ? q : q.toLowerCase();
      var i = hay.indexOf(needle);
      while (i >= 0 && res.length < 5000) {
        res.add(i);
        i = hay.indexOf(needle, i + math.max(1, needle.length));
      }
    }
    _matches = res;
    if (!keepIndex || _matchIdx >= res.length) _matchIdx = res.isEmpty ? -1 : 0;
  }

  void _selectMatch(int idx) {
    if (_matches.isEmpty) return;
    _matchIdx = (idx % _matches.length + _matches.length) % _matches.length;
    final start = _matches[_matchIdx];
    _ctl.selection = TextSelection(baseOffset: start, extentOffset: start + _findCtl.text.length);
    _focus.requestFocus();
    _scrollToOffset(start);
    setState(() {});
  }

  void _findNext(int dir) {
    if (_matches.isEmpty) {
      _recount();
    }
    if (_matches.isEmpty) {
      setState(() {});
      return;
    }
    final from = _ctl.selection.isValid ? _ctl.selection.start : 0;
    int idx;
    if (dir > 0) {
      idx = _matches.indexWhere((m) => m > from || (m == from && _ctl.selection.isCollapsed));
      if (idx < 0) idx = 0;
    } else {
      idx = _matches.lastIndexWhere((m) => m < from);
      if (idx < 0) idx = _matches.length - 1;
    }
    _selectMatch(idx);
  }

  void _replaceOne() {
    final q = _findCtl.text;
    if (q.isEmpty) return;
    final sel = _ctl.selection;
    final picked = sel.isValid && !sel.isCollapsed ? _ctl.text.substring(sel.start, sel.end) : '';
    final same = _matchCase ? picked == q : picked.toLowerCase() == q.toLowerCase();
    if (same) {
      final t = _ctl.text.replaceRange(sel.start, sel.end, _replCtl.text);
      _ctl.value = TextEditingValue(text: t, selection: TextSelection.collapsed(offset: sel.start + _replCtl.text.length));
      _recount();
    }
    _findNext(1);
  }

  void _replaceAll() {
    final q = _findCtl.text;
    if (q.isEmpty) return;
    _recount();
    final n = _matches.length;
    if (n == 0) return;
    final re = RegExp(RegExp.escape(q), caseSensitive: _matchCase);
    final t = _ctl.text.replaceAll(re, _replCtl.text.replaceAll(r'$', r'$'));
    _ctl.value = TextEditingValue(text: t, selection: const TextSelection.collapsed(offset: 0));
    _recount();
    if (mounted) toast(context, 'Replaced $n occurrence(s)');
  }

  // ---------------------------------------------------------------- save

  Future<void> _save({bool force = false}) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final out = _crlf ? _ctl.text.replaceAll('\n', '\r\n') : _ctl.text;
      final r = await ApiClient.I.save(widget.entry.path, out, _mtime, force);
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
      _savedText = _ctl.text;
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
        toast(context, 'Syntax check is not available on this server. Save the file first.');
        return;
      }
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(r['ok'] == true ? 'No syntax errors' : 'Syntax problem'),
          content: SingleChildScrollView(child: Text('${r['message'] ?? ''}')),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
        ),
      );
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  // ------------------------------------------------------------------ UI

  Widget _tool(IconData icon, String label, VoidCallback? onTap, {bool on = false}) {
    final enabled = onTap != null;
    final c = !enabled ? _dim.withOpacity(0.5) : (on ? _accent : _fg);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(children: [
          Icon(icon, size: 18, color: c),
          if (label.isNotEmpty) ...[const SizedBox(width: 6), Text(label, style: TextStyle(color: c, fontSize: 13, fontWeight: FontWeight.w500))],
        ]),
      ),
    );
  }

  Widget _field(TextEditingController c, String hint, {ValueChanged<String>? onChanged, ValueChanged<String>? onSubmit}) {
    return SizedBox(
      height: 38,
      child: TextField(
        controller: c,
        onChanged: onChanged,
        onSubmitted: onSubmit,
        autocorrect: false,
        enableSuggestions: false,
        style: const TextStyle(color: _fg, fontSize: 14),
        cursorColor: _accent,
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: const TextStyle(color: _dim),
          filled: true,
          fillColor: _bg,
          contentPadding: const EdgeInsets.symmetric(horizontal: 10),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
        ),
      ),
    );
  }

  Widget _findBar() {
    final count = _findCtl.text.isEmpty ? '' : (_matches.isEmpty ? 'No match' : '${_matchIdx + 1} of ${_matches.length}');
    return Container(
      color: _bar,
      padding: const EdgeInsets.fromLTRB(10, 0, 4, 8),
      child: Column(
        children: [
          Row(children: [
            Expanded(
              child: _field(_findCtl, 'Find', onChanged: (_) {
                _recount();
                setState(() {});
                if (_matches.isNotEmpty) _selectMatch(0);
              }, onSubmit: (_) => _findNext(1)),
            ),
            const SizedBox(width: 6),
            Text(count, style: const TextStyle(color: _dim, fontSize: 12)),
            _tool(Icons.keyboard_arrow_up, '', () => _findNext(-1)),
            _tool(Icons.keyboard_arrow_down, '', () => _findNext(1)),
            _tool(Icons.text_fields, '', () {
              setState(() => _matchCase = !_matchCase);
              _recount();
            }, on: _matchCase),
            _tool(Icons.close, '', () => setState(() {
                  _findOpen = false;
                  _replOpen = false;
                })),
          ]),
          if (_replOpen) ...[
            const SizedBox(height: 6),
            Row(children: [
              Expanded(child: _field(_replCtl, 'Replace with')),
              const SizedBox(width: 6),
              TextButton(onPressed: _replaceOne, child: const Text('Replace')),
              TextButton(onPressed: _replaceAll, child: const Text('All')),
            ]),
          ],
        ],
      ),
    );
  }

  Widget _symbolBar() {
    const syms = ['Tab', '{', '}', '(', ')', '[', ']', '<', '>', ';', ':', '"', "'", '=', r'$', '/', r'\', '?', '!', '&', '|', '-', '_', '#'];
    return Container(
      height: 40,
      color: _bar,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final s in syms)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _insert(s == 'Tab' ? '    ' : s),
              child: Container(
                alignment: Alignment.center,
                constraints: const BoxConstraints(minWidth: 44),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Text(s, style: const TextStyle(color: _fg, fontSize: 16, fontFamily: 'JetBrainsMono')),
              ),
            ),
        ],
      ),
    );
  }

  Widget _statusBar() {
    return Container(
      color: _bar,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            PopupMenuButton<String>(
              color: const Color(0xFF241F3A),
              tooltip: 'Language',
              onSelected: (id) => setState(() => _ctl.setLang(kLangs[id]!)),
              itemBuilder: (_) => [
                for (final l in kLangs.values) PopupMenuItem(value: l.id, child: Text(l.label, style: const TextStyle(color: _fg))),
              ],
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: _bg, borderRadius: BorderRadius.circular(8)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(_ctl.lang.label, style: const TextStyle(color: _fg, fontSize: 12)),
                  const Icon(Icons.arrow_drop_down, color: _dim, size: 18),
                ]),
              ),
            ),
            const Spacer(),
            ValueListenableBuilder<String>(
              valueListenable: _cursor,
              builder: (_, v, __) => Text(v, style: const TextStyle(color: _dim, fontSize: 12)),
            ),
            const SizedBox(width: 14),
            const Text('Spaces: 4', style: TextStyle(color: _dim, fontSize: 12)),
            const SizedBox(width: 14),
            const Text('UTF-8', style: TextStyle(color: _dim, fontSize: 12)),
          ],
        ),
      ),
    );
  }

  Widget _fieldWidget() {
    return TextField(
      controller: _ctl,
      focusNode: _focus,
      maxLines: null,
      keyboardType: TextInputType.multiline,
      textAlignVertical: TextAlignVertical.top,
      autocorrect: false,
      enableSuggestions: false,
      smartDashesType: SmartDashesType.disabled,
      smartQuotesType: SmartQuotesType.disabled,
      inputFormatters: [AutoIndentFormatter()],
      style: _style,
      cursorColor: _accent,
      readOnly: _ro,
      showCursor: !_ro,
      scrollPhysics: const NeverScrollableScrollPhysics(),
      decoration: const InputDecoration(isCollapsed: true, border: InputBorder.none, contentPadding: EdgeInsets.zero),
    );
  }

  Widget _editor() {
    return LayoutBuilder(builder: (context, box) {
      if (_wrap) {
        return Container(
          color: _bg,
          child: SingleChildScrollView(
            controller: _vScroll,
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12), child: _fieldWidget()),
          ),
        );
      }
      final tp = TextPainter(text: TextSpan(text: 'M', style: _style), textDirection: TextDirection.ltr)..layout();
      final cw = tp.width;
      final digits = '$_lineCount'.length;
      final gutterW = math.max(2, digits) * cw + 22;
      final contentW = math.max(box.maxWidth - gutterW, (_maxLen + 6) * cw);
      return Container(
        color: _bg,
        child: SingleChildScrollView(
          controller: _vScroll,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: gutterW,
                  padding: const EdgeInsets.only(right: 10),
                  child: Text(_gutter, textAlign: TextAlign.right, style: _style.copyWith(color: _dim)),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    controller: _hScroll,
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(width: contentW, child: _fieldWidget()),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final isPhp = widget.entry.ext.toLowerCase() == 'php';
    final ready = !_loading && _error == null;
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await confirmDialog(context, 'Discard changes?', 'You have unsaved changes in this file.',
            action: 'Discard', danger: true);
        if (leave && context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        backgroundColor: _bg,
        appBar: AppBar(
          titleSpacing: 0,
          title: Text('${widget.entry.path}${_dirty ? ' *' : ''}', style: const TextStyle(fontSize: 15), overflow: TextOverflow.ellipsis),
          actions: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: const Color(0xFF3B1AA8), padding: const EdgeInsets.symmetric(horizontal: 12)),
                onPressed: (_dirty && !_saving && ready && !_ro) ? _save : null,
                icon: _saving
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.save_outlined, size: 18),
                label: const Text('Save'),
              ),
            ),
            PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'lint') _lint();
                if (v == 'minify') _formatJson(minify: true);
                if (v == 'copyall') _copyAll();
                if (v == 'copysel') _copySelection();
                if (v == 'plus') setState(() => _font = math.min(24.0, _font + 1));
                if (v == 'minus') setState(() => _font = math.max(9.0, _font - 1));
              },
              itemBuilder: (_) => [
                if (isPhp) const PopupMenuItem(value: 'lint', child: Text('Check syntax (saved file)')),
                if (_isJson && !_ro) const PopupMenuItem(value: 'minify', child: Text('Minify JSON')),
                const PopupMenuItem(value: 'copyall', child: Text('Copy all')),
                if (_ctl.selection.isValid && !_ctl.selection.isCollapsed) const PopupMenuItem(value: 'copysel', child: Text('Copy selection')),
                const PopupMenuItem(value: 'plus', child: Text('Larger text')),
                const PopupMenuItem(value: 'minus', child: Text('Smaller text')),
              ],
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, style: const TextStyle(color: _fg))))
                : Column(
                    children: [
                      Container(
                        color: _bar,
                        height: 42,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          children: [
                            _tool(Icons.undo, '', _ro || (_undo.isEmpty && _ctl.text == _base.text) ? null : _doUndo),
                            _tool(Icons.redo, '', _ro || _redo.isEmpty ? null : _doRedo),
                            _tool(Icons.search, 'Find', () => setState(() {
                                  _findOpen = true;
                                  _recount();
                                }), on: _findOpen),
                            _tool(Icons.find_replace, 'Replace', _ro
                                ? null
                                : () => setState(() {
                                      _findOpen = true;
                                      _replOpen = true;
                                      _recount();
                                    }), on: _replOpen),
                            _tool(Icons.format_list_numbered, 'Go to Line', _gotoLine),
                            if (_canPreview) _tool(Icons.visibility_outlined, 'Preview', _preview),
                            _tool(Icons.wrap_text, 'Wrap', _toggleWrap, on: _wrap),
                            if (_isJson) _tool(Icons.data_object, 'Format', _ro ? null : _formatJson),
                            _tool(Icons.difference_outlined, 'Changes', _dirty ? _showDiff : null),
                            _tool(Icons.settings_backup_restore, 'Discard', (_dirty && !_ro) ? _discard : null),
                          ],
                        ),
                      ),
                      if (widget.partial)
                        Container(
                          width: double.infinity,
                          color: const Color(0xFF4A3410),
                          padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
                          child: Row(children: [
                            Expanded(
                              child: Text(
                                'Read-only: showing the first ${fmtBytes(_raw.length)} of ${fmtBytes(widget.entry.size)}.${_more ? '' : ' (viewing limit reached)'}',
                                style: const TextStyle(color: Color(0xFFFFE082), fontSize: 12),
                              ),
                            ),
                            if (_more)
                              TextButton(
                                onPressed: _loadingMore ? null : _loadMore,
                                child: Text(_loadingMore ? 'Loading...' : 'Load next ${fmtBytes(_chunk)}', style: const TextStyle(fontSize: 12)),
                              ),
                          ]),
                        ),
                      if (_ro && !widget.partial)
                        Container(
                          width: double.infinity,
                          color: const Color(0xFF4A3410),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          child: const Row(children: [
                            Icon(Icons.lock_outline, size: 16, color: Color(0xFFFFC107)),
                            SizedBox(width: 8),
                            Expanded(child: Text('Read-only: you do not have permission to change this file.', style: TextStyle(color: Color(0xFFFFE082), fontSize: 12))),
                          ]),
                        ),
                      if (_findOpen) _findBar(),
                      Expanded(child: _editor()),
                      if (_focus.hasFocus && !_ro) _symbolBar(),
                      _statusBar(),
                    ],
                  ),
      ),
    );
  }
}
