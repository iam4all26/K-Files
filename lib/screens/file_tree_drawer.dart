import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/models.dart';
import '../ui/theme.dart';

/// Percentage ring used for the disk usage.
class DiskRing extends StatelessWidget {
  final double frac;
  final double size;
  const DiskRing({super.key, required this.frac, this.size = 46});

  @override
  Widget build(BuildContext context) {
    final f = frac.clamp(0.0, 1.0).toDouble();
    final color = f > 0.95 ? const Color(0xFFFF4D6D) : (f > 0.85 ? const Color(0xFFFFA726) : const Color(0xFF4ADE80));
    return SizedBox(
      width: size,
      height: size,
      child: Stack(alignment: Alignment.center, children: [
        SizedBox(width: size, height: size, child: CircularProgressIndicator(value: f, strokeWidth: size * 0.1, backgroundColor: Colors.white24, color: color)),
        Text('${(f * 100).round()}%', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: size * 0.27)),
      ]),
    );
  }
}

/// Slide-in folder tree. Tap a folder to open it, tap the arrow to expand it.
class FileTreeDrawer extends StatefulWidget {
  final String cwd;
  final Map<String, dynamic> stats;
  final bool hidden;
  final void Function(String path) onOpen;
  const FileTreeDrawer({super.key, required this.cwd, required this.stats, required this.hidden, required this.onOpen});

  @override
  State<FileTreeDrawer> createState() => _FileTreeDrawerState();
}

class _FileTreeDrawerState extends State<FileTreeDrawer> {
  // Kept between openings, so the tree comes back exactly as it was, instantly.
  static String _root = '.';
  static final Map<String, List<FileEntry>> _kids = {};
  static final Set<String> _open = {};

  final Set<String> _busy = {};
  final GlobalKey _curKey = GlobalKey();
  String? _error;

  @override
  void initState() {
    super.initState();
    _scrollToCurrent();
    _reveal();
  }

