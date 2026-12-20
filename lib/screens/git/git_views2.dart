import 'package:flutter/material.dart';

import '../../core/git_api.dart';
import '../../ui/dialogs.dart';
import '../../ui/kit.dart';
import '../../ui/theme.dart';
import '../db/structure_editor.dart' show PickField, pickOne;
import 'git_screen.dart';
import 'repo_screen.dart';

Map<String, dynamic> _m(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<Map<String, dynamic>> _ls(dynamic v) => [for (final e in (v as List? ?? const [])) _m(e)];

// ===================== Pull requests =====================
class PrsTab extends StatefulWidget {
  final String repo, branch, base;
  final bool canPush;
  const PrsTab({super.key, required this.repo, required this.branch, required this.base, required this.canPush});

  @override
  State<PrsTab> createState() => _PrsTabState();
}

class _PrsTabState extends State<PrsTab> {
  String _state = 'open';
  List<GhPr> _list = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final l = await GitApi.prs(widget.repo, _state);
      if (mounted) {
        setState(() {
          _list = l;
          _loading = false;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = gitErr(e);
        });
      }
    }
  }

  Future<void> _new() async {
    final r = await Navigator.push<bool>(context, MaterialPageRoute<bool>(builder: (_) => NewPrScreen(repo: widget.repo, head: widget.branch, base: widget.base)));
    if (r == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
          child: Row(children: [
            for (final c in const [('open', 'Open'), ('closed', 'Closed'), ('all', 'All')])
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(c.$2),
                  selected: _state == c.$1,
                  onSelected: (_) {
                    _state = c.$1;
                    _load();
                  },
                ),
              ),
          ]),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? gitLoading(_error!, _load)
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(padding: const EdgeInsets.fromLTRB(12, 6, 12, 96), children: [
                        if (_list.isEmpty) const Padding(padding: EdgeInsets.all(40), child: Center(child: Text('No pull requests here.'))),
                        for (final p in _list)
                          gitCard(
                            context,
                            onTap: () => Navigator.push<void>(context, MaterialPageRoute<void>(builder: (_) => PrScreen(repo: widget.repo, n: p.n, canPush: widget.canPush))).then((_) => _load()),
                            child: Row(children: [
                              Icon(p.merged ? Icons.merge_type : Icons.call_merge, color: p.merged ? const Color(0xFF8B5CF6) : (p.state == 'open' ? const Color(0xFF16A34A) : const Color(0xFFDC2626))),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text('#${p.n}  ${p.title}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
                                  const SizedBox(height: 3),
                                  Text('${p.head} → ${p.base}  -  ${p.who}  -  ${gitDate(p.date)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.muted, fontSize: 12)),
                                  Wrap(spacing: 6, children: [if (p.draft) gitTag(context, 'draft', c: Colors.grey), gitTag(context, p.merged ? 'merged' : p.state, c: p.merged ? const Color(0xFF8B5CF6) : (p.state == 'open' ? const Color(0xFF16A34A) : const Color(0xFFDC2626)))]),
                                ]),
                              ),
                              Icon(Icons.chevron_right, color: context.muted),
                            ]),
                          ),
                      ]),
                    ),
        ),
      ]),
      if (widget.canPush) Positioned(right: 16, bottom: 16, child: GradientFab(label: 'New PR', icon: Icons.add, onPressed: _new)),
    ]);
  }
}

class NewPrScreen extends StatefulWidget {
  final String repo, head, base;
  const NewPrScreen({super.key, required this.repo, required this.head, required this.base});

  @override
  State<NewPrScreen> createState() => _NewPrScreenState();
}

