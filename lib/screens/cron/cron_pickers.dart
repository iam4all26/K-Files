import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/cron_api.dart';
import '../../core/models.dart';
import '../../ui/dialogs.dart';
import '../../ui/kit.dart';
import '../../ui/theme.dart';
import '../db/db_widgets.dart';

/// Browse the hosting account and pick the script a cron job should run. Pops the path relative to the home folder.
class ServerFilePickerScreen extends StatefulWidget {
  final List<CronSite> sites;
  final String start;
  const ServerFilePickerScreen({super.key, this.sites = const [], this.start = '.'});

  @override
  State<ServerFilePickerScreen> createState() => _ServerFilePickerScreenState();
}

class _ServerFilePickerScreenState extends State<ServerFilePickerScreen> {
  late String _path;
  List<FileEntry> _items = [];
  bool _loading = true;
  String? _error;
  bool _all = false;
  final TextEditingController _filter = TextEditingController();

  static final RegExp _runnable = RegExp(r'\.(php|phtml|sh|py|pl|js)$', caseSensitive: false);

  @override
  void initState() {
    super.initState();
    _path = widget.start;
    _go(_path);
  }

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  Future<void> _go(String p) async {
    setState(() {
      _loading = true;
      _error = null;
      _filter.clear();
    });
    try {
      final r = await ApiClient.I.list(p, hidden: true);
      final items = [...r.entries]..sort((a, b) => a.isDir == b.isDir ? a.name.toLowerCase().compareTo(b.name.toLowerCase()) : (a.isDir ? -1 : 1));
      if (!mounted) return;
      setState(() {
        _path = p;
        _items = items;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e is ApiException ? e.message : '$e';
        });
      }
    }
  }

  String _parent(String p) {
    final i = p.lastIndexOf('/');
    return i > 0 ? p.substring(0, i) : '.';
  }

  @override
  Widget build(BuildContext context) {
    final q = _filter.text.trim().toLowerCase();
    final shown = _items.where((e) => (e.isDir || _all || _runnable.hasMatch(e.name)) && (q.isEmpty || e.name.toLowerCase().contains(q))).toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Choose the file to run'),
        actions: [
          IconButton(
            tooltip: _all ? 'Only scripts' : 'Show all file types',
            icon: Icon(_all ? Icons.filter_alt_off_outlined : Icons.filter_alt_outlined),
            onPressed: () => setState(() => _all = !_all),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
            child: Align(alignment: Alignment.centerLeft, child: Text('~/${_path == '.' ? '' : _path}', style: const TextStyle(fontFamily: 'JetBrainsMono', fontSize: 12.5))),
          ),
          if (widget.sites.isNotEmpty)
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  for (final s in widget.sites)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                      child: ActionChip(avatar: const Icon(Icons.language, size: 16), label: Text(s.domain), onPressed: () => _go(s.rel)),
                    ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
            child: TextField(controller: _filter, onChanged: (_) => setState(() {}), decoration: const InputDecoration(hintText: 'Filter by name...', prefixIcon: Icon(Icons.search))),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? ErrorPanel(message: _error!, onRetry: () => _go(_path))
                    : ListView(
                        children: [
                          if (_path != '.') ListTile(dense: true, leading: const Icon(Icons.arrow_upward), title: const Text('..'), onTap: () => _go(_parent(_path))),
                          for (final e in shown)
                            ListTile(
                              dense: true,
                              leading: Icon(e.isDir ? Icons.folder : Icons.insert_drive_file_outlined, color: e.isDir ? kYellow : context.accent),
                              title: Text(e.name, overflow: TextOverflow.ellipsis),
                              onTap: () => e.isDir ? _go(e.path) : Navigator.pop(context, e.path),
                            ),
                          if (shown.isEmpty) const Padding(padding: EdgeInsets.all(32), child: Center(child: Text('Nothing here'))),
                        ],
                      ),
          ),
        ],
      ),
    );
  }
}

/// PHP files on the account that look like cron scripts. Pops the absolute path of the one tapped.
class CronDetectScreen extends StatefulWidget {
  const CronDetectScreen({super.key});

  @override
  State<CronDetectScreen> createState() => _CronDetectScreenState();
}

