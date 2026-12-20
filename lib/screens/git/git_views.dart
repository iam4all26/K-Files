import 'package:flutter/material.dart';

import '../../core/git_api.dart';
import '../../ui/dialogs.dart';
import '../../ui/kit.dart';
import '../../ui/theme.dart';
import 'git_screen.dart';
import 'repo_screen.dart';

String _size(int b) => b < 1024 ? '$b B' : (b < 1048576 ? '${(b / 1024).toStringAsFixed(1)} KB' : '${(b / 1048576).toStringAsFixed(1)} MB');

// ===================== Files =====================
class FilesTab extends StatefulWidget {
  final String repo;
  final String branch;
  final bool canPush;
  const FilesTab({super.key, required this.repo, required this.branch, required this.canPush});

  @override
  State<FilesTab> createState() => _FilesTabState();
}

class _FilesTabState extends State<FilesTab> {
  String _path = '';
  List<GhItem> _items = [];
  bool _empty = false;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await GitApi.files(widget.repo, widget.branch, _path);
      final items = [...r.items]..sort((a, b) => a.isDir == b.isDir ? a.name.toLowerCase().compareTo(b.name.toLowerCase()) : (a.isDir ? -1 : 1));
      if (mounted) {
        setState(() {
          _items = items;
          _empty = r.empty;
          _loading = false;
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

  void _go(String p) {
    _path = p;
    _load();
  }

  String _up() => _path.contains('/') ? _path.substring(0, _path.lastIndexOf('/')) : '';

  Future<void> _open(GhItem it) async {
    if (it.isDir) {
      _go(it.path);
      return;
    }
    await Navigator.push<void>(context, MaterialPageRoute<void>(builder: (_) => GitFileScreen(repo: widget.repo, branch: widget.branch, path: it.path, sha: it.sha, canPush: widget.canPush)));
    _load();
  }

  Future<void> _newFile() async {
    final name = await promptText(context, 'New file', label: 'File path${_path.isEmpty ? '' : ' (inside $_path)'}', initial: _path.isEmpty ? '' : '$_path/', action: 'Next');
    if (name == null || name.trim().isEmpty || !mounted) return;
    await Navigator.push<void>(context, MaterialPageRoute<void>(builder: (_) => GitFileScreen(repo: widget.repo, branch: widget.branch, path: name.trim(), sha: '', canPush: true, isNew: true)));
    _load();
  }

  Future<void> _delete(GhItem it) async {
    final ok = await confirmDialog(context, 'Delete ${it.name}?', it.isDir ? 'Every file in this folder is deleted in one commit.' : 'The file is deleted in a new commit.', action: 'Delete', danger: true);
    if (!ok || !mounted) return;
    final msg = await askMessage(context, 'Delete ${it.name}');
    if (msg == null || !mounted) return;
    try {
      if (it.isDir) {
        await GitApi.delTree(widget.repo, widget.branch, it.path, msg);
      } else {
        await GitApi.delFile(widget.repo, widget.branch, it.path, it.sha, msg);
      }
      if (mounted) toast(context, 'Deleted');
      _load();
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _move(GhItem it) async {
    final to = await promptText(context, 'Move or rename', label: 'New path', initial: it.path, action: 'Move');
    if (to == null || to.trim().isEmpty || to == it.path || !mounted) return;
    try {
      await GitApi.move(widget.repo, widget.branch, it.path, to.trim(), 'Move ${it.name}');
      if (mounted) toast(context, 'Moved');
      _load();
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return gitLoading(_error!, _load);
    final segs = _path.isEmpty ? <String>[] : _path.split('/');
    return Stack(children: [
      if (_empty)
        Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.inbox_outlined, size: 56, color: context.muted),
              const SizedBox(height: 10),
              const Text('This repository is empty', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
              const SizedBox(height: 16),
              if (widget.canPush)
                GradientButton(
                  label: 'Create first commit',
                  icon: Icons.add,
                  onPressed: () async {
                    try {
                      await GitApi.initEmpty(widget.repo, widget.branch);
                      _load();
                    } catch (e) {
                      if (mounted) await showError(context, e);
                    }
                  },
                ),
            ]),
          ),
        )
      else
        RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 96),
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  InkWell(onTap: () => _go(''), child: Padding(padding: const EdgeInsets.all(6), child: Icon(Icons.home_outlined, color: context.accent))),
                  for (var i = 0; i < segs.length; i++) ...[
                    Icon(Icons.chevron_right, size: 18, color: context.muted),
                    InkWell(onTap: () => _go(segs.sublist(0, i + 1).join('/')), child: Padding(padding: const EdgeInsets.all(6), child: Text(segs[i], style: TextStyle(fontWeight: i == segs.length - 1 ? FontWeight.w800 : FontWeight.w500)))),
                  ],
                ]),
              ),
              if (_path.isNotEmpty) gitCard(context, onTap: () => _go(_up()), child: Row(children: [Icon(Icons.arrow_upward, color: context.accent), const SizedBox(width: 12), const Text('..', style: TextStyle(fontWeight: FontWeight.w800))])),
              for (final it in _items)
                gitCard(
                  context,
                  onTap: () => _open(it),
                  child: Row(children: [
                    Icon(it.isDir ? Icons.folder : Icons.insert_drive_file_outlined, color: it.isDir ? kYellow : context.accent, size: 26),
                    const SizedBox(width: 12),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(it.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)), if (!it.isDir) Text(_size(it.size), style: TextStyle(color: context.muted, fontSize: 12))])),
                    if (widget.canPush)
                      PopupMenuButton<String>(
                        onSelected: (v) => v == 'del' ? _delete(it) : _move(it),
                        itemBuilder: (_) => const [PopupMenuItem(value: 'mv', child: Text('Move / rename')), PopupMenuItem(value: 'del', child: Text('Delete'))],
                      )
                    else
                      const SizedBox(width: 8),
                  ]),
                ),
              if (_items.isEmpty) const Padding(padding: EdgeInsets.all(30), child: Center(child: Text('Empty folder'))),
            ],
          ),
        ),
      if (widget.canPush && !_empty) Positioned(right: 16, bottom: 16, child: GradientFab(label: 'New file', icon: Icons.add, onPressed: _newFile)),
    ]);
  }
}