class _NewPrScreenState extends State<NewPrScreen> {
  late String _head = widget.head;
  late String _base = widget.base;
  List<String> _names = [];
  final TextEditingController _title = TextEditingController();
  final TextEditingController _body = TextEditingController();
  bool _draft = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    GitApi.branches(widget.repo).then((b) {
      if (mounted) setState(() => _names = [for (final x in b) '${x['name']}']);
    });
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_title.text.trim().isEmpty) {
      toast(context, 'Enter a title.');
      return;
    }
    if (_head == _base) {
      toast(context, 'Choose two different branches.');
      return;
    }
    setState(() => _busy = true);
    try {
      await GitApi.prNew(widget.repo, _title.text.trim(), _body.text, _head, _base, _draft);
      if (mounted) {
        toast(context, 'Pull request created');
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        await showError(context, e);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final names = _names.isEmpty ? {_head, _base}.toList() : _names;
    return Scaffold(
      backgroundColor: context.bg,
      appBar: AppBar(title: const Text('New pull request')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        PickField(label: 'From branch (changes)', value: _head, onTap: () async {
          final r = await pickOne(context, 'From branch', [for (final n in names) MapEntry(n, n)], _head);
          if (r != null) setState(() => _head = r);
        }),
        const SizedBox(height: 12),
        PickField(label: 'Into branch', value: _base, onTap: () async {
          final r = await pickOne(context, 'Into branch', [for (final n in names) MapEntry(n, n)], _base);
          if (r != null) setState(() => _base = r);
        }),
        const SizedBox(height: 14),
        TextField(controller: _title, decoration: const InputDecoration(labelText: 'Title')),
        const SizedBox(height: 12),
        TextField(controller: _body, minLines: 4, maxLines: 8, decoration: const InputDecoration(labelText: 'Description (optional)')),
        const SizedBox(height: 12),
        RowGroup(children: [SwitchRow(icon: Icons.edit_note, title: 'Create as draft', value: _draft, onChanged: (v) => setState(() => _draft = v))]),
        const SizedBox(height: 18),
        GradientButton(label: 'Create pull request', icon: Icons.check, busy: _busy, onPressed: _create),
      ]),
    );
  }
}

class PrScreen extends StatefulWidget {
  final String repo;
  final int n;
  final bool canPush;
  const PrScreen({super.key, required this.repo, required this.n, required this.canPush});

  @override
  State<PrScreen> createState() => _PrScreenState();
}

class _PrScreenState extends State<PrScreen> {
  Map<String, dynamic>? _d;
  String? _error;
  final Set<int> _open = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await GitApi.pr(widget.repo, widget.n);
      if (mounted) setState(() => _d = d);
    } catch (e) {
      if (mounted) setState(() => _error = gitErr(e));
    }
  }

  Future<void> _merge() async {
    final method = await pickOne(context, 'Merge method', const [MapEntry('merge', 'Merge commit'), MapEntry('squash', 'Squash and merge'), MapEntry('rebase', 'Rebase and merge')], 'merge');
    if (method == null || !mounted) return;
    final msg = await promptText(context, 'Merge message', label: 'Commit message (optional)', action: 'Merge');
    if (msg == null || !mounted) return;
    try {
      await GitApi.prMerge(widget.repo, widget.n, method, msg);
      if (mounted) {
        toast(context, 'Merged');
        await _load();
      }
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _state(String s) async {
    try {
      await GitApi.prState(widget.repo, widget.n, s);
      await _load();
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final files = _ls(d?['files']);
    final isOpen = d != null && '${d['state']}' == 'open' && d['merged'] != true;
    return Scaffold(
      backgroundColor: context.bg,
      appBar: AppBar(title: Text('Pull request #${widget.n}')),
      body: _error != null
          ? gitLoading(_error!, _load)
          : d == null
              ? const Center(child: CircularProgressIndicator())
              : ListView(padding: const EdgeInsets.all(14), children: [
                  Panel(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${d['title']}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
                      const SizedBox(height: 6),
                      Wrap(spacing: 6, children: [
                        gitTag(context, d['merged'] == true ? 'merged' : '${d['state']}', c: d['merged'] == true ? const Color(0xFF8B5CF6) : (isOpen ? const Color(0xFF16A34A) : const Color(0xFFDC2626))),
                        gitTag(context, '${d['head']} → ${d['base']}'),
                      ]),
                      if ('${d['body'] ?? ''}'.trim().isNotEmpty) ...[const SizedBox(height: 10), SelectableText('${d['body']}')],
                    ]),
                  ),
                  const SizedBox(height: 12),
                  if (widget.canPush && isOpen) ...[
                    if (d['mergeable'] == false) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('This pull request has conflicts and cannot be merged yet.', style: TextStyle(color: Colors.orange.shade700))),
                    GradientButton(label: 'Merge pull request', icon: Icons.merge_type, onPressed: d['mergeable'] == false ? null : _merge),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(onPressed: () => _state('closed'), icon: const Icon(Icons.close), label: const Text('Close pull request')),
                  ],
                  if (widget.canPush && !isOpen && d['merged'] != true) OutlinedButton.icon(onPressed: () => _state('open'), icon: const Icon(Icons.replay), label: const Text('Reopen pull request')),
                  const SizedBox(height: 14),
                  Text('${files.length} file(s) changed', style: const TextStyle(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 6),
                  for (var i = 0; i < files.length; i++)
                    gitCard(
                      context,
                      onTap: () => setState(() => _open.contains(i) ? _open.remove(i) : _open.add(i)),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Expanded(child: Text('${files[i]['name']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
                          Text('+${files[i]['add']}', style: const TextStyle(color: Color(0xFF16A34A), fontWeight: FontWeight.w800, fontSize: 12)),
                          const SizedBox(width: 6),
                          Text('-${files[i]['del']}', style: const TextStyle(color: Color(0xFFDC2626), fontWeight: FontWeight.w800, fontSize: 12)),
                          Icon(_open.contains(i) ? Icons.expand_less : Icons.expand_more, color: context.muted),
                        ]),
                        if (_open.contains(i) && '${files[i]['patch'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8, right: 6), child: gitPatch(context, '${files[i]['patch']}')),
                      ]),
                    ),
                ]),
    );
  }
}

