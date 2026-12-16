import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/domains_api.dart';
import '../../core/workspace.dart';
import '../../ui/dialogs.dart';
import '../../ui/kit.dart';
import '../../ui/theme.dart';
import '../db/db_widgets.dart';
import 'domain_forms.dart';

const Map<String, String> _typeName = {'main': 'Main Domain', 'addon': 'Addon Domain', 'sub': 'Subdomain', 'alias': 'Alias'};
const Map<String, IconData> _typeIcon = {'main': Icons.language, 'sub': Icons.account_tree_outlined, 'addon': Icons.dns_outlined, 'alias': Icons.link};
const Map<String, Color> _typeColor = {
  'main': Color(0xFF5B3DE0),
  'sub': Color(0xFF2F6BFF),
  'addon': Color(0xFF12B886),
  'alias': Color(0xFFF59E0B),
  'red': Color(0xFFEC4899),
};

/// Domains, subdomains (also wildcard), addon domains, aliases and redirects of the cPanel account.
class DomainsScreen extends StatefulWidget {
  /// Shows the "add" choices straight away (used by the dashboard's Add Domain button).
  final bool addOnOpen;
  const DomainsScreen({super.key, this.addOnOpen = false});

  @override
  State<DomainsScreen> createState() => _DomainsScreenState();
}