/// View, edit and commit one file.
class GitFileScreen extends StatefulWidget {
  final String repo, branch, path, sha;
  final bool canPush, isNew;
  const GitFileScreen({super.key, required this.repo, required this.branch, required this.path, required this.sha, required this.canPush, this.isNew = false});

  @override
  State<GitFileScreen> createState() => _GitFileScreenState();
}

class _GitFileScreenState extends State<GitFileScreen> {
  final TextEditingController _c = TextEditingController();
  String _sha = '';
  bool _loading = true;
  bool _binary = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _sha = widget.sha;
    if (widget.isNew) {
      _loading = false;
    } else {
      _load();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await GitApi.read(widget.repo, widget.branch, widget.path);
      _binary = r['binary'] == true;
      _c.text = '${r['content'] ?? ''}';
      _sha = '${r['sha'] ?? _sha}';
      if (mounted) setState(() => _loading = false);
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = gitErr(e);
        });
      }
    }
  }

  Future<void> _save() async {
    final msg = await askMessage(context, widget.isNew ? 'Add ${widget.path.split('/').last}' : 'Update ${widget.path.split('/').last}');
    if (msg == null || !mounted) return;
    setState(() => _saving = true);
    try {
      final r = await GitApi.put(widget.repo, widget.branch, widget.path, _c.text, msg, _sha);
      _sha = '${r['sha'] ?? _sha}';
      if (mounted) {
        toast(context, 'Committed');
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        await showError(context, e);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final editable = widget.canPush && !_binary;
    return Scaffold(
      backgroundColor: context.bg,
      appBar: AppBar(title: Text(widget.path.split('/').last, overflow: TextOverflow.ellipsis), actions: [IconButton(tooltip: 'Copy', icon: const Icon(Icons.copy), onPressed: () => copyText(context, _c.text))]),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? gitLoading(_error!, _load)
              : _binary
                  ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('This is a binary file, it cannot be shown here.')))
                  : Padding(
                      padding: const EdgeInsets.all(12),
                      child: TextField(
                        controller: _c,
                        readOnly: !editable,
                        maxLines: null,
                        expands: true,
                        textAlignVertical: TextAlignVertical.top,
                        autocorrect: false,
                        enableSuggestions: false,
                        style: const TextStyle(fontFamily: 'JetBrainsMono', fontSize: 13),
                        decoration: const InputDecoration(border: OutlineInputBorder()),
                      ),
                    ),
      bottomNavigationBar: editable && !_loading && _error == null
          ? SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 10), child: GradientButton(label: 'Commit changes', icon: Icons.check, busy: _saving, onPressed: _save)))
          : null,
    );
  }
}

// ===================== Commits =====================
class CommitsTab extends StatefulWidget {
  final String repo, branch;
  final bool canPush;
  const CommitsTab({super.key, required this.repo, required this.branch, required this.canPush});