// ===================== GitHub Actions =====================
Widget runIcon(String status, String result) {
  if (status != 'completed') return const Icon(Icons.timelapse, color: Color(0xFFF59E0B));
  if (result == 'success') return const Icon(Icons.check_circle, color: Color(0xFF16A34A));
  if (result == 'failure' || result == 'timed_out') return const Icon(Icons.cancel, color: Color(0xFFDC2626));
  if (result == 'cancelled') return const Icon(Icons.block, color: Colors.grey);
  return const Icon(Icons.remove_circle_outline, color: Colors.grey);
}

class ActionsTab extends StatefulWidget {
  final String repo, branch;
  const ActionsTab({super.key, required this.repo, required this.branch});

  @override
  State<ActionsTab> createState() => _ActionsTabState();
}

class _ActionsTabState extends State<ActionsTab> {
  String _view = 'runs';
  List<GhRun> _runs = [];
  List<Map<String, dynamic>> _wfs = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final r = await GitApi.runs(widget.repo, widget.branch);
      final w = await GitApi.workflows(widget.repo);
      if (mounted) {
        setState(() {
          _runs = r;
          _wfs = w;
          _loading = false;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = gitErr(e);
        });
      }
    }
  }

  Future<void> _runWorkflow(Map<String, dynamic> w) async {
    final wid = int.tryParse('${w['id']}') ?? 0;
    Map<String, dynamic> info;
    try {
      info = await GitApi.wfInputs(widget.repo, wid, widget.branch);
    } catch (e) {
      if (mounted) await showError(context, e);
      return;
    }
    final inputs = _ls(info['inputs']);
    final ctl = <String, TextEditingController>{for (final i in inputs) '${i['name'] ?? i['key']}': TextEditingController(text: '${i['default'] ?? ''}')};
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Run ${w['name']}'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('On branch ${widget.branch}', style: TextStyle(color: Theme.of(ctx).hintColor)),
            for (final i in inputs) ...[
              const SizedBox(height: 12),
              TextField(controller: ctl['${i['name'] ?? i['key']}'], decoration: InputDecoration(labelText: '${i['name'] ?? i['key']}', helperText: '${i['desc'] ?? i['description'] ?? ''}'.isEmpty ? null : '${i['desc'] ?? i['description']}')),
            ],
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Run')),
        ],
      ),
    );
    final vals = {for (final e in ctl.entries) e.key: e.value.text};
    for (final c in ctl.values) {
      c.dispose();
    }
    if (ok != true || !mounted) return;
    try {
      await GitApi.dispatch(widget.repo, wid, widget.branch, vals);
      if (mounted) {
        toast(context, 'Workflow started');
        setState(() => _view = 'runs');
        await Future<void>.delayed(const Duration(seconds: 2));
        _load();
      }
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && _runs.isEmpty && _wfs.isEmpty) return const Center(child: CircularProgressIndicator());
    if (_error != null) return gitLoading(_error!, _load);
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
        child: Row(children: [
          for (final c in [('runs', 'Runs (${_runs.length})'), ('wf', 'Workflows (${_wfs.length})')])
            Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(label: Text(c.$2), selected: _view == c.$1, onSelected: (_) => setState(() => _view = c.$1))),
          const Spacer(),
          IconButton(icon: const Icon(Icons.refresh), onPressed: _load),
        ]),
      ),
      Expanded(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(padding: const EdgeInsets.fromLTRB(12, 6, 12, 24), children: [
            if (_view == 'runs') ...[
              if (_runs.isEmpty) const Padding(padding: EdgeInsets.all(40), child: Center(child: Text('No runs on this branch yet.'))),
              for (final r in _runs)
                gitCard(
                  context,
                  onTap: () => Navigator.push<void>(context, MaterialPageRoute<void>(builder: (_) => RunScreen(repo: widget.repo, id: r.id, title: r.title))).then((_) => _load()),
                  child: Row(children: [
                    runIcon(r.status, r.result),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(r.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
                        Text('${r.wf}  -  ${r.event}  -  ${r.branch}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.muted, fontSize: 12)),
                        Text(gitDate(r.date), style: TextStyle(color: context.muted, fontSize: 12)),
                      ]),
                    ),
                    Icon(Icons.chevron_right, color: context.muted),
                  ]),
                ),
            ] else ...[
              if (_wfs.isEmpty) const Padding(padding: EdgeInsets.all(40), child: Center(child: Text('No workflows in this repository.'))),
              for (final w in _wfs)
                gitCard(
                  context,
                  child: Row(children: [
                    Icon(Icons.account_tree_outlined, color: context.accent),
                    const SizedBox(width: 12),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${w['name']}', style: const TextStyle(fontWeight: FontWeight.w800)), Text('${w['path']}', style: TextStyle(color: context.muted, fontSize: 12))])),
                    FilledButton.tonal(onPressed: () => _runWorkflow(w), child: const Text('Run')),
                  ]),
                ),
            ],
          ]),
        ),
      ),
    ]);
  }
}