class _DomainsScreenState extends State<DomainsScreen> {
  DomainsData? _d;
  bool _loading = true;
  String? _error;
  String _f = 'all';
  String _flt = '';
  String _q = '';
  bool _startedAdd = false;
  bool _dnsBusy = false;
  final Map<String, String> _dns = {};
  final TextEditingController _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load({bool resetDns = false}) async {
    if (resetDns) _dns.clear();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final d = await DomainsApi.load();
      if (!mounted) return;
      setState(() {
        _d = d;
        _loading = false;
      });
      if (d.linked) {
        _dnsQueue();
        if (widget.addOnOpen && !_startedAdd) {
          _startedAdd = true;
          _addChooser();
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = domErr(e);
        });
      }
    }
  }

  // DNS badges are checked one by one in the background, like the website does.
  Future<void> _dnsQueue() async {
    if (_dnsBusy || _d == null) return;
    _dnsBusy = true;
    final todo = [for (final e in _d!.domains) if (_dns[e.domain] == null) e.domain].take(30).toList();
    if (mounted) setState(() {
          for (final t in todo) {
            _dns[t] = 'wait';
          }
        });
    for (final dom in todo) {
      String s;
      try {
        s = (await DomainsApi.dns(dom)).status;
      } catch (_) {
        s = 'na';
      }
      if (!mounted) break;
      setState(() => _dns[dom] = s);
    }
    _dnsBusy = false;
  }

  // ---------- helpers ----------
  Color get _line => Theme.of(context).dividerColor;

  Widget _dnsChip(String? s) {
    if (s == null || s == 'wait') {
      return Row(mainAxisSize: MainAxisSize.min, children: [
        const SizedBox(width: 11, height: 11, child: CircularProgressIndicator(strokeWidth: 1.6)),
        const SizedBox(width: 5),
        Text('Checking', style: TextStyle(color: context.muted, fontSize: 12)),
      ]);
    }
    final Map<String, (IconData, Color, String)> kinds = {
      'ok': (Icons.check_circle, const Color(0xFF17B583), 'DNS OK'),
      'bad': (Icons.cancel, const Color(0xFFE5484D), 'Not found'),
      'away': (Icons.warning_amber_rounded, const Color(0xFFF59E0B), 'Points elsewhere'),
      'na': (Icons.remove_circle_outline, Colors.grey, 'Unknown'),
    };
    final t = kinds[s] ?? kinds['na']!;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(t.$1, size: 14, color: t.$2),
      const SizedBox(width: 4),
      Text(t.$3, style: TextStyle(color: t.$2, fontSize: 12, fontWeight: FontWeight.w600)),
    ]);
  }

  Widget _tag(String t, {Color? bg, Color? fg}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1.5),
        decoration: BoxDecoration(color: bg ?? context.soft, borderRadius: BorderRadius.circular(99)),
        child: Text(t, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: fg)),
      );

  Widget _iconBox(String type) => Container(
        width: 50,
        height: 50,
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [(_typeColor[type] ?? kPurple).withAlpha(255), (_typeColor[type] ?? kPurple).withAlpha(200)], begin: Alignment.topLeft, end: Alignment.bottomRight),
          borderRadius: BorderRadius.circular(15),
          boxShadow: [BoxShadow(color: (_typeColor[type] ?? kPurple).withAlpha(70), blurRadius: 8, offset: const Offset(0, 3))],
        ),
        child: Icon(_typeIcon[type] ?? Icons.shuffle, color: Colors.white, size: 24),
      );

  // ---------- actions ----------
  Future<void> _open(DomainEntry e) async {
    final ok = await launchUrl(Uri.parse('https://${e.domain}'), mode: LaunchMode.externalApplication);
    if (!ok && mounted) toast(context, 'Could not open ${e.domain}');
  }

  void _dnsCheck(String domain) => showDnsDialog(context, domain, onResult: (r) {
        if (mounted) setState(() => _dns[domain] = r.status);
      });

  Future<void> _changeFolder(DomainEntry e) async {
    final v = await changeFolderDialog(context, e);
    if (v == null || !mounted) return;
    try {
      await DomainsApi.setRoot(e.domain, v);
      if (mounted) toast(context, 'Folder changed');
      await _load();
    } catch (x) {
      if (mounted) await showError(context, x);
    }
  }

  Future<void> _remove(DomainEntry e) async {
    if (!await removeDomainDialog(context, e.domain) || !mounted) return;
    try {
      await DomainsApi.delete(e.domain);
      if (mounted) toast(context, 'Removed');
      await _load();
    } catch (x) {
      if (mounted) await showError(context, x);
    }
  }

  void _openInFiles(DomainEntry e) {
    Workspace.I.openFolder(e.root);
  }

  Future<void> _add(String kind) async {
    final r = await Navigator.push<Map<String, String>>(context, MaterialPageRoute<Map<String, String>>(builder: (_) => DomainAddScreen(data: _d!, kind: kind)));
    if (r == null || !mounted) return;
    await _load();
    if (mounted && (r['kind'] == 'wild' || r['kind'] == 'addon')) _dnsCheck(r['domain'] ?? '');
  }

  Future<void> _redirects({String domain = ''}) async {
    await Navigator.push<void>(context, MaterialPageRoute<void>(builder: (_) => RedirectsScreen(data: _d!, initialDomain: domain)));
    if (mounted) _load();
  }

  Future<void> _addChooser() async {
    final k = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: context.panel,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final r in const [
            ('sub', Icons.account_tree_outlined, 'Add subdomain', 'blog.yoursite.com with its own folder'),
            ('wild', Icons.star_outline, 'Add wildcard *', 'Catch every subdomain that does not exist yet'),
            ('addon', Icons.dns_outlined, 'Add addon domain', 'Another domain with its own website'),
            ('alias', Icons.link, 'Add alias', 'Another name for the same website'),
            ('redirect', Icons.shuffle, 'Add redirect', 'Send visitors from one address to another'),
          ])
            ListTile(leading: Icon(r.$2, color: context.accent), title: Text(r.$3), subtitle: Text(r.$4), onTap: () => Navigator.pop(ctx, r.$1)),
        ]),
      ),
    );
    if (k == null || !mounted) return;
    if (k == 'redirect') {
      _redirects();
    } else {
      _add(k);
    }
  }

  List<List<(String, IconData, String, bool)>> _pairs(List<(String, IconData, String, bool)> items) => [
        for (var i = 0; i < items.length; i += 2) items.sublist(i, i + 2 > items.length ? items.length : i + 2),
      ];

  Future<void> _details(DomainEntry e) async {
    final d = _d!;
    final nRed = d.redirects.where((r) => r.domain == e.domain).length;
    final act = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: context.panel,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [_iconBox(e.type), const SizedBox(width: 12), Expanded(child: Text(e.domain, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)))]),
            const SizedBox(height: 14),
            _kv('Type', '${_typeName[e.type] ?? e.type}${e.wildcard ? ' (wildcard)' : ''}'),
            _kv('Document root', '${d.home.isEmpty ? '~' : d.home}/${e.root}', mono: true),
            _kv('DNS status', null, widget: _dnsChip(_dns[e.domain])),
            _kv('Server IP', d.ip.isEmpty ? '-' : d.ip, mono: true),
            _kv('Redirects', '$nRed', last: true),
            const SizedBox(height: 12),
            GradientButton(label: 'Open in File Manager', icon: Icons.folder_open, onPressed: () => Navigator.pop(ctx, 'files')),
            const SizedBox(height: 10),
            for (final row in _pairs([
              ('dns', Icons.settings_ethernet, 'DNS check', false),
              if (!e.wildcard) ('site', Icons.open_in_new, 'Open site', false),
              if (e.type == 'sub') ('folder', Icons.edit_outlined, 'Change folder', false),
              if (!e.wildcard) ('redirect', Icons.shuffle, 'Redirects', false),
              if (e.type != 'main') ('remove', Icons.delete_outline, 'Remove', true),
            ]))
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(children: [
                  for (var k = 0; k < 2; k++) ...[
                    if (k == 1) const SizedBox(width: 10),
                    Expanded(
                      child: k < row.length
                          ? OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size.fromHeight(48),
                                foregroundColor: row[k].$4 ? Colors.red.shade400 : null,
                                backgroundColor: row[k].$4 ? const Color(0x14EF4444) : null,
                                side: BorderSide(color: row[k].$4 ? const Color(0x55EF4444) : context.line),
                              ),
                              onPressed: () => Navigator.pop(ctx, row[k].$1),
                              icon: Icon(row[k].$2, size: 18),
                              label: Text(row[k].$3),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ]),
              ),
          ]),
        ),
      ),
    );
    if (act == null || !mounted) return;
    if (act == 'files') _openInFiles(e);
    if (act == 'dns') _dnsCheck(e.domain);
    if (act == 'site') _open(e);
    if (act == 'folder') _changeFolder(e);
    if (act == 'redirect') _redirects(domain: e.domain);
    if (act == 'remove') _remove(e);
  }

  Widget _kv(String k, String? v, {Widget? widget, bool mono = false, bool last = false}) => Container(
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: _line))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(k, style: TextStyle(color: context.muted)),
          const SizedBox(width: 12),
          Expanded(child: Align(alignment: Alignment.centerRight, child: widget ?? Text(v ?? '', textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.w600, fontFamily: mono ? 'JetBrainsMono' : null, fontSize: mono ? 12 : 14)))),
        ]),
      );

  // ---------- list building ----------
  Map<String, int> _counts(DomainsData d) {
    final c = {'all': d.domains.length, 'main': 0, 'sub': 0, 'addon': 0, 'alias': 0, 'red': d.redirects.length};
    for (final e in d.domains) {
      c[e.type] = (c[e.type] ?? 0) + 1;
    }
    return c;
  }

  Widget _stat(double w, IconData icon, Color color, int n, String label, String sub) => SizedBox(
        width: w,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
          decoration: BoxDecoration(color: context.panel, border: Border.all(color: _line), borderRadius: BorderRadius.circular(18)),
          child: Row(children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(gradient: LinearGradient(colors: [color, color.withAlpha(190)], begin: Alignment.topLeft, end: Alignment.bottomRight), borderRadius: BorderRadius.circular(14)),
              child: Icon(icon, color: Colors.white, size: 23),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('$n', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, height: 1.1)),
                Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.muted, fontWeight: FontWeight.w600, fontSize: 12)),
              ]),
            ),
          ]),
        ),
      );

  Widget _heroCard() => Container(
        padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: context.isDark ? const [Color(0xFF3B1F9E), Color(0xFF1C1250)] : const [Color(0xFF8B5CF6), Color(0xFF5B21D6)], begin: Alignment.topLeft, end: Alignment.bottomRight),
          borderRadius: BorderRadius.circular(24),
          boxShadow: [BoxShadow(color: const Color(0xFF6D28D9).withAlpha(60), blurRadius: 16, offset: const Offset(0, 6))],
        ),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Domain Management', style: TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Text('Manage your main domain, subdomains, addon domains, aliases and redirects.', style: TextStyle(color: Colors.white.withAlpha(215), fontSize: 12.5, height: 1.35)),
            ]),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 72,
            height: 64,
            child: Stack(clipBehavior: Clip.none, children: [
              Icon(Icons.dns_rounded, size: 58, color: Colors.white.withAlpha(150)),
              Positioned(right: 0, bottom: 0, child: Container(padding: const EdgeInsets.all(7), decoration: const BoxDecoration(gradient: kBrandGradient, shape: BoxShape.circle), child: const Icon(Icons.language, color: Colors.white, size: 20))),
            ]),
          ),
        ]),
      );

  PopupMenuItem<String> _mi(String v, IconData icon, String text, {bool danger = false}) => PopupMenuItem(
        value: v,
        child: Row(children: [Icon(icon, size: 20, color: danger ? Colors.red.shade400 : context.accent), const SizedBox(width: 12), Text(text, style: TextStyle(color: danger ? Colors.red.shade400 : null))]),
      );

  Widget _domainCard(DomainEntry e) {
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      color: context.cardBg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: _line)),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _details(e),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _iconBox(e.type),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(e.domain, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                const SizedBox(height: 4),
                Wrap(spacing: 6, runSpacing: 4, children: [
                  _tag(_typeName[e.type] ?? e.type, bg: _typeColor[e.type]?.withAlpha(36), fg: _typeColor[e.type]),
                  if (e.wildcard) _tag('wildcard', bg: const Color(0x40F6C101), fg: const Color(0xFF9A7500)),
                ]),
                const SizedBox(height: 6),
                Row(children: [const Icon(Icons.folder, size: 15, color: Color(0xFFF6C101)), const SizedBox(width: 5), Expanded(child: Text('/${e.root}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.muted, fontSize: 12.5)))]),
                const SizedBox(height: 6),
                _dnsChip(_dns[e.domain]),
              ]),
            ),
            PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'info') _details(e);
                if (v == 'site') _open(e);
                if (v == 'dns') _dnsCheck(e.domain);
                if (v == 'folder') _changeFolder(e);
                if (v == 'remove') _remove(e);
              },
              itemBuilder: (_) => [
                _mi('info', Icons.list_alt, 'Details'),
                if (!e.wildcard) _mi('site', Icons.open_in_new, 'Open site'),
                _mi('dns', Icons.settings_ethernet, 'DNS check'),
                if (e.type == 'sub') _mi('folder', Icons.folder_outlined, 'Change folder'),
                if (e.type != 'main') _mi('remove', Icons.delete_outline, 'Remove', danger: true),
              ],
            ),
          ]),
        ),
      ),
    );
  }

  Widget _redirectCard(RedirectEntry r) {
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      color: context.cardBg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: _line)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _iconBox('red'),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${r.domain}${r.src.isEmpty ? '/' : r.src}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
              const SizedBox(height: 4),
              _tag('Redirect ${r.type}', bg: _typeColor['red']!.withAlpha(36), fg: _typeColor['red']),
              const SizedBox(height: 6),
              Text('-> ${r.dest}', style: TextStyle(color: context.muted, fontSize: 12.5)),
            ]),
          ),
          IconButton(
            icon: Icon(Icons.delete_outline, color: Colors.red.shade400),
            onPressed: () async {
              final ok = await confirmDialog(context, 'Delete this redirect?', '${r.domain}${r.src}  ->  ${r.dest}', action: 'Delete', danger: true);
              if (!ok || !mounted) return;
              try {
                await DomainsApi.delRedirect(r);
                if (mounted) toast(context, 'Deleted');
                await _load();
              } catch (x) {
                if (mounted) await showError(context, x);
              }
            },
          ),
        ]),
      ),
    );
  }

  Future<void> _link() async {
    final userC = TextEditingController();
    final tokC = TextEditingController();
    final hostC = TextEditingController(text: '127.0.0.1');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Link cPanel'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: userC, autocorrect: false, decoration: const InputDecoration(labelText: 'cPanel username')),
            const SizedBox(height: 12),
            TextField(controller: tokC, obscureText: true, decoration: const InputDecoration(labelText: 'API token')),
            const SizedBox(height: 12),
            TextField(controller: hostC, decoration: const InputDecoration(labelText: 'Host (leave on shared hosting)')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Link and test')),
        ],
      ),
    );
    final u = userC.text.trim(), t = tokC.text.trim(), h = hostC.text.trim();
    userC.dispose();
    tokC.dispose();
    hostC.dispose();
    if (ok != true || !mounted) return;
    try {
      await DomainsApi.link(h, u, t);
      if (mounted) toast(context, 'Linked');
      await _load();
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Widget _linkCard() => ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const SizedBox(height: 24),
          const Center(child: BrandIcon(Icons.language, size: 84)),
          const SizedBox(height: 18),
          const Text('Link your cPanel account', textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          Text(
            'Domains are managed by cPanel. Link it once (the same token as Cron Jobs and Database).\n\n1. In cPanel open Security, then Manage API Tokens, and create a token.\n2. Enter your username and the token.',
            textAlign: TextAlign.center,
            style: TextStyle(color: context.muted, height: 1.4),
          ),
          const SizedBox(height: 24),
          GradientButton(label: 'Link cPanel', icon: Icons.link, onPressed: _link),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final linked = d != null && d.linked && !_loading && _error == null;
    Widget body;
    if (_loading && d == null) {
      body = const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [CircularProgressIndicator(), SizedBox(height: 12), Text('Reading your domains from cPanel...')]));
    } else if (_error != null) {
      body = Column(children: [
        Expanded(child: ErrorPanel(message: _error!, onRetry: _load)),
        Padding(padding: const EdgeInsets.only(bottom: 20), child: OutlinedButton(onPressed: _link, child: const Text('Re-link cPanel'))),
      ]);
    } else if (d == null || !d.linked) {
      body = _linkCard();
    } else {
      final c = _counts(d);
      final subs = [for (final e in d.domains) if (e.type == 'sub') e.domain.split('.').first];
      final q = _q.trim().toLowerCase();
      final rows = [
        for (final e in d.domains)
          if ((_f == 'all' || e.type == _f) &&
              !(_flt == 'wild' && !e.wildcard) &&
              !(_flt == 'bad' && !['bad', 'away'].contains(_dns[e.domain])) &&
              (q.isEmpty || '${e.domain} ${e.root}'.toLowerCase().contains(q)))
            e
      ];
      final reds = [for (final r in d.redirects) if (q.isEmpty || '${r.domain}${r.src}${r.dest}'.toLowerCase().contains(q)) r];
      body = RefreshIndicator(
        onRefresh: () => _load(resetDns: true),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 96),
          children: [
            _heroCard(),
            const SizedBox(height: 12),
            LayoutBuilder(builder: (context, cs) {
              final w = (cs.maxWidth - 10) / 2;
              return Wrap(spacing: 10, runSpacing: 10, children: [
                _stat(w, Icons.language, _typeColor['main']!, c['main'] ?? 0, 'Main Domain', d.main),
                _stat(w, Icons.account_tree_outlined, _typeColor['sub']!, c['sub'] ?? 0, 'Subdomains', subs.take(3).join(', ') + (subs.length > 3 ? ' ...' : '')),
                _stat(w, Icons.dns_outlined, _typeColor['addon']!, c['addon'] ?? 0, 'Addon Domains', 'Total addon domains'),
                _stat(w, Icons.link, _typeColor['alias']!, c['alias'] ?? 0, 'Aliases', 'Domain aliases'),
                _stat(w, Icons.shuffle, _typeColor['red']!, c['red'] ?? 0, 'Redirects', 'Active redirects'),
              ]);
            }),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(child: TextField(controller: _search, onChanged: (v) => setState(() => _q = v), decoration: const InputDecoration(hintText: 'Search domains...', prefixIcon: Icon(Icons.search), isDense: true))),
              PopupMenuButton<String>(
                tooltip: 'Filter',
                icon: Icon(_flt.isEmpty ? Icons.filter_list : Icons.filter_alt, color: _flt.isEmpty ? null : context.accent),
                onSelected: (v) => setState(() => _flt = v),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: '', child: Text('No filter')),
                  PopupMenuItem(value: 'wild', child: Text('Wildcard only')),
                  PopupMenuItem(value: 'bad', child: Text('DNS problems')),
                ],
              ),
            ]),
            const SizedBox(height: 8),
            SizedBox(
              height: 40,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                for (final t in [
                  ('all', 'All'),
                  ('main', 'Main Domain'),
                  ('sub', 'Subdomains'),
                  ('addon', 'Addon Domains'),
                  ('alias', 'Aliases'),
                  ('red', 'Redirects'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(label: Text('${t.$2} (${c[t.$1] ?? 0})'), selected: _f == t.$1, onSelected: (_) => setState(() => _f = t.$1)),
                  ),
              ]),
            ),
            const SizedBox(height: 8),
            if (_f == 'red') ...[
              if (reds.isEmpty) Padding(padding: const EdgeInsets.all(30), child: Center(child: Text(d.redirects.isEmpty ? 'No redirects yet. Use Add, then Add redirect.' : 'Nothing matches.', textAlign: TextAlign.center))),
              for (final r in reds) _redirectCard(r),
            ] else ...[
              if (rows.isEmpty) const Padding(padding: EdgeInsets.all(30), child: Center(child: Text('Nothing matches.'))),
              for (final e in rows) _domainCard(e),
            ],
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: context.cardBg, border: Border.all(color: _line), borderRadius: BorderRadius.circular(14)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(Icons.dns, color: context.accent, size: 19),
                  const SizedBox(width: 10),
                  const Expanded(child: Text('cPanel Information', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 3),
                    decoration: BoxDecoration(color: const Color(0x2917B583), borderRadius: BorderRadius.circular(99)),
                    child: const Text('Connected', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF0E8A63))),
                  ),
                ]),
                const SizedBox(height: 8),
                _kv('cPanel domain', d.main),
                _kv('Username', d.user.isEmpty ? '-' : d.user),
                _kv('API status', 'Working', last: true),
                const SizedBox(height: 6),
                SizedBox(width: double.infinity, child: OutlinedButton.icon(onPressed: () => _load(resetDns: true), icon: const Icon(Icons.refresh, size: 18), label: const Text('Refresh from cPanel'))),
              ]),
            ),
          ],
        ),
      );
    }
    return Scaffold(
      backgroundColor: context.bg,
      floatingActionButton: linked ? GradientFab(onPressed: _addChooser, icon: Icons.add, label: 'Add') : null,
      appBar: AppBar(
        title: const Row(children: [Icon(Icons.language, size: 24), SizedBox(width: 10), Text('Domains')]),
        actions: [
          const ThemeToggleButton(color: Colors.white),
          IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh), onPressed: () => _load(resetDns: true)),
          if (linked)
            PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'redirects') _redirects();
                if (v == 'tools') Navigator.push(context, MaterialPageRoute<void>(builder: (_) => DnsToolsScreen(data: d!)));
                if (v == 'check') Navigator.push(context, MaterialPageRoute<void>(builder: (_) => DnsToolsScreen(data: d!, initial: d.main)));
                if (v == 'help') showDomainsHelp(context);
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'redirects', child: Text('Redirects')),
                PopupMenuItem(value: 'tools', child: Text('DNS tools')),
                PopupMenuItem(value: 'check', child: Text('Check DNS')),
                PopupMenuItem(value: 'help', child: Text('Help')),
              ],
            ),
        ],
      ),
      body: body,
    );
  }
}