  @override
  State<CommitsTab> createState() => _CommitsTabState();
}

class _CommitsTabState extends State<CommitsTab> {
  final List<GhCommit> _list = [];
  bool _more = false;
  bool _loading = true;
  int _page = 1;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final r = await GitApi.commits(widget.repo, widget.branch, '', _page);
      if (mounted) {
        setState(() {
          _list.addAll(r.commits);
          _more = r.more;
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

  @override
  Widget build(BuildContext context) {
    if (_loading && _list.isEmpty) return const Center(child: CircularProgressIndicator());
    if (_error != null && _list.isEmpty) return gitLoading(_error!, _load);
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 24),
      children: [
        for (final c in _list)
          gitCard(
            context,
            onTap: () => Navigator.push<void>(context, MaterialPageRoute<void>(builder: (_) => CommitScreen(repo: widget.repo, branch: widget.branch, sha: c.sha, canPush: widget.canPush))),
            child: Row(children: [
              Container(width: 40, height: 40, decoration: BoxDecoration(color: context.soft, borderRadius: BorderRadius.circular(12)), child: Icon(Icons.commit, color: context.accent)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(c.msg.split('\n').first, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text('${c.who}  -  ${gitDate(c.date)}', style: TextStyle(color: context.muted, fontSize: 12)),
                ]),
              ),
              gitTag(context, c.s7),
              const SizedBox(width: 4),
            ]),
          ),
        if (_more)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: OutlinedButton(
              onPressed: _loading
                  ? null
                  : () {
                      _page++;
                      _load();
                    },
              child: Text(_loading ? 'Loading...' : 'Load more'),
            ),
          ),
      ],
    );
  }
}

class CommitScreen extends StatefulWidget {
  final String repo, branch, sha;
  final bool canPush;
  const CommitScreen({super.key, required this.repo, required this.branch, required this.sha, required this.canPush});

  @override
  State<CommitScreen> createState() => _CommitScreenState();
}

class _CommitScreenState extends State<CommitScreen> {
  ({String msg, String who, String date, String url, List<GhFileChange> files})? _d;
  String? _error;
  final Set<int> _open = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await GitApi.commitDetail(widget.repo, widget.sha);
      if (mounted) setState(() => _d = d);
    } catch (e) {
      if (mounted) setState(() => _error = gitErr(e));
    }
  }

  Future<void> _revert() async {
    final ok = await confirmDialog(context, 'Revert this commit?', 'A new commit on ${widget.branch} undoes these changes.', action: 'Revert', danger: true);
    if (!ok || !mounted) return;
    final msg = await askMessage(context, 'Revert "${(_d?.msg ?? '').split('\n').first}"');
    if (msg == null || !mounted) return;
    try {
      await GitApi.revert(widget.repo, widget.branch, widget.sha, msg);
      if (mounted) {
        toast(context, 'Reverted');
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    return Scaffold(
      backgroundColor: context.bg,
      appBar: AppBar(title: Text('Commit ${widget.sha.substring(0, widget.sha.length < 7 ? widget.sha.length : 7)}')),
      body: _error != null
          ? gitLoading(_error!, _load)
          : d == null
              ? const Center(child: CircularProgressIndicator())
              : ListView(padding: const EdgeInsets.all(14), children: [
                  Panel(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      SelectableText(d.msg, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                      const SizedBox(height: 6),
                      Text('${d.who}  -  ${gitDate(d.date)}', style: TextStyle(color: context.muted)),
                    ]),
                  ),
                  const SizedBox(height: 12),
                  Text('${d.files.length} file(s) changed', style: const TextStyle(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 6),
                  for (var i = 0; i < d.files.length; i++)
                    gitCard(
                      context,
                      onTap: () => setState(() => _open.contains(i) ? _open.remove(i) : _open.add(i)),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Expanded(child: Text(d.files[i].name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
                          Text('+${d.files[i].add}', style: const TextStyle(color: Color(0xFF16A34A), fontWeight: FontWeight.w800, fontSize: 12)),
                          const SizedBox(width: 6),
                          Text('-${d.files[i].del}', style: const TextStyle(color: Color(0xFFDC2626), fontWeight: FontWeight.w800, fontSize: 12)),
                          Icon(_open.contains(i) ? Icons.expand_less : Icons.expand_more, color: context.muted),
                        ]),
                        if (_open.contains(i) && d.files[i].patch.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8, right: 6), child: gitPatch(context, d.files[i].patch)),
                      ]),
                    ),
                  const SizedBox(height: 8),
                  if (widget.canPush) OutlinedButton.icon(onPressed: _revert, icon: const Icon(Icons.undo), label: const Text('Revert this commit')),
                ]),
    );
  }
}