class RunScreen extends StatefulWidget {
  final String repo, title;
  final int id;
  const RunScreen({super.key, required this.repo, required this.id, required this.title});

  @override
  State<RunScreen> createState() => _RunScreenState();
}

class _RunScreenState extends State<RunScreen> {
  Map<String, dynamic>? _d;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await GitApi.run(widget.repo, widget.id);
      if (mounted) setState(() => _d = d);
    } catch (e) {
      if (mounted) setState(() => _error = gitErr(e));
    }
  }

  Future<void> _act(String what) async {
    try {
      await GitApi.runAct(widget.repo, widget.id, what);
      if (mounted) toast(context, what == 'cancel' ? 'Cancel requested' : 'Re-run requested');
      await _load();
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _save(Map<String, dynamic> a) async {
    final dest = await promptText(context, 'Save artifact on the server', label: 'Folder on the server', initial: 'artifacts', action: 'Save');
    if (dest == null || !mounted) return;
    try {
      final r = await GitApi.artifactSave(widget.repo, int.tryParse('${a['id']}') ?? 0, '${a['name']}', dest);
      if (mounted) toast(context, 'Saved ${r['path'] ?? ''}'.trim());
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final jobs = _ls(d?['jobs']);
    final arts = _ls(d?['artifacts']);
    return Scaffold(
      backgroundColor: context.bg,
      appBar: AppBar(
        title: Text(widget.title, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _load),
          PopupMenuButton<String>(onSelected: _act, itemBuilder: (_) => const [PopupMenuItem(value: 'rerun', child: Text('Re-run all jobs')), PopupMenuItem(value: 'rerun_failed', child: Text('Re-run failed jobs')), PopupMenuItem(value: 'cancel', child: Text('Cancel run'))]),
        ],
      ),
      body: _error != null
          ? gitLoading(_error!, _load)
          : d == null
              ? const Center(child: CircularProgressIndicator())
              : ListView(padding: const EdgeInsets.all(14), children: [
                  for (final j in jobs)
                    Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      decoration: BoxDecoration(color: context.panel, borderRadius: BorderRadius.circular(18), border: Border.all(color: context.line)),
                      child: Theme(
                        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                        child: ExpansionTile(
                          shape: const Border(),
                          collapsedShape: const Border(),
                          leading: runIcon('${j['status']}', '${j['result']}'),
                          title: Text('${j['name']}', style: const TextStyle(fontWeight: FontWeight.w800)),
                          subtitle: Text('${j['result']}'.isEmpty || '${j['result']}' == 'null' ? '${j['status']}' : '${j['result']}'),
                          children: [
                            for (final s in _ls(j['steps']))
                              ListTile(dense: true, leading: runIcon('${s['status']}', '${s['result']}'), title: Text('${s['name']}')),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                              child: OutlinedButton.icon(
                                onPressed: () => Navigator.push<void>(context, MaterialPageRoute<void>(builder: (_) => JobLogScreen(repo: widget.repo, id: int.tryParse('${j['id']}') ?? 0, name: '${j['name']}'))),
                                icon: const Icon(Icons.article_outlined),
                                label: const Text('View log'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (jobs.isEmpty) const Padding(padding: EdgeInsets.all(30), child: Center(child: Text('No jobs yet.'))),
                  if (arts.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    const Text('Artifacts', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                    const SizedBox(height: 6),
                    for (final a in arts)
                      gitCard(
                        context,
                        child: Row(children: [
                          Icon(Icons.inventory_2_outlined, color: context.accent),
                          const SizedBox(width: 12),
                          Expanded(child: Text('${a['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700))),
                          if (a['expired'] != true) ...[
                            IconButton(
                              tooltip: 'Copy download link',
                              icon: const Icon(Icons.link),
                              onPressed: () async {
                                try {
                                  copyText(context, await GitApi.artifactLink(widget.repo, int.tryParse('${a['id']}') ?? 0, '${a['name']}'));
                                } catch (e) {
                                  if (mounted) await showError(context, e);
                                }
                              },
                            ),
                            IconButton(tooltip: 'Save to server', icon: const Icon(Icons.cloud_download_outlined), onPressed: () => _save(a)),
                          ] else
                            gitTag(context, 'expired', c: Colors.grey),
                        ]),
                      ),
                  ],
                ]),
    );
  }
}

class JobLogScreen extends StatefulWidget {
  final String repo, name;
  final int id;
  const JobLogScreen({super.key, required this.repo, required this.id, required this.name});

  @override
  State<JobLogScreen> createState() => _JobLogScreenState();
}

class _JobLogScreenState extends State<JobLogScreen> {
  Map<String, dynamic>? _d;
  String? _error;
  bool _full = false;

  @override
  void initState() {
    super.initState();
    GitApi.jobLog(widget.repo, widget.id).then((d) {
      if (mounted) setState(() => _d = d);
    }).catchError((Object e) {
      if (mounted) setState(() => _error = gitErr(e));
      return <String, dynamic>{};
    });
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final failure = '${d?['failure'] ?? ''}';
    final text = (_full || failure.isEmpty) ? '${d?['log'] ?? d?['raw'] ?? ''}' : failure;
    return Scaffold(
      backgroundColor: context.bg,
      appBar: AppBar(title: Text(widget.name, overflow: TextOverflow.ellipsis), actions: [IconButton(tooltip: 'Copy', icon: const Icon(Icons.copy), onPressed: () => copyText(context, text))]),
      body: _error != null
          ? gitLoading(_error!, () {})
          : d == null
              ? const Center(child: CircularProgressIndicator())
              : Column(children: [
                  if (failure.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                      child: Row(children: [
                        ChoiceChip(label: const Text('Failure'), selected: !_full, onSelected: (_) => setState(() => _full = false)),
                        const SizedBox(width: 8),
                        ChoiceChip(label: const Text('Full log'), selected: _full, onSelected: (_) => setState(() => _full = true)),
                      ]),
                    ),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(12),
                      child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: SelectableText(text.isEmpty ? '(no log yet)' : text, style: const TextStyle(fontFamily: 'JetBrainsMono', fontSize: 11.5))),
                    ),
                  ),
                ]),
    );
  }
}
