import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/db_api.dart';
import '../../ui/theme.dart';
import 'db_widgets.dart';

/// Server status, variables, character sets / engines and the privileges of the connected MySQL user.
class ServerInfoScreen extends StatelessWidget {
  const ServerInfoScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('MySQL server'),
          bottom: const TabBar(isScrollable: true, tabs: [Tab(text: 'Status'), Tab(text: 'Variables'), Tab(text: 'Charsets'), Tab(text: 'Privileges')]),
        ),
        body: const TabBarView(children: [_KvTab(what: 'status'), _KvTab(what: 'variables'), _CharsetsTab(), _PrivsTab()]),
      ),
    );
  }
}

class _KvTab extends StatefulWidget {
  final String what;
  const _KvTab({required this.what});

  @override
  State<_KvTab> createState() => _KvTabState();
}

class _KvTabState extends State<_KvTab> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  List<List<String>> _rows = [];
  bool _loading = true;
  String? _error;
  final TextEditingController _f = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _f.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await DbApi.kv(widget.what);
      if (mounted) setState(() {
            _rows = r;
            _loading = false;
          });
    } catch (e) {
      if (mounted) setState(() {
            _loading = false;
            _error = e is ApiException ? e.message : '$e';
          });
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return ErrorPanel(message: _error!, onRetry: _load);
    final q = _f.text.trim().toLowerCase();
    final rows = _rows.where((r) => q.isEmpty || r.any((c) => c.toLowerCase().contains(q))).take(700).toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: TextField(controller: _f, onChanged: (_) => setState(() {}), decoration: const InputDecoration(hintText: 'Filter...', prefixIcon: Icon(Icons.search))),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: ListView.separated(
              itemCount: rows.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (_, i) => ListTile(
                dense: true,
                title: Text(rows[i][0], style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                subtitle: rows[i].length > 1 ? SelectableText(rows[i][1], style: const TextStyle(fontFamily: 'JetBrainsMono', fontSize: 12)) : null,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _CharsetsTab extends StatefulWidget {
  const _CharsetsTab();

  @override
  State<_CharsetsTab> createState() => _CharsetsTabState();
}

class _CharsetsTabState extends State<_CharsetsTab> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  Map<String, dynamic>? _d;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final v = await DbApi.charsets();
      if (mounted) setState(() => _d = v);
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_error != null) return ErrorPanel(message: _error!, onRetry: _load);
    final d = _d;
    if (d == null) return const Center(child: CircularProgressIndicator());
    final by = <String, List<String>>{};
    for (final x in (d['collations'] as List? ?? const [])) {
      final m = x as Map;
      by.putIfAbsent('${m['cs']}', () => []).add('${m['n']}');
    }
    final engines = [for (final e in (d['engines'] as List? ?? const [])) '$e'];
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const Text('Storage engines', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: [for (final e in engines) Chip(label: Text(e))]),
        const SizedBox(height: 16),
        for (final cs in by.keys.toList()..sort())
          Card(
            elevation: 0,
            color: context.cardBg,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: context.line)),
            child: ExpansionTile(
              shape: const Border(),
              collapsedShape: const Border(),
              title: Text(cs, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text('${by[cs]!.length} collation(s)'),
              children: [Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 12), child: Align(alignment: Alignment.centerLeft, child: SelectableText(by[cs]!.join('\n'), style: const TextStyle(fontFamily: 'JetBrainsMono', fontSize: 12))))],
            ),
          ),
      ],
    );
  }
}

class _PrivsTab extends StatefulWidget {
  const _PrivsTab();

  @override
  State<_PrivsTab> createState() => _PrivsTabState();
}

class _PrivsTabState extends State<_PrivsTab> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  Map<String, dynamic>? _d;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final v = await DbApi.grants();
      if (mounted) setState(() => _d = v);
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_error != null) return ErrorPanel(message: _error!, onRetry: _load);
    final d = _d;
    if (d == null) return const Center(child: CircularProgressIndicator());
    final grants = [for (final g in (d['grants'] as List? ?? const [])) '$g'];
    final users = d['users'];
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const Text('Your grants', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
        const SizedBox(height: 6),
        Card(
          elevation: 0,
          color: context.cardBg,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: context.line)),
          child: Padding(padding: const EdgeInsets.all(12), child: SelectableText(grants.join('\n\n'), style: const TextStyle(fontFamily: 'JetBrainsMono', fontSize: 11.5))),
        ),
        const SizedBox(height: 16),
        const Text('MySQL users', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
        const SizedBox(height: 6),
        if (users is List)
          for (final u in users) ListTile(dense: true, leading: const Icon(Icons.person_outline), title: Text('${(u as Map)['User']}'), subtitle: Text('${u['Host']}'))
        else
          Text('Your MySQL user cannot list other users. On cPanel, manage users from the Users screen after linking cPanel.', style: TextStyle(color: context.muted)),
      ],
    );
  }
}