// ===================== Branches =====================
class BranchesTab extends StatefulWidget {
  final String repo, current, defaultBranch;
  final bool canPush;
  final ValueChanged<String> onSwitch;
  final VoidCallback onChanged;
  const BranchesTab({super.key, required this.repo, required this.current, required this.defaultBranch, required this.canPush, required this.onSwitch, required this.onChanged});

  @override
  State<BranchesTab> createState() => _BranchesTabState();
}

class _BranchesTabState extends State<BranchesTab> {
  List<Map<String, dynamic>> _list = [];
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
      final l = await GitApi.branches(widget.repo);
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

  Future<void> _run(Future<void> Function() f) async {
    try {
      await f();
      widget.onChanged();
      await _load();
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _new() async {
    final n = await promptText(context, 'New branch', label: 'Name (from ${widget.current})', action: 'Create');
    if (n == null || n.trim().isEmpty || !mounted) return;
    await _run(() => GitApi.createBranch(widget.repo, n.trim(), widget.current));
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && _list.isEmpty) return const Center(child: CircularProgressIndicator());
    if (_error != null) return gitLoading(_error!, _load);
    return Stack(children: [
      ListView(padding: const EdgeInsets.fromLTRB(12, 6, 12, 96), children: [
        for (final b in _list)
          gitCard(
            context,
            onTap: () => widget.onSwitch('${b['name']}'),
            child: Row(children: [
              Icon(Icons.call_split, color: '${b['name']}' == widget.current ? context.accent : context.muted),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${b['name']}', style: const TextStyle(fontWeight: FontWeight.w800)),
                  Wrap(spacing: 6, children: [
                    if ('${b['name']}' == widget.defaultBranch) gitTag(context, 'default'),
                    if ('${b['name']}' == widget.current) gitTag(context, 'current', c: const Color(0xFF16A34A)),
                    if (b['protected'] == true) gitTag(context, 'protected', c: const Color(0xFFF59E0B)),
                  ]),
                ]),
              ),
              if (widget.canPush)
                PopupMenuButton<String>(
                  onSelected: (v) async {
                    final name = '${b['name']}';
                    if (v == 'rename') {
                      final to = await promptText(context, 'Rename branch', label: 'New name', initial: name, action: 'Rename');
                      if (to != null && to.trim().isNotEmpty && to != name && mounted) await _run(() => GitApi.renameBranch(widget.repo, name, to.trim()));
                    }
                    if (v == 'del') {
                      final ok = await confirmDialog(context, 'Delete $name?', 'The branch is deleted on GitHub.', action: 'Delete', danger: true);
                      if (ok && mounted) await _run(() => GitApi.deleteBranch(widget.repo, name));
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: 'rename', child: Text('Rename')),
                    if ('${b['name']}' != widget.defaultBranch && '${b['name']}' != widget.current) const PopupMenuItem(value: 'del', child: Text('Delete')),
                  ],
                ),
            ]),
          ),
      ]),
      if (widget.canPush) Positioned(right: 16, bottom: 16, child: GradientFab(label: 'New branch', icon: Icons.add, onPressed: _new)),
    ]);
  }
}

// ===================== next batch =====================
class _Soon extends StatelessWidget {
  final IconData icon;
  final String title;
  const _Soon(this.icon, this.title);

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            BrandIcon(icon, size: 64),
            const SizedBox(height: 14),
            Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
            const SizedBox(height: 6),
            Text('This part arrives in the next update.', style: TextStyle(color: context.muted)),
          ]),
        ),
      );
}

class PrsTab extends StatelessWidget {
  final String repo, branch, base;
  final bool canPush;
  const PrsTab({super.key, required this.repo, required this.branch, required this.base, required this.canPush});

  @override
  Widget build(BuildContext context) => const _Soon(Icons.merge_type, 'Pull requests');
}

class ActionsTab extends StatelessWidget {
  final String repo, branch;
  const ActionsTab({super.key, required this.repo, required this.branch});

  @override
  Widget build(BuildContext context) => const _Soon(Icons.play_circle_outline, 'GitHub Actions');
}

class DeployTab extends StatelessWidget {
  final String repo, branch;
  const DeployTab({super.key, required this.repo, required this.branch});

  @override
  Widget build(BuildContext context) => const _Soon(Icons.cloud_download_outlined, 'Deploy to this server');
}
