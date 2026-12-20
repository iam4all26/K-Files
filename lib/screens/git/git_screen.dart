import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/api.dart';
import '../../core/git_api.dart';
import '../../ui/dialogs.dart';
import '../../ui/kit.dart';
import '../../ui/theme.dart';
import '../db/db_widgets.dart';
import '../db/structure_editor.dart' show PickField, pickOne;
import 'repo_screen.dart';

String gitErr(Object e) => e is ApiException ? e.message : '$e';

String gitDate(String d) => d.length >= 16 ? d.substring(0, 16).replaceFirst('T', ' ') : d;

/// GitHub: connect with a token, list repositories, create one, open one.
class GitScreen extends StatefulWidget {
  const GitScreen({super.key});

  @override
  State<GitScreen> createState() => _GitScreenState();
}

class _GitScreenState extends State<GitScreen> {
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _me = {};
  List<GhRepo> _repos = [];
  String _q = '';
  String _f = 'all';
  final TextEditingController _token = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _token.dispose();
    super.dispose();
  }

  bool get _connected => _me['connected'] == true;

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _me = await GitApi.status();
      _repos = _connected ? await GitApi.repos() : [];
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

  Future<void> _connect() async {
    if (_token.text.trim().isEmpty) {
      toast(context, 'Paste your GitHub token.');
      return;
    }
    setState(() => _busy = true);
    try {
      await GitApi.connect(_token.text.trim());
      _token.clear();
      await _load();
    } catch (e) {
      if (mounted) await showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _disconnect() async {
    final ok = await confirmDialog(context, 'Disconnect GitHub?', 'The saved token is removed from the server. Your repositories are not touched.', action: 'Disconnect', danger: true);
    if (!ok || !mounted) return;
    try {
      await GitApi.disconnect();
      await _load();
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _newRepo() async {
    final r = await Navigator.push<bool>(context, MaterialPageRoute<bool>(builder: (_) => const NewRepoScreen()));
    if (r == true) _load();
  }

  Widget _connectView() => ListView(
        padding: const EdgeInsets.all(22),
        children: [
          const SizedBox(height: 16),
          const Center(child: BrandIcon(Icons.merge_type, size: 84)),
          const SizedBox(height: 16),
          const Text('Connect GitHub', textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Text('Paste a personal access token. It is saved on your server only.\n\n1. On GitHub open Settings, Developer settings, Personal access tokens.\n2. Create a token (fine-grained or classic) with access to Contents, Pull requests, Actions and Workflows.\n3. Paste it below.',
              textAlign: TextAlign.center, style: TextStyle(color: context.muted, height: 1.4)),
          const SizedBox(height: 18),
          TextField(controller: _token, obscureText: true, autocorrect: false, decoration: const InputDecoration(labelText: 'GitHub token', prefixIcon: Icon(Icons.key_outlined))),
          const SizedBox(height: 16),
          GradientButton(label: 'Connect', icon: Icons.link, busy: _busy, onPressed: _connect),
        ],
      );

  @override
  Widget build(BuildContext context) {
    Widget body;
    if (_loading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_error != null) {
      body = ErrorPanel(message: _error!, onRetry: _load);
    } else if (!_connected) {
      body = _connectView();
    } else {
      final q = _q.trim().toLowerCase();
      final list = [
        for (final r in _repos)
          if ((q.isEmpty || r.full.toLowerCase().contains(q) || r.desc.toLowerCase().contains(q)) &&
              (_f == 'all' || (_f == 'private' && r.private) || (_f == 'public' && !r.private) || (_f == 'archived' && r.archived)))
            r
      ];
      body = RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 100),
          children: [
            Panel(
              child: Row(children: [
                CircleAvatar(radius: 22, backgroundColor: context.soft, backgroundImage: '${_me['avatar'] ?? ''}'.isEmpty ? null : NetworkImage('${_me['avatar']}'), child: '${_me['avatar'] ?? ''}'.isEmpty ? Icon(Icons.person, color: context.accent) : null),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${_me['name'] ?? _me['login']}'.isEmpty ? '${_me['login']}' : '${_me['name'] ?? _me['login']}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                    Text('@${_me['login']}  -  ${_repos.length} repositories', style: TextStyle(color: context.muted, fontSize: 12.5)),
                  ]),
                ),
              ]),
            ),
            const SizedBox(height: 12),
            TextField(onChanged: (v) => setState(() => _q = v), decoration: const InputDecoration(hintText: 'Search repositories...', prefixIcon: Icon(Icons.search))),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              for (final c in const [('all', 'All'), ('private', 'Private'), ('public', 'Public'), ('archived', 'Archived')])
                ChoiceChip(label: Text(c.$2), selected: _f == c.$1, onSelected: (_) => setState(() => _f = c.$1)),
            ]),
            const SizedBox(height: 10),
            if (list.isEmpty) const Padding(padding: EdgeInsets.all(30), child: Center(child: Text('No repositories match.'))),
            for (final r in list)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(color: context.panel, borderRadius: BorderRadius.circular(18), border: Border.all(color: context.line)),
                child: ListTile(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  leading: Container(width: 44, height: 44, decoration: BoxDecoration(color: context.soft, borderRadius: BorderRadius.circular(13)), child: Icon(r.fork ? Icons.call_split : Icons.folder_special_outlined, color: context.accent)),
                  title: Text(r.name, style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text([if (r.desc.isNotEmpty) r.desc, [if (r.lang.isNotEmpty) r.lang, gitDate(r.updated)].where((x) => x.isNotEmpty).join('  -  ')].join('\n'), maxLines: 3, overflow: TextOverflow.ellipsis),
                  isThreeLine: r.desc.isNotEmpty,
                  trailing: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(r.private ? Icons.lock_outline : Icons.public, size: 18, color: context.muted),
                    if (r.archived) Text('archived', style: TextStyle(fontSize: 10.5, color: context.muted)),
                  ]),
                  onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => RepoScreen(repo: r))).then((_) => _load()),
                ),
              ),
          ],
        ),
      );
    }
    return Scaffold(
      backgroundColor: context.bg,
      appBar: AppBar(
        title: const Row(children: [Icon(Icons.merge_type, size: 24), SizedBox(width: 10), Text('Git')]),
        actions: [
          const ThemeToggleButton(color: Colors.white),
          IconButton(icon: const Icon(Icons.refresh), onPressed: _load),
          if (_connected) PopupMenuButton<String>(onSelected: (v) => v == 'out' ? _disconnect() : null, itemBuilder: (_) => const [PopupMenuItem(value: 'out', child: Text('Disconnect GitHub'))]),
        ],
      ),
      floatingActionButton: _connected && !_loading && _error == null ? GradientFab(label: 'New repo', icon: Icons.add, onPressed: _newRepo) : null,
      body: body,
    );
  }
}