  void _scrollToCurrent() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _curKey.currentContext;
      if (c != null) Scrollable.ensureVisible(c, alignment: 0.35, duration: Duration.zero);
    });
  }

  List<String> _segs(String p) => p.split('/').where((s) => s.isNotEmpty && s != '.').toList();

  String _join(String base, String name) => base == '.' ? name : '$base/$name';

  String _nameOf(String p) => p == '.' ? 'Home folder' : p.split('/').last;

  Future<void> _load(String p, {bool force = false}) async {
    if ((!force && _kids.containsKey(p)) || _busy.contains(p)) return;
    if (mounted) setState(() => _busy.add(p));
    try {
      final r = await ApiClient.I.list(p, hidden: widget.hidden, dirsOnly: true);
      final dirs = r.entries.where((e) => e.isDir).toList()..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      if (mounted) setState(() => _kids[p] = dirs);
    } catch (e) {
      if (mounted) {
        setState(() {
          _kids[p] = const [];
          _error = e is ApiException ? e.message : '$e';
        });
      }
    } finally {
      if (mounted) setState(() => _busy.remove(p));
    }
  }

  /// Opens the tree down to the folder that is showing in the file list.
  Future<void> _reveal() async {
    final cwd = widget.cwd;
    List<String> segs;
    if (_root == '.') {
      segs = _segs(cwd);
    } else if (cwd == _root || cwd.startsWith('$_root/')) {
      segs = _segs(cwd.substring(_root.length));
    } else {
      _root = '.'; // the open folder is outside the chosen root, so start from the home folder
      segs = _segs(cwd);
    }
    var p = _root;
    final chain = <String>[p];
    for (final s in segs) {
      p = _join(p, s);
      chain.add(p);
    }
    // open every folder on the way to the current one (instant when they are remembered)
    for (final c in chain) {
      await _load(c);
      if (!mounted) return;
      setState(() => _open.add(c));
    }
    _scrollToCurrent();
    // pick up folders created or deleted since the tree was last open
    await _load(chain.last, force: true);
    if (mounted) _scrollToCurrent();
  }

  Future<void> _toggle(String p) async {
    if (_open.contains(p)) {
      setState(() => _open.remove(p));
      return;
    }
    await _load(p);
    if (mounted) setState(() => _open.add(p));
  }

  void _go(String p) {
    Navigator.pop(context);
    widget.onOpen(p);
  }

  Future<void> _pickRoot() async {
    await _load('.');
    if (!mounted) return;
    final tops = _kids['.'] ?? const <FileEntry>[];
    final r = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: context.panel,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          ListTile(leading: const Icon(Icons.home_outlined), title: const Text('Home folder'), trailing: _root == '.' ? const Icon(Icons.check) : null, onTap: () => Navigator.pop(ctx, '.')),
          for (final t in tops)
            ListTile(leading: const Icon(Icons.dns_outlined), title: Text(t.name), trailing: _root == t.path ? const Icon(Icons.check) : null, onTap: () => Navigator.pop(ctx, t.path)),
        ]),
      ),
    );
    if (r == null || !mounted) return;
    setState(() {
      _root = r;
      _open.clear();
    });
    await _load(r);
    if (mounted) setState(() => _open.add(r));
  }

  Widget _node(String p, int depth, String label) {
    final kids = _kids[p];
    final open = _open.contains(p);
    final loading = _busy.contains(p);
    final current = p == widget.cwd;
    final hasKids = kids == null || kids.isNotEmpty;
    final row = Padding(
      key: current ? _curKey : null,
      padding: EdgeInsets.only(left: 6.0 + depth * 18),
      child: Row(children: [
        SizedBox(
          width: 30,
          height: 40,
          child: hasKids
              ? InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => _toggle(p),
                  child: loading
                      ? const Center(child: SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white70)))
                      : Icon(open ? Icons.keyboard_arrow_down : Icons.chevron_right, color: Colors.white70, size: 22),
                )
              : null,
        ),
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => _go(p),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              decoration: BoxDecoration(color: current ? Colors.white.withAlpha(30) : null, borderRadius: BorderRadius.circular(12)),
              child: Row(children: [
                Icon(open || current ? Icons.folder_open : Icons.folder, color: open || current ? const Color(0xFFD8CCFF) : const Color(0xFFFFB400), size: 24),
                const SizedBox(width: 10),
                Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: current ? FontWeight.w800 : FontWeight.w500))),
              ]),
            ),
          ),
        ),
      ]),
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      row,
      if (open && kids != null) for (final k in kids) _node(k.path, depth + 1, k.name),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final used = (widget.stats['used'] as num?)?.toDouble();
    final limit = (widget.stats['limit'] as num?)?.toDouble();
    final account = '${widget.stats['source']}' == 'account';
    return Drawer(
      width: 322,
      backgroundColor: Colors.transparent,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.horizontal(right: Radius.circular(30))),
      child: ClipRRect(
        borderRadius: const BorderRadius.horizontal(right: Radius.circular(30)),
        child: Container(
          decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0xFF6D28D9), Color(0xFF3B1590), Color(0xFF1C0B4A)], begin: Alignment.topCenter, end: Alignment.bottomCenter)),
          child: SafeArea(
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 12, 8),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Padding(padding: EdgeInsets.only(top: 4), child: Icon(Icons.account_tree_outlined, color: Colors.white, size: 30)),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('File Tree', style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800)),
                      SizedBox(height: 2),
                      Text('Browse and manage your directories', style: TextStyle(color: Color(0xFFE4DAFF), fontSize: 12.5)),
                    ]),
                  ),
                  IconButton(style: IconButton.styleFrom(backgroundColor: Colors.white.withAlpha(36)), icon: const Icon(Icons.close, color: Colors.white), onPressed: () => Navigator.pop(context)),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
                child: Material(
                  color: Colors.white.withAlpha(34),
                  borderRadius: BorderRadius.circular(20),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: _pickRoot,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      child: Row(children: [
                        const Icon(Icons.dns_outlined, color: Colors.white),
                        const SizedBox(width: 12),
                        Expanded(child: Text(_nameOf(_root), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800))),
                        const Icon(Icons.keyboard_arrow_down, color: Colors.white),
                      ]),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(8, 0, 10, 12),
                  children: [
                    if (_error != null) Padding(padding: const EdgeInsets.all(12), child: Text(_error!, style: const TextStyle(color: Color(0xFFFFB4B4), fontSize: 12.5))),
                    _node(_root, 0, _root == '.' ? '/ (home)' : '/ (${_nameOf(_root)})'),
                  ],
                ),
              ),
              if (used != null && limit != null && limit > 0)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(16, 12, 14, 12),
                    decoration: BoxDecoration(color: Colors.white.withAlpha(26), borderRadius: BorderRadius.circular(22), border: Border.all(color: Colors.white24)),
                    child: Row(children: [
                      const Icon(Icons.dns_outlined, color: Colors.white, size: 30),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(account ? 'Account quota' : 'Server Disk', style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800)),
                          Text('${fmtBytes(used)} of ${fmtBytes(limit)}', style: const TextStyle(color: Color(0xFFE4DAFF), fontSize: 12.5)),
                        ]),
                      ),
                      DiskRing(frac: used / limit, size: 52),
                    ]),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}