class _CronDetectScreenState extends State<CronDetectScreen> {
  List<CronSuggestion>? _list;
  String? _error;
  String _q = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _list = null;
      _error = null;
    });
    try {
      final l = await CronApi.suggest();
      if (mounted) setState(() => _list = l);
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = _list;
    final q = _q.trim().toLowerCase();
    final shown = l == null ? <CronSuggestion>[] : [for (final s in l) if (q.isEmpty || '${s.rel} ${s.domain}'.toLowerCase().contains(q)) s];
    return Scaffold(
      backgroundColor: context.bg,
      body: Column(children: [
        HeroHeader(
          bottom: 18,
          child: Row(children: [
            IconButton(icon: const Icon(Icons.arrow_back, color: Colors.white), onPressed: () => Navigator.maybePop(context)),
            const Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Scripts Found', style: TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w800)),
                Text('PHP files that look like cron scripts', style: TextStyle(color: Color(0xFFD8CCFF), fontSize: 13)),
              ]),
            ),
            const ThemeToggleButton(color: Colors.white),
            IconButton(icon: const Icon(Icons.refresh, color: Colors.white), onPressed: _load),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
          child: TextField(onChanged: (v) => setState(() => _q = v), decoration: const InputDecoration(hintText: 'Search scripts...', prefixIcon: Icon(Icons.search))),
        ),
        Expanded(
          child: _error != null
              ? ErrorPanel(message: _error!, onRetry: _load)
              : l == null
                  ? const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [CircularProgressIndicator(), SizedBox(height: 12), Text('Looking through your account...')]))
                  : shown.isEmpty
                      ? const Center(child: Text('No cron-like scripts found'))
                      : ListView(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                          children: [
                            for (final s in shown)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: Panel(
                                  onTap: () => Navigator.pop(context, s.path),
                                  padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
                                  child: Row(children: [
                                    const PhpBadge(size: 44),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                        Text(s.rel.split('/').last, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                                        Text([if (s.domain.isNotEmpty) s.domain, s.rel.contains('/') ? s.rel.substring(0, s.rel.lastIndexOf('/')) : ''].where((x) => x.isNotEmpty).join('  /  '), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.muted, fontSize: 12)),
                                      ]),
                                    ),
                                    if (s.cron) Padding(padding: const EdgeInsets.only(right: 4), child: Icon(Icons.bolt, color: kYellow, size: 20)),
                                    Icon(Icons.chevron_right, color: context.muted),
                                  ]),
                                ),
                              ),
                          ],
                        ),
        ),
      ]),
    );
  }
}

/// Every website on the account with its folder and PHP version.
class CronSitesScreen extends StatefulWidget {
  final List<CronSite> sites;
  final String note;
  const CronSitesScreen({super.key, required this.sites, this.note = ''});

  @override
  State<CronSitesScreen> createState() => _CronSitesScreenState();
}

class _CronSitesScreenState extends State<CronSitesScreen> {
  late List<CronSite> _sites = widget.sites;
  late String _note = widget.note;
  bool _busy = false;

  Future<void> _refresh() async {
    setState(() => _busy = true);
    try {
      final d = await CronApi.sites(fresh: true);
      if (mounted) {
        setState(() {
          _sites = d.sites;
          _note = d.sitesNote;
        });
      }
    } catch (e) {
      if (mounted) await showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Websites and PHP versions'),
        actions: [IconButton(tooltip: 'Check again', icon: _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.refresh), onPressed: _busy ? null : _refresh)],
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          if (_note.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_note, style: TextStyle(color: Colors.orange.shade700, fontSize: 12.5))),
          if (_sites.isEmpty) const Padding(padding: EdgeInsets.all(32), child: Center(child: Text('No websites found'))),
          for (final s in _sites)
            Card(
              elevation: 0,
              color: context.cardBg,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              child: ListTile(
                leading: const Icon(Icons.language, color: kYellow),
                title: Text(s.domain, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text('/${s.rel == '.' ? '' : s.rel}   ${s.type}${s.how.isNotEmpty ? '  -  from ${s.how}' : ''}'),
                trailing: Text(s.label.isEmpty ? 'System' : s.label, style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
            ),
        ],
      ),
    );
  }
}
