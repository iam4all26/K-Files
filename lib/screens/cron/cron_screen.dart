import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/api.dart';
import '../../core/cron_api.dart';
import '../../core/cron_logic.dart';
import '../../ui/dialogs.dart';
import '../../ui/kit.dart';
import '../../ui/theme.dart';
import '../db/db_widgets.dart';
import 'cron_editor_screen.dart';
import 'cron_pickers.dart';

/// Cron jobs of the cPanel account: list, add, change, duplicate and delete.
class CronScreen extends StatefulWidget {
  /// Opens the new job form straight away (used by the dashboard's New Cron Job button).
  final bool newJob;
  const CronScreen({super.key, this.newJob = false});

  @override
  State<CronScreen> createState() => _CronScreenState();
}

class _CronScreenState extends State<CronScreen> {
  CronData? _d;
  bool _loading = true;
  String? _error;
  String _q = '';
  String _site = '';
  bool _selMode = false;
  bool _startedNew = false;
  final Set<String> _sel = {};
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

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final d = await CronApi.load();
      if (mounted) {
        setState(() {
          _d = d;
          _loading = false;
          _sel.clear();
          _selMode = false;
        });
        if (widget.newJob && !_startedNew && d.linked) {
          _startedNew = true;
          _edit(null);
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e is ApiException ? e.message : '$e';
        });
      }
    }
  }

  CronSite? _siteOf(CronJob j) {
    final d = _d!;
    final o = parseCommand(j.command);
    var f = o.type == 'php' ? o.file : '';
    if (f.isEmpty && o.type == 'custom') {
      final m = RegExp(r'''(/home/[^\s'";&|]+)''').firstMatch(j.command);
      if (m != null) f = m.group(1)!;
    }
    if (f.isNotEmpty) {
      final i = siteIndexOfFile(f, [for (final s in d.sites) (root: s.root)], d.home);
      return i >= 0 ? d.sites[i] : null;
    }
    if (o.type == 'url') {
      final h = (RegExp(r'^https?://([^/:?#]+)', caseSensitive: false).firstMatch(o.url)?.group(1) ?? '').toLowerCase().replaceFirst(RegExp(r'^www\.'), '');
      for (final s in d.sites) {
        if (s.domain.toLowerCase() == h) return s;
      }
    }
    return null;
  }

  Future<void> _edit(CronJob? job, {bool dup = false, String? file}) async {
    final ok = await Navigator.push<bool>(context, MaterialPageRoute<bool>(builder: (_) => CronEditorScreen(data: _d!, job: job, duplicate: dup, initialFile: file)));
    if (ok == true) _load();
  }

  Future<void> _delete(CronJob j) async {
    final ok = await confirmDialog(context, 'Delete this cron job?', '${j.schedule}  ${j.command}', action: 'Delete', danger: true);
    if (!ok || !mounted) return;
    try {
      await CronApi.delete(j.key);
      if (mounted) toast(context, 'Deleted');
      await _load();
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _deleteSelected() async {
    final keys = _sel.toList();
    if (keys.isEmpty) return;
    final ok = await confirmDialog(context, 'Delete ${keys.length} cron job(s)?', 'They are removed from cPanel.', action: 'Delete', danger: true);
    if (!ok || !mounted) return;
    try {
      for (final k in keys) {
        await CronApi.delete(k);
      }
      if (mounted) toast(context, 'Deleted');
    } catch (e) {
      if (mounted) await showError(context, e);
    }
    await _load();
  }

  Future<void> _email() async {
    final cur = _d?.email ?? '';
    final v = await promptText(context, 'Cron e-mail', label: 'E-mail address (empty turns e-mails off)', initial: cur, action: 'Save');
    if (v == null || !mounted) return;
    try {
      await CronApi.setEmail(v.trim());
      if (mounted) toast(context, 'Saved');
      await _load();
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  void _help() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cron format'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final r in const [
                ['Minute', '0 - 59', '0, 15, */5'],
                ['Hour', '0 - 23', '0, 2, */6'],
                ['Day of month', '1 - 31', '1, 15, */3'],
                ['Month', '1 - 12', '1, 6, */2'],
                ['Day of week', '0 - 7 (0 and 7 = Sunday)', '0, 1, */2'],
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(r[0], style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text('${r[1]}    e.g. ${r[2]}', style: const TextStyle(fontFamily: 'JetBrainsMono', fontSize: 12)),
                  ]),
                ),
              const Text('* means every value. */5 means every 5th. 1-5 is a range. A, B lists values.'),
            ],
          ),
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
      ),
    );
  }

  Future<void> _importExport() async {
    final changed = await Navigator.push<bool>(context, MaterialPageRoute<bool>(builder: (_) => CronImportExportScreen(jobs: _d!.jobs)));
    if (changed == true) _load();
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
      await CronApi.link(h, u, t);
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
          const Center(child: BrandIcon(Icons.event_repeat, size: 84)),
          const SizedBox(height: 18),
          const Text('Link your cPanel account', textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          Text(
            'Cron jobs live in cPanel. Link it once and you can see every job and add or change them safely.\n\n1. In cPanel open Security, then Manage API Tokens, and create a token.\n2. Enter your username and the token here.',
            textAlign: TextAlign.center,
            style: TextStyle(color: context.muted, height: 1.4),
          ),
          const SizedBox(height: 24),
          GradientButton(label: 'Link cPanel', icon: Icons.link, onPressed: _link),
        ],
      );

  String _titleOf(CronCmd o) {
    String pretty(String s) => s.split(RegExp(r'[_\-\s]+')).where((w) => w.isNotEmpty).map((w) => w[0].toUpperCase() + w.substring(1)).join(' ');
    if (o.type == 'php') {
      final f = o.file.split('/').last;
      final i = f.lastIndexOf('.');
      return pretty(i > 0 ? f.substring(0, i) : f);
    }
    if (o.type == 'url') {
      final h = RegExp(r'^https?://([^/?#]+)', caseSensitive: false).firstMatch(o.url)?.group(1) ?? o.url;
      return 'Open $h';
    }
    final first = o.custom.trim().split(RegExp(r'\s+')).first;
    return first.isEmpty ? 'Command' : pretty(first.split('/').last);
  }

  String _rel(DateTime ts) {
    final diff = ((ts.millisecondsSinceEpoch - DateTime.now().millisecondsSinceEpoch) / 60000).round();
    if (diff < 60) return 'in ${diff < 1 ? 1 : diff} min';
    if (diff < 1440) return 'in ${diff ~/ 60}h ${pad2(diff % 60)}m';
    return 'in ${diff ~/ 1440} day${diff ~/ 1440 == 1 ? '' : 's'}';
  }

  Widget _jobCard(CronJob j) {
    final d = _d!;
    final p = prettyCommand(j.command, d.home);
    final o = parseCommand(j.command);
    final site = _siteOf(j);
    final sched = CronSchedule(j.minute, j.hour, j.day, j.month, j.weekday);
    final next = nextRuns(sched, 1, d.offset);
    final ver = RegExp(r'PHP (\d+\.\d+)').firstMatch(p.note);
    final selected = _sel.contains(j.key);
    final sub = o.type == 'php' ? '${site?.domain ?? ''}${site != null ? ' / ' : ''}${relPath(o.file, d.home)}' : (o.type == 'url' ? o.url : o.custom);
    final tag = o.type == 'php' ? (ver != null ? 'PHP ${ver.group(1)}' : 'PHP') : (o.type == 'url' ? 'URL' : 'Command');
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Panel(
        padding: const EdgeInsets.fromLTRB(14, 14, 6, 12),
        onTap: _selMode ? () => setState(() => selected ? _sel.remove(j.key) : _sel.add(j.key)) : () => _edit(j),
        color: selected ? context.soft : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (_selMode) Padding(padding: const EdgeInsets.only(right: 10, top: 10), child: Icon(selected ? Icons.check_box : Icons.check_box_outline_blank, color: context.accent)),
              if (o.type == 'php') const PhpBadge() else BrandIcon(o.type == 'url' ? Icons.link : Icons.terminal, size: 46),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Flexible(child: Text(_titleOf(o), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                      decoration: BoxDecoration(color: const Color(0x2622C55E), borderRadius: BorderRadius.circular(99)),
                      child: Text(tag, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF16A34A))),
                    ),
                  ]),
                  const SizedBox(height: 3),
                  Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.muted, fontSize: 12.5)),
                ]),
              ),
              if (!_selMode)
                PopupMenuButton<String>(
                  icon: Icon(Icons.more_vert, color: context.muted),
                  onSelected: (v) {
                    if (v == 'edit') _edit(j);
                    if (v == 'dup') _edit(j, dup: true);
                    if (v == 'copy') {
                      Clipboard.setData(ClipboardData(text: '${j.schedule} ${j.command}'));
                      toast(context, 'Copied');
                    }
                    if (v == 'del') _delete(j);
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Text('Edit')),
                    PopupMenuItem(value: 'dup', child: Text('Duplicate')),
                    PopupMenuItem(value: 'copy', child: Text('Copy command line')),
                    PopupMenuItem(value: 'del', child: Text('Delete')),
                  ],
                ),
            ]),
            const SizedBox(height: 10),
            Divider(height: 1, color: context.line),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Row(children: [
                Icon(Icons.calendar_month_outlined, size: 19, color: context.muted),
                const SizedBox(width: 8),
                Expanded(child: Text(describeSchedule(sched), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5))),
                Text('Next run', style: TextStyle(color: context.muted, fontSize: 12)),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                  decoration: BoxDecoration(color: context.soft, borderRadius: BorderRadius.circular(99)),
                  child: Text(next.isEmpty ? 'never' : _rel(next.first), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5, color: context.accent)),
                ),
              ]),
            ),
          ],
        ),
      ),
    );
  }

  Widget _statTile(IconData icon, Color color, String value, String label) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
          decoration: BoxDecoration(color: context.panel, borderRadius: BorderRadius.circular(20), border: Border.all(color: context.line)),
          child: Column(children: [
            Icon(icon, color: color, size: 26),
            const SizedBox(height: 6),
            Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.muted, fontSize: 12)),
          ]),
        ),
      );

  Future<void> _menuSheet() async {
    final d = _d;
    if (d == null) return;
    final v = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: context.panel,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final r in const [
            ('detect', Icons.search, 'Find scripts to schedule'),
            ('sites', Icons.layers_outlined, 'Websites and PHP versions'),
            ('ie', Icons.swap_horiz, 'Import / export'),
            ('email', Icons.mail_outline, 'Cron e-mail'),
            ('select', Icons.check_box_outlined, 'Select jobs'),
            ('help', Icons.help_outline, 'Cron format help'),
          ])
            ListTile(leading: Icon(r.$2, color: context.accent), title: Text(r.$3, style: const TextStyle(fontWeight: FontWeight.w600)), onTap: () => Navigator.pop(ctx, r.$1)),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (v == null || !mounted) return;
    if (v == 'detect') {
      final r = await Navigator.push<String>(context, MaterialPageRoute<String>(builder: (_) => const CronDetectScreen()));
      if (r != null && mounted) _edit(null, file: r);
    }
    if (v == 'sites') Navigator.push(context, MaterialPageRoute<void>(builder: (_) => CronSitesScreen(sites: d.sites, note: d.sitesNote)));
    if (v == 'ie') _importExport();
    if (v == 'email') _email();
    if (v == 'help') _help();
    if (v == 'select') setState(() => _selMode = true);
  }

  Widget _header(bool linked) {
    return HeroHeader(
      child: _selMode
          ? Row(children: [
              IconButton(icon: const Icon(Icons.close, color: Colors.white), onPressed: () => setState(() {
                    _selMode = false;
                    _sel.clear();
                  })),
              Expanded(child: Text('${_sel.length} selected', style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800))),
              IconButton(
                tooltip: 'Select all',
                icon: const Icon(Icons.select_all, color: Colors.white),
                onPressed: () => setState(() {
                  _sel
                    ..clear()
                    ..addAll([for (final j in _d?.jobs ?? const <CronJob>[]) j.key]);
                }),
              ),
            ])
          : Row(children: [
              if (Navigator.of(context).canPop()) IconButton(icon: const Icon(Icons.arrow_back, color: Colors.white), onPressed: () => Navigator.maybePop(context)) else const SizedBox(width: 10),
              const BrandIcon(Icons.event_repeat, size: 46),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Cron Jobs', style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
                  Text('Automate your PHP scripts', style: TextStyle(color: Color(0xFFD8CCFF), fontSize: 13)),
                ]),
              ),
              const ThemeToggleButton(color: Colors.white),
              IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh, color: Colors.white), onPressed: _load),
              if (linked) IconButton(tooltip: 'More', icon: const Icon(Icons.more_vert, color: Colors.white), onPressed: _menuSheet),
            ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    Widget body;
    if (_loading) {
      body = const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [CircularProgressIndicator(), SizedBox(height: 12), Text('Reading your cron table from cPanel...')]));
    } else if (_error != null) {
      body = ErrorPanel(message: _error!, onRetry: _load);
    } else if (d == null || !d.linked) {
      body = _linkCard();
    } else {
      final q = _q.trim().toLowerCase();
      final jobs = [
        for (final j in d.jobs)
          if ((_site.isEmpty || _siteOf(j)?.domain == _site) &&
              (q.isEmpty || '${j.command} ${describeSchedule(CronSchedule(j.minute, j.hour, j.day, j.month, j.weekday))} ${_siteOf(j)?.domain ?? ''}'.toLowerCase().contains(q)))
            j
      ];
      DateTime? soonest;
      final domains = <String>{};
      for (final j in d.jobs) {
        final r = nextRuns(CronSchedule(j.minute, j.hour, j.day, j.month, j.weekday), 1, d.offset);
        if (r.isNotEmpty && (soonest == null || r.first.isBefore(soonest))) soonest = r.first;
        final s = _siteOf(j);
        if (s != null) domains.add(s.domain);
      }
      final off = d.offset;
      final utc = 'UTC${off >= 0 ? '+' : '-'}${(off.abs() / 3600).toStringAsFixed(off % 3600 == 0 ? 0 : 1)}';
      body = RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 110),
          children: [
            Row(children: [
              _statTile(Icons.play_circle_fill, const Color(0xFF8B5CF6), '${d.jobs.length}', 'Total Jobs'),
              const SizedBox(width: 10),
              _statTile(Icons.language, const Color(0xFF22C55E), '${domains.length}', 'Websites'),
              const SizedBox(width: 10),
              _statTile(Icons.schedule, const Color(0xFFF59E0B), soonest == null ? '-' : _rel(soonest), 'Next run'),
            ]),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _search,
                  onChanged: (v) => setState(() => _q = v),
                  decoration: const InputDecoration(hintText: 'Search cron jobs...', prefixIcon: Icon(Icons.search)),
                ),
              ),
              if (d.sites.isNotEmpty) ...[
                const SizedBox(width: 10),
                Material(
                  color: context.panel,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: context.line)),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () async {
                      final r = await _pickSite(d);
                      if (r != null) setState(() => _site = r);
                    },
                    child: SizedBox(width: 48, height: 48, child: Icon(_site.isEmpty ? Icons.filter_list : Icons.filter_alt, color: _site.isEmpty ? context.muted : context.accent)),
                  ),
                ),
              ],
            ]),
            if (_site.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Align(alignment: Alignment.centerLeft, child: InputChip(label: Text(_site), onDeleted: () => setState(() => _site = '')))),
            Padding(padding: const EdgeInsets.fromLTRB(4, 12, 4, 10), child: Text('Account ${d.user}  -  server time ${d.tz} ($utc)', style: TextStyle(color: context.muted, fontSize: 12))),
            if (d.jobs.isEmpty) const Padding(padding: EdgeInsets.all(32), child: Center(child: Text('No cron jobs yet. Tap New Job to add one.', textAlign: TextAlign.center))),
            if (d.jobs.isNotEmpty && jobs.isEmpty) const Padding(padding: EdgeInsets.all(32), child: Center(child: Text('No jobs match'))),
            for (final j in jobs) _jobCard(j),
          ],
        ),
      );
    }
    final linked = d != null && d.linked && !_loading && _error == null;
    return Scaffold(
      backgroundColor: context.bg,
      floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
      floatingActionButton: (_selMode || !linked)
          ? null
          : Container(
              decoration: BoxDecoration(gradient: kBrandGradient, borderRadius: BorderRadius.circular(99), boxShadow: [BoxShadow(color: const Color(0xFF6D28D9).withAlpha(90), blurRadius: 16, offset: const Offset(0, 6))]),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(99),
                  onTap: () => _edit(null),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 22, vertical: 15),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.add, color: Colors.white), SizedBox(width: 8), Text('New Job', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16))]),
                  ),
                ),
              ),
            ),
      bottomNavigationBar: _selMode
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: Colors.red.shade600, minimumSize: const Size.fromHeight(50)),
                  onPressed: _sel.isEmpty ? null : _deleteSelected,
                  icon: const Icon(Icons.delete_outline),
                  label: Text('Delete ${_sel.length} selected'),
                ),
              ),
            )
          : null,
      body: Column(children: [_header(linked), Expanded(child: body)]),
    );
  }

  Future<String?> _pickSite(CronData d) {
    final counts = <String, int>{};
    for (final j in d.jobs) {
      final s = _siteOf(j);
      if (s != null) counts[s.domain] = (counts[s.domain] ?? 0) + 1;
    }
    return showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Website'),
        children: [
          ListTile(dense: true, title: const Text('All websites'), onTap: () => Navigator.pop(ctx, '')),
          for (final s in d.sites)
            if ((counts[s.domain] ?? 0) > 0) ListTile(dense: true, title: Text('${s.domain} (${counts[s.domain]})'), onTap: () => Navigator.pop(ctx, s.domain)),
        ],
      ),
    );
  }
}

