import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/api.dart';
import '../../core/cron_api.dart';
import '../../core/cron_logic.dart';
import '../../ui/dialogs.dart';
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
        padding: const EdgeInsets.all(20),
        children: [
          const SizedBox(height: 20),
          const Icon(Icons.schedule, size: 56, color: Color(0xFFF97316)),
          const SizedBox(height: 12),
          const Text('Link your cPanel account', textAlign: TextAlign.center, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Text(
            'Cron jobs live in cPanel. Link it once and you can see every job and add or change them safely.\n\n1. In cPanel open Security, then Manage API Tokens, and create a token.\n2. Enter your username and the token here.',
            textAlign: TextAlign.center,
            style: TextStyle(color: context.muted),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(onPressed: _link, icon: const Icon(Icons.link), label: const Text('Link cPanel')),
        ],
      );

  Widget _jobCard(CronJob j) {
    final d = _d!;
    final p = prettyCommand(j.command, d.home);
    final o = parseCommand(j.command);
    final site = _siteOf(j);
    final next = nextRuns(CronSchedule(j.minute, j.hour, j.day, j.month, j.weekday), 1, d.offset);
    final ver = RegExp(r'PHP (\d+\.\d+)').firstMatch(p.note);
    final cmdText = o.type == 'php' ? 'php ${o.file}${o.args.isNotEmpty ? ' ${o.args}' : ''}' : (o.type == 'url' ? '${o.tool} ${o.url}' : o.custom);
    final selected = _sel.contains(j.key);
    return Card(
      elevation: 0,
      color: context.cardBg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: _selMode ? () => setState(() => selected ? _sel.remove(j.key) : _sel.add(j.key)) : () => _edit(j),
        onLongPress: _selMode ? null : () => setState(() {
              _selMode = true;
              _sel.add(j.key);
            }),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_selMode) Padding(padding: const EdgeInsets.only(right: 8, top: 2), child: Icon(selected ? Icons.check_box : Icons.check_box_outline_blank, color: context.accent)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(j.schedule, style: const TextStyle(fontFamily: 'JetBrainsMono', fontWeight: FontWeight.w700, fontSize: 14)),
                    Text(describeSchedule(CronSchedule(j.minute, j.hour, j.day, j.month, j.weekday)), style: TextStyle(color: context.muted, fontSize: 12.5)),
                    const SizedBox(height: 8),
                    Text(cmdText, maxLines: 4, overflow: TextOverflow.ellipsis, style: const TextStyle(fontFamily: 'JetBrainsMono', fontSize: 12)),
                    if (next.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Next: ${whenText(next.first, d.offset)}', style: TextStyle(color: context.muted, fontSize: 12))),
                    const SizedBox(height: 6),
                    Wrap(spacing: 6, runSpacing: 4, children: [
                      _pill(p.label),
                      if (site != null) _pill(site.domain),
                      _pill(ver != null ? 'PHP ${ver.group(1)}' : 'System'),
                    ]),
                  ],
                ),
              ),
              if (!_selMode)
                PopupMenuButton<String>(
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
            ],
          ),
        ),
      ),
    );
  }

  Widget _pill(String t) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: context.soft, borderRadius: BorderRadius.circular(10)),
        child: Text(t, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
      );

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
      final off = d.offset;
      final utc = 'UTC${off >= 0 ? '+' : '-'}${(off.abs() / 3600).toStringAsFixed(off % 3600 == 0 ? 0 : 1)}';
      body = RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: Text('${d.jobs.length} job(s)  -  account ${d.user}  -  server time ${d.tz} ($utc)', style: TextStyle(color: context.muted, fontSize: 12.5)),
            ),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _search,
                  onChanged: (v) => setState(() => _q = v),
                  decoration: const InputDecoration(hintText: 'Search cron jobs...', prefixIcon: Icon(Icons.search), isDense: true),
                ),
              ),
              if (d.sites.isNotEmpty)
                IconButton(
                  tooltip: 'Filter by website',
                  icon: Icon(_site.isEmpty ? Icons.filter_list : Icons.filter_alt, color: _site.isEmpty ? null : context.accent),
                  onPressed: () async {
                    final r = await _pickSite(d);
                    if (r != null) setState(() => _site = r);
                  },
                ),
            ]),
            if (_site.isNotEmpty)
              Align(alignment: Alignment.centerLeft, child: Padding(padding: const EdgeInsets.only(top: 6), child: InputChip(label: Text(_site), onDeleted: () => setState(() => _site = '')))),
            const SizedBox(height: 8),
            if (d.jobs.isEmpty) const Padding(padding: EdgeInsets.all(32), child: Center(child: Text('No cron jobs yet. Tap New job to add one.', textAlign: TextAlign.center))),
            if (d.jobs.isNotEmpty && jobs.isEmpty) const Padding(padding: EdgeInsets.all(32), child: Center(child: Text('No jobs match'))),
            for (final j in jobs) _jobCard(j),
          ],
        ),
      );
    }
    final linked = d != null && d.linked && !_loading && _error == null;
    return Scaffold(
      floatingActionButton: (_selMode || !linked) ? null : FloatingActionButton.extended(onPressed: () => _edit(null), icon: const Icon(Icons.add), label: const Text('New job')),
      bottomNavigationBar: _selMode
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: Colors.red.shade600),
                  onPressed: _sel.isEmpty ? null : _deleteSelected,
                  icon: const Icon(Icons.delete_outline),
                  label: Text('Delete ${_sel.length} selected'),
                ),
              ),
            )
          : null,
      appBar: _selMode
          ? AppBar(
              leading: IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() {
                    _selMode = false;
                    _sel.clear();
                  })),
              title: Text('${_sel.length} selected'),
              actions: [
                IconButton(
                  tooltip: 'Select all',
                  icon: const Icon(Icons.select_all),
                  onPressed: () => setState(() {
                    _sel
                      ..clear()
                      ..addAll([for (final j in d?.jobs ?? const <CronJob>[]) j.key]);
                  }),
                ),
              ],
            )
          : AppBar(
              title: const Text('Cron Jobs'),
              actions: [
                IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh), onPressed: _load),
                if (linked)
                  PopupMenuButton<String>(
                    onSelected: (v) async {
                      if (v == 'detect') {
                        final r = await Navigator.push<String>(context, MaterialPageRoute<String>(builder: (_) => const CronDetectScreen()));
                        if (r != null && mounted) _edit(null, file: r);
                      }
                      if (v == 'sites') Navigator.push(context, MaterialPageRoute<void>(builder: (_) => CronSitesScreen(sites: d!.sites, note: d.sitesNote)));
                      if (v == 'ie') _importExport();
                      if (v == 'email') _email();
                      if (v == 'help') _help();
                      if (v == 'select') setState(() => _selMode = true);
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'detect', child: Text('Find scripts to schedule')),
                      PopupMenuItem(value: 'sites', child: Text('Websites and PHP versions')),
                      PopupMenuItem(value: 'ie', child: Text('Import / export')),
                      PopupMenuItem(value: 'email', child: Text('Cron e-mail')),
                      PopupMenuItem(value: 'select', child: Text('Select jobs')),
                      PopupMenuItem(value: 'help', child: Text('Cron format help')),
                    ],
                  ),
              ],
            ),
      body: body,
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