class NewRepoScreen extends StatefulWidget {
  const NewRepoScreen({super.key});

  @override
  State<NewRepoScreen> createState() => _NewRepoScreenState();
}

class _NewRepoScreenState extends State<NewRepoScreen> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _desc = TextEditingController();
  bool _private = true;
  bool _readme = true;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _desc.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_name.text.trim().isEmpty) {
      toast(context, 'Enter a repository name.');
      return;
    }
    setState(() => _busy = true);
    try {
      await GitApi.createRepo(_name.text.trim(), _desc.text.trim(), _private, _readme, '', '');
      if (!mounted) return;
      toast(context, 'Repository created');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        await showError(context, e);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: context.bg,
        appBar: AppBar(title: const Text('New repository')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          TextField(controller: _name, autocorrect: false, decoration: const InputDecoration(labelText: 'Repository name', prefixIcon: Icon(Icons.folder_special_outlined))),
          const SizedBox(height: 14),
          TextField(controller: _desc, decoration: const InputDecoration(labelText: 'Description (optional)', prefixIcon: Icon(Icons.notes))),
          const SizedBox(height: 14),
          RowGroup(children: [
            SwitchRow(icon: Icons.lock_outline, title: 'Private', subtitle: 'Only you and people you choose can see it', value: _private, onChanged: (v) => setState(() => _private = v)),
            SwitchRow(icon: Icons.description_outlined, title: 'Add a README', subtitle: 'Creates the first commit', value: _readme, onChanged: (v) => setState(() => _readme = v)),
          ]),
          const SizedBox(height: 20),
          GradientButton(label: 'Create repository', icon: Icons.check, busy: _busy, onPressed: _create),
        ]),
      );
}

/// Used by the repository screens.
Future<String?> askMessage(BuildContext context, String def) => promptText(context, 'Commit message', label: 'Message', initial: def, action: 'Commit');

void copyText(BuildContext context, String t) {
  Clipboard.setData(ClipboardData(text: t));
  toast(context, 'Copied');
}

Future<String?> pickBranch(BuildContext context, List<String> names, String current) => pickOne(context, 'Branch', [for (final n in names) MapEntry(n, n)], current);

Widget gitField(String label, String value, VoidCallback onTap) => PickField(label: label, value: value, onTap: onTap);