/// Copy the cron table as text, or paste lines to add several jobs at once.
class CronImportExportScreen extends StatefulWidget {
  final List<CronJob> jobs;
  const CronImportExportScreen({super.key, required this.jobs});

  @override
  State<CronImportExportScreen> createState() => _CronImportExportScreenState();
}

class _CronImportExportScreenState extends State<CronImportExportScreen> {
  late final TextEditingController _t = TextEditingController(text: widget.jobs.map((j) => '${j.schedule} ${j.command}').join('\n'));
  bool _busy = false;

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  Future<void> _import() async {
    final have = {for (final j in widget.jobs) '${j.schedule} ${j.command}'};
    var n = 0;
    var bad = 0;
    setState(() => _busy = true);
    for (var l in _t.text.split('\n')) {
      l = l.trim();
      if (l.isEmpty || l.startsWith('#') || have.contains(l)) continue;
      final m = RegExp(r'^(\S+)\s+(\S+)\s+(\S+)\s+(\S+)\s+(\S+)\s+(.+)$').firstMatch(l);
      if (m == null) {
        bad++;
        continue;
      }
      try {
        await CronApi.save(CronJob(key: '', minute: m.group(1)!, hour: m.group(2)!, day: m.group(3)!, month: m.group(4)!, weekday: m.group(5)!, command: m.group(6)!));
        n++;
      } catch (_) {
        bad++;
      }
    }
    if (!mounted) return;
    setState(() => _busy = false);
    toast(context, '$n imported${bad > 0 ? ', $bad skipped' : ''}');
    if (n > 0) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Import / export')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('One job per line: five schedule parts, then the command. Copy this list to keep it, or paste lines and press Import to add the new ones.', style: TextStyle(color: context.muted)),
            const SizedBox(height: 10),
            Expanded(
              child: TextField(
                controller: _t,
                maxLines: null,
                expands: true,
                textAlignVertical: TextAlignVertical.top,
                autocorrect: false,
                enableSuggestions: false,
                style: const TextStyle(fontFamily: 'JetBrainsMono', fontSize: 12),
                decoration: const InputDecoration(border: OutlineInputBorder()),
              ),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: _t.text));
                    toast(context, 'Copied');
                  },
                  icon: const Icon(Icons.copy),
                  label: const Text('Copy'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(child: FilledButton.icon(onPressed: _busy ? null : _import, icon: const Icon(Icons.file_upload_outlined), label: Text(_busy ? 'Importing...' : 'Import new lines'))),
            ]),
          ],
        ),
      ),
    );
  }
}
